import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';

const pasosSolicitudTraslado = ['Sale de', 'Llega a', 'Productos', 'Revisar'];

class LineaSolicitudTraslado {
  LineaSolicitudTraslado({
    required this.variationId,
    required this.productId,
    required this.producto,
    required this.sku,
    required this.imagen,
    required this.unidad,
    required this.boxUnits,
    required this.pd1,
    required this.origenId,
    required this.origenNombre,
    required this.metodo,
    required this.cantidad,
    required this.stockOrigenes,
  });

  factory LineaSolicitudTraslado.fromJson(Map<String, dynamic> j) => LineaSolicitudTraslado(
        variationId: aInt(j['variation_id']),
        productId: aInt(j['product_id']),
        producto: aTexto(j['producto']),
        sku: aTexto(j['sku']),
        imagen: aTexto(j['imagen']),
        unidad: aTexto(j['unidad']).isEmpty ? 'und' : aTexto(j['unidad']),
        boxUnits: aInt(j['box_units']) > 0 ? aInt(j['box_units']) : 1,
        pd1: aNum(j['pd1']),
        origenId: aInt(j['origen_id']),
        origenNombre: aTexto(j['origen_nombre']),
        metodo: aTexto(j['metodo']).isEmpty ? 'caja_a_caja' : aTexto(j['metodo']),
        cantidad: aInt(j['cantidad']) > 0 ? aInt(j['cantidad']) : 1,
        stockOrigenes: aListaDeMapas(j['stock_origenes']),
      );

  final int variationId;
  final int productId;
  final String producto;
  final String sku;
  final String imagen;
  final String unidad;
  final int boxUnits;
  final double pd1;
  int origenId;
  String origenNombre;
  String metodo;
  int cantidad;
  final List<Map<String, dynamic>> stockOrigenes;

  Map<String, dynamic>? get origenActual =>
      stockOrigenes.where((o) => aInt(o['origen_id']) == origenId).firstOrNull ?? stockOrigenes.firstOrNull;

  List<Map<String, dynamic>> get metodosDisponibles => aListaDeMapas(origenActual?['metodos']);

  Map<String, dynamic>? get metodoActual =>
      metodosDisponibles.where((m) => aTexto(m['clave']) == metodo).firstOrNull ?? metodosDisponibles.firstOrNull;

  double get precioUnitario {
    final m = metodoActual;
    return m != null ? aNum(m['precio_unitario']) : pd1;
  }

  int get maxPermitido => aInt(metodoActual?['max']);
  int get factorDestino => aInt(metodoActual?['factor_destino']) > 0 ? aInt(metodoActual?['factor_destino']) : 1;
  String get unidadSalida => aTexto(metodoActual?['unidad_salida']).isEmpty ? unidad : aTexto(metodoActual?['unidad_salida']);
  String get unidadEntrada => aTexto(metodoActual?['unidad_entrada']).isEmpty ? unidad : aTexto(metodoActual?['unidad_entrada']);
  String get avisoMetodo => aTexto(metodoActual?['aviso']);
  int get entraDestino => cantidad * factorDestino;
  double get subtotal => cantidad * precioUnitario;

  Map<String, dynamic> toJson() => {
        'variation_id': variationId,
        'product_id': productId,
        'producto': producto,
        'sku': sku,
        'imagen': imagen,
        'unidad': unidad,
        'box_units': boxUnits,
        'pd1': pd1,
        'origen_id': origenId,
        'origen_nombre': origenNombre,
        'metodo': metodo,
        'cantidad': cantidad,
        'stock_origenes': stockOrigenes,
      };
}

class SolicitudTrasladoEstado extends ChangeNotifier {
  SolicitudTrasladoEstado(this.api, {this.local, this.miId = 0, this.convId = 0})
      : _borrador = Borrador(local, clave: 'u${miId}_borrador_solicitud_traslado');

  final Api api;
  final AlmacenLocal? local;
  final int miId;
  final int convId;
  final Borrador _borrador;

  bool cargando = false;
  bool buscando = false;
  bool enviando = false;
  String? error;
  Map<String, dynamic>? inicio;
  List<Map<String, dynamic>> resultados = [];
  List<LineaSolicitudTraslado> carrito = [];

  int paso = 1;
  int destinoId = 0;
  int origenId = 0;
  String sedeQ = '';
  String sedeFiltro = 'all';
  bool todosOrigenes = true;
  String q = '';
  String notas = '';
  Map<String, dynamic>? enviada;
  Timer? _timer;

  List<Map<String, dynamic>> get destinos => aListaDeMapas(inicio?['destinos']);
  List<Map<String, dynamic>> get destinosDisponibles =>
      destinos.where((d) => aInt(d['id']) != origenId).toList();
  List<Map<String, dynamic>> get origenes {
    final lista = aListaDeMapas(inicio?['origenes']).toList();
    lista.sort((a, b) {
      final ab = aBool(a['por_bulto']);
      final bb = aBool(b['por_bulto']);
      if (ab != bb) return ab ? -1 : 1;
      return aTexto(a['nombre']).toLowerCase().compareTo(aTexto(b['nombre']).toLowerCase());
    });
    return lista;
  }

  String get destinoNombre => aTexto(destinos.where((d) => aInt(d['id']) == destinoId).firstOrNull?['nombre']);
  String get origenNombre => aTexto(origenes.where((o) => aInt(o['id']) == origenId).firstOrNull?['nombre']);
  bool get puedeIntercambiar =>
      origenId > 0 &&
      destinoId > 0 &&
      origenes.any((o) => aInt(o['id']) == destinoId) &&
      destinos.any((d) => aInt(d['id']) == origenId);

  double get totalGeneral => carrito.fold(0, (s, l) => s + l.subtotal);
  int get cantidadTraslados => carrito.map((l) => l.origenId).toSet().length;

  Future<Map<String, dynamic>?> leerBorrador() => _borrador.leer();
  Future<void> descartarBorrador() => _borrador.descartar();

  void restaurar(Map<String, dynamic> b) {
    destinoId = aInt(b['destino_id']);
    origenId = aInt(b['origen_id']);
    notas = aTexto(b['notas']);
    carrito = aListaDeMapas(b['carrito']).map(LineaSolicitudTraslado.fromJson).toList();
    paso = (origenId > 0 && destinoId > 0) ? 3 : (origenId > 0 ? 2 : 1);
    notifyListeners();
  }

  void _guardarPronto() {
    if (enviada != null) return;
    _borrador.guardarPronto(() => {
          'destino_id': destinoId,
          'origen_id': origenId,
          'notas': notas,
          'carrito': [for (final l in carrito) l.toJson()],
        });
  }

  Future<void> abrir() async {
    cargando = true;
    error = null;
    notifyListeners();
    try {
      final r = exigirExito(await api.get('/solicitud-traslado/inicio'));
      inicio = r;
      if (destinoId <= 0) destinoId = aInt(r['destino_defecto']);
      if (origenId <= 0 || origenId == destinoId) origenId = aInt(r['origen_defecto']);
      if (paso == 1 && origenId > 0 && destinoId <= 0) {
        paso = 2;
      }
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
    } finally {
      cargando = false;
      notifyListeners();
    }
  }

  void actualizarFiltroSede({String? query, String? filtro}) {
    if (query != null) sedeQ = query;
    if (filtro != null) sedeFiltro = filtro;
    notifyListeners();
  }

  void elegirDestino(int id) {
    destinoId = id;
    resultados = [];
    _guardarPronto();
    notifyListeners();
  }

  void elegirOrigen(int id) {
    origenId = id;
    if (destinoId == id) {
      final rest = destinosDisponibles;
      destinoId = rest.length == 1 ? aInt(rest.first['id']) : 0;
    }
    resultados = [];
    _guardarPronto();
    notifyListeners();
  }

  void intercambiarRuta() {
    if (!puedeIntercambiar) return;
    final prev = origenId;
    origenId = destinoId;
    destinoId = prev;
    resultados = [];
    _guardarPronto();
    notifyListeners();
    if (paso == 3) unawaited(buscarProductos(q));
  }

  String? irAPaso(int n) {
    if (n == 2 && origenId <= 0) return 'Primero elige de dónde sale la mercancía.';
    if (n == 3 && (origenId <= 0 || destinoId <= 0 || origenId == destinoId)) {
      return 'Elige el origen y el destino primero.';
    }
    if (n == 4 && carrito.isEmpty) return 'Agrega al menos un producto.';
    if (n == 1 || n == 2) {
      sedeQ = '';
      sedeFiltro = 'all';
    }
    paso = n;
    notifyListeners();
    if (n == 3 && resultados.isEmpty && !buscando) unawaited(buscarProductos(''));
    return null;
  }

  void toggleAlcance(bool todos) {
    todosOrigenes = todos;
    notifyListeners();
    unawaited(buscarProductos(q));
  }

  void programarBusqueda(String texto) {
    q = texto;
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 220), () => buscarProductos(texto));
  }

  Future<void> buscarProductos(String texto) async {
    q = texto;
    buscando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.get('/solicitud-traslado/productos', query: {
        'q': texto.trim(),
        'origen_id': '$origenId',
        'destino_id': '$destinoId',
        'todos_origenes': todosOrigenes ? '1' : '0',
      }));
      resultados = aListaDeMapas(r['productos']);
    } on ApiError catch (e) {
      error = e.mensaje;
    } finally {
      buscando = false;
      notifyListeners();
    }
  }

  String? agregarProducto(Map<String, dynamic> p) {
    if (!aBool(p['tiene_p1'])) return 'Este producto no tiene precio P1.';
    final origenesP = aListaDeMapas(p['stock_origenes']);
    final so = origenesP.where((o) => aInt(o['origen_id']) == origenId && aNum(o['disponible']) > 0).firstOrNull ??
        origenesP.where((o) => aNum(o['disponible']) > 0).firstOrNull ??
        origenesP.firstOrNull;
    if (so == null) return 'Sin stock disponible en tus almacenes.';
    final metodos = aListaDeMapas(so['metodos']);
    final met = metodos.where((m) => aInt(m['max']) > 0).firstOrNull ?? metodos.firstOrNull;
    if (met == null || aInt(met['max']) <= 0) return 'Sin existencia disponible para pedir.';

    final oid = aInt(so['origen_id']);
    final vid = aInt(p['variation_id']);
    final ya = carrito.where((c) => c.variationId == vid && c.origenId == oid).firstOrNull;
    if (ya != null) {
      if (ya.cantidad < ya.maxPermitido) {
        ya.cantidad++;
      } else {
        return 'Stock máximo alcanzado (${ya.maxPermitido}).';
      }
    } else {
      carrito.insert(
        0,
        LineaSolicitudTraslado(
          variationId: vid,
          productId: aInt(p['product_id']),
          producto: aTexto(p['producto']),
          sku: aTexto(p['sku']),
          imagen: aTexto(p['imagen']),
          unidad: aTexto(p['unidad']).isEmpty ? 'und' : aTexto(p['unidad']),
          boxUnits: aInt(p['box_units']) > 0 ? aInt(p['box_units']) : 1,
          pd1: aNum(p['pd1']),
          origenId: oid,
          origenNombre: aTexto(so['origen_nombre']),
          metodo: aTexto(met['clave']),
          cantidad: 1,
          stockOrigenes: origenesP,
        ),
      );
    }
    _guardarPronto();
    notifyListeners();
    return null;
  }

  void quitarLinea(int index) {
    carrito.removeAt(index);
    _guardarPronto();
    notifyListeners();
  }

  void cambiarOrigenLinea(int index, int nuevoOrigenId) {
    final l = carrito[index];
    l.origenId = nuevoOrigenId;
    l.origenNombre = aTexto(l.origenActual?['origen_nombre']);
    if (!l.metodosDisponibles.any((m) => aTexto(m['clave']) == l.metodo) && l.metodosDisponibles.isNotEmpty) {
      l.metodo = aTexto(l.metodosDisponibles.first['clave']);
    }
    if (l.maxPermitido > 0 && l.cantidad > l.maxPermitido) l.cantidad = l.maxPermitido;
    _guardarPronto();
    notifyListeners();
  }

  void cambiarMetodoLinea(int index, String nuevoMetodo) {
    final l = carrito[index];
    l.metodo = nuevoMetodo;
    if (l.maxPermitido > 0 && l.cantidad > l.maxPermitido) l.cantidad = l.maxPermitido;
    _guardarPronto();
    notifyListeners();
  }

  String? cambiarCantidadLinea(int index, int nuevaCant) {
    final l = carrito[index];
    if (nuevaCant <= 0) return null;
    if (l.maxPermitido > 0 && nuevaCant > l.maxPermitido) {
      l.cantidad = l.maxPermitido;
      _guardarPronto();
      notifyListeners();
      return 'Ajustado al stock máximo (${l.maxPermitido}).';
    }
    l.cantidad = nuevaCant;
    _guardarPronto();
    notifyListeners();
    return null;
  }

  String? siguiente() {
    if (paso == 1) return irAPaso(2);
    if (paso == 2) return irAPaso(3);
    if (paso == 3) return irAPaso(4);
    return null;
  }

  void atras() {
    if (paso > 1) {
      irAPaso(paso - 1);
    }
  }

  Future<String?> enviar() async {
    if (enviando || carrito.isEmpty) return null;
    enviando = true;
    notifyListeners();
    try {
      final r = exigirExito(await api.postJson('/solicitud-traslado', {
        'destino_id': destinoId,
        'origen_id': origenId,
        'conv_id': convId,
        'notas': notas.trim(),
        'lineas': [
          for (final l in carrito)
            {
              'variation_id': l.variationId,
              'origen_id': l.origenId,
              'metodo': l.metodo,
              'cantidad': l.cantidad,
            },
        ],
      }));
      enviada = r;
      await _borrador.descartar();
      return null;
    } on ApiError catch (e) {
      return e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
    } finally {
      enviando = false;
      notifyListeners();
    }
  }

  void cerrar() {
    _timer?.cancel();
    _borrador.cerrar();
  }
}
