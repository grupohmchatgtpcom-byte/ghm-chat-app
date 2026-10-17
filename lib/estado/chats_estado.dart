import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/api.dart';
import '../api/tiempo_real.dart';
import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import 'conversacion_estado.dart';

/// La lista de chats y el SONDEO, como en la web (`ajax/poll`): una sola
/// petición trae lo que cambió en la lista y los mensajes nuevos del chat
/// abierto. El servidor responde `sin_cambios` cuando nada cambió desde el
/// último `hash`: es la respuesta del 95 % de las veces, y pesa casi nada.
///
/// Con el tiempo real (Ably) conectado, un toque del timbre sondea AL
/// INSTANTE y el sondeo fijo se espacia; sin él, se sondea cada 4-8 s. Con la
/// app en segundo plano no se sondea ni se escucha.
class ChatsEstado extends ChangeNotifier with WidgetsBindingObserver {
  ChatsEstado(this.api, {Map<String, dynamic>? tiempoReal, this.observarCicloDeVida = true}) {
    if (observarCicloDeVida) {
      WidgetsBinding.instance.addObserver(this);
    }
    final canal = aTexto(tiempoReal?['canal']);
    if (canal.isNotEmpty) {
      _tr = TiempoReal(api, canal: canal)
        ..alCambiarEstado = () {
          _programar();
          _avisar();
        };
      _toques = _tr!.toques.listen(_alToque);
    }
  }

  final Api api;
  final bool observarCicloDeVida;

  List<Conversacion> conversaciones = [];
  int totalNoLeidos = 0;
  Set<int> enLinea = {};
  bool cargando = true;

  /// El último error del sondeo («Sin conexión»…), o null si va bien.
  String? error;

  /// El chat abierto: el sondeo le trae sus mensajes nuevos.
  ConversacionEstado? abierta;

  TiempoReal? _tr;
  StreamSubscription<Toque>? _toques;
  final Map<int, (String, DateTime)> _escribiendo = {};
  Timer? _limpiarEscribiendo;

  String _hash = '';
  Timer? _timer;
  bool _sondeando = false;
  bool _otroSondeo = false;
  bool _enPrimerPlano = true;
  bool _cerrado = false;

  bool get tiempoRealConectado => _tr?.conectado ?? false;

  Duration get intervalo {
    if (tiempoRealConectado) {
      // El timbre avisa al instante; el sondeo queda de respaldo.
      return abierta != null ? const Duration(seconds: 15) : const Duration(seconds: 25);
    }
    return abierta != null ? const Duration(seconds: 4) : const Duration(seconds: 8);
  }

  /// «Ana está escribiendo…» en ese chat, o null.
  String? escribiendoEn(int conv) {
    final e = _escribiendo[conv];
    if (e == null || DateTime.now().isAfter(e.$2)) return null;
    return e.$1;
  }

  Future<void> cargar() async {
    try {
      final r = await api.get('/ajax/conversaciones');
      conversaciones = _lista(r['conversaciones']);
      totalNoLeidos = conversaciones.fold(0, (a, c) => a + c.noLeidos);
      error = null;
    } on ApiError catch (e) {
      error = e.sinRed ? 'Sin conexión' : e.mensaje;
    }
    cargando = false;
    _avisar();
    _programar();
    _tr?.arrancar();
  }

  Future<void> sondear() async {
    if (_cerrado) return;
    if (_sondeando) {
      // Un toque mientras se sondeaba: otra vuelta en cuanto termine.
      _otroSondeo = true;
      return;
    }
    _sondeando = true;
    _timer?.cancel();
    final a = abierta;
    try {
      final r = await api.get('/ajax/poll', query: {
        'vis': '1',
        if (_hash.isNotEmpty) 'hash': _hash,
        if (a != null) 'conv': '${a.id}',
        if (a != null) 'desde': '${a.ultimoIdServidor}',
        if (a != null) 'leido': '${a.maxLeidoId}',
      });
      _hash = aTexto(r['hash']);
      final presencia = aMapa(r['presencia']);
      if (presencia['en_linea'] is List) {
        enLinea = (presencia['en_linea'] as List).map(aInt).toSet();
      }
      if (a != null && identical(a, abierta) && aInt(r['conversacion_id']) == a.id) {
        a.alSondear(r);
      }
      if (r['sin_cambios'] != true && r['conversaciones'] is List) {
        conversaciones = _lista(r['conversaciones']);
        totalNoLeidos = aInt(r['total_no_leidos']);
      }
      error = null;
    } on ApiError catch (e) {
      error = e.sinRed ? 'Sin conexión' : e.mensaje;
    } finally {
      _sondeando = false;
      _avisar();
      if (_otroSondeo) {
        _otroSondeo = false;
        scheduleMicrotask(sondear);
      } else {
        _programar();
      }
    }
  }

  /// Al abrir un chat: pasa a ser el del sondeo.
  void abrir(ConversacionEstado c) {
    abierta = c;
    _programar();
  }

  void cerrar(ConversacionEstado c) {
    if (identical(abierta, c)) {
      abierta = null;
    }
    // Lo leído en el chat se ve ya en la lista.
    sondear();
  }

  void _alToque(Toque t) {
    switch (t.evento) {
      case 'chat':
        sondear();
        // En el chat abierto, además, lo que el sondeo no trae: reacciones,
        // fijados y borrados de los demás en mensajes ya pintados.
        if (abierta != null && abierta!.id == t.conv) {
          abierta!.refrescarRecientes();
        }
      case 'escribiendo':
        final nombre = aTexto(t.datos['n']).trim();
        if (t.conv > 0 && nombre.isNotEmpty) {
          _escribiendo[t.conv] = (nombre, DateTime.now().add(const Duration(seconds: 6)));
          _avisar();
          _limpiarEscribiendo?.cancel();
          _limpiarEscribiendo = Timer(const Duration(seconds: 6, milliseconds: 200), _avisar);
        }
    }
  }

  void _programar() {
    _timer?.cancel();
    if (!_enPrimerPlano || _cerrado) return;
    _timer = Timer(intervalo, sondear);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _enPrimerPlano = state == AppLifecycleState.resumed;
    if (_enPrimerPlano) {
      _tr?.arrancar();
      sondear();
    } else {
      _timer?.cancel();
      _tr?.parar();
    }
  }

  List<Conversacion> _lista(dynamic v) => aListaDeMapas(v).map(Conversacion.fromJson).toList();

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _timer?.cancel();
    _limpiarEscribiendo?.cancel();
    _toques?.cancel();
    _tr?.cerrar();
    if (observarCicloDeVida) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
