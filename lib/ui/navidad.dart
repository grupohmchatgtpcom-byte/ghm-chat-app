import 'dart:math' as math;

import 'package:flutter/material.dart';

// El tema de Navidad (4 nov 2026): lo que lleva además de los colores (`temasChat`). Se pone solo el 15 de noviembre y se
// quita solo en enero (`Apariencia.revisarNavidad`), y no sale en las novedades a propósito: es una sorpresa.
//
// Todo lo que se mueve va sobre su propia capa (`RepaintBoundary`), no recibe toques y se queda quieto con «quitar
// animaciones» del teléfono.

bool _sinAnimar(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Un controlador que da vueltas mientras haya animaciones.
mixin _Vueltas<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  late AnimationController vuelta;

  Duration get duracion;
  bool get vaYViene => false;

  @override
  void initState() {
    super.initState();
    vuelta = AnimationController(vsync: this, duration: duracion, value: 0.3);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_sinAnimar(context)) {
      vuelta.stop();
    } else if (!vuelta.isAnimating) {
      vuelta.repeat(reverse: vaYViene);
    }
  }

  @override
  void dispose() {
    vuelta.dispose();
    super.dispose();
  }
}

/// El gorro de Papá Noel, dibujado: se mece despacio, como si colgara de la letra.
class GorroNavidad extends StatefulWidget {
  const GorroNavidad({super.key, this.ancho = 22});

  final double ancho;

  @override
  State<GorroNavidad> createState() => _GorroNavidadState();
}

class _GorroNavidadState extends State<GorroNavidad> with SingleTickerProviderStateMixin, _Vueltas {
  @override
  Duration get duracion => const Duration(milliseconds: 1900);

  @override
  bool get vaYViene => true;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: vuelta,
        builder: (_, hijo) => Transform.rotate(
          angle: (Curves.easeInOut.transform(vuelta.value) - 0.5) * 0.14,
          alignment: Alignment.bottomLeft,
          child: hijo,
        ),
        child: CustomPaint(size: Size(widget.ancho, widget.ancho * 0.92), painter: const _PintorGorro()),
      ),
    );
  }
}

class _PintorGorro extends CustomPainter {
  const _PintorGorro();

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width;
    final h = s.height;
    final cuerpo = Path()
      ..moveTo(w * 0.10, h * 0.82)
      ..cubicTo(w * 0.14, h * 0.30, w * 0.42, h * 0.02, w * 0.66, h * 0.06)
      ..cubicTo(w * 0.84, h * 0.09, w * 0.95, h * 0.26, w * 0.94, h * 0.44)
      ..cubicTo(w * 0.82, h * 0.32, w * 0.76, h * 0.48, w * 0.82, h * 0.82)
      ..close();
    canvas.drawPath(
      cuerpo,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFE53935), Color(0xFFB71C1C)]).createShader(Offset.zero & s),
    );
    // El borde gris es para que lo blanco se vea sobre la cabecera blanca del día.
    final blanco = Paint()..color = const Color(0xFFFFFFFF);
    final borde = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, w * 0.03);
    final ribete = RRect.fromRectAndRadius(Rect.fromLTWH(0, h * 0.72, w * 0.92, h * 0.26), Radius.circular(h * 0.13));
    canvas.drawRRect(ribete, blanco);
    canvas.drawRRect(ribete, borde);
    final borla = Offset(w * 0.93, h * 0.47);
    canvas.drawCircle(borla, w * 0.11, blanco);
    canvas.drawCircle(borla, w * 0.11, borde);
  }

  @override
  bool shouldRepaint(_PintorGorro antes) => false;
}

/// [child] (un título) con el gorro puesto sobre su primera letra.
class ConGorro extends StatelessWidget {
  const ConGorro({super.key, required this.child, this.ancho = 22});

  final Widget child;
  final double ancho;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: -ancho * 0.3,
          top: -ancho * 0.56,
          child: IgnorePointer(child: Transform.rotate(angle: -0.3, child: GorroNavidad(ancho: ancho))),
        ),
      ],
    );
  }
}

/// La guirnalda de luces bajo la cabecera: se encienden y se apagan por turnos.
class LucesNavidad extends StatefulWidget {
  const LucesNavidad({super.key});

  static const alto = 16.0;

  @override
  State<LucesNavidad> createState() => _LucesNavidadState();
}

class _LucesNavidadState extends State<LucesNavidad> with SingleTickerProviderStateMixin, _Vueltas {
  @override
  Duration get duracion => const Duration(milliseconds: 2600);

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(size: const Size(double.infinity, LucesNavidad.alto), painter: _PintorLuces(vuelta)),
        ),
      );
}

class _PintorLuces extends CustomPainter {
  _PintorLuces(this.vuelta) : super(repaint: vuelta);

  final Animation<double> vuelta;

  static const _colores = [Color(0xFFE53935), Color(0xFFFFC107), Color(0xFF2E9E5B), Color(0xFF42A5F5)];
  static const _tramo = 52.0;

  @override
  void paint(Canvas canvas, Size s) {
    final cable = Paint()
      ..color = const Color(0xFF2F6B4F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final camino = Path()..moveTo(0, 2);
    final tramos = (s.width / _tramo).ceil();
    for (var k = 0; k < tramos; k++) {
      camino.quadraticBezierTo(k * _tramo + _tramo / 2, 11, (k + 1) * _tramo, 2);
    }
    canvas.drawPath(camino, cable);
    for (var k = 0; k < tramos * 2; k++) {
      final dentro = k.isEven ? 0.3 : 0.7;
      final x = ((k ~/ 2) + dentro) * _tramo;
      // Sobre la curva del tramo (una parábola con el fondo en 6,5 puntos).
      final y = 2 + 4 * dentro * (1 - dentro) * 4.5 + 2;
      final brillo = 0.5 + 0.5 * math.sin(2 * math.pi * (vuelta.value + k * 0.37));
      final color = _colores[k % _colores.length];
      canvas.drawCircle(Offset(x, y), 5, Paint()
        ..color = color.withValues(alpha: 0.32 * brillo)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      canvas.drawCircle(Offset(x, y), 2.6, Paint()..color = color.withValues(alpha: 0.5 + 0.5 * brillo));
    }
  }

  @override
  bool shouldRepaint(_PintorLuces antes) => false;
}

/// La nieve. Cada copo da un número entero de vueltas por ciclo, así el ciclo empalma sin saltos.
class NieveCayendo extends StatefulWidget {
  const NieveCayendo({super.key, this.copos = 34, this.color = const Color(0xFFFFFFFF)});

  final int copos;
  final Color color;

  @override
  State<NieveCayendo> createState() => _NieveCayendoState();
}

class _NieveCayendoState extends State<NieveCayendo> with SingleTickerProviderStateMixin, _Vueltas {
  late final List<_Copo> _copos;

  @override
  Duration get duracion => const Duration(seconds: 40);

  @override
  void initState() {
    super.initState();
    final r = math.Random(7);
    _copos = [
      for (var k = 0; k < widget.copos; k++)
        _Copo(
          x: r.nextDouble(),
          y: r.nextDouble(),
          radio: 1 + r.nextDouble() * 2.2,
          vueltas: 2 + r.nextInt(4),
          vaivenes: 3 + r.nextInt(5),
          fase: r.nextDouble(),
          amplitud: 8 + r.nextDouble() * 16,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: _PintorNieve(vuelta, _copos, widget.color)),
        ),
      );
}

class _Copo {
  const _Copo({required this.x, required this.y, required this.radio, required this.vueltas, required this.vaivenes, required this.fase, required this.amplitud});

  final double x;
  final double y;
  final double radio;
  final int vueltas;
  final int vaivenes;
  final double fase;
  final double amplitud;
}

class _PintorNieve extends CustomPainter {
  _PintorNieve(this.vuelta, this.copos, this.color) : super(repaint: vuelta);

  final Animation<double> vuelta;
  final List<_Copo> copos;
  final Color color;

  @override
  void paint(Canvas canvas, Size s) {
    final v = vuelta.value;
    final p = Paint();
    for (final c in copos) {
      final y = ((c.y + v * c.vueltas) % 1) * (s.height + 12) - 6;
      final x = c.x * s.width + math.sin(2 * math.pi * (v * c.vaivenes + c.fase)) * c.amplitud;
      // Los copos chicos parecen más lejos: más tenues.
      p.color = color.withValues(alpha: 0.35 + 0.5 * ((c.radio - 1) / 2.2));
      canvas.drawCircle(Offset(x, y), c.radio, p);
    }
  }

  @override
  bool shouldRepaint(_PintorNieve antes) => antes.color != color || antes.copos != copos;
}

/// El saludo del primer día: sale una sola vez, cuando el tema se pone solo.
Future<void> mostrarSaludoNavidad(BuildContext context) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: const Color(0xF00A3D2C),
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (contexto, _, __) => const _Saludo(),
      transitionBuilder: (_, a, __, hijo) {
        final t = CurvedAnimation(parent: a, curve: const Cubic(0.23, 1, 0.32, 1));
        return FadeTransition(opacity: t, child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(t), child: hijo));
      },
    );

class _Saludo extends StatelessWidget {
  const _Saludo();

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const NieveCayendo(copos: 70),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const GorroNavidad(ancho: 76),
                    const SizedBox(height: 18),
                    const Text('¡Feliz Navidad!', textAlign: TextAlign.center, style: TextStyle(fontSize: 34, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: Colors.white)),
                    const SizedBox(height: 10),
                    const Text(
                      'Grupo HM te desea a ti y a los tuyos unas fiestas llenas de paz, salud y alegría.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, height: 1.4, color: Color(0xFFE6F2EC)),
                    ),
                    const SizedBox(height: 26),
                    SizedBox(
                      height: 50,
                      width: 200,
                      child: FilledButton(
                        key: const ValueKey('navidad_gracias'),
                        onPressed: () => Navigator.of(context).pop(),
                        style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFFB71C1C), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                        child: const Text('Gracias', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
