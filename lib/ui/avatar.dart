import 'package:flutter/material.dart';

import '../modelos/util.dart';

/// La misma paleta y la misma cuenta que `obtenerColorAvatar()` del chat web:
/// cada chat y cada persona sale del mismo color en la web y en la app.
const _paleta = [
  Color(0xFF1E3A8A), Color(0xFF1E293B), Color(0xFF312E81), Color(0xFF064E3B), Color(0xFF701A75),
  Color(0xFF0F766E), Color(0xFF1E40AF), Color(0xFF431407), Color(0xFF365314), Color(0xFF1F2937),
];

Color colorDeAvatar(int id, String titulo) {
  var hash = (id == 0 ? 1 : id) * 31;
  for (final c in titulo.codeUnits) {
    hash += c;
  }
  return _paleta[hash.abs() % _paleta.length];
}

/// Círculo con las iniciales (o un icono para los grupos y «Tú»).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.id, required this.titulo, this.radio = 24, this.icono, this.color, this.enLinea = false});

  final int id;
  final String titulo;
  final double radio;

  /// En vez de las iniciales: un grupo, las notas personales…
  final IconData? icono;

  /// Si ya viene dado (el del perfil propio).
  final Color? color;
  final bool enLinea;

  @override
  Widget build(BuildContext context) {
    final circulo = CircleAvatar(
      radius: radio,
      backgroundColor: color ?? colorDeAvatar(id, titulo),
      foregroundColor: Colors.white,
      child: icono != null
          ? Icon(icono, size: radio)
          : Text(inicialesDe(titulo), style: TextStyle(fontWeight: FontWeight.w700, fontSize: radio * 0.72)),
    );
    if (!enLinea) return circulo;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        circulo,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: radio * 0.5,
            height: radio * 0.5,
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
