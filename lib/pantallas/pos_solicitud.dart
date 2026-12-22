import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/borradores.dart';
import '../api/pdf_comprobante_offline.dart';
import '../api/pos_offline.dart';
import '../estado/app_estado.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/filtro_de_lista.dart';
import '../ui/filtros_vehiculo.dart';
import '../ui/foto_producto.dart';
import '../ui/tema.dart';
import 'pos_cobro.dart';
import 'pos_pedidos_clientes.dart';
import '../ui/apariencia.dart';

/// El POS de la app (fase 6): la Solicitud de POP y la de comodato (`pedido_pop`, `pedido_comodato`) y el Nuevo
/// pedido (`pedido`). La tienda, el cliente, los productos, revisar y enviar; lo guarda el `store()` del POS, que deja
/// la ficha en el chat. Devuelve el mensaje del servidor si se envió.
///
/// - En la solicitud, para el cliente vale 0: cada producto enseña su costo interno (el PD1), como la web.
/// - En el pedido, cada precio y cada total los calcula el servidor (`pos/carrito`): la app solo enseña lo que le dice
///   y manda lo que eligió el vendedor (cantidad, PD/PM, Caja/Bulto, negociación y descuento).
/// - Lo elegido queda como borrador en el teléfono (29 oct 2026): si el envío falla sin señal y se sale, o Android
///   cierra la app, al volver a abrir se ofrece seguir con él. La venta no lo lleva.
Future<String?> abrirSolicitudMaterial(BuildContext context, {required Api api, required String tipo, int conv = 0, Map<String, dynamic>? clienteInicial}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: tipo, conv: conv, clienteInicial: clienteInicial)),
  );
}

Future<String?> abrirPedidoPos(BuildContext context, {required Api api, int conv = 0, Map<String, dynamic>? clienteInicial}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: conv, clienteInicial: clienteInicial)),
  );
}

/// La cotización: el mismo carrito del pedido; `store()` la deja en borrador como cotización y su ficha, con el enlace
/// para mandársela al cliente, queda en el grupo.
Future<String?> abrirCotizacionPos(BuildContext context, {required Api api, int conv = 0, Map<String, dynamic>? clienteInicial}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'cotizacion', conv: conv, clienteInicial: clienteInicial)),
  );
}

/// «POS (vender)»: el carrito del pedido más el cobro (`pos_cobro.dart`), con la caja abierta. Una venta no deja ficha
/// en el grupo, como en la web.
Future<String?> abrirVentaPos(BuildContext context, {required Api api}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'venta')));
}

/// «🧾 Facturar» un pedido (27 oct 2026, Marcos: «lo de facturar, la app me manda para la web»): la venta con el
/// pedido ya cargado, como el POS web con `?so_id=` (`App\PosApp\FacturarPedido`). Se va directo a revisar y cobrar:
/// los productos son los del pedido. Al guardarla, `store()` la ata al pedido y lo pasa a Facturado; [conv] es la
/// conversación donde su ficha lo dice. Devuelve el mensaje si se facturó.
Future<String?> abrirFacturarPedido(BuildContext context, {required Api api, required int pedidoId, int conv = 0}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'venta', conv: conv, pedidoId: pedidoId)),
  );
}

/// «Pasar a pedido» desde una cotización vigente (`App\Pedidos\DesdeCotizacion`): abre el POS de pedidos precargado
/// con su cliente, negociación y productos. Al guardar, queda vinculada como convertida.
Future<String?> abrirPedidoDesdeCotizacion(BuildContext context, {required Api api, required int cotizacionId, int conv = 0}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: conv, desdeCotizacionId: cotizacionId)),
  );
}

/// «Editar cotización» desde su ficha del chat o desde Proceso de facturación: abre el POS de cotización
/// precargado con sus productos, cliente y negociación, y al guardar actualiza la misma cotización.
Future<String?> abrirEditarCotizacionPos(BuildContext context, {required Api api, required int cotizacionId, int conv = 0}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'cotizacion', conv: conv, editarCotizacionId: cotizacionId)),
  );
}

/// «🛒 Montar en POS» desde una ficha de Pedido de cliente del portal de Revisión gratis (`revision_pedido`):
/// abre el POS de venta en la tienda del pedido y carga sus productos y cliente directamente en el carrito.
Future<String?> abrirMontarPedidoClientePos(
  BuildContext context, {
  required Api api,
  required int pedidoClienteId,
  int ubicacionInicial = 0,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<String>(
      builder: (_) => PosSolicitudPantalla(
        api: api,
        tipo: 'venta',
        ubicacionInicial: ubicacionInicial,
        pedidoClientePortalId: pedidoClienteId,
      ),
    ),
  );
}

const _violeta = Color(0xFF7C3AED);
const _ambar = Color(0xFFB45309);
const _verdeAzul = Color(0xFF0F766E);
const _rojo = Color(0xFFB42318);
const _azulPd = Color(0xFF1D4ED8);
const _verdePm = Color(0xFF13753C);

String _cantidad(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2).replaceAll('.', ',');

String _pct(num v) {
  var t = ((v * 100).round() / 100).toString();
  if (t.endsWith('.0')) t = t.substring(0, t.length - 2);
  return '${t.replaceAll('.', ',')} %';
}

class PosSolicitudPantalla extends StatefulWidget {
  const PosSolicitudPantalla({
    super.key,
    required this.api,
    required this.tipo,
    this.conv = 0,
    this.pedidoId = 0,
    this.desdeCotizacionId = 0,
    this.editarCotizacionId = 0,
    this.pedidoClientePortalId = 0,
    this.ubicacionInicial = 0,
    this.productosIniciales = const [],
    this.clienteInicial,
    this.espera = const Duration(milliseconds: 400),
  });

  final Api api;
  final String tipo;
  final int conv;

  /// La venta que factura este pedido (`abrirFacturarPedido`), o 0.
  final int pedidoId;

  /// La cotización desde la que se crea este pedido (`abrirPedidoDesdeCotizacion`), o 0.
  final int desdeCotizacionId;

  /// La cotización vigente que se edita (`abrirEditarCotizacionPos`), o 0.
  final int editarCotizacionId;

  /// El pedido del portal de Revisión gratis que se monta al abrir el POS (`abrirMontarPedidoClientePos`), o 0.
  final int pedidoClientePortalId;

  /// Tienda y productos opcionales al abrir desde el catálogo del chat.
  final int ubicacionInicial;
  final List<ProductoPos> productosIniciales;
  final Map<String, dynamic>? clienteInicial;

  /// Cuánto se espera tras un cambio antes de pedir el carrito al servidor.
  final Duration espera;

  @override
  State<PosSolicitudPantalla> createState() => _PosSolicitudPantallaState();
}

class _PosSolicitudPantallaState extends State<PosSolicitudPantalla> {
  late final PosEstado _e;
  final _buscar = TextEditingController();
  Timer? _espera;

  /// Mientras sale «Tienes … a medias», detrás no gira nada.
  bool _preguntando = false;
  bool _abrioRevisionInicial = false;

  Color get _color => switch (widget.tipo) { 'comodato' => _verdeAzul, 'pedido' || 'cotizacion' => azulGhm, 'venta' => _ambar, _ => _violeta };

  String get _titulo => switch (widget.tipo) {
        'comodato' => 'Solicitud de comodato',
        'pedido' => 'Nuevo pedido',
        'cotizacion' => widget.editarCotizacionId > 0 ? 'Editar cotización' : 'Cotización',
        'venta' => widget.pedidoId > 0 ? 'Facturar pedido' : 'Vender',
        _ => 'Solicitud de POP',
      };

  /// Lo que dice «Tienes … a medias».
  String get _queEs => switch (widget.tipo) {
        'comodato' => 'una solicitud de comodato',
        'pedido' => 'un pedido',
        'cotizacion' => 'una cotización',
        _ => 'una solicitud de POP',
      };

  @override
  void initState() {
    super.initState();
    // El borrador va con la sesión (su almacén y quién es). Sin ella (una prueba suelta), sin borrador, como antes.
    AppEstado? app;
    try {
      app = context.read<AppEstado>();
    } on ProviderNotFoundException {
      app = null;
    }
    _e = PosEstado(
      api: widget.api,
      tipo: widget.tipo,
      conv: widget.conv,
      pedidoId: widget.pedidoId,
      desdeCotizacionId: widget.desdeCotizacionId,
      editarCotizacionId: widget.editarCotizacionId,
      pedidoClientePortalId: widget.pedidoClientePortalId,
      ubicacionInicial: widget.ubicacionInicial,
      productosIniciales: widget.productosIniciales,
      clienteInicial: widget.clienteInicial,
      espera: widget.espera,
      local: app?.local,
      miId: app?.arranque?.usuarioId ?? 0,
      colaPedidos: app?.colaPedidos,
    );
    _e.addListener(_alCambiar);
    _abrir();
  }

  /// Si hay uno a medias, «¿lo sigues o empiezas otro?» antes de cargar: con «Seguir», lo guardado se ve aunque no haya
  /// red, y el servidor completa lo demás al llegar.
  Future<void> _abrir() async {
    final b = (widget.productosIniciales.isNotEmpty || widget.pedidoClientePortalId > 0 || widget.editarCotizacionId > 0) ? null : await _e.leerBorrador();
    if (!mounted) return;
    if (b != null) {
      setState(() => _preguntando = true);
      final seguir = await preguntarSiSeguirBorrador(context, titulo: _queEs);
      if (!mounted) return;
      if (seguir) {
        _e.seguirBorrador(b);
      } else {
        _e.descartarBorrador();
      }
      setState(() => _preguntando = false);
    }
    await _e.cargar();
    if (!mounted) return;
    if ((_e.desdeCotizacion || _e.editandoCotizacion) && !_abrioRevisionInicial && _e.inicio != null) {
      _abrioRevisionInicial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revisar();
      });
    }
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.dispose();
    _buscar.dispose();
    _espera?.cancel();
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    final aviso = _e.avisoBorrador;
    if (aviso != null) {
      _e.avisoBorrador = null;
      avisoCorto(context, aviso);
    }
    setState(() {});
  }

  Future<bool> _seguroDeSalir() async {
    if (_e.lineas.isEmpty) return true;
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin enviar?'),
        // Con borrador no se pierde nada: queda en el teléfono para la próxima vez.
        content: Text(_e.borrador != null ? 'Lo que elegiste queda guardado en este teléfono: al volver a abrirlo, podrás seguir.' : 'Se pierden los productos que elegiste.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Seguir aquí')),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Salir')),
        ],
      ),
    );
    return si == true;
  }

  Future<void> _cambiarTienda(int id) async {
    if (_e.lineas.isNotEmpty || _e.cliente != null) {
      final si = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('¿Cambiar de tienda?'),
          content: const Text('Se vacían los productos y el cliente: el catálogo, los precios y los clientes son de cada tienda.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
            TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Cambiar')),
          ],
        ),
      );
      if (si != true) return;
    }
    await _e.cambiarUbicacion(id);
  }

  Future<void> _elegirFiltroVehiculo() async {
    final r = await abrirHojaFiltrosVehiculo(
      context,
      inicial: _e.filtroVehiculo,
      vehiculos: _e.vehiculosFiltro,
      anioDesde: _e.anioDesdeFiltro,
      anioHasta: _e.anioHastaFiltro,
      multiTipo: true,
      mostrarMotor: false,
      titulo: 'Filtros por vehículo',
    );
    if (r != null && mounted) _e.ponerFiltroVehiculo(r);
  }

  Future<void> _elegirCliente() async {
    final c = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _BuscarCliente(estado: _e),
    );
    if (c != null) _e.elegirCliente(c);
  }

  Future<void> _editarCliente() async {
    if (_e.cliente == null || _e.clienteEsGenerico) return;
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _EditarClientePosHoja(estado: _e),
    );
    if (msg != null && msg.isNotEmpty && mounted) {
      avisoCorto(context, msg);
    }
  }

  Future<void> _revisar() async {
    final msg = await Navigator.of(context).push(
      MaterialPageRoute<String>(
        builder: (_) => _Revisar(estado: _e, color: _color, elegirCliente: _elegirCliente, editarCliente: _editarCliente),
      ),
    );
    if (msg != null && mounted) Navigator.of(context).pop(msg);
  }

  @override
  Widget build(BuildContext context) {
    final cargado = _e.inicio != null;
    // Facturar un pedido no pasa por el catálogo: sus productos ya están, así que abre en revisar y cobrar. Salir no
    // pierde nada (el pedido sigue ahí), por eso no pregunta.
    if (_e.facturando && cargado && _e.cajaAbierta) {
      return _Revisar(estado: _e, color: _color, elegirCliente: _elegirCliente, editarCliente: _editarCliente);
    }
    return PopScope(
      canPop: _e.lineas.isEmpty || _e.facturando,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _seguroDeSalir() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.white,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cargado && _e.nombre.isNotEmpty ? _e.nombre : _titulo, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if (cargado) Text(_e.nombreUbicacion, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          actions: [
            if (cargado && _e.esVenta && _e.cajaAbierta && !_e.facturando && _e.ubicacion > 0)
              BotonPedidosClientesPos(
                pendientes: _e.pedidosClientesPendientes,
                alTocar: () async {
                  final msg = await abrirPedidosClientesPos(context, estado: _e);
                  if (msg != null && context.mounted) {
                    ScaffoldMessenger.of(context)
                      ..clearSnackBars()
                      ..showSnackBar(SnackBar(content: Text(msg)));
                  }
                },
              ),
          ],
        ),
        body: !cargado
            ? (_preguntando ? const SizedBox.shrink() : CargandoFicha(error: _e.error, alReintentar: _e.error == null ? null : _e.cargar))
            : !_e.cajaAbierta
            ? _AbrirCaja(estado: _e, color: _color)
            : Column(
                children: [
                  Container(
                    color: pal.tarjeta,
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_e.cambiaUbicacion)
                          _Fila(
                            icono: Icons.store_mall_directory_outlined,
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: _e.ubicacion,
                                isExpanded: true,
                                items: [for (final u in _e.ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(aTexto(u['nombre']), overflow: TextOverflow.ellipsis))],
                                onChanged: (v) {
                                  if (v != null) _cambiarTienda(v);
                                },
                              ),
                            ),
                          ),
                        _Fila(
                          icono: Icons.person_outline_rounded,
                          alTocar: _e.desdeCotizacion ? null : _elegirCliente,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: _ClienteElegido(
                              cliente: _e.cliente,
                              generico: _e.clienteEsGenerico,
                              alEditar: _e.cliente != null && !_e.clienteEsGenerico && _e.puedeEditarCliente ? _editarCliente : null,
                              compacta: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _buscar,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Buscar por nombre o código…',
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: pal.superficie,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                          onChanged: (t) {
                            _espera?.cancel();
                            _espera = Timer(const Duration(milliseconds: 350), () => _e.buscar(t));
                          },
                        ),
                        if (_e.filtros.isNotEmpty || _e.ofrecePromociones || (!_e.esMaterial && _e.filtrosProductos.isNotEmpty)) ...[
                          const SizedBox(height: 8),
                          _FilaDeFiltros(
                            botones: [
                              if (_e.filtros.isNotEmpty)
                                _botonFiltro('Categoría', 'Todas las categorías', _e.filtros['categorias'], _e.filtroCategoria, (v) => _e.ponerFiltro(categoria: v)),
                              // Entre Categoría y Marcas, como en la web (8019be82).
                              if (_e.ofrecePromociones)
                                BotonPromociones(
                                  key: const ValueKey('pos_boton_promociones'),
                                  activo: _e.soloPromociones,
                                  largo: _e.cuentaPromociones.largo,
                                  corto: _e.cuentaPromociones.corto,
                                  alTocar: () => _e.cambiarPromociones(!_e.soloPromociones),
                                  alQuitar: () => _e.cambiarPromociones(false),
                                ),
                              if (_e.filtros.isNotEmpty) ...[
                                _botonFiltro('Marca', 'Todas las marcas', _e.filtros['marcas'], _e.filtroMarca, (v) => _e.ponerFiltro(marca: v)),
                                _botonFiltro('Referencia', 'Todas las referencias', _e.filtros['referencias'], _e.filtroReferencia, (v) => _e.ponerFiltro(referencia: v)),
                              ],
                              if (!_e.esMaterial && _e.filtrosProductos.isNotEmpty)
                                _botonFiltroProductos(),
                              if (_e.ofreceFiltrosVehiculo)
                                BotonDeFiltro(
                                  key: const ValueKey('pos_boton_filtros_vehiculo'),
                                  titulo: 'Filtros',
                                  valor: _e.filtroVehiculo.resumenCorto(),
                                  alTocar: _elegirFiltroVehiculo,
                                  alQuitar: () => _e.ponerFiltroVehiculo(FiltroVehiculo.vacio),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_e.modoOffline)
                    BannerDatosOffline(
                      guardadoEn: _e.guardadoOfflineEn,
                      alReintentar: _e.reintentar,
                      margen: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                    ),
                  if (!_e.esVenta && _e.miId > 0)
                    ValueListenableBuilder<int>(
                      valueListenable: ColaPedidosOffline.instancia.cambios,
                      builder: (_, __, ___) {
                        final pend = ColaPedidosOffline.instancia.pendientesDe(_e.miId);
                        if (pend.isEmpty) return const SizedBox.shrink();
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: pal.claro(const Color(0xFFEFF6FF)),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '⏳ Tienes ${pend.length} ${pend.length == 1 ? 'solicitud' : 'solicitudes'} en cola sin señal (suben automáticamente al volver internet).',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(azulGhm)),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton.icon(
                                key: const ValueKey('btn_pos_pdf_cola_offline'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                ),
                                onPressed: () async {
                                  final err = await PdfComprobanteOffline.compartirPedido(pend.last);
                                  if (err != null && context.mounted) {
                                    avisoCorto(context, err, mal: true);
                                  }
                                },
                                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                                label: const Text('PDF', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (_e.esMaterial)
                    Container(
                      width: double.infinity,
                      color: _color.withValues(alpha: 0.08),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Text(
                        widget.tipo == 'comodato'
                            ? 'En comodato: para el cliente vale 0. Cada producto lleva su costo interno (el PD1).'
                            : 'Material POP: para el cliente vale 0. Cada producto lleva su costo interno (el PD1).',
                        style: TextStyle(fontSize: 12.5, color: pal.oscuro(_color), fontWeight: FontWeight.w600),
                      ),
                    ),
                  Expanded(child: _resultados()),
                ],
              ),
        bottomNavigationBar: _e.lineas.isEmpty || _e.facturando
            ? null
            : SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_e.lineas.length} ${_e.lineas.length == 1 ? 'producto' : 'productos'} · ${_cantidad(_e.unidades)} uds',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                            Text(
                              _e.conCarrito ? (_e.total == null ? 'Calculando…' : 'Total ${usd(_e.total)}') : 'Costo interno ${usd(_e.costoTotal)}',
                              style: TextStyle(fontSize: 12.5, color: pal.gris),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: _revisar,
                        style: FilledButton.styleFrom(backgroundColor: _color),
                        child: Text(_e.esVenta ? 'Revisar y cobrar' : 'Revisar y enviar'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// Uno de los tres filtros del catálogo, a partes iguales como en el POS web.
  Widget _botonFiltro(String titulo, String todas, dynamic lista, String elegida, ValueChanged<String> poner) {
    final opciones = opcionesDeFiltro(lista);
    return BotonDeFiltro(
      titulo: titulo,
      valor: nombreDeFiltro(opciones, elegida),
      alTocar: () async {
        final r = await elegirDeLista(context, titulo: titulo, todas: todas, opciones: opciones, elegida: elegida);
        if (r != null && mounted) poner(r);
      },
      alQuitar: () => poner(''),
    );
  }

  /// Selector de 5 opciones (`btn_cotizar_sin_existencia` / `filtro_productos`).
  Widget _botonFiltroProductos() {
    final lista = _e.filtrosProductos;
    final actual = lista.where((x) => aTexto(x['id']) == _e.filtroProductos).firstOrNull;
    final etiqueta = _e.filtroProductos == 'todos' ? '' : aTexto(actual?['nombre']);
    return BotonDeFiltro(
      key: const ValueKey('pos_filtro_productos'),
      titulo: 'Productos',
      valor: etiqueta,
      alTocar: () async {
        final elegido = await showModalBottomSheet<String>(
          context: context,
          showDragHandle: true,
          backgroundColor: pal.tarjeta,
          builder: (c) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text('Mostrar en catálogo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                ),
                for (final op in lista)
                  ListTile(
                    leading: Icon(
                      aTexto(op['id']) == _e.filtroProductos ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                      color: aTexto(op['id']) == _e.filtroProductos ? _color : pal.gris,
                    ),
                    title: Text(aTexto(op['nombre']), style: TextStyle(fontWeight: aTexto(op['id']) == _e.filtroProductos ? FontWeight.w700 : FontWeight.w500)),
                    onTap: () => Navigator.of(c).pop(aTexto(op['id'])),
                  ),
              ],
            ),
          ),
        );
        if (elegido != null && mounted) _e.ponerFiltroProductos(elegido);
      },
      alQuitar: () => _e.ponerFiltroProductos('todos'),
    );
  }

  Widget _resultados() {
    if (_e.errorBusqueda != null && _e.resultados.isEmpty) {
      return CargandoFicha(error: _e.errorBusqueda, alReintentar: _e.reintentar);
    }
    if (_e.resultados.isEmpty) {
      final promos = _e.soloPromociones;
      return _e.buscando
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  _e.termino.trim().isNotEmpty
                      ? (promos ? 'Ninguna promoción con «${_e.termino.trim()}».' : 'Nada con «${_e.termino.trim()}».')
                      : (_e.conFiltros
                          ? (promos ? 'Ninguna promoción con estos filtros en esta tienda.' : 'Nada con estos filtros en esta tienda.')
                          : (promos
                              ? 'Esta tienda no tiene promociones.'
                              : (_e.esMaterial ? 'Esta tienda no tiene productos de esta solicitud.' : 'Busca el producto por su nombre o su código.'))),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: pal.gris),
                ),
              ),
            );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: _e.resultados.length + 1,
      itemBuilder: (context, i) {
        if (i == _e.resultados.length) {
          if (_e.buscando) return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
          return _e.hayMas ? TextButton(onPressed: () => _e.buscar(_e.termino, mas: true), child: const Text('Ver más')) : const SizedBox.shrink();
        }
        final p = _e.resultados[i];
        final delProd = _e.lineasDe(p);
        final l = delProd.firstOrNull;
        final soloCotizable = p.soloCotizar || !p.enUbicacion;
        final bloqueadoSinStock = !p.agotado && soloCotizable && !(_e.esCotizacion && _e.puedeCotizarSinExistencia);
        // La promoción agotada no entra: el toque dice por qué, con el texto de la web.
        void agotada() => avisoCorto(context, 'La promoción «${p.nombre}» está agotada en esta tienda: no alcanzan sus productos.', mal: true);
        void sinStockAqui() => avisoCorto(context, '«${p.nombre}» no tiene existencia aquí (solo disponible en Cotización).', mal: true);
        return _TarjetaProducto(
          api: _e.api,
          producto: p,
          linea: l,
          lineasProducto: delProd.length,
          cantidadTotal: _e.cantidadTotalDe(p),
          alVerDivision: delProd.length > 1 ? _revisar : null,
          color: _color,
          bloqueadoSinStock: bloqueadoSinStock,
          puedeCotizarSinStock: soloCotizable && _e.esCotizacion && _e.puedeCotizarSinExistencia,
          alAgregar: p.agotado && l == null ? agotada : (bloqueadoSinStock ? sinStockAqui : () => _e.agregar(p)),
          alCambiar: (n) => l == null ? (p.agotado ? agotada() : (bloqueadoSinStock ? sinStockAqui() : _e.agregar(p, n))) : _e.cambiarCantidad(l, n),
        );
      },
    );
  }
}

/// Sin caja abierta no se vende (`SellPosController::create` manda a `cash-register/create`): la tienda y el efectivo
/// con que arranca, y se abre aquí mismo.
class _AbrirCaja extends StatefulWidget {
  const _AbrirCaja({required this.estado, required this.color});

  final PosEstado estado;
  final Color color;

  @override
  State<_AbrirCaja> createState() => _AbrirCajaState();
}

class _AbrirCajaState extends State<_AbrirCaja> {
  final _monto = TextEditingController();
  late int _tienda = widget.estado.ubicacion;
  String? _error;

  @override
  void dispose() {
    _monto.dispose();
    super.dispose();
  }

  Future<void> _abrir() async {
    final t = _monto.text.trim().replaceAll('.', '').replaceAll(',', '.');
    final monto = t.isEmpty ? 0.0 : double.tryParse(t);
    if (monto == null || monto < 0) {
      setState(() => _error = 'Escribe el efectivo con que abres la caja (o déjalo vacío).');
      return;
    }
    setState(() => _error = null);
    try {
      await widget.estado.abrirCaja(_tienda, monto);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión: no se abrió la caja.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.estado;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 28, 18, 24),
      children: [
        Icon(Icons.point_of_sale_rounded, size: 52, color: pal.oscuro(widget.color)),
        const SizedBox(height: 12),
        Text('Tu caja está cerrada', textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 6),
        Text(
          'Para vender hay que abrirla, como en el POS: elige la tienda y escribe el efectivo con que empiezas.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: pal.gris),
        ),
        const SizedBox(height: 22),
        if (e.ubicaciones.length > 1) ...[
          Text('Tienda', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            value: _tienda,
            isExpanded: true,
            decoration: _decoracion(''),
            items: [for (final u in e.ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(aTexto(u['nombre']), overflow: TextOverflow.ellipsis))],
            onChanged: e.cambiaUbicacion ? (v) => setState(() => _tienda = v ?? _tienda) : null,
          ),
          const SizedBox(height: 14),
        ],
        Text('Efectivo inicial', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
        const SizedBox(height: 6),
        TextField(
          controller: _monto,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _decoracion('0,00').copyWith(prefixText: r'$ '),
          onSubmitted: (_) => _abrir(),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: e.abriendoCaja ? null : _abrir,
          style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(48)),
          child: Text(e.abriendoCaja ? '⏳ Abriendo…' : 'Abrir caja'),
        ),
      ],
    );
  }
}

class _ClienteElegido extends StatelessWidget {
  const _ClienteElegido({
    required this.cliente,
    this.generico = false,
    this.alEditar,
    this.compacta = false,
  });

  final Map<String, dynamic>? cliente;
  final bool generico;
  final VoidCallback? alEditar;
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final c = cliente;
    if (c == null) {
      return Text('Elegir el cliente', style: TextStyle(fontSize: 15, color: pal.oscuro(azulGhm), fontWeight: FontWeight.w700));
    }
    if (generico) {
      return Row(
        children: [
          Flexible(
            child: Text(aTexto(c['text']).isEmpty ? 'Cliente genérico' : aTexto(c['text']),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
          ),
          const SizedBox(width: 8),
          Pastilla('Genérico', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFF92400E)),
        ],
      );
    }

    final nombre = aTexto(c['customer_name']).isNotEmpty ? aTexto(c['customer_name']) : aTexto(c['text']);
    final traeFicha = c.containsKey('tax_number') || c.containsKey('address_line_1') || c.containsKey('codigo_cliente') || c.containsKey('balance');
    if (!traeFicha) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(aTexto(c['text']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
          if (aTexto(c['mobile']).isNotEmpty) Text(aTexto(c['mobile']), style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ],
      );
    }

    final codigo = aTexto(c['codigo_cliente']);
    final doc = aTexto(c['tax_number']);
    final tel = aTexto(c['mobile']);
    final dir1 = aTexto(c['address_line_1']);
    final ciudad = aTexto(c['city']);
    final dir = [dir1, if (ciudad.isNotEmpty && !dir1.toLowerCase().contains(ciudad.toLowerCase())) ciudad].join(', ');
    final saldo = aNum(c['balance']);
    final faltan = doc.isEmpty || tel.isEmpty || dir1.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            if (codigo.isNotEmpty) ...[
              const SizedBox(width: 6),
              Pastilla(codigo, fondo: pal.superficie, letra: pal.gris),
            ],
            if (alEditar != null) ...[
              const SizedBox(width: 6),
              InkWell(
                key: const ValueKey('pos_editar_cliente'),
                onTap: alEditar,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: pal.azulPrimario.withAlpha(20),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_user_outlined, size: 13, color: pal.azulPrimario),
                      const SizedBox(width: 3),
                      Text('Verificar datos', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.azulPrimario)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Wrap(
          spacing: 10,
          runSpacing: 2,
          children: [
            _datoCliente(Icons.badge_outlined, doc.isNotEmpty ? doc : 'Sin cédula/RIF', falta: doc.isEmpty),
            _datoCliente(Icons.phone_outlined, tel.isNotEmpty ? tel : 'Sin teléfono', falta: tel.isEmpty),
          ],
        ),
        if (!compacta || dir.isNotEmpty || faltan)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _datoCliente(Icons.place_outlined, dir.isNotEmpty ? dir : 'Sin dirección fiscal', falta: dir1.isEmpty, multilinea: !compacta),
          ),
        if (saldo > 0 || faltan)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (saldo > 0) Pastilla('Saldo a favor: ${usd(saldo)}', fondo: const Color(0xFFD1FAE5), letra: const Color(0xFF065F46)),
                if (faltan) const Pastilla('Faltan datos', fondo: Color(0xFFFEF3C7), letra: Color(0xFF92400E)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _datoCliente(IconData icono, String texto, {bool falta = false, bool multilinea = false}) {
    final color = falta ? pal.oscuro(_ambar) : pal.gris;
    return Row(
      mainAxisSize: multilinea ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1.5), child: Icon(icono, size: 13, color: color)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            texto,
            maxLines: multilinea ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: color, fontWeight: falta ? FontWeight.w700 : FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

/// Los botones de filtro del catálogo a partes iguales, como la fila del POS web: en una sola fila si cada uno tiene sus
/// ~118 dp; si no, cuatro van de dos en dos (`filtros-pos--dos` de la web), que en un teléfono es lo normal.
class _FilaDeFiltros extends StatelessWidget {
  const _FilaDeFiltros({required this.botones});

  final List<Widget> botones;

  static const _separacion = 6.0;

  Widget _fila(List<Widget> de) => Row(
        children: [
          for (var i = 0; i < de.length; i++) ...[
            if (i > 0) const SizedBox(width: _separacion),
            Expanded(child: de[i]),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final n = botones.length;
        if (n <= 3) return _fila(botones);
        if ((c.maxWidth - _separacion * (n - 1)) / n >= 114) return _fila(botones);
        if (n == 4) {
          return Column(
            children: [_fila(botones.sublist(0, 2)), const SizedBox(height: _separacion), _fila(botones.sublist(2))],
          );
        }
        final tresPorFila = (c.maxWidth - _separacion * 2) / 3 >= 104;
        if (tresPorFila) {
          return Column(
            children: [_fila(botones.sublist(0, 3)), const SizedBox(height: _separacion), _fila(botones.sublist(3))],
          );
        }
        return Column(
          children: [
            _fila(botones.sublist(0, 2)),
            const SizedBox(height: _separacion),
            _fila(botones.sublist(2, 4)),
            const SizedBox(height: _separacion),
            _fila(botones.sublist(4)),
          ],
        );
      },
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.icono, required this.child, this.alTocar});

  final IconData icono;
  final Widget child;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: alTocar,
      child: Row(
        children: [
          Icon(icono, color: pal.gris, size: 22),
          const SizedBox(width: 10),
          Expanded(child: child),
          if (alTocar != null) Icon(Icons.chevron_right_rounded, color: pal.gris2),
        ],
      ),
    );
  }
}

class _Imagen extends StatelessWidget {
  const _Imagen(this.url, {this.api, this.lado = 52});

  final Api? api;
  final String url;
  final double lado;

  @override
  Widget build(BuildContext context) {
    final vacio = ColoredBox(color: pal.claro(Color(0xFFF1F5F9)), child: Icon(Icons.inventory_2_outlined, color: pal.gris2));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: lado,
        height: lado,
        child: url.isEmpty
            ? vacio
            : (api != null
                ? FotoProductoCatalogo(api: api!, url: url, fit: BoxFit.cover, vacio: vacio, ancho: lado, alto: lado)
                : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => vacio)),
      ),
    );
  }
}

/// Los precios de una tarjeta, como los rotula el catálogo del POS: los PD/PM del usuario, el del combo o el de la
/// ficha (un pedido sin PD/PM propios se valora con él).
class _PreciosTarjeta extends StatelessWidget {
  const _PreciosTarjeta({required this.producto});

  final ProductoPos producto;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    if (p.combo) {
      // «Combo» se llama «Promoción» desde el 7 nov 2026, y dice cuántas alcanzan y si lleva material POP, como la web.
      return Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          (p.precioCombo ?? 0) > 0
              ? Text('Promoción ${usd(p.precioCombo)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF92400E))))
              : Text('Sin precio', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
          if (p.comboAlcanza != null)
            p.agotado
                ? Pastilla('Agotada', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B)))
                : Pastilla('Alcanzan ${_cantidad(p.comboAlcanza!)}', fondo: pal.claro(const Color(0xFFD1FAE5)), letra: pal.oscuro(const Color(0xFF065F46))),
          if (p.comboPop) Pastilla('Máx. 2 por cliente al mes', fondo: pal.claro(const Color(0xFFFEF3C7)), letra: pal.oscuro(const Color(0xFF92400E))),
        ],
      );
    }
    if (p.precios.isEmpty) {
      return p.precioFicha != null
          ? Text('${usd(p.precioFicha)} · de la ficha', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris))
          : Text('Sin precio', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)));
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final pr in p.precios)
          Pastilla(
            '${aTexto(pr['nombre'])} ${usd(pr['monto'])}',
            fondo: (aTexto(pr['tipo']).startsWith('pd') ? _azulPd : _verdePm).withValues(alpha: 0.1),
            letra: aTexto(pr['tipo']).startsWith('pd') ? _azulPd : _verdePm,
          ),
      ],
    );
  }
}

class _TarjetaProducto extends StatelessWidget {
  const _TarjetaProducto({
    required this.api,
    required this.producto,
    required this.linea,
    required this.color,
    required this.alAgregar,
    required this.alCambiar,
    this.lineasProducto = 1,
    this.cantidadTotal = 0,
    this.alVerDivision,
    this.bloqueadoSinStock = false,
    this.puedeCotizarSinStock = false,
  });

  final Api api;
  final ProductoPos producto;
  final LineaPos? linea;
  final Color color;
  final VoidCallback alAgregar;
  final ValueChanged<double> alCambiar;
  final int lineasProducto;
  final double cantidadTotal;
  final VoidCallback? alVerDivision;
  final bool bloqueadoSinStock;
  final bool puedeCotizarSinStock;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    // Una promoción agotada no se vende ni se pide (`App\Ventas\ComboAgotado`): la tarjeta se apaga, como en la web.
    final apagada = (p.agotado || bloqueadoSinStock) && linea == null;
    final tarjeta = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: linea != null ? color : pal.borde, width: linea != null ? 1.5 : 1)),
      child: Row(
        children: [
          _Imagen(p.imagen, api: api),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text([p.sku, if (p.stockTexto.isNotEmpty) 'Stock: ${p.stockTexto}'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: pal.gris)),
                if (!p.enUbicacion || p.soloCotizar)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (!p.enUbicacion)
                          Pastilla('No en tu ubicación', fondo: pal.claro(const Color(0xFFFEF3C7)), letra: pal.oscuro(const Color(0xFF92400E)))
                        else if (p.soloCotizar && !p.combo)
                          Pastilla('Sin stock', fondo: pal.claro(const Color(0xFFFEE2E2)), letra: pal.oscuro(const Color(0xFF991B1B))),
                        if (puedeCotizarSinStock)
                          Pastilla('Solo cotización', fondo: pal.claro(const Color(0xFFE0F2FE)), letra: pal.oscuro(const Color(0xFF0369A1))),
                      ],
                    ),
                  ),
                const SizedBox(height: 3),
                if (p.costo != null)
                  Text('Costo ${usd(p.costo)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(color)))
                else
                  _PreciosTarjeta(producto: p),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (lineasProducto > 1)
            OutlinedButton(
              onPressed: alVerDivision,
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6)),
              child: Text('${_cantidad(cantidadTotal)} ($lineasProducto lín.)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            )
          else
            linea == null
                ? IconButton.filledTonal(tooltip: apagada ? 'Agotada' : 'Añadir', onPressed: alAgregar, icon: Icon(apagada ? Icons.block_rounded : Icons.add_rounded))
                : _Cantidad(valor: linea!.cantidad, alCambiar: alCambiar),
        ],
      ),
    );
    return apagada ? Opacity(opacity: 0.6, child: tarjeta) : tarjeta;
  }
}

/// «Crédito oficina» → «Oficina», como la casilla de la web al lado de Crédito.
String _sinCredito(String nombre) {
  final t = nombre.replaceFirst(RegExp(r'^cr[eé]dito\s+', caseSensitive: false), '');
  return t.isEmpty ? nombre : '${t[0].toUpperCase()}${t.substring(1)}';
}

/// − n + ; tocar el número deja escribirlo (con coma o punto).
class _Cantidad extends StatelessWidget {
  const _Cantidad({required this.valor, required this.alCambiar});

  final double valor;
  final ValueChanged<double> alCambiar;

  Future<void> _escribir(BuildContext context) async {
    final ctl = TextEditingController(text: _cantidad(valor));
    final n = await showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cantidad'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '0'),
          onSubmitted: (t) => Navigator.of(c).pop(double.tryParse(t.trim().replaceAll(',', '.'))),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(c).pop(double.tryParse(ctl.text.trim().replaceAll(',', '.'))), child: const Text('Listo')),
        ],
      ),
    );
    ctl.dispose();
    if (n != null && n >= 0) alCambiar(n);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(tooltip: 'Restar', visualDensity: VisualDensity.compact, onPressed: () => alCambiar(valor - 1), icon: const Icon(Icons.remove_circle_outline_rounded)),
        InkWell(
          onTap: () => _escribir(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(_cantidad(valor), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
          ),
        ),
        IconButton(tooltip: 'Sumar', visualDensity: VisualDensity.compact, onPressed: () => alCambiar(valor + 1), icon: const Icon(Icons.add_circle_outline_rounded)),
      ],
    );
  }
}

/// La búsqueda de clientes del POS (`pos/clientes`), en la tienda elegida.
class _BuscarCliente extends StatefulWidget {
  const _BuscarCliente({required this.estado});

  final PosEstado estado;

  @override
  State<_BuscarCliente> createState() => _BuscarClienteState();
}

class _BuscarClienteState extends State<_BuscarCliente> {
  final _q = TextEditingController();
  Timer? _espera;
  List<Map<String, dynamic>> _lista = [];
  bool _buscando = false;
  String? _error;
  int _n = 0;

  @override
  void initState() {
    super.initState();
    _buscarAhora();
  }

  @override
  void dispose() {
    _q.dispose();
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _buscarAhora() async {
    final n = ++_n;
    setState(() {
      _buscando = true;
      _error = null;
    });
    try {
      final l = await widget.estado.buscarClientes(_q.text);
      if (!mounted || n != _n) return;
      setState(() {
        _lista = l;
        _buscando = false;
      });
    } on ApiError catch (e) {
      if (!mounted || n != _n) return;
      setState(() {
        _buscando = false;
        _error = e.sinRed ? 'Sin conexión.' : e.mensaje;
      });
    }
  }

  /// Abre «Cliente nuevo» con lo que ya escribió en la búsqueda y, si lo guarda, lo deja elegido.
  Future<void> _nuevo() async {
    final c = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => ClienteNuevoPantalla(estado: widget.estado, sugerido: _q.text)),
    );
    if (c != null && c.isNotEmpty && mounted) Navigator.of(context).pop(c);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _q,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Nombre, teléfono, código o RIF…',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: pal.superficie,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      onChanged: (_) {
                        _espera?.cancel();
                        _espera = Timer(const Duration(milliseconds: 350), _buscarAhora);
                      },
                    ),
                  ),
                  // El «+» del POS web (27 oct 2026): registrar al cliente sin salir del pedido.
                  if (widget.estado.puedeCrearCliente) ...[
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Cliente nuevo',
                      onPressed: _nuevo,
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                    ),
                  ],
                ],
              ),
            ),
            if (_buscando) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: TextStyle(color: pal.oscuro(_rojo)))),
            Flexible(
              child: _lista.isEmpty && !_buscando
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Ningún cliente con eso en esta tienda.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
                          if (widget.estado.puedeCrearCliente) ...[
                            const SizedBox(height: 12),
                            FilledButton.tonalIcon(
                              onPressed: _nuevo,
                              icon: const Icon(Icons.person_add_alt_1_rounded),
                              label: const Text('Registrar cliente nuevo'),
                            ),
                          ],
                        ],
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _lista.length,
                      itemBuilder: (context, i) {
                        final c = _lista[i];
                        final sub = [
                          if (aTexto(c['tax_number']).isNotEmpty) aTexto(c['tax_number']),
                          if (aTexto(c['mobile']).isNotEmpty) aTexto(c['mobile']),
                          if (aNum(c['balance']) > 0) 'Saldo: ${usd(c['balance'])}',
                        ].join(' · ');
                        return ListTile(
                          leading: const Icon(Icons.person_outline_rounded),
                          title: Text(aTexto(c['text']), maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: sub.isEmpty ? null : Text(sub),
                          onTap: () => Navigator.of(context).pop(c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Revisar lo elegido y enviar. En el pedido, cada línea y el total son los del servidor (`pos/carrito`), con la
/// negociación y el descuento.
class _Revisar extends StatefulWidget {
  const _Revisar({required this.estado, required this.color, required this.elegirCliente, this.editarCliente});

  final PosEstado estado;
  final Color color;
  final Future<void> Function() elegirCliente;
  final Future<void> Function()? editarCliente;

  @override
  State<_Revisar> createState() => _RevisarState();
}

class _RevisarState extends State<_Revisar> {
  late final _nota = TextEditingController(text: widget.estado.nota);
  late final _descuento = TextEditingController(text: widget.estado.descuentoPct > 0 ? _cantidad(widget.estado.descuentoPct) : '');
  late final _dias = TextEditingController(text: widget.estado.dias?.toString() ?? '');
  List<String> _errores = const [];

  PosEstado get _e => widget.estado;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    // Después del primer cuadro: avisar a la pantalla de debajo mientras se construye esta no se puede.
    if (_e.conCarrito && _e.carrito == null) WidgetsBinding.instance.addPostFrameCallback((_) => _e.recalcular());
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _nota.dispose();
    _descuento.dispose();
    _dias.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  String _etiquetaImpuestoElegido() {
    final id = _e.taxRateId;
    if (id == null) return 'Ninguno';
    final op = _e.opcionesImpuesto.where((o) => aInt(o['id']) == id).firstOrNull;
    final nombre = op != null ? aTexto(op['nombre']) : aTexto(_e.impuestoCalculado['nombre']);
    final pct = op != null ? aNum(op['pct']) : aNum(_e.impuestoCalculado['pct']);
    if (nombre.isEmpty) return pct > 0 ? _pct(pct) : 'Ninguno';
    return nombre.contains('%') || pct <= 0 ? nombre : '$nombre (${_pct(pct)})';
  }

  Future<void> _elegirImpuesto() async {
    final elegido = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: pal.tarjeta,
      builder: (c) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.75),
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Impuesto del pedido', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              ListTile(
                key: const ValueKey('pos_impuesto_opcion_0'),
                title: Text('Ninguno', style: TextStyle(color: pal.tinta, fontWeight: _e.taxRateId == null ? FontWeight.w800 : FontWeight.w500)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('0 %', style: TextStyle(fontSize: 13, color: pal.gris)),
                    if (_e.taxRateId == null) ...[
                      const SizedBox(width: 8),
                      Icon(Icons.check_rounded, color: pal.azulPrimario, size: 20),
                    ],
                  ],
                ),
                onTap: () => Navigator.of(c).pop(0),
              ),
              for (final o in _e.opcionesImpuesto)
                Builder(builder: (_) {
                  final id = aInt(o['id']);
                  final activo = _e.taxRateId == id;
                  return ListTile(
                    key: ValueKey('pos_impuesto_opcion_$id'),
                    title: Text(aTexto(o['nombre']), style: TextStyle(color: pal.tinta, fontWeight: activo ? FontWeight.w800 : FontWeight.w500)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_pct(aNum(o['pct'])), style: TextStyle(fontSize: 13, color: pal.gris, fontWeight: FontWeight.w600)),
                        if (activo) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.check_rounded, color: pal.azulPrimario, size: 20),
                        ],
                      ],
                    ),
                    onTap: () => Navigator.of(c).pop(id),
                  );
                }),
            ],
          ),
        ),
      ),
    );
    if (elegido != null) _e.cambiarImpuesto(elegido == 0 ? null : elegido);
  }

  Future<void> _enviar() async {
    if (_e.conCarrito && (_e.calculando || _e.carrito == null)) {
      await _e.recalcular();
    }
    final faltan = _e.faltantes();
    if (faltan.isNotEmpty) {
      setState(() => _errores = faltan);
      return;
    }
    setState(() => _errores = const []);
    if (_e.esVenta) {
      // La venta sigue en el cobro; vuelve con el mensaje si se finalizó.
      final msg = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosCobroPantalla(estado: _e, color: widget.color)));
      if (msg != null && mounted) Navigator.of(context).pop(_e.facturando ? _mensajeFacturado() : msg);
      return;
    }
    // «Pedido sin descuento» (29 oct 2026, Marcos; el mismo aviso de la web): al CREAR un pedido que no lleva ningún
    // descuento. No en la cotización ni en las solicitudes de POP y de comodato, que no llevan descuentos.
    if (_e.tipo == 'pedido' && _e.sinDescuento) {
      final hacer = await _avisoSinDescuento();
      if (hacer != true || !mounted) return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final msg = await _e.guardar();
      if (!mounted) return;
      await avisarEnvioRepetido(context, _e.avisoEnvio);
      if (!mounted) return;
      final pedOffline = _e.encoladoOffline ? _e.ultimoPedidoOffline : null;
      if (pedOffline != null) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text('${pedOffline.etiquetaTipo} guardada sin conexión.'),
            action: SnackBarAction(
              label: 'Compartir PDF',
              onPressed: () => PdfComprobanteOffline.compartirPedido(pedOffline),
            ),
          ),
        );
      }
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      // Reintentar no lo duplica: va con la misma clave de envío (`PosEstado.claveEnvio`).
      if (mounted) setState(() => _errores = [e.sinRed ? 'Sin conexión: no se envió. Inténtalo otra vez.' : e.mensaje]);
    }
  }

  /// El aviso, con los textos de la web: «Corregir» vuelve al pedido (false) y «Hacer pedido» lo envía igual (true).
  Future<bool?> _avisoSinDescuento() => showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, size: 40, color: pal.oscuro(const Color(0xFFD97706))),
          title: const Text('Pedido sin descuento'),
          content: const Text(
            'Está haciendo su pedido sin descuento aplicado. Los descuentos escritos en la observación ya no serán procesados. ¡Atentos!',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Corregir')),
            FilledButton(
              onPressed: () => Navigator.of(d).pop(true),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
              child: const Text('Hacer pedido'),
            ),
          ],
        ),
      );

  String _mensajeFacturado() {
    final factura = aTexto(_e.ventaHecha?['folio']);
    return 'Pedido ${_e.folio} facturado${factura.isEmpty ? '' : ': factura $factura'}.';
  }

  /// «Totalizar Pedido» del POS web: la factura queda por cobrar, a los días del pedido. Se pregunta antes.
  Future<void> _aCredito() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Facturar a crédito?'),
        content: Text(
          'La factura queda por cobrar${(_e.dias ?? 0) > 0 ? ', a ${_e.dias} días' : ''}, sin pasar por la caja'
          '${_e.total == null ? '' : ': ${usd(_e.total)}'}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Facturar a crédito')),
        ],
      ),
    );
    if (si == true && mounted) await _facturarSinCobro();
  }

  /// Facturar sin cobro: a crédito o, en una solicitud de POP o de comodato, en 0. Con la sobreventa, el POS pide
  /// confirmar si se factura más de lo que hay, como al vender.
  Future<void> _facturarSinCobro({bool confirmarStock = false}) async {
    if (_e.calculando || _e.carrito == null) await _e.recalcular();
    final faltan = _e.faltantes();
    if (faltan.isNotEmpty) {
      setState(() => _errores = faltan);
      return;
    }
    setState(() => _errores = const []);
    try {
      final venta = await _e.finalizarVenta(confirmarStock: confirmarStock, aCredito: true);
      if (!mounted) return;
      await avisarEnvioRepetido(context, _e.avisoEnvio);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _FacturaHecha(estado: _e, venta: venta, color: widget.color)));
      if (mounted) Navigator.of(context).pop(_mensajeFacturado());
    } on ApiError catch (e) {
      if (!mounted) return;
      if (aTexto(e.cuerpo?['codigo']) == 'stock') {
        final si = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('¿Facturar igual?'),
            content: Text(e.mensaje),
            actions: [
              TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Revisar')),
              TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Facturar igual')),
            ],
          ),
        );
        if (si == true) await _facturarSinCobro(confirmarStock: true);
        return;
      }
      // Sin respuesta no se sabe si `store()` llegó a guardarla, pero reintentar ya no factura dos veces: va con la
      // misma clave de envío y, si había llegado, el servidor contesta la de la primera vez.
      setState(() => _errores = [
            e.sinRed
                ? 'Sin conexión: no sabemos si la factura quedó registrada. Vuelve a intentarlo: si ya había llegado, no se factura dos veces.'
                : e.mensaje,
          ]);
    }
  }

  /// El botón (o los dos) del pie: cobrar en caja y, con el botón del rol, a crédito; un POP o un comodato, en 0.
  Widget _pieFacturar() {
    final listo = !_e.guardando && _e.lineas.isNotEmpty;
    final grande = FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(46));
    if (_e.materialPedido != null) {
      return FilledButton(
        onPressed: listo ? _facturarSinCobro : null,
        style: grande,
        child: Text(_e.guardando ? '⏳ Facturando…' : 'Facturar en 0'),
      );
    }
    final cobrar = FilledButton(
      onPressed: listo ? _enviar : null,
      style: grande,
      child: Text(_e.guardando ? '⏳ Facturando…' : (_e.total == null ? 'Cobrar' : 'Cobrar ${usd(_e.total)}')),
    );
    if (!_e.puedeCredito) return cobrar;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: listo ? _aCredito : null,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), foregroundColor: pal.oscuro(widget.color)),
            child: const Text('A crédito'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 2, child: cobrar),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final carrito = _e.carrito;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        title: Text(_e.facturando ? 'Facturar ${_e.folio}' : (_e.esVenta ? 'Revisar la venta' : 'Revisar y enviar')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_errores.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: pal.claro(Color(0xFFFDEEED)), borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final e in _errores) Text(e, style: TextStyle(fontSize: 13.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))],
              ),
            ),
          if (_e.carritoEstimado)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFEF3C7)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.claro(const Color(0xFFF59E0B))),
              ),
              child: Text(
                '📡 Sin conexión: precios y totales estimados con el catálogo guardado en el teléfono. Al volver internet se enviará y el servidor calculará los montos definitivos.',
                style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF92400E)), fontWeight: FontWeight.w600),
              ),
            ),
          Material(
            color: pal.tarjeta,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              // El cliente de la factura de un pedido (o de un pedido desde cotización) es fijo.
              onTap: _e.facturando || _e.desdeCotizacion ? null : widget.elegirCliente,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_e.nombre, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(widget.color))),
                    if (_e.desdeCotizacion || _e.editandoCotizacion)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Pastilla(
                          _e.editandoCotizacion
                              ? '✏️ Editando ${_e.folioCotizacion}'
                              : '📄 Desde cotización ${_e.folioCotizacion}',
                          fondo: _e.editandoCotizacion ? const Color(0xFFCCFBF1) : const Color(0xFFE0F2FE),
                          letra: _e.editandoCotizacion ? const Color(0xFF0F766E) : const Color(0xFF0369A1),
                        ),
                      ),
                    const SizedBox(height: 6),
                    _ClienteElegido(
                      cliente: _e.cliente,
                      generico: _e.clienteEsGenerico,
                      alEditar: _e.cliente != null && !_e.clienteEsGenerico && _e.puedeEditarCliente ? widget.editarCliente : null,
                    ),
                    const SizedBox(height: 4),
                    Text(_e.nombreUbicacion, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    if (_e.facturando) ..._sellosDelPedido(),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final l in _e.lineas) _e.conCarrito ? _LineaPedido(estado: _e, linea: l) : _lineaMaterial(l),
          if (_e.facturando && _e.materialPedido != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Costo interno total ${usd(_e.lineas.fold<double>(0, (a, l) => a + aNum(l.calculada?['costo'] ?? l.producto.costo) * l.cantidad))} · para el cliente vale 0',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2),
              ),
            ),
          if (_e.lineas.isEmpty)
            Text(
              _e.facturando ? 'Quitaste todos los productos del pedido: vuelve atrás y ábrelo otra vez.' : 'No hay productos: vuelve atrás y elige alguno.',
              style: TextStyle(color: pal.gris),
            ),
          if (_e.esMaterial)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Costo interno total ${usd(_e.costoTotal)} · para el cliente vale 0', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2)),
            ),
          if (_e.tipo == 'comodato') ..._bloqueComodatoPlazo(),
          if (_e.conCarrito) ..._negociacionYTotales(carrito),
          const SizedBox(height: 14),
          Text('Nota (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
          const SizedBox(height: 6),
          TextField(
            controller: _nota,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: _decoracion(_e.esVenta ? 'Sale en la factura…' : (_e.esPedido ? 'Entrega, condiciones…' : 'Para qué es, dónde va…')),
            onChanged: _e.cambiarNota,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
          child: _e.facturando
              ? _pieFacturar()
              : FilledButton(
                  onPressed: _e.guardando || _e.lineas.isEmpty ? null : _enviar,
                  style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(46)),
                  child: Text(_e.guardando
                      ? '⏳ Enviando…'
                      : (_e.esVenta
                          ? (_e.total == null ? 'Cobrar' : 'Cobrar ${usd(_e.total)}')
                          : (_e.editandoCotizacion ? 'Guardar cambios' : (_e.esCotizacion ? 'Guardar cotización' : (_e.esPedido ? 'Agendar pedido' : 'Enviar solicitud'))))),
                ),
        ),
      ),
    );
  }

  static const _plazosComodato = [
    ('indefinido', 'Indefinido (mientras trabaje con GHM)'),
    ('2_dias', '2 días'),
    ('7_dias', '7 días'),
    ('15_dias', '15 días'),
    ('1_mes', '1 mes'),
    ('3_meses', '3 meses'),
    ('6_meses', '6 meses'),
    ('1_anio', '1 año'),
    ('fecha', 'Fecha específica…'),
  ];

  List<Widget> _bloqueComodatoPlazo() {
    final ret = _e.comodatoRetorno;
    final textoFecha = ret == null ? 'Elegir fecha de retorno' : '${'${ret.day}'.padLeft(2, '0')}/${'${ret.month}'.padLeft(2, '0')}/${ret.year}';
    return [
      const SizedBox(height: 12),
      Text('⏱ Duración del préstamo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        key: const ValueKey('comodato_plazo_dropdown'),
        initialValue: _e.comodatoPlazo,
        isExpanded: true,
        decoration: _decoracion('Duración del comodato'),
        items: [
          for (final (clave, nombre) in _plazosComodato)
            DropdownMenuItem(value: clave, child: Text(nombre, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) {
          if (v != null) _e.cambiarComodatoPlazo(v);
        },
      ),
      if (_e.comodatoPlazo == 'fecha') ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const ValueKey('comodato_retorno_btn'),
          onPressed: () async {
            final hoy = DateTime.now();
            final elegida = await showDatePicker(
              context: context,
              initialDate: ret ?? hoy.add(const Duration(days: 7)),
              firstDate: hoy,
              lastDate: DateTime(hoy.year + 5),
            );
            if (elegida != null) _e.cambiarComodatoRetorno(elegida);
          },
          icon: const Icon(Icons.calendar_today_rounded, size: 18),
          label: Text(textoFecha),
        ),
      ],
    ];
  }

  /// Lo que dice de este pedido la cabecera: que se cobra lo aprobado, o que es material a 0.
  List<Widget> _sellosDelPedido() {
    final mat = _e.materialPedido;
    return [
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (mat == 'pop') const Pastilla('🎁 POP · 0 al cliente', fondo: Color(0xFFF3E8FF), letra: Color(0xFF6D28D9)),
          if (mat == 'comodato') const Pastilla('🤝 Comodato · 0 al cliente', fondo: Color(0xFFCCFBF1), letra: Color(0xFF0F766E)),
          if (_e.bloqueado && mat == null) const Pastilla('🔒 Autorizado: se cobra lo aprobado', fondo: Color(0xFFFEF3C7), letra: Color(0xFF92400E)),
        ],
      ),
    ];
  }

  Widget _lineaMaterial(LineaPos l) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.producto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text('Costo ${usd((l.producto.costo ?? 0) * l.cantidad)}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
              ],
            ),
          ),
          _Cantidad(valor: l.cantidad, alCambiar: (n) => _e.cambiarCantidad(l, n)),
          IconButton(tooltip: 'Quitar', onPressed: () => _e.quitar(l), icon: Icon(Icons.delete_outline_rounded, color: pal.oscuro(_rojo))),
        ],
      ),
    );
  }

  List<Widget> _negociacionYTotales(Map<String, dynamic>? carrito) {
    final d = aMapa(carrito?['descuento']);
    final imp = aMapa(carrito?['impuesto']);
    final tope = d['tope'];
    // Al facturar un pedido, el descuento de la factura solo lo cambia el Admin (`editable`); los demás ven el del pedido.
    final puede = _e.facturando ? aBool(d['editable']) : _e.puedeDescuento;
    // Por qué no se puede (un servidor de antes solo dice `en_general`).
    final bloqueado = aTexto(d['bloqueado']).isNotEmpty ? aTexto(d['bloqueado']) : (aBool(d['en_general']) ? 'general' : '');
    // Lo escrito se olvidó con el modo (`PosEstado._aplicar`): la caja también se vacía, después de este cuadro.
    if (bloqueado.isNotEmpty && _descuento.text.isNotEmpty && !_e.facturando) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _descuento.clear();
      });
    }
    return [
      if (_e.errorCarrito != null)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_e.errorCarrito!, style: TextStyle(fontSize: 13, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
      // La negociación de la factura de un pedido es la suya: se enseña, no se elige.
      if (_e.facturando && _e.materialPedido == null) ...[
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'Negociación del pedido: ${_e.etiquetaNegociacion} · '
            '${_e.esMixta ? 'Pago múltiple (BCV + Divisa por producto)' : (_e.moneda == 'bcv' ? 'pago en Bs a tasa BCV' : 'pago en divisas')}'
            '${(_e.dias ?? 0) > 0 ? ' · a ${_e.dias} días' : ''}',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
        ),
        if (_e.esMixta) _ResumenMixta(bcv: _e.tramoBcv, divisa: _e.tramoDivisa),
      ],
      if (!_e.facturando && _e.negociacionVisible) ...[
        const SizedBox(height: 6),
        Text('Negociación', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: SegmentedButton<String>(
                key: const ValueKey('pos_neg_condicion'),
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                  textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                segments: const [
                  ButtonSegment(value: 'contado', label: Text('Contado', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: 'credito', label: Text('Crédito', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                ],
                selected: {_e.condicion},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _e.cambiarNegociacion(condicion: s.first),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 3,
              child: SegmentedButton<String>(
                key: const ValueKey('pos_neg_moneda'),
                style: const ButtonStyle(
                  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
                  textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                segments: const [
                  ButtonSegment(value: 'divisa', label: Text('Divisa', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: 'bcv', label: Text('BCV', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                  ButtonSegment(value: 'mixta', label: Text('Mixto', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis)),
                ],
                selected: {_e.moneda},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _e.cambiarNegociacion(moneda: s.first),
              ),
            ),
          ],
        ),
        // Las tres casillas del contado (26 oct 2026, la barra de la web) y, con Crédito, «Oficina» (7 nov 2026): una o
        // ninguna, de la condición elegida.
        if (_e.modalidadesDeLaCondicion.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in _e.modalidadesDeLaCondicion)
                  ChoiceChip(
                    // La web la rotula «Oficina» al lado de Crédito: el nombre entero sale en la línea de abajo.
                    label: Text(_e.condicion == 'credito' ? _sinCredito(aTexto(m['nombre'])) : aTexto(m['nombre'])),
                    selected: _e.modalidad == aTexto(m['clave']),
                    showCheckmark: false,
                    onSelected: (_) => _e.cambiarModalidad(aTexto(m['clave'])),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${_e.etiquetaNegociacion} · ${_e.esMixta ? 'Pago múltiple (BCV + Divisa por producto)' : (_e.moneda == 'bcv' ? 'pago en Bs a tasa BCV' : 'pago en divisas')}'
            '${aNum(carrito?['negociacion_pct']) > 0 ? ' · descuento del día hasta ${_pct(aNum(carrito!['negociacion_pct']))}' : ''}',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
        ),
        if (_e.esMixta) _ResumenMixta(bcv: _e.tramoBcv, divisa: _e.tramoDivisa),
        // Prepagado y Contado oficina: al agendarlo, facturación recibe el aviso para registrar el cobro en CxC2.
        if (_e.condicion == 'contado' && _e.modalidadConCobro && _e.tipo == 'pedido')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${_e.nombreModalidad}: al agendarlo, facturación registra el cobro en CxC2.',
                style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF1D4ED8)))),
          ),
        // Crédito oficina: no pasa por el gerente; lo aprueba Dirección y el cliente lo retira en la oficina.
        if (_e.creditoOficina && _e.tipo == 'pedido')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('🏛️ Crédito oficina: lo aprueba Dirección, y el cliente lo retira en la oficina.',
                style: TextStyle(fontSize: 12.5, color: pal.oscuro(_violeta), fontWeight: FontWeight.w600)),
          ),
      ],
      if (!_e.facturando && _e.condicion == 'credito' && _e.puedeDias) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: Text('Días de crédito', style: TextStyle(fontSize: 14, color: pal.tinta))),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _dias,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.end,
                decoration: _decoracion(aTexto(_e.cliente?['pay_term_number']).isEmpty ? '0' : aTexto(_e.cliente?['pay_term_number'])),
                onChanged: (t) => _e.cambiarDias(int.tryParse(t.trim())),
              ),
            ),
          ],
        ),
      ],
      _PanelDescuentos(estado: _e),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
        child: Column(
          children: [
            _Total('Subtotal', carrito == null ? '—' : usd(carrito['subtotal'])),
            // El del pedido, que quien factura no toca (autorizado: «se cobra lo que el gerente aprobó»).
            if (_e.facturando && !puede && aNum(d['pct']) > 0)
              _Total('Descuento del pedido (${_pct(aNum(d['pct']))})', '−${usd(d['monto'])}'),
            if (_e.facturando && aBool(d['recortado']))
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'El pedido llevaba ${_pct(aNum(d['del_pedido']))} de descuento; en esta negociación tu tope es ${_pct(aNum(d['pct']))}, '
                  'y es lo que se guarda.',
                  style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A))),
                ),
              ),
            // Con un modo de descuento el de la factura queda en 0 y no se suma, como en la web (30 oct 2026): en
            // «General» o «Por producto» el descuento va por línea.
            if (puede && bloqueado.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  bloqueado == 'mixta'
                      ? 'En «Pago múltiple» no se permite descuento general: usa solo «Descuento por producto».'
                      : (bloqueado == 'general'
                          ? 'Descuento de la factura: en descuento general va por línea, así que queda en 0.'
                          : (bloqueado == 'producto'
                              ? 'Descuento de la factura: con «Por producto» el descuento va en cada línea, así que queda en 0.'
                              : (bloqueado == 'propio'
                                  ? 'Descuento de la factura: hay productos con descuento propio o de marca; usa «General» o «Por producto» para respetar cada regla.'
                                  : 'Descuento de la factura: hay productos con descuento, así que queda en 0.'))),
                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                ),
              )
            // El descuento de toda la factura, hasta su tope (27 oct 2026: también el Admin tiene uno; con tope 0 no
            // sale, como el que no tiene el permiso).
            else if (puede && (tope == null || aNum(tope) > 0))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Descuento${tope == null ? '' : ' (máx. ${_pct(aNum(tope))})'}',
                        style: TextStyle(fontSize: 14, color: pal.tinta),
                      ),
                    ),
                    SizedBox(
                      width: 80,
                      child: TextField(
                        controller: _descuento,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        textAlign: TextAlign.end,
                        decoration: _decoracion('0').copyWith(suffixText: '%'),
                        onChanged: (t) => _e.cambiarDescuento(double.tryParse(t.trim().replaceAll(',', '.')) ?? 0),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(width: 90, child: Text(carrito == null ? '—' : '−${usd(d['monto'])}', textAlign: TextAlign.end, style: TextStyle(fontSize: 14, color: pal.tinta))),
                  ],
                ),
              ),
            if (puede && bloqueado.isEmpty && aNum(d['pedido']) > aNum(d['pct']) + 0.001)
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Se aplica ${_pct(aNum(d['pct']))}: es lo más que permite esta negociación.', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A)))),
              ),
            if (_e.impuestoHabilitado)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: InkWell(
                  key: const ValueKey('pos_impuesto_selector'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: _elegirImpuesto,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text('Impuesto del pedido (+)', style: TextStyle(fontSize: 14, color: pal.tinta)),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(Icons.edit_outlined, size: 15, color: pal.azulPrimario),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _etiquetaImpuestoElegido(),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _e.taxRateId != null ? FontWeight.w700 : FontWeight.w500,
                                  color: _e.taxRateId != null ? pal.azulPrimario : pal.gris,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 90,
                          child: Text(
                            carrito == null ? '—' : (aNum(imp['monto']) > 0 ? '+${usd(imp['monto'])}' : usd(0)),
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: aNum(imp['monto']) > 0 ? FontWeight.w700 : FontWeight.w400,
                              color: pal.tinta,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (carrito != null && aNum(imp['monto']) > 0)
              _Total(
                'Impuesto (${aTexto(imp['nombre']).isNotEmpty ? aTexto(imp['nombre']) : _pct(aNum(imp['pct']))})',
                '+${usd(imp['monto'])}',
              ),
            const Divider(height: 18),
            _Total(_e.calculando ? 'Total (calculando…)' : 'Total', carrito == null ? '—' : usd(carrito['total']), fuerte: true),
            if (carrito != null && aNum(aMapa(_e.descuentos['pronto_pago'])['monto']) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Expanded(child: Text('Si paga a tiempo (Desc. 2)', style: TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600))),
                    Text(
                      usd(aNum(carrito['total']) - aNum(aMapa(_e.descuentos['pronto_pago'])['monto'])),
                      style: TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }
}

/// La factura del pedido, hecha sin pasar por el cobro (a crédito, o el material en 0): el pedido ya está Facturado y la
/// factura trae su enlace para verla, imprimirla o mandarla, como al vender.
class _FacturaHecha extends StatelessWidget {
  const _FacturaHecha({required this.estado, required this.venta, required this.color});

  final PosEstado estado;
  final Map<String, dynamic> venta;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final url = aTexto(venta['url']);
    final mat = estado.materialPedido;
    final factura = aTexto(venta['folio']);
    return Scaffold(
      backgroundColor: pal.fondo,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            children: [
              const Spacer(),
              Icon(Icons.check_circle_rounded, size: 76, color: pal.oscuro(_verdePm)),
              const SizedBox(height: 14),
              Text('Pedido facturado', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 6),
              Text(
                ['Pedido ${estado.folio}', if (factura.isNotEmpty) 'Factura $factura'].join(' · '),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: pal.tinta2, fontWeight: FontWeight.w600),
              ),
              Text(usd(venta['total']), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              const SizedBox(height: 8),
              Text(
                mat == 'pop'
                    ? 'En 0 para el cliente: queda en Material POP.'
                    : (mat == 'comodato' ? 'En 0 para el cliente: queda en Comodatos, a su nombre.' : 'A crédito: la factura queda por cobrar.'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: pal.gris),
              ),
              const Spacer(),
              if (url.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => abrirEnlace(context, url),
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: const Text('Ver la factura'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(backgroundColor: color, minimumSize: const Size.fromHeight(48)),
                child: const Text('Listo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El panel de descuentos del POS web (`descuento_panel`), con lo que calculó el servidor (`App\PosApp\Descuentos`):
/// el modo, «Descuento automático», el Desc.1 general y el Desc.2 de pronto pago del cliente especial.
class _PanelDescuentos extends StatelessWidget {
  const _PanelDescuentos({required this.estado});

  final PosEstado estado;

  static const _nombres = {'ninguno': 'Ninguno', 'producto': 'Por producto', 'general': 'General'};

  @override
  Widget build(BuildContext context) {
    final d = estado.descuentos;
    if (!aBool(d['visible'])) return const SizedBox.shrink();
    final modos = [for (final m in (d['modos'] is List ? d['modos'] as List : const [])) aTexto(m)];
    final modoServidor = aTexto(d['modo']);
    final modoOptimista = estado.modoDescuento;
    final modo = modoOptimista != null && modos.contains(modoOptimista) ? modoOptimista : modoServidor;
    final auto = aMapa(d['automatico']);
    final d1 = aMapa(d['desc1']);
    final esp = aMapa(d['especial']);
    final prontoPago = aNum(aMapa(d['pronto_pago'])['monto']);
    final excepciones = [for (final x in (d['excepciones'] is List ? d['excepciones'] as List : const [])) aTexto(x)];
    final buenas = estado.lineas.where((l) => aTexto(l.calculada?['error']).isEmpty).toList();
    final conPropio = buenas.where((l) => aNum(aMapa(l.calculada?['dto'])['propio']) > 0).length;
    final sinPropio = buenas.length - conPropio;
    final nota = TextStyle(fontSize: 12.5, color: pal.gris);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 18, color: pal.oscuro(_ambar)),
              const SizedBox(width: 6),
              Expanded(child: Text('Descuentos', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2))),
              if (aBool(auto['puede'])) ...[
                Text('Automático', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                Switch(value: estado.automatico, onChanged: estado.cambiarAutomatico),
              ] else
                const SizedBox(height: 40),
            ],
          ),
          if (modos.isNotEmpty)
            SegmentedButton<String>(
              segments: [for (final m in modos) ButtonSegment(value: m, label: Text(_nombres[m] ?? m))],
              selected: {modos.contains(modo) ? modo : modos.first},
              showSelectedIcon: false,
              onSelectionChanged: (s) => estado.cambiarModoDescuento(s.first),
            ),
          if (aBool(d['forzado']))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Contado + BCV: pasó a descuento general, hasta ${_pct(aNum(d1['tope']))} (el descuento del vendedor del día). Puedes cambiar a «Por producto».', style: nota),
            ),
          if (estado.esMixta)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('En Pago múltiple no se permite descuento general: usa solo descuento por producto.', style: nota),
            ),
          if (modo == 'producto')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                estado.automatico
                    ? 'Los productos con descuento de su marca o propio ya lo llevan; en cada uno puedes escribir otro, hasta su máximo.'
                    : 'Escribe el Dto % en cada producto, hasta su máximo.',
                style: nota,
              ),
            ),
          if (modo == 'general') ...[
            if (aBool(d1['visible']))
              _FilaPct(
                titulo: 'Desc. 1',
                detalle: 'máx. ${_pct(aNum(d1['tope']))}${aBool(d1['del_dia']) ? ' del día' : ''}',
                valor: estado.desc1Pct == null ? null : aNum(d1['pct']),
                pendiente: estado.calculando,
                alCambiar: estado.cambiarDesc1,
                alTerminar: () => estado.recalcular(),
              ),
            if (aBool(esp['activo']))
              _FilaPct(
                titulo: 'Desc. 2 pronto pago',
                detalle: 'máx. ${_pct(aNum(esp['tope']))} · cliente especial',
                valor: aNum(esp['pct']),
                pendiente: estado.calculando,
                alCambiar: estado.cambiarDesc2,
                alTerminar: () => estado.recalcular(),
                color: _verdePm,
              ),
            if (aNum(d['general_pct']) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  sinPropio > 0
                      ? 'Aplicado por línea: ${_pct(aNum(d['general_pct']))}'
                      : 'No aplica el general: todos los productos tienen descuento propio o de marca.',
                  style: nota,
                ),
              )
            else if (conPropio > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Los productos con descuento propio o de marca conservarán su propio % (producto > marca > general).', style: nota),
              ),
            if (excepciones.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Sin descuento general (mantienen el de su marca o el del producto): ${excepciones.join(' · ')}',
                  style: TextStyle(fontSize: 12, color: pal.oscuro(_rojo)),
                ),
              ),
          ],
          if (aBool(esp['marcado']) && !aBool(esp['activo']))
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Cliente con descuento especial: es a tasa BCV, en divisas no aplica.', style: nota),
            ),
          if (prontoPago > 0)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: pal.claro(Color(0xFFE8F5EC)), borderRadius: BorderRadius.circular(10)),
              child: Text(
                'Desc. 2 pronto pago: ${usd(prontoPago)}. No rebaja la factura: se descuenta al cobrar si paga a tiempo'
                '${estado.esVenta ? ' (en caja puede pagar el total menos este monto)' : ''}.',
                style: TextStyle(fontSize: 12.5, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un % del panel: su título, su máximo y el campo.
class _FilaPct extends StatelessWidget {
  const _FilaPct({
    required this.titulo,
    required this.detalle,
    required this.valor,
    required this.alCambiar,
    this.pendiente = false,
    this.alTerminar,
    Color? color,
  }) : _color = color;

  final String titulo;
  final String detalle;
  final double? valor;
  final ValueChanged<double?> alCambiar;
  final bool pendiente;
  final VoidCallback? alTerminar;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.tinta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 14, color: pal.oscuro(color), fontWeight: FontWeight.w600)),
                Text(detalle, style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
          ),
          _CampoPct(valor: valor, pendiente: pendiente, alCambiar: alCambiar, alTerminar: alTerminar, ancho: 84),
        ],
      ),
    );
  }
}

/// Un campo de %: lo que se escribe va al servidor; al salir del campo enseña lo que de verdad se aplicó (el servidor
/// lo recorta a su máximo, como la casilla de la web). Vacío = null.
class _CampoPct extends StatefulWidget {
  const _CampoPct({
    super.key,
    required this.valor,
    required this.alCambiar,
    this.pendiente = false,
    this.alTerminar,
    this.ancho = 70,
  });

  final double? valor;
  final ValueChanged<double?> alCambiar;
  final bool pendiente;
  final VoidCallback? alTerminar;
  final double ancho;

  @override
  State<_CampoPct> createState() => _CampoPctState();
}

class _CampoPctState extends State<_CampoPct> {
  late final _ctl = TextEditingController(text: _texto(widget.valor));
  final _foco = FocusNode();
  bool _cambioLocal = false;

  static String _texto(double? v) => v == null ? '' : _cantidad(v);

  @override
  void initState() {
    super.initState();
    _foco.addListener(() {
      if (_foco.hasFocus || !mounted) return;
      if (_cambioLocal) {
        widget.alTerminar?.call();
        return;
      }
      if (!widget.pendiente) setState(() => _ctl.text = _texto(widget.valor));
    });
  }

  @override
  void didUpdateWidget(covariant _CampoPct antes) {
    super.didUpdateWidget(antes);
    if (!_foco.hasFocus && !widget.pendiente && (_cambioLocal || antes.pendiente || antes.valor != widget.valor)) {
      _cambioLocal = false;
      final t = _texto(widget.valor);
      if (_ctl.text != t) _ctl.text = t;
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _foco.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.ancho,
      child: TextField(
        controller: _ctl,
        focusNode: _foco,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.end,
        decoration: _decoracion('0').copyWith(suffixText: '%'),
        onChanged: (t) {
          _cambioLocal = true;
          final s = t.trim().replaceAll(',', '.');
          if (s.isEmpty) {
            widget.alCambiar(null);
            return;
          }
          // Mientras escribe un decimal incompleto ("7." o "."), conserva el valor previo sin enviarlo como null.
          if (s == '.' || s.endsWith('.')) return;
          final v = double.tryParse(s);
          if (v != null) widget.alCambiar(v);
        },
        onEditingComplete: () {
          _foco.unfocus();
          widget.alTerminar?.call();
        },
      ),
    );
  }
}

/// Una línea del pedido: lo que calculó el servidor, con sus botones PD/PM y su Caja/Bulto, como la fila del POS web.
class _LineaPedido extends StatelessWidget {
  const _LineaPedido({required this.estado, required this.linea});

  final PosEstado estado;
  final LineaPos linea;

  @override
  Widget build(BuildContext context) {
    final l = linea;
    final c = l.calculada;
    final opciones = aListaDeMapas(c?['opciones']);
    final empaques = aListaDeMapas(c?['empaques']);
    final error = aTexto(c?['error']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: error.isNotEmpty ? _rojo : pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Imagen(l.producto.imagen, api: estado.api, lado: 40),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.producto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (error.isNotEmpty)
                      Text(error, style: TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))
                    else if (c == null)
                      Text('Calculando…', style: TextStyle(fontSize: 12.5, color: pal.gris))
                    else
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '${usd(c['precio'])} c/u'),
                          if (aNum(c['precio_lista']) > aNum(c['precio']) + 0.001)
                            TextSpan(text: '  ${usd(c['precio_lista'])}', style: TextStyle(decoration: TextDecoration.lineThrough, color: pal.gris2)),
                          TextSpan(text: '  ·  ${usd(c['total'])}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                        ]),
                        style: TextStyle(fontSize: 13, color: pal.tinta2),
                      ),
                    if (aTexto(c?['origen']) == 'auto_mayor')
                      Text('Precio mayor por la cantidad', style: TextStyle(fontSize: 12, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600)),
                    if (aTexto(c?['aviso_stock']).isNotEmpty)
                      Text(aTexto(c!['aviso_stock']), style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A)), fontWeight: FontWeight.w600)),
                    // La promoción con material POP (7 nov 2026): lo que le queda a este cliente este mes.
                    if (error.isEmpty && aTexto(c?['aviso_combo']).isNotEmpty)
                      Text('🎁 ${aTexto(c!['aviso_combo'])}', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF92400E)), fontWeight: FontWeight.w600)),
                    // La línea de un pedido: cuánto queda de ella por facturar y, en el material a 0, su costo interno.
                    if (l.pendiente != null)
                      Text('Del pedido: ${_cantidad(l.pendiente!)} por facturar', style: TextStyle(fontSize: 12, color: pal.gris)),
                    if (l.soLineId != null && c?['costo'] != null)
                      Text('Costo interno ${usd(c!['costo'])} c/u', style: TextStyle(fontSize: 12, color: pal.oscuro(_violeta))),
                  ],
                ),
              ),
              _Cantidad(valor: l.cantidad, alCambiar: (n) => estado.cambiarCantidad(l, n)),
              IconButton(tooltip: 'Quitar', onPressed: () => estado.quitar(l), icon: Icon(Icons.delete_outline_rounded, color: pal.oscuro(_rojo))),
            ],
          ),
          if (opciones.length > 1 || empaques.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final o in opciones)
                    ChoiceChip(
                      label: Text('${aTexto(o['nombre'])} ${usd(o['precio'])}'),
                      selected: aBool(o['elegido']),
                      selectedColor: (aTexto(o['clase']) == 'mayor' ? _verdePm : _azulPd).withValues(alpha: 0.15),
                      onSelected: (_) => estado.elegirPrecio(l, aTexto(o['tipo'])),
                    ),
                  for (final e in empaques)
                    ChoiceChip(
                      label: Text('${aTexto(e['nombre'])} ${usd(e['precio'])}'),
                      selected: aBool(e['elegido']),
                      onSelected: (s) => estado.elegirEmpaque(l, s ? aInt(e['sub_unit_id']) : null),
                    ),
                ],
              ),
            ),
          if (estado.esMixta)
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: estado.facturando
                    ? [
                        Pastilla(
                          l.negociacionMoneda == 'bcv' ? 'BCV' : 'Divisa',
                          fondo: pal.claro(l.negociacionMoneda == 'bcv' ? const Color(0xFFE3F2F5) : const Color(0xFFF1EBFE)),
                          letra: pal.oscuro(l.negociacionMoneda == 'bcv' ? const Color(0xFF0B5D6E) : const Color(0xFF5B21B6)),
                        ),
                      ]
                    : [
                        _BotonMonedaLinea(
                          etiqueta: 'Divisa',
                          activo: l.negociacionMoneda != 'bcv',
                          fondo: const Color(0xFFF1EBFE),
                          letra: const Color(0xFF5B21B6),
                          borde: const Color(0xFF8B5CF6),
                          alTocar: () => estado.cambiarMonedaLinea(l, 'divisa'),
                        ),
                        _BotonMonedaLinea(
                          etiqueta: 'BCV',
                          activo: l.negociacionMoneda == 'bcv',
                          fondo: const Color(0xFFE3F2F5),
                          letra: const Color(0xFF0B5D6E),
                          borde: const Color(0xFF0E7490),
                          alTocar: () => estado.cambiarMonedaLinea(l, 'bcv'),
                        ),
                        if (l.cantidad > 1)
                          OutlinedButton.icon(
                            onPressed: () => _pedirDivision(context),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                            label: const Text('Dividir', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                      ],
              ),
            ),
          if (c != null && error.isEmpty) _DescuentoLinea(estado: estado, linea: l, calc: c),
        ],
      ),
    );
  }

  Future<void> _pedirDivision(BuildContext context) async {
    final l = linea;
    final otraLbl = l.negociacionMoneda == 'bcv' ? 'Divisa' : 'BCV';
    final sug = (l.cantidad / 2).floor();
    final pasar = await showDialog<double>(
      context: context,
      builder: (_) => _DialogoDividir(
        nombre: l.producto.nombre,
        actual: l.cantidad,
        otraLbl: otraLbl,
        sugerido: sug >= 1 ? sug : 1,
      ),
    );
    if (pasar != null) estado.dividirLinea(l, pasar);
  }
}

class _DialogoDividir extends StatefulWidget {
  const _DialogoDividir({
    required this.nombre,
    required this.actual,
    required this.otraLbl,
    required this.sugerido,
  });

  final String nombre;
  final double actual;
  final String otraLbl;
  final int sugerido;

  @override
  State<_DialogoDividir> createState() => _DialogoDividirState();
}

class _DialogoDividirState extends State<_DialogoDividir> {
  late final TextEditingController _ctl = TextEditingController(text: '${widget.sugerido}');
  String? _err;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _confirmar() {
    final v = double.tryParse(_ctl.text.trim().replaceAll(',', '.'));
    if (v == null || v <= 0 || v >= widget.actual) {
      setState(() => _err = 'Escribe una cantidad mayor a 0 y menor a ${_cantidad(widget.actual)}.');
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Pasar unidades a ${widget.otraLbl}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('De ${_cantidad(widget.actual)} unidades actuales de ${widget.nombre}:', style: TextStyle(fontSize: 13, color: pal.gris)),
          const SizedBox(height: 10),
          TextField(
            controller: _ctl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Unidades a pasar a ${widget.otraLbl}', errorText: _err),
            onSubmitted: (_) => _confirmar(),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(onPressed: _confirmar, child: const Text('Dividir')),
      ],
    );
  }
}

class _ResumenMixta extends StatelessWidget {
  const _ResumenMixta({required this.bcv, required this.divisa});

  final double bcv;
  final double divisa;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF5F3FF)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(const Color(0xFFC4B5FD))),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('BCV: ${usd(bcv)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0B5D6E)))),
          Text('|', style: TextStyle(color: pal.gris2)),
          Text('Divisa: ${usd(divisa)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF5B21B6)))),
        ],
      ),
    );
  }
}

class _BotonMonedaLinea extends StatelessWidget {
  const _BotonMonedaLinea({
    required this.etiqueta,
    required this.activo,
    required this.fondo,
    required this.letra,
    required this.borde,
    required this.alTocar,
  });

  final String etiqueta;
  final bool activo;
  final Color fondo;
  final Color letra;
  final Color borde;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: alTocar,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: activo ? pal.claro(fondo) : pal.superficie,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: activo ? borde : pal.borde, width: activo ? 1.5 : 1),
        ),
        child: Text(
          etiqueta,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: activo ? pal.oscuro(letra) : pal.gris),
        ),
      ),
    );
  }
}

/// El descuento de la línea (`product_row`): la casilla «Dto %» en modo por producto, su «Dto 2 %» con cliente especial,
/// el descuento de marca o propio que ya lleva y, en general, la excepción.
class _DescuentoLinea extends StatelessWidget {
  const _DescuentoLinea({required this.estado, required this.linea, required this.calc});

  final PosEstado estado;
  final LineaPos linea;
  final Map<String, dynamic> calc;

  @override
  Widget build(BuildContext context) {
    final d = estado.descuentos;
    final modo = estado.modoDescuento ?? aTexto(d['modo']);
    final dto = aMapa(calc['dto']);
    final dto2 = aMapa(calc['dto2']);
    final casilla = aBool(dto['casilla']);
    final casilla2 = aBool(dto2['casilla']);
    final propio = aNum(dto['propio']);
    final deProducto = aTexto(dto['origen']) == 'producto';
    final lleva = aNum(aMapa(calc['descuento'])['monto']);
    final etiqueta = modo == 'producto' && aBool(aMapa(d['automatico'])['activo']) && propio > 0;
    final excepcion = modo == 'general' && aBool(dto['excepcion']);
    if (!casilla && !casilla2 && !etiqueta && !excepcion) {
      if (modo == 'producto' && aBool(d['visible']) && !estado.calculando) {
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('Sin descuento por producto disponible', style: TextStyle(fontSize: 12, color: pal.gris)),
        );
      }
      return const SizedBox.shrink();
    }
    final detalle = TextStyle(fontSize: 12, color: pal.gris);
    return Padding(
      padding: const EdgeInsets.only(top: 8, right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (etiqueta)
            Text(
              'Desc. ${deProducto ? 'del producto' : 'marca ${aTexto(calc['marca'])}'}: ${_pct(propio)}',
              style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF92400E)), fontWeight: FontWeight.w600),
            ),
          if (excepcion)
            Text(
              'No aplica el ${_pct(aNum(d['general_pct']))} general: ${deProducto ? 'el producto' : aTexto(calc['marca'])} tiene ${_pct(lleva)}',
              style: TextStyle(fontSize: 12, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600),
            ),
          if (casilla || casilla2)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (casilla)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Dto ', style: TextStyle(fontSize: 13, color: pal.tinta2, fontWeight: FontWeight.w600)),
                      _CampoPct(
                        key: ValueKey('dto_${Object.hash(linea, 'dto')}'),
                        valor: aBool(dto['manual']) || aNum(dto['pct']) > 0 ? aNum(dto['pct']) : null,
                        pendiente: estado.calculando,
                        alCambiar: (v) => estado.cambiarDto(linea, v),
                        alTerminar: () => estado.recalcular(),
                      ),
                      Text('  máx. ${_pct(aNum(dto['tope']))}', style: detalle),
                    ],
                  ),
                if (casilla2)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Dto 2 ', style: TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600)),
                      _CampoPct(
                        key: ValueKey('dto2_${Object.hash(linea, 'dto2')}'),
                        valor: linea.dto2Pct == null && aNum(dto2['pct']) <= 0 ? null : aNum(dto2['pct']),
                        pendiente: estado.calculando,
                        alCambiar: (v) => estado.cambiarDto2(linea, v),
                        alTerminar: () => estado.recalcular(),
                      ),
                      Text('  máx. ${_pct(aNum(dto2['tope']))}', style: detalle),
                    ],
                  ),
              ],
            ),
          if (casilla && (linea.dtoPct ?? 0) > aNum(dto['pct']) + 0.001)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('Se aplica ${_pct(aNum(dto['pct']))}: es lo más que permite este producto.', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A)))),
            ),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.titulo, this.valor, {this.fuerte = false});

  final String titulo;
  final String valor;
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final s = TextStyle(fontSize: fuerte ? 16 : 14, fontWeight: fuerte ? FontWeight.w800 : FontWeight.w500, color: pal.tinta);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Expanded(child: Text(titulo, style: s)), Text(valor, style: s)]));
  }
}

InputDecoration _decoracion(String pista) => InputDecoration(
      hintText: pista,
      isDense: true,
      filled: true,
      fillColor: pal.tarjeta,
      counterText: '',
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: pal.borde)),
    );

/// «Cliente nuevo» (27 oct 2026): el formulario rápido del «+» del POS web, con lo que pide `ContactController::store`
/// —el nombre, el teléfono y la dirección fiscal obligatorios— y lo demás opcional. El cliente queda en la tienda del
/// pedido y, al guardarlo, elegido.
class ClienteNuevoPantalla extends StatefulWidget {
  const ClienteNuevoPantalla({super.key, required this.estado, this.sugerido = ''});

  final PosEstado estado;

  /// Lo que se escribió en el buscador: va al nombre o, si son números, al teléfono o a la cédula.
  final String sugerido;

  @override
  State<ClienteNuevoPantalla> createState() => _ClienteNuevoPantallaState();
}

class _ClienteNuevoPantallaState extends State<ClienteNuevoPantalla> {
  final _nombre = TextEditingController();
  final _apellido = TextEditingController();
  final _cedula = TextEditingController();
  final _telefono = TextEditingController();
  final _direccion = TextEditingController();
  final _correo = TextEditingController();
  bool _guardando = false;
  bool _intentado = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = widget.sugerido.trim();
    final digitos = s.replaceAll(RegExp(r'[\s.\-]'), '');
    if (s.isEmpty) return;
    if (RegExp(r'^\d+$').hasMatch(digitos)) {
      // Un número de 10 u 11 cifras es un teléfono (0414…); uno más corto, la cédula.
      (digitos.length >= 10 ? _telefono : _cedula).text = digitos;
    } else if (RegExp(r'^[VEJGCvejgc]-?\d').hasMatch(s)) {
      _cedula.text = s.toUpperCase();
    } else {
      _nombre.text = s;
    }
  }

  @override
  void dispose() {
    for (final c in [_nombre, _apellido, _cedula, _telefono, _direccion, _correo]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _falta(TextEditingController c, String que) => _intentado && c.text.trim().isEmpty ? que : null;

  Future<void> _guardar() async {
    setState(() {
      _intentado = true;
      _error = null;
    });
    if (_nombre.text.trim().isEmpty || _telefono.text.trim().isEmpty || _direccion.text.trim().isEmpty) return;
    setState(() => _guardando = true);
    try {
      final c = await widget.estado.crearCliente(
        nombre: _nombre.text,
        apellido: _apellido.text,
        cedula: _cedula.text,
        telefono: _telefono.text,
        direccion: _direccion.text,
        correo: _correo.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(c);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.sinRed ? '${e.avisoCorto}: el cliente no se guardó.' : e.mensaje;
      });
    }
  }

  InputDecoration _campo(String etiqueta, {String? ayuda, String? error, bool obligatorio = false, IconData? icono}) => InputDecoration(
        labelText: obligatorio ? '$etiqueta *' : etiqueta,
        hintText: ayuda,
        errorText: error,
        prefixIcon: icono == null ? null : Icon(icono, size: 20),
        filled: true,
        fillColor: pal.tarjeta,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    final tienda = widget.estado.nombreUbicacion;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cliente nuevo'),
            if (tienda.isNotEmpty) Text(tienda, style: TextStyle(fontSize: 12.5, color: pal.gris, fontWeight: FontWeight.w500)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _nombre,
            autofocus: _nombre.text.isEmpty,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: _campo('Nombre o razón social', obligatorio: true, icono: Icons.person_outline_rounded, error: _falta(_nombre, 'Escribe el nombre.')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _apellido,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: _campo('Apellido'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cedula,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.next,
            decoration: _campo('Cédula o RIF', ayuda: 'Ej: 12345678', icono: Icons.badge_outlined),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _telefono,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: _campo('Teléfono', obligatorio: true, ayuda: 'Ej: 04141234567', icono: Icons.phone_outlined, error: _falta(_telefono, 'El teléfono es obligatorio.')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _direccion,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: _campo('Dirección fiscal', obligatorio: true, ayuda: 'Ej: Urb. Las Mercedes, calle principal', icono: Icons.place_outlined,
                error: _falta(_direccion, 'La dirección fiscal es obligatoria.')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _correo,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            decoration: _campo('Correo', icono: Icons.alternate_email_rounded),
          ),
          const SizedBox(height: 8),
          Text('* Obligatorio. El código del cliente lo pone el sistema al guardarlo.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          if (_error != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF2F2)), borderRadius: BorderRadius.circular(12)),
              child: Text(_error!, style: TextStyle(color: pal.oscuro(_rojo), fontSize: 13.5)),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _guardando ? null : _guardar,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            child: _guardando
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : const Text('Guardar cliente'),
          ),
        ],
      ),
    );
  }
}

/// Hoja modal para completar o corregir los datos del cliente elegido sin salir del POS nativo.
class _EditarClientePosHoja extends StatefulWidget {
  const _EditarClientePosHoja({required this.estado});

  final PosEstado estado;

  @override
  State<_EditarClientePosHoja> createState() => _EditarClientePosHojaState();
}

class _EditarClientePosHojaState extends State<_EditarClientePosHoja> {
  static const _letras = ['V', 'E', 'J', 'G', 'P', 'C'];

  String _prefijo = 'V';
  late final TextEditingController _doc;
  late final TextEditingController _nombre;
  late final TextEditingController _apellido;
  late final TextEditingController _razon;
  late final TextEditingController _tel;
  late final TextEditingController _dir;
  bool _guardando = false;
  String? _error;

  bool get _esEmpresa => _prefijo == 'J' || _prefijo == 'G' || _prefijo == 'C';

  @override
  void initState() {
    super.initState();
    final c = widget.estado.cliente ?? const <String, dynamic>{};
    final rawDoc = aTexto(c['tax_number']).trim();
    var p = aTexto(c['tax_prefix']).toUpperCase();
    var num = aTexto(c['tax_digits']);
    if (p.isEmpty && rawDoc.isNotEmpty) {
      final upper = rawDoc.toUpperCase();
      if (_letras.contains(upper[0])) {
        p = upper[0];
        num = upper.substring(1).replaceFirst(RegExp(r'^[\-\s]+'), '');
      } else {
        num = rawDoc;
      }
    }
    _prefijo = _letras.contains(p) ? p : 'V';
    final nom = aTexto(c['first_name']);
    final ape = aTexto(c['last_name']);
    final emp = aTexto(c['supplier_business_name']);
    final baseName = aTexto(c['customer_name']).isNotEmpty ? aTexto(c['customer_name']) : aTexto(c['text']);

    _doc = TextEditingController(text: num);
    _nombre = TextEditingController(text: nom.isNotEmpty ? nom : baseName);
    _apellido = TextEditingController(text: ape);
    _razon = TextEditingController(text: emp.isNotEmpty ? emp : baseName);
    _tel = TextEditingController(text: aTexto(c['mobile']));
    _dir = TextEditingController(text: aTexto(c['address_line_1']));
  }

  @override
  void dispose() {
    for (final ctrl in [_doc, _nombre, _apellido, _razon, _tel, _dir]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() => _error = null);
    if (_doc.text.trim().isEmpty || _tel.text.trim().isEmpty || _dir.text.trim().isEmpty) {
      setState(() => _error = 'Completa cédula/RIF, teléfono y dirección fiscal.');
      return;
    }
    if (_esEmpresa && _razon.text.trim().isEmpty) {
      setState(() => _error = 'Escribe la razón social.');
      return;
    }
    if (!_esEmpresa && (_nombre.text.trim().isEmpty || _apellido.text.trim().isEmpty)) {
      setState(() => _error = 'Escribe nombre y apellido del cliente.');
      return;
    }
    setState(() => _guardando = true);
    try {
      final msg = await widget.estado.actualizarDatosCliente(
        taxPrefix: _prefijo,
        taxNumber: _doc.text.trim(),
        firstName: _esEmpresa ? '' : _nombre.text.trim(),
        lastName: _esEmpresa ? '' : _apellido.text.trim(),
        supplierBusinessName: _esEmpresa ? _razon.text.trim() : '',
        mobile: _tel.text.trim(),
        addressLine1: _dir.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = e.sinRed ? '${e.avisoCorto}: no se pudieron guardar los datos.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Verificar datos del cliente', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                for (final l in _letras)
                  ChoiceChip(
                    label: Text(l, style: const TextStyle(fontWeight: FontWeight.w800)),
                    selected: _prefijo == l,
                    onSelected: (_) => setState(() => _prefijo = l),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _doc,
              keyboardType: TextInputType.number,
              decoration: _decoracion('Ej: 12345678').copyWith(labelText: 'Cédula / RIF ($_prefijo) *', prefixText: '$_prefijo-'),
            ),
            const SizedBox(height: 10),
            if (_esEmpresa)
              TextField(
                controller: _razon,
                textCapitalization: TextCapitalization.words,
                decoration: _decoracion('Nombre de empresa').copyWith(labelText: 'Razón social *'),
              )
            else ...[
              TextField(
                controller: _nombre,
                textCapitalization: TextCapitalization.words,
                decoration: _decoracion('Nombre').copyWith(labelText: 'Nombre *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _apellido,
                textCapitalization: TextCapitalization.words,
                decoration: _decoracion('Apellido').copyWith(labelText: 'Apellido *'),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: _tel,
              keyboardType: TextInputType.phone,
              decoration: _decoracion('04141234567').copyWith(labelText: 'Teléfono *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _dir,
              minLines: 2,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: _decoracion('Calle, sector, ciudad').copyWith(labelText: 'Dirección fiscal *'),
            ),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF2F2)), borderRadius: BorderRadius.circular(10)),
                child: Text(_error!, style: TextStyle(color: pal.oscuro(_rojo), fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('pos_guardar_cliente'),
              onPressed: _guardando ? null : _guardar,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: Text(_guardando ? 'Guardando…' : 'Guardar cambios', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
