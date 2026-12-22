import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../estado/pos_estado.dart';
import '../modelos/util.dart';
import '../ui/filtros_vehiculo.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'catalogo_offline.dart';
import 'clientes_nuevos_offline.dart';
import 'visitas_offline.dart';

/// Un pedido, cotización o solicitud de material (`pop` / `comodato`) guardado en el teléfono sin conexión
/// para enviarse en orden cronológico a `/pos/guardar` al regresar internet.
class PedidoPendiente {
  PedidoPendiente({
    required this.claveEnvio,
    required this.usuarioId,
    required this.tipo,
    required this.ubicacionId,
    required this.ubicacionNombre,
    required this.clienteId,
    required this.clienteNombre,
    required this.conv,
    required this.unidades,
    required this.totalEstimado,
    required this.costoEstimado,
    required this.condicion,
    required this.moneda,
    required this.creadoEn,
    required this.timestampMs,
    required this.payload,
    this.lineasResumen = const [],
    this.intentos = 0,
    this.ultimoError,
  });

  factory PedidoPendiente.fromJson(Map<String, dynamic> j) => PedidoPendiente(
        claveEnvio: aTexto(j['clave_envio']),
        usuarioId: aInt(j['usuario_id']),
        tipo: aTexto(j['tipo']).isEmpty ? 'pedido' : aTexto(j['tipo']),
        ubicacionId: aInt(j['ubicacion_id']),
        ubicacionNombre: aTexto(j['ubicacion_nombre']),
        clienteId: aInt(j['cliente_id']),
        clienteNombre: aTexto(j['cliente_nombre']),
        conv: aInt(j['conv']),
        unidades: aNum(j['unidades']),
        totalEstimado: aNum(j['total_estimado']),
        costoEstimado: aNum(j['costo_estimado']),
        condicion: aTexto(j['condicion']).isEmpty ? 'contado' : aTexto(j['condicion']),
        moneda: aTexto(j['moneda']).isEmpty ? 'divisa' : aTexto(j['moneda']),
        creadoEn: aTexto(j['creado_en']),
        timestampMs: aInt(j['timestamp_ms']),
        payload: Map<String, dynamic>.from(aMapa(j['payload'])),
        lineasResumen: aListaDeMapas(j['lineas_resumen']),
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final String claveEnvio;
  final int usuarioId;
  final String tipo;
  final int ubicacionId;
  final String ubicacionNombre;
  final int clienteId;
  final String clienteNombre;
  final int conv;
  final double unidades;
  final double totalEstimado;
  final double costoEstimado;
  final String condicion;
  final String moneda;
  final String creadoEn;
  final int timestampMs;
  final Map<String, dynamic> payload;
  final List<Map<String, dynamic>> lineasResumen;
  int intentos;
  String? ultimoError;

  String get etiquetaTipo => switch (tipo) {
        'cotizacion' => 'Cotización',
        'pop' => 'Solicitud de POP',
        'comodato' => 'Solicitud de comodato',
        _ => 'Pedido',
      };

  String get iconoTipo => switch (tipo) {
        'cotizacion' => '📄',
        'pop' => '📦',
        'comodato' => '🤝',
        _ => '🛒',
      };

  String get horaCorta => creadoEn.length >= 16 ? creadoEn.substring(11, 16) : creadoEn;

  Map<String, dynamic> toJson() => {
        'clave_envio': claveEnvio,
        'usuario_id': usuarioId,
        'tipo': tipo,
        'ubicacion_id': ubicacionId,
        'ubicacion_nombre': ubicacionNombre,
        'cliente_id': clienteId,
        'cliente_nombre': clienteNombre,
        'conv': conv,
        'unidades': unidades,
        'total_estimado': totalEstimado,
        'costo_estimado': costoEstimado,
        'condicion': condicion,
        'moneda': moneda,
        'creado_en': creadoEn,
        'timestamp_ms': timestampMs,
        'payload': payload,
        if (lineasResumen.isNotEmpty) 'lineas_resumen': lineasResumen,
        'intentos': intentos,
        if (ultimoError != null) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de pedidos/cotizaciones creados offline (Fase 4).
///
/// Sigue el patrón seguro contra `FakeAsync`: bandera ligera en `AlmacenLocal` para no tocar
/// `dart:io` cuando está vacía, directorio temporal inyectable en pruebas, escritura atómica y
/// sincronización idempotente mediante `clave_envio` (`EnvioUnico` en `PosAppController::guardar`).
class ColaPedidosOffline {
  ColaPedidosOffline._() {
    CatalogoOffline.proveedorStockReservado = obtenerStockReservado;
  }

  static final ColaPedidosOffline instancia = ColaPedidosOffline._();

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static bool get enModoPrueba => carpetaDePrueba != null;

  static String claveBandera(int uid) => 'u${uid}_hay_pedidos_cola';

  final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  final Map<int, List<PedidoPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  Future<int>? _syncEnCurso;

  /// Bandera ligera en RAM para evitar lecturas de disco cuando no hay pendientes.
  bool puedeHaberPendientes = false;

  @visibleForTesting
  static void reiniciarParaPruebas() {
    carpetaDePrueba = null;
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._syncEnCurso = null;
    instancia.puedeHaberPendientes = false;
    instancia.cambios.value = 0;
    CatalogoOffline.proveedorStockReservado = instancia.obtenerStockReservado;
    PosOffline._inicioCacheMem.clear();
    PosOffline._clientesCacheMem.clear();
    PosOffline._dirResuelto = null;
  }

  Future<Directory?> _baseDir() async {
    try {
      final base = carpetaDePrueba?.path ?? '${(await getApplicationSupportDirectory()).path}/pos_offline/cola';
      final dir = Directory(base);
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String claveEnvio) {
    final limpia = claveEnvio.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'u_${uid}_$limpia.json';
  }

  Future<void> _escribirItem(Directory dir, PedidoPendiente item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.claveEnvio)}');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(item.toJson()), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _sincronizarBandera(int uid, AlmacenLocal? local) async {
    final hay = (_porUsuario[uid]?.isNotEmpty ?? false);
    puedeHaberPendientes = _porUsuario.values.any((l) => l.isNotEmpty);
    if (local != null && uid > 0) {
      await local.guardar(claveBandera(uid), hay ? '1' : '');
    }
  }

  /// Lectura síncrona de las solicitudes pendientes ya cargadas en RAM.
  List<PedidoPendiente> pendientesDe(int usuarioId) {
    final l = _porUsuario[usuarioId];
    return l == null ? const [] : List<PedidoPendiente>.unmodifiable(l);
  }

  List<PedidoPendiente> pendientesDeCliente(int usuarioId, int clienteId) {
    if (usuarioId <= 0 || clienteId == 0) return const [];
    return [for (final p in pendientesDe(usuarioId)) if (p.clienteId == clienteId) p];
  }

  /// Calcula en 0 ms cuántas unidades de cada `variation_id` están reservadas en pedidos/solicitudes en cola
  /// (excluyendo cotizaciones, que no apartan inventario) para [usuarioId] y [ubicacionId].
  Map<int, double> stockReservadoEnCola(int usuarioId, int ubicacionId) {
    if (usuarioId <= 0 || ubicacionId <= 0) return const {};
    final lista = _porUsuario[usuarioId];
    if (lista == null || lista.isEmpty) return const {};
    final reservado = <int, double>{};
    for (final p in lista) {
      if (p.tipo == 'cotizacion') continue;
      if (p.ubicacionId != ubicacionId) continue;
      for (final lin in aListaDeMapas(p.payload['lineas'])) {
        final vid = aInt(lin['variation_id']);
        final cant = aNum(lin['cantidad']);
        if (vid > 0 && cant > 0) {
          reservado[vid] = (reservado[vid] ?? 0.0) + cant;
        }
      }
    }
    return reservado;
  }

  /// Asegura haber cargado la cola de disco cuando hay pendientes antes de devolver las reservas de [ubicacionId].
  Future<Map<int, double>> obtenerStockReservado(
    int usuarioId,
    int ubicacionId, {
    AlmacenLocal? local,
  }) async {
    if (usuarioId <= 0 || ubicacionId <= 0) return const {};
    if (!_cargados.contains(usuarioId) && (puedeHaberPendientes || carpetaDePrueba != null)) {
      await cargar(usuarioId, local: local);
    }
    return stockReservadoEnCola(usuarioId, ubicacionId);
  }

  /// Reescribe el `clienteId` y `payload['contact_id']` de pedidos en cola cuando un cliente nuevo creado offline
  /// recibe su `id` definitivo del servidor.
  Future<void> reemplazarClienteTemporal(
    int usuarioId,
    int idTemporal,
    int idReal, {
    String? nombreReal,
    AlmacenLocal? local,
  }) async {
    if (usuarioId <= 0 || idTemporal >= 0 || idReal <= 0) return;
    await cargar(usuarioId, local: local);
    final actual = _porUsuario[usuarioId];
    if (actual == null || actual.isEmpty) return;
    final dir = await _baseDir();
    var cambio = false;
    for (var i = 0; i < actual.length; i++) {
      final p = actual[i];
      if (p.clienteId == idTemporal || aInt(p.payload['contact_id']) == idTemporal) {
        final nuevoPayload = Map<String, dynamic>.from(p.payload)..['contact_id'] = idReal;
        final actualizado = PedidoPendiente(
          claveEnvio: p.claveEnvio,
          usuarioId: p.usuarioId,
          tipo: p.tipo,
          ubicacionId: p.ubicacionId,
          ubicacionNombre: p.ubicacionNombre,
          clienteId: idReal,
          clienteNombre: (nombreReal != null && nombreReal.trim().isNotEmpty) ? nombreReal.trim() : p.clienteNombre,
          conv: p.conv,
          unidades: p.unidades,
          totalEstimado: p.totalEstimado,
          costoEstimado: p.costoEstimado,
          condicion: p.condicion,
          moneda: p.moneda,
          creadoEn: p.creadoEn,
          timestampMs: p.timestampMs,
          payload: nuevoPayload,
          lineasResumen: p.lineasResumen,
          intentos: p.intentos,
          ultimoError: null,
        );
        actual[i] = actualizado;
        if (dir != null) await _escribirItem(dir, actualizado);
        cambio = true;
      }
    }
    if (cambio) cambios.value++;
  }

  Future<List<PedidoPendiente>> cargar(int usuarioId, {AlmacenLocal? local}) async {
    if (usuarioId <= 0) return const [];
    if (_cargados.contains(usuarioId)) return pendientesDe(usuarioId);
    if (local != null && !puedeHaberPendientes && carpetaDePrueba == null) {
      final flag = await local.leer(claveBandera(usuarioId));
      if (flag != '1') {
        _cargados.add(usuarioId);
        _porUsuario[usuarioId] = [];
        return const [];
      }
      puedeHaberPendientes = true;
    }
    final lista = <PedidoPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final p = PedidoPendiente.fromJson(j);
            if (p.usuarioId == usuarioId && p.claveEnvio.isNotEmpty) lista.add(p);
          }
        } catch (_) {}
      }
    }
    lista.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _porUsuario[usuarioId] = lista;
    _cargados.add(usuarioId);
    await _sincronizarBandera(usuarioId, local);
    return pendientesDe(usuarioId);
  }

  Future<PedidoPendiente> encolar(PedidoPendiente item, {AlmacenLocal? local}) async {
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    actual.removeWhere((p) => p.claveEnvio == item.claveEnvio);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(item.usuarioId);
    puedeHaberPendientes = true;
    final dir = await _baseDir();
    if (dir != null) await _escribirItem(dir, item);
    if (local != null && item.usuarioId > 0) {
      await local.guardar(claveBandera(item.usuarioId), '1');
    }
    cambios.value++;
    return item;
  }

  Future<void> eliminar(int usuarioId, String claveEnvio, {AlmacenLocal? local}) async {
    final actual = _porUsuario[usuarioId];
    actual?.removeWhere((p) => p.claveEnvio == claveEnvio);
    final dir = await _baseDir();
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_nombreArchivo(usuarioId, claveEnvio)}');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _sincronizarBandera(usuarioId, local);
    cambios.value++;
  }

  /// Sincroniza en orden cronológico todos los pedidos/cotizaciones pendientes de [usuarioId].
  Future<int> sincronizar(Api api, int usuarioId, {AlmacenLocal? local}) async {
    if (usuarioId <= 0) return 0;
    if (_syncEnCurso != null) return _syncEnCurso!;
    final tarea = _sincronizarInterno(api, usuarioId, local: local);
    _syncEnCurso = tarea;
    try {
      return await tarea;
    } finally {
      _syncEnCurso = null;
    }
  }

  Future<int> _sincronizarInterno(Api api, int usuarioId, {AlmacenLocal? local}) async {
    await cargar(usuarioId, local: local);
    if (pendientesDe(usuarioId).any((p) => p.clienteId < 0 || aInt(p.payload['contact_id']) < 0)) {
      try {
        await ColaClientesNuevosOffline.instancia.sincronizar(api, usuarioId, local: local);
      } catch (_) {}
    }
    final copia = List<PedidoPendiente>.of(pendientesDe(usuarioId));
    if (copia.isEmpty) return 0;

    var enviados = 0;
    final dir = await _baseDir();
    for (final p in copia) {
      if (p.clienteId < 0 || aInt(p.payload['contact_id']) < 0) {
        p.ultimoError = 'Esperando a que se registre el cliente nuevo en el servidor.';
        if (dir != null) await _escribirItem(dir, p);
        cambios.value++;
        continue;
      }
      try {
        exigirExito(await api.postJson('/pos/guardar', p.payload));
        await eliminar(usuarioId, p.claveEnvio, local: local);
        enviados++;
      } on ApiError catch (e) {
        if (e.sinRed || e.status >= 500 || e.status == 429) {
          break;
        }
        p.intentos++;
        p.ultimoError = e.mensaje;
        if (dir != null) await _escribirItem(dir, p);
        cambios.value++;
      }
    }
    return enviados;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    puedeHaberPendientes = false;
    PosOffline._inicioCacheMem.clear();
    PosOffline._clientesCacheMem.clear();
    final dir = await _baseDir();
    if (dir != null) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
      try {
        final cacheDir = await PosOffline._cacheDir();
        if (cacheDir != null && await cacheDir.exists()) await cacheDir.delete(recursive: true);
      } catch (_) {}
    }
    cambios.value++;
  }
}

/// Lógica auxiliar 100 % local para abrir el POS, buscar productos/clientes y estimar el carrito sin red.
class PosOffline {
  PosOffline._();

  static final Map<String, Map<String, dynamic>> _inicioCacheMem = {};
  static final Map<String, List<Map<String, dynamic>>> _clientesCacheMem = {};
  static Directory? _dirResuelto;

  static bool get _discoListo => ColaPedidosOffline.carpetaDePrueba != null || _dirResuelto != null;

  /// Resuelve la carpeta de caché en disco fuera del camino síncrono de pruebas `FakeAsync`.
  static Future<void> preparar() async {
    if (ColaPedidosOffline.carpetaDePrueba != null || _dirResuelto != null) return;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/pos_offline/cache');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
    } catch (_) {}
  }

  static Future<Directory?> _cacheDir() async {
    try {
      if (ColaPedidosOffline.carpetaDePrueba != null) {
        final dir = Directory('${ColaPedidosOffline.carpetaDePrueba!.path}_cache');
        if (!await dir.exists()) await dir.create(recursive: true);
        return dir;
      }
      final dir = _dirResuelto;
      if (dir == null) return null;
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Limpia la caché en RAM y disco al cerrar sesión.
  static Future<void> borrarTodo() async {
    _inicioCacheMem.clear();
    _clientesCacheMem.clear();
    if (!_discoListo) return;
    try {
      final dir = await _cacheDir();
      if (dir != null && await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Guarda una copia limpia de `/pos/inicio` fuera de [AlmacenLocal] para abrir el POS offline
  /// con todas sus modalidades, impuestos y tiendas cuando el vendedor ya lo abrió online antes.
  static Future<void> guardarInicioCache(int usuarioId, String tipo, Map<String, dynamic> inicio) async {
    if (usuarioId <= 0 || tipo == 'venta') return;
    try {
      final copia = Map<String, dynamic>.from(inicio)
        ..remove('_offline')
        ..remove('_offline_en')
        ..remove('_sintetizado')
        ..['_offline_en'] = DateTime.now().toIso8601String();
      final k = '${usuarioId}_$tipo';
      _inicioCacheMem[k] = copia;
      if (!_discoListo) return;
      final dir = await _cacheDir();
      if (dir == null) return;
      final f = File('${dir.path}/inicio_$k.json');
      await f.writeAsString(jsonEncode(copia), flush: true);
    } catch (_) {}
  }

  static Future<Map<String, dynamic>?> leerInicioCache(int usuarioId, String tipo) async {
    if (usuarioId <= 0 || tipo == 'venta') return null;
    try {
      final k = '${usuarioId}_$tipo';
      var data = _inicioCacheMem[k];
      if (data == null && _discoListo) {
        final dir = await _cacheDir();
        if (dir != null) {
          final f = File('${dir.path}/inicio_$k.json');
          if (await f.exists()) {
            final d = jsonDecode(await f.readAsString());
            if (d is Map<String, dynamic>) {
              data = d;
              _inicioCacheMem[k] = d;
            }
          }
        }
      }
      if (data == null) return null;
      return <String, dynamic>{...data, '_offline': true};
    } catch (_) {
      return null;
    }
  }

  static Future<void> guardarClientesCache(int usuarioId, int ubicacion, List<Map<String, dynamic>> lista) async {
    if (usuarioId <= 0 || lista.isEmpty) return;
    try {
      final k = '${usuarioId}_$ubicacion';
      final prev = _clientesCacheMem[k] ?? const <Map<String, dynamic>>[];
      final porId = <int, Map<String, dynamic>>{for (final c in prev) aInt(c['id']): c};
      for (final c in lista) {
        final id = aInt(c['id']);
        if (id != 0) porId[id] = Map<String, dynamic>.from(c);
      }
      final merged = porId.values.toList();
      _clientesCacheMem[k] = merged;
      if (!_discoListo) return;
      final dir = await _cacheDir();
      if (dir == null) return;
      final f = File('${dir.path}/clientes_$k.json');
      await f.writeAsString(jsonEncode({'clientes': merged}), flush: true);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>?> leerClientesCache(int usuarioId, int ubicacion, String q) async {
    if (usuarioId <= 0) return null;
    try {
      final k = '${usuarioId}_$ubicacion';
      var lista = _clientesCacheMem[k];
      if (lista == null && _discoListo) {
        final dir = await _cacheDir();
        if (dir != null) {
          final f = File('${dir.path}/clientes_$k.json');
          if (await f.exists()) {
            final d = jsonDecode(await f.readAsString());
            if (d is Map<String, dynamic>) {
              lista = aListaDeMapas(d['clientes']);
              _clientesCacheMem[k] = lista;
            }
          }
        }
      }
      if (lista == null) return null;
      final needle = q.trim().toLowerCase();
      if (needle.isEmpty) return [for (final c in lista) Map<String, dynamic>.from(c)];
      return [
        for (final c in lista)
          if ([aTexto(c['text']), aTexto(c['customer_name']), aTexto(c['tax_number']), aTexto(c['mobile'])]
              .any((s) => s.toLowerCase().contains(needle)))
            Map<String, dynamic>.from(c),
      ];
    } catch (_) {
      return null;
    }
  }

  /// Devuelve todos los clientes en caché local del POS para [usuarioId] (combinando ubicaciones), como respaldo offline.
  static Future<List<Map<String, dynamic>>> todosClientesCache(int usuarioId) async {
    if (usuarioId <= 0) return const [];
    final porId = <int, Map<String, dynamic>>{};
    final prefijo = '${usuarioId}_';
    for (final e in _clientesCacheMem.entries) {
      if (!e.key.startsWith(prefijo)) continue;
      for (final c in e.value) {
        final id = aInt(c['id']);
        if (id != 0) porId.putIfAbsent(id, () => Map<String, dynamic>.from(c));
      }
    }
    if (_discoListo && ColaPedidosOffline.carpetaDePrueba == null) {
      try {
        final dir = await _cacheDir();
        if (dir != null && await dir.exists()) {
          await for (final ent in dir.list(followLinks: false)) {
            if (ent is! File) continue;
            final nombre = ent.uri.pathSegments.isEmpty ? '' : ent.uri.pathSegments.last;
            if (!nombre.startsWith('clientes_$prefijo') || !nombre.endsWith('.json')) continue;
            try {
              final d = jsonDecode(await ent.readAsString());
              if (d is Map<String, dynamic>) {
                for (final c in aListaDeMapas(d['clientes'])) {
                  final id = aInt(c['id']);
                  if (id != 0) porId.putIfAbsent(id, () => Map<String, dynamic>.from(c));
                }
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    return porId.values.toList();
  }

  /// Actualiza en la caché de clientes del POS un `idTemporal < 0` por su `idReal > 0` tras crearse en el servidor.
  static Future<void> reemplazarClienteTemporalEnCache(
    int usuarioId,
    int idTemporal,
    int idReal, {
    Map<String, dynamic>? datosReales,
  }) async {
    if (usuarioId <= 0 || idTemporal >= 0 || idReal <= 0) return;
    final prefijo = '${usuarioId}_';
    final dir = _discoListo ? await _cacheDir() : null;
    for (final entry in _clientesCacheMem.entries.toList()) {
      if (!entry.key.startsWith(prefijo)) continue;
      var toco = false;
      final nueva = <Map<String, dynamic>>[];
      for (final c in entry.value) {
        if (aInt(c['id']) == idTemporal) {
          toco = true;
          nueva.add(normalizarClienteParaPos({
            ...c,
            ...?datosReales,
            'id': idReal,
          })..remove('_provisional_offline'));
        } else {
          nueva.add(c);
        }
      }
      if (toco) {
        _clientesCacheMem[entry.key] = nueva;
        if (dir != null) {
          try {
            await File('${dir.path}/clientes_${entry.key}.json').writeAsString(jsonEncode({'clientes': nueva}), flush: true);
          } catch (_) {}
        }
      }
    }
  }

  static String _nombreEtiqueta(Map<String, dynamic> ubicPrincipal, String clave, {required bool esMayor, required String fallback}) {
    final lista = aListaDeMapas(ubicPrincipal[esMayor ? 'mayor' : 'detal']);
    for (final e in lista) {
      if (aTexto(e['k']) == clave) {
        final n = aTexto(e['n']).trim();
        if (n.isNotEmpty) return n;
      }
    }
    if (fallback.trim().isNotEmpty) return fallback.trim();
    return clave.isEmpty ? (esMayor ? 'Mayor' : 'Detal') : clave.toUpperCase();
  }

  static List<Map<String, dynamic>> _normalizarListaFiltro(dynamic cruda) {
    final lista = aListaDeMapas(cruda);
    return [
      for (final x in lista)
        {
          'id': x['id'] ?? aTexto(x['nombre']),
          'nombre': aTexto(x['nombre']).isNotEmpty ? aTexto(x['nombre']) : aTexto(x['name']),
        },
    ];
  }

  /// Sintetiza una respuesta compatible con `/pos/inicio` usando los almacenes descargados en [CatalogoOffline].
  static Future<Map<String, dynamic>?> sintetizarInicio({
    required int usuarioId,
    required String tipo,
    int ubicacionPreferida = 0,
  }) async {
    if (usuarioId <= 0 || tipo == 'venta' || !CatalogoOffline.instancia.listoParaConsultar) return null;
    try {
      final resumenes = await CatalogoOffline.instancia.listarResumenes(usuarioId);
      if (resumenes.isEmpty) return null;

      final locId = ubicacionPreferida > 0 && resumenes.containsKey(ubicacionPreferida) ? ubicacionPreferida : resumenes.keys.first;
      final almacen = await CatalogoOffline.instancia.leerAlmacen(usuarioId, locId);
      final resLoc = resumenes[locId]!;

      final ubicaciones = [
        for (final r in resumenes.values) {'id': r.locationId, 'nombre': r.nombre},
      ];
      final inicioCat = almacen?.inicio ?? const <String, dynamic>{};
      final filtros = <String, dynamic>{
        if (inicioCat['categorias'] != null) 'categorias': _normalizarListaFiltro(inicioCat['categorias']),
        if (inicioCat['marcas'] != null) 'marcas': _normalizarListaFiltro(inicioCat['marcas']),
        if (inicioCat['referencias'] != null) 'referencias': _normalizarListaFiltro(inicioCat['referencias']),
        if (inicioCat['vehiculos'] != null) 'vehiculos': inicioCat['vehiculos'],
        if (inicioCat['anios'] != null) 'anios': inicioCat['anios'],
      };

      final nombreTipo = switch (tipo) {
        'cotizacion' => 'Cotización',
        'pop' => 'Solicitud de POP',
        'comodato' => 'Solicitud de comodato',
        _ => 'Nuevo pedido',
      };
      final esPedido = tipo == 'pedido' || tipo == 'cotizacion';

      return {
        'success': true,
        '_offline': true,
        '_sintetizado': true,
        '_offline_en': almacen?.guardadoEn ?? resLoc.guardadoEn,
        'nombre': nombreTipo,
        'ubicacion': locId,
        'ubicaciones': ubicaciones,
        'cambia_ubicacion': ubicaciones.length > 1,
        'puede_crear_cliente': false,
        'puede_editar_cliente': false,
        'puede_descuento': esPedido,
        'puede_dias': esPedido,
        'promociones': esPedido,
        'filtros': filtros,
        'negociacion': {
          'visible': esPedido,
          'condicion': 'contado',
          'moneda': 'divisa',
          'modalidades': modalidadesDeLaWeb,
          'modalidades_credito': const [
            {'clave': 'credito_oficina', 'nombre': 'Crédito oficina'},
          ],
        },
        'impuesto': const {'habilitado': false, 'defecto': 0, 'opciones': []},
      };
    } catch (_) {
      return null;
    }
  }

  /// Consulta productos del catálogo descargado en [CatalogoOffline] y los adapta a tarjetas [ProductoPos].
  static Future<({List<ProductoPos> productos, int pagina, bool hayMas, String guardadoEn})?> consultarProductosPos({
    required int usuarioId,
    required int ubicacion,
    required String termino,
    String filtroCategoria = '',
    String filtroReferencia = '',
    String filtroMarca = '',
    FiltroVehiculo fv = FiltroVehiculo.vacio,
    bool soloPromociones = false,
    int pagina = 1,
    bool esMaterial = false,
  }) async {
    if (usuarioId <= 0 || ubicacion <= 0 || !CatalogoOffline.instancia.listoParaConsultar) return null;
    try {
      final res = await CatalogoOffline.instancia.consultarLocal(
        usuarioId: usuarioId,
        locationId: ubicacion,
        search: termino.trim(),
        conStock: false,
        promo: soloPromociones,
        categoria: int.tryParse(filtroCategoria),
        referencia: filtroReferencia,
        marca: filtroMarca,
        fv: fv,
        page: pagina,
      );
      if (res == null) return null;

      final almacen = await CatalogoOffline.instancia.leerAlmacen(usuarioId, ubicacion);
      final ubicacionesInicio = almacen == null ? const <Map<String, dynamic>>[] : aListaDeMapas(almacen.inicio['ubicaciones']);
      final ubicPrincipal = ubicacionesInicio.where((u) => aInt(u['id']) == ubicacion).firstOrNull ?? const <String, dynamic>{};
      final pdt = aTexto(res['price_detal_type']).isEmpty ? 'pd1' : aTexto(res['price_detal_type']);
      final pmt = aTexto(res['price_mayor_type']).isEmpty ? 'pm1' : aTexto(res['price_mayor_type']);
      final labelDetal = aTexto(res['label_detal']);
      final labelMayor = aTexto(res['label_mayor']);

      final lista = <ProductoPos>[];
      for (final p in aListaDeMapas(res['data'])) {
        final varId = aInt(p['id']);
        if (varId <= 0) continue;
        final prodNombre = aTexto(p['product_name']).trim();
        final varNombre = aTexto(p['variation_name']).trim();
        final tipoProd = aTexto(p['type']).isEmpty ? 'single' : aTexto(p['type']);
        final nombre = [
          prodNombre,
          if (tipoProd == 'variable' && varNombre.isNotEmpty && varNombre.toUpperCase() != 'DUMMY') varNombre,
        ].where((s) => s.isNotEmpty).join(' - ');

        final precios = <Map<String, dynamic>>[];
        final pdMap = aMapa(p['_precios_detal']);
        final pmMap = aMapa(p['_precios_mayor']);
        if (pdMap.isNotEmpty) {
          final claves = pdMap.keys.toList()..sort();
          for (final k in claves) {
            final m = aNumONulo(pdMap[k]);
            if (m != null && m > 0) {
              precios.add({
                'tipo': k,
                'nombre': _nombreEtiqueta(ubicPrincipal, k, esMayor: false, fallback: k == pdt ? labelDetal : k.toUpperCase()),
                'monto': m,
              });
            }
          }
        } else {
          final pd = aNumONulo(p['price_detal']);
          if (pd != null && pd > 0) {
            precios.add({'tipo': pdt, 'nombre': labelDetal.isEmpty ? 'Detal' : labelDetal, 'monto': pd});
          }
        }

        if (pmMap.isNotEmpty) {
          final claves = pmMap.keys.toList()..sort();
          for (final k in claves) {
            final m = aNumONulo(pmMap[k]);
            if (m != null && m > 0) {
              precios.add({
                'tipo': k,
                'nombre': _nombreEtiqueta(ubicPrincipal, k, esMayor: true, fallback: k == pmt ? labelMayor : k.toUpperCase()),
                'monto': m,
              });
            }
          }
        } else {
          final pm = aNumONulo(p['price_mayor']);
          if (pm != null && pm > 0) {
            precios.add({'tipo': pmt, 'nombre': labelMayor.isEmpty ? 'Mayor' : labelMayor, 'monto': pm});
          }
        }

        final esCombo = tipoProd == 'combo' || aBool(p['combo']);
        final stock = p['stock'] == null ? null : aNum(p['stock']);
        final resvCola = aNum(p['reservado_cola']);
        final costoInterno = aNumONulo(pdMap['pd1']) ?? aNumONulo(p['price_detal']) ?? aNumONulo(p['costo']);

        lista.add(
          ProductoPos.desde({
            'variation_id': varId,
            'product_id': aInt(p['product_id']),
            'nombre': nombre.isEmpty ? aTexto(p['nombre']) : nombre,
            'sku': aTexto(p['sub_sku']).isNotEmpty ? aTexto(p['sub_sku']) : aTexto(p['sku']),
            'tipo': tipoProd,
            'imagen': aTexto(p['image_url']).isNotEmpty ? aTexto(p['image_url']) : aTexto(p['imagen']),
            'maneja_stock': p['maneja_stock'] ?? (stock != null),
            'stock': stock,
            'stock_texto': aTexto(p['stock_texto']).isNotEmpty
                ? aTexto(p['stock_texto'])
                : (stock == null ? '' : (stock == stock.roundToDouble() ? '${stock.round()}' : stock.toStringAsFixed(2))),
            'unidad': aTexto(p['unidad']),
            'precios': precios,
            'combo': esCombo,
            if (esCombo) 'precio_combo': aNumONulo(p['price_detal']) ?? aNumONulo(p['precio_combo']),
            'agotado': false,
            'solo_cotizar': aBool(p['solo_cotizar']) || (resvCola > 0 && !esCombo && stock != null && stock <= 0),
            if (esMaterial && costoInterno != null) 'costo': costoInterno,
          }),
        );
      }

      final pagActual = aInt(res['current_page']) > 0 ? aInt(res['current_page']) : pagina;
      final ultima = aInt(res['last_page']) > 0 ? aInt(res['last_page']) : 1;
      return (
        productos: lista,
        pagina: pagActual,
        hayMas: pagActual < ultima,
        guardadoEn: aTexto(res['_offline_en']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Convierte un cliente de visita o cartera al shape que usa `PosEstado.cliente`.
  static Map<String, dynamic> normalizarClienteParaPos(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final nombre = aTexto(c['customer_name']).trim().isNotEmpty
        ? aTexto(c['customer_name']).trim()
        : aTexto(c['nombre']).trim();
    final doc = aTexto(c['tax_number']).trim().isNotEmpty
        ? aTexto(c['tax_number']).trim()
        : (aTexto(c['rif']).trim().isNotEmpty ? aTexto(c['rif']).trim() : aTexto(c['ci']).trim());
    final textExistente = aTexto(c['text']).trim();
    final text = textExistente.isNotEmpty
        ? textExistente
        : (doc.isNotEmpty && nombre.isNotEmpty ? '$nombre ($doc)' : nombre);
    final tel = aTexto(c['mobile']).trim().isNotEmpty ? aTexto(c['mobile']).trim() : aTexto(c['telefono']).trim();
    final dir = aTexto(c['address_line_1']).trim().isNotEmpty ? aTexto(c['address_line_1']).trim() : aTexto(c['direccion']).trim();
    return {
      ...c,
      if (id != 0) 'id': id,
      if (text.isNotEmpty) 'text': text,
      if (nombre.isNotEmpty) 'customer_name': nombre,
      if (doc.isNotEmpty) 'tax_number': doc,
      if (tel.isNotEmpty) 'mobile': tel,
      if (dir.isNotEmpty) 'address_line_1': dir,
    };
  }

  /// Busca clientes offline usando la cartera descargada por `VisitasOffline` en la Fase 3.
  /// Devuelve `null` si no existe cartera descargada todavía.
  static Future<List<Map<String, dynamic>>?> buscarClientesLocal({
    required int usuarioId,
    required String q,
  }) async {
    if (usuarioId <= 0) return null;
    try {
      final r = await VisitasOffline.instancia.consultarClientesLocal(
        usuarioId,
        buscar: q.trim(),
        pagina: 1,
        porPagina: 30,
      );
      if (r == null) return null;
      final out = <Map<String, dynamic>>[];
      for (final c in aListaDeMapas(r['clientes'])) {
        final id = aInt(c['id']);
        if (id == 0) continue;
        final norm = normalizarClienteParaPos(c);
        norm['balance'] = c['balance'] ?? aNum(c['vencido_monto']);
        out.add(norm);
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  static double _redondear2(double v) => (v * 100).roundToDouble() / 100;

  /// Estima localmente las líneas y totales del carrito usando los precios descargados cuando no hay red.
  static Map<String, dynamic> calcularCarritoEstimado({
    required List<LineaPos> lineas,
    String moneda = 'divisa',
    required double descuentoPct,
    required String? modoDescuento,
    required double? desc1Pct,
    required int? taxRateId,
    required List<Map<String, dynamic>> opcionesImpuesto,
    required bool puedeDescuento,
  }) {
    final esMixta = moneda == 'mixta';
    var modoEfectivo = modoDescuento ?? 'ninguno';
    if (esMixta && modoEfectivo == 'general') modoEfectivo = 'producto';
    final lineasCalc = <Map<String, dynamic>>[];
    var subtotal = 0.0;
    var tramoBcv = 0.0;
    var tramoDivisa = 0.0;
    var unidades = 0.0;

    for (final l in lineas) {
      final p = l.producto;
      final precios = p.precios;
      Map<String, dynamic>? elegida;
      if (precios.isNotEmpty) {
        if (l.tipoPrecio != null && l.tipoPrecio!.isNotEmpty) {
          elegida = precios.where((o) => aTexto(o['tipo']) == l.tipoPrecio).firstOrNull;
        }
        elegida ??= precios.first;
      }

      final baseUnit = p.combo
          ? (p.precioCombo ?? (elegida != null ? aNum(elegida['monto']) : (p.precioFicha ?? 0)))
          : (elegida != null ? aNum(elegida['monto']) : (p.precioFicha ?? 0));

      var pctLinea = 0.0;
      if (modoEfectivo == 'producto' && (l.dtoPct ?? 0) > 0) {
        pctLinea = l.dtoPct!.clamp(0, 100);
      } else if (modoEfectivo == 'general' && (desc1Pct ?? 0) > 0) {
        pctLinea = desc1Pct!.clamp(0, 100);
      }

      final precioFinal = _redondear2(baseUnit * (1 - pctLinea / 100));
      final descUnit = _redondear2(baseUnit - precioFinal);
      final totalLinea = _redondear2(precioFinal * l.cantidad);
      subtotal += totalLinea;
      final monLinea = esMixta ? l.negociacionMoneda : moneda;
      if (monLinea == 'bcv') {
        tramoBcv += totalLinea;
      } else {
        tramoDivisa += totalLinea;
      }
      unidades += l.cantidad;

      final tipoElegido = elegida != null ? aTexto(elegida['tipo']) : '';
      final opciones = [
        for (final o in precios)
          {
            'tipo': aTexto(o['tipo']),
            'nombre': aTexto(o['nombre']),
            'precio': aNum(o['monto']),
            'clase': aTexto(o['tipo']).startsWith('pm') ? 'mayor' : 'detal',
            'elegido': aTexto(o['tipo']) == tipoElegido,
          },
      ];

      lineasCalc.add({
        'variation_id': p.variationId,
        'precio': precioFinal,
        'precio_lista': baseUnit,
        'total': totalLinea,
        'negociacion_moneda': monLinea,
        'opciones': opciones,
        'empaques': const <Map<String, dynamic>>[],
        'descuento': {'pct': pctLinea, 'monto': _redondear2(descUnit * l.cantidad)},
        'dto': {
          'pct': pctLinea,
          'tope': 100,
          'casilla': puedeDescuento && modoEfectivo == 'producto',
          'manual': l.dtoPct != null,
        },
        'dto2': const {'pct': 0, 'tope': 0, 'casilla': false},
      });
    }

    subtotal = _redondear2(subtotal);
    final bloqueado = esMixta ? 'mixta' : (modoEfectivo == 'general' || modoEfectivo == 'producto' ? modoEfectivo : '');
    final pctCabecera = bloqueado.isEmpty && puedeDescuento ? descuentoPct.clamp(0.0, 100.0) : 0.0;
    final montoDesc = _redondear2(subtotal * (pctCabecera / 100));
    final trasDesc = _redondear2(subtotal - montoDesc);

    var taxPct = 0.0;
    var taxNombre = '';
    if (taxRateId != null && taxRateId > 0) {
      final opTax = opcionesImpuesto.where((o) => aInt(o['id']) == taxRateId).firstOrNull;
      if (opTax != null) {
        taxPct = aNum(opTax['pct']);
        taxNombre = aTexto(opTax['nombre']);
      }
    }
    final montoImpuesto = _redondear2(trasDesc * (taxPct / 100));
    final total = _redondear2(trasDesc + montoImpuesto);
    Map<String, double>? tramos;
    if (esMixta) {
      var bcv = _redondear2(tramoBcv);
      var div = _redondear2(tramoDivisa);
      final suma = _redondear2(bcv + div);
      if (total > 0 && suma > 0 && (total - suma).abs() > 0.01) {
        bcv = _redondear2(total * (bcv / suma));
        div = _redondear2(total - bcv);
      }
      tramos = {'bcv': bcv, 'divisa': div};
    }

    return {
      '_estimado_offline': true,
      'lineas': lineasCalc,
      'unidades': unidades,
      'subtotal': subtotal,
      'tramos': tramos,
      'descuento': {
        'pct': pctCabecera,
        'monto': montoDesc,
        if (bloqueado.isNotEmpty) 'bloqueado': bloqueado,
        'editable': puedeDescuento && bloqueado.isEmpty,
      },
      'descuentos': {
        'visible': puedeDescuento,
        'modo': modoEfectivo,
        'modos': esMixta ? const ['ninguno', 'producto'] : const ['ninguno', 'producto', 'general'],
        'automatico': const {'puede': false, 'activo': false},
        'desc1': {
          'visible': puedeDescuento && modoEfectivo == 'general',
          'pct': desc1Pct ?? 0,
          'tope': 100,
          'del_dia': false,
        },
        'especial': const {'marcado': false, 'activo': false, 'pct': 0, 'tope': 0},
        'pronto_pago': const {'monto': 0},
        if (modoEfectivo == 'general' && (desc1Pct ?? 0) > 0) 'general_pct': desc1Pct,
      },
      'impuesto': {
        'pct': taxPct,
        'nombre': taxNombre,
        'monto': montoImpuesto,
      },
      'total': total,
      'errores': const <String>[],
    };
  }
}
