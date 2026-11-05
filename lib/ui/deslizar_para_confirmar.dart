import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Deslizar para confirmar: lo que no tiene vuelta atrás no se dispara con un toque sin querer, ni con el teléfono en el
/// bolsillo. Sigue al dedo, un tirón rápido también vale, y si no llega vuelve solo. La bola se asoma un poco al salir
/// para enseñar hacia dónde va.
class DeslizarParaConfirmar extends StatefulWidget {
  const DeslizarParaConfirmar({super.key, required this.texto, required this.color, required this.alConfirmar});

  final String texto;
  final Color color;

  /// Devuelve si salió bien: si no, la bola vuelve y se puede repetir.
  final Future<bool> Function() alConfirmar;

  @override
  State<DeslizarParaConfirmar> createState() => _DeslizarParaConfirmarState();
}

class _DeslizarParaConfirmarState extends State<DeslizarParaConfirmar> with TickerProviderStateMixin {
  static const _alto = 64.0;
  static const _bola = 56.0;
  static const _margen = 4.0;

  late final AnimationController _x = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
  late final AnimationController _pista = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  bool _enviando = false;
  bool _pistaLista = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pistaLista) return;
    _pistaLista = true;
    if (!MediaQuery.disableAnimationsOf(context)) _pista.forward();
  }

  @override
  void dispose() {
    _x.dispose();
    _pista.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    if (_enviando) return;
    _pista.stop();
    setState(() => _enviando = true);
    await _x.animateTo(1, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
    HapticFeedback.mediumImpact();
    final ok = await widget.alConfirmar();
    if (!mounted) return;
    setState(() => _enviando = false);
    if (!ok) _volver();
  }

  void _volver() => _x.animateTo(0, curve: Curves.easeOutCubic);

  void _soltar(DragEndDetails d) {
    if (_enviando) return;
    final rapido = (d.primaryVelocity ?? 0) > 700;
    if (_x.value >= .82 || (_x.value > .4 && rapido)) {
      _confirmar();
    } else {
      _volver();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.texto,
      onTap: _confirmar,
      excludeSemantics: true,
      child: LayoutBuilder(builder: (context, caja) {
        final tope = math.max(1.0, caja.maxWidth - _bola - _margen * 2);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _pista.stop(),
          onHorizontalDragUpdate: (d) {
            if (!_enviando) _x.value = (_x.value + d.delta.dx / tope).clamp(0.0, 1.0);
          },
          onHorizontalDragEnd: _soltar,
          onHorizontalDragCancel: () {
            if (!_enviando) _volver();
          },
          child: Container(
            height: _alto,
            decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(_alto / 2)),
            child: AnimatedBuilder(
              animation: Listenable.merge([_x, _pista]),
              builder: (context, _) {
                final asoma = _x.value == 0 && _pista.isAnimating ? math.sin(_pista.value * math.pi * 2).abs() * 12 : 0.0;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(_bola + 12, 0, 16, 0),
                      child: Opacity(
                        opacity: (1 - _x.value / .7).clamp(0.0, 1.0),
                        child: Text(
                          _enviando ? 'Un momento…' : widget.texto,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.15),
                        ),
                      ),
                    ),
                    Positioned(
                      left: _margen + _x.value * tope + asoma,
                      top: _margen,
                      child: Container(
                        width: _bola,
                        height: _bola,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2))],
                        ),
                        child: _enviando
                            ? Padding(padding: const EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 3, color: widget.color))
                            : Icon(Icons.chevron_right_rounded, size: 34, color: widget.color),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      }),
    );
  }
}
