import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import 'pos_cobro.dart';
import '../ui/apariencia.dart';

/// El POS de la app (fase 6): la Solicitud de POP y la de comodato (`pedido_pop`, `pedido_comodato`) y el Nuevo
/// pedido (`pedido`). La tienda, el cliente, los productos, revisar y enviar; lo guarda el `store()` del POS, que deja
/// la ficha en el chat. Devuelve el mensaje del servidor si se envió.
///
/// - En la solicitud, para el cliente vale 0: cada producto enseña su costo interno (el PD1), como la web.
/// - En el pedido, cada precio y cada total los calcula el servidor (`pos/carrito`): la app solo enseña lo que le dice
///   y manda lo que eligió el vendedor (cantidad, PD/PM, Caja/Bulto, negociación y descuento).
Future<String?> abrirSolicitudMaterial(BuildContext context, {required Api api, required String tipo, int conv = 0}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: tipo, conv: conv)));
}

Future<String?> abrirPedidoPos(BuildContext context, {required Api api, int conv = 0}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: conv)));
}

/// La cotización: el mismo carrito del pedido; `store()` la deja en borrador como cotización y su ficha, con el enlace
/// para mandársela al cliente, queda en el grupo.
Future<String?> abrirCotizacionPos(BuildContext context, {required Api api, int conv = 0}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'cotizacion', conv: conv)));
}

/// «POS (vender)»: el carrito del pedido más el cobro (`pos_cobro.dart`), con la caja abierta. Una venta no deja ficha
/// en el grupo, como en la web.
Future<String?> abrirVentaPos(BuildContext context, {required Api api}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'venta')));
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
  const PosSolicitudPantalla({super.key, required this.api, required this.tipo, this.conv = 0, this.espera = const Duration(milliseconds: 400)});

  final Api api;
  final String tipo;
  final int conv;

  /// Cuánto se espera tras un cambio antes de pedir el carrito al servidor.
  final Duration espera;

  @override
  State<PosSolicitudPantalla> createState() => _PosSolicitudPantallaState();
}

class _PosSolicitudPantallaState extends State<PosSolicitudPantalla> {
  late final PosEstado _e = PosEstado(api: widget.api, tipo: widget.tipo, conv: widget.conv, espera: widget.espera);
  final _buscar = TextEditingController();
  Timer? _espera;

  Color get _color => switch (widget.tipo) { 'comodato' => _verdeAzul, 'pedido' || 'cotizacion' => azulGhm, 'venta' => _ambar, _ => _violeta };

  String get _titulo => switch (widget.tipo) {
        'comodato' => 'Solicitud de comodato',
        'pedido' => 'Nuevo pedido',
        'cotizacion' => 'Cotización',
        'venta' => 'Vender',
        _ => 'Solicitud de POP',
      };

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.cargar();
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
    if (mounted) setState(() {});
  }

  Future<bool> _seguroDeSalir() async {
    if (_e.lineas.isEmpty) return true;
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin enviar?'),
        content: const Text('Se pierden los productos que elegiste.'),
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

  Future<void> _revisar() async {
    final msg = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => _Revisar(estado: _e, color: _color, elegirCliente: _elegirCliente)));
    if (msg != null && mounted) Navigator.of(context).pop(msg);
  }

  @override
  Widget build(BuildContext context) {
    final cargado = _e.inicio != null;
    return PopScope(
      canPop: _e.lineas.isEmpty,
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
        ),
        body: !cargado
            ? CargandoFicha(error: _e.error, alReintentar: _e.error == null ? null : _e.cargar)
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
                          alTocar: _elegirCliente,
                          child: Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: _ClienteElegido(cliente: _e.cliente)),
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
                      ],
                    ),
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
        bottomNavigationBar: _e.lineas.isEmpty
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

  Widget _resultados() {
    if (_e.errorBusqueda != null && _e.resultados.isEmpty) {
      return CargandoFicha(error: _e.errorBusqueda, alReintentar: () => _e.buscar(_e.termino));
    }
    if (_e.resultados.isEmpty) {
      return _e.buscando
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  _e.termino.trim().isNotEmpty
                      ? 'Nada con «${_e.termino.trim()}».'
                      : (_e.esMaterial ? 'Esta tienda no tiene productos de esta solicitud.' : 'Busca el producto por su nombre o su código.'),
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
        final l = _e.lineaDe(p);
        return _TarjetaProducto(
          producto: p,
          linea: l,
          color: _color,
          alAgregar: () => _e.agregar(p),
          alCambiar: (n) => l == null ? _e.agregar(p, n) : _e.cambiarCantidad(l, n),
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
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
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
  const _ClienteElegido({required this.cliente});

  final Map<String, dynamic>? cliente;

  @override
  Widget build(BuildContext context) {
    final c = cliente;
    if (c == null) return const Text('Elegir el cliente', style: TextStyle(fontSize: 15, color: pal.oscuro(azulGhm), fontWeight: FontWeight.w700));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(aTexto(c['text']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
        if (aTexto(c['mobile']).isNotEmpty) Text(aTexto(c['mobile']), style: TextStyle(fontSize: 12.5, color: pal.gris)),
      ],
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
  const _Imagen(this.url, {this.lado = 52});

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
        child: url.isEmpty ? vacio : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => vacio),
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
      return (p.precioCombo ?? 0) > 0
          ? Text('Combo ${usd(p.precioCombo)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF92400E))))
          : const Text('Sin precio', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)));
    }
    if (p.precios.isEmpty) {
      return p.precioFicha != null
          ? Text('${usd(p.precioFicha)} · de la ficha', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris))
          : const Text('Sin precio', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)));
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
  const _TarjetaProducto({required this.producto, required this.linea, required this.color, required this.alAgregar, required this.alCambiar});

  final ProductoPos producto;
  final LineaPos? linea;
  final Color color;
  final VoidCallback alAgregar;
  final ValueChanged<double> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = producto;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: linea != null ? color : pal.borde, width: linea != null ? 1.5 : 1)),
      child: Row(
        children: [
          _Imagen(p.imagen),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text([p.sku, if (p.stockTexto.isNotEmpty) 'Stock: ${p.stockTexto}'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: pal.gris)),
                const SizedBox(height: 3),
                if (p.costo != null)
                  Text('Costo ${usd(p.costo)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(color)))
                else
                  _PreciosTarjeta(producto: p),
              ],
            ),
          ),
          const SizedBox(width: 6),
          linea == null
              ? IconButton.filledTonal(tooltip: 'Añadir', onPressed: alAgregar, icon: const Icon(Icons.add_rounded))
              : _Cantidad(valor: linea!.cantidad, alCambiar: alCambiar),
        ],
      ),
    );
  }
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
            if (_buscando) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: pal.oscuro(_rojo)))),
            Flexible(
              child: _lista.isEmpty && !_buscando
                  ? Padding(padding: EdgeInsets.all(24), child: Text('Ningún cliente con eso en esta tienda.', style: TextStyle(color: pal.gris)))
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _lista.length,
                      itemBuilder: (context, i) {
                        final c = _lista[i];
                        return ListTile(
                          leading: const Icon(Icons.person_outline_rounded),
                          title: Text(aTexto(c['text']), maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: aTexto(c['mobile']).isEmpty ? null : Text(aTexto(c['mobile'])),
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
  const _Revisar({required this.estado, required this.color, required this.elegirCliente});

  final PosEstado estado;
  final Color color;
  final Future<void> Function() elegirCliente;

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
      if (msg != null && mounted) Navigator.of(context).pop(msg);
      return;
    }
    try {
      final msg = await _e.guardar();
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (mounted) setState(() => _errores = [e.sinRed ? 'Sin conexión: no se envió. Inténtalo otra vez.' : e.mensaje]);
    }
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
        title: Text(_e.esVenta ? 'Revisar la venta' : 'Revisar y enviar'),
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
                children: [for (final e in _errores) Text(e, style: const TextStyle(fontSize: 13.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))],
              ),
            ),
          Material(
            color: pal.tarjeta,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: widget.elegirCliente,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_e.nombre, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(widget.color))),
                    const SizedBox(height: 4),
                    _ClienteElegido(cliente: _e.cliente),
                    Text(_e.nombreUbicacion, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final l in _e.lineas) _e.conCarrito ? _LineaPedido(estado: _e, linea: l) : _lineaMaterial(l),
          if (_e.lineas.isEmpty) Text('No hay productos: vuelve atrás y elige alguno.', style: TextStyle(color: pal.gris)),
          if (_e.esMaterial)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Costo interno total ${usd(_e.costoTotal)} · para el cliente vale 0', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2)),
            ),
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
            onChanged: (t) => _e.nota = t,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
          child: FilledButton(
            onPressed: _e.guardando || _e.lineas.isEmpty ? null : _enviar,
            style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(46)),
            child: Text(_e.guardando
                ? '⏳ Enviando…'
                : (_e.esVenta
                    ? (_e.total == null ? 'Cobrar' : 'Cobrar ${usd(_e.total)}')
                    : (_e.esCotizacion ? 'Guardar cotización' : (_e.esPedido ? 'Agendar pedido' : 'Enviar solicitud')))),
          ),
        ),
      ),
    );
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
          IconButton(tooltip: 'Quitar', onPressed: () => _e.quitar(l), icon: const Icon(Icons.delete_outline_rounded, color: pal.oscuro(_rojo))),
        ],
      ),
    );
  }

  List<Widget> _negociacionYTotales(Map<String, dynamic>? carrito) {
    final d = aMapa(carrito?['descuento']);
    final tope = d['tope'];
    return [
      if (_e.errorCarrito != null)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_e.errorCarrito!, style: const TextStyle(fontSize: 13, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
      if (_e.negociacionVisible) ...[
        const SizedBox(height: 6),
        Text('Negociación', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'contado', label: Text('Contado')), ButtonSegment(value: 'credito', label: Text('Crédito'))],
                selected: {_e.condicion},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _e.cambiarNegociacion(condicion: s.first),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'divisa', label: Text('Divisa')), ButtonSegment(value: 'bcv', label: Text('BCV'))],
                selected: {_e.moneda},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _e.cambiarNegociacion(moneda: s.first),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${_e.condicion == 'contado' ? 'Contado' : 'Crédito'} · ${_e.moneda == 'bcv' ? 'pago en Bs a tasa BCV' : 'pago en divisas'}'
            '${aNum(carrito?['negociacion_pct']) > 0 ? ' · descuento del día hasta ${_pct(aNum(carrito!['negociacion_pct']))}' : ''}',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
        ),
      ],
      if (_e.condicion == 'credito' && _e.puedeDias) ...[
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
            // En «Descuento general» el descuento va por línea y el de la factura queda en 0, como en la web.
            if (_e.puedeDescuento && aBool(d['en_general']))
              Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text('Descuento de la factura: en descuento general va por línea, así que queda en 0.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
              )
            else if (_e.puedeDescuento)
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
            if (_e.puedeDescuento && !aBool(d['en_general']) && aNum(d['pedido']) > aNum(d['pct']) + 0.001)
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Se aplica ${_pct(aNum(d['pct']))}: es lo más que permite esta negociación.', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A)))),
              ),
            const Divider(height: 18),
            _Total(_e.calculando ? 'Total (calculando…)' : 'Total', carrito == null ? '—' : usd(carrito['total']), fuerte: true),
            if (carrito != null && aNum(aMapa(_e.descuentos['pronto_pago'])['monto']) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    const Expanded(child: Text('Si paga a tiempo (Desc. 2)', style: TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600))),
                    Text(
                      usd(aNum(carrito['total']) - aNum(aMapa(_e.descuentos['pronto_pago'])['monto'])),
                      style: const TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w700),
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
    final modo = aTexto(d['modo']);
    final auto = aMapa(d['automatico']);
    final d1 = aMapa(d['desc1']);
    final esp = aMapa(d['especial']);
    final prontoPago = aNum(aMapa(d['pronto_pago'])['monto']);
    final excepciones = [for (final x in (d['excepciones'] is List ? d['excepciones'] as List : const [])) aTexto(x)];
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
              const Icon(Icons.sell_outlined, size: 18, color: pal.oscuro(_ambar)),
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
              child: Text('Contado + BCV: descuento general, hasta ${_pct(aNum(d1['tope']))} (el descuento del vendedor del día).', style: nota),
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
                alCambiar: estado.cambiarDesc1,
              ),
            if (aBool(esp['activo']))
              _FilaPct(
                titulo: 'Desc. 2 pronto pago',
                detalle: 'máx. ${_pct(aNum(esp['tope']))} · cliente especial',
                valor: aNum(esp['pct']),
                alCambiar: estado.cambiarDesc2,
                color: _verdePm,
              ),
            if (aNum(d['general_pct']) > 0)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text('Aplicado por línea: ${_pct(aNum(d['general_pct']))}', style: nota)),
            if (excepciones.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Sin descuento general (mantienen el de su marca o el del producto): ${excepciones.join(' · ')}',
                  style: const TextStyle(fontSize: 12, color: pal.oscuro(_rojo)),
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
                style: const TextStyle(fontSize: 12.5, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un % del panel: su título, su máximo y el campo.
class _FilaPct extends StatelessWidget {
  const _FilaPct({required this.titulo, required this.detalle, required this.valor, required this.alCambiar, Color? color}) : _color = color;

  final String titulo;
  final String detalle;
  final double? valor;
  final ValueChanged<double?> alCambiar;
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
          _CampoPct(valor: valor, alCambiar: alCambiar, ancho: 84),
        ],
      ),
    );
  }
}

/// Un campo de %: lo que se escribe va al servidor; al salir del campo enseña lo que de verdad se aplicó (el servidor
/// lo recorta a su máximo, como la casilla de la web). Vacío = null.
class _CampoPct extends StatefulWidget {
  const _CampoPct({required this.valor, required this.alCambiar, this.ancho = 70});

  final double? valor;
  final ValueChanged<double?> alCambiar;
  final double ancho;

  @override
  State<_CampoPct> createState() => _CampoPctState();
}

class _CampoPctState extends State<_CampoPct> {
  late final _ctl = TextEditingController(text: _texto(widget.valor));
  final _foco = FocusNode();

  static String _texto(double? v) => v == null ? '' : _cantidad(v);

  @override
  void initState() {
    super.initState();
    _foco.addListener(() {
      if (!_foco.hasFocus && mounted) setState(() => _ctl.text = _texto(widget.valor));
    });
  }

  @override
  void didUpdateWidget(covariant _CampoPct antes) {
    super.didUpdateWidget(antes);
    if (!_foco.hasFocus && antes.valor != widget.valor) _ctl.text = _texto(widget.valor);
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
          final s = t.trim().replaceAll(',', '.');
          widget.alCambiar(s.isEmpty ? null : double.tryParse(s));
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
              _Imagen(l.producto.imagen, lado: 40),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.producto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (error.isNotEmpty)
                      Text(error, style: const TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))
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
                      const Text('Precio mayor por la cantidad', style: TextStyle(fontSize: 12, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600)),
                    if (aTexto(c?['aviso_stock']).isNotEmpty)
                      Text(aTexto(c!['aviso_stock']), style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF93540A)), fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              _Cantidad(valor: l.cantidad, alCambiar: (n) => estado.cambiarCantidad(l, n)),
              IconButton(tooltip: 'Quitar', onPressed: () => estado.quitar(l), icon: const Icon(Icons.delete_outline_rounded, color: pal.oscuro(_rojo))),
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
          if (c != null && error.isEmpty) _DescuentoLinea(estado: estado, linea: l, calc: c),
        ],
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
    final modo = aTexto(d['modo']);
    final dto = aMapa(calc['dto']);
    final dto2 = aMapa(calc['dto2']);
    final casilla = aBool(dto['casilla']);
    final casilla2 = aBool(dto2['casilla']);
    final propio = aNum(dto['propio']);
    final deProducto = aTexto(dto['origen']) == 'producto';
    final lleva = aNum(aMapa(calc['descuento'])['monto']);
    final etiqueta = modo == 'producto' && aBool(aMapa(d['automatico'])['activo']) && propio > 0;
    final excepcion = modo == 'general' && aBool(dto['excepcion']);
    if (!casilla && !casilla2 && !etiqueta && !excepcion) return const SizedBox.shrink();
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
              style: const TextStyle(fontSize: 12, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600),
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
                      _CampoPct(valor: aBool(dto['manual']) || aNum(dto['pct']) > 0 ? aNum(dto['pct']) : null, alCambiar: (v) => estado.cambiarDto(linea, v)),
                      Text('  máx. ${_pct(aNum(dto['tope']))}', style: detalle),
                    ],
                  ),
                if (casilla2)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Dto 2 ', style: TextStyle(fontSize: 13, color: pal.oscuro(_verdePm), fontWeight: FontWeight.w600)),
                      _CampoPct(valor: linea.dto2Pct == null && aNum(dto2['pct']) <= 0 ? null : aNum(dto2['pct']), alCambiar: (v) => estado.cambiarDto2(linea, v)),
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
