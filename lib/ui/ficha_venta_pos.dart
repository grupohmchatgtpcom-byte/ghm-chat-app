import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/devolucion_factura.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Tarjeta de Factura POS automática en los grupos de Facturación de tiendas (`entidad_tipo = 'venta_pos'`).
class TarjetaVentaPos extends StatelessWidget {
  const TarjetaVentaPos({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  static const _tonoCashea = Tono(Color(0xFFEDE9FE), Color(0xFF6D28D9), Color(0xFFC4B5FD));

  Tono _tonoEstado(Map<String, dynamic> s) {
    if (aBool(s['es_cashea'])) return _tonoCashea;
    final st = txt(s, 'estado_pago').toLowerCase();
    final estado = txt(s, 'estado').toUpperCase();
    if (st == 'paid' || estado == 'PAGADA') return tonoVerde;
    if (st == 'partial' || estado == 'PARCIAL') return tonoAmbar;
    return tonoAzul;
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['transaction_id']);
    final folio = txt(s, 'folio').isEmpty ? '#$id' : txt(s, 'folio');
    final estadoLabel = txt(s, 'estado_label').isEmpty ? 'Facturada' : txt(s, 'estado_label');
    final items = aListaDeMapas(s['items']);
    final totalItems = aInt(s['items_count']) > 0 ? aInt(s['items_count']) : items.length;
    final preview = items.take(3).toList();
    final pagos = aListaDeMapas(s['pagos']);
    final totalBs = aNum(s['total_bs']);
    final tasa = aNum(s['tasa']);
    final descuento = aNum(s['descuento']);
    final devolvible = s['devolvible'] != false && id > 0;
    final totalGastado = aNum(s['cliente_total_gastado']);
    final comprasCount = aInt(s['cliente_compras_count']);

    return CajaFicha(
      key: ValueKey('ficha_venta_pos_$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '🧾',
            titulo: 'Factura POS',
            color: const Color(0xFFB45309),
            sello: aBool(s['es_cashea']) ? _SelloCashea(estadoLabel) : Sello(estadoLabel, _tonoEstado(s)),
          ),
          Text(
            folio,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.texto, letterSpacing: -0.2),
          ),
          const SizedBox(height: 3),
          Text(
            '🏢 ${txt(s, 'cliente').isEmpty ? 'Cliente' : txt(s, 'cliente')}'
            '${txt(s, 'cliente_doc').isNotEmpty ? ' · ${txt(s, 'cliente_doc')}' : ''}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.texto),
          ),
          if (txt(s, 'cliente_tel').isNotEmpty || totalGastado > 0) ...[
            const SizedBox(height: 3),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (txt(s, 'cliente_tel').isNotEmpty)
                  Text('📞 ${txt(s, 'cliente_tel')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                if (totalGastado > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFE0F2FE)),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '💰 Gastado: ${usd(totalGastado)}${comprasCount > 0 ? ' · $comprasCount' : ''}',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF0369A1))),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 5),
          Wrap(
            spacing: 10,
            runSpacing: 3,
            children: [
              if (txt(s, 'tienda').isNotEmpty) Text('📍 ${txt(s, 'tienda')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
              if (txt(s, 'cajero').isNotEmpty) Text('👤 ${txt(s, 'cajero')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
              if (txt(s, 'fecha').isNotEmpty) Text('📅 ${txt(s, 'fecha')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: pal.superficie,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: pal.borde),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const MiniEtiqueta('Total facturado'),
                      const SizedBox(height: 2),
                      Text(usd(s['total']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.texto)),
                      if (totalBs > 0)
                        Text(
                          '${bolivares(totalBs)}${tasa > 0 ? ' · Tasa ${formatoMonto(tasa)}' : ''}',
                          style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const MiniEtiqueta('Productos'),
                    const SizedBox(height: 2),
                    Text(
                      '$totalItems ${totalItems == 1 ? 'ítem' : 'ítems'}',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.texto),
                    ),
                    if (descuento > 0) Text('Desc: -${usd(descuento)}', style: TextStyle(fontSize: 11, color: pal.gris)),
                  ],
                ),
              ],
            ),
          ),
          if (aBool(s['es_cashea'])) ...[
            const SizedBox(height: 8),
            _BloqueCashea(s: s),
          ],
          if (pagos.isNotEmpty) ...[
            const SizedBox(height: 7),
            _ListaPagosPos(s: s, pagos: pagos),
          ],
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.only(top: 7),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final it in preview)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        children: [
                          _miniFoto(txt(it, 'imagen'), 36),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              txt(it, 'nombre').isEmpty ? 'Producto' : txt(it, 'nombre'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.texto),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${cantidad(it['cantidad'])} × ${usd(it['precio'])}',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.texto),
                          ),
                        ],
                      ),
                    ),
                  if (totalItems > preview.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '+${totalItems - preview.length} producto(s) más',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: pal.gris),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _abrirDetalle(context, id, folio, estadoLabel, _tonoEstado(s), s, items, pagos, devolvible),
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('Ver factura completa'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFB45309),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
              if (devolvible) ...[
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: () => abrirDevolucionFactura(context, api: c.api, facturaInicialId: id),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFBE123C),
                    side: const BorderSide(color: Color(0xFFFECDD3)),
                    backgroundColor: const Color(0xFFFFF1F2),
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('↩️ Devolver'),
                ),
              ],
              if (comentar is! SizedBox) ...[
                const SizedBox(width: 6),
                comentar,
              ],
            ],
          ),
        ],
      ),
    );
  }

  void _abrirDetalle(
    BuildContext context,
    int id,
    String folio,
    String estadoLabel,
    Tono tono,
    Map<String, dynamic> s,
    List<Map<String, dynamic>> items,
    List<Map<String, dynamic>> pagos,
    bool devolvible,
  ) {
    final totalBs = aNum(s['total_bs']);
    final descuento = aNum(s['descuento']);
    final impuesto = aNum(s['impuesto']);
    final nota = txt(s, 'nota');
    final neg = txt(s, 'negociacion');
    final totalGastado = aNum(s['cliente_total_gastado']);
    final comprasCount = aInt(s['cliente_compras_count']);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.fondo,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('🧾 Factura $folio', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.texto)),
                      if (txt(s, 'tienda').isNotEmpty || txt(s, 'fecha').isNotEmpty)
                        Text(
                          [if (txt(s, 'tienda').isNotEmpty) txt(s, 'tienda'), if (txt(s, 'fecha').isNotEmpty) txt(s, 'fecha')].join(' · '),
                          style: TextStyle(fontSize: 12, color: pal.gris),
                        ),
                    ],
                  ),
                ),
                aBool(s['es_cashea']) ? _SelloCashea(estadoLabel, grande: true) : Sello(estadoLabel, tono, grande: true),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🏢 ${txt(s, 'cliente').isEmpty ? 'Cliente' : txt(s, 'cliente')}'
                    '${txt(s, 'cliente_doc').isNotEmpty ? ' (${txt(s, 'cliente_doc')})' : ''}',
                    style: TextStyle(fontWeight: FontWeight.w700, color: pal.texto),
                  ),
                  if (txt(s, 'cliente_tel').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('📞 ${txt(s, 'cliente_tel')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ),
                  if (txt(s, 'cliente_dir').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('📌 ${txt(s, 'cliente_dir')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ),
                  if (totalGastado > 0 || comprasCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '💰 Total gastado histórico: ${usd(totalGastado)}${comprasCount > 0 ? ' · $comprasCount compra(s)' : ''}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF0369A1))),
                      ),
                    ),
                  if (txt(s, 'cajero').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('👤 Facturó: ${txt(s, 'cajero')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ),
                  if (neg.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text('🤝 Negociación: $neg', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const MiniEtiqueta('Productos'),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: pal.rayaSuave))),
                      child: Row(
                        children: [
                          _miniFoto(txt(items[i], 'imagen'), 46),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(txt(items[i], 'nombre'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: pal.texto)),
                                if (txt(items[i], 'sku').isNotEmpty)
                                  Text(txt(items[i], 'sku'), style: TextStyle(fontSize: 11, color: pal.gris)),
                                if (aNum(items[i]['descuento_linea']) > 0)
                                  Text(
                                    'Desc. línea: ${txt(items[i], 'descuento_linea_tipo') == 'percentage' ? '${cantidad(items[i]['descuento_linea'])}%' : usd(items[i]['descuento_linea'])}',
                                    style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFFB45309))),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('${cantidad(items[i]['cantidad'])} × ${usd(items[i]['precio'])}',
                                  style: TextStyle(fontSize: 11.5, color: pal.gris)),
                              Text(usd(items[i]['subtotal']),
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.texto)),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
              child: Column(
                children: [
                  if (descuento > 0)
                    _filaTotal('Descuento', '-${usd(descuento)}'),
                  if (impuesto > 0)
                    _filaTotal('Impuesto', usd(impuesto)),
                  _filaTotal('Total', usd(s['total']), grande: true),
                  if (totalBs > 0)
                    _filaTotal('Equivalente Bs', bolivares(totalBs)),
                ],
              ),
            ),
            if (aBool(s['es_cashea'])) ...[
              const SizedBox(height: 12),
              _BloqueCashea(s: s),
            ],
            if (pagos.isNotEmpty) ...[
              const SizedBox(height: 12),
              const MiniEtiqueta('Pagos registrados'),
              const SizedBox(height: 6),
              _ListaPagosPos(s: s, pagos: pagos, amplio: true),
            ],
            if (nota.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
                ),
                child: Text('📝 $nota', style: TextStyle(fontSize: 12.5, color: pal.texto)),
              ),
            ],
            if (devolvible) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  abrirDevolucionFactura(context, api: c.api, facturaInicialId: id);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFBE123C),
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.assignment_return_outlined, size: 18),
                label: const Text('↩️ Devolver esta factura', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _miniFoto(String imgRelativa, double lado) {
    final url = imgRelativa.trim().isEmpty ? '' : urlDelSitio(imgRelativa.trim());
    if (url.isEmpty) {
      return Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(
          color: pal.superficie,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: pal.borde),
        ),
        child: Icon(Icons.inventory_2_outlined, size: lado * 0.48, color: pal.gris),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: FotoDeRed(url, ancho: lado, alto: lado, fit: BoxFit.cover),
    );
  }

  Widget _filaTotal(String label, String valor, {bool grande = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: grande ? 14.5 : 12.5, fontWeight: grande ? FontWeight.w800 : FontWeight.w600, color: pal.texto)),
          Text(
            valor,
            style: TextStyle(
              fontSize: grande ? 15.5 : 12.5,
              fontWeight: grande ? FontWeight.w800 : FontWeight.w700,
              color: pal.texto,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

Map<String, dynamic> _casheaDatos(Map<String, dynamic> s) {
  final raw = s['cashea'];
  if (raw is Map && raw.isNotEmpty) return aMapa(raw);
  final pagos = aListaDeMapas(s['pagos']);
  var fin = 0.0;
  var ini = 0.0;
  var orden = '';
  for (final p in pagos) {
    final esC = aBool(p['es_cashea']) || txt(p, 'metodo') == 'cashea' || txt(p, 'etiqueta').toLowerCase().contains('cashea');
    if (esC) {
      fin += aNum(p['monto']);
      if (orden.isEmpty && txt(p, 'referencia').isNotEmpty) orden = txt(p, 'referencia');
    } else {
      ini += aNum(p['monto']);
    }
  }
  final total = aNum(s['total']) > 0 ? aNum(s['total']) : (fin + ini);
  final finPct = total > 0 ? ((fin / total) * 100).round() : 60;
  return {
    'inicial_monto': ini,
    'inicial_pct': (100 - finPct).clamp(0, 100),
    'financiado_monto': fin,
    'financiado_pct': finPct.clamp(0, 100),
    'orden': orden,
  };
}

class _MarcaCashea extends StatelessWidget {
  const _MarcaCashea({this.lado = 18});

  final double lado;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFFFE600),
        borderRadius: BorderRadius.circular(lado * 0.28),
        border: Border.all(color: const Color(0xFFEAB308), width: 1),
      ),
      child: Text(
        'C',
        style: TextStyle(
          fontSize: lado * 0.64,
          fontWeight: FontWeight.w900,
          height: 1,
          color: const Color(0xFF111827),
        ),
      ),
    );
  }
}

class _SelloCashea extends StatelessWidget {
  const _SelloCashea(this.label, {this.grande = false});

  final String label;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: grande ? 9 : 7, vertical: grande ? 4 : 3),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFEAB308)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MarcaCashea(lado: grande ? 16 : 14),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: grande ? 12 : 10.5,
              fontWeight: FontWeight.w800,
              color: const Color(0xFFFFE600),
            ),
          ),
        ],
      ),
    );
  }
}

class _BloqueCashea extends StatelessWidget {
  const _BloqueCashea({required this.s});

  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final c = _casheaDatos(s);
    final iniPct = aInt(c['inicial_pct']);
    final finPct = aInt(c['financiado_pct']);
    final orden = txt(c, 'orden');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEFCE8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE047)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _MarcaCashea(lado: 18),
              const SizedBox(width: 6),
              const Text(
                'Pago con Cashea',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF111827)),
              ),
              const Spacer(),
              if (orden.isNotEmpty) _RefPill('Orden $orden'),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 6,
              child: Row(
                children: [
                  if (iniPct > 0) Expanded(flex: iniPct, child: Container(color: const Color(0xFF059669))),
                  if (iniPct > 0 && finPct > 0) const SizedBox(width: 2),
                  if (finPct > 0) Expanded(flex: finPct, child: Container(color: const Color(0xFFFACC15))),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Inicial pagada ($iniPct%)',
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF065F46)),
                    ),
                    Text(
                      usd(c['inicial_monto']),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Asume Cashea ($finPct%)',
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF854D0E)),
                    ),
                    Text(
                      usd(c['financiado_monto']),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ListaPagosPos extends StatelessWidget {
  const _ListaPagosPos({required this.s, required this.pagos, this.amplio = false});

  final Map<String, dynamic> s;
  final List<Map<String, dynamic>> pagos;
  final bool amplio;

  @override
  Widget build(BuildContext context) {
    final esCasheaVenta = aBool(s['es_cashea']);
    final casheaInfo = esCasheaVenta ? _casheaDatos(s) : const <String, dynamic>{};
    final finPct = aInt(casheaInfo['financiado_pct']);

    return Column(
      children: [
        for (var i = 0; i < pagos.length; i++) _filaPago(pagos[i], esCasheaVenta, finPct, i == pagos.length - 1),
      ],
    );
  }

  Widget _filaPago(Map<String, dynamic> p, bool esCasheaVenta, int finPct, bool ultima) {
    final metodo = txt(p, 'metodo').toLowerCase();
    final etiqueta = txt(p, 'etiqueta').isEmpty ? txt(p, 'metodo') : txt(p, 'etiqueta');
    final nomLow = etiqueta.toLowerCase();
    final esC = aBool(p['es_cashea']) || metodo == 'cashea' || nomLow.contains('cashea');
    final ref = txt(p, 'referencia');
    final pv = txt(p, 'punto_venta');

    return Container(
      margin: EdgeInsets.only(bottom: ultima ? 0 : (amplio ? 6 : 5)),
      padding: EdgeInsets.symmetric(horizontal: amplio ? 11 : 9, vertical: amplio ? 8 : 6.5),
      decoration: BoxDecoration(
        color: esC ? const Color(0xFFFEFCE8) : (amplio ? pal.tarjeta : pal.superficie),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: esC ? const Color(0xFFFDE047) : pal.borde),
      ),
      child: Row(
        children: [
          if (esC)
            const _MarcaCashea(lado: 20)
          else
            SizedBox(
              width: 20,
              child: Text(_emojiPago(metodo, nomLow), textAlign: TextAlign.center, style: const TextStyle(fontSize: 14)),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 5,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(etiqueta, style: TextStyle(fontWeight: FontWeight.w700, fontSize: amplio ? 12.5 : 12, color: pal.texto)),
                    if (esCasheaVenta)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: esC ? const Color(0xFF111827) : const Color(0xFFD1FAE5),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          esC ? 'Asume ${finPct > 0 ? finPct : 60}%' : 'Inicial',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: esC ? const Color(0xFFFFE600) : const Color(0xFF065F46),
                          ),
                        ),
                      ),
                  ],
                ),
                if (ref.isNotEmpty || pv.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 5,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (ref.isNotEmpty) _RefPill('${esC ? 'Orden' : 'Ref'}: $ref'),
                      if (pv.isNotEmpty) Text(pv, style: TextStyle(fontSize: 10.5, color: pal.gris)),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                usd(p['monto']),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: amplio ? 13 : 12,
                  color: pal.texto,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (aNum(p['monto_bs']) > 0)
                Text(
                  bolivares(p['monto_bs']),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: pal.gris,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _emojiPago(String m, String nom) {
    if (m == 'card' || nom.contains('tarjeta') || nom.contains('punto')) return '💳';
    if (m == 'cash' || nom.contains('efectivo')) return '💵';
    if (nom.contains('zelle')) return '⚡';
    if (nom.contains('binance')) return '🟡';
    if (nom.contains('móvil') || nom.contains('movil')) return '📱';
    if (nom.contains('biopago')) return '🪪';
    if (m == 'bank_transfer' || nom.contains('transfer') || nom.contains('banesco') || nom.contains('bancamiga')) return '🏦';
    if (m == 'advance' || nom.contains('anticipo')) return '🎟️';
    return '💠';
  }
}

class _RefPill extends StatelessWidget {
  const _RefPill(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: pal.borde),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: pal.tinta2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
