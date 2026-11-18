import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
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

  test('la «@» da la ficha por vista con ficha_vista, sin abrir sus comentarios; el 💬 de esa ficha sigue', () async {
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
    expect(e.totalMenciones, 0, reason: 'la «@» pasa a la siguiente');
    expect(e.totalComentariosNuevos, 3, reason: 'el 💬 sigue hasta abrir sus comentarios (18 nov 2026)');
  });

  test('el 💬 recorre las fichas sin quitarlas; tras la última vuelve a la primera, y se apagan al abrir sus comentarios', () async {
    final posts = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') posts.add(r);
      return respuestaJson({
        'ok': true,
        'pendientes': [],
        'comentarios': [],
        'nuevos': [
          {'mensaje_id': 40, 'tipo': 'pedido', 'entidad': 7, 'n': 2},
          {'mensaje_id': 44, 'tipo': 'observacion', 'entidad': 9, 'n': 1},
          {'mensaje_id': 47, 'tipo': 'pedido', 'entidad': 8, 'n': 1},
        ],
      });
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson({...conversacionJson(id: 8), 'comentarios': 4}), miId: 3, miNombre: 'Yo');
    await e.cargarMenciones();
    expect([for (var i = 0; i < 4; i++) e.siguienteComentarioNuevo()?.mensajeId], [40, 44, 47, 40], reason: 'tras la última, la primera');
    expect(e.totalComentariosNuevos, 4, reason: 'llevar a la ficha no la da por vista');
    expect(posts, isEmpty, reason: 'ni ficha_vista');

    // Se abrieron los comentarios de la que se estaba viendo: el siguiente toque va a la que sigue.
    expect(e.siguienteComentarioNuevo()?.mensajeId, 44);
    e.comentariosVistos('observacion', 9);
    expect(e.totalComentariosNuevos, 3);
    expect(e.siguienteComentarioNuevo()?.mensajeId, 40, reason: 'la vista ya no está: vuelve a la primera');
    e.comentariosVistos('pedido', 7);
    e.comentariosVistos('pedido', 8);
    expect(e.siguienteComentarioNuevo(), isNull);
  });

  testWidgets('tocar el 💬 lleva a la ficha y el número sigue: no llama a ficha_vista', (tester) async {
    final posts = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') posts.add(r);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({
          'ok': true,
          'mensajes': [for (var i = 1; i <= 50; i++) mensajeJson(id: i, contenido: 'Mensaje número $i', fecha: '2026-11-18 08:${(i % 60).toString().padLeft(2, '0')}:00')],
          'max_leido_id': 0,
          'hay_mas': false,
          'mensajes_fijados': [],
        });
      }
      if (r.url.path.endsWith('/ajax/menciones')) {
        return respuestaJson({
          'ok': true,
          'pendientes': [],
          'comentarios': [],
          'nuevos': [
            {'mensaje_id': 10, 'tipo': 'pedido', 'entidad': 7, 'n': 2},
            {'mensaje_id': 30, 'tipo': 'observacion', 'entidad': 9, 'n': 1},
          ],
        });
      }
      return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
    }));
    final conv = Conversacion.fromJson({...conversacionJson(id: 5), 'comentarios': 3});
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ConversacionPantalla(conversacion: conv, chats: chats)),
    ));
    await tester.pumpAndSettle();

    final boton = find.byKey(const ValueKey('chat_boton_coment'));
    expect(boton, findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Ir a la siguiente ficha con comentarios sin revisar')), findsOneWidget);
    for (final _ in [1, 2, 3]) {
      await tester.tap(boton);
      await tester.pumpAndSettle();
    }
    expect(find.descendant(of: boton, matching: find.text('3')), findsOneWidget, reason: 'el número sigue');
    expect(posts.where((r) => r.bodyFields['accion'] == 'ficha_vista'), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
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
