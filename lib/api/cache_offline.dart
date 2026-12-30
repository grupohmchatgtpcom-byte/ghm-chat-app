import 'dart:convert';

import '../modelos/util.dart';
import 'almacen_local.dart';

/// Si una respuesta vino de la caché offline del teléfono en vez del servidor.
bool esRespuestaOffline(Map<String, dynamic>? r) => r != null && r['_offline'] == true;

/// Si la ficha offline solo pudo reconstruirse desde el resumen de la burbuja del chat.
bool esSoloResumenOffline(Map<String, dynamic>? r) => r != null && r['_solo_resumen'] == true;

/// Cuándo se guardó en el teléfono la respuesta offline (ISO 8601), o cadena vacía.
String fechaRespuestaOffline(Map<String, dynamic>? r) => r != null && r['_offline_en'] is String ? r['_offline_en'] as String : '';

/// Caché de lectura offline para dashboards, catálogos y detalles de fichas.
///
/// Guarda automáticamente respuestas `GET` permitidas bajo la clave del usuario
/// activo (`u${usuarioId}_off_...`), controla un tope MRU en disco y sirve el
/// último dato guardado cuando `Api.get` falla por corte de red o anti-bots.
class CacheOffline {
  CacheOffline(this.local, {required this.usuarioId, this.maxEntradas = 1400});

  final AlmacenLocal local;
  final int Function() usuarioId;
  final int maxEntradas;

  AlmacenLocal get almacen => local;
  int get usuarioActual => usuarioId();

  static const int _maxCaracteresEntrada = 1500000;

  static const _rutasExcluidasExactas = <String>{
    '/arranque',
    '/version',
    '/tiempo-real',
    '/ajax/poll',
    '/ajax/conversaciones',
    '/ajax/mensajes',
    '/ajax/carpetas',
    '/ajax/comunidades',
    '/ajax/menciones',
    '/ajax/integraciones',
    '/mi-panel/conteos/reconocer',
  };

  static const _prefijosExcluidos = <String>[
    '/cuentas/',
    '/asistencia/terminal/',
    '/inventory-counts/',
  ];

  static const _accionesCobroPermitidas = <String>{
    'inicio',
    'clientes',
    'cliente',
    'tasas',
    'cartera_offline',
    'mis_cobros',
    'detalle',
    'estado',
    'factura',
    'factura_del_cobro',
  };

  static const _prefijosPermitidos = <String>[
    '/mi-panel/',
    '/tecno/',
    '/ajax/ficha_',
    '/avisos/hilos/',
    '/avisos/hilo/',
    '/caja-tienda/chat/',
    '/caja-tienda/mi-cierre/',
    '/caja-tienda/cierres/',
    '/cambios-negociacion/api/',
    '/cambios-negociacion/',
    '/cambios-retiro-entrega/',
    '/entregas-ghm/',
    '/devolucion-factura/',
    '/revision-gratis/',
    '/solicitudes-deuda/',
    '/olvido-marca/',
    '/cobro-cashea/',
    '/codigos-barras/',
    '/rutas/chat/',
    '/rutas/evaluar/',
    '/planificacion-diaria/',
    '/planificacion/chat/',
    '/catalogo/',
    '/checkin-diario/',
    '/checkin-vehiculos/',
    '/tareas',
    '/mi-panel',
  ];

  static const _rutasExactasPermitidas = <String>{
    '/ajax/pedido',
    '/ajax/cotizacion',
    '/ajax/visita',
    '/ajax/info_mensaje',
    '/ajax/conv_detalle',
    '/egresos/estados',
    '/notificaciones',
    '/celebraciones',
    '/cambios-retiro-entrega/mias',
  };

  /// Índice MRU en memoria por usuario: los elementos más recientes al final.
  final Map<int, List<String>> _indices = {};
  final Map<int, bool> _indicesCargados = {};
  final Map<int, Future<void>> _colaIndice = {};

  /// Decide si una petición `GET` puede guardarse/servirse offline sin efectos colaterales.
  bool esCacheable(String ruta, Map<String, String>? query) {
    final limpia = _normalizarRuta(ruta);
    if (_rutasExcluidasExactas.contains(limpia)) return false;
    for (final p in _prefijosExcluidos) {
      if (limpia.startsWith(p)) return false;
    }
    if (limpia == '/ajax/cobro') {
      return _accionesCobroPermitidas.contains(query?['accion'] ?? '');
    }
    if (_rutasExactasPermitidas.contains(limpia)) return true;
    for (final p in _prefijosPermitidos) {
      if (limpia.startsWith(p)) return true;
    }
    return false;
  }

  /// Cadena canónica usada para detectar colisiones y construir el hash.
  String claveCanonica(String ruta, Map<String, String>? query) {
    final limpia = _normalizarRuta(ruta);
    if (query == null || query.isEmpty) return limpia;
    final entradas = query.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final q = [for (final e in entradas) '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}'].join('&');
    return '$limpia?$q';
  }

  /// Guarda una respuesta válida del servidor en disco y actualiza el índice MRU.
  Future<void> guardar(String ruta, Map<String, String>? query, Map<String, dynamic> respuesta) async {
    if (!esCacheable(ruta, query)) return;
    final rNorm = _normalizarRuta(ruta);
    if (!_esRespuestaValida(respuesta, rNorm)) return;

    final uid = usuarioId();
    final canonica = claveCanonica(ruta, query);
    final clave = _claveArchivo(uid, ruta, canonica);
    final limpia = Map<String, dynamic>.from(respuesta)
      ..remove('_offline')
      ..remove('_offline_en')
      ..remove('_solo_resumen');
    final ahora = DateTime.now().toIso8601String();
    final crudo = jsonEncode({'u': canonica, 'en': ahora, 'd': limpia});
    if (crudo.length > _maxCaracteresEntrada) return;

    await local.guardar(clave, crudo);
    await _tocarIndice(uid, clave);

    // Alias cruzados para fichas (permite abrir por pedido_id aunque se haya precargado por mensaje_id).
    if (rNorm == '/ajax/pedido') {
      final pid = aInt(aMapa(limpia['pedido'])['pedido_id']);
      if (pid > 0) {
        final aliasClave = 'u${uid}_off_alias_pedido_$pid';
        await local.guardar(aliasClave, jsonEncode({'u': 'alias:pedido:$pid', 'en': ahora, 'd': limpia}));
        await _tocarIndice(uid, aliasClave);
      }
    } else if (rNorm == '/ajax/ficha_info') {
      final tipo = aTexto(limpia['entidad_tipo']).trim();
      final eid = aInt(limpia['entidad_id']);
      if (tipo.isNotEmpty && eid > 0) {
        final aliasClave = _claveAliasTramite(uid, tipo, eid);
        await local.guardar(aliasClave, jsonEncode({'u': 'alias:tramite:$tipo:$eid', 'en': ahora, 'd': limpia}));
        await _tocarIndice(uid, aliasClave);
      }
    } else if (rNorm == '/checkin-diario/inicio') {
      final aliasClave = 'u${uid}_off_alias_checkin_diario_ini';
      await local.guardar(aliasClave, jsonEncode({'u': 'alias:checkin_diario:inicio', 'en': ahora, 'd': limpia}));
      await _tocarIndice(uid, aliasClave);
    } else if (rNorm == '/mi-panel/ventas/datos' && _esConsultaVentasBase(query)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty && per != 'rango') {
        final aliasClave = 'u${uid}_off_alias_ventas_$per';
        await local.guardar(aliasClave, jsonEncode({'u': 'alias:ventas:$per', 'en': ahora, 'd': limpia}));
        await _tocarIndice(uid, aliasClave);
      }
    } else if (rNorm == '/mi-panel/ventas/facturas' && _esConsultaFacturasVentasBase(query)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty && per != 'rango') {
        final aliasClave = 'u${uid}_off_alias_ventas_fac_$per';
        await local.guardar(aliasClave, jsonEncode({'u': 'alias:ventas_fac:$per', 'en': ahora, 'd': limpia}));
        await _tocarIndice(uid, aliasClave);
      }
    }
  }

  /// Lee una respuesta previamente guardada para esta ruta y query (o su alias si aplica).
  Future<({Map<String, dynamic> datos, String guardadoEn})?> leer(String ruta, Map<String, String>? query) async {
    if (!esCacheable(ruta, query)) return null;
    final uid = usuarioId();
    final canonica = claveCanonica(ruta, query);
    final clave = _claveArchivo(uid, ruta, canonica);

    final directa = await _leerEntrada(clave, canonica);
    if (directa != null) {
      await _tocarIndice(uid, clave);
      return directa;
    }

    final rNorm = _normalizarRuta(ruta);
    if (rNorm == '/ajax/pedido') {
      final pid = aInt(query?['pedido_id']);
      if (pid > 0) {
        final aliasClave = 'u${uid}_off_alias_pedido_$pid';
        final porAlias = await _leerEntrada(aliasClave, 'alias:pedido:$pid');
        if (porAlias != null) {
          await _tocarIndice(uid, aliasClave);
          return porAlias;
        }
      }
    } else if (rNorm == '/ajax/ficha_info') {
      final tipo = aTexto(query?['entidad_tipo']).trim();
      final eid = aInt(query?['entidad_id']);
      if (tipo.isNotEmpty && eid > 0) {
        final aliasClave = _claveAliasTramite(uid, tipo, eid);
        final porAlias = await _leerEntrada(aliasClave, 'alias:tramite:$tipo:$eid');
        if (porAlias != null) {
          await _tocarIndice(uid, aliasClave);
          return porAlias;
        }
      }
    } else if (rNorm == '/checkin-diario/inicio') {
      final aliasClave = 'u${uid}_off_alias_checkin_diario_ini';
      final porAlias = await _leerEntrada(aliasClave, 'alias:checkin_diario:inicio');
      if (porAlias != null) {
        await _tocarIndice(uid, aliasClave);
        return porAlias;
      }
    } else if (rNorm == '/mi-panel/ventas/datos' && _esConsultaVentasBase(query, permitirRef: false)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty && per != 'rango') {
        final aliasClave = 'u${uid}_off_alias_ventas_$per';
        final porAlias = await _leerEntrada(aliasClave, 'alias:ventas:$per');
        if (porAlias != null) {
          await _tocarIndice(uid, aliasClave);
          return porAlias;
        }
      }
    } else if (rNorm == '/mi-panel/ventas/facturas' && _esConsultaFacturasVentasBase(query, permitirRef: false)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty && per != 'rango') {
        final aliasClave = 'u${uid}_off_alias_ventas_fac_$per';
        final porAlias = await _leerEntrada(aliasClave, 'alias:ventas_fac:$per');
        if (porAlias != null) {
          await _tocarIndice(uid, aliasClave);
          return porAlias;
        }
      }
    }
    return null;
  }

  /// Comprueba rápidamente si ya hay caché válida sin mover el MRU en disco.
  Future<bool> tiene(String ruta, Map<String, String>? query) async {
    if (!esCacheable(ruta, query)) return false;
    final uid = usuarioId();
    final canonica = claveCanonica(ruta, query);
    if (await _leerEntrada(_claveArchivo(uid, ruta, canonica), canonica) != null) return true;

    final rNorm = _normalizarRuta(ruta);
    if (rNorm == '/ajax/pedido') {
      final pid = aInt(query?['pedido_id']);
      if (pid > 0 && await _leerEntrada('u${uid}_off_alias_pedido_$pid', 'alias:pedido:$pid') != null) return true;
    } else if (rNorm == '/ajax/ficha_info') {
      final tipo = aTexto(query?['entidad_tipo']).trim();
      final eid = aInt(query?['entidad_id']);
      if (tipo.isNotEmpty && eid > 0 && await _leerEntrada(_claveAliasTramite(uid, tipo, eid), 'alias:tramite:$tipo:$eid') != null) {
        return true;
      }
    } else if (rNorm == '/checkin-diario/inicio') {
      if (await _leerEntrada('u${uid}_off_alias_checkin_diario_ini', 'alias:checkin_diario:inicio') != null) return true;
    } else if (rNorm == '/mi-panel/ventas/datos' && _esConsultaVentasBase(query, permitirRef: false)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty && per != 'rango' && await _leerEntrada('u${uid}_off_alias_ventas_$per', 'alias:ventas:$per') != null) {
        return true;
      }
    } else if (rNorm == '/mi-panel/ventas/facturas' && _esConsultaFacturasVentasBase(query, permitirRef: false)) {
      final per = (query?['periodo'] ?? 'dia').trim();
      if (per.isNotEmpty &&
          per != 'rango' &&
          await _leerEntrada('u${uid}_off_alias_ventas_fac_$per', 'alias:ventas_fac:$per') != null) {
        return true;
      }
    }
    return false;
  }

  static bool _esConsultaVentasBase(Map<String, String>? q, {bool permitirRef = true}) {
    if (q == null) return true;
    if ((q['ubicacion'] ?? '').isNotEmpty) return false;
    if ((q['metodo'] ?? '').isNotEmpty) return false;
    if ((q['negociacion'] ?? '').isNotEmpty) return false;
    if ((q['desde'] ?? '').isNotEmpty || (q['hasta'] ?? '').isNotEmpty) return false;
    if (!permitirRef) return true;
    // Al guardar, solo indexamos el período por defecto (cuando se pidió sin `ref` o con el `hoy` inicial).
    return (q['ref'] ?? '').isEmpty;
  }

  static bool _esConsultaFacturasVentasBase(Map<String, String>? q, {bool permitirRef = true}) {
    if (!_esConsultaVentasBase(q, permitirRef: permitirRef)) return false;
    if ((q?['q'] ?? '').trim().isNotEmpty) return false;
    final pag = q?['pagina'] ?? '1';
    if (pag != '1') return false;
    return true;
  }

  /// Limpia la estructura en memoria (al cerrar sesión o cambiar de cuenta).
  void limpiarMemoria() {
    _indices.clear();
    _indicesCargados.clear();
    _colaIndice.clear();
  }

  static String _normalizarRuta(String ruta) {
    final t = ruta.trim();
    if (t.isEmpty) return '/';
    return t.startsWith('/') ? t : '/$t';
  }

  static bool _esRespuestaValida(Map<String, dynamic> r, [String rutaNorm = '']) {
    if (r.containsKey('success')) {
      final s = r['success'];
      if (!(s == true || s == 1 || s == '1')) return false;
    }
    if (r.containsKey('ok')) {
      final o = r['ok'];
      if (!(o == true || o == 1 || o == '1')) return false;
    }
    if (rutaNorm.startsWith('/rutas/chat/ficha/')) {
      if (r['cliente'] is! Map || (r['cliente'] as Map).isEmpty) return false;
    }
    return true;
  }

  Future<({Map<String, dynamic> datos, String guardadoEn})?> _leerEntrada(String clave, String esperada) async {
    final crudo = await local.leer(clave);
    if (crudo == null || crudo.isEmpty) return null;
    try {
      final j = jsonDecode(crudo);
      if (j is! Map<String, dynamic>) return null;
      if (j['u'] != esperada) return null;
      final d = j['d'];
      if (d is! Map<String, dynamic>) return null;
      return (datos: d, guardadoEn: j['en'] is String ? j['en'] as String : '');
    } catch (_) {
      return null;
    }
  }

  String _claveArchivo(int uid, String ruta, String canonica) {
    final slug = _normalizarRuta(ruta)
        .replaceFirst('/', '')
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final corto = slug.length > 22 ? slug.substring(0, 22) : (slug.isEmpty ? 'raiz' : slug);
    final hash = _hashCorto(canonica);
    return 'u${uid}_off_${corto}_$hash';
  }

  String _claveAliasTramite(int uid, String tipo, int eid) {
    final limpio = tipo.replaceAll(RegExp(r'[^A-Za-z0-9_]+'), '_');
    return 'u${uid}_off_alias_tram_${limpio}_$eid';
  }

  /// Hash determinista de 64 bits (dos FNV-1a de 32 bits) para claves cortas seguras en Windows y Android.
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

  Future<void> _tocarIndice(int uid, String clave) {
    final previa = _colaIndice[uid];
    late final Future<void> siguiente;
    siguiente = (previa == null ? _tocarIndiceInterno(uid, clave) : previa.catchError((_) {}).then((_) => _tocarIndiceInterno(uid, clave)))
        .whenComplete(() {
      if (identical(_colaIndice[uid], siguiente)) {
        _colaIndice.remove(uid);
      }
    });
    _colaIndice[uid] = siguiente;
    return siguiente;
  }

  Future<void> _tocarIndiceInterno(int uid, String clave) async {
    final claveIndice = 'u${uid}_off_idx';
    if (_indicesCargados[uid] != true) {
      try {
        final crudo = await local.leer(claveIndice);
        if (crudo != null && crudo.isNotEmpty) {
          final dec = jsonDecode(crudo);
          if (dec is List) {
            _indices[uid] = [for (final e in dec) if (e is String && e.isNotEmpty) e];
          }
        }
      } catch (_) {}
      _indices.putIfAbsent(uid, () => <String>[]);
      _indicesCargados[uid] = true;
    }
    final lista = _indices.putIfAbsent(uid, () => <String>[]);
    lista.remove(clave);
    lista.add(clave);
    while (lista.length > maxEntradas) {
      final vieja = lista.removeAt(0);
      await _borrarClave(vieja);
    }
    await local.guardar(claveIndice, jsonEncode(lista));
  }

  Future<void> _borrarClave(String clave) async {
    final l = local;
    if (l is AlmacenEnArchivos) {
      await l.borrar(clave);
    } else if (l is AlmacenEnMemoria) {
      await l.borrar(clave);
    } else {
      await l.guardar(clave, '');
    }
  }
}
