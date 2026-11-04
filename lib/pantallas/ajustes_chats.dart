import 'package:flutter/material.dart';

import '../ui/apariencia.dart';
import '../ui/burbuja.dart';
import '../ui/cambio_de_tema.dart';
import '../ui/fondo_telegram.dart';
import 'ajustes.dart';

/// «Ajustes de chats» (26 oct 2026, como Telegram): el tamaño del texto con su vista previa, los temas de colores,
/// el modo nocturno (con el círculo que crece), las esquinas de los mensajes y el modo nocturno automático.
class AjustesChatsPantalla extends StatelessWidget {
  const AjustesChatsPantalla({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Apariencia.instancia,
      builder: (context, _) {
        final a = Apariencia.instancia;
        return TemaDelChat(
          child: Scaffold(
            backgroundColor: pal.fondoAgrupado,
            appBar: AppBar(title: const Text('Ajustes de chats'), backgroundColor: pal.barra),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
              children: [
                GrupoAjustes(
                  titulo: 'Tamaño del texto del mensaje',
                  hijos: [
                    _Deslizador(
                      valor: a.tamanoTexto,
                      min: Apariencia.tamanoMinimo,
                      max: Apariencia.tamanoMaximo,
                      alCambiar: a.ponerTamanoTexto,
                    ),
                    const _VistaPrevia(),
                  ],
                ),
                GrupoAjustes(
                  titulo: 'Tema',
                  hijos: [
                    SizedBox(
                      height: 132,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                        itemCount: a.temasVisibles().length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (context, k) {
                          final i = a.temasVisibles()[k];
                          return _TarjetaTema(
                            tema: temasChat[i],
                            elegido: i == a.tema,
                            alTocar: () => a.ponerTema(i),
                            // La vista previa del tema de Navidad, escondida hasta su temporada.
                            alMantener: i == 0 ? a.alternarPruebaNavidad : null,
                          );
                        },
                      ),
                    ),
                    Builder(
                      builder: (fila) => FilaAjuste(
                        icono: a.nocturno ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        color: a.nocturno ? const Color(0xFFF1A33C) : const Color(0xFF5B6BD6),
                        titulo: a.nocturno ? 'Cambiar al modo diurno' : 'Cambiar al modo nocturno',
                        alTocar: () => alternarModoNocturno(desde: centroDe(fila)),
                      ),
                    ),
                  ],
                ),
                GrupoAjustes(
                  titulo: 'Esquinas de los mensajes',
                  hijos: [
                    _Deslizador(
                      valor: a.esquinas,
                      min: Apariencia.esquinasMinimas,
                      max: Apariencia.esquinasMaximas,
                      alCambiar: a.ponerEsquinas,
                    ),
                  ],
                ),
                GrupoAjustes(
                  pie: 'Con el modo automático, el chat se pone oscuro cuando el teléfono está en modo oscuro.',
                  hijos: [
                    FilaAjuste(
                      icono: Icons.brightness_auto_rounded,
                      color: const Color(0xFF26A69A),
                      titulo: 'Modo nocturno automático',
                      subtitulo: a.automatico ? 'Sigue el modo del teléfono' : 'Desactivado',
                      alTocar: () => a.ponerModo(a.automatico ? (a.nocturno ? 'nocturno' : 'diurno') : 'sistema'),
                      derecha: Switch(
                        value: a.automatico,
                        onChanged: (v) => a.ponerModo(v ? 'sistema' : (a.nocturno ? 'nocturno' : 'diurno')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Un deslizador con su número a la derecha (como el «16» de Telegram).
class _Deslizador extends StatelessWidget {
  const _Deslizador({required this.valor, required this.min, required this.max, required this.alCambiar});

  final double valor;
  final double min;
  final double max;
  final ValueChanged<double> alCambiar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 16, 2),
      child: Row(
        children: [
          Expanded(
            child: Slider(
              value: valor.clamp(min, max),
              min: min,
              max: max,
              divisions: (max - min).round(),
              activeColor: pal.tgAzul,
              inactiveColor: pal.rayaSuave,
              onChanged: alCambiar,
            ),
          ),
          SizedBox(
            width: 28,
            child: Text('${valor.round()}',
                textAlign: TextAlign.end, style: TextStyle(fontSize: 15, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
      ),
    );
  }
}

/// Dos burbujas sobre el fondo del chat, con el texto, las esquinas y los colores de ahora.
class _VistaPrevia extends StatelessWidget {
  const _VistaPrevia();

  @override
  Widget build(BuildContext context) {
    final a = Apariencia.instancia;
    final tam = a.tamanoTexto - 0.5;
    Widget burbuja({required bool mia, required List<Widget> hijos}) => Align(
          alignment: mia ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 260),
            margin: EdgeInsets.only(left: mia ? 48 : 0, right: mia ? 0 : 48),
            padding: const EdgeInsets.fromLTRB(11, 7, 11, 7),
            decoration: ShapeDecoration(
              color: mia ? pal.tgBurbujaMia : pal.tgBurbujaOtro,
              shape: FormaBurbuja(mia: mia, esquinas: a.esquinas),
              shadows: const [BoxShadow(color: Color(0x1F000000), offset: Offset(0, 1))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: hijos),
          ),
        );
    TextStyle texto() => TextStyle(fontSize: tam, color: pal.texto, height: 1.3);
    Widget hora(String h, bool mia) => Align(
          alignment: Alignment.centerRight,
          child: Text(h, style: TextStyle(fontSize: 11.5, color: mia ? pal.tgHoraMia : pal.tgHoraOtro)),
        );
    // Crece con el texto: con la letra más grande, las dos burbujas no caben en un alto fijo.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 168),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned.fill(child: FondoTelegram()),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                burbuja(mia: false, hijos: [
                  Container(
                    padding: const EdgeInsets.only(left: 7),
                    margin: const EdgeInsets.only(bottom: 3),
                    decoration: BoxDecoration(border: Border(left: BorderSide(color: pal.tgAzul, width: 3))),
                    child: Text('¡Buenos días! 👋', style: TextStyle(fontSize: tam - 2, color: pal.tgAzulTexto)),
                  ),
                  Text('¿Sabes qué hora es?', style: texto()),
                  hora('7:13', false),
                ]),
                const SizedBox(height: 8),
                burbuja(mia: true, hijos: [
                  Text('Es de mañana en Tokio 😎', style: texto()),
                  hora('7:14 ✓✓', true),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La tarjeta de un tema, como las de Telegram: su fondo, una burbuja de cada lado y su emoji. La elegida, con borde.
class _TarjetaTema extends StatelessWidget {
  const _TarjetaTema({required this.tema, required this.elegido, required this.alTocar, this.alMantener});

  final TemaChat tema;
  final bool elegido;
  final VoidCallback alTocar;
  final VoidCallback? alMantener;

  @override
  Widget build(BuildContext context) {
    final p = Paleta.de(tema, pal.nocturno);
    return Semantics(
      button: true,
      selected: elegido,
      label: 'Tema ${tema.nombre}',
      child: GestureDetector(
        onTap: alTocar,
        onLongPress: alMantener,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: 84,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: elegido ? p.tgAzul : Colors.transparent, width: 2),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [p.tgFondo[0], p.tgFondo[1], p.tgFondo[3]]),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(width: 44, height: 14, decoration: BoxDecoration(color: p.tgBurbujaOtro, borderRadius: BorderRadius.circular(7))),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Container(width: 44, height: 14, decoration: BoxDecoration(color: p.tgBurbujaMia, borderRadius: BorderRadius.circular(7))),
                    ),
                    const Spacer(),
                    Text(tema.emoji, style: const TextStyle(fontSize: 22)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
