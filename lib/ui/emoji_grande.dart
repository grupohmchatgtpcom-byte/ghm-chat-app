import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';

import 'efecto_emoji.dart';
import 'emojis.dart';

/// Un mensaje de solo 1 a 3 emojis, en grande y sin burbuja, como Telegram (16 oct 2026 en la web): 92 px el de uno
/// solo, 54 y 46 los de dos y tres. El de uno solo se anima con el Lottie de Noto (el mismo de la web) la primera vez
/// que se pinta y cada vez que se toca; tocarlo además da un saltito y suelta su efecto a pantalla completa, y en un
/// chat privado el otro lo ve a la vez ([alTocar] cuenta los toques para mandarlos).
class EmojiGrande extends StatefulWidget {
  const EmojiGrande({super.key, required this.texto, required this.cuantos, this.mensajeId = 0, this.animar = true, this.alTocar});

  final String texto;
  final int cuantos;
  final int mensajeId;

  /// La burbuja provisional no se anima: dura un instante y la animación saldría dos veces (como la web).
  final bool animar;
  final VoidCallback? alTocar;

  /// Los emojis grandes que hay ahora en pantalla, por mensaje: el efecto que manda el otro se repite en el suyo.
  static final Map<int, EmojiGrandeState> _vivos = {};

  /// Repite el efecto del mensaje [mensajeId] si se ve (lo pidió el otro tocando el suyo), [veces] seguidas.
  static bool repetir(int mensajeId, int veces) {
    final e = _vivos[mensajeId];
    if (e == null || !e.mounted) return false;
    return e.repetirSiSeVe(veces);
  }

  @override
  State<EmojiGrande> createState() => EmojiGrandeState();
}

class EmojiGrandeState extends State<EmojiGrande> with TickerProviderStateMixin {
  late final AnimationController _salto = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  AnimationController? _lottie;
  String? _codigo;
  bool _animacionLista = false;

  @override
  void initState() {
    super.initState();
    _registrar(widget.mensajeId);
    if (widget.cuantos == 1 && widget.animar) {
      EmojisAnimados.codigo(widget.texto).then((c) {
        if (!mounted || c == null) return;
        setState(() {
          _codigo = c;
          _lottie = AnimationController(vsync: this);
        });
      });
    }
  }

  void _registrar(int id) {
    if (id > 0) EmojiGrande._vivos[id] = this;
  }

  @override
  void didUpdateWidget(EmojiGrande viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.mensajeId != widget.mensajeId) {
      if (identical(EmojiGrande._vivos[viejo.mensajeId], this)) EmojiGrande._vivos.remove(viejo.mensajeId);
      _registrar(widget.mensajeId);
    }
  }

  @override
  void dispose() {
    if (identical(EmojiGrande._vivos[widget.mensajeId], this)) EmojiGrande._vivos.remove(widget.mensajeId);
    _salto.dispose();
    _lottie?.dispose();
    super.dispose();
  }

  bool get _sinMovimiento => MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  void _animar() {
    final l = _lottie;
    if (l != null && _animacionLista && !_sinMovimiento) l.forward(from: 0);
  }

  Rect? _rect() {
    final caja = context.findRenderObject();
    if (caja is! RenderBox || !caja.attached || !caja.hasSize) return null;
    return caja.localToGlobal(Offset.zero) & caja.size;
  }

  void _efecto() {
    final r = _rect();
    if (r != null) lanzarEfectoEmoji(context, r, widget.texto);
  }

  void _tocar() {
    HapticFeedback.lightImpact();
    if (!_sinMovimiento) _salto.forward(from: 0);
    if (widget.cuantos != 1) return;
    _animar();
    _efecto();
    widget.alTocar?.call();
  }

  /// El efecto que manda el otro: solo si el emoji está a la vista, como la web (`emoEfectoRecibido`).
  bool repetirSiSeVe(int veces) {
    final r = _rect();
    final alto = MediaQuery.sizeOf(context).height;
    if (r == null || r.bottom < 0 || r.top > alto) return false;
    for (var i = 0; i < veces; i++) {
      Future<void>.delayed(Duration(milliseconds: 450 * i), () {
        if (!mounted) return;
        if (!_sinMovimiento) _salto.forward(from: 0);
        _animar();
        _efecto();
      });
    }
    return true;
  }

  /// `emoSalta` de la web: sube a 1,16 hasta el 30 % y vuelve, con un rebote.
  static double _escala(double t) {
    if (t <= 0 || t >= 1) return 1;
    const curva = Cubic(0.3, 1.6, 0.5, 1);
    if (t < 0.3) return 1 + 0.16 * curva.transform(t / 0.3);
    return 1.16 - 0.16 * curva.transform((t - 0.3) / 0.7);
  }

  @override
  Widget build(BuildContext context) {
    final uno = widget.cuantos == 1;
    final tam = switch (widget.cuantos) { 1 => 92.0, 2 => 54.0, _ => 46.0 };
    final quieto = Text(widget.texto, style: TextStyle(fontSize: tam, height: 1, letterSpacing: uno ? 0 : 2));
    final l = _lottie;
    final c = _codigo;
    Widget cuerpo;
    if (uno) {
      cuerpo = SizedBox(
        width: 116,
        height: 116,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Lo quieto se ve hasta que la animación está lista (y si no carga, se queda).
            if (!_animacionLista) quieto,
            if (l != null && c != null)
              Lottie.network(
                EmojisAnimados.url(c),
                controller: l,
                width: 116,
                height: 116,
                fit: BoxFit.contain,
                onLoaded: (composicion) {
                  l.duration = composicion.duration;
                  if (!mounted) return;
                  setState(() => _animacionLista = true);
                  if (!_sinMovimiento) l.forward(from: 0);
                },
                errorBuilder: (context, error, pila) => const SizedBox.shrink(),
              ),
          ],
        ),
      );
    } else {
      cuerpo = Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: quieto);
    }
    return Semantics(
      label: widget.texto,
      button: uno,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tocar,
        child: AnimatedBuilder(
          animation: _salto,
          builder: (context, hijo) => Transform.scale(scale: _escala(_salto.value), child: hijo),
          child: cuerpo,
        ),
      ),
    );
  }
}
