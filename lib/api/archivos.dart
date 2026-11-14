import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../modelos/mensaje.dart';
import 'api.dart';

/// Un archivo que la app bajó del chat (14 nov 2026): lo que enseña 📎 → «Archivo» → «GHM Chat» y, entre lo reciente.
class ArchivoBajado {
  const ArchivoBajado({required this.ruta, required this.nombre, required this.mime, required this.tamanio, required this.fecha});

  final String ruta;
  final String nombre;
  final String mime;
  final int tamanio;
  final DateTime fecha;
}

/// Los adjuntos del chat en el teléfono (fase 3, 22 oct 2026). Cada uno se baja UNA vez con el token y se guarda en
/// la caché de la app: la foto que ya se vio, la nota de voz que ya sonó y el PDF que ya se abrió no gastan datos otra
/// vez, y se ven sin señal. Android puede vaciar esa caché cuando le falta espacio; entonces se bajan de nuevo.
///
/// Las fotos de las burbujas se bajan en MINIATURA (24 oct 2026, `archivo/{id}?mini=1`, ~640 px): la original (1600
/// px) solo la pide el visor. Y nunca más de [simultaneas] descargas a la vez: un chat con cien fotos no ahoga la
/// conexión ni topa el límite de peticiones del servidor; las demás esperan su turno.
class Archivos {
  Archivos(this.api, {Future<Directory> Function()? carpeta}) : _carpeta = carpeta ?? getTemporaryDirectory;

  final Api api;
  final Future<Directory> Function() _carpeta;
  Directory? _dir;

  /// Lo que se está bajando: dos burbujas de la misma foto esperan la misma descarga. La miniatura, con el id en
  /// negativo.
  final Map<int, Future<File>> _enCurso = {};

  /// Cuántas descargas van a la vez como mucho, y las que esperan turno.
  static const simultaneas = 4;
  int _activas = 0;
  final _turnos = <Completer<void>>[];

  Future<T> _conTurno<T>(Future<T> Function() bajar) async {
    if (_activas >= simultaneas) {
      final c = Completer<void>();
      _turnos.add(c);
      await c.future;
    }
    _activas++;
    try {
      return await bajar();
    } finally {
      _activas--;
      if (_turnos.isNotEmpty) _turnos.removeAt(0).complete();
    }
  }

  Future<Directory> _carpetaDelChat() async {
    final d = _dir ??= Directory('${(await _carpeta()).path}/chat_adjuntos');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Se llama al entrar: así [yaGuardado] responde sin esperar desde la primera burbuja.
  Future<void> preparar() async {
    try {
      await _carpetaDelChat();
    } catch (_) {
      // Sin caché, cada adjunto se baja al pedirlo.
    }
  }

  String _ruta(Directory d, Adjunto a) => '${d.path}/${a.id}.${a.ext.isEmpty ? 'bin' : a.ext}';

  String _rutaMini(Directory d, Adjunto a) => '${d.path}/${a.id}_mini.jpg';

  /// La miniatura de una foto, si ya está; si no, la original si ya está (no hace falta bajar nada). Sin esperar.
  File? yaGuardadaMini(Adjunto a) {
    final d = _dir;
    if (d != null && a.id > 0) {
      final f = File(_rutaMini(d, a));
      if (f.existsSync() && f.lengthSync() > 0) return f;
    }
    return yaGuardado(a);
  }

  /// La miniatura de la foto (la de las burbujas), bajándola si hace falta. Si el servidor todavía no sabe hacerlas,
  /// manda la original y vale igual.
  Future<File> obtenerMini(Adjunto a) {
    final ya = yaGuardadaMini(a);
    if (ya != null) return Future.value(ya);
    if (a.id <= 0) return Future.error(ApiError(0, 'El archivo todavía no está en el servidor.'));
    return _enCurso[-a.id] ??= _conTurno(() async {
      final d = await _carpetaDelChat();
      final f = File(_rutaMini(d, a));
      if (await f.exists() && await f.length() > 0) return f;
      return api.descargar('${api.urlArchivo(a.id)}?mini=1', f);
    }).whenComplete(() {
      _enCurso.remove(-a.id);
    });
  }

  /// El archivo si ya está en el teléfono (el local de lo recién mandado, o lo bajado antes), sin esperar: así una
  /// foto que ya se vio se pinta sin parpadeo.
  File? yaGuardado(Adjunto a) {
    final local = a.rutaLocal;
    if (local != null) {
      final f = File(local);
      if (f.existsSync()) return f;
    }
    final d = _dir;
    if (d == null || a.id <= 0) return null;
    final f = File(_ruta(d, a));
    return f.existsSync() && f.lengthSync() > 0 ? f : null;
  }

  /// El archivo del adjunto, bajándolo si hace falta. Lanza [ApiError] si no se pudo (sin red, el anti-bots…).
  Future<File> obtener(Adjunto a, {void Function(double progreso)? alProgreso}) {
    final ya = yaGuardado(a);
    if (ya != null) return Future.value(ya);
    if (a.id <= 0) return Future.error(ApiError(0, 'El archivo todavía no está en el servidor.'));
    // Con llaves: si la función de `whenComplete` devolviera lo quitado (este mismo Future), se esperaría a sí mismo
    // y la descarga no terminaría nunca.
    return _enCurso[a.id] ??= _conTurno(() => _bajar(a, alProgreso)).whenComplete(() {
      _enCurso.remove(a.id);
    });
  }

  Future<File> _bajar(Adjunto a, void Function(double progreso)? alProgreso) async {
    final d = await _carpetaDelChat();
    final f = File(_ruta(d, a));
    if (await f.exists() && await f.length() > 0) return f;
    final bajado = await api.descargar(api.urlArchivo(a.id), f, alProgreso: alProgreso, tamanio: a.tamanio);
    await _anotar(d, a);
    return bajado;
  }

  // ── Lo que bajaste del chat (14 nov 2026, 📎 → «Archivo» → «GHM Chat») ──
  // En la carpeta cada archivo se llama por su id (`123.pdf`): el nombre de verdad va en un índice al lado, que se
  // escribe al bajarlo. Lo bajado antes de esto sale como «Archivo 123.pdf».

  static const _indice = 'indice.json';

  Future<Map<String, dynamic>> _leerIndice(Directory d) async {
    try {
      final f = File('${d.path}/$_indice');
      if (!await f.exists()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is Map<String, dynamic> ? j : {};
    } catch (_) {
      return {};
    }
  }

  /// Se bajan hasta [simultaneas] a la vez: las anotaciones van en fila, para que una no pise a otra.
  Future<void> _filaIndice = Future.value();

  Future<void> _anotar(Directory d, Adjunto a) => _filaIndice = _filaIndice.then((_) async {
        try {
          final indice = await _leerIndice(d);
          indice['${a.id}'] = {'nombre': a.nombre, 'mime': a.mime};
          await File('${d.path}/$_indice').writeAsString(jsonEncode(indice), flush: true);
        } catch (_) {
          // Sin el nombre, sale con el id: el archivo sigue sirviendo.
        }
      });

  /// Lo que la app bajó del chat (documentos, fotos abiertas en grande, audios), lo más nuevo primero. Las miniaturas de
  /// las burbujas no: son copias chicas, no archivos que alguien haya abierto.
  Future<List<ArchivoBajado>> bajados() async {
    try {
      final d = await _carpetaDelChat();
      final indice = await _leerIndice(d);
      final lista = <ArchivoBajado>[];
      await for (final e in d.list()) {
        if (e is! File) continue;
        final base = e.uri.pathSegments.last;
        if (base == _indice || base.endsWith('_mini.jpg') || base.endsWith('.tmp') || base.endsWith('.parcial')) continue;
        final punto = base.indexOf('.');
        final id = punto > 0 ? base.substring(0, punto) : base;
        final ext = punto > 0 ? base.substring(punto + 1) : '';
        final dato = indice[id] is Map ? indice[id] as Map : const {};
        final nombre = '${dato['nombre'] ?? ''}'.trim();
        final mime = '${dato['mime'] ?? ''}'.trim();
        final st = await e.stat();
        if (st.size <= 0) continue;
        lista.add(ArchivoBajado(
          ruta: e.path,
          nombre: nombre.isNotEmpty ? nombre : 'Archivo $base',
          mime: mime.isNotEmpty ? mime : mimeDeNombre('x.$ext'),
          tamanio: st.size,
          fecha: st.modified,
        ));
      }
      lista.sort((a, b) => b.fecha.compareTo(a.fecha));
      return lista;
    } catch (_) {
      return const [];
    }
  }

  /// Al cerrar sesión: un teléfono que cambia de manos no enseña las fotos del anterior.
  Future<void> borrarTodo() async {
    try {
      final d = _dir ?? Directory('${(await _carpeta()).path}/chat_adjuntos');
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {
      // Lo que no se pudo borrar lo limpia Android con la caché.
    }
    _dir = null;
  }
}
