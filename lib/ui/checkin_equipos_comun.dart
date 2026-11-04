import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show urlFotoRrhh;

// Las piezas que comparten la herramienta «Checkin de equipos», su pantalla de Mi panel y su ficha (app 0.9.18).

/// El dibujo de cada tipo de equipo (`Equipo::TIPOS`).
IconData iconoDeEquipo(String tipo) => switch (tipo) {
      'pc_escritorio' => Icons.desktop_windows_rounded,
      'laptop' => Icons.laptop_rounded,
      _ => Icons.smartphone_rounded,
    };

/// La cara de un colaborador, con sus iniciales si no hay foto o quien mira no puede verla: viene por la puerta de RRHH,
/// con el token y con su permiso (`ArchivoRrhhController`).
class CaraColaborador extends StatelessWidget {
  const CaraColaborador({super.key, required this.api, required this.foto, required this.nombre, this.lado = 48});

  final Api api;
  final String foto;
  final String nombre;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final iniciales = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFE2E8F0)),
      child: Text(inicialesDe(nombre), style: TextStyle(fontSize: lado * 0.33, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF334155)))),
    );
    return ClipOval(
      child: SizedBox(
        width: lado,
        height: lado,
        child: foto.isEmpty ? iniciales : FotoDeRed(urlFotoRrhh(foto), alto: lado, ancho: lado, cabeceras: api.cabeceras, respaldo: iniciales),
      ),
    );
  }
}

/// La foto de un equipo, o el dibujo de su tipo.
class FotoEquipo extends StatelessWidget {
  const FotoEquipo({super.key, required this.foto, required this.tipo, this.lado = 52, this.radio = 14});

  final String foto;
  final String tipo;
  final double lado;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final dibujo = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFEFF6FF)),
      child: Icon(iconoDeEquipo(tipo), size: lado * 0.5, color: pal.oscuro(const Color(0xFF1D4ED8))),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: SizedBox(
        width: lado,
        height: lado,
        child: foto.isEmpty ? dibujo : FotoDeRed(urlDelSitio(foto), alto: lado, ancho: lado, respaldo: dibujo),
      ),
    );
  }
}
