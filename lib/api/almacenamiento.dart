import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

import 'catalogo_offline.dart';
import 'fotos.dart';

/// «Datos y almacenamiento» (26 oct 2026, como Telegram): cuánto ocupa en el teléfono lo bajado del chat y borrarlo.
///
/// Nada se pierde: todo está en el servidor. Lo borrado se vuelve a bajar la próxima vez que se mire (`Archivos` y
/// [CacheFotos] miran si el archivo sigue antes de usarlo). Lo que se guarda aquí es solo la caché del teléfono:
/// los adjuntos del chat (`chat_adjuntos`) y las fotos de perfil y de grupo (`fotos_perfil`).
class Almacenamiento {
  Almacenamiento._();

  /// Las categorías, en el orden en que se enseñan.
  static const categorias = ['fotos', 'videos', 'voz', 'documentos', 'perfiles'];

  static const nombres = {
    'fotos': 'Fotos',
    'videos': 'Videos',
    'voz': 'Notas de voz',
    'documentos': 'Documentos',
    'perfiles': 'Fotos de perfil y de grupos',
  };

  /// Categorías del paquete descargado para trabajar sin conexión.
  static const categoriasOffline = ['catalogo_datos', 'catalogo_fotos', 'tableros_y_carteras'];

  static const nombresOffline = {
    'catalogo_datos': 'Catálogo (productos y precios)',
    'catalogo_fotos': 'Fotos de productos offline',
    'tableros_y_carteras': 'Tableros, rutas y clientes',
  };

  /// Qué se puede elegir en «Conservar multimedia» (días; 0 = siempre).
  static const plazos = {3: '3 días', 7: '1 semana', 30: '1 mes', 0: 'Siempre'};

  static const _fotos = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'bmp'};
  static const _videos = {'mp4', 'mov', 'webm', '3gp', 'mkv', 'avi', 'mpeg'};
  static const _voz = {'m4a', 'aac', 'ogg', 'oga', 'opus', 'mp3', 'wav', 'amr'};

  /// La categoría de un archivo de `chat_adjuntos` por su extensión (la miniatura `_mini.jpg` es una foto).
  static String categoriaDe(String nombre) {
    final i = nombre.lastIndexOf('.');
    final ext = i < 0 ? '' : nombre.substring(i + 1).toLowerCase();
    if (_fotos.contains(ext)) return 'fotos';
    if (_videos.contains(ext)) return 'videos';
    if (_voz.contains(ext)) return 'voz';
    return 'documentos';
  }

  static Future<List<(String, File)>> _archivos() async {
    final tmp = (await getTemporaryDirectory()).path;
    final out = <(String, File)>[];
    final adjuntos = Directory('$tmp/chat_adjuntos');
    if (await adjuntos.exists()) {
      await for (final e in adjuntos.list(followLinks: false)) {
        if (e is File && !e.path.endsWith('.parcial')) out.add((categoriaDe(e.uri.pathSegments.last), e));
      }
    }
    final perfiles = Directory('$tmp/fotos_perfil');
    if (await perfiles.exists()) {
      await for (final e in perfiles.list(followLinks: false)) {
        if (e is File) out.add(('perfiles', e));
      }
    }
    return out;
  }

  /// Los bytes de cada categoría de la caché del chat.
  static Future<Map<String, int>> medir() async {
    final m = {for (final c in categorias) c: 0};
    for (final (cat, f) in await _archivos()) {
      try {
        m[cat] = (m[cat] ?? 0) + await f.length();
      } catch (_) {}
    }
    return m;
  }

  static Future<int> _bytesDeCarpeta(Directory dir) async {
    var suma = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final e in dir.list(recursive: true, followLinks: false)) {
        if (e is File && !e.path.endsWith('.parcial') && !e.path.endsWith('.tmp')) {
          try {
            suma += await e.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return suma;
  }

  /// Mide el espacio ocupado por el material sin conexión (catálogo, fotos de productos, carteras y tableros).
  static Future<Map<String, int>> medirOffline() async {
    final desgloseCat = await CatalogoOffline.instancia.medirDesglose();
    var tableros = 0;
    try {
      final support = await getApplicationSupportDirectory();
      for (final sub in const [
        'visitas_offline',
        'pos_offline',
        'cobros_offline',
        'agenda_offline',
        'predespacho_offline',
        'rutas_entrega_offline',
        'clientes_nuevos_offline',
      ]) {
        tableros += await _bytesDeCarpeta(Directory('${support.path}/$sub'));
      }
    } catch (_) {}
    try {
      final docs = await getApplicationDocumentsDirectory();
      for (final sub in const ['visitas_offline', 'cobros_offline', 'cobros_cola', 'conteos_offline', 'checkin_diario_cola']) {
        tableros += await _bytesDeCarpeta(Directory('${docs.path}/$sub'));
      }
    } catch (_) {}
    return {
      'catalogo_datos': desgloseCat.bytesDatos,
      'catalogo_fotos': desgloseCat.bytesFotos,
      'tableros_y_carteras': tableros,
    };
  }

  /// Elimina fotos de productos huérfanas que ya no referencia ningún almacén descargado.
  static Future<int> limpiarFotosProductosHuerfanas() => CatalogoOffline.instancia.limpiarFotosHuerfanas();

  /// Borra lo de esas categorías. Devuelve cuántos bytes se liberaron.
  static Future<int> borrar(Set<String> cats) async {
    var libres = 0;
    for (final (cat, f) in await _archivos()) {
      if (!cats.contains(cat)) continue;
      try {
        libres += await f.length();
        await f.delete();
      } catch (_) {}
    }
    if (cats.contains('perfiles')) CacheFotos.olvidar();
    // Las fotos ya decodificadas en memoria también: si no, se seguirían viendo las borradas.
    PaintingBinding.instance.imageCache.clear();
    return libres;
  }

  /// «Conservar multimedia»: borra lo bajado hace más de [dias] días (0 = nunca). Se mira al abrir la app.
  static Future<int> limpiarViejos(int dias, {DateTime? ahora}) async {
    if (dias <= 0) return 0;
    final limite = (ahora ?? DateTime.now()).subtract(Duration(days: dias));
    var libres = 0;
    for (final (cat, f) in await _archivos()) {
      try {
        if ((await f.lastModified()).isBefore(limite)) {
          libres += await f.length();
          await f.delete();
          if (cat == 'perfiles') CacheFotos.olvidar();
        }
      } catch (_) {}
    }
    return libres;
  }

  /// «12,4 MB», «830 KB», «0 B».
  static String legible(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const u = ['KB', 'MB', 'GB'];
    var v = bytes / 1024;
    var i = 0;
    while (v >= 1024 && i < u.length - 1) {
      v /= 1024;
      i++;
    }
    final t = v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    return '${t.replaceAll('.', ',')} ${u[i]}';
  }
}
