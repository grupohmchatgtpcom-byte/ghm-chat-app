import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Mi planificación» y «Panel del equipo» (fase 6, 22 oct 2026): la pantalla `planificacion/chat.blade.php` contra
// los MISMOS métodos de `PlanificacionController`, con el token. Lo que no perdona el servidor:
// - los `usuario_id` son de `sigeh_usuarios` (el `yo.id` del inicio o los de los miembros del equipo), nunca de `users`:
//   uno que no casa enseña en silencio el tablero propio o crea la tarea para uno mismo;
// - editar BORRA lo que no se manda (la descripción, la fecha): siempre van los valores de ahora;
// - nada es idempotente: completar dos veces cobra otra vez el retraso, posponer cuesta 10 puntos cada vez, fijar
//   alterna y crear duplica. Mientras se envía no se toca nada, y nada se reintenta solo.

/// «2026-10-22» de una fecha (sin hora ni zona: el servidor las quiere así).
String ymdPlan(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

/// La fecha de un `Y-m-d`, a mediodía UTC: sumar días no se tuerce con el cambio de hora.
DateTime? fechaPlan(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd);
  return m == null ? null : DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!), 12);
}

class PlanificacionEstado extends ChangeNotifier {
  PlanificacionEstado(this.api);

  final Api api;

  Map<String, dynamic>? inicio;
  Map<String, dynamic>? datos;
  Map<String, dynamic>? equipo;
  String? error;
  bool cargando = false;
  bool enviando = false;

  /// `hoy`, `semana` o `mes` (el de entrada, como la web).
  String modo = 'mes';

  /// `mi` o `equipo`.
  String vista = 'mi';

  /// El día que se mira: el de «Hoy», cualquier día de la semana o del mes.
  DateTime foco = DateTime.utc(2000, 1, 1, 12);
  String q = '';

  /// A quién se mira (su id de SIGEH); null, uno mismo.
  int? usuarioId;
  String nombreViendo = '';

  int _pedido = 0;
  bool _cerrado = false;

  String get hoy => aTexto(datos?['hoy']).isNotEmpty ? aTexto(datos?['hoy']) : aTexto(inicio?['hoy']);
  DateTime get hoyFecha => fechaPlan(hoy) ?? DateTime.now().toUtc();
  bool puede(String accion) => aBool(aMapa(inicio?['puede'])[accion]);
  bool get coordina => aBool(inicio?['coordina']);

  /// Los ritmos a los que puede repetirse un tema, clave y nombre (`Recurrencia::TIPOS`).
  Map<String, String> get recurrencias => aMapa(inicio?['recurrencias']).map((k, v) => MapEntry(k, aTexto(v)));

  Map<String, dynamic> get yo => aMapa(inicio?['yo']);
  bool get viendoAOtro => usuarioId != null && usuarioId != aInt(yo['id']);
  String get periodo => '${foco.year}-${'${foco.month}'.padLeft(2, '0')}';

  DateTime get lunes => foco.subtract(Duration(days: foco.weekday - 1));

  Future<void> iniciar({bool equipoPrimero = false}) async {
    cargando = true;
    error = null;
    _avisar();
    try {
      inicio = exigirExito(await api.get('/planificacion/chat/inicio', query: {if (equipoPrimero) 'vista': 'equipo'}));
      vista = aTexto(inicio!['vista']) == 'equipo' ? 'equipo' : 'mi';
      foco = fechaPlan(aTexto(inicio!['hoy'])) ?? foco;
      await cargar();
    } on ApiError catch (e) {
      error = e.status == 403 ? 'Tu rol no tiene la planificación.' : (e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      cargando = false;
      _avisar();
    }
  }

  /// La consulta de cada pestaña, como `rango()` de la web.
  Map<String, String> get _consulta {
    final base = <String, String>{if (q.trim().isNotEmpty) 'q': q.trim(), if (usuarioId != null) 'usuario_id': '$usuarioId'};
    if (modo == 'hoy') return {...base, 'vista': 'diaria', 'fecha_desde': ymdPlan(foco), 'fecha_hasta': ymdPlan(foco)};
    if (modo == 'semana') {
      return {...base, 'vista': 'diaria', 'fecha_desde': ymdPlan(lunes), 'fecha_hasta': ymdPlan(lunes.add(const Duration(days: 6)))};
    }
    return {...base, 'vista': 'mensual', 'periodo': periodo};
  }

  Future<void> cargar() async {
    final mio = ++_pedido;
    cargando = true;
    _avisar();
    try {
      if (vista == 'equipo') {
        final r = exigirExito(await api.get('/planificacion/chat/equipo', query: {'periodo': periodo}));
        if (mio != _pedido) return;
        equipo = r;
      } else {
        final r = exigirExito(await api.get('/planificacion/chat/datos', query: _consulta));
        if (mio != _pedido) return;
        datos = r;
      }
      error = null;
    } on ApiError catch (e) {
      if (mio != _pedido) return;
      error = e.sinRed ? '${e.avisoCorto}: lo que ves es de antes.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  void ponerModo(String m) {
    modo = m;
    cargar();
  }

  void ponerVista(String v) {
    vista = v;
    if (v == 'equipo') {
      usuarioId = null;
      nombreViendo = '';
      modo = 'mes';
    }
    cargar();
  }

  void verA(int id, String nombre) {
    usuarioId = id;
    nombreViendo = nombre;
    vista = 'mi';
    cargar();
  }

  void buscar(String texto) {
    q = texto;
    cargar();
  }

  /// ‹ › : un día en «Hoy», una semana en «Semana», un mes en «Mes» y en el equipo.
  void mover(int paso) {
    if (vista == 'mi' && modo == 'hoy') {
      foco = foco.add(Duration(days: paso));
    } else if (vista == 'mi' && modo == 'semana') {
      foco = foco.add(Duration(days: 7 * paso));
    } else {
      final m = foco.month - 1 + paso;
      foco = DateTime.utc(foco.year + (m < 0 ? -1 : m ~/ 12), (m % 12) + 1, 1, 12);
    }
    cargar();
  }

  void irAHoy() {
    foco = hoyFecha;
    cargar();
  }

  // ── Escrituras ──

  /// Manda y devuelve el texto del servidor; un fallo del negocio (`success: 0`) llega como [ApiError].
  Future<String> _escribir(String ruta, [Map<String, String> campos = const {}]) async {
    if (enviando) throw ApiError(0, 'Espera a que termine lo anterior.');
    enviando = true;
    _avisar();
    try {
      final r = exigirExito(await api.post('/planificacion/$ruta', campos));
      return aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']);
    } finally {
      enviando = false;
      _avisar();
    }
  }

  Map<String, String> get _para => viendoAOtro ? {'usuario_id': '$usuarioId'} : const {};

  Future<String> crearTareaDelDia(String descripcion, String fecha) => _escribir('dia', {'descripcion': descripcion, 'fecha_limite': fecha, ..._para});

  /// [repite]: la clave del ritmo, o `ninguna`. Sus tareas se repiten a ese ritmo y salen solas.
  Future<String> crearTema(String titulo, String detalle, String repite) =>
      _escribir('tareas', {'titulo': titulo, if (detalle.isNotEmpty) 'descripcion': detalle, 'periodo': periodo, 'recurrencia': repite, ..._para});

  /// Sin fecha ni ritmo: la tarea suelta nace sin fecha, y en un tema que se repite el servidor pone el suyo y empieza hoy.
  Future<String> crearSubtarea(int tema, String descripcion) => _escribir('tareas/$tema/subtareas', {'descripcion': descripcion});

  Future<String> estadoSubtarea(int id, String estado) => _escribir('subtareas/$id/estado', {'estado': estado});
  Future<String> estadoTema(int id, String estado) => _escribir('tareas/$id/estado', {'estado': estado});
  Future<String> fijar(int id) => _escribir('tareas/$id/fijar');

  Future<String> posponerSubtarea(int id, String fecha, String motivo) =>
      _escribir('subtareas/$id/posponer', {'fecha_nueva': fecha, if (motivo.isNotEmpty) 'motivo': motivo});

  Future<String> posponerTema(int id, String fecha, String motivo) =>
      _escribir('tareas/$id/posponer', {'fecha_nueva': fecha, if (motivo.isNotEmpty) 'motivo': motivo});

  Future<String> comentarSubtarea(int id, String texto) => _escribir('subtareas/$id/observaciones', {'texto': texto});
  Future<String> comentarTema(int id, String texto) => _escribir('tareas/$id/observaciones', {'texto': texto});

  /// Lo que no se manda se borra: van siempre la descripción, la fecha y la prioridad de ahora.
  Future<String> editarSubtarea(Map<String, dynamic> s, String descripcion, String fecha) => _escribir('subtareas/${aInt(s['id'])}', {
        '_method': 'PUT',
        'descripcion': descripcion,
        if (fecha.isNotEmpty) 'fecha_limite': fecha,
        'prioridad': aTexto(s['prioridad']).isEmpty ? 'media' : aTexto(s['prioridad']),
      });

  Future<String> editarTema(Map<String, dynamic> t, String titulo, String detalle, String fecha) => _escribir('tareas/${aInt(t['id'])}', {
        '_method': 'PUT',
        'titulo': titulo,
        if (detalle.isNotEmpty) 'descripcion': detalle,
        if (fecha.isNotEmpty) 'fecha_limite': fecha,
        'prioridad': aTexto(t['prioridad']).isEmpty ? 'media' : aTexto(t['prioridad']),
      });

  /// Con [serie], de una ocurrencia se va también lo que viene; lo ya hecho se queda.
  Future<String> eliminarSubtarea(int id, {bool serie = false}) => _escribir('subtareas/$id', {'_method': 'DELETE', if (serie) 'serie': '1'});

  /// La fila que se propone: su serie no se ve en ningún otro sitio de la app.
  Future<String> dejarDeRepetir(int plantilla) => eliminarSubtarea(plantilla);
  Future<String> eliminarTema(int id) => _escribir('tareas/$id', {'_method': 'DELETE'});
  Future<String> materializar(int plantilla, String fecha) => _escribir('series/$plantilla/ocurrencias', {'fecha': fecha});

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}
