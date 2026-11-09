import 'package:flutter/material.dart';

// El marco de la cara y la preparación del reconocimiento, sobre la caja de la cámara del motor de rostros: los usan
// «Tomar asistencia» (`terminal_asistencia.dart`) y quien autoriza una devolución en almacén (`rostro_autoriza.dart`,
// 9 nov 2026). Estaban dentro del terminal; se mudaron aquí para no copiarlos.

/// El fondo de la caja de la cámara mientras no hay imagen.
const fondoCamaraRostro = Color(0xFF0B0C0E);

/// La preparación del reconocimiento, sobre la caja de la cámara: el marco de escaneo con su línea que baja, el paso en
/// que va y una barra fina. Oscuro y quieto: es lo primero que se ve y no debe distraer.
class PreparandoRostro extends StatelessWidget {
  const PreparandoRostro({required this.texto, required this.avance});

  final String texto;
  final double? avance;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: fondoCamaraRostro,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MarcoCara(animado: true),
              const SizedBox(height: 26),
              Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, color: Colors.white, fontWeight: FontWeight.w600, height: 1.35)),
              const SizedBox(height: 14),
              SizedBox(
                width: 168,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (avance ?? 0).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 380),
                    curve: const Cubic(0.23, 1, 0.32, 1),
                    builder: (_, v, __) => LinearProgressIndicator(
                      value: avance == null ? null : v,
                      minHeight: 3,
                      color: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El marco de la cara: cuatro esquinas redondeadas y, si [animado], una línea suave que baja y sube (sin animación si
/// el teléfono pide menos movimiento).
class MarcoCara extends StatefulWidget {
  const MarcoCara({required this.animado});

  final bool animado;

  @override
  State<MarcoCara> createState() => _MarcoCaraState();
}

class _MarcoCaraState extends State<MarcoCara> with SingleTickerProviderStateMixin {
  late final AnimationController _linea = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.animado && !quieto) {
      if (!_linea.isAnimating) _linea.repeat(reverse: true);
    } else {
      _linea.stop();
    }
  }

  @override
  void dispose() {
    _linea.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 168,
      height: 212,
      child: AnimatedBuilder(
        animation: _linea,
        builder: (_, __) => CustomPaint(
          painter: _PintorMarco(
            linea: widget.animado ? Curves.easeInOut.transform(_linea.value) : null,
            opacidad: widget.animado ? 0.9 : 0.45,
          ),
        ),
      ),
    );
  }
}

class _PintorMarco extends CustomPainter {
  _PintorMarco({required this.linea, required this.opacidad});

  /// Dónde va la línea de escaneo (0 arriba, 1 abajo); null sin línea.
  final double? linea;
  final double opacidad;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height, l = w * 0.22, r = w * 0.1;
    final p = Paint()
      ..color = Colors.white.withValues(alpha: opacidad)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final esquinas = Path()
      ..moveTo(0, l)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(l, 0)
      ..moveTo(w - l, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, l)
      ..moveTo(w, h - l)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - l, h)
      ..moveTo(l, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - l);
    canvas.drawPath(esquinas, p);
    final t = linea;
    if (t != null) {
      final y = 18 + (h - 36) * t;
      final brillo = Paint()
        ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)])
            .createShader(Rect.fromLTWH(14, y - 1, w - 28, 2));
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(14, y - 1, w - 28, 2), const Radius.circular(2)), brillo);
    }
  }

  @override
  bool shouldRepaint(_PintorMarco viejo) => viejo.linea != linea || viejo.opacidad != opacidad;
}
