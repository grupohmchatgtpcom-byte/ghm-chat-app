import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// El paso entre pantallas de Telegram para Android (24 oct 2026): la nueva entra desde la derecha con una curva de
/// salida y su sombra, y la de debajo se corre un cuarto a la izquierda y se oscurece un poco (el paralaje que se ve
/// al volver deslizando). Va en el tema, para toda la app.
class TransicionTelegram extends PageTransitionsBuilder {
  const TransicionTelegram();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _PasoDePantalla(
      entrada: animation,
      salida: secondaryAnimation,
      // Mientras el dedo arrastra, la pantalla lo sigue tal cual (sin curva).
      conElDedo: route.navigator?.userGestureInProgress ?? false,
      child: child,
    );
  }
}

class _PasoDePantalla extends StatefulWidget {
  const _PasoDePantalla({required this.entrada, required this.salida, required this.conElDedo, required this.child});

  final Animation<double> entrada;
  final Animation<double> salida;
  final bool conElDedo;
  final Widget child;

  @override
  State<_PasoDePantalla> createState() => _PasoDePantallaState();
}

class _PasoDePantallaState extends State<_PasoDePantalla> {
  late CurvedAnimation _entrada;
  late CurvedAnimation _salida;

  void _crear() {
    _entrada = CurvedAnimation(parent: widget.entrada, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    _salida = CurvedAnimation(parent: widget.salida, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
  }

  @override
  void initState() {
    super.initState();
    _crear();
  }

  @override
  void didUpdateWidget(_PasoDePantalla viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.entrada != widget.entrada || viejo.salida != widget.salida) {
      _entrada.dispose();
      _salida.dispose();
      _crear();
    }
  }

  @override
  void dispose() {
    _entrada.dispose();
    _salida.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double> entra = widget.conElDedo ? widget.entrada : _entrada;
    final Animation<double> sale = widget.conElDedo ? widget.salida : _salida;
    // La forma del árbol es SIEMPRE la misma: cambiarla a mitad desmontaría la pantalla y perdería su estado.
    return AnimatedBuilder(
      animation: Listenable.merge([entra, sale]),
      child: widget.child,
      builder: (context, hijo) {
        final e = entra.value;
        final s = sale.value;
        return FractionalTranslation(
          translation: Offset((1 - e) - 0.25 * s, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: e < 1 ? const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(-6, 0))] : null,
            ),
            position: DecorationPosition.background,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                hijo!,
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(color: Colors.black.withValues(alpha: 0.14 * s)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Un arrastre horizontal que solo se acepta en un sentido ([signo] 1 = a la derecha, -1 = a la izquierda). En el chat
/// los dos conviven: hacia la derecha se vuelve atrás ([RutaChat]) y hacia la izquierda se responde un mensaje, como
/// en Telegram; el que va al revés nunca gana y la lista sigue subiendo y bajando.
class ArrastreHacia extends HorizontalDragGestureRecognizer {
  ArrastreHacia(this.signo, {super.debugOwner});

  final double signo;
  double _recorrido = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _recorrido = 0;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _recorrido += event.delta.dx;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      _recorrido * signo > computeHitSlop(pointerDeviceKind, gestureSettings);
}

/// Una pantalla del chat que se cierra deslizando hacia la derecha desde CUALQUIER punto, no solo desde el borde (el
/// borde lo usa Android para su «atrás»): la de debajo asoma con su paralaje y, al soltar, se termina de ir o vuelve,
/// según lo lejos o lo rápido que se soltó. No se desliza si la pantalla no se puede cerrar (un `PopScope` que lo
/// impide, como el panel de emojis abierto).
class RutaChat<T> extends MaterialPageRoute<T> {
  RutaChat({required super.builder, super.settings});

  static const _maxMs = 320;

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    return const TransicionTelegram().buildTransitions(this, context, animation, secondaryAnimation, _GestoVolver(ruta: this, child: child));
  }

  bool get _sePuedeDeslizar =>
      isCurrent && !isFirst && popDisposition == RoutePopDisposition.pop && !(navigator?.userGestureInProgress ?? true) && controller != null;

  void _empezar() => navigator!.didStartUserGesture();

  void _mover(double fraccion) {
    final c = controller!;
    c.value = (c.value - fraccion).clamp(0.0, 1.0);
  }

  /// [velocidad] en anchos de pantalla por segundo (positiva hacia la derecha).
  void _soltar(double velocidad) {
    final c = controller!;
    final nav = navigator!;
    final bool quedarse = velocidad.abs() >= 1 ? velocidad <= 0 : c.value > 0.5;
    if (quedarse) {
      final ms = lerpDouble(_maxMs, 80, c.value)!.round();
      c.animateTo(1, duration: Duration(milliseconds: ms), curve: Curves.fastLinearToSlowEaseIn);
    } else {
      nav.pop();
      if (c.isAnimating) {
        final ms = lerpDouble(80, _maxMs, c.value)!.round();
        c.animateBack(0, duration: Duration(milliseconds: ms), curve: Curves.fastLinearToSlowEaseIn);
      }
    }
    if (c.isAnimating) {
      late final AnimationStatusListener alTerminar;
      alTerminar = (_) {
        nav.didStopUserGesture();
        c.removeStatusListener(alTerminar);
      };
      c.addStatusListener(alTerminar);
    } else {
      nav.didStopUserGesture();
    }
  }
}

class _GestoVolver extends StatefulWidget {
  const _GestoVolver({required this.ruta, required this.child});

  final RutaChat<dynamic> ruta;
  final Widget child;

  @override
  State<_GestoVolver> createState() => _GestoVolverState();
}

class _GestoVolverState extends State<_GestoVolver> {
  late final ArrastreHacia _arrastre;
  bool _activo = false;

  @override
  void initState() {
    super.initState();
    _arrastre = ArrastreHacia(1, debugOwner: this)
      ..onStart = _alEmpezar
      ..onUpdate = _alMover
      ..onEnd = _alSoltar
      ..onCancel = _alCancelar;
  }

  @override
  void dispose() {
    _arrastre.dispose();
    super.dispose();
  }

  double get _ancho => (context.size?.width ?? 1).clamp(1.0, double.infinity);

  void _alEmpezar(DragStartDetails d) {
    if (!widget.ruta._sePuedeDeslizar) return;
    _activo = true;
    widget.ruta._empezar();
  }

  void _alMover(DragUpdateDetails d) {
    if (!_activo) return;
    widget.ruta._mover((d.primaryDelta ?? d.delta.dx) / _ancho);
  }

  void _alSoltar(DragEndDetails d) {
    if (!_activo) return;
    _activo = false;
    widget.ruta._soltar(d.velocity.pixelsPerSecond.dx / _ancho);
  }

  void _alCancelar() {
    if (!_activo) return;
    _activo = false;
    widget.ruta._soltar(0);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        // No desde la caja de escribir de abajo: ahí el dedo graba notas de voz y mueve el cursor.
        final mq = MediaQuery.of(context);
        final abajo = mq.size.height - mq.viewInsets.bottom - mq.padding.bottom - 84;
        if (e.position.dy > abajo) return;
        if (widget.ruta._sePuedeDeslizar) _arrastre.addPointer(e);
      },
      child: widget.child,
    );
  }
}
