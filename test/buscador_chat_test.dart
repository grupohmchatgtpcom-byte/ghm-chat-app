import 'dart:async';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/buscador_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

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
    expect(contador(), '1 de 3', reason: 'el servidor encontró los de todo el chat; se sigue mirando el 290, el más reciente: el 1, como Telegram');

    // ▲: al 150, que está lejos de lo cargado: se salta a su alrededor.
    await tester.tap(find.byKey(const ValueKey('buscador_anterior')));
    await tester.pumpAndSettle();
    expect(contador(), '2 de 3');
    expect(find.textContaining('Hablamos del cierre 150'), findsOneWidget);
    expect(find.textContaining('Mensaje número 300'), findsNothing);

    // La lista, como Telegram: «Tú» en el mío, el trozo y la fecha.
    await tester.tap(find.byKey(const ValueKey('buscador_vista')));
    await tester.pumpAndSettle();
    expect(contador(), '3 resultados');
    expect(find.byKey(const ValueKey('resultado_290')), findsOneWidget);
    expect(find.text('Tú'), findsOneWidget);
    expect(find.text('04.03.25'), findsOneWidget);
    expect(_vista(tester), 'Mostrar como chat');
    await tester.tap(find.byKey(const ValueKey('resultado_20')));
    await tester.pumpAndSettle();
    expect(contador(), '3 de 3', reason: 'el más viejo');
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

  // Lo que encontró la revisión del 14 nov 2026.

  testWidgets('el calendario sale solo si el servidor sabe ir a una fecha (`servidor.capacidades`)', (tester) async {
    var c = await _abrirChat(tester);
    expect(find.byKey(const ValueKey('buscador_fecha')), findsNothing);
    await _cerrarChat(tester, c.chats);
    c = await _abrirChat(tester, capacidades: const ['ir_a_fecha']);
    expect(find.byKey(const ValueKey('buscador_fecha')), findsOneWidget);
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('la lista no pide la página siguiente en bucle si falla, y «Reintentar» la vuelve a pedir', (tester) async {
    var falla = true;
    final c = await _abrirChat(tester, antesDe: (r) async {
      if (falla && r.url.path.endsWith('/ajax/buscar_mensajes') && r.url.queryParameters.containsKey('antes')) {
        throw const SocketException('sin red');
      }
      return null;
    });
    int paginas() => c.pedidas.where((p) => p['ruta'] == 'buscar_mensajes' && p.containsKey('antes')).length;
    await _escribir(tester, 'mensaje');
    await tester.tap(find.byKey(const ValueKey('buscador_vista')));
    await tester.pumpAndSettle();
    // Hasta el final, sin estirar la lista (el estirado de Android, en las pruebas, se queja del cambio de alto).
    final lista = tester.state<ScrollableState>(find.descendant(of: find.byKey(const ValueKey('resultados_lista')), matching: find.byType(Scrollable)));
    lista.position.jumpTo(lista.position.maxScrollExtent);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      lista.position.jumpTo(lista.position.maxScrollExtent);
    }
    expect(find.byKey(const ValueKey('resultados_reintentar')), findsOneWidget);
    expect(paginas(), 1, reason: 'una vez, no cada vez que se pinta el final');
    falla = false;
    await tester.tap(find.byKey(const ValueKey('resultados_reintentar')));
    await tester.pumpAndSettle();
    expect(paginas(), 2);
    expect(find.byKey(const ValueKey('resultados_reintentar')), findsNothing);
    expect(find.byKey(const ValueKey('resultado_260')), findsOneWidget, reason: 'llegaron los 40 siguientes');
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('un salto lento de una búsqueda vieja no mueve el chat después de buscar otra cosa', (tester) async {
    final soltar = Completer<void>();
    final c = await _abrirChat(tester, textos: const {20: 'Hablamos del contrato 20', 262: 'Hablamos del pago 262'}, antesDe: (r) async {
      final q = r.url.queryParameters;
      if (r.url.path.endsWith('/ajax/mensajes') && (q['cursor'] == '21' || q['despues'] == '20')) await soltar.future;
      return null;
    });
    await _escribir(tester, 'contrato');
    expect(c.pedidas.where((p) => p['ruta'] == 'mensajes' && p['despues'] == '20'), isNotEmpty, reason: 'el 20 está lejos: salta (y el salto queda frenado)');
    await _escribir(tester, 'pago');
    expect(find.textContaining('Hablamos del pago 262'), findsOneWidget);
    soltar.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Hablamos del pago 262'), findsOneWidget, reason: 'sigue en lo que se busca ahora');
    expect(find.textContaining('Hablamos del contrato 20'), findsNothing, reason: 'el salto viejo ya no reemplaza la lista');
    expect(_contador(tester), '1 de 1');
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('lo que el servidor no encuentra (un aviso con negritas) sigue entre los resultados de lo cargado', (tester) async {
    final c = await _abrirChat(tester, textos: const {120: 'Ana dejó el pago de marzo', 295: '✅ **Ana** dejó el pago listo'});
    await _escribir(tester, 'ana dejó el pago');
    expect(_contador(tester), '1 de 2', reason: 'el 120 del servidor y el 295 de lo cargado, que el servidor no vio por las negritas');
    await tester.tap(find.byKey(const ValueKey('buscador_anterior')));
    await tester.pumpAndSettle();
    expect(_contador(tester), '2 de 2');
    expect(find.textContaining('Ana dejó el pago de marzo'), findsOneWidget);
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('un solo emoji se busca solo en lo cargado: el servidor pide 2 letras y lo dejaba en «Sin resultados»', (tester) async {
    final c = await _abrirChat(tester, textos: const {280: 'Listo 👍'});
    await _escribir(tester, '👍');
    expect(_contador(tester), '1 de 1');
    expect(c.pedidas.where((p) => p['ruta'] == 'buscar_mensajes'), isEmpty);
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('volver de la lista lleva al resultado del contador, también si en la lista se buscó otra cosa', (tester) async {
    final c = await _abrirChat(tester, textos: const {255: 'La factura de marzo', 299: 'Hablamos del cierre'});
    await _escribir(tester, 'cierre');
    await tester.tap(find.byKey(const ValueKey('buscador_vista')));
    await tester.pumpAndSettle();
    await _escribir(tester, 'marzo');
    expect(_contador(tester), '1 resultado');
    await tester.tap(find.byKey(const ValueKey('buscador_vista')));
    await tester.pumpAndSettle();
    expect(_contador(tester), '1 de 1');
    expect(find.textContaining('La factura de marzo').hitTestable(), findsOneWidget, reason: 'el chat fue al de «marzo»');
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('bajar al fondo de un trozo del historial trae lo que sigue sin mover lo que se estaba viendo', (tester) async {
    final c = await _abrirChat(tester, textos: const {20: 'Hablamos del contrato 20'});
    await _escribir(tester, 'contrato');
    expect(find.textContaining('Hablamos del contrato 20'), findsOneWidget, reason: 'saltó a su trozo: 1..60');
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    final sesenta = find.textContaining('Mensaje número 60').hitTestable();
    for (var i = 0; i < 30 && sesenta.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ScrollablePositionedList), const Offset(0, -150));
      await tester.pump();
    }
    expect(sesenta, findsOneWidget, reason: 'llegó al fondo del trozo');
    await tester.pumpAndSettle();
    expect(c.pedidas.where((p) => p['ruta'] == 'mensajes' && p['despues'] == '60'), isNotEmpty, reason: 'pidió lo que sigue');
    expect(find.textContaining('Mensaje número 60').hitTestable(), findsOneWidget, reason: 'la tanda entró debajo y la vista no se movió');
    expect(find.textContaining('Mensaje número 105'), findsNothing);
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('con la letra grande (y la Inter de verdad), el contador cabe entero y el botón pasa a «Lista»', (tester) async {
    // La letra de las pruebas mide 1 em por letra, el doble que la Inter: para medir, la de verdad.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fuentes/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fuentes/Inter-SemiBold.ttf'));
    await inter.load();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> barra(String contador, double escala) async {
      tester.platformDispatcher.textScaleFactorTestValue = escala;
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: BarraBuscador(contador: contador, enLista: false, hayLista: true, alCambiarVista: () {}, alIrAFecha: () {}),
          ),
        ),
      ));
    }

    await barra('12 de 150', 1);
    expect(_vista(tester), 'Mostrar como lista');
    expect(find.text('Mostrar como lista'), findsOneWidget, reason: 'con la letra normal, entero');
    for (final c in ['12 de 150', '123 de 500+', 'Sin resultados', 'Buscando…', '45 resultados']) {
      await barra(c, 1.3);
      expect(tester.renderObject<RenderParagraph>(find.byKey(const ValueKey('buscador_contador'))).didExceedMaxLines, isFalse, reason: c);
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Lista'), findsOneWidget);
    expect(_vista(tester), 'Mostrar como lista', reason: 'el lector de pantalla sigue diciendo el nombre entero');
  });

  testWidgets('mientras el servidor busca, la ✕ sigue ahí y borra', (tester) async {
    final freno = Completer<void>();
    final c = await _abrirChat(tester, antesDe: (r) async {
      if (r.url.path.endsWith('/ajax/buscar_mensajes')) await freno.future;
      return null;
    });
    await tester.enterText(find.byType(TextField), 'mensaje');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('buscador_buscando')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('buscador_borrar')));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    freno.complete();
    await tester.pumpAndSettle();
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('las flechas apagadas se anuncian desactivadas, y la lupa del teclado no se salta el más reciente', (tester) async {
    final semantica = tester.ensureSemantics();
    final c = await _abrirChat(tester, textos: const {280: 'Hablamos del cierre 280', 290: 'Hablamos del cierre 290'});
    await _escribir(tester, 'cierre');
    expect(_contador(tester), '1 de 2');
    expect(tester.getSemantics(find.byKey(const ValueKey('buscador_siguiente'))), containsSemantics(isButton: true, isEnabled: false),
        reason: 'ya está en el más reciente');
    expect(tester.getSemantics(find.byKey(const ValueKey('buscador_anterior'))), containsSemantics(isButton: true, isEnabled: true));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(_contador(tester), '1 de 2', reason: 'la lupa solo esconde el teclado');
    semantica.dispose();
    await _cerrarChat(tester, c.chats);
  });

  testWidgets('en la lista, sin red, enseña lo encontrado en lo cargado', (tester) async {
    var sinRed = false;
    final c = await _abrirChat(tester, textos: const {260: 'La cuenta de marzo', 290: 'Hablamos del cierre'}, antesDe: (r) async {
      if (sinRed && r.url.path.endsWith('/ajax/buscar_mensajes')) throw const SocketException('sin red');
      return null;
    });
    await _escribir(tester, 'cierre');
    await tester.tap(find.byKey(const ValueKey('buscador_vista')));
    await tester.pumpAndSettle();
    sinRed = true;
    await _escribir(tester, 'marzo');
    expect(find.byKey(const ValueKey('resultados_respaldo')), findsOneWidget);
    expect(find.byKey(const ValueKey('resultado_260')), findsOneWidget);
    expect(_contador(tester), '1 resultado');
    await _cerrarChat(tester, c.chats);
  });
}

/// En minúsculas y sin tildes, como compara la base del servidor.
String _plana(String s) {
  const con = 'áéíóúüñÁÉÍÓÚÜÑ';
  const sin = 'aeiouunaeiouun';
  final b = StringBuffer();
  for (final c in s.split('')) {
    final i = con.indexOf(c);
    b.write(i >= 0 ? sin[i] : c.toLowerCase());
  }
  return b.toString();
}

/// La conversación 5 con 300 mensajes («Mensaje número N», o lo de [textos]) en un servidor de mentira que busca de verdad,
/// en el texto CRUDO como el servidor (con las marcas de formato), con el buscador ya abierto. [antesDe] puede frenar una
/// petición o tumbarla (lanzando), o contestarla él.
Future<({ChatsEstado chats, List<Map<String, String>> pedidas})> _abrirChat(
  WidgetTester tester, {
  List<String> capacidades = const [],
  Map<int, String> textos = const {},
  Future<http.Response?> Function(http.Request r)? antesDe,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  String texto(int i) => textos[i] ?? 'Mensaje número $i';
  Map<String, dynamic> msj(int i) =>
      mensajeJson(id: i, contenido: texto(i), usuarioId: 7, fecha: '2026-11-0${1 + i % 9} 08:${(i % 60).toString().padLeft(2, '0')}:00');
  final pedidas = <Map<String, String>>[];
  final api = Api(cliente: MockClient((r) async {
    final q = r.url.queryParameters;
    pedidas.add({'ruta': r.url.pathSegments.last, ...q});
    final propia = await antesDe?.call(r);
    if (propia != null) return propia;
    if (r.url.path.endsWith('/ajax/buscar_mensajes')) {
      final buscado = _plana(q['q'] ?? '');
      final todos = [for (var i = 1; i <= 300; i++) if (_plana(texto(i)).contains(buscado)) i];
      final antes = int.tryParse(q['antes'] ?? '') ?? 0;
      final pagina = todos.reversed.where((i) => antes <= 0 || i < antes).toList();
      return respuestaJson({
        'ok': true,
        'ids': antes > 0 ? <int>[] : todos,
        'total': todos.length,
        'tope': false,
        'items': [
          for (final i in pagina.take(40)) {'id': i, 'autor': 'Ana Pérez', 'usuario_id': 7, 'es_mio': false, 'fecha': '2026-11-01 08:00:00', 'texto': texto(i)},
        ],
        'hay_mas_items': pagina.length > 40,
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
      return respuestaJson({'ok': true, 'mensajes': [for (final i in ids) msj(i)], 'hay_mas': ids.length >= limite, 'max_leido_id': 0, 'mensajes_fijados': []});
    }
    return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
  }));
  final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
  final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
    ..arranque = Arranque.fromJson({
      'usuario': {'id': 3, 'nombre': 'Yo'},
      'servidor': {'capacidades': capacidades},
    });
  await tester.pumpWidget(MultiProvider(
    providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: chats)],
    child: MaterialApp(home: ConversacionPantalla(conversacion: Conversacion.fromJson(conversacionJson(id: 5)), chats: chats)),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Más'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('🔍  Buscar en el chat'));
  await tester.pumpAndSettle();
  return (chats: chats, pedidas: pedidas);
}

Future<void> _cerrarChat(WidgetTester tester, ChatsEstado chats) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  chats.dispose();
}

String _contador(WidgetTester t) => t.widget<Text>(find.byKey(const ValueKey('buscador_contador'))).data!;

/// Lo que dice el botón de abajo («Mostrar como lista» o «Mostrar como chat»), aunque se lea «Lista» por falta de sitio.
String? _vista(WidgetTester t) =>
    t.widget<Text>(find.descendant(of: find.byKey(const ValueKey('buscador_vista')), matching: find.byType(Text))).semanticsLabel;

/// Escribe en la caja del buscador y deja que conteste el servidor (los 350 ms y su respuesta).
Future<void> _escribir(WidgetTester t, String q) async {
  await t.enterText(find.byType(TextField), q);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pumpAndSettle();
}
