import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/observaciones.dart';
import '../modelos/util.dart';

/// El estado de «Observaciones / Sugerencias (flujo Jira)» de Mi panel.
/// Soporta tanto la vista clásica (Pendientes | Resueltas) cuando `flujoJira == false`
/// como el flujo Jira completo (Aprobación, Tablero Kanban, Sugerencias, Historial Diario/Semanal/Mensual).
class ObservacionesEstado extends ChangeNotifier {
  ObservacionesEstado(this.api, {DateTime Function()? reloj}) : _reloj = reloj ?? DateTime.now;

  final Api api;
  final DateTime Function() _reloj;

  DatosObservaciones? datos;
  bool cargando = false;
  String? error;

  /// Si es autora de algún tipo (`observaciones/escribir`) o tiene acceso al flujo Jira.
  bool puedeEscribir = false;
  bool _escribirPedido = false;

  Duration desfase = Duration.zero;

  /// La hora del servidor, ahora mismo.
  DateTime get ahora => _reloj().add(desfase);

  // Vista clásica (cuando `flujoJira == false`)
  String vista = 'pendientes';
  String prioridad = '';
  int tipo = 0;
  String q = '';

  // Estado del flujo Jira
  String tabJira = ''; // 'observaciones' | 'aprobacion' | 'tablero' | 'usuarios' | 'historial'
  int seccionId = 0; // 0 = Todas las secciones visibles
  String colTablero = 'por_hacer';
  String faseUsr = 'activas';
  String filtroObsSub = 'todas'; // 'todas' | 'para_mi' | 'depto' | 'enviadas'
  String filtroObsEst = 'abiertas'; // 'abiertas' | 'obs_pendiente' | 'obs_vista' | 'obs_atendida' | 'todas'
  String filtroDev = '';
  int filtroCatId = 0;

  // Historial Diario / Semanal / Mensual
  String histPeriodo = 'semanal';
  String histFecha = '';
  HistorialObservaciones? historial;
  bool cargandoHistorial = false;
  String? errorHistorial;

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
      if (d.flujoJira) {
        puedeEscribir = true;
        _syncSeccion(d);
        _elegirTabInicial(d);
      }
      // Un tipo elegido que ya no tiene ninguna se suelta, o la lista quedaría vacía sin que se entienda por qué.
      if (tipo != 0 && !d.observaciones.any((o) => o.tipoId == tipo)) tipo = 0;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Desliza hacia abajo para intentarlo otra vez.' : e.mensaje;
    } finally {
      cargando = false;
      _avisar();
    }
  }

  void _elegirTabInicial(DatosObservaciones d) {
    if (tabJira.isEmpty) {
      final pendientesDir = d.conteoFase('pendiente_aprobacion') + d.conteoFase('en_revision');
      if (d.puedeAprobar && pendientesDir > 0) {
        tabJira = 'aprobacion';
      } else if (d.puedeVerTablero) {
        tabJira = 'tablero';
      } else if ((d.conteosObservaciones['para_mi_abiertas'] ?? 0) > 0) {
        tabJira = 'observaciones';
      } else {
        tabJira = 'usuarios';
      }
    }
    if (!d.puedeAprobar && tabJira == 'aprobacion') tabJira = d.puedeVerTablero ? 'tablero' : 'usuarios';
    if (!d.puedeVerTablero && tabJira == 'tablero') tabJira = 'usuarios';
  }

  Future<void> _pedirEscribir() async {
    try {
      final d = exigirExito(await api.get('/observaciones/escribir'));
      if (aListaDeMapas(d['tipos']).isNotEmpty || aBool(d['puede_sugerir_general'])) {
        puedeEscribir = true;
      }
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

  void verTabJira(String t) {
    if (tabJira == t) return;
    tabJira = t;
    _avisar();
    if (t == 'historial' && historial == null && !cargandoHistorial) {
      cargarHistorial();
    }
  }

  void _syncSeccion(DatosObservaciones d) {
    if (d.secciones.isEmpty) {
      seccionId = 0;
      return;
    }
    if (!d.veTodasSecciones && d.secciones.length == 1) {
      seccionId = d.secciones.first.id;
    } else if (seccionId > 0 && !d.secciones.any((s) => s.id == seccionId)) {
      seccionId = !d.veTodasSecciones ? d.secciones.first.id : 0;
    }
  }

  void filtrarSeccion(int id) {
    if (seccionId == id) return;
    seccionId = id;
    if (filtroDev.isNotEmpty && filtroDev != 'mias' && filtroDev != 'sin' && datos != null) {
      final validos = datos!.responsablesDeSeccion(id > 0 ? id : null);
      if (!validos.any((p) => '${p.id}' == filtroDev)) {
        filtroDev = '';
      }
    }
    historial = null;
    _avisar();
    if (tabJira == 'historial') {
      cargarHistorial();
    }
  }

  void verColumnaTablero(String col) {
    if (colTablero == col) return;
    colTablero = col;
    _avisar();
  }

  void filtrarFaseUsr(String fase) {
    if (faseUsr == fase) return;
    faseUsr = fase;
    _avisar();
  }

  void filtrarObsSub(String sub) {
    if (filtroObsSub == sub) return;
    filtroObsSub = sub;
    _avisar();
  }

  void filtrarObsEst(String est) {
    if (filtroObsEst == est) return;
    filtroObsEst = est;
    _avisar();
  }

  void filtrarDev(String dev) {
    if (filtroDev == dev) return;
    filtroDev = dev;
    _avisar();
  }

  void filtrarCategoria(int catId) {
    if (filtroCatId == catId) return;
    filtroCatId = catId;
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
    filtroCatId = 0;
    filtroDev = '';
    q = '';
    _avisar();
  }

  // ── Historial Diario / Semanal / Mensual ──

  Future<void> cargarHistorial({String? periodo, String? fecha}) async {
    if (periodo != null) histPeriodo = periodo;
    if (fecha != null) histFecha = fecha;
    cargandoHistorial = true;
    errorHistorial = null;
    _avisar();
    try {
      final qParams = <String, String>{
        'periodo': histPeriodo,
        if (histFecha.isNotEmpty) 'fecha': histFecha,
        if (seccionId > 0) 'seccion_id': '$seccionId',
      };
      final r = exigirExito(await api.get('/mi-panel/observaciones/historial', query: qParams));
      historial = HistorialObservaciones.fromJson(r);
      errorHistorial = null;
    } on ApiError catch (e) {
      errorHistorial = e.sinRed ? '${e.avisoCorto}. Inténtalo otra vez.' : e.mensaje;
    } finally {
      cargandoHistorial = false;
      _avisar();
    }
  }

  /// URL con el período, fecha y sección actuales para descargar el historial en Excel (.xlsx) o PDF (.pdf) con el token.
  Uri urlExportarHistorial({required bool excel}) {
    final h = historial;
    final periodo = h?.periodo ?? histPeriodo;
    final fecha = histFecha.isNotEmpty ? histFecha : (h?.fecha ?? '');
    return Uri.parse('$apiBase/mi-panel/observaciones/historial/${excel ? 'excel' : 'pdf'}').replace(queryParameters: {
      'periodo': periodo,
      if (fecha.isNotEmpty) 'fecha': fecha,
      if (seccionId > 0) 'seccion_id': '$seccionId',
    });
  }

  // ── Acciones del flujo clásico y Jira ──

  void _aplicarDatos(DatosObservaciones d) {
    if (d.ahora != null) desfase = d.ahora!.difference(_reloj());
    datos = d;
    error = null;
    if (d.flujoJira) {
      puedeEscribir = true;
      _syncSeccion(d);
      _elegirTabInicial(d);
    }
    if (tipo != 0 && !d.observaciones.any((o) => o.tipoId == tipo)) tipo = 0;
  }

  Future<String> _trasAccion(Map<String, dynamic> r, String defecto) async {
    historial = null;
    final crudos = r['datos'];
    if (crudos is Map<String, dynamic>) {
      _aplicarDatos(DatosObservaciones.fromJson(crudos));
      _avisar();
    } else if (crudos is Map) {
      _aplicarDatos(DatosObservaciones.fromJson(Map<String, dynamic>.from(crudos)));
      _avisar();
    } else {
      await cargar(silencio: true);
    }
    if (tabJira == 'historial') {
      await cargarHistorial();
    }
    return aTexto(r['msg']).isEmpty ? defecto : aTexto(r['msg']);
  }

  /// Marca una resuelta con su nota. Devuelve el aviso del servidor, o lanza [ApiError] con su motivo.
  Future<String> resolver(int id, String nota) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/resolver', {'nota': nota.trim(), 'con_datos': '1'}));
    return _trasAccion(r, 'Marcada como resuelta.');
  }

  Future<String> reabrir(int id) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/reabrir', {'con_datos': '1'}));
    return _trasAccion(r, 'Reabierta: vuelve a pendientes.');
  }

  Future<String> aprobar(int id, {int? asignadoA, String? prioridadNueva, String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/aprobar', {
      'con_datos': '1',
      if (asignadoA != null && asignadoA > 0) 'asignado_a': '$asignadoA',
      if (prioridadNueva != null && prioridadNueva.isNotEmpty) 'prioridad': prioridadNueva,
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Sugerencia aprobada. Ya está disponible en Hacer.');
  }

  Future<String> rechazar(int id, String motivo) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/rechazar', {'motivo': motivo.trim(), 'con_datos': '1'}));
    return _trasAccion(r, 'Sugerencia rechazada.');
  }

  Future<String> iniciar(int id, {String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/iniciar', {
      'con_datos': '1',
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Tarea iniciada: ahora está En proceso.');
  }

  Future<String> discutir(int id, String nota) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/discutir', {
      'nota': nota.trim(),
      'con_datos': '1',
    }));
    return _trasAccion(r, 'Tarea movida a Discutir.');
  }

  Future<String> pausar(int id, {String motivo = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/pausar', {
      'con_datos': '1',
      if (motivo.trim().isNotEmpty) 'motivo': motivo.trim(),
    }));
    return _trasAccion(r, 'Proceso pausado.');
  }

  Future<String> reanudar(int id, {String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/reanudar', {
      'con_datos': '1',
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Proceso reanudado.');
  }

  Future<String> enviarRevision(int id, {String nota = '', List<File> fotos = const []}) async {
    final Map<String, dynamic> r;
    if (fotos.isEmpty) {
      r = exigirExito(await api.post('/mi-panel/observaciones/$id/revision', {
        'con_datos': '1',
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
      }));
    } else {
      r = exigirExito(await api.enviarConFotos(
        '/mi-panel/observaciones/$id/revision',
        campos: {'con_datos': '1', if (nota.trim().isNotEmpty) 'nota': nota.trim()},
        fotos: fotos.take(4).toList(),
        nombres: [for (var i = 0; i < fotos.take(4).length; i++) 'evidencia-${i + 1}.jpg'],
      ));
    }
    return _trasAccion(r, 'Tarea enviada a En revisión.');
  }

  Future<String> devolverProceso(int id, String nota, {String? destino}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/devolver', {
      'nota': nota.trim(),
      'con_datos': '1',
      if (destino != null && destino.isNotEmpty) 'destino': destino,
    }));
    return _trasAccion(r, 'Tarea devuelta.');
  }

  Future<String> finalizar(int id, {String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/finalizar', {
      'con_datos': '1',
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Tarea aprobada y marcada como Finalizada.');
  }

  Future<String> asignar(int id, int? devId) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/asignar', {
      'con_datos': '1',
      'asignado_a': devId != null && devId > 0 ? '$devId' : '',
    }));
    return _trasAccion(r, devId != null && devId > 0 ? 'Responsable asignado.' : 'Asignación quitada.');
  }

  Future<String> marcarVista(int id) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/vista', {'con_datos': '1'}));
    return _trasAccion(r, 'Observación marcada como vista.');
  }

  Future<String> atenderObservacion(int id, {String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/atender', {
      'con_datos': '1',
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Observación marcada como atendida.');
  }

  Future<String> convertirASolicitud(int id, {required int seccionId, required int categoriaId, String nota = ''}) async {
    final r = exigirExito(await api.post('/mi-panel/observaciones/$id/convertir', {
      'con_datos': '1',
      'seccion_id': '$seccionId',
      'categoria_id': '$categoriaId',
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
    }));
    return _trasAccion(r, 'Convertida en Solicitud.');
  }

  Observacion? porId(int id) =>
      datos?.observaciones.where((o) => o.id == id).firstOrNull ?? historial?.tareas.where((o) => o.id == id).firstOrNull;
}
