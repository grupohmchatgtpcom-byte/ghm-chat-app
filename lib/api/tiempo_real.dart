import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../modelos/util.dart';
import 'api.dart';

/// Un toque del timbre (`App\Chat\Timbre` del sistema): `chat` (hay algo
/// nuevo en `conv`), `escribiendo` (`conv`, `u`, `n`) o `efecto`. Es una
/// señal, no el mensaje: el mensaje lo trae el sondeo.
class Toque {
  Toque(this.evento, this.datos);

  final String evento;
  final Map<String, dynamic> datos;

  int get conv => aInt(datos['conv']);
}

/// Separa un flujo SSE en sus eventos: líneas `data:` hasta una línea en
/// blanco. Devuelve el JSON de cada `data` (Ably manda el mensaje entero, con
/// `name` y `data`). Los comentarios y los latidos se ignoran.
Stream<Map<String, dynamic>> eventosSse(Stream<String> lineas) async* {
  final datos = StringBuffer();
  var evento = 'message';
  await for (final linea in lineas) {
    if (linea.isEmpty) {
      if (datos.isNotEmpty) {
        try {
          final d = jsonDecode(datos.toString());
          if (d is Map<String, dynamic>) {
            yield {...d, '_evento': evento};
          }
        } catch (_) {}
      }
      datos.clear();
      evento = 'message';
      continue;
    }
    if (linea.startsWith(':')) continue;
    if (linea.startsWith('event:')) {
      evento = linea.substring(6).trim();
    } else if (linea.startsWith('data:')) {
      if (datos.isNotEmpty) datos.write('\n');
      datos.write(linea.substring(5).trimLeft());
    }
  }
}

/// El tiempo real del chat por Ably, SIN su plugin nativo: un plugin trae su
/// SDK de Android y más cosas que pueden romper la compilación, y aquí basta
/// con escuchar UN canal. Ably habla SSE (eventos sobre HTTP), y eso es `http`.
///
/// 1. `GET tiempo-real` del sistema da el permiso FIRMADO (TokenRequest).
/// 2. Se cambia en Ably por un token (`/keys/{keyName}/requestToken`).
/// 3. Se escucha `realtime.ably.io/sse` con ese token.
///
/// Si se corta, se reconecta solo (esperas crecientes). El token dura como
/// mucho una hora: se reutiliza mientras valga (reconectar no pide otro) y,
/// antes de que venza, se renueva sin espera. Con la app en segundo plano no
/// se escucha: los avisos llegan por push (fase 4).
///
/// Cada intento lleva su número (24 oct 2026): si mientras esperaba la red se
/// paró o empezó otro, el viejo cierra lo suyo y se va. Antes un parar y
/// arrancar seguidos (volver de la cámara) dejaba dos conexiones: cada aviso
/// llegaba dos veces y, al morir la huérfana, se llevaba la buena.
class TiempoReal {
  TiempoReal(this.api, {required this.canal, http.Client? cliente}) : _cliente = cliente ?? http.Client();

  final Api api;
  final String canal;
  final http.Client _cliente;

  final _toques = StreamController<Toque>.broadcast();
  Stream<Toque> get toques => _toques.stream;

  /// Con el canal abierto el sondeo se espacia (como la web).
  bool conectado = false;

  /// Al conectarse o cortarse. Al conectarse, quien escucha pregunta en el acto: lo que llegó durante el corte no
  /// sonó (la web hace lo mismo).
  void Function()? alCambiarEstado;

  bool _activo = false;
  int _intento = 0;
  StreamSubscription<Map<String, dynamic>>? _escucha;
  Timer? _reintento;
  Timer? _vigilante;
  DateTime _ultimaSenal = DateTime.now();
  int _fallos = 0;

  /// El token de Ably mientras valga (dura una hora): reconectar no vuelve a pedirlo.
  (String, DateTime)? _tokenVigente;

  Future<void> arrancar() async {
    if (_activo) return;
    _activo = true;
    await _conectar();
  }

  void parar() {
    _activo = false;
    _intento++;
    _reintento?.cancel();
    _vigilante?.cancel();
    _escucha?.cancel();
    _escucha = null;
    _ponerConectado(false);
  }

  void cerrar() {
    parar();
    _toques.close();
  }

  Future<void> _conectar() async {
    if (!_activo) return;
    final este = ++_intento;
    _reintento?.cancel();
    _vigilante?.cancel();
    await _escucha?.cancel();
    _escucha = null;
    bool sigue() => _activo && este == _intento;
    try {
      final token = await _token();
      if (!sigue()) return;
      final uri = Uri.https('realtime.ably.io', '/sse', {
        'v': '1.2',
        'channels': canal,
        'accessToken': token.$1,
        'heartbeats': 'true',
      });
      final pedido = http.Request('GET', uri)..headers['Accept'] = 'text/event-stream';
      final r = await _cliente.send(pedido);
      if (!sigue()) {
        // Se paró o empezó otro intento mientras se esperaba: esta conexión sobra.
        unawaited(r.stream.listen((_) {}).cancel());
        return;
      }
      if (r.statusCode != 200) {
        // 401: el token ya no vale; el siguiente intento pide otro.
        if (r.statusCode == 401) _tokenVigente = null;
        unawaited(r.stream.listen((_) {}).cancel());
        throw ApiError(r.statusCode, 'El tiempo real respondió ${r.statusCode}.');
      }
      _fallos = 0;
      _ultimaSenal = DateTime.now();
      final lineas = r.stream.transform(utf8.decoder).transform(const LineSplitter()).map((l) {
        _ultimaSenal = DateTime.now();
        return l;
      });
      _escucha = eventosSse(lineas).listen(
        (m) {
          if (este == _intento) _alEvento(m);
        },
        onDone: () => _alCortarse(este),
        onError: (_) => _alCortarse(este),
      );
      _ponerConectado(true);
      // Antes de que venza el token, otro, sin espera: Ably cierra el canal al vencer.
      final vence = token.$2.subtract(const Duration(minutes: 2));
      _vigilante = Timer.periodic(const Duration(seconds: 15), (_) {
        if (este != _intento) return;
        if (DateTime.now().isAfter(vence)) {
          _tokenVigente = null;
          _conectar();
        } else if (DateTime.now().difference(_ultimaSenal) > const Duration(seconds: 45)) {
          _alCortarse(este);
        }
      });
    } catch (_) {
      if (sigue()) _alCortarse(este);
    }
  }

  /// El token de Ably: el que ya hay si le queda tiempo, o uno nuevo.
  Future<(String, DateTime)> _token() async {
    final t = _tokenVigente;
    if (t != null && DateTime.now().isBefore(t.$2.subtract(const Duration(minutes: 3)))) return t;
    return _tokenVigente = await _tokenNuevo();
  }

  /// El permiso del sistema, cambiado en Ably por un token: (token, vence).
  Future<(String, DateTime)> _tokenNuevo() async {
    final pedido = await api.get('/tiempo-real');
    final nombreClave = aTexto(pedido['keyName']);
    final r = await _cliente.post(
      Uri.https('rest.ably.io', '/keys/${Uri.encodeComponent(nombreClave)}/requestToken'),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
      body: jsonEncode(pedido),
    );
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode != 201 && r.statusCode != 200 || d is! Map || aTexto(d['token']).isEmpty) {
      throw ApiError(r.statusCode, 'Ably no dio el token.');
    }
    final vence = d['expires'] is num
        ? DateTime.fromMillisecondsSinceEpoch((d['expires'] as num).toInt())
        : DateTime.now().add(const Duration(minutes: 50));
    return (aTexto(d['token']), vence);
  }

  void _alEvento(Map<String, dynamic> m) {
    if (m['_evento'] == 'error') {
      // 40142 = token vencido: se reconecta en el acto con otro.
      _tokenVigente = null;
      _conectar();
      return;
    }
    final nombre = aTexto(m['name']);
    if (nombre.isEmpty) return;
    var datos = <String, dynamic>{};
    final crudo = m['data'];
    if (crudo is String) {
      try {
        final d = jsonDecode(crudo);
        if (d is Map<String, dynamic>) datos = d;
      } catch (_) {}
    } else if (crudo is Map<String, dynamic>) {
      datos = crudo;
    }
    if (!_toques.isClosed) _toques.add(Toque(nombre, datos));
  }

  void _alCortarse(int intento) {
    // El aviso de un intento viejo (su conexión ya se dio por perdida) no corta el que vale.
    if (intento != _intento) return;
    _vigilante?.cancel();
    _escucha?.cancel();
    _escucha = null;
    _ponerConectado(false);
    if (!_activo) return;
    _fallos++;
    final espera = Duration(seconds: [2, 4, 8, 15, 30][(_fallos - 1).clamp(0, 4)]);
    _reintento?.cancel();
    _reintento = Timer(espera, _conectar);
  }

  void _ponerConectado(bool v) {
    if (conectado == v) return;
    conectado = v;
    alCambiarEstado?.call();
  }
}
