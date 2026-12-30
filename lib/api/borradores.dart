import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';

/// El borrador de un formulario (29 oct 2026), como el del cobro: lo escrito a medias se guarda en el teléfono a cada
/// cambio y, al volver a abrir el formulario, se ofrece seguir con él («¿Lo sigues o empiezas otro?»). Sin esto, si el
/// envío fallaba (sin señal) y se salía de la pantalla, o Android cerraba la app (la cámara a veces lo hace), se perdía
/// lo escrito y las fotos de una visita.
///
/// - Uno por formulario y por persona: la [clave] lleva el usuario (`u35_borrador_visita`).
/// - Vale [vigencia] (12 h, como el cobro): uno más viejo se descarta solo al abrir.
/// - Las fotos y los archivos se COPIAN a una carpeta de la app ([copiar]): la cámara y el selector los dejan en la
///   caché, que Android vacía, y el borrador apuntaría a nada. Al enviar o al «Empezar otro» ([descartar]) se borran.
/// - Guardar a cada tecla sería escribir a disco cientos de veces: [guardarPronto] junta los cambios de medio segundo.
class Borrador {
  Borrador(this.local, {required this.clave, this.vigencia = const Duration(hours: 12)});

  final AlmacenLocal? local;
  final String clave;
  final Duration vigencia;

  Timer? _espera;
  bool _cerrado = false;

  /// Las escrituras van de una en una y en el orden en que se piden. Dos a la vez escribirían el mismo archivo
  /// temporal (`AlmacenEnArchivos`) y podrían dejar un JSON roto, que al abrir se tira. Y un guardado que llegara al
  /// disco DESPUÉS del descarte de un envío resucitaría lo ya enviado: al volver saldría «Tienes … a medias» con un
  /// pedido que ya se mandó, y reenviarlo lo duplicaría.
  Future<void> _ultima = Future<void>.value();

  Future<void> _enOrden(Future<void> Function() tarea) {
    final antes = _ultima;
    final esta = () async {
      try {
        await antes;
      } catch (_) {}
      try {
        await tarea();
      } catch (_) {
        // Sin disco, como antes: sin borrador.
      }
    }();
    _ultima = esta;
    return esta;
  }

  /// La carpeta de las copias (en las pruebas, una temporal).
  static Directory? carpetaDePrueba;

  Future<Directory> carpeta() async {
    final base = carpetaDePrueba?.path ?? '${(await getApplicationSupportDirectory()).path}/borradores';
    final d = Directory('$base/${clave.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_')}');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Lo guardado, si hay y no ha caducado (uno caducado o roto se borra). Sin el sello de cuándo se guardó.
  Future<Map<String, dynamic>?> leer() async {
    final crudo = await local?.leer(clave);
    if (crudo == null || crudo.isEmpty) return null;
    try {
      final d = jsonDecode(crudo);
      if (d is! Map<String, dynamic>) throw const FormatException('no es un borrador');
      final guardado = DateTime.tryParse(aTexto(d['_guardado']));
      if (guardado == null || DateTime.now().difference(guardado) > vigencia) {
        await descartar();
        return null;
      }
      return Map<String, dynamic>.of(d)..remove('_guardado');
    } catch (_) {
      await descartar();
      return null;
    }
  }

  /// Guarda [datos] ya (y cancela un guardado pendiente). Se toman tal como están ahora, aunque la escritura espere
  /// a la anterior.
  Future<void> guardar(Map<String, dynamic> datos) {
    _espera?.cancel();
    final l = local;
    if (_cerrado || l == null) return Future<void>.value();
    final String texto;
    try {
      texto = jsonEncode({...datos, '_guardado': DateTime.now().toIso8601String()});
    } catch (_) {
      return Future<void>.value();
    }
    return _enOrden(() => l.guardar(clave, texto));
  }

  /// Guarda dentro de medio segundo lo que dé [datos] entonces: los cambios seguidos (cada tecla) se juntan.
  void guardarPronto(Map<String, dynamic> Function() datos) {
    _espera?.cancel();
    if (_cerrado) return;
    _espera = Timer(const Duration(milliseconds: 500), () => unawaited(guardar(datos())));
  }

  /// Una copia del archivo [ruta] en la carpeta del borrador; su ruta (la misma si ya estaba ahí). Lanza si no está.
  Future<String> copiar(String ruta) async {
    final dir = await carpeta();
    if (File(ruta).parent.path == dir.path) return ruta;
    final nombre = ruta.split(Platform.pathSeparator).last.split('/').last;
    final destino = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_$nombre';
    await File(ruta).copy(destino);
    return destino;
  }

  /// Las rutas de [rutas] que siguen en el teléfono (una copia que Android o alguien borró, fuera).
  static List<String> queExisten(Iterable<String> rutas) => [for (final r in rutas) if (r.isNotEmpty && File(r).existsSync()) r];

  /// Fuera: lo guardado y sus copias. Al enviar, o al elegir «Empezar otro».
  Future<void> descartar() async {
    _espera?.cancel();
    final l = local;
    // Detrás de lo que se esté escribiendo: el descarte es lo último que llega al disco.
    if (l != null) await _enOrden(() => l.guardar(clave, ''));
    try {
      final dir = await carpeta();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  /// Ya no se guarda nada más (la pantalla se cerró o ya se envió). Lo que estaba por guardarse, se guarda antes con
  /// [guardar] si hace falta.
  void cerrar() {
    _espera?.cancel();
    _cerrado = true;
  }

  /// Limpia carpetas huérfanas bajo `/borradores` y JSON de formularios (`u<id>_borrador_*`) vencidos hace más de [maxEdad]
  /// (por defecto 7 días), sin tocar jamás carpetas de colas offline ni borradores de conteo en cola (`*_conteos_offline_cola`).
  static Future<int> limpiarVencidos({
    AlmacenLocal? local,
    Duration maxEdad = const Duration(days: 7),
    DateTime Function()? ahora,
  }) async {
    final hoy = (ahora ?? DateTime.now)();
    var limpiados = 0;

    // 1. Recolecta claves protegidas de conteos de inventario en cola para no tocarlas nunca.
    final protegidas = <String>{};
    if (local is AlmacenEnMemoria) {
      for (final e in local.datos.entries) {
        if (e.key.endsWith('_conteos_offline_cola') && e.value.isNotEmpty) {
          try {
            final dec = jsonDecode(e.value);
            if (dec is List) {
              for (final x in dec) {
                if (aTexto(x).isNotEmpty) protegidas.add(aTexto(x));
              }
            }
          } catch (_) {}
        }
      }
    } else if (local is AlmacenEnArchivos) {
      try {
        final baseApp = await getApplicationSupportDirectory();
        final dirChat = Directory('${baseApp.path}/chat_local');
        if (await dirChat.exists()) {
          await for (final ent in dirChat.list(followLinks: false)) {
            if (ent is! File || !ent.path.endsWith('_conteos_offline_cola.json')) continue;
            try {
              final dec = jsonDecode(await ent.readAsString());
              if (dec is List) {
                for (final x in dec) {
                  if (aTexto(x).isNotEmpty) protegidas.add(aTexto(x));
                }
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }

    bool jsonEstaVigente(String? raw) {
      if (raw == null || raw.isEmpty) return false;
      try {
        final d = jsonDecode(raw);
        if (d is! Map<String, dynamic>) return false;
        final ts = DateTime.tryParse(aTexto(d['_guardado']));
        if (ts == null) return false;
        return hoy.difference(ts) <= maxEdad;
      } catch (_) {
        return false;
      }
    }

    // 2. Limpia subcarpetas de copias en `/borradores` cuya edad supere `maxEdad` y no tengan JSON vigente.
    try {
      final baseRuta = carpetaDePrueba?.path ?? '${(await getApplicationSupportDirectory()).path}/borradores';
      final raiz = Directory(baseRuta);
      if (await raiz.exists()) {
        await for (final ent in raiz.list(followLinks: false)) {
          if (ent is! Directory) continue;
          final nombre = ent.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
          if (nombre.isEmpty || protegidas.contains(nombre)) continue;
          final rawJson = local != null ? await local.leer(nombre) : null;
          if (jsonEstaVigente(rawJson)) continue;

          DateTime? ultimaModArchivos;
          await for (final arch in ent.list(recursive: true, followLinks: false)) {
            if (arch is! File) continue;
            try {
              final mod = (await arch.stat()).modified;
              if (ultimaModArchivos == null || mod.isAfter(ultimaModArchivos)) {
                ultimaModArchivos = mod;
              }
            } catch (_) {}
          }
          final ultimaMod = ultimaModArchivos ?? (await ent.stat()).modified;
          if (hoy.difference(ultimaMod) > maxEdad) {
            await ent.delete(recursive: true);
            if (local != null) await local.guardar(nombre, '');
            limpiados++;
          }
        }
      }
    } catch (_) {}

    // 3. Limpia entradas JSON `u<uid>_borrador_*` vencidas en `AlmacenLocal`.
    final reBorrador = RegExp(r'^u\d+_borrador_');
    if (local is AlmacenEnMemoria) {
      final aBorrar = <String>[];
      for (final e in local.datos.entries) {
        if (!reBorrador.hasMatch(e.key) || protegidas.contains(e.key) || e.value.isEmpty) continue;
        if (!jsonEstaVigente(e.value)) aBorrar.add(e.key);
      }
      for (final k in aBorrar) {
        local.datos.remove(k);
        limpiados++;
      }
    } else if (local is AlmacenEnArchivos) {
      try {
        final baseApp = await getApplicationSupportDirectory();
        final dirChat = Directory('${baseApp.path}/chat_local');
        if (await dirChat.exists()) {
          await for (final ent in dirChat.list(followLinks: false)) {
            if (ent is! File || !ent.path.endsWith('.json')) continue;
            final nombreArch = ent.uri.pathSegments.last;
            final clave = nombreArch.substring(0, nombreArch.length - 5);
            if (!reBorrador.hasMatch(clave) || protegidas.contains(clave)) continue;
            try {
              final raw = await ent.readAsString();
              if (!jsonEstaVigente(raw)) {
                await ent.delete();
                limpiados++;
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }

    return limpiados;
  }
}

/// «Tienes [titulo] a medias»: true = seguir; false = empezar otro (y se descarta). Como el del cobro. El «atrás» del
/// teléfono cierra el diálogo sin respuesta y cuenta como SEGUIR: lo único que borra lo guardado es tocar «Empezar
/// otro», nunca un gesto sin querer.
Future<bool> preguntarSiSeguirBorrador(BuildContext context, {required String titulo, String texto = 'Lo dejaste sin enviar. ¿Lo sigues o empiezas otro?'}) async {
  final seguir = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (d) => AlertDialog(
      title: Text('Tienes $titulo a medias'),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Empezar otro')),
        FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Seguir')),
      ],
    ),
  );
  return seguir != false;
}
