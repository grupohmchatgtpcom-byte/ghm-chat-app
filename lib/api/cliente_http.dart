import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// El User-Agent de la app, también para el GPS de la ruta, que sale por su cuenta (`RutaGpsService`).
String agenteHttp() => 'Dart/${Platform.version.split(' ').first.split('.').take(2).join('.')} (dart:io)';

/// El cliente HTTP de la API (24 oct 2026). En Android, Cronet (el motor de red de Chrome) con HTTP/2 y QUIC: una sola
/// conexión cifrada que se reutiliza para todo. El `http` de Dart solo habla HTTP/1.1, y el servidor corta la conexión
/// ociosa a los pocos segundos: casi cada sondeo, cada foto y cada aviso pagaba otra vez la conexión cifrada, que en
/// datos móviles es lo que más tarda.
///
/// Sin Cronet (un teléfono sin los servicios de Google, o las pruebas en el ordenador), el de siempre. Va con el mismo
/// User-Agent que el de Dart: el anti-bots del hosting no tiene por qué verla distinta.
http.Client clienteHttp() {
  final agente = agenteHttp();
  if (Platform.isAndroid) {
    try {
      final motor = CronetEngine.build(
        cacheMode: CacheMode.disabled,
        enableHttp2: true,
        enableQuic: true,
        enableBrotli: true,
        userAgent: agente,
      );
      return CronetClient.fromCronetEngine(motor, closeEngine: true);
    } catch (_) {
      // Sin el Cronet de los servicios de Google: el de siempre.
    }
  }
  return IOClient(HttpClient()
    ..idleTimeout = const Duration(seconds: 30)
    ..userAgent = agente);
}
