import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../estado/revision_gratis_estado.dart';
import '../modelos/util.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'compresor_fotos_offline.dart';

/// Soporte sin conexión para la herramienta del mecánico «🔧 Revisión gratis»:
/// 1. Captura diferida y optimizada de fotos (`local:<ruta>`) cuando no hay Wi-Fi/datos en la fosa del taller.
/// 2. Registro provisional de vehículos nuevos sin señal (`vehiculo_id < 0`) para continuar la revisión sin bloqueo.
/// 3. Cola persistente `ColaRevisionGratisOffline` que sube fotos diferidas, crea el carro si era nuevo y publica
///    `/revision-gratis/visita` con el `token` idempotente al volver la conexión.
class RevisionGratisOffline {
  RevisionGratisOffline._();

  static const String prefijoLocal = 'local:';

  @visibleForTesting
  static Directory? carpetaDePrueba;

  static Directory? _dirResuelto;

  static bool esFotoLocal(String refOrUrl) => refOrUrl.startsWith(prefijoLocal);

  static String rutaDeFotoLocal(String refOrUrl) =>
      esFotoLocal(refOrUrl) ? refOrUrl.substring(prefijoLocal.length) : refOrUrl;

  static File archivoFotoLocal(String refOrUrl) => File(rutaDeFotoLocal(refOrUrl));

  static Future<Directory?> _baseDir() async {
    final prueba = carpetaDePrueba;
    if (prueba != null) {
      if (!await prueba.exists()) await prueba.create(recursive: true);
      return prueba;
    }
    if (_dirResuelto != null) return _dirResuelto;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/revision_gratis_offline');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dirResuelto = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Copia y optimiza una foto tomada sin conexión en una carpeta persistente, devolviendo `local:<ruta>`.
  static Future<({String ref, String url})> guardarFotoLocal(
    String rutaOrigen, {
    int usuarioId = 0,
  }) async {
    final origen = File(rutaOrigen);
    final dir = await _baseDir();
    if (dir == null) {
      final localRef = '$prefijoLocal$rutaOrigen';
      return (ref: localRef, url: localRef);
    }
    final dirFotos = Directory('${dir.path}/fotos');
    if (!await dirFotos.exists()) await dirFotos.create(recursive: true);
    final ts = DateTime.now().microsecondsSinceEpoch;
    final destino = File('${dirFotos.path}/u_${usuarioId}_$ts.jpg');
    try {
      await copiarFotoOptimizada(origen, destino.path);
      final localRef = '$prefijoLocal${destino.path}';
      return (ref: localRef, url: localRef);
    } catch (_) {
      try {
        await origen.copy(destino.path);
        final localRef = '$prefijoLocal${destino.path}';
        return (ref: localRef, url: localRef);
      } catch (_) {
        final localRef = '$prefijoLocal$rutaOrigen';
        return (ref: localRef, url: localRef);
      }
    }
  }

  static Future<void> borrarFotoLocalSiPropia(String refOrUrl) async {
    if (!esFotoLocal(refOrUrl)) return;
    final ruta = rutaDeFotoLocal(refOrUrl);
    final esPropia = ruta.contains('revision_gratis_offline') ||
        (carpetaDePrueba != null && ruta.startsWith(carpetaDePrueba!.path));
    if (!esPropia) return;
    try {
      final f = File(ruta);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Sube una referencia `local:<ruta>` a `POST /revision-gratis/foto` y devuelve su `ref` real en el servidor.
  static Future<String> subirFotoDiferida(Api api, String refActual) async {
    if (!esFotoLocal(refActual)) return refActual;
    final archivo = archivoFotoLocal(refActual);
    if (!await archivo.exists()) {
      throw ApiError(0, 'No se encontró en el teléfono una de las fotos de la revisión.');
    }
    final r = exigirExito(
      await api.subir(
        '/revision-gratis/foto',
        campos: const {},
        archivo: archivo,
        nombre: 'foto.jpg',
        campoArchivo: 'foto',
      ),
    );
    return aTexto(r['ref']);
  }

  /// Construye el resumen visual `visita` para mostrar de inmediato en `RevisionListoPantalla` cuando se guarda sin red.
  static Map<String, dynamic> sintetizarVisitaParaListo({
    required RevisionNueva revision,
    required List<Map<String, dynamic>> zonasPlantilla,
  }) {
    int rangoPeor(String e) => switch (e) {
          estadoCambiar => 3,
          estadoAtencion => 2,
          estadoBien => 1,
          _ => 0,
        };

    final zonas = <Map<String, dynamic>>[];
    for (final z in zonasPlantilla) {
      var peor = '';
      final puntosOut = <Map<String, dynamic>>[];
      for (final p in aListaDeMapas(z['puntos'])) {
        final clave = aTexto(p['clave']);
        final m = revision.puntos[clave];
        if (m == null || m.estado.isEmpty) continue;
        if (rangoPeor(m.estado) > rangoPeor(peor)) peor = m.estado;
        puntosOut.add({
          'clave': clave,
          'titulo': aTexto(p['titulo']),
          'estado': m.estado,
          'nota': m.nota.trim(),
          'foto': m.url,
        });
      }
      if (puntosOut.isNotEmpty) {
        zonas.add({
          'titulo': aTexto(z['titulo']),
          'estado': peor,
          'puntos': puntosOut,
        });
      }
    }

    return <String, dynamic>{
      'id': 0,
      '_pendiente_offline': true,
      'zonas': zonas,
      'proxima_fecha_txt': revision.cambio ? revision.proximaFecha : '',
      'proximo_km_txt': (revision.cambio && !revision.noMarca && revision.proximoKm > 0)
          ? '${milesKm(revision.proximoKm)} km'
          : '',
    };
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    _dirResuelto = null;
    carpetaDePrueba = null;
    ColaRevisionGratisOffline.reiniciarParaPruebas();
  }
}

/// Revisión mecánica completa encolada para sincronizar cuando regrese el internet.
class RevisionPendienteOffline {
  RevisionPendienteOffline({
    required this.clave,
    required this.usuarioId,
    required this.tiendaId,
    required this.tiendaNombre,
    required this.clienteNombre,
    required this.clienteCedula,
    required this.carroTitulo,
    required this.envioVisita,
    this.carroNuevoCampos,
    required this.timestampMs,
    this.intentos = 0,
    this.ultimoError,
  });

  factory RevisionPendienteOffline.fromJson(Map<String, dynamic> j) {
    final cnRaw = j['carro_nuevo_campos'];
    Map<String, String>? cn;
    if (cnRaw is Map && cnRaw.isNotEmpty) {
      cn = {for (final e in cnRaw.entries) '$e.key': aTexto(e.value)};
      cn = {for (final e in cnRaw.entries) '${e.key}': aTexto(e.value)};
    }
    return RevisionPendienteOffline(
      clave: aTexto(j['clave']),
      usuarioId: aInt(j['usuario_id']),
      tiendaId: aInt(j['tienda_id']),
      tiendaNombre: aTexto(j['tienda_nombre']),
      clienteNombre: aTexto(j['cliente_nombre']),
      clienteCedula: aTexto(j['cliente_cedula']),
      carroTitulo: aTexto(j['carro_titulo']),
      envioVisita: aMapa(j['envio_visita']),
      carroNuevoCampos: cn,
      timestampMs: aInt(j['timestamp_ms']),
      intentos: aInt(j['intentos']),
      ultimoError: aTexto(j['ultimo_error']).isEmpty ? null : aTexto(j['ultimo_error']),
    );
  }

  final String clave;
  final int usuarioId;
  final int tiendaId;
  final String tiendaNombre;
  final String clienteNombre;
  final String clienteCedula;
  final String carroTitulo;
  final Map<String, dynamic> envioVisita;
  Map<String, String>? carroNuevoCampos;
  final int timestampMs;
  int intentos;
  String? ultimoError;

  String get horaCorta {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  int get fotosLocalesPendientes {
    var n = 0;
    final fotoCarro = carroNuevoCampos?['foto'] ?? '';
    if (RevisionGratisOffline.esFotoLocal(fotoCarro)) n++;
    final pts = aMapa(envioVisita['puntos']);
    for (final v in pts.values) {
      if (v is Map && RevisionGratisOffline.esFotoLocal(aTexto(v['foto']))) n++;
    }
    return n;
  }

  Map<String, dynamic> toJson() => {
        'clave': clave,
        'usuario_id': usuarioId,
        'tienda_id': tiendaId,
        'tienda_nombre': tiendaNombre,
        'cliente_nombre': clienteNombre,
        'cliente_cedula': clienteCedula,
        'carro_titulo': carroTitulo,
        'envio_visita': envioVisita,
        if (carroNuevoCampos != null && carroNuevoCampos!.isNotEmpty)
          'carro_nuevo_campos': carroNuevoCampos,
        'timestamp_ms': timestampMs,
        'intentos': intentos,
        if (ultimoError != null && ultimoError!.isNotEmpty) 'ultimo_error': ultimoError,
      };
}

/// Cola persistente de «Revisión gratis» integrada con `GestorColasOffline`.
class ColaRevisionGratisOffline {
  ColaRevisionGratisOffline._();

  static final ColaRevisionGratisOffline instancia = ColaRevisionGratisOffline._();

  static String claveBandera(int uid) => 'u${uid}_hay_revision_gratis_cola';

  /// Registro en memoria de carros creados sin señal (`idTemporal < 0` -> campos de `/revision-gratis/vehiculo`)
  /// para adjuntarlos automáticamente cuando el mecánico guarde la revisión de ese carro.
  final Map<int, Map<String, String>> _carrosProvisionales = {};

  final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  final Map<int, List<RevisionPendienteOffline>> _porUsuario = {};
  final Set<int> _cargados = {};
  Future<int>? _syncEnCurso;
  bool puedeHaberPendientes = false;

  void registrarCarroProvisional(int idTemporal, Map<String, String> campos) {
    if (idTemporal >= 0) return;
    _carrosProvisionales[idTemporal] = Map<String, String>.from(campos);
  }

  Map<String, String>? camposCarroProvisional(int idVehiculo) =>
      idVehiculo < 0 ? _carrosProvisionales[idVehiculo] : null;

  Future<Directory?> _colaDir() async {
    final base = await RevisionGratisOffline._baseDir();
    if (base == null) return null;
    final dir = Directory('${base.path}/cola');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  String _nombreArchivo(int uid, String clave) => 'u_${uid}_$clave.json';

  Future<void> _escribirItem(Directory dir, RevisionPendienteOffline item) async {
    try {
      final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.clave)}');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(item.toJson()), flush: true);
      if (await f.exists()) await f.delete();
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _borrarItem(Directory? dir, RevisionPendienteOffline item) async {
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_nombreArchivo(item.usuarioId, item.clave)}');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    final fotoCarro = item.carroNuevoCampos?['foto'] ?? '';
    if (RevisionGratisOffline.esFotoLocal(fotoCarro)) {
      await RevisionGratisOffline.borrarFotoLocalSiPropia(fotoCarro);
    }
    for (final v in aMapa(item.envioVisita['puntos']).values) {
      if (v is Map) {
        final ref = aTexto(v['foto']);
        if (RevisionGratisOffline.esFotoLocal(ref)) {
          await RevisionGratisOffline.borrarFotoLocalSiPropia(ref);
        }
      }
    }
  }

  Future<void> _sincronizarBandera(int uid, AlmacenLocal? local) async {
    final hay = (_porUsuario[uid]?.isNotEmpty ?? false);
    puedeHaberPendientes = _porUsuario.values.any((l) => l.isNotEmpty);
    if (local != null && uid > 0) {
      await local.guardar(claveBandera(uid), hay ? '1' : '');
    }
  }

  List<RevisionPendienteOffline> pendientesDe(int uid) {
    final l = _porUsuario[uid];
    return l == null ? const [] : List<RevisionPendienteOffline>.unmodifiable(l);
  }

  Future<List<RevisionPendienteOffline>> cargar(int uid, {AlmacenLocal? local}) async {
    if (uid <= 0) return const [];
    if (_cargados.contains(uid)) return pendientesDe(uid);
    if (local != null && !puedeHaberPendientes && RevisionGratisOffline.carpetaDePrueba == null) {
      final flag = await local.leer(claveBandera(uid));
      if (flag != '1') {
        _cargados.add(uid);
        _porUsuario[uid] = [];
        return const [];
      }
      puedeHaberPendientes = true;
    }
    final lista = <RevisionPendienteOffline>[];
    final dir = await _colaDir();
    if (dir != null && await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || !e.path.endsWith('.json')) continue;
        try {
          final j = jsonDecode(await e.readAsString());
          if (j is Map<String, dynamic>) {
            final item = RevisionPendienteOffline.fromJson(j);
            if (item.usuarioId == uid && item.clave.isNotEmpty) lista.add(item);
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

  Future<RevisionPendienteOffline> encolar({
    required int usuarioId,
    required int tiendaId,
    required String tiendaNombre,
    required Map<String, dynamic> cliente,
    required Map<String, dynamic> carro,
    required Map<String, dynamic> envioVisita,
    Map<String, String>? carroNuevoCampos,
    AlmacenLocal? local,
  }) async {
    await cargar(usuarioId, local: local);
    final token = aTexto(envioVisita['token']).trim();
    final clave = token.isNotEmpty ? token : nuevoUuid();
    final vehId = aInt(envioVisita['vehiculo_id']);
    final cnEfectivo = carroNuevoCampos ??
        camposCarroProvisional(vehId) ??
        (carro['_carro_nuevo_campos'] is Map
            ? <String, String>{
                for (final e in (carro['_carro_nuevo_campos'] as Map).entries) '${e.key}': aTexto(e.value),
              }
            : null);

    // Copia profunda de `envioVisita` y `puntos` para poder ir sustituyendo referencias `local:` conforme suben.
    final puntosCopia = <String, dynamic>{};
    for (final e in aMapa(envioVisita['puntos']).entries) {
      puntosCopia[e.key] = Map<String, dynamic>.from(aMapa(e.value));
    }
    final envioCopia = <String, dynamic>{
      ...envioVisita,
      'puntos': puntosCopia,
    };

    final item = RevisionPendienteOffline(
      clave: clave,
      usuarioId: usuarioId,
      tiendaId: tiendaId,
      tiendaNombre: tiendaNombre,
      clienteNombre: aTexto(cliente['nombre']),
      clienteCedula: aTexto(cliente['cedula']),
      carroTitulo: '${aTexto(carro['titulo'])} ${aInt(carro['anio']) > 0 ? aInt(carro['anio']) : ''}'.trim(),
      envioVisita: envioCopia,
      carroNuevoCampos: cnEfectivo == null ? null : Map<String, String>.from(cnEfectivo),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );

    final actual = _porUsuario.putIfAbsent(usuarioId, () => []);
    actual.removeWhere((x) => x.clave == clave);
    actual.add(item);
    actual.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    _cargados.add(usuarioId);
    puedeHaberPendientes = true;

    final dir = await _colaDir();
    if (dir != null) await _escribirItem(dir, item);
    await _sincronizarBandera(usuarioId, local);
    if (vehId < 0) _carrosProvisionales.remove(vehId);
    cambios.value++;
    return item;
  }

  Future<void> eliminar(int uid, String clave, {AlmacenLocal? local}) async {
    final l = _porUsuario[uid];
    final idx = l?.indexWhere((x) => x.clave == clave) ?? -1;
    final dir = await _colaDir();
    if (l != null && idx >= 0) {
      final item = l.removeAt(idx);
      await _borrarItem(dir, item);
    } else if (dir != null) {
      try {
        final f = File('${dir.path}/${_nombreArchivo(uid, clave)}');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    await _sincronizarBandera(uid, local);
    cambios.value++;
  }

  Future<int> sincronizar(Api api, int uid, {AlmacenLocal? local}) {
    if (uid <= 0) return Future<int>.value(0);
    if (_syncEnCurso != null) return _syncEnCurso!;
    final tarea = _sincronizarInterno(api, uid, local: local);
    _syncEnCurso = tarea.whenComplete(() => _syncEnCurso = null);
    return _syncEnCurso!;
  }

  Future<int> _sincronizarInterno(Api api, int uid, {AlmacenLocal? local}) async {
    await cargar(uid, local: local);
    final copia = List<RevisionPendienteOffline>.of(pendientesDe(uid));
    if (copia.isEmpty) return 0;

    final dir = await _colaDir();
    var subidas = 0;

    for (final item in copia) {
      try {
        // 1. Si el carro se registró sin señal (`vehiculo_id <= 0`), sube su foto frontal y crea el vehículo primero.
        if (aInt(item.envioVisita['vehiculo_id']) <= 0 && item.carroNuevoCampos != null) {
          final camposCarro = item.carroNuevoCampos!;
          final fotoCarro = camposCarro['foto'] ?? '';
          if (RevisionGratisOffline.esFotoLocal(fotoCarro)) {
            final refReal = await RevisionGratisOffline.subirFotoDiferida(api, fotoCarro);
            camposCarro['foto'] = refReal;
            if (dir != null) await _escribirItem(dir, item);
            await RevisionGratisOffline.borrarFotoLocalSiPropia(fotoCarro);
          }
          final rVeh = exigirExito(await api.post('/revision-gratis/vehiculo', camposCarro));
          final idVehReal = aInt(aMapa(rVeh['vehiculo'])['id']);
          if (idVehReal <= 0) {
            throw ApiError(200, 'El servidor no devolvió el ID del vehículo registrado.');
          }
          item.envioVisita['vehiculo_id'] = idVehReal;
          item.carroNuevoCampos = null;
          if (dir != null) await _escribirItem(dir, item);
        }

        // 2. Sube cualquier foto diferida (`local:...`) de los puntos de inspección antes de guardar la visita.
        final puntos = aMapa(item.envioVisita['puntos']);
        for (final entry in puntos.entries) {
          final pMap = entry.value is Map<String, dynamic>
              ? entry.value as Map<String, dynamic>
              : Map<String, dynamic>.from(aMapa(entry.value));
          puntos[entry.key] = pMap;
          final refFoto = aTexto(pMap['foto']);
          if (RevisionGratisOffline.esFotoLocal(refFoto)) {
            final refReal = await RevisionGratisOffline.subirFotoDiferida(api, refFoto);
            pMap['foto'] = refReal;
            item.envioVisita['puntos'] = puntos;
            if (dir != null) await _escribirItem(dir, item);
            await RevisionGratisOffline.borrarFotoLocalSiPropia(refFoto);
          }
        }
        item.envioVisita['puntos'] = puntos;

        // 3. Envía la revisión completa (idempotente por `token`).
        exigirExito(await api.postJson('/revision-gratis/visita', item.envioVisita));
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
    _carrosProvisionales.clear();
    puedeHaberPendientes = false;
    final dir = await RevisionGratisOffline._baseDir();
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
    RevisionGratisOffline._dirResuelto = null;
    cambios.value++;
  }

  @visibleForTesting
  static void reiniciarParaPruebas() {
    instancia._porUsuario.clear();
    instancia._cargados.clear();
    instancia._carrosProvisionales.clear();
    instancia._syncEnCurso = null;
    instancia.puedeHaberPendientes = false;
  }
}
