import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/buscador_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// El buscador del chat como Telegram (14 nov 2026, el video del usuario): busca en TODO el chat (`ajax_buscar_mensajes`), ▲▼
// a la derecha, «2 de 15» y «Mostrar como lista» abajo, y la lista con «Tú», el nombre, la fecha y el trozo.

const _conCierre = {20, 150, 290};

Map<String, dynamic> m(int i) => mensajeJson(
      id: i,
      contenido: _conCierre.contains(i) ? 'Hablamos del cierre $i' : 'Mensaje número $i',
      esMio: i == 150,
      usuarioId: i == 150 ? 3 : 7,
      fecha: '2026-11-0${1 + i % 9} 08:${(i % 60).toString().padLeft(2, '0')}:00',
    );

void main() {
  test('la fecha de un resultado, como la lista de Telegram', () {
    final ahora = DateTime(2026, 11, 14, 10);
    expect(fechaDeResultado(DateTime(2026, 11, 14, 9, 3), ahora: ahora), '9:03 a. m.');
    expect(fechaDeResultado(DateTime(2026, 11, 13, 22), ahora: ahora), 'Ayer');
    expect(fechaDeResultado(DateTime(2026, 5, 13), ahora: ahora), '13 de may');
    expect(fechaDeResultado(DateTime(2022, 1, 14), ahora: ahora), '14.01.22');
    expect(fechaDeResultado(null, ahora: ahora), '');
  });

  test('lo buscado se marca sin mirar mayúsculas ni tildes', () {
    final s = trozoResaltado('Jesús Ruiz y JESUS', 'jesus', const TextStyle(fontWeight: FontWeight.w800));
    final marcados = [for (final p in s.children!.cast<TextSpan>()) if (p.style != null) p.text];
    expect(marcados, ['Jesús', 'JESUS']);
    expect(s.toPlainText(), 'Jesús Ruiz y JESUS');
  });

  testWidgets('busca en todo el chat, salta a uno viejo, la lista lleva a otro e «ir al final» vuelve a lo último', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final busquedas = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      final q = r.url.queryParameters;
      if (r.url.path.endsWith('/ajax/buscar_mensajes')) {
        busquedas.add(q);
        return respuestaJson({
          'ok': true,
          'ids': [20, 150, 290],
          'total': 3,
          'tope': false,
          'items': [
            {'id': 290, 'autor': 'Ana Pérez', 'usuario_id': 7, 'es_mio': false, 'fecha': '2026-11-14 08:50:00', 'texto': 'Hablamos del cierre 290'},
            {'id': 150, 'autor': 'Yo Mismo', 'usuario_id': 3, 'es_mio': true, 'fecha': '2026-10-02 08:30:00', 'texto': 'Hablamos del cierre 150'},
            {'id': 20, 'autor': 'Ana Pérez', 'usuario_id': 7, 'es_mio': false, 'fecha': '2025-03-04 08:20:00', 'texto': 'Hablamos del cierre 20'},
          ],
          'hay_mas_items': false,
        });
      }
      if (r.url.path.endsWith('/ajax/mensajes')) {
        final limite = int.parse(q['limite'] ?? '40');
        final cursor = int.tryParse(q['cursor'] ?? '') ?? 0;
        final despues = int.tryParse(q['despues'] ?? '') ?? 0;
        List<int> ids;
        if (despues > 0) {
          ids = [for (var i = despues + 1; i <= 300; i++) i].take(limite).toList();
        } else {
          final todos = [for (var i = 1; i <= (cursor > 0 ? cursor - 1 : 300); i++) i];
          ids = todos.length > limite ? todos.sublist(todos.length - limite) : todos;
        }
        return respuestaJson({'ok': true, 'mensajes': [for (final i in ids) m(i)], 'hay_mas': ids.length >= limite, 'max_leido_id': 0, 'mensajes_fijados': []});
      }
      return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
    }));
    final local = AlmacenEnMemoria();
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local);
    final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ConversacionPantalla(conversacion: Conversacion.fromJson(conversacionJson(id: 5)), chats: chats)),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mensaje número 300'), findsOneWidget);

    await tester.tap(find.byTooltip('Más'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🔍  Buscar en el chat'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('barra_buscador')), findsOneWidget, reason: 'abajo, la pastilla del buscador en lugar de la caja');

    await tester.enterText(find.byType(TextField), 'cierre');
    await tester.pump();
    String contador() => tester.widget<Text>(find.byKey(const ValueKey('buscador_contador'))).data!;
    expect(contador(), '1 de 1', reason: 'lo cargado responde al instante (solo el 290 está en el teléfono)');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(busquedas.single['q'], 'cierre');
    expect(contador(), '3 de 3', reason: 'el servidor encontró los de todo el chat; se sigue mirando el 290');

    // ▲: al 150, que está lejos de lo cargado: se salta a su alrededor.
    await tester.tap(find.byKey(const ValueKey('buscador_anterior')));
    await tester.pumpAndSettle();
    expect(contador(), '2 de 3');
    expect(find.textContaining('Hablamos del cierre 150'), findsOneWidget);
    expect(find.textContaining('Mensaje número 300'), findsNothing);

    // La lista, como Telegram: «Tú» en el mío, el trozo y la fecha.
    await tester.tap(find.text('Mostrar como lista'));
    await tester.pumpAndSettle();
    expect(contador(), '3 resultados');
    expect(find.byKey(const ValueKey('resultado_290')), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    expect(find.text('04.03.25'), findsOneWidget);
    expect(find.text('Mostrar como chat'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('resultado_20')));
    await tester.pumpAndSettle();
    expect(contador(), '1 de 3');
    expect(find.textContaining('Hablamos del cierre 20'), findsOneWidget);
    expect(find.byKey(const ValueKey('buscador_anterior')), findsOneWidget);

    // Cerrar el buscador deja el chat donde quedó; «ir al final» vuelve a lo último.
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('barra_buscador')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat_ir_al_final')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mensaje número 300'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });

  testWidgets('sin el servidor (o sin red), queda lo encontrado en lo cargado', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/buscar_mensajes')) return http.Response('No encontrado', 404);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({'ok': true, 'mensajes': [for (var i = 251; i <= 300; i++) m(i)], 'hay_mas': true, 'max_leido_id': 0, 'mensajes_fijados': []});
      }
      return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
    final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: chats)],
      child: MaterialApp(home: ConversacionPantalla(conversacion: Conversacion.fromJson(conversacionJson(id: 5)), chats: chats)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Más'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🔍  Buscar en el chat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'cierre');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('buscador_contador'))).data, '1 de 1');
    expect(find.textContaining('Hablamos del cierre 290'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });
}
