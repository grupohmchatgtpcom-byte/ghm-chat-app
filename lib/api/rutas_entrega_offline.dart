import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'compresor_fotos_offline.dart';

/// Resultado de parada de ruta (`entregar`, `posponer` por cerrado/no contesta, o `no_entregada`) registrado por el
/// chofer cuando no hay señal en la calle, con fotos comprimidas en carpeta privada para subirse solo al reconectar.
class EntregaRutaPendiente {
  EntregaRutaPendiente({
    required this.usuarioId,
    required this.rutaId,
    required this.paradaId,
    required this.pedidoId,
    this.esTraslado = false,
    required this.cliente,
    this.documento = '',
    required this.accion,
    this.motivoTipo = '',
    this.motivo = '',
    this.notas = '',
    this.fotoFirmada = '',
    required this.fotos,
    this.lat,
    this.lng,
    this.horaHecho = '',
    required this.creadoEnIso,
    required this.timestampMs,
    this.intentos = 0,
    this.ultimoError,
  });

  factory EntregaRutaPendiente.fromJson(Map<String, dynamic> j) => EntregaRutaPendiente(
        usuarioId: aInt(j['usuario_id']),
        rutaId: aInt(j['ruta_id']),
        paradaId: aInt(j['parada_id']),
        pedidoId: aInt(j['pedido_id']),
        esTraslado: aBool(j['es_traslado']),
        cliente: aTexto(j['cliente']),
        documento: aTexto(j['documento']),
        accion: aTexto(j['accion']).isEmpty ? 'entregar' : aTexto(j['accion']),
        motivoTipo: aTexto(j['motivo_tipo']),
        motivo: aTexto(j['motivo']),
        notas: aTexto(j['notas']),
        fotoFirmada: aTexto(j['foto_firmada']),
        fotos: [
          if (j['fotos'] is List)
            for (final f in j['fotos'] as List)
              if (aTexto(f).isNotEmpty) aTexto(f),
        ],
        lat: j['lat'] == null ? null : aNum(j['lat']),
        lng: j['lng'] == null ? null : aNum(j['lng']),
        horaHecho: aTexto(j['hora_hecho']),
        creadoEnIso: aTexto(j['creado_en_iso']),
        timestampMs: aInt(j['timestamp_ms']),
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final int usuarioId;
  final int rutaId;
  final int paradaId;
  final int pedidoId;
  final bool esTraslado;
  final String cliente;
  final String documento;

  /// `'entregar' | 'posponer' | 'no_entregada'`
  final String accion;

  /// `'cerrado' | 'no_contesta'` cuando [accion] es `'posponer'`.
  final String motivoTipo;

  /// Motivo descriptivo cuando [accion] es `'no_entregada'`.
  final String motivo;
  final String notas;
  final String fotoFirmada;
  final List<String> fotos;
  final double? lat;
  final double? lng;
  final String horaHecho;
  final String creadoEnIso;
  final int timestampMs;
  int intentos;
  String? ultimoError;

  static String armarClave(int paradaId) => 'par_$paradaId';

  String get clave => armarClave(paradaId);

  String get estadoVirtual => switch (accion) {
        'entregar' => 'entregada',
        'posponer' => 'pospuesta',
        _ => 'no_entregada',
      };

  String get etiquetaAccion => switch (accion) {
        'entregar' => 'Entrega completada',
        'posponer' => motivoTipo == 'no_contesta' ? 'Cliente no contestó' : 'Lugar cerrado',
        _ => 'No se pudo entregar',
      };

  List<String> get todasLasRutasFotos => [
        if (fotoFirmada.isNotEmpty) fotoFirmada,
        ...fotos,
      ];

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'ruta_id': rutaId,
        'parada_id': paradaId,
        'pedido_id': pedidoId,
        'es_traslado': esTraslado,
        'cliente': cliente,
        'documento': documento,
        'accion': accion,
        'motivo_tipo': motivoTipo,
        'motivo': motivo,
        'notas': notas,
        'foto_firmada': fotoFirmada,
        'fotos': fotos,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        'hora_hecho': horaHecho,
        'creado_en_iso': creadoEnIso,
        'timestamp_ms': timestampMs,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de paradas completadas por choferes sin señal (`entregar`, `posponer`, `no_entregada`).
class ColaEntregasRutaOffline {
  ColaEntregasRutaOffline._();

  static final ColaEntregasRutaOffline instancia = ColaEntregasRutaOffline._();

  static String claveBandera(int uid) => 'u${uid}_hay_entregas_ruta_cola';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static bool get enModoPrueba => carpetaDePrueba != null;

  Directory? _dirResuelto;
  final Map<int, List<EntregaRutaPendiente>> _porUsuario = {};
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
      final dir = Directory('${base.path}/rutas_entrega_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String clave) => 'u_${uid}_$clave.json';

  Future<void> _escribirItem(Directory dir, EntregaRutaPendiente item) async {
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

  List<EntregaRutaPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<EntregaRutaPendiente>.unmodifiable(l);
  }

  List<EntregaRutaPendiente> pendientesDeRuta(int uid, int rutaId) {
    if (uid <= 0 || rutaId <= 0) return const [];
    return [for (final x in pendientesDe(uid)) if (x.rutaId == rutaId) x];
  }

  EntregaRutaPendiente? buscarParada(int uid, int paradaId) {
    if (uid <= 0 || paradaId <= 0) return null;
    for (final x in pendientesDe(uid)) {
      if (x.paradaId == paradaId) return x;
    }
    return null;
  }

  Future<List<EntregaRutaPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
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
    final lista = <EntregaRutaPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = EntregaRutaPendiente.fromJson(j);
            if (item.usuarioId == uid && item.paradaId > 0) lista.add(item);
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

  /// Copia y comprime preventivamente las fotos tomadas por el chofer en carpeta persistente.
  Future<List<String>> copiarFotos(
    int uid, {
    required int paradaId,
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
      if (origen.path.contains('rutas_entrega_offline')) {
        rutas.add(origen.path);
        continue;
      }
      final destino = File('${dirFotos.path}/u_${uid}_p${paradaId}_${prefijo}_${ts}_$i.jpg');
      try {
        await copiarFotoOptimizada(origen, destino.path);
        rutas.add(destino.path);
      } catch (_) {
        rutas.add(origen.path);
      }
    }
    return rutas;
  }

  Future<EntregaRutaPendiente> encolar(EntregaRutaPendiente item, {AlmacenLocal? local}) async {
    await cargar(item.usuarioId, local: local);
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    EntregaRutaPendiente? anterior;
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
    if (dir != null) await _escribirItem(dir, item);
    if (anterior != null) {
      final siguen = {
        for (final x in actual) ...x.todasLasRutasFotos,
      };
      for (final r in anterior.todasLasRutasFotos) {
        if (!siguen.contains(r)) await _borrarFotoPropia(r);
      }
    }
    await _sincronizarBandera(item.usuarioId, local);
    cambios.value++;
    return item;
  }

  Future<void> _borrarFotoPropia(String ruta) async {
    if (ruta.isEmpty) return;
    final esPropia = ruta.contains('rutas_entrega_offline') ||
        (carpetaDePrueba != null && ruta.startsWith(carpetaDePrueba!.path));
    if (!esPropia) return;
    try {
      final f = File(ruta);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> eliminarPorClave(int uid, String clave, {AlmacenLocal? local}) async {
    final lista = _porUsuario[uid];
    EntregaRutaPendiente? quitado;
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
      final enUso = {
        if (lista != null)
          for (final restante in lista) ...restante.todasLasRutasFotos,
      };
      for (final r in quitado.todasLasRutasFotos) {
        if (!enUso.contains(r)) await _borrarFotoPropia(r);
      }
    }
    await _sincronizarBandera(uid, local);
    cambios.value++;
  }

  /// Superpone en memoria las paradas completadas sin señal sobre el JSON de `/mi-panel/rutas/{id}`,
  /// para que el chofer vea su avance actualizado al instante y pase a la siguiente entrega sin esperar red.
  Map<String, dynamic> aplicarSobreRuta(int uid, Map<String, dynamic> rutaOriginal) {
    final rid = aInt(rutaOriginal['id']);
    final enCola = rid > 0 ? pendientesDeRuta(uid, rid) : pendientesDe(uid);
    if (enCola.isEmpty) return rutaOriginal;
    final porParada = {for (final x in enCola) x.paradaId: x};
    final listaOrig = aListaDeMapas(rutaOriginal['lista']);
    if (listaOrig.isEmpty) return rutaOriginal;

    var cambio = false;
    final nuevaLista = <Map<String, dynamic>>[];
    for (final p in listaOrig) {
      final pid = aInt(p['id']);
      final pend = porParada[pid];
      if (pend == null || aTexto(p['estado']) != 'pendiente') {
        nuevaLista.add(p);
        continue;
      }
      cambio = true;
      final motivoTexto = switch (pend.accion) {
        'posponer' => [
            pend.motivoTipo == 'no_contesta' ? '📵 El cliente no contestó' : '🔒 El lugar estaba cerrado',
            if (pend.notas.trim().isNotEmpty) pend.notas.trim(),
          ].join(' — '),
        'no_entregada' => pend.motivo,
        _ => pend.notas,
      };
      nuevaLista.add({
        ...p,
        'estado': pend.estadoVirtual,
        'hecho': pend.horaHecho.isEmpty ? '⏳ por subir' : '${pend.horaHecho} · ⏳ por subir',
        if (motivoTexto.isNotEmpty) 'motivo': motivoTexto,
        '_cola_offline': true,
        '_cola_accion': pend.accion,
        if (pend.ultimoError != null && pend.ultimoError!.isNotEmpty) '_cola_error': pend.ultimoError,
        '_fotos_locales': pend.todasLasRutasFotos,
      });
    }
    if (!cambio) return rutaOriginal;
    return {
      ...rutaOriginal,
      'lista': nuevaLista,
    };
  }

  static bool _yaFueProcesadaEnServidor(ApiError e) {
    if (e.status != 409 && e.status != 422) return false;
    final m = e.mensaje.toLowerCase();
    return m.contains('ya fue entregad') ||
        m.contains('ya está entregad') ||
        m.contains('ya no está pendiente') ||
        m.contains('ya fue procesad');
  }

  /// Sincroniza en orden cronológico todas las entregas/reportes de parada pendientes de [uid].
  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0 || _sincronizando.contains(uid)) return 0;
    await cargar(uid, local: local);
    final pendientes = List<EntregaRutaPendiente>.from(pendientesDe(uid));
    if (pendientes.isEmpty) return 0;

    _sincronizando.add(uid);
    var subidos = 0;
    final dir = await _baseDir();
    try {
      for (final item in pendientes) {
        try {
          if (item.accion == 'entregar') {
            if (item.pedidoId <= 0) {
              item.ultimoError = 'Falta identificador del pedido/traslado.';
              if (dir != null) await _escribirItem(dir, item);
              continue;
            }
            final fFirmada = File(item.fotoFirmada);
            if (item.fotoFirmada.isEmpty || !await fFirmada.exists()) {
              item.ultimoError = 'No se encontró la foto de la factura firmada en el teléfono.';
              if (dir != null) await _escribirItem(dir, item);
              continue;
            }
            final archivos = <({String campo, File archivo, String nombre, String? tipo})>[
              (campo: 'foto_firmada', archivo: fFirmada, nombre: 'firmada.jpg', tipo: 'image/jpeg'),
            ];
            var idx = 1;
            for (final ruta in item.fotos) {
              final f = File(ruta);
              if (await f.exists()) {
                archivos.add((campo: 'fotos[]', archivo: f, nombre: 'foto$idx.jpg', tipo: 'image/jpeg'));
                idx++;
              }
            }
            if (archivos.length < 2) {
              item.ultimoError = 'No se encontraron las fotos de la entrega en el teléfono.';
              if (dir != null) await _escribirItem(dir, item);
              continue;
            }
            exigirExito(await api.enviarConArchivos(
              '/mi-panel/proceso/${item.pedidoId}/entregar',
              campos: {'notas': item.notas},
              archivos: archivos,
            ));
          } else if (item.accion == 'posponer') {
            final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
            var idx = 1;
            for (final ruta in item.fotos) {
              final f = File(ruta);
              if (await f.exists()) {
                archivos.add((campo: 'fotos[]', archivo: f, nombre: 'soporte$idx.jpg', tipo: 'image/jpeg'));
                idx++;
              }
            }
            if (archivos.isEmpty) {
              item.ultimoError = 'No se encontraron las fotos de soporte en el teléfono.';
              if (dir != null) await _escribirItem(dir, item);
              continue;
            }
            exigirExito(await api.enviarConArchivos(
              '/mi-panel/rutas/paradas/${item.paradaId}/posponer',
              campos: {
                'motivo_tipo': item.motivoTipo.isEmpty ? 'cerrado' : item.motivoTipo,
                'notas': item.notas,
              },
              archivos: archivos,
            ));
          } else {
            if (item.fotos.isEmpty) {
              exigirExito(await api.post(
                '/mi-panel/rutas/paradas/${item.paradaId}/no-entregada',
                {'motivo': item.motivo},
              ));
            } else {
              final fMotivo = File(item.fotos.first);
              if (!await fMotivo.exists()) {
                item.ultimoError = 'No se encontró la foto del reporte en el teléfono.';
                if (dir != null) await _escribirItem(dir, item);
                continue;
              }
              exigirExito(await api.enviarConArchivos(
                '/mi-panel/rutas/paradas/${item.paradaId}/no-entregada',
                campos: {'motivo': item.motivo},
                archivos: [(campo: 'foto', archivo: fMotivo, nombre: 'foto.jpg', tipo: 'image/jpeg')],
              ));
            }
          }

          await eliminarPorClave(uid, item.clave, local: local);
          subidos++;
        } on ApiError catch (e) {
          if (e.sinRed || e.status >= 500 || e.status == 429) {
            break;
          }
          if (_yaFueProcesadaEnServidor(e)) {
            await eliminarPorClave(uid, item.clave, local: local);
            subidos++;
            continue;
          }
          item.intentos++;
          item.ultimoError = e.mensaje;
          if (dir != null) await _escribirItem(dir, item);
          cambios.value++;
        } catch (e) {
          item.intentos++;
          item.ultimoError = '$e';
          if (dir != null) await _escribirItem(dir, item);
          cambios.value++;
        }
      }
    } finally {
      _sincronizando.remove(uid);
    }
    return subidos;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    _sincronizando.clear();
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
}
