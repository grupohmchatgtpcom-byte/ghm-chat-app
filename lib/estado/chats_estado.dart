import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/api.dart';
import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import 'conversacion_estado.dart';

/// La lista de chats y el SONDEO, como en la web (`ajax/poll`): una sola
/// petición cada pocos segundos trae lo que cambió en la lista y los mensajes
/// nuevos del chat abierto. Con la app en segundo plano no se sondea.
///
/// El servidor responde `sin_cambios` cuando nada cambió desde el último
/// `hash`: es la respuesta del 95 % de las veces, y pesa casi nada.
class ChatsEstado extends ChangeNotifier with WidgetsBindingObserver {
  ChatsEstado(this.api, {this.observarCicloDeVida = true}) {
    if (observarCicloDeVida) {
      WidgetsBinding.instance.addObserver(this);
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

  String _hash = '';
  Timer? _timer;
  bool _sondeando = false;
  bool _enPrimerPlano = true;
  bool _cerrado = false;

  /// Con un chat abierto se sondea más seguido, como la web (3,5 s activo).
  Duration get intervalo => abierta != null ? const Duration(seconds: 4) : const Duration(seconds: 8);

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
  }

  Future<void> sondear() async {
    if (_sondeando || _cerrado) return;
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
      _programar();
    }
  }

  /// Al abrir un chat: pasa a ser el del sondeo y se sondea ya.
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

  void _programar() {
    _timer?.cancel();
    if (!_enPrimerPlano || _cerrado) return;
    _timer = Timer(intervalo, sondear);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _enPrimerPlano = state == AppLifecycleState.resumed;
    if (_enPrimerPlano) {
      sondear();
    } else {
      _timer?.cancel();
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
    if (observarCicloDeVida) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
