import 'package:flutter/material.dart';

import 'apariencia.dart';
import 'navidad.dart';

/// El fondo de la conversación como el de Telegram (24 oct 2026, solo la app): su degradado libre de cuatro verdes
/// ([tgFondo], los de `Theme.createDefaultWallpaper`) con el dibujo encima en verde oscuro, como su patrón. El dibujo es
/// el nuestro, el de repuestos y marcas de la web (`fondo_chat.png`).
class FondoTelegram extends StatelessWidget {
  const FondoTelegram({super.key});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // La base: de un verde claro amarillento arriba a uno más hondo abajo.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [pal.tgFondo[2], pal.tgFondo[3], pal.tgFondo[1]],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
        // Los cuatro puntos del degradado libre: manchas suaves que se funden.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.9, -0.85),
              radius: 1.05,
              colors: [pal.tgFondo[0].withValues(alpha: 0.95), pal.tgFondo[0].withValues(alpha: 0)],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0.95, 0.25),
              radius: 0.9,
              colors: [pal.tgFondo[2].withValues(alpha: 0.75), pal.tgFondo[2].withValues(alpha: 0)],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.85, 0.95),
              radius: 0.95,
              colors: [pal.tgFondo[1].withValues(alpha: 0.7), pal.tgFondo[1].withValues(alpha: 0)],
            ),
          ),
        ),
        // El dibujo, en mosaicos de 420 puntos, teñido de verde oscuro.
        DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: const AssetImage('assets/fondo_chat.png'),
              repeat: ImageRepeat.repeat,
              scale: 1024 / 420,
              opacity: 0.5,
              alignment: Alignment.topLeft,
              colorFilter: ColorFilter.mode(pal.patron, BlendMode.srcIn),
            ),
          ),
        ),
        // Detrás de los mensajes: la nieve no tapa nada que haya que leer.
        if (Apariencia.instancia.navidad) const NieveCayendo(),
      ],
    );
  }
}
