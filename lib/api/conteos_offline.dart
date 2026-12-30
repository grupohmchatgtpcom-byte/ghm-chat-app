import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import '../ui/texto_con_formato.dart' show normalNombre;
import 'almacen_local.dart';
import 'api.dart';
import 'catalogo_offline.dart';
import 'compresor_fotos_offline.dart';

/// Soporte sin conexión para «Conteo de inventario»:
/// 1. Búsqueda de productos con existencia y escaneo por SKU/código sobre `CatalogoOffline`.
/// 2. Guardado persistente de fotos locales (`local:<ruta>`) cuando no hay red.
/// 3. Cola `ColaConteosOffline` que sube fotos locales, sincroniza `/inventory-counts` y finaliza conteos pendientes al volver la red.
class ConteosOffline {
  ConteosOffline._();

  static const String prefijoLocal = 'local:';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static Directory? _dirResuelto;

  static bool esFotoLocal(String path) => path.startsWith(prefijoLocal);

  static String rutaDeFotoLocal(String path) => esFotoLocal(path) ? path.substring(prefijoLocal.length) : path;

  static File archivoFotoLocal(String path) => File(rutaDeFotoLocal(path));

  static Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/conteos_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Copia una foto de conteo tomada sin señal a una carpeta persistente y devuelve `local:<ruta>`.
  static Future<({String path, String fecha})> guardarFotoLocal(File origen, {int usuarioId = 0}) async {
    final ahora = DateTime.now();
    final hh = ahora.hour.toString().padLeft(2, '0');
    final mm = ahora.minute.toString().padLeft(2, '0');
    final fecha = '$hh:$mm';
    final dir = await _baseDir();
    if (dir == null) {
      return (path: '$prefijoLocal${origen.path}', fecha: fecha);
    }
    final dirFotos = Directory('${dir.path}/fotos');
    if (!await dirFotos.exists()) await dirFotos.create(recursive: true);
    final ts = ahora.microsecondsSinceEpoch;
    final destino = File('${dirFotos.path}/u_${usuarioId}_$ts.jpg');
    try {
      await copiarFotoOptimizada(origen, destino.path);
      return (path: '$prefijoLocal${destino.path}', fecha: fecha);
    } catch (_) {
      return (path: '$prefijoLocal${origen.path}', fecha: fecha);
    }
  }

  static Future<void> borrarFotoLocalSiExiste(String path) async {
    if (!esFotoLocal(path)) return;
    final ruta = rutaDeFotoLocal(path);
    if (ruta.contains('conteos_offline') || (carpetaDePrueba != null && ruta.startsWith(carpetaDePrueba!.path))) {
      final f = File(ruta);
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  /// Ubicaciones de respaldo a partir de los almacenes descargados en `CatalogoOffline`.
  static Future<List<Map<String, dynamic>>> ubicacionesDesdeCatalogo(int usuarioId) async {
    if (usuarioId <= 0) return const [];
    final resumenes = await CatalogoOffline.instancia.listarResumenes(usuarioId);
    if (resumenes.isEmpty) return const [];
    final out = <Map<String, dynamic>>[];
    for (final r in resumenes.values) {
      if (r.locationId <= 0) continue;
      final nom = r.nombre.trim().isEmpty ? 'Almacén #${r.locationId}' : r.nombre.trim();
      out.add({
        'id': r.locationId,
        'nombre': nom,
        'tienda': nom,
        'cuenta_por_empaque': false,
      });
    }
    out.sort((a, b) => aTexto(a['nombre']).compareTo(aTexto(b['nombre'])));
    return out;
  }

  static Map<String, dynamic> _mapearProductoParaConteo(Map<String, dynamic> p) {
    final varId = aInt(p['variation_id']) > 0 ? aInt(p['variation_id']) : aInt(p['id']);
    final prodId = aInt(p['product_id']) > 0 ? aInt(p['product_id']) : varId;
    final sku = aTexto(p['sub_sku']).isNotEmpty ? aTexto(p['sub_sku']) : aTexto(p['sku']);
    final nombreBase = aTexto(p['product_name']).isNotEmpty ? aTexto(p['product_name']) : aTexto(p['nombre']);
    final varNombre = aTexto(p['variation_name']);
    final nombre = [
      nombreBase,
      if (varNombre.isNotEmpty && varNombre.toUpperCase() != 'DUMMY') varNombre,
    ].where((s) => s.isNotEmpty).join(' - ');
    final stock = aNum(p['stock'] ?? p['qty_available']);
    final precio = aNum(p['price_detal'] ?? p['sell_price']);
    final img = aTexto(p['imagen']).isNotEmpty ? aTexto(p['imagen']) : aTexto(p['image_url']);
    return {
      'product_id': prodId,
      'variation_id': varId,
      'qty_available': stock,
      'name': nombre.isEmpty ? aTexto(p['name']) : nombre,
      'sku': sku,
      'unit': aTexto(p['unidad']).isNotEmpty ? aTexto(p['unidad']) : aTexto(p['unit']),
      'marca': aTexto(p['marca']),
      'categoria': aTexto(p['categoria']),
      'sell_price': precio,
      'imagen': img,
    };
  }

  /// Equivalente local de `POST /inventory-counts/stock-products` usando el almacén descargado en `CatalogoOffline`.
  static Future<List<Map<String, dynamic>>?> productosStockLocal({
    required int usuarioId,
    required int locationId,
    required String term,
    required Set<int> excludeVariationIds,
    required bool esEspecifico,
    int limite = 50,
  }) async {
    if (usuarioId <= 0 || locationId <= 0) return null;
    final almacen = await CatalogoOffline.instancia.leerAlmacen(usuarioId, locationId);
    if (almacen == null) return null;
    final tokens = normalNombre(term.trim()).split(' ').where((t) => t.isNotEmpty).toList();
    final res = <Map<String, dynamic>>[];

    for (final crudo in almacen.productos) {
      final varId = aInt(crudo['variation_id']) > 0 ? aInt(crudo['variation_id']) : aInt(crudo['id']);
      if (varId <= 0 || excludeVariationIds.contains(varId)) continue;
      final stock = crudo['stock'] ?? crudo['qty_available'];
      final stockNum = stock == null ? 0.0 : aNum(stock).toDouble();
      if (!esEspecifico && stockNum == 0.0) continue;

      if (tokens.isNotEmpty) {
        final pajar = normalNombre(
          '${crudo['nombre']} ${crudo['product_name']} ${crudo['sub_sku']} ${crudo['sku']} ${crudo['marca']} ${crudo['categoria']}',
        );
        if (!tokens.every(pajar.contains)) continue;
      }
      res.add(_mapearProductoParaConteo(crudo));
      if (res.length >= limite) break;
    }
    return res;
  }

  /// Equivalente local de `POST /inventory-counts/search-product` (código exacto primero, luego coincidencia parcial).
  static Future<Map<String, dynamic>?> buscarCodigoLocal({
    required int usuarioId,
    required int locationId,
    required String term,
  }) async {
    final limpio = term.trim();
    if (usuarioId <= 0 || locationId <= 0 || limpio.isEmpty) return null;
    final almacen = await CatalogoOffline.instancia.leerAlmacen(usuarioId, locationId);
    if (almacen == null) return null;

    final normExacto = limpio.toLowerCase();
    for (final crudo in almacen.productos) {
      final subSku = aTexto(crudo['sub_sku']).trim().toLowerCase();
      final sku = aTexto(crudo['sku']).trim().toLowerCase();
      if (subSku == normExacto || sku == normExacto) {
        return {'success': true, ..._mapearProductoParaConteo(crudo)};
      }
    }

    final tokens = normalNombre(limpio).split(' ').where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return null;
    for (final crudo in almacen.productos) {
      final pajar = normalNombre(
        '${crudo['sub_sku']} ${crudo['sku']} ${crudo['nombre']} ${crudo['product_name']}',
      );
      if (tokens.every(pajar.contains)) {
        return {'success': true, ..._mapearProductoParaConteo(crudo)};
      }
    }
    return null;
  }

  static Future<void> borrarTodo() async {
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    _dirResuelto = null;
    carpetaDePrueba = null;
    ColaConteosOffline.reiniciarParaPruebas();
  }
}

/// Sincroniza en segundo plano borradores de conteo hechos sin conexión (sube fotos locales, guarda líneas y finaliza si se pidió).
class ColaConteosOffline {
  ColaConteosOffline._();

  static final ColaConteosOffline instancia = ColaConteosOffline._();

  static String _claveIndice(int uid) => 'u${uid}_conteos_offline_cola';

  final Set<int> _sincronizando = {};
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  final Map<int, int> _conteoPorUsuario = {};
  final Map<String, String> _erroresPorClave = {};
  bool puedeHaberPendientes = false;

  int cantidadEnMemoria(int uid) => uid <= 0 ? 0 : (_conteoPorUsuario[uid] ?? 0);

  int erroresEnMemoria(int uid) {
    if (uid <= 0) return 0;
    final pref = 'u${uid}_';
    var n = 0;
    for (final e in _erroresPorClave.entries) {
      if (e.key.startsWith(pref) && e.value.isNotEmpty) n++;
    }
    return n;
  }

  String? errorDeClave(String clave) => _erroresPorClave[clave];

  Future<List<String>> _leerClaves(AlmacenLocal local, int uid) async {
    if (uid <= 0) return const [];
    final raw = await local.leer(_claveIndice(uid));
    if (raw == null || raw.isEmpty) {
      _conteoPorUsuario[uid] = 0;
      return const [];
    }
    try {
      final dec = jsonDecode(raw);
      if (dec is List) {
        final lista = [
          for (final x in dec)
            if (aTexto(x).isNotEmpty) aTexto(x),
        ];
        _conteoPorUsuario[uid] = lista.length;
        return lista;
      }
    } catch (_) {}
    _conteoPorUsuario[uid] = 0;
    return const [];
  }

  Future<void> registrarClaveBorrador(AlmacenLocal local, int uid, String claveBorrador) async {
    if (uid <= 0 || claveBorrador.isEmpty) return;
    final lista = List<String>.from(await _leerClaves(local, uid));
    if (!lista.contains(claveBorrador)) {
      lista.add(claveBorrador);
      _conteoPorUsuario[uid] = lista.length;
      puedeHaberPendientes = true;
      await local.guardar(_claveIndice(uid), jsonEncode(lista));
      cambios.value++;
    }
  }

  Future<void> quitarClaveBorrador(AlmacenLocal local, int uid, String claveBorrador) async {
    if (uid <= 0 || claveBorrador.isEmpty) return;
    _erroresPorClave.remove(claveBorrador);
    final lista = List<String>.from(await _leerClaves(local, uid));
    if (lista.remove(claveBorrador)) {
      _conteoPorUsuario[uid] = lista.length;
      puedeHaberPendientes = lista.isNotEmpty || _conteoPorUsuario.values.any((c) => c > 0);
      await local.guardar(_claveIndice(uid), lista.isEmpty ? '' : jsonEncode(lista));
      cambios.value++;
    }
  }

  /// Descarta un borrador de conteo pendiente y limpia sus fotos locales asociadas.
  Future<void> descartarBorrador(AlmacenLocal? local, int uid, String claveBorrador) async {
    if (local == null || uid <= 0 || claveBorrador.isEmpty) return;
    try {
      final raw = await local.leer(claveBorrador);
      if (raw != null && raw.isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map<String, dynamic>) {
          for (final l in aListaDeMapas(dec['lineas'])) {
            for (final f in aListaDeMapas(l['fotos'])) {
              final p = aTexto(f['path']);
              if (ConteosOffline.esFotoLocal(p)) {
                await ConteosOffline.borrarFotoLocalSiExiste(p);
              }
            }
          }
        }
      }
    } catch (_) {}
    await local.guardar(claveBorrador, '');
    await quitarClaveBorrador(local, uid, claveBorrador);
  }

  /// Devuelve el resumen de borradores de conteo pendientes de sincronizar de [uid].
  Future<List<Map<String, dynamic>>> listarPendientes(AlmacenLocal? local, int uid) async {
    if (local == null || uid <= 0) return const [];
    final claves = await _leerClaves(local, uid);
    if (claves.isEmpty) return const [];
    final res = <Map<String, dynamic>>[];
    for (final c in claves) {
      final raw = await local.leer(c);
      if (raw == null || raw.isEmpty) continue;
      try {
        final dec = jsonDecode(raw);
        if (dec is Map<String, dynamic> && aListaDeMapas(dec['lineas']).isNotEmpty) {
          res.add({
            'clave': c,
            'id': aInt(dec['id']),
            'tienda': aInt(dec['tienda']),
            'especifico': aBool(dec['especifico']),
            'pendiente_finalizar': aBool(dec['pendiente_finalizar']),
            'lineas': aListaDeMapas(dec['lineas']).length,
            if ((_erroresPorClave[c] ?? '').isNotEmpty) 'error': _erroresPorClave[c],
          });
        }
      } catch (_) {}
    }
    _conteoPorUsuario[uid] = res.length;
    return res;
  }

  /// Sincroniza todos los borradores de conteo pendientes de [uid].
  Future<int> sincronizar(Api api, int uid, {required AlmacenLocal? local}) async {
    if (local == null || uid <= 0 || _sincronizando.contains(uid)) return 0;
    final claves = await _leerClaves(local, uid);
    if (claves.isEmpty) return 0;

    _sincronizando.add(uid);
    var sincronizados = 0;
    try {
      for (final clave in List<String>.from(claves)) {
        final raw = await local.leer(clave);
        if (raw == null || raw.isEmpty) {
          await quitarClaveBorrador(local, uid, clave);
          continue;
        }
        Map<String, dynamic> borrador;
        try {
          final dec = jsonDecode(raw);
          if (dec is! Map<String, dynamic>) {
            await quitarClaveBorrador(local, uid, clave);
            continue;
          }
          borrador = Map<String, dynamic>.from(dec);
        } catch (_) {
          continue;
        }

        final lineas = aListaDeMapas(borrador['lineas']).map((m) => Map<String, dynamic>.from(m)).toList();
        if (lineas.isEmpty) {
          await local.guardar(clave, '');
          await quitarClaveBorrador(local, uid, clave);
          continue;
        }

        // 1. Subir primero cualquier foto local `local:...` pendiente.
        var abortadoPorRed = false;
        var cambioFotos = false;
        final fotosLocalesSubidas = <String>[];
        for (final l in lineas) {
          final fotosLista = aListaDeMapas(l['fotos']).map((f) => Map<String, dynamic>.from(f)).toList();
          for (final f in fotosLista) {
            final p = aTexto(f['path']);
            if (!ConteosOffline.esFotoLocal(p)) continue;
            final archivo = ConteosOffline.archivoFotoLocal(p);
            if (!await archivo.exists()) continue;
            try {
              final resp = exigirExito(await api.formulario(
                '/inventory-counts/upload-photo',
                campos: const {},
                archivo: archivo,
                campoArchivo: 'foto',
                nombre: 'foto.jpg',
                tipo: 'image/jpeg',
              ));
              final nuevoPath = aTexto(resp['path']);
              if (nuevoPath.isNotEmpty) {
                f['path'] = nuevoPath;
                if (aTexto(resp['subida_at']).isNotEmpty) f['fecha'] = aTexto(resp['subida_at']);
                fotosLocalesSubidas.add(p);
                cambioFotos = true;
              }
            } on ApiError catch (e) {
              if (e.sinRed) {
                abortadoPorRed = true;
                break;
              }
              abortadoPorRed = true;
              break;
            }
          }
          l['fotos'] = fotosLista;
          if (abortadoPorRed) break;
        }

        if (cambioFotos) {
          borrador['lineas'] = lineas;
          await local.guardar(clave, jsonEncode(borrador));
        }
        if (abortadoPorRed) break;

        // 2. Guardar líneas en `/inventory-counts`.
        final idActual = aInt(borrador['id']) > 0 ? aInt(borrador['id']) : null;
        final ubicId = aInt(aMapa(borrador['ubicacion'])['id']);
        final notas = aTexto(borrador['notas']).trim();
        final esEsp = aBool(borrador['es_especifico']);
        final marca = aTexto(borrador['marca']);
        final pendienteFin = aBool(borrador['pendiente_finalizar']);

        final variaciones = <int>[
          for (final l in lineas)
            if (aInt(l['variation_id']) > 0) aInt(l['variation_id']),
        ];
        final payload = <String, dynamic>{
          'inventory_count_id': idActual,
          'location_id': ubicId,
          'notes': notas.isEmpty ? null : notas,
          'lines': [
            for (final l in lineas)
              {
                'product_id': aInt(l['product_id']),
                'variation_id': aInt(l['variation_id']),
                'system_qty_snapshot': (aNum(l['sistema']) * 10000).roundToDouble() / 10000,
                'counted_qty': aNumONulo(l['contado']),
                'observacion': aTexto(l['observacion']).trim(),
                'fotos': [
                  for (final f in aListaDeMapas(l['fotos']))
                    if (aTexto(f['path']).isNotEmpty && !ConteosOffline.esFotoLocal(aTexto(f['path']))) aTexto(f['path']),
                ],
              },
          ],
          if (esEsp) 'es_especifico': 1,
          if (idActual == null && marca.isNotEmpty) 'client_token': marca,
          'cantidad_en_blanco': 1,
          'tocadas': variaciones,
          'nuevas': idActual == null ? variaciones : const <int>[],
          'quitadas': const <int>[],
        };

        try {
          final crudo = await api.postJson('/inventory-counts', payload);
          if (crudo['falta_checkin'] == true) {
            _erroresPorClave[clave] = 'Falta completar el check-in previo de la tienda.';
            cambios.value++;
            continue;
          }
          final r = exigirExito(crudo);
          final idFinal = aInt(r['inventory_count_id']) > 0
              ? aInt(r['inventory_count_id'])
              : (aInt(r['id']) > 0 ? aInt(r['id']) : idActual);

          // Checkpoint en disco del ID creado y limpieza de fotos locales ya subidas, por si se corta la red al finalizar.
          if (idFinal != null && idFinal > 0 && idActual != idFinal) {
            borrador['id'] = idFinal;
            await local.guardar(clave, jsonEncode(borrador));
          }
          for (final pf in fotosLocalesSubidas) {
            await ConteosOffline.borrarFotoLocalSiExiste(pf);
          }
          fotosLocalesSubidas.clear();

          if (pendienteFin && idFinal != null && idFinal > 0) {
            exigirExito(await api.post('/mi-panel/conteos/$idFinal/accion', {
              'accion': 'finalizar',
              'nota': notas,
            }));
          }

          _erroresPorClave.remove(clave);
          await local.guardar(clave, '');
          await quitarClaveBorrador(local, uid, clave);
          sincronizados++;
        } on ApiError catch (e) {
          if (e.sinRed) break;
          _erroresPorClave[clave] = e.mensaje;
          cambios.value++;
        } catch (e) {
          _erroresPorClave[clave] = '$e';
          cambios.value++;
          break;
        }
      }
    } finally {
      _sincronizando.remove(uid);
    }
    return sincronizados;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._sincronizando.clear();
    instancia._conteoPorUsuario.clear();
    instancia._erroresPorClave.clear();
    instancia.puedeHaberPendientes = false;
  }
}
