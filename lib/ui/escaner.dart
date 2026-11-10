import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

// El lector de códigos de barras con la cámara (10 nov 2026, «Códigos de barras»), como el de la web
// (`chat/codigos_barras.blade.php`, que usa ZXing): lee los códigos de los productos y devuelve el código y su formato con
// el NOMBRE DE ZXING (EAN_13, CODE_128…), que es lo que el servidor traduce a `products.barcode_type`
// (`CodigosDeBarras::tipoDe`). Con otro nombre, el servidor lo adivina por su forma.

/// Lo que leyó la cámara.
typedef CodigoLeido = ({String codigo, String formato});

/// Las pruebas ponen aquí su lector: el de verdad pide la cámara.
@visibleForTesting
Future<CodigoLeido?> Function()? escanerDePrueba;

/// Los de los productos: los mismos seis que entiende la ficha. Un QR o un PDF417 no es el código de un producto.
const formatosDeProducto = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code39,
  BarcodeFormat.code128,
];

/// El nombre de ZXing de un formato (el de la web); vacío si no es de los de un producto.
String formatoZxing(BarcodeFormat f) => switch (f) {
      BarcodeFormat.ean13 => 'EAN_13',
      BarcodeFormat.ean8 => 'EAN_8',
      BarcodeFormat.upcA => 'UPC_A',
      BarcodeFormat.upcE => 'UPC_E',
      BarcodeFormat.code39 => 'CODE_39',
      BarcodeFormat.code128 => 'CODE_128',
      _ => '',
    };

/// Abre la cámara hasta que lee un código. Null si se cierra sin leer nada.
Future<CodigoLeido?> leerCodigoDeBarras(BuildContext context, {String titulo = 'Escanea el código del producto'}) {
  final prueba = escanerDePrueba;
  if (prueba != null) return prueba();
  return Navigator.of(context).push<CodigoLeido>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => EscanerPantalla(titulo: titulo)));
}

class EscanerPantalla extends StatefulWidget {
  const EscanerPantalla({super.key, required this.titulo});

  final String titulo;

  @override
  State<EscanerPantalla> createState() => _EscanerPantallaState();
}

class _EscanerPantallaState extends State<EscanerPantalla> {
  final _c = MobileScannerController(formats: formatosDeProducto, detectionSpeed: DetectionSpeed.noDuplicates);
  bool _leido = false;
  bool _linterna = false;

  @override
  void dispose() {
    unawaited(_c.dispose());
    super.dispose();
  }

  void _alLeer(BarcodeCapture captura) {
    if (_leido || !mounted) return;
    for (final b in captura.barcodes) {
      final codigo = (b.rawValue ?? '').trim();
      if (codigo.isEmpty) continue;
      _leido = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop<CodigoLeido>((codigo: codigo, formato: formatoZxing(b.format)));
      return;
    }
  }

  Future<void> _cambiarLinterna() async {
    try {
      await _c.toggleTorch();
      HapticFeedback.selectionClick();
      if (mounted) setState(() => _linterna = !_linterna);
    } catch (_) {
      // Sin linterna: se queda como está.
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(controller: _c, onDetect: _alLeer),
            // La ventana donde va el código: lo de fuera, oscurecido.
            IgnorePointer(
              child: LayoutBuilder(builder: (context, caja) {
                final ancho = (caja.maxWidth - 56).clamp(200.0, 420.0);
                return CustomPaint(painter: _Ventana(ancho: ancho, alto: ancho * 0.52), size: Size(caja.maxWidth, caja.maxHeight));
              }),
            ),
            SafeArea(
              child: Column(
                children: [
                  SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Cerrar',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
                        ),
                        Expanded(
                          child: Text(
                            widget.titulo,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          tooltip: _linterna ? 'Apagar la linterna' : 'Encender la linterna',
                          onPressed: _cambiarLinterna,
                          icon: Icon(_linterna ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded,
                              color: _linterna ? const Color(0xFFFCD34D) : Colors.white),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                  const Spacer(),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(28, 0, 28, 36),
                    child: Text(
                      'Pon el código de barras dentro del recuadro. Se lee solo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 15, height: 1.4, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ventana extends CustomPainter {
  _Ventana({required this.ancho, required this.alto});

  final double ancho;
  final double alto;

  @override
  void paint(Canvas canvas, Size size) {
    final centro = Offset(size.width / 2, size.height / 2 - 20);
    final hueco = RRect.fromRectAndRadius(Rect.fromCenter(center: centro, width: ancho, height: alto), const Radius.circular(18));
    final fuera = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(hueco)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(fuera, Paint()..color = const Color(0x99000000));
    canvas.drawRRect(hueco, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
    // La raya del medio, la que «lee».
    canvas.drawLine(
      Offset(centro.dx - ancho / 2 + 18, centro.dy),
      Offset(centro.dx + ancho / 2 - 18, centro.dy),
      Paint()
        ..color = const Color(0xCCEF4444)
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_Ventana old) => old.ancho != ancho || old.alto != alto;
}
