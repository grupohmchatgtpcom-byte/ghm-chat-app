import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/almacen_local.dart';
import '../api/almacenamiento.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/catalogo_offline.dart';
import '../api/pdf_catalogo_offline.dart';
import '../config.dart';
import '../estado/pos_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_tarjetas.dart' show compartirPdf;
import '../ui/filtro_de_lista.dart';
import '../ui/filtros_vehiculo.dart';
import '../ui/foto_producto.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart' show normalNombre;
import 'pos_solicitud.dart';
import 'visor_imagenes.dart';

/// Lo que devuelve: el texto para el aviso al publicar, o null si se cerró sin publicar.
Future<String?> abrirCatalogoChat(
  BuildContext context, {
  required Api api,
  required int conv,
  AlmacenLocal? local,
  int? miId,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => CatalogoChatPantalla(api: api, conv: conv, local: local, miId: miId),
    ),
  );
}

/// Cuántos productos lleva una ficha como mucho (`CatalogoChat::MAX_ITEMS`).
const maxProductosCatalogo = 30;

/// Hasta cuántos productos sale el PDF del catálogo (`CatalogoController::TOPE_PDF`): más, y el servidor contesta 422.
const topePdfCatalogo = 500;

/// «Catálogo» (fase 6, 22 oct 2026): el catálogo del almacén con sus precios, para elegir productos y publicarlos en
/// el chat, como el iframe de la web en modo chat (`catalogo?embedded=1&chat=`). Las opciones (almacenes, tipos de
/// precio, categorías) salen de `catalogo/inicio`, el listado del MISMO `catalogo/productos` y la ficha la publica
/// `ajax/catalogo_publicar`, con `variation_ids` separados por comas (una lista da un 500).
class CatalogoChatPantalla extends StatefulWidget {
  const CatalogoChatPantalla({super.key, required this.api, required this.conv, this.local, this.miId});

  final Api api;
  final int conv;
  final AlmacenLocal? local;
  final int? miId;

  @override
  State<CatalogoChatPantalla> createState() => _CatalogoChatPantallaState();
}

class _CatalogoChatPantallaState extends State<CatalogoChatPantalla> {
  Map<String, dynamic>? _inicio;
  String? _errorInicio;

  /// El almacén principal: manda en los tipos de precio y en la ficha que se publica.
  int? _loc;

  /// Los almacenes que se miran ADEMÁS del principal, en el orden en que se marcaron (7 nov 2026, el usuario: «poder
  /// checkear varias ubicaciones para que me salgan productos de esas ubicaciones»). Viajan en `location_ids` y la lista
  /// es la unión de todos, con el stock de cada uno (`stocks`).
  List<int> _extras = [];

  /// Cómo nombra el servidor lo que se mira: «GHMOIL», «GHMOIL + GALPON» o «GHMOIL + 4 más».
  String _nombreLugar = '';
  String? _pdt;
  String? _pmt;
  String _vista = 'ambos';
  List<int> _categorias = [];
  List<String> _marcasElegidas = [];

  /// Una subcategoría: viaja por `category_ids`, y elegirla quita las categorías.
  String _referencia = '';
  bool _conStock = true;
  bool _promo = false;
  final _buscar = TextEditingController();
  Timer? _espera;

  final _productos = <Map<String, dynamic>>[];
  int _pagina = 0;
  int _ultima = 1;
  int _total = 0;
  bool _cargando = false;
  String? _error;
  int _pedido = 0;
  String _labelDetal = '';
  String _labelMayor = '';
  final _scroll = ScrollController();

  /// Lo elegido, en el orden en que se tocó (así sale en la ficha).
  final _elegidos = <int, Map<String, dynamic>>{};

  /// «Seleccionar todos» con más de los que caben en una ficha (4 nov 2026): va TODO lo filtrado, como la página
  /// filtrada de la web (`CatalogoChat::publicar` sin `variation_ids`): la ficha enseña los primeros y su enlace, el
  /// PDF y el Excel llevan el resto. Sigue a los filtros: cambiarlos cambia cuántos van.
  bool _todos = false;
  bool _publicando = false;
  bool _exportando = false;
  String _exportandoTipo = '';

  String _modo = 'productos'; // 'productos' | 'ficha' | 'filtros'
  bool _vistaLista = false;
  FiltroVehiculo _fv = FiltroVehiculo.vacio;
  Map<String, List<String>> _vehiculos = const {};
  int _anioDesde = 1950;
  int _anioHasta = DateTime.now().year + 1;
  bool _puedePedido = false;
  Map<String, int> _conteoTipos = const {};
  List<String> _motores = const [];

  Timer? _sugTimer;
  int _sugSeq = 0;
  List<Map<String, dynamic>> _sugerencias = const [];
  bool _mostrarSugs = false;

  List<Map<String, dynamic>> _sinProducto = const [];
  int _sinTotal = 0;
  int _sinDesde = 0;
  String _corregida = '';
  bool _cargandoSin = false;
  int _sinSeq = 0;

  bool _usandoOffline = false;
  String _fechaOffline = '';
  Map<int, ResumenAlmacenOffline> _resumenesOffline = const {};

  AlmacenLocal? get _local => widget.local ?? widget.api.cacheOffline?.almacen;
  int get _uid => widget.miId ?? widget.api.cacheOffline?.usuarioActual ?? 0;
  bool get _almacenDescargado => _loc != null && _resumenesOffline.containsKey(_loc);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_alDesplazar);
    unawaited(_prepararOffline());
    _cargarInicio();
  }

  Future<void> _prepararOffline() async {
    try {
      await CatalogoOffline.instancia.preparar();
      await _refrescarResumenesOffline();
    } catch (_) {
      // En pruebas sin canal de path_provider ni carpetaDePrueba configurada.
    }
  }

  Future<void> _refrescarResumenesOffline() async {
    try {
      final res = await CatalogoOffline.instancia.listarResumenes(_uid);
      if (mounted) setState(() => _resumenesOffline = res);
    } catch (_) {}
  }

  @override
  void dispose() {
    _espera?.cancel();
    _sugTimer?.cancel();
    _buscar.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alDesplazar() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 600 && !_cargando && _pagina < _ultima) _cargarProductos();
  }

  void _aplicarInicio(
    Map<String, dynamic> d, {
    required bool offline,
    required String fechaOffline,
  }) {
    final anios = aMapa(d['anios']);
    setState(() {
      _inicio = d;
      _loc = aInt(d['location_id']);
      _pdt = aTexto(d['price_detal_type']).isEmpty ? null : aTexto(d['price_detal_type']);
      _pmt = aTexto(d['price_mayor_type']).isEmpty ? null : aTexto(d['price_mayor_type']);
      _categorias = [];
      _marcasElegidas = [];
      _referencia = '';
      _vehiculos = parsearVehiculos(d['vehiculos']);
      if (aInt(anios['desde']) > 0) _anioDesde = aInt(anios['desde']);
      if (aInt(anios['hasta']) > 0) _anioHasta = aInt(anios['hasta']);
      _puedePedido = aBool(d['puede_pedido']);
      _conteoTipos = const {};
      _motores = const [];
      _usandoOffline = offline;
      _fechaOffline = fechaOffline;
    });
    _reiniciar(forzarRed: !offline);
  }

  Future<void> _cargarInicio([int? loc]) async {
    setState(() => _errorInicio = null);
    try {
      final d = exigirExito(await widget.api.get('/catalogo/inicio', query: {if (loc != null) 'location_id': '$loc'}));
      if (!mounted) return;
      final offline = esRespuestaOffline(d);
      _aplicarInicio(
        d,
        offline: offline,
        fechaOffline: fechaRespuestaOffline(d),
      );
    } on ApiError catch (e) {
      if (e.sinRed) {
        try {
          if (loc != null && loc > 0) {
            final alm = await CatalogoOffline.instancia.leerAlmacen(_uid, loc);
            if (alm != null && alm.inicio.isNotEmpty && mounted) {
              await _refrescarResumenesOffline();
              if (!mounted) return;
              _aplicarInicio(alm.inicio, offline: true, fechaOffline: alm.guardadoEn);
              return;
            }
          } else {
            final guardado = await CatalogoOffline.instancia.leerInicio(_uid);
            if (guardado != null && mounted) {
              await _refrescarResumenesOffline();
              if (!mounted) return;
              _aplicarInicio(guardado.$1, offline: true, fechaOffline: guardado.$2);
              return;
            }
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _errorInicio = e.status == 403
            ? (e.mensaje.contains('almac') ? e.mensaje : 'Tu rol no puede usar el catálogo.')
            : (e.sinRed
                ? '${e.avisoCorto}. Descarga el catálogo cuando tengas señal para usarlo sin internet.'
                : e.mensaje));
      }
    }
  }

  /// Cuántos filtros se apartan de lo de siempre (detal y mayor, con existencia, sin promo, todas las categorías).
  int get _filtrosActivos =>
      (_vista != 'ambos' ? 1 : 0) +
      (_conStock ? 0 : 1) +
      (_promo ? 1 : 0) +
      (_categorias.isNotEmpty ? 1 : 0) +
      (_marcasElegidas.isNotEmpty ? 1 : 0) +
      (_referencia.isNotEmpty ? 1 : 0);

  List<OpcionDeFiltro> get _opcionesCategorias => opcionesDeFiltro(_inicio?['categorias']);
  List<OpcionDeFiltro> get _marcas => opcionesDeFiltro(_inicio?['marcas']);
  List<OpcionDeFiltro> get _referencias => opcionesDeFiltro(_inicio?['referencias']);

  /// Lo que acota la lista, igual en el listado, el PDF, el Excel y la ficha.
  Map<String, String> get _acota => {
        if (_referencia.isNotEmpty)
          'category_ids': _referencia
        else if (_categorias.isNotEmpty)
          'category_ids': _categorias.join(','),
        if (_marcasElegidas.isNotEmpty) 'brand_ids': _marcasElegidas.join(','),
      };

  /// Los parámetros propios del modo actual (`productos`, `ficha` o `filtros`).
  Map<String, String> get _paramsModo {
    if (_modo == 'filtros') {
      return {
        'modo': 'filtros',
        ..._fv.parametrosQuery(),
      };
    }
    return {
      'modo': _modo,
      if (_modo == 'ficha') 'ficha_filter': 'con',
      ..._acota,
      'promo': _promo ? '1' : '',
    };
  }

  void _cambiarModo(String nuevo) {
    if (nuevo == _modo) return;
    _sugTimer?.cancel();
    setState(() {
      if (nuevo == 'filtros') {
        _categorias = [];
        _marcasElegidas = [];
        _referencia = '';
        _promo = false;
      } else if (_modo == 'filtros') {
        _fv = FiltroVehiculo.vacio;
        _conteoTipos = const {};
        _motores = const [];
      }
      _modo = nuevo;
      _todos = false;
      _sugerencias = const [];
      _mostrarSugs = false;
    });
    _reiniciar();
  }

  Future<void> _elegirCategoriasChecklist() async {
    final opciones = _opcionesCategorias;
    if (opciones.isEmpty) return;
    final r = await elegirVariasDeLista(
      context,
      titulo: 'Categorías',
      todas: 'Todas las categorías',
      opciones: opciones,
      elegidas: [for (final id in _categorias) '$id'],
    );
    if (r == null || !mounted) return;
    final nuevas = <int>[
      for (final s in r)
        if (aInt(s) > 0) aInt(s),
    ];
    if (nuevas.join(',') == _categorias.join(',') && (nuevas.isEmpty || _referencia.isEmpty)) return;
    setState(() {
      _categorias = nuevas;
      if (nuevas.isNotEmpty) _referencia = '';
      _todos = false;
    });
    _reiniciar();
  }

  Future<void> _elegirMarcasChecklist() async {
    final opciones = _marcas;
    if (opciones.isEmpty) return;
    final r = await elegirVariasDeLista(
      context,
      titulo: 'Marcas',
      todas: 'Todas las marcas',
      opciones: opciones,
      elegidas: _marcasElegidas,
    );
    if (r == null || !mounted) return;
    if (r.join(',') == _marcasElegidas.join(',')) return;
    setState(() {
      _marcasElegidas = r;
      _todos = false;
    });
    _reiniciar();
  }

  /// La hoja de los filtros: vista de precios, existencia, promociones, marcas y categorías en checklist con buscador.
  Future<void> _abrirFiltros() async {
    final r = await showModalBottomSheet<_Filtros>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaFiltros(
        inicial: _Filtros(
          vista: _vista,
          conStock: _conStock,
          promo: _promo,
          categorias: _categorias,
          marcas: _marcasElegidas,
          referencia: _referencia,
        ),
        categorias: aListaDeMapas(_inicio?['categorias']),
        marcas: _marcas,
        referencias: _referencias,
        conVista: _tiposDetal.isNotEmpty && _tiposMayor.isNotEmpty,
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      _vista = r.vista;
      _conStock = r.conStock;
      _promo = r.promo;
      _categorias = r.categorias;
      _marcasElegidas = r.marcas;
      _referencia = r.referencia;
      _todos = false;
    });
    _reiniciar();
  }

  /// PDF y Excel del catálogo (3 nov 2026), con los MISMOS filtros que se están mirando (o solo los productos marcados
  /// si el usuario eligió productos específicos sin «Seleccionar todos»).
  Future<void> _exportar(bool excel) async {
    if (_exportando || _loc == null) return;
    if (excel && _usandoOffline) {
      avisoCorto(context, 'Sin conexión: el Excel requiere red, pero puedes exportar y compartir en PDF.', mal: true);
      return;
    }
    setState(() {
      _exportando = true;
      _exportandoTipo = excel ? 'Excel' : 'PDF';
    });
    if (!excel && (_usandoOffline || widget.api.sinRedReciente)) {
      await _exportarPdfLocal();
      return;
    }
    final soloElegidos = !_todos && _elegidos.isNotEmpty;
    final q = {
      ..._filtros,
      if (soloElegidos)
        'variation_ids': _elegidos.keys.join(',')
      else ...{
        'search': _buscar.text.trim(),
        ..._paramsModo,
        'stock_filter': _conStock ? 'con' : '',
      },
    };
    final url = Uri.parse('$apiBase/catalogo/${excel ? 'excel' : 'pdf'}').replace(queryParameters: q).toString();
    final donde = _lugar;
    final hoy = DateTime.now();
    final fecha = '${hoy.day.toString().padLeft(2, '0')}-${hoy.month.toString().padLeft(2, '0')}-${hoy.year}';
    final nombre = excel ? 'Catálogo${donde.isEmpty ? '' : ' $donde'} $fecha.xlsx' : 'Catálogo${donde.isEmpty ? '' : ' $donde'}.pdf';
    final error = await compartirPdf(widget.api, url, nombre, 'Catálogo de productos${donde.isEmpty ? '' : ' de $donde'}', excel: excel);
    if (!mounted) return;
    if (!excel && error != null && (error.toLowerCase().contains('conexión') || error.toLowerCase().contains('tardó'))) {
      await _exportarPdfLocal();
      return;
    }
    setState(() {
      _exportando = false;
      _exportandoTipo = '';
    });
    if (error != null) avisoCorto(context, error, mal: true);
  }

  Future<void> _exportarPdfLocal() async {
    final loc = _loc;
    if (loc == null) {
      if (mounted) {
        setState(() {
          _exportando = false;
          _exportandoTipo = '';
        });
      }
      return;
    }
    try {
      await CatalogoOffline.instancia.preparar();
    } catch (_) {}

    List<Map<String, dynamic>> items = const [];
    var donde = _lugar;
    var lblD = _labelDetal;
    var lblM = _labelMayor;

    if (!_todos && _elegidos.isNotEmpty) {
      items = _elegidos.values.toList();
    } else {
      final localRes = await CatalogoOffline.instancia.consultarTodosParaPdf(
        usuarioId: _uid,
        locationId: loc,
        extras: _extras,
        priceDetalType: _pdt,
        priceMayorType: _pmt,
        vista: _vista,
        modo: _modo,
        search: _buscar.text.trim(),
        conStock: _conStock,
        promo: _promo,
        categorias: _categorias,
        referencia: _referencia,
        marcas: _marcasElegidas,
        fv: _fv,
        maxItems: topePdfCatalogo,
      );
      if (localRes != null) {
        if (localRes.total > topePdfCatalogo) {
          if (!mounted) return;
          setState(() {
            _exportando = false;
            _exportandoTipo = '';
          });
          avisoCorto(context, 'Hay ${formatoEntero(localRes.total)} productos: filtra hasta $topePdfCatalogo para generar el PDF sin conexión.', mal: true);
          return;
        }
        items = localRes.items;
        if (localRes.locationName.isNotEmpty) donde = localRes.locationName;
        if (localRes.labelDetal.isNotEmpty) lblD = localRes.labelDetal;
        if (localRes.labelMayor.isNotEmpty) lblM = localRes.labelMayor;
      } else if (_productos.isNotEmpty) {
        items = _productos.take(topePdfCatalogo).toList();
      }
    }

    if (items.isEmpty) {
      if (!mounted) return;
      setState(() {
        _exportando = false;
        _exportandoTipo = '';
      });
      avisoCorto(context, 'No hay productos cargados para generar el PDF.', mal: true);
      return;
    }

    final bytes = await PdfCatalogoOffline.generarAsync(
      titulo: donde.isEmpty ? 'GHM · Catálogo' : 'GHM · $donde',
      ubicacion: donde,
      vista: _vista,
      labelDetal: lblD,
      labelMayor: lblM,
      items: items,
      esOffline: true,
    );
    final nombre = 'Catálogo${donde.isEmpty ? '' : ' $donde'}.pdf';
    final error = await PdfCatalogoOffline.compartirPdfLocal(
      bytes: bytes,
      nombre: nombre,
      texto: 'Catálogo de productos${donde.isEmpty ? '' : ' de $donde'}',
    );
    if (!mounted) return;
    setState(() {
      _exportando = false;
      _exportandoTipo = '';
    });
    if (error != null) avisoCorto(context, error, mal: true);
  }

  Future<void> _abrirDescargaOffline() async {
    final ubicaciones = aListaDeMapas(_inicio?['ubicaciones']);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaDescargaCatalogo(
        api: widget.api,
        usuarioId: _uid,
        locActual: _loc,
        pdt: _pdt,
        pmt: _pmt,
        ubicaciones: ubicaciones,
        resumenesIniciales: _resumenesOffline,
        alCambiar: (nuevos) {
          if (mounted) {
            setState(() => _resumenesOffline = nuevos);
          }
        },
      ),
    );
    await _refrescarResumenesOffline();
  }

  Map<String, dynamic> get _ubicacion => aListaDeMapas(_inicio?['ubicaciones']).where((u) => aInt(u['id']) == _loc).firstOrNull ?? const {};

  /// Lo que se mira: el nombre que dio el servidor con la última página, o el del principal mientras llega.
  String get _lugar => _extras.isNotEmpty && _nombreLugar.isNotEmpty ? _nombreLugar : aTexto(_ubicacion['nombre']);

  /// Elegir los almacenes (7 nov 2026): una hoja con una casilla por almacén. El primero marcado es el principal; si
  /// cambia, se vuelven a pedir sus tipos de precio (`catalogo/inicio`), como al cambiar de almacén antes.
  Future<void> _elegirAlmacenes() async {
    final ubicaciones = aListaDeMapas(_inicio?['ubicaciones']);
    if (_loc == null || ubicaciones.length < 2) return;
    final r = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => HojaAlmacenesCatalogo(ubicaciones: ubicaciones, elegidos: [_loc!, ..._extras]),
    );
    if (r == null || r.isEmpty || !mounted) return;
    final principal = r.first;
    final extras = r.skip(1).toList();
    if (principal == _loc && extras.join(',') == _extras.join(',')) return;
    setState(() {
      _todos = false;
      _elegidos.clear();
      _extras = extras;
      _nombreLugar = '';
    });
    if (principal != _loc) {
      _cargarInicio(principal);
    } else {
      _reiniciar();
    }
  }
  List<Map<String, dynamic>> get _tiposDetal => aListaDeMapas(_ubicacion['detal']);
  List<Map<String, dynamic>> get _tiposMayor => aListaDeMapas(_ubicacion['mayor']);

  void _reiniciar({bool forzarRed = false}) {
    _productos.clear();
    _pagina = 0;
    _ultima = 1;
    _total = 0;
    _error = null;
    _cargarProductos(forzarRed: forzarRed);
    _cargarSinProducto(reiniciar: true);
  }

  Map<String, String> get _filtros => {
        'location_id': '${_loc ?? ''}',
        if (_extras.isNotEmpty) 'location_ids': _extras.join(','),
        if (_pdt != null) 'price_detal_type': _pdt!,
        if (_pmt != null) 'price_mayor_type': _pmt!,
        'price_view': _vista,
      };

  Future<Map<String, dynamic>?> _consultarLocal({int? paginaPedida}) async {
    final loc = _loc;
    if (loc == null) return null;
    try {
      return await CatalogoOffline.instancia.consultarLocal(
        usuarioId: _uid,
        locationId: loc,
        extras: _extras,
        priceDetalType: _pdt,
        priceMayorType: _pmt,
        vista: _vista,
        modo: _modo,
        search: _buscar.text.trim(),
        conStock: _conStock,
        promo: _promo,
        categorias: _categorias,
        referencia: _referencia,
        marcas: _marcasElegidas,
        fv: _fv,
        page: paginaPedida ?? (_pagina + 1),
      );
    } catch (_) {
      return null;
    }
  }

  void _aplicarPaginaProductos(
    Map<String, dynamic> r, {
    required bool offline,
    required String fechaOffline,
  }) {
    final pag = aInt(r['current_page']);
    final tiposRaw = r['tipos'];
    final motoresRaw = r['motores'];
    setState(() {
      _productos.addAll(aListaDeMapas(r['data']));
      _pagina = pag;
      _ultima = aInt(r['last_page']);
      _total = aInt(r['total']);
      _labelDetal = aTexto(r['label_detal']);
      _labelMayor = aTexto(r['label_mayor']);
      _nombreLugar = aTexto(r['location_name']);
      if (_modo == 'filtros' && pag == 1 && tiposRaw is Map) {
        _conteoTipos = {for (final e in tiposRaw.entries) aTexto(e.key): aInt(e.value)};
      }
      if (motoresRaw is List) {
        _motores = [for (final m in motoresRaw) if (aTexto(m).isNotEmpty) aTexto(m)];
      } else if (_fv.modelo.isEmpty) {
        _motores = const [];
      }
      _usandoOffline = offline;
      _fechaOffline = fechaOffline;
      _cargando = false;
    });
  }

  Future<void> _cargarProductos({bool forzarRed = false}) async {
    final loc = _loc;
    if (loc == null) return;
    final mio = ++_pedido;
    setState(() => _cargando = true);

    final descargadoEnIndice = _resumenesOffline.containsKey(loc);

    if (!forzarRed && _usandoOffline && descargadoEnIndice) {
      final localResp = await _consultarLocal();
      if (!mounted || mio != _pedido) return;
      if (localResp != null) {
        _aplicarPaginaProductos(localResp, offline: true, fechaOffline: fechaRespuestaOffline(localResp));
        return;
      }
    }

    try {
      final r = await widget.api.get(
        '/catalogo/productos',
        query: {
          ..._filtros,
          'search': _buscar.text.trim(),
          ..._paramsModo,
          'stock_filter': _conStock ? 'con' : '',
          'per_page': '50',
          'page': '${_pagina + 1}',
        },
        espera: (widget.api.sinRedReciente && descargadoEnIndice) ? const Duration(seconds: 3) : const Duration(seconds: 30),
      );
      if (!mounted || mio != _pedido) return;
      final offline = esRespuestaOffline(r);
      if (offline) {
        final localResp = await _consultarLocal();
        if (!mounted || mio != _pedido) return;
        if (localResp != null) {
          _aplicarPaginaProductos(localResp, offline: true, fechaOffline: fechaRespuestaOffline(localResp));
          return;
        }
      }
      _aplicarPaginaProductos(
        r,
        offline: offline,
        fechaOffline: fechaRespuestaOffline(r),
      );
    } on ApiError catch (e) {
      if (e.sinRed) {
        final localResp = await _consultarLocal();
        if (!mounted || mio != _pedido) return;
        if (localResp != null) {
          _aplicarPaginaProductos(localResp, offline: true, fechaOffline: fechaRespuestaOffline(localResp));
          return;
        }
      }
      if (!mounted || mio != _pedido) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  Future<List<String>> _pedirMotores(String marca, String modelo) async {
    if (_loc == null || marca.isEmpty || modelo.isEmpty) return const [];
    if (_usandoOffline) {
      return CatalogoOffline.instancia.motoresLocales(usuarioId: _uid, locationId: _loc!, marca: marca, modelo: modelo);
    }
    try {
      final r = await widget.api.get('/catalogo/productos', query: {
        'location_id': '$_loc',
        'modo': 'filtros',
        'veh_marca': marca,
        'veh_modelo': modelo,
        'per_page': '1',
      });
      final m = r['motores'];
      if (m is List) {
        return [for (final item in m) if (aTexto(item).isNotEmpty) aTexto(item)];
      }
    } on ApiError catch (e) {
      if (e.sinRed) {
        return CatalogoOffline.instancia.motoresLocales(usuarioId: _uid, locationId: _loc!, marca: marca, modelo: modelo);
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _abrirFiltrosVehiculo() async {
    final r = await abrirHojaFiltrosVehiculo(
      context,
      inicial: _fv,
      vehiculos: _vehiculos,
      anioDesde: _anioDesde,
      anioHasta: _anioHasta,
      motoresIniciales: _motores,
      alPedirMotores: _pedirMotores,
      multiTipo: false,
      mostrarMotor: true,
      conteoTipos: _conteoTipos,
    );
    if (r == null || !mounted) return;
    setState(() => _fv = r);
    _reiniciar();
  }

  void _pedirSugerencias(String q) {
    _sugTimer?.cancel();
    final texto = q.trim();
    if (_modo != 'filtros' || texto.length < 2) {
      if (_sugerencias.isNotEmpty || _mostrarSugs) {
        setState(() {
          _sugerencias = const [];
          _mostrarSugs = false;
        });
      }
      return;
    }
    _sugTimer = Timer(const Duration(milliseconds: 220), () async {
      final seq = ++_sugSeq;
      if (_usandoOffline && _loc != null) {
        final lista = await CatalogoOffline.instancia.sugerenciasLocales(usuarioId: _uid, locationId: _loc!, query: texto);
        if (!mounted || seq != _sugSeq || _modo != 'filtros') return;
        setState(() {
          _sugerencias = lista;
          _mostrarSugs = lista.isNotEmpty;
        });
        return;
      }
      try {
        final r = await widget.api.get('/catalogo/vehiculos/sugerencias', query: {'q': texto});
        if (!mounted || seq != _sugSeq || _modo != 'filtros') return;
        final lista = aListaDeMapas(r['sugerencias']);
        setState(() {
          _sugerencias = lista;
          _mostrarSugs = lista.isNotEmpty;
        });
      } on ApiError catch (e) {
        if (e.sinRed && _loc != null) {
          final lista = await CatalogoOffline.instancia.sugerenciasLocales(usuarioId: _uid, locationId: _loc!, query: texto);
          if (!mounted || seq != _sugSeq || _modo != 'filtros') return;
          setState(() {
            _sugerencias = lista;
            _mostrarSugs = lista.isNotEmpty;
          });
        }
      } catch (_) {}
    });
  }

  bool get _debeCargarBloque {
    final q = _buscar.text.trim();
    if (_modo == 'filtros') return _fv.tieneVehiculoOReferencia || q.length >= 2;
    if (_modo == 'productos') return q.length >= 2;
    return false;
  }

  Future<void> _cargarSinProducto({required bool reiniciar}) async {
    if (_loc == null || !_debeCargarBloque || _usandoOffline) {
      if (_sinProducto.isNotEmpty || _corregida.isNotEmpty || _sinTotal > 0) {
        setState(() {
          _sinProducto = const [];
          _sinTotal = 0;
          _sinDesde = 0;
          _corregida = '';
          _cargandoSin = false;
        });
      }
      return;
    }
    final seq = ++_sinSeq;
    final desde = reiniciar ? 0 : _sinDesde;
    setState(() => _cargandoSin = true);
    try {
      final r = await widget.api.get('/catalogo/vehiculos/bloque', query: {
        'location_id': '$_loc',
        'search': _buscar.text.trim(),
        ..._fv.parametrosQuery(),
        'desde': '$desde',
      });
      if (!mounted || seq != _sinSeq) return;
      final fichas = aListaDeMapas(r['fichas']);
      setState(() {
        _sinProducto = reiniciar ? fichas : [..._sinProducto, ...fichas];
        _sinTotal = aInt(r['total']);
        _sinDesde = aInt(r['desde']);
        _corregida = aTexto(r['corregida']);
        _cargandoSin = false;
      });
    } catch (_) {
      if (!mounted || seq != _sinSeq) return;
      setState(() => _cargandoSin = false);
    }
  }

  /// Todo lo filtrado ya está en pantalla (no queda otra página por pedir).
  bool get _todoCargado => _pagina >= _ultima && _productos.length >= _total;

  /// Cómo está la casilla de «Seleccionar todos»: marcada (todos), a medias (algunos) o vacía.
  bool? get _estadoTodos {
    if (_todos) return true;
    if (_elegidos.isEmpty) return false;
    final todosDentro = _total > 0 && _todoCargado && _productos.every((p) => _elegidos.containsKey(aInt(p['id'])));
    return todosDentro ? true : null;
  }

  /// «Seleccionar todos»: si caben en una ficha, se marcan uno por uno (se puede quitar cualquiera); si no, va todo lo
  /// filtrado ([_todos]). Lo marcado aparte no viaja con «todos»: se avisa en vez de perderlo callado.
  void _alternarTodos() {
    if (_estadoTodos == true) {
      setState(() {
        _todos = false;
        _elegidos.clear();
      });
      return;
    }
    if (_total == 0) return;
    HapticFeedback.selectionClick();
    final faltan = [for (final p in _productos) if (!_elegidos.containsKey(aInt(p['id']))) p];
    if (_todoCargado && _elegidos.length + faltan.length <= maxProductosCatalogo) {
      setState(() {
        for (final p in faltan) {
          _elegidos[aInt(p['id'])] = p;
        }
      });
      return;
    }
    final habia = _elegidos.length;
    setState(() {
      _elegidos.clear();
      _todos = true;
    });
    if (habia > 0) avisoCorto(context, 'Van los ${formatoEntero(_total)} de estos filtros; lo que marcaste aparte se quitó.');
  }

  void _alterar(Map<String, dynamic> p) {
    final id = aInt(p['id']);
    if (_todos) {
      // Con «todos» puesto, quitar uno solo se puede si el resto cabe en una ficha: se pasa a elegirlos sueltos.
      if (_todoCargado && _total <= maxProductosCatalogo) {
        setState(() {
          _todos = false;
          for (final q in _productos) {
            _elegidos[aInt(q['id'])] = q;
          }
          _elegidos.remove(id);
        });
      } else {
        avisoCorto(context, 'Con «Seleccionar todos» van los ${formatoEntero(_total)}. Para elegir uno por uno, quítalo.');
      }
      return;
    }
    setState(() {
      if (_elegidos.containsKey(id)) {
        _elegidos.remove(id);
      } else if (_elegidos.length >= maxProductosCatalogo) {
        avisoCorto(context, 'Una ficha lleva como mucho $maxProductosCatalogo productos.');
      } else {
        _elegidos[id] = p;
      }
    });
  }

  /// Cuántos van a la ficha: lo marcado, o con «todos», todo lo filtrado.
  int get _cuantos => _todos ? _total : _elegidos.length;

  List<ProductoPos> _productosParaPos() => [
        for (final p in _elegidos.values)
          ProductoPos.desde({
            'variation_id': aInt(p['id']),
            'product_id': aInt(p['product_id']),
            'nombre': [aTexto(p['product_name']), if (aTexto(p['type']) == 'variable' && aTexto(p['variation_name']).isNotEmpty) aTexto(p['variation_name'])].join(' - '),
            'sku': aTexto(p['sub_sku']),
            'tipo': aTexto(p['type']).isEmpty ? 'single' : aTexto(p['type']),
            'imagen': aTexto(p['image_url']),
            'maneja_stock': p['stock'] != null,
            'stock': p['stock'],
            'stock_texto': aTexto(p['stock_texto']),
            'unidad': aTexto(p['unidad']),
            'precios': [
              if (aNumONulo(p['price_detal']) != null && aNum(p['price_detal']) > 0)
                {'tipo': _pdt ?? 'pd1', 'nombre': _labelDetal.isEmpty ? 'Detal' : _labelDetal, 'monto': aNum(p['price_detal'])},
              if (aNumONulo(p['price_mayor']) != null && aNum(p['price_mayor']) > 0)
                {'tipo': _pmt ?? 'pm1', 'nombre': _labelMayor.isEmpty ? 'Mayor' : _labelMayor, 'monto': aNum(p['price_mayor'])},
            ],
          }),
      ];

  Future<void> _abrirPedidoConElegidos() async {
    if (_elegidos.isEmpty || _loc == null) return;
    final msg = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => PosSolicitudPantalla(
          api: widget.api,
          tipo: 'pedido',
          conv: widget.conv,
          ubicacionInicial: _loc!,
          productosIniciales: _productosParaPos(),
        ),
      ),
    );
    if (msg != null && mounted) Navigator.of(context).pop(msg);
  }

  Future<void> _abrirDetalle(Map<String, dynamic> p) async {
    if (_loc == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaDetalleProducto(
        api: widget.api,
        p: p,
        locationId: _loc!,
        modoFiltros: _modo == 'filtros' || aTexto(p['filtro_tipo']).isNotEmpty,
        parametrosVehiculo: _fv.parametrosQuery(),
        labelDetal: _labelDetal,
        labelMayor: _labelMayor,
        elegido: _todos || _elegidos.containsKey(aInt(p['id'])),
        alAlternar: () => _alterar(p),
      ),
    );
  }

  Future<void> _solicitarFicha(Map<String, dynamic> f) async {
    if (_loc == null || !_puedePedido) return;
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaSolicitarFiltro(api: widget.api, ficha: f, locationId: _loc!),
    );
    if (id != null && mounted) avisoCorto(context, 'Solicitud enviada (#$id).');
  }

  Future<void> _publicar() async {
    final todos = _todos;
    final cuantos = _cuantos;
    if (cuantos == 0) return;
    final nota = TextEditingController();
    final enviar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(h).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(cuantos == 1 ? 'Publicar 1 producto' : (todos ? 'Publicar los ${formatoEntero(cuantos)} productos' : 'Publicar $cuantos productos'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 4),
            Text('${aTexto(_ubicacion['nombre'])} · ${_vista == 'detal' ? 'solo detal' : (_vista == 'mayor' ? 'solo mayor' : 'detal y mayor')}',
                style: TextStyle(fontSize: 13.5, color: pal.gris)),
            // La ficha del chat es de UN almacén (con su enlace firmado): con varios, se publica con el principal.
            if (_extras.isNotEmpty)
              Padding(
                key: const ValueKey('cc_varios_aviso'),
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Se publica con los precios y el stock de ${aTexto(_ubicacion['nombre'])}: lo que solo está en los otros almacenes no sale en la ficha.',
                  style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.tinta2),
                ),
              ),
            if (todos)
              Container(
                key: const ValueKey('cc_todos_aviso'),
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  'Va todo lo que estás viendo con estos filtros. En el chat la ficha enseña los primeros, y «Abrir catálogo» '
                  'los trae todos.${cuantos > topePdfCatalogo ? ' El PDF admite hasta $topePdfCatalogo: si lo van a pedir, filtra por categoría.' : ''}',
                  style: TextStyle(fontSize: 13, height: 1.35, color: pal.tinta2),
                ),
              ),
            const SizedBox(height: 14),
            TextField(
              controller: nota,
              maxLines: 3,
              minLines: 2,
              inputFormatters: [LengthLimitingTextInputFormatter(300)],
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Una nota para el grupo (opcional)',
                filled: true,
                fillColor: pal.superficie,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => Navigator.of(h).pop(true),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm),
              icon: const Icon(Icons.send_rounded, size: 19),
              label: const Text('Publicar en el chat', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    final texto = nota.text.trim();
    nota.dispose();
    if (enviar != true || !mounted) return;
    setState(() => _publicando = true);
    final camposPublicar = <String, String>{
      'conversacion_id': '${widget.conv}',
      ..._filtros,
      if (todos) ...{
        // Sin ids: el servidor publica todo lo filtrado, con los MISMOS filtros que el listado.
        'search': _buscar.text.trim(),
        ..._paramsModo,
        'stock_filter': _conStock ? 'con' : '',
        'page': '1',
      } else
        // Separados por comas: el servidor no acepta una lista.
        'variation_ids': _elegidos.keys.join(','),
      if (texto.isNotEmpty) 'nota': texto,
    };
    try {
      final r = exigirExito(await widget.api.post('/ajax/catalogo_publicar', camposPublicar));
      if (!mounted) return;
      final n = aInt(r['total']);
      Navigator.of(context).pop(n == 1 ? '🏷️ Producto publicado en el chat' : '🏷️ $n productos publicados en el chat');
    } on ApiError catch (e) {
      if (e.sinRed && _local != null) {
        final resumen = cuantos == 1
            ? '1 producto de ${aTexto(_ubicacion['nombre'])}'
            : '$cuantos productos de ${aTexto(_ubicacion['nombre'])}';
        await CatalogoOffline.instancia.encolarPublicacion(
          _local,
          _uid,
          cuerpo: camposPublicar,
          resumen: resumen,
        );
        if (!mounted) return;
        Navigator.of(context).pop('📥 Sin conexión: la ficha del catálogo quedó en cola y se enviará sola al volver la señal.');
        return;
      }
      if (!mounted) return;
      setState(() => _publicando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se publicó.' : e.mensaje, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inicio = _inicio;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Catálogo', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            if (inicio != null)
              Text(
                _total == 1 ? '$_lugar · 1 producto' : '$_lugar · ${formatoEntero(_total)} productos',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: pal.gris),
              ),
          ],
        ),
        actions: [
          if (inicio != null)
            IconButton(
              key: const ValueKey('cc_descarga_offline'),
              tooltip: _almacenDescargado ? 'Catálogo guardado sin conexión' : 'Descargar catálogo offline',
              onPressed: _abrirDescargaOffline,
              icon: Icon(
                _almacenDescargado ? Icons.offline_pin_rounded : Icons.download_for_offline_outlined,
                color: _almacenDescargado ? pal.oscuro(const Color(0xFF15803D)) : null,
              ),
            ),
          if (inicio != null)
            IconButton(
              key: const ValueKey('cc_vista_lista'),
              tooltip: _vistaLista ? 'Ver en tarjetas' : 'Ver en lista',
              onPressed: () => setState(() => _vistaLista = !_vistaLista),
              icon: Icon(_vistaLista ? Icons.grid_view_rounded : Icons.view_list_rounded),
            ),
          if (inicio != null)
            PopupMenuButton<bool>(
              key: const ValueKey('cc_exportar'),
              tooltip: 'Exportar el catálogo',
              enabled: !_exportando,
              icon: _exportando
                  ? const SizedBox(width: 20, height: 20, child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2.2)))
                  : const Icon(Icons.ios_share_rounded),
              onSelected: _exportar,
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, key: ValueKey('cc_exportar_pdf'), child: Row(children: [Icon(Icons.picture_as_pdf_rounded, size: 19), SizedBox(width: 10), Text('PDF')])),
                PopupMenuItem(value: true, key: ValueKey('cc_exportar_excel'), child: Row(children: [Icon(Icons.table_chart_rounded, size: 19), SizedBox(width: 10), Text('Excel')])),
              ],
            ),
        ],
      ),
      body: inicio == null
          ? CargandoFicha(error: _errorInicio, alReintentar: _errorInicio == null ? null : () => _cargarInicio())
          : Column(
              children: [
                _filtrosArriba(),
                if (_exportando)
                  Container(
                    key: const ValueKey('cc_banner_exportando'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    color: pal.claro(const Color(0xFFEFF6FF)),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2, color: pal.oscuro(azulGhm)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Preparando $_exportandoTipo del catálogo…',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(azulGhm)),
                          ),
                        ),
                      ],
                    ),
                  ),
                _barraTodos(),
                if (_usandoOffline)
                  BannerDatosOffline(
                    guardadoEn: _fechaOffline,
                    margen: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                    alReintentar: () => _cargarInicio(_loc),
                  ),
                Expanded(child: _rejilla()),
              ],
            ),
      bottomNavigationBar: _elegidos.isEmpty && !_todos
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_puedePedido && _elegidos.isNotEmpty && !_todos) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _elegidos.length == 1 ? '1 producto elegido' : '${_elegidos.length} productos elegidos',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris),
                            ),
                          ),
                          TextButton(
                            onPressed: _publicando
                                ? null
                                : () => setState(() {
                                      _todos = false;
                                      _elegidos.clear();
                                    }),
                            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 36), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                            child: const Text('Quitar todo'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: FilledButton.tonal(
                              key: const ValueKey('cc_crear_pedido'),
                              onPressed: _publicando ? null : _abrirPedidoConElegidos,
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48), padding: const EdgeInsets.symmetric(horizontal: 10)),
                              child: const FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.shopping_bag_outlined, size: 18),
                                    SizedBox(width: 6),
                                    Text('Pedido', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: FilledButton(
                              key: const ValueKey('cc_enviar'),
                              onPressed: _publicando || _cuantos == 0 ? null : _publicar,
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: azulGhm, padding: const EdgeInsets.symmetric(horizontal: 10)),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.send_rounded, size: 18),
                                    const SizedBox(width: 6),
                                    Text(
                                      _publicando ? 'Publicando…' : 'Enviar ${_elegidos.length} al chat',
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else
                      Row(
                        children: [
                          TextButton(
                            onPressed: _publicando
                                ? null
                                : () => setState(() {
                                      _todos = false;
                                      _elegidos.clear();
                                    }),
                            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 48)),
                            child: const Text('Quitar todo'),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey('cc_enviar'),
                              // Con «todos», mientras se recargan los filtros todavía no se sabe cuántos son.
                              onPressed: _publicando || _cuantos == 0 ? null : _publicar,
                              style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm, padding: const EdgeInsets.symmetric(horizontal: 12)),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.send_rounded, size: 19),
                                    const SizedBox(width: 8),
                                    Text(
                                      _publicando
                                          ? 'Publicando…'
                                          : (_todos ? (_total > 0 ? 'Enviar los ${formatoEntero(_total)} al chat' : 'Enviar al chat') : 'Enviar ${_elegidos.length} al chat'),
                                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  /// La casilla de «Seleccionar todos» (4 nov 2026, «la opción para seleccionar todos los productos y enviarlos al
  /// chat»), sobre la rejilla, con cuántos hay y cuántos van.
  Widget _barraTodos() {
    final estado = _estadoTodos;
    final marcados = _todos ? _total : _elegidos.length;
    final titulo = estado == true ? 'Quitar la selección' : 'Seleccionar todos';
    // Mientras se recargan los filtros no se sabe cuántos hay: la fila se queda (no salta la rejilla) y sin número.
    final cuenta = _cargando && _productos.isEmpty
        ? ''
        : (marcados > 0 ? '${formatoEntero(marcados)} de ${formatoEntero(_total)}' : (_total == 1 ? '1 producto' : '${formatoEntero(_total)} productos'));
    final alTocar = _publicando ? null : _alternarTodos;
    return Semantics(
      button: true,
      checked: estado == true,
      label: cuenta.isEmpty ? titulo : '$titulo, $cuenta',
      excludeSemantics: true,
      onTap: alTocar,
      child: Material(
        color: pal.pantalla(pal.superficie),
        child: InkWell(
          key: const ValueKey('cc_todos'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 14, 0),
            child: Row(
              children: [
                // Toda la fila recoge el toque (48 de alto, fácil de acertar); la casilla dice cómo está.
                Checkbox(value: estado, tristate: true, activeColor: azulGhm, onChanged: alTocar == null ? null : (_) => _alternarTodos()),
                Expanded(
                  child: Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(azulGhm))),
                ),
                Text(
                  cuenta,
                  key: const ValueKey('cc_todos_cuenta'),
                  style: TextStyle(fontSize: 13, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _filtrosArriba() {
    final ubicaciones = aListaDeMapas(_inicio?['ubicaciones']);
    final categorias = aListaDeMapas(_inicio?['categorias']);
    final nombresCat = <int, String>{
      for (final c in categorias) aInt(c['id']): aTexto(c['nombre']),
    };
    final activos = _filtrosActivos;
    final esFiltros = _modo == 'filtros';
    final vehResumen = [_fv.marca, _fv.modelo, _fv.motor, _fv.anio].where((s) => s.isNotEmpty).join(' · ');
    return Container(
      color: pal.tarjeta,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SelectorModos(actual: _modo, alElegir: _cambiarModo),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _buscar,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) {
                    _espera?.cancel();
                    _espera = Timer(const Duration(milliseconds: 400), _reiniciar);
                    _pedirSugerencias(v);
                  },
                  onSubmitted: (_) {
                    _espera?.cancel();
                    if (_mostrarSugs) setState(() => _mostrarSugs = false);
                    _reiniciar();
                  },
                  decoration: InputDecoration(
                    hintText: esFiltros ? 'Buscar por vehículo, código o referencia' : 'Buscar por nombre o código',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _buscar.text.isEmpty
                        ? null
                        : IconButton(
                            key: const ValueKey('cc_buscar_limpiar'),
                            tooltip: 'Limpiar búsqueda',
                            onPressed: () {
                              _buscar.clear();
                              _espera?.cancel();
                              _sugTimer?.cancel();
                              setState(() {
                                _sugerencias = const [];
                                _mostrarSugs = false;
                              });
                              _reiniciar();
                            },
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: pal.superficie,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              if (ubicaciones.length > 1) ...[
                const SizedBox(width: 8),
                // Con varios almacenes marcados, el botón lo dice con su número en azul.
                Semantics(
                  button: true,
                  label: _extras.isEmpty ? 'Almacén: ${aTexto(_ubicacion['nombre'])}' : 'Almacenes: ${_extras.length + 1} marcados',
                  excludeSemantics: true,
                  child: Material(
                    color: _extras.isEmpty ? pal.superficie : pal.claro(Color(0xFFDBEAFE)),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: const ValueKey('cc_almacenes'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: _elegirAlmacenes,
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            Icon(Icons.warehouse_rounded, size: 19, color: pal.oscuro(azulGhm)),
                            if (_extras.isNotEmpty) ...[
                              const SizedBox(width: 4),
                              Text('${_extras.length + 1}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm))),
                            ],
                            Icon(Icons.arrow_drop_down_rounded, color: pal.gris),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (esFiltros && _mostrarSugs && _sugerencias.isNotEmpty)
            Container(
              key: const ValueKey('cc_sugerencias'),
              margin: const EdgeInsets.only(top: 6),
              constraints: const BoxConstraints(maxHeight: 210),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.borde),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _sugerencias.length,
                separatorBuilder: (_, __) => Divider(height: 1, color: pal.rayaSuave),
                itemBuilder: (_, i) {
                  final s = _sugerencias[i];
                  final label = aTexto(s['label']);
                  final sub = aTexto(s['sub']);
                  final q = aTexto(s['q']).isNotEmpty ? aTexto(s['q']) : label;
                  return InkWell(
                    key: ValueKey('cc_sug_$i'),
                    onTap: () {
                      _espera?.cancel();
                      _sugTimer?.cancel();
                      _buscar.text = q;
                      _buscar.selection = TextSelection.collapsed(offset: q.length);
                      setState(() {
                        _mostrarSugs = false;
                        _sugerencias = const [];
                      });
                      _reiniciar();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          Icon(Icons.directions_car_outlined, size: 16, color: pal.gris),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                          ),
                          if (sub.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: esFiltros
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _Chip(
                          key: const ValueKey('cc_filtros_vehiculo'),
                          texto: _fv.tieneAlgo ? 'Vehículo · ${_fv.totalActivos}' : 'Vehículo',
                          activa: _fv.tieneVehiculoOReferencia || _fv.uso.isNotEmpty,
                          icono: Icons.directions_car_outlined,
                          alTocar: _abrirFiltrosVehiculo,
                        ),
                        if (_fv.marca.isNotEmpty)
                          _Chip(
                            texto: _fv.modelo.isNotEmpty ? '${_fv.marca} ${_fv.modelo}' : _fv.marca,
                            activa: true,
                            icono: Icons.close_rounded,
                            etiqueta: 'Quitar vehículo',
                            alTocar: () {
                              setState(() {
                                _fv = _fv.copyWith(marca: '');
                                _motores = const [];
                              });
                              _reiniciar();
                            },
                          ),
                        if (_fv.motor.isNotEmpty)
                          _Chip(
                            texto: _fv.motor,
                            activa: true,
                            icono: Icons.close_rounded,
                            etiqueta: 'Quitar motor',
                            alTocar: () {
                              setState(() => _fv = _fv.copyWith(motor: ''));
                              _reiniciar();
                            },
                          ),
                        if (_fv.anio.isNotEmpty)
                          _Chip(
                            texto: _fv.anio,
                            activa: true,
                            icono: Icons.close_rounded,
                            etiqueta: 'Quitar año',
                            alTocar: () {
                              setState(() => _fv = _fv.copyWith(anio: ''));
                              _reiniciar();
                            },
                          ),
                        if (_fv.referenciaValida.isNotEmpty)
                          _Chip(
                            texto: 'Ref: ${_fv.referenciaValida}',
                            activa: true,
                            icono: Icons.close_rounded,
                            etiqueta: 'Quitar referencia',
                            alTocar: () {
                              setState(() => _fv = _fv.copyWith(referencia: ''));
                              _reiniciar();
                            },
                          ),
                        for (final t in FiltroVehiculo.tiposOrden)
                          _Chip(
                            key: ValueKey('cc_tipo_$t'),
                            texto: (_conteoTipos[t] ?? 0) > 0 ? '${nombreTipoFiltro(t)} (${formatoEntero(_conteoTipos[t]!)})' : nombreTipoFiltro(t),
                            activa: _fv.tipos.contains(t),
                            icono: iconoTipoFiltro(t),
                            alTocar: () {
                              setState(() => _fv = _fv.conTipoAlternado(t, multi: false));
                              _reiniciar();
                            },
                          ),
                        const _Separador(),
                        for (final u in FiltroVehiculo.usosOrden)
                          _Chip(
                            key: ValueKey('cc_uso_$u'),
                            texto: nombreUsoFiltro(u),
                            activa: _fv.uso == u,
                            alTocar: () {
                              setState(() => _fv = _fv.copyWith(uso: _fv.uso == u ? '' : u));
                              _reiniciar();
                            },
                          ),
                        const _Separador(),
                        _Chip(
                          texto: 'Con existencia',
                          activa: _conStock,
                          icono: Icons.inventory_2_outlined,
                          alTocar: () {
                            setState(() => _conStock = !_conStock);
                            _reiniciar();
                          },
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        // Lo de todos los días a un toque; lo activo va justo al lado de «Filtros» para verlo y quitarlo sin desplazar.
                        _Chip(
                          texto: activos > 0 ? 'Filtros · $activos' : 'Filtros',
                          activa: activos > 0,
                          icono: Icons.tune_rounded,
                          alTocar: _abrirFiltros,
                        ),
                        for (final catId in _categorias)
                          if ((nombresCat[catId] ?? '').isNotEmpty)
                            _Chip(
                              key: ValueKey('cc_cat_activa_$catId'),
                              texto: nombresCat[catId]!,
                              activa: true,
                              icono: Icons.close_rounded,
                              etiqueta: 'Quitar la categoría ${nombresCat[catId]}',
                              alTocar: () {
                                setState(() {
                                  _categorias = [for (final x in _categorias) if (x != catId) x];
                                  _todos = false;
                                });
                                _reiniciar();
                              },
                            ),
                        if (_referencia.isNotEmpty)
                          _Chip(
                            texto: nombreDeFiltro(_referencias, _referencia),
                            activa: true,
                            icono: Icons.close_rounded,
                            etiqueta: 'Quitar la referencia ${nombreDeFiltro(_referencias, _referencia)}',
                            alTocar: () {
                              setState(() {
                                _referencia = '';
                                _todos = false;
                              });
                              _reiniciar();
                            },
                          ),
                        for (final marcaId in _marcasElegidas)
                          if (nombreDeFiltro(_marcas, marcaId).isNotEmpty)
                            _Chip(
                              key: ValueKey('cc_marca_activa_$marcaId'),
                              texto: nombreDeFiltro(_marcas, marcaId),
                              activa: true,
                              icono: Icons.close_rounded,
                              etiqueta: 'Quitar la marca ${nombreDeFiltro(_marcas, marcaId)}',
                              alTocar: () {
                                setState(() {
                                  _marcasElegidas = [for (final x in _marcasElegidas) if (x != marcaId) x];
                                  _todos = false;
                                });
                                _reiniciar();
                              },
                            ),
                        if (categorias.isNotEmpty)
                          _Chip(
                            key: const ValueKey('cc_chip_categorias'),
                            texto: _categorias.isEmpty ? 'Categorías' : 'Categorías · ${_categorias.length}',
                            activa: _categorias.isNotEmpty,
                            icono: Icons.checklist_rounded,
                            alTocar: _elegirCategoriasChecklist,
                          ),
                        if (_marcas.isNotEmpty)
                          _Chip(
                            key: const ValueKey('cc_chip_marcas'),
                            texto: _marcasElegidas.isEmpty ? 'Marcas' : 'Marcas · ${_marcasElegidas.length}',
                            activa: _marcasElegidas.isNotEmpty,
                            icono: Icons.checklist_rounded,
                            alTocar: _elegirMarcasChecklist,
                          ),
                        const _Separador(),
                        _Chip(
                          texto: 'Con existencia',
                          activa: _conStock,
                          icono: Icons.inventory_2_outlined,
                          alTocar: () {
                            setState(() => _conStock = !_conStock);
                            _reiniciar();
                          },
                        ),
                        _Chip(
                          texto: 'Promociones',
                          activa: _promo,
                          icono: Icons.local_offer_outlined,
                          alTocar: () {
                            setState(() => _promo = !_promo);
                            _reiniciar();
                          },
                        ),
                      ],
                    ),
                  ),
          ),
          if (esFiltros && _fv.tieneVehiculo)
            Container(
              key: const ValueKey('cc_nota_vehiculo'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: azulPrimario.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: pal.oscuro(azulGhm)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      vehResumen.isEmpty
                          ? 'Filtro por año aplicado. Confirma medidas y código antes de despachar.'
                          : '$vehResumen · Confirma medidas y código físico antes de despachar.',
                      style: TextStyle(fontSize: 12, color: pal.tinta2, height: 1.3),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _fv = _fv.copyWith(marca: '', anio: '');
                        _motores = const [];
                      });
                      _reiniciar();
                    },
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    child: const Text('Quitar'),
                  ),
                ],
              ),
            ),
          if (_tiposDetal.length > 1 || _tiposMayor.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  if (_tiposDetal.length > 1 && _vista != 'mayor')
                    Expanded(child: _tipoPrecio('Detal', _tiposDetal, _pdt, (k) => _pdt = k)),
                  if (_tiposDetal.length > 1 && _tiposMayor.length > 1 && _vista == 'ambos') const SizedBox(width: 8),
                  if (_tiposMayor.length > 1 && _vista != 'detal')
                    Expanded(child: _tipoPrecio('Mayor', _tiposMayor, _pmt, (k) => _pmt = k)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tipoPrecio(String titulo, List<Map<String, dynamic>> tipos, String? actual, void Function(String) poner) {
    return PopupMenuButton<String>(
      onSelected: (k) {
        setState(() => poner(k));
        _reiniciar();
      },
      itemBuilder: (_) => [
        for (final t in tipos) CheckedPopupMenuItem<String>(value: aTexto(t['k']), checked: aTexto(t['k']) == actual, child: Text(aTexto(t['label']))),
      ],
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Text('$titulo: ', style: TextStyle(fontSize: 12.5, color: pal.gris)),
            Expanded(
              child: Text(aTexto(tipos.where((t) => aTexto(t['k']) == actual).firstOrNull?['label'] ?? actual ?? ''),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta)),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: pal.gris),
          ],
        ),
      ),
    );
  }

  Widget _rejilla() {
    final haySin = _sinProducto.isNotEmpty || _corregida.isNotEmpty || (_cargandoSin && _debeCargarBloque);
    if (_productos.isEmpty && !haySin) {
      if (_cargando) return const CargandoFicha();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_error != null ? Icons.cloud_off_rounded : Icons.search_off_rounded, size: 44, color: pal.gris2),
              const SizedBox(height: 10),
              Text(_error ?? 'Ningún producto con esos filtros.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: pal.gris)),
              if (_error != null) TextButton(onPressed: () => _reiniciar(forzarRed: true), child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () async => _reiniciar(forzarRed: true),
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_productos.isEmpty)
            SliverToBoxAdapter(
              child: _cargando
                  ? const Padding(padding: EdgeInsets.symmetric(vertical: 28), child: CargandoFicha())
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
                      child: Column(
                        children: [
                          Icon(_error != null ? Icons.cloud_off_rounded : Icons.search_off_rounded, size: 36, color: pal.gris2),
                          const SizedBox(height: 8),
                          Text(
                            _error ?? 'Ningún producto en existencia con esos filtros.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 14, color: pal.gris),
                          ),
                          if (_error != null) TextButton(onPressed: () => _reiniciar(forzarRed: true), child: const Text('Reintentar')),
                        ],
                      ),
                    ),
            )
          else if (_vistaLista)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              sliver: SliverList.separated(
                itemCount: _productos.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  final p = _productos[i];
                  return _FilaProducto(
                    api: widget.api,
                    p: p,
                    elegido: _todos || _elegidos.containsKey(aInt(p['id'])),
                    labelDetal: _labelDetal,
                    labelMayor: _labelMayor,
                    alTocar: () => _alterar(p),
                    alDetalle: () => _abrirDetalle(p),
                  );
                },
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.62),
                delegate: SliverChildBuilderDelegate(
                  (context, i) {
                    final p = _productos[i];
                    return _TarjetaProducto(
                      api: widget.api,
                      p: p,
                      elegido: _todos || _elegidos.containsKey(aInt(p['id'])),
                      labelDetal: _labelDetal,
                      labelMayor: _labelMayor,
                      alTocar: () => _alterar(p),
                      alDetalle: () => _abrirDetalle(p),
                    );
                  },
                  childCount: _productos.length,
                ),
              ),
            ),
          if (_pagina < _ultima && _productos.isNotEmpty)
            const SliverToBoxAdapter(
              child: Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(strokeWidth: 2.5))),
            ),
          if (haySin)
            SliverToBoxAdapter(
              child: _BloqueSinProducto(
                fichas: _sinProducto,
                total: _sinTotal,
                corregida: _corregida,
                cargando: _cargandoSin,
                puedePedido: _puedePedido,
                alSolicitar: _solicitarFicha,
                alVerMas: _sinProducto.length < _sinTotal ? () => _cargarSinProducto(reiniciar: false) : null,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}

class _TarjetaProducto extends StatelessWidget {
  const _TarjetaProducto({
    required this.api,
    required this.p,
    required this.elegido,
    required this.labelDetal,
    required this.labelMayor,
    required this.alTocar,
    this.alDetalle,
  });

  final Api api;
  final Map<String, dynamic> p;
  final bool elegido;
  final String labelDetal;
  final String labelMayor;
  final VoidCallback alTocar;
  final VoidCallback? alDetalle;

  @override
  Widget build(BuildContext context) {
    final id = aInt(p['id']);
    final nombre = [aTexto(p['product_name']), if (aTexto(p['type']) == 'variable' && aTexto(p['variation_name']).isNotEmpty) aTexto(p['variation_name'])].join(' - ');
    final detal = aNumONulo(p['price_detal']);
    final mayor = aNumONulo(p['price_mayor']);
    final stock = aNum(p['stock']);
    final imagen = aTexto(p['image_url']);
    final filtroTipo = aTexto(p['filtro_tipo']);
    final conBrochure = aTexto(p['brochure_url']).isNotEmpty;
    // `presentacion` solo viene donde el stock se cuenta por caja; lo que se enseña es `empaque` («1x6», o «1»).
    final empaque = aTexto(p['empaque']);
    final enCajas = aTexto(p['presentacion']).isNotEmpty;
    // Con varios almacenes: «GHMOIL: 11 cajas · GALPON: 2», solo los que tienen (con dos, los dos).
    final detalle = aTexto(p['stock_detalle']);
    final colTipo = filtroTipo.isEmpty ? null : coloresTipoFiltro(filtroTipo);
    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: elegido ? azulGhm : pal.borde, width: elegido ? 2.2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alDetalle ?? alTocar,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: pal.claro(Color(0xFFF1F5F9)),
                    child: FotoProductoCatalogo(
                      api: api,
                      url: imagen,
                      fit: BoxFit.contain,
                      vacio: Icon(Icons.image_outlined, size: 40, color: pal.gris2),
                    ),
                  ),
                  if (aInt(p['es_promocion']) == 1 || conBrochure)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Wrap(
                        spacing: 4,
                        children: [
                          if (aInt(p['es_promocion']) == 1)
                            const Pastilla('Promo', fondo: Color(0xFFFFF4E2), letra: Color(0xFF93540A)),
                          if (conBrochure)
                            const Pastilla('PDF', fondo: Color(0xFFDBEAFE), letra: Color(0xFF1E40AF)),
                        ],
                      ),
                    ),
                  if (colTipo != null)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Pastilla(nombreTipoFiltro(filtroTipo), fondo: colTipo.fondo, letra: colTipo.texto),
                    ),
                  if (alDetalle != null)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Semantics(
                        button: true,
                        label: 'Ver detalle y aplicaciones de $nombre',
                        child: InkWell(
                          key: ValueKey('cc_detalle_$id'),
                          customBorder: const CircleBorder(),
                          onTap: alDetalle,
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: Center(
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: pal.tarjeta.withValues(alpha: 0.92),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: pal.borde),
                                ),
                                child: Icon(Icons.info_outline_rounded, size: 16, color: pal.oscuro(azulGhm)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 2,
                    top: 2,
                    child: Semantics(
                      button: true,
                      selected: elegido,
                      label: elegido ? 'Quitar $nombre de la selección' : 'Seleccionar $nombre',
                      child: GestureDetector(
                        key: ValueKey('cc_sel_$id'),
                        behavior: HitTestBehavior.opaque,
                        onTap: alTocar,
                        child: SizedBox(
                          width: 38,
                          height: 38,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: elegido ? azulGhm : pal.tarjeta.withValues(alpha: 0.9),
                                shape: BoxShape.circle,
                                border: Border.all(color: elegido ? azulGhm : grisClaro, width: 1.5),
                              ),
                              child: elegido ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.25)),
                  if (aTexto(p['sub_sku']).isNotEmpty)
                    Text(aTexto(p['sub_sku']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  // 7 nov 2026 (el usuario: «no muestra la presentación 1x6, 1x4»), como la web y el PDF.
                  if (empaque.isNotEmpty)
                    Text.rich(
                      key: const ValueKey('cc_empaque'),
                      TextSpan(children: [const TextSpan(text: 'Presentación: '), TextSpan(text: empaque, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta))]),
                      maxLines: 1,
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                    ),
                  const SizedBox(height: 4),
                  if (detal != null) _Precio(etiqueta: labelDetal.isEmpty ? 'Detal' : labelDetal, valor: usd(detal)),
                  if (mayor != null) _Precio(etiqueta: labelMayor.isEmpty ? 'Mayor' : labelMayor, valor: usd(mayor)),
                  Text(stock > 0 ? 'Existencia: ${cantidad(stock)}${enCajas ? (stock == 1 ? ' caja' : ' cajas') : ''}' : 'Sin existencia',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: stock > 0 ? pal.oscuro(Color(0xFF13753C)) : pal.oscuro(Color(0xFFB42318)))),
                  if (detalle.isNotEmpty)
                    Text(detalle,
                        key: const ValueKey('cc_stocks'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, height: 1.3, color: pal.gris)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Precio extends StatelessWidget {
  const _Precio({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.gris))),
        Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm))),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.texto, required this.activa, required this.alTocar, this.icono, this.etiqueta});

  final String texto;
  final bool activa;
  final VoidCallback alTocar;
  final IconData? icono;

  /// Lo que dice el lector de pantalla, si no basta con el texto (el ✕ de la categoría).
  final String? etiqueta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: activa,
        label: etiqueta,
        child: Material(
          color: activa ? azulGhm : pal.superficie,
          shape: StadiumBorder(side: BorderSide(color: activa ? azulGhm : pal.borde)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: alTocar,
            // Alto mínimo 36, también en el bloque de la hoja, donde nadie se lo da: se toca igual de fácil.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icono != null) ...[Icon(icono, size: 15, color: activa ? Colors.white : pal.gris), const SizedBox(width: 5)],
                    // Un nombre larguísimo se corta con «…» en vez de salirse del chip o de la hoja.
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(texto,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: activa ? Colors.white : pal.tinta2)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que se elige en la hoja de los filtros.
class _Filtros {
  const _Filtros({
    required this.vista,
    required this.conStock,
    required this.promo,
    required this.categorias,
    required this.marcas,
    required this.referencia,
  });

  final String vista;
  final bool conStock;
  final bool promo;
  final List<int> categorias;
  final List<String> marcas;
  final String referencia;
}

/// La hoja de los filtros del catálogo: la vista de precios, existencia y promociones, marcas en checklist y las
/// categorías en checklist con buscador. «Ver productos» aplica lo marcado; «Limpiar» vuelve a lo de siempre.
class _HojaFiltros extends StatefulWidget {
  const _HojaFiltros({required this.inicial, required this.categorias, required this.marcas, required this.referencias, required this.conVista});

  final _Filtros inicial;
  final List<Map<String, dynamic>> categorias;
  final List<OpcionDeFiltro> marcas;
  final List<OpcionDeFiltro> referencias;

  /// La ubicación tiene detal y mayor: se puede ver uno solo.
  final bool conVista;

  @override
  State<_HojaFiltros> createState() => _HojaFiltrosState();
}

class _HojaFiltrosState extends State<_HojaFiltros> {
  late String _vista = widget.inicial.vista;
  late bool _conStock = widget.inicial.conStock;
  late bool _promo = widget.inicial.promo;
  late final List<int> _categorias = List<int>.of(widget.inicial.categorias);
  late List<String> _marcas = List<String>.of(widget.inicial.marcas);
  late String _referencia = widget.inicial.referencia;
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  _Filtros get _actual => _Filtros(
        vista: _vista,
        conStock: _conStock,
        promo: _promo,
        categorias: List<int>.of(_categorias),
        marcas: List<String>.of(_marcas),
        referencia: _referencia,
      );

  void _alternarCategoria(int? categoria) {
    HapticFeedback.selectionClick();
    setState(() {
      if (categoria == null) {
        _categorias.clear();
      } else {
        if (_categorias.contains(categoria)) {
          _categorias.remove(categoria);
        } else {
          _categorias.add(categoria);
          _referencia = '';
        }
      }
    });
  }

  Future<void> _elegirMarca() async {
    final r = await elegirVariasDeLista(
      context,
      titulo: 'Marca',
      todas: 'Todas las marcas',
      opciones: widget.marcas,
      elegidas: _marcas,
    );
    if (r != null && mounted) setState(() => _marcas = r);
  }

  Future<void> _elegirReferencia() async {
    final r = await elegirDeLista(context, titulo: 'Referencia', todas: 'Todas las referencias', opciones: widget.referencias, elegida: _referencia);
    if (r == null || !mounted) return;
    setState(() {
      _referencia = r;
      if (r.isNotEmpty) _categorias.clear();
    });
  }

  void _limpiar() => setState(() {
        _vista = 'ambos';
        _conStock = true;
        _promo = false;
        _categorias.clear();
        _marcas.clear();
        _referencia = '';
        _q.clear();
      });

  Widget _titulo(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(t.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: pal.gris)),
      );

  @override
  Widget build(BuildContext context) {
    final q = normalNombre(_q.text.trim());
    final categorias = [
      for (final c in widget.categorias)
        if (q.isEmpty || normalNombre(aTexto(c['nombre'])).contains(q)) c,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
              child: Row(
                children: [
                  Expanded(child: Text('Filtros', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta))),
                  TextButton(onPressed: _limpiar, child: const Text('Limpiar')),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                children: [
                  if (widget.conVista) ...[
                    _titulo('Precios'),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'ambos', label: Text('Detal y mayor')),
                        ButtonSegment(value: 'detal', label: Text('Detal')),
                        ButtonSegment(value: 'mayor', label: Text('Mayor')),
                      ],
                      selected: {_vista},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => setState(() => _vista = s.first),
                    ),
                  ],
                  _titulo('Mostrar'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('Solo con existencia', style: TextStyle(fontSize: 15, color: pal.tinta)),
                    value: _conStock,
                    onChanged: (v) => setState(() => _conStock = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('Solo promociones', style: TextStyle(fontSize: 15, color: pal.tinta)),
                    value: _promo,
                    onChanged: (v) => setState(() => _promo = v),
                  ),
                  if (widget.marcas.isNotEmpty || widget.referencias.isNotEmpty) ...[
                    _titulo('Marca y referencia'),
                    Row(
                      children: [
                        if (widget.marcas.isNotEmpty)
                          Expanded(
                            child: BotonDeFiltro(
                              titulo: 'Marca',
                              valor: resumenDeFiltro(widget.marcas, _marcas),
                              alTocar: _elegirMarca,
                              alQuitar: () => setState(() => _marcas = []),
                            ),
                          ),
                        if (widget.marcas.isNotEmpty && widget.referencias.isNotEmpty) const SizedBox(width: 8),
                        if (widget.referencias.isNotEmpty)
                          Expanded(
                            child: BotonDeFiltro(
                              titulo: 'Referencia',
                              valor: nombreDeFiltro(widget.referencias, _referencia),
                              alTocar: _elegirReferencia,
                              alQuitar: () => setState(() => _referencia = ''),
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (widget.categorias.isNotEmpty) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _titulo(
                            _categorias.isEmpty
                                ? 'Categoría · ${widget.categorias.length}'
                                : 'Categoría · ${widget.categorias.length} (${_categorias.length} marcadas)',
                          ),
                        ),
                        if (_categorias.isNotEmpty)
                          TextButton(
                            onPressed: () => _alternarCategoria(null),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Quitar categorías', style: TextStyle(fontSize: 12.5)),
                          ),
                      ],
                    ),
                    if (widget.categorias.length > 6)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextField(
                          controller: _q,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Buscar categoría',
                            prefixIcon: const Icon(Icons.search_rounded),
                            isDense: true,
                            filled: true,
                            fillColor: pal.superficie,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    Container(
                      decoration: BoxDecoration(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: pal.borde),
                      ),
                      child: Column(
                        children: [
                          if (q.isEmpty)
                            _FilaChecklistCategoria(
                              key: const ValueKey('cc_cat_chk_todas'),
                              texto: 'Todas las categorías',
                              marcada: _categorias.isEmpty && _referencia.isEmpty,
                              alTocar: () => _alternarCategoria(null),
                            ),
                          for (final c in categorias) ...[
                            if (q.isEmpty || c != categorias.first) Divider(height: 1, color: pal.rayaSuave),
                            _FilaChecklistCategoria(
                              key: ValueKey('cc_cat_chk_${aInt(c['id'])}'),
                              texto: aTexto(c['nombre']),
                              marcada: _categorias.contains(aInt(c['id'])),
                              alTocar: () => _alternarCategoria(aInt(c['id'])),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (categorias.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text('Ninguna categoría con «${_q.text.trim()}».', style: TextStyle(fontSize: 13.5, color: pal.gris)),
                      ),
                  ],
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
                  key: const ValueKey('cc_filtros_aplicar'),
                  onPressed: () => Navigator.of(context).pop(_actual),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: const Text('Ver productos'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaChecklistCategoria extends StatelessWidget {
  const _FilaChecklistCategoria({
    super.key,
    required this.texto,
    required this.marcada,
    required this.alTocar,
  });

  final String texto;
  final bool marcada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: marcada,
      button: true,
      label: texto,
      excludeSemantics: true,
      child: Material(
        color: marcada ? pal.claro(const Color(0xFFEFF6FF)) : Colors.transparent,
        child: InkWell(
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
              child: Row(
                children: [
                  Checkbox(
                    value: marcada,
                    activeColor: azulGhm,
                    onChanged: (_) => alTocar(),
                  ),
                  Expanded(
                    child: Text(
                      texto,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: marcada ? FontWeight.w700 : FontWeight.w500,
                        color: pal.tinta,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Separador extends StatelessWidget {
  const _Separador();

  @override
  Widget build(BuildContext context) => Container(width: 1, margin: const EdgeInsets.fromLTRB(4, 8, 10, 8), color: pal.borde);
}

/// Elegir los almacenes del catálogo (7 nov 2026): una casilla por almacén, marcar varios sin cerrar, y «Ver» aplica.
/// Devuelve los marcados en el orden en que se marcaron: el primero es el principal (manda en los precios), igual que
/// en la web (`ubicSel` de `catalogo/index`). Siempre queda al menos uno.
class HojaAlmacenesCatalogo extends StatefulWidget {
  const HojaAlmacenesCatalogo({super.key, required this.ubicaciones, required this.elegidos});

  final List<Map<String, dynamic>> ubicaciones;
  final List<int> elegidos;

  @override
  State<HojaAlmacenesCatalogo> createState() => _HojaAlmacenesCatalogoState();
}

class _HojaAlmacenesCatalogoState extends State<HojaAlmacenesCatalogo> {
  late final List<int> _sel = [...widget.elegidos];

  void _alternar(int id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_sel.contains(id)) {
        _sel.remove(id);
      } else {
        _sel.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final todos = widget.ubicaciones.map((u) => aInt(u['id'])).toList();
    final n = _sel.length;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
            child: Row(
              children: [
                Expanded(child: Text('Almacenes', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta))),
                TextButton(
                  key: const ValueKey('cc_alm_todos'),
                  onPressed: n == todos.length ? null : () => setState(() => _sel.addAll(todos.where((id) => !_sel.contains(id)))),
                  child: const Text('Todos'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Text('Marca los que quieras ver. El primero manda en los precios.', style: TextStyle(fontSize: 13, color: pal.gris)),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final u in widget.ubicaciones) _fila(aInt(u['id']), aTexto(u['nombre'])),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
              child: FilledButton(
                key: const ValueKey('cc_alm_ver'),
                onPressed: n == 0 ? null : () => Navigator.of(context).pop(List<int>.of(_sel)),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm),
                child: Text(
                  n == 0 ? 'Marca al menos uno' : (n == 1 ? 'Ver este almacén' : 'Ver estos $n almacenes'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fila(int id, String nombre) {
    final marcado = _sel.contains(id);
    final principal = marcado && _sel.first == id && _sel.length > 1;
    return Semantics(
      checked: marcado,
      button: true,
      label: principal ? '$nombre, manda en los precios' : nombre,
      excludeSemantics: true,
      child: Material(
        color: marcado ? pal.claro(Color(0xFFEFF6FF)) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('cc_alm_$id'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _alternar(id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
              child: Row(
                children: [
                  Checkbox(value: marcado, activeColor: azulGhm, onChanged: (_) => _alternar(id)),
                  Expanded(
                    child: Text(nombre, style: TextStyle(fontSize: 15, fontWeight: marcado ? FontWeight.w700 : FontWeight.w500, color: pal.tinta)),
                  ),
                  if (principal) const Pastilla('Precios', fondo: Color(0xFFDBEAFE), letra: Color(0xFF1E40AF)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectorModos extends StatelessWidget {
  const _SelectorModos({required this.actual, required this.alElegir});

  final String actual;
  final void Function(String) alElegir;

  static const _modos = [
    (clave: 'productos', titulo: 'Productos'),
    (clave: 'ficha', titulo: 'Ficha técnica'),
    (clave: 'filtros', titulo: 'Por vehículo'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('cc_modo'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          for (final m in _modos)
            Expanded(
              child: Semantics(
                button: true,
                selected: actual == m.clave,
                child: Material(
                  color: actual == m.clave ? azulGhm : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    key: ValueKey('cc_modo_${m.clave}'),
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => alElegir(m.clave),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 38),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: actual == m.clave ? FontWeight.w700 : FontWeight.w600,
                                color: actual == m.clave ? Colors.white : pal.tinta2,
                              ),
                              child: Text(m.titulo),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilaProducto extends StatelessWidget {
  const _FilaProducto({
    required this.api,
    required this.p,
    required this.elegido,
    required this.labelDetal,
    required this.labelMayor,
    required this.alTocar,
    required this.alDetalle,
  });

  final Api api;
  final Map<String, dynamic> p;
  final bool elegido;
  final String labelDetal;
  final String labelMayor;
  final VoidCallback alTocar;
  final VoidCallback alDetalle;

  @override
  Widget build(BuildContext context) {
    final id = aInt(p['id']);
    final nombre = [aTexto(p['product_name']), if (aTexto(p['type']) == 'variable' && aTexto(p['variation_name']).isNotEmpty) aTexto(p['variation_name'])].join(' - ');
    final sku = aTexto(p['sub_sku']);
    final detal = aNumONulo(p['price_detal']);
    final mayor = aNumONulo(p['price_mayor']);
    final stock = aNum(p['stock']);
    final imagen = aTexto(p['image_url']);
    final empaque = aTexto(p['empaque']);
    final enCajas = aTexto(p['presentacion']).isNotEmpty;
    final filtroTipo = aTexto(p['filtro_tipo']);
    final colTipo = filtroTipo.isEmpty ? null : coloresTipoFiltro(filtroTipo);
    final conBrochure = aTexto(p['brochure_url']).isNotEmpty;
    return Material(
      key: ValueKey('cc_fila_$id'),
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: elegido ? azulGhm : pal.borde, width: elegido ? 2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alDetalle,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 68,
                  height: 68,
                  color: pal.claro(const Color(0xFFF1F5F9)),
                  child: FotoProductoCatalogo(
                    api: api,
                    url: imagen,
                    fit: BoxFit.contain,
                    ancho: 68,
                    alto: 68,
                    vacio: Icon(Icons.image_outlined, size: 28, color: pal.gris2),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.25)),
                    if (sku.isNotEmpty || empaque.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [if (sku.isNotEmpty) sku, if (empaque.isNotEmpty) 'Pres: $empaque'].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: pal.gris),
                        ),
                      ),
                    if (colTipo != null || conBrochure || aInt(p['es_promocion']) == 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (colTipo != null) Pastilla(nombreTipoFiltro(filtroTipo), fondo: colTipo.fondo, letra: colTipo.texto),
                            if (aInt(p['es_promocion']) == 1) const Pastilla('Promo', fondo: Color(0xFFFFF4E2), letra: Color(0xFF93540A)),
                            if (conBrochure) const Pastilla('PDF', fondo: Color(0xFFDBEAFE), letra: Color(0xFF1E40AF)),
                          ],
                        ),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        if (detal != null)
                          Text(
                            '${labelDetal.isEmpty ? 'Detal' : labelDetal}: ${usd(detal)}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm), fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        if (mayor != null)
                          Text(
                            '${labelMayor.isEmpty ? 'Mayor' : labelMayor}: ${usd(mayor)}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(azulGhm), fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      stock > 0 ? 'Existencia: ${cantidad(stock)}${enCajas ? (stock == 1 ? ' caja' : ' cajas') : ''}' : 'Sin existencia',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: stock > 0 ? pal.oscuro(const Color(0xFF13753C)) : pal.oscuro(const Color(0xFFB42318))),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Semantics(
                    button: true,
                    selected: elegido,
                    label: elegido ? 'Quitar $nombre de la selección' : 'Seleccionar $nombre',
                    child: GestureDetector(
                      key: ValueKey('cc_sel_$id'),
                      behavior: HitTestBehavior.opaque,
                      onTap: alTocar,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: elegido ? azulGhm : pal.tarjeta,
                            shape: BoxShape.circle,
                            border: Border.all(color: elegido ? azulGhm : grisClaro, width: 1.5),
                          ),
                          child: elegido ? const Icon(Icons.check_rounded, size: 17, color: Colors.white) : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  IconButton(
                    key: ValueKey('cc_detalle_$id'),
                    tooltip: 'Ver detalle y aplicaciones',
                    onPressed: alDetalle,
                    icon: Icon(Icons.info_outline_rounded, size: 20, color: pal.oscuro(azulGhm)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BloqueSinProducto extends StatelessWidget {
  const _BloqueSinProducto({
    required this.fichas,
    required this.total,
    required this.corregida,
    required this.cargando,
    required this.puedePedido,
    required this.alSolicitar,
    this.alVerMas,
  });

  final List<Map<String, dynamic>> fichas;
  final int total;
  final String corregida;
  final bool cargando;
  final bool puedePedido;
  final Future<void> Function(Map<String, dynamic>) alSolicitar;
  final VoidCallback? alVerMas;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('cc_sin_producto'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.build_circle_outlined, size: 20, color: pal.oscuro(azulGhm)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('No lo tenemos en existencia, solicítalo', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              if (total > 0)
                Text(
                  formatoEntero(total),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
            ],
          ),
          if (corregida.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(8)),
              child: Text('Buscando también coincidencias cercanas a "$corregida".', style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF92400E)))),
            ),
          ],
          if (cargando && fichas.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else
            for (final f in fichas) ...[
              const SizedBox(height: 10),
              _TarjetaSinProducto(ficha: f, puedePedido: puedePedido, alSolicitar: () => alSolicitar(f)),
            ],
          if (alVerMas != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              key: const ValueKey('cc_sin_ver_mas'),
              onPressed: cargando ? null : alVerMas,
              child: Text(cargando ? 'Cargando…' : 'Ver más'),
            ),
          ],
        ],
      ),
    );
  }
}

class _TarjetaSinProducto extends StatelessWidget {
  const _TarjetaSinProducto({required this.ficha, required this.puedePedido, required this.alSolicitar});

  final Map<String, dynamic> ficha;
  final bool puedePedido;
  final VoidCallback alSolicitar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(ficha['id']);
    final codigo = aTexto(ficha['codigo']);
    final tipo = aTexto(ficha['tipo']);
    final aplicacion = aTexto(ficha['aplicacion']);
    final col = tipo.isEmpty ? null : coloresTipoFiltro(tipo);
    final vehs = (ficha['vehiculos'] is List) ? [for (final v in ficha['vehiculos'] as List) if (aTexto(v).isNotEmpty) aTexto(v)] : const <String>[];
    final refs = (ficha['referencias'] is List) ? [for (final r in ficha['referencias'] as List) if (aTexto(r).isNotEmpty) aTexto(r)] : const <String>[];
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(codigo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
              ),
              if (col != null) Pastilla(nombreTipoFiltro(tipo), fondo: col.fondo, letra: col.texto),
            ],
          ),
          if (aplicacion.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(aplicacion, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
          ],
          if (vehs.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text('Vehículos: ${vehs.take(3).join(' · ')}', style: TextStyle(fontSize: 12, color: pal.gris)),
          ],
          if (refs.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text('Ref.: ${refs.take(4).join(', ')}', style: TextStyle(fontSize: 12, color: pal.gris)),
          ],
          if (puedePedido) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                key: ValueKey('cc_solicitar_$id'),
                onPressed: alSolicitar,
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
                label: const Text('Solicitar'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HojaDetalleProducto extends StatefulWidget {
  const _HojaDetalleProducto({
    required this.api,
    required this.p,
    required this.locationId,
    required this.modoFiltros,
    required this.parametrosVehiculo,
    required this.labelDetal,
    required this.labelMayor,
    required this.elegido,
    required this.alAlternar,
  });

  final Api api;
  final Map<String, dynamic> p;
  final int locationId;
  final bool modoFiltros;
  final Map<String, String> parametrosVehiculo;
  final String labelDetal;
  final String labelMayor;
  final bool elegido;
  final VoidCallback alAlternar;

  @override
  State<_HojaDetalleProducto> createState() => _HojaDetalleProductoState();
}

class _HojaDetalleProductoState extends State<_HojaDetalleProducto> {
  Map<String, dynamic>? _ficha;
  bool _cargando = false;
  late bool _elegido;

  @override
  void initState() {
    super.initState();
    _elegido = widget.elegido;
    if (widget.modoFiltros) _cargarFicha();
  }

  Future<void> _cargarFicha() async {
    setState(() => _cargando = true);
    try {
      final r = await widget.api.get('/catalogo/vehiculos/ficha', query: {
        'variation_id': '${aInt(widget.p['id'])}',
        if (aInt(widget.p['product_id']) > 0) 'product_id': '${aInt(widget.p['product_id'])}',
        'location_id': '${widget.locationId}',
        ...widget.parametrosVehiculo,
      });
      if (!mounted) return;
      final f = aMapa(r['ficha']);
      setState(() {
        _ficha = f.isEmpty ? null : f;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cargando = false);
    }
  }

  List<String> _listaTexto(dynamic v) => v is List ? [for (final x in v) if (aTexto(x).trim().isNotEmpty) aTexto(x).trim()] : const <String>[];

  String _limpiarDescripcion(String raw) {
    var t = raw.replaceAll(RegExp(r'<br\s*/?>|</p>|</li>', caseSensitive: false), '\n');
    t = t.replaceAll(RegExp(r'<[^>]+>'), ' ');
    t = t
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    t = t.replaceAll(RegExp(r'[ \t]+'), ' ');
    t = t.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return t;
  }

  void _abrirImagenGrande(BuildContext context, String url, String titulo) {
    final limpio = url.trim();
    if (!CatalogoOffline.esUrlFotoValida(limpio)) return;
    final archivo = CatalogoOffline.instancia.archivoFotoEnDisco(limpio);
    final ImageProvider img = archivo != null
        ? FileImage(archivo)
        : NetworkImage(limpio.startsWith('http') ? limpio : urlDelSitio(limpio));
    verImagenes(context, [img], titulo: titulo);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final nombre = [aTexto(p['product_name']), if (aTexto(p['type']) == 'variable' && aTexto(p['variation_name']).isNotEmpty) aTexto(p['variation_name'])].join(' - ');
    final sku = aTexto(p['sub_sku']);
    final marca = aTexto(p['brand_name']);
    final categoria = aTexto(p['category_name']);
    final empaque = aTexto(p['empaque']).isNotEmpty ? aTexto(p['empaque']) : aTexto(p['presentacion']);
    final enCajas = aTexto(p['presentacion']).isNotEmpty;
    final stock = aNum(p['stock']);
    final stockDetalle = aTexto(p['stock_detalle']);
    final rawDesc = aTexto(p['descripcion']).isNotEmpty ? aTexto(p['descripcion']) : aTexto(p['product_description']);
    final descripcion = _limpiarDescripcion(rawDesc);
    final imgUrl = aTexto(p['image_url']);
    final tieneFoto = CatalogoOffline.esUrlFotoValida(imgUrl);
    final brochure = aTexto(p['brochure_url']);
    final detal = aNumONulo(p['price_detal']);
    final mayor = aNumONulo(p['price_mayor']);
    final sirvePara = _listaTexto(p['sirve_para']);
    final equivaleA = _listaTexto(p['equivale_a']);
    final ficha = _ficha;
    final maxH = MediaQuery.sizeOf(context).height * 0.9;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)),
                      if (sku.isNotEmpty || marca.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          [if (sku.isNotEmpty) 'SKU: $sku', if (marca.isNotEmpty) marca, if (categoria.isNotEmpty) categoria].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: pal.gris),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
              ],
            ),
          ),
          Divider(height: 1, color: pal.rayaSuave),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (tieneFoto) ...[
                    Semantics(
                      button: true,
                      label: 'Ver imagen en grande de $nombre',
                      child: InkWell(
                        key: const ValueKey('cc_detalle_imagen'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _abrirImagenGrande(context, imgUrl, nombre),
                        child: Container(
                          height: 220,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: pal.claro(const Color(0xFFF8FAFC)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pal.borde),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: FotoProductoCatalogo(
                                  api: widget.api,
                                  url: imgUrl,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.zoom_in_rounded, size: 15, color: Colors.white),
                                      SizedBox(width: 4),
                                      Text('Ampliar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white)),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      if (detal != null)
                        Pastilla('${widget.labelDetal.isEmpty ? 'Detal' : widget.labelDetal}: ${usd(detal)}', fondo: pal.claro(const Color(0xFFDBEAFE)), letra: pal.oscuro(azulGhm)),
                      if (mayor != null)
                        Pastilla('${widget.labelMayor.isEmpty ? 'Mayor' : widget.labelMayor}: ${usd(mayor)}', fondo: pal.claro(const Color(0xFFDCFCE7)), letra: pal.oscuro(const Color(0xFF15803D))),
                      if (empaque.isNotEmpty)
                        Pastilla('Presentación: $empaque', key: const ValueKey('cc_detalle_presentacion'), fondo: pal.superficie, letra: pal.tinta),
                      Pastilla(
                        stock > 0 ? 'Existencia: ${cantidad(stock)}${enCajas ? (stock == 1 ? ' caja' : ' cajas') : ''}' : 'Sin existencia',
                        fondo: stock > 0 ? pal.claro(const Color(0xFFDCFCE7)) : pal.claro(const Color(0xFFFEE2E2)),
                        letra: stock > 0 ? pal.oscuro(const Color(0xFF13753C)) : pal.oscuro(const Color(0xFFB42318)),
                      ),
                    ],
                  ),
                  if (stockDetalle.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(stockDetalle, style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                  if (descripcion.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Descripción', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                    const SizedBox(height: 6),
                    Container(
                      key: const ValueKey('cc_detalle_descripcion'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: pal.borde),
                      ),
                      child: SelectableText(
                        descripcion,
                        style: TextStyle(fontSize: 13.5, height: 1.4, color: pal.tinta),
                      ),
                    ),
                  ],
                  if (brochure.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      key: const ValueKey('cc_detalle_pdf'),
                      onPressed: () => abrirEnlace(context, urlDelSitio(brochure)),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('Ver ficha técnica (PDF)'),
                    ),
                  ],
                  if (sirvePara.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Sirve para', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                    const SizedBox(height: 6),
                    for (final s in sirvePara)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $s', style: TextStyle(fontSize: 13.5, color: pal.tinta)),
                      ),
                  ],
                  if (equivaleA.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Equivale a', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final eq in equivaleA) Pastilla(eq, fondo: pal.superficie, letra: pal.tinta2)],
                    ),
                  ],
                  if (_cargando) ...[
                    const SizedBox(height: 16),
                    const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))),
                  ] else if (ficha != null) ...[
                    const SizedBox(height: 18),
                    Divider(height: 1, color: pal.rayaSuave),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text('Ficha técnica ${aTexto(ficha['codigo'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        ),
                        if (aTexto(ficha['tipo']).isNotEmpty)
                          Pastilla(nombreTipoFiltro(aTexto(ficha['tipo'])), fondo: coloresTipoFiltro(aTexto(ficha['tipo'])).fondo, letra: coloresTipoFiltro(aTexto(ficha['tipo'])).texto),
                      ],
                    ),
                    if (aTexto(ficha['aplicacion']).isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(aTexto(ficha['aplicacion']), style: TextStyle(fontSize: 13, color: pal.tinta2)),
                    ],
                    if (ficha['medidas'] is Map && (ficha['medidas'] as Map).isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final e in (ficha['medidas'] as Map).entries)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                              child: Text('${e.key}: ${e.value}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta)),
                            ),
                        ],
                      ),
                    ],
                    if (ficha['productos'] is List && (ficha['productos'] as List).isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text('En tienda', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                      const SizedBox(height: 6),
                      for (final prod in aListaDeMapas(ficha['productos']))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Expanded(child: Text(aTexto(prod['nombre']), style: TextStyle(fontSize: 13, color: pal.tinta))),
                              Text(
                                [if (aTexto(prod['precio']).isNotEmpty) aTexto(prod['precio']), if (aTexto(prod['stock']).isNotEmpty) 'Stock: ${aTexto(prod['stock'])}'].join(' · '),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(azulGhm), fontFeatures: const [FontFeature.tabularFigures()]),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          Divider(height: 1, color: pal.rayaSuave),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: FilledButton.icon(
                key: const ValueKey('cc_detalle_alternar'),
                onPressed: () {
                  widget.alAlternar();
                  setState(() => _elegido = !_elegido);
                },
                style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48), backgroundColor: azulGhm),
                icon: Icon(_elegido ? Icons.check_circle_outline_rounded : Icons.add_circle_outline_rounded, size: 19),
                label: Text(_elegido ? 'Quitar de la selección' : 'Seleccionar producto', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HojaSolicitarFiltro extends StatefulWidget {
  const _HojaSolicitarFiltro({required this.api, required this.ficha, required this.locationId});

  final Api api;
  final Map<String, dynamic> ficha;
  final int locationId;

  @override
  State<_HojaSolicitarFiltro> createState() => _HojaSolicitarFiltroState();
}

class _HojaSolicitarFiltroState extends State<_HojaSolicitarFiltro> {
  int _cantidad = 1;
  String _condicion = 'contado';
  Map<String, dynamic>? _cliente;
  final _comentario = TextEditingController();
  final _buscarCliente = TextEditingController();
  List<Map<String, dynamic>> _clientes = const [];
  bool _buscandoClientes = false;
  bool _enviando = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _buscar('');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _comentario.dispose();
    _buscarCliente.dispose();
    super.dispose();
  }

  Future<void> _buscar(String q) async {
    setState(() => _buscandoClientes = true);
    try {
      final r = await widget.api.get('/pos/clientes', query: {'q': q.trim(), 'location_id': '${widget.locationId}', 'limit': '20'});
      if (!mounted) return;
      setState(() {
        _clientes = aListaDeMapas(r['lista']);
        _buscandoClientes = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _buscandoClientes = false);
    }
  }

  Future<void> _enviar() async {
    if (_cliente == null) {
      setState(() => _error = 'Elige el cliente que solicita el filtro.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.postJson('/catalogo/vehiculos/solicitar', {
        'location_id': widget.locationId,
        'contact_id': aInt(_cliente!['id']),
        'condicion': _condicion,
        if (_comentario.text.trim().isNotEmpty) 'comentario': _comentario.text.trim(),
        'lineas': [
          {'ficha_id': aInt(widget.ficha['id']), 'cantidad': _cantidad},
        ],
      }));
      if (!mounted) return;
      Navigator.of(context).pop(aInt(r['id']));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.88;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text('Solicitar filtro ${aTexto(widget.ficha['codigo'])}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Divider(height: 1, color: pal.rayaSuave),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text('Cantidad', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                        const Spacer(),
                        IconButton(onPressed: _cantidad > 1 ? () => setState(() => _cantidad--) : null, icon: const Icon(Icons.remove_circle_outline_rounded)),
                        Text('$_cantidad', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                        IconButton(onPressed: () => setState(() => _cantidad++), icon: const Icon(Icons.add_circle_outline_rounded)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'contado', label: Text('Contado')),
                        ButtonSegment(value: 'credito', label: Text('Crédito')),
                      ],
                      selected: {_condicion},
                      onSelectionChanged: (s) => setState(() => _condicion = s.first),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('cc_solicitar_cliente'),
                      controller: _buscarCliente,
                      onChanged: (v) {
                        _timer?.cancel();
                        _timer = Timer(const Duration(milliseconds: 300), () => _buscar(v));
                      },
                      decoration: InputDecoration(
                        labelText: _cliente != null ? 'Cliente: ${aTexto(_cliente!['text'])}' : 'Buscar cliente',
                        prefixIcon: const Icon(Icons.person_search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: pal.superficie,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    if (_buscandoClientes)
                      const Padding(padding: EdgeInsets.only(top: 6), child: LinearProgressIndicator(minHeight: 2))
                    else if (_clientes.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        constraints: const BoxConstraints(maxHeight: 140),
                        decoration: BoxDecoration(border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(10)),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _clientes.length,
                          itemBuilder: (_, i) {
                            final c = _clientes[i];
                            final sel = aInt(_cliente?['id']) == aInt(c['id']);
                            return ListTile(
                              key: ValueKey('cc_sol_cli_${aInt(c['id'])}'),
                              dense: true,
                              selected: sel,
                              title: Text(aTexto(c['text']).isNotEmpty ? aTexto(c['text']) : aTexto(c['name']), maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: sel ? Icon(Icons.check_rounded, color: pal.oscuro(azulGhm), size: 18) : null,
                              onTap: () => setState(() {
                                _cliente = c;
                                _error = null;
                              }),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('cc_solicitar_comentario'),
                      controller: _comentario,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Comentario u observación (opcional)',
                        filled: true,
                        fillColor: pal.superficie,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFFB42318)), fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: pal.rayaSuave),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: FilledButton(
                  key: const ValueKey('cc_solicitar_enviar'),
                  onPressed: _enviando ? null : _enviar,
                  style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48), backgroundColor: azulGhm),
                  child: Text(_enviando ? 'Enviando…' : 'Enviar solicitud', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HojaDescargaCatalogo extends StatefulWidget {
  const _HojaDescargaCatalogo({
    required this.api,
    required this.usuarioId,
    required this.locActual,
    required this.pdt,
    required this.pmt,
    required this.ubicaciones,
    required this.resumenesIniciales,
    required this.alCambiar,
  });

  final Api api;
  final int usuarioId;
  final int? locActual;
  final String? pdt;
  final String? pmt;
  final List<Map<String, dynamic>> ubicaciones;
  final Map<int, ResumenAlmacenOffline> resumenesIniciales;
  final void Function(Map<int, ResumenAlmacenOffline>) alCambiar;

  @override
  State<_HojaDescargaCatalogo> createState() => _HojaDescargaCatalogoState();
}

class _HojaDescargaCatalogoState extends State<_HojaDescargaCatalogo> {
  late Map<int, ResumenAlmacenOffline> _resumenes;
  bool _incluirFotos = true;
  bool _descargando = false;
  int _bytesTotales = 0;
  ProgresoDescargaCatalogo? _progreso;
  CanceladorDescargaCatalogo? _cancelador;
  String? _mensaje;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _resumenes = Map<int, ResumenAlmacenOffline>.from(widget.resumenesIniciales);
    unawaited(_refrescarEstado());
  }

  Future<void> _refrescarEstado() async {
    try {
      final res = await CatalogoOffline.instancia.listarResumenes(widget.usuarioId);
      final bytes = await CatalogoOffline.instancia.medirBytesTotales();
      if (!mounted) return;
      setState(() {
        _resumenes = res;
        _bytesTotales = bytes;
      });
      widget.alCambiar(res);
    } catch (_) {}
  }

  Future<void> _descargar({required bool todos}) async {
    final loc = widget.locActual;
    if (!todos && loc == null) return;
    final ids = todos
        ? [for (final u in widget.ubicaciones) if (aInt(u['id']) > 0) aInt(u['id'])]
        : [loc!];
    if (ids.isEmpty) return;

    final cancel = CanceladorDescargaCatalogo();
    setState(() {
      _descargando = true;
      _cancelador = cancel;
      _progreso = const ProgresoDescargaCatalogo(fase: 'inicio', actual: 0, total: 1, detalle: 'Iniciando descarga…');
      _mensaje = null;
      _error = false;
    });

    try {
      if (ids.length == 1) {
        final r = await CatalogoOffline.instancia.descargarAlmacen(
          widget.api,
          usuarioId: widget.usuarioId,
          locationId: ids.first,
          priceDetalType: widget.pdt,
          priceMayorType: widget.pmt,
          incluirFotos: _incluirFotos,
          cancelador: cancel,
          alProgreso: (p) {
            if (mounted) setState(() => _progreso = p);
          },
        );
        if (!mounted) return;
        _mensaje = r.fotosCortadasPorRed
            ? 'Catálogo guardado (${formatoEntero(r.totalProductos)} productos). Algunas fotos quedaron pendientes por falta de señal.'
            : 'Catálogo listo sin conexión (${formatoEntero(r.totalProductos)} productos · ${formatoEntero(r.totalFotos)} fotos).';
      } else {
        final lista = await CatalogoOffline.instancia.descargarTodos(
          widget.api,
          usuarioId: widget.usuarioId,
          locationIds: ids,
          incluirFotos: _incluirFotos,
          cancelador: cancel,
          alProgreso: (p) {
            if (mounted) setState(() => _progreso = p);
          },
        );
        if (!mounted) return;
        final totalProds = lista.fold<int>(0, (acc, e) => acc + e.totalProductos);
        _mensaje = '${lista.length} almacenes guardados (${formatoEntero(totalProds)} productos en total).';
      }
      _error = false;
    } on DescargaCatalogoCancelada {
      if (!mounted) return;
      _mensaje = 'Descarga cancelada.';
      _error = false;
    } on ApiError catch (e) {
      if (!mounted) return;
      _mensaje = e.sinRed ? 'Sin conexión: no se pudo completar la descarga.' : e.mensaje;
      _error = true;
    } catch (_) {
      if (!mounted) return;
      _mensaje = 'No se pudo guardar el catálogo en el teléfono.';
      _error = true;
    } finally {
      _cancelador = null;
      if (mounted) {
        setState(() {
          _descargando = false;
          _progreso = null;
        });
        await _refrescarEstado();
      }
    }
  }

  Future<void> _borrar({int? locId}) async {
    if (locId != null) {
      await CatalogoOffline.instancia.borrarAlmacen(widget.usuarioId, locId);
    } else {
      await CatalogoOffline.instancia.borrarTodo(usuarioId: widget.usuarioId);
    }
    await _refrescarEstado();
    if (mounted) {
      setState(() {
        _mensaje = locId != null ? 'Copia local del almacén eliminada.' : 'Copias locales eliminadas.';
        _error = false;
      });
    }
  }

  String _textoProgreso(ProgresoDescargaCatalogo p) {
    final prefix = p.totalAlmacenes > 1 ? '[${p.almacenActual}/${p.totalAlmacenes}${p.nombreAlmacen.isEmpty ? '' : ' · ${p.nombreAlmacen}'}] ' : '';
    return switch (p.fase) {
      'productos' => '${prefix}Descargando productos (${formatoEntero(p.actual)} / ${formatoEntero(p.total)})…',
      'filtros' => '${prefix}Sincronizando filtros por vehículo…',
      'precios' => '${prefix}Descargando listas de precios (${p.actual}/${p.total})…',
      'guardando' => '${prefix}Guardando en el teléfono…',
      'fotos' => '${prefix}Guardando fotos (${formatoEntero(p.actual)} / ${formatoEntero(p.total)})…',
      _ => '$prefix${p.detalle}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final locActual = widget.locActual;
    final actualResumen = locActual == null ? null : _resumenes[locActual];
    final maxH = MediaQuery.sizeOf(context).height * 0.88;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.offline_pin_rounded, color: pal.oscuro(azulGhm), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Catálogo sin conexión', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
                    ),
                    if (_bytesTotales > 0)
                      Pastilla(
                        Almacenamiento.legible(_bytesTotales),
                        fondo: pal.claro(const Color(0xFFDBEAFE)),
                        letra: pal.oscuro(azulGhm),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Descarga los productos, precios, existencias y aplicaciones de tu almacén para buscar, filtrar y generar PDFs incluso sin señal.',
                  style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35),
                ),
                const SizedBox(height: 14),
                if (widget.ubicaciones.isNotEmpty) ...[
                  for (final u in widget.ubicaciones) ...[
                    Builder(
                      builder: (_) {
                        final id = aInt(u['id']);
                        final r = _resumenes[id];
                        final esActual = id == locActual;
                        final dt = r == null ? null : DateTime.tryParse(r.guardadoEn)?.toLocal();
                        final fecha = dt == null
                            ? ''
                            : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
                                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: esActual ? pal.claro(const Color(0xFFEFF6FF)) : pal.superficie,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: esActual ? azulGhm.withValues(alpha: 0.35) : pal.borde),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                r != null ? Icons.check_circle_rounded : Icons.cloud_download_outlined,
                                size: 20,
                                color: r != null ? pal.oscuro(const Color(0xFF15803D)) : pal.gris2,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${aTexto(u['nombre'])}${esActual ? ' (actual)' : ''}',
                                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta),
                                    ),
                                    Text(
                                      r == null
                                          ? 'Sin descargar'
                                          : '${formatoEntero(r.totalProductos)} productos · ${formatoEntero(r.totalFotos)} fotos${fecha.isEmpty ? '' : ' · $fecha'}',
                                      style: TextStyle(fontSize: 12, color: pal.gris),
                                    ),
                                  ],
                                ),
                              ),
                              if (r != null && !_descargando)
                                IconButton(
                                  tooltip: 'Borrar copia de este almacén',
                                  onPressed: () => _borrar(locId: id),
                                  icon: Icon(Icons.delete_outline_rounded, size: 20, color: pal.gris),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
                SwitchListTile.adaptive(
                  key: const ValueKey('cc_offline_fotos'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('Incluir fotos de productos', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                  subtitle: Text('Permite ver imágenes e incluirlas en el PDF sin internet.', style: TextStyle(fontSize: 12, color: pal.gris)),
                  value: _incluirFotos,
                  onChanged: _descargando ? null : (v) => setState(() => _incluirFotos = v),
                ),
                if (_progreso != null) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _progreso!.progresoBarra, minHeight: 6, borderRadius: BorderRadius.circular(4)),
                  const SizedBox(height: 6),
                  Text(_textoProgreso(_progreso!), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta2)),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('cc_offline_cancelar'),
                    onPressed: () => _cancelador?.cancelar(),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Cancelar descarga'),
                  ),
                ],
                if (_mensaje != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: _error ? pal.claro(const Color(0xFFFEE2E2)) : pal.claro(const Color(0xFFDCFCE7)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _mensaje!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _error ? pal.oscuro(const Color(0xFFB91C1C)) : pal.oscuro(const Color(0xFF15803D)),
                      ),
                    ),
                  ),
                ],
                if (!_descargando) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey('cc_offline_descargar_uno'),
                    onPressed: locActual == null ? null : () => _descargar(todos: false),
                    style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48), backgroundColor: azulGhm),
                    icon: Icon(actualResumen == null ? Icons.download_rounded : Icons.sync_rounded, size: 19),
                    label: Text(
                      actualResumen == null ? 'Descargar este almacén' : 'Actualizar este almacén',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (widget.ubicaciones.length > 1) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('cc_offline_descargar_todos'),
                      onPressed: () => _descargar(todos: true),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 46)),
                      icon: const Icon(Icons.warehouse_outlined, size: 18),
                      label: Text('Descargar todos mis almacenes (${widget.ubicaciones.length})'),
                    ),
                  ],
                  if (_resumenes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      key: const ValueKey('cc_offline_borrar_todo'),
                      onPressed: () => _borrar(),
                      child: Text('Borrar todas las copias locales', style: TextStyle(color: pal.oscuro(const Color(0xFFB42318)))),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
