import 'dart:async';
import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/tiempo_real.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('separa los eventos SSE y se salta comentarios y latidos', () async {
    final lineas = Stream.fromIterable([
      ':ok',
      '',
      'event: heartbeat',
      'data: {}',
      '',
      'id: abc',
      'data: {"name":"chat","data":"{\\"conv\\":5}","channel":"usuario:35"}',
      '',
      'data: {"name":"escribiendo",',
      'data:  "data":"{\\"conv\\":5,\\"u\\":7,\\"n\\":\\"Ana\\"}"}',
      '',
    ]);

    final eventos = await eventosSse(lineas).toList();

    expect(eventos.map((e) => e['_evento']), ['heartbeat', 'message', 'message']);
    expect(eventos[1]['name'], 'chat');
    expect(eventos[2]['name'], 'escribiendo', reason: 'un data partido en dos líneas se une');
  });

  test('pide el permiso al sistema, lo cambia en Ably y avisa cada toque', () async {
    final pedidos = <String>[];
    final sse = StreamController<List<int>>();
    final cliente = MockClient.streaming((pedido, cuerpo) async {
      pedidos.add('${pedido.method} ${pedido.url.host}${pedido.url.path}');
      if (pedido.url.path.endsWith('/tiempo-real')) {
        return _json({'keyName': 'app.clave', 'ttl': 3600000, 'capability': '{"usuario:35":["subscribe"]}', 'clientId': 'u35', 'timestamp': 1, 'nonce': 'n', 'mac': 'm'});
      }
      if (pedido.url.host == 'rest.ably.io') {
        final enviado = jsonDecode(await cuerpo.bytesToString()) as Map;
        expect(enviado['mac'], 'm', reason: 'el permiso firmado va tal cual a Ably');
        return _json({'token': 'tok-1', 'expires': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch}, 201);
      }
      expect(pedido.url.host, 'realtime.ably.io');
      expect(pedido.url.queryParameters['accessToken'], 'tok-1');
      expect(pedido.url.queryParameters['channels'], 'usuario:35');
      return http.StreamedResponse(sse.stream, 200);
    });
    final api = Api(cliente: cliente)..token = 'ghmc_x';
    final tr = TiempoReal(api, canal: 'usuario:35', cliente: cliente);
    final toques = <Toque>[];
    final sub = tr.toques.listen(toques.add);

    await tr.arrancar();
    sse.add(utf8.encode('data: {"name":"chat","data":"{\\"conv\\":5}"}\n\n'));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(tr.conectado, isTrue);
    expect(toques.single.evento, 'chat');
    expect(toques.single.conv, 5);
    expect(pedidos.first, 'GET sistema.grupohmvenezuela.com/api/chat/v1/tiempo-real');

    tr.cerrar();
    await sub.cancel();
    await sse.close();
  });
}

http.StreamedResponse _json(Object cuerpo, [int status = 200]) => http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(cuerpo))),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
