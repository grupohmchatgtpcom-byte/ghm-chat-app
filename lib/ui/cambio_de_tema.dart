import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'apariencia.dart';

/// El cambio de modo de Telegram (26 oct 2026): al pasar a nocturno o a diurno, los colores nuevos entran en un
/// círculo que crece desde el botón que se tocó, sobre la foto de cómo estaba la pantalla.
///
/// Va en `MaterialApp.builder`, por encima del navegador: así abarca la pantalla entera (también un menú abierto).
/// Con «quitar animaciones» del teléfono, cambia directo.
class CapaCambioDeTema extends StatefulWidget {
  const CapaCambioDeTema({super.key, required this.child});

  final Widget child;

  @override
  State<CapaCambioDeTema> createState() => _CapaCambioDeTemaState();
}

_CapaCambioDeTemaState? _capa;

/// Pasa de diurno a nocturno (o al revés) con el círculo, desde [desde] (posición en pantalla; sin ella, la esquina
/// de arriba a la derecha, donde está el menú).
Future<void> alternarModoNocturno({Offset? desde}) async {
  final capa = _capa;
  if (capa == null || !capa.mounted) {
    Apariencia.instancia.alternar();
    return;
  }
  await capa._alternar(desde);
}

/// El centro en pantalla de un widget, para que el círculo salga de él.
Offset? centroDe(BuildContext context) {
  final caja = context.findRenderObject();
  if (caja is! RenderBox || !caja.hasSize) return null;
  return caja.localToGlobal(caja.size.center(Offset.zero));
}

class _CapaCambioDeTemaState extends State<CapaCambioDeTema> with SingleTickerProviderStateMixin {
  final _limite = GlobalKey();
  /// Se crea al primer cambio: crearlo en `dispose` (si nunca se usó) busca el TickerMode de un árbol que ya no existe.
  AnimationController? _animacion;
  AnimationController get _anim => _animacion ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  ui.Image? _foto;
  Offset _centro = Offset.zero;
  double _radioMax = 0;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _capa = this;
  }

  @override
  void dispose() {
    if (_capa == this) _capa = null;
    _animacion?.dispose();
    _foto?.dispose();
    super.dispose();
  }

  Future<void> _alternar(Offset? desde) async {
    if (_ocupado) return;
    final sinAnimar = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final limite = _limite.currentContext?.findRenderObject();
    if (sinAnimar || limite is! RenderRepaintBoundary) {
      Apariencia.instancia.alternar();
      return;
    }
    _ocupado = true;
    try {
      final tam = limite.size;
      final foto = await limite.toImage(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      if (!mounted) {
        foto.dispose();
        return;
      }
      final centro = desde ?? Offset(tam.width - 28, 48);
      // Hasta la esquina más lejana: así el círculo acaba tapando todo.
      final radio = [
        Offset.zero,
        Offset(tam.width, 0),
        Offset(0, tam.height),
        Offset(tam.width, tam.height),
      ].map((e) => (e - centro).distance).reduce(math.max);
      setState(() {
        _foto = foto;
        _centro = centro;
        _radioMax = radio;
      });
      // Debajo de la foto ya está la pantalla con los colores nuevos; el círculo la va dejando ver.
      Apariencia.instancia.alternar();
      await _anim.forward(from: 0);
    } catch (_) {
      // Sin foto (algo no se pudo pintar): el cambio igual se hace.
      if (_foto == null) Apariencia.instancia.alternar();
    } finally {
      final vieja = _foto;
      if (mounted) setState(() => _foto = null);
      vieja?.dispose();
      _ocupado = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final foto = _foto;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(key: _limite, child: widget.child),
        if (foto != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) {
                  // Un movimiento en pantalla: entra y sale suave (ease-in-out fuerte).
                  final t = const Cubic(0.77, 0, 0.175, 1).transform(_anim.value);
                  return ClipPath(
                    clipper: _FueraDelCirculo(_centro, _radioMax * t),
                    child: RawImage(image: foto, fit: BoxFit.fill),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// Todo menos el círculo: lo que queda de la pantalla vieja.
class _FueraDelCirculo extends CustomClipper<Path> {
  _FueraDelCirculo(this.centro, this.radio);

  final Offset centro;
  final double radio;

  @override
  Path getClip(Size size) => Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addOval(Rect.fromCircle(center: centro, radius: radio)),
      );

  @override
  bool shouldReclip(_FueraDelCirculo antes) => antes.radio != radio || antes.centro != centro;
}
