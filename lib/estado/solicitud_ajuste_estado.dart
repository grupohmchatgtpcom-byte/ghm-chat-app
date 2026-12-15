import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../modelos/util.dart';

const pasosSolicitudAjuste = ['Sede y motivo', 'Productos', 'Enviar'];
const maxFotosSoporteAjuste = 5;

class LineaSolicitudAjuste {
  LineaSolicitudAjuste({
    required this.variationId,
    required this.nombre,
    this.locationId = 0,
    this.locationNombre = '',
    this.sku = '',
    this.foto = '',
    this.stockTexto = '0',
    this.unidad = 'uds',
    this.conteoDiff,
    this.accion = 'sacar_sistema',
    this.cantidad = 1,
    this.ubicacionDestinoId = 0,
    this.stockDestinoTexto = '',
    this.afectaDiferencial = false,
    this.observacion = '',
    List<String>? fotosSoportePaths,
  }) : fotosSoportePaths = List<String>.from(fotosSoportePaths ?? const []);

  factory LineaSolicitudAjuste.fromJson(Map<String, dynamic> j) {
    final rawLista = j['fotos_soporte_paths'];
    final rutas = <String>[];
    if (rawLista is List) {
      for (final x in rawLista) {
        final s = aTexto(x).trim();
        if (s.isNotEmpty && !rutas.contains(s)) rutas.add(s);
      }
    } else {
      final unica = aTexto(j['foto_soporte_path']).trim();
      if (unica.isNotEmpty) rutas.add(unica);
    }

    return LineaSolicitudAjuste(
      variationId: aInt(j['variation_id']),
      nombre: aTexto(j['nombre']),
      locationId: aInt(j['location_id']),
      locationNombre: aTexto(j['location_nombre']),
      sku: aTexto(j['sku']),
      foto: aTexto(j['foto']),
      stockTexto: aTexto(j['stock_texto']).isEmpty ? '0' : aTexto(j['stock_texto']),
      unidad: aTexto(j['unidad']).isEmpty ? 'uds' : aTexto(j['unidad']),
      conteoDiff: j['conteo_diff'] == null ? null : aNum(j['conteo_diff']),
      accion: aTexto(j['accion']).isEmpty ? 'sacar_sistema' : aTexto(j['accion']),
      cantidad: aNum(j['cantidad']) > 0 ? aNum(j['cantidad']) : 1,
      ubicacionDestinoId: aInt(j['ubicacion_destino_id']),
      stockDestinoTexto: aTexto(j['stock_destino_texto']),
      afectaDiferencial: aBool(j['afecta_diferencial']),
      observacion: aTexto(j['observacion']),
      fotosSoportePaths: rutas,
    );
  }

  final int variationId;
  final String nombre;
  final int locationId;
  final String locationNombre;
  final String sku;
  final String foto;
  final String stockTexto;
  final String unidad;
  final double? conteoDiff;
  String accion;
  double cantidad;
  int ubicacionDestinoId;
  String stockDestinoTexto;
  bool afectaDiferencial;
  String observacion;
  final List<String> fotosSoportePaths;

  String? get fotoSoportePath => fotosSoportePaths.isEmpty ? null : fotosSoportePaths.first;

  bool get requiereDestino => accion == 'restar' || accion == 'sumar';

  Map<String, dynamic> toJson() => {
        'variation_id': variationId,
        'nombre': nombre,
        if (locationId > 0) 'location_id': locationId,
        if (locationNombre.isNotEmpty) 'location_nombre': locationNombre,
        'sku': sku,
        'foto': foto,
        'stock_texto': stockTexto,
        'unidad': unidad,
        if (conteoDiff != null) 'conteo_diff': conteoDiff,
        'accion': accion,
        'cantidad': cantidad,
        'ubicacion_destino_id': requiereDestino ? ubicacionDestinoId : null,
        'stock_destino_texto': stockDestinoTexto,
        'afecta_diferencial': afectaDiferencial,
        'observacion': observacion,
        if (fotosSoportePaths.isNotEmpty) 'fotos_soporte_paths': fotosSoportePaths,
      };
}

class SolicitudAjusteEstado extends ChangeNotifier {
  SolicitudAjusteEstado(this.api, {this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  late final Borrador? _borrador = local != null && miId > 0 ? Borrador(local, clave: 'u${miId}_borrador_solicitud_ajuste') : null;

  bool cargando = false;
  bool cargandoConteos = false;
  bool cargandoItemsConteo = false;
  bool buscando = false;
  bool enviando = false;
  String? errorCarga;

  int paso = 1; // 1..3
  final List<int> ubicacionesSeleccionadas = [];
  int locationId = 0;
  int inventoryCountId = 0;
  String motivo = '';
  String observacion = '';

  bool conteosHabilitados = true;
  int maxFotosPorItem = maxFotosSoporteAjuste;
  List<Map<String, dynamic>> ubicaciones = const [];
  List<Map<String, dynamic>> todasUbicaciones = const [];
  List<Map<String, dynamic>> acciones = const [];
  List<Map<String, dynamic>> motivos = const [];
  List<Map<String, dynamic>> conteos = const [];
  List<Map<String, dynamic>> resultados = const [];
  final List<LineaSolicitudAjuste> lineas = [];

  final Map<String, String> _stockBCache = {};
  Timer? _debounce;
  bool _cerrado = false;

  void _notificar() {
    if (!_cerrado) notifyListeners();
  }

  void cerrar() {
    _cerrado = true;
    _debounce?.cancel();
  }

  Future<Map<String, dynamic>?> leerBorrador() async {
    final b = await _borrador?.leer();
    if (b == null) return null;
    final hasData = aInt(b['location_id']) > 0 ||
        (b['ubicaciones_seleccionadas'] is List && (b['ubicaciones_seleccionadas'] as List).isNotEmpty) ||
        aTexto(b['motivo']).isNotEmpty ||
        aListaDeMapas(b['lineas']).isNotEmpty;
    return hasData ? b : null;
  }

  Future<void> descartarBorrador() async {
    await _borrador?.descartar();
  }

  void restaurar(Map<String, dynamic> b) {
    locationId = aInt(b['location_id']);
    ubicacionesSeleccionadas.clear();
    final sel = b['ubicaciones_seleccionadas'];
    if (sel is List) {
      for (final x in sel) {
        final id = aInt(x);
        if (id > 0 && !ubicacionesSeleccionadas.contains(id)) ubicacionesSeleccionadas.add(id);
      }
    } else if (locationId > 0) {
      ubicacionesSeleccionadas.add(locationId);
    }
    if (locationId <= 0 && ubicacionesSeleccionadas.isNotEmpty) {
      locationId = ubicacionesSeleccionadas.first;
    }
    inventoryCountId = ubicacionesSeleccionadas.length == 1 ? aInt(b['inventory_count_id']) : 0;
    motivo = aTexto(b['motivo']);
    observacion = aTexto(b['observacion']);
    lineas
      ..clear()
      ..addAll(aListaDeMapas(b['lineas']).map(LineaSolicitudAjuste.fromJson).where((l) => l.variationId > 0));
    for (final l in lineas) {
      l.fotosSoportePaths.removeWhere((p) => p.isEmpty || !File(p).existsSync());
    }
    _notificar();
  }

  void _guardarBorrador() {
    _borrador?.guardar({
      'ubicaciones_seleccionadas': ubicacionesSeleccionadas,
      'location_id': locationId,
      'inventory_count_id': inventoryCountId,
      'motivo': motivo,
      'observacion': observacion,
      'lineas': [for (final l in lineas) l.toJson()],
    });
  }

  String nombreUbicacion(int id) {
    for (final u in todasUbicaciones) {
      if (aInt(u['id']) == id) return aTexto(u['nombre']);
    }
    for (final u in ubicaciones) {
      if (aInt(u['id']) == id) return aTexto(u['nombre']);
    }
    return id > 0 ? 'Sede #$id' : '';
  }

  List<int> get ubicacionesParaPaso2 {
    final ids = List<int>.of(ubicacionesSeleccionadas);
    for (final l in lineas) {
      if (l.locationId > 0 && !ids.contains(l.locationId)) {
        ids.add(l.locationId);
      }
    }
    if (ids.isEmpty && locationId > 0) ids.add(locationId);
    return ids;
  }

  String resumenUbicaciones() {
    final ids = ubicacionesParaPaso2;
    if (ids.isEmpty) return '';
    return ids.map(nombreUbicacion).join(', ');
  }

  List<Map<String, dynamic>> get otrasUbicaciones => otrasUbicacionesDe(locationId);

  List<Map<String, dynamic>> otrasUbicacionesDe(int locA) => [
        for (final u in todasUbicaciones)
          if (aInt(u['id']) != locA) u,
      ];

  Future<void> abrir() async {
    cargando = true;
    errorCarga = null;
    _notificar();
    try {
      final r = exigirExito(await api.get('/solicitud-ajuste/inicio'));
      ubicaciones = aListaDeMapas(r['ubicaciones']);
      todasUbicaciones = aListaDeMapas(r['todas_ubicaciones']);
      acciones = aListaDeMapas(r['acciones']);
      motivos = aListaDeMapas(r['motivos']);
      conteosHabilitados = aBool(r['conteos_habilitados']);
      final maxCfg = aInt(aMapa(r['max'])['fotos_por_item']);
      if (maxCfg > 0) {
        maxFotosPorItem = maxCfg;
      }

      final permitidas = {for (final u in ubicaciones) aInt(u['id'])};
      ubicacionesSeleccionadas.removeWhere((id) => !permitidas.contains(id));
      if (locationId > 0 && !permitidas.contains(locationId)) {
        locationId = 0;
        inventoryCountId = 0;
        lineas.clear();
      }
      if (ubicacionesSeleccionadas.isEmpty && ubicaciones.length == 1) {
        final unico = aInt(ubicaciones.first['id']);
        ubicacionesSeleccionadas.add(unico);
        locationId = unico;
      } else if (locationId <= 0 && ubicacionesSeleccionadas.isNotEmpty) {
        locationId = ubicacionesSeleccionadas.first;
      }
      cargando = false;
      _notificar();
      if (ubicacionesSeleccionadas.length == 1 && locationId > 0 && conteosHabilitados) {
        await cargarConteos();
      }
    } on ApiError catch (e) {
      cargando = false;
      errorCarga = e.sinRed ? 'Sin conexión. Revisa tu internet.' : e.mensaje;
      _notificar();
    }
  }

  Future<void> elegirUbicacion(int id) => alternarUbicacion(id);

  Future<void> alternarUbicacion(int id) async {
    if (id <= 0) return;
    if (ubicacionesSeleccionadas.contains(id)) {
      if (ubicaciones.length <= 1) {
        locationId = id;
        return;
      }
      ubicacionesSeleccionadas.remove(id);
      if (locationId == id) {
        locationId = ubicacionesSeleccionadas.isNotEmpty ? ubicacionesSeleccionadas.first : 0;
      }
    } else {
      ubicacionesSeleccionadas.add(id);
      locationId = id;
    }
    resultados = const [];
    if (ubicacionesSeleccionadas.length != 1) {
      inventoryCountId = 0;
      conteos = const [];
    }
    _guardarBorrador();
    _notificar();
    if (conteosHabilitados && ubicacionesSeleccionadas.length == 1 && locationId > 0) {
      await cargarConteos();
    }
  }

  void activarUbicacion(int id) {
    if (id <= 0 || id == locationId) return;
    locationId = id;
    resultados = const [];
    _guardarBorrador();
    _notificar();
  }

  Future<void> cargarConteos() async {
    if (!conteosHabilitados || locationId <= 0) return;
    cargandoConteos = true;
    _notificar();
    try {
      final r = exigirExito(await api.get('/solicitud-ajuste/conteos', query: {'location_id': '$locationId'}));
      conteos = aListaDeMapas(r['conteos']);
      if (inventoryCountId > 0 && !conteos.any((c) => aInt(c['id']) == inventoryCountId)) {
        inventoryCountId = 0;
      }
    } on ApiError {
      conteos = const [];
    } finally {
      cargandoConteos = false;
      _notificar();
    }
  }

  void elegirConteo(int id) {
    inventoryCountId = id;
    _guardarBorrador();
    _notificar();
  }

  void cambiarMotivo(String v) {
    motivo = v;
    _guardarBorrador();
    _notificar();
  }

  void cambiarObservacion(String v) {
    observacion = v;
    _guardarBorrador();
  }

  void buscarProductos(String q) {
    _debounce?.cancel();
    final limpio = q.trim();
    if (limpio.length < 2 || locationId <= 0) {
      resultados = const [];
      buscando = false;
      _notificar();
      return;
    }
    buscando = true;
    _notificar();
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      try {
        final r = exigirExito(await api.get('/solicitud-ajuste/productos', query: {
          'location_id': '$locationId',
          'q': limpio,
          if (inventoryCountId > 0) 'inventory_count_id': '$inventoryCountId',
        }));
        resultados = aListaDeMapas(r['productos']);
      } on ApiError {
        resultados = const [];
      } finally {
        buscando = false;
        _notificar();
      }
    });
  }

  void limpiarResultados() {
    resultados = const [];
    _notificar();
  }

  Future<String?> cargarItemsConteo({required bool soloDiferencias}) async {
    if (inventoryCountId <= 0) return 'Selecciona primero un conteo aplicado.';
    cargandoItemsConteo = true;
    _notificar();
    try {
      final r = exigirExito(await api.get('/solicitud-ajuste/conteos/$inventoryCountId/items', query: {
        if (soloDiferencias) 'solo_diferencias': '1',
      }));
      final items = aListaDeMapas(r['items']);
      if (items.isEmpty) {
        return soloDiferencias ? 'Ese conteo no tiene productos con diferencia.' : 'Ese conteo no tiene productos cargados.';
      }
      for (final p in items) {
        agregarProducto(p, notificar: false);
      }
      _guardarBorrador();
      _notificar();
      return null;
    } on ApiError catch (e) {
      return e.sinRed ? 'Sin conexión.' : e.mensaje;
    } finally {
      cargandoItemsConteo = false;
      _notificar();
    }
  }

  void agregarProducto(Map<String, dynamic> p, {bool notificar = true}) {
    final vid = aInt(p['variation_id']);
    if (vid <= 0) return;
    final locA = aInt(p['location_id']) > 0 ? aInt(p['location_id']) : locationId;
    final idx = lineas.indexWhere((l) => l.variationId == vid && (l.locationId > 0 ? l.locationId : locationId) == locA);
    if (idx >= 0) {
      lineas[idx].cantidad = ((lineas[idx].cantidad + 1) * 10000).round() / 10000;
    } else {
      lineas.add(LineaSolicitudAjuste(
        variationId: vid,
        nombre: aTexto(p['nombre']),
        locationId: locA,
        locationNombre: nombreUbicacion(locA),
        sku: aTexto(p['sku']),
        foto: aTexto(p['foto']),
        stockTexto: aTexto(p['stock_texto']).isEmpty ? '${p['stock'] ?? 0}' : aTexto(p['stock_texto']),
        unidad: aTexto(p['unidad']).isEmpty ? 'uds' : aTexto(p['unidad']),
        conteoDiff: p['conteo_diff'] == null ? null : aNum(p['conteo_diff']),
        accion: aTexto(p['accion_sugerida']).isEmpty ? 'sacar_sistema' : aTexto(p['accion_sugerida']),
        cantidad: 1,
      ));
    }
    if (notificar) {
      _guardarBorrador();
      _notificar();
    }
  }

  void quitarLinea(int idx) {
    if (idx < 0 || idx >= lineas.length) return;
    lineas.removeAt(idx);
    _guardarBorrador();
    _notificar();
  }

  void cambiarAccion(int idx, String accion) {
    if (idx < 0 || idx >= lineas.length) return;
    lineas[idx].accion = accion;
    if (!lineas[idx].requiereDestino) {
      lineas[idx].ubicacionDestinoId = 0;
      lineas[idx].stockDestinoTexto = '';
    }
    _guardarBorrador();
    _notificar();
  }

  Future<void> cambiarDestino(int idx, int locB) async {
    if (idx < 0 || idx >= lineas.length) return;
    final l = lineas[idx];
    final locA = l.locationId > 0 ? l.locationId : locationId;
    l.ubicacionDestinoId = locB;
    l.stockDestinoTexto = '';
    _guardarBorrador();
    _notificar();
    if (locB <= 0) return;
    final k = '$locB:${l.variationId}:$locA';
    if (_stockBCache.containsKey(k)) {
      l.stockDestinoTexto = _stockBCache[k]!;
      _notificar();
      return;
    }
    try {
      final r = exigirExito(await api.get('/solicitud-ajuste/stock-contraparte', query: {
        'location_id': '$locB',
        'variation_id': '${l.variationId}',
        'location_a': '$locA',
      }));
      final txt = aTexto(r['stock_texto']).isEmpty ? '${r['stock'] ?? 0}' : aTexto(r['stock_texto']);
      _stockBCache[k] = txt;
      l.stockDestinoTexto = txt;
      _notificar();
    } on ApiError {
      // Silencioso: no bloquea la selección de sede B.
    }
  }

  void cambiarCantidad(int idx, double cant) {
    if (idx < 0 || idx >= lineas.length) return;
    lineas[idx].cantidad = cant < 0 ? 0 : cant;
    _guardarBorrador();
    _notificar();
  }

  void cambiarAfectaDiferencial(int idx, bool v) {
    if (idx < 0 || idx >= lineas.length) return;
    lineas[idx].afectaDiferencial = v;
    _guardarBorrador();
    _notificar();
  }

  void cambiarNota(int idx, String v) {
    if (idx < 0 || idx >= lineas.length) return;
    lineas[idx].observacion = v;
    _guardarBorrador();
  }

  void ponerFotosSoporte(int idx, List<String> rutas) {
    if (idx < 0 || idx >= lineas.length) return;
    final limpias = <String>[];
    for (final r in rutas) {
      final limpio = r.trim();
      if (limpio.isNotEmpty && !limpias.contains(limpio)) {
        limpias.add(limpio);
        if (limpias.length >= maxFotosPorItem) break;
      }
    }
    lineas[idx].fotosSoportePaths
      ..clear()
      ..addAll(limpias);
    _guardarBorrador();
    _notificar();
  }

  void ponerFotoSoporte(int idx, String? ruta) {
    final limpio = (ruta ?? '').trim();
    ponerFotosSoporte(idx, limpio.isEmpty ? const [] : [limpio]);
  }

  String? validarPaso(int p) {
    if (p == 1) {
      if (ubicacionesSeleccionadas.isEmpty && locationId <= 0) return 'Elige al menos una ubicación principal.';
      if (motivo.trim().isEmpty) return 'Indica el motivo del ajuste.';
      return null;
    }
    if (p == 2) {
      if (lineas.isEmpty) return 'Agrega al menos un producto.';
      for (var i = 0; i < lineas.length; i++) {
        final l = lineas[i];
        final locA = l.locationId > 0 ? l.locationId : locationId;
        if (l.cantidad <= 0) return 'Producto #${i + 1}: la cantidad debe ser mayor que cero.';
        if (l.requiereDestino && l.ubicacionDestinoId <= 0) {
          return 'Producto #${i + 1}: selecciona la otra ubicación para Restar o Sumar.';
        }
        if (l.requiereDestino && l.ubicacionDestinoId == locA) {
          return 'Producto #${i + 1}: la otra ubicación debe ser distinta a la sede principal.';
        }
      }
      return null;
    }
    return null;
  }

  String? siguiente() {
    final err = validarPaso(paso);
    if (err != null) return err;
    if (paso < 3) {
      paso++;
      if (paso == 2 && locationId <= 0 && ubicacionesSeleccionadas.isNotEmpty) {
        locationId = ubicacionesSeleccionadas.first;
      }
      _notificar();
    }
    return null;
  }

  void atras() {
    if (paso > 1) {
      paso--;
      _notificar();
    }
  }

  void irAPaso(int p) {
    if (p >= 1 && p < paso) {
      paso = p;
      _notificar();
    }
  }

  Future<({String? error, String? msg, String? numero})> enviar() async {
    final err1 = validarPaso(1);
    if (err1 != null) return (error: err1, msg: null, numero: null);
    final err2 = validarPaso(2);
    if (err2 != null) return (error: err2, msg: null, numero: null);
    if (enviando) return (error: null, msg: null, numero: null);

    enviando = true;
    _notificar();
    try {
      final locCab = (lineas.isNotEmpty && lineas.first.locationId > 0) ? lineas.first.locationId : locationId;
      final payload = {
        'location_id': locCab,
        'inventory_count_id': inventoryCountId > 0 ? inventoryCountId : null,
        'motivo': motivo.trim(),
        'observacion': observacion.trim(),
        'lineas': [
          for (final l in lineas)
            {
              'variation_id': l.variationId,
              'location_id': l.locationId > 0 ? l.locationId : locCab,
              'accion': l.accion,
              'cantidad': l.cantidad,
              'ubicacion_destino_id': l.requiereDestino ? l.ubicacionDestinoId : null,
              'afecta_diferencial': l.afectaDiferencial,
              'observacion': l.observacion.trim(),
            },
        ],
      };
      final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
      for (var i = 0; i < lineas.length; i++) {
        final rutas = lineas[i].fotosSoportePaths;
        for (var j = 0; j < rutas.length; j++) {
          final ruta = rutas[j];
          if (ruta.isEmpty) continue;
          final f = File(ruta);
          if (!f.existsSync()) continue;
          final nombre = f.uri.pathSegments.isNotEmpty && f.uri.pathSegments.last.isNotEmpty
              ? f.uri.pathSegments.last
              : 'soporte_${i}_${j + 1}.jpg';
          archivos.add((campo: 'fotos_lineas[$i][]', archivo: f, nombre: nombre, tipo: null));
        }
      }
      final r = exigirExito(
        archivos.isEmpty
            ? await api.post('/solicitud-ajuste', {'datos': jsonEncode(payload)})
            : await api.enviarConArchivos(
                '/solicitud-ajuste',
                campos: {'datos': jsonEncode(payload)},
                archivos: archivos,
              ),
      );
      await _borrador?.descartar();
      final sol = aMapa(r['solicitud']);
      final num = aTexto(sol['numero']).isEmpty ? 'Solicitud de ajuste' : aTexto(sol['numero']);
      final msg = aTexto(r['msg']).isEmpty ? '$num enviada.' : aTexto(r['msg']);
      return (error: null, msg: msg, numero: num);
    } on ApiError catch (e) {
      if (e.status == 413) {
        return (error: 'Las fotos pesan demasiado juntas: quita o reemplaza alguna y vuelve a intentar.', msg: null, numero: null);
      }
      return (error: e.sinRed ? 'Sin conexión: vuelve a intentarlo.' : e.mensaje, msg: null, numero: null);
    } finally {
      enviando = false;
      _notificar();
    }
  }
}
