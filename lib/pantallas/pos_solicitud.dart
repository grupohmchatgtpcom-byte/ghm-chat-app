import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';

/// La Solicitud de POP y la de comodato (`pedido_pop`, `pedido_comodato`), nativas (fase 6): la tienda, el cliente,
/// sus productos y enviar. Para el cliente vale 0; cada producto enseña su costo interno (el PD1), como la web. Lo
/// guarda el `store()` del POS, que deja la ficha en el chat. Devuelve el mensaje del servidor si se envió.
Future<String?> abrirSolicitudMaterial(BuildContext context, {required Api api, required String tipo, int conv = 0}) {
  return Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: tipo, conv: conv)));
}

const _violeta = Color(0xFF7C3AED);
const _verdeAzul = Color(0xFF0F766E);

String _cantidad(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2).replaceAll('.', ',');

class PosSolicitudPantalla extends StatefulWidget {
  const PosSolicitudPantalla({super.key, required this.api, required this.tipo, this.conv = 0});

  final Api api;
  final String tipo;
  final int conv;

  @override
  State<PosSolicitudPantalla> createState() => _PosSolicitudPantallaState();
}

class _PosSolicitudPantallaState extends State<PosSolicitudPantalla> {
  late final PosEstado _e = PosEstado(api: widget.api, tipo: widget.tipo, conv: widget.conv);
  final _buscar = TextEditingController();
  Timer? _espera;

  Color get _color => widget.tipo == 'comodato' ? _verdeAzul : _violeta;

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
          content: const Text('Se vacían los productos y el cliente: el catálogo y los clientes son de cada tienda.'),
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
      backgroundColor: Colors.white,
      builder: (_) => _BuscarCliente(estado: _e),
    );
    if (c != null) _e.elegirCliente(c);
  }

  Future<void> _revisar() async {
    final msg = await Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => _Revisar(estado: _e, color: _color)));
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
        backgroundColor: superficie,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cargado ? _e.nombre : (widget.tipo == 'comodato' ? 'Solicitud de comodato' : 'Solicitud de POP'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              if (cargado) Text(_e.nombreUbicacion, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: gris)),
            ],
          ),
        ),
        body: !cargado
            ? CargandoFicha(error: _e.error, alReintentar: _e.error == null ? null : _e.cargar)
            : Column(
                children: [
                  Container(
                    color: Colors.white,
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
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: _e.cliente == null
                                ? const Text('Elegir el cliente', style: TextStyle(fontSize: 15, color: azulGhm, fontWeight: FontWeight.w700))
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(aTexto(_e.cliente!['text']), maxLines: 2, overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tinta)),
                                      if (aTexto(_e.cliente!['mobile']).isNotEmpty) Text(aTexto(_e.cliente!['mobile']), style: const TextStyle(fontSize: 12.5, color: gris)),
                                    ],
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
                            fillColor: superficie,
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
                  Container(
                    width: double.infinity,
                    color: _color.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Text(
                      widget.tipo == 'comodato'
                          ? 'En comodato: para el cliente vale 0. Cada producto lleva su costo interno (el PD1).'
                          : 'Material POP: para el cliente vale 0. Cada producto lleva su costo interno (el PD1).',
                      style: TextStyle(fontSize: 12.5, color: _color, fontWeight: FontWeight.w600),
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
                  decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: borde))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${_e.lineas.length} ${_e.lineas.length == 1 ? 'producto' : 'productos'} · ${_cantidad(_e.unidades)} uds',
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tinta)),
                            Text('Costo interno ${usd(_e.costoTotal)}', style: const TextStyle(fontSize: 12.5, color: gris)),
                          ],
                        ),
                      ),
                      FilledButton(onPressed: _revisar, style: FilledButton.styleFrom(backgroundColor: _color), child: const Text('Revisar y enviar')),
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
                  _e.termino.trim().isEmpty ? 'Esta tienda no tiene productos de esta solicitud.' : 'Nada con «${_e.termino.trim()}».',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, color: gris),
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
          Icon(icono, color: gris, size: 22),
          const SizedBox(width: 10),
          Expanded(child: child),
          if (alTocar != null) const Icon(Icons.chevron_right_rounded, color: gris2),
        ],
      ),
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
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: linea != null ? color : borde, width: linea != null ? 1.5 : 1)),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: p.imagen.isEmpty
                  ? const ColoredBox(color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: gris2))
                  : Image.network(p.imagen, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: gris2))),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tinta)),
                Text([p.sku, if (p.stockTexto.isNotEmpty) 'Stock: ${p.stockTexto}'].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: gris)),
                if (p.costo != null) Text('Costo ${usd(p.costo)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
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
            child: Text(_cantidad(valor), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tinta)),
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
                  fillColor: superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                onChanged: (_) {
                  _espera?.cancel();
                  _espera = Timer(const Duration(milliseconds: 350), _buscarAhora);
                },
              ),
            ),
            if (_buscando) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318)))),
            Flexible(
              child: _lista.isEmpty && !_buscando
                  ? const Padding(padding: EdgeInsets.all(24), child: Text('Ningún cliente con eso en esta tienda.', style: TextStyle(color: gris)))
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

/// Revisar lo elegido, la nota y enviar.
class _Revisar extends StatefulWidget {
  const _Revisar({required this.estado, required this.color});

  final PosEstado estado;
  final Color color;

  @override
  State<_Revisar> createState() => _RevisarState();
}

class _RevisarState extends State<_Revisar> {
  late final _nota = TextEditingController(text: widget.estado.nota);
  List<String> _errores = const [];

  PosEstado get _e => widget.estado;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _nota.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _enviar() async {
    final faltan = _e.faltantes();
    if (faltan.isNotEmpty) {
      setState(() => _errores = faltan);
      return;
    }
    setState(() => _errores = const []);
    try {
      final msg = await _e.guardar();
      if (mounted) Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (mounted) setState(() => _errores = [e.sinRed ? 'Sin conexión: la solicitud no se envió. Inténtalo otra vez.' : e.mensaje]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: superficie,
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.white, foregroundColor: tinta, title: const Text('Revisar y enviar')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          if (_errores.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFFDEEED), borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final e in _errores) Text(e, style: const TextStyle(fontSize: 13.5, color: Color(0xFFB42318), fontWeight: FontWeight.w600))],
              ),
            ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: borde)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_e.nombre, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: widget.color)),
                const SizedBox(height: 4),
                Text(_e.cliente == null ? 'Sin cliente' : aTexto(_e.cliente!['text']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: tinta)),
                Text(_e.nombreUbicacion, style: const TextStyle(fontSize: 12.5, color: gris)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final l in _e.lineas)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: borde)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.producto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tinta)),
                        Text('Costo ${usd((l.producto.costo ?? 0) * l.cantidad)}', style: const TextStyle(fontSize: 12.5, color: gris)),
                      ],
                    ),
                  ),
                  _Cantidad(valor: l.cantidad, alCambiar: (n) => _e.cambiarCantidad(l, n)),
                  IconButton(tooltip: 'Quitar', onPressed: () => _e.quitar(l), icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFB42318))),
                ],
              ),
            ),
          if (_e.lineas.isEmpty) const Text('No hay productos: vuelve atrás y elige alguno.', style: TextStyle(color: gris)),
          const SizedBox(height: 4),
          Text('Costo interno total ${usd(_e.costoTotal)} · para el cliente vale 0', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tinta2)),
          const SizedBox(height: 14),
          const Text('Nota (opcional)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: tinta2)),
          const SizedBox(height: 6),
          TextField(
            controller: _nota,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Para qué es, dónde va…',
              filled: true,
              fillColor: Colors.white,
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: borde)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: borde)),
            ),
            onChanged: (t) => _e.nota = t,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: borde))),
          child: FilledButton(
            onPressed: _e.guardando || _e.lineas.isEmpty ? null : _enviar,
            style: FilledButton.styleFrom(backgroundColor: widget.color, minimumSize: const Size.fromHeight(46)),
            child: Text(_e.guardando ? '⏳ Enviando…' : 'Enviar solicitud'),
          ),
        ),
      ),
    );
  }
}
