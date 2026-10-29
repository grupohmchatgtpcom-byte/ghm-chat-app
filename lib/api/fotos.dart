import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/fichas.dart';
import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';

/// Las fotos de perfil y de grupo (26 oct 2026, `App\Chat\Fotos` en el servidor). La de cada persona es la MISMA de
/// su usuario del sistema: la que se pone aquí se ve en la web y en el sistema, y al revés.
///
/// - [FotosDeGente] guarda la foto de cada persona del negocio (`ajax/fotos?accion=mapa`): así cualquier avatar que
///   sepa de quién es —el autor de un mensaje, un miembro, un contacto— la pinta sin que cada respuesta la traiga.
///   El sondeo dice si cambió alguna (`fotos_firma`) y entonces se vuelve a pedir.
/// - [CacheFotos] las guarda en el teléfono (en la caché: Android puede vaciarla, y entonces se bajan otra vez), para
///   no bajar la misma foto cada vez que se abre una lista.
class FotosDeGente extends ChangeNotifier {
  FotosDeGente._();

  static final instancia = FotosDeGente._();

  final Map<int, String> _mapa = {};
  String _firma = '';
  bool _pidiendo = false;

  /// Dónde se guarda el mapa en el teléfono, y de quién es (cada cuenta el suyo).
  AlmacenLocal? _local;
  int _miId = 0;

  String get _clave => 'u${_miId}_fotos_gente';

  /// La foto de una persona (ruta pública, «/uploads/media/…»), o null.
  String? de(int usuarioId) => usuarioId > 0 ? _mapa[usuarioId] : null;

  /// Al entrar (y al cambiar de cuenta), 29 oct 2026: el mapa guardado en el teléfono al instante, con la foto propia
  /// del arranque, y el del servidor YA. Antes solo vivía en memoria y se pedía tras el primer sondeo (8 o 25 s después
  /// de la lista): hasta entonces, iniciales, también en el avatar propio de arriba.
  Future<void> arrancar(Api api, {AlmacenLocal? local, int miId = 0, String propia = ''}) async {
    _local = local;
    _miId = miId;
    _mapa.clear();
    // Sin firma: el del servidor se pide igual, y el sondeo lo reintenta mientras no llegue.
    _firma = '';
    try {
      final crudo = await local?.leer(_clave);
      final d = crudo == null ? null : jsonDecode(crudo);
      if (d is Map) _llenar(d['fotos']);
    } catch (_) {
      // Guardado roto: se queda el del servidor.
    }
    if (miId > 0 && propia.isNotEmpty) _mapa[miId] = propia;
    notifyListeners();
    await cargar(api);
  }

  /// Lo llama el sondeo con la `fotos_firma` del servidor: si cambió, se pide el mapa otra vez.
  void revisarFirma(String firma, Api api) {
    if (firma.isEmpty || (firma == _firma && _mapa.isNotEmpty)) return;
    unawaited(cargar(api));
  }

  Future<void> cargar(Api api) async {
    if (_pidiendo) return;
    _pidiendo = true;
    try {
      final r = await api.get('/ajax/fotos', query: {'accion': 'mapa'});
      final fotos = r['fotos'];
      // Una respuesta sin mapa no borra el que había (el guardado sigue valiendo).
      if (fotos is! Map) return;
      _mapa.clear();
      _llenar(fotos);
      _firma = aTexto(r['firma']);
      notifyListeners();
      unawaited(_guardar());
    } catch (_) {
      // Sin el mapa siguen las iniciales; el siguiente sondeo lo vuelve a intentar.
    } finally {
      _pidiendo = false;
    }
  }

  void _llenar(dynamic fotos) {
    if (fotos is! Map) return;
    fotos.forEach((k, v) {
      final id = int.tryParse('$k') ?? 0;
      final ruta = aTexto(v);
      if (id > 0 && ruta.isNotEmpty) _mapa[id] = ruta;
    });
  }

  Future<void> _guardar() async {
    try {
      await _local?.guardar(_clave, jsonEncode({'fotos': {for (final e in _mapa.entries) '${e.key}': e.value}}));
    } catch (_) {
      // Sin guardar, la próxima vez se espera al servidor, como antes.
    }
  }

  /// Una foto que acaba de cambiar aquí (la propia), sin esperar al siguiente sondeo.
  void poner(int usuarioId, String? ruta) {
    if (usuarioId <= 0) return;
    if (ruta == null || ruta.isEmpty) {
      _mapa.remove(usuarioId);
    } else {
      _mapa[usuarioId] = ruta;
    }
    notifyListeners();
    unawaited(_guardar());
  }

  @visibleForTesting
  void reiniciar() {
    _mapa.clear();
    _firma = '';
    _local = null;
    _miId = 0;
  }
}

/// Las fotos de perfil y de grupo guardadas en el teléfono, por su ruta (cada foto nueva es un archivo nuevo en el
/// servidor, así que una ruta nunca cambia de contenido).
class CacheFotos {
  CacheFotos._();

  static final Map<String, File> _bajadas = {};
  static final Map<String, Future<File?>> _enCurso = {};
  static Directory? _dir;

  /// Con qué se bajan (la pone `AppEstado` al arrancar). Sin ella —en las pruebas— no se baja nada: iniciales.
  static Api? api;

  /// La carpeta (en la caché del teléfono). La lee también «Datos y almacenamiento».
  static Future<Directory> carpeta() async {
    final d = _dir ??= carpetaDePrueba ?? Directory('${(await getTemporaryDirectory()).path}/fotos_perfil');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  @visibleForTesting
  static Directory? carpetaDePrueba;

  // ── El ritmo de las descargas (29 oct 2026) ──
  //
  // Al entrar se pedían de golpe las fotos de toda la lista y, si fallaban (el anti-bots del hosting desconfía a
  // ratos de una red, y entonces contesta su página a todo), cada avatar reintentaba por su cuenta y casi a la vez,
  // además de pedirla otra vez por la red: ráfagas que el servidor seguía tomando por abuso, y las fotos tardaban
  // minutos. Ahora van de [aLaVez] en [aLaVez] y, tras un fallo, ninguna sale hasta que pase la pausa ([pausas], cada
  // vez más larga); la que llega quita la pausa y avisa a las demás ([otraVez]).

  /// Cuántas se bajan a la vez.
  static const aLaVez = 3;

  /// La pausa tras cada fallo seguido (la última se repite).
  @visibleForTesting
  static List<Duration> pausas = const [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  static int _activas = 0;
  static final List<Completer<void>> _turnos = [];
  static int _fallosSeguidos = 0;
  static DateTime? _pausaHasta;
  static DateTime? _ultimoAvisoDeRed;

  /// Sube cuando conviene volver a pedir las que faltan: llegó una foto tras un fallo, o el servidor volvió a
  /// contestar ([redOk]). Los avatares sin foto lo escuchan y lo intentan en el acto, sin esperar a su reintento.
  static final ValueNotifier<int> otraVez = ValueNotifier<int>(0);

  /// El sondeo de la lista volvió del servidor: si alguna foto falló, la red ya está; se reintentan (una vez cada 20 s
  /// como mucho, por si lo que falla son solo las fotos).
  static void redOk() {
    if (_fallosSeguidos == 0 && fallos.isEmpty) return;
    final ahora = DateTime.now();
    final antes = _ultimoAvisoDeRed;
    if (antes != null && ahora.difference(antes) < const Duration(seconds: 20)) return;
    _ultimoAvisoDeRed = ahora;
    _fallosSeguidos = 0;
    _pausaHasta = null;
    otraVez.value++;
  }

  /// Espera su turno: que pase la pausa de un fallo y que haya sitio entre las [aLaVez].
  static Future<void> _turno() async {
    while (true) {
      final hasta = _pausaHasta;
      final falta = hasta == null ? Duration.zero : hasta.difference(DateTime.now());
      if (falta <= Duration.zero) break;
      await Future<void>.delayed(falta);
    }
    if (_activas < aLaVez) {
      _activas++;
      return;
    }
    final c = Completer<void>();
    _turnos.add(c);
    // Quien suelta su sitio se lo pasa a esta: [_activas] no baja.
    await c.future;
  }

  static void _soltar() {
    if (_turnos.isNotEmpty) {
      _turnos.removeAt(0).complete();
    } else if (_activas > 0) {
      _activas--;
    }
  }

  static void _fallo() {
    _fallosSeguidos++;
    final i = _fallosSeguidos - 1 < pausas.length ? _fallosSeguidos - 1 : pausas.length - 1;
    _pausaHasta = DateTime.now().add(pausas[i]);
  }

  static void _llego() {
    final habiaFallos = _fallosSeguidos > 0;
    _fallosSeguidos = 0;
    _pausaHasta = null;
    if (habiaFallos) otraVez.value++;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    _bajadas.clear();
    _enCurso.clear();
    _dir = null;
    _activas = 0;
    _turnos.clear();
    _fallosSeguidos = 0;
    _pausaHasta = null;
    _ultimoAvisoDeRed = null;
    fallos.clear();
  }

  @visibleForTesting
  static int get bajandoAhora => _activas;

  /// El nombre en el teléfono: la ruta sin lo que no vale en un nombre de archivo.
  static String nombreDe(String ruta) {
    final limpia = Uri.decodeComponent(ruta).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return limpia.length > 120 ? limpia.substring(limpia.length - 120) : limpia;
  }

  /// La foto si ya está en el teléfono (para pintarla sin esperar nada).
  static File? yaBajada(String ruta) => _bajadas[ruta];

  /// La foto en el teléfono, bajándola si hace falta; null si no se pudo.
  ///
  /// **El `whenComplete` lleva llaves, no `=>`** (29 oct 2026): con flecha devolvía lo que devuelve `remove`, que es
  /// ESTE mismo futuro, y un `whenComplete` cuyo callback devuelve un futuro espera a que acabe: se esperaba a sí mismo
  /// y no acababa nunca. La foto se bajaba y se guardaba, pero el avatar que la pidió no se enteraba: salía solo cuando
  /// algo rehacía el avatar (deslizar la lista, volver a la pantalla), a los minutos, y en el Perfil nunca.
  static Future<File?> archivo(String ruta) {
    final ya = _bajadas[ruta];
    if (ya != null) return Future.value(ya);
    final cliente = api;
    if (cliente == null) return Future.value(null);
    return _enCurso[ruta] ??= _bajar(cliente, ruta).whenComplete(() {
      _enCurso.remove(ruta);
    });
  }

  static Future<File?> _bajar(Api api, String ruta) async {
    final File f;
    try {
      f = File('${(await carpeta()).path}/${nombreDe(ruta)}');
      // Lo guardado tiene que ser una foto: un archivo vacío o con otra cosa (una página) se vuelve a bajar. Lo que ya
      // está en el teléfono sale sin esperar turno.
      if (await f.exists() && await esImagen(f)) {
        _bajadas[ruta] = f;
        quitarFallo(ruta);
        return f;
      }
    } catch (e) {
      anotarFallo(ruta, '$e');
      return null;
    }
    await _turno();
    try {
      if (await f.exists()) await f.delete();
      await api.descargar(urlDelSitio(ruta), f);
      if (!await esImagen(f)) {
        final n = await f.length();
        await f.delete();
        _fallo();
        anotarFallo(ruta, 'lo que llegó no es una foto ($n bytes)');
        return null;
      }
      _bajadas[ruta] = f;
      quitarFallo(ruta);
      _llego();
      return f;
    } on ApiError catch (e) {
      // Una que ya no existe (404) no es culpa de la red: no frena a las demás.
      if (e.status != 404) _fallo();
      anotarFallo(ruta, e.sinRed || e.status <= 0 ? e.mensaje : 'el servidor respondió ${e.status}');
      return null;
    } catch (e) {
      _fallo();
      anotarFallo(ruta, '$e');
      return null;
    } finally {
      _soltar();
    }
  }

  /// Por qué no se pudo pintar una foto (la última vez), para decirlo en el Perfil. Se borra al conseguirla.
  static final Map<String, String> fallos = {};

  /// Avisa cuando cambia [fallos].
  static final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  static void anotarFallo(String ruta, String motivo) {
    if (fallos[ruta] == motivo) return;
    fallos[ruta] = motivo;
    cambios.value++;
  }

  static void quitarFallo(String ruta) {
    if (fallos.remove(ruta) != null) cambios.value++;
  }

  /// ¿Empieza como una foto (JPEG, PNG, GIF o WebP)?
  @visibleForTesting
  static Future<bool> esImagen(File f) async {
    try {
      final r = await f.open();
      try {
        final b = await r.read(12);
        if (b.length < 4) return false;
        final jpeg = b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
        final png = b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;
        final gif = b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46;
        final webp = b.length >= 12 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50;
        return jpeg || png || gif || webp;
      } finally {
        await r.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Una foto guardada que no se pudo pintar (Android la borró de la caché, o llegó rota): se olvida y se borra para
  /// bajarla otra vez.
  static Future<void> descartar(String ruta) async {
    final f = _bajadas.remove(ruta);
    try {
      if (f != null && await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Olvida lo que tenía en memoria (al borrar la caché).
  static void olvidar() => _bajadas.clear();
}

/// Una foto del historial de perfil de alguien.
typedef FotoDePerfil = ({int id, String foto, String fecha, bool actual});

/// Las llamadas de las fotos (`ajax/fotos`). Devuelven la ruta pública de la foto que queda puesta (null = ninguna).
class ServicioFotos {
  ServicioFotos(this.api);

  final Api api;

  Future<String?> ponerMia(File archivo) async {
    final r = await api.formulario('/ajax/fotos', campos: {'accion': 'perfil'}, archivo: archivo, campoArchivo: 'foto', nombre: 'foto.jpg', tipo: 'image/jpeg');
    exigirOk(r);
    return _ruta(r['foto']);
  }

  Future<String?> quitarMia() async {
    final r = await api.post('/ajax/fotos', {'accion': 'quitar_perfil'});
    exigirOk(r);
    return _ruta(r['foto']);
  }

  Future<String?> eliminarDelHistorial(int id) async {
    final r = await api.post('/ajax/fotos', {'accion': 'eliminar_perfil', 'id': '$id'});
    exigirOk(r);
    return _ruta(r['foto']);
  }

  Future<List<FotoDePerfil>> historial(int usuarioId) async {
    final r = await api.get('/ajax/fotos', query: {'accion': 'historial', 'usuario': '$usuarioId'});
    return [
      for (final f in aListaDeMapas(r['fotos']))
        if (aTexto(f['foto']).isNotEmpty) (id: aInt(f['id']), foto: aTexto(f['foto']), fecha: aTexto(f['fecha']), actual: aBool(f['actual'])),
    ];
  }

  Future<String?> ponerDeGrupo(int conv, File archivo) async {
    final r = await api.formulario('/ajax/fotos', campos: {'accion': 'grupo', 'conversacion_id': '$conv'}, archivo: archivo, campoArchivo: 'foto', nombre: 'foto.jpg', tipo: 'image/jpeg');
    exigirOk(r);
    return _ruta(r['foto']);
  }

  Future<String?> quitarDeGrupo(int conv) async {
    final r = await api.post('/ajax/fotos', {'accion': 'quitar_grupo', 'conversacion_id': '$conv'});
    exigirOk(r);
    return _ruta(r['foto']);
  }

  /// `{ok:false}` o un `error` del servidor es un fallo aunque llegue con 200.
  static void exigirOk(Map<String, dynamic> r) {
    if (r['ok'] != true) throw ApiError(422, aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo guardar la foto.');
  }

  static String? _ruta(dynamic v) {
    final s = aTexto(v);
    return s.isEmpty ? null : s;
  }
}
