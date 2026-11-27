import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../estado/celebraciones_estado.dart';

/// Saludo de cumpleaños a pantalla completa (26 nov 2026, como `chat-cumpleanos.js` + `chat-cumpleanos.css` de la web):
/// confeti cayendo, caja de regalo que vibra, desata el lazo, retira la cinta, abre la tapa y saca la torta con velitas.
Future<void> mostrarSaludoCumpleanos(BuildContext context, MiCumpleanos datos) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: const Color(0xF50C1228),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (contexto, _, __) => _SaludoCumpleanos(datos: datos),
      transitionBuilder: (_, a, __, hijo) {
        final t = CurvedAnimation(parent: a, curve: const Cubic(0.23, 1, 0.32, 1));
        return FadeTransition(opacity: t, child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(t), child: hijo));
      },
    );

bool _sinAnimar(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

class _SaludoCumpleanos extends StatefulWidget {
  const _SaludoCumpleanos({required this.datos});

  final MiCumpleanos datos;

  @override
  State<_SaludoCumpleanos> createState() => _SaludoCumpleanosState();
}

class _SaludoCumpleanosState extends State<_SaludoCumpleanos> with TickerProviderStateMixin {
  late final AnimationController _secuencia;
  late final AnimationController _llamas;
  late final AnimationController _confeti;
  late final List<_PiezaConfeti> _piezas;
  bool _arrancado = false;

  static const _colores = [
    Color(0xFFFBBF24),
    Color(0xFFF43F5E),
    Color(0xFF38BDF8),
    Color(0xFF34D399),
    Color(0xFFA78BFA),
    Color(0xFFFB923C),
    Color(0xFFFFFFFF),
  ];

  @override
  void initState() {
    super.initState();
    _secuencia = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300));
    _llamas = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _confeti = AnimationController(vsync: this, duration: const Duration(seconds: 16));
    final r = math.Random(26);
    _piezas = [
      for (var k = 0; k < 65; k++)
        _PiezaConfeti(
          x: r.nextDouble(),
          y: r.nextDouble(),
          w: 5 + r.nextDouble() * 5,
          h: 8 + r.nextDouble() * 6,
          vel: 0.7 + r.nextDouble() * 1.4,
          vaiven: 2 + r.nextDouble() * 3,
          fase: r.nextDouble() * math.pi * 2,
          giro: r.nextDouble() * math.pi * 2,
          velGiro: (r.nextDouble() - 0.5) * 6,
          color: _colores[k % _colores.length],
        ),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sinAnimar(context)) {
      _llamas.stop();
      _llamas.value = 0.5;
      _confeti.stop();
      _confeti.value = 0.25;
      _secuencia.value = 1.0;
      _arrancado = true;
    } else {
      if (!_arrancado) {
        _arrancado = true;
        _secuencia.forward();
      }
      if (!_llamas.isAnimating) _llamas.repeat(reverse: true);
      if (!_confeti.isAnimating) _confeti.repeat();
    }
  }

  @override
  void dispose() {
    _secuencia.dispose();
    _llamas.dispose();
    _confeti.dispose();
    super.dispose();
  }

  void _repetir() {
    if (_sinAnimar(context)) return;
    _secuencia.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final textoAnim = CurvedAnimation(
      parent: _secuencia,
      curve: const Interval(0.74, 1.0, curve: Cubic(0.23, 1, 0.32, 1)),
    );
    return Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.3),
            radius: 1.05,
            colors: [Color(0xFF1E2952), Color(0xFF0C1228), Color(0xFF080C1C)],
            stops: [0.0, 0.7, 1.0],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(size: Size.infinite, painter: _PintorConfeti(_confeti, _piezas)),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RepaintBoundary(
                          child: SizedBox(
                            width: 220,
                            height: 215,
                            child: CustomPaint(
                              painter: _PintorEscenaCumple(secuencia: _secuencia, llamas: _llamas),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        AnimatedBuilder(
                          animation: textoAnim,
                          builder: (_, hijo) => Opacity(
                            opacity: textoAnim.value,
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - textoAnim.value)),
                              child: hijo,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0x29FBBF24),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: const Color(0x6BFBBF24)),
                                ),
                                child: const Text(
                                  'GRUPO GHM · HOY CELEBRAMOS TU DÍA',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: Color(0xFFFDE68A),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.datos.titulo,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 27,
                                  height: 1.15,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: Colors.white,
                                  shadows: [Shadow(color: Color(0x47FBBF24), blurRadius: 18)],
                                ),
                              ),
                              const SizedBox(height: 10),
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 380),
                                child: Text(
                                  widget.datos.mensaje,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(fontSize: 15.5, height: 1.5, color: Color(0xFFE2E8F0)),
                                ),
                              ),
                              const SizedBox(height: 22),
                              SizedBox(
                                width: 220,
                                height: 50,
                                child: FilledButton(
                                  key: const ValueKey('cumpleanos_gracias'),
                                  onPressed: () => Navigator.of(context).pop(),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFF59E0B),
                                    foregroundColor: const Color(0xFF1E1B4B),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  ),
                                  child: const Text('¡Gracias! 🎉', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                                ),
                              ),
                              const SizedBox(height: 6),
                              TextButton(
                                key: const ValueKey('cumpleanos_repetir'),
                                onPressed: _repetir,
                                style: TextButton.styleFrom(foregroundColor: const Color(0xFFCBD5E1)),
                                child: const Text('🎁 Ver animación otra vez', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PiezaConfeti {
  const _PiezaConfeti({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.vel,
    required this.vaiven,
    required this.fase,
    required this.giro,
    required this.velGiro,
    required this.color,
  });

  final double x;
  final double y;
  final double w;
  final double h;
  final double vel;
  final double vaiven;
  final double fase;
  final double giro;
  final double velGiro;
  final Color color;
}

class _PintorConfeti extends CustomPainter {
  _PintorConfeti(this.vuelta, this.piezas) : super(repaint: vuelta);

  final Animation<double> vuelta;
  final List<_PiezaConfeti> piezas;

  @override
  void paint(Canvas canvas, Size s) {
    final v = vuelta.value;
    final p = Paint();
    for (final c in piezas) {
      final y = ((c.y + v * c.vel) % 1) * (s.height + 24) - 12;
      final x = c.x * s.width + math.sin(v * math.pi * 2 * c.vaiven + c.fase) * 18;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(c.giro + v * c.velGiro * math.pi);
      p.color = c.color.withValues(alpha: 0.82);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: c.w, height: c.h), p);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PintorConfeti antes) => antes.piezas != piezas;
}

class _PintorEscenaCumple extends CustomPainter {
  _PintorEscenaCumple({required this.secuencia, required this.llamas}) : super(repaint: Listenable.merge([secuencia, llamas]));

  final Animation<double> secuencia;
  final Animation<double> llamas;

  static const _easeOut = Cubic(0.23, 1, 0.32, 1);
  static const _easeIo = Cubic(0.77, 0, 0.175, 1);

  static double _tramo(double t, double a, double b, Curve curva) {
    if (t <= a) return 0;
    if (t >= b) return 1;
    return curva.transform((t - a) / (b - a));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = secuencia.value;
    canvas.save();
    canvas.scale(size.width / 240, size.height / 235);

    // 1. Sombra base.
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(120, 216), width: 148, height: 22),
      Paint()..color = const Color(0x57000000),
    );

    // 2. Destellos al abrir la caja.
    _pintarChispas(canvas, _tramo(t, 0.53, 0.92, _easeOut));

    // 3. Torta de cumpleaños (sube desde el interior de la caja).
    _pintarTorta(canvas, _tramo(t, 0.57, 0.90, _easeOut));

    // 4. Caja de regalo completa.
    _pintarCaja(canvas, t);

    canvas.restore();
  }

  void _pintarChispas(Canvas canvas, double p) {
    if (p <= 0 || p >= 1) return;
    final op = p < 0.35 ? (p / 0.35) : (1 - (p - 0.35) / 0.65);
    final dy = 18 - 52 * p;
    final sc = 0.9 + 0.22 * p;
    canvas.save();
    canvas.translate(120, 115 + dy);
    canvas.scale(sc);
    canvas.translate(-120, -115);

    _estrella(canvas, 58, 92, 13, const Color(0xFFFDE68A).withValues(alpha: op));
    _estrella(canvas, 182, 86, 10, const Color(0xFF38BDF8).withValues(alpha: op));
    canvas.drawCircle(const Offset(88, 70), 4, Paint()..color = const Color(0xFFFB7185).withValues(alpha: op));
    canvas.drawCircle(const Offset(154, 68), 3.5, Paint()..color = const Color(0xFF34D399).withValues(alpha: op));
    canvas.drawCircle(const Offset(120, 52), 4.5, Paint()..color = const Color(0xFFFBBF24).withValues(alpha: op));
    canvas.restore();
  }

  static void _estrella(Canvas canvas, double cx, double cy, double r, Color color) {
    final path = Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + r * 0.31, cy - r * 0.31)
      ..lineTo(cx + r, cy)
      ..lineTo(cx + r * 0.31, cy + r * 0.31)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - r * 0.31, cy + r * 0.31)
      ..lineTo(cx - r, cy)
      ..lineTo(cx - r * 0.31, cy - r * 0.31)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _pintarTorta(Canvas canvas, double p) {
    if (p <= 0) return;
    final op = math.min(1.0, p / 0.7);
    final dy = p < 0.7 ? (58 + (-14 - 58) * (p / 0.7)) : (-14 + 4 * ((p - 0.7) / 0.3));
    final sc = p < 0.7 ? (0.9 + 0.12 * (p / 0.7)) : (1.02 - 0.02 * ((p - 0.7) / 0.3));

    canvas.saveLayer(const Rect.fromLTWH(0, 0, 240, 235), Paint()..color = Color.fromRGBO(255, 255, 255, op));
    canvas.translate(120, 145 + dy);
    canvas.scale(sc);
    canvas.translate(-120, -145);

    // Plato.
    canvas.drawOval(Rect.fromCenter(center: const Offset(120, 144), width: 116, height: 16), Paint()..color = const Color(0xFFF8FAFC));

    // Piso inferior.
    const rInf = Rect.fromLTWH(68, 108, 104, 36);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rInf, const Radius.circular(8)),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFDE68A), Color(0xFFF59E0B)]).createShader(rInf),
    );
    final glaseadoInf = Path()
      ..moveTo(68, 116)
      ..cubicTo(72, 121, 78, 121, 82, 118)
      ..cubicTo(86, 121, 90, 119, 92, 116)
      ..cubicTo(97, 112, 104, 112, 116, 116)
      ..cubicTo(124, 121, 132, 121, 140, 116)
      ..cubicTo(148, 112, 158, 112, 172, 116)
      ..lineTo(172, 108)
      ..lineTo(68, 108)
      ..close();
    canvas.drawPath(glaseadoInf, Paint()..color = const Color(0xFFFFFBEB));

    // Piso superior.
    const rSup = Rect.fromLTWH(82, 78, 76, 32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rSup, const Radius.circular(7)),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBCFE8), Color(0xFFF472B6)]).createShader(rSup),
    );
    final glaseadoSup = Path()
      ..moveTo(82, 86)
      ..cubicTo(88, 91, 96, 91, 102, 86)
      ..cubicTo(108, 82, 114, 82, 120, 86)
      ..cubicTo(126, 91, 132, 91, 138, 86)
      ..cubicTo(144, 82, 150, 82, 158, 86)
      ..lineTo(158, 78)
      ..lineTo(82, 78)
      ..close();
    canvas.drawPath(glaseadoSup, Paint()..color = Colors.white);

    // Chispitas de colores.
    for (final (x, y, r, color) in const [
      (96.0, 96.0, 2.2, Color(0xFFFDE047)),
      (114.0, 100.0, 2.2, Color(0xFF38BDF8)),
      (132.0, 95.0, 2.2, Color(0xFF34D399)),
      (146.0, 101.0, 2.2, Color(0xFFFDE047)),
      (86.0, 128.0, 2.4, Color(0xFFF43F5E)),
      (108.0, 132.0, 2.4, Color(0xFF38BDF8)),
      (134.0, 127.0, 2.4, Color(0xFFA78BFA)),
      (154.0, 132.0, 2.4, Color(0xFF34D399)),
    ]) {
      canvas.drawCircle(Offset(x, y), r, Paint()..color = color);
    }

    // Velitas (3) y sus llamas.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(97, 56, 7, 22), const Radius.circular(2.5)), Paint()..color = const Color(0xFF38BDF8));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(116.5, 50, 7, 28), const Radius.circular(2.5)), Paint()..color = const Color(0xFFFBBF24));
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(136, 56, 7, 22), const Radius.circular(2.5)), Paint()..color = const Color(0xFF34D399));

    _llama(canvas, 100.5, 54.5, 15.5, llamas.value);
    _llama(canvas, 120.0, 48.5, 16.5, (llamas.value + 0.2) % 1);
    _llama(canvas, 139.5, 54.5, 15.5, (llamas.value + 0.38) % 1);

    canvas.restore();
  }

  static void _llama(Canvas canvas, double cx, double baseY, double alto, double phase) {
    final s = Curves.easeInOut.transform(phase);
    final sy = 0.94 + 0.14 * s;
    final ang = (-4 + 8 * s) * math.pi / 180;
    canvas.save();
    canvas.translate(cx, baseY);
    canvas.rotate(ang);
    canvas.scale(1, sy);
    final rect = Rect.fromLTWH(-4.5, -alto, 9, alto);
    final path = Path()
      ..moveTo(0, -alto)
      ..cubicTo(4.2, -alto * 0.65, 5.5, -alto * 0.35, 0, 0)
      ..cubicTo(-5.5, -alto * 0.35, -4.2, -alto * 0.65, 0, -alto)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFEF08A), Color(0xFFFB923C), Color(0xFFEF4444)],
          stops: [0.0, 0.65, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  void _pintarCaja(Canvas canvas, double t) {
    // 1. Sacudida inicial (0.05..0.28).
    final v = _tramo(t, 0.05, 0.28, _easeIo);
    var rot = 0.0;
    var sc = 1.0;
    if (v > 0 && v < 1) {
      if (v < 0.25) {
        final u = v / 0.25;
        rot = -3 * u;
        sc = 1 + 0.02 * u;
      } else if (v < 0.5) {
        final u = (v - 0.25) / 0.25;
        rot = -3 + 6 * u;
        sc = 1.02 + 0.01 * u;
      } else if (v < 0.75) {
        final u = (v - 0.5) / 0.25;
        rot = 3 - 4.5 * u;
        sc = 1.03 - 0.02 * u;
      } else {
        final u = (v - 0.75) / 0.25;
        rot = -1.5 + 1.5 * u;
        sc = 1.01 - 0.01 * u;
      }
    }

    canvas.save();
    canvas.translate(120, 195);
    canvas.rotate(rot * math.pi / 180);
    canvas.scale(sc);
    canvas.translate(-120, -195);

    // Interior oscuro.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(58, 130, 124, 14), const Radius.circular(4)), Paint()..color = const Color(0xFF6B0F2A));

    // Cuerpo delantero.
    const rCuerpo = Rect.fromLTWH(56, 134, 128, 78);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rCuerpo, const Radius.circular(10)),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE11D48), Color(0xFF9F1239)]).createShader(rCuerpo),
    );
    // Brillo sutil.
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(64, 142, 10, 62), const Radius.circular(5)), Paint()..color = const Color(0x1FFFFFFF));

    const ribbonGrad = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFFDE68A), Color(0xFFFBBF24), Color(0xFFD97706)],
      stops: [0.0, 0.5, 1.0],
    );

    // Cinta horizontal (sale a la derecha).
    final ch = _tramo(t, 0.33, 0.56, _easeOut);
    if (ch < 1) {
      canvas.save();
      canvas.translate(52 * ch, 0);
      canvas.scale(1 - 0.15 * ch, 1);
      const rH = Rect.fromLTWH(56, 164, 128, 16);
      canvas.drawRect(
        rH,
        Paint()..shader = ribbonGrad.createShader(rH)..color = Color.fromRGBO(255, 255, 255, 1 - ch),
      );
      canvas.restore();
    }

    // Cinta vertical (sale hacia abajo).
    final cv = _tramo(t, 0.30, 0.55, _easeOut);
    if (cv < 1) {
      canvas.save();
      canvas.translate(0, 34 * cv);
      canvas.scale(1, 1 - 0.15 * cv);
      const rV = Rect.fromLTWH(110, 134, 20, 78);
      canvas.drawRect(
        rV,
        Paint()..shader = ribbonGrad.createShader(rV)..color = Color.fromRGBO(255, 255, 255, 1 - cv),
      );
      canvas.restore();
    }

    // Tapa (se abre hacia atrás a la izquierda).
    final tp = _tramo(t, 0.48, 0.78, _easeOut);
    final tapaDx = tp < 0.45 ? -10 * (tp / 0.45) : (-10 - 32 * ((tp - 0.45) / 0.55));
    final tapaDy = tp < 0.45 ? -44 * (tp / 0.45) : (-44 - 12 * ((tp - 0.45) / 0.55));
    final tapaAng = (tp < 0.45 ? -18 * (tp / 0.45) : (-18 - 24 * ((tp - 0.45) / 0.55))) * math.pi / 180;
    final tapaOp = 1 - 0.08 * tp;

    canvas.saveLayer(const Rect.fromLTWH(0, 0, 240, 235), Paint()..color = Color.fromRGBO(255, 255, 255, tapaOp));
    canvas.translate(54 + tapaDx, 128 + tapaDy);
    canvas.rotate(tapaAng);
    canvas.translate(-54, -128);
    const rTapa = Rect.fromLTWH(48, 114, 144, 24);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rTapa, const Radius.circular(7)),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFB7185), Color(0xFFE11D48)]).createShader(rTapa),
    );
    const rTapaRibbon = Rect.fromLTWH(110, 114, 20, 24);
    canvas.drawRect(rTapaRibbon, Paint()..shader = ribbonGrad.createShader(rTapaRibbon));
    canvas.restore();

    // Lazo superior (se desata primero, 0.25..0.52).
    final lz = _tramo(t, 0.25, 0.52, _easeOut);
    if (lz < 1) {
      final lzOp = lz < 0.4 ? 1.0 : 1 - (lz - 0.4) / 0.6;
      final lzDx = lz < 0.4 ? 0.0 : 26 * ((lz - 0.4) / 0.6);
      final lzDy = lz < 0.4 ? -26 * (lz / 0.4) : (-26 - 42 * ((lz - 0.4) / 0.6));
      final lzAng = (lz < 0.4 ? -10 * (lz / 0.4) : (-10 + 32 * ((lz - 0.4) / 0.6))) * math.pi / 180;
      final lzSc = lz < 0.4 ? (1 + 0.06 * (lz / 0.4)) : (1.06 - 0.16 * ((lz - 0.4) / 0.6));

      canvas.saveLayer(const Rect.fromLTWH(0, 0, 240, 235), Paint()..color = Color.fromRGBO(255, 255, 255, lzOp));
      canvas.translate(120 + lzDx, 108 + lzDy);
      canvas.rotate(lzAng);
      canvas.scale(lzSc);
      canvas.translate(-120, -108);

      final orejaIzq = Path()
        ..moveTo(118, 114)
        ..cubicTo(102, 90, 78, 94, 80, 108)
        ..cubicTo(82, 119, 102, 118, 118, 114)
        ..close();
      final orejaDer = Path()
        ..moveTo(122, 114)
        ..cubicTo(138, 90, 162, 94, 160, 108)
        ..cubicTo(158, 119, 138, 118, 122, 114)
        ..close();
      const rLazo = Rect.fromLTWH(78, 90, 84, 30);
      final paintLazo = Paint()..shader = ribbonGrad.createShader(rLazo);
      canvas.drawPath(orejaIzq, paintLazo);
      canvas.drawPath(orejaDer, paintLazo);
      canvas.drawCircle(const Offset(120, 112), 9, Paint()..color = const Color(0xFFF59E0B));
      canvas.drawCircle(
        const Offset(120, 112),
        9,
        Paint()
          ..color = const Color(0xFFFDE68A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_PintorEscenaCumple antes) => false;
}
