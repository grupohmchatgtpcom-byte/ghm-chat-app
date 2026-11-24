import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_cambio_negociacion.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';

// «Solicitud de cambio de retiro y entrega» del ⊞ (23 nov 2026):
// Flujo en 3 pasos antes de enviar:
//  1. Seleccionar al cliente con pedidos activos sin entregar (`¿De qué cliente?`).
//  2. Ver sus pedidos activos sin entregar (`¿Qué pedido?`), con modalidad actual, etapa, número de factura (si ya se emitió) y descuento.
//  3. Ver toda la información del pedido/factura (productos con foto, SKU, precio y descuento) y ELEGIR explícitamente a qué modalidad
//     se quiere cambiar (sin venir preseleccionado), con dirección/chofer/ruta si pasa a contra camión y motivo obligatorio.

/// Abre la pantalla nativa de Cambio de retiro y entrega. Devuelve el aviso si se envió una solicitud, o null.
Future<String?> abrirCambioRetiroEntrega(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => CambioRetiroEntregaPantalla(api: api, conv: conv)));

class CambioRetiroEntregaPantalla extends StatefulWidget {
  const CambioRetiroEntregaPantalla({super.key, required this.api, this.conv = 0});

  final Api api;
  final int conv;

  @override
  State<CambioRetiroEntregaPantalla> createState() => _CambioRetiroEntregaPantallaState();
}

class _CambioRetiroEntregaPantallaState extends State<CambioRetiroEntregaPantalla> {
  Map<String, dynamic>? _inicio;
  String? _errorInicio;

  String _vista = 'pedir'; // pedir | mias | procesar
  int _paso = 1; // 1 cliente · 2 pedido del cliente · 3 detalle + elegir modo · 4 enviada

  final _buscarCli = TextEditingController();
  final _buscarPed = TextEditingController();
  final _direccion = TextEditingController();
  final _motivo = TextEditingController();
  Timer? _espera;
  int _genCli = 0;

  List<Map<String, dynamic>>? _clientes;
  String? _errorClientes;
  Map<String, dynamic>? _cliente;

  List<Map<String, dynamic>>? _pedidos;
  String? _errorPedidos;
  Map<String, dynamic>? _pedido;
  bool _cargandoDetalle = false;

  String? _modoElegido; // NO preseleccionado: el usuario lo elige explícitamente
  String _avisoMismoModo = '';
  int _choferId = 0;
  int _rutaId = 0;

  bool _enviando = false;
  String _error = '';
  Map<String, dynamic>? _hecha;

  List<Map<String, dynamic>>? _mias;
  List<Map<String, dynamic>>? _porHacer;
  String? _errorListas;
  int _cuentaPorHacer = 0;

  Map<String, dynamic> get _cfg => _inicio ?? const {};
  bool get _puedeSolicitar => aBool(_cfg['puede_solicitar']);
  bool get _puedeProcesar => aBool(_cfg['puede_procesar']);
  int get _motivoMin => aInt(_cfg['motivo_min']) > 0 ? aInt(_cfg['motivo_min']) : 10;
  bool get _enPasos => _vista == 'pedir' && _paso > 1 && _paso < 4;
  bool get _enConfig => _vista == 'pedir' && _paso == 3;
  bool get _enListo => _vista == 'pedir' && _paso == 4;

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscarCli.dispose();
    _buscarPed.dispose();
    _direccion.dispose();
    _motivo.dispose();
    super.dispose();
  }

  String _msgError(ApiError e, String sinRed) => e.sinRed ? sinRed : e.mensaje;

  String _iniciales(String nombre) {
    final partes = nombre.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (partes.isEmpty) return 'CL';
    final a = partes[0][0];
    final b = partes.length > 1 ? partes[1][0] : (partes[0].length > 1 ? partes[0][1] : '');
    return '$a$b'.toUpperCase();
  }

  Future<void> _cargarInicio() async {
    setState(() => _errorInicio = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-retiro-entrega/inicio', query: {'conv': '${widget.conv}'}));
      if (!mounted) return;
      setState(() {
        _inicio = d;
        _cuentaPorHacer = aInt(d['por_hacer']);
        _vista = aBool(d['puede_solicitar']) ? 'pedir' : 'procesar';
      });
      if (_vista == 'pedir') {
        unawaited(_cargarClientes());
      } else {
        unawaited(_cargarListas());
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorInicio = _msgError(e, 'Sin conexión. Revisa la señal e inténtalo otra vez.'));
    }
  }

  Future<void> _cargarClientes() async {
    final gen = ++_genCli;
    setState(() => _errorClientes = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-retiro-entrega/clientes', query: {'q': _buscarCli.text.trim()}));
      if (!mounted || gen != _genCli) return;
      setState(() => _clientes = aListaDeMapas(d['clientes']));
    } on ApiError catch (e) {
      if (!mounted || gen != _genCli) return;
      setState(() => _errorClientes = _msgError(e, 'Sin conexión: no se pudieron cargar los clientes.'));
    }
  }

  void _elegirCliente(Map<String, dynamic> c) {
    final cid = aInt(c['id']);
    final cambio = aInt(_cliente?['id']) != cid;
    setState(() {
      _cliente = c;
      if (cambio) {
        _pedidos = null;
        _pedido = null;
        _buscarPed.clear();
      }
      _paso = 2;
    });
    if (_pedidos == null) {
      unawaited(_cargarPedidosCliente());
    }
  }

  Future<void> _cargarPedidosCliente() async {
    final cli = _cliente;
    if (cli == null) return;
    final cid = aInt(cli['id']);
    setState(() => _errorPedidos = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-retiro-entrega/clientes/$cid/pedidos'));
      if (!mounted || aInt(_cliente?['id']) != cid) return;
      setState(() => _pedidos = aListaDeMapas(d['pedidos']));
    } on ApiError catch (e) {
      if (!mounted || aInt(_cliente?['id']) != cid) return;
      setState(() => _errorPedidos = _msgError(e, 'Sin conexión: no se pudieron cargar los pedidos del cliente.'));
    }
  }

  Future<void> _elegirPedido(Map<String, dynamic> base) async {
    final pid = aInt(base['id']);
    setState(() {
      _pedido = base;
      _modoElegido = null; // NO preseleccionado: el usuario escoge explícitamente
      _avisoMismoModo = '';
      _direccion.text = aTexto(base['direccion']);
      _choferId = 0;
      _rutaId = 0;
      _error = '';
      _paso = 3;
      _cargandoDetalle = true;
    });
    try {
      final d = exigirExito(await widget.api.get('/cambios-retiro-entrega/pedidos/$pid'));
      if (!mounted || aInt(_pedido?['id']) != pid) return;
      final det = aMapa(d['pedido']);
      setState(() {
        _pedido = det;
        if (_direccion.text.trim().isEmpty && aTexto(det['direccion']).isNotEmpty) {
          _direccion.text = aTexto(det['direccion']);
        }
        _cargandoDetalle = false;
      });
    } on ApiError {
      if (!mounted || aInt(_pedido?['id']) != pid) return;
      setState(() => _cargandoDetalle = false);
    }
  }

  Future<void> _cargarListas() async {
    setState(() => _errorListas = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-retiro-entrega/mias'));
      if (!mounted) return;
      setState(() {
        _mias = aListaDeMapas(d['mias']);
        _porHacer = aListaDeMapas(d['por_hacer']);
        _cuentaPorHacer = _porHacer!.length;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorListas = _msgError(e, 'Sin conexión: no se pudieron cargar las solicitudes.'));
    }
  }

  Future<void> _enviar() async {
    final p = _pedido;
    final modoNuevo = _modoElegido;
    if (_enviando || p == null || modoNuevo == null || modoNuevo == aTexto(p['modo_actual']) || _motivo.text.trim().length < _motivoMin) {
      return;
    }
    setState(() {
      _enviando = true;
      _error = '';
    });
    try {
      final body = <String, String>{
        'pedido_id': '${aInt(p['id'])}',
        'modo_nuevo': modoNuevo,
        'motivo': _motivo.text.trim(),
        if (widget.conv > 0) 'conv': '${widget.conv}',
      };
      if (modoNuevo == 'entrega') {
        body['direccion_entrega'] = _direccion.text.trim();
        if (_choferId > 0) body['chofer_id'] = '$_choferId';
        if (_choferId > 0 && _rutaId > 0) body['ruta_id'] = '$_rutaId';
      }
      final r = exigirExito(await widget.api.post('/cambios-retiro-entrega', body));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _enviando = false;
        _hecha = r;
        _clientes = null;
        _pedidos = null;
        _mias = null;
        _porHacer = null;
        if (_puedeProcesar) _cuentaPorHacer++;
        _paso = 4;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _enviando = false;
        _error = _msgError(e, 'Sin conexión: no se pudo enviar la solicitud.');
      });
    }
  }

  void _retroceder() {
    if (_enPasos) {
      setState(() {
        _paso--;
        _error = '';
        _avisoMismoModo = '';
      });
      return;
    }
    Navigator.of(context).pop(_hecha != null ? aTexto(_hecha!['msg']) : null);
  }

  @override
  Widget build(BuildContext context) {
    final titulo = _vista != 'pedir'
        ? 'Retiro y entrega'
        : switch (_paso) {
            2 => '¿Qué pedido?',
            3 => 'Detalle y cambio',
            4 => 'Solicitud enviada',
            _ => 'Retiro y entrega',
          };
    final sub = _enPasos && _cliente != null
        ? '${aTexto(_cliente!['nombre'])}${_paso == 3 && _pedido != null ? ' · Pedido ${aTexto(_pedido!['folio'])}' : ''}'
        : '';

    return PopScope(
      canPop: !_enPasos && _hecha == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _retroceder();
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            key: const ValueKey('ret_atras'),
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Volver',
            onPressed: _retroceder,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
              if (sub.isNotEmpty)
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
        ),
        body: _inicio == null
            ? CargandoFicha(error: _errorInicio, alReintentar: _errorInicio == null ? null : _cargarInicio)
            : Column(
                children: [
                  if (_enPasos) _barraProgresoPasos(),
                  if (!_enPasos && !_enListo) _barraSegmentos(),
                  Expanded(child: _contenido()),
                ],
              ),
        bottomNavigationBar: _pieInferior(),
      ),
    );
  }

  Widget _barraProgresoPasos() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          for (var i = 1; i <= 3; i++) ...[
            if (i > 1) const SizedBox(width: 5),
            Expanded(
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  color: i <= _paso ? pal.tinta : pal.borde,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _barraSegmentos() {
    final ops = <(String, String)>[
      if (_puedeSolicitar) ('pedir', 'Pedir'),
      if (_puedeSolicitar) ('mias', 'Mías'),
      if (_puedeProcesar || !_puedeSolicitar) ('procesar', 'Por procesar'),
    ];
    if (ops.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
        child: Row(
          children: [
            for (final o in ops)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _vista == o.$1,
                  child: InkWell(
                    key: ValueKey('ret_seg_${o.$1}'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () {
                      if (_vista == o.$1) return;
                      setState(() => _vista = o.$1);
                      if (_vista == 'pedir' && _clientes == null) unawaited(_cargarClientes());
                      if (_vista != 'pedir') unawaited(_cargarListas());
                    },
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      decoration: BoxDecoration(
                        color: _vista == o.$1 ? pal.tarjeta : Colors.transparent,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              o.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _vista == o.$1 ? pal.tinta : pal.gris,
                              ),
                            ),
                            if (o.$1 == 'procesar' && _cuentaPorHacer > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
                                child: Text(
                                  '$_cuentaPorHacer',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: negAmbar, fontFeatures: const [FontFeature.tabularFigures()]),
                                ),
                              ),
                            ],
                          ],
                        ),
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

  Widget _contenido() {
    if (_vista == 'pedir') {
      if (_paso == 1) return _vistaElegirCliente();
      if (_paso == 2) return _vistaElegirPedido();
      if (_paso == 3) return _vistaConfigurar();
      return _vistaListo();
    }
    return _vistaSolicitudes(_vista);
  }

  // ── Paso 1: Seleccionar cliente primero ──
  Widget _vistaElegirCliente() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: TextField(
            key: const ValueKey('ret_buscar_cliente'),
            controller: _buscarCli,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              setState(() {});
              _espera?.cancel();
              _espera = Timer(const Duration(milliseconds: 260), _cargarClientes);
            },
            decoration: InputDecoration(
              hintText: 'Busca por cliente, código, RIF o pedido',
              prefixIcon: Icon(Icons.search_rounded, color: pal.gris),
              suffixIcon: _buscarCli.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Limpiar',
                      onPressed: () {
                        _buscarCli.clear();
                        setState(() {});
                        _cargarClientes();
                      },
                    ),
              filled: true,
              fillColor: pal.tarjeta,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.azulPrimario, width: 1.8)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Text(
            'Primero selecciona al cliente para ver sus pedidos activos sin entregar.',
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
        ),
        Expanded(
          child: _clientes == null
              ? CargandoFicha(error: _errorClientes, alReintentar: _errorClientes == null ? null : _cargarClientes)
              : _clientes!.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _buscarCli.text.trim().isNotEmpty
                              ? 'Ningún cliente coincide con «${_buscarCli.text.trim()}».'
                              : 'No hay clientes con pedidos activos por entregar.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14.5, height: 1.4, color: pal.gris),
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _cargarClientes,
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: _clientes!.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _filaCliente(_clientes![i]),
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _filaCliente(Map<String, dynamic> c) {
    final activos = aInt(c['pedidos_activos']);
    final enRuta = aInt(c['en_ruta']);
    final sub = [aTexto(c['codigo']), aTexto(c['rif']), aTexto(c['vendedor'])].where((x) => x.isNotEmpty).join(' · ');
    return Opacity(
      opacity: activos > 0 ? 1 : 0.55,
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('ret_cliente_${aInt(c['id'])}'),
          onTap: activos > 0 ? () => _elegirCliente(c) : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 21,
                  backgroundColor: pal.azulPrimario.withValues(alpha: 0.14),
                  child: Text(_iniciales(aTexto(c['nombre'])), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.azulPrimario)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(c['nombre']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta)),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      if (enRuta > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
                            child: Text('$enRuta en ruta', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: negAmbar)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (activos > 0) ...[
                      Text(usd(c['total_activos']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                      Text('$activos ${activos == 1 ? 'pedido activo' : 'pedidos activos'}', style: TextStyle(fontSize: 12, color: pal.gris)),
                    ] else
                      Text('Sin pedidos activos', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
                if (activos > 0) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: pal.gris),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Paso 2: Pedidos activos sin entregar del cliente (sin preseleccionar destino) ──
  Widget _vistaElegirPedido() {
    final todos = _pedidos;
    if (todos == null) {
      return CargandoFicha(error: _errorPedidos, alReintentar: _errorPedidos == null ? null : _cargarPedidosCliente);
    }
    final q = sinAcentosNeg(_buscarPed.text.trim());
    final vistos = q.isEmpty
        ? todos
        : todos.where((p) {
            final t = sinAcentosNeg('${aTexto(p['folio'])} ${aTexto(p['factura_numero'])} ${aTexto(p['ubicacion'])} ${aTexto(p['modo_actual_label'])} ${aTexto(p['status_label'])}');
            return t.contains(q);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (todos.length >= 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: TextField(
              key: const ValueKey('ret_buscar_pedido'),
              controller: _buscarPed,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Filtrar por pedido, factura o tienda',
                prefixIcon: Icon(Icons.search_rounded, color: pal.gris),
                filled: true,
                fillColor: pal.tarjeta,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Text(
            'Pedidos activos de ${aTexto(_cliente?['nombre'])} que aún no han sido entregados. Toca uno para ver sus productos y elegir el cambio.',
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
        ),
        Expanded(
          child: vistos.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      todos.isEmpty ? 'Este cliente no tiene pedidos activos sin entregar.' : 'Ningún pedido coincide con ese filtro.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14.5, color: pal.gris),
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _cargarPedidosCliente,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: vistos.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _filaPedido(vistos[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _filaPedido(Map<String, dynamic> p) {
    final abierta = aInt(p['solicitud_abierta']);
    final enRuta = aBool(p['en_ruta']) || aBool(p['tiene_ruta']);
    final facturado = aBool(p['facturado']) && aTexto(p['factura_numero']).isNotEmpty;
    final desc = aMapa(p['descuento']);
    final subPartes = <String>[
      if (aTexto(p['ubicacion']).isNotEmpty) aTexto(p['ubicacion']),
      if (aTexto(p['fecha']).isNotEmpty) fechaNeg(aTexto(p['fecha'])),
    ];
    return Opacity(
      opacity: abierta > 0 ? 0.6 : 1,
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('ret_pedido_${aInt(p['id'])}'),
          onTap: abierta > 0 ? null : () => _elegirPedido(p),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        'Pedido ${aTexto(p['folio'])}',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      usd(p['total']),
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
                if (subPartes.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subPartes.join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PastillaModoRetiroEntrega(
                      modo: aTexto(p['modo_actual']),
                      etiqueta: 'Hoy: ${aTexto(p['modo_actual_label'])}',
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: facturado ? negVerdeT : pal.superficie,
                        borderRadius: BorderRadius.circular(999),
                        border: facturado ? null : Border.all(color: pal.borde),
                      ),
                      child: Text(
                        facturado ? 'Factura ${aTexto(p['factura_numero'])}' : 'Sin facturar aún',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: facturado ? negVerde : pal.gris),
                      ),
                    ),
                    if (enRuta)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          'En ruta${aTexto(p['chofer']).isNotEmpty ? ' · ${aTexto(p['chofer'])}' : ''}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: negAmbar),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(999), border: Border.all(color: pal.borde)),
                        child: Text(aTexto(p['status_label']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta)),
                      ),
                    if (aNum(desc['total_usd']) > 0.005)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(999), border: Border.all(color: pal.borde)),
                        child: Text(
                          'Desc. ${pctNeg(desc['total_pct'])} · ${usd(desc['total_usd'])}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                    if (abierta > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
                        child: Text('Solicitud #$abierta abierta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: negAmbar)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Paso 3: Ver toda la factura/productos/descuento y ELEGIR a qué modalidad cambiar ──
  Widget _vistaConfigurar() {
    final p = _pedido;
    if (p == null) return const SizedBox.shrink();
    final modoActual = aTexto(p['modo_actual']);
    final opcionesRaw = aListaDeMapas(p['opciones_modo']);
    final opciones = opcionesRaw.isNotEmpty
        ? opcionesRaw
        : [
            {
              'modo': 'oficina',
              'etiqueta': 'Retiro por oficina',
              'descripcion': 'El cliente retira en tienda.',
              'es_actual': modoActual == 'oficina',
              'negociacion': modoActual == 'oficina' ? aMapa(p['antes']) : aMapa(p['nueva']),
            },
            {
              'modo': 'entrega',
              'etiqueta': 'Contra camión',
              'descripcion': 'Despacho en ruta con chofer.',
              'es_actual': modoActual == 'entrega',
              'negociacion': modoActual == 'entrega' ? aMapa(p['antes']) : aMapa(p['nueva']),
            },
          ];
    final opElegida = opciones.where((o) => aTexto(o['modo']) == _modoElegido && !aBool(o['es_actual'])).firstOrNull;
    final pasaACamion = opElegida != null && aTexto(opElegida['modo']) == 'entrega';
    final pasaAOficina = opElegida != null && aTexto(opElegida['modo']) == 'oficina';
    final enRuta = aBool(p['en_ruta']) || aBool(p['tiene_ruta']);
    final facturado = aBool(p['facturado']) && aTexto(p['factura_numero']).isNotEmpty;
    final lineas = aListaDeMapas(p['lineas']);
    final masLineas = aInt(p['mas_lineas']);
    final candidatos = aListaDeMapas(p['candidatos']);
    final largo = _motivo.text.trim().length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        if (_error.isNotEmpty)
          Container(
            key: const ValueKey('ret_error'),
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: negRojoT, borderRadius: BorderRadius.circular(14)),
            child: Text(_error, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: negRojo)),
          ),

        // 1. Selector explícito de modalidad destino (sin preselección)
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('¿A qué modalidad quieres cambiarlo?', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 10),
              for (var i = 0; i < opciones.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _tarjetaOpcionModo(opciones[i], modoActual: modoActual, modoActualLabel: aTexto(p['modo_actual_label'])),
              ],
              if (_avisoMismoModo.isNotEmpty)
                Container(
                  key: const ValueKey('ret_aviso_mismo_modo'),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(12)),
                  child: Text(_avisoMismoModo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: negAmbar)),
                ),
              if (opElegida != null) ...[
                const SizedBox(height: 12),
                CambioDeModoRetiroEntrega(
                  modoAntes: modoActual,
                  modoNuevo: aTexto(opElegida['modo']),
                  etiquetaAntes: aTexto(p['modo_actual_label']),
                  etiquetaNueva: aTexto(opElegida['etiqueta']),
                  grande: true,
                ),
              ],
            ],
          ),
        ),

        if (pasaAOficina && enRuta)
          Container(
            key: const ValueKey('ret_aviso_en_ruta'),
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: negAmbarT,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: negAmbar),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Este pedido está en ruta${aTexto(p['chofer']).isNotEmpty ? ' con ${aTexto(p['chofer'])}' : ''}. '
                    'Al procesarse el cambio a retiro por oficina, se sacará de la ruta, se notificará al chofer y regresará a Predespacho para entrega en oficina.',
                    style: TextStyle(fontSize: 13.5, height: 1.4, color: negAmbar),
                  ),
                ),
              ],
            ),
          ),

        if (pasaACamion) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Dirección de entrega o enlace de Google Maps', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('ret_direccion'),
                  controller: _direccion,
                  maxLength: 500,
                  decoration: InputDecoration(
                    hintText: 'Ej.: Av. Bolívar, local 4 o enlace de Google Maps',
                    counterText: '',
                    filled: true,
                    fillColor: pal.superficie,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.borde)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.borde)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.azulPrimario, width: 1.8)),
                  ),
                ),
                const SizedBox(height: 14),
                Text('Chofer y ruta (opcional)', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                const SizedBox(height: 4),
                Text(
                  aBool(p['puede_armar_ahora'])
                      ? 'El pedido ya está verificado: si eliges un chofer, se armará su ruta al procesar.'
                      : 'Opcional: deja sugerido el chofer para cuando el pedido llegue a Verificación.',
                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                ),
                const SizedBox(height: 8),
                if (_cargandoDetalle && candidatos.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: CircularProgressIndicator()))
                else
                  _selectorChoferes(candidatos),
              ],
            ),
          ),
        ],

        // 2. Información completa del pedido / factura + descuento + todos los productos con foto
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Información del pedido y factura', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  _parDato('Pedido', aTexto(p['folio'])),
                  _parDato('Factura', facturado ? aTexto(p['factura_numero']) : 'Sin facturar aún'),
                  _parDato('Total', usd(p['total'])),
                  _parDato('Etapa actual', '${aTexto(p['status_label'])}${aTexto(p['chofer']).isNotEmpty ? ' · ${aTexto(p['chofer'])}' : ''}'),
                  _parDato('Tienda', aTexto(p['ubicacion']).isEmpty ? '—' : aTexto(p['ubicacion'])),
                  _parDato('Negociación hoy', aTexto(aMapa(p['antes'])['nombre'])),
                ],
              ),
              const SizedBox(height: 10),
              BloqueDescuentoNegociacion(aMapa(p['descuento']).isNotEmpty ? aMapa(p['descuento']) : const {'items': <Object>[]}),
              const SizedBox(height: 12),
              Divider(height: 1, color: pal.borde),
              const SizedBox(height: 10),
              if (_cargandoDetalle && lineas.isEmpty)
                const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator()))
              else ...[
                Text(
                  '${lineas.length + masLineas} ${(lineas.length + masLineas) == 1 ? 'producto' : 'productos'}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
                const SizedBox(height: 4),
                for (var i = 0; i < lineas.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(border: i == lineas.length - 1 ? null : Border(bottom: BorderSide(color: pal.borde))),
                    child: Row(
                      children: [
                        FotoProducto(aTexto(lineas[i]['imagen']), lado: 46, nombre: aTexto(lineas[i]['producto'])),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(lineas[i]['producto']), maxLines: 2, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25, color: pal.tinta)),
                              Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: '${cantidad(lineas[i]['cantidad'])} × ${usd(lineas[i]['precio'])}'),
                                  if (aNum(lineas[i]['descuento_pct']) > 0) ...[
                                    const TextSpan(text: ' · '),
                                    TextSpan(text: '−${pctNeg(lineas[i]['descuento_pct'])}', style: TextStyle(fontWeight: FontWeight.w700, color: negVerde)),
                                  ],
                                  if (aTexto(lineas[i]['sku']).isNotEmpty) TextSpan(text: ' · ${aTexto(lineas[i]['sku'])}'),
                                ]),
                                style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(usd(lineas[i]['subtotal']),
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ),
                if (masLineas > 0)
                  Padding(padding: const EdgeInsets.only(top: 6), child: Text('y $masLineas más', style: TextStyle(fontSize: 12.5, color: pal.gris))),
              ],
            ],
          ),
        ),

        // 3. Motivo del cambio
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Motivo del cambio', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('ret_motivo'),
                controller: _motivo,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Explica por qué cambia la modalidad de entrega (mínimo $_motivoMin caracteres).',
                  counterText: '',
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.borde)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.borde)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: pal.azulPrimario, width: 1.8)),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      opElegida != null ? 'Se procesa en 1 paso en Cambios de negociación' : 'Selecciona arriba la modalidad nueva',
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ),
                  Text(
                    '$largo / $_motivoMin mín.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: largo > 0 && largo < _motivoMin ? FontWeight.w700 : FontWeight.w500,
                      color: largo > 0 && largo < _motivoMin ? negAmbar : pal.gris,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _tarjetaOpcionModo(Map<String, dynamic> o, {required String modoActual, required String modoActualLabel}) {
    final modo = aTexto(o['modo']);
    final esActual = aBool(o['es_actual']);
    final marcado = _modoElegido == modo && !esActual;
    final negNombre = aTexto(aMapa(o['negociacion'])['nombre']);
    return Material(
      color: marcado ? pal.tinta : pal.superficie,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: marcado ? pal.tinta : pal.borde, width: marcado ? 1.8 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('ret_modo_$modo'),
        onTap: () {
          setState(() {
            if (modo == modoActual) {
              _modoElegido = null;
              _avisoMismoModo = 'El pedido ya está en $modoActualLabel. Selecciona la otra modalidad para pedir el cambio.';
            } else {
              _modoElegido = modo;
              _avisoMismoModo = '';
            }
          });
        },
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: marcado ? Colors.white.withValues(alpha: 0.16) : pal.tarjeta,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  modo == 'oficina' ? Icons.storefront_rounded : Icons.local_shipping_rounded,
                  size: 20,
                  color: marcado ? pal.fondo : pal.tinta,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      aTexto(o['etiqueta']),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: marcado ? pal.fondo : pal.tinta),
                    ),
                    Text(
                      negNombre.isNotEmpty ? negNombre : aTexto(o['descripcion']),
                      style: TextStyle(fontSize: 12.5, color: marcado ? pal.fondo.withValues(alpha: 0.8) : pal.gris),
                    ),
                  ],
                ),
              ),
              if (esActual)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(999), border: Border.all(color: pal.borde)),
                  child: Text('Hoy', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                )
              else
                Icon(
                  marcado ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: marcado ? pal.fondo : pal.gris,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selectorChoferes(List<Map<String, dynamic>> candidatos) {
    if (candidatos.isEmpty) {
      return Text('Se asignará en Verificación cuando se arme la ruta.', style: TextStyle(fontSize: 13, color: pal.gris));
    }
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), border: Border.all(color: pal.borde)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _opcionChofer(
            id: 0,
            titulo: 'Asignar después en Verificación',
            subtitulo: 'Solo cambiar a contra camión por ahora',
            seleccionado: _choferId == 0,
            alTocar: () => setState(() {
              _choferId = 0;
              _rutaId = 0;
            }),
          ),
          for (final c in candidatos) ...[
            Divider(height: 1, color: pal.borde),
            Builder(builder: (_) {
              final cid = aInt(c['id']);
              final activo = _choferId == cid;
              final veh = aMapa(c['vehiculo']);
              final sub = veh.isNotEmpty ? '${aTexto(veh['nombre'])} · ${aTexto(veh['placa'])}' : (aBool(c['es_chofer']) ? 'Chofer' : 'Equipo');
              final rutasAbiertas = aListaDeMapas(c['rutas']).where((r) => aBool(r['se_puede_sumar'])).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _opcionChofer(
                    id: cid,
                    titulo: aTexto(c['nombre']),
                    subtitulo: sub,
                    seleccionado: activo,
                    alTocar: () => setState(() {
                      _choferId = cid;
                      _rutaId = rutasAbiertas.isNotEmpty ? aInt(rutasAbiertas.first['id']) : 0;
                    }),
                  ),
                  if (activo && rutasAbiertas.isNotEmpty)
                    Container(
                      color: pal.superficie,
                      padding: const EdgeInsets.fromLTRB(40, 6, 12, 10),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Ruta nueva'),
                            selected: _rutaId == 0,
                            onSelected: (_) => setState(() => _rutaId = 0),
                          ),
                          for (final r in rutasAbiertas)
                            ChoiceChip(
                              label: Text('Ruta #${aInt(r['id'])} (${aInt(r['paradas'])})'),
                              selected: _rutaId == aInt(r['id']),
                              onSelected: (_) => setState(() => _rutaId = aInt(r['id'])),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _opcionChofer({
    required int id,
    required String titulo,
    required String subtitulo,
    required bool seleccionado,
    required VoidCallback alTocar,
  }) {
    return InkWell(
      key: ValueKey('ret_chofer_$id'),
      onTap: alTocar,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        color: seleccionado ? pal.azulPrimario.withValues(alpha: 0.1) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(
              seleccionado ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              size: 20,
              color: seleccionado ? pal.azulPrimario : pal.gris,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                  Text(subtitulo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _parDato(String etiqueta, String valor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(etiqueta, style: TextStyle(fontSize: 12, color: pal.gris)),
        Text(valor, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }

  Widget _vistaListo() {
    final msg = aTexto(_hecha?['msg']).isNotEmpty
        ? aTexto(_hecha!['msg'])
        : 'Solicitud enviada a Cambios de negociación lista para procesar.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(20), border: Border.all(color: pal.borde)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: negVerdeT, shape: BoxShape.circle),
                child: Icon(Icons.check_rounded, size: 30, color: negVerde),
              ),
              const SizedBox(height: 14),
              Text('Solicitud enviada', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 6),
              Text(msg, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.4, color: pal.gris)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vistaSolicitudes(String cual) {
    final items = cual == 'mias' ? _mias : _porHacer;
    if (items == null) {
      return CargandoFicha(error: _errorListas, alReintentar: _errorListas == null ? null : _cargarListas);
    }
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            cual == 'mias'
                ? 'Aún no has pedido cambios de retiro o entrega.'
                : 'No tienes solicitudes pendientes por procesar.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, color: pal.gris),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _cargarListas,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final s = items[i];
          final id = aInt(s['id']);
          final re = aMapa(s['retiro_entrega']);
          final partesDoc = <String>[
            '#$id',
            'Pedido ${aTexto(re['pedido_folio']).isNotEmpty ? aTexto(re['pedido_folio']) : aTexto(s['factura'])}',
            if (aBool(re['facturado']) && aTexto(re['factura_numero']).isNotEmpty) 'Factura ${aTexto(re['factura_numero'])}',
            if (aTexto(s['ubicacion']).isNotEmpty) aTexto(s['ubicacion']),
            fechaNeg(aTexto(s['fecha'])),
          ];
          return Material(
            color: pal.tarjeta,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: pal.borde)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('ret_sol_$id'),
              onTap: () async {
                final r = await verFacturaNegociacion(context, api: widget.api, solicitud: id, conAcciones: true);
                if (!mounted) return;
                if (r != null) {
                  avisoCorto(context, r);
                  _clientes = null;
                  _pedidos = null;
                  unawaited(_cargarListas());
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(aTexto(s['cliente']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        ),
                        const SizedBox(width: 8),
                        EstadoNegociacion(s),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(partesDoc.join(' · '), style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        CambioDeModoRetiroEntrega(
                          modoAntes: aTexto(re['modo_antes']).isEmpty ? 'oficina' : aTexto(re['modo_antes']),
                          modoNuevo: aTexto(re['modo_nuevo']).isEmpty ? 'entrega' : aTexto(re['modo_nuevo']),
                          etiquetaAntes: aTexto(re['modo_antes_label']),
                          etiquetaNueva: aTexto(re['modo_nuevo_label']),
                        ),
                        if (aBool(re['en_ruta']))
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(color: negAmbarT, borderRadius: BorderRadius.circular(999)),
                            child: Text('En ruta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: negAmbar)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget? _pieInferior() {
    if (_enConfig) {
      final p = _pedido;
      final modoValido = p != null && _modoElegido != null && _modoElegido != aTexto(p['modo_actual']);
      final habilitado = !_enviando && modoValido && _motivo.text.trim().length >= _motivoMin;
      return Container(
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(
          top: false,
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('ret_enviar'),
              style: FilledButton.styleFrom(
                backgroundColor: pal.azulPrimario,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: habilitado ? _enviar : null,
              child: Text(_enviando ? 'Enviando…' : 'Enviar solicitud', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            ),
          ),
        ),
      );
    }
    if (_enListo) {
      return Container(
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('ret_otra'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => setState(() {
                    _pedido = null;
                    _modoElegido = null;
                    _avisoMismoModo = '';
                    _motivo.clear();
                    _direccion.clear();
                    _choferId = 0;
                    _rutaId = 0;
                    _paso = 1;
                  }),
                  child: const Text('Pedir otro', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('ret_listo'),
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.azulPrimario,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.of(context).pop(aTexto(_hecha?['msg'])),
                  child: const Text('Listo', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return null;
  }
}
