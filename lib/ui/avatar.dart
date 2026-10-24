import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'tema.dart';

/// El color de un chat o una persona: el de abajo del degradado de Telegram ([tgAvatarAbajo]), el mismo índice que el
/// color de su nombre en los grupos.
Color colorDeAvatar(int id, String titulo) => tgAvatarAbajo[indiceDeColor(id, titulo)];

/// Círculo con las iniciales (o un icono para los grupos y «Tú»), como los de Telegram (24 oct 2026): un degradado de
/// arriba a abajo en uno de sus siete colores y las iniciales en blanco. [id] decide el color: el de la persona en un
/// privado o en un grupo, para que su avatar y su nombre salgan del mismo color.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.id, required this.titulo, this.radio = 24, this.icono, this.color, this.enLinea = false});

  final int id;
  final String titulo;
  final double radio;

  /// En vez de las iniciales: un grupo, las notas personales…
  final IconData? icono;

  /// Si ya viene dado (el del perfil propio): un color liso.
  final Color? color;
  final bool enLinea;

  @override
  Widget build(BuildContext context) {
    final i = indiceDeColor(id, titulo);
    final c = color;
    final circulo = Container(
      width: radio * 2,
      height: radio * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c,
        gradient: c != null
            ? null
            : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [tgAvatarArriba[i], tgAvatarAbajo[i]]),
      ),
      child: icono != null
          ? Icon(icono, size: radio, color: Colors.white)
          : Text(
              inicialesDe(titulo),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: radio * 0.78, height: 1),
            ),
    );
    if (!enLinea) return circulo;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        circulo,
        // El punto verde de «en línea», con su aro blanco (Telegram lo pone abajo a la derecha).
        Positioned(
          right: radio * 0.02,
          bottom: radio * 0.02,
          child: Container(
            width: radio * 0.56,
            height: radio * 0.56,
            decoration: BoxDecoration(
              color: tgEnLinea,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: radio * 0.1),
            ),
          ),
        ),
      ],
    );
  }
}
