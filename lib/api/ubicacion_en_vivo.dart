import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../modelos/util.dart';
import '../ui/fechas.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'ubicador.dart';

/// Una ubicación en tiempo real que ESTE teléfono está compartiendo.
class Compartida {
  Compartida({required this.conv, required this.mensajeId, required this.hasta, required this.chat});

  factory Compartida.fromJson(Map<String, dynamic> j) =>
      Compartida(conv: aInt(j['conv']), mensajeId: aInt(j['mensaje']), hasta: aFecha(j['hasta']) ?? DateTime(2000), chat: aTexto(j['chat']));

  final int conv;
  final int mensajeId;
  final DateTime hasta;

  /// El nombre del chat, para el aviso fijo.
  final String chat;

  Map<String, dynamic> toJson() => {'conv': conv, 'mensaje': mensajeId, 'hasta': hasta.toIso8601String(), 'chat': chat};
}

/// Lo que contestó «Detener»: el contenido nuevo del mensaje (ya detenida) o por qué no se pudo.
typedef ResultadoDetener = ({String? contenido, String? error});

/// La ubicación en tiempo real (14 nov 2026, como Telegram): tras mandarla, el teléfono manda por dónde va
/// (`POST ajax/ubicacion`, `accion=mover`) como mucho cada 15 s si se movió 25 m o más, y cada 2 min si está quieto (lo
/// mismo que `RastreoDeRuta`), con el aviso fijo de Android «Compartiendo tu ubicación en …, hasta 3:45 p. m.»: así sigue
/// con la pantalla apagada. Para al llegar a `hasta`, al tocar «Detener» (`accion=detener`) o cuando el servidor contesta
/// que ya terminó. Lo que se está compartiendo se guarda en el teléfono: si la app se cierra y se vuelve a abrir antes de
/// `hasta`, sigue ([retomar]).
class CompartirUbicacion extends ChangeNotifier {
  CompartirUbicacion({Ubicador? ubicador, DateTime Function()? reloj})
      : _ubicador = ubicador,
        _reloj = reloj ?? DateTime.now;

  static CompartirUbicacion instancia = CompartirUbicacion();

  static const cadaCuanto = Duration(seconds: 15);
  static const movimiento = 25.0;
  static const quieto = Duration(minutes: 2);

  final Ubicador? _ubicador;
  final DateTime Function() _reloj;
  Ubicador get ubicador => _ubicador ?? Ubicador.instancia;

  Api? _api;
  AlmacenLocal? _local;
  int _miId = 0;
  final List<Compartida> _activas = [];

  /// Lo último que contestó el servidor de cada mensaje (la burbuja propia se pinta con eso sin esperar al sondeo).
  final Map<int, String> _contenidos = {};

  StreamSubscription<Posicion>? _gps;
  Timer? _revision;
  Posicion? _ultima;
  Posicion? _enviada;
  DateTime? _envio;
  bool _cerrado = false;

  List<Compartida> get activas => List.unmodifiable(_activas);
  bool compartiendo(int mensajeId) => _activas.any((c) => c.mensajeId == mensajeId);

  /// El contenido más nuevo que contestó el servidor para ese mensaje (null si no hay).
  String? contenidoDe(int mensajeId) => _contenidos[mensajeId];

  String get _clave => 'u${_miId}_ubicacion_en_vivo';

  /// Al abrir la app: lo que se estaba compartiendo y todavía no vence, sigue. También al cambiar de cuenta (el Admin
  /// dentro de otra): lo de la cuenta anterior se para aquí sin tocar lo guardado (su token ya no es el de la sesión), y
  /// sigue al volver a ella.
  Future<void> retomar(Api api, {AlmacenLocal? local, required int miId}) async {
    if (miId != _miId && _activas.isNotEmpty) {
      _activas.clear();
      await _apagar();
      if (!_cerrado) notifyListeners();
    }
    _api = api;
    _local = local;
    _miId = miId;
    final crudo = await local?.leer(_clave);
    if (crudo == null || crudo.isEmpty) return;
    try {
      final d = jsonDecode(crudo);
      if (d is! List) return;
      final ahora = _reloj();
      for (final c in d.whereType<Map<String, dynamic>>().map(Compartida.fromJson)) {
        if (c.mensajeId > 0 && c.hasta.isAfter(ahora) && !compartiendo(c.mensajeId)) _activas.add(c);
      }
    } catch (_) {
      return;
    }
    await _guardar();
    if (_activas.isNotEmpty) {
      await _encender(reiniciar: true);
      notifyListeners();
    }
  }

  /// Empieza a mover el mensaje [mensajeId] (ya mandado). [desde]: el punto que ya llevó el mensaje (el siguiente sale a
  /// los 15 s, o antes de 2 min si no se mueve).
  Future<void> empezar({
    required Api api,
    AlmacenLocal? local,
    required int miId,
    required int conv,
    required int mensajeId,
    required DateTime hasta,
    required String chat,
    Posicion? desde,
  }) async {
    _api = api;
    _local = local ?? _local;
    _miId = miId;
    _activas
      ..removeWhere((c) => c.mensajeId == mensajeId)
      ..add(Compartida(conv: conv, mensajeId: mensajeId, hasta: hasta, chat: chat));
    if (desde != null) {
      _enviada = desde;
      _ultima ??= desde;
      _envio = _reloj();
    }
    await _guardar();
    await _encender(reiniciar: true);
    notifyListeners();
  }

  /// «Detener» de la burbuja. Se manda aunque este teléfono ya no la tenga en su lista (se reinstaló la app, o venció
  /// aquí antes que allá): quien manda es el servidor.
  Future<ResultadoDetener> detener(int mensajeId, {Api? api}) async {
    final a = api ?? _api;
    if (a == null) return (contenido: null, error: 'No se pudo detener: vuelve a abrir el chat.');
    try {
      final r = await a.post('/ajax/ubicacion', {'accion': 'detener', 'id': '$mensajeId'});
      final contenido = aMapa(r['mensaje'])['contenido'];
      if (contenido != null) _contenidos[mensajeId] = aTexto(contenido);
      await _quitar(mensajeId);
      return (contenido: contenido == null ? null : aTexto(contenido), error: null);
    } on ApiError catch (e) {
      if (_terminada(e)) {
        await _quitar(mensajeId);
        return (contenido: null, error: null);
      }
      return (contenido: null, error: e.sinRed ? '${e.avisoCorto}: no se pudo detener. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  /// El servidor dice que ya no se puede mover: terminó (409), no es mía (403), ya no existe (404) o la sesión se perdió.
  static bool _terminada(ApiError e) =>
      e.status == 409 || e.status == 403 || e.status == 404 || e.sesionPerdida || aBool(e.cuerpo?['terminada']);

  void _alMoverse(Posicion p) {
    _ultima = p;
    _quizaMandar();
  }

  /// Como mucho cada 15 s, y solo si se movió 25 m o más; quieto, cada 2 min (lo llama también el repaso de cada 30 s,
  /// por si el GPS no manda nada estando parado).
  void _quizaMandar() {
    final p = _ultima;
    if (p == null || _activas.isEmpty || _cerrado) return;
    final ahora = _reloj();
    final desde = _envio;
    if (desde != null) {
      final pasado = ahora.difference(desde);
      if (pasado < cadaCuanto) return;
      final antes = _enviada;
      final semovio = antes == null || p.metrosHasta(antes) >= movimiento;
      if (!semovio && pasado < quieto) return;
    }
    _envio = ahora;
    _enviada = p;
    for (final c in List.of(_activas)) {
      unawaited(_mover(c, p));
    }
  }

  Future<void> _mover(Compartida c, Posicion p) async {
    final api = _api;
    if (api == null) return;
    try {
      final r = await api.post('/ajax/ubicacion', {
        'accion': 'mover',
        'id': '${c.mensajeId}',
        'lat': p.lat.toStringAsFixed(7),
        'lng': p.lng.toStringAsFixed(7),
        'precision': p.precision.toStringAsFixed(1),
        if (p.rumbo != null) 'rumbo': p.rumbo!.toStringAsFixed(0),
      });
      if (r['ok'] == false && aBool(r['terminada'])) {
        await _quitar(c.mensajeId);
        return;
      }
      final contenido = aMapa(r['mensaje'])['contenido'];
      if (contenido != null) {
        _contenidos[c.mensajeId] = aTexto(contenido);
        if (!_cerrado) notifyListeners();
      }
    } on ApiError catch (e) {
      // Sin red, con el siguiente punto; terminada, se deja de mandar.
      if (_terminada(e)) await _quitar(c.mensajeId);
    }
  }

  Future<void> _quitar(int mensajeId) async {
    final antes = _activas.length;
    _activas.removeWhere((c) => c.mensajeId == mensajeId);
    if (_activas.length == antes) return;
    await _guardar();
    // El aviso fijo dice cuántos chats y hasta cuándo: se rehace (o se quita si ya no queda ninguno).
    await _encender(reiniciar: true);
    if (!_cerrado) notifyListeners();
  }

  /// Lo vencido se quita solo (sin avisar al servidor: allí también venció).
  bool _limpiarVencidas() {
    final ahora = _reloj();
    final antes = _activas.length;
    _activas.removeWhere((c) => !c.hasta.isAfter(ahora));
    return _activas.length != antes;
  }

  /// De una en una: dos que terminan a la vez (dos chats con su 409) no deben dejar dos escuchas del GPS, una huérfana.
  Future<void> _filaGps = Future.value();

  Future<void> _encender({bool reiniciar = false}) => _filaGps = _filaGps.then((_) => _encenderYa(reiniciar: reiniciar)).catchError((Object _) {});

  Future<void> _encenderYa({required bool reiniciar}) async {
    if (_limpiarVencidas()) await _guardar();
    if (_activas.isEmpty || _cerrado) {
      await _apagar();
      return;
    }
    if (_gps != null && !reiniciar) return;
    await _gps?.cancel();
    _gps = null;
    final permiso = await ubicador.permiso(pedir: false);
    // Mientras se preguntaba pudo terminar todo (o cerrarse).
    if (_activas.isEmpty || _cerrado) {
      await _apagar();
      return;
    }
    if (permiso != PermisoUbicacion.concedido) {
      // Sin permiso o con el GPS apagado no hay qué mandar: el servidor la da por vencida en su `hasta`.
      _revision ??= Timer.periodic(const Duration(seconds: 30), (_) => _repasar());
      return;
    }
    _gps = ubicador.seguir(aviso: AvisoFijo(titulo: 'Ubicación en tiempo real', texto: textoDelAviso)).listen(_alMoverse, onError: (Object _) {});
    _revision ??= Timer.periodic(const Duration(seconds: 30), (_) => _repasar());
  }

  /// Cada 30 s: lo vencido se quita, y si está quieto y no llega nada del GPS, se manda el último punto cada 2 min.
  Future<void> _repasar() async {
    if (_limpiarVencidas()) {
      await _guardar();
      await _encender(reiniciar: true);
      if (!_cerrado) notifyListeners();
      return;
    }
    _quizaMandar();
  }

  /// «Compartiendo tu ubicación en Ana Pérez, hasta 3:45 p. m.»; con varios chats, cuántos y el último `hasta`. (Sin
  /// punto al final: la hora ya termina en «m.».)
  String get textoDelAviso {
    if (_activas.isEmpty) return '';
    final hasta = _activas.map((c) => c.hasta).reduce((a, b) => a.isAfter(b) ? a : b);
    final donde = _activas.length == 1 ? (_activas.first.chat.isEmpty ? 'el chat' : _activas.first.chat) : '${_activas.length} chats';
    return 'Compartiendo tu ubicación en $donde, hasta ${horaCorta(hasta)}';
  }

  Future<void> _apagar() async {
    await _gps?.cancel();
    _gps = null;
    _revision?.cancel();
    _revision = null;
    _ultima = null;
    _enviada = null;
    _envio = null;
  }

  Future<void> _guardar() async {
    await _local?.guardar(_clave, jsonEncode(_activas.map((c) => c.toJson()).toList()));
  }

  @override
  void dispose() {
    _cerrado = true;
    _gps?.cancel();
    _revision?.cancel();
    super.dispose();
  }
}
