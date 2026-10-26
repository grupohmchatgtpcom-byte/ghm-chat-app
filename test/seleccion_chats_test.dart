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

/// La selección múltiple de la lista, como Telegram (26 oct 2026): pulsación larga para elegir, tocar suma o quita,
/// la cabecera dice cuántos y lo que se hace va a `ajax/preferencias` por cada uno, con UNA recarga al final.
void main() {
  late List<http.Request> pedidas;
  late ChatsEstado chats;

  Future<void> montar(WidgetTester t) async {
    pedidas = [];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/ajax/preferencias')) return respuestaJson({'ok': true});
      return respuestaJson({
        'ok': true,
        'conversaciones': [
          conversacionJson(id: 1, titulo: 'Ventas Oriente', tipo: 'grupo'),
          conversacionJson(id: 2, titulo: 'Ana Pérez'),
          conversacionJson(id: 3, titulo: 'Luis Gómez'),
        ],
      });
    }));
    chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    pedidas.clear();
  }

  testWidgets('mantener pulsado elige; tocar suma o quita; la X y el «atrás» la sueltan', (t) async {
    await montar(t);
    expect(find.byTooltip('Cancelar la selección'), findsNothing);

    await t.longPress(find.text('Ana Pérez'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancelar la selección'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.byTooltip('Silenciar'), findsOneWidget);

    // Con la selección puesta, tocar un chat lo elige en vez de abrirlo.
    await t.tap(find.text('Luis Gómez'));
    await t.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(find.byType(ChatsPantalla), findsOneWidget);

    await t.tap(find.text('Luis Gómez'));
    await t.pumpAndSettle();
    expect(find.text('1'), findsOneWidget, reason: 'tocarlo otra vez lo quita');

    await t.tap(find.byTooltip('Cancelar la selección'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancelar la selección'), findsNothing);

    await t.longPress(find.text('Ana Pérez'));
    await t.pumpAndSettle();
    final navegador = t.state<NavigatorState>(find.byType(Navigator));
    await navegador.maybePop();
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancelar la selección'), findsNothing, reason: 'el «atrás» primero suelta la selección');
    expect(find.byType(ChatsPantalla), findsOneWidget);

    chats.dispose();
  });

  testWidgets('silenciar dos chats manda uno por chat y recarga la lista una sola vez', (t) async {
    await montar(t);
    await t.longPress(find.text('Ana Pérez'));
    await t.pumpAndSettle();
    await t.tap(find.text('Luis Gómez'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Silenciar'));
    await t.pumpAndSettle();

    final prefs = pedidas.where((r) => r.url.path.endsWith('/ajax/preferencias')).toList();
    expect(prefs.map((r) => r.bodyFields['conversacion_id']), unorderedEquals(['2', '3']));
    expect(prefs.every((r) => r.bodyFields['accion'] == 'silenciar' && r.bodyFields['permanente'] == '1'), isTrue);
    expect(pedidas.where((r) => r.url.path.endsWith('/ajax/conversaciones')).length, 1);
    expect(find.byTooltip('Cancelar la selección'), findsNothing, reason: 'hecho, la selección se suelta');

    chats.dispose();
  });

  testWidgets('quitar: los privados salen de mi lista; un grupo sin administrar se queda', (t) async {
    await montar(t);
    await t.longPress(find.text('Ventas Oriente'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana Pérez'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Quitar'));
    await t.pumpAndSettle();
    expect(find.text('¿Quitar «Ana Pérez»?'), findsOneWidget, reason: 'sin administrar, el grupo no entra');
    expect(find.textContaining('Los grupos que no administras se quedan.'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Quitar'));
    await t.pumpAndSettle();
    final prefs = pedidas.where((r) => r.url.path.endsWith('/ajax/preferencias')).toList();
    expect(prefs.length, 1);
    expect(prefs.single.bodyFields, containsPair('conversacion_id', '2'));
    expect(prefs.single.bodyFields, containsPair('accion', 'eliminar'));

    chats.dispose();
  });
}
