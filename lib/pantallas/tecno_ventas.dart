import 'package:flutter/material.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/foto_producto.dart';
import '../ui/tecno_ui.dart';

/// Mis Ventas TECNOGHM: solo las ventas propias del vendedor autenticado.
class TecnoVentasPantalla extends StatefulWidget {
  const TecnoVentasPantalla({super.key, required this.api, this.hastaInicial = '', this.vendedorIdInicial});

  final Api api;
  final String hastaInicial;
  final int? vendedorIdInicial;

  @override
  State<TecnoVentasPantalla> createState() => _TecnoVentasPantallaState();
}

class _TecnoVentasPantallaState extends State<TecnoVentasPantalla> {
  final _busqueda = TextEditingController();
  String _modo = 'periodo_cierre';
  late String _hasta = widget.hastaInicial;
  late int? _vendedorId = widget.vendedorIdInicial;
  String _estado = '';
  bool _cargando = true;
  String? _error;
  TecnoVentasData? _datos;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final q = <String, String>{
        'modo': _modo,
        if (_hasta.isNotEmpty) 'hasta': _hasta,
        if (_vendedorId != null) 'vendedor_id': '$_vendedorId',
        if (_estado.isNotEmpty) 'estado': _estado,
        if (_busqueda.text.trim().isNotEmpty) 'q': _busqueda.text.trim(),
      };
      final r = await widget.api.get('/tecno/ventas', query: q);
      if (!mounted) return;
      setState(() {
        _datos = TecnoVentasData.fromJson(r);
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

  Future<void> _abrirFactura(TecnoVentaItem item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.superficie,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _HojaFacturaTecno(api: widget.api, item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _datos?.totales ?? const <String, dynamic>{};
    final periodos = _datos?.periodos ?? const <TecnoPeriodo>[];
    final facturas = _datos?.facturas ?? const <TecnoVentaItem>[];

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        foregroundColor: pal.tinta,
        title: Text((_datos?.esAdmin ?? false) ? 'Ventas TECNOGHM' : 'Mis Ventas TECNOGHM'),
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
                borderRadius: BorderRadius.circular(16),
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
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _modo,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Rango', isDense: true),
                          items: const [
                            DropdownMenuItem(value: 'periodo_cierre', child: Text('Período 21–20')),
                            DropdownMenuItem(value: 'hoy', child: Text('Hoy')),
                            DropdownMenuItem(value: '7d', child: Text('Últimos 7 días')),
                            DropdownMenuItem(value: '30d', child: Text('Últimos 30 días')),
                            DropdownMenuItem(value: 'mes', child: Text('Mes actual')),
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _busqueda,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _cargar(),
                          decoration: InputDecoration(
                            hintText: 'Factura, cliente, producto o SKU…',
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 20),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _cargando ? null : _cargar,
                        style: FilledButton.styleFrom(backgroundColor: tecnoAmarillo, foregroundColor: tecnoOscuro),
                        child: const Text('Buscar'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text('Todas (${aInt(t['facturas'])})'),
                        selected: _estado == '',
                        onSelected: (_) {
                          setState(() => _estado = '');
                          _cargar();
                        },
                      ),
                      ChoiceChip(
                        label: Text('Canceladas (${aInt(t['canceladas'])})'),
                        selected: _estado == 'cancelado',
                        onSelected: (_) {
                          setState(() => _estado = 'cancelado');
                          _cargar();
                        },
                      ),
                      ChoiceChip(
                        label: Text('Por cobrar (${aInt(t['pendientes_n'])})'),
                        selected: _estado == 'pendiente',
                        onSelected: (_) {
                          setState(() => _estado = 'pendiente');
                          _cargar();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!_cargando && _error == null) ...[
              Row(
                children: [
                  Expanded(child: TecnoKpiCard(titulo: 'Ventas Netas', valor: tecnoUsd(aNum(t['ventas_netas'])))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Mi Comisión',
                      valor: tecnoUsd(aNum(t['comision_ganada'])),
                      colorValor: tecnoDorado,
                      subtitulo: 'Pend: ${tecnoUsd(aNum(t['comision_pendiente']))}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Cobrado',
                      valor: tecnoUsd(aNum(t['cobrado'])),
                      colorValor: const Color(0xFF16A34A),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TecnoKpiCard(
                      titulo: 'Por Cobrar',
                      valor: tecnoUsd(aNum(t['por_cobrar'])),
                      colorValor: const Color(0xFFD97706),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (_cargando)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C))))))
            else if (facturas.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(child: Text('No tienes ventas con estos filtros.', style: TextStyle(color: pal.gris))),
              )
            else
              ...facturas.map(
                (f) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  color: pal.superficie,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: pal.borde)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(15),
                    onTap: () => _abrirFactura(f),
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Factura ${f.factura}',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: pal.tinta),
                                ),
                              ),
                              TecnoBadge(
                                texto: f.canceladoCompleto ? 'Cancelada' : 'Por cobrar',
                                fondo: f.canceladoCompleto ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                                colorTexto: f.canceladoCompleto ? const Color(0xFF166534) : const Color(0xFF92400E),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${f.cliente}${(_datos?.esAdmin ?? false) && f.vendedor.isNotEmpty ? ' · Vend: ${f.vendedor}' : ''} · ${f.fecha}',
                            style: TextStyle(fontSize: 12.5, color: pal.gris),
                          ),
                          if (f.productosResumen.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(f.productosResumen, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text('Total ${tecnoUsd(f.total)}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                              const SizedBox(width: 10),
                              Text('Com: ${tecnoUsd(f.comisionGanada)}', style: const TextStyle(fontWeight: FontWeight.w800, color: tecnoDorado)),
                              const Spacer(),
                              IconButton(
                                tooltip: 'PDF',
                                icon: const Icon(Icons.picture_as_pdf_outlined, color: tecnoDorado),
                                onPressed: () => descargarPdfTecno(
                                  context,
                                  api: widget.api,
                                  url: '$apiBase/tecno/ventas/${f.id}/pdf',
                                  nombreArchivo: 'Factura_${f.factura}_TECNOGHM.pdf',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HojaFacturaTecno extends StatefulWidget {
  const _HojaFacturaTecno({required this.api, required this.item});

  final Api api;
  final TecnoVentaItem item;

  @override
  State<_HojaFacturaTecno> createState() => _HojaFacturaTecnoState();
}

class _HojaFacturaTecnoState extends State<_HojaFacturaTecno> {
  TecnoFacturaDetalle? _detalle;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final r = await widget.api.get('/tecno/ventas/${widget.item.id}');
      if (!mounted) return;
      setState(() => _detalle = TecnoFacturaDetalle.fromJson(aMapa(r['factura'])));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _error = e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      minChildSize: 0.45,
      builder: (_, ctrl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Factura ${widget.item.factura}',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => descargarPdfTecno(
                    context,
                    api: widget.api,
                    url: '$apiBase/tecno/ventas/${widget.item.id}/pdf',
                    nombreArchivo: 'Factura_${widget.item.factura}_TECNOGHM.pdf',
                  ),
                  style: FilledButton.styleFrom(backgroundColor: tecnoAmarillo, foregroundColor: tecnoOscuro),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('PDF'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _detalle == null
                  ? (_error != null
                      ? Center(child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)))))
                      : const Center(child: CircularProgressIndicator()))
                  : ListView(
                      controller: ctrl,
                      children: [
                        Text('${_detalle!.cliente} · ${_detalle!.fecha}', style: TextStyle(color: pal.gris)),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(child: TecnoKpiCard(titulo: 'Total', valor: tecnoUsd(_detalle!.total))),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TecnoKpiCard(
                                titulo: 'Mi Comisión',
                                valor: tecnoUsd(_detalle!.comisionGanada),
                                colorValor: tecnoDorado,
                                subtitulo: 'Pend: ${tecnoUsd(_detalle!.comisionPendiente)}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text('Productos (${_detalle!.lineas.length})', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                        const SizedBox(height: 8),
                        ..._detalle!.lineas.map(
                          (ln) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: FotoProducto(ln.imagen ?? '', lado: 44, nombre: ln.producto, cabeceras: widget.api.cabeceras),
                            title: Text(ln.producto, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                            subtitle: Text('${tecnoNum(ln.cantidad)} × ${tecnoUsd(ln.precioUnitario)} (${ln.etiquetaPrecio})'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(tecnoUsd(ln.subtotal), style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text('Com ${tecnoUsd(ln.comisionGanada)}', style: const TextStyle(fontSize: 11.5, color: tecnoDorado, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        ),
                        if (_detalle!.pagos.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text('Pagos (${_detalle!.pagos.length})', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                          const SizedBox(height: 6),
                          ..._detalle!.pagos.map(
                            (p) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text('${p.metodo}${p.esVuelto ? ' (Vuelto)' : ''}'),
                              subtitle: Text(p.fecha),
                              trailing: Text(tecnoUsd(p.monto), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
