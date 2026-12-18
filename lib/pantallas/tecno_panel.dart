import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/tecno_ui.dart';
import 'tecno_catalogo.dart';
import 'tecno_comisiones.dart';
import 'tecno_estadisticas.dart';
import 'tecno_ventas.dart';

/// Portada del Panel Exclusivo para Vendedores TECNOGHM en la app móvil.
class TecnoPanelPantalla extends StatefulWidget {
  const TecnoPanelPantalla({super.key, required this.api});

  final Api api;

  @override
  State<TecnoPanelPantalla> createState() => _TecnoPanelPantallaState();
}

class _TecnoPanelPantallaState extends State<TecnoPanelPantalla> {
  String _hasta = '';
  int? _vendedorId;
  bool _cargando = true;
  String? _error;
  TecnoResumen? _resumen;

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
      final r = await widget.api.get('/tecno/resumen', query: {
        if (_hasta.isNotEmpty) 'hasta': _hasta,
        if (_vendedorId != null) 'vendedor_id': '$_vendedorId',
      });
      if (!mounted) return;
      final res = TecnoResumen.fromJson(r);
      setState(() {
        _resumen = res;
        if (_hasta.isEmpty && res.periodo.hasta.isNotEmpty) {
          _hasta = res.periodo.hasta;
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

  void _abrir(Widget pagina) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => pagina));
  }

  @override
  Widget build(BuildContext context) {
    final res = _resumen;
    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        foregroundColor: pal.tinta,
        title: const Row(
          children: [
            Icon(Icons.bolt_rounded, color: tecnoAmarillo, size: 22),
            SizedBox(width: 6),
            Text('Panel TECNOGHM'),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _cargando ? null : _cargar),
        ],
      ),
      body: _cargando && res == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && res == null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C))))))
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (res != null) ...[
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0x47D4AF37)),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [tecnoOscuro, Color(0xFF1C1917)],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  color: tecnoAmarillo.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: tecnoAmarillo.withValues(alpha: 0.45)),
                                ),
                                child: Text(
                                  res.esAdmin ? 'INFORME EJECUTIVO · ${res.vendedorRol.toUpperCase()}' : 'PORTAL EXCLUSIVO · ${res.vendedorRol.toUpperCase()}',
                                  style: const TextStyle(color: tecnoAmarillo, fontSize: 10.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Hola, ${res.vendedorNombre}',
                                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                res.esAdmin
                                    ? (_vendedorId == null ? 'Consolidado de todos los vendedores TECNOGHM' : 'Detalle individual filtrado por vendedor')
                                    : 'Solo ves tus propias ventas y comisiones',
                                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                              ),
                              if (res.esAdmin && res.vendedores.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                DropdownButtonFormField<int?>(
                                  initialValue: _vendedorId != null && res.vendedores.any((v) => v.id == _vendedorId) ? _vendedorId : null,
                                  isExpanded: true,
                                  dropdownColor: tecnoPizarra,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.08),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide.none),
                                  ),
                                  items: [
                                    const DropdownMenuItem<int?>(value: null, child: Text('Todos los vendedores TECNOGHM')),
                                    ...res.vendedores.map((v) => DropdownMenuItem<int?>(value: v.id, child: Text(v.nombre, overflow: TextOverflow.ellipsis))),
                                  ],
                                  onChanged: (val) {
                                    setState(() => _vendedorId = val);
                                    _cargar();
                                  },
                                ),
                              ],
                              if (res.periodos.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                DropdownButtonFormField<String>(
                                  initialValue: res.periodos.any((p) => p.hasta == _hasta) ? _hasta : res.periodos.first.hasta,
                                  isExpanded: true,
                                  dropdownColor: tecnoPizarra,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  decoration: InputDecoration(
                                    filled: true,
                                    fillColor: Colors.white.withValues(alpha: 0.08),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide.none),
                                  ),
                                  items: res.periodos
                                      .map((p) => DropdownMenuItem(value: p.hasta, child: Text(p.etiqueta, overflow: TextOverflow.ellipsis)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v == null) return;
                                    setState(() => _hasta = v);
                                    _cargar();
                                  },
                                ),
                              ],
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Expanded(child: _HeroMetrica(lbl: 'Mis Ventas Netas', val: tecnoUsd(res.ventasNetas), color: Colors.white)),
                                  const SizedBox(width: 10),
                                  Expanded(child: _HeroMetrica(lbl: 'Comisión Ganada', val: tecnoUsd(res.comisionGanada), color: tecnoAmarillo)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: _HeroMetrica(lbl: 'Neto a Pagar', val: tecnoUsd(res.pagar), color: const Color(0xFF4ADE80))),
                                  const SizedBox(width: 10),
                                  Expanded(child: _HeroMetrica(lbl: 'Por Cobrar', val: tecnoUsd(res.porCobrar), color: Colors.white70)),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (res.secciones.ventas)
                          _SeccionCard(
                            icono: Icons.receipt_long_rounded,
                            titulo: res.esAdmin ? 'Ventas TECNOGHM' : 'Mis Ventas TECNOGHM',
                            subtitulo: '${res.facturasTotal} facturas · Cobrado ${tecnoUsd(res.cobrado)}',
                            alTocar: () => _abrir(TecnoVentasPantalla(api: widget.api, hastaInicial: _hasta, vendedorIdInicial: _vendedorId)),
                          ),
                        if (res.secciones.comisiones)
                          _SeccionCard(
                            icono: Icons.workspace_premium_rounded,
                            titulo: res.esAdmin ? 'Comisiones 21–20 por Vendedor' : 'Mis Comisiones 21–20',
                            subtitulo: 'Ganada ${tecnoUsd(res.comisionGanada)} · Neto ${tecnoUsd(res.pagar)}',
                            alTocar: () => _abrir(TecnoComisionesPantalla(api: widget.api, hastaInicial: _hasta, vendedorIdInicial: _vendedorId)),
                          ),
                        if (res.secciones.catalogo)
                          _SeccionCard(
                            icono: Icons.inventory_2_rounded,
                            titulo: 'Catálogo TECNOGHM',
                            subtitulo: '${res.productosConStock} productos con stock · Modo cliente',
                            alTocar: () => _abrir(TecnoCatalogoPantalla(api: widget.api)),
                          ),
                        if (res.secciones.estadisticas)
                          _SeccionCard(
                            icono: Icons.bar_chart_rounded,
                            titulo: res.esAdmin ? 'Informe y Ranking de Equipo' : 'Estadísticas Personalizadas',
                            subtitulo: 'Comparativas, evolución, top productos y clientes',
                            alTocar: () => _abrir(TecnoEstadisticasPantalla(api: widget.api, hastaInicial: _hasta, vendedorIdInicial: _vendedorId)),
                          ),
                        if (res.esAdmin && res.porVendedor.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('Informe Agrupado por Vendedor', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: pal.tinta)),
                          const SizedBox(height: 8),
                          ...res.porVendedor.map((pv) {
                            final uid = aInt(pv['vendedor_id']);
                            final meta = aNum(pv['meta_unidades']);
                            final unid = aNum(pv['unidades_con_comision']);
                            final cump = aNum(pv['cumplimiento_pct']);
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: pal.superficie,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(aTexto(pv['vendedor']), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: pal.tinta)),
                                        ),
                                        TecnoBadge(
                                          texto: 'Neto ${tecnoUsd(aNum(pv['pagar']))}',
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
                                      'Comisión ${tecnoUsd(aNum(pv['comision_ganada']))} · ${aInt(pv['facturas_total'])} fact. · ${tecnoNum(unid)} u.${meta > 0 ? ' · Meta ${tecnoNum(meta)} u. (${tecnoNum(cump)}%)' : ''}',
                                      style: const TextStyle(fontSize: 12, color: tecnoDorado, fontWeight: FontWeight.w700),
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: () {
                                          setState(() => _vendedorId = uid);
                                          _cargar();
                                        },
                                        child: const Text('Ver detalle'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ],
                  ),
                ),
    );
  }
}

class _HeroMetrica extends StatelessWidget {
  const _HeroMetrica({required this.lbl, required this.val, required this.color});

  final String lbl;
  final String val;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(lbl, style: const TextStyle(color: Colors.white60, fontSize: 11)),
          const SizedBox(height: 3),
          Text(val, style: TextStyle(color: color, fontSize: 17, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _SeccionCard extends StatelessWidget {
  const _SeccionCard({
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.alTocar,
  });

  final IconData icono;
  final String titulo;
  final String subtitulo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: pal.superficie,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: pal.borde)),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: tecnoOscuro, borderRadius: BorderRadius.circular(12)),
          child: Icon(icono, color: tecnoAmarillo),
        ),
        title: Text(titulo, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
        subtitle: Text(subtitulo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: alTocar,
      ),
    );
  }
}
