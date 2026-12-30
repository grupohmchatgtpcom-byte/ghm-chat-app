import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/pantallas/nuevo_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  testWidgets('Contactos muestra resumen de Todos, En línea e Inactivos y filtra al tocar cada tarjeta', (tester) async {
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/buscar_contactos')) {
          return respuestaJson({
            'ok': true,
            'contactos': [
              {'id': 10, 'nombre_display': 'Angel Velasquez', 'cargo': 'VENDEDORES', 'en_linea': true},
              {'id': 11, 'nombre_display': 'Maria Gomez', 'cargo': 'COBRANZA', 'en_linea': true},
              {'id': 12, 'nombre_display': 'ADMINISTRACION', 'cargo': 'ADMINISTRACION', 'en_linea': false},
              {'id': 13, 'nombre_display': 'Alejandro Cupare', 'cargo': 'Gerente Monagas', 'en_linea': false},
              {'id': 14, 'nombre_display': 'Alexis Poito', 'cargo': 'SUPERVISOR MASTER', 'en_linea': false},
            ],
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..token = 'tok';

    final chats = ChatsEstado(api, observarCicloDeVida: false);
    addTearDown(chats.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: NuevoMensajePantalla(
          chats: chats,
          miId: 1,
          puedeCrearPrivado: true,
          comoPestana: true,
          alAbrir: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verifica que el resumen esté visible con los 3 contadores exactos: 5 Todos, 2 En línea, 3 Inactivos
    expect(find.byKey(const ValueKey('contactos_resumen')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('contactos_filtro_todos')), matching: find.text('5')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('contactos_filtro_en_linea')), matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('contactos_filtro_inactivos')), matching: find.text('3')),
      findsOneWidget,
    );

    // Todos visibles inicialmente
    expect(find.text('Angel Velasquez'), findsOneWidget);
    expect(find.text('Alejandro Cupare'), findsOneWidget);

    // Filtrar solo En línea
    await tester.tap(find.byKey(const ValueKey('contactos_filtro_en_linea')));
    await tester.pumpAndSettle();
    expect(find.text('Angel Velasquez'), findsOneWidget);
    expect(find.text('Maria Gomez'), findsOneWidget);
    expect(find.text('Alejandro Cupare'), findsNothing);

    // Filtrar solo Inactivos
    await tester.tap(find.byKey(const ValueKey('contactos_filtro_inactivos')));
    await tester.pumpAndSettle();
    expect(find.text('Angel Velasquez'), findsNothing);
    expect(find.text('ADMINISTRACION'), findsAtLeastNWidgets(1));
    expect(find.text('Alejandro Cupare'), findsOneWidget);
    expect(find.text('Alexis Poito'), findsOneWidget);

    // Tocar otra vez Inactivos (o Todos) restaura la lista completa
    await tester.tap(find.byKey(const ValueKey('contactos_filtro_inactivos')));
    await tester.pumpAndSettle();
    expect(find.text('Angel Velasquez'), findsOneWidget);
    expect(find.text('Alejandro Cupare'), findsOneWidget);
  });
}
