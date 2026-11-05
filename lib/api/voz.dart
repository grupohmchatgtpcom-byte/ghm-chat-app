import 'package:flutter/services.dart';

/// La voz de la navegación: el habla de Android (`MainActivity`), porque el WebView del mapa no la trae.
class VozDeRuta {
  VozDeRuta._();

  static const _canal = MethodChannel('ghm.chat/voz');

  static Future<void> decir(String texto) async {
    try {
      await _canal.invokeMethod<void>('decir', {'texto': texto});
    } catch (_) {
      // Sin voz la guía se sigue viendo en pantalla.
    }
  }

  static Future<void> callar() async {
    try {
      await _canal.invokeMethod<void>('callar');
    } catch (_) {}
  }
}
