import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/filtros_vehiculo.dart' show FiltroVehiculo, parsearVehiculos;
import '../ui/texto_con_formato.dart' show normalNombre;
import 'almacen_local.dart';
import 'api.dart';

/// Excepción lanzada cuando el usuario cancela la descarga del catálogo.
class DescargaCatalogoCancelada implements Exception {
  const DescargaCatalogoCancelada();

  @override
  String toString() => 'Descarga cancelada.';
}

/// Token cooperativo para cancelar una descarga en curso.
class CanceladorDescargaCatalogo {
  bool cancelado = false;
  void cancelar() => cancelado = true;
}

/// Progreso de la descarga completa de un almacén o de todos los almacenes.
class ProgresoDescargaCatalogo {
  const ProgresoDescargaCatalogo({
    required this.fase,
    required this.actual,
    required this.total,
    this.detalle = '',
    this.almacenActual = 1,
    this.totalAlmacenes = 1,
    this.nombreAlmacen = '',
    this.avanceGlobal,
  });

  /// `'inicio' | 'productos' | 'filtros' | 'precios' | 'guardando' | 'fotos'`
  final String fase;
  final int actual;
  final int total;
  final String detalle;
  final int almacenActual;
  final int totalAlmacenes;
  final String nombreAlmacen;

  /// Avance continuo y monótono (`0.0` a `1.0`) que pondera todas las subfases y almacenes en paralelo.
  final double? avanceGlobal;

  double? get fraccion => total > 0 ? (actual / total).clamp(0.0, 1.0) : null;

  double get progresoBarra => (avanceGlobal ?? fraccion ?? 0.0).clamp(0.0, 1.0);
}

/// Resumen ligero de un almacén descargado en el teléfono.
class ResumenAlmacenOffline {
  const ResumenAlmacenOffline({
    required this.locationId,
    required this.nombre,
    required this.guardadoEn,
    required this.totalProductos,
    required this.totalFotos,
    required this.bytesDatos,
    this.priceDetalType = '',
    this.priceMayorType = '',
    this.labelDetal = '',
    this.labelMayor = '',
    this.fotosCortadasPorRed = false,
    this.servidorTs = '',
  });

  factory ResumenAlmacenOffline.fromJson(Map<String, dynamic> j) => ResumenAlmacenOffline(
        locationId: aInt(j['location_id']),
        nombre: aTexto(j['nombre']),
        guardadoEn: aTexto(j['guardado_en']),
        totalProductos: aInt(j['total_productos']),
        totalFotos: aInt(j['total_fotos']),
        bytesDatos: aInt(j['bytes_datos']),
        priceDetalType: aTexto(j['price_detal_type']),
        priceMayorType: aTexto(j['price_mayor_type']),
        labelDetal: aTexto(j['label_detal']),
        labelMayor: aTexto(j['label_mayor']),
        fotosCortadasPorRed: aBool(j['fotos_cortadas_por_red']),
        servidorTs: aTexto(j['servidor_ts']),
      );

  final int locationId;
  final String nombre;
  final String guardadoEn;
  final int totalProductos;
  final int totalFotos;
  final int bytesDatos;
  final String priceDetalType;
  final String priceMayorType;
  final String labelDetal;
  final String labelMayor;
  final bool fotosCortadasPorRed;
  final String servidorTs;

  Map<String, dynamic> toJson() => {
        'location_id': locationId,
        'nombre': nombre,
        'guardado_en': guardadoEn,
        'total_productos': totalProductos,
        'total_fotos': totalFotos,
        'bytes_datos': bytesDatos,
        'price_detal_type': priceDetalType,
        'price_mayor_type': priceMayorType,
        'label_detal': labelDetal,
        'label_mayor': labelMayor,
        'fotos_cortadas_por_red': fotosCortadasPorRed,
        if (servidorTs.isNotEmpty) 'servidor_ts': servidorTs,
      };
}

/// Datos completos de un almacén descargado en disco y cacheado en RAM.
class DatosAlmacenOffline {
  const DatosAlmacenOffline({
    required this.version,
    required this.guardadoEn,
    required this.locationId,
    required this.locationName,
    required this.priceDetalType,
    required this.priceMayorType,
    required this.labelDetal,
    required this.labelMayor,
    required this.inicio,
    required this.productos,
    this.servidorTs = '',
  });

  factory DatosAlmacenOffline.fromJson(Map<String, dynamic> j) => DatosAlmacenOffline(
        version: aInt(j['version']),
        guardadoEn: aTexto(j['guardado_en']),
        locationId: aInt(j['location_id']),
        locationName: aTexto(j['location_name']),
        priceDetalType: aTexto(j['price_detal_type']),
        priceMayorType: aTexto(j['price_mayor_type']),
        labelDetal: aTexto(j['label_detal']),
        labelMayor: aTexto(j['label_mayor']),
        inicio: aMapa(j['inicio']),
        productos: aListaDeMapas(j['productos']),
        servidorTs: aTexto(j['servidor_ts']),
      );

  final int version;
  final String guardadoEn;
  final int locationId;
  final String locationName;
  final String priceDetalType;
  final String priceMayorType;
  final String labelDetal;
  final String labelMayor;
  final Map<String, dynamic> inicio;
  final List<Map<String, dynamic>> productos;
  final String servidorTs;

  Map<String, dynamic> toJson() => {
        'version': version,
        'guardado_en': guardadoEn,
        'location_id': locationId,
        'location_name': locationName,
        'price_detal_type': priceDetalType,
        'price_mayor_type': priceMayorType,
        'label_detal': labelDetal,
        'label_mayor': labelMayor,
        'inicio': inicio,
        'productos': productos,
        if (servidorTs.isNotEmpty) 'servidor_ts': servidorTs,
      };
}

/// Motor de catálogo offline descargable: descarga y persiste almacenes completos
/// (productos, existencias, precios, filtros por vehículo y miniaturas), responde
/// búsquedas y filtros localmente sin conexión y encola publicaciones para el chat.
class CatalogoOffline {
  CatalogoOffline._();

  static final CatalogoOffline instancia = CatalogoOffline._();

  static const int _versionFormato = 1;
  static const int _tamPagina = 50;
  static const int _maxAlmacenesRam = 3;
  static const int _primerAnioBusqueda = 1950;
  static const int _ultimoAnioBusqueda = 2035;
  static const List<String> _tiposFiltro = ['aceite', 'combustible', 'aire', 'cedazo', 'hidraulico'];
  static const int _maxLetrasBusqueda = 60;
  static const int _maxPalabrasBusqueda = 6;

  /// Carpeta de pruebas; en producción usa `getApplicationSupportDirectory()/catalogo_offline`.
  @visibleForTesting
  static Directory? carpetaDePrueba;

  /// Proveedor conectado por `ColaPedidosOffline` para descontar en vivo el stock ya comprometido en pedidos pendientes.
  static Future<Map<int, double>> Function(int usuarioId, int locationId)? proveedorStockReservado;

  static String _fmtCantStock(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);

  Directory? _dirBase;
  Directory? _dirFotos;
  bool _preparado = false;
  Future<void>? _preparando;
  final Set<String> _fotosExistentes = {};
  final Set<String> _fotosEnVuelo = {};
  final Map<String, DatosAlmacenOffline> _cacheRam = {};
  final ValueNotifier<int> cambiosPublicaciones = ValueNotifier<int>(0);
  final Map<int, int> _publicacionesPorUsuario = {};

  int publicacionesEnMemoria(int uid) => uid <= 0 ? 0 : (_publicacionesPorUsuario[uid] ?? 0);
  final List<String> _ordenRam = [];
  final Map<int, Map<int, ResumenAlmacenOffline>> _indicesRam = {};

  /// Evita lecturas innecesarias a disco en cada sondeo cuando ya se comprobó que no hay fichas en cola.
  bool puedeHaberPublicacionesPendientes = true;

  /// Verdadero cuando se configuró una carpeta de pruebas o ya hay almacenes/índices preparados.
  bool get listoParaConsultar => carpetaDePrueba != null || _preparado || _cacheRam.isNotEmpty || _indicesRam.isNotEmpty;

  @visibleForTesting
  static void olvidarCarpeta() {
    instancia._dirBase = null;
    instancia._dirFotos = null;
    instancia._preparado = false;
    instancia._preparando = null;
    instancia._fotosExistentes.clear();
    instancia._fotosEnVuelo.clear();
    instancia._cacheRam.clear();
    instancia._ordenRam.clear();
    instancia._indicesRam.clear();
    instancia.puedeHaberPublicacionesPendientes = true;
  }

  /// Limpia solo el caché en RAM para forzar lectura desde disco (útil en tests y memoria).
  @visibleForTesting
  void limpiarRam() {
    _cacheRam.clear();
    _ordenRam.clear();
    _indicesRam.clear();
  }

  Future<Directory> _asegurarBase() async {
    if (_dirBase != null) {
      if (!await _dirBase!.exists()) await _dirBase!.create(recursive: true);
      return _dirBase!;
    }
    final raiz = carpetaDePrueba ?? Directory('${(await getApplicationSupportDirectory()).path}/catalogo_offline');
    if (!await raiz.exists()) await raiz.create(recursive: true);
    _dirBase = raiz;
    return raiz;
  }

  Future<Directory> _asegurarCarpetaFotos() async {
    if (_dirFotos != null) {
      if (!await _dirFotos!.exists()) await _dirFotos!.create(recursive: true);
      return _dirFotos!;
    }
    final base = await _asegurarBase();
    final fotos = Directory('${base.path}/fotos');
    if (!await fotos.exists()) await fotos.create(recursive: true);
    _dirFotos = fotos;
    return fotos;
  }

  /// Prepara el índice en memoria de fotos ya guardadas en disco para lecturas síncronas.
  Future<void> preparar() async {
    if (_preparado) return;
    if (_preparando != null) return _preparando;
    final tarea = () async {
      try {
        final fotos = await _asegurarCarpetaFotos();
        _fotosExistentes.clear();
        await for (final e in fotos.list(followLinks: false)) {
          if (e is File) {
            final nombre = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
            if (nombre.isNotEmpty && !nombre.endsWith('.parcial')) {
              _fotosExistentes.add(nombre);
            }
          }
        }
        _preparado = true;
      } catch (_) {}
    }();
    _preparando = tarea;
    try {
      await tarea;
    } finally {
      _preparando = null;
    }
  }

  /// Si una URL de imagen corresponde a una foto real de producto (no vacía ni `default.png`).
  static bool esUrlFotoValida(String url) {
    final limpio = url.trim().toLowerCase();
    if (limpio.isEmpty) return false;
    final sinQuery = limpio.split('?').first;
    return !sinQuery.endsWith('/img/default.png') && !sinQuery.endsWith('default.png');
  }

  /// Normaliza una URL de imagen por su ruta relativa (`/uploads/...`) cuando existe,
  /// de modo que servidor público y relativo produzcan el mismo archivo en caché.
  static String _claveCanonicaFoto(String url) {
    final t = url.trim();
    final idx = t.indexOf('/uploads/');
    if (idx >= 0) return t.substring(idx).split('#').first;
    return t.split('#').first;
  }

  static String _nombreArchivoFoto(String url) {
    final canon = _claveCanonicaFoto(url);
    final sinQuery = canon.split('?').first.toLowerCase();
    var ext = '.jpg';
    for (final candidato in const ['.png', '.webp', '.jpeg', '.jpg']) {
      if (sinQuery.endsWith(candidato)) {
        ext = candidato;
        break;
      }
    }
    return 'f_${_hashCorto(canon)}$ext';
  }

  /// Devuelve el archivo local de una foto de producto si ya está en disco; `null` si no.
  File? archivoFotoEnDisco(String url) {
    if (!esUrlFotoValida(url)) return null;
    final dir = _dirFotos ?? (carpetaDePrueba == null ? null : Directory('${carpetaDePrueba!.path}/fotos'));
    if (dir == null) return null;
    final nombre = _nombreArchivoFoto(url);
    if (_fotosExistentes.contains(nombre)) {
      return File('${dir.path}/$nombre');
    }
    if (carpetaDePrueba != null) {
      final f = File('${dir.path}/$nombre');
      if (f.existsSync()) {
        _fotosExistentes.add(nombre);
        return f;
      }
    }
    return null;
  }

  /// Descarga silenciosamente en segundo plano una foto mostrada online para tenerla disponible sin red.
  Future<void> cachearFotoEnFondo(Api api, String url) async {
    if (!esUrlFotoValida(url)) return;
    await preparar();
    final nombre = _nombreArchivoFoto(url);
    if (_fotosExistentes.contains(nombre) || _fotosEnVuelo.contains(nombre)) return;
    _fotosEnVuelo.add(nombre);
    try {
      final dir = await _asegurarCarpetaFotos();
      final destino = File('${dir.path}/$nombre');
      if (await destino.exists()) {
        _fotosExistentes.add(nombre);
        return;
      }
      final completa = url.trim().startsWith('http') ? url.trim() : urlDelSitio(url.trim());
      await api.descargar(completa, destino);
      if (await destino.exists()) {
        _fotosExistentes.add(nombre);
      }
    } catch (_) {
      // Cacheo oportunista silencioso.
    } finally {
      _fotosEnVuelo.remove(nombre);
    }
  }

  /// Bytes aproximados ocupados en disco por el catálogo offline (datos + fotos).
  Future<int> medirBytesTotales() async {
    final d = await medirDesglose();
    return d.bytesDatos + d.bytesFotos;
  }

  /// Desglose separado entre archivos JSON de almacenes/índices y miniaturas de productos en disco.
  Future<({int bytesDatos, int bytesFotos, int archivosFotos})> medirDesglose() async {
    var bytesDatos = 0;
    var bytesFotos = 0;
    var archivosFotos = 0;
    try {
      final base = await _asegurarBase();
      final dirFotosPath = '${base.path}/fotos';
      await for (final e in base.list(recursive: true, followLinks: false)) {
        if (e is File && !e.path.endsWith('.parcial')) {
          try {
            final tam = await e.length();
            final norm = e.path.replaceAll('\\', '/');
            final fotosNorm = dirFotosPath.replaceAll('\\', '/');
            if (norm.startsWith('$fotosNorm/')) {
              bytesFotos += tam;
              archivosFotos++;
            } else {
              bytesDatos += tam;
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
    return (bytesDatos: bytesDatos, bytesFotos: bytesFotos, archivosFotos: archivosFotos);
  }

  /// Elimina de `catalogo_offline/fotos/` las fotos que ya no referencia ningún almacén descargado en el teléfono.
  /// Devuelve cuántos bytes se liberaron.
  Future<int> limpiarFotosHuerfanas() async {
    await preparar();
    var liberados = 0;
    try {
      final base = await _asegurarBase();
      final referenciadas = <String>{};
      await for (final e in base.list(followLinks: false)) {
        if (e is! File) continue;
        final nom = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
        if (!nom.contains('_loc_') || !nom.endsWith('.json')) continue;
        try {
          final dec = jsonDecode(await e.readAsString());
          if (dec is Map<String, dynamic>) {
            for (final p in aListaDeMapas(dec['productos'])) {
              final u = aTexto(p['image_url']).trim();
              if (esUrlFotoValida(u)) referenciadas.add(_nombreArchivoFoto(u));
            }
          }
        } catch (_) {}
      }
      // Si no hay ningún almacén descargado todavía, limpiamos cualquier miniatura suelta.
      final fotos = await _asegurarCarpetaFotos();
      await for (final e in fotos.list(followLinks: false)) {
        if (e is! File) continue;
        final nom = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
        if (nom.isEmpty) continue;
        if (nom.endsWith('.parcial') || !referenciadas.contains(nom)) {
          try {
            liberados += await e.length();
            await e.delete();
            _fotosExistentes.remove(nom);
          } catch (_) {}
        }
      }
    } catch (_) {}
    return liberados;
  }

  Future<File> _archivoIndice(int uid) async {
    final base = await _asegurarBase();
    return File('${base.path}/u${uid}_indice.json');
  }

  Future<File> _archivoAlmacen(int uid, int locationId) async {
    final base = await _asegurarBase();
    return File('${base.path}/u${uid}_loc_$locationId.json');
  }

  /// Lee el mapa `locationId -> ResumenAlmacenOffline` descargados para [usuarioId].
  Future<Map<int, ResumenAlmacenOffline>> listarResumenes(int usuarioId) async {
    final enRam = _indicesRam[usuarioId];
    if (enRam != null) return Map<int, ResumenAlmacenOffline>.from(enRam);
    final f = await _archivoIndice(usuarioId);
    if (!await f.exists()) {
      _indicesRam[usuarioId] = {};
      return {};
    }
    try {
      final dec = jsonDecode(await f.readAsString());
      if (dec is! Map<String, dynamic>) return {};
      final out = <int, ResumenAlmacenOffline>{};
      for (final entry in dec.entries) {
        final loc = aInt(entry.key);
        if (loc > 0 && entry.value is Map<String, dynamic>) {
          out[loc] = ResumenAlmacenOffline.fromJson(entry.value as Map<String, dynamic>);
        }
      }
      _indicesRam[usuarioId] = out;
      return Map<int, ResumenAlmacenOffline>.from(out);
    } catch (_) {
      return {};
    }
  }

  Future<ResumenAlmacenOffline?> resumenDe(int usuarioId, int locationId) async {
    final m = await listarResumenes(usuarioId);
    return m[locationId];
  }

  Future<bool> tieneAlmacen(int usuarioId, int locationId) async {
    if (_cacheRam.containsKey(_claveRam(usuarioId, locationId))) return true;
    final idx = _indicesRam[usuarioId];
    if (idx != null) return idx.containsKey(locationId);
    final f = await _archivoAlmacen(usuarioId, locationId);
    return f.exists();
  }

  Future<void> _guardarIndice(int usuarioId, Map<int, ResumenAlmacenOffline> m) async {
    _indicesRam[usuarioId] = Map<int, ResumenAlmacenOffline>.from(m);
    final f = await _archivoIndice(usuarioId);
    final payload = {for (final e in m.entries) '${e.key}': e.value.toJson()};
    await f.writeAsString(jsonEncode(payload), flush: true);
  }

  String _claveRam(int uid, int locId) => '${uid}_$locId';

  void _guardarEnRam(int uid, DatosAlmacenOffline datos) {
    final k = _claveRam(uid, datos.locationId);
    _cacheRam[k] = datos;
    _ordenRam
      ..remove(k)
      ..add(k);
    while (_ordenRam.length > _maxAlmacenesRam) {
      final viejo = _ordenRam.removeAt(0);
      _cacheRam.remove(viejo);
    }
  }

  /// Lee los datos completos de un almacén descargado (usa caché en RAM).
  Future<DatosAlmacenOffline?> leerAlmacen(int usuarioId, int locationId) async {
    final k = _claveRam(usuarioId, locationId);
    final enRam = _cacheRam[k];
    if (enRam != null) {
      _ordenRam
        ..remove(k)
        ..add(k);
      return enRam;
    }
    final f = await _archivoAlmacen(usuarioId, locationId);
    if (!await f.exists()) return null;
    try {
      final crudo = await f.readAsString();
      final dec = jsonDecode(crudo);
      if (dec is! Map<String, dynamic>) return null;
      final datos = DatosAlmacenOffline.fromJson(dec);
      _guardarEnRam(usuarioId, datos);
      return datos;
    } catch (_) {
      return null;
    }
  }

  /// Devuelve el último `/catalogo/inicio` guardado para el usuario (del [locationId] indicado o del más reciente).
  Future<(Map<String, dynamic> inicio, String guardadoEn)?> leerInicio(int usuarioId, {int? locationId}) async {
    if (locationId != null && locationId > 0) {
      final datos = await leerAlmacen(usuarioId, locationId);
      if (datos != null && datos.inicio.isNotEmpty) {
        return (Map<String, dynamic>.from(datos.inicio), datos.guardadoEn);
      }
    }
    final res = await listarResumenes(usuarioId);
    if (res.isEmpty) return null;
    final ordenados = res.values.toList()..sort((a, b) => b.guardadoEn.compareTo(a.guardadoEn));
    for (final r in ordenados) {
      final datos = await leerAlmacen(usuarioId, r.locationId);
      if (datos != null && datos.inicio.isNotEmpty) {
        return (Map<String, dynamic>.from(datos.inicio), datos.guardadoEn);
      }
    }
    return null;
  }

  /// Descarga un almacén completo al teléfono (todos sus productos con y sin stock,
  /// tipos de filtro por vehículo, listas de precios permitidas y fotos opcionales).
  Future<ResumenAlmacenOffline> descargarAlmacen(
    Api api, {
    required int usuarioId,
    required int locationId,
    String? priceDetalType,
    String? priceMayorType,
    bool incluirFotos = true,
    int maxFotosConcurrentes = 4,
    void Function(ProgresoDescargaCatalogo)? alProgreso,
    CanceladorDescargaCatalogo? cancelador,
    int almacenActual = 1,
    int totalAlmacenes = 1,
  }) async {
    await preparar();
    var maxAvanceLoc = 0.0;
    double calcularAvanceFase(String fase, int actual, int total) {
      final f = total > 0 ? (actual / total).clamp(0.0, 1.0) : 0.0;
      final datosFrac = switch (fase) {
        'inicio' => 0.04,
        'productos' => 0.08 + 0.67 * f,
        'filtros' => 0.78,
        'precios' => 0.80 + 0.15 * f,
        'guardando' => 0.97 + 0.03 * f,
        _ => 1.0,
      };
      if (!incluirFotos) return datosFrac.clamp(0.0, 1.0);
      if (fase == 'fotos') return (0.45 + 0.55 * f).clamp(0.0, 1.0);
      return (datosFrac * 0.45).clamp(0.0, 0.45);
    }

    void avisar(String fase, int actual, int total, [String detalle = '', String nombreAlmacen = '']) {
      final av = calcularAvanceFase(fase, actual, total);
      if (av > maxAvanceLoc) maxAvanceLoc = av;
      alProgreso?.call(ProgresoDescargaCatalogo(
        fase: fase,
        actual: actual,
        total: total,
        detalle: detalle,
        almacenActual: almacenActual,
        totalAlmacenes: totalAlmacenes,
        nombreAlmacen: nombreAlmacen,
        avanceGlobal: maxAvanceLoc,
      ));
    }

    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
    avisar('inicio', 0, 1, 'Cargando configuración del almacén…');

    final inicioResp = await api.get('/catalogo/inicio', query: {
      'location_id': '$locationId',
      if (priceDetalType != null && priceDetalType.isNotEmpty) 'price_detal_type': priceDetalType,
      if (priceMayorType != null && priceMayorType.isNotEmpty) 'price_mayor_type': priceMayorType,
    });
    final inicio = Map<String, dynamic>.from(inicioResp)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen');

    final locReal = aInt(inicio['location_id']) > 0 ? aInt(inicio['location_id']) : locationId;
    final ubicaciones = aListaDeMapas(inicio['ubicaciones']);
    final ubicacion = ubicaciones.where((u) => aInt(u['id']) == locReal).firstOrNull ?? const <String, dynamic>{};
    final nombreAlmacen = aTexto(ubicacion['nombre']).trim().isEmpty ? 'Almacén #$locReal' : aTexto(ubicacion['nombre']).trim();
    final pdt = aTexto(inicio['price_detal_type']).isEmpty ? (priceDetalType ?? '') : aTexto(inicio['price_detal_type']);
    final pmt = aTexto(inicio['price_mayor_type']).isEmpty ? (priceMayorType ?? '') : aTexto(inicio['price_mayor_type']);
    final labelDetal = aTexto(inicio['label_detal']);
    final labelMayor = aTexto(inicio['label_mayor']);

    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();

    // Revisamos si ya existe una copia local reciente (< 7 días) con las mismas listas base para intentar Delta Sync.
    final previo = await leerAlmacen(usuarioId, locReal);
    String? candidatoDeltaDesde;
    if (previo != null &&
        previo.productos.isNotEmpty &&
        previo.priceDetalType == pdt &&
        previo.priceMayorType == pmt) {
      final tsBase = previo.servidorTs.trim().isNotEmpty ? previo.servidorTs.trim() : previo.guardadoEn.trim();
      final dtBase = DateTime.tryParse(tsBase);
      if (dtBase != null && DateTime.now().difference(dtBase).abs() <= const Duration(days: 7)) {
        candidatoDeltaDesde = tsBase;
      }
    }

    // Descargar páginas de productos (en modo Delta si el servidor lo confirma con `modo_delta: true`, o completo).
    var productos = <Map<String, dynamic>>[];
    final porId = <int, Map<String, dynamic>>{};
    final idsTocadosDelta = <int>{};
    final eliminadosDelta = <int>{};
    var esDeltaEfectivo = false;
    var servidorTsNuevo = '';
    var pagina = 1;
    var ultima = 1;
    var totalEstimado = 0;

    do {
      if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
      final r = await api.get('/catalogo/productos', query: {
        'location_id': '$locReal',
        if (pdt.isNotEmpty) 'price_detal_type': pdt,
        if (pmt.isNotEmpty) 'price_mayor_type': pmt,
        'stock_filter': '',
        'per_page': '500',
        'page': '$pagina',
        if (candidatoDeltaDesde != null) 'updated_since': candidatoDeltaDesde,
      });
      if (pagina == 1) {
        esDeltaEfectivo = candidatoDeltaDesde != null && aBool(r['modo_delta']);
        if (!esDeltaEfectivo) {
          // Si el servidor no aplicó `modo_delta`, esta respuesta YA es la página 1 completa: seguimos sin desperdiciar red.
          candidatoDeltaDesde = null;
        } else if (r['eliminados_ids'] is List) {
          for (final eid in r['eliminados_ids'] as List) {
            final idElim = aInt(eid);
            if (idElim > 0) eliminadosDelta.add(idElim);
          }
        }
        if (aTexto(r['servidor_ts']).isNotEmpty) {
          servidorTsNuevo = aTexto(r['servidor_ts']);
        }
      }
      ultima = max(1, aInt(r['last_page']));
      final totalSrv = aInt(r['total']);
      if (totalSrv > totalEstimado) totalEstimado = totalSrv;
      for (final crudo in aListaDeMapas(r['data'])) {
        final item = Map<String, dynamic>.from(crudo);
        final id = aInt(item['id']);
        item['_precios_detal'] = <String, dynamic>{
          if (pdt.isNotEmpty) pdt: item['price_detal'],
        };
        item['_precios_mayor'] = <String, dynamic>{
          if (pmt.isNotEmpty) pmt: item['price_mayor'],
        };
        if (id > 0) idsTocadosDelta.add(id);
        if (id > 0 && porId.containsKey(id)) {
          final idx = productos.indexWhere((x) => aInt(x['id']) == id);
          if (idx >= 0) productos[idx] = item;
          porId[id] = item;
        } else {
          if (id > 0) porId[id] = item;
          productos.add(item);
        }
      }
      avisar(
        'productos',
        productos.length,
        totalEstimado > 0 ? totalEstimado : max(1, productos.length),
        esDeltaEfectivo ? 'Actualizando cambios recientes…' : 'Descargando productos…',
        nombreAlmacen,
      );
      pagina++;
    } while (pagina <= ultima);

    if (esDeltaEfectivo && previo != null) {
      // Fusión incremental en memoria sobre la copia previa del almacén.
      final fusionados = <Map<String, dynamic>>[];
      final fusionPorId = <int, Map<String, dynamic>>{};
      for (final viejo in previo.productos) {
        final id = aInt(viejo['id']);
        if (id > 0 && eliminadosDelta.contains(id)) continue;
        final nuevo = id > 0 ? porId[id] : null;
        if (nuevo != null) {
          // Conserva metadatos de filtros previos si la fila sigue vigente hasta refrescarlos abajo.
          if (!nuevo.containsKey('_es_filtro') && viejo.containsKey('_es_filtro')) {
            nuevo['_es_filtro'] = viejo['_es_filtro'];
          }
          if (!nuevo.containsKey('filtro_tipo') && viejo.containsKey('filtro_tipo')) {
            nuevo['filtro_tipo'] = viejo['filtro_tipo'];
          }
          fusionados.add(nuevo);
          fusionPorId[id] = nuevo;
        } else {
          final copiaViejo = Map<String, dynamic>.from(viejo);
          fusionados.add(copiaViejo);
          if (id > 0) fusionPorId[id] = copiaViejo;
        }
      }
      for (final nuevo in productos) {
        final id = aInt(nuevo['id']);
        if (id <= 0 || eliminadosDelta.contains(id) || fusionPorId.containsKey(id)) continue;
        fusionados.add(nuevo);
        fusionPorId[id] = nuevo;
      }
      productos = fusionados;
      porId
        ..clear()
        ..addAll(fusionPorId);
    }

    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();

    // Fusión de `filtro_tipo` para el modo «Filtros por vehículo» (en Delta solo si hubo productos nuevos o modificados).
    if (!esDeltaEfectivo || idsTocadosDelta.isNotEmpty) {
      avisar('filtros', 0, 1, 'Sincronizando filtros por vehículo…', nombreAlmacen);
      try {
        final rf = await api.get('/catalogo/productos', query: {
          'location_id': '$locReal',
          'modo': 'filtros',
          'stock_filter': '',
          'per_page': 'todos',
          if (pdt.isNotEmpty) 'price_detal_type': pdt,
          if (pmt.isNotEmpty) 'price_mayor_type': pmt,
          if (esDeltaEfectivo && candidatoDeltaDesde != null) 'updated_since': candidatoDeltaDesde,
        });
        for (final fItem in aListaDeMapas(rf['data'])) {
          final id = aInt(fItem['id']);
          final tipo = aTexto(fItem['filtro_tipo']);
          final existente = porId[id];
          if (existente != null) {
            existente['_es_filtro'] = true;
            if (tipo.isNotEmpty) existente['filtro_tipo'] = tipo;
            if ((existente['sirve_para'] is! List || (existente['sirve_para'] as List).isEmpty) && fItem['sirve_para'] is List) {
              existente['sirve_para'] = fItem['sirve_para'];
            }
            if ((existente['equivale_a'] is! List || (existente['equivale_a'] as List).isEmpty) && fItem['equivale_a'] is List) {
              existente['equivale_a'] = fItem['equivale_a'];
            }
          }
        }
      } catch (_) {
        // No crítico: los productos igualmente quedan con `sirve_para` y `equivale_a`.
      }
    }

    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();

    // Precios de listas adicionales del mismo almacén (en Delta solo consulta los productos modificados).
    final extraPdts = [
      for (final x in aListaDeMapas(ubicacion['detal']))
        if (aTexto(x['k']).isNotEmpty && aTexto(x['k']) != pdt) aTexto(x['k']),
    ];
    final extraPmts = [
      for (final x in aListaDeMapas(ubicacion['mayor']))
        if (aTexto(x['k']).isNotEmpty && aTexto(x['k']) != pmt) aTexto(x['k']),
    ];
    final pasadasExtra = (!esDeltaEfectivo || idsTocadosDelta.isNotEmpty)
        ? min(3, max(extraPdts.length, extraPmts.length))
        : 0;
    for (var i = 0; i < pasadasExtra; i++) {
      if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
      final pD = i < extraPdts.length ? extraPdts[i] : pdt;
      final pM = i < extraPmts.length ? extraPmts[i] : pmt;
      if (pD == pdt && pM == pmt) continue;
      avisar('precios', i + 1, pasadasExtra, 'Guardando listas de precios adicionales…', nombreAlmacen);
      try {
        var pg = 1;
        var ult = 1;
        do {
          if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
          final rp = await api.get('/catalogo/productos', query: {
            'location_id': '$locReal',
            if (pD.isNotEmpty) 'price_detal_type': pD,
            if (pM.isNotEmpty) 'price_mayor_type': pM,
            'stock_filter': '',
            'per_page': '500',
            'page': '$pg',
            if (esDeltaEfectivo && candidatoDeltaDesde != null) 'updated_since': candidatoDeltaDesde,
          });
          ult = max(1, aInt(rp['last_page']));
          for (final row in aListaDeMapas(rp['data'])) {
            final dest = porId[aInt(row['id'])];
            if (dest == null) continue;
            if (pD.isNotEmpty) {
              final md = aMapa(dest['_precios_detal']);
              md[pD] = row['price_detal'];
              dest['_precios_detal'] = md;
            }
            if (pM.isNotEmpty) {
              final mm = aMapa(dest['_precios_mayor']);
              mm[pM] = row['price_mayor'];
              dest['_precios_mayor'] = mm;
            }
          }
          pg++;
        } while (pg <= ult);
      } on DescargaCatalogoCancelada {
        rethrow;
      } catch (_) {
        // Si falla una lista extra, conservamos las principales.
      }
    }

    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
    avisar('guardando', 1, 1, 'Guardando catálogo en el teléfono…', nombreAlmacen);

    final ahoraIso = DateTime.now().toIso8601String();
    final tsEfectivo = servidorTsNuevo.isNotEmpty ? servidorTsNuevo : ahoraIso;
    final datos = DatosAlmacenOffline(
      version: _versionFormato,
      guardadoEn: ahoraIso,
      locationId: locReal,
      locationName: nombreAlmacen,
      priceDetalType: pdt,
      priceMayorType: pmt,
      labelDetal: labelDetal,
      labelMayor: labelMayor,
      inicio: inicio,
      productos: productos,
      servidorTs: tsEfectivo,
    );

    final archivoLoc = await _archivoAlmacen(usuarioId, locReal);
    final tmpLoc = File('${archivoLoc.path}.parcial');
    await tmpLoc.writeAsString(jsonEncode(datos.toJson()), flush: true);
    if (await archivoLoc.exists()) await archivoLoc.delete();
    await tmpLoc.rename(archivoLoc.path);
    _guardarEnRam(usuarioId, datos);

    final bytesDatos = await archivoLoc.length();
    final urlsUnicas = <String>{};
    for (final p in productos) {
      final u = aTexto(p['image_url']).trim();
      if (esUrlFotoValida(u)) urlsUnicas.add(u);
    }

    var fotosListas = 0;
    for (final u in urlsUnicas) {
      if (_fotosExistentes.contains(_nombreArchivoFoto(u))) fotosListas++;
    }

    var resumen = ResumenAlmacenOffline(
      locationId: locReal,
      nombre: nombreAlmacen,
      guardadoEn: ahoraIso,
      totalProductos: productos.length,
      totalFotos: fotosListas,
      bytesDatos: bytesDatos,
      priceDetalType: pdt,
      priceMayorType: pmt,
      labelDetal: labelDetal,
      labelMayor: labelMayor,
      servidorTs: tsEfectivo,
    );
    final indice = await listarResumenes(usuarioId);
    indice[locReal] = resumen;
    await _guardarIndice(usuarioId, indice);

    // Descarga opcional de fotos de productos (no aborta el catálogo guardado si se corta o cancela).
    var fotosCortadasPorRed = false;
    if (incluirFotos && urlsUnicas.isNotEmpty) {
      final fotosDir = await _asegurarCarpetaFotos();
      final pendientes = <String>[];
      var yaEnDisco = 0;
      for (final u in urlsUnicas) {
        if (_fotosExistentes.contains(_nombreArchivoFoto(u))) {
          yaEnDisco++;
        } else {
          pendientes.add(u);
        }
      }
      var procesadas = yaEnDisco;
      var guardadas = yaEnDisco;
      avisar('fotos', procesadas, urlsUnicas.length, 'Descargando fotos para usar sin señal…', nombreAlmacen);

      if (pendientes.isNotEmpty) {
        var cursor = 0;
        final workers = min(max(1, maxFotosConcurrentes), pendientes.length);
        Future<void> trabajar() async {
          while (true) {
            if (cancelador?.cancelado == true || fotosCortadasPorRed) return;
            if (cursor >= pendientes.length) return;
            final url = pendientes[cursor++];
            final nombre = _nombreArchivoFoto(url);
            final destino = File('${fotosDir.path}/$nombre');
            try {
              if (!_fotosExistentes.contains(nombre) && !await destino.exists()) {
                final completa = url.startsWith('http') ? url : urlDelSitio(url);
                await api.descargar(completa, destino);
              }
              if (await destino.exists()) {
                _fotosExistentes.add(nombre);
                guardadas++;
              }
            } on ApiError catch (e) {
              if (e.sinRed) {
                fotosCortadasPorRed = true;
              }
            } catch (_) {
              // Ignorar 404/errores puntuales de una foto para continuar con el resto.
            } finally {
              procesadas++;
              avisar('fotos', min(procesadas, urlsUnicas.length), urlsUnicas.length, 'Descargando fotos…', nombreAlmacen);
            }
          }
        }

        await Future.wait([for (var i = 0; i < workers; i++) trabajar()]);
      }

      resumen = ResumenAlmacenOffline(
        locationId: locReal,
        nombre: nombreAlmacen,
        guardadoEn: ahoraIso,
        totalProductos: productos.length,
        totalFotos: guardadas,
        bytesDatos: bytesDatos,
        priceDetalType: pdt,
        priceMayorType: pmt,
        labelDetal: labelDetal,
        labelMayor: labelMayor,
        fotosCortadasPorRed: fotosCortadasPorRed || cancelador?.cancelado == true,
        servidorTs: tsEfectivo,
      );
      indice[locReal] = resumen;
      await _guardarIndice(usuarioId, indice);
    }

    return resumen;
  }

  /// Descarga los [locationIds] indicados en lotes concurrentes acotados (`maxAlmacenesConcurrentes`, por defecto 2
  /// para mantener siempre el consumo por debajo de `_maxAlmacenesRam = 3`).
  Future<List<ResumenAlmacenOffline>> descargarTodos(
    Api api, {
    required int usuarioId,
    required List<int> locationIds,
    bool incluirFotos = true,
    int maxFotosConcurrentes = 6,
    int maxAlmacenesConcurrentes = 2,
    void Function(ProgresoDescargaCatalogo)? alProgreso,
    CanceladorDescargaCatalogo? cancelador,
  }) async {
    final unicos = <int>[];
    for (final id in locationIds) {
      if (id > 0 && !unicos.contains(id)) unicos.add(id);
    }
    if (unicos.isEmpty) return const [];
    final resultadosPorId = <int, ResumenAlmacenOffline>{};
    final avancePorAlmacen = <int, double>{for (final id in unicos) id: 0.0};
    var almacenesTerminados = 0;
    var maxGlobal = 0.0;
    final conc = max(1, min(maxAlmacenesConcurrentes, unicos.length));
    for (var i = 0; i < unicos.length; i += conc) {
      if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
      final fin = min(i + conc, unicos.length);
      final lote = await Future.wait([
        for (var j = i; j < fin; j++)
          () async {
            final locId = unicos[j];
            final r = await descargarAlmacen(
              api,
              usuarioId: usuarioId,
              locationId: locId,
              incluirFotos: incluirFotos,
              maxFotosConcurrentes: maxFotosConcurrentes,
              alProgreso: alProgreso == null
                  ? null
                  : (p) {
                      final prev = avancePorAlmacen[locId] ?? 0.0;
                      final nuevo = p.progresoBarra;
                      if (nuevo > prev) avancePorAlmacen[locId] = nuevo;
                      final suma = avancePorAlmacen.values.fold<double>(0.0, (a, b) => a + b);
                      final global = (suma / unicos.length).clamp(0.0, 1.0);
                      if (global > maxGlobal) maxGlobal = global;
                      alProgreso(ProgresoDescargaCatalogo(
                        fase: p.fase,
                        actual: p.actual,
                        total: p.total,
                        detalle: p.detalle,
                        almacenActual: min(unicos.length, almacenesTerminados + 1),
                        totalAlmacenes: unicos.length,
                        nombreAlmacen: p.nombreAlmacen,
                        avanceGlobal: maxGlobal,
                      ));
                    },
              cancelador: cancelador,
              almacenActual: j + 1,
              totalAlmacenes: unicos.length,
            );
            avancePorAlmacen[locId] = 1.0;
            almacenesTerminados++;
            if (alProgreso != null) {
              final suma = avancePorAlmacen.values.fold<double>(0.0, (a, b) => a + b);
              final global = (suma / unicos.length).clamp(0.0, 1.0);
              if (global > maxGlobal) maxGlobal = global;
              alProgreso(ProgresoDescargaCatalogo(
                fase: 'guardando',
                actual: almacenesTerminados,
                total: unicos.length,
                detalle: 'Almacén guardado ($almacenesTerminados/${unicos.length})',
                almacenActual: min(unicos.length, almacenesTerminados),
                totalAlmacenes: unicos.length,
                nombreAlmacen: r.nombre,
                avanceGlobal: maxGlobal,
              ));
            }
            return r;
          }(),
      ]);
      for (final r in lote) {
        resultadosPorId[r.locationId] = r;
      }
    }
    return [
      for (final id in unicos)
        if (resultadosPorId[id] != null) resultadosPorId[id]!,
      for (final e in resultadosPorId.entries)
        if (!unicos.contains(e.key)) e.value,
    ];
  }

  /// Descarga en un único pool deduplicado todas las fotos faltantes de los almacenes ya guardados en disco.
  /// Como varios almacenes comparten los mismos productos, evita releer y verificar las mismas imágenes N veces.
  Future<void> descargarFotosDeAlmacenes(
    Api api, {
    required int usuarioId,
    required List<int> locationIds,
    int maxConcurrentes = 6,
    void Function(ProgresoDescargaCatalogo)? alProgreso,
    CanceladorDescargaCatalogo? cancelador,
  }) async {
    await preparar();
    final unicos = <int>[];
    for (final id in locationIds) {
      if (id > 0 && !unicos.contains(id)) unicos.add(id);
    }
    if (unicos.isEmpty) return;

    final indice = await listarResumenes(usuarioId);
    final fotosDir = await _asegurarCarpetaFotos();

    final urlsPorAlmacen = <int, Set<String>>{};
    final urlsGlobales = <String>{};
    for (final locId in unicos) {
      if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
      final datos = await leerAlmacen(usuarioId, locId);
      final prev = indice[locId];
      if (datos == null || prev == null) continue;
      final setLoc = <String>{};
      for (final p in datos.productos) {
        final u = aTexto(p['image_url']).trim();
        if (esUrlFotoValida(u)) {
          setLoc.add(u);
          urlsGlobales.add(u);
        }
      }
      if (setLoc.isNotEmpty) urlsPorAlmacen[locId] = setLoc;
    }
    if (urlsGlobales.isEmpty) return;

    final pendientes = <String>[];
    for (final u in urlsGlobales) {
      if (!_fotosExistentes.contains(_nombreArchivoFoto(u))) {
        pendientes.add(u);
      }
    }

    var nuevasProcesadas = 0;
    var cortadasPorRed = false;
    final totalReportar = pendientes.isNotEmpty ? pendientes.length : urlsGlobales.length;

    void avisarFotos() {
      final act = pendientes.isNotEmpty ? min(nuevasProcesadas, pendientes.length) : urlsGlobales.length;
      final av = totalReportar > 0 ? (act / totalReportar).clamp(0.0, 1.0) : 1.0;
      alProgreso?.call(ProgresoDescargaCatalogo(
        fase: 'fotos',
        actual: act,
        total: totalReportar,
        detalle: 'Descargando fotos…',
        almacenActual: unicos.length,
        totalAlmacenes: unicos.length,
        nombreAlmacen: unicos.length == 1 ? (indice[unicos.first]?.nombre ?? 'catálogo') : 'catálogo',
        avanceGlobal: av,
      ));
    }

    avisarFotos();
    if (pendientes.isNotEmpty) {
      var cursor = 0;
      final workers = min(max(1, maxConcurrentes), pendientes.length);
      Future<void> trabajar() async {
        while (true) {
          if (cancelador?.cancelado == true || cortadasPorRed) return;
          if (cursor >= pendientes.length) return;
          final url = pendientes[cursor++];
          final nombre = _nombreArchivoFoto(url);
          final destino = File('${fotosDir.path}/$nombre');
          try {
            if (!_fotosExistentes.contains(nombre) && !await destino.exists()) {
              final completa = url.startsWith('http') ? url : urlDelSitio(url);
              await api.descargar(completa, destino);
            }
            if (await destino.exists()) {
              _fotosExistentes.add(nombre);
            }
          } on ApiError catch (e) {
            if (e.sinRed) cortadasPorRed = true;
          } catch (_) {
            // Ignorar 404/errores puntuales de una imagen para seguir con el resto.
          } finally {
            nuevasProcesadas++;
            avisarFotos();
          }
        }
      }

      await Future.wait([for (var w = 0; w < workers; w++) trabajar()]);
    }

    var cambioIndice = false;
    for (final entry in urlsPorAlmacen.entries) {
      final locId = entry.key;
      final prev = indice[locId];
      if (prev == null) continue;
      var guardadasLoc = 0;
      for (final u in entry.value) {
        if (_fotosExistentes.contains(_nombreArchivoFoto(u))) guardadasLoc++;
      }
      indice[locId] = ResumenAlmacenOffline(
        locationId: prev.locationId,
        nombre: prev.nombre,
        guardadoEn: prev.guardadoEn,
        totalProductos: prev.totalProductos,
        totalFotos: guardadasLoc,
        bytesDatos: prev.bytesDatos,
        priceDetalType: prev.priceDetalType,
        priceMayorType: prev.priceMayorType,
        labelDetal: prev.labelDetal,
        labelMayor: prev.labelMayor,
        fotosCortadasPorRed: cortadasPorRed || cancelador?.cancelado == true,
        servidorTs: prev.servidorTs,
      );
      cambioIndice = true;
    }
    if (cambioIndice) await _guardarIndice(usuarioId, indice);
    if (cancelador?.cancelado == true) throw const DescargaCatalogoCancelada();
  }

  /// Borra el catálogo descargado de un almacén puntual (las fotos compartidas solo se limpian al borrar todo).
  Future<void> borrarAlmacen(int usuarioId, int locationId) async {
    _cacheRam.remove(_claveRam(usuarioId, locationId));
    _ordenRam.remove(_claveRam(usuarioId, locationId));
    final f = await _archivoAlmacen(usuarioId, locationId);
    if (await f.exists()) await f.delete();
    final indice = await listarResumenes(usuarioId);
    if (indice.remove(locationId) != null) {
      await _guardarIndice(usuarioId, indice);
    }
  }

  /// Borra todos los catálogos descargados y miniaturas de fotos del usuario o de toda la app.
  Future<void> borrarTodo({int? usuarioId}) async {
    try {
      if (usuarioId == null) {
        _cacheRam.clear();
        _ordenRam.clear();
        _indicesRam.clear();
        _fotosExistentes.clear();
        final base = await _asegurarBase();
        if (await base.exists()) {
          await for (final e in base.list(followLinks: false)) {
            try {
              await e.delete(recursive: true);
            } catch (_) {}
          }
        }
        await _asegurarCarpetaFotos();
        return;
      }
      final res = await listarResumenes(usuarioId);
      for (final locId in res.keys.toList()) {
        await borrarAlmacen(usuarioId, locId);
      }
      final idx = await _archivoIndice(usuarioId);
      if (await idx.exists()) await idx.delete();
    } catch (_) {
      // En pruebas sin MockPathProvider o carpetaDePrueba configurada.
    }
  }

  /// Consulta paginada 100 % local reproduciendo `/catalogo/productos`.
  /// Devuelve `null` si el almacén principal no ha sido descargado todavía.
  Future<Map<String, dynamic>?> consultarLocal({
    required int usuarioId,
    required int locationId,
    List<int> extras = const [],
    String? priceDetalType,
    String? priceMayorType,
    String vista = 'ambos',
    String modo = 'productos',
    String search = '',
    bool conStock = true,
    bool promo = false,
    int? categoria,
    List<int> categorias = const [],
    String referencia = '',
    String marca = '',
    List<String> marcas = const [],
    FiltroVehiculo fv = FiltroVehiculo.vacio,
    int page = 1,
    int perPage = _tamPagina,
  }) async {
    final cats = <int>[
      ...categorias,
      if (categoria != null && !categorias.contains(categoria)) categoria,
    ];
    final mrs = <String>[
      ...marcas,
      if (marca.isNotEmpty && !marcas.contains(marca)) marca,
    ];
    final res = await _ejecutarConsultaLocal(
      usuarioId: usuarioId,
      locationId: locationId,
      extras: extras,
      priceDetalType: priceDetalType,
      priceMayorType: priceMayorType,
      vista: vista,
      modo: modo,
      search: search,
      conStock: conStock,
      promo: promo,
      categorias: cats,
      referencia: referencia,
      marcas: mrs,
      fv: fv,
      page: page,
      perPage: perPage,
    );
    return res;
  }

  /// Devuelve hasta [maxItems] productos filtrados localmente para generar PDF sin red.
  Future<({List<Map<String, dynamic>> items, int total, String locationName, String labelDetal, String labelMayor, String guardadoEn})?>
      consultarTodosParaPdf({
    required int usuarioId,
    required int locationId,
    List<int> extras = const [],
    String? priceDetalType,
    String? priceMayorType,
    String vista = 'ambos',
    String modo = 'productos',
    String search = '',
    bool conStock = true,
    bool promo = false,
    int? categoria,
    List<int> categorias = const [],
    String referencia = '',
    String marca = '',
    List<String> marcas = const [],
    FiltroVehiculo fv = FiltroVehiculo.vacio,
    int maxItems = 500,
  }) async {
    final cats = <int>[
      ...categorias,
      if (categoria != null && !categorias.contains(categoria)) categoria,
    ];
    final mrs = <String>[
      ...marcas,
      if (marca.isNotEmpty && !marcas.contains(marca)) marca,
    ];
    final r = await _ejecutarConsultaLocal(
      usuarioId: usuarioId,
      locationId: locationId,
      extras: extras,
      priceDetalType: priceDetalType,
      priceMayorType: priceMayorType,
      vista: vista,
      modo: modo,
      search: search,
      conStock: conStock,
      promo: promo,
      categorias: cats,
      referencia: referencia,
      marcas: mrs,
      fv: fv,
      page: 1,
      perPage: maxItems,
    );
    if (r == null) return null;
    return (
      items: aListaDeMapas(r['data']),
      total: aInt(r['total']),
      locationName: aTexto(r['location_name']),
      labelDetal: aTexto(r['label_detal']),
      labelMayor: aTexto(r['label_mayor']),
      guardadoEn: aTexto(r['_offline_en']),
    );
  }

  Future<Map<String, dynamic>?> _ejecutarConsultaLocal({
    required int usuarioId,
    required int locationId,
    required List<int> extras,
    required String? priceDetalType,
    required String? priceMayorType,
    required String vista,
    required String modo,
    required String search,
    required bool conStock,
    required bool promo,
    required List<int> categorias,
    required String referencia,
    required List<String> marcas,
    required FiltroVehiculo fv,
    required int page,
    required int perPage,
  }) async {
    final principal = await leerAlmacen(usuarioId, locationId);
    if (principal == null) return null;

    final pdt = (priceDetalType ?? principal.priceDetalType).trim();
    final pmt = (priceMayorType ?? principal.priceMayorType).trim();

    // Resolver etiquetas de los tipos de precio activos.
    final ubicacionesInicio = aListaDeMapas(principal.inicio['ubicaciones']);
    final ubicPrincipal = ubicacionesInicio.where((u) => aInt(u['id']) == locationId).firstOrNull ?? const <String, dynamic>{};
    final labelDetal = _etiquetaPrecio(ubicPrincipal['detal'], pdt, fallback: principal.labelDetal);
    final labelMayor = _etiquetaPrecio(ubicPrincipal['mayor'], pmt, fallback: principal.labelMayor);

    // Unir almacén principal + almacenes extra descargados en el mismo orden.
    final almacenes = <DatosAlmacenOffline>[principal];
    for (final extId in extras) {
      if (extId == locationId || almacenes.any((a) => a.locationId == extId)) continue;
      final extra = await leerAlmacen(usuarioId, extId);
      if (extra != null) almacenes.add(extra);
    }

    final baseListaCruda = almacenes.length == 1
        ? _proyectarListaSimple(principal, pdt: pdt, pmt: pmt)
        : _unirAlmacenes(almacenes, pdt: pdt, pmt: pmt);

    // Descuenta en vivo las unidades reservadas en pedidos/solicitudes en cola offline (`ColaPedidosOffline`) de estos almacenes.
    final reservadoPorVariacion = <int, double>{};
    final provResv = proveedorStockReservado;
    if (provResv != null && usuarioId > 0) {
      for (final alm in almacenes) {
        try {
          final mapaLoc = await provResv(usuarioId, alm.locationId);
          for (final entry in mapaLoc.entries) {
            if (entry.value > 0) {
              reservadoPorVariacion[entry.key] = (reservadoPorVariacion[entry.key] ?? 0.0) + entry.value;
            }
          }
        } catch (_) {}
      }
    }

    final baseLista = reservadoPorVariacion.isEmpty
        ? baseListaCruda
        : [
            for (final item in baseListaCruda)
              () {
                final resv = reservadoPorVariacion[aInt(item['id'])] ?? 0.0;
                if (resv <= 0 || item['stock'] == null) return item;
                final stockOrig = aNum(item['stock']);
                final nuevoStock = max(0.0, ((stockOrig - resv) * 100).roundToDouble() / 100);
                return <String, dynamic>{
                  ...item,
                  'stock_original': stockOrig,
                  'reservado_cola': (resv * 100).roundToDouble() / 100,
                  'stock': nuevoStock,
                  'stock_texto': '${_fmtCantStock(nuevoStock)} (${_fmtCantStock(resv)} en cola)',
                };
              }(),
          ];

    final nombreLugar = almacenes.length == 1
        ? principal.locationName
        : (almacenes.length <= 3
            ? almacenes.map((a) => a.locationName).join(' + ')
            : '${almacenes.first.locationName} + ${almacenes.length - 1} más');

    // Resolver nombres de categorías, referencia y marcas desde /catalogo/inicio.
    final catInicio = aListaDeMapas(principal.inicio['categorias']);
    final nombresCategorias = <int, String>{
      for (final cid in categorias)
        cid: aTexto(catInicio.where((c) => aInt(c['id']) == cid).firstOrNull?['nombre']),
    };
    final refObj = referencia.isEmpty
        ? null
        : aListaDeMapas(principal.inicio['referencias']).where((r) => aTexto(r['id']) == referencia).firstOrNull;
    final marcasInicio = aListaDeMapas(principal.inicio['marcas']);
    final nombresMarcas = <String, String>{
      for (final mid in marcas)
        mid: mid == 'sin_marca' ? '' : aTexto(marcasInicio.where((m) => aTexto(m['id']) == mid).firstOrNull?['nombre']),
    };

    // Preparar parámetros de búsqueda textual.
    final parsedBusq = _parsearBusqueda(search);

    // Filtrar por modo, categorías, marcas, existencia, vehículo (sin tipo aún si modo=='filtros') y búsqueda.
    final candidatos = <({Map<String, dynamic> p, int rango, int boostAnio})>[];
    for (final p in baseLista) {
      if (modo == 'ficha') {
        if (aTexto(p['brochure_url']).trim().isEmpty && aTexto(p['brochure_file']).trim().isEmpty) continue;
      } else if (modo == 'filtros') {
        final esFiltro = aBool(p['_es_filtro']) ||
            aTexto(p['filtro_tipo']).isNotEmpty ||
            _listaStrings(p['sirve_para']).isNotEmpty ||
            _listaStrings(p['equivale_a']).isNotEmpty;
        if (!esFiltro) continue;
      }

      if (modo != 'filtros') {
        if (promo && aInt(p['es_promocion']) != 1 && !aBool(p['es_promocion'])) continue;
        if (referencia.isNotEmpty) {
          if (!_casaReferencia(p, referencia, refObj)) continue;
        } else if (categorias.isNotEmpty) {
          if (!categorias.any((cid) => _casaCategoria(p, cid, nombresCategorias[cid] ?? ''))) continue;
        }
        if (marcas.isNotEmpty) {
          if (!marcas.any((mid) => _casaMarca(p, mid, nombresMarcas[mid] ?? ''))) continue;
        }
      }

      if (conStock && aNum(p['stock']) <= 0) continue;

      if (fv.tieneVehiculoOReferencia && !_casaVehiculoOReferencia(p, fv)) continue;
      if (fv.uso.isNotEmpty) {
        final usoProd = aTexto(p['uso']).trim().toLowerCase();
        if (usoProd.isNotEmpty && usoProd != fv.uso.toLowerCase()) continue;
      }

      var rango = 0;
      var boostAnio = 0;
      if (parsedBusq.activa) {
        final ev = _evaluarBusqueda(p, parsedBusq);
        if (ev == null) continue;
        rango = ev.rango;
        boostAnio = ev.boostAnio;
      }
      candidatos.add((p: p, rango: rango, boostAnio: boostAnio));
    }

    // Calcular conteo por tipo de filtro antes de aplicar fv.tipos.
    final conteoTipos = <String, int>{for (final t in _tiposFiltro) t: 0};
    if (modo == 'filtros') {
      for (final c in candidatos) {
        final t = aTexto(c.p['filtro_tipo']).trim().toLowerCase();
        if (conteoTipos.containsKey(t)) {
          conteoTipos[t] = (conteoTipos[t] ?? 0) + 1;
        }
      }
    }

    // Aplicar filtro de tipos (en modo 'filtros' o si viene en FiltroVehiculo).
    final filtrados = fv.tipos.isEmpty
        ? candidatos
        : [
            for (final c in candidatos)
              if (fv.tipos.contains(aTexto(c.p['filtro_tipo']).trim().toLowerCase())) c,
          ];

    // Ordenar (por relevancia si hay búsqueda, o por marca + nombre + id como CatalogoUbicacionUtil::ordenar).
    filtrados.sort((a, b) {
      if (parsedBusq.activa) {
        final r = a.rango.compareTo(b.rango);
        if (r != 0) return r;
        final ba = a.boostAnio.compareTo(b.boostAnio);
        if (ba != 0) return ba;
      } else {
        final ma = normalNombre(aTexto(a.p['brand_name']));
        final mb = normalNombre(aTexto(b.p['brand_name']));
        final cm = ma.compareTo(mb);
        if (cm != 0) return cm;
      }
      final na = normalNombre(aTexto(a.p['product_name']));
      final nb = normalNombre(aTexto(b.p['product_name']));
      final cn = na.compareTo(nb);
      if (cn != 0) return cn;
      return aInt(a.p['id']).compareTo(aInt(b.p['id']));
    });

    final total = filtrados.length;
    final pSize = perPage <= 0 ? _tamPagina : perPage;
    final lastPage = max(1, (total + pSize - 1) ~/ pSize);
    final pagActual = page < 1 ? 1 : (page > lastPage ? lastPage : page);
    final inicioIdx = (pagActual - 1) * pSize;
    final finIdx = min(total, inicioIdx + pSize);
    final paginaItems = inicioIdx >= total ? <Map<String, dynamic>>[] : [for (var i = inicioIdx; i < finIdx; i++) filtrados[i].p];

    final motores = (modo == 'filtros' && fv.marca.isNotEmpty && fv.modelo.isNotEmpty)
        ? await motoresLocales(usuarioId: usuarioId, locationId: locationId, marca: fv.marca, modelo: fv.modelo)
        : const <String>[];

    return {
      'data': paginaItems,
      'current_page': pagActual,
      'last_page': lastPage,
      'total': total,
      'location_id': locationId,
      'location_name': nombreLugar,
      if (extras.isNotEmpty) 'location_ids': [locationId, ...extras],
      'price_detal_type': pdt,
      'price_mayor_type': pmt,
      'label_detal': labelDetal,
      'label_mayor': labelMayor,
      if (modo == 'filtros' && pagActual == 1) 'tipos': conteoTipos,
      if (modo == 'filtros') 'motores': motores,
      '_offline': true,
      '_offline_en': principal.guardadoEn,
    };
  }

  List<Map<String, dynamic>> _proyectarListaSimple(DatosAlmacenOffline a, {required String pdt, required String pmt}) {
    final out = <Map<String, dynamic>>[];
    for (final orig in a.productos) {
      out.add(_aplicarPreciosSeleccionados(orig, pdt: pdt, pmt: pmt));
    }
    return out;
  }

  List<Map<String, dynamic>> _unirAlmacenes(List<DatosAlmacenOffline> almacenes, {required String pdt, required String pmt}) {
    final orden = <int>[];
    final unidos = <int, Map<String, dynamic>>{};
    final stocksPorProd = <int, List<Map<String, dynamic>>>{};

    for (final alm in almacenes) {
      for (final orig in alm.productos) {
        final id = aInt(orig['id']);
        if (id <= 0) continue;
        final stockAlm = aNum(orig['stock']);
        final cajaUnits = aNum(orig['caja_units']);
        if (!unidos.containsKey(id)) {
          orden.add(id);
          unidos[id] = _aplicarPreciosSeleccionados(orig, pdt: pdt, pmt: pmt);
          stocksPorProd[id] = [];
        }
        stocksPorProd[id]!.add({
          'almacen': alm.locationName,
          'stock': stockAlm,
          'caja_units': cajaUnits > 1 ? cajaUnits : 1,
        });
      }
    }

    final dos = almacenes.length == 2;
    return [
      for (final id in orden)
        () {
          final item = unidos[id]!;
          final todos = stocksPorProd[id]!;
          var suma = 0.0;
          for (final s in todos) {
            suma += aNum(s['stock']);
          }
          final visibles = dos ? todos : todos.where((s) => aNum(s['stock']) > 0).toList();
          item['stock'] = suma;
          item['stocks'] = visibles;
          item['stock_detalle'] = visibles.map((s) {
            final n = aNum(s['stock']);
            final nTxt = n == n.roundToDouble() ? '${n.toInt()}' : n.toStringAsFixed(2);
            final unidad = aNum(s['caja_units']) > 1 ? (n == 1 ? ' caja' : ' cajas') : '';
            return '${s['almacen']}: $nTxt$unidad';
          }).join(' · ');
          return item;
        }(),
    ];
  }

  Map<String, dynamic> _aplicarPreciosSeleccionados(Map<String, dynamic> orig, {required String pdt, required String pmt}) {
    final copia = Map<String, dynamic>.from(orig);
    if (pdt.isEmpty) {
      copia['price_detal'] = null;
    } else {
      final md = orig['_precios_detal'];
      if (md is Map && md.containsKey(pdt)) {
        copia['price_detal'] = md[pdt];
      }
    }
    if (pmt.isEmpty) {
      copia['price_mayor'] = null;
    } else {
      final mm = orig['_precios_mayor'];
      if (mm is Map && mm.containsKey(pmt)) {
        copia['price_mayor'] = mm[pmt];
      }
    }
    return copia;
  }

  /// Extrae los motores disponibles para `(marca, modelo)` desde las aplicaciones locales.
  Future<List<String>> motoresLocales({
    required int usuarioId,
    required int locationId,
    required String marca,
    required String modelo,
  }) async {
    if (marca.trim().isEmpty || modelo.trim().isEmpty) return const [];
    final datos = await leerAlmacen(usuarioId, locationId);
    if (datos == null) return const [];
    final mNorm = normalNombre(marca);
    final modNorm = normalNombre(modelo);
    final encontrados = <String, String>{};
    final patronMotor = RegExp(r'\b(\d+(?:\.\d+)?\s*l(?:ts?)?|v\d+|\d+\.\d+)\b', caseSensitive: false);

    for (final p in datos.productos) {
      for (final entrada in _listaStrings(p['sirve_para'])) {
        final sinAnios = _quitarAniosDeEntrada(entrada);
        final vNorm = normalNombre(sinAnios);
        if (!vNorm.contains(mNorm) || !vNorm.contains(modNorm)) continue;
        // Intentar extraer lo que va después de marca y modelo.
        var resto = sinAnios;
        resto = resto.replaceFirst(RegExp(RegExp.escape(marca.trim()), caseSensitive: false), ' ');
        resto = resto.replaceFirst(RegExp(RegExp.escape(modelo.trim()), caseSensitive: false), ' ');
        resto = resto.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (resto.isEmpty) {
          final m = patronMotor.firstMatch(sinAnios);
          if (m != null) resto = m.group(1)!.trim();
        }
        if (resto.isNotEmpty) {
          encontrados.putIfAbsent(normalNombre(resto), () => resto);
        }
      }
    }
    final lista = encontrados.values.toList()..sort();
    return lista;
  }

  /// Sugerencias de autocompletado offline cuando el usuario escribe en modo «Por vehículo».
  Future<List<Map<String, dynamic>>> sugerenciasLocales({
    required int usuarioId,
    required int locationId,
    required String query,
  }) async {
    final limpio = normalNombre(query);
    if (limpio.length < 2) return const [];
    final tokens = limpio.split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];

    final datos = await leerAlmacen(usuarioId, locationId);
    if (datos == null) return const [];

    final out = <Map<String, dynamic>>[];
    final vistos = <String>{};

    // 1. Marcas y modelos de /catalogo/inicio
    final vehiculos = parsearVehiculos(datos.inicio['vehiculos']);
    for (final entry in vehiculos.entries) {
      final marca = entry.key;
      for (final modelo in entry.value) {
        final label = '$marca $modelo';
        final ln = normalNombre(label);
        if (tokens.every(ln.contains) && vistos.add(ln)) {
          out.add({'label': label, 'sub': 'Vehículo', 'q': label});
          if (out.length >= 8) return out;
        }
      }
      final mn = normalNombre(marca);
      if (tokens.every(mn.contains) && vistos.add('m:$mn')) {
        out.add({'label': marca, 'sub': 'Marca', 'q': marca});
        if (out.length >= 8) return out;
      }
    }

    // 2. Equivalencias y códigos de filtros del almacén descargado
    for (final p in datos.productos) {
      for (final eq in _listaStrings(p['equivale_a'])) {
        final en = normalNombre(eq);
        if (tokens.every(en.contains) && vistos.add('eq:$en')) {
          out.add({'label': eq, 'sub': aTexto(p['sub_sku']), 'q': eq});
          if (out.length >= 8) return out;
        }
      }
    }
    return out;
  }

  // ── Cola de publicaciones de fichas de catálogo en el chat ──────────────────

  static String _claveCola(int uid) => 'u${uid}_cola_catalogo';

  Future<List<Map<String, dynamic>>> leerColaPublicaciones(AlmacenLocal? local, int usuarioId) async {
    if (local == null) return const [];
    final crudo = await local.leer(_claveCola(usuarioId));
    if (crudo == null || crudo.isEmpty) {
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = 0;
      return const [];
    }
    try {
      final dec = jsonDecode(crudo);
      final lista = aListaDeMapas(dec);
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = lista.length;
      return lista;
    } catch (_) {
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = 0;
      return const [];
    }
  }

  Future<void> encolarPublicacion(
    AlmacenLocal? local,
    int usuarioId, {
    required Map<String, String> cuerpo,
    required String resumen,
  }) async {
    if (local == null) return;
    puedeHaberPublicacionesPendientes = true;
    final lista = List<Map<String, dynamic>>.from(await leerColaPublicaciones(local, usuarioId));
    lista.add({
      'id': nuevoUuid(),
      'creado_en': DateTime.now().toIso8601String(),
      'resumen': resumen,
      'cuerpo': cuerpo,
    });
    await local.guardar(_claveCola(usuarioId), jsonEncode(lista));
    if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = lista.length;
    cambiosPublicaciones.value++;
  }

  Future<void> descartarPublicacion(AlmacenLocal? local, int usuarioId, String id) async {
    if (local == null || usuarioId <= 0 || id.isEmpty) return;
    final lista = List<Map<String, dynamic>>.from(await leerColaPublicaciones(local, usuarioId));
    lista.removeWhere((x) => aTexto(x['id']) == id);
    _publicacionesPorUsuario[usuarioId] = lista.length;
    if (lista.isEmpty) {
      puedeHaberPublicacionesPendientes = _publicacionesPorUsuario.values.any((c) => c > 0);
      if (local is AlmacenEnArchivos) {
        await local.borrar(_claveCola(usuarioId));
      } else if (local is AlmacenEnMemoria) {
        await local.borrar(_claveCola(usuarioId));
      } else {
        await local.guardar(_claveCola(usuarioId), '[]');
      }
    } else {
      await local.guardar(_claveCola(usuarioId), jsonEncode(lista));
    }
    cambiosPublicaciones.value++;
  }

  /// Envía al servidor las publicaciones de catálogo guardadas sin conexión.
  Future<int> vaciarPublicaciones(Api api, AlmacenLocal? local, int usuarioId) async {
    if (local == null) return 0;
    final lista = await leerColaPublicaciones(local, usuarioId);
    if (lista.isEmpty) {
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = 0;
      puedeHaberPublicacionesPendientes = _publicacionesPorUsuario.values.any((c) => c > 0);
      return 0;
    }

    final restantes = <Map<String, dynamic>>[];
    var publicados = 0;
    var cortadoPorRed = false;

    for (final item in lista) {
      if (cortadoPorRed) {
        restantes.add(item);
        continue;
      }
      final crudo = aMapa(item['cuerpo']);
      final campos = <String, String>{
        for (final e in crudo.entries) e.key: aTexto(e.value),
      };
      try {
        await api.post('/ajax/catalogo_publicar', campos);
        publicados++;
      } on ApiError catch (e) {
        if (e.sinRed || e.status >= 500 || e.status == 429) {
          cortadoPorRed = true;
          restantes.add(item);
        }
        // Rechazo definitivo (403/422): se retira de la cola para no atascar el resto.
      } catch (_) {
        restantes.add(item);
      }
    }

    if (restantes.isEmpty) {
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = 0;
      puedeHaberPublicacionesPendientes = _publicacionesPorUsuario.values.any((c) => c > 0);
      if (local is AlmacenEnArchivos) {
        await local.borrar(_claveCola(usuarioId));
      } else if (local is AlmacenEnMemoria) {
        await local.borrar(_claveCola(usuarioId));
      } else {
        await local.guardar(_claveCola(usuarioId), '[]');
      }
    } else {
      if (usuarioId > 0) _publicacionesPorUsuario[usuarioId] = restantes.length;
      await local.guardar(_claveCola(usuarioId), jsonEncode(restantes));
    }
    if (publicados > 0 || restantes.length != lista.length) {
      cambiosPublicaciones.value++;
    }
    return publicados;
  }

  // ── Reglas locales de filtrado y búsqueda ──────────────────────────────────

  static String _etiquetaPrecio(dynamic lista, String clave, {String fallback = ''}) {
    if (clave.isEmpty) return '';
    for (final item in aListaDeMapas(lista)) {
      if (aTexto(item['k']) == clave) {
        final lbl = aTexto(item['label']).trim();
        if (lbl.isNotEmpty) return lbl;
      }
    }
    return fallback.isNotEmpty ? fallback : clave.toUpperCase();
  }

  static bool _casaCategoria(Map<String, dynamic> p, int categoriaId, String nombreCategoria) {
    final cid = p['category_id'];
    if (cid != null && aInt(cid) > 0) {
      return aInt(cid) == categoriaId;
    }
    if (nombreCategoria.isEmpty) return false;
    return normalNombre(aTexto(p['category_name'])) == normalNombre(nombreCategoria);
  }

  static bool _casaReferencia(Map<String, dynamic> p, String refId, Map<String, dynamic>? refObj) {
    final scid = aTexto(p['sub_category_id']);
    final cid = aTexto(p['category_id']);
    if (scid.isNotEmpty || cid.isNotEmpty) {
      return scid == refId || cid == refId;
    }
    if (refObj == null) return false;
    final refNom = _soloAlfanum(aTexto(refObj['nombre']));
    final detalle = normalNombre(aTexto(refObj['detalle']));
    if (detalle.isNotEmpty && normalNombre(aTexto(p['category_name'])) != detalle) {
      return false;
    }
    if (refNom.isEmpty) return false;
    final texto = _soloAlfanum('${aTexto(p['product_name'])} ${aTexto(p['variation_name'])} ${aTexto(p['sub_sku'])}');
    return texto.contains(refNom);
  }

  static bool _casaMarca(Map<String, dynamic> p, String marcaId, String nombreMarca) {
    if (marcaId == 'sin_marca') {
      return aTexto(p['brand_name']).trim().isEmpty;
    }
    final bid = aTexto(p['brand_id']);
    if (bid.isNotEmpty) return bid == marcaId;
    if (nombreMarca.isEmpty) return false;
    return normalNombre(aTexto(p['brand_name'])) == normalNombre(nombreMarca);
  }

  static final RegExp _reRangoAnios = RegExp(r'\s*\((\d{4})?[–-](\d{4})?\)\s*$');

  static String _quitarAniosDeEntrada(String s) => s.replaceFirst(_reRangoAnios, '').trim();

  static ({int? desde, int? hasta, String texto}) _parsearAplicacion(String entrada) {
    final m = _reRangoAnios.firstMatch(entrada);
    if (m == null) return (desde: null, hasta: null, texto: entrada.trim());
    final d = m.group(1) == null ? null : int.tryParse(m.group(1)!);
    final h = m.group(2) == null ? null : int.tryParse(m.group(2)!);
    return (desde: d, hasta: h, texto: entrada.substring(0, m.start).trim());
  }

  static bool _contieneVehiculo(String textoVehiculo, String termino) {
    final t = _soloAlfanum(termino);
    if (t.isEmpty) return true;
    final tvNorm = normalNombre(textoVehiculo);
    final termNorm = normalNombre(termino);
    if (tvNorm.contains(termNorm)) return true;
    return _soloAlfanum(textoVehiculo).contains(t);
  }

  static bool _casaVehiculoOReferencia(Map<String, dynamic> p, FiltroVehiculo fv) {
    final refCompacta = _soloAlfanum(fv.referenciaValida);
    if (refCompacta.isNotEmpty) {
      final eqs = _listaStrings(p['equivale_a']);
      final sku = _soloAlfanum(aTexto(p['sub_sku']));
      final enEq = sku.contains(refCompacta) || eqs.any((e) => _soloAlfanum(e).contains(refCompacta));
      if (!enEq) return false;
      if (!fv.tieneVehiculo) return true;
    }

    final apps = _listaStrings(p['sirve_para']);
    if (apps.isEmpty) return false;
    final anioPed = int.tryParse(fv.anio.trim());

    for (final entrada in apps) {
      final app = _parsearAplicacion(entrada);
      if (fv.marca.isNotEmpty && !_contieneVehiculo(app.texto, fv.marca)) continue;
      if (fv.modelo.isNotEmpty && !_contieneVehiculo(app.texto, fv.modelo)) continue;
      if (fv.motor.isNotEmpty && !_contieneVehiculo(app.texto, fv.motor)) continue;
      if (anioPed != null) {
        if (app.desde == null && app.hasta == null) continue;
        if (app.desde != null && anioPed < app.desde!) continue;
        if (app.hasta != null && anioPed > app.hasta!) continue;
      }
      return true;
    }
    return false;
  }

  static _ConsultaBusqueda _parsearBusqueda(String texto) {
    var recorte = texto.trim();
    if (recorte.length > _maxLetrasBusqueda) recorte = recorte.substring(0, _maxLetrasBusqueda);
    if (recorte.isEmpty) return const _ConsultaBusqueda.vacia();
    final crudas = recorte.split(RegExp(r'\s+')).map(_soloAlfanum).where((w) => w.isNotEmpty).take(_maxPalabrasBusqueda).toList();
    if (crudas.isEmpty) return const _ConsultaBusqueda.vacia();

    final anios = <int>[];
    final sinAnios = <String>[];
    final reAnio = RegExp(r'^\d{4}$');
    for (final w in crudas) {
      final n = reAnio.hasMatch(w) ? int.tryParse(w) : null;
      if (n != null && n >= _primerAnioBusqueda && n <= _ultimoAnioBusqueda) {
        anios.add(n);
      } else {
        sinAnios.add(w);
      }
    }
    final palabras = sinAnios.isNotEmpty ? sinAnios : crudas;
    final aniosAcompanantes = sinAnios.isNotEmpty ? anios : const <int>[];
    final junto = palabras.join();
    RegExp? reHueco;
    if (junto.length >= 2) {
      final patron = junto.split('').map(RegExp.escape).join(r'[^|]{0,1}');
      reHueco = RegExp(patron);
    }
    return _ConsultaBusqueda(
      activa: true,
      palabras: palabras,
      junto: junto,
      reHueco: reHueco,
      aniosAcompanantes: aniosAcompanantes,
    );
  }

  static ({int rango, int boostAnio})? _evaluarBusqueda(Map<String, dynamic> p, _ConsultaBusqueda q) {
    final nombre = _soloAlfanum('${aTexto(p['product_name'])} ${aTexto(p['variation_name'])}');
    final sku = _soloAlfanum(aTexto(p['sub_sku']));
    final marca = _soloAlfanum(aTexto(p['brand_name']));
    final col = '$nombre|$sku|$marca';
    final extrasTexto = <String>[
      for (final s in _listaStrings(p['sirve_para'])) _soloAlfanum(s),
      for (final e in _listaStrings(p['equivale_a'])) _soloAlfanum(e),
    ].where((s) => s.isNotEmpty).toList();

    bool contieneEnTodo(String needle) => col.contains(needle) || extrasTexto.any((t) => t.contains(needle));

    var rango = -1;
    if (contieneEnTodo(q.junto)) {
      rango = 0;
    } else if (q.palabras.length > 1 && q.palabras.every((w) => w.length >= 2) && q.palabras.every(contieneEnTodo)) {
      rango = 1;
    } else if (q.reHueco != null && q.reHueco!.hasMatch(col)) {
      rango = 2;
    } else if (q.junto.length >= 4 && _coincideConEdicionUno(q.junto, [nombre, sku, marca])) {
      rango = 3;
    }

    if (rango < 0) return null;

    var boostAnio = 0;
    if (q.aniosAcompanantes.isNotEmpty) {
      final apps = _listaStrings(p['sirve_para']);
      if (apps.isNotEmpty) {
        final cubre = apps.any((entrada) {
          final app = _parsearAplicacion(entrada);
          if (app.desde == null && app.hasta == null) return false;
          return q.aniosAcompanantes.any(
            (y) => (app.desde == null || y >= app.desde!) && (app.hasta == null || y <= app.hasta!),
          );
        });
        boostAnio = cubre ? 0 : 1;
      }
    }
    return (rango: rango, boostAnio: boostAnio);
  }

  /// Comprueba si [aguja] coincide permitiendo como máximo 1 error de sustitución, omisión o inserción.
  static bool _coincideConEdicionUno(String aguja, List<String> campos) {
    final lenA = aguja.length;
    for (final c in campos) {
      if (c.isEmpty) continue;
      if (c.contains(aguja)) return true;
      for (var dLen = -1; dLen <= 1; dLen++) {
        final win = lenA + dLen;
        if (win <= 0 || win > c.length) continue;
        for (var i = 0; i <= c.length - win; i++) {
          if (_edicionEsUno(aguja, c.substring(i, i + win))) return true;
        }
      }
    }
    return false;
  }

  static bool _edicionEsUno(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    var j = 0;
    var diffs = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
      } else {
        diffs++;
        if (diffs > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    if (i < a.length || j < b.length) diffs++;
    return diffs <= 1;
  }

  static String _soloAlfanum(String s) => normalNombre(s).replaceAll(RegExp(r'[^a-z0-9]+'), '');

  static List<String> _listaStrings(dynamic v) =>
      v is List ? [for (final x in v) if (aTexto(x).trim().isNotEmpty) aTexto(x).trim()] : const <String>[];

  static String _hashCorto(String texto) {
    final bytes = utf8.encode(texto);
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final b in bytes) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xFFFFFFFF;
      h2 = (h2 ^ (b + 0x51)) & 0xFFFFFFFF;
      h2 = (h2 * 0x85ebca6b) & 0xFFFFFFFF;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }
}

class _ConsultaBusqueda {
  const _ConsultaBusqueda({
    required this.activa,
    required this.palabras,
    required this.junto,
    required this.reHueco,
    required this.aniosAcompanantes,
  });

  const _ConsultaBusqueda.vacia()
      : activa = false,
        palabras = const [],
        junto = '',
        reHueco = null,
        aniosAcompanantes = const [];

  final bool activa;
  final List<String> palabras;
  final String junto;
  final RegExp? reHueco;
  final List<int> aniosAcompanantes;
}
