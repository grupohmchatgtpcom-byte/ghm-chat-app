import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';
import 'checkin_equipos_estado.dart' show CheckinEquiposEstado, sinAcentos;

// «Checkin de llaves» del ⊞ (app 0.9.35, 11 nov 2026), hermano de «Checkin de equipos»: se elige el juego de llaves y se
// revisa puerta por puerta, con la foto de la puerta con su llave y cómo está (Bueno, Regular o Malo; Regular y Malo
// piden qué le pasa). El resultado del checkin es el de la peor puerta.
//
// Guarda en `checkin-llaves` (el mismo contrato que la web): las fotos van antes, por tandas de 10 (`solo_fotos_lote`), y
// luego el guardado con el mismo lote. Con `conv` el servidor publica la ficha `checkin_llave` en ese grupo.
//
// Lo hecho se queda en el teléfono con sus fotos (`Borrador`, por juego y 3 días, como equipos): la app puede cerrarse
// delante de una puerta y se sigue donde iba.

/// Una puerta de un juego (`puertas_detalle` del juego): su nombre y sus fotos de referencia, rutas relativas del sitio.
class PuertaDelJuego {
  const PuertaDelJuego({required this.id, required this.orden, required this.nombre, this.fotoPuerta = '', this.fotoLlave = ''});

  factory PuertaDelJuego.fromJson(Map<String, dynamic> j) => PuertaDelJuego(
        id: aInt(j['id']),
        orden: aInt(j['orden']),
        nombre: aTexto(j['nombre']),
        fotoPuerta: aTexto(j['foto_puerta']),
        fotoLlave: aTexto(j['foto_llave']),
      );

  final int id;
  final int orden;
  final String nombre;
  final String fotoPuerta;
  final String fotoLlave;
}

/// Las puertas de un juego, por su `orden`. Vienen en `puertas_detalle`; `puertas` es cuántas son (si un servidor la
/// mandara ahí como lista, también se lee).
List<PuertaDelJuego> puertasDelJuego(Map<String, dynamic> j) {
  final cruda = j['puertas_detalle'] is List ? j['puertas_detalle'] : (j['puertas'] is List ? j['puertas'] : const []);
  final lista = [
    for (final (k, p) in aListaDeMapas(cruda).map(PuertaDelJuego.fromJson).indexed)
      if (p.id > 0) (k, p),
  ];
  // Estable: dos con el mismo orden quedan como llegaron.
  lista.sort((a, b) {
    final c = a.$2.orden.compareTo(b.$2.orden);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final x in lista) x.$2];
}

/// Cuántas puertas abre un juego: `puertas` es el número (y si llegara la lista, su largo).
int cuantasPuertas(Map<String, dynamic> j) => j['puertas'] is List ? (j['puertas'] as List).length : aInt(j['puertas']);

/// Cómo puede estar una puerta: su clave, lo que dice y su puntaje para [BotonPuntos], que le da el color (10 verde,
/// 5 ámbar, 0 rojo: los de la web).
const estadosDePuerta = [
  (clave: 'bueno', texto: 'Bueno', puntos: 10),
  (clave: 'regular', texto: 'Regular', puntos: 5),
  (clave: 'malo', texto: 'Malo', puntos: 0),
];

/// Las frases de un toque de lo que le pasa a una puerta, según cómo está. Bueno no pide nada. Son las MISMAS de la herramienta
/// web (`FRASES` de `chat/checkin_llaves`) y de la página del PC (`checkin_llaves/checkin`): si cambian, cambian en las tres.
const frasesDePuerta = <String, List<String>>{
  'regular': ['Cuesta abrir', 'La llave está gastada', 'La cerradura está dura', 'Hay que lubricarla'],
  'malo': ['No abre', 'La llave no entra', 'La cerradura está dañada', 'Falta la llave', 'La puerta está dañada'],
};

/// El resultado de un checkin: el de la peor puerta (con alguna mala, malo; si no, con alguna regular, regular).
String peorEstado(Iterable<String?> estados) {
  final l = estados.toList();
  if (l.contains('malo')) return 'malo';
  if (l.contains('regular')) return 'regular';
  return 'bueno';
}

String textoDeEstado(String e) => switch (e) {
      'bueno' => 'Bueno',
      'regular' => 'Regular',
      'malo' => 'Malo',
      _ => e,
    };

/// El color de cada resultado, el del servidor.
String hexDeEstado(String e) => switch (e) {
      'malo' => '#b91c1c',
      'regular' => '#b45309',
      _ => '#15803d',
    };

/// Un checkin a medias en este teléfono: sale arriba de todo al abrir la herramienta.
class PendienteLlaves {
  const PendienteLlaves({required this.juego, required this.cuando, required this.hechas, required this.total});

  final Map<String, dynamic> juego;
  final DateTime cuando;
  final int hechas;
  final int total;

  int get juegoId => aInt(juego['id']);
}

enum FaseLlaves { juegos, inicio, puerta, revisar, listo }

class CheckinLlavesEstado extends ChangeNotifier {
  CheckinLlavesEstado(this.api, {this.conv = 0, this.juegoInicial = 0, this.local, this.miId = 0}) : entradaDirecta = juegoInicial > 0;

  final Api api;

  /// El chat desde donde se abrió: la ficha sale ahí si ese chat tiene la herramienta.
  final int conv;

  /// «Hacer checkin» de un juego en Mi panel: se entra directo a él y al volver se sale.
  final int juegoInicial;
  final AlmacenLocal? local;
  final int miId;

  /// Se entró directo a un juego: el «atrás» desde su inicio cierra la herramienta. «Revisar otro juego» lo apaga.
  bool entradaDirecta;

  /// Las fotos que van en cada envío: muy por debajo del tope de 20 de PHP.
  static const tanda = 10;

  /// Los borradores duran lo que los de equipos.
  static const vigencia = Duration(days: 3);

  static const _ruta = '/checkin-llaves';

  bool cargando = false;
  String? error;
  bool puedeGestionar = false;

  /// Los juegos activos, por ubicación (JuegoFila).
  List<Map<String, dynamic>> juegos = const [];

  /// Los que quedaron a medias en este teléfono, el más reciente primero.
  List<PendienteLlaves> pendientes = const [];

  FaseLlaves fase = FaseLlaves.juegos;

  /// La última vuelta fue hacia atrás: la pantalla entra por el otro lado.
  bool haciaAtras = false;

  /// Se está pidiendo el juego tocado.
  bool abriendo = false;

  /// El juego que se revisa (JuegoDetalle) y sus puertas.
  Map<String, dynamic>? juego;
  List<PuertaDelJuego> puertas = const [];

  /// La puerta en pantalla.
  int i = 0;
  final estados = <int, String>{};
  final obs = <int, String>{};
  final fotos = <int, File>{};
  String observacionFinal = '';

  /// Cuántas puertas tenía listas el borrador al abrirlo, o null si no hay nada a medias.
  int? medias;

  bool enviando = false;

  /// Lo que dice la ventana del envío.
  String enviandoTitulo = '';
  String enviandoTexto = '';
  String enviandoDetalle = '';
  double enviandoAvance = 0;

  /// La respuesta del guardado: id, codigo, resultado, resultado_texto, color.
  Map<String, dynamic>? hecho;

  /// Lo que se le dice al chat al cerrar la herramienta: el último checkin enviado o el último juego registrado.
  String? aviso;

  Borrador? _borrador;
  String? _lote;

  /// Lo que ya llegó al lote, para que reintentar no repita las fotos.
  final _subidas = <String, String>{};
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  PuertaDelJuego? get puerta => fase == FaseLlaves.puerta && i >= 0 && i < puertas.length ? puertas[i] : null;

  /// Revisando las puertas o la lista final: arriba va la barra de avance.
  bool get enCheckin => fase == FaseLlaves.puerta || fase == FaseLlaves.revisar;

  Future<void> abrir() async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leer(await api.get('$_ruta/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
      // Con un juego de entrada, la carga sigue hasta tenerlo: sin la lista asomando un instante.
      if (entradaDirecta && fase == FaseLlaves.juegos) {
        final fallo = await elegirJuego(juegoInicial);
        if (fallo != null) error = fallo;
      }
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  /// Sin la pantalla de carga: al volver de registrar un juego o tras enviar.
  Future<void> refrescarInicio() async {
    try {
      leer(await api.get('$_ruta/inicio', query: {'conv': '$conv'}));
      await leerPendientes();
      _avisar();
    } on ApiError {
      // Lo que ya se ve sigue valiendo.
    }
  }

  @visibleForTesting
  void leer(Map<String, dynamic> r) {
    puedeGestionar = aBool(r['puede_gestionar']);
    juegos = aListaDeMapas(r['juegos']);
  }

  /// Los juegos que coinciden con [q], sin mirar los acentos: por ubicación, dirección o código.
  List<Map<String, dynamic>> juegosCon(String q) {
    final b = sinAcentos(q).trim();
    if (b.isEmpty) return juegos;
    return [
      for (final j in juegos)
        if (sinAcentos('${aTexto(j['ubicacion'])} ${aTexto(j['direccion'])} ${aTexto(j['codigo'])}').contains(b)) j,
    ];
  }

  /// Abre el juego [id] para revisarlo. Con [directo] («Continuar»), a la puerta donde iba si hay algo hecho. Devuelve lo
  /// que falló, o null.
  Future<String?> elegirJuego(int id, {bool directo = false}) async {
    if (abriendo) return null;
    abriendo = true;
    _avisar();
    try {
      final d = await api.get('$_ruta/juego/$id');
      if (d['ok'] == false) return aTexto(d['msg']).isEmpty ? 'Ese juego no se puede revisar.' : aTexto(d['msg']);
      final j = d['juego'] is Map ? aMapa(d['juego']) : d;
      if (j.containsKey('puede_revisar') && !aBool(j['puede_revisar'])) {
        return aTexto(j['estado']) == 'desincorporado' ? 'Ese juego está desincorporado: ya no se revisa.' : 'No tienes permiso para revisar ese juego.';
      }
      final lista = puertasDelJuego(j);
      if (lista.isEmpty) return 'Ese juego no tiene puertas registradas: edítalo y agrégale sus puertas.';
      juego = j;
      puertas = lista;
      await _abrirBorrador(id);
      _ir(directo && _hayAlgo ? FaseLlaves.puerta : FaseLlaves.inicio);
      return null;
    } on ApiError catch (x) {
      return x.sinRed ? 'No se pudo abrir ese juego. Revisa la conexión.' : x.mensaje;
    } finally {
      abriendo = false;
      _avisar();
    }
  }

  /// Un juego recién registrado desde aquí: se anota su aviso y, con «Hacer el checkin ahora», se entra a él.
  Future<String?> revisarRegistrado(int id, String avisoDelRegistro) async {
    aviso = avisoDelRegistro;
    await refrescarInicio();
    return elegirJuego(id);
  }

  void anotarAviso(String t) => aviso = t;

  /// Cambia de pantalla. Lo que hay se guarda con la puerta donde va (sin nada hecho, no se escribe un borrador vacío).
  void _ir(FaseLlaves f, {bool atras = false}) {
    fase = f;
    haciaAtras = atras;
    if (_hayAlgo) _borrador?.guardarPronto(_datos);
    _avisar();
  }

  // ── Las respuestas ─────────────────────────────────────────

  /// Lo que falta en una puerta para seguir, o null: la foto, cómo está y, si no está bien, qué le pasa.
  String? faltaDe(PuertaDelJuego p) {
    if (fotos[p.id] == null) return 'Falta la foto de la puerta con su llave.';
    final e = estados[p.id];
    if (e == null) return 'Marca cómo está.';
    if (e != 'bueno' && (obs[p.id] ?? '').trim().isEmpty) return 'Escribe qué le pasa.';
    return null;
  }

  bool completa(PuertaDelJuego p) => faltaDe(p) == null;

  /// Regular o Malo: pide qué le pasa.
  bool pideObservacion(PuertaDelJuego p) {
    final e = estados[p.id];
    return e != null && e != 'bueno';
  }

  int get hechas => puertas.where(completa).length;

  /// El de la peor puerta.
  String get resultado => peorEstado(puertas.map((p) => estados[p.id]));
  int get bien => puertas.where((p) => estados[p.id] == 'bueno').length;
  int get regulares => puertas.where((p) => estados[p.id] == 'regular').length;
  int get malas => puertas.where((p) => estados[p.id] == 'malo').length;

  /// Las frases de esa puerta según cómo está. Bien, ninguna.
  List<String> frasesDe(PuertaDelJuego p) => frasesDePuerta[estados[p.id]] ?? const [];

  void marcar(PuertaDelJuego p, String e) {
    estados[p.id] = e;
    // La frase de otro estado ya no dice lo mismo: se quita; lo que escribió a mano, no.
    final o = obs[p.id];
    final propias = frasesDePuerta[e] ?? const <String>[];
    if (o != null && !propias.contains(o) && frasesDePuerta.values.any((l) => l.contains(o))) obs.remove(p.id);
    _cambio();
  }

  void escribir(PuertaDelJuego p, String t) {
    obs[p.id] = t;
    _cambio();
  }

  Future<void> ponerFoto(PuertaDelJuego p, File f) async {
    fotos[p.id] = await _copia(f);
    _cambio();
  }

  void quitarFoto(PuertaDelJuego p) {
    fotos.remove(p.id);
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

  bool get _hayAlgo => estados.isNotEmpty || obs.isNotEmpty || fotos.isNotEmpty || observacionFinal.isNotEmpty;

  Map<String, dynamic> _datos() => {
        'cuando': DateTime.now().toIso8601String(),
        'hechas': hechas,
        'total': puertas.length,
        'i': i,
        'estados': {for (final e in estados.entries) '${e.key}': e.value},
        'obs': {for (final e in obs.entries) '${e.key}': e.value},
        'fotos': {for (final e in fotos.entries) '${e.key}': e.value.path},
        'final': observacionFinal,
      };

  void _vaciar() {
    estados.clear();
    obs.clear();
    fotos.clear();
    observacionFinal = '';
    i = 0;
  }

  Borrador? _borradorDe(int juegoId) {
    final l = local;
    if (l == null || miId <= 0) return null;
    return Borrador(l, clave: 'u${miId}_borrador_checkin_llaves_$juegoId', vigencia: vigencia);
  }

  Future<void> _abrirBorrador(int juegoId) async {
    await _cerrarBorrador();
    _vaciar();
    medias = null;
    _lote = null;
    _subidas.clear();
    final b = _borradorDe(juegoId);
    if (b == null) return;
    _borrador = b;
    final d = await b.leer();
    if (d == null) return;
    restaurar(d);
    medias = _hayAlgo ? hechas : null;
  }

  /// Lo guardado de las puertas que el juego sigue teniendo, salvo las fotos que ya no estén en el teléfono.
  @visibleForTesting
  void restaurar(Map<String, dynamic> d) {
    final ids = {for (final p in puertas) p.id};
    int? id(String k) {
      final n = int.tryParse(k);
      return n != null && ids.contains(n) ? n : null;
    }

    for (final e in aMapa(d['estados']).entries) {
      final k = id(e.key);
      final v = aTexto(e.value);
      if (k != null && estadosDePuerta.any((x) => x.clave == v)) estados[k] = v;
    }
    for (final e in aMapa(d['obs']).entries) {
      final k = id(e.key);
      if (k != null) obs[k] = aTexto(e.value);
    }
    for (final e in aMapa(d['fotos']).entries) {
      final k = id(e.key);
      final ruta = aTexto(e.value);
      if (k != null && Borrador.queExisten([ruta]).isNotEmpty) fotos[k] = File(ruta);
    }
    observacionFinal = aTexto(d['final']);
    i = puertas.isEmpty ? 0 : aInt(d['i']).clamp(0, puertas.length - 1);
  }

  /// Lo que estaba por guardarse, se guarda ya: el «atrás» puede venir medio segundo después de la última tecla.
  Future<void> _cerrarBorrador() {
    final b = _borrador;
    if (b == null) return Future<void>.value();
    final guardado = _hayAlgo && fase != FaseLlaves.listo ? b.guardar(_datos()) : Future<void>.value();
    b.cerrar();
    _borrador = null;
    return guardado;
  }

  /// Los borradores de quien mira, de los juegos que se pueden revisar.
  Future<void> leerPendientes() async {
    final encontrados = <PendienteLlaves>[];
    Future<void> mirar(Map<String, dynamic> j) async {
      final d = await _borradorDe(aInt(j['id']))?.leer();
      if (d == null) return;
      final hay = aMapa(d['estados']).isNotEmpty || aMapa(d['obs']).isNotEmpty || aMapa(d['fotos']).isNotEmpty || aTexto(d['final']).isNotEmpty;
      if (!hay) return;
      encontrados.add(PendienteLlaves(juego: j, cuando: DateTime.tryParse(aTexto(d['cuando'])) ?? DateTime.now(), hechas: aInt(d['hechas']), total: aInt(d['total'])));
    }

    await Future.wait([for (final j in juegos) mirar(j)]);
    encontrados.sort((a, b) => b.cuando.compareTo(a.cuando));
    pendientes = encontrados;
    _avisar();
  }

  /// «Continuar»: directo a la puerta donde iba.
  Future<String?> continuar(PendienteLlaves x) => elegirJuego(x.juegoId, directo: true);

  /// «Descartar»: se pierde lo que llevaba, con sus fotos.
  Future<void> descartar(PendienteLlaves x) async {
    await _borradorDe(x.juegoId)?.descartar();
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
      case FaseLlaves.inicio:
        _ir(FaseLlaves.puerta);
      case FaseLlaves.puerta:
        final p = puerta;
        if (p == null) return null;
        final f = faltaDe(p);
        if (f != null) return f;
        if (i < puertas.length - 1) {
          i++;
          _ir(FaseLlaves.puerta);
        } else {
          _ir(FaseLlaves.revisar);
        }
      default:
        break;
    }
    return null;
  }

  /// Atrás. False si ya no hay nada que retroceder y hay que salir.
  bool atras() {
    if (enviando) return true;
    switch (fase) {
      case FaseLlaves.revisar:
        i = max(0, puertas.length - 1);
        _ir(FaseLlaves.puerta, atras: true);
      case FaseLlaves.puerta:
        if (i > 0) {
          i--;
          _ir(FaseLlaves.puerta, atras: true);
        } else {
          medias = _hayAlgo ? hechas : null;
          _ir(FaseLlaves.inicio, atras: true);
        }
      case FaseLlaves.inicio:
        if (entradaDirecta) return false;
        final guardado = _cerrarBorrador();
        juego = null;
        puertas = const [];
        _vaciar();
        _ir(FaseLlaves.juegos, atras: true);
        unawaited(guardado.then((_) => leerPendientes()));
      case FaseLlaves.juegos:
      case FaseLlaves.listo:
        return false;
    }
    return true;
  }

  /// A esa puerta, desde el índice o desde «Revisar».
  void irA(int k) {
    if (k < 0 || k >= puertas.length) return;
    i = k;
    _ir(FaseLlaves.puerta, atras: true);
  }

  /// «Revisar otro juego», ya enviado este.
  void otroJuego() {
    _borrador = null;
    _vaciar();
    juego = null;
    puertas = const [];
    medias = null;
    hecho = null;
    _lote = null;
    _subidas.clear();
    entradaDirecta = false;
    _ir(FaseLlaves.juegos);
    unawaited(refrescarInicio());
  }

  // ── Enviar ─────────────────────────────────────────────────

  /// Los campos del guardado, sin las fotos: ya están en el lote. Una puerta bien no lleva observación.
  @visibleForTesting
  Map<String, String> camposDelEnvio(String lote) {
    final c = <String, String>{
      'juego_id': '${aInt(juego?['id'])}',
      'fotos_lote': lote,
      'conv': '$conv',
      'observacion': observacionFinal.trim(),
    };
    for (final p in puertas) {
      final e = estados[p.id] ?? '';
      c['estado[${p.id}]'] = e;
      c['obs[${p.id}]'] = e == 'bueno' ? '' : (obs[p.id] ?? '').trim();
    }
    return c;
  }

  /// Lo que falta por subir: reintentar no repite las fotos que ya llegaron.
  List<({String campo, File archivo})> _porSubir() => [
        for (final p in puertas)
          if (fotos[p.id] case final f? when _subidas['foto[p${p.id}]'] != f.path) (campo: 'foto[p${p.id}]', archivo: f),
      ];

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
        _ruta,
        campos: {'solo_fotos_lote': '1', 'fotos_lote': lote},
        archivos: [for (final x in parte) (campo: x.campo, archivo: x.archivo, nombre: 'foto.jpg', tipo: 'image/jpeg')],
        alProgreso: (a) => cuenta((parte.length * a).floor(), pesoParte * a),
      );
      if (r['ok'] == false || r['success'] == false) {
        throw ApiError(422, aTexto(r['msg']).isEmpty ? 'No se pudieron subir las fotos.' : aTexto(r['msg']));
      }
      for (final x in parte) {
        _subidas[x.campo] = x.archivo.path;
      }
      subido += pesoParte;
      listas += parte.length;
      cuenta(0, 0);
    }
  }

  /// La puerta que nombra el servidor (`puerta`, su id): se va a ella, y su foto se vuelve a subir la próxima vez por si
  /// fue eso lo que no llegó.
  void _saltarA(Map<String, dynamic>? r) {
    final id = aInt(r?['puerta']);
    if (id <= 0) return;
    final k = puertas.indexWhere((p) => p.id == id);
    if (k < 0) return;
    _subidas.remove('foto[p$id]');
    irA(k);
  }

  /// Enviar. Null si quedó; si no, lo que hay que decir, y vuelve a la puerta que falta.
  Future<String?> enviar() async {
    if (enviando || juego == null) return null;
    final k = puertas.indexWhere((p) => !completa(p));
    if (k >= 0) {
      final f = faltaDe(puertas[k]);
      irA(k);
      return f;
    }
    final lote = _lote ??= CheckinEquiposEstado.nuevoLote();
    enviando = true;
    enviandoTitulo = 'Subiendo las fotos';
    enviandoTexto = 'No cierres esta pantalla.';
    enviandoDetalle = '';
    enviandoAvance = 0;
    _avisar();
    try {
      await _subirFotos(lote);
      enviandoTitulo = 'Guardando…';
      enviandoTexto = 'Ya subió todo. El sistema está guardando el checkin.';
      enviandoAvance = 1;
      _avisar();
      final r = await api.enviarConArchivos(_ruta, campos: camposDelEnvio(lote), archivos: const []);
      enviando = false;
      if (!aBool(r['success']) && !aBool(r['ok'])) {
        _avisar();
        _saltarA(r);
        return aTexto(r['msg']).isEmpty ? 'No se pudo guardar.' : aTexto(r['msg']);
      }
      hecho = r;
      aviso = 'Checkin ${aTexto(r['codigo'])} enviado.';
      final b = _borrador;
      _borrador = null;
      b?.cerrar();
      _ir(FaseLlaves.listo);
      await b?.descartar();
      return null;
    } on ApiError catch (e) {
      enviando = false;
      _avisar();
      if (e.sinRed) return 'Sin conexión: no se guardó. Lo que hiciste sigue aquí; vuelve a intentarlo.';
      if (e.status == 413) return 'Las fotos pesan demasiado juntas: vuelve a intentarlo.';
      _saltarA(e.cuerpo);
      return e.mensaje;
    }
  }

  void cerrar() {
    unawaited(_cerrarBorrador());
    _cerrado = true;
  }
}
