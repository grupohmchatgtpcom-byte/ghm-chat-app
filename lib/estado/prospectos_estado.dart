import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';

// «Prospectos» de Mi panel (app 0.9.11, 30 oct 2026), como la página del teléfono de la web (`chat/prospectos.blade.php`):
// RRHH revisa a los candidatos uno por uno, ve su ficha, decide el paso siguiente y les manda el formulario o la prueba
// por WhatsApp, además de las citas de entrevista y los formularios para compartir. Lo que se pinta lo arma el servidor
// (`App\Prospectos\EnMiPanel`) y aquí no se repite ninguna regla del módulo: qué botones tiene cada uno lo dice su ficha
// (`acciones`), y cada paso es el MISMO método de `ProspectosController` con el token, que contesta `{ok, msg, …}`.
//
// Decidir (avanzar, «No califica», restablecer) se manda a los 5 s, al decidir otra o al salir: hasta entonces
// «Deshacer» lo devuelve sin haber tocado el servidor (decisión de Marcos, la misma de la web). Contratar y una nueva
// postulación los hace el servidor en el acto: esos no se deshacen.

/// Un estado del selector (`EnMiPanel::cfg`): su clave, el nombre, el plural, el color de la pastilla y el tono oscuro
/// del botón relleno con letra blanca.
class EstadoProspecto {
  const EstadoProspecto({required this.clave, required this.label, required this.plural, required this.color, required this.tono});

  factory EstadoProspecto.fromJson(Map<String, dynamic> j) => EstadoProspecto(
        clave: aTexto(j['clave']),
        label: aTexto(j['label']),
        plural: aTexto(j['plural']).isEmpty ? aTexto(j['label']) : aTexto(j['plural']),
        color: aColor(j['color']) ?? const Color(0xFF64748B),
        tono: aColor(j['tono']) ?? const Color(0xFF475569),
      );

  final String clave;
  final String label;
  final String plural;
  final Color color;
  final Color tono;
}

/// Una tanda de prospectos de un estado, tal como llega de `mi-panel/prospectos/lista`. [estado] vacío es «Todos» (solo
/// en la Lista). En «Revisar», [idx] es la tarjeta que se ve.
class ColaProspectos {
  ColaProspectos(this.estado, [this.q = '', this.cargo = 0]);

  final String estado;
  String q;

  /// El filtro «Cargo» de la Lista (el id de un cargo ofertado; 0 = todos): los que se postularon a él, a cualquiera de
  /// sus cargos.
  int cargo;
  final filas = <Map<String, dynamic>>[];
  int total = 0;
  bool hayMas = false;
  bool cargando = false;
  bool cargada = false;
  String? error;
  int idx = 0;

  /// Con una búsqueda o un cargo, cuántos de los encontrados hay en cada estado (el selector de la Lista los dice).
  Map<String, int> conteos = const {};

  bool get filtrada => q.trim().isNotEmpty || cargo > 0;
}

/// Una decisión que espera sus 5 s antes de mandarse, con lo necesario para devolver la tarjeta a donde estaba.
class DecisionPendiente {
  DecisionPendiente({required this.id, required this.desde, required this.hacia, required this.tipo, required this.obs, required this.nombre});

  final int id;
  final String desde;
  final String hacia;

  /// `estado` (cambiarEstado) o `restablecer`.
  final String tipo;
  final String obs;
  final String nombre;

  Map<String, dynamic>? filaCola;
  int posCola = -1;
  Map<String, dynamic>? filaLista;
  int posLista = -1;
  bool quitadaDeLista = false;
  Timer? reloj;
}

/// La primera palabra del nombre, en letra de nombre («MARÍA JOSÉ PÉREZ» → «María»).
String primerNombreDe(String nombre) {
  final p = nombre.trim().split(RegExp(r'\s+')).firstWhere((x) => x.isNotEmpty, orElse: () => '');
  if (p.isEmpty) return '';
  return p.substring(0, 1).toUpperCase() + p.substring(1).toLowerCase();
}

/// La dirección por la que la app ve una foto o un documento de un prospecto. Los de la ficha vienen como los ve la web
/// (`/prospectos/documentos/{id}/ver`, `/uploads/sigeh/prospectos/…?mini=1`), que piden la sesión del navegador: aquí
/// van por las puertas del token (`prospectos/documentos/{id}/ver` y `rrhh/uploads/{ruta}`), con su permiso.
String urlDeProspectos(String url) {
  final u = url.trim();
  if (u.isEmpty) return '';
  final doc = RegExp(r'/prospectos/documentos/(\d+)/ver(\?.*)?$').firstMatch(u);
  if (doc != null) return '$apiBase/prospectos/documentos/${doc.group(1)}/ver${doc.group(2) ?? ''}';
  final rrhh = RegExp(r'uploads/((?:sigeh/)?(?:asistencia|autorizaciones|biometria_facial|prospectos|documentos|documentos_prospecto)/.+)$').firstMatch(u);
  if (rrhh != null) return '$apiBase/rrhh/uploads/${rrhh.group(1)}';
  return urlDelSitio(u);
}

class ProspectosEstado extends ChangeNotifier {
  ProspectosEstado(this.api);

  final Api api;

  /// Lo que dura el «Deshacer» de una decisión antes de mandarla.
  static const esperaDeshacer = Duration(seconds: 5);

  bool iniciado = false;
  bool cargando = false;
  String? error;

  bool puedeEditar = false;
  bool puedeConvertir = false;
  bool verArchivados = false;
  List<EstadoProspecto> estados = const [];
  Map<String, int> conteos = {};
  String hoy = '';
  List<({String clave, String nombre})> tiposDocumento = const [];
  int maxKb = 10240;
  List<String> extensiones = const [];

  /// Los cargos del filtro de la Lista (`EnMiPanel::cargosParaFiltro`): id, nombre, si sigue abierto y cuántos tiene.
  List<({int id, String nombre, bool activo, int n})> cargos = const [];

  /// `revisar` (uno por uno) o `lista`.
  String vista = 'revisar';
  String estadoRevisar = 'activo';
  final colas = <String, ColaProspectos>{};

  /// La Lista: un estado o «Todos» (''), con su búsqueda.
  ColaProspectos lista = ColaProspectos('');

  /// Las fichas ya pedidas (`mi-panel/prospectos/{id}`). Una que cambió se borra y se vuelve a pedir.
  final fichas = <int, Map<String, dynamic>>{};
  final _pidiendo = <int, Future<Map<String, dynamic>>>{};

  DecisionPendiente? pendiente;

  /// Para decir algo que pasó sin que nadie esperara la respuesta (una decisión que el servidor no aceptó).
  void Function(String texto, {bool mal})? alAvisar;

  /// Una decisión que vuelve a su sitio («Deshacer», o el servidor no la aceptó): la pila la trae volando de vuelta.
  void Function(DecisionPendiente p)? alDevolver;

  Map<String, dynamic>? citas;
  String? errorCitas;
  bool cargandoCitas = false;
  List<Map<String, dynamic>>? formularios;
  String? errorFormularios;
  bool cargandoFormularios = false;

  bool _cerrado = false;

  EstadoProspecto? estado(String clave) {
    for (final e in estados) {
      if (e.clave == clave) return e;
    }
    return null;
  }

  ColaProspectos cola(String estado) => colas.putIfAbsent(estado, () => ColaProspectos(estado));

  ColaProspectos get colaRevisar => cola(estadoRevisar);

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  // ── Abrir ──────────────────────────────────────────────────

  Future<void> abrir() async {
    if (cargando) return;
    cargando = true;
    error = null;
    _avisar();
    try {
      leerInicio(await api.get('/mi-panel/prospectos/inicio'));
      iniciado = true;
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  @visibleForTesting
  void leerInicio(Map<String, dynamic> r) {
    final p = aMapa(r['puede']);
    puedeEditar = aBool(p['editar']);
    puedeConvertir = aBool(p['convertir']);
    verArchivados = aBool(p['ver_archivados']);
    estados = aListaDeMapas(r['estados']).map(EstadoProspecto.fromJson).where((e) => e.clave.isNotEmpty).toList();
    conteos = {for (final e in aMapa(r['conteos']).entries) e.key: aInt(e.value)};
    hoy = aTexto(r['hoy']);
    tiposDocumento = [
      for (final t in aListaDeMapas(r['tipos_documento']))
        if (aTexto(t['clave']).isNotEmpty) (clave: aTexto(t['clave']), nombre: aTexto(t['nombre']).isEmpty ? aTexto(t['clave']) : aTexto(t['nombre'])),
    ];
    maxKb = aInt(r['documento_max_kb']) > 0 ? aInt(r['documento_max_kb']) : 10240;
    extensiones = r['documento_extensiones'] is List ? (r['documento_extensiones'] as List).map((x) => aTexto(x).toLowerCase()).toList() : const [];
    cargos = [
      for (final c in aListaDeMapas(r['cargos']))
        if (aInt(c['id']) > 0) (id: aInt(c['id']), nombre: aTexto(c['nombre']), activo: c['activo'] == null || aBool(c['activo']), n: aInt(c['n'])),
    ];
    if (estado(estadoRevisar) == null && estados.isNotEmpty) estadoRevisar = estados.first.clave;
    final primera = aMapa(r['primera']);
    if (primera.isNotEmpty) _leerTanda(cola('activo'), primera, mas: false);
  }

  // ── Las listas ─────────────────────────────────────────────

  /// Una tanda de [c]: la primera, o la siguiente con [mas].
  Future<void> cargar(ColaProspectos c, {bool mas = false}) async {
    if (c.cargando) return;
    if (mas && !c.hayMas) return;
    c.cargando = true;
    c.error = null;
    _avisar();
    try {
      final r = await api.get('/mi-panel/prospectos/lista', query: {
        'estado': c.estado,
        'desde': '${mas ? c.filas.length : 0}',
        if (c.q.trim().isNotEmpty) 'q': c.q.trim(),
        if (c.cargo > 0) 'cargo': '${c.cargo}',
      });
      _leerTanda(c, r, mas: mas);
    } on ApiError catch (e) {
      c.error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    c.cargando = false;
    _avisar();
  }

  void _leerTanda(ColaProspectos c, Map<String, dynamic> r, {required bool mas}) {
    if (!mas) {
      c.filas.clear();
      c.idx = 0;
    }
    final p = pendiente;
    for (final f in aListaDeMapas(r['filas'])) {
      final id = aInt(f['id']);
      // La que se acaba de decidir sigue en el servidor hasta que se mande: no vuelve a la pila que dejó.
      if (p != null && p.id == id && c.estado == p.desde) continue;
      if (c.filas.any((x) => aInt(x['id']) == id)) continue;
      c.filas.add(f);
    }
    c.total = aInt(r['total']);
    if (p != null && c.estado == p.desde && c.total > 0) c.total--;
    c.hayMas = aBool(r['hay_mas']);
    c.cargada = true;
    final cs = {for (final e in aMapa(r['conteos']).entries) e.key: aInt(e.value)};
    // Con una búsqueda o un cargo, los números son los de lo filtrado: no pisan los de «Revisar».
    if (!c.filtrada) {
      if (cs.isNotEmpty) conteos = cs;
      c.conteos = const {};
    } else {
      c.conteos = cs;
    }
  }

  /// Revisar los de otro estado (lo que se decidió se manda antes, como al cambiar de vista en la web).
  void revisarEstado(String clave) {
    if (clave == estadoRevisar) return;
    enviarPendiente();
    estadoRevisar = clave;
    final c = cola(clave);
    _avisar();
    if (!c.cargada) cargar(c);
  }

  void cambiarVista(String v) {
    if (v == vista) return;
    enviarPendiente();
    vista = v;
    _avisar();
    if (v == 'lista' && !lista.cargada) cargar(lista);
    if (v == 'revisar' && !colaRevisar.cargada) cargar(colaRevisar);
  }

  /// La Lista con otro estado ('' = Todos), otra búsqueda u otro cargo (0 = todos).
  void filtrarLista({String? estado, String? q, int? cargo}) {
    final nuevo = ColaProspectos(estado ?? lista.estado, q ?? lista.q, cargo ?? lista.cargo);
    if (nuevo.estado == lista.estado && nuevo.q == lista.q && nuevo.cargo == lista.cargo && lista.cargada) return;
    lista = nuevo;
    _avisar();
    cargar(lista);
  }

  /// Lo que se ve en la Lista o en Revisar, y la ficha: lo último que se sabe de [id].
  Map<String, dynamic>? filaDe(int id) {
    for (final f in lista.filas) {
      if (aInt(f['id']) == id) return f;
    }
    for (final c in colas.values) {
      for (final f in c.filas) {
        if (aInt(f['id']) == id) return f;
      }
    }
    return null;
  }

  // ── La ficha ───────────────────────────────────────────────

  Future<Map<String, dynamic>> ficha(int id, {bool forzar = false}) {
    if (!forzar && fichas[id] != null) return Future.value(fichas[id]!);
    final ya = _pidiendo[id];
    if (ya != null && !forzar) return ya;
    final f = _pedirFicha(id);
    _pidiendo[id] = f;
    return f;
  }

  Future<Map<String, dynamic>> _pedirFicha(int id) async {
    try {
      final r = await api.get('/mi-panel/prospectos/$id');
      fichas[id] = r;
      _avisar();
      return r;
    } finally {
      _pidiendo.remove(id);
    }
  }

  /// Pide la ficha sin esperar ni quejarse: la de la tarjeta que se ve trae sus botones.
  void adelantarFicha(int id) {
    if (id <= 0 || fichas[id] != null || _pidiendo[id] != null) return;
    ficha(id).catchError((Object _) => <String, dynamic>{});
  }

  // ── Decidir, con «Deshacer» ────────────────────────────────

  /// Decide sobre [id]: sale de donde se ve, el número de su estado baja y sube el del nuevo, y a los 5 s se manda. Null
  /// si no hay nada que decidir (ya está ahí, o es la misma que espera).
  DecisionPendiente? decidir(int id, String hacia, {String tipo = 'estado', String obs = ''}) {
    final ya = pendiente;
    if (ya != null && ya.id == id && ya.hacia == hacia) return null;
    if (ya != null) enviarPendiente();
    final fila = filaDe(id);
    final f = fichas[id];
    final desde = aTexto((fila ?? f)?['estado']);
    if (desde.isEmpty || desde == hacia) return null;
    final p = DecisionPendiente(id: id, desde: desde, hacia: hacia, tipo: tipo, obs: obs, nombre: aTexto((fila ?? f)?['nombre']));
    _quitar(p);
    p.reloj = Timer(esperaDeshacer, () {
      if (identical(pendiente, p)) enviarPendiente();
    });
    pendiente = p;
    _avisar();
    return p;
  }

  void _quitar(DecisionPendiente p) {
    final c = colas[p.desde];
    if (c != null) {
      final i = c.filas.indexWhere((x) => aInt(x['id']) == p.id);
      if (i >= 0) {
        p.filaCola = c.filas.removeAt(i);
        p.posCola = i;
        if (c.total > 0) c.total--;
        if (i < c.idx) c.idx--;
        if (c.idx > c.filas.length) c.idx = c.filas.length;
      }
    }
    final j = lista.filas.indexWhere((x) => aInt(x['id']) == p.id);
    if (j >= 0) {
      p.filaLista = lista.filas[j];
      p.posLista = j;
      if (lista.estado.isNotEmpty && lista.estado == p.desde) {
        // Sale de la Lista de su estado; sus números, si la Lista filtra, son los suyos.
        if (lista.conteos.containsKey(p.desde)) {
          lista.conteos = {...lista.conteos, p.desde: math.max(0, lista.conteos[p.desde]! - 1), if (lista.conteos.containsKey(p.hacia)) p.hacia: lista.conteos[p.hacia]! + 1};
        }
        lista.filas.removeAt(j);
        if (lista.total > 0) lista.total--;
        p.quitadaDeLista = true;
      } else {
        lista.filas[j] = _conEstado(lista.filas[j], p.hacia);
      }
    }
    _moverConteo(p.desde, p.hacia);
    // La pila del estado nuevo ya no es la que se pidió: se vuelve a pedir al abrirla.
    colas[p.hacia]?.cargada = false;
    fichas.remove(p.id);
  }

  void _devolver(DecisionPendiente p) {
    final fc = p.filaCola;
    if (fc != null) {
      final c = cola(p.desde);
      if (!c.filas.any((x) => aInt(x['id']) == p.id)) {
        final i = p.posCola.clamp(0, c.filas.length);
        c.filas.insert(i, fc);
        c.total++;
        if (estadoRevisar == p.desde) {
          c.idx = i;
        } else if (i <= c.idx && c.filas.length > 1) {
          c.idx++;
        }
      }
    }
    final fl = p.filaLista;
    if (fl != null) {
      if (p.quitadaDeLista) {
        if (!lista.filas.any((x) => aInt(x['id']) == p.id)) {
          lista.filas.insert(p.posLista.clamp(0, lista.filas.length), fl);
          lista.total++;
        }
      } else {
        final j = lista.filas.indexWhere((x) => aInt(x['id']) == p.id);
        if (j >= 0) lista.filas[j] = fl;
      }
    }
    _moverConteo(p.hacia, p.desde);
  }

  Map<String, dynamic> _conEstado(Map<String, dynamic> fila, String clave) {
    final e = estado(clave);
    return {
      ...fila,
      'estado': clave,
      if (e != null) 'estado_label': e.label,
    };
  }

  void _moverConteo(String desde, String hacia) {
    if (conteos.containsKey(desde)) conteos[desde] = math.max(0, conteos[desde]! - 1);
    if (conteos.containsKey(hacia)) conteos[hacia] = conteos[hacia]! + 1;
  }

  /// «Deshacer»: la tarjeta vuelve a donde estaba sin haber tocado el servidor.
  void deshacer() {
    final p = pendiente;
    if (p == null) return;
    pendiente = null;
    p.reloj?.cancel();
    _devolver(p);
    alDevolver?.call(p);
    _avisar();
  }

  /// Manda la decisión que espera (si hay). Si el servidor no la acepta, vuelve a donde estaba y se dice por qué.
  Future<bool> enviarPendiente() async {
    final p = pendiente;
    if (p == null) return true;
    pendiente = null;
    p.reloj?.cancel();
    _avisar();
    try {
      final r = p.tipo == 'restablecer'
          ? await api.post('/prospectos/${p.id}/restablecer')
          : await api.post('/prospectos/${p.id}/estado', {'estado': p.hacia, 'observacion': p.obs});
      final j = lista.filas.indexWhere((x) => aInt(x['id']) == p.id);
      if (j >= 0 && aTexto(r['estado']).isNotEmpty) {
        lista.filas[j] = {
          ...lista.filas[j],
          'estado': aTexto(r['estado']),
          if (aTexto(r['estado_label']).isNotEmpty) 'estado_label': aTexto(r['estado_label']),
          if (aTexto(r['estado_color']).isNotEmpty) 'estado_color': aTexto(r['estado_color']),
        };
      }
      fichas.remove(p.id);
      _avisar();
      return true;
    } on ApiError catch (e) {
      _devolver(p);
      alDevolver?.call(p);
      _avisar();
      final quien = primerNombreDe(p.nombre);
      alAvisar?.call('No se guardó el cambio${quien.isEmpty ? '' : ' de $quien'}: ${e.mensaje}', mal: true);
      return false;
    }
  }

  /// Lo que ya hizo el servidor (contratar, una nueva postulación): sale de su pila igual, pero sin «Deshacer».
  void hecho(int id, String hacia) {
    final fila = filaDe(id);
    final f = fichas[id];
    final desde = aTexto((fila ?? f)?['estado']);
    if (desde.isNotEmpty && desde != hacia) {
      _quitar(DecisionPendiente(id: id, desde: desde, hacia: hacia, tipo: 'hecho', obs: '', nombre: aTexto((fila ?? f)?['nombre'])));
    }
    fichas.remove(id);
    _avisar();
  }

  // ── Los demás pasos (el servidor los hace en el acto) ─────

  /// El enlace de un formulario o de la prueba (`que`: `complementario`, `prueba`, `propuesta:<cargo>`, `formulario:<slug>`) por
  /// [via] (whatsapp, copiar, compartir): `{ok, msg, url, texto, whatsapp, enviado, expira}`.
  Future<Map<String, dynamic>> enviar(int id, String que, String via) async {
    final r = await api.post('/prospectos/$id/enviar', {'que': que, 'via': via});
    fichas.remove(id);
    return r;
  }

  Future<bool> marcarEnviado(int id, bool enviado) async {
    final r = await api.post('/prospectos/$id/enviado', {'enviado': enviado ? '1' : '0'});
    fichas.remove(id);
    return aBool(r['enviado']);
  }

  Future<String> reiniciarPrueba(int id) async {
    final r = await api.post('/prospectos/$id/prueba/reiniciar');
    fichas.remove(id);
    return aTexto(r['msg']);
  }

  Future<String> repostular(int id, String nota) async {
    final r = await api.post('/prospectos/$id/repostular', {'nota': nota});
    hecho(id, 'activo');
    return aTexto(r['msg']);
  }

  /// `{ok, msg, colaborador_url}`: la ficha del colaborador se completa en el sistema.
  Future<Map<String, dynamic>> contratar(int id, String cargo) async {
    final r = await api.post('/prospectos/$id/contratar', {'cargo_final': cargo});
    hecho(id, 'contratado');
    return r;
  }

  /// ¿Se puede subir? Null si sí; si no, por qué (lo mismo que valida el servidor: extensión y tamaño).
  String? problemaDelDocumento(String nombre, int bytes) {
    final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
    if (extensiones.isNotEmpty && !extensiones.contains(ext)) {
      return 'Ese tipo de archivo no se puede subir. Sirven: ${extensiones.join(', ')}.';
    }
    if (bytes > maxKb * 1024) return 'El archivo pesa más de ${(maxKb / 1024).round()} MB.';
    return null;
  }

  /// `{ok, msg, documento}` (el documento con la forma de la ficha).
  Future<Map<String, dynamic>> subirDocumento(int id, File archivo, String nombre, String tipo, {String? mime}) async {
    final r = await api.formulario('/prospectos/$id/documentos', campos: {'tipo': tipo}, archivo: archivo, nombre: nombre, tipo: mime);
    fichas.remove(id);
    final fila = filaDe(id);
    final doc = aMapa(r['documento']);
    // La foto nueva se ve ya en la tarjeta y en la Lista.
    if (fila != null && aTexto(doc['tipo']) == 'foto' && aTexto(doc['mini']).isNotEmpty) fila['foto'] = aTexto(doc['mini']);
    _avisar();
    return r;
  }

  // ── Citas y formularios ────────────────────────────────────

  Future<void> cargarCitas() async {
    if (cargandoCitas) return;
    cargandoCitas = true;
    errorCitas = null;
    _avisar();
    try {
      citas = await api.get('/mi-panel/prospectos/citas');
    } on ApiError catch (e) {
      errorCitas = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoCitas = false;
    _avisar();
  }

  /// Crear horarios, borrar uno libre, borrar los libres de un día o marcar uno tomado (`citasAccion`). Devuelve el
  /// mensaje del servidor y vuelve a pedir las citas.
  Future<String> accionCitas(Map<String, dynamic> datos) async {
    final r = await api.postJson('/prospectos/citas', datos);
    await cargarCitas();
    return aTexto(r['msg']);
  }

  Future<void> cargarFormularios() async {
    if (cargandoFormularios) return;
    cargandoFormularios = true;
    errorFormularios = null;
    _avisar();
    try {
      formularios = aListaDeMapas((await api.get('/mi-panel/prospectos/formularios'))['grupos']);
    } on ApiError catch (e) {
      errorFormularios = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoFormularios = false;
    _avisar();
  }

  /// Al salir de la pantalla: lo decidido se manda igual.
  void cerrar() {
    enviarPendiente();
    _cerrado = true;
  }
}
