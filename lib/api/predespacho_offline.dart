import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'compresor_fotos_offline.dart';

/// Predespacho (de pedido o transferencia) guardado o confirmado sin conexión, con sus líneas marcadas y fotos copiadas
/// en carpeta privada, listo para sincronizarse automáticamente al volver la señal.
class PredespachoPendiente {
  PredespachoPendiente({
    required this.usuarioId,
    required this.esTraslado,
    required this.entidadId,
    required this.folio,
    this.clienteODestino = '',
    required this.confirmar,
    required this.marcas,
    required this.lineasJson,
    this.notas = '',
    required this.fotosFactura,
    required this.fotosProductos,
    required this.timestampMs,
    required this.creadoEnIso,
    this.intentos = 0,
    this.ultimoError,
  });

  factory PredespachoPendiente.fromJson(Map<String, dynamic> j) => PredespachoPendiente(
        usuarioId: aInt(j['usuario_id']),
        esTraslado: aBool(j['es_traslado']),
        entidadId: aInt(j['entidad_id']),
        folio: aTexto(j['folio']),
        clienteODestino: aTexto(j['cliente_o_destino']),
        confirmar: aBool(j['confirmar']),
        marcas: {
          for (final e in aMapa(j['marcas']).entries)
            if (aInt(e.key) > 0) aInt(e.key): aBool(e.value),
        },
        lineasJson: aTexto(j['lineas_json']),
        notas: aTexto(j['notas']),
        fotosFactura: [
          if (j['fotos_factura'] is List)
            for (final p in j['fotos_factura'] as List)
              if (aTexto(p).isNotEmpty) aTexto(p),
        ],
        fotosProductos: [
          if (j['fotos_productos'] is List)
            for (final p in j['fotos_productos'] as List)
              if (aTexto(p).isNotEmpty) aTexto(p),
        ],
        timestampMs: aInt(j['timestamp_ms']),
        creadoEnIso: aTexto(j['creado_en_iso']),
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final int usuarioId;
  final bool esTraslado;
  final int entidadId;
  final String folio;
  final String clienteODestino;

  /// `true` = predespacho completo con fotos listo para pasar a Verificación (`confirmar=1`);
  /// `false` = avance parcial de checks/notas (`confirmar=0`).
  final bool confirmar;
  final Map<int, bool> marcas;
  final String lineasJson;
  final String notas;
  final List<String> fotosFactura;
  final List<String> fotosProductos;
  final int timestampMs;
  final String creadoEnIso;
  int intentos;
  String? ultimoError;

  static String armarClave({required bool esTraslado, required int entidadId}) =>
      '${esTraslado ? 'tr' : 'ped'}_$entidadId';

  String get clave => armarClave(esTraslado: esTraslado, entidadId: entidadId);

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'es_traslado': esTraslado,
        'entidad_id': entidadId,
        'folio': folio,
        'cliente_o_destino': clienteODestino,
        'confirmar': confirmar,
        'marcas': {for (final e in marcas.entries) '${e.key}': e.value ? 1 : 0},
        'lineas_json': lineasJson,
        'notas': notas,
        'fotos_factura': fotosFactura,
        'fotos_productos': fotosProductos,
        'timestamp_ms': timestampMs,
        'creado_en_iso': creadoEnIso,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente y liviana de predespachos (pedidos y transferencias) preparados sin internet.
class ColaPredespachoOffline {
  ColaPredespachoOffline._();

  static final ColaPredespachoOffline instancia = ColaPredespachoOffline._();

  static String claveBandera(int uid) => 'u${uid}_hay_predespacho_cola';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static bool get enModoPrueba => carpetaDePrueba != null;

  Directory? _dirResuelto;
  final Map<int, List<PredespachoPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  final Set<int> _sincronizando = {};
  bool puedeHaberPendientes = false;
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  @visibleForTesting
  static void reiniciarParaPruebas() {
    carpetaDePrueba = null;
    instancia._dirResuelto = null;
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._sincronizando.clear();
    instancia.puedeHaberPendientes = false;
    instancia.cambios.value = 0;
  }

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/predespacho_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String clave) => 'u_${uid}_$clave.json';

  Future<void> _escribirItem(Directory dir, PredespachoPendiente item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.clave)}');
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

  List<PredespachoPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<PredespachoPendiente>.unmodifiable(l);
  }

  PredespachoPendiente? buscar(int uid, {required bool esTraslado, required int entidadId}) {
    if (uid <= 0 || entidadId <= 0) return null;
    final k = PredespachoPendiente.armarClave(esTraslado: esTraslado, entidadId: entidadId);
    for (final x in pendientesDe(uid)) {
      if (x.clave == k) return x;
    }
    return null;
  }

  Future<List<PredespachoPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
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
    final lista = <PredespachoPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = PredespachoPendiente.fromJson(j);
            if (item.usuarioId == uid && item.entidadId > 0) lista.add(item);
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

  /// Copia fotos a la carpeta privada de predespacho offline para que Android no las limpie de la caché temporal.
  Future<List<String>> copiarFotos(
    int uid, {
    required String clave,
    required String prefijo,
    required List<File> archivos,
  }) async {
    if (archivos.isEmpty) return const [];
    final dir = await _baseDir();
    if (dir == null) return [for (final f in archivos) f.path];
    final dirFotos = Directory('${dir.path}/fotos');
    if (!await dirFotos.exists()) await dirFotos.create(recursive: true);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final rutas = <String>[];
    for (var i = 0; i < archivos.length; i++) {
      final origen = archivos[i];
      if (origen.path.contains('predespacho_offline')) {
        rutas.add(origen.path);
        continue;
      }
      final destino = File('${dirFotos.path}/u_${uid}_${clave}_${prefijo}_${ts}_$i.jpg');
      try {
        await copiarFotoOptimizada(origen, destino.path);
        rutas.add(destino.path);
      } catch (_) {
        rutas.add(origen.path);
      }
    }
    return rutas;
  }

  Future<PredespachoPendiente> encolar(PredespachoPendiente item, {AlmacenLocal? local}) async {
    await cargar(item.usuarioId, local: local);
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    PredespachoPendiente? anterior;
    for (final x in actual) {
      if (x.clave == item.clave) {
        anterior = x;
        break;
      }
    }
    actual.removeWhere((x) => x.clave == item.clave);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(item.usuarioId);
    puedeHaberPendientes = true;

    final dir = await _baseDir();
    if (dir != null) {
      await _escribirItem(dir, item);
      if (anterior != null) {
        final nuevas = {...item.fotosFactura, ...item.fotosProductos};
        for (final vieja in [...anterior.fotosFactura, ...anterior.fotosProductos]) {
          if (!nuevas.contains(vieja)) await _borrarFotoPropia(vieja);
        }
      }
    }
    await _sincronizarBandera(item.usuarioId, local);
    cambios.value++;
    return item;
  }

  Future<void> _borrarFotoPropia(String ruta) async {
    if (!ruta.contains('predespacho_offline') &&
        (carpetaDePrueba == null || !ruta.startsWith(carpetaDePrueba!.path))) {
      return;
    }
    try {
      final f = File(ruta);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> eliminar(
    int uid, {
    required bool esTraslado,
    required int entidadId,
    AlmacenLocal? local,
  }) async {
    final clave = PredespachoPendiente.armarClave(esTraslado: esTraslado, entidadId: entidadId);
    await eliminarPorClave(uid, clave, local: local);
  }

  Future<void> eliminarPorClave(int uid, String clave, {AlmacenLocal? local}) async {
    final lista = _porUsuario[uid];
    PredespachoPendiente? quitado;
    if (lista != null) {
      for (final x in lista) {
        if (x.clave == clave) {
          quitado = x;
          break;
        }
      }
      lista.removeWhere((x) => x.clave == clave);
    }
    final dir = await _baseDir();
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_nombreArchivo(uid, clave)}');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    if (quitado != null) {
      final restantes = <String>{
        for (final otro in (_porUsuario[uid] ?? const <PredespachoPendiente>[])) ...[
          ...otro.fotosFactura,
          ...otro.fotosProductos,
        ],
      };
      for (final r in [...quitado.fotosFactura, ...quitado.fotosProductos]) {
        if (!restantes.contains(r)) await _borrarFotoPropia(r);
      }
    }
    await _sincronizarBandera(uid, local);
    cambios.value++;
  }

  /// Sincroniza en orden cronológico todos los avances y predespachos confirmados de [uid].
  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0 || _sincronizando.contains(uid)) return 0;
    await cargar(uid, local: local);
    final cola = List<PredespachoPendiente>.from(_porUsuario[uid] ?? const []);
    if (cola.isEmpty) return 0;

    _sincronizando.add(uid);
    var enviados = 0;
    try {
      final dir = await _baseDir();
      for (final item in cola) {
        try {
          if (!item.confirmar) {
            final rutaAvance = item.esTraslado
                ? '/mi-panel/proceso/traslado/${item.entidadId}/apartar'
                : '/sales-order/${item.entidadId}/apartar';
            exigirExito(await api.post(rutaAvance, {
              'lineas': item.lineasJson,
              'notas': item.notas,
              'confirmar': '0',
            }));
            // Si no tenía fotos locales tomadas aún, el avance ya quedó en el servidor y limpiamos el borrador.
            if (item.fotosFactura.isEmpty && item.fotosProductos.isEmpty) {
              await eliminarPorClave(uid, item.clave, local: local);
            }
            enviados++;
            continue;
          }

          final facturas = [
            for (final p in item.fotosFactura)
              if (File(p).existsSync()) File(p),
          ];
          final productos = [
            for (final p in item.fotosProductos)
              if (File(p).existsSync()) File(p),
          ];
          if (facturas.isEmpty || productos.isEmpty) {
            item.intentos++;
            item.ultimoError = 'Faltan fotos locales de factura o productos. Ábrelo para completarlas.';
            if (dir != null) await _escribirItem(dir, item);
            cambios.value++;
            continue;
          }

          final rutaConfirmar = item.esTraslado
              ? '/mi-panel/proceso/traslado/${item.entidadId}/apartar'
              : '/mi-panel/proceso/${item.entidadId}/apartar';
          exigirExito(await api.enviarConArchivos(
            rutaConfirmar,
            campos: {
              'lineas': item.lineasJson,
              'notas': item.notas,
              'confirmar': '1',
            },
            archivos: [
              for (var i = 0; i < facturas.length; i++)
                (
                  campo: facturas.length > 1 ? 'foto_factura[]' : 'foto_factura',
                  archivo: facturas[i],
                  nombre: facturas.length > 1 ? 'factura${i + 1}.jpg' : 'factura.jpg',
                  tipo: 'image/jpeg',
                ),
              for (var i = 0; i < productos.length; i++)
                (
                  campo: 'fotos[]',
                  archivo: productos[i],
                  nombre: 'foto${i + 1}.jpg',
                  tipo: 'image/jpeg',
                ),
            ],
          ));
          await eliminarPorClave(uid, item.clave, local: local);
          enviados++;
        } on ApiError catch (e) {
          if (e.sinRed || e.status >= 500 || e.status == 429) {
            break;
          }
          item.intentos++;
          item.ultimoError = e.mensaje;
          if (dir != null) await _escribirItem(dir, item);
          cambios.value++;
        }
      }
    } finally {
      _sincronizando.remove(uid);
    }
    return enviados;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    puedeHaberPendientes = false;
    final dir = await _baseDir();
    if (dir != null) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
    cambios.value++;
  }
}
