import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/revision_panel.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// La ficha «Sugerencia de un cliente» en el chat (app 0.9.36, 11 nov 2026), la `renderizarTarjetaSugerencia` de la web: lo que un
// cliente escribió en el buzón de su ficha, en el portal de «Revisión gratis» de la tienda (`RevisionGratis\Buzon`). Sale por las
// Reglas de notificación (`AvisoSugerencia`) y se pinta del snapshot, con su hilo de comentarios
// (`avisos/hilos/revision_sugerencia/{id}`). Su `leida` es la de cuando salió y no se pinta: la de hoy está en la pestaña
// «Sugerencias» del panel, que usa de aquí el recuadro del texto y los botones para responderle.

/// El recuadro cálido de lo que escribió el cliente: el ámbar más suave de la web (`#fffbeb`, borde `#fde68a`). De noche el
/// borde va apagado: `#fde68a` no es «claro» para la paleta, que lo dejaría encendido sobre el fondo oscuro.
const _calidoFondo = Color(0xFFFFFBEB);
const _calidoBorde = Color(0xFFFDE68A);
const _calidoBordeNoche = Color(0xFF6F5E2A);

/// «Ver todo» dentro del recuadro cálido: su mismo tono, oscuro (7:1 sobre el fondo).
const _calidoEnlace = Color(0xFF92400E);

/// El verde de responderle: con letra blanca llega a 5:1 (el `#16a34a` de WhatsApp no pasa de 3,3).
const verdeSugerencia = Color(0xFF15803D);

/// «Hola María, te escribimos de GHMOIL: gracias por tu sugerencia.», el saludo de la web (`gracias` en `chat/index` y en el
/// panel). Sin nombre, sin él; sin tienda, «la tienda».
String saludoDeSugerencia(Map<String, dynamic> s) {
  final nombre = txt(s, 'cliente').split(RegExp(r'\s+')).first;
  final tienda = txt(s, 'tienda').isEmpty ? 'la tienda' : txt(s, 'tienda');
  return '${nombre.isEmpty ? 'Hola' : 'Hola $nombre'}, te escribimos de $tienda: gracias por tu sugerencia.';
}

/// WhatsApp con el saludo ya escrito, o '' si no hay número (`whatsapp` llega listo para wa.me, o null).
String whatsappDeSugerencia(Map<String, dynamic> s) {
  final numero = txt(s, 'whatsapp').replaceAll(RegExp(r'\D'), '');
  return numero.isEmpty ? '' : 'https://wa.me/$numero?text=${Uri.encodeComponent(saludoDeSugerencia(s))}';
}

/// La llamada al teléfono del cliente, solo sus cifras (y el +), como la web; '' si no tiene.
String llamadaDeSugerencia(Map<String, dynamic> s) {
  final t = txt(s, 'telefono').replaceAll(RegExp(r'[^\d+]'), '');
  return t.isEmpty ? '' : 'tel:$t';
}

/// «C.I. 12.345.678 · Toyota Corolla 2015, Ford Fiesta 2010»: lo que se sabe del cliente, sin lo que falta. Cada pieza va con
/// espacios que no parten: en la burbuja la línea se corta entre un carro y otro, nunca entre «Corolla» y su año.
String datosDeSugerencia(Map<String, dynamic> s) {
  String junto(String x) => x.replaceAll(' ', '\u00A0');
  final carros = s['carros'] is List ? [for (final c in s['carros'] as List) aTexto(c).trim()].where((c) => c.isNotEmpty).map(junto).toList() : const <String>[];
  return [if (txt(s, 'cedula').isNotEmpty) junto('C.I. ${txt(s, 'cedula')}'), if (carros.isNotEmpty) carros.join(', ')].join(' · ');
}

/// «11/11/2026, 3:45 pm» (la ficha) u «11 nov 2026, 3:45 pm» (el panel): cada uno trae su fecha escrita.
String cuandoDeSugerencia(Map<String, dynamic> s) => [txt(s, 'fecha'), txt(s, 'hora')].where((x) => x.isNotEmpty).join(', ');

/// Lo que escribió el cliente, el protagonista: en un recuadro cálido, entre comillas, con sus saltos de línea y seleccionable
/// para copiarlo. Si pasa de [lineas], se corta con «Ver todo», que lo despliega. Leída (en el panel), el recuadro es neutro.
class TextoDeSugerencia extends StatefulWidget {
  const TextoDeSugerencia({super.key, required this.texto, this.lineas = 9, this.leida = false, this.clave = 'sugerencia'});

  final String texto;

  /// Cuántas líneas se ven antes de «Ver todo».
  final int lineas;

  /// Ya la leyeron (el panel): el recuadro pasa al gris de lo ya visto.
  final bool leida;

  /// El comienzo de sus claves: `<clave>_texto` y `<clave>_ver_todo`.
  final String clave;

  @override
  State<TextoDeSugerencia> createState() => _TextoDeSugerenciaState();
}

class _TextoDeSugerenciaState extends State<TextoDeSugerencia> {
  bool _todo = false;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duracion = quieto ? Duration.zero : const Duration(milliseconds: 200);
    final texto = '«${widget.texto.trim()}»';
    final estilo = TextStyle(fontSize: 15, height: 1.45, color: pal.tinta);
    final enlace = widget.leida ? pal.oscuro(const Color(0xFF334155)) : pal.oscuro(_calidoEnlace);
    return AnimatedContainer(
      key: ValueKey('${widget.clave}_texto'),
      duration: duracion,
      curve: Curves.easeOutCubic,
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      decoration: BoxDecoration(
        color: widget.leida ? pal.superficie : pal.claro(_calidoFondo),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.leida ? pal.borde : (pal.nocturno ? _calidoBordeNoche : _calidoBorde)),
      ),
      child: LayoutBuilder(
        builder: (context, caja) {
          // ¿Pasa de las líneas? Se mide con la misma letra y el mismo tamaño de texto del teléfono con que se pinta.
          final medida = TextPainter(
            text: TextSpan(text: texto, style: DefaultTextStyle.of(context).style.merge(estilo)),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: widget.lineas,
          )..layout(maxWidth: caja.maxWidth);
          final largo = medida.didExceedMaxLines;
          medida.dispose();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSize(
                duration: duracion,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: largo && !_todo
                    ? Text(texto, maxLines: widget.lineas, overflow: TextOverflow.ellipsis, style: estilo)
                    : SizedBox(width: double.infinity, child: SelectableText(texto, style: estilo)),
              ),
              if (largo)
                // La letra va en el texto, no en el estilo del botón: un `textStyle` propio reemplaza entero el del tema y
                // se pierde la Inter.
                TextButton(
                  key: ValueKey('${widget.clave}_ver_todo'),
                  onPressed: () => setState(() => _todo = !_todo),
                  style: TextButton.styleFrom(
                    foregroundColor: enlace,
                    minimumSize: const Size(64, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    alignment: Alignment.centerLeft,
                  ),
                  child: Text(
                    _todo ? 'Ver menos' : 'Ver todo',
                    semanticsLabel: _todo ? 'Ver menos de la sugerencia' : 'Ver toda la sugerencia',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                )
              else
                const SizedBox(height: 12),
            ],
          );
        },
      ),
    );
  }
}

/// Responderle al cliente: «WhatsApp» (lleno, el principal, con el saludo ya escrito) y «Llamar» (con borde), cada uno solo si
/// hay número. Sin ninguno, nada. Si los dos nombres no caben (la burbuja de un grupo deja unos 220 puntos, o el texto del
/// teléfono va grande), «Llamar» se queda en su icono, cuadrado, y WhatsApp toma el resto: un nombre cortado no se lee.
class AccionesDeSugerencia extends StatelessWidget {
  const AccionesDeSugerencia({super.key, required this.s, this.clave = 'sugerencia', this.alto = 44, this.radio = 8, this.quieta = false});

  final Map<String, dynamic> s;

  /// El comienzo de sus claves: `<clave>_whatsapp` y `<clave>_llamar`.
  final String clave;

  /// El alto de los botones: el área que se toca (44 en la burbuja, 48 en el panel).
  final double alto;
  final double radio;

  /// Ya leída (el panel): WhatsApp también va con borde, para que lo nuevo destaque.
  final bool quieta;

  /// El relleno de los lados, el icono y su espacio: lo que un botón ocupa además de su nombre.
  static const _relleno = 10.0;
  static const _icono = 18.0;
  static const _hueco = 8.0;

  @override
  Widget build(BuildContext context) {
    final wa = whatsappDeSugerencia(s);
    final tel = llamadaDeSugerencia(s);
    if (wa.isEmpty && tel.isEmpty) return const SizedBox.shrink();
    final cliente = txt(s, 'cliente').isEmpty ? 'el cliente' : txt(s, 'cliente');
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radio));
    // En el texto y no en el estilo del botón, que reemplazaría entero el del tema (y su Inter).
    const letra = TextStyle(fontSize: 14, fontWeight: FontWeight.w700);
    const relleno = EdgeInsets.symmetric(horizontal: _relleno);
    final verde = pal.oscuro(verdeSugerencia);
    final conBorde = OutlinedButton.styleFrom(foregroundColor: verde, side: BorderSide(color: verde), minimumSize: Size(0, alto), padding: relleno, shape: forma);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: LayoutBuilder(
        builder: (context, caja) {
          double ancho(String t) {
            final p = TextPainter(
              text: TextSpan(text: t, style: DefaultTextStyle.of(context).style.merge(letra)),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              maxLines: 1,
            )..layout();
            final w = p.width;
            p.dispose();
            return w + 2 * _relleno + _icono + _hueco + 4;
          }

          final mitad = (caja.maxWidth - 8) / 2;
          final compacta = wa.isNotEmpty && tel.isNotEmpty && (ancho('WhatsApp') > mitad || ancho('Llamar') > mitad);
          final whatsapp = Text('WhatsApp', maxLines: 1, overflow: TextOverflow.ellipsis, style: letra, semanticsLabel: 'Escribirle por WhatsApp a $cliente');
          const iconoWa = Icon(Icons.chat_rounded, size: _icono);
          return Row(
            children: [
              if (wa.isNotEmpty)
                Expanded(
                  child: quieta
                      ? OutlinedButton.icon(key: ValueKey('${clave}_whatsapp'), onPressed: () => abrirEnlace(context, wa), style: conBorde, icon: iconoWa, label: whatsapp)
                      : FilledButton.icon(
                          key: ValueKey('${clave}_whatsapp'),
                          onPressed: () => abrirEnlace(context, wa),
                          style: FilledButton.styleFrom(
                            backgroundColor: verdeSugerencia,
                            foregroundColor: Colors.white,
                            minimumSize: Size(0, alto),
                            padding: relleno,
                            shape: forma,
                          ),
                          icon: iconoWa,
                          label: whatsapp,
                        ),
                ),
              if (wa.isNotEmpty && tel.isNotEmpty) const SizedBox(width: 8),
              if (tel.isNotEmpty && compacta)
                Tooltip(
                  message: 'Llamar',
                  // Lo dice ya la etiqueta del icono.
                  excludeFromSemantics: true,
                  child: OutlinedButton(
                    key: ValueKey('${clave}_llamar'),
                    onPressed: () => abrirEnlace(context, tel),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: verde,
                      side: BorderSide(color: verde),
                      minimumSize: Size(alto, alto),
                      padding: EdgeInsets.zero,
                      shape: forma,
                    ),
                    child: Icon(Icons.call_rounded, size: 20, semanticLabel: 'Llamar a $cliente'),
                  ),
                )
              else if (tel.isNotEmpty)
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('${clave}_llamar'),
                    onPressed: () => abrirEnlace(context, tel),
                    style: conBorde,
                    icon: const Icon(Icons.call_rounded, size: _icono),
                    label: Text('Llamar', maxLines: 1, overflow: TextOverflow.ellipsis, style: letra, semanticsLabel: 'Llamar a $cliente'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// La ficha en el chat: la tienda en su sello, el cliente, lo que escribió, cuándo, cómo responderle y el panel.
class TarjetaSugerencia extends StatelessWidget {
  const TarjetaSugerencia({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final cliente = txt(s, 'cliente').isEmpty ? 'Cliente' : txt(s, 'cliente');
    final tienda = txt(s, 'tienda');
    final datos = datosDeSugerencia(s);
    final texto = txt(s, 'texto');
    final cuando = cuandoDeSugerencia(s);
    return CajaFicha(
      key: const ValueKey('ficha_sugerencia'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '💡',
            titulo: 'Sugerencia de un cliente',
            color: const Color(0xFF1E3A8A),
            envolver: true,
            sello: tienda.isEmpty ? null : Sello(tienda, tonoAzulClaro),
          ),
          Text(cliente, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (datos.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(datos, style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.gris))),
          if (texto.isNotEmpty) TextoDeSugerencia(texto: texto, clave: 'ficha_sugerencia'),
          if (cuando.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(cuando, style: TextStyle(fontSize: 12, color: pal.gris))),
          AccionesDeSugerencia(s: s, clave: 'ficha_sugerencia'),
          BotonFicha(
            key: const ValueKey('ficha_ver_sugerencias'),
            texto: 'Ver en el panel',
            etiqueta: 'Ver las sugerencias en el panel de Revisión gratis',
            claro: true,
            alto: 44,
            alTocar: () => abrirSugerenciasDelPanel(context, c.api),
          ),
          comentar,
        ],
      ),
    );
  }
}
