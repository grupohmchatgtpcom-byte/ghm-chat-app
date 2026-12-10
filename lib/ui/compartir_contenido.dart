import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import 'apariencia.dart';
import 'texto_con_formato.dart';

/// Utilidad central para compartir fichas (como PNG nítido), documentos, imágenes y textos
/// hacia WhatsApp u otras apps instaladas usando la hoja nativa de Android (`share_plus`).
class CompartirContenido {
  CompartirContenido._();

  /// Hook inyectable para pruebas unitarias/widget (en producción usa `SharePlus.instance.share`).
  static Future<ShareResult> Function(ShareParams params)? ejecutorPrueba;

  /// Registro temporal de los `RepaintBoundary` de las fichas visibles para compartirlas desde el menú contextual.
  static final Map<int, GlobalKey> _clavesFichas = {};

  static void registrarFicha(int mensajeId, GlobalKey clave) {
    if (mensajeId > 0) _clavesFichas[mensajeId] = clave;
  }

  static void olvidarFicha(int mensajeId, GlobalKey clave) {
    if (_clavesFichas[mensajeId] == clave) _clavesFichas.remove(mensajeId);
  }

  static GlobalKey? claveFicha(int mensajeId) => _clavesFichas[mensajeId];

  static Future<void> _lanzar(ShareParams params) async {
    final fn = ejecutorPrueba;
    if (fn != null) {
      await fn(params);
      return;
    }
    await SharePlus.instance.share(params);
  }

  static String _nombreSeguro(String nombre, {String defecto = 'archivo'}) {
    final limpio = nombre.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    return limpio.isEmpty ? defecto : limpio;
  }

  /// Comparte un adjunto del chat (imagen, PDF, Excel, video, audio, etc.) bajándolo si aún no está en caché.
  static Future<void> compartirAdjunto(
    BuildContext context,
    Archivos? archivos,
    Adjunto adjunto, {
    String texto = '',
  }) async {
    final mensajero = ScaffoldMessenger.of(context);
    if (adjunto.rutaLocal != null && File(adjunto.rutaLocal!).existsSync()) {
      try {
        await _lanzar(ShareParams(
          files: [XFile(adjunto.rutaLocal!, mimeType: adjunto.mime.isEmpty ? null : adjunto.mime, name: _nombreSeguro(adjunto.nombre))],
          text: texto.trim().isEmpty ? null : texto.trim(),
        ));
        return;
      } catch (_) {
        mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir el archivo.')));
        return;
      }
    }

    if (archivos == null) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo preparar el archivo para compartir.')));
      return;
    }

    final yaEsta = archivos.yaGuardado(adjunto);
    if (yaEsta != null && yaEsta.existsSync()) {
      try {
        await _lanzar(ShareParams(
          files: [XFile(yaEsta.path, mimeType: adjunto.mime.isEmpty ? null : adjunto.mime, name: _nombreSeguro(adjunto.nombre))],
          text: texto.trim().isEmpty ? null : texto.trim(),
        ));
        return;
      } catch (_) {
        mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir el archivo.')));
        return;
      }
    }

    final progreso = ValueNotifier<double>(0);
    final navegador = Navigator.of(context, rootNavigator: true);
    var abierto = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: ValueListenableBuilder<double>(
          valueListenable: progreso,
          builder: (_, p, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(adjunto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
              const SizedBox(height: 14),
              LinearProgressIndicator(value: p > 0 && p < 1 ? p : null, color: pal.azulPrimario, backgroundColor: pal.borde),
              const SizedBox(height: 8),
              Text(p > 0 && p < 1 ? 'Preparando… ${(p * 100).round()} %' : 'Preparando para compartir…', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
        ),
      ),
    ).whenComplete(() => abierto = false);

    void cerrar() {
      if (abierto) navegador.pop();
    }

    try {
      final f = await archivos.obtener(adjunto, alProgreso: (p) => progreso.value = p);
      cerrar();
      await _lanzar(ShareParams(
        files: [XFile(f.path, mimeType: adjunto.mime.isEmpty ? null : adjunto.mime, name: _nombreSeguro(adjunto.nombre))],
        text: texto.trim().isEmpty ? null : texto.trim(),
      ));
    } on ApiError catch (e) {
      cerrar();
      mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: no se pudo bajar el archivo.' : e.mensaje)));
    } catch (_) {
      cerrar();
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir el archivo.')));
    } finally {
      progreso.dispose();
    }
  }

  /// Comparte cualquier [ImageProvider] (FileImage, MemoryImage, NetworkImage, etc.) como PNG/archivo real.
  static Future<void> compartirImagenProvider(
    BuildContext context,
    ImageProvider provider, {
    String nombre = 'imagen.png',
    String texto = '',
  }) async {
    final mensajero = ScaffoldMessenger.of(context);
    try {
      // Atajo directo si es un FileImage ya en disco.
      if (provider is FileImage && provider.file.existsSync()) {
        await _lanzar(ShareParams(
          files: [XFile(provider.file.path, name: _nombreSeguro(nombre, defecto: 'imagen.jpg'))],
          text: texto.trim().isEmpty ? null : texto.trim(),
        ));
        return;
      }

      final completer = Completer<ui.Image>();
      final stream = provider.resolve(ImageConfiguration.empty);
      late ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          if (!completer.isCompleted) completer.complete(info.image);
          stream.removeListener(listener);
        },
        onError: (err, _) {
          if (!completer.isCompleted) completer.completeError(err);
          stream.removeListener(listener);
        },
      );
      stream.addListener(listener);

      final img = await completer.future.timeout(const Duration(seconds: 15));
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('Imagen vacía');

      final dir = await getTemporaryDirectory();
      final base = _nombreSeguro(nombre, defecto: 'imagen');
      final archivo = base.toLowerCase().endsWith('.png') ? base : '$base.png';
      final f = File('${dir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$archivo');
      await f.writeAsBytes(bytes.buffer.asUint8List(), flush: true);

      await _lanzar(ShareParams(
        files: [XFile(f.path, mimeType: 'image/png', name: archivo)],
        text: texto.trim().isEmpty ? null : texto.trim(),
      ));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir la imagen.')));
    }
  }

  /// Captura una ficha montada en un [RepaintBoundary] como PNG 2.5× y la comparte; si no se puede capturar, comparte texto.
  static Future<void> compartirFicha(
    BuildContext context, {
    GlobalKey? boundaryKey,
    required Mensaje mensaje,
  }) async {
    final mensajero = ScaffoldMessenger.of(context);
    final resumen = _resumenDeFicha(mensaje);
    final clave = boundaryKey ?? claveFicha(mensaje.id);
    try {
      final ro = clave?.currentContext?.findRenderObject();
      if (ro is RenderRepaintBoundary) {
        final img = await ro.toImage(pixelRatio: 2.5);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) {
          final dir = await getTemporaryDirectory();
          final tipo = _nombreSeguro(mensaje.accion?.entidadTipo ?? 'ficha', defecto: 'ficha');
          final id = mensaje.accion?.entidadId ?? mensaje.id;
          final nombre = '${tipo}_$id.png';
          final f = File('${dir.path}${Platform.pathSeparator}${DateTime.now().millisecondsSinceEpoch}_$nombre');
          await f.writeAsBytes(data.buffer.asUint8List(), flush: true);
          await _lanzar(ShareParams(
            files: [XFile(f.path, mimeType: 'image/png', name: nombre)],
            text: resumen.isEmpty ? null : resumen,
          ));
          return;
        }
      }
      if (resumen.isNotEmpty) {
        await _lanzar(ShareParams(text: resumen));
      } else {
        mensajero.showSnackBar(const SnackBar(content: Text('No se pudo preparar la ficha para compartir.')));
      }
    } catch (_) {
      if (resumen.isNotEmpty) {
        try {
          await _lanzar(ShareParams(text: resumen));
          return;
        } catch (_) {}
      }
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir la ficha.')));
    }
  }

  /// Punto de entrada único para compartir cualquier [Mensaje] (imagen, documento, ficha, ubicación o texto).
  static Future<void> compartirMensaje(
    BuildContext context,
    Mensaje mensaje, {
    Archivos? archivos,
    GlobalKey? fichaKey,
  }) async {
    final mensajero = ScaffoldMessenger.of(context);
    if (mensaje.adjunto != null) {
      await compartirAdjunto(context, archivos, mensaje.adjunto!, texto: mensaje.contenido);
      return;
    }
    if (mensaje.tipo == 'accion') {
      await compartirFicha(context, boundaryKey: fichaKey, mensaje: mensaje);
      return;
    }
    final texto = DatosUbicacion.deMensaje(mensaje)?.textoParaCopiar ?? sinFormato(mensaje.contenido.isNotEmpty ? mensaje.contenido : mensaje.resumen);
    if (texto.trim().isEmpty) {
      mensajero.showSnackBar(const SnackBar(content: Text('Este mensaje no tiene contenido para compartir.')));
      return;
    }
    try {
      await _lanzar(ShareParams(text: texto.trim()));
    } catch (_) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo compartir el mensaje.')));
    }
  }

  static String _resumenDeFicha(Mensaje m) {
    final acc = m.accion;
    if (acc == null) return sinFormato(m.resumen);
    final s = acc.snapshot;
    final partes = <String>[];
    final titulo = (s['titulo'] ?? s['tipo'] ?? s['nombre'] ?? acc.entidadTipo).toString().trim();
    if (titulo.isNotEmpty) partes.add(titulo);
    final folio = (s['folio'] ?? s['invoice_no'] ?? s['numero'] ?? '').toString().trim();
    if (folio.isNotEmpty) partes.add('#$folio');
    final desc = (s['descripcion'] ?? s['cliente'] ?? s['observacion'] ?? '').toString().trim();
    if (desc.isNotEmpty) partes.add(desc);
    return partes.isNotEmpty ? partes.join(' · ') : sinFormato(m.resumen);
  }
}
