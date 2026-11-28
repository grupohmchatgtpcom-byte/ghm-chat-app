import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/telemetria.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('TelemetriaApp reporta crash silenciosamente y deduplica errores idénticos', () async {
    final envios = <http.Request>[];
    final api = Api(
      cliente: MockClient((r) async {
        envios.add(r);
        return http.Response(jsonEncode({'ok': true, 'id': 1}), 200, headers: {'content-type': 'application/json'});
      }),
    );

    TelemetriaApp.configurar(api, modelo: 'Pixel Test');
    final traza = StackTrace.fromString('#0 falloPrueba (test.dart:10)\n#1 main (main.dart:2)');

    await TelemetriaApp.reportar('Error único de prueba', traza, pantalla: 'Chats');
    await TelemetriaApp.reportar('Error único de prueba', traza, pantalla: 'Chats');

    expect(envios, hasLength(1), reason: 'Debe deduplicar el mismo error en memoria');
    expect(envios.first.url.path, endsWith('/telemetria/crash'));
    expect(envios.first.body, contains('Error'));
  });
}
