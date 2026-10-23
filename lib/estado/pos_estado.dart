import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// El POS de la app (fase 6, `android_app/docs/PLAN.md`): el servidor calcula y la app solo muestra. El teléfono
/// nunca manda un precio: manda productos, cantidades y lo que se eligió, y `pos/guardar` arma en el servidor el
/// formulario del POS web y va por su `store()` (`App\PosApp\FormularioPos`). Empieza por la Solicitud de POP y la de
/// comodato, que van a 0 para el cliente.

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
}

class PosEstado extends ChangeNotifier {
  PosEstado({required this.api, required this.tipo, this.conv = 0});

  final Api api;

  /// `pop` o `comodato` por ahora.
  final String tipo;
  final int conv;

  Map<String, dynamic>? inicio;
  String? error;
  int ubicacion = 0;

  /// El cliente elegido, como lo devuelve la búsqueda del POS (`id`, `text`, `mobile`…).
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

  String get nombre => aTexto(inicio?['nombre']);
  List<Map<String, dynamic>> get ubicaciones => aListaDeMapas(inicio?['ubicaciones']);
  bool get cambiaUbicacion => aBool(inicio?['cambia_ubicacion']);
  String get nombreUbicacion => aTexto(ubicaciones.where((u) => aInt(u['id']) == ubicacion).firstOrNull?['nombre']);
  bool get esMaterial => tipo == 'pop' || tipo == 'comodato';
  double get unidades => lineas.fold<double>(0, (a, l) => a + l.cantidad);
  double get costoTotal => lineas.fold<double>(0, (a, l) => a + (l.producto.costo ?? 0) * l.cantidad);

  Future<void> cargar() async {
    try {
      final r = exigirExito(await api.get('/pos/inicio', query: {'tipo': tipo}));
      inicio = r;
      ubicacion = aInt(r['ubicacion']);
      error = null;
      notifyListeners();
      await buscar('');
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      notifyListeners();
    }
  }

  /// El catálogo de esta solicitud, con su buscador (`pos/productos`, la consulta del POS web).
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
    notifyListeners();
    await buscar(termino);
  }

  void elegirCliente(Map<String, dynamic> c) {
    cliente = c;
    notifyListeners();
  }

  LineaPos? lineaDe(ProductoPos p) => lineas.where((l) => l.producto.variationId == p.variationId).firstOrNull;

  void agregar(ProductoPos p, [double cantidad = 1]) {
    final l = lineaDe(p);
    if (l == null) {
      lineas.add(LineaPos(p, cantidad));
    } else {
      l.cantidad += cantidad;
    }
    notifyListeners();
  }

  void cambiarCantidad(LineaPos l, double cantidad) {
    if (cantidad <= 0) {
      lineas.remove(l);
    } else {
      l.cantidad = cantidad;
    }
    notifyListeners();
  }

  void quitar(LineaPos l) {
    lineas.remove(l);
    notifyListeners();
  }

  void cambio() => notifyListeners();

  List<String> faltantes() => [
        if (cliente == null) 'Elige el cliente.',
        if (lineas.isEmpty) 'Añade al menos un producto.',
      ];

  /// Guarda la solicitud. Devuelve el mensaje del servidor; lanza [ApiError] con su motivo.
  Future<String> guardar() async {
    guardando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/pos/guardar', {
        'tipo': tipo,
        'location_id': ubicacion,
        'contact_id': aInt(cliente?['id']),
        'lineas': [
          for (final l in lineas) {'variation_id': l.producto.variationId, 'cantidad': l.cantidad, if (l.nota.trim().isNotEmpty) 'nota': l.nota.trim()},
        ],
        if (nota.trim().isNotEmpty) 'nota': nota.trim(),
        if (conv > 0) 'conv': conv,
      }));
      return aTexto(r['msg']).isEmpty ? 'Solicitud registrada.' : aTexto(r['msg']);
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
