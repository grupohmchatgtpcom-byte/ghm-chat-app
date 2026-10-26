import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

Map<String, dynamic> _carpeta(int id, String nombre, List<int> convs, {int orden = 0}) =>
    {'id': id, 'nombre': nombre, 'icono': '🚚', 'orden': orden, 'convs': convs};

void main() {
  test('las carpetas mandan los chats como conv_ids[] y guardan la lista que devuelve el servidor', () async {
    http.Request? pedida;
    final api = Api(cliente: MockClient((r) async {
      pedida = r;
      return respuestaJson({'ok': true, 'carpetas': [_carpeta(4, 'Rutas', [1, 2])]});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);

    final error = await chats.carpeta('agregar', carpetaId: 4, convs: [1, 2]);

    expect(error, isNull);
    expect(pedida!.bodyFields['accion'], 'agregar');
    expect(pedida!.bodyFields['conv_ids[0]'], '1');
    expect(pedida!.bodyFields['conv_ids[1]'], '2');
    expect(chats.carpetaDe(2)!.nombre, 'Rutas');
    expect(chats.carpetaDe(9), isNull);
    chats.dispose();
  });

  test('fijar y archivar mandan su valor; silenciar es permanente', () async {
    final pedidas = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/preferencias')) pedidas.add(r.bodyFields);
      return respuestaJson({'ok': true, 'conversaciones': [conversacionJson(id: 5)], 'carpetas': []});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    final c = chats.conversaciones.single;

    await chats.preferencia(c, 'favorito', valor: true);
    await chats.preferencia(c, 'archivado', valor: false);
    await chats.preferencia(c, 'silenciar');

    expect(pedidas[0], {'conversacion_id': '5', 'accion': 'favorito', 'valor': '1'});
    expect(pedidas[1], {'conversacion_id': '5', 'accion': 'archivado', 'valor': '0'});
    expect(pedidas[2], {'conversacion_id': '5', 'accion': 'silenciar', 'permanente': '1'});
    chats.dispose();
  });

  test('«Nuevo mensaje» abre el chat que crea el servidor', () async {
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/ajax/buscar_contactos')) {
        expect(r.bodyFields['iniciar_con'], '7');
        return respuestaJson({'ok': true, 'conversacion_id': 88});
      }
      return respuestaJson({'ok': true, 'conversaciones': [conversacionJson(id: 88, titulo: 'Ana Pérez')], 'carpetas': []});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);

    final (c, error) = await chats.iniciarCon(7, 'Ana Pérez');

    expect(error, isNull);
    expect(c!.id, 88);
    expect(c.titulo, 'Ana Pérez');
    chats.dispose();
  });

  testWidgets('los chats de una carpeta salen dentro de ella, no sueltos', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/carpetas')) {
        return respuestaJson({'ok': true, 'carpetas': [_carpeta(4, 'Rutas', [2])]});
      }
      return respuestaJson({
        'ok': true,
        'conversaciones': [conversacionJson(id: 1, titulo: 'Ventas Oriente', tipo: 'grupo'), conversacionJson(id: 2, titulo: 'Chofer Luis', noLeidos: 4)],
      });
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await chats.cargarCarpetas();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));

    expect(find.text('Rutas'), findsOneWidget);
    expect(find.text('Ventas Oriente'), findsOneWidget);
    expect(find.text('Chofer Luis'), findsOneWidget, reason: 'en la fila de la carpeta, como nombre');
    expect(find.text('4'), findsOneWidget, reason: 'la suma azul de la carpeta');

    await tester.tap(find.text('Rutas'));
    await tester.pump();
    expect(find.text('Ventas Oriente'), findsNothing);
    expect(find.text('🚚 Rutas'), findsOneWidget);

    chats.dispose();
  });
}
