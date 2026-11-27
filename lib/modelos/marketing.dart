import '../config.dart';
import 'util.dart';

// «Material de marketing» de Mi panel (app 0.9.45, 20 nov 2026; el módulo es de David, `App\Marketing`, y la app lo lee por
// `Api\MarketingAppController`): las publicaciones de sus tiendas más las comunes, con el texto para copiar y los archivos
// de Google Drive. Solo VER y DESCARGAR: publicar sigue en la web. Aquí va lo que se lee del servidor, sin Flutter.

class ArchivoMarketing {
  const ArchivoMarketing({
    required this.id,
    required this.nombre,
    this.mime = '',
    this.tamano = 0,
    this.tipo = '',
    this.archivoLocal = '',
    required this.descarga,
    this.miniatura = '',
  });

  factory ArchivoMarketing.fromJson(Map<String, dynamic> j) {
    final id = aTexto(j['id']).trim();
    final archivoLocal = aTexto(j['archivo_local']).trim();
    final descarga = aTexto(j['descarga']).trim();
    final miniatura = aTexto(j['miniatura']).trim();
    final urlDescarga = descarga.isNotEmpty
        ? descarga
        : (archivoLocal.isNotEmpty ? urlArchivoLocalMarketing(archivoLocal) : urlDescargaDrive(id));
    return ArchivoMarketing(
      id: id,
      nombre: aTexto(j['nombre']).trim().isEmpty ? 'Archivo' : aTexto(j['nombre']).trim(),
      mime: aTexto(j['mime']).trim(),
      tamano: aInt(j['tamano']),
      tipo: aTexto(j['tipo']).trim().toUpperCase(),
      archivoLocal: archivoLocal,
      descarga: urlDescarga,
      miniatura: miniatura.isNotEmpty ? miniatura : urlMiniaturaDrive(id),
    );
  }

  /// El id del archivo en Google Drive.
  final String id;
  final String nombre;
  final String mime;
  final int tamano;

  /// La carpeta de donde salió: REELS, PUBLICIDAD, TASA, CARRUSEL, FLYERS u OTRO.
  final String tipo;

  /// Nombre de archivo comprimido guardado en `public/uploads/marketing/` (cuando existe).
  final String archivoLocal;

  /// La descarga, directo de Drive o de la copia comprimida local cuando `archivoLocal` está presente.
  final String descarga;

  /// La miniatura de Drive, de 400 px.
  final String miniatura;

  bool get esVideo => mime.toLowerCase().startsWith('video/');
  bool get esImagen => mime.toLowerCase().startsWith('image/');
  bool get esVisual {
    final m = mime.toLowerCase();
    return m.isEmpty || m.startsWith('image/') || m.startsWith('video/');
  }
}

class PublicacionMarketing {
  const PublicacionMarketing({required this.id, required this.ubicacion, this.texto = '', this.fechaPublicar = '', this.creadaEn, this.archivos = const []});

  factory PublicacionMarketing.fromJson(Map<String, dynamic> j) => PublicacionMarketing(
        id: aInt(j['id']),
        ubicacion: aTexto(j['ubicacion']).trim().isEmpty ? 'Todas las tiendas' : aTexto(j['ubicacion']).trim(),
        texto: aTexto(j['texto']).trim(),
        fechaPublicar: aTexto(j['fecha_publicar']).trim(),
        creadaEn: DateTime.tryParse(aTexto(j['creada_en'])),
        archivos: aListaDeMapas(j['archivos']).map(ArchivoMarketing.fromJson).where((a) => a.descarga.isNotEmpty).toList(),
      );

  final int id;

  /// «Todas las tiendas» o el nombre de la tienda.
  final String ubicacion;

  /// El texto del post, para copiarlo.
  final String texto;

  /// `Y-m-d`.
  final String fechaPublicar;
  final DateTime? creadaEn;
  final List<ArchivoMarketing> archivos;

  /// Los tipos de sus archivos, sin repetir y en el orden en que llegan (las etiquetas de la tarjeta, como la web).
  List<String> get tipos => [
        for (final t in {for (final a in archivos) if (a.tipo.isNotEmpty) a.tipo}) t,
      ];
}

class PaginaMarketing {
  const PaginaMarketing({required this.tipos, required this.pagina, required this.hayMas, required this.total, required this.hoy, required this.publicaciones});

  factory PaginaMarketing.fromJson(Map<String, dynamic> j) => PaginaMarketing(
        tipos: [for (final t in (j['tipos'] is List ? j['tipos'] as List : const [])) if (aTexto(t).isNotEmpty) aTexto(t)],
        pagina: aInt(j['pagina']) > 0 ? aInt(j['pagina']) : 1,
        hayMas: aBool(j['hay_mas']),
        total: aInt(j['total']),
        hoy: aTexto(j['hoy']).trim(),
        publicaciones: aListaDeMapas(j['publicaciones']).map(PublicacionMarketing.fromJson).where((p) => p.id > 0).toList(),
      );

  final List<String> tipos;
  final int pagina;
  final bool hayMas;
  final int total;

  /// La fecha de hoy en el servidor (`Y-m-d`): lo que se publica ese día sale «Para hoy».
  final String hoy;
  final List<PublicacionMarketing> publicaciones;
}

/// «Reels», «Publicidad»: el tipo como lo escribe la web (`ucfirst(mb_strtolower)`).
String nombreTipoMarketing(String t) => t.isEmpty ? '' : t[0].toUpperCase() + t.substring(1).toLowerCase();

const _diasMk = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _mesesMk = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

/// «Para hoy», o «Publicar vie 21 nov» (con el año si no es el de hoy), como la web.
String cuandoPublicar(String fecha, String hoy) {
  if (fecha.isEmpty) return '';
  if (fecha == hoy) return 'Para hoy';
  final f = DateTime.tryParse(fecha);
  if (f == null) return 'Publicar $fecha';
  final h = DateTime.tryParse(hoy);
  return 'Publicar ${_diasMk[f.weekday - 1]} ${f.day} ${_mesesMk[f.month - 1]}${h != null && h.year != f.year ? ' ${f.year}' : ''}';
}

/// «1,2 MB», «830 KB»: el tamaño de un archivo, si el servidor lo sabe.
String tamanoMarketing(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0).replaceAll('.', ',')} MB';
}

/// «20/11»: una fecha `Y-m-d` corta, para el filtro.
String fechaCortaMarketing(String ymd) {
  final f = DateTime.tryParse(ymd);
  return f == null ? ymd : '${f.day}/${f.month}';
}

/// «20/11/2026»: `YYYY-MM-DD` completo para mostrar la fecha de publicación en la ficha del chat.
String fechaPublicarDMY(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(ymd.trim());
  if (m == null) return ymd.trim();
  return '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

/// URL de descarga de una copia comprimida en `public/uploads/marketing/`.
String urlArchivoLocalMarketing(String archivoLocal) {
  final limpio = archivoLocal.trim();
  if (limpio.isEmpty) return '';
  return '$servidor/uploads/marketing/${Uri.encodeComponent(limpio)}';
}

/// URL para ver el archivo completo en Google Drive (`/file/d/<id>/view`).
String urlVerDrive(String id) {
  final limpio = id.trim();
  if (limpio.isEmpty) return '';
  return 'https://drive.google.com/file/d/${Uri.encodeComponent(limpio)}/view';
}

/// URL directa de descarga en Drive cuando el snapshot de chat solo trae el `id` del archivo.
String urlDescargaDrive(String id) {
  final limpio = id.trim();
  if (limpio.isEmpty) return '';
  return 'https://drive.google.com/uc?export=download&id=${Uri.encodeComponent(limpio)}';
}

/// URL directa de miniatura en Drive (como `Material::urlMiniatura` y `renderizarTarjetaMarketing`).
String urlMiniaturaDrive(String id, {int intento = 0, String tamano = 'w400'}) {
  final limpio = id.trim();
  if (limpio.isEmpty) return '';
  final base = 'https://drive.google.com/thumbnail?id=${Uri.encodeComponent(limpio)}&sz=$tamano';
  return intento > 0 ? '$base&r=$intento' : base;
}
