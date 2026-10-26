import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import 'avatar.dart';

/// La banda «Estás en la cuenta de X · Volver» (26 oct 2026): mientras el Admin está dentro de la cuenta de otro, va
/// por ENCIMA de todas las pantallas (también las de las herramientas), en ámbar, para que nunca se olvide de quién
/// es la sesión. Entra plegándose desde arriba y se va igual.
///
/// La estructura no cambia con o sin banda (la pantalla de debajo es el Navigator de la app y no puede perder su
/// estado): solo cambia su alto.
class BandaDeCuenta extends StatelessWidget {
  const BandaDeCuenta({super.key, required this.child});

  final Widget child;

  static const fondo = Color(0xFFF5B83D);
  static const tinta = Color(0xFF3B2600);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final c = app.suplantada;
    final visible = c != null && app.fase == Fase.lista;
    final arriba = MediaQuery.paddingOf(context).top;
    return Column(
      children: [
        ClipRect(
          child: AnimatedAlign(
            alignment: Alignment.bottomCenter,
            heightFactor: visible ? 1 : 0,
            duration: const Duration(milliseconds: 240),
            curve: const Cubic(0.23, 1, 0.32, 1),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
              child: Material(
                color: fondo,
                child: Padding(
                  padding: EdgeInsets.only(top: arriba),
                  child: SizedBox(
                    height: 44,
                    child: c == null
                        ? null
                        : Row(
                            children: [
                              const SizedBox(width: 12),
                              Avatar(id: c.usuario.id, titulo: c.usuario.nombre, radio: 13, foto: c.usuario.foto),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(children: [
                                    const TextSpan(text: 'Estás en la cuenta de '),
                                    TextSpan(text: c.usuario.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  ]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5, color: tinta, height: 1.2),
                                ),
                              ),
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: tinta,
                                  textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                                onPressed: () => app.volverAMiCuenta(),
                                child: const Text('Volver'),
                              ),
                              const SizedBox(width: 4),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: visible, child: child)),
      ],
    );
  }
}
