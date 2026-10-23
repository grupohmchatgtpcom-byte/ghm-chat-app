import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'tema.dart';

/// Los trazos de una firma hecha con el dedo. Sale como PNG en `data:image/png;base64,…`, lo que espera el servidor
/// (`Amonestacion::firmaValida`: el prefijo, la cabecera PNG y entre 120 B y 300 KB). Se dibuja al tamaño del recuadro
/// en puntos, no en píxeles: así pesa unos pocos KB.
class FirmaControl extends ChangeNotifier {
  final _trazos = <List<Offset>>[];
  Size _tamanio = Size.zero;

  bool get vacia => _trazos.every((t) => t.length < 2);

  void _empezar(Offset p) {
    _trazos.add([p]);
    notifyListeners();
  }

  void _seguir(Offset p) {
    if (_trazos.isEmpty) return;
    _trazos.last.add(p);
    notifyListeners();
  }

  void borrar() {
    _trazos.clear();
    notifyListeners();
  }

  void _pintar(Canvas lienzo) {
    final pincel = Paint()
      ..color = tinta
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final t in _trazos) {
      if (t.length < 2) continue;
      final camino = Path()..moveTo(t.first.dx, t.first.dy);
      for (final p in t.skip(1)) {
        camino.lineTo(p.dx, p.dy);
      }
      lienzo.drawPath(camino, pincel);
    }
  }

  /// La firma en PNG, o null si no hay nada firmado.
  Future<String?> comoDataUrl() async {
    if (vacia || _tamanio.isEmpty) return null;
    final grabadora = ui.PictureRecorder();
    final lienzo = Canvas(grabadora);
    lienzo.drawRect(Offset.zero & _tamanio, Paint()..color = Colors.white);
    _pintar(lienzo);
    final imagen = await grabadora.endRecording().toImage(_tamanio.width.ceil(), _tamanio.height.ceil());
    final datos = await imagen.toByteData(format: ui.ImageByteFormat.png);
    imagen.dispose();
    if (datos == null) return null;
    return 'data:image/png;base64,${base64Encode(datos.buffer.asUint8List())}';
  }
}

/// El recuadro donde se firma, con «Borrar».
class RecuadroFirma extends StatelessWidget {
  const RecuadroFirma({super.key, required this.control, this.alto = 160});

  final FirmaControl control;
  final double alto;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: alto,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF94A3B8), width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: LayoutBuilder(
              builder: (context, caja) {
                control._tamanio = Size(caja.maxWidth, caja.maxHeight);
                return GestureDetector(
                  onPanStart: (d) => control._empezar(d.localPosition),
                  onPanUpdate: (d) => control._seguir(d.localPosition),
                  child: ListenableBuilder(
                    listenable: control,
                    builder: (context, _) => CustomPaint(
                      painter: _PintorFirma(control),
                      child: control.vacia
                          ? const Center(child: Text('Firma aquí con el dedo', style: TextStyle(color: gris2, fontSize: 14)))
                          : const SizedBox.expand(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: control.borrar,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Borrar la firma'),
          ),
        ),
      ],
    );
  }
}

class _PintorFirma extends CustomPainter {
  _PintorFirma(this.control) : super(repaint: control);

  final FirmaControl control;

  @override
  void paint(Canvas canvas, Size size) => control._pintar(canvas);

  @override
  bool shouldRepaint(covariant _PintorFirma old) => true;
}
