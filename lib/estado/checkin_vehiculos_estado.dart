import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';
import 'checkin_equipos_estado.dart' show CheckinEquiposEstado, frasesDeFoto, frasesPorPuntos, sinAcentos;

// «Checkin de vehículos» del ⊞ (app 0.9.18, 4 nov 2026), la herramienta del chat web (`chat/checkin_vehiculos.blade.php`): la
// inspección larga, unas 83 preguntas con foto y observación cada una. El vehículo, el odómetro, el mapa de secciones para
// parar y seguir, las preguntas, lo que va a bordo, lo que va al taller, revisar y la firma del chofer.
//
// Guarda con los MISMOS campos del formulario web (`VehiculosController::guardarCheckin`, `actualizarCheckin` y
// `finalizarCheckin`), que reconocen la herramienta por el nombre de la ruta (`chat_app.checkin_vehiculos.*`) y con `conv`
// publican la ficha. Las fotos van antes, por tandas (`LoteDeFotos`): son unas 80 y PHP tira en silencio las que pasan de 20.
//
// Dos cosas del servidor que aquí se cuidan:
//  - `guardarReparaciones` solo AÑADE: lo que ya llegó no se reenvía, ni en un reintento ([_yaGuardado]).
//  - Una respuesta guardada sin foto ni observación es lo que el formulario web deja por defecto: no cuenta como marcada.
//
// Lo hecho se queda en el teléfono, con sus fotos (`Borrador`, por vehículo y 3 días como en la web): el chofer deja el
// teléfono, la app se cierra y se sigue donde iba.

/// Una pregunta, ya en el orden en que se hace. Las de `foto` no se marcan.
class PasoInspeccion {
  const PasoInspeccion({required this.id, required this.s, required this.seccion, required this.texto, required this.tipo});

  final int id;

  /// El índice de su sección.
  final int s;
  final String seccion;
  final String texto;

  /// puntos | resultado | foto
  final String tipo;

  bool get esPuntos => tipo == 'puntos';
  bool get esSiNo => tipo == 'resultado';
  bool get soloFoto => tipo == 'foto';
}

/// Una foto que ya está en el servidor: su dirección si el archivo sigue allí, o la copia del teléfono si se subió ahora.
class FotoPrevia {
  const FotoPrevia({this.url = '', this.archivo});

  final String url;
  final File? archivo;
}

class DocRespuesta {
  DocRespuesta({required this.estado, this.obs = ''});

  /// si | no
  String estado;
  String obs;
}

/// Lo que se manda al taller. [de] es la pregunta de la que sale, o 0 si se escribió a mano.
class ReparacionPedida {
  ReparacionPedida({required this.titulo, this.tipo = 'correctivo', this.fecha = '', this.descripcion = '', this.de = 0});

  final String titulo;
  String tipo;

  /// `2026-11-04`, o vacía.
  String fecha;
  String descripcion;
  final int de;
}

/// Una inspección a medias en este teléfono: sale arriba de todo al abrir la herramienta.
class PendienteInspeccion {
  const PendienteInspeccion({required this.vehiculo, required this.cuando, required this.hechas, required this.total, required this.checkin});

  final Map<String, dynamic> vehiculo;
  final DateTime cuando;
  final int hechas;
  final int total;

  /// La guardada en el servidor de la que sale, o 0.
  final int checkin;

  int get vehiculoId => aInt(vehiculo['id']);
}

enum FaseInspeccion { vehiculos, km, mapa, pregunta, docs, reparar, revisar, firma, listo }

const frasesSi = ['Sin novedad', 'Cumple'];
const frasesNo = ['No cumple', 'Requiere atención'];

/// El color de un porcentaje, los mismos cortes de `Checkin::color` de vehículos: el de «Revisar» es el que queda al firmar.
String colorDePctVehiculo(int pct) => pct >= 85 ? '#16a34a' : (pct >= 65 ? '#2563eb' : (pct >= 40 ? '#d97706' : '#dc2626'));

/// «Falta la firma»: lo que hay que decirle a quien toca seguir.
typedef AvisoInspeccion = ({String texto, bool mal});

class CheckinVehiculosEstado extends ChangeNotifier {
  CheckinVehiculosEstado(this.api, {this.conv = 0, this.vehiculoInicial = 0, this.checkinInicial = 0, this.local, this.miId = 0});

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí si ese chat tiene la herramienta.
  final int conv;

  /// «Hacer checkin» de un vehículo o «Continuar la inspección» de Mi panel: se entra directo y al volver se sale.
  final int vehiculoInicial;
  final int checkinInicial;
  final AlmacenLocal? local;
  final int miId;

  /// Las fotos que van en cada envío: muy por debajo del tope de 20 de PHP.
  static const tanda = 10;

  /// Los borradores duran lo que los de la web.
  static const vigencia = Duration(days: 3);

  bool cargando = false;
  String? error;
  List<Map<String, dynamic>> vehiculos = const [];

  /// Las guardadas en el servidor sin firmar (`EnMiPanel::sinTerminar`).
  List<Map<String, dynamic>> sinTerminar = const [];

  /// Las que quedaron a medias en este teléfono, la más reciente primero.
  List<PendienteInspeccion> pendientes = const [];

  FaseInspeccion fase = FaseInspeccion.vehiculos;

  /// La última vuelta fue hacia atrás: la pantalla entra por el otro lado.
  bool haciaAtras = false;

  /// Se está pidiendo el cuestionario del vehículo tocado.
  bool abriendo = false;
  Map<String, dynamic>? vehiculo;
  List<Map<String, dynamic>> docs = const [];
  Map<String, String> tiposReparacion = const {};
  List<String> secciones = const [];
  List<PasoInspeccion> pasos = const [];

  /// La guardada en el servidor que se está siguiendo, o 0.
  int checkin = 0;
  String codigo = '';

  /// Lo que marca el odómetro, solo dígitos.
  String km = '';

  /// La pregunta en pantalla.
  int i = 0;
  final puntos = <int, int>{};

  /// si | no
  final resultado = <int, String>{};
  final obs = <int, String>{};
  final fotos = <int, File>{};
  final previas = <int, FotoPrevia>{};
  final respuestasDocs = <String, DocRespuesta>{};
  final reps = <ReparacionPedida>[];

  /// Lo que ya llegó al taller en un guardado anterior.
  final repsGuardadas = <String>[];
  String comentario = '';

  /// El documento firmado en papel, en vez de la firma con el dedo.
  ({File archivo, String nombre, String? tipo})? firmado;

  bool enviando = false;

  /// Lo que dice la ventana del envío.
  String enviandoTitulo = '';
  String enviandoTexto = '';
  String enviandoDetalle = '';
  double enviandoAvance = 0;

  /// La respuesta del guardado o de la firma: id, codigo, pct, color, estado, firmada, planificadas.
  Map<String, dynamic>? hecho;

  Borrador? _borrador;
  String? _lote;

  /// Lo que ya llegó al lote, para que reintentar no repita las fotos.
  final _subidas = <String, String>{};
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  PasoInspeccion? get paso => fase == FaseInspeccion.pregunta && i >= 0 && i < pasos.length ? pasos[i] : null;

  /// Sale de verdad al retroceder desde el principio: se llegó desde un vehículo de Mi panel.
  bool get vinoDeFuera => vehiculoInicial > 0;

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('/checkin-vehiculos/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
      if (vinoDeFuera) error = await abrirVehiculo(vehiculoInicial, checkin: checkinInicial, directo: checkinInicial > 0);
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  /// Sin la pantalla de carga: al empezar otra.
  Future<void> refrescarInicio() async {
    try {
      leer(await api.get('/checkin-vehiculos/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
    } on ApiError {
      // Lo que ya se ve sigue valiendo.
    }
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    vehiculos = aListaDeMapas(r['vehiculos']);
    sinTerminar = aListaDeMapas(r['sin_terminar']);
  }

  Map<String, dynamic>? vehiculoDe(int id) {
    for (final v in vehiculos) {
      if (aInt(v['id']) == id) return v;
    }
    return null;
  }

  /// Los que coinciden con [q], sin mirar los acentos: por placa, marca o chofer.
  List<Map<String, dynamic>> vehiculosCon(String q) {
    final b = sinAcentos(q).trim();
    if (b.isEmpty) return vehiculos;
    return [
      for (final v in vehiculos)
        if (sinAcentos([aTexto(v['placa']), aTexto(v['nombre']), aTexto(v['responsable']), aTexto(v['tipo_nombre'])].join(' ')).contains(b)) v,
    ];
  }

  /// Las del servidor que no están ya en este teléfono: una inspección que está en los dos sitios sale una vez, y lo del
  /// teléfono es lo más nuevo.
  List<Map<String, dynamic>> get guardadasEnServidor {
    final aqui = {for (final x in pendientes) x.vehiculoId};
    return [
      for (final f in sinTerminar)
        if (!aqui.contains(aInt(f['vehiculo_id'])) && vehiculoDe(aInt(f['vehiculo_id'])) != null) f,
    ];
  }

  /// Abre un vehículo. Devuelve lo que falló, o null. Con [directo] («Continuar»), al mapa si ya tiene el odómetro.
  Future<String?> abrirVehiculo(int id, {int checkin = 0, bool directo = false}) async {
    if (abriendo) return null;
    if (vehiculoDe(id) == null) return 'Ese vehículo ya no está activo.';
    abriendo = true;
    _avisar();
    try {
      return await _abrir(id, checkin, directo);
    } on ApiError catch (x) {
      return x.sinRed ? 'No se pudo abrir ese vehículo. Revisa la conexión.' : x.mensaje;
    } finally {
      abriendo = false;
      _avisar();
    }
  }

  Future<String?> _abrir(int id, int conCheckin, bool directo) async {
    final d = await api.get('/checkin-vehiculos/vehiculo/$id', query: {if (conCheckin > 0) 'checkin': '$conCheckin'});
    if (d['ok'] == false) return aTexto(d['msg']).isEmpty ? 'No se pudo abrir ese vehículo.' : aTexto(d['msg']);
    await _cerrarBorrador();
    _vaciar();
    leerCuestionario(d);
    final previo = d['previo'];
    if (previo is Map<String, dynamic>) usarPrevio(previo);
    final b = _borradorDe(id);
    final guardado = await b?.leer();
    if (guardado != null) {
      final suyo = aInt(guardado['checkin']);
      // Lo del teléfono de OTRA inspección no se mezcla con esta.
      if (conCheckin == 0 || suyo == 0 || suyo == conCheckin) {
        if (suyo > 0 && conCheckin == 0) return _seguirLaGuardada(id, suyo, b!, directo);
        restaurar(guardado);
      }
    }
    _borrador = b;
    _ir(km.isNotEmpty && (directo || _hayAlgo) ? FaseInspeccion.mapa : FaseInspeccion.km);
    return null;
  }

  /// El borrador dice que esa inspección ya está guardada: se sigue con ella. Si otro la firmó, lo de aquí ya no sirve de nada
  /// y se empieza limpio: si no, ese vehículo no se podría abrir hasta que el borrador caducara.
  Future<String?> _seguirLaGuardada(int id, int suyo, Borrador b, bool directo) async {
    try {
      return await _abrir(id, suyo, directo);
    } on ApiError catch (x) {
      if (x.status != 422) rethrow;
      await b.descartar();
      return _abrir(id, 0, directo);
    }
  }

  @visibleForTesting
  void leerCuestionario(Map<String, dynamic> d) {
    vehiculo = aMapa(d['vehiculo']);
    docs = aListaDeMapas(d['docs']);
    tiposReparacion = {for (final e in aMapa(d['tipos_reparacion']).entries) e.key: aTexto(e.value)};
    final nombres = <String>[];
    final lista = <PasoInspeccion>[];
    for (final g in aListaDeMapas(d['secciones'])) {
      final nombre = aTexto(g['seccion']);
      final s = nombres.length;
      nombres.add(nombre);
      for (final p in aListaDeMapas(g['preguntas'])) {
        lista.add(PasoInspeccion(id: aInt(p['id']), s: s, seccion: nombre, texto: aTexto(p['texto']), tipo: aTexto(p['tipo'])));
      }
    }
    secciones = nombres;
    pasos = lista;
  }

  /// Lo guardado en el servidor. Una respuesta sin nada escrito ni foto es lo que el formulario web deja por defecto: no se da
  /// por marcada, o la inspección parecería contestada sin que nadie la mirara.
  @visibleForTesting
  void usarPrevio(Map<String, dynamic> pr) {
    checkin = aInt(pr['id']);
    codigo = aTexto(pr['codigo']);
    km = aInt(pr['km']) > 0 ? '${aInt(pr['km'])}' : '';
    comentario = aTexto(pr['comentario']);
    final guardadas = pr['reparaciones'];
    if (guardadas is List) repsGuardadas.addAll(guardadas.map(aTexto));
    for (final e in aMapa(pr['docs']).entries) {
      final x = aMapa(e.value);
      respuestasDocs[e.key] = DocRespuesta(estado: aTexto(x['estado']), obs: aTexto(x['obs']));
    }
    final respuestas = aMapa(pr['respuestas']);
    for (final p in pasos) {
      final r = aMapa(respuestas['${p.id}']);
      if (r.isEmpty) continue;
      final o = aTexto(r['obs']);
      final conFoto = aBool(r['tiene_foto']);
      if (o.isNotEmpty) obs[p.id] = o;
      if (conFoto) previas[p.id] = FotoPrevia(url: aTexto(r['foto']));
      if (o.isEmpty && !conFoto) continue;
      if (p.esPuntos && r['puntos'] != null) puntos[p.id] = aInt(r['puntos']);
      if (p.esSiNo && aTexto(r['resultado']).isNotEmpty) resultado[p.id] = aTexto(r['resultado']);
    }
  }

  void _ir(FaseInspeccion f, {bool atras = false}) {
    fase = f;
    haciaAtras = atras;
    _avisar();
  }

  // ── Las respuestas ─────────────────────────────────────────

  bool tieneFoto(PasoInspeccion p) => fotos[p.id] != null || previas[p.id] != null;

  bool marcada(PasoInspeccion p) => p.soloFoto || (p.esSiNo ? resultado[p.id] != null : puntos[p.id] != null);

  /// Lo que falta en una pregunta para seguir, o null.
  String? faltaDe(PasoInspeccion p) {
    if (!marcada(p)) return p.esSiNo ? 'Marca sí o no.' : 'Marca cómo está.';
    if (!tieneFoto(p)) return 'Falta la foto.';
    if ((obs[p.id] ?? '').trim().isEmpty) return 'Falta la observación.';
    return null;
  }

  bool completa(PasoInspeccion p) => faltaDe(p) == null;

  int get hechas => pasos.where(completa).length;

  int puntosDe(PasoInspeccion p) {
    if (p.esSiNo) return resultado[p.id] == 'si' ? 10 : 0;
    if (p.soloFoto) return tieneFoto(p) ? 10 : 0;
    return puntos[p.id] ?? 0;
  }

  int get puntaje => pasos.fold(0, (s, p) => s + puntosDe(p)) + docs.where((d) => respuestasDocs[aTexto(d['clave'])]?.estado == 'si').length * 10;
  int get maximo => (pasos.length + docs.length) * 10;
  int get porcentaje => maximo > 0 ? (puntaje / maximo * 100).round() : 0;

  /// La primera sin terminar, de esa sección si se dice, o -1.
  int primeraPendiente([int? seccion]) {
    for (var k = 0; k < pasos.length; k++) {
      if ((seccion == null || pasos[k].s == seccion) && !completa(pasos[k])) return k;
    }
    return -1;
  }

  List<PasoInspeccion> pasosDe(int seccion) => pasos.where((p) => p.s == seccion).toList();

  int get docsSinResponder => docs.where((d) => (respuestasDocs[aTexto(d['clave'])]?.estado ?? '').isEmpty).length;
  int get faltanFotos => pasos.where((p) => !tieneFoto(p)).length;
  int get faltanObs => pasos.where((p) => (obs[p.id] ?? '').trim().isEmpty).length;
  int get faltanMarcas => pasos.where((p) => !marcada(p)).length;

  /// Sin nada pendiente: se puede firmar.
  bool get listaParaFirmar => primeraPendiente() < 0 && docsSinResponder == 0;

  /// Lo que puntuó bajo: de aquí sale lo que se propone mandar a reparación.
  List<PasoInspeccion> get hallazgos => [
        for (final p in pasos)
          if ((p.esSiNo ? resultado[p.id] == 'no' : p.esPuntos && (puntos[p.id] ?? 10) <= 5) && !repsGuardadas.contains(p.texto)) p,
      ];

  /// Las frases de esa pregunta según lo marcado. Sin marcar todavía, ninguna.
  List<String> frasesDe(PasoInspeccion p) {
    if (p.soloFoto) return frasesDeFoto;
    if (p.esSiNo) return switch (resultado[p.id]) { 'si' => frasesSi, 'no' => frasesNo, _ => const [] };
    return frasesPorPuntos[puntos[p.id]] ?? const [];
  }

  static final _todasLasFrases = {...frasesPorPuntos.values.expand((l) => l), ...frasesSi, ...frasesNo, ...frasesDeFoto};

  /// La frase de otro puntaje ya no dice lo mismo: se quita; lo que escribió a mano, no.
  void _quitarFrase(PasoInspeccion p) {
    if (_todasLasFrases.contains(obs[p.id])) obs.remove(p.id);
  }

  /// Lo que está bien no hace escribir: la observación se pone sola y queda a la vista para cambiarla.
  void _observacionSola(PasoInspeccion p, String frase) {
    if ((obs[p.id] ?? '').trim().isEmpty) obs[p.id] = frase;
  }

  void marcar(PasoInspeccion p, int v) {
    puntos[p.id] = v;
    _quitarFrase(p);
    if (v == 10) _observacionSola(p, frasesPorPuntos[10]!.first);
    _cambio();
  }

  void marcarSiNo(PasoInspeccion p, String r) {
    resultado[p.id] = r;
    _quitarFrase(p);
    if (r == 'si') _observacionSola(p, frasesSi.first);
    _cambio();
  }

  void escribir(PasoInspeccion p, String t) {
    obs[p.id] = t;
    _cambio();
  }

  /// En una pregunta de solo foto no hay nada que marcar: la observación se pone al tomarla.
  Future<void> ponerFoto(PasoInspeccion p, File f) async {
    fotos[p.id] = await _copia(f);
    if (p.soloFoto) _observacionSola(p, frasesDeFoto.first);
    _cambio();
  }

  /// Solo la tomada ahora: la que ya está en el servidor se repite, no se quita.
  void quitarFoto(PasoInspeccion p) {
    fotos.remove(p.id);
    _cambio();
  }

  void escribirKm(String digitos) {
    km = digitos;
    _cambio();
  }

  bool get kmMenor {
    final antes = aInt(vehiculo?['km']);
    return antes > 0 && km.isNotEmpty && (int.tryParse(km) ?? 0) < antes;
  }

  void escribirComentario(String t) {
    comentario = t;
    _guardarPronto();
  }

  // ── Lo que va a bordo ──────────────────────────────────────

  void marcarDoc(String clave, String estado) {
    final r = respuestasDocs[clave] ??= DocRespuesta(estado: estado);
    r.estado = estado;
    _cambio();
  }

  void todoABordo() {
    for (final d in docs) {
      final clave = aTexto(d['clave']);
      if ((respuestasDocs[clave]?.estado ?? '').isEmpty) respuestasDocs[clave] = DocRespuesta(estado: 'si');
    }
    _cambio();
  }

  void escribirDoc(String clave, String t) {
    respuestasDocs[clave]?.obs = t;
    _guardarPronto();
  }

  // ── Lo que va al taller ────────────────────────────────────

  ReparacionPedida? repDe(PasoInspeccion p) {
    for (final r in reps) {
      if (r.de == p.id) return r;
    }
    return null;
  }

  /// Las que no salen de un hallazgo de ahora: las escritas a mano y las de una pregunta que ya se corrigió.
  List<ReparacionPedida> get repsSueltas {
    final hs = {for (final p in hallazgos) p.id};
    return [
      for (final r in reps)
        if (r.de == 0 || !hs.contains(r.de)) r,
    ];
  }

  void alternarReparacion(PasoInspeccion p) {
    final ya = repDe(p);
    if (ya != null) {
      reps.remove(ya);
    } else {
      reps.add(ReparacionPedida(titulo: p.texto, descripcion: obs[p.id] ?? '', de: p.id));
    }
    _cambio();
  }

  void quitarReparacion(ReparacionPedida r) {
    reps.remove(r);
    _cambio();
  }

  /// Agregar una a mano. False si venía vacía.
  bool agregarReparacion(String titulo) {
    final t = titulo.trim();
    if (t.isEmpty) return false;
    reps.add(ReparacionPedida(titulo: t));
    _cambio();
    return true;
  }

  void cambiarReparacion(ReparacionPedida r, {String? tipo, String? fecha, String? descripcion}) {
    if (tipo != null) r.tipo = tipo;
    if (fecha != null) r.fecha = fecha;
    if (descripcion != null) r.descripcion = descripcion;
    if (descripcion != null) {
      _guardarPronto();
    } else {
      _cambio();
    }
  }

  /// La cámara deja la foto en la caché, que Android vacía: la del borrador se queda hasta enviar.
  Future<File> _copia(File f) async {
    final b = _borrador;
    if (b == null) return f;
    try {
      return File(await b.copiar(f.path));
    } catch (_) {
      return f;
    }
  }

  void _guardarPronto() => _borrador?.guardarPronto(_datos);

  void _cambio() {
    _guardarPronto();
    _avisar();
  }

  // ── El borrador ────────────────────────────────────────────

  bool get _hayAlgo => puntos.isNotEmpty || resultado.isNotEmpty || obs.isNotEmpty || fotos.isNotEmpty;

  /// Hay algo que guardar: de ahí sale «Guardar y seguir después».
  bool get hayAlgo => _hayAlgo;

  Map<String, dynamic> _datos() => {
        'cuando': DateTime.now().toIso8601String(),
        'hechas': hechas,
        'total': pasos.length,
        'km': km,
        'checkin': checkin,
        'i': i,
        'puntos': {for (final e in puntos.entries) '${e.key}': e.value},
        'resultado': {for (final e in resultado.entries) '${e.key}': e.value},
        'obs': {for (final e in obs.entries) '${e.key}': e.value},
        'fotos': {for (final e in fotos.entries) '${e.key}': e.value.path},
        'docs': {
          for (final e in respuestasDocs.entries) e.key: {'estado': e.value.estado, 'obs': e.value.obs},
        },
        'comentario': comentario,
        'reps': [
          for (final r in reps) {'titulo': r.titulo, 'tipo': r.tipo, 'fecha': r.fecha, 'descripcion': r.descripcion, 'de': r.de},
        ],
      };

  void _vaciar() {
    puntos.clear();
    resultado.clear();
    obs.clear();
    fotos.clear();
    previas.clear();
    respuestasDocs.clear();
    reps.clear();
    repsGuardadas.clear();
    comentario = '';
    checkin = 0;
    codigo = '';
    km = '';
    i = 0;
    firmado = null;
    _lote = null;
    _subidas.clear();
  }

  Borrador? _borradorDe(int vehiculoId) {
    final l = local;
    if (l == null || miId <= 0) return null;
    return Borrador(l, clave: 'u${miId}_borrador_checkin_vehiculo_$vehiculoId', vigencia: vigencia);
  }

  /// Lo guardado, salvo las fotos que ya no estén en el teléfono.
  @visibleForTesting
  void restaurar(Map<String, dynamic> b) {
    if (aTexto(b['km']).isNotEmpty) km = aTexto(b['km']);
    void cada(String campo, void Function(int id, dynamic v) poner) {
      for (final e in aMapa(b[campo]).entries) {
        final id = int.tryParse(e.key);
        if (id != null) poner(id, e.value);
      }
    }

    cada('puntos', (id, v) => puntos[id] = aInt(v));
    cada('resultado', (id, v) => resultado[id] = aTexto(v));
    cada('obs', (id, v) => obs[id] = aTexto(v));
    cada('fotos', (id, v) {
      final ruta = aTexto(v);
      if (Borrador.queExisten([ruta]).isNotEmpty) fotos[id] = File(ruta);
    });
    for (final e in aMapa(b['docs']).entries) {
      final x = aMapa(e.value);
      respuestasDocs[e.key] = DocRespuesta(estado: aTexto(x['estado']), obs: aTexto(x['obs']));
    }
    if (aTexto(b['comentario']).isNotEmpty) comentario = aTexto(b['comentario']);
    reps
      ..clear()
      ..addAll([
        for (final r in aListaDeMapas(b['reps']))
          ReparacionPedida(titulo: aTexto(r['titulo']), tipo: aTexto(r['tipo']).isEmpty ? 'correctivo' : aTexto(r['tipo']), fecha: aTexto(r['fecha']), descripcion: aTexto(r['descripcion']), de: aInt(r['de'])),
      ]);
    i = pasos.isEmpty ? 0 : aInt(b['i']).clamp(0, pasos.length - 1);
  }

  /// Lo que estaba por guardarse, se guarda ya: el «atrás» puede venir medio segundo después de la última tecla.
  Future<void> _cerrarBorrador() {
    final b = _borrador;
    if (b == null) return Future<void>.value();
    final guardado = (_hayAlgo || km.isNotEmpty) && fase != FaseInspeccion.listo ? b.guardar(_datos()) : Future<void>.value();
    b.cerrar();
    _borrador = null;
    return guardado;
  }

  /// Los borradores de quien mira, de los vehículos activos.
  Future<void> leerPendientes() async {
    final encontrados = <PendienteInspeccion>[];
    Future<void> mirar(Map<String, dynamic> v) async {
      final d = await _borradorDe(aInt(v['id']))?.leer();
      if (d == null) return;
      final hay = ['puntos', 'resultado', 'obs', 'fotos'].any((k) => aMapa(d[k]).isNotEmpty);
      if (!hay) return;
      encontrados.add(PendienteInspeccion(vehiculo: v, cuando: DateTime.tryParse(aTexto(d['cuando'])) ?? DateTime.now(), hechas: aInt(d['hechas']), total: aInt(d['total']), checkin: aInt(d['checkin'])));
    }

    await Future.wait([for (final v in vehiculos) mirar(v)]);
    encontrados.sort((a, b) => b.cuando.compareTo(a.cuando));
    pendientes = encontrados;
    _avisar();
  }

  /// «Continuar»: al mapa, donde iba.
  Future<String?> continuar(PendienteInspeccion x) => abrirVehiculo(x.vehiculoId, checkin: x.checkin, directo: true);

  /// «Continuar» una guardada en el servidor.
  Future<String?> seguirGuardada(Map<String, dynamic> f) => abrirVehiculo(aInt(f['vehiculo_id']), checkin: aInt(f['id']), directo: true);

  /// «Descartar»: se pierde lo que llevaba, con sus fotos. Lo guardado en el servidor, no.
  Future<void> descartar(PendienteInspeccion x) async {
    await _borradorDe(x.vehiculoId)?.descartar();
    await leerPendientes();
  }

  // ── Moverse ────────────────────────────────────────────────

  void irAlMapa({bool atras = true}) => _ir(FaseInspeccion.mapa, atras: atras);

  void irA(int k) {
    if (k < 0 || k >= pasos.length) return;
    i = k;
    _guardarPronto();
    _ir(FaseInspeccion.pregunta);
  }

  /// La primera sin terminar de esa sección, o la primera de todas si ya está lista.
  void irASeccion(int s) {
    final k = primeraPendiente(s);
    irA(k >= 0 ? k : pasos.indexWhere((p) => p.s == s));
  }

  /// A una pantalla del recorrido, desde el mapa o desde «Revisar».
  void irAFase(FaseInspeccion f) => _ir(f);

  void _despuesDeLasPreguntas() => _ir(docs.isNotEmpty && docsSinResponder > 0 ? FaseInspeccion.docs : FaseInspeccion.reparar);

  /// Seguir. Devuelve lo que hay que decir, o null. «Firma» no avanza: ahí se envía.
  AvisoInspeccion? siguiente() {
    switch (fase) {
      case FaseInspeccion.km:
        if (km.isEmpty) return (texto: 'Anota lo que marca el odómetro.', mal: true);
        _guardarPronto();
        _ir(FaseInspeccion.mapa);
      case FaseInspeccion.mapa:
        final k = primeraPendiente();
        if (k >= 0) {
          irA(k);
        } else {
          _despuesDeLasPreguntas();
        }
      case FaseInspeccion.pregunta:
        final p = paso;
        if (p == null) return null;
        final f = faltaDe(p);
        if (f != null) return (texto: f, mal: true);
        final sig = primeraPendiente(p.s);
        if (sig >= 0) {
          i = sig;
          haciaAtras = false;
          _cambio();
          return null;
        }
        // Terminó la sección: el mapa enseña lo avanzado y deja parar.
        _ir(FaseInspeccion.mapa);
        return (texto: 'Sección lista', mal: false);
      case FaseInspeccion.docs:
        if (docsSinResponder > 0) return (texto: 'Marca sí o no en cada uno.', mal: true);
        _ir(FaseInspeccion.reparar);
      case FaseInspeccion.reparar:
        _ir(FaseInspeccion.revisar);
      case FaseInspeccion.revisar:
        final k = primeraPendiente();
        if (k >= 0) {
          irA(k);
        } else if (docsSinResponder > 0) {
          _ir(FaseInspeccion.docs);
        } else {
          _ir(FaseInspeccion.firma);
        }
      case FaseInspeccion.vehiculos:
      case FaseInspeccion.firma:
      case FaseInspeccion.listo:
        break;
    }
    return null;
  }

  /// Atrás. False si ya no hay nada que retroceder y hay que salir.
  bool atras() {
    if (enviando) return true;
    switch (fase) {
      case FaseInspeccion.firma:
        _ir(FaseInspeccion.revisar, atras: true);
      case FaseInspeccion.revisar:
        _ir(FaseInspeccion.reparar, atras: true);
      case FaseInspeccion.reparar:
        _ir(docs.isNotEmpty ? FaseInspeccion.docs : FaseInspeccion.mapa, atras: true);
      case FaseInspeccion.docs:
      case FaseInspeccion.pregunta:
        _ir(FaseInspeccion.mapa, atras: true);
      case FaseInspeccion.mapa:
      case FaseInspeccion.km:
        if (vinoDeFuera) return false;
        final guardado = _cerrarBorrador();
        vehiculo = null;
        pasos = const [];
        secciones = const [];
        docs = const [];
        _vaciar();
        _ir(FaseInspeccion.vehiculos, atras: true);
        unawaited(guardado.then((_) => leerPendientes()));
      case FaseInspeccion.vehiculos:
      case FaseInspeccion.listo:
        return false;
    }
    return true;
  }

  /// «Revisar otro vehículo», ya enviada esta.
  void otraInspeccion() {
    _borrador = null;
    _vaciar();
    vehiculo = null;
    pasos = const [];
    secciones = const [];
    docs = const [];
    hecho = null;
    _ir(FaseInspeccion.vehiculos);
    unawaited(refrescarInicio());
  }

  // ── Enviar ─────────────────────────────────────────────────

  String get _ruta => checkin > 0 ? '/checkin-vehiculos/$checkin' : '/checkin-vehiculos';

  /// Los campos del formulario web (`formulario()` de la herramienta), sin las fotos: ya están en el lote.
  @visibleForTesting
  Map<String, String> camposDelEnvio(String lote, {bool firmaSigue = false, bool avisarSinFirmar = false}) {
    final c = <String, String>{
      'vehiculo_id': '${aInt(vehiculo?['id'])}',
      'kilometraje_actual': km,
      'observacion_final': comentario,
      'conv': '$conv',
      'fotos_lote': lote,
      if (firmaSigue) 'firma_sigue': '1',
      if (avisarSinFirmar) 'avisar_sin_firmar': '1',
    };
    for (final p in pasos) {
      if (p.esPuntos && puntos[p.id] != null) c['puntos[${p.id}]'] = '${puntos[p.id]}';
      if (p.esSiNo && resultado[p.id] != null) c['resultado[${p.id}]'] = resultado[p.id]!;
      final o = obs[p.id] ?? '';
      if (o.isNotEmpty) c['observacion[${p.id}]'] = o;
    }
    for (final d in docs) {
      final clave = aTexto(d['clave']);
      final r = respuestasDocs[clave];
      final cola = '[${aTexto(d['grupo'])}][${aInt(d['i'])}]';
      c['docs_tools_id$cola'] = '${aInt(d['id'])}';
      c['docs_tools_titulo$cola'] = aTexto(d['titulo']);
      c['docs_tools_detalle$cola'] = aTexto(d['detalle']);
      c['docs_tools_foto$cola'] = aTexto(d['archivo']);
      c['docs_tools_estado$cola'] = r?.estado == 'si' ? 'si' : 'no';
      c['docs_tools_checkin_observacion$cola'] = r?.obs ?? '';
    }
    for (final (k, r) in reps.indexed) {
      c['reparacion_titulo[$k]'] = r.titulo;
      c['reparacion_tipo[$k]'] = r.tipo;
      c['reparacion_fecha[$k]'] = r.fecha;
      c['reparacion_descripcion[$k]'] = r.descripcion;
    }
    return c;
  }

  /// Lo que falta por subir: reintentar no repite las fotos que ya llegaron. La evidencia de lo que va a reparación se le pasa
  /// al taller.
  @visibleForTesting
  List<({String campo, File archivo})> porSubir() {
    final l = <({String campo, File archivo})>[
      for (final e in fotos.entries) (campo: 'foto[${e.key}]', archivo: e.value),
      for (final (k, r) in reps.indexed)
        if (r.de > 0 && fotos[r.de] != null) (campo: 'reparacion_fotos[$k][0]', archivo: fotos[r.de]!),
    ];
    return l.where((x) => _subidas[x.campo] != x.archivo.path).toList();
  }

  static String _mb(num bytes) => (bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',');

  Future<void> _subirFotos(String lote) async {
    final todas = porSubir();
    if (todas.isEmpty) return;
    final int peso;
    try {
      peso = todas.fold<int>(0, (s, x) => s + x.archivo.lengthSync());
    } on FileSystemException {
      throw ApiError(422, 'Una de las fotos ya no está en el teléfono: vuelve a tomarla.');
    }
    var subido = 0;
    var listas = 0;
    void cuenta(int enCurso, num bytes) {
      enviandoAvance = peso > 0 ? min(0.99, (subido + bytes) / peso) : 0;
      enviandoDetalle = '${listas + enCurso} de ${todas.length} fotos · ${_mb(subido + bytes)} de ${_mb(peso)} MB';
      _avisar();
    }

    cuenta(0, 0);
    for (var k = 0; k < todas.length; k += tanda) {
      final parte = todas.sublist(k, min(k + tanda, todas.length));
      final pesoParte = parte.fold<int>(0, (s, x) => s + x.archivo.lengthSync());
      final r = await api.enviarConArchivos(
        _ruta,
        campos: {'solo_fotos_lote': '1', 'fotos_lote': lote},
        archivos: [for (final x in parte) (campo: x.campo, archivo: x.archivo, nombre: 'foto.jpg', tipo: 'image/jpeg')],
        alProgreso: (a) => cuenta((parte.length * a).floor(), pesoParte * a),
      );
      // El lote responde {success, recibidas}, no {ok}.
      if (!aBool(r['success'])) throw ApiError(422, aTexto(r['error']).isEmpty ? 'No se pudieron subir las fotos.' : aTexto(r['error']));
      for (final x in parte) {
        _subidas[x.campo] = x.archivo.path;
      }
      subido += pesoParte;
      listas += parte.length;
      cuenta(0, 0);
    }
  }

  /// Lo que ya llegó al servidor no se vuelve a subir ni a anotar si algo falla después: un reintento no duplica nada.
  void _yaGuardado(Map<String, dynamic> r) {
    checkin = aInt(r['id']);
    codigo = aTexto(r['codigo']);
    for (final e in fotos.entries) {
      previas[e.key] = FotoPrevia(archivo: e.value);
    }
    fotos.clear();
    _subidas.clear();
    _lote = null;
    repsGuardadas.addAll(reps.map((x) => x.titulo));
    reps.clear();
    _guardarPronto();
  }

  /// Enviar. Con [firma], guarda y firma; sin ella, la deja en el servidor para seguirla después. Null si quedó; si no, lo que
  /// hay que decir, y lo respondido sigue aquí.
  Future<String?> enviar({({File archivo, String nombre, String? tipo})? firma}) async {
    if (enviando || vehiculo == null) return null;
    final lote = _lote ??= CheckinEquiposEstado.nuevoLote();
    final nueva = checkin == 0;
    enviando = true;
    enviandoTitulo = 'Subiendo las fotos';
    enviandoTexto = 'No cierres esta pantalla.';
    enviandoDetalle = '';
    enviandoAvance = 0;
    _avisar();
    try {
      await _subirFotos(lote);
      enviandoTitulo = 'Guardando…';
      enviandoTexto = 'Ya subió todo. El sistema está guardando la inspección.';
      enviandoAvance = 1;
      _avisar();
      final r = await api.enviarConArchivos(_ruta, campos: camposDelEnvio(lote, firmaSigue: firma != null, avisarSinFirmar: firma == null && !nueva), archivos: const []);
      if (!aBool(r['success'])) return _fallo(aTexto(r['error']).isEmpty ? 'No se pudo guardar.' : aTexto(r['error']));
      var respuesta = r;
      _yaGuardado(r);
      if (firma != null) {
        enviandoTitulo = 'Guardando la firma…';
        _avisar();
        final f = await api.enviarConArchivos(
          '/checkin-vehiculos/$checkin/firmar',
          campos: {'conv': '$conv'},
          archivos: [(campo: 'firma_chofer', archivo: firma.archivo, nombre: firma.nombre, tipo: firma.tipo)],
        );
        if (!aBool(f['success'])) return _fallo(aTexto(f['error']).isEmpty ? 'No se pudo guardar la firma.' : aTexto(f['error']));
        respuesta = f;
      }
      enviando = false;
      hecho = respuesta;
      final b = _borrador;
      _borrador = null;
      b?.cerrar();
      _ir(FaseInspeccion.listo);
      await b?.descartar();
      return null;
    } on ApiError catch (e) {
      if (e.sinRed) return _fallo('Sin conexión: no se guardó. Lo respondido sigue aquí; vuelve a intentarlo.');
      if (e.status == 413) return _fallo('Las fotos pesan demasiado juntas: vuelve a intentarlo.');
      return _fallo(e.mensaje);
    }
  }

  String _fallo(String t) {
    enviando = false;
    _avisar();
    return t;
  }

  void cerrar() {
    unawaited(_cerrarBorrador());
    _cerrado = true;
  }
}
