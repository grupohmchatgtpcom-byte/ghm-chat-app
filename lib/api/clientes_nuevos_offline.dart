import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'ficha_credito_offline.dart';
import 'pos_offline.dart';
import 'visitas_offline.dart';

/// Cliente creado sin conexión desde `Visitas → Clientes` (`POST /rutas/chat/cliente-nuevo`), con un `idTemporal < 0`
/// que permite iniciarle visita y montarle pedidos/cotizaciones en el POS inmediatamente sin señal. Al volver internet,
/// se registra primero en el servidor y reescribe su `idTemporal` por el `id` real en las colas de pedidos y visitas.
class ClienteNuevoPendiente {
  ClienteNuevoPendiente({
    required this.usuarioId,
    required this.idTemporal,
    required this.claveEnvio,
    required this.locationId,
    this.locationNombre = '',
    required this.nombre,
    this.apellido = '',
    this.cedula = '',
    required this.telefono,
    required this.direccion,
    this.correo = '',
    required this.creadoEnIso,
    required this.timestampMs,
    this.intentos = 0,
    this.ultimoError,
  });

  factory ClienteNuevoPendiente.fromJson(Map<String, dynamic> j) => ClienteNuevoPendiente(
        usuarioId: aInt(j['usuario_id']),
        idTemporal: aInt(j['id_temporal']),
        claveEnvio: aTexto(j['clave_envio']),
        locationId: aInt(j['location_id']),
        locationNombre: aTexto(j['location_nombre']),
        nombre: aTexto(j['nombre']),
        apellido: aTexto(j['apellido']),
        cedula: aTexto(j['cedula']),
        telefono: aTexto(j['telefono']),
        direccion: aTexto(j['direccion']),
        correo: aTexto(j['correo']),
        creadoEnIso: aTexto(j['creado_en_iso']),
        timestampMs: aInt(j['timestamp_ms']),
        intentos: aInt(j['intentos']),
        ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
      );

  final int usuarioId;
  final int idTemporal;
  final String claveEnvio;
  final int locationId;
  final String locationNombre;
  final String nombre;
  final String apellido;
  final String cedula;
  final String telefono;
  final String direccion;
  final String correo;
  final String creadoEnIso;
  final int timestampMs;
  int intentos;
  String? ultimoError;

  static int _secuencia = 0;

  /// Genera un identificador negativo único que nunca colisiona con IDs reales positivos de MySQL.
  static int generarIdTemporal() {
    _secuencia = (_secuencia + 1) % 900;
    final base = DateTime.now().millisecondsSinceEpoch % 800000000;
    return -(base * 10 + _secuencia + 1000);
  }

  String get nombreCompleto => [nombre.trim(), apellido.trim()].where((s) => s.isNotEmpty).join(' ');

  String get clave => 'tmp_${idTemporal.abs()}';

  Map<String, dynamic> comoFilaCartera() => {
        'id': idTemporal,
        'nombre': nombreCompleto,
        'rif': cedula,
        'ci': cedula,
        'tax_number': cedula,
        'mobile': telefono,
        'telefono': telefono,
        'direccion': direccion,
        'correo': correo,
        'deposito_id': locationId,
        'deuda': 0.0,
        'con_deuda': false,
        '_provisional_offline': true,
      };

  Map<String, dynamic> comoFilaPos() => PosOffline.normalizarClienteParaPos(comoFilaCartera());

  Map<String, dynamic> toJson() => {
        'usuario_id': usuarioId,
        'id_temporal': idTemporal,
        'clave_envio': claveEnvio,
        'location_id': locationId,
        'location_nombre': locationNombre,
        'nombre': nombre,
        'apellido': apellido,
        'cedula': cedula,
        'telefono': telefono,
        'direccion': direccion,
        'correo': correo,
        'creado_en_iso': creadoEnIso,
        'timestamp_ms': timestampMs,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de clientes nuevos creados sin señal.
class ColaClientesNuevosOffline {
  ColaClientesNuevosOffline._();

  static final ColaClientesNuevosOffline instancia = ColaClientesNuevosOffline._();

  static String claveBandera(int uid) => 'u${uid}_hay_clientes_nuevos_cola';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static bool get enModoPrueba => carpetaDePrueba != null;

  Directory? _dirResuelto;
  final Map<int, List<ClienteNuevoPendiente>> _porUsuario = {};
  final Set<int> _cargados = {};
  Future<int>? _syncEnCurso;
  bool puedeHaberPendientes = false;
  final ValueNotifier<int> cambios = ValueNotifier<int>(0);

  @visibleForTesting
  static void reiniciarParaPruebas() {
    carpetaDePrueba = null;
    instancia._dirResuelto = null;
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._syncEnCurso = null;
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
      final dir = Directory('${base.path}/clientes_nuevos_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _nombreArchivo(int uid, String clave) => 'u_${uid}_$clave.json';

  Future<void> _escribirItem(Directory dir, ClienteNuevoPendiente item) async {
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

  List<ClienteNuevoPendiente> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<ClienteNuevoPendiente>.unmodifiable(l);
  }

  Future<List<ClienteNuevoPendiente>> cargar(int uid, {AlmacenLocal? local}) async {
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
    final lista = <ClienteNuevoPendiente>[];
    final dir = await _baseDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = ClienteNuevoPendiente.fromJson(j);
            if (item.usuarioId == uid && item.idTemporal < 0) lista.add(item);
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

  /// Encola el cliente nuevo y lo inyecta al instante en la cartera local de Visitas y en la caché de clientes del POS.
  Future<ClienteNuevoPendiente> encolar(ClienteNuevoPendiente item, {AlmacenLocal? local}) async {
    await cargar(item.usuarioId, local: local);
    final actual = _porUsuario.putIfAbsent(item.usuarioId, () => []);
    actual.removeWhere((x) => x.idTemporal == item.idTemporal);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(item.usuarioId);
    puedeHaberPendientes = true;

    final dir = await _baseDir();
    if (dir != null) await _escribirItem(dir, item);
    await _sincronizarBandera(item.usuarioId, local);

    await VisitasOffline.instancia.insertarClienteLocal(item.usuarioId, item.comoFilaCartera());
    if (item.locationId > 0) {
      await PosOffline.guardarClientesCache(item.usuarioId, item.locationId, [item.comoFilaPos()]);
    }
    cambios.value++;
    return item;
  }

  Future<void> eliminar(int uid, int idTemporal, {AlmacenLocal? local}) async {
    final clave = 'tmp_${idTemporal.abs()}';
    _porUsuario[uid]?.removeWhere((x) => x.idTemporal == idTemporal);
    final dir = await _baseDir();
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_nombreArchivo(uid, clave)}');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _sincronizarBandera(uid, local);
    cambios.value++;
  }

  /// Sube los clientes nuevos pendientes, obtiene su `id` definitivo y actualiza automáticamente cualquier pedido o
  /// visita en cola que apunte a `idTemporal`.
  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) async {
    if (uid <= 0) return 0;
    if (_syncEnCurso != null) return _syncEnCurso!;
    final tarea = _sincronizarInterno(api, uid, local: local);
    _syncEnCurso = tarea;
    try {
      return await tarea;
    } finally {
      _syncEnCurso = null;
    }
  }

  Future<int> _sincronizarInterno(Api api, int uid, {AlmacenLocal? local}) async {
    await cargar(uid, local: local);
    final copia = List<ClienteNuevoPendiente>.of(pendientesDe(uid));
    if (copia.isEmpty) return 0;

    var creados = 0;
    final dir = await _baseDir();
    for (final item in copia) {
      try {
        final resp = await api.postJson('/rutas/chat/cliente-nuevo', {
          if (item.locationId > 0) 'location_id': item.locationId,
          'nombre': item.nombre,
          'apellido': item.apellido,
          'cedula': item.cedula,
          'telefono': item.telefono,
          'direccion': item.direccion,
          'correo': item.correo,
          'clave_envio': item.claveEnvio,
        });
        if (!aBool(resp['success']) && !aBool(resp['ok'])) {
          item.intentos++;
          item.ultimoError = aTexto(resp['msg']).isEmpty ? 'No se pudo registrar el cliente.' : aTexto(resp['msg']);
          if (dir != null) await _escribirItem(dir, item);
          cambios.value++;
          continue;
        }
        final cli = aMapa(resp['cliente']);
        final idReal = aInt(cli['id']);
        final nomReal = aTexto(cli['nombre']).isNotEmpty ? aTexto(cli['nombre']) : item.nombreCompleto;
        if (idReal > 0) {
          await ColaPedidosOffline.instancia.reemplazarClienteTemporal(
            uid,
            item.idTemporal,
            idReal,
            nombreReal: nomReal,
            local: local,
          );
          await ColaVisitasOffline.instancia.reemplazarClienteTemporal(
            uid,
            item.idTemporal,
            idReal,
            nombreReal: nomReal,
            local: local,
          );
          await ColaFichaCreditoOffline.instancia.reemplazarClienteTemporal(
            uid,
            item.idTemporal,
            idReal,
            nombreReal: nomReal,
            local: local,
          );
          await VisitasOffline.instancia.reemplazarClienteTemporalEnCartera(
            uid,
            item.idTemporal,
            idReal,
            datosReales: cli,
          );
          await PosOffline.reemplazarClienteTemporalEnCache(
            uid,
            item.idTemporal,
            idReal,
            datosReales: cli,
          );
        }
        await eliminar(uid, item.idTemporal, local: local);
        creados++;
      } on ApiError catch (e) {
        if (e.sinRed || e.status >= 500 || e.status == 429) {
          break;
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
    return creados;
  }

  Future<void> borrarTodo() async {
    _porUsuario.clear();
    _cargados.clear();
    _syncEnCurso = null;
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
