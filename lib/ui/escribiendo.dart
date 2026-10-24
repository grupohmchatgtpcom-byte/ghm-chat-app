import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tema.dart';

/// La burbuja de «escribiendo» del chat (24 oct 2026), la de la web (`pintarEscribiendo`, `.chat-escribiendo`): tres
/// puntos de 7 px que suben 4 px y se encienden por turnos, en un ciclo de 1,2 s con 150 ms entre uno y otro. En un
/// grupo, encima, quién escribe («Ana» o «3 personas»). Con las animaciones del teléfono apagadas, quietos.
class BurbujaEscribiendo extends StatefulWidget {
  const BurbujaEscribiendo({super.key, this.quien});

  /// El primer nombre o «N personas» (solo en grupos).
  final String? quien;

  @override
  State<BurbujaEscribiendo> createState() => _BurbujaEscribiendoState();
}

class _BurbujaEscribiendoState extends State<BurbujaEscribiendo> with SingleTickerProviderStateMixin {
  late final AnimationController _ciclo = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  /// `@keyframes chat-escribiendo`: 0 %, 60 % y 100 % abajo y a .45; 30 % arriba (−4 px) y a 1.
  static (double, double) _paso(double t) {
    final double subida;
    if (t < 0.3) {
      subida = Curves.easeInOut.transform(t / 0.3);
    } else if (t < 0.6) {
      subida = 1 - Curves.easeInOut.transform((t - 0.3) / 0.3);
    } else {
      subida = 0;
    }
    return (-4 * subida, 0.45 + 0.55 * subida);
  }

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    final quien = widget.quien;
    return Semantics(
      label: quien == null ? 'Escribiendo' : '$quien está escribiendo',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quien != null && quien.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 3, bottom: 2),
              child: Text(quien, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF60A5FA))),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: burbujaOtro,
              border: Border.all(color: borde),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(11),
                topRight: Radius.circular(11),
                bottomRight: Radius.circular(11),
                bottomLeft: Radius.circular(2),
              ),
              boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: AnimatedBuilder(
              animation: _ciclo,
              builder: (context, _) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Builder(builder: (context) {
                      final (y, opacidad) = quieto ? (0.0, 0.7) : _paso(((_ciclo.value - i * 0.125) % 1 + 1) % 1);
                      return Transform.translate(
                        offset: Offset(0, y),
                        child: Opacity(
                          opacity: math.min(1, opacidad),
                          child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF94A3B8), shape: BoxShape.circle)),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
