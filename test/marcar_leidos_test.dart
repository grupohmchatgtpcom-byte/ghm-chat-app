import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Conversacion _conv(int id, int noLeidos) => Conversacion.fromJson({
      'id': id,
      'tipo': 'grupo',
      'titulo': 'Chat $id',
      'no_leidos': noLeidos,
    });

void main() {
  test('marcarLeidos(todos: true) envía todos=1 y pone todos los noLeidos en 0', () async {
    String? ultimoPath;
    Map<String, String>? ultimoBody;
    final api = Api(
      cliente: MockClient((req) async {
        ultimoPath = req.url.path;
        ultimoBody = req.bodyFields;
        return http.Response(
          jsonEncode({
            'ok': true,
            'marcadas': 2,
            'actualizadas': [
              {'id': 10, 'ultimo_leido_id': 100},
              {'id': 20, 'ultimo_leido_id': 200},
            ],
          }),
          200,
        );
      }),
    )..token = 'tok-test';

    final chats = ChatsEstado(api, observarCicloDeVida: false)
      ..conversaciones = [_conv(10, 3), _conv(20, 5), _conv(30, 0)]
      ..totalNoLeidos = 8;

    final res = await chats.marcarLeidos(todos: true);

    expect(res.error, isNull);
    expect(res.marcadas, 2);
    expect(ultimoPath, endsWith('/ajax/leidos'));
    expect(ultimoBody?['todos'], '1');
    expect(chats.totalNoLeidos, 0);
    expect(chats.conversaciones.every((c) => c.noLeidos == 0), isTrue);
  });

  test('marcarLeidos(convIds) envía conversacion_ids y limpia solo los seleccionados', () async {
    Map<String, String>? ultimoBody;
    final api = Api(
      cliente: MockClient((req) async {
        ultimoBody = req.bodyFields;
        return http.Response(
          jsonEncode({
            'ok': true,
            'marcadas': 1,
            'actualizadas': [
              {'id': 10, 'ultimo_leido_id': 100},
            ],
          }),
          200,
        );
      }),
    )..token = 'tok-test';

    final chats = ChatsEstado(api, observarCicloDeVida: false)
      ..conversaciones = [_conv(10, 3), _conv(20, 5)]
      ..totalNoLeidos = 8;

    final res = await chats.marcarLeidos(convIds: [10]);

    expect(res.error, isNull);
    expect(res.marcadas, 1);
    expect(ultimoBody?['conversacion_ids'], '10');
    expect(chats.conversaciones.firstWhere((c) => c.id == 10).noLeidos, 0);
    expect(chats.conversaciones.firstWhere((c) => c.id == 20).noLeidos, 5);
    expect(chats.totalNoLeidos, 5);
  });
}
