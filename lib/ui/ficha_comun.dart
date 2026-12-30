import 'package:flutter/material.dart';

import '../estado/comentarios_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import 'tema.dart';
import 'apariencia.dart';

// Las piezas de las fichas del chat (fase 5): la caja, la cabecera, los sellos, la línea de los pasos del pedido y los
// botones. Las medidas son las de `.ped-card` y sus vecinas en `chat/index.blade.php`.

const azulPedido = Color(0xFF1D4ED8);
const verdePedido = Color(0xFF15803D);
const grisClaro = Color(0xFFCBD5E1);

/// La caja blanca de una ficha, dentro de la burbuja.
class CajaFicha extends StatelessWidget {
  const CajaFicha({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(14, 12, 14, 12),
    this.recortar = false,
    this.apagada = false,
  });

  final Widget child;
  final EdgeInsets padding;

  /// Las que llevan una barra de color o una foto arriba (observación, asistencia, cierre, visita).
  final bool recortar;

  /// Una ruta ya cerrada: se queda como historial, pero se ve que ya no vale.
  final bool apagada;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: apagada ? 0.72 : 1,
      child: Container(
        width: double.infinity,
        clipBehavior: recortar ? Clip.antiAlias : Clip.none,
        padding: padding,
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: apagada ? grisClaro : pal.borde, width: 1.5),
          boxShadow: [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: child,
      ),
    );
  }
}

/// La cabecera: el icono y el nombre del tipo, el sello a la derecha y la raya de debajo.
class CabeceraFicha extends StatelessWidget {
  const CabeceraFicha({super.key, required this.icono, required this.titulo, required this.color, this.sello, this.envolver = false});

  final String icono;
  final String titulo;
  final Color color;
  final Widget? sello;

  /// Si el título y el sello no caben en una línea, el sello baja a la siguiente en vez de cortar el título. La sugerencia de
  /// un cliente (11 nov 2026): su título es largo y su sello, la tienda; en la burbuja de un grupo no caben juntos.
  final bool envolver;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(color));
    return Container(
      padding: const EdgeInsets.only(bottom: 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.rayaSuave))),
      child: envolver
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(icono, style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 6),
                    Flexible(child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo)),
                  ],
                ),
                if (sello != null) sello!,
              ],
            )
          : Row(
              children: [
                Text(icono, style: const TextStyle(fontSize: 16)),
                const SizedBox(width: 6),
                Expanded(child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo)),
                if (sello != null) ...[
                  const SizedBox(width: 6),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: sello!),
                ],
              ],
            ),
    );
  }
}

/// Un sello de estado, la pastilla con borde (`.ped-badge`).
class Sello extends StatelessWidget {
  const Sello(this.texto, this.tono, {super.key, this.grande = false});

  final String texto;
  final Tono tono;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: grande ? const EdgeInsets.symmetric(horizontal: 11, vertical: 5) : const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(12), border: Border.all(color: tono.borde)),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: grande ? 12 : 10, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(tono.letra)),
      ),
    );
  }
}

/// Una pastilla sin borde (los sellos de la visita, las chips de la ficha).
class Pastilla extends StatelessWidget {
  const Pastilla(this.texto, {super.key, required this.fondo, required this.letra, this.grande = false});

  final String texto;
  final Color fondo;
  final Color letra;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: grande ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4) : const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: grande ? 11.5 : 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(letra), height: 1.3)),
    );
  }
}

/// Franja ámbar de devolución activa en un pedido (`.ped-devolucion-franja` de `chat/index.blade.php`).
/// En la tarjeta de la burbuja ([enTarjeta] = true) va de lado a lado bajo la barra de estado; en la pantalla de detalle
/// va como bloque redondeado. Si recibe [alTocar], abre directo la ficha nativa de la devolución.
class FranjaDevolucionPedido extends StatelessWidget {
  const FranjaDevolucionPedido({super.key, required this.info, this.enTarjeta = true, this.alTocar});

  final ({int id, String estadoLabel}) info;
  final bool enTarjeta;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final titulo = '↩️ SE SOLICITÓ DEVOLUCIÓN${info.id > 0 ? ' #${info.id}' : ''}';
    final contenido = Padding(
      padding: EdgeInsets.symmetric(horizontal: 13, vertical: enTarjeta ? 7 : 8),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.3,
                    height: 1.25,
                    color: pal.oscuro(const Color(0xFF92400E)),
                  ),
                ),
                if (info.estadoLabel.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xC7FFFFFF)),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: pal.claro(const Color(0x3892400E))),
                    ),
                    child: Text(
                      info.estadoLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: pal.oscuro(const Color(0xFF78350F)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (alTocar != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: pal.oscuro(const Color(0xFF92400E))),
          ],
        ],
      ),
    );
    return Container(
      key: const ValueKey('franja_devolucion_pedido'),
      width: double.infinity,
      margin: enTarjeta ? EdgeInsets.zero : const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFEF3C7)),
        borderRadius: enTarjeta ? null : BorderRadius.circular(10),
        border: enTarjeta
            ? Border(bottom: BorderSide(color: pal.claro(const Color(0xFFF59E0B)), width: 1.5))
            : Border.all(color: pal.claro(const Color(0xFFF59E0B)), width: 1.5),
      ),
      child: alTocar == null
          ? contenido
          : Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: alTocar,
                borderRadius: enTarjeta ? null : BorderRadius.circular(9),
                child: contenido,
              ),
            ),
    );
  }
}

/// La etiqueta pequeña en mayúsculas (`.ped-mini-lbl`).
class MiniEtiqueta extends StatelessWidget {
  const MiniEtiqueta(this.texto, {super.key, Color? color}) : _color = color;

  final String texto;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.gris;

  @override
  Widget build(BuildContext context) {
    return Text(texto.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(color), letterSpacing: 0.5));
  }
}

/// La línea de los pasos del pedido (`pedidoTimelineHtml`; ocho desde el 7 nov 2026): cada círculo con su número, del 1
/// al 8, también los hechos (20 nov 2026, Jesús); lo hecho lo dice el color, el actual lleva el anillo y la raya los une.
/// Denegado: solo el primero, en rojo. Los nombres van en dos renglones, uno sí y otro no, para que cada uno tenga el
/// ancho de dos pasos y no se peguen («SolicitadoAutorizadoNegociación…» a 360 dp). [compacta] es la de la burbuja, sin
/// nombres y con «Paso 4 de 8 · Facturado» debajo. [paso] va en la línea de ocho (`pasoPedidoV2`).
class LineaDePasos extends StatelessWidget {
  const LineaDePasos({
    super.key,
    required this.paso,
    required this.denegado,
    this.compacta = false,
    this.etiquetas = pasosPedido,
    this.textoDenegado = '⛔ Denegado',
    this.textoFin,
    this.colorActivo,
  });

  final int paso;
  final bool denegado;
  final bool compacta;
  final List<String> etiquetas;
  final String textoDenegado;
  final String? textoFin;
  final Color? colorActivo;

  static const _rojo = Color(0xFFB91C1C);

  /// Finalizado: todos rellenos y en verde, como `ped-tl-fin` de la web.
  bool get _fin => !denegado && paso >= etiquetas.length;
  Color get _tono => _fin ? verdePedido : (colorActivo ?? azulPedido);

  bool _hecho(int n) => denegado ? n == 1 : (_fin || n < paso);
  bool _actual(int n) => !denegado && !_fin && n == paso;

  @override
  Widget build(BuildContext context) {
    final d = compacta ? 18.0 : 22.0;
    final pasos = etiquetas.length;
    Color raya(int n) => !denegado && (_hecho(n) || _actual(n)) ? _tono : pal.borde;
    // El nombre de un paso: los impares en el primer renglón y los pares en el segundo, centrados bajo su círculo y con el
    // ancho de dos pasos (menos un respiro), así que dos del mismo renglón nunca se tocan.
    Widget nombre(int n, double ancho) => SizedBox(
          height: 32,
          // Alto suelto: con el de la caja (32 fijos) los dos renglones quedarían centrados en el mismo sitio.
          child: OverflowBox(
            minWidth: 0,
            maxWidth: ancho * 2 - 6,
            minHeight: 0,
            maxHeight: 32,
            alignment: n.isOdd ? Alignment.topCenter : Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(top: n.isOdd ? 5 : 0),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  etiquetas[n - 1],
                  key: ValueKey('paso_nombre_$n'),
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: pal.oscuro(_hecho(n) || _actual(n) ? (denegado ? _rojo : _tono) : pal.gris2),
                  ),
                ),
              ),
            ),
          ),
        );
    Widget linea(double ancho) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var n = 1; n <= pasos; n++)
          Expanded(
            child: Column(
              children: [
                SizedBox(
                  height: d,
                  child: Row(
                    children: [
                      Expanded(child: Container(height: 2, color: n > 1 ? raya(n) : Colors.transparent)),
                      Container(
                        width: d,
                        height: d,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _hecho(n) ? (denegado ? _rojo : _tono) : pal.tarjeta,
                          border: Border.all(
                            color: _hecho(n) ? (denegado ? _rojo : _tono) : (_actual(n) ? _tono : grisClaro),
                            width: 2,
                          ),
                          boxShadow: _actual(n) ? [BoxShadow(color: _tono.withValues(alpha: 0.18), spreadRadius: 4)] : null,
                        ),
                        child: Text(
                          '$n',
                          style: TextStyle(
                            fontSize: compacta ? 9 : 10,
                            fontWeight: FontWeight.w800,
                            height: 1,
                            color: pal.oscuro(_hecho(n) ? Colors.white : (_actual(n) ? _tono : pal.gris2)),
                          ),
                        ),
                      ),
                      Expanded(child: Container(height: 2, color: n < pasos ? raya(n + 1) : Colors.transparent)),
                    ],
                  ),
                ),
                if (!compacta) nombre(n, ancho),
              ],
            ),
          ),
      ],
    );
    final fila = LayoutBuilder(builder: (context, c) => linea(c.maxWidth / pasos));
    if (!compacta) return fila;
    final actual = denegado
        ? textoDenegado
        : (_fin && textoFin != null
            ? textoFin!
            : (paso >= 1 && paso <= pasos ? 'Paso $paso de $pasos · ${etiquetas[paso - 1]}' : 'Sin etapa'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: fila),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(actual, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(denegado ? _rojo : _tono))),
        ),
      ],
    );
  }
}

/// La caja gris del total (`.ped-total-fila`): lo de la izquierda y lo de la derecha.
class CajaTotal extends StatelessWidget {
  const CajaTotal({super.key, required this.izquierda, this.derecha, this.centrar = false});

  final Widget izquierda;
  final Widget? derecha;
  final bool centrar;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde, width: 1.5)),
      child: Row(
        crossAxisAlignment: centrar ? CrossAxisAlignment.center : CrossAxisAlignment.end,
        children: [
          Expanded(child: izquierda),
          if (derecha != null) ...[const SizedBox(width: 8), derecha!],
        ],
      ),
    );
  }
}

/// Un dato con su etiqueta encima (el total, los productos).
class DatoFicha extends StatelessWidget {
  const DatoFicha({super.key, required this.etiqueta, required this.valor, Color? color, this.tamanio = 13.5, this.derecha = false, this.debajo}) : _color = color;

  final String etiqueta;
  final String valor;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.tinta;
  final double tamanio;
  final bool derecha;
  final String? debajo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: derecha ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        MiniEtiqueta(etiqueta),
        const SizedBox(height: 1),
        Text(valor, style: TextStyle(fontSize: tamanio, fontWeight: FontWeight.w900, color: pal.oscuro(color), fontFeatures: const [FontFeature.tabularFigures()])),
        if (debajo != null && debajo!.isNotEmpty) MiniEtiqueta(debajo!),
      ],
    );
  }
}

/// El primer producto y cuántos más (`.ped-item`).
class PrimerProducto extends StatelessWidget {
  const PrimerProducto({super.key, required this.icono, required this.nombre, required this.total});

  final String icono;
  final String nombre;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
      child: Row(
        children: [
          Text(icono, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 6),
          Expanded(child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta))),
          if (total > 1) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: pal.claro(Color(0xFFE0F2FE)), borderRadius: BorderRadius.circular(6), border: Border.all(color: pal.claro(Color(0xFFBAE6FD)))),
              child: Text('+${total - 1} más', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF0369A1)))),
            ),
          ],
        ],
      ),
    );
  }
}

/// Una nota citada con su raya naranja (`.ped-nota`).
class NotaCitada extends StatelessWidget {
  const NotaCitada(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: pal.claro(Color(0xFFFFF7ED)),
        border: Border(left: BorderSide(color: Color(0xFFFDBA74), width: 3)),
        borderRadius: BorderRadius.only(topRight: Radius.circular(6), bottomRight: Radius.circular(6)),
      ),
      child: Text('“$texto”', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF7C2D12)), height: 1.35)),
    );
  }
}

/// Los datos de abajo del nombre, separados (`.ped-datos`): «📍 Tienda · 👤 Vendedor · 📅 Fecha».
class DatosFicha extends StatelessWidget {
  const DatosFicha(this.partes, {super.key});

  final List<String> partes;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final p in partes.where((x) => x.trim().isNotEmpty))
          Text(p, style: TextStyle(fontSize: 11, color: pal.gris, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// El botón grande de la ficha (`.ped-btn-ver`): lleno, o con borde si es el secundario.
class BotonFicha extends StatelessWidget {
  const BotonFicha({super.key, required this.texto, required this.alTocar, this.color = azulPedido, this.claro = false, this.alto = 40, this.etiqueta});

  final String texto;
  final VoidCallback? alTocar;
  final Color color;
  final bool claro;

  /// Su alto mínimo: el área que se toca.
  final double alto;

  /// Lo que dice el lector de pantalla, si el texto solo no basta.
  final String? etiqueta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: claro ? null : [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Material(
          color: claro ? pal.tarjeta : color,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: claro ? BorderSide(color: color) : BorderSide.none),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: alTocar,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: alto),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Text(
                    texto,
                    semanticsLabel: etiqueta,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: pal.oscuro(claro ? color : Colors.white), fontSize: 12.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// «💬 Comentar», o los que hablaron, cuántos comentarios y cuántos nuevos (`.ped-btn-coment`). En naranja si hay algo
/// sin leer: se apaga al abrir la conversación.
class BotonComentarios extends StatelessWidget {
  const BotonComentarios({super.key, required this.info, required this.alTocar});

  final InfoComentarios info;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final nuevo = info.sinLeer > 0;
    final color = nuevo ? const Color(0xFF9A3412) : pal.azulPrimario;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: nuevo ? pal.claro(Color(0xFFFFF7ED)) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: nuevo ? const Color(0xFFFDBA74) : pal.azulPrimario),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: info.conteo <= 0
                        ? [Text('💬 Comentar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(color)))]
                        : [
                            if (info.autores.isNotEmpty) ...[_Pila(autores: info.autores), const SizedBox(width: 7)],
                            Flexible(
                              child: Text(
                                '${info.conteo} comentario${info.conteo == 1 ? '' : 's'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(color)),
                              ),
                            ),
                            if (nuevo)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                                decoration: BoxDecoration(color: const Color(0xFFEA580C), borderRadius: BorderRadius.circular(9)),
                                child: Text('${info.sinLeer} nuevo${info.sinLeer == 1 ? '' : 's'}',
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white)),
                              ),
                            Text('  ›', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(color))),
                          ],
                  ),
                  if (info.conteo > 0 && info.ultimo != null && info.ultimo!.texto.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${info.ultimo!.autor.isEmpty ? 'Alguien' : info.ultimo!.autor}: ${info.ultimo!.texto}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.25),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Los últimos que comentaron, superpuestos.
class _Pila extends StatelessWidget {
  const _Pila({required this.autores});

  final List<({int id, String nombre})> autores;

  @override
  Widget build(BuildContext context) {
    final lista = autores.take(3).toList();
    return SizedBox(
      width: 19.0 + 12.0 * (lista.length - 1),
      height: 19,
      child: Stack(
        children: [
          for (var i = 0; i < lista.length; i++)
            Positioned(
              left: 12.0 * i,
              child: Container(
                width: 19,
                height: 19,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colorDeNombre(lista[i].id, lista[i].nombre),
                  border: Border.all(color: pal.tarjeta, width: 1.5),
                ),
                child: Text(inicialesDe(lista[i].nombre).characters.first,
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una foto de la web (los productos, la visita, la observación): con un hueco gris mientras baja y, si no llega
/// (sin red, el anti-bots), [respaldo] o un icono, nunca el error de Flutter.
class FotoDeRed extends StatelessWidget {
  const FotoDeRed(this.url, {super.key, this.alto, this.ancho, this.fit = BoxFit.cover, this.cabeceras, this.respaldo});

  final String url;
  final double? alto;
  final double? ancho;
  final BoxFit fit;
  final Map<String, String>? cabeceras;
  final Widget? respaldo;

  @override
  Widget build(BuildContext context) {
    final hueco = respaldo ??
        Container(
          height: alto,
          width: ancho,
          color: pal.claro(Color(0xFFE2E8F0)),
          alignment: Alignment.center,
          child: Icon(Icons.image_not_supported_outlined, color: pal.gris2, size: 22),
        );
    if (url.isEmpty) return hueco;
    return Image.network(
      url,
      height: alto,
      width: ancho,
      fit: fit,
      headers: cabeceras,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sincronica) => frame == null && !sincronica
          ? Container(height: alto, width: ancho, color: pal.claro(Color(0xFFE2E8F0)))
          : child,
      errorBuilder: (context, error, pila) => hueco,
    );
  }
}

/// La ventana de una ficha mientras carga, o el error con «Reintentar».
class CargandoFicha extends StatelessWidget {
  const CargandoFicha({super.key, this.error, this.alReintentar});

  final String? error;
  final VoidCallback? alReintentar;

  @override
  Widget build(BuildContext context) {
    if (error == null) {
      return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('⚠️', style: TextStyle(fontSize: 30)),
            const SizedBox(height: 8),
            Text(error!, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)), fontSize: 14, height: 1.4)),
            if (alReintentar != null) ...[
              const SizedBox(height: 14),
              OutlinedButton(onPressed: alReintentar, child: const Text('Reintentar')),
            ],
          ],
        ),
      ),
    );
  }
}

/// Banner compacto cuando los datos mostrados vienen de la caché offline del teléfono.
class BannerDatosOffline extends StatelessWidget {
  const BannerDatosOffline({
    super.key,
    this.guardadoEn = '',
    this.soloResumen = false,
    this.alReintentar,
    this.margen = const EdgeInsets.only(bottom: 10),
  });

  final String guardadoEn;
  final bool soloResumen;
  final VoidCallback? alReintentar;
  final EdgeInsetsGeometry margen;

  static String _etiquetaFecha(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final ahora = DateTime.now();
    final diff = ahora.difference(dt);
    if (!diff.isNegative && diff.inMinutes < 1) return 'hace un momento';
    if (!diff.isNegative && diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
    final hh = '${dt.hour}'.padLeft(2, '0');
    final mm = '${dt.minute}'.padLeft(2, '0');
    if (dt.year == ahora.year && dt.month == ahora.month && dt.day == ahora.day) {
      return 'hoy $hh:$mm';
    }
    final dd = '${dt.day}'.padLeft(2, '0');
    final mo = '${dt.month}'.padLeft(2, '0');
    return '$dd/$mo $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final cuando = soloResumen ? '' : _etiquetaFecha(guardadoEn);
    final textoBase = soloResumen
        ? 'Sin conexión · mostrando el resumen guardado en el chat'
        : 'Sin conexión · mostrando últimos datos guardados${cuando.isEmpty ? '' : ' ($cuando)'}';
    return Container(
      margin: margen,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFFBEB)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 17, color: pal.oscuro(const Color(0xFFB45309))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              textoBase,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF92400E)), height: 1.3),
            ),
          ),
          if (alReintentar != null) ...[
            const SizedBox(width: 6),
            TextButton(
              onPressed: alReintentar,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text('Reintentar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB45309)))),
            ),
          ],
        ],
      ),
    );
  }
}

/// Decide si una fila clave-valor dentro de una ficha conviene apilarla en bloque
/// (etiqueta arriba, valor abajo a todo el ancho) en vez de 2 columnas, para evitar
/// etiquetas comprimidas en vertical o textos largos en una columna estrecha.
bool esDatoLargoFicha(String etiqueta, String valor, {int limiteValor = 34, int limiteTotal = 48}) {
  final e = etiqueta.trim();
  final v = valor.trim();
  return v.contains('\n') || v.length > limiteValor || (e.length + v.length) > limiteTotal;
}

/// Fila clave-valor adaptativa para fichas del chat (`.ccj-fila.ccj-dato` / `.ccj-bloque` de la web):
/// - Si el valor es corto: etiqueta protegida a la izquierda (máx. 44% del ancho) y valor a la derecha.
/// - Si el valor es largo o multilínea: etiqueta discreta arriba y valor abajo a todo el ancho.
class FilaDatoFicha extends StatelessWidget {
  const FilaDatoFicha({
    super.key,
    required this.etiqueta,
    required this.valorTexto,
    this.valorWidget,
    this.estiloEtiqueta,
    this.estiloValor,
    this.bordeSuperior = true,
    this.colorBorde,
    this.padding = const EdgeInsets.symmetric(vertical: 4),
    this.alinearValorIzquierdaEnFila = false,
    this.anchoFijoEtiqueta,
    this.limiteValor = 34,
    this.limiteTotal = 48,
  });

  final String etiqueta;
  final String valorTexto;

  /// Si el valor necesita formato compuesto (p. ej. `antes → después` tachado), se pasa ya armado.
  /// Cuando se apila en bloque, se alinea a la izquierda con `DefaultTextStyle.merge`.
  final Widget? valorWidget;
  final TextStyle? estiloEtiqueta;
  final TextStyle? estiloValor;
  final bool bordeSuperior;
  final Color? colorBorde;
  final EdgeInsets padding;
  final bool alinearValorIzquierdaEnFila;
  final double? anchoFijoEtiqueta;
  final int limiteValor;
  final int limiteTotal;

  @override
  Widget build(BuildContext context) {
    final esBloque = esDatoLargoFicha(etiqueta, valorTexto, limiteValor: limiteValor, limiteTotal: limiteTotal);
    final estiloEt = estiloEtiqueta ?? TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF64748B)), fontWeight: FontWeight.w600, height: 1.3);
    final estiloVal = estiloValor ??
        TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: pal.oscuro(const Color(0xFF1E293B)),
          height: 1.35,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final borde = bordeSuperior ? BoxDecoration(border: Border(top: BorderSide(color: colorBorde ?? pal.claro(const Color(0xFFEEF2F7))))) : null;

    if (esBloque) {
      return Container(
        padding: padding.add(const EdgeInsets.symmetric(vertical: 1)),
        decoration: borde,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (etiqueta.isNotEmpty)
              Text(
                etiqueta,
                style: estiloEt.copyWith(
                  fontSize: (estiloEt.fontSize ?? 12) - 1,
                  fontWeight: FontWeight.w700,
                  color: pal.oscuro(const Color(0xFF64748B)),
                  height: 1.25,
                ),
              ),
            if (etiqueta.isNotEmpty) const SizedBox(height: 2),
            valorWidget ?? Text(valorTexto, textAlign: TextAlign.left, style: estiloVal),
          ],
        ),
      );
    }

    return Container(
      padding: padding,
      decoration: borde,
      child: LayoutBuilder(
        builder: (context, caja) {
          final maxEt = (caja.maxWidth.isFinite ? caja.maxWidth * 0.44 : 130.0).clamp(60.0, 140.0);
          final Widget izq = anchoFijoEtiqueta != null
              ? SizedBox(width: anchoFijoEtiqueta!.clamp(56.0, maxEt), child: Text(etiqueta, style: estiloEt))
              : ConstrainedBox(constraints: BoxConstraints(maxWidth: maxEt), child: Text(etiqueta, style: estiloEt));
          final Widget der = valorWidget != null
              ? Align(
                  alignment: alinearValorIzquierdaEnFila ? Alignment.centerLeft : Alignment.centerRight,
                  child: valorWidget,
                )
              : Text(valorTexto, textAlign: alinearValorIzquierdaEnFila ? TextAlign.left : TextAlign.right, style: estiloVal);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              izq,
              const SizedBox(width: 10),
              Expanded(child: der),
            ],
          );
        },
      ),
    );
  }
}

/// Un aviso corto abajo, como los del chat.
void avisoCorto(BuildContext context, String texto, {bool mal = false}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto), backgroundColor: mal ? const Color(0xFF991B1B) : null));
}

/// Del mapa de la ficha, el texto ya sin espacios.
String txt(Map<String, dynamic> m, String k) => aTexto(m[k]).trim();
