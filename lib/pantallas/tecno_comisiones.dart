import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/tecno_ui.dart';

/// Mis Comisiones TECNOGHM: resumen 21-20, detalle por venta y por producto.
class TecnoComisionesPantalla extends StatefulWidget {
  const TecnoComisionesPantalla({super.key, required this.api, this.hastaInicial = '', this.vendedorIdInicial});

  final Api api;
  final String hastaInicial;
  final int? vendedorIdInicial;

  @override
  State<TecnoComisionesPantalla> createState() => _TecnoComisionesPantallaState();
}

class _TecnoComisionesPantallaState extends State<TecnoComisionesPantalla> {
  late String _hasta = widget.hastaInicial;
  late int? _vendedorId = widget.vendedorIdInicial;
  int _tab = 0; // 0: Resumen, 1: Por Venta, 2: Por Producto, 3: Por Vendedor (Admin)
  bool _cargando = true;
  String? _error;
  TecnoComisionesData? _datos;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await widget.api.get('/tecno/comisiones', query: {
        if (_hasta.isNotEmpty) 'hasta': _hasta,
        if (_vendedorId != null) 'vendedor_id': '$_vendedorId',
      });
      if (!mounted) return;
      setState(() {
        _datos = TecnoComisionesData.fromJson(r);
        if (_hasta.isEmpty && _datos!.periodo.hasta.isNotEmpty) {
          _hasta = _datos!.periodo.hasta;
        }
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final periodos = _datos?.periodos ?? const <TecnoPeriodo>[];
    final res = _datos?.resumen ?? const <String, dynamic>{};

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        foregroundColor: pal.tinta,
        title: Text((_datos?.esAdmin ?? false) ? 'Comisiones TECNOGHM' : 'Mis Comisiones TECNOGHM'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _cargando ? null : _cargar),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            if (periodos.isNotEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.superficie,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: pal.borde),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if ((_datos?.esAdmin ?? false) && (_datos?.vendedores.isNotEmpty ?? false)) ...[
                      DropdownButtonFormField<int?>(
                        initialValue: _vendedorId != null && _datos!.vendedores.any((v) => v.id == _vendedorId) ? _vendedorId : null,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Vendedor TECNOGHM', isDense: true),
                        items: [
                          const DropdownMenuItem<int?>(value: null, child: Text('Todos los vendedores TECNOGHM')),
                          ..._datos!.vendedores.map((v) => DropdownMenuItem<int?>(value: v.id, child: Text(v.nombre, overflow: TextOverflow.ellipsis))),
                        ],
                        onChanged: (val) {
                          setState(() => _vendedorId = val);
                          _cargar();
                        },
                      ),
                      const SizedBox(height: 10),
                    ],
                    DropdownButtonFormField<String>(
                      initialValue: periodos.any((p) => p.hasta == _hasta) ? _hasta : periodos.first.hasta,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Período de corte 21 → 20', isDense: true),
                      items: periodos
                          .map((p) => DropdownMenuItem(value: p.hasta, child: Text(p.etiqueta, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _hasta = v);
                        _cargar();
                      },
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<int>(
                      segments: [
                        const ButtonSegment(value: 0, label: Text('Resumen')),
                        if (_datos?.esAdmin ?? false)
                          ButtonSegment(value: 3, label: Text('Vend. (${_datos?.porVendedor.length ?? 0})')),
                        ButtonSegment(value: 1, label: Text('Venta (${_datos?.porVenta.length ?? 0})')),
                        ButtonSegment(value: 2, label: Text('Prod. (${_datos?.porProducto.length ?? 0})')),
                      ],
                      selected: {_tab == 3 && !(_datos?.esAdmin ?? false) ? 0 : _tab},
                      onSelectionChanged: (v) => setState(() => _tab = v.first),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            if (_cargando)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C))))))
            else if (_tab == 3 && (_datos?.esAdmin ?? false))
              ..._buildPorVendedor()
            else if (_tab == 0)
              ..._buildResumen(res)
            else if (_tab == 1)
              ..._buildPorVenta()
            else
              ..._buildPorProducto(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildResumen(Map<String, dynamic> r) {
    final retPct = aNum(r['retencion_pct']);
    final otrosDesc = aNum(r['descuento_asistencia']) + aNum(r['descuento_deuda']);
    return [
      Row(
        children: [
          Expanded(
            child: TecnoKpiCard(
              titulo: 'Comisión Ganada',
              valor: tecnoUsd(aNum(r['comision_ganada'])),
              colorValor: tecnoDorado,
              subtitulo: '${tecnoNum(aNum(r['unidades_con_comision']))} und.',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TecnoKpiCard(
              titulo: 'Pend. por Cobrar',
              valor: tecnoUsd(aNum(r['comision_pendiente'])),
              colorValor: const Color(0xFFD97706),
              subtitulo: '${aInt(r['facturas_pendientes'])} fact. pendientes',
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: TecnoKpiCard(
              titulo: 'Retención (${tecnoNum(retPct)}%)',
              valor: '-${tecnoUsd(aNum(r['retencion']))}',
              colorValor: const Color(0xFFDC2626),
              subtitulo: 'Otros desc: -${tecnoUsd(otrosDesc)}',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TecnoKpiCard(
              titulo: 'Neto a Pagar',
              valor: tecnoUsd(aNum(r['pagar'])),
              colorValor: const Color(0xFF16A34A),
              subtitulo: aTexto(r['estado']) == 'pagado' ? 'Pagado' : 'Pendiente de pago',
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.superficie,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: pal.borde),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Desglose por Lista de Precio', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: pal.tinta)),
            const SizedBox(height: 10),
            if (_datos!.porPrecio.isEmpty)
              Text('Sin líneas comisionables en este período.', style: TextStyle(color: pal.gris))
            else
              ..._datos!.porPrecio.map(
                (pp) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              aTexto(pp['tipo']).isNotEmpty ? aTexto(pp['tipo']) : aTexto(pp['nombre']),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Ventas ${tecnoUsd(aNum(pp['ventas']))} · Cobranza ${tecnoUsd(pp['cobranza'] != null ? aNum(pp['cobranza']) : aNum(pp['ventas']))}',
                              style: TextStyle(fontSize: 12, color: pal.gris),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        tecnoUsd(pp['comision'] != null ? aNum(pp['comision']) : aNum(pp['comision_ganada'])),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: tecnoDorado),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildPorVenta() {
    final ventas = _datos?.porVenta ?? const <Map<String, dynamic>>[];
    if (ventas.isEmpty) {
      return [Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Sin ventas en el período.', style: TextStyle(color: pal.gris))))];
    }
    return ventas.map((fv) {
      final canc = aBool(fv['cancelado_completo']);
      final lineas = aListaDeMapas(fv['lineas']);
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        color: pal.superficie,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: pal.borde)),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Factura ${aTexto(fv['factura'])} · ${aTexto(fv['fecha'])}', style: const TextStyle(fontWeight: FontWeight.w800))),
                  TecnoBadge(
                    texto: canc ? 'Cancelada' : 'Pendiente',
                    fondo: canc ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                    colorTexto: canc ? const Color(0xFF166534) : const Color(0xFF92400E),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${aTexto(fv['cliente'])}${(_datos?.esAdmin ?? false) && aTexto(fv['vendedor']).isNotEmpty ? ' · Vend: ${aTexto(fv['vendedor'])}' : ''} · Total ${tecnoUsd(aNum(fv['total']))}',
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
              const SizedBox(height: 4),
              Text(
                'Comisión ganada: ${tecnoUsd(aNum(fv['comision_ganada']))}${aNum(fv['comision_pendiente']) > 0.005 ? ' (Pend: ${tecnoUsd(aNum(fv['comision_pendiente']))})' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: tecnoDorado),
              ),
              if (lineas.isNotEmpty) ...[
                const Divider(height: 14),
                ...lineas.map(
                  (ln) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${tecnoNum(aNum(ln['cantidad']))}× ${aTexto(ln['producto'])} (${aTexto(ln['etiqueta_precio'])})',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          '${tecnoUsd(aNum(ln['comision_ganada']))} / ${tecnoUsd(aNum(ln['comision_potencial']))}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tecnoDorado),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildPorVendedor() {
    final vends = _datos?.porVendedor ?? const <Map<String, dynamic>>[];
    if (vends.isEmpty) {
      return [Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Sin vendedores TECNOGHM en este período.', style: TextStyle(color: pal.gris))))];
    }
    return vends.map((pv) {
      final uid = aInt(pv['vendedor_id']);
      final meta = aNum(pv['meta_unidades']);
      final unid = aNum(pv['unidades_con_comision']);
      final cump = aNum(pv['cumplimiento_pct']);
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        color: pal.superficie,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: pal.borde)),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(aTexto(pv['vendedor']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                  TecnoBadge(
                    texto: 'A pagar: ${tecnoUsd(aNum(pv['pagar']))}',
                    fondo: tecnoDoradoSuave,
                    colorTexto: tecnoDoradoTexto,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Ventas ${tecnoUsd(aNum(pv['total_ventas']))} · Cobrado ${tecnoUsd(aNum(pv['total_cobrado']))} (${tecnoNum(aNum(pv['tasa_cobro']))}%)',
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
              const SizedBox(height: 3),
              Text(
                'Ganada: ${tecnoUsd(aNum(pv['comision_ganada']))} · Pend: ${tecnoUsd(aNum(pv['comision_pendiente']))} · Ret: -${tecnoUsd(aNum(pv['retencion']))}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tecnoDorado),
              ),
              if (meta > 0) ...[
                const SizedBox(height: 3),
                Text('Meta: ${tecnoNum(unid)}/${tecnoNum(meta)} und. (${tecnoNum(cump)}%)', style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () {
                    setState(() {
                      _vendedorId = uid;
                      _tab = 0;
                    });
                    _cargar();
                  },
                  child: const Text('Ver solo este vendedor'),
                ),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _buildPorProducto() {
    final prods = _datos?.porProducto ?? const <TecnoComisionProducto>[];
    if (prods.isEmpty) {
      return [Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Sin productos vendidos en este período.', style: TextStyle(color: pal.gris))))];
    }
    return prods.map((p) {
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        color: pal.superficie,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: pal.borde)),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(p.producto, style: const TextStyle(fontWeight: FontWeight.w800))),
                  TecnoBadge(texto: '${tecnoNum(p.unidades)} und.', fondo: tecnoDoradoSuave, colorTexto: tecnoDoradoTexto),
                ],
              ),
              if (p.sku.isNotEmpty) Text('SKU: ${p.sku}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Vendido: ${tecnoUsd(p.montoVendido)}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  Text('Ganada: ${tecnoUsd(p.comisionGanada)}', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                ],
              ),
              if (p.preciosUsados.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: p.preciosUsados
                      .map((pu) => TecnoBadge(
                            texto: '${aTexto(pu['etiqueta'])}: ${tecnoUsd(aNum(pu['comision_unitaria']))}/u',
                            fondo: const Color(0xFFF1F5F9),
                            colorTexto: const Color(0xFF334155),
                          ))
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      );
    }).toList();
  }
}
