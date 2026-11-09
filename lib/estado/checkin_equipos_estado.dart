import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';

// «Checkin de equipos» del ⊞ (app 0.9.18, 4 nov 2026), la herramienta del chat web (`chat/checkin_equipos.blade.php`): la
// persona, su equipo y la auditoría pregunta por pregunta, con frases de un toque, lo no autorizado, revisar y enviar.
//
// Todo es obligatorio aquí (Marcos): toda foto admitida y toda observación, también las de las apps. Lo vuelve a mirar el
// servidor (`Auditoria::registrar` con `todo_obligatorio`), que reconoce la herramienta por el nombre de la ruta.
//
// Guarda con los MISMOS campos del formulario web (`CheckinTelefonosController::guardar`). Las fotos van antes, por tandas
// (`LoteDeFotos`): son unas 30 y PHP tira en silencio las que pasan de 20 por envío. Con `conv` publica la ficha.
//
// Lo hecho se queda en el teléfono, con sus fotos (`Borrador`, por equipo y 3 días como en la web): la app puede cerrarse
// al lado del equipo y se sigue donde iba.

/// Una pregunta, ya en el orden en que se hace. Las apps autorizadas del equipo van al final, como una pregunta más.
class PasoAuditoria {
  const PasoAuditoria({required this.seccion, required this.clave, required this.pregunta, required this.tipo, required this.exigeFoto, this.app = false});

  final String seccion;
  final String clave;
  final String pregunta;

  /// puntos | puntos_foto | sino | foto
  final String tipo;
  final bool exigeFoto;

  /// Una app o un programa autorizado: va en `apps[...]`, no en `puntos[...]`.
  final bool app;

  /// Las de tipo foto no se marcan: valen 10 con la foto y 0 sin ella.
  bool get puntuable => tipo != 'foto';
  bool get esSiNo => tipo == 'sino';
}

/// Una app o un programa que no debería estar: nombre, foto y observación.
class NoAutorizado {
  NoAutorizado({required this.id, required this.nombre, this.obs = '', this.foto});

  final int id;
  final String nombre;
  String obs;
  File? foto;
}

/// Una auditoría a medias en este teléfono: sale arriba de todo al abrir la herramienta.
class PendienteAuditoria {
  const PendienteAuditoria({required this.persona, required this.equipo, required this.cuando, required this.hechas, required this.total});

  final Map<String, dynamic> persona;
  final Map<String, dynamic> equipo;
  final DateTime cuando;
  final int hechas;
  final int total;

  int get equipoId => aInt(equipo['id']);
}

enum FaseAuditoria { personas, equipos, inicio, pregunta, noAutorizadas, revisar, listo }

/// Las frases de un toque, por puntaje. La de otro puntaje ya no dice lo mismo: al cambiar de puntaje se quita.
const frasesPorPuntos = <int, List<String>>{
  10: ['Sin novedad', 'En excelente estado', 'Cumple'],
  8: ['En buen estado', 'Detalle menor'],
  5: ['Necesita atención', 'Desgaste visible'],
  0: ['No cumple', 'Requiere reparación', 'No tiene'],
};
const frasesDeFoto = ['Evidencia tomada', 'Sin novedad'];
const frasesDeApp = <int, List<String>>{
  10: ['Instalada y operativa'],
  8: ['Instalada'],
  5: ['Instalada con fallas'],
  0: ['No está instalada', 'No funciona'],
};
const frasesNoAutorizado = ['Instalada sin autorización', 'Se desinstaló en la revisión'];

/// El color de un porcentaje, los mismos cortes de `Checkin::color`: el de «Revisar» es el que queda al enviar.
String colorDePct(int pct) => pct >= 85 ? '#16a34a' : (pct >= 70 ? '#2563eb' : (pct >= 50 ? '#d97706' : '#dc2626'));

class CheckinEquiposEstado extends ChangeNotifier {
  CheckinEquiposEstado(this.api, {this.conv = 0, this.equipoInicial = 0, this.local, this.miId = 0});

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí si ese chat tiene la herramienta.
  final int conv;

  /// «Auditar este equipo» de Mi panel: se entra directo a él y al volver se sale.
  final int equipoInicial;
  final AlmacenLocal? local;
  final int miId;

  /// Las fotos que van en cada envío: muy por debajo del tope de 20 de PHP.
  static const tanda = 10;

  /// Los borradores duran lo que los de la web.
  static const vigencia = Duration(days: 3);

  bool cargando = false;
  String? error;
  List<Map<String, dynamic>> personas = const [];

  /// Los vehículos con cámara, Wi-Pod o GPS (9 nov 2026), con la MISMA forma que [personas]: el nombre es la placa y el
  /// vehículo, y el cargo, su responsable. Un servidor anterior no los manda.
  List<Map<String, dynamic>> vehiculos = const [];

  /// En qué lista se elige: `personas` o `vehiculos`. El id de una persona y el de un vehículo pueden coincidir.
  String grupo = 'personas';

  /// El servidor sabe de vehículos (manda `vehiculos`, aunque vacío): «Colaboradores / Vehículos» sale SIEMPRE, también
  /// con «Vehículos 0»; escondido, no se sabía dónde estaban hasta registrar el primer equipo.
  bool conVehiculos = false;

  /// Puede registrar equipos (`puede_gestionar`): con 0 vehículos se le ofrece «Registrar equipo».
  bool puedeRegistrar = false;

  /// Las guardadas en el servidor sin finalizar (`EnMiPanel::sinFinalizar`): se cierran en su detalle.
  List<Map<String, dynamic>> sinFinalizar = const [];

  /// Las que quedaron a medias en este teléfono, la más reciente primero.
  List<PendienteAuditoria> pendientes = const [];
  List<(int, String)> escala = const [(10, 'Excelente'), (8, 'Bueno'), (5, 'Regular'), (0, 'Deficiente')];

  FaseAuditoria fase = FaseAuditoria.personas;

  /// La última vuelta fue hacia atrás: la pantalla entra por el otro lado.
  bool haciaAtras = false;

  /// Se está pidiendo el cuestionario del equipo tocado.
  bool abriendoEquipo = false;
  Map<String, dynamic>? persona;
  Map<String, dynamic>? equipo;

  /// «Aplicaciones» o «Programas», con mayúscula.
  String palabra = 'Aplicaciones';

  /// Si al final se preguntan las aplicaciones no autorizadas: los equipos de un vehículo no tienen (9 nov 2026).
  bool pideNoAutorizadas = true;

  /// El equipo va en un vehículo: lo que se audita es del vehículo, con su responsable de ese día si lo hay.
  bool deVehiculo = false;
  int maximo = 0;
  List<PasoAuditoria> pasos = const [];

  /// La pregunta en pantalla.
  int i = 0;
  final puntos = <String, int>{};
  final obs = <String, String>{};
  final fotos = <String, File>{};
  final noAutorizados = <NoAutorizado>[];
  String observacionFinal = '';

  /// Cuántas respondidas tenía el borrador al abrirlo, o null si no hay nada a medias.
  int? medias;

  bool enviando = false;

  /// Lo que dice la ventana del envío.
  String enviandoTitulo = '';
  String enviandoTexto = '';
  String enviandoDetalle = '';
  double enviandoAvance = 0;

  /// La respuesta del guardado: id, codigo, pct, color, estado.
  Map<String, dynamic>? hecho;

  Borrador? _borrador;
  String? _lote;

  /// Lo que ya llegó al lote, para que reintentar no repita las fotos.
  final _subidas = <String, String>{};
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  PasoAuditoria? get paso => fase == FaseAuditoria.pregunta && i >= 0 && i < pasos.length ? pasos[i] : null;
  bool get enAuditoria => fase == FaseAuditoria.pregunta || fase == FaseAuditoria.noAutorizadas || fase == FaseAuditoria.revisar;

  /// Se está eligiendo entre los vehículos.
  bool get enVehiculos => grupo == 'vehiculos' && conVehiculos;

  /// La lista del grupo elegido.
  List<Map<String, dynamic>> get delGrupo => enVehiculos ? vehiculos : personas;

  /// [p] es un vehículo de la flota, no un colaborador.
  bool esVehiculo(Map<String, dynamic>? p) => p != null && vehiculos.any((v) => identical(v, p));

  /// Cambiar entre colaboradores y vehículos.
  void elegirGrupo(String g) {
    if (g == grupo) return;
    grupo = g;
    _avisar();
  }

  /// «programas» o «aplicaciones», para las frases.
  String get palabraMinuscula => palabra.toLowerCase();
  bool get palabraFemenina => palabra.startsWith('Aplic');

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('/checkin-equipos/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
    if (error == null && equipoInicial > 0) await _entrarAlInicial();
  }

  /// Sin la pantalla de carga: al volver de finalizar una guardada.
  Future<void> refrescarInicio() async {
    try {
      leer(await api.get('/checkin-equipos/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
      _avisar();
    } on ApiError {
      // Lo que ya se ve sigue valiendo.
    }
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    personas = aListaDeMapas(r['personas']);
    vehiculos = aListaDeMapas(r['vehiculos']);
    conVehiculos = r.containsKey('vehiculos');
    puedeRegistrar = aBool(r['puede_gestionar']);
    if (!conVehiculos) {
      grupo = 'personas';
    } else if (personas.isEmpty && vehiculos.isNotEmpty) {
      grupo = 'vehiculos';
    }
    sinFinalizar = aListaDeMapas(r['sin_finalizar']);
    final e = r['escala'];
    if (e is List) {
      final leida = [
        for (final x in e)
          if (x is List && x.length >= 2) (aInt(x[0]), aTexto(x[1])),
      ];
      if (leida.isNotEmpty) escala = leida;
    }
  }

  Future<void> _entrarAlInicial() async {
    for (final p in [...personas, ...vehiculos]) {
      for (final q in aListaDeMapas(p['equipos'])) {
        if (aInt(q['id']) == equipoInicial) {
          persona = p;
          grupo = esVehiculo(p) ? 'vehiculos' : 'personas';
          final fallo = await elegirEquipo(q);
          if (fallo != null) {
            error = fallo;
            _avisar();
          }
          return;
        }
      }
    }
    error = 'Ese equipo no se puede auditar: tiene que estar activo y tener responsable, o estar instalado en un vehículo.';
    _avisar();
  }

  /// Quienes coinciden con [q] en el grupo elegido, sin mirar los acentos: por nombre, cargo, equipo o código, y un
  /// vehículo también por su placa y su responsable.
  List<Map<String, dynamic>> personasCon(String q) {
    final b = sinAcentos(q).trim();
    final lista = delGrupo;
    if (b.isEmpty) return lista;
    return [
      for (final p in lista)
        if (sinAcentos([
          aTexto(p['nombre']),
          aTexto(p['cargo']),
          aTexto(p['placa']),
          aTexto(p['responsable']),
          for (final e in aListaDeMapas(p['equipos'])) '${aTexto(e['nombre'])} ${aTexto(e['codigo'])}',
        ].join(' '))
            .contains(b))
          p,
    ];
  }

  /// Con un solo equipo se entra directo a él. Devuelve lo que falló, o null.
  Future<String?> elegirPersona(Map<String, dynamic> p) async {
    persona = p;
    final suyos = aListaDeMapas(p['equipos']);
    if (suyos.length == 1) return elegirEquipo(suyos.first);
    _ir(FaseAuditoria.equipos);
    return null;
  }

  /// Con [directo] («Continuar»), a la pregunta donde iba si hay algo hecho.
  Future<String?> elegirEquipo(Map<String, dynamic> e, {bool directo = false}) async {
    if (abriendoEquipo) return null;
    abriendoEquipo = true;
    _avisar();
    try {
      final d = await api.get('/checkin-equipos/equipo/${aInt(e['id'])}');
      if (d['ok'] == false) return aTexto(d['msg']).isEmpty ? 'Ese equipo no se puede auditar.' : aTexto(d['msg']);
      equipo = e;
      leerCuestionario(d);
      await _abrirBorrador(aInt(e['id']));
      _ir(directo && _hayAlgo ? FaseAuditoria.pregunta : FaseAuditoria.inicio);
      return null;
    } on ApiError catch (x) {
      return x.sinRed ? 'No se pudo abrir ese equipo. Revisa la conexión.' : x.mensaje;
    } finally {
      abriendoEquipo = false;
      _avisar();
    }
  }

  @visibleForTesting
  void leerCuestionario(Map<String, dynamic> d) {
    palabra = aTexto(d['palabra']).isEmpty ? 'Aplicaciones' : aTexto(d['palabra']);
    maximo = aInt(d['maximo']);
    // Un servidor anterior al 9 nov 2026 no lo dice: siempre las pedía.
    pideNoAutorizadas = d.containsKey('pide_no_autorizadas') ? aBool(d['pide_no_autorizadas']) : true;
    deVehiculo = aBool(d['de_vehiculo']);
    final lista = <PasoAuditoria>[];
    for (final s in aListaDeMapas(d['secciones'])) {
      // Sin el emoji con que empiezan las secciones de SIGEH.
      final nombre = aTexto(s['seccion']).replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '');
      for (final p in aListaDeMapas(s['preguntas'])) {
        lista.add(PasoAuditoria(seccion: nombre, clave: aTexto(p['clave']), pregunta: aTexto(p['pregunta']), tipo: aTexto(p['tipo']), exigeFoto: aBool(p['exige_foto'])));
      }
    }
    final seccionApps = '$palabra autorizad${palabraFemenina ? 'a' : 'o'}s';
    for (final a in aListaDeMapas(d['apps'])) {
      lista.add(PasoAuditoria(seccion: seccionApps, clave: aTexto(a['clave']), pregunta: aTexto(a['nombre']), tipo: 'puntos', exigeFoto: false, app: true));
    }
    pasos = lista;
  }

  void _ir(FaseAuditoria f, {bool atras = false}) {
    fase = f;
    haciaAtras = atras;
    _avisar();
  }

  // ── Las respuestas ─────────────────────────────────────────

  /// Lo que vale ahora: las de foto, 10 con ella.
  int? puntosDe(PasoAuditoria p) => p.puntuable ? puntos[p.clave] : (fotos[p.clave] != null ? 10 : 0);

  /// Lo que falta en una pregunta para seguir, o null.
  String? faltaDe(PasoAuditoria p) {
    if (p.puntuable && puntos[p.clave] == null) return 'Marca cómo está.';
    if (p.exigeFoto && fotos[p.clave] == null) return 'Falta la foto.';
    if ((obs[p.clave] ?? '').trim().isEmpty) return 'Falta la observación.';
    return null;
  }

  bool completa(PasoAuditoria p) => faltaDe(p) == null;

  String? faltaNoAutorizados() {
    for (final n in noAutorizados) {
      if (n.foto == null) return 'Falta la foto de «${n.nombre}».';
      if (n.obs.trim().isEmpty) return 'Falta la observación de «${n.nombre}».';
    }
    return null;
  }

  int get hechas => pasos.where(completa).length;
  int get totalFotos => fotos.length + noAutorizados.where((n) => n.foto != null).length;
  int get puntaje => pasos.fold(0, (s, p) => s + (puntosDe(p) ?? 0));
  int get porcentaje => maximo > 0 ? (puntaje / maximo * 100).round() : 0;

  /// Las que salieron flojas: 5 puntos o menos, para volver a mirarlas antes de enviar.
  List<int> get flojas => [
        for (var k = 0; k < pasos.length; k++)
          if ((puntosDe(pasos[k]) ?? 0) <= 5) k,
      ];

  /// Cada sección con su primera pregunta, sus puntos y cuántas lleva hechas.
  List<({String seccion, int desde, int n, int hechas, int puntos})> get secciones {
    final out = <({String seccion, int desde, int n, int hechas, int puntos})>[];
    for (var k = 0; k < pasos.length; k++) {
      final p = pasos[k];
      final ultima = out.isEmpty ? null : out.last;
      final suma = (puntos: puntosDe(p) ?? 0, hecha: completa(p) ? 1 : 0);
      if (ultima == null || ultima.seccion != p.seccion) {
        out.add((seccion: p.seccion, desde: k, n: 1, hechas: suma.hecha, puntos: suma.puntos));
      } else {
        out[out.length - 1] = (seccion: ultima.seccion, desde: ultima.desde, n: ultima.n + 1, hechas: ultima.hechas + suma.hecha, puntos: ultima.puntos + suma.puntos);
      }
    }
    return out;
  }

  /// Las frases de esa pregunta según lo marcado. Sin marcar todavía, ninguna.
  List<String> frasesDe(PasoAuditoria p) {
    if (!p.puntuable) return frasesDeFoto;
    final v = puntos[p.clave];
    if (v == null) return const [];
    return (p.app ? frasesDeApp : frasesPorPuntos)[v] ?? const [];
  }

  void marcar(PasoAuditoria p, int v) {
    puntos[p.clave] = v;
    // La frase de otro puntaje ya no dice lo mismo: se quita; lo que escribió a mano, no.
    final o = obs[p.clave];
    if (o != null && [...frasesPorPuntos.values, ...frasesDeApp.values].any((l) => l.contains(o))) obs.remove(p.clave);
    _cambio();
  }

  void escribir(PasoAuditoria p, String t) {
    obs[p.clave] = t;
    _cambio();
  }

  Future<void> ponerFoto(PasoAuditoria p, File f) async {
    fotos[p.clave] = await _copia(f);
    _cambio();
  }

  void quitarFoto(PasoAuditoria p) {
    fotos.remove(p.clave);
    _cambio();
  }

  /// Agregar lo no autorizado. False si venía vacío.
  bool agregarNoAutorizado(String nombre) {
    final n = nombre.trim();
    if (n.isEmpty) return false;
    final id = noAutorizados.fold<int>(0, (m, x) => max(m, x.id)) + 1;
    noAutorizados.add(NoAutorizado(id: id, nombre: n));
    _cambio();
    return true;
  }

  void quitarNoAutorizado(NoAutorizado n) {
    noAutorizados.remove(n);
    _cambio();
  }

  void escribirNoAutorizado(NoAutorizado n, String t) {
    n.obs = t;
    _cambio();
  }

  Future<void> ponerFotoNoAutorizado(NoAutorizado n, File f) async {
    n.foto = await _copia(f);
    _cambio();
  }

  void quitarFotoNoAutorizado(NoAutorizado n) {
    n.foto = null;
    _cambio();
  }

  void escribirFinal(String t) {
    observacionFinal = t;
    _borrador?.guardarPronto(_datos);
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

  void _cambio() {
    _borrador?.guardarPronto(_datos);
    _avisar();
  }

  // ── El borrador ────────────────────────────────────────────

  bool get _hayAlgo => puntos.isNotEmpty || obs.isNotEmpty || fotos.isNotEmpty || noAutorizados.isNotEmpty || observacionFinal.isNotEmpty;

  Map<String, dynamic> _datos() => {
        'cuando': DateTime.now().toIso8601String(),
        'hechas': hechas,
        'total': pasos.length,
        'i': i,
        'puntos': puntos,
        'obs': obs,
        'fotos': {for (final e in fotos.entries) e.key: e.value.path},
        'final': observacionFinal,
        'no_autorizados': [
          for (final n in noAutorizados) {'id': n.id, 'nombre': n.nombre, 'obs': n.obs, 'foto': n.foto?.path ?? ''},
        ],
      };

  void _vaciar() {
    puntos.clear();
    obs.clear();
    fotos.clear();
    noAutorizados.clear();
    observacionFinal = '';
    i = 0;
  }

  Borrador? _borradorDe(int equipoId) {
    final l = local;
    if (l == null || miId <= 0) return null;
    return Borrador(l, clave: 'u${miId}_borrador_checkin_equipo_$equipoId', vigencia: vigencia);
  }

  Future<void> _abrirBorrador(int equipoId) async {
    await _cerrarBorrador();
    _vaciar();
    medias = null;
    final b = _borradorDe(equipoId);
    if (b == null) return;
    _borrador = b;
    final d = await b.leer();
    if (d == null) return;
    restaurar(d);
    medias = _hayAlgo ? hechas : null;
  }

  /// Lo guardado, salvo las fotos que ya no estén en el teléfono.
  @visibleForTesting
  void restaurar(Map<String, dynamic> d) {
    for (final e in aMapa(d['puntos']).entries) {
      puntos[e.key] = aInt(e.value);
    }
    for (final e in aMapa(d['obs']).entries) {
      obs[e.key] = aTexto(e.value);
    }
    for (final e in aMapa(d['fotos']).entries) {
      final ruta = aTexto(e.value);
      if (Borrador.queExisten([ruta]).isNotEmpty) fotos[e.key] = File(ruta);
    }
    observacionFinal = aTexto(d['final']);
    for (final n in aListaDeMapas(d['no_autorizados'])) {
      final ruta = aTexto(n['foto']);
      noAutorizados.add(NoAutorizado(
        id: aInt(n['id']),
        nombre: aTexto(n['nombre']),
        obs: aTexto(n['obs']),
        foto: Borrador.queExisten([ruta]).isNotEmpty ? File(ruta) : null,
      ));
    }
    i = pasos.isEmpty ? 0 : aInt(d['i']).clamp(0, pasos.length - 1);
  }

  /// Lo que estaba por guardarse, se guarda ya: el «atrás» puede venir medio segundo después de la última tecla.
  Future<void> _cerrarBorrador() {
    final b = _borrador;
    if (b == null) return Future<void>.value();
    final guardado = _hayAlgo && fase != FaseAuditoria.listo ? b.guardar(_datos()) : Future<void>.value();
    b.cerrar();
    _borrador = null;
    return guardado;
  }

  /// Los borradores de quien mira, de los equipos que se pueden auditar. Una pregunta marcada sin su foto ya es trabajo
  /// hecho aunque no cuente como respondida: por eso se mira lo que hay, no la cuenta.
  Future<void> leerPendientes() async {
    final encontrados = <PendienteAuditoria>[];
    Future<void> mirar(Map<String, dynamic> p, Map<String, dynamic> q) async {
      final d = await _borradorDe(aInt(q['id']))?.leer();
      if (d == null) return;
      final hay = aMapa(d['puntos']).isNotEmpty || aMapa(d['obs']).isNotEmpty || aMapa(d['fotos']).isNotEmpty || aListaDeMapas(d['no_autorizados']).isNotEmpty;
      if (!hay) return;
      encontrados.add(PendienteAuditoria(persona: p, equipo: q, cuando: DateTime.tryParse(aTexto(d['cuando'])) ?? DateTime.now(), hechas: aInt(d['hechas']), total: aInt(d['total'])));
    }

    await Future.wait([
      for (final p in [...personas, ...vehiculos])
        for (final q in aListaDeMapas(p['equipos'])) mirar(p, q),
    ]);
    encontrados.sort((a, b) => b.cuando.compareTo(a.cuando));
    pendientes = encontrados;
    _avisar();
  }

  /// «Continuar»: directo a la pregunta donde iba.
  Future<String?> continuar(PendienteAuditoria x) {
    persona = x.persona;
    if (vehiculos.isNotEmpty) grupo = esVehiculo(x.persona) ? 'vehiculos' : 'personas';
    return elegirEquipo(x.equipo, directo: true);
  }

  /// «Descartar»: se pierde lo que llevaba, con sus fotos.
  Future<void> descartar(PendienteAuditoria x) async {
    await _borradorDe(x.equipoId)?.descartar();
    await leerPendientes();
  }

  /// «Empezar de cero»: fuera lo guardado y sus fotos.
  Future<void> empezarDeCero() async {
    await _borrador?.descartar();
    _vaciar();
    medias = null;
    _subidas.clear();
    _lote = null;
    _avisar();
  }

  // ── Moverse ────────────────────────────────────────────────

  /// Seguir. Devuelve lo que falta, o null si pasó. «Revisar» no avanza: ahí se envía.
  String? siguiente() {
    switch (fase) {
      case FaseAuditoria.inicio:
        _ir(FaseAuditoria.pregunta);
      case FaseAuditoria.pregunta:
        final p = paso;
        if (p == null) return null;
        final f = faltaDe(p);
        if (f != null) return f;
        if (i < pasos.length - 1) {
          i++;
          haciaAtras = false;
          _cambio();
        } else {
          _ir(pideNoAutorizadas ? FaseAuditoria.noAutorizadas : FaseAuditoria.revisar);
        }
      case FaseAuditoria.noAutorizadas:
        final f = faltaNoAutorizados();
        if (f != null) return f;
        _ir(FaseAuditoria.revisar);
      default:
        break;
    }
    return null;
  }

  /// Atrás. False si ya no hay nada que retroceder y hay que salir.
  bool atras() {
    if (enviando) return true;
    switch (fase) {
      case FaseAuditoria.revisar:
        if (pideNoAutorizadas) {
          _ir(FaseAuditoria.noAutorizadas, atras: true);
        } else {
          i = max(0, pasos.length - 1);
          _ir(FaseAuditoria.pregunta, atras: true);
        }
      case FaseAuditoria.noAutorizadas:
        i = max(0, pasos.length - 1);
        _ir(FaseAuditoria.pregunta, atras: true);
      case FaseAuditoria.pregunta:
        if (i > 0) {
          i--;
          _borrador?.guardarPronto(_datos);
          haciaAtras = true;
          _avisar();
        } else {
          medias = _hayAlgo ? hechas : null;
          _ir(FaseAuditoria.inicio, atras: true);
        }
      case FaseAuditoria.inicio:
        if (equipoInicial > 0) return false;
        final guardado = _cerrarBorrador();
        final varios = aListaDeMapas(persona?['equipos']).length > 1;
        equipo = null;
        if (!varios) persona = null;
        _vaciar();
        _ir(varios ? FaseAuditoria.equipos : FaseAuditoria.personas, atras: true);
        unawaited(guardado.then((_) => leerPendientes()));
      case FaseAuditoria.equipos:
        persona = null;
        _ir(FaseAuditoria.personas, atras: true);
        unawaited(leerPendientes());
      case FaseAuditoria.personas:
      case FaseAuditoria.listo:
        return false;
    }
    return true;
  }

  /// A esa pregunta, desde el índice o desde «Revisar».
  void irA(int k) {
    if (k < 0 || k >= pasos.length) return;
    i = k;
    _ir(FaseAuditoria.pregunta, atras: true);
  }

  /// «Auditar otro equipo», ya enviada esta.
  void otraAuditoria() {
    _borrador = null;
    _vaciar();
    persona = null;
    equipo = null;
    pasos = const [];
    medias = null;
    hecho = null;
    _lote = null;
    _subidas.clear();
    _ir(FaseAuditoria.personas);
    unawaited(refrescarInicio());
  }

  // ── Enviar ─────────────────────────────────────────────────

  /// La clave del lote: 16-64 de `[A-Za-z0-9_-]` (`LoteDeFotos::valido`).
  static String nuevoLote() {
    const letras = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final r = Random.secure();
    return 'L${List.generate(39, (_) => letras[r.nextInt(letras.length)]).join()}';
  }

  /// Los campos del formulario web (`formulario()` de la herramienta), sin las fotos: ya están en el lote.
  @visibleForTesting
  Map<String, String> camposDelEnvio(String lote) {
    final c = <String, String>{
      'telefono_id': '${aInt(equipo?['id'])}',
      'finalizar': '1',
      'observacion_final': observacionFinal.trim(),
      'conv': '$conv',
    };
    for (final p in pasos) {
      final o = (obs[p.clave] ?? '').trim();
      if (p.app) {
        c['apps[${p.clave}]'] = '${puntos[p.clave] ?? ''}';
        c['apps_obs[${p.clave}]'] = o;
        continue;
      }
      if (p.puntuable) c['puntos[${p.clave}]'] = '${puntos[p.clave] ?? ''}';
      c['obs[${p.clave}]'] = o;
    }
    for (final n in pideNoAutorizadas ? noAutorizados : const <NoAutorizado>[]) {
      c['apps_no_aut_nombre[${n.id}]'] = n.nombre;
      c['apps_no_aut_obs[${n.id}]'] = n.obs.trim();
    }
    c['fotos_lote'] = lote;
    return c;
  }

  /// Lo que falta por subir: reintentar no repite las fotos que ya llegaron.
  List<({String campo, File archivo})> _porSubir() {
    final l = <({String campo, File archivo})>[
      for (final p in pasos)
        if (fotos[p.clave] != null) (campo: 'foto[${p.clave}]', archivo: fotos[p.clave]!),
      for (final n in pideNoAutorizadas ? noAutorizados : const <NoAutorizado>[])
        if (n.foto != null) (campo: 'noaut[${n.id}]', archivo: n.foto!),
    ];
    return l.where((x) => _subidas[x.campo] != x.archivo.path).toList();
  }

  static String _mb(num bytes) => (bytes / 1048576).toStringAsFixed(1).replaceAll('.', ',');

  Future<void> _subirFotos(String lote) async {
    final todas = _porSubir();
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
        '/checkin-equipos',
        campos: {'solo_fotos_lote': '1', 'fotos_lote': lote},
        archivos: [for (final x in parte) (campo: x.campo, archivo: x.archivo, nombre: 'foto.jpg', tipo: 'image/jpeg')],
        alProgreso: (a) => cuenta((parte.length * a).floor(), pesoParte * a),
      );
      if (r['ok'] == false) throw ApiError(422, aTexto(r['msg']).isEmpty ? 'No se pudieron subir las fotos.' : aTexto(r['msg']));
      for (final x in parte) {
        _subidas[x.campo] = x.archivo.path;
      }
      subido += pesoParte;
      listas += parte.length;
      cuenta(0, 0);
    }
  }

  /// Enviar. Null si quedó; si no, lo que hay que decir, y vuelve a la pregunta que falta.
  Future<String?> enviar() async {
    if (enviando || equipo == null) return null;
    final k = pasos.indexWhere((p) => !completa(p));
    if (k >= 0) {
      final f = faltaDe(pasos[k]);
      irA(k);
      return f;
    }
    final fn = pideNoAutorizadas ? faltaNoAutorizados() : null;
    if (fn != null) {
      _ir(FaseAuditoria.noAutorizadas, atras: true);
      return fn;
    }
    final lote = _lote ??= nuevoLote();
    enviando = true;
    enviandoTitulo = 'Subiendo las fotos';
    enviandoTexto = 'No cierres esta pantalla.';
    enviandoDetalle = '';
    enviandoAvance = 0;
    _avisar();
    try {
      await _subirFotos(lote);
      enviandoTitulo = 'Guardando…';
      enviandoTexto = 'Ya subió todo. El sistema está guardando la auditoría.';
      enviandoAvance = 1;
      _avisar();
      final r = await api.enviarConArchivos('/checkin-equipos', campos: camposDelEnvio(lote), archivos: const []);
      enviando = false;
      if (!aBool(r['success'])) {
        _avisar();
        return aTexto(r['error']).isEmpty ? 'No se pudo guardar.' : aTexto(r['error']);
      }
      hecho = r;
      final b = _borrador;
      _borrador = null;
      b?.cerrar();
      _ir(FaseAuditoria.listo);
      await b?.descartar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      if (e.sinRed) return 'Sin conexión: no se guardó. Lo respondido sigue aquí; vuelve a intentarlo.';
      if (e.status == 413) return 'Las fotos pesan demasiado juntas: vuelve a intentarlo.';
      return e.mensaje;
    }
  }

  void cerrar() {
    unawaited(_cerrarBorrador());
    _cerrado = true;
  }
}

/// «hace 20 min», «ayer»: lo que lleva sin tocarse un borrador.
String haceCuanto(DateTime t, [DateTime? ahora]) {
  final min = (ahora ?? DateTime.now()).difference(t).inMinutes;
  if (min < 2) return 'hace un momento';
  if (min < 60) return 'hace $min min';
  final h = (min / 60).round();
  if (h < 24) return 'hace $h ${h == 1 ? 'hora' : 'horas'}';
  return h < 48 ? 'ayer' : 'hace ${(h / 24).round()} días';
}

/// Sin mayúsculas ni acentos, para buscar.
String sinAcentos(String t) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñ';
  const a = 'aaaaaeeeeiiiiooooouuuun';
  final b = StringBuffer();
  for (final c in t.toLowerCase().split('')) {
    final k = de.indexOf(c);
    b.write(k >= 0 ? a[k] : c);
  }
  return b.toString();
}
