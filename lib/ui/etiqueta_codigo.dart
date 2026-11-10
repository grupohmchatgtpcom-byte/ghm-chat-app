import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'apariencia.dart';

// La etiqueta del código GENERADO (10 nov 2026, «Códigos de barras»): el EAN-13 interno que da el servidor («20» + el id del
// producto + su dígito de control), dibujado aquí para pegarlo en el producto. La web la baja en PNG («Descargar la
// etiqueta»); aquí se comparte en PNG (guardarla, mandarla a la impresora o por WhatsApp). El código NO se calcula en la
// app: llega en `generado`. Aquí solo se dibuja, y un EAN-13 con el dígito de control malo no se dibuja.

const _l = ['0001101', '0011001', '0010011', '0111101', '0100011', '0110001', '0101111', '0111011', '0110111', '0001011'];
const _g = ['0100111', '0110011', '0011011', '0100001', '0011101', '0111001', '0000101', '0010001', '0001001', '0010111'];
const _r = ['1110010', '1100110', '1101100', '1000010', '1011100', '1001110', '1010000', '1000100', '1001000', '1110100'];

/// Con qué tabla va cada una de las 6 cifras de la izquierda, según la primera.
const _paridad = ['LLLLLL', 'LLGLGG', 'LLGGLG', 'LLGGGL', 'LGLLGG', 'LGGLLG', 'LGGGLL', 'LGLGLG', 'LGLGGL', 'LGGLGL'];

/// ¿Es un EAN-13 con su dígito de control bueno?
bool esEan13(String codigo) {
  if (!RegExp(r'^\d{13}$').hasMatch(codigo)) return false;
  var suma = 0;
  for (var i = 0; i < 12; i++) {
    suma += (codigo.codeUnitAt(i) - 48) * (i.isEven ? 1 : 3);
  }
  return (10 - suma % 10) % 10 == codigo.codeUnitAt(12) - 48;
}

/// Los 95 módulos de un EAN-13 (true = barra), o null si no es un EAN-13 bueno.
List<bool>? modulosEan13(String codigo) {
  if (!esEan13(codigo)) return null;
  final d = [for (final c in codigo.codeUnits) c - 48];
  final b = StringBuffer('101');
  final par = _paridad[d[0]];
  for (var i = 1; i <= 6; i++) {
    b.write(par[i - 1] == 'L' ? _l[d[i]] : _g[d[i]]);
  }
  b.write('01010');
  for (var i = 7; i <= 12; i++) {
    b.write(_r[d[i]]);
  }
  b.write('101');
  return [for (final c in b.toString().split('')) c == '1'];
}

/// La etiqueta: el nombre del producto, las barras y el código debajo. Siempre en blanco y negro (es para imprimir).
class EtiquetaCodigo extends StatelessWidget {
  const EtiquetaCodigo({super.key, required this.codigo, required this.nombre});

  final String codigo;
  final String nombre;

  @override
  Widget build(BuildContext context) {
    final modulos = modulosEan13(codigo);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            nombre,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.black, fontSize: 13, fontWeight: FontWeight.w700, height: 1.25),
          ),
          const SizedBox(height: 8),
          if (modulos != null)
            SizedBox(width: 113 * 2.4, height: 78, child: CustomPaint(painter: _Barras(modulos)))
          else
            const SizedBox(height: 78, child: Center(child: Text('Este código no es un EAN-13', style: TextStyle(color: Colors.black54)))),
          const SizedBox(height: 4),
          Text(
            codigo.length == 13 ? '${codigo[0]}  ${codigo.substring(1, 7)}  ${codigo.substring(7)}' : codigo,
            style: const TextStyle(color: Colors.black, fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 2, fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}

class _Barras extends CustomPainter {
  _Barras(this.modulos);

  final List<bool> modulos;

  @override
  void paint(Canvas canvas, Size size) {
    // 11 módulos de margen a la izquierda y 7 a la derecha (la zona en blanco que pide el lector).
    final ancho = size.width / (modulos.length + 18);
    final negro = Paint()..color = Colors.black;
    for (var i = 0; i < modulos.length; i++) {
      if (!modulos[i]) continue;
      canvas.drawRect(Rect.fromLTWH((11 + i) * ancho, 0, ancho + 0.01, size.height), negro);
    }
  }

  @override
  bool shouldRepaint(_Barras old) => old.modulos != modulos;
}

/// La hoja con la etiqueta y «Compartir la etiqueta» (PNG): para guardarla o imprimirla.
Future<void> verEtiquetaCodigo(BuildContext context, {required String codigo, required String nombre}) {
  final llave = GlobalKey();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('La etiqueta del código', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 4),
            Text('Imprímela y pégala en el producto: el POS lo encuentra con el lector.', style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
            const SizedBox(height: 14),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(6)),
                child: RepaintBoundary(key: llave, child: EtiquetaCodigo(codigo: codigo, nombre: nombre)),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('cb_etiqueta_compartir'),
              onPressed: () => _compartir(hoja, llave, codigo),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Compartir la etiqueta'),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _compartir(BuildContext context, GlobalKey llave, String codigo) async {
  final aviso = ScaffoldMessenger.maybeOf(context);
  try {
    final caja = llave.currentContext?.findRenderObject();
    if (caja is! RenderRepaintBoundary) return;
    // A 4x: nítida al imprimirla.
    final imagen = await caja.toImage(pixelRatio: 4);
    final datos = await imagen.toByteData(format: ui.ImageByteFormat.png);
    if (datos == null) return;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/etiqueta_$codigo.png');
    await f.writeAsBytes(datos.buffer.asUint8List(), flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/png')], text: 'Código $codigo'));
  } catch (_) {
    aviso?.showSnackBar(const SnackBar(content: Text('No se pudo preparar la etiqueta. Inténtalo otra vez.')));
  }
}
