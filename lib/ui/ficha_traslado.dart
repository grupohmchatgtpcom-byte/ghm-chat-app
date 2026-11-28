import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/proceso.dart' show abrirProcesoEn, enlaceDelProceso;
import '../pantallas/traslados_panel.dart' show TrasladoDetallePanelPantalla;
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;
import 'foto_producto.dart';
import 'galeria_soportes.dart';
import 'traslado_comun.dart';

// La ficha de una transferencia de stock en el chat (app 0.9.44, 19 nov 2026, contrato de «sistema normal»): sale por las
// Reglas de notificación, una por cada paso (solicitada, rechazada, autorizada, preparada, devuelta, verificada, en camino,
// no entregada, entregada), con el traslado como quedó (`AvisoTraslado::ficha`). Es el boleto del Proceso en pequeño, como
// `renderizarTarjetaTraslado` de la web: de dónde sale y a dónde llega, la línea de seis pasos, lo que sigue, el motivo si
// se torció, las fotos de lo que acaba de pasar, hasta cuatro productos, quién la pidió y su valor al P1. «Abrir en el
// Proceso» lleva a su paso con el filtro «Transferencias» y su número buscado; ahí se autoriza, se prepara, se verifica o se
// entrega. Tiene su hilo de comentarios (`avisos/hilos/traslado/{id}`).

/// La línea de pasos, si la ficha no la trae (`AvisoTraslado::PASOS`).
const pasosTraslado = ['Solicitada', 'Autorizada', 'Preparada', 'Verificada', 'En camino', 'Entregada'];

/// Lo que se cuenta en el recuadro ámbar según lo que pasó (`motivoDe` de la web).
const _motivoDe = {
  'rechazado': 'Motivo de Dirección',
  'problema_almacen': 'Problema en almacén',
  'devuelto': 'Lo que vio logística',
  'no_entregado': 'Por qué no se entregó',
};

class TarjetaTraslado extends StatelessWidget {
  const TarjetaTraslado({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['id']);
    final folio = txt(s, 'folio').isEmpty ? '#$id' : txt(s, 'folio');
    final lista = s['pasos'] is List ? (s['pasos'] as List).map(aTexto).where((x) => x.isNotEmpty).toList() : const <String>[];
    final pasos = lista.isEmpty ? pasosTraslado : lista;
    final enVivo = aBool(s['en_vivo']);
    final pasoCrudo = s.containsKey('paso_actual') ? aInt(s['paso_actual']) : aInt(s['paso']);
    final paso = pasoCrudo.clamp(0, pasos.length - 1);
    final alerta = s.containsKey('alerta_actual') && enVivo ? aBool(s['alerta_actual']) : aBool(s['alerta']);
    final color = pal.oscuro(aColor(s['color']) ?? cianTraslado);
    final chofer = txt(s, 'chofer');
    final motivo = txt(s, 'motivo');
    final productos = aListaDeMapas(s['productos']);
    final mas = aInt(s['mas']);
    final hist = aListaDeMapas(s['historial']);
    final fotos = [for (final u in (s['fotos'] is List ? s['fotos'] as List : const [])) if (aTexto(u).trim().isNotEmpty) aTexto(u)];
    final enlace = enlaceDelProceso(txt(s, 'proceso'));
    final etiqueta = TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: pal.gris);
    final estadoLabel = txt(s, 'etiqueta_actual').isNotEmpty ? txt(s, 'etiqueta_actual') : (txt(s, 'estado_label').isEmpty ? pasos[paso] : txt(s, 'estado_label'));
    final sigueTxt = txt(s, 'sigue_actual').isNotEmpty ? txt(s, 'sigue_actual') : txt(s, 'sigue');
    return Container(
      key: ValueKey('ficha_traslado_$id'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        // Lo que se torció (rechazada, devuelta, sin entregar) lleva el borde ámbar, como `.trf-alerta`.
        border: Border.all(color: alerta ? pal.claro(const Color(0xFFFCD34D)) : pal.borde, width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const ChipTraslado(),
              const Spacer(),
              Text(folio, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.2, fontFamily: 'monospace', color: pal.oscuro(const Color(0xFF475569)))),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Text(txt(s, 'emoji').isEmpty ? '🔁' : txt(s, 'emoji'), style: const TextStyle(fontSize: 15)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(txt(s, 'titulo').isEmpty ? 'Transferencia' : txt(s, 'titulo'),
                      key: const ValueKey('ficha_traslado_titulo'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: color)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Row(
              children: [
                Expanded(child: _Punta(etiqueta: 'SALE DE', nombre: txt(s, 'origen'), estilo: etiqueta)),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: FlechaTraslado(ancho: 34, alto: 20)),
                Expanded(child: _Punta(etiqueta: 'LLEGA A', nombre: txt(s, 'destino'), estilo: etiqueta, derecha: true)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 11),
            child: LineaDePasos(
              paso: paso + 1,
              denegado: alerta,
              etiquetas: pasos,
              colorActivo: cianTraslado,
              textoDenegado: estadoLabel,
              textoFin: 'Paso ${pasos.length} de ${pasos.length} · Entregada',
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(estadoLabel, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text('${paso + 1} de ${pasos.length}${chofer.isEmpty ? '' : ' · Chofer: $chofer'}',
                      textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: pal.oscuro(const Color(0xFF475569)))),
                ),
              ],
            ),
          ),
          if (sigueTxt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(sigueTxt,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(alerta ? const Color(0xFFB45309) : cianTraslado))),
            ),
          if (motivo.isNotEmpty)
            Container(
              key: const ValueKey('ficha_traslado_motivo'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFFFBEB)),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
              ),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${_motivoDe[txt(s, 'evento')] ?? 'Nota'}: ', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF78350F)))),
                  TextSpan(text: motivo),
                ]),
                style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
              ),
            ),
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: GaleriaSoportes(soportes: [for (final u in fotos) Soporte(imagen: NetworkImage(urlDelSitio(u)))], titulo: 'Transferencia $folio'),
            ),
          const Padding(padding: EdgeInsets.only(top: 12), child: RayaDiscontinua()),
          if (productos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Column(
                children: [
                  for (final l in productos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          FotoProducto(txt(l, 'imagen'), lado: 36, nombre: txt(l, 'producto')),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(txt(l, 'producto'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta)),
                                if (txt(l, 'sku').isNotEmpty || txt(l, 'entrada').isNotEmpty)
                                  Text(
                                    [if (txt(l, 'sku').isNotEmpty) txt(l, 'sku'), if (txt(l, 'entrada').isNotEmpty) '→ ${txt(l, 'entrada')}'].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 10.5, color: pal.gris),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${txt(l, 'cantidad')} ${txt(l, 'unidad')}'.trim(),
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado), fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (mas > 0) Text('y $mas producto${mas == 1 ? '' : 's'} más', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
          if (hist.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 9),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.borde),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('HISTORIAL DE AVANCE', style: etiqueta),
                  const SizedBox(height: 5),
                  for (final h in hist.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 18,
                            height: 18,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: aBool(h['alerta']) ? pal.claro(const Color(0xFFFEF3C7)) : pal.claro(const Color(0xFFCFFAFE)),
                            ),
                            child: Text('${aInt(h['num'])}',
                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: aBool(h['alerta']) ? const Color(0xFFB45309) : cianTraslado)),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${txt(h, 'etapa')}${txt(h, 'quien').isNotEmpty ? ' · ${txt(h, 'quien')}' : ''}${txt(h, 'cuando').isNotEmpty ? ' (${txt(h, 'cuando')})' : ''}',
                              style: TextStyle(fontSize: 11, color: pal.tinta2),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PIDIÓ', style: etiqueta),
                      Text(txt(s, 'solicitante').isEmpty ? '—' : txt(s, 'solicitante'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
                      if (txt(s, 'solicitado').isNotEmpty) Text(txt(s, 'solicitado'), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('VALOR AL P1', style: etiqueta),
                    Text(txt(s, 'total'),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.36, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
              ],
            ),
          ),
          if (txt(s, 'quien').isNotEmpty || txt(s, 'cuando').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text.rich(
                TextSpan(children: [
                  if (txt(s, 'quien').isNotEmpty) TextSpan(text: txt(s, 'quien'), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta2)),
                  if (txt(s, 'quien').isNotEmpty && txt(s, 'cuando').isNotEmpty) const TextSpan(text: ' · '),
                  TextSpan(text: txt(s, 'cuando')),
                ]),
                style: TextStyle(fontSize: 11.5, color: pal.gris),
              ),
            ),
          if (!c.enHilo) ...[
            BotonFicha(
              key: const ValueKey('ficha_traslado_panel'),
              texto: 'Ver y gestionar traslado',
              color: cianTraslado,
              alTocar: id <= 0 ? null : () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrasladoDetallePanelPantalla(api: c.api, id: id))),
            ),
            Row(
              children: [
                Expanded(
                  child: BotonFicha(
                    key: const ValueKey('ficha_traslado_proceso'),
                    texto: 'Abrir en el Proceso',
                    color: cianTraslado,
                    claro: true,
                    alTocar: enlace == null
                        ? null
                        : () => abrirProcesoEn(context, c.api, paso: enlace.paso, vista: enlace.vista, clase: enlace.clase, buscar: enlace.buscar),
                  ),
                ),
                if (txt(s, 'factura_url').isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: BotonFicha(
                      key: const ValueKey('ficha_traslado_factura'),
                      texto: 'Factura PDF',
                      color: cianTraslado,
                      claro: true,
                      alTocar: id <= 0 ? null : () => abrirFacturaTraslado(context, c.api, id: id, folio: folio),
                    ),
                  ),
                ],
              ],
            ),
          ],
          comentar,
        ],
      ),
    );
  }
}

/// «SALE DE · KIN-KIN MOTORS» o «LLEGA A · …», arriba la etiqueta y debajo el nombre.
class _Punta extends StatelessWidget {
  const _Punta({required this.etiqueta, required this.nombre, required this.estilo, this.derecha = false});

  final String etiqueta;
  final String nombre;
  final TextStyle estilo;
  final bool derecha;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: derecha ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: estilo),
        Text(
          nombre.isEmpty ? '—' : nombre,
          textAlign: derecha ? TextAlign.right : TextAlign.left,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.15, color: pal.tinta),
        ),
      ],
    );
  }
}
