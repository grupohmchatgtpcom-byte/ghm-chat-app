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

  /// La línea como la calculó el servidor (`pos/carrito`), o null mientras no ha llegado.
  Map<String, dynamic>? calculada;

  Map<String, dynamic> paraServidor() => {
        'variation_id': producto.variationId,
        'cantidad': cantidad,
        if (tipoPrecio != null) 'tipo_precio': tipoPrecio,
        if (empaque != null) 'empaque': empaque,
        if (editada) 'editada': true,
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
      };
}

class PosEstado extends ChangeNotifier {
  PosEstado({required this.api, required this.tipo, this.conv = 0, this.espera = const Duration(milliseconds: 400)});

  final Api api;

  /// `pop`, `comodato`, `pedido` o `cotizacion`.
  final String tipo;
  final int conv;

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
  Map<String, dynamic>? carrito;
  bool calculando = false;
  String? errorCarrito;
  Timer? _temporizador;
  int _calculo = 0;

  String get nombre => aTexto(inicio?['nombre']);
  List<Map<String, dynamic>> get ubicaciones => aListaDeMapas(inicio?['ubicaciones']);
  bool get cambiaUbicacion => aBool(inicio?['cambia_ubicacion']);
  String get nombreUbicacion => aTexto(ubicaciones.where((u) => aInt(u['id']) == ubicacion).firstOrNull?['nombre']);
  bool get esMaterial => tipo == 'pop' || tipo == 'comodato';
  /// El pedido y la cotización: los dos con el carrito que calcula el servidor.
  bool get esPedido => tipo == 'pedido' || tipo == 'cotizacion';
  bool get esCotizacion => tipo == 'cotizacion';
  bool get negociacionVisible => aBool(aMapa(inicio?['negociacion'])['visible']);
  bool get puedeDescuento => aBool(inicio?['puede_descuento']);
  bool get puedeDias => aBool(inicio?['puede_dias']);
  double get unidades => lineas.fold<double>(0, (a, l) => a + l.cantidad);
  double get costoTotal => lineas.fold<double>(0, (a, l) => a + (l.producto.costo ?? 0) * l.cantidad);

  /// El total del pedido según el servidor, o null mientras no ha llegado el cálculo de lo que hay ahora.
  double? get total => carrito == null || calculando ? null : aNum(carrito!['total']);

  @override
  void dispose() {
    _temporizador?.cancel();
    super.dispose();
  }

  Future<void> cargar() async {
    try {
      final r = exigirExito(await api.get('/pos/inicio', query: {'tipo': tipo}));
      inicio = r;
      ubicacion = aInt(r['ubicacion']);
      final n = aMapa(r['negociacion']);
      if (aTexto(n['condicion']).isNotEmpty) condicion = aTexto(n['condicion']);
      if (aTexto(n['moneda']).isNotEmpty) moneda = aTexto(n['moneda']);
      error = null;
      notifyListeners();
      await buscar('');
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      notifyListeners();
    }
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
        'is_sales_order': '1',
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
    cliente = null;
    carrito = null;
    notifyListeners();
    await buscar(termino);
  }

  void elegirCliente(Map<String, dynamic> c) {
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

  void cambio() => notifyListeners();

  /// En un pedido, cada cambio vuelve a pedir el carrito al servidor (tras [espera], para no pedir en cada toque).
  void _cambioDelCarrito() {
    if (esPedido && lineas.isNotEmpty) {
      calculando = true;
      _temporizador?.cancel();
      _temporizador = Timer(espera, recalcular);
    } else if (esPedido) {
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
        if (descuentoPct > 0) 'descuento_pct': descuentoPct,
      };

  /// El carrito del pedido, calculado por el servidor (`pos/carrito`).
  Future<void> recalcular() async {
    if (!esPedido || lineas.isEmpty) return;
    final n = ++_calculo;
    final enviadas = List<LineaPos>.of(lineas);
    calculando = true;
    errorCarrito = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/carrito', {..._cabecera(), 'lineas': [for (final l in enviadas) l.paraServidor()]}));
      if (n != _calculo) return;
      carrito = r;
      final calc = aListaDeMapas(r['lineas']);
      for (var i = 0; i < enviadas.length && i < calc.length; i++) {
        enviadas[i].calculada = calc[i];
      }
    } on ApiError catch (e) {
      if (n != _calculo) return;
      errorCarrito = e.sinRed ? 'Sin conexión: no se pudo calcular el pedido.' : e.mensaje;
    }
    if (n == _calculo) {
      calculando = false;
      notifyListeners();
    }
  }

  List<String> faltantes() => [
        if (cliente == null) 'Elige el cliente.',
        if (lineas.isEmpty) 'Añade al menos un producto.',
        if (esPedido) ...[for (final l in lineas) if (aTexto(l.calculada?['error']).isNotEmpty) '${l.producto.nombre}: ${aTexto(l.calculada!['error'])}'],
      ];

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
}
