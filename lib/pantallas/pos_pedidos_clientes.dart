import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';

const _tealPos = Color(0xFF0F766E);
const _tealClaro = Color(0xFFCCFBF1);

/// Abre la bandeja de «Pedidos de clientes (Revisión gratis)» filtrada estrictamente por la tienda activa del POS.
/// Devuelve un mensaje de confirmación si se montó un pedido en el POS, o null si solo se consultó/cerró.
Future<String?> abrirPedidosClientesPos(BuildContext context, {required PosEstado estado}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => PedidosClientesPosHoja(estado: estado),
  );
}

class PedidosClientesPosHoja extends StatefulWidget {
  const PedidosClientesPosHoja({super.key, required this.estado});

  final PosEstado estado;

  @override
  State<PedidosClientesPosHoja> createState() => _PedidosClientesPosHojaState();
}

class _PedidosClientesPosHojaState extends State<PedidosClientesPosHoja> {
  final _buscarCtrl = TextEditingController();
  Timer? _debounce;

  String _estadoTab = 'enviado';
  String _buscar = '';
  bool _cargando = true;
  String? _error;
  int _montandoId = 0;
  int _rechazandoId = 0;
  int _descargandoPdfId = 0;

  Map<String, int> _conteos = const {'enviado': 0, 'atendido': 0, 'rechazado': 0};
  List<Map<String, dynamic>> _pedidos = const [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    final loc = widget.estado.ubicacion;
    if (loc <= 0) {
      setState(() {
        _cargando = false;
        _pedidos = const [];
      });
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.estado.api.get(
        '/pos/pedidos-clientes',
        query: {
          'location_id': '$loc',
          'desde_pos': '1',
          'estado': _estadoTab,
          if (_buscar.trim().isNotEmpty) 'q': _buscar.trim(),
        },
      ));
      if (!mounted) return;
      final c = aMapa(r['conteos']);
      final pendientes = aInt(r['pendientes']);
      widget.estado.actualizarConteoPedidosClientes(pendientes);
      setState(() {
        _conteos = {
          'enviado': aInt(c['enviado']),
          'atendido': aInt(c['atendido']),
          'rechazado': aInt(c['rechazado']),
        };
        _pedidos = aListaDeMapas(r['pedidos']);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _montar(Map<String, dynamic> ped) async {
    if (_montandoId != 0) return;
    final id = aInt(ped['id']);
    final codigo = aTexto(ped['codigo']);
    final loc = widget.estado.ubicacion;
    setState(() => _montandoId = id);
    try {
      final r = exigirExito(await widget.estado.api.get(
        '/pos/pedidos-clientes/$id/montar-datos',
        query: {'location_id': '$loc'},
      ));
      final datos = aMapa(r['datos']);
      final res = widget.estado.montarPedidoCliente(datos);
      if (res.agregados == 0) {
        if (mounted) {
          setState(() => _montandoId = 0);
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Este pedido no tiene productos disponibles para montar.')));
        }
        return;
      }

      try {
        final mr = await widget.estado.api.post(
          '/pos/pedidos-clientes/$id/marcar-montado',
          {'location_id': '$loc'},
        );
        if (mr['ok'] == true) {
          widget.estado.actualizarConteoPedidosClientes(aInt(mr['pendientes']));
        }
      } catch (_) {}

      if (!mounted) return;
      final avisoCliente = res.clienteAsignado
          ? ''
          : ' (cliente ${aTexto(ped['cliente_nombre'])} sin ficha enlazada: búscalo por C.I.)';
      Navigator.of(context).pop('Pedido $codigo montado en el POS (${res.agregados} producto${res.agregados == 1 ? '' : 's'})$avisoCliente.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _montandoId = 0);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _rechazar(Map<String, dynamic> ped) async {
    if (_rechazandoId != 0) return;
    final id = aInt(ped['id']);
    final codigo = aTexto(ped['codigo']);
    var motivo = '';
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Rechazar pedido $codigo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Indica brevemente el motivo del rechazo (opcional):'),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('pos_pc_motivo_rechazo'),
              onChanged: (v) => motivo = v,
              maxLength: 200,
              decoration: const InputDecoration(
                hintText: 'Ej. Sin existencia o cliente canceló…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
            onPressed: () => Navigator.of(d).pop(true),
            child: const Text('Rechazar pedido'),
          ),
        ],
      ),
    );
    motivo = motivo.trim();
    if (confirmar != true || !mounted) return;

    setState(() => _rechazandoId = id);
    try {
      final r = exigirExito(await widget.estado.api.post(
        '/pos/pedidos-clientes/$id/rechazar',
        {'location_id': '${widget.estado.ubicacion}', 'motivo': motivo},
      ));
      if (!mounted) return;
      widget.estado.actualizarConteoPedidosClientes(aInt(r['pendientes']));
      setState(() => _rechazandoId = 0);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pedido $codigo rechazado.')));
      await _cargar();
    } catch (e) {
      if (!mounted) return;
      setState(() => _rechazandoId = 0);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _verPdf(Map<String, dynamic> ped) async {
    if (_descargandoPdfId != 0) return;
    final id = aInt(ped['id']);
    final codigo = aTexto(ped['codigo']).replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    setState(() => _descargandoPdfId = id);
    try {
      final dir = await getTemporaryDirectory();
      final destino = File('${dir.path}/pedido_${codigo}_$id.pdf');
      await widget.estado.api.descargar('$apiBase/pos/pedidos-clientes/$id/pdf', destino);
      if (!mounted) return;
      setState(() => _descargandoPdfId = 0);
      final r = await OpenFilex.open(destino.path, type: 'application/pdf');
      if (r.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el PDF.' : r.message)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _descargandoPdfId = 0);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final altura = MediaQuery.sizeOf(context).height * 0.88;
    return Container(
      height: altura,
      decoration: BoxDecoration(
        color: pal.pantalla(pal.superficie),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF0D9488)]),
            ),
            child: Row(
              children: [
                const Icon(Icons.shopping_bag_rounded, color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Pedidos de clientes (Revisión gratis)',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.estado.nombreUbicacion,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFFCCFBF1)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: _cargando ? null : _cargar,
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ],
            ),
          ),
          Container(
            color: pal.tarjeta,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    _tabChip('enviado', 'Pendientes', _conteos['enviado'] ?? 0),
                    const SizedBox(width: 6),
                    _tabChip('atendido', 'Montados', _conteos['atendido'] ?? 0),
                    const SizedBox(width: 6),
                    _tabChip('rechazado', 'Rechazados', _conteos['rechazado'] ?? 0),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('pos_pc_buscar'),
                  controller: _buscarCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) {
                    _buscar = v;
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 280), () {
                      if (mounted) _cargar();
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Buscar código, cliente o C.I.…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _buscarCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _buscarCtrl.clear();
                              _buscar = '';
                              _cargar();
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: pal.superficie,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator(color: _tealPos))
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)))),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
                            ],
                          ),
                        ),
                      )
                    : _pedidos.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.inbox_outlined, size: 42, color: pal.gris2),
                                  const SizedBox(height: 8),
                                  Text(
                                    _estadoTab == 'enviado'
                                        ? 'No hay pedidos pendientes de clientes en esta tienda.'
                                        : 'No hay pedidos en esta categoría para esta tienda.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: pal.gris, fontSize: 14),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            color: _tealPos,
                            onRefresh: _cargar,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                              itemCount: _pedidos.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => _tarjetaPedido(_pedidos[i]),
                            ),
                          ),
          ),
        ],
      ),
    );
  }

  Widget _tabChip(String clave, String etiqueta, int conteo) {
    final activo = _estadoTab == clave;
    return Expanded(
      child: Material(
        color: activo ? _tealPos : pal.superficie,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('pos_pc_tab_$clave'),
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (_estadoTab == clave) return;
            setState(() => _estadoTab = clave);
            _cargar();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    etiqueta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: activo ? Colors.white : pal.tinta,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: activo ? Colors.white.withValues(alpha: 0.22) : pal.tarjeta,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$conteo',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: activo ? Colors.white : pal.gris,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tarjetaPedido(Map<String, dynamic> p) {
    final id = aInt(p['id']);
    final codigo = aTexto(p['codigo']);
    final estado = aTexto(p['estado']);
    final estadoTxt = aTexto(p['estado_texto']).isNotEmpty ? aTexto(p['estado_texto']) : estado;
    final items = aListaDeMapas(p['items']);
    final cedula = aTexto(p['cliente_cedula']);
    final vehiculo = aTexto(p['vehiculo']);
    final wa = aTexto(p['whatsapp_cliente']);
    final nota = aTexto(p['nota']);
    final motivoRechazo = aTexto(p['motivo_rechazo']);
    final totalFmt = aTexto(p['total_fmt']);
    final totalBs = aTexto(p['total_bs_fmt']);

    final (Color estBg, Color estFg) = switch (estado) {
      'atendido' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'rechazado' || 'cancelado' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8)),
    };

    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(codigo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text(aTexto(p['fecha']), style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: pal.claro(estBg), borderRadius: BorderRadius.circular(999)),
                child: Text(estadoTxt, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(estFg))),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(aTexto(p['cliente_nombre']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                    ),
                    if (cedula.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: pal.claro(const Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(6)),
                        child: Text('C.I. $cedula', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF1E3A8A)))),
                      ),
                  ],
                ),
                if (vehiculo.isNotEmpty || wa.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (vehiculo.isNotEmpty) Text('🚗 $vehiculo', style: TextStyle(fontSize: 12, color: pal.gris)),
                      if (wa.isNotEmpty)
                        GestureDetector(
                          onTap: () => abrirEnlace(context, wa),
                          child: Text('💬 WhatsApp', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF15803D)))),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  _miniaturaProducto(aTexto(it['foto'])),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(it['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.tinta)),
                        if (aTexto(it['marca']).isNotEmpty || aTexto(it['sku']).isNotEmpty)
                          Text(
                            [aTexto(it['marca']), aTexto(it['sku'])].where((x) => x.isNotEmpty).join(' · '),
                            style: TextStyle(fontSize: 11, color: pal.gris),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(6)),
                    child: Text('×${aInt(it['cantidad'])}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(aTexto(it['subtotal_fmt']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      if (aTexto(it['subtotal_bs_fmt']).isNotEmpty)
                        Text(aTexto(it['subtotal_bs_fmt']), style: TextStyle(fontSize: 10.5, color: pal.gris)),
                    ],
                  ),
                ],
              ),
            ),
          if (nota.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(8)),
              child: Text('📝 $nota', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF78350F)))),
            ),
          if (motivoRechazo.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF2F2)), borderRadius: BorderRadius.circular(8)),
              child: Text('Motivo rechazo: $motivoRechazo', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF991B1B)))),
            ),
          const Divider(height: 16),
          Row(
            children: [
              Text(totalFmt, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              if (totalBs.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(totalBs, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                key: ValueKey('pos_pc_pdf_$id'),
                onPressed: _descargandoPdfId == id ? null : () => _verPdf(p),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: const Size(0, 36),
                ),
                icon: _descargandoPdfId == id
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.picture_as_pdf_outlined, size: 16),
                label: const Text('PDF', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
              if (estado == 'enviado')
                OutlinedButton(
                  key: ValueKey('pos_pc_rechazar_$id'),
                  onPressed: _rechazandoId == id ? null : () => _rechazar(p),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFB91C1C),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  child: const Text('Rechazar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              if (estado != 'rechazado' && estado != 'cancelado')
                FilledButton.icon(
                  key: ValueKey('pos_pc_montar_$id'),
                  onPressed: _montandoId == id ? null : () => _montar(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: _tealPos,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: const Size(0, 36),
                  ),
                  icon: _montandoId == id
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.add_shopping_cart_rounded, size: 16),
                  label: Text(estado == 'atendido' ? 'Montar otra vez' : 'Montar en POS', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniaturaProducto(String foto) {
    if (foto.isEmpty) {
      return Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8)),
        child: Icon(Icons.inventory_2_outlined, size: 18, color: pal.gris2),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        urlDelSitio(foto),
        width: 36,
        height: 36,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 36,
          height: 36,
          color: pal.superficie,
          child: Icon(Icons.inventory_2_outlined, size: 18, color: pal.gris2),
        ),
      ),
    );
  }
}

/// Botón compacto de «Pedidos de clientes» en la barra del POS de tiendas, con insignia de pendientes.
class BotonPedidosClientesPos extends StatelessWidget {
  const BotonPedidosClientesPos({
    super.key,
    required this.pendientes,
    required this.alTocar,
  });

  final int pendientes;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: pendientes > 0 ? _tealPos : pal.claro(_tealClaro),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const ValueKey('pos_btn_pedidos_clientes'),
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.shopping_bag_rounded, size: 16, color: pendientes > 0 ? Colors.white : pal.oscuro(_tealPos)),
                const SizedBox(width: 5),
                Text(
                  'Pedidos',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: pendientes > 0 ? Colors.white : pal.oscuro(_tealPos),
                  ),
                ),
                if (pendientes > 0) ...[
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: const Color(0xFFF59E0B), borderRadius: BorderRadius.circular(999)),
                    child: Text(
                      pendientes > 99 ? '99+' : '$pendientes',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
