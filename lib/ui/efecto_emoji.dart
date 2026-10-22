import 'dart:math';

import 'package:flutter/material.dart';

import 'emojis.dart';

/// El efecto a pantalla completa al tocar un emoji grande (16 oct 2026 en la web, `emoEfecto`): la onda que sale del
/// emoji y, según cuál sea, corazones que suben, confeti, caritas con «JAJA», fuego o una lluvia del propio emoji.
/// Son los mismos recorridos de la web (Web Animations allí, una capa encima de todo aquí) y la capa no se toca: el
/// chat sigue respondiendo debajo.
void lanzarEfectoEmoji(BuildContext context, Rect origen, String emoji) {
  if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return;
  final capa = Overlay.maybeOf(context, rootOverlay: true);
  if (capa == null) return;
  final piezas = _piezasDe(origen.center, emoji, Random());
  late final OverlayEntry entrada;
  entrada = OverlayEntry(builder: (_) => _CapaEfecto(piezas: piezas, alTerminar: () => entrada.remove()));
  capa.insert(entrada);
}

/// Un momento del recorrido de una pieza: en [t] (0 a 1) está desplazada (dx, dy), girada [giro] grados, a [escala] y
/// con [opacidad].
class _Paso {
  const _Paso(this.t, this.dx, this.dy, this.giro, this.escala, this.opacidad);

  final double t;
  final double dx;
  final double dy;
  final double giro;
  final double escala;
  final double opacidad;
}

enum _Forma { emoji, onda, confeti, texto }

class _Pieza {
  _Pieza({
    required this.desde,
    required this.forma,
    required this.pasos,
    required this.ms,
    this.retraso = 0,
    this.texto = '',
    this.tam = 0,
    this.color,
    this.redonda = false,
  });

  final Offset desde;
  final _Forma forma;
  final List<_Paso> pasos;
  final int ms;
  final int retraso;
  final String texto;
  final double tam;
  final Color? color;
  final bool redonda;

  int get fin => retraso + ms;
}

const _colores = [
  Color(0xFFF43F5E),
  Color(0xFFF59E0B),
  Color(0xFF22C55E),
  Color(0xFF3B82F6),
  Color(0xFFA855F7),
  Color(0xFFEC4899),
  Color(0xFF14B8A6),
  Color(0xFFFACC15),
];

/// La curva de la web (`cubic-bezier(.2,.7,.4,1)`), sobre el recorrido entero de cada pieza.
const _curva = Cubic(0.2, 0.7, 0.4, 1);

List<_Pieza> _piezasDe(Offset c, String emoji, Random r) {
  double azar(double a, double b) => a + r.nextDouble() * (b - a);
  final piezas = <_Pieza>[
    // La onda que sale del emoji, en todos.
    _Pieza(desde: c, forma: _Forma.onda, ms: 650, pasos: const [_Paso(0, 0, 0, 0, 0.4, 0.55), _Paso(1, 0, 0, 0, 3.2, 0)]),
  ];

  void lluvia(int n, double tam) {
    for (var i = 0; i < n; i++) {
      final ang = azar(-pi * 0.95, -pi * 0.05) + (i % 4 == 0 ? pi * 0.5 : 0);
      final v = azar(90, 220);
      final dx = cos(ang) * v;
      final dy = sin(ang) * v;
      piezas.add(_Pieza(
        desde: c,
        forma: _Forma.emoji,
        texto: emoji,
        tam: azar(tam * 0.6, tam * 1.3),
        ms: azar(1100, 1600).round(),
        retraso: azar(0, 160).round(),
        pasos: [
          const _Paso(0, 0, 0, 0, 0.3, 0),
          _Paso(0.4, dx, dy, azar(-40, 40), 1.1, 1),
          _Paso(1, dx * 1.2, dy + azar(160, 300), azar(-90, 90), 0.8, 0),
        ],
      ));
    }
  }

  switch (tipoDeEfecto(emoji)) {
    case TipoDeEfecto.corazones:
      final propio = esCorazon(emoji);
      const otros = ['❤️', '💕', '💖', '💗', '💘'];
      for (var i = 0; i < 16; i++) {
        final dx = azar(-70, 70);
        final sube = azar(-260, -430);
        final lado = azar(-45, 45);
        piezas.add(_Pieza(
          desde: c.translate(azar(-20, 20), 0),
          forma: _Forma.emoji,
          texto: propio ? emoji : otros[i % otros.length],
          tam: azar(18, 34),
          ms: azar(1500, 2300).round(),
          retraso: azar(0, 420).round(),
          pasos: [
            const _Paso(0, 0, 0, 0, 0.3, 0),
            _Paso(0.25, dx * 0.4 + lado, sube * 0.35, azar(-15, 15), 1.05, 1),
            _Paso(0.65, dx - lado, sube * 0.7, azar(-20, 20), 1, 0.9),
            _Paso(1, dx + lado * 0.5, sube, azar(-25, 25), 0.8, 0),
          ],
        ));
      }
    case TipoDeEfecto.fiesta:
      for (var i = 0; i < 44; i++) {
        final ang = azar(0, pi * 2);
        final v = azar(110, 270);
        final dx = cos(ang) * v;
        final dy = sin(ang) * v - 60;
        piezas.add(_Pieza(
          desde: c,
          forma: _Forma.confeti,
          color: _colores[i % _colores.length],
          redonda: i % 3 == 0,
          ms: azar(1300, 2000).round(),
          retraso: azar(0, 120).round(),
          pasos: [
            const _Paso(0, 0, 0, 0, 0.6, 1),
            _Paso(0.45, dx, dy, azar(180, 540), 1, 1),
            _Paso(1, dx * 1.15, dy + azar(220, 360), azar(540, 980), 0.9, 0),
          ],
        ));
      }
      lluvia(6, 26);
    case TipoDeEfecto.risa:
      lluvia(10, 30);
      const textos = ['JAJA', 'XD', 'JAJAJA', 'LOL'];
      for (var i = 0; i < textos.length; i++) {
        final ang = -pi / 2 + (i - 1.5) * 0.9 + azar(-0.2, 0.2);
        final d = azar(90, 150);
        piezas.add(_Pieza(
          desde: c,
          forma: _Forma.texto,
          texto: textos[i],
          tam: azar(20, 30),
          color: _colores[(i * 2 + 1) % _colores.length],
          ms: azar(1300, 1700).round(),
          retraso: 80 + i * 90,
          pasos: [
            const _Paso(0, 0, 0, 0, 0.2, 0),
            _Paso(0.3, cos(ang) * d * 0.8, sin(ang) * d * 0.8, azar(-25, 25), 1.25, 1),
            _Paso(0.75, cos(ang) * d, sin(ang) * d, azar(-25, 25), 1, 1),
            _Paso(1, cos(ang) * d * 1.1, sin(ang) * d * 1.1 - 20, 0, 0.9, 0),
          ],
        ));
      }
    case TipoDeEfecto.fuego:
      for (var i = 0; i < 12; i++) {
        final dx = azar(-60, 60);
        final sube = azar(-160, -300);
        piezas.add(_Pieza(
          desde: c.translate(azar(-25, 25), 10),
          forma: _Forma.emoji,
          texto: emoji,
          tam: azar(20, 36),
          ms: azar(900, 1400).round(),
          retraso: azar(0, 300).round(),
          pasos: [
            const _Paso(0, 0, 0, 0, 0.5, 0),
            _Paso(0.3, dx * 0.5, sube * 0.4, azar(-20, 20), 1.15, 1),
            _Paso(1, dx, sube, azar(-30, 30), 0.3, 0),
          ],
        ));
      }
    case TipoDeEfecto.lluvia:
      lluvia(14, 30);
  }
  return piezas;
}

/// Dónde va una pieza a los [ms] milisegundos de empezar el efecto. Antes de su retraso, en su primer paso (la web
/// usa `fill: both`); después de su fin, en el último.
_Paso _pasoEn(_Pieza p, double ms) {
  final crudo = ((ms - p.retraso) / p.ms).clamp(0.0, 1.0);
  final t = _curva.transform(crudo);
  final ps = p.pasos;
  if (t <= ps.first.t) return ps.first;
  for (var i = 1; i < ps.length; i++) {
    final a = ps[i - 1];
    final b = ps[i];
    if (t <= b.t) {
      final f = b.t == a.t ? 1.0 : (t - a.t) / (b.t - a.t);
      double l(double x, double y) => x + (y - x) * f;
      return _Paso(t, l(a.dx, b.dx), l(a.dy, b.dy), l(a.giro, b.giro), l(a.escala, b.escala), l(a.opacidad, b.opacidad));
    }
  }
  return ps.last;
}

class _CapaEfecto extends StatefulWidget {
  const _CapaEfecto({required this.piezas, required this.alTerminar});

  final List<_Pieza> piezas;
  final VoidCallback alTerminar;

  @override
  State<_CapaEfecto> createState() => _CapaEfectoState();
}

class _CapaEfectoState extends State<_CapaEfecto> with SingleTickerProviderStateMixin {
  late final int _total = widget.piezas.fold<int>(0, (a, p) => max(a, p.fin));
  late final AnimationController _reloj = AnimationController(vsync: this, duration: Duration(milliseconds: _total))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.alTerminar();
    })
    ..forward();

  @override
  void dispose() {
    _reloj.dispose();
    super.dispose();
  }

  Widget _forma(_Pieza p) {
    switch (p.forma) {
      case _Forma.onda:
        return Container(
          width: 70,
          height: 70,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0x732563EB), width: 3)),
        );
      case _Forma.confeti:
        return Container(
          width: 8,
          height: p.redonda ? 8 : 12,
          decoration: BoxDecoration(color: p.color, borderRadius: BorderRadius.circular(p.redonda ? 4 : 2)),
        );
      case _Forma.texto:
        return Text(
          p.texto,
          style: TextStyle(
            fontSize: p.tam,
            fontWeight: FontWeight.w900,
            letterSpacing: 1,
            color: p.color,
            shadows: const [Shadow(color: Color(0x330F172A), offset: Offset(0, 2)), Shadow(color: Color(0xBFFFFFFF), blurRadius: 1)],
          ),
        );
      case _Forma.emoji:
        return Text(p.texto, style: TextStyle(fontSize: p.tam, height: 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _reloj,
        builder: (context, _) {
          final ms = _reloj.value * _total;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              for (final p in widget.piezas)
                if (ms >= p.retraso - 16 && ms <= p.fin + 16) _colocada(p, ms),
            ],
          );
        },
      ),
    );
  }

  Widget _colocada(_Pieza p, double ms) {
    final paso = _pasoEn(p, ms);
    return Positioned(
      left: p.desde.dx + paso.dx,
      top: p.desde.dy + paso.dy,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Opacity(
          opacity: paso.opacidad.clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: paso.giro * pi / 180,
            child: Transform.scale(scale: max(0.01, paso.escala), child: _forma(p)),
          ),
        ),
      ),
    );
  }
}
