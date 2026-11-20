import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/observaciones.dart';
import '../modelos/util.dart';

/// El estado de «Observaciones» de Mi panel (app 0.9.45): lo que mandó el servidor (`mi-panel/observaciones`), la vista
/// (Pendientes | Resueltas), los filtros y lo que se hace con una (resolver, reabrir). Escribir una nueva es la pantalla
/// de siempre (`ObservacionNuevaPantalla`), y aquí solo se mira si la persona es autora de algún tipo para ofrecerla.
class ObservacionesEstado extends ChangeNotifier {
  ObservacionesEstado(this.api, {DateTime Function()? reloj}) : _reloj = reloj ?? DateTime.now;

  final Api api;
  final DateTime Function() _reloj;

  DatosObservaciones? datos;
  bool cargando = false;
  String? error;

  /// Si es autora de algún tipo (`observaciones/escribir`): sin ninguno no se ofrece «Nueva observación».
  bool puedeEscribir = false;
  bool _escribirPedido = false;

  Duration desfase = Duration.zero;

  /// La hora del servidor, ahora mismo.
  DateTime get ahora => _reloj().add(desfase);

  String vista = 'pendientes';
  String prioridad = '';
  int tipo = 0;
  String q = '';

  bool _vivo = true;

  @override
  void dispose() {
    _vivo = false;
    super.dispose();
  }

  void _avisar() {
    if (_vivo) notifyListeners();
  }

  Future<void> cargar({bool silencio = false}) async {
    if (!silencio) {
      cargando = true;
      _avisar();
    }
    if (!_escribirPedido) {
      _escribirPedido = true;
      _pedirEscribir();
    }
    try {
      final d = DatosObservaciones.fromJson(exigirExito(await api.get('/mi-panel/observaciones')));
      if (d.ahora != null) desfase = d.ahora!.difference(_reloj());
      datos = d;
      error = null;
      // Un tipo elegido que ya no tiene ninguna se suelta, o la lista quedaría vacía sin que se entienda por qué.
      if (tipo != 0 && !d.observaciones.any((o) => o.tipoId == tipo)) tipo = 0;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Desliza hacia abajo para intentarlo otra vez.' : e.mensaje;
    } finally {
      cargando = false;
      _avisar();
    }
  }

  Future<void> _pedirEscribir() async {
    try {
      final d = exigirExito(await api.get('/observaciones/escribir'));
      puedeEscribir = aListaDeMapas(d['tipos']).isNotEmpty;
    } on ApiError {
      _escribirPedido = false; // se vuelve a mirar en la próxima carga
    }
    _avisar();
  }

  void verVista(String v) {
    if (vista == v) return;
    vista = v;
    prioridad = '';
    _avisar();
  }

  void filtrarPrioridad(String p) {
    prioridad = prioridad == p ? '' : p;
    _avisar();
  }

  void filtrarTipo(int t) {
    tipo = t;
    _avisar();
  }

  void buscar(String texto) {
    q = texto;
    _avisar();
  }

  void limpiarFiltros() {
    prioridad = '';
    tipo = 0;
    q = '';
    _avisar();
  }

  /// Marca una resuelta con su nota. Devuelve el aviso del servidor, o lanza [ApiError] con su motivo.
  Future<String> resolver(int id, String nota) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/resolver', {'nota': nota.trim()}));
    await cargar(silencio: true);
    return aTexto(r['msg']).isEmpty ? 'Marcada como resuelta.' : aTexto(r['msg']);
  }

  Future<String> reabrir(int id) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/reabrir'));
    await cargar(silencio: true);
    return aTexto(r['msg']).isEmpty ? 'Reabierta: vuelve a pendientes.' : aTexto(r['msg']);
  }

  Observacion? porId(int id) => datos?.observaciones.where((o) => o.id == id).firstOrNull;
}
