import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// Los mensajes [desde]..[hasta] de Ana, uno por minuto.
List<Map<String, dynamic>> mensajes(int desde, int hasta) => [
      for (var i = desde; i <= hasta; i++)
        mensajeJson(id: i, contenido: 'Mensaje número $i', fecha: '2026-10-29 ${(8 + i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}:00'),
    ];

/// Un chat con [noLeidos] sin leer desde el 30.
Conversacion conNoLeidos(int noLeidos) => Conversacion.fromJson({...conversacionJson(id: 5, noLeidos: noLeidos), 'ultimo_leido_id': 30});

/// Abrir un chat con mensajes no leídos lleva a la banda «N mensajes no leídos», como la web (`colocarAlAbrir`), y
/// no al último mensaje (29 oct 2026).
void main() {
  test('lo guardado en el teléfono se pinta antes y no cuenta como cargado; la apertura pide hasta el primero sin leer', () async {
    final local = AlmacenEnMemoria();
    await local.guardar('u3_conv_5', jsonEncode(mensajes(1, 30)));
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({'ok': true, 'mensajes': mensajes(1, 105), 'max_leido_id': 0, 'hay_mas': false});
      }
      return respuestaJson({'ok': true});
    }));
    final e = ConversacionEstado(api, conNoLeidos(75), miId: 3, miNombre: 'Yo', local: local);
    final vistos = <(int, bool, bool)>[];
    e.addListener(() => vistos.add((e.mensajes.length, e.cargando, e.recibido)));

    expect(e.recibido, isFalse);
    await e.cargar();

    expect(vistos.first, (30, false, false), reason: 'lo guardado, al instante, todavía sin lo no leído: aquí no se coloca');
    expect(vistos.last, (105, false, true));
    expect(pedidas.firstWhere((r) => r.url.path.endsWith('/ajax/mensajes')).url.queryParameters['limite'], '85',
        reason: '75 sin leer y 10 de antes, como la web');
    e.dispose();
  });

  test('el tope de la apertura: 50 con pocos sin leer y 100 como mucho', () async {
    for (final (n, limite) in [(0, '50'), (5, '50'), (60, '70'), (300, '100')]) {
      String? pedido;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/mensajes')) pedido = r.url.queryParameters['limite'];
        return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false});
      }));
      final e = ConversacionEstado(api, conNoLeidos(n), miId: 3, miNombre: 'Yo');
      await e.cargar();
      expect(pedido, limite, reason: '$n sin leer');
      e.dispose();
    }
  });

  testWidgets('al abrir con 30 sin leer, la pantalla sube hasta la banda aunque lo guardado se pinte antes', (tester) async {
    final local = AlmacenEnMemoria();
    await local.guardar('u0_conv_5', jsonEncode(mensajes(1, 30)));
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({'ok': true, 'mensajes': mensajes(1, 60), 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
      }
      return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local);
    final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ConversacionPantalla(conversacion: conNoLeidos(30), chats: chats)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('30 mensajes no leídos'), findsOneWidget, reason: 'abre en la banda, no en el último mensaje');
    expect(find.textContaining('Mensaje número 31'), findsOneWidget, reason: 'el primero sin leer, debajo de la banda');
    expect(find.textContaining('Mensaje número 60'), findsNothing, reason: 'el último queda más abajo, fuera de la pantalla');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });
}
