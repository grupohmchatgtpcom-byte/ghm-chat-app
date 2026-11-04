import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'apariencia.dart';

// Las piezas que comparten la herramienta «Checkin de vehículos», «Vehículos» de Mi panel y su ficha (app 0.9.18).

/// El dibujo de cada tipo de vehículo (`icoDe` de la web).
IconData iconoDeVehiculo(String tipo) => switch (tipo) {
      'moto' => Icons.two_wheeler_rounded,
      'camion' || 'van' => Icons.local_shipping_rounded,
      _ => Icons.directions_car_rounded,
    };

/// `423533` → `423.533`.
String conMiles(num n) {
  final t = n.abs().round().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var k = 0; k < t.length; k++) {
    if (k > 0 && (t.length - k) % 3 == 0) b.write('.');
    b.write(t[k]);
  }
  return b.toString();
}

/// Los litros, como la web: miles con punto y hasta un decimal con coma.
String litrosDe(num n) {
  final entero = n.truncate();
  final decimal = ((n - entero).abs() * 10).round();
  if (decimal == 0) return conMiles(n.round());
  if (decimal == 10) return conMiles(entero + (n < 0 ? -1 : 1));
  return '${conMiles(entero)},$decimal';
}

/// La placa: una placa de verdad es blanca también de noche.
class PlacaVehiculo extends StatelessWidget {
  const PlacaVehiculo(this.placa, {super.key, this.sobreOscuro = false});

  final String placa;

  /// Sobre la cabecera oscura: sin el borde negro.
  final bool sobreOscuro;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5), border: Border.all(color: sobreOscuro ? Colors.white : const Color(0xFF0F172A), width: 1.5)),
        child: Text(
          placa.isEmpty ? 'SIN PLACA' : placa,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: Color(0xFF0F172A), fontFeatures: [FontFeature.tabularFigures()]),
        ),
      );
}

/// El dibujo del vehículo en su cuadro.
class IconoVehiculo extends StatelessWidget {
  const IconoVehiculo({super.key, required this.tipo, this.lado = 48});

  final String tipo;
  final double lado;

  @override
  Widget build(BuildContext context) => Container(
        width: lado,
        height: lado,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(14)),
        child: Icon(iconoDeVehiculo(tipo), size: lado * 0.52, color: pal.oscuro(const Color(0xFF1D4ED8))),
      );
}

/// La cabecera de color fijo del mapa y del vehículo: oscura de día; de noche, una tarjeta más.
Color get fondoDeCabeceraVehiculo => pal.nocturno ? pal.tarjeta : const Color(0xFF0F172A);

/// Lo dibujado con el dedo. Sale de la pantalla como un PNG sobre blanco: uno transparente saldría negro en algún visor.
class FirmaControlador extends ChangeNotifier {
  final _trazos = <List<Offset>>[];
  int _movidas = 0;
  Size _tamano = Size.zero;
  int? _dedo;

  List<List<Offset>> get trazos => _trazos;

  /// Con menos de esto no hay firma: es un toque sin querer (la web pide lo mismo).
  static const minimo = 3;

  bool get lista => _movidas >= minimo;
  bool get vacia => _trazos.isEmpty;

  void empezar(int dedo, Offset p, Size tamano) {
    if (_dedo != null) return;
    _dedo = dedo;
    _tamano = tamano;
    _trazos.add([p]);
    notifyListeners();
  }

  void seguir(int dedo, Offset p) {
    if (dedo != _dedo) return;
    _trazos.last.add(p);
    _movidas++;
    notifyListeners();
  }

  void soltar(int dedo) {
    if (dedo == _dedo) _dedo = null;
  }

  void borrar() {
    _trazos.clear();
    _movidas = 0;
    _dedo = null;
    notifyListeners();
  }

  static void pintar(Canvas c, List<List<Offset>> trazos, {double escala = 1}) {
    final tinta = Paint()
      ..color = const Color(0xFF0F172A)
      ..strokeWidth = 2.4 * escala
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final t in trazos) {
      if (t.length == 1) {
        c.drawCircle(t.first * escala, 1.1 * escala, Paint()..color = tinta.color);
        continue;
      }
      final linea = Path()..moveTo(t.first.dx * escala, t.first.dy * escala);
      for (final p in t.skip(1)) {
        linea.lineTo(p.dx * escala, p.dy * escala);
      }
      c.drawPath(linea, tinta);
    }
  }

  /// Los bytes del PNG, o null si no se pudo.
  Future<List<int>?> comoPng({double escala = 3}) async {
    if (_tamano.isEmpty) return null;
    final r = ui.PictureRecorder();
    final c = Canvas(r);
    c.drawRect(Offset.zero & (_tamano * escala), Paint()..color = Colors.white);
    pintar(c, _trazos, escala: escala);
    final img = await r.endRecording().toImage((_tamano.width * escala).round(), (_tamano.height * escala).round());
    try {
      final datos = await img.toByteData(format: ui.ImageByteFormat.png);
      return datos?.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }

  /// El archivo que se sube.
  Future<File?> comoArchivo() async {
    final png = await comoPng();
    if (png == null) return null;
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/firma_${DateTime.now().microsecondsSinceEpoch}.png').writeAsBytes(png, flush: true);
  }
}

/// El lienzo: papel blanco, de día y de noche, con su raya y su pista. Con el dedo, sin gestos: dentro de una lista el
/// primer trazo vertical lo ganaría el scroll.
class LienzoFirma extends StatelessWidget {
  const LienzoFirma({super.key, required this.c, required this.alto});

  final FirmaControlador c;
  final double alto;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Firma con el dedo',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: alto,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFCBD5E1))),
            child: LayoutBuilder(
              builder: (_, caja) {
                final tamano = caja.biggest;
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => c.empezar(e.pointer, e.localPosition, tamano),
                  onPointerMove: (e) => c.seguir(e.pointer, e.localPosition),
                  onPointerUp: (e) => c.soltar(e.pointer),
                  onPointerCancel: (e) => c.soltar(e.pointer),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned(left: 18, right: 18, bottom: alto * 0.26, child: Container(height: 1, color: const Color(0xFFCBD5E1))),
                      ListenableBuilder(
                        listenable: c,
                        builder: (context, _) => c.vacia
                            ? Align(
                                alignment: const Alignment(0, 0.72),
                                child: const Text('Firma aquí con el dedo', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF64748B))),
                              )
                            : const SizedBox.shrink(),
                      ),
                      CustomPaint(painter: _Tinta(c)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
}

class _Tinta extends CustomPainter {
  _Tinta(this.c) : super(repaint: c);

  final FirmaControlador c;

  @override
  void paint(Canvas canvas, Size size) => FirmaControlador.pintar(canvas, c.trazos);

  @override
  bool shouldRepaint(_Tinta antes) => false;
}
