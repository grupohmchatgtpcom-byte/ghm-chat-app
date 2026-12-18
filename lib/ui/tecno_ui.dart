import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import 'apariencia.dart';

const tecnoOscuro = Color(0xFF0B0D12);
const tecnoPizarra = Color(0xFF171A21);
const tecnoDorado = Color(0xFFA16207);
const tecnoAmarillo = Color(0xFFFACC15);
const tecnoDoradoSuave = Color(0xFFFEF9C3);
const tecnoDoradoTexto = Color(0xFF854D0E);

/// Descarga un PDF autenticado de TECNOGHM y lo abre o comparte segun [compartir].
Future<void> descargarPdfTecno(
  BuildContext context, {
  required Api api,
  required String url,
  required String nombreArchivo,
  bool compartir = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  var abierto = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(width: 14),
          Expanded(child: Text('Generando $nombreArchivo…', style: TextStyle(color: pal.tinta))),
        ],
      ),
    ),
  ).whenComplete(() => abierto = false);

  try {
    final dir = await getTemporaryDirectory();
    final limpio = nombreArchivo.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${dir.path}/$limpio');
    await api.descargar(url, file);
    if (abierto) nav.pop();
    if (compartir) {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')]));
    } else {
      final res = await OpenFilex.open(file.path, type: 'application/pdf');
      if (res.type != ResultType.done) {
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')]));
      }
    }
  } on ApiError catch (e) {
    if (abierto) nav.pop();
    messenger.showSnackBar(SnackBar(content: Text(e.mensaje)));
  } catch (_) {
    if (abierto) nav.pop();
    messenger.showSnackBar(const SnackBar(content: Text('No se pudo generar el PDF.')));
  }
}

class TecnoBadge extends StatelessWidget {
  const TecnoBadge({
    super.key,
    required this.texto,
    required this.fondo,
    required this.colorTexto,
  });

  final String texto;
  final Color fondo;
  final Color colorTexto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        style: TextStyle(color: pal.oscuro(colorTexto), fontSize: 11, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class TecnoKpiCard extends StatelessWidget {
  const TecnoKpiCard({
    super.key,
    required this.titulo,
    required this.valor,
    this.subtitulo,
    this.colorValor,
  });

  final String titulo;
  final String valor;
  final String? subtitulo;
  final Color? colorValor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(titulo, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
          const SizedBox(height: 4),
          Text(
            valor,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: colorValor ?? pal.tinta),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (subtitulo != null && subtitulo!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitulo!,
              style: TextStyle(fontSize: 11, color: pal.gris),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}
