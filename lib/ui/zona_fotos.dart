import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../pantallas/visor_imagenes.dart';
import 'camara.dart';
import 'ficha_comun.dart';

/// Hook opcional para pruebas de galería (como `camaraDePrueba` en `camara.dart`).
Future<List<XFile>> Function(int libres)? galeriaDePrueba;

int _seqZonaFotos = 0;

String _extensionImagenDesdeBytesONombre(Uint8List bytes, String nombre) {
  if (bytes.length >= 12) {
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return 'jpg';
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) return 'png';
    if (bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) return 'webp';
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38) return 'gif';
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return 'bmp';
    if (bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) {
      final marca = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (const {'heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'}.contains(marca)) return 'heic';
      if (marca == 'heif') return 'heif';
      if (const {'avif', 'avis'}.contains(marca)) return 'avif';
    }
  }
  final m = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif|avif)$', caseSensitive: false).firstMatch(nombre);
  if (m != null) {
    final ext = m.group(1)!.toLowerCase();
    return ext == 'jpeg' ? 'jpg' : ext;
  }
  return 'jpg';
}

Future<File?> _materializarFotoGaleria(XFile x) async {
  try {
    final bytes = await x.readAsBytes();
    if (bytes.isEmpty) return null;
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}zona_fotos_stage');
    if (!await dir.exists()) await dir.create(recursive: true);
    final ext = _extensionImagenDesdeBytesONombre(bytes, x.name.isNotEmpty ? x.name : x.path);
    final seq = ++_seqZonaFotos;
    final destino = File('${dir.path}${Platform.pathSeparator}zf_${DateTime.now().microsecondsSinceEpoch}_$seq.$ext');
    await destino.writeAsBytes(bytes, flush: true);
    return destino;
  } catch (_) {
    final f = File(x.path);
    try {
      if (await f.exists() && await f.length() > 0) return f;
    } catch (_) {}
    return null;
  }
}

String _etiquetaFormatoArchivo(File f) {
  final m = RegExp(r'\.([a-z0-9]{2,5})$', caseSensitive: false).firstMatch(f.path);
  final ext = (m?.group(1) ?? '').toUpperCase();
  return const {'HEIC', 'HEIF', 'AVIF', 'WEBP', 'PNG', 'JPG', 'JPEG'}.contains(ext) ? ext : 'FOTO';
}

/// Tomar o elegir fotos para un paso: las que ya hay, y la cámara y la galería con su tope. [lista] es de quien la usa:
/// aquí solo se le añade y se le quita, y [alCambiar] le avisa para que repinte.
class ZonaFotos extends StatelessWidget {
  const ZonaFotos({
    super.key,
    required this.clave,
    required this.titulo,
    required this.lista,
    required this.max,
    required this.alCambiar,
    this.ocupado = false,
  });

  /// La clave del botón de la cámara: `camara-$clave`.
  final String clave;

  /// El título del visor al ampliar una foto.
  final String titulo;
  final List<File> lista;
  final int max;
  final VoidCallback alCambiar;
  final bool ocupado;

  Future<void> _tomar(BuildContext context, ImageSource origen) async {
    final libres = max - lista.length;
    if (libres <= 0) {
      avisoCorto(context, 'Son hasta $max fotos.');
      return;
    }
    try {
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
        xs = x == null ? const [] : [x];
      } else if (galeriaDePrueba != null) {
        xs = await galeriaDePrueba!(libres);
      } else {
        xs = await _elegirDeGaleria(libres);
      }
      if (!context.mounted || xs.isEmpty) return;
      if (origen == ImageSource.gallery) {
        final agregadas = <File>[];
        var fallidas = 0;
        for (final x in xs.take(libres)) {
          final copia = await _materializarFotoGaleria(x);
          if (copia != null) {
            agregadas.add(copia);
          } else {
            fallidas++;
          }
        }
        if (!context.mounted) return;
        if (agregadas.isNotEmpty) {
          lista.addAll(agregadas);
          alCambiar();
        }
        if (fallidas > 0) {
          avisoCorto(
            context,
            agregadas.isEmpty
                ? 'No se pudieron leer las fotos seleccionadas. Inténtalo de nuevo.'
                : 'No se ${fallidas == 1 ? 'pudo leer 1 foto' : 'pudieron leer $fallidas fotos'} de la galería.',
            mal: true,
          );
        }
      } else {
        lista.addAll(xs.take(libres).map((x) => File(x.path)));
        alCambiar();
      }
    } on PlatformException {
      if (context.mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.');
    }
  }

  /// En Android con HEIC/HEIF/AVIF exóticos, `BitmapFactory` al redimensionar en cliente puede fallar con
  /// `PlatformException`; si pasa, se pide el archivo original y el servidor (`Imagick`) lo convierte y achica.
  Future<List<XFile>> _elegirDeGaleria(int libres) async {
    final picker = ImagePicker();
    if (libres == 1) {
      try {
        // Para una sola, la galería de una: la de varias deja marcar más y el resto se perdería sin avisar.
        final x = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
        return x == null ? const [] : [x];
      } on PlatformException {
        final x = await picker.pickImage(source: ImageSource.gallery);
        return x == null ? const [] : [x];
      }
    }
    try {
      return await picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 72, limit: libres);
    } on PlatformException {
      return await picker.pickMultiImage(limit: libres);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lista.isNotEmpty)
          SizedBox(
            height: 86,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < lista.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Stack(
                      children: [
                        GestureDetector(
                          onTap: () => verImagenes(context, [for (final f in lista) FileImage(f)], inicial: i, titulo: titulo),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.file(
                              lista[i],
                              width: 80,
                              height: 80,
                              fit: BoxFit.cover,
                              cacheWidth: 240,
                              errorBuilder: (_, __, ___) => Container(
                                width: 80,
                                height: 80,
                                color: const Color(0xFFE2E8F0),
                                alignment: Alignment.center,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(Icons.image_outlined, size: 24, color: Color(0xFF475569)),
                                    const SizedBox(height: 2),
                                    Text(
                                      _etiquetaFormatoArchivo(lista[i]),
                                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFF475569)),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: GestureDetector(
                            onTap: ocupado
                                ? null
                                : () {
                                    lista.removeAt(i);
                                    alCambiar();
                                  },
                            child: Container(
                              decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                              padding: const EdgeInsets.all(2),
                              child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: ValueKey('camara-$clave'),
                onPressed: ocupado || lista.length >= max ? null : () => _tomar(context, ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded),
                label: Text(lista.isEmpty ? 'Tomar foto' : (lista.length >= max ? 'Ya tienes $max' : 'Tomar otra')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: ValueKey('galeria-$clave'),
                onPressed: ocupado || lista.length >= max ? null : () => _tomar(context, ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galería'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
