import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'compresor_fotos_offline.dart';

/// Check-in diario de vehículo completado sin conexión, listo para subirse automáticamente con su `cliente_uuid`.
class CheckinDiarioPendiente {
  CheckinDiarioPendiente({
    required this.usuarioId,
    required this.clienteUuid,
    required this.vehiculoId,
    required this.vehiculoNombre,
    required this.placa,
    required this.conv,
    required this.timestampMs,
    required this.creadoEnIso,
    required this.respuestas,
    required this.observacion,
    required this.fotosPreguntas,
    required this.averias,
    this.intentos = 0,
    this.ultimoError,
  });

  factory CheckinDiarioPendiente.fromJson(Map<String, dynamic> j) => CheckinDiarioPendiente(
        usuarioId: aInt(j['usuario_id']),
        clienteUuid: aTexto(j['cliente_uuid']),
        vehiculoId: aInt(j['vehiculo_id']),
        vehiculoNombre: aTexto(j['vehiculo_nombre']),
        placa: aTexto(j['placa']),
        conv: aInt(j['conv']),
        timestampMs: aInt(j['timestamp_ms']),
        creadoEnIso: aTexto(j['creado_en_iso']),
        respuestas: {
          for (final e in aMapa(j['respuestas']).entries) e.key: aTexto(e.value),
        },
        observacion: aTexto(j['observacion']),
        fotosPreguntas: {
          for (final e in aMapa(j['fotos_preguntas']).entries)
            if (aInt(e.key) > 0 && aTexto(e.value).isNotEmpty) aInt(e.key): aTexto(e.value),
        },
        averias: [
          for (final a in aListaDeMapas(j['averias']))
            (
              descripcion: aTexto(a['descripcion']),
              urgencia: aTexto(a['urgencia']),
              fotos: [
                if (a['fotos'] is List)
                  for (final f in a['fotos'] as List)
                    if (aTexto(f).isNotEmpty) aTexto(f),
              ],
            ),
        ],
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final int usuarioId;
  final String clienteUuid;
  final int vehiculoId;
  final String vehiculoNombre;
  final String placa;
  final int conv;
  final int timestampMs;
  final String creadoEnIso;
  final Map<String, String> respuestas;
  final String observacion;
  final Map<int, String> fotosPreguntas;
  final List<({String descripcion, String urgencia, List<String> fotos})> averias;
  int intentos;
  String? ultimoError;

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'cliente_uuid': clienteUuid,
        'vehiculo_id': vehiculoId,
        'vehiculo_nombre': vehiculoNombre,
        'placa': placa,
        'conv': conv,
        'timestamp_ms': timestampMs,
        'creado_en_iso': creadoEnIso,
        'respuestas': respuestas,
        'observacion': observacion,
        'fotos_preguntas': {
          for (final e in fotosPreguntas.entries) '${e.key}': e.value,
        },
        'averias': [
          for (final a in averias)
            {
              'descripcion': a.descripcion,
              'urgencia': a.urgencia,
              'fotos': a.fotos,
            },
        ],
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de check-ins diarios de vehículo realizados sin señal.
class ColaCheckinDiarioOffline {
  ColaCheckinDiarioOffline._();

  static final ColaCheckinDiarioOffline instancia = ColaCheckinDiarioOffline._();

  static String claveBandera(int uid) => 'u_${uid}_hay_cola_checkin_diario';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  Directory? _dirResuelto;
  final Map<int, List<CheckinDiarioPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  final Set<int> _sincronizando = {};
  bool puedeHaberPendientes = false;
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  void _notificar() => cambios.value++;

  Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/checkin_diario_cola');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String uuid) {
    final limpia = uuid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return 'u_${uid}_$limpia.json';
  }

  Future<void> _escribirItem(Directory dir, CheckinDiarioPendiente item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.clienteUuid)}');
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

  List<CheckinDiarioPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<CheckinDiarioPendiente>.unmodifiable(l);
  }

  Future<List<CheckinDiarioPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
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
    final lista = <CheckinDiarioPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = CheckinDiarioPendiente.fromJson(j);
            if (item.usuarioId == uid && item.clienteUuid.isNotEmpty) lista.add(item);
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

  Future<String> copiarFoto(int uid, String uuid, String sufijo, File origen) async {
    final dir = await _baseDir();
    if (dir == null) return origen.path;
    final dirFotos = Directory('${dir.path}/fotos');
    if (!await dirFotos.exists()) await dirFotos.create(recursive: true);
    final limpia = uuid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final destino = File('${dirFotos.path}/u_${uid}_${limpia}_$sufijo.jpg');
    try {
      await copiarFotoOptimizada(origen, destino.path);
      return destino.path;
    } catch (_) {
      return origen.path;
    }
  }

  Future<CheckinDiarioPendiente> encolar(CheckinDiarioPendiente item, {AlmacenLocal? local}) async {
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    actual.removeWhere((x) => x.clienteUuid == item.clienteUuid);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(item.usuarioId);
    puedeHaberPendientes = true;
    final dir = await _baseDir();
    if (dir != null) await _escribirItem(dir, item);
    await _sincronizarBandera(item.usuarioId, local);
    _notificar();
    return item;
  }

  Future<void> eliminar(int uid, String uuid, {AlmacenLocal? local}) async {
    final lista = _porUsuario[uid];
    CheckinDiarioPendiente? quitado;
    if (lista != null) {
      for (final x in lista) {
        if (x.clienteUuid == uuid) {
          quitado = x;
          break;
        }
      }
      lista.removeWhere((x) => x.clienteUuid == uuid);
    }
    final dir = await _baseDir();
    if (dir != null) {
      final f = File('${dir.path}/${_nombreArchivo(uid, uuid)}');
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
      if (quitado != null) {
        final todasFotos = <String>[
          ...quitado.fotosPreguntas.values,
          for (final a in quitado.averias) ...a.fotos,
        ];
        for (final ruta in todasFotos) {
          if (ruta.contains('checkin_diario_cola') || (carpetaDePrueba != null && ruta.startsWith(carpetaDePrueba!.path))) {
            final ff = File(ruta);
            if (await ff.exists()) {
              try {
                await ff.delete();
              } catch (_) {}
            }
          }
        }
      }
    }
    await _sincronizarBandera(uid, local);
    _notificar();
  }

  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0 || _sincronizando.contains(uid)) return 0;
    await cargar(uid, local: local);
    final cola = List<CheckinDiarioPendiente>.from(_porUsuario[uid] ?? const []);
    if (cola.isEmpty) return 0;

    _sincronizando.add(uid);
    var enviados = 0;
    try {
      final dir = await _baseDir();
      for (final item in cola) {
        final archivos = <({String campo, File archivo, String nombre, String? tipo})>[
          for (final e in item.fotosPreguntas.entries)
            if (File(e.value).existsSync())
              (campo: 'fotos[${e.key}]', archivo: File(e.value), nombre: 'p${e.key}.jpg', tipo: 'image/jpeg'),
          for (var i = 0; i < item.averias.length; i++)
            for (var j = 0; j < item.averias[i].fotos.length; j++)
              if (File(item.averias[i].fotos[j]).existsSync())
                (campo: 'averia_fotos[$i][]', archivo: File(item.averias[i].fotos[j]), nombre: 'averia${i}_$j.jpg', tipo: 'image/jpeg'),
        ];
        try {
          final r = await api.enviarConArchivos(
            '/checkin-diario',
            campos: {
              'vehiculo_id': '${item.vehiculoId}',
              'conv': '${item.conv}',
              'respuestas': jsonEncode(item.respuestas),
              'observacion': item.observacion,
              'cliente_uuid': item.clienteUuid,
              if (item.averias.isNotEmpty)
                'averias': jsonEncode([
                  for (final a in item.averias) {'descripcion': a.descripcion, 'urgencia': a.urgencia},
                ]),
            },
            archivos: archivos,
          );
          if (r['ok'] != false) {
            await eliminar(uid, item.clienteUuid, local: local);
            enviados++;
          } else {
            item.intentos++;
            item.ultimoError = aTexto(r['msg']).isEmpty ? 'Revisa el check-in.' : aTexto(r['msg']);
            if (dir != null) await _escribirItem(dir, item);
            _notificar();
          }
        } on ApiError catch (e) {
          if (e.sinRed) break;
          item.intentos++;
          item.ultimoError = e.mensaje;
          if (dir != null) await _escribirItem(dir, item);
          _notificar();
        } catch (_) {
          break;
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
    _sincronizando.clear();
    puedeHaberPendientes = false;
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    _dirResuelto = null;
    _notificar();
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._sincronizando.clear();
    instancia.puedeHaberPendientes = false;
    instancia._dirResuelto = null;
    carpetaDePrueba = null;
  }
}
