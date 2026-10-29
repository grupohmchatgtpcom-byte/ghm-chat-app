import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// El POS de la app (fase 6, `android_app/docs/PLAN.md`): el servidor calcula y la app solo muestra. El teléfono
/// nunca manda un precio: manda productos, cantidades y lo que se eligió, y `pos/guardar` arma en el servidor el
/// formulario del POS web y va por su `store()` (`App\PosApp\FormularioPos`).
///
/// - La Solicitud de POP y la de comodato van a 0 para el cliente: la app solo enseña el costo (el PD1).
/// - El pedido enseña el carrito que calcula `pos/carrito` (`App\PosApp\Carrito`): cada línea como la dejaría el POS
///   web, la negociación y el descuento ya recortado a su tope. Se vuelve a pedir a cada cambio.
/// - La venta es ese carrito más el cobro (`App\PosApp\Cobro`): la app manda qué métodos y cuánto escribió el cajero (en
///   Bs si el método es en Bs) y el servidor dice cuánto vale cada pago en $, qué falta o sobra y qué no dejaría pasar
///   `store()`. Sin caja abierta no se vende: se abre aquí mismo (`pos/caja`).
/// - Facturar un pedido (27 oct 2026, `App\PosApp\FacturarPedido`) es esa venta con el pedido cargado (`pedidoId`): su
///   cliente, sus líneas —cada una atada a la suya del pedido (`so_line_id`), con lo que queda por facturar de tope— y
///   su negociación. Cada línea cobra lo del pedido; se cobra en caja o, con el botón del rol, se deja a crédito.

/// Una tarjeta del catálogo (`App\PosApp\Catalogo`, la de `product_list.blade.php`).
class ProductoPos {
  ProductoPos.desde(Map<String, dynamic> j)
      : variationId = aInt(j['variation_id']),
        productId = aInt(j['product_id']),
        nombre = aTexto(j['nombre']),
        sku = aTexto(j['sku']),
        tipo = aTexto(j['tipo']),
        imagen = aTexto(j['imagen']),
        manejaStock = aBool(j['maneja_stock']),
        stock = j['stock'] == null ? null : aNum(j['stock']),
        stockTexto = aTexto(j['stock_texto']),
        unidad = aTexto(j['unidad']),
        precios = aListaDeMapas(j['precios']),
        combo = aBool(j['combo']),
        precioCombo = j['precio_combo'] == null ? null : aNum(j['precio_combo']),
        precioFicha = j['precio_ficha'] == null ? null : aNum(j['precio_ficha']),
        costo = j['costo'] == null ? null : aNum(j['costo']);

  final int variationId;
  final int productId;
  final String nombre;
  final String sku;
  final String tipo;
  final String imagen;
  final bool manejaStock;
  final double? stock;
  final String stockTexto;
  final String unidad;

  /// Los PD/PM que este usuario puede cobrar aquí, ya con el diferencial: `{tipo, nombre, monto}`.
  final List<Map<String, dynamic>> precios;
  final bool combo;
  final double? precioCombo;
  final double? precioFicha;

  /// POP y comodato: su costo interno (el PD1). Para el cliente vale 0.
  final double? costo;
}

class LineaPos {
  LineaPos(this.producto, this.cantidad);

  final ProductoPos producto;
  double cantidad;
  String nota = '';

  /// Lo que eligió el vendedor en el pedido: un PD/PM (`pd1`…) o una Caja/Bulto (su `sub_unit_id`). Una cosa quita la
  /// otra, como en la fila del POS web.
  String? tipoPrecio;
  int? empaque;

  /// Que cambió la cantidad después de añadirla: en la web, solo entonces corre el paso solo a precio mayor.
  bool editada = false;

  /// El «Dto %» escrito en la línea (descuento por producto; null = el automático) y su «Dto 2 %» (cliente especial).
  double? dtoPct;
  double? dto2Pct;

  /// La línea como la calculó el servidor (`pos/carrito`), o null mientras no ha llegado.
  Map<String, dynamic>? calculada;

  /// Al facturar un pedido: su línea del pedido y cuánto queda de ella por facturar (el tope de la cantidad).
  int? soLineId;
  double? pendiente;

  Map<String, dynamic> paraServidor() => {
        'variation_id': producto.variationId,
        if (soLineId != null) 'so_line_id': soLineId,
        'cantidad': cantidad,
        if (tipoPrecio != null) 'tipo_precio': tipoPrecio,
        if (empaque != null) 'empaque': empaque,
        if (editada) 'editada': true,
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (dtoPct != null) 'dto_pct': dtoPct,
        if (dto2Pct != null) 'dto2_pct': dto2Pct,
      };
}

/// Un pago de la venta, como lo escribe el cajero: el monto en Bs si el método es en Bs, en $ si no.
class PagoPos {
  PagoPos(this.metodo, {this.monto});

  String metodo;
  double? monto;
  String referencia = '';
  int? puntoVentaId;

  Map<String, dynamic> paraServidor() => {
        'metodo': metodo,
        'monto': monto ?? 0,
        if (referencia.trim().isNotEmpty) 'referencia': referencia.trim(),
        if (puntoVentaId != null) 'punto_venta_id': puntoVentaId,
      };
}

class PosEstado extends ChangeNotifier {
  PosEstado({required this.api, required this.tipo, this.conv = 0, this.pedidoId = 0, this.espera = const Duration(milliseconds: 400)});

  final Api api;

  /// `pop`, `comodato`, `pedido`, `cotizacion` o `venta`.
  final String tipo;
  final int conv;

  /// El pedido que se factura (una venta con `pedidoId`), o 0.
  final int pedidoId;

  /// Cuánto se espera tras un cambio antes de pedir el carrito al servidor.
  final Duration espera;

  Map<String, dynamic>? inicio;
  String? error;
  int ubicacion = 0;

  /// El cliente elegido, como lo devuelve la búsqueda del POS (`id`, `text`, `mobile`, `pay_term_number`…).
  Map<String, dynamic>? cliente;

  List<ProductoPos> resultados = [];
  String termino = '';
  int pagina = 1;
  bool hayMas = false;
  bool buscando = false;
  String? errorBusqueda;
  int _busqueda = 0;

  final lineas = <LineaPos>[];
  String nota = '';
  bool guardando = false;

  // El pedido: negociación, descuento y el carrito del servidor.
  String condicion = 'contado';
  String moneda = 'divisa';
  int? dias;
  double descuentoPct = 0;

  /// El panel de descuentos (`App\PosApp\Descuentos`, el de la web): el modo (`ninguno`, `producto`, `general`; null =
  /// sin elegir, arranca como la web), «Descuento: ON», el Desc.1 general y el Desc.2 (null = el de la ficha del
  /// cliente). El modo lo puede cambiar el servidor (Contado + BCV pasa a general, el cliente especial también) y la
  /// app se queda con el que devuelve, como las casillas del POS web.
  String? modoDescuento;
  bool automatico = false;
  double? desc1Pct;
  double? desc2Pct;

  /// Cuántas veces se cambió el cliente y cuántas ya vio el servidor: el cliente especial cambia el modo solo al
  /// elegirlo (`especialDelCliente`).
  int _clientesElegidos = 0;
  int _clientesVistos = 0;

  Map<String, dynamic>? carrito;
  bool calculando = false;
  String? errorCarrito;
  Timer? _temporizador;
  int _calculo = 0;

  // La venta: los pagos, si lo de más queda como saldo del cliente y la venta hecha.
  final pagos = <PagoPos>[];
  bool anticipo = false;
  bool abriendoCaja = false;
  Map<String, dynamic>? ventaHecha;

  String get nombre => aTexto(inicio?['nombre']);
  List<Map<String, dynamic>> get ubicaciones => aListaDeMapas(inicio?['ubicaciones']);
  bool get cambiaUbicacion => aBool(inicio?['cambia_ubicacion']);
  String get nombreUbicacion => aTexto(ubicaciones.where((u) => aInt(u['id']) == ubicacion).firstOrNull?['nombre']);

  /// El «+» del buscador de clientes (`customer.create`, como el del POS web).
  bool get puedeCrearCliente => aBool(inicio?['puede_crear_cliente']);
  bool get esMaterial => tipo == 'pop' || tipo == 'comodato';
  /// El pedido y la cotización.
  bool get esPedido => tipo == 'pedido' || tipo == 'cotizacion';
  bool get esCotizacion => tipo == 'cotizacion';
  bool get esVenta => tipo == 'venta';

  /// Los tres con el carrito que calcula el servidor.
  bool get conCarrito => esPedido || esVenta;

  /// Facturar un pedido: lo que trajo `pos/inicio` de él (`folio`, `bloqueado`, `material`, `puede_credito`…).
  bool get facturando => esVenta && pedidoId > 0;
  Map<String, dynamic> get pedido => aMapa(inicio?['pedido']);
  String get folio => aTexto(pedido['folio']);

  /// Autorizado y sin ser Admin: se cobra lo que aprobó el gerente, sin tocar el descuento de la factura.
  bool get bloqueado => aBool(pedido['bloqueado']);

  /// `pop` o `comodato`: se factura en 0, sin cobro.
  String? get materialPedido => aTexto(pedido['material']).isEmpty ? null : aTexto(pedido['material']);

  /// «Totalizar Pedido» del POS web: la factura a crédito, sin cobrar (`pos.boton_venta_credito`).
  bool get puedeCredito => aBool(pedido['puede_credito']);

  /// El pedido tal como quedó después de facturarlo (`folio`, `estado`).
  Map<String, dynamic>? pedidoFacturado;

  /// La caja del usuario (`abierta`, `ubicacion`, `desde`): sin ella no se vende.
  Map<String, dynamic> get caja => aMapa(inicio?['caja']);
  bool get cajaAbierta => !esVenta || aBool(caja['abierta']);

  /// El cobro que calculó el servidor con el carrito (`pagos`, `pagado`, `faltante`, `bloqueos`…).
  Map<String, dynamic> get cobro => aMapa(carrito?['cobro']);
  List<Map<String, dynamic>> get metodos => aListaDeMapas(cobro['metodos']);
  List<Map<String, dynamic>> get puntos => aListaDeMapas(cobro['puntos']);
  Map<String, dynamic>? metodoDe(String clave) => metodos.where((m) => aTexto(m['clave']) == clave).firstOrNull;

  /// El pago tal como lo calculó el servidor (`usd`, `tasa`), o null si aún no llegó o no cuenta (monto 0).
  Map<String, dynamic>? pagoCalculado(PagoPos p) {
    final i = pagos.indexOf(p);
    return aListaDeMapas(cobro['pagos']).where((c) => aInt(c['indice']) == i).firstOrNull;
  }
  bool get negociacionVisible => aBool(aMapa(inicio?['negociacion'])['visible']);

  /// El panel de descuentos como lo calculó el servidor (`modos`, `modo`, `desc1`, `especial`, `pronto_pago`…).
  Map<String, dynamic> get descuentos => aMapa(carrito?['descuentos']);
  bool get puedeDescuento => aBool(inicio?['puede_descuento']);
  bool get puedeDias => aBool(inicio?['puede_dias']);
  double get unidades => lineas.fold<double>(0, (a, l) => a + l.cantidad);
  double get costoTotal => lineas.fold<double>(0, (a, l) => a + (l.producto.costo ?? 0) * l.cantidad);

  /// El total del pedido según el servidor, o null mientras no ha llegado el cálculo de lo que hay ahora.
  double? get total => carrito == null || calculando ? null : aNum(carrito!['total']);

  /// Para el aviso «Pedido sin descuento» (29 oct 2026, Marcos; 6a7a899c de la web): el pedido no lleva ningún
  /// descuento, ni Desc.1 (`descuento.monto`) ni Desc.2 (`dto2.pct`) en sus líneas, ni el de la factura
  /// (`descuento.pct`). Se mira el carrito del servidor, que ya los trae recortados como los guarda `store()`. Sin
  /// carrito no se sabe: false, para no estorbar.
  bool get sinDescuento {
    final c = carrito;
    if (c == null) return false;
    final enLineas = aListaDeMapas(c['lineas'])
        .where((l) => aTexto(l['error']).isEmpty)
        .any((l) => aNum(aMapa(l['descuento'])['monto']) > 0 || aNum(aMapa(l['dto2'])['pct']) > 0);
    return !enLineas && aNum(aMapa(c['descuento'])['pct']) <= 0;
  }

  @override
  void dispose() {
    _temporizador?.cancel();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final r = exigirExito(await api.get('/pos/inicio', query: {'tipo': tipo, if (facturando) 'pedido': '$pedidoId'}));
      inicio = r;
      ubicacion = aInt(r['ubicacion']);
      // La venta arranca con el cliente genérico, como el POS.
      if (esVenta && cliente == null && r['cliente_generico'] != null && !facturando) cliente = aMapa(r['cliente_generico']);
      final n = aMapa(r['negociacion']);
      if (aTexto(n['condicion']).isNotEmpty) condicion = aTexto(n['condicion']);
      if (aTexto(n['moneda']).isNotEmpty) moneda = aTexto(n['moneda']);
      if (facturando) {
        _cargarPedido(aMapa(r['pedido']));
        error = null;
        notifyListeners();
        return;
      }
      error = null;
      notifyListeners();
      await buscar('');
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      notifyListeners();
    }
  }

  /// El pedido que se factura, como lo carga el POS web con `?so_id=` (`auto_so_data` y sus líneas): su cliente, su
  /// negociación y sus días, su nota y cada línea con lo que queda por facturar. El descuento de la factura es el suyo.
  void _cargarPedido(Map<String, dynamic> p) {
    cliente = aMapa(p['cliente']);
    if (aTexto(p['condicion']).isNotEmpty) condicion = aTexto(p['condicion']);
    if (aTexto(p['moneda']).isNotEmpty) moneda = aTexto(p['moneda']);
    dias = aInt(p['dias']);
    nota = aTexto(p['nota']);
    descuentoPct = aNum(p['descuento_pct']);
    lineas
      ..clear()
      ..addAll([
        for (final l in aListaDeMapas(p['lineas']))
          LineaPos(ProductoPos.desde(aMapa(l['producto'])), aNum(l['cantidad']))
            ..soLineId = aInt(l['so_line_id'])
            ..pendiente = aNum(l['pendiente']),
      ]);
  }

  /// El catálogo (`pos/productos`, la consulta del POS web).
  Future<void> buscar(String t, {bool mas = false}) async {
    final n = ++_busqueda;
    termino = t;
    if (!mas) pagina = 1;
    buscando = true;
    errorBusqueda = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.get('/pos/productos', query: {
        'formato': 'json',
        'location_id': '$ubicacion',
        'term': t.trim(),
        // Un pedido enseña también lo que no tiene stock; una venta, lo que se puede vender.
        if (!esVenta) 'is_sales_order': '1',
        if (aTexto(inicio?['parametro']).isNotEmpty) aTexto(inicio?['parametro']): '1',
        'page': '${mas ? pagina + 1 : 1}',
      }));
      if (n != _busqueda) return;
      final nuevos = [for (final p in aListaDeMapas(r['productos'])) ProductoPos.desde(p)];
      resultados = mas ? [...resultados, ...nuevos] : nuevos;
      pagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : pagina;
      hayMas = aBool(r['hay_mas']);
    } on ApiError catch (e) {
      if (n != _busqueda) return;
      errorBusqueda = e.sinRed ? 'Sin conexión: no se pudo buscar.' : e.mensaje;
    }
    if (n == _busqueda) {
      buscando = false;
      notifyListeners();
    }
  }

  /// Cambiar de tienda vacía el carrito y el cliente, como en el POS web: precio, stock y clientes son de la tienda.
  Future<void> cambiarUbicacion(int id) async {
    if (id == ubicacion) return;
    ubicacion = id;
    lineas.clear();
    cliente = esVenta && inicio?['cliente_generico'] != null ? aMapa(inicio!['cliente_generico']) : null;
    carrito = null;
    // Los métodos de pago y los puntos de venta son de cada tienda.
    pagos.clear();
    notifyListeners();
    await buscar(termino);
  }

  /// «Abrir caja» (`pos/caja`): la tienda y el efectivo con que arranca. Lanza [ApiError] con su motivo.
  Future<void> abrirCaja(int tienda, double monto) async {
    abriendoCaja = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/caja', {'location_id': tienda, 'monto': monto}));
      inicio = {...?inicio, 'caja': aMapa(r['caja'])};
      if (tienda != ubicacion) {
        await cambiarUbicacion(tienda);
      }
    } finally {
      abriendoCaja = false;
      notifyListeners();
    }
  }

  /// Un pago nuevo con lo que falta, en la moneda del método (el POS lo rellena igual al abrir el cobro).
  void agregarPago(String metodo) {
    pagos.add(PagoPos(metodo, monto: _loQueFalta(metodo)));
    if (metodoDe(metodo)?['pide_punto'] == true && puntos.isNotEmpty) pagos.last.puntoVentaId = aInt(puntos.first['id']);
    _cambioDelCarrito();
  }

  double? _loQueFalta(String metodo) {
    final falta = aNum(cobro['faltante']);
    if (carrito == null || falta <= 0) return null;
    final enBs = metodoDe(metodo)?['en_bs'] == true;
    final v = enBs ? falta * aNum(cobro['tasa']) : falta;
    return (v * 100).round() / 100;
  }

  /// Cambiar el método vacía el monto, como el POS: la cifra estaba en la otra moneda.
  void cambiarMetodo(PagoPos p, String metodo) {
    if (p.metodo == metodo) return;
    p.metodo = metodo;
    p.monto = null;
    p.referencia = '';
    p.puntoVentaId = metodoDe(metodo)?['pide_punto'] == true && puntos.isNotEmpty ? aInt(puntos.first['id']) : null;
    _cambioDelCarrito();
  }

  void cambiarPago(PagoPos p, {double? monto, bool borrarMonto = false, String? referencia, int? punto}) {
    if (monto != null || borrarMonto) p.monto = monto;
    if (referencia != null) p.referencia = referencia;
    if (punto != null) p.puntoVentaId = punto;
    _cambioDelCarrito();
  }

  void quitarPago(PagoPos p) {
    pagos.remove(p);
    _cambioDelCarrito();
  }

  void cambiarAnticipo(bool v) {
    anticipo = v;
    _cambioDelCarrito();
  }

  /// Otro cliente: su Desc.2 vuelve al de su ficha y el «Dto 2 %» de cada línea se olvida, como en la web.
  void elegirCliente(Map<String, dynamic> c) {
    if (aInt(c['id']) != aInt(cliente?['id'])) {
      _clientesElegidos++;
      desc2Pct = null;
      for (final l in lineas) {
        l.dto2Pct = null;
      }
    }
    cliente = c;
    _cambioDelCarrito();
  }

  LineaPos? lineaDe(ProductoPos p) => lineas.where((l) => l.producto.variationId == p.variationId).firstOrNull;

  void agregar(ProductoPos p, [double cantidad = 1]) {
    final l = lineaDe(p);
    if (l == null) {
      lineas.add(LineaPos(p, cantidad));
    } else {
      l.cantidad += cantidad;
      l.editada = true;
    }
    _cambioDelCarrito();
  }

  void cambiarCantidad(LineaPos l, double cantidad) {
    // La línea de un pedido no pasa de lo que queda por facturar de ella (la web la deja hasta ahí, `max-value`).
    final tope = l.pendiente;
    if (tope != null && cantidad > tope) cantidad = tope;
    if (cantidad <= 0) {
      lineas.remove(l);
    } else {
      l.cantidad = cantidad;
      l.editada = true;
    }
    _cambioDelCarrito();
  }

  void quitar(LineaPos l) {
    lineas.remove(l);
    _cambioDelCarrito();
  }

  /// Un botón PD/PM de la línea; tocar el elegido lo quita y vuelve a la cascada.
  void elegirPrecio(LineaPos l, String tipo) {
    l.tipoPrecio = l.tipoPrecio == tipo ? null : tipo;
    l.empaque = null;
    _cambioDelCarrito();
  }

  /// Caja o Bulto (`sub_unit_id`); null = la unidad.
  void elegirEmpaque(LineaPos l, int? empaque) {
    l.empaque = empaque;
    if (empaque != null) l.tipoPrecio = null;
    _cambioDelCarrito();
  }

  void cambiarNegociacion({String? condicion, String? moneda}) {
    if (condicion != null) this.condicion = condicion;
    if (moneda != null) this.moneda = moneda;
    _cambioDelCarrito();
  }

  void cambiarDias(int? d) {
    dias = d;
    _cambioDelCarrito();
  }

  void cambiarDescuento(double pct) {
    descuentoPct = pct < 0 ? 0 : (pct > 100 ? 100 : pct);
    _cambioDelCarrito();
  }

  /// Otra casilla de modo (`cambiarModo` de la web): lo escrito en las líneas se olvida y, fuera de general, el Desc.1.
  void cambiarModoDescuento(String modo) {
    if (modo == (modoDescuento ?? aTexto(descuentos['modo']))) return;
    modoDescuento = modo;
    _olvidarLoEscrito(modo);
    _cambioDelCarrito();
  }

  void _olvidarLoEscrito(String modo) {
    for (final l in lineas) {
      l.dtoPct = null;
      l.dto2Pct = null;
    }
    if (modo != 'general') desc1Pct = null;
  }

  void cambiarAutomatico(bool v) {
    automatico = v;
    _cambioDelCarrito();
  }

  void cambiarDesc1(double? pct) {
    desc1Pct = pct;
    _cambioDelCarrito();
  }

  void cambiarDesc2(double? pct) {
    desc2Pct = pct;
    _cambioDelCarrito();
  }

  /// El «Dto %» de una línea; vacío (null) = vuelve al automático.
  void cambiarDto(LineaPos l, double? pct) {
    l.dtoPct = pct;
    _cambioDelCarrito();
  }

  /// El «Dto 2 %» de una línea (cliente especial, por producto).
  void cambiarDto2(LineaPos l, double? pct) {
    l.dto2Pct = pct;
    _cambioDelCarrito();
  }

  void cambio() => notifyListeners();

  /// En un pedido o una venta, cada cambio vuelve a pedir el carrito al servidor (tras [espera], para no pedir en cada
  /// toque).
  void _cambioDelCarrito() {
    if (conCarrito && lineas.isNotEmpty) {
      calculando = true;
      _temporizador?.cancel();
      _temporizador = Timer(espera, recalcular);
    } else if (conCarrito) {
      carrito = null;
      calculando = false;
    }
    notifyListeners();
  }

  Map<String, dynamic> _cabecera() => {
        'tipo': tipo,
        'location_id': ubicacion,
        if (cliente != null) 'contact_id': aInt(cliente!['id']),
        'condicion': condicion,
        'moneda': moneda,
        if (dias != null) 'dias': dias,
        // Al facturar va siempre: un 0 del Admin quita el descuento del pedido, y sin él el servidor pone el del pedido.
        if (descuentoPct > 0 || facturando) 'descuento_pct': descuentoPct,
        if (facturando) 'pedido_id': pedidoId,
        if (modoDescuento != null) 'descuento_modo': modoDescuento,
        if (_clientesElegidos != _clientesVistos) 'cliente_nuevo': true,
        if (automatico) 'automatico': true,
        if (desc1Pct != null) 'desc1_pct': desc1Pct,
        if (desc2Pct != null) 'desc2_pct': desc2Pct,
        if (esVenta) 'pagos': [for (final p in pagos) p.paraServidor()],
        if (esVenta && anticipo) 'anticipo': true,
      };

  /// El carrito del pedido o de la venta, calculado por el servidor (`pos/carrito`); en la venta, con su cobro.
  Future<void> recalcular() async {
    if (!conCarrito || lineas.isEmpty) return;
    _temporizador?.cancel();
    final n = ++_calculo;
    final enviadas = List<LineaPos>.of(lineas);
    final clientes = _clientesElegidos;
    calculando = true;
    errorCarrito = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/carrito', {..._cabecera(), 'lineas': [for (final l in enviadas) l.paraServidor()]}));
      if (n != _calculo) return;
      _clientesVistos = clientes;
      _aplicar(r, enviadas);
    } on ApiError catch (e) {
      if (n != _calculo) return;
      errorCarrito = e.sinRed ? 'Sin conexión: no se pudo calcular el pedido.' : e.mensaje;
    }
    if (n == _calculo) {
      calculando = false;
      notifyListeners();
    }
  }

  void _aplicar(Map<String, dynamic> r, List<LineaPos> enviadas) {
    carrito = r;
    final calc = aListaDeMapas(r['lineas']);
    for (var i = 0; i < enviadas.length && i < calc.length; i++) {
      enviadas[i].calculada = calc[i];
    }
    // El modo en que quedó el panel: si el servidor lo cambió (Contado + BCV, el cliente especial), lo escrito con el
    // modo anterior se olvida, como cuando la web marca la casilla sola.
    final modo = aTexto(aMapa(r['descuentos'])['modo']);
    if (modo.isNotEmpty) {
      if (modoDescuento != null && modo != modoDescuento) _olvidarLoEscrito(modo);
      modoDescuento = modo;
    }
  }

  List<String> faltantes() => [
        if (cliente == null) 'Elige el cliente.',
        if (lineas.isEmpty) 'Añade al menos un producto.',
        if (conCarrito) ...[for (final l in lineas) if (aTexto(l.calculada?['error']).isNotEmpty) '${l.producto.nombre}: ${aTexto(l.calculada!['error'])}'],
      ];

  /// Finaliza la venta (`pos/guardar` con `tipo = venta`). Devuelve la factura (`venta`: id, folio, total, url).
  ///
  /// Lanza [ApiError] con el motivo; con un 409 (`codigo`: `tasa`, `stock` o `sin_caja`) el cuerpo trae el carrito
  /// y el cobro nuevos, que quedan aplicados para que la pantalla los enseñe.
  ///
  /// Al facturar un pedido, [aCredito] es «Totalizar Pedido» (la factura queda por cobrar, sin pagos) y la
  /// conversación de donde se abrió va con ella: ahí la ficha del pedido pasa a Facturado, como en la web.
  Future<Map<String, dynamic>> finalizarVenta({bool confirmarStock = false, bool aCredito = false}) async {
    guardando = true;
    notifyListeners();
    final enviadas = List<LineaPos>.of(lineas);
    try {
      final r = exigirExito(await api.postJson('/pos/guardar', {
        ..._cabecera(),
        'contact_id': aInt(cliente?['id']),
        'lineas': [for (final l in enviadas) l.paraServidor()],
        if (cobro['tasa'] != null) 'tasa': aNum(cobro['tasa']),
        if (confirmarStock) 'confirmar_stock': true,
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (aCredito) 'a_credito': true,
        if (facturando && conv > 0) 'conv': conv,
      }));
      if (r['pedido'] is Map) pedidoFacturado = aMapa(r['pedido']);
      ventaHecha = aMapa(r['venta']);
      return ventaHecha!;
    } on ApiError catch (e) {
      final c = e.cuerpo;
      if (c != null && c['carrito'] is Map) _aplicar(aMapa(c['carrito']), enviadas);
      if (c != null && c['caja'] is Map) inicio = {...?inicio, 'caja': aMapa(c['caja'])};
      rethrow;
    } finally {
      guardando = false;
      notifyListeners();
    }
  }

  /// Guarda. Devuelve el mensaje del servidor; lanza [ApiError] con su motivo.
  Future<String> guardar() async {
    guardando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/guardar', {
        ..._cabecera(),
        'contact_id': aInt(cliente?['id']),
        'lineas': [for (final l in lineas) l.paraServidor()],
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (conv > 0) 'conv': conv,
      }));
      return aTexto(r['msg']).isEmpty ? (esCotizacion ? 'Cotización guardada.' : (esPedido ? 'Pedido registrado.' : 'Solicitud registrada.')) : aTexto(r['msg']);
    } finally {
      guardando = false;
      notifyListeners();
    }
  }

  /// Busca clientes como el POS (`pos/clientes`, la de la web), en la tienda elegida.
  Future<List<Map<String, dynamic>>> buscarClientes(String q) async {
    final r = await api.get('/pos/clientes', query: {'q': q.trim(), 'location_id': '$ubicacion', 'limit': '30'});
    return aListaDeMapas(r['lista']);
  }

  /// Registra un cliente en la tienda del pedido (27 oct 2026, `POST pos/clientes`: el `ContactController::store`
  /// del «+» del POS web, que decide lo obligatorio, el teléfono repetido y el código del depósito). Devuelve el
  /// cliente como una fila de [buscarClientes]; si no se pudo, lanza [ApiError] con el motivo del servidor.
  Future<Map<String, dynamic>> crearCliente({
    required String nombre,
    String apellido = '',
    String cedula = '',
    required String telefono,
    required String direccion,
    String correo = '',
  }) async {
    final r = exigirExito(await api.postJson('/pos/clientes', {
      'location_id': ubicacion,
      'nombre': nombre.trim(),
      'apellido': apellido.trim(),
      'cedula': cedula.trim(),
      'telefono': telefono.trim(),
      'direccion': direccion.trim(),
      'correo': correo.trim(),
    }));
    return aMapa(r['cliente']);
  }
}
