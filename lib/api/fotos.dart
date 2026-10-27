import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/fichas.dart';
import '../modelos/util.dart';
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

  /// La foto de una persona (ruta pública, «/uploads/media/…»), o null.
  String? de(int usuarioId) => usuarioId > 0 ? _mapa[usuarioId] : null;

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
      _mapa.clear();
      if (fotos is Map) {
        fotos.forEach((k, v) {
          final id = int.tryParse('$k') ?? 0;
          final ruta = aTexto(v);
          if (id > 0 && ruta.isNotEmpty) _mapa[id] = ruta;
        });
      }
      _firma = aTexto(r['firma']);
      notifyListeners();
    } catch (_) {
      // Sin el mapa siguen las iniciales; el siguiente sondeo lo vuelve a intentar.
    } finally {
      _pidiendo = false;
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
  }

  @visibleForTesting
  void reiniciar() {
    _mapa.clear();
    _firma = '';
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
    final d = _dir ??= Directory('${(await getTemporaryDirectory()).path}/fotos_perfil');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// El nombre en el teléfono: la ruta sin lo que no vale en un nombre de archivo.
  static String nombreDe(String ruta) {
    final limpia = Uri.decodeComponent(ruta).replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return limpia.length > 120 ? limpia.substring(limpia.length - 120) : limpia;
  }

  /// La foto si ya está en el teléfono (para pintarla sin esperar nada).
  static File? yaBajada(String ruta) => _bajadas[ruta];

  /// La foto en el teléfono, bajándola si hace falta; null si no se pudo.
  static Future<File?> archivo(String ruta) {
    final ya = _bajadas[ruta];
    if (ya != null) return Future.value(ya);
    final cliente = api;
    if (cliente == null) return Future.value(null);
    return _enCurso[ruta] ??= _bajar(cliente, ruta).whenComplete(() => _enCurso.remove(ruta));
  }

  static Future<File?> _bajar(Api api, String ruta) async {
    try {
      final f = File('${(await carpeta()).path}/${nombreDe(ruta)}');
      // Lo guardado tiene que ser una foto: un archivo vacío o con otra cosa (una página) se vuelve a bajar.
      if (!await f.exists() || !await esImagen(f)) {
        if (await f.exists()) await f.delete();
        await api.descargar(urlDelSitio(ruta), f);
        if (!await esImagen(f)) {
          final n = await f.length();
          await f.delete();
          anotarFallo(ruta, 'lo que llegó no es una foto ($n bytes)');
          return null;
        }
      }
      _bajadas[ruta] = f;
      fallos.remove(ruta);
      return f;
    } on ApiError catch (e) {
      anotarFallo(ruta, e.status > 0 ? 'el servidor respondió ${e.status}' : e.mensaje);
      return null;
    } catch (e) {
      anotarFallo(ruta, '$e');
      return null;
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
