import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../modelos/mensaje.dart';
import 'api.dart';

/// Los adjuntos del chat en el teléfono (fase 3, 22 oct 2026). Cada uno se baja UNA vez con el token y se guarda en
/// la caché de la app: la foto que ya se vio, la nota de voz que ya sonó y el PDF que ya se abrió no gastan datos otra
/// vez, y se ven sin señal. Android puede vaciar esa caché cuando le falta espacio; entonces se bajan de nuevo.
class Archivos {
  Archivos(this.api, {Future<Directory> Function()? carpeta}) : _carpeta = carpeta ?? getTemporaryDirectory;

  final Api api;
  final Future<Directory> Function() _carpeta;
  Directory? _dir;

  /// Lo que se está bajando: dos burbujas de la misma foto esperan la misma descarga.
  final Map<int, Future<File>> _enCurso = {};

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
    return _enCurso[a.id] ??= _bajar(a, alProgreso).whenComplete(() {
      _enCurso.remove(a.id);
    });
  }

  Future<File> _bajar(Adjunto a, void Function(double progreso)? alProgreso) async {
    final d = await _carpetaDelChat();
    final f = File(_ruta(d, a));
    if (await f.exists() && await f.length() > 0) return f;
    return api.descargar(api.urlArchivo(a.id), f, alProgreso: alProgreso, tamanio: a.tamanio);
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
