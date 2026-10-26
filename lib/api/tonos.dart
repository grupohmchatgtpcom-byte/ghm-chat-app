import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// El sonido de los avisos de un chat, elegido en el teléfono (26 oct 2026, como Telegram). [uri] vacía = sin sonido.
class TonoDeChat {
  const TonoDeChat({required this.uri, required this.nombre});

  factory TonoDeChat.fromJson(Map<String, dynamic> j) => TonoDeChat(uri: '${j['uri'] ?? ''}', nombre: '${j['nombre'] ?? ''}');

  final String uri;
  final String nombre;

  bool get mudo => uri.isEmpty;

  Map<String, dynamic> toJson() => {'uri': uri, 'nombre': nombre};
}

/// Lo que contestó el selector de sonidos de Android.
class EleccionDeTono {
  const EleccionDeTono._({this.tono, this.predeterminado = false, this.error});

  static const cancelada = EleccionDeTono._();

  /// El elegido; null con [predeterminado] (el de siempre) o si se canceló.
  final TonoDeChat? tono;
  final bool predeterminado;
  final String? error;

  bool get hayCambio => tono != null || predeterminado;
}

/// Los tonos de cada chat. Son del TELÉFONO, no de la cuenta (como en Telegram): se guardan en un archivo, que lee
/// también el motor de los avisos con la app cerrada (`BandejaAvisos`).
///
/// En Android el sonido es del CANAL de avisos y no se puede cambiar una vez creado: cada chat con tono propio tiene su
/// canal ([canalDe]), con el tono en el id; cambiar el tono crea otro y el viejo se borra.
class TonosDeChats extends ChangeNotifier {
  TonosDeChats._();

  static final instancia = TonosDeChats._();

  static const _canal = MethodChannel('ghm.chat/tonos');

  /// Dónde se guardan (cambiable en las pruebas).
  @visibleForTesting
  static Future<File> Function() archivo = () async => File('${(await getApplicationSupportDirectory()).path}/tonos_chats.json');

  Map<int, TonoDeChat>? _tonos;

  /// El tono de un chat; null = el de siempre. [fresco] vuelve a leer el archivo (el motor de los avisos: la app pudo
  /// cambiarlo mientras tanto).
  Future<TonoDeChat?> de(int conv, {bool fresco = false}) async {
    if (fresco) _tonos = null;
    return (await _cargar())[conv];
  }

  /// Olvida lo leído (pruebas).
  @visibleForTesting
  void reiniciar() => _tonos = null;

  /// El ya leído, para pintar sin esperar.
  TonoDeChat? deYa(int conv) => _tonos?[conv];

  Future<Map<int, TonoDeChat>> _cargar() async {
    final ya = _tonos;
    if (ya != null) return ya;
    final m = <int, TonoDeChat>{};
    try {
      final f = await archivo();
      if (await f.exists()) {
        final d = jsonDecode(await f.readAsString());
        if (d is Map) {
          for (final e in d.entries) {
            final conv = int.tryParse('${e.key}') ?? 0;
            if (conv > 0 && e.value is Map) m[conv] = TonoDeChat.fromJson(Map<String, dynamic>.from(e.value as Map));
          }
        }
      }
    } catch (_) {
      // Un archivo roto: todos con el de siempre.
    }
    return _tonos = m;
  }

  /// Pone el tono de un chat (null = el de siempre). Devuelve el canal que deja de usarse, para borrarlo.
  Future<String?> poner(int conv, TonoDeChat? tono) async {
    final m = await _cargar();
    final viejo = canalDe(conv, m[conv]);
    if (tono == null) {
      m.remove(conv);
    } else {
      m[conv] = tono;
    }
    try {
      final f = await archivo();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode({for (final e in m.entries) '${e.key}': e.value.toJson()}));
    } catch (_) {
      // Sin poder guardar, vale hasta cerrar la app.
    }
    notifyListeners();
    return viejo == canalDe(conv, tono) ? null : viejo;
  }

  /// El canal de avisos de un chat con tono propio; null = el canal «mensajes» de siempre.
  static String? canalDe(int conv, TonoDeChat? tono) => tono == null ? null : 'conv_${conv}_${tono.mudo ? 'mudo' : huella(tono.uri)}';

  /// Una huella corta y estable del tono (el hashCode de Dart no es igual entre ejecuciones de la app).
  static String huella(String s) {
    var h = 7;
    for (final c in s.codeUnits) {
      h = (h * 31 + c) & 0x7FFFFFFF;
    }
    return h.toRadixString(36);
  }

  /// Abre el selector de sonidos de Android, con el que tiene ahora marcado.
  static Future<EleccionDeTono> elegir({required String titulo, TonoDeChat? actual}) async {
    try {
      final r = await _canal.invokeMapMethod<String, dynamic>('elegir', {'titulo': titulo, 'actual': actual?.uri});
      return eleccionDe(r);
    } catch (_) {
      return const EleccionDeTono._(error: 'Este teléfono no deja elegir el sonido desde la app.');
    }
  }

  /// La respuesta de `MainActivity`: {cancelado}, {predeterminado}, {error} o {uri, nombre} (uri vacía = ninguno).
  @visibleForTesting
  static EleccionDeTono eleccionDe(Map<String, dynamic>? r) {
    if (r == null || r['cancelado'] == true) return EleccionDeTono.cancelada;
    if (r['error'] != null) return EleccionDeTono._(error: '${r['error']}');
    if (r['predeterminado'] == true) return const EleccionDeTono._(predeterminado: true);
    final uri = '${r['uri'] ?? ''}';
    final nombre = '${r['nombre'] ?? ''}'.trim();
    return EleccionDeTono._(tono: TonoDeChat(uri: uri, nombre: uri.isEmpty ? 'Ninguno' : (nombre.isEmpty ? 'Sonido' : nombre)));
  }

  /// Lo que se enseña en la fila «Sonido de notificación».
  static String nombreDe(TonoDeChat? tono) => tono == null ? 'Predeterminado' : (tono.mudo ? 'Ninguno' : tono.nombre);
}
