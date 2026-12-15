import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../modelos/mensaje.dart';

/// Lo que Android dejó ver de la galería o de la música.
enum PermisoMedios {
  /// Todo.
  todo,

  /// Android 14: solo las fotos que la persona eligió («Permitir acceso limitado»).
  parcial,

  /// Android preguntó y le dijeron que no (o todavía no se le preguntó): se puede volver a pedir.
  denegado,

  /// Android ya no pregunta (se negó dos veces, o «No volver a preguntar»): solo se da en sus ajustes.
  denegadoSiempre,

  /// No se pudo preguntar (un teléfono sin el servicio, o las pruebas).
  sinServicio,
}

/// Android no enseña su diálogo cuando el permiso ya se negó para siempre: contesta «no» al instante. Una negativa en
/// menos de esto es que no preguntó (photo_manager no lo distingue).
const umbralSinDialogo = Duration(milliseconds: 300);

enum TipoMedio { imagen, video, audio, otro }

/// Cuántas fotos y videos se mandan de una vez (18 nov 2026: «que me deje enviar las que quiera, mínimo 200»; hasta
/// entonces, 10, como el selector del sistema). Cada uno sube por su lado (`ajax/upload`), así que el servidor no pone
/// tope: lo pone el teléfono, que los prepara antes de la vista previa.
const maximoDeUnaVez = 500;

/// Un álbum de la galería («Cámara», «WhatsApp Images»…); [esTodo] es el de todo, el primero, y [esVideos] el de todos los
/// videos (18 nov 2026), como en la galería del teléfono.
class AlbumTelefono {
  const AlbumTelefono({
    required this.id,
    required this.nombre,
    required this.cuantos,
    this.esTodo = false,
    this.esVideos = false,
    this.portada,
    this.dato,
  });

  final String id;
  final String nombre;
  final int cuantos;
  final bool esTodo;
  final bool esVideos;

  /// Lo más nuevo del álbum: su portada en la lista de álbumes (null mientras no se ha leído).
  final MedioTelefono? portada;

  /// El del plugin (`AssetPathEntity`).
  final Object? dato;

  /// La fecha de lo más nuevo: la lista de álbumes va de lo más reciente a lo más viejo.
  DateTime? get ultima => portada?.fecha;

  AlbumTelefono conPortada(MedioTelefono? p) =>
      AlbumTelefono(id: id, nombre: nombre, cuantos: cuantos, esTodo: esTodo, esVideos: esVideos, portada: p, dato: dato);
}

/// El nombre de un álbum como lo dice la galería del teléfono en español (18 nov 2026): las carpetas de siempre de Android
/// llegan con su nombre en inglés («Camera», «Screenshots»); las de las apps («WhatsApp Images», «Instagram»), tal cual.
String nombreDeAlbum(String carpeta) {
  final c = carpeta.trim();
  return switch (c.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '')) {
    'camera' => 'Cámara',
    'screenshots' || 'screenshot' => 'Capturas de pantalla',
    'screenrecordings' || 'screenrecording' || 'screenrecorder' || 'screenrecords' || 'screenrecord' => 'Grabaciones de pantalla',
    'download' || 'downloads' => 'Descargas',
    '' => 'Sin nombre',
    _ => c,
  };
}

/// La lista de álbumes en el orden de la galería del teléfono (18 nov 2026): lo de todo, los videos, la cámara y las
/// capturas, y lo demás de lo más reciente a lo más viejo. Mientras no se sabe la fecha de cada uno, de más a menos.
List<AlbumTelefono> ordenarAlbumes(List<AlbumTelefono> albumes) {
  int fijo(AlbumTelefono a) => a.esTodo
      ? 0
      : a.esVideos
          ? 1
          : a.nombre == 'Cámara'
              ? 2
              : a.nombre == 'Capturas de pantalla'
                  ? 3
                  : 4;
  return List.of(albumes)
    ..sort((a, b) {
      final f = fijo(a).compareTo(fijo(b));
      if (f != 0) return f;
      final fa = a.ultima;
      final fb = b.ultima;
      if (fa != null && fb != null && fa != fb) return fb.compareTo(fa);
      if ((fa == null) != (fb == null)) return fa == null ? 1 : -1;
      final n = b.cuantos.compareTo(a.cuantos);
      return n != 0 ? n : a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
    });
}

/// «6.085», con el punto de los miles.
String cantidadLegible(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

/// Una foto, un video o un audio del teléfono.
class MedioTelefono {
  const MedioTelefono({
    required this.id,
    required this.tipo,
    required this.nombre,
    required this.fecha,
    this.duracion = Duration.zero,
    this.ancho = 0,
    this.alto = 0,
    this.carpeta = '',
    this.mime = '',
    this.dato,
  });

  final String id;
  final TipoMedio tipo;

  /// El nombre del archivo (`IMG_20261114_101010.jpg`).
  final String nombre;
  final DateTime fecha;
  final Duration duracion;
  final int ancho;
  final int alto;

  /// La carpeta donde está («Music», «WhatsApp Audio»): lo que va debajo de una canción sin artista.
  final String carpeta;
  final String mime;

  /// El del plugin (`AssetEntity`).
  final Object? dato;

  bool get esVideo => tipo == TipoMedio.video;

  /// «0:18», «1:02:05».
  String get duracionLegible {
    final s = duracion.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final r = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$r' : '$m:$r';
  }

  /// El nombre sin la extensión: el título de una canción.
  String get titulo {
    final i = nombre.lastIndexOf('.');
    return i > 0 ? nombre.substring(0, i) : nombre;
  }
}

/// Un archivo listo para mandar.
typedef ArchivoListo = ({String ruta, String nombre, String mime});

/// Las fotos, los videos y la música del teléfono (14 nov 2026, 📎 como Telegram), detrás de una interfaz: las pruebas
/// ponen una falsa. La de verdad es `photo_manager`.
abstract class FuenteDeMedios {
  static FuenteDeMedios instancia = MediosDelTelefono();

  /// Fotos y videos, o la música ([audio]). Con [pedir], Android pregunta si todavía no se le dijo.
  Future<PermisoMedios> permiso({required bool audio, bool pedir = true});

  /// Los álbumes de fotos y videos, rápido (sin portadas); el primero, el de todo.
  Future<List<AlbumTelefono>> albumes();

  /// Los mismos álbumes con su portada (lo más nuevo de cada uno) y ordenados de lo más reciente a lo más viejo
  /// ([ordenarAlbumes]). Tarda más: se pide después de pintar la primera página.
  Future<List<AlbumTelefono>> conPortadas(List<AlbumTelefono> albumes);

  /// Una página de un álbum, lo más nuevo primero.
  Future<List<MedioTelefono>> pagina(AlbumTelefono album, int pagina, int tamanio);

  /// Las canciones y audios del teléfono, lo más nuevo primero.
  Future<List<MedioTelefono>> musica();

  /// Lo más nuevo de fotos, videos y audio, SIN pedir permiso: lo que ya se dio.
  Future<List<MedioTelefono>> recientes(int cuantos);

  /// La miniatura de una foto o un video (null: sin miniatura).
  ImageProvider? miniatura(MedioTelefono m, {int lado = 240});

  /// El archivo tal cual (null si ya no está).
  Future<ArchivoListo?> original(MedioTelefono m);

  /// Para la vista previa de enviar: una foto achicada a 1600 px por su lado mayor en JPEG 80 (lo que hacía el selector
  /// del sistema, `imageQuality: 80`), o en PNG si puede traer transparencia (PNG, WebP); un GIF o un video, tal cual.
  Future<ArchivoListo?> paraEnviar(MedioTelefono m);

  /// Lo que pesa, en bytes (0 si no se sabe).
  Future<int> tamanio(MedioTelefono m);

  /// Android 14 con acceso parcial: el selector para dar más fotos.
  Future<void> elegirMas();

  Future<void> abrirAjustes();
}

class MediosDelTelefono implements FuenteDeMedios {
  static PermissionRequestOption _opcion(RequestType t) =>
      PermissionRequestOption(androidPermission: AndroidPermission(type: t, mediaLocation: false));

  /// Lo que contestó Android. Al pedirlo ([pidio]), un «no» en menos de [umbralSinDialogo] es que ni preguntó: ya solo se
  /// da en sus ajustes. Sin pedirlo no se sabe: «denegado».
  static PermisoMedios clasificar(PermissionState s, {required bool pidio, Duration tardo = Duration.zero}) => switch (s) {
        PermissionState.authorized => PermisoMedios.todo,
        PermissionState.limited => PermisoMedios.parcial,
        _ => pidio && tardo < umbralSinDialogo ? PermisoMedios.denegadoSiempre : PermisoMedios.denegado,
      };

  /// Lo más nuevo primero, y SIN filtro de fecha (18 nov 2026). `FilterOptionGroup` trae de fábrica «creado hasta
  /// `DateTime.now()`», y ese «ahora» es el del momento en que se arma: guardado en un `static final`, la galería se
  /// quedaba en la primera vez que se abrió y lo que se tomaba después no salía (ni sus álbumes) hasta cerrar la app.
  /// Por eso se arma en cada consulta, y sin la fecha: una foto con la fecha del teléfono adelantada también sale.
  static FilterOptionGroup get _orden => FilterOptionGroup(
        orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)],
        createTimeCond: DateTimeCond.def().copyWith(ignore: true),
        updateTimeCond: DateTimeCond.def().copyWith(ignore: true),
      );

  @override
  Future<PermisoMedios> permiso({required bool audio, bool pedir = true}) async {
    final o = _opcion(audio ? RequestType.audio : RequestType.common);
    try {
      if (!pedir) return clasificar(await PhotoManager.getPermissionState(requestOption: o), pidio: false);
      final reloj = Stopwatch()..start();
      final s = await PhotoManager.requestPermissionExtend(requestOption: o);
      return clasificar(s, pidio: true, tardo: reloj.elapsed);
    } on MissingPluginException {
      return PermisoMedios.sinServicio;
    } catch (_) {
      return PermisoMedios.sinServicio;
    }
  }

  static MedioTelefono _medio(AssetEntity e) {
    final ruta = (e.relativePath ?? '').replaceAll(RegExp(r'/+$'), '');
    return MedioTelefono(
      id: e.id,
      tipo: switch (e.type) {
        AssetType.image => TipoMedio.imagen,
        AssetType.video => TipoMedio.video,
        AssetType.audio => TipoMedio.audio,
        _ => TipoMedio.otro,
      },
      nombre: e.title ?? '',
      fecha: e.createDateTime,
      duracion: Duration(seconds: e.duration),
      ancho: e.orientatedWidth,
      alto: e.orientatedHeight,
      carpeta: ruta.isEmpty ? '' : ruta.split('/').last,
      mime: e.mimeType ?? '',
      dato: e,
    );
  }

  @override
  Future<List<AlbumTelefono>> albumes() async {
    try {
      final filtro = _orden;
      final rutas = await PhotoManager.getAssetPathList(type: RequestType.common, filterOption: filtro);
      final out = <AlbumTelefono>[];
      for (final r in rutas) {
        final n = await r.assetCountAsync;
        if (n == 0 && !r.isAll) continue;
        out.add(AlbumTelefono(id: r.id, nombre: r.isAll ? 'Galería' : nombreDeAlbum(r.name), cuantos: n, esTodo: r.isAll, dato: r));
      }
      // Todos los videos juntos, como en la galería del teléfono (si hay alguno).
      final videos = await PhotoManager.getAssetPathList(type: RequestType.video, onlyAll: true, filterOption: filtro);
      if (videos.isNotEmpty) {
        final n = await videos.first.assetCountAsync;
        if (n > 0) out.add(AlbumTelefono(id: '__videos', nombre: 'Videos', cuantos: n, esVideos: true, dato: videos.first));
      }
      return ordenarAlbumes(out);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<AlbumTelefono>> conPortadas(List<AlbumTelefono> albumes) async {
    final out = <AlbumTelefono>[];
    for (final a in albumes) {
      final r = a.dato;
      MedioTelefono? portada;
      if (r is AssetPathEntity && a.cuantos > 0) {
        try {
          final primero = await r.getAssetListRange(start: 0, end: 1);
          if (primero.isNotEmpty) portada = _medio(primero.first);
        } catch (_) {
          // Sin portada: el álbum sale igual, con su icono.
        }
      }
      out.add(a.conPortada(portada));
    }
    return ordenarAlbumes(out);
  }

  @override
  Future<List<MedioTelefono>> pagina(AlbumTelefono album, int pagina, int tamanio) async {
    final r = album.dato;
    if (r is! AssetPathEntity) return const [];
    try {
      return (await r.getAssetListPaged(page: pagina, size: tamanio)).map(_medio).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<MedioTelefono>> musica() async {
    try {
      final rutas = await PhotoManager.getAssetPathList(type: RequestType.audio, onlyAll: true, filterOption: _orden);
      if (rutas.isEmpty) return const [];
      final n = math.min(await rutas.first.assetCountAsync, 1000);
      if (n == 0) return const [];
      return (await rutas.first.getAssetListRange(start: 0, end: n)).map(_medio).toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<MedioTelefono>> recientes(int cuantos) async {
    final out = <MedioTelefono>[];
    for (final t in const [RequestType.common, RequestType.audio]) {
      try {
        final p = await PhotoManager.getPermissionState(requestOption: _opcion(t));
        if (!p.hasAccess) continue;
        final rutas = await PhotoManager.getAssetPathList(type: t, onlyAll: true, filterOption: _orden);
        if (rutas.isEmpty) continue;
        out.addAll((await rutas.first.getAssetListPaged(page: 0, size: cuantos)).map(_medio));
      } catch (_) {
        // Lo que no se pudo leer no sale.
      }
    }
    out.sort((a, b) => b.fecha.compareTo(a.fecha));
    return out.take(cuantos).toList();
  }

  @override
  ImageProvider? miniatura(MedioTelefono m, {int lado = 240}) {
    final e = m.dato;
    if (e is! AssetEntity || m.tipo == TipoMedio.audio) return null;
    return AssetEntityImageProvider(e, isOriginal: false, thumbnailSize: ThumbnailSize.square(lado));
  }

  @override
  Future<ArchivoListo?> original(MedioTelefono m) async {
    final e = m.dato;
    if (e is! AssetEntity) return null;
    try {
      final f = await e.originFile ?? await e.file;
      if (f == null || !await f.exists()) return null;
      final nombre = m.nombre.isNotEmpty ? m.nombre : f.uri.pathSegments.last;
      return (ruta: f.path, nombre: nombre, mime: m.mime.isNotEmpty ? m.mime : mimeDeNombre(nombre));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ArchivoListo?> paraEnviar(MedioTelefono m) async {
    final e = m.dato;
    if (e is! AssetEntity) return null;
    final minuscula = m.nombre.toLowerCase();
    final gif = m.mime == 'image/gif' || minuscula.endsWith('.gif');
    if (m.tipo != TipoMedio.imagen || gif) return original(m);
    // Un PNG o un WebP puede traer transparencia, y el JPEG no tiene canal alfa: lo transparente saldría negro. Esos van
    // en PNG, como hacía el selector de antes (`saveAsPNG = bitmap.hasAlpha()`); los de la cámara (JPEG, HEIC), en JPEG 80.
    final conAlfa = m.mime == 'image/png' || m.mime == 'image/webp' || minuscula.endsWith('.png') || minuscula.endsWith('.webp');
    final ext = conAlfa ? 'png' : 'jpg';
    try {
      // Con su proporción: Glide la achica a lo que pida el lado mayor (1600) sin pasarse.
      final w = m.ancho > 0 ? m.ancho : 1600;
      final h = m.alto > 0 ? m.alto : 1600;
      final escala = math.min(1.0, 1600 / math.max(w, h));
      final bytes = await e.thumbnailDataWithSize(
        ThumbnailSize(math.max(1, (w * escala).round()), math.max(1, (h * escala).round())),
        format: conAlfa ? ThumbnailFormat.png : ThumbnailFormat.jpeg,
        quality: 80,
      );
      if (bytes == null || bytes.isEmpty) return await original(m);
      final dir = Directory('${(await getTemporaryDirectory()).path}/adjuntar');
      if (!await dir.exists()) await dir.create(recursive: true);
      final base = m.titulo.isNotEmpty ? m.titulo : 'foto_${m.id}';
      // Por el id del medio, que es único: dos fotos con el mismo nombre (de dos carpetas) no se pisan aquí. El nombre que
      // se ve es el de siempre.
      final destino = File('${dir.path}/${m.id.replaceAll(RegExp(r'[^\w-]'), '_')}_1600.$ext');
      await destino.writeAsBytes(bytes, flush: true);
      return (ruta: destino.path, nombre: '$base.$ext', mime: conAlfa ? 'image/png' : 'image/jpeg');
    } catch (_) {
      return original(m);
    }
  }

  @override
  Future<int> tamanio(MedioTelefono m) async {
    final e = m.dato;
    if (e is! AssetEntity) return 0;
    try {
      return await e.fileSize;
    } catch (_) {
      return 0;
    }
  }

  @override
  Future<void> elegirMas() async {
    try {
      await PhotoManager.presentLimited(type: RequestType.common);
    } catch (_) {}
  }

  @override
  Future<void> abrirAjustes() async {
    try {
      await PhotoManager.openSetting();
    } catch (_) {}
  }
}

/// Los selectores del sistema (lo de antes de la hoja nueva): con ellos se elige aunque la app no tenga permiso para ver
/// la galería, y con ellos se busca lo que la hoja no enseña. Las pruebas ponen los suyos.
class SelectoresDelSistema {
  static SelectoresDelSistema instancia = SelectoresDelSistema();

  /// Fotos y videos con el de Android, achicados por él a 1600 px (como hacía el 📎 de antes).
  Future<List<ArchivoListo>> fotosYVideos() async {
    // El selector de Android tiene su propio tope (100 en el de fotos de Android 13+): `image_picker` se queda con el menor.
    final xs = await ImagePicker().pickMultipleMedia(maxWidth: 1600, maxHeight: 1600, imageQuality: 80, limit: maximoDeUnaVez);
    return [for (final x in xs) (ruta: x.path, nombre: x.name, mime: (x.mimeType ?? '').isNotEmpty ? x.mimeType! : mimeDeNombre(x.name))];
  }

  /// Fotos y videos TAL CUAL, con su nombre (para mandarlos como documento).
  Future<List<ArchivoListo>> fotosOriginales() => _archivos(FileType.media);

  /// Cualquier archivo del teléfono.
  Future<List<ArchivoListo>> archivos() => _archivos(FileType.any);

  /// Audios y canciones.
  Future<List<ArchivoListo>> audios() => _archivos(FileType.audio);

  Future<List<ArchivoListo>> _archivos(FileType tipo) async {
    final r = await FilePicker.pickFiles(type: tipo, allowMultiple: true);
    if (r == null) return const [];
    return [
      for (final f in r.files)
        if (f.path != null) (ruta: f.path!, nombre: f.name, mime: mimeDeNombre(f.name)),
    ];
  }
}

/// «54,1 KB», «4,8 MB», como Telegram (con coma).
String tamanioLegible(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1).replaceAll('.', ',')} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} GB';
}
