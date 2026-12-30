import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'clientes_nuevos_offline.dart';

/// Solicitud de ficha de crédito guardada en el teléfono cuando no hay señal o el cliente aún es provisional (`clienteId < 0`).
class FichaCreditoPendiente {
  FichaCreditoPendiente({
    required this.clave,
    required this.usuarioId,
    required this.clienteId,
    required this.clienteNombre,
    required this.camposPost,
    required this.fichaMapa,
    required this.estadoMapa,
    required this.timestampMs,
    this.intentos = 0,
    this.ultimoError,
  });

  factory FichaCreditoPendiente.fromJson(Map<String, dynamic> j) {
    final camposRaw = aMapa(j['campos_post']);
    return FichaCreditoPendiente(
      clave: aTexto(j['clave']),
      usuarioId: aInt(j['usuario_id']),
      clienteId: aInt(j['cliente_id']),
      clienteNombre: aTexto(j['cliente_nombre']),
      camposPost: <String, String>{
        for (final e in camposRaw.entries) e.key: aTexto(e.value),
      },
      fichaMapa: aMapa(j['ficha_mapa']),
      estadoMapa: aMapa(j['estado_mapa']),
      timestampMs: aInt(j['timestamp_ms']),
      intentos: aInt(j['intentos']),
      ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
    );
  }

  final String clave;
  final int usuarioId;
  int clienteId;
  String clienteNombre;
  final Map<String, String> camposPost;
  final Map<String, dynamic> fichaMapa;
  final Map<String, dynamic> estadoMapa;
  final int timestampMs;
  int intentos;
  String? ultimoError;

  String get horaCorta {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  int get requisitosLlenos => aInt(estadoMapa['llenos']);
  int get requisitosTotal => aInt(estadoMapa['total']) > 0 ? aInt(estadoMapa['total']) : 9;

  Map<String, dynamic> toJson() => {
        'clave': clave,
        'usuario_id': usuarioId,
        'cliente_id': clienteId,
        'cliente_nombre': clienteNombre,
        'campos_post': camposPost,
        'ficha_mapa': fichaMapa,
        'estado_mapa': estadoMapa,
        'timestamp_ms': timestampMs,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola offline persistente para «📝 Ficha de crédito» (`POST /clientes/{id}/ficha-credito`).
///
/// - Mantiene como máximo 1 ficha pendiente por `(usuarioId, clienteId)` (guardar de nuevo actualiza la pendiente).
/// - Sobrepone los datos pendientes en vivo sobre `GET /rutas/chat/ficha/{cliente}` para poder editar y exportar PDF A4 offline.
/// - Si el cliente fue creado sin señal (`clienteId < 0`), actualiza automáticamente `clienteId` cuando `ColaClientesNuevosOffline` obtiene el ID definitivo.
class ColaFichaCreditoOffline {
  ColaFichaCreditoOffline._();

  static final ColaFichaCreditoOffline instancia = ColaFichaCreditoOffline._();

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static String claveBandera(int uid) => 'u${uid}_hay_fichas_credito_cola';

  final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  final Map<int, List<FichaCreditoPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  Directory? _dirResuelto;
  Future<int>? _syncEnCurso;
  bool puedeHaberPendientes = false;

  bool get tieneAlmacenListo => puedeHaberPendientes || carpetaDePrueba != null;

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/fichas_credito_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String clave) => 'u_${uid}_$clave.json';

  Future<void> _escribirItem(Directory dir, FichaCreditoPendiente item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.clave)}');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(item.toJson()), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _borrarArchivo(Directory dir, int uid, String clave) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(uid, clave)}');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _sincronizarBandera(int uid, AlmacenLocal? local) async {
    final hay = (_porUsuario[uid]?.isNotEmpty ?? false);
    puedeHaberPendientes = _porUsuario.values.any((l) => l.isNotEmpty);
    if (local != null && uid > 0) {
      await local.guardar(claveBandera(uid), hay ? '1' : '');
    }
  }

  List<FichaCreditoPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<FichaCreditoPendiente>.unmodifiable(l);
  }

  FichaCreditoPendiente? pendienteEnMemoriaDeCliente(int uid, int clienteId) {
    if (uid <= 0 || clienteId == 0) return null;
    final l = _porUsuario[uid];
    if (l == null || l.isEmpty) return null;
    return l.where((x) => x.clienteId == clienteId).lastOrNull;
  }

  Future<FichaCreditoPendiente?> buscarPorCliente(
    int uid,
    int clienteId, {
    AlmacenLocal? local,
  }) async {
    if (uid <= 0 || clienteId == 0) return null;
    await cargar(uid, local: local);
    return pendienteEnMemoriaDeCliente(uid, clienteId);
  }

  /// Sobrepone los datos de una ficha en cola sobre la respuesta de `GET /rutas/chat/ficha/{cliente}`.
  static Map<String, dynamic> aplicarSobreDatosFicha(
    Map<String, dynamic> base,
    FichaCreditoPendiente pend,
  ) {
    return <String, dynamic>{
      ...base,
      'ficha_disponible': true,
      'ficha_puede_llenar': base.containsKey('ficha_puede_llenar') ? base['ficha_puede_llenar'] : true,
      'ficha_credito': <String, dynamic>{
        ...aMapa(base['ficha_credito']),
        ...pend.fichaMapa,
        '_pendiente_offline': true,
      },
      'ficha_estado': <String, dynamic>{
        ...pend.estadoMapa,
        'pendiente_offline': true,
      },
    };
  }

  Future<List<FichaCreditoPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
    if (uid <= 0) return const [];
    if (_cargados.contains(uid)) return pendientesDe(uid);
    if (local != null && !puedeHaberPendientes && carpetaDePrueba == null) {
      final flag = await local.leer(claveBandera(uid));
      if (flag != '1') {
        _cargados.add(uid);
        _porUsuario[uid] = [];
        return const [];
      }
      puedeHaberPendientes = true;
    }
    final lista = <FichaCreditoPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = FichaCreditoPendiente.fromJson(j);
            if (item.usuarioId == uid && item.clave.isNotEmpty && item.clienteId != 0) {
              lista.add(item);
            }
          }
        } catch (_) {}
      }
    }
    lista.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _porUsuario[uid] = lista;
    _cargados.add(uid);
    await _sincronizarBandera(uid, local);
    return pendientesDe(uid);
  }

  /// Guarda o reemplaza la ficha de crédito pendiente para `(usuarioId, clienteId)`.
  Future<FichaCreditoPendiente> encolar({
    required int usuarioId,
    required int clienteId,
    required String clienteNombre,
    required Map<String, String> camposPost,
    required Map<String, dynamic> fichaMapa,
    required Map<String, dynamic> estadoMapa,
    AlmacenLocal? local,
  }) async {
    await cargar(usuarioId, local: local);
    final actual = _porUsuario.putIfAbsent(usuarioId, () => []);
    final dir = await _baseDir();

    // Si ya había una ficha pendiente para este mismo cliente, reutilizamos su clave para sobrescribirla limpia.
    final previoIdx = actual.indexWhere((x) => x.clienteId == clienteId);
    final clave = previoIdx >= 0 ? actual[previoIdx].clave : nuevoUuid();
    if (previoIdx >= 0) {
      actual.removeAt(previoIdx);
    }

    final item = FichaCreditoPendiente(
      clave: clave,
      usuarioId: usuarioId,
      clienteId: clienteId,
      clienteNombre: clienteNombre.trim(),
      camposPost: Map<String, String>.from(camposPost),
      fichaMapa: Map<String, dynamic>.from(fichaMapa),
      estadoMapa: Map<String, dynamic>.from(estadoMapa),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(usuarioId);
    puedeHaberPendientes = true;

    if (dir != null) await _escribirItem(dir, item);
    await _sincronizarBandera(usuarioId, local);
    cambios.value++;
    return item;
  }

  Future<void> eliminar(int uid, String clave, {AlmacenLocal? local}) async {
    _porUsuario[uid]?.removeWhere((x) => x.clave == clave);
    final dir = await _baseDir();
    if (dir != null) await _borrarArchivo(dir, uid, clave);
    await _sincronizarBandera(uid, local);
    cambios.value++;
  }

  /// Reescribe `clienteId` cuando un cliente creado sin señal (`idTemporal < 0`) obtiene su ID definitivo en el servidor.
  Future<void> reemplazarClienteTemporal(
    int uid,
    int idTemporal,
    int idReal, {
    String? nombreReal,
    AlmacenLocal? local,
  }) async {
    if (uid <= 0 || idTemporal >= 0 || idReal <= 0) return;
    await cargar(uid, local: local);
    final actual = _porUsuario[uid];
    if (actual == null || actual.isEmpty) return;
    final dir = await _baseDir();
    var cambio = false;
    for (final item in actual) {
      if (item.clienteId == idTemporal) {
        item.clienteId = idReal;
        if (nombreReal != null && nombreReal.trim().isNotEmpty && item.clienteNombre.isEmpty) {
          item.clienteNombre = nombreReal.trim();
        }
        item.ultimoError = null;
        if (dir != null) await _escribirItem(dir, item);
        cambio = true;
      }
    }
    if (cambio) cambios.value++;
  }

  /// Envía las fichas de crédito pendientes al servidor en orden cronológico.
  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) {
    if (uid <= 0) return Future<int>.value(0);
    if (_syncEnCurso != null) return _syncEnCurso!;
    final tarea = _sincronizarInterno(api, uid, local: local);
    _syncEnCurso = tarea.whenComplete(() => _syncEnCurso = null);
    return _syncEnCurso!;
  }

  Future<int> _sincronizarInterno(Api api, int uid, {AlmacenLocal? local}) async {
    await cargar(uid, local: local);
    if (pendientesDe(uid).any((x) => x.clienteId < 0)) {
      try {
        await ColaClientesNuevosOffline.instancia.sincronizar(api, uid, local: local);
      } catch (_) {}
    }
    final copia = List<FichaCreditoPendiente>.of(pendientesDe(uid));
    if (copia.isEmpty) return 0;

    final dir = await _baseDir();
    var subidas = 0;

    for (final item in copia) {
      if (item.clienteId < 0) {
        item.ultimoError = 'Esperando a que se registre el cliente nuevo en el servidor.';
        if (dir != null) await _escribirItem(dir, item);
        cambios.value++;
        continue;
      }
      try {
        final res = exigirExito(await api.post('/clientes/${item.clienteId}/ficha-credito', item.camposPost));
        final cache = api.cacheOffline;
        if (cache != null) {
          final rutaFicha = '/rutas/chat/ficha/${item.clienteId}';
          final previo = await cache.leer(rutaFicha, null);
          if (previo != null) {
            final act = <String, dynamic>{
              ...previo.datos,
              if (res['estado'] is Map) 'ficha_estado': aMapa(res['estado']),
              if (res['ficha'] is Map) 'ficha_credito': aMapa(res['ficha']),
              if (res.containsKey('credito'))
                'ficha_credito_aprobado': res['credito'] is Map ? aMapa(res['credito']) : null,
            };
            await cache.guardar(rutaFicha, null, act);
          }
        }
        await eliminar(uid, item.clave, local: local);
        subidas++;
      } on ApiError catch (e) {
        if (e.sinRed || e.status >= 500 || e.status == 429) {
          item.ultimoError = e.avisoCorto;
          if (dir != null) await _escribirItem(dir, item);
          cambios.value++;
          break;
        }
        item.intentos++;
        item.ultimoError = e.mensaje;
        if (dir != null) await _escribirItem(dir, item);
        cambios.value++;
      } catch (e) {
        item.ultimoError = '$e';
        if (dir != null) await _escribirItem(dir, item);
        cambios.value++;
        break;
      }
    }
    return subidas;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    puedeHaberPendientes = false;
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
    cambios.value++;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._dirResuelto = null;
    instancia._syncEnCurso = null;
    instancia.puedeHaberPendientes = false;
    carpetaDePrueba = null;
  }
}
