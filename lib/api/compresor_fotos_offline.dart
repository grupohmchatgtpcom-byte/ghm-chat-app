import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

class _SolicitudCompresion {
  const _SolicitudCompresion(this.bytes, this.maxLado, this.calidad);

  final Uint8List bytes;
  final int maxLado;
  final int calidad;
}

Uint8List? _reencodificarJpegIsolate(_SolicitudCompresion s) {
  try {
    final dec = img.decodeImage(s.bytes);
    if (dec == null) return null;
    final orientada = img.bakeOrientation(dec);
    img.Image salida = orientada;
    if (orientada.width > s.maxLado || orientada.height > s.maxLado) {
      salida = orientada.width >= orientada.height
          ? img.copyResize(orientada, width: s.maxLado, interpolation: img.Interpolation.linear)
          : img.copyResize(orientada, height: s.maxLado, interpolation: img.Interpolation.linear);
    }
    final out = Uint8List.fromList(img.encodeJpg(salida, quality: s.calidad));
    // Si por algún motivo el archivo recomprimido pesara igual o más, conservamos el original.
    if (out.isEmpty || out.length >= s.bytes.length) return null;
    return out;
  } catch (_) {
    return null;
  }
}

/// Copia [origen] hacia [rutaDestino] comprimiéndolo de forma preventiva en un `Isolate` secundario (`compute`)
/// cuando supera [umbralBytes] (por defecto ~380 KB), redimensionando su lado mayor a [maxLado] (1600 px) en JPEG
/// calidad [calidad] (78, ~180–240 KB).
///
/// - No toca PDFs ni archivos pequeños (incluidos stubs de pruebas unitarias): los copia directo sin decodificar.
/// - Si la imagen no se puede decodificar o ya es más liviana que el resultado, cae con seguridad a `origen.copy`.
Future<void> copiarFotoOptimizada(
  File origen,
  String rutaDestino, {
  int umbralBytes = 380 * 1024,
  int maxLado = 1600,
  int calidad = 75,
}) async {
  final esPdf = rutaDestino.toLowerCase().endsWith('.pdf') || origen.path.toLowerCase().endsWith('.pdf');
  if (esPdf) {
    await origen.copy(rutaDestino);
    return;
  }
  int tam = 0;
  try {
    tam = await origen.length();
  } catch (_) {
    await origen.copy(rutaDestino);
    return;
  }
  if (tam <= umbralBytes) {
    await origen.copy(rutaDestino);
    return;
  }
  try {
    final crudos = await origen.readAsBytes();
    final optimizados = await compute(
      _reencodificarJpegIsolate,
      _SolicitudCompresion(crudos, maxLado, calidad),
    );
    if (optimizados != null && optimizados.isNotEmpty) {
      final tmp = File('$rutaDestino.tmp');
      await tmp.writeAsBytes(optimizados, flush: true);
      final dest = File(rutaDestino);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(rutaDestino);
      return;
    }
  } catch (_) {}
  await origen.copy(rutaDestino);
}
