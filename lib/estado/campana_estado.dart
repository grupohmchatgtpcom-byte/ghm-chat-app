import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/api.dart';
import '../modelos/notificacion.dart';
import '../modelos/util.dart';

/// La campana de notificaciones (app 0.9.7, 28 oct 2026): la bandeja del usuario, la MISMA de la campana del chat web
/// (`cargarCampana`, `NotificacionController::paraElChat`), con el token.
///
/// Aquí no se filtra por rol, como en la web: los avisos ya llegan filtrados por quien los manda
/// (`FlujoNotification::aPermiso`, `aPermisoEnUbicacion`, `aUsuario`). Se pide al abrir la app, al volver a ella, al abrir
/// la lista y cada 2 minutos mientras la app se ve y la lista no está abierta (la web, igual: es lo pendiente, no un
/// mensaje, y no hace falta mirarlo más seguido; con la lista abierta, un repaso la movería bajo el dedo).
class CampanaEstado extends ChangeNotifier with WidgetsBindingObserver {
  CampanaEstado(this.api, {this.observarCicloDeVida = true}) {
    if (observarCicloDeVida) WidgetsBinding.instance.addObserver(this);
  }

  final Api api;
  final bool observarCicloDeVida;

  /// Cada 5 min (9 nov 2026; antes 2), y solo con la app a la vista: el servidor se cayó con el ruido de los repasos.
  static const cadaCuanto = Duration(minutes: 5);

  /// Las últimas 40, leídas o no, la más nueva primero.
  List<Notificacion> items = const [];
  int noLeidas = 0;

  /// Ya llegó la bandeja al menos una vez.
  bool cargada = false;
  bool cargando = false;

  /// El último fallo al pedirla («Sin conexión.»…), o null si fue bien.
  String? error;

  /// La lista está en pantalla.
  bool abierta = false;

  Timer? _timer;
  Future<void>? _enCurso;
  bool _enPrimerPlano = true;
  bool _cerrado = false;

  /// Pide la bandeja y deja puesto el repaso de cada 2 minutos.
  void arrancar() {
    cargar();
    _programar();
  }

  /// Pide la bandeja. Si ya se está pidiendo, espera a esa (deslizar para recargar no lanza otra).
  Future<void> cargar() => _enCurso ??= _cargar().whenComplete(() => _enCurso = null);

  Future<void> _cargar() async {
    if (_cerrado) return;
    cargando = true;
    _avisar();
    try {
      final r = exigirExito(await api.get('/notificaciones'));
      items = aListaDeMapas(r['items']).map(Notificacion.fromJson).toList();
      noLeidas = aInt(r['no_leidas']);
      cargada = true;
      error = null;
    } on ApiError catch (e) {
      // Lo que ya había se queda: la lista sigue sirviendo y el siguiente repaso lo intenta.
      error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje;
    } finally {
      cargando = false;
      _avisar();
    }
  }

  /// Al tocar un aviso: queda leído aquí al instante y se le dice al servidor. Que no se pueda marcar no impide ir a
  /// donde lleva (la web, `abrirNotificacion`); el siguiente repaso dice cómo quedó de verdad.
  Future<void> marcarLeida(Notificacion n) async {
    if (n.leida) return;
    n.leida = true;
    noLeidas = noLeidas > 0 ? noLeidas - 1 : 0;
    _avisar();
    try {
      await api.post('/notificaciones/${Uri.encodeComponent(n.id)}/leer');
    } on ApiError {
      // Sin red: se queda marcada aquí.
    }
  }

  /// «Marcar todas como leídas» (`NotificacionController::leerTodas`, el de la pantalla «Ver todas» del sistema). Se
  /// marcan aquí cuando el servidor dice que sí: no se enseña «todo leído» si no lo está. Null si salió bien; si no, el
  /// motivo.
  Future<String?> marcarTodas() async {
    try {
      exigirExito(await api.post('/notificaciones/leer-todas'));
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}: no se marcaron.' : e.mensaje;
    }
    for (final n in items) {
      n.leida = true;
    }
    noLeidas = 0;
    _avisar();
    return null;
  }

  void _programar() {
    _timer?.cancel();
    if (!_enPrimerPlano || _cerrado) return;
    _timer = Timer.periodic(cadaCuanto, (_) {
      if (!abierta) cargar();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        // Al volver de otra app (no de bajar la cortina de avisos, que solo la deja «inactiva»): lo que llegó mientras.
        final volvio = !_enPrimerPlano;
        _enPrimerPlano = true;
        if (volvio) arrancar();
      case AppLifecycleState.inactive:
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _enPrimerPlano = false;
        _timer?.cancel();
    }
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _timer?.cancel();
    if (observarCicloDeVida) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
