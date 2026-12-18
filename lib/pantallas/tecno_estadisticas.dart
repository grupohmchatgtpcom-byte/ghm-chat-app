import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/tecno_ui.dart';

/// Estadísticas personalizadas individuales del vendedor TECNOGHM con comparativa y ranking propios.
class TecnoEstadisticasPantalla extends StatefulWidget {
  const TecnoEstadisticasPantalla({super.key, required this.api, this.hastaInicial = '', this.vendedorIdInicial});

  final Api api;
  final String hastaInicial;
  final int? vendedorIdInicial;

  @override
  State<TecnoEstadisticasPantalla> createState() => _TecnoEstadisticasPantallaState();
}

class _TecnoEstadisticasPantallaState extends State<TecnoEstadisticasPantalla> {
  String _modo = 'periodo_cierre';
  late String _hasta = widget.hastaInicial;
  late int? _vendedorId = widget.vendedorIdInicial;
  bool _cargando = true;
  String? _error;
  TecnoEstadisticasData? _datos;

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
      final r = await widget.api.get('/tecno/estadisticas', query: {
        'modo': _modo,
        if (_hasta.isNotEmpty) 'hasta': _hasta,
        if (_vendedorId != null) 'vendedor_id': '$_vendedorId',
      });
      if (!mounted) return;
      setState(() {
        _datos = TecnoEstadisticasData.fromJson(r);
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

  String _deltaTexto(dynamic val) {
    if (val == null) return '';
    final d = aNum(val);
    return '${d > 0 ? '+' : ''}${tecnoNum(d)}% vs ant.';
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final k = d?.kpis ?? const <String, dynamic>{};
    final dt = d?.deltas ?? const <String, dynamic>{};
    final periodos = d?.periodos ?? const <TecnoPeriodo>[];
    final serie = d?.serie ?? const <Map<String, dynamic>>[];
    final maxVenta = math.max(1.0, serie.fold<double>(0, (m, x) => math.max(m, aNum(x['ventas']))));

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        foregroundColor: pal.tinta,
        title: Text((_datos?.esAdmin ?? false) ? 'Informe Ejecutivo TECNOGHM' : 'Estadísticas TECNOGHM'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _cargando ? null : _cargar),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: pal.borde),
              ),
              child: Column(
                children: [
                  if ((d?.esAdmin ?? false) && (d?.vendedores.isNotEmpty ?? false)) ...[
                    DropdownButtonFormField<int?>(
                      initialValue: _vendedorId != null && d!.vendedores.any((v) => v.id == _vendedorId) ? _vendedorId : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Vendedor TECNOGHM', isDense: true),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('Todos los vendedores TECNOGHM')),
                        ...d!.vendedores.map((v) => DropdownMenuItem<int?>(value: v.id, child: Text(v.nombre, overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: (val) {
                        setState(() => _vendedorId = val);
                        _cargar();
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _modo,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Período', isDense: true),
                          items: const [
                            DropdownMenuItem(value: 'periodo_cierre', child: Text('Período 21–20')),
                            DropdownMenuItem(value: '7d', child: Text('Últimos 7 días')),
                            DropdownMenuItem(value: '30d', child: Text('Últimos 30 días')),
                            DropdownMenuItem(value: 'mes', child: Text('Mes actual')),
                            DropdownMenuItem(value: 'anio', child: Text('Año actual')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setState(() => _modo = v);
                            _cargar();
                          },
                        ),
                      ),
                      if (_modo == 'periodo_cierre' && periodos.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: periodos.any((p) => p.hasta == _hasta) ? _hasta : periodos.first.hasta,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Cierre', isDense: true),
                            items: periodos
                                .map((p) => DropdownMenuItem(value: p.hasta, child: Text(p.etiqueta, overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() => _hasta = v);
                              _cargar();
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (_cargando)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C))))))
            else ...[
              Row(
                children: [
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Ventas Netas',
                      valor: tecnoUsd(aNum(k['ventas_netas'])),
                      subtitulo: _deltaTexto(dt['ventas_pct']),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Comisión Ganada',
                      valor: tecnoUsd(aNum(k['comision_ganada'])),
                      colorValor: tecnoDorado,
                      subtitulo: _deltaTexto(dt['comision_pct']),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Cobrado (${tecnoNum(aNum(k['tasa_cobro']))}%)',
                      valor: tecnoUsd(aNum(k['cobrado'])),
                      colorValor: const Color(0xFF16A34A),
                      subtitulo: _deltaTexto(dt['cobrado_pct']),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Ticket Promedio',
                      valor: tecnoUsd(aNum(k['ticket_promedio'])),
                      subtitulo: '${aInt(k['facturas'])} fact. · ${aInt(k['clientes_unicos'])} clientes',
                    ),
                  ),
                ],
              ),
              if (d!.esAdmin && d.rankingVendedores.isNotEmpty) ...[
                const SizedBox(height: 12),
                _RankingBox(
                  titulo: 'Informe Comparativo por Vendedor',
                  items: d.rankingVendedores,
                  etiqueta: (m) {
                    final meta = aNum(m['meta_unidades']);
                    final unid = aNum(m['unidades']);
                    final cump = aNum(m['cumplimiento_pct']);
                    final metaTxt = meta > 0 ? ' · Meta ${tecnoNum(unid)}/${tecnoNum(meta)} (${tecnoNum(cump)}%)' : '';
                    return '${aTexto(m['vendedor'])} · ${aInt(m['facturas'])} fact. · Part ${tecnoNum(aNum(m['participacion_pct']))}% · Com ${tecnoUsd(aNum(m['comision_ganada']))}$metaTxt';
                  },
                  valor: (m) => tecnoUsd(aNum(m['ventas'])),
                ),
              ],
              if (d.insights.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...d.insights.map(
                  (ins) => Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: pal.borde),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(ins['titulo']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                        const SizedBox(height: 3),
                        Text(aTexto(ins['texto']), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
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
                    const Text('Evolución de Ventas', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 136,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: serie.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final pt = serie[i];
                          final v = aNum(pt['ventas']);
                          final frac = (v / maxVenta).clamp(0.03, 1.0);
                          return Tooltip(
                            message: '${aTexto(pt['etiqueta'])}: ${tecnoUsd(v)}',
                            child: SizedBox(
                              width: 34,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: Container(
                                        width: 24,
                                        height: 106 * frac,
                                        decoration: BoxDecoration(
                                          borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                          gradient: const LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [Color(0xFFFACC15), Color(0xFFB45309)],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(aTexto(pt['etiqueta']), style: TextStyle(fontSize: 10, color: pal.gris), overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _RankingBox(
                titulo: 'Mix por Lista de Precio',
                items: d.porTipoPrecio,
                etiqueta: (m) => '${aTexto(m['nombre'])} (${tecnoNum(aNum(m['porcentaje']))}%)',
                valor: (m) => tecnoUsd(aNum(m['ventas'])),
              ),
              const SizedBox(height: 10),
              _RankingBox(
                titulo: 'Top Productos Vendidos',
                items: d.topProductosVentas,
                etiqueta: (m) => '${aTexto(m['producto'])} · ${tecnoNum(aNum(m['unidades']))} u.',
                valor: (m) => tecnoUsd(aNum(m['ventas'])),
              ),
              const SizedBox(height: 10),
              _RankingBox(
                titulo: 'Top Productos por Comisión',
                items: d.topProductosComision,
                etiqueta: (m) => '${aTexto(m['producto'])} · ${tecnoNum(aNum(m['unidades']))} u.',
                valor: (m) => tecnoUsd(aNum(m['comision_ganada'])),
              ),
              const SizedBox(height: 10),
              _RankingBox(
                titulo: 'Mis Top Clientes',
                items: d.topClientes,
                etiqueta: (m) => '${aTexto(m['cliente'])} (${aInt(m['facturas'])} fact.)',
                valor: (m) => tecnoUsd(aNum(m['ventas'])),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RankingBox extends StatelessWidget {
  const _RankingBox({
    required this.titulo,
    required this.items,
    required this.etiqueta,
    required this.valor,
  });

  final String titulo;
  final List<Map<String, dynamic>> items;
  final String Function(Map<String, dynamic>) etiqueta;
  final String Function(Map<String, dynamic>) valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text('Sin registros en este período.', style: TextStyle(color: pal.gris))
          else
            ...items.map(
              (m) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text(etiqueta(m), style: const TextStyle(fontSize: 12.5))),
                    Text(valor(m), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
