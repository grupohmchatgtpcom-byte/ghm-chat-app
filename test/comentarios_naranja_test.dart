import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// Los comentarios nuevos de las fichas, en el chat (app 0.9.32, 10 nov 2026, el usuario: «cuando comentan una ficha o
// hilo, que salga un símbolo de mensaje en naranja, y al entrar al chat el símbolo con la cantidad de comentarios, y al
// darle me lleve a las fichas que comentaron, como lo hace con las menciones»). Contra `comentarios` de la lista de chats
// y `nuevos` de `ajax/menciones` (`ComentariosNuevosTest` en el servidor).

void main() {
  test('la lista trae cuántos comentarios nuevos tiene cada chat', () {
    final c = Conversacion.fromJson({...conversacionJson(id: 5), 'comentarios': 3});
    expect(c.comentarios, 3);
    expect(Conversacion.fromJson(c.toJson()).comentarios, 3, reason: 'lo guardado en el teléfono lo conserva');
    expect(Conversacion.fromJson(conversacionJson(id: 6)).comentarios, 0, reason: 'un servidor de antes: nada');
  });

  test('el botón 💬 trae los comentarios nuevos, se repide si la lista dice más y se apaga al abrir la ficha', () async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      return respuestaJson({
        'ok': true,
        'pendientes': [],
        'comentarios': [],
        'nuevos': [
          {'mensaje_id': 40, 'tipo': 'pedido', 'entidad': 7, 'n': 2},
          {'mensaje_id': 44, 'tipo': 'observacion', 'entidad': 9, 'n': 1},
        ],
      });
    }));
    // Un privado sin menciones: se piden porque la lista dice que hay comentarios nuevos.
    final e = ConversacionEstado(api, Conversacion.fromJson({...conversacionJson(id: 8), 'comentarios': 3}), miId: 3, miNombre: 'Yo');
    final avisos = <int>[];
    e.alCambiarComentarios = avisos.add;
    await e.cargarMenciones();
    expect(pedidos.map((r) => r.url.queryParameters['accion']), ['pendientes']);
    expect(e.totalComentariosNuevos, 3);
    expect(e.totalMenciones, 0, reason: 'no es una mención: es el otro botón');
    expect(e.comentariosNuevos.first.mensajeId, 40, reason: 'el más viejo primero');
    expect(avisos.last, 3, reason: 'la lista se pone al día');

    e.siLaListaTraeMas(0, 3);
    await Future<void>.delayed(Duration.zero);
    expect(pedidos, hasLength(1), reason: 'la lista dice los mismos: no se pide');
    e.siLaListaTraeMas(0, 4);
    await Future<void>.delayed(Duration.zero);
    expect(pedidos, hasLength(2), reason: 'llegó un comentario con el chat abierto');

    e.comentariosVistos('pedido', 7);
    expect(e.totalComentariosNuevos, 1);
    expect(avisos.last, 1);
  });

  test('llevar a la ficha la da por vista con ficha_vista, sin abrir sus comentarios', () async {
    final posts = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        posts.add(r);
        return respuestaJson({'ok': true, 'marcadas': 2});
      }
      return respuestaJson({
        'ok': true,
        'pendientes': [],
        'comentarios': [
          {'mensaje_id': 40, 'tipo': 'pedido', 'entidad': 7, 'n': 1},
        ],
        'nuevos': [
          {'mensaje_id': 40, 'tipo': 'pedido', 'entidad': 7, 'n': 2},
          {'mensaje_id': 44, 'tipo': 'observacion', 'entidad': 9, 'n': 1},
        ],
      });
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson({...conversacionJson(id: 8, tipo: 'grupo'), 'comentarios': 3}), miId: 3, miNombre: 'Yo');
    await e.cargarMenciones();
    expect(e.totalComentariosNuevos, 3);
    expect(e.totalMenciones, 1);

    await e.fichaVista('pedido', 7);
    expect(posts.single.bodyFields, {'accion': 'ficha_vista', 'conv': '8', 'tipo': 'pedido', 'entidad': '7'});
    expect(e.totalComentariosNuevos, 1, reason: 'el botón pasa a la siguiente ficha');
    expect(e.totalMenciones, 0, reason: 'y la «@» de esa ficha también');
  });

  test('sin nada en la lista, un privado no gasta el viaje', () async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      return respuestaJson({'ok': true});
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 8)), miId: 3, miNombre: 'Yo');
    await e.cargarMenciones();
    expect(pedidos, isEmpty);
  });

  testWidgets('el 💬 naranja con su número en la fila del chat', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/carpetas')) return respuestaJson({'ok': true, 'carpetas': []});
      return respuestaJson({
        'ok': true,
        'conversaciones': [
          {...conversacionJson(id: 1, titulo: 'Ventas Oriente', tipo: 'grupo'), 'comentarios': 3},
          conversacionJson(id: 2, titulo: 'Chofer Luis'),
        ],
      });
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    expect(find.byKey(const ValueKey('chat_coment_nuevos')), findsOneWidget, reason: 'solo el chat con comentarios nuevos');
    expect(find.descendant(of: find.byKey(const ValueKey('chat_coment_nuevos')), matching: find.text('3')), findsOneWidget);
    expect(find.byIcon(Icons.mode_comment_rounded), findsOneWidget);

    chats.ponerComentarios(1, 0);
    await tester.pump();
    expect(find.byKey(const ValueKey('chat_coment_nuevos')), findsNothing, reason: 'visto en el chat, se apaga en la lista');
    chats.dispose();
  });
}
