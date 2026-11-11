import 'package:flutter/material.dart';

import '../estado/checkin_llaves_estado.dart' show cuantasPuertas;
import '../modelos/fichas.dart' show tonoGris, urlDelSitio;
import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_cambio_negociacion.dart' show colorDeHex;
import 'ficha_comun.dart';

// Las piezas que comparten «Checkin de llaves», su pantalla de Mi panel y sus fichas (app 0.9.35, 11 nov 2026).

/// El color de cada resultado, el del servidor: bueno verde, regular ámbar, malo rojo.
Color colorDeResultado(String r) => switch (r) {
      'malo' => const Color(0xFFB91C1C),
      'regular' => const Color(0xFFB45309),
      _ => const Color(0xFF15803D),
    };

/// El color de un checkin o de una puerta: el que manda el servidor (`color`) o, sin él, el de su resultado o su estado.
Color colorDeLlaves(Map<String, dynamic> m) {
  final r = aTexto(m['resultado']).isNotEmpty ? aTexto(m['resultado']) : aTexto(m['estado']);
  return colorDeHex(aTexto(m['color']), colorDeResultado(r));
}

/// «4 llaves · 3 puertas».
String llavesYPuertas(Map<String, dynamic> j) {
  final l = aInt(j['llaves']);
  final p = cuantasPuertas(j);
  return '$l ${l == 1 ? 'llave' : 'llaves'} · $p ${p == 1 ? 'puerta' : 'puertas'}';
}

/// «2 bien · 1 regular · 0 mal».
String cuentaDePuertas(Map<String, dynamic> m) => '${aInt(m['bien'])} bien · ${aInt(m['regular'])} regular · ${aInt(m['mal'])} mal';

/// La foto de un juego (o de una puerta), o la llave dibujada.
class FotoJuegoLlaves extends StatelessWidget {
  const FotoJuegoLlaves({super.key, required this.foto, this.lado = 52, this.radio = 14});

  final String foto;
  final double lado;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final dibujo = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFFEF3C7)),
      child: Text('🔑', style: TextStyle(fontSize: lado * 0.42)),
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

/// Una pastilla del color de un resultado: «Bueno · hace 2 días».
class PastillaLlaves extends StatelessWidget {
  const PastillaLlaves(this.texto, {super.key, required this.color, this.grande = false});

  final String texto;
  final Color color;
  final bool grande;

  @override
  Widget build(BuildContext context) => Container(
        padding: grande ? const EdgeInsets.symmetric(horizontal: 11, vertical: 5) : const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: pal.claro(Color.lerp(Colors.white, color, 0.13)!), borderRadius: BorderRadius.circular(999)),
        child: Text(
          texto,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: grande ? 13 : 11.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.oscuro(color)),
        ),
      );
}

/// La última revisión de un juego: «Bueno · hace 2 días», de su color, o «Sin revisar».
Widget pastillaUltima(Map<String, dynamic> j) {
  final u = j['ultima'] is Map ? aMapa(j['ultima']) : null;
  if (u == null) return const Sello('Sin revisar', tonoGris);
  final cuando = aTexto(u['hace']).isNotEmpty ? aTexto(u['hace']) : aTexto(u['fecha']);
  return PastillaLlaves([aTexto(u['resultado_texto']), cuando].where((t) => t.isNotEmpty).join(' · '), color: colorDeLlaves(u));
}

/// Un juego en una lista: su foto, dónde está, su dirección, cuántas llaves y puertas, y cómo salió su última revisión.
class FilaJuegoLlaves extends StatelessWidget {
  const FilaJuegoLlaves({super.key, required this.j, required this.alTocar});

  final Map<String, dynamic> j;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final estado = aTexto(j['estado']);
    final inactivo = estado.isNotEmpty && estado != 'activo';
    final direccion = aTexto(j['direccion']);
    final linea = pal.claro(const Color(0xFFE2E8F0));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: linea)),
            child: Row(
              children: [
                Opacity(opacity: inactivo ? 0.55 : 1, child: FotoJuegoLlaves(foto: aTexto(j['foto']))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(j['ubicacion']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.25, fontWeight: FontWeight.w800, color: pal.tinta)),
                      if (direccion.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(direccion, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF475569)))),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(llavesYPuertas(j), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF334155)), fontFeatures: const [FontFeature.tabularFigures()])),
                            if (inactivo) Sello(aTexto(j['estado_texto']).isEmpty ? 'Desincorporado' : aTexto(j['estado_texto']), tonoGris) else pastillaUltima(j),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, color: pal.oscuro(const Color(0xFF475569))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
