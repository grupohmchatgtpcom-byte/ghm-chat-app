import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/ritmo.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/comentarios_estado.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// El ritmo de lo que la app pide (app 0.9.31, 9 nov 2026): el servidor se cayó de 13:45 a 14:09 y el chat era cerca del
// 40 % de lo que recibía. Con Ably, el sondeo es un latido y los timbres avisan; si el servidor falla, se espera.

void main() {
  setUp(Ritmo.instancia.reiniciar);
  tearDown(Ritmo.instancia.reiniciar);

  test('tras un fallo del servidor se espera 10, 20, 40 s y después cada minuto', () {
    expect(esperaTrasFallos(0), isNull);
    expect(esperaTrasFallos(1), const Duration(seconds: 10));
    expect(esperaTrasFallos(2), const Duration(seconds: 20));
    expect(esperaTrasFallos(3), const Duration(seconds: 40));
    expect(esperaTrasFallos(4), const Duration(minutes: 1));
    expect(esperaTrasFallos(12), const Duration(minutes: 1));
  });

  test('el latido queda por debajo de las ventanas de 150 s del servidor', () {
    expect(ChatsEstado.latido, lessThan(const Duration(seconds: 150)));
    expect(ChatsEstado.latido, greaterThanOrEqualTo(const Duration(seconds: 90)));
  });

  test('con el servidor caído (508), el siguiente sondeo espera aunque lo pidan', () async {
    var pedidos = 0;
    final chats = ChatsEstado(
      Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/poll')) pedidos++;
        return http.Response('Resource Limit Is Reached', 508);
      })),
      observarCicloDeVida: false,
    );
    await chats.sondear();
    expect(pedidos, 1);
    await chats.sondear();
    expect(pedidos, 1, reason: 'reintentar seguido lo mantenía caído');
    chats.dispose();
  });

  test('el timbre «coment» repasa el hilo abierto de ese documento, y no otro', () async {
    final pedidas = <String>[];
    final hilo = HiloEstado(
      api: Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'ok': true, 'yo': 1, 'personas': [], 'hilo': 3, 'comentarios': [], 'hay_mas': false});
      })),
      tipo: 'pedido',
      entidad: 7,
    );
    await hilo.cargar();
    expect(pedidas.length, 1);
    Ritmo.instancia.comento('pedido', 8);
    await pumpEventQueue();
    expect(pedidas.length, 1, reason: 'otro documento');
    Ritmo.instancia.comento('pedido', 7);
    await pumpEventQueue();
    expect(pedidas.length, 2);
    hilo.dispose();
  });

  test('el número de comentarios de una ficha se repasa al sonar su «coment», solo si está en pantalla', () async {
    final enviados = <http.Request>[];
    final c = ComentariosEstado(Api(cliente: MockClient((r) async {
      enviados.add(r);
      return respuestaJson({'ok': true, 'ids': [7], 'conteos': {'7': 1}, 'sin_leer': {'7': 1}, 'autores': {}});
    })));
    c.ver([(tipo: 'pedido', id: 7)]);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(enviados.length, 1);
    Ritmo.instancia.comento('cobro', 7);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(enviados.length, 1, reason: 'esa ficha no está aquí');
    Ritmo.instancia.comento('pedido', 7);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(enviados.length, 2);
    expect(c.de('pedido', 7)?.sinLeer, 1);
    c.dispose();
  });
}
