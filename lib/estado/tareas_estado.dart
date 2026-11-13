import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/tareas.dart';
import '../modelos/util.dart';

// «Tareas asignadas» de Mi panel (app 0.9.38, 13 nov 2026): lo que se pide y se manda, sin widgets. Las rutas son las
// `mi-panel/tareas*` de `routes/chat_app.php`, a los MISMOS métodos de `TareasController` que la web: toda escritura
// contesta `{ok, msg, datos}` y, con ok, `datos` es lo mismo que el GET, así la pantalla se repinta sin otra vuelta. Un
// error llega como 4xx con `{ok:false, msg}` y ese texto se enseña tal cual.

const _base = '/mi-panel/tareas';

/// El resultado de una escritura: si quedó y lo que dijo el servidor (o por qué no se pudo).
typedef ResultadoTarea = ({bool ok, String msg});

/// El texto de un error para la pantalla. Lo que contesta `TareasController` (`{ok:false, msg}`) va tal cual; lo de
/// Laravel suelto (un 404 de `findOrFail` dice «No query results for model…», en inglés), por su código.
String tareasError(ApiError e, {bool escribiendo = false}) {
  if (e.sinRed) {
    return escribiendo ? '${e.avisoCorto}: no se guardó. Inténtalo otra vez.' : '${e.avisoCorto}. Revisa la señal e inténtalo otra vez.';
  }
  final c = e.cuerpo;
  final propio = c != null && c['ok'] == false && c['msg'] is String && (c['msg'] as String).trim().isNotEmpty;
  if (propio || e.status == 200) return e.mensaje;
  final errores = c?['errors'];
  if (errores is Map) {
    for (final v in errores.values) {
      if (v is List && v.isNotEmpty && '${v.first}'.isNotEmpty) return '${v.first}';
    }
  }
  if (e.status == 404) return 'Esa tarea ya no está. Desliza hacia abajo para poner la lista al día.';
  if (e.status == 403) return 'Tu usuario no puede hacer eso.';
  if (e.status == 413) return 'Las fotos pesan demasiado: quita alguna.';
  if (e.status >= 500) return 'El servidor tuvo un problema. Inténtalo otra vez.';
  return e.mensaje.isEmpty ? 'No se pudo.' : e.mensaje;
}

/// La pantalla entera: los datos, la hora del servidor, la vista y el equipo elegido.
class TareasEstado extends ChangeNotifier {
  /// [reloj] es el del teléfono: las pruebas ponen el suyo para no esperar.
  TareasEstado(this.api, {DateTime Function()? reloj}) : _reloj = reloj ?? DateTime.now;

  final Api api;
  final DateTime Function() _reloj;

  /// Hora del servidor − reloj del teléfono, medida al llegar cada respuesta (`T.ajustar`).
  Duration desfase = Duration.zero;

  /// La hora de Caracas, del desfase que trae `ahora`.
  HoraDelSistema zona = const HoraDelSistema();

  /// La hora del servidor, ahora mismo.
  DateTime get ahora => _reloj().add(desfase);

  DatosTareas? datos;
  String? error;
  bool cargando = false;

  /// Cuándo llegó lo último (con el reloj del teléfono): al volver a la app después de un minuto se pide otra vez.
  DateTime? ultimaCarga;

  /// `mias` o `equipo`.
  String vista = 'mias';

  /// El equipo elegido en «Ver equipos» (su coordinador); 0, todos.
  int coord = 0;

  /// Sube cada 30 s (`latir`): la cuenta regresiva se rehace con la hora nueva.
  int latido = 0;

  /// Lo que se avisa abajo: un fallo con algo ya pintado no vacía la pantalla.
  void Function(String texto)? alAvisar;

  int _vez = 0;
  bool _cerrado = false;

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }

  bool get cerrado => _cerrado;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Otra vuelta de la cuenta regresiva (la llama el reloj de la pantalla).
  void latir() {
    latido++;
    _avisar();
  }

  bool get veEquipo => datos?.veEquipo ?? false;

  /// ¿Lo que hay llegó hace más de [tope]? (Con el reloj del teléfono, el mismo que lo apuntó.)
  bool cargaVieja([Duration tope = const Duration(seconds: 60)]) {
    final u = ultimaCarga;
    return u == null || _reloj().difference(u) > tope;
  }

  void verVista(String v) {
    final nueva = v == 'equipo' && veEquipo ? 'equipo' : 'mias';
    if (nueva == vista) return;
    vista = nueva;
    _avisar();
  }

  /// Elige un equipo (su coordinador) o, con 0, todos.
  void elegirEquipo(int coordinador) {
    coord = datos?.equipoDe(coordinador) != null ? coordinador : 0;
    if (coord != 0) vista = 'equipo';
    _avisar();
  }

  /// Pide la pantalla. Con algo ya pintado, un fallo no la vacía: se avisa (si no es [silencio]).
  Future<void> cargar({bool silencio = false}) async {
    final vez = ++_vez;
    cargando = true;
    if (datos == null) error = null;
    _avisar();
    try {
      final r = exigirExito(await api.get(_base));
      if (vez != _vez || _cerrado) return;
      recibir(r);
    } on ApiError catch (e) {
      if (vez != _vez || _cerrado) return;
      if (datos == null) {
        error = tareasError(e);
      } else if (!silencio) {
        alAvisar?.call(tareasError(e));
      }
    } finally {
      if (vez == _vez && !_cerrado) {
        cargando = false;
        _avisar();
      }
    }
  }

  /// Lo que contestó el servidor (el GET o el `datos` de una escritura). Se queda con la hora del servidor y, si el
  /// equipo elegido ya no existe, vuelve a todos.
  void recibir(Map<String, dynamic> j) {
    final d = DatosTareas.fromJson(j);
    final s = d.ahora;
    if (s != null) desfase = s.difference(_reloj());
    final z = desfaseDeIso(aTexto(j['ahora']));
    if (z != null) zona = HoraDelSistema(z);
    datos = d;
    error = null;
    ultimaCarga = _reloj();
    if (coord != 0 && d.equipoDe(coord) == null) coord = 0;
    if (!d.veEquipo) vista = 'mias';
    _avisar();
  }

  /// Una escritura: con ok, la pantalla se pone al día con su `datos` (y lo que pidiera antes un GET ya no se pinta).
  Future<ResultadoTarea> _escribir(Future<Map<String, dynamic>> Function() mandar, String listo) async {
    try {
      final r = exigirExito(await mandar());
      if (_cerrado) return (ok: true, msg: _msg(r, listo));
      final d = r['datos'];
      if (d is Map<String, dynamic>) {
        _vez++;
        cargando = false;
        recibir(d);
      } else {
        await cargar(silencio: true);
      }
      return (ok: true, msg: _msg(r, listo));
    } on ApiError catch (e) {
      // Lo que ya no está (la cancelaron, la hicieron): la lista se pone al día detrás.
      if (e.status == 404 && !_cerrado) cargar(silencio: true);
      return (ok: false, msg: tareasError(e, escribiendo: true));
    }
  }

  static String _msg(Map<String, dynamic> r, String listo) {
    final m = aTexto(r['msg']).trim();
    return m.isEmpty ? listo : m;
  }

  /// Asigna una tarea a una o varias personas (`Tareas::asignar`). [vence] es la hora de Caracas.
  Future<ResultadoTarea> asignar({required List<int> para, required String titulo, String detalle = '', DateTime? vence}) async {
    final t = titulo.trim();
    if (para.isEmpty) return (ok: false, msg: 'Elige a quién se la asignas.');
    if (t.length < 3) return (ok: false, msg: 'Escribe qué hay que hacer.');
    if (vence == null) return (ok: false, msg: 'Elige para cuándo.');
    return _escribir(
      () => api.post(_base, {
        for (var i = 0; i < para.length; i++) 'para[$i]': '${para[i]}',
        'titulo': t,
        'detalle': detalle.trim(),
        'vence': HoraDelSistema.texto(vence),
      }),
      'Tarea asignada.',
    );
  }

  /// Cambia el título, el detalle o la hora (`Tareas::editar`).
  Future<ResultadoTarea> editar(int id, {required String titulo, String detalle = '', DateTime? vence}) {
    return _escribir(
      () => api.post('$_base/$id/editar', {
        'titulo': titulo.trim(),
        'detalle': detalle.trim(),
        if (vence != null) 'vence': HoraDelSistema.texto(vence),
      }),
      'Tarea actualizada.',
    );
  }

  Future<ResultadoTarea> cancelar(int id, {String motivo = ''}) {
    return _escribir(() => api.post('$_base/$id/cancelar', {'motivo': motivo.trim()}), 'Tarea cancelada.');
  }

  /// La marca hecha con su prueba: la nota, hasta [LimitesTareas.maxFotos] fotos (ya achicadas) o las dos. Va en
  /// `multipart/form-data`, con cada foto en `fotos[]`, como el `FormData` de la web.
  Future<ResultadoTarea> marcarHecha(int id, {String nota = '', List<File> fotos = const [], void Function(double)? alProgreso}) async {
    final limites = datos?.limites ?? const LimitesTareas();
    if (nota.trim().isEmpty && fotos.isEmpty) return (ok: false, msg: 'Deja una prueba: una foto o una nota de cómo quedó.');
    if (fotos.length > limites.maxFotos) return (ok: false, msg: 'Máximo ${limites.maxFotos} fotos.');
    for (final f in fotos) {
      try {
        if (await f.length() > limites.maxMb * 1024 * 1024) return (ok: false, msg: 'Cada foto puede pesar hasta ${limites.maxMb} MB.');
      } on FileSystemException {
        return (ok: false, msg: 'Una de las fotos ya no está en el teléfono: quítala y vuelve a elegirla.');
      }
    }
    return _escribir(
      () => api.enviarConFotos(
        '$_base/$id/hecha',
        campos: {'nota': nota.trim()},
        fotos: fotos,
        campo: 'fotos[]',
        nombres: [for (var i = 0; i < fotos.length; i++) 'tarea_${id}_${i + 1}.jpg'],
        alProgreso: alProgreso,
      ),
      '¡Hecha!',
    );
  }

  /// Pide más tiempo (`Tareas::pedirProrroga`): [hasta] es la hora de Caracas.
  Future<ResultadoTarea> pedirProrroga(int id, {DateTime? hasta, String motivo = ''}) {
    if (hasta == null) return Future.value((ok: false, msg: 'Elige hasta cuándo.'));
    return _escribir(() => api.post('$_base/$id/prorroga', {'hasta': HoraDelSistema.texto(hasta), 'motivo': motivo.trim()}), 'Pediste más tiempo.');
  }

  /// Responde una prórroga: dar el tiempo (1) o no (0, con la respuesta).
  Future<ResultadoTarea> resolverProrroga(int prorrogaId, {required bool acepta, String respuesta = ''}) {
    return _escribir(
      () => api.post('$_base/prorrogas/$prorrogaId/resolver', {'acepta': acepta ? '1' : '0', if (respuesta.trim().isNotEmpty || !acepta) 'respuesta': respuesta.trim()}),
      acepta ? 'Le diste más tiempo.' : 'Prórroga rechazada.',
    );
  }

  /// Crea o cambia el equipo de un coordinador. Con ok, ese equipo queda elegido en «Mi equipo», como en la web.
  Future<ResultadoTarea> guardarEquipo(int coordinador, List<int> miembros) async {
    if (miembros.isEmpty) return (ok: false, msg: 'Elige al menos una persona para su equipo.');
    final r = await _escribir(
      () => api.post('$_base/equipos', {
        'coordinador': '$coordinador',
        for (var i = 0; i < miembros.length; i++) 'miembros[$i]': '${miembros[i]}',
      }),
      'Equipo guardado.',
    );
    if (r.ok && !_cerrado) {
      coord = datos?.equipoDe(coordinador) != null ? coordinador : 0;
      vista = veEquipo ? 'equipo' : 'mias';
      _avisar();
    }
    return r;
  }

  /// Deshace el equipo (`deshacer: 1`): quedan solo los que no tienen cuenta, si los hay.
  Future<ResultadoTarea> deshacerEquipo(int coordinador) async {
    final r = await _escribir(() => api.post('$_base/equipos', {'coordinador': '$coordinador', 'deshacer': '1'}), 'Equipo deshecho.');
    if (r.ok && !_cerrado && coord == coordinador) {
      coord = 0;
      _avisar();
    }
    return r;
  }
}
