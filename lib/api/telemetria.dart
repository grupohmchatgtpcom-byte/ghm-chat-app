import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import 'api.dart';

/// Reporte silencioso de crashes de la app Android hacia `/api/chat/v1/telemetria/crash`.
///
/// Deduplica en memoria para no saturar la red si un error se repite en bucle,
/// nunca bloquea la UI ni muestra alertas al usuario.
class TelemetriaApp {
  TelemetriaApp._();

  static final Set<String> _enviados = <String>{};
  static Api? _api;
  static String _modelo = '';

  static void configurar(Api api, {String modelo = ''}) {
    _api = api;
    if (modelo.isNotEmpty) _modelo = modelo;
  }

  static void instalarManejadores() {
    final prevFlutter = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails detalles) {
      unawaited(reportar(detalles.exceptionAsString(), detalles.stack));
      if (prevFlutter != null) {
        prevFlutter(detalles);
      } else {
        FlutterError.presentError(detalles);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(reportar(error.toString(), stack));
      return false;
    };
  }

  static Future<void> reportar(String mensaje, StackTrace? stack, {String pantalla = ''}) async {
    final api = _api;
    if (api == null || _enviados.length >= 15) return;
    final limpio = mensaje.trim();
    if (limpio.isEmpty) return;
    final traza = (stack?.toString() ?? '').trim();
    final clave = '$limpio|${traza.split('\n').take(4).join('\n')}';
    if (!_enviados.add(clave)) return;
    try {
      await api.post('/telemetria/crash', {
        'version_app': versionApp,
        if (_modelo.isNotEmpty) 'modelo': _modelo,
        if (pantalla.isNotEmpty) 'pantalla': pantalla,
        'mensaje': limpio.length > 500 ? limpio.substring(0, 500) : limpio,
        if (traza.isNotEmpty) 'stack_trace': traza.length > 4000 ? traza.substring(0, 4000) : traza,
      });
    } catch (_) {
      // Totalmente silencioso: nunca interrumpe al usuario.
    }
  }
}
