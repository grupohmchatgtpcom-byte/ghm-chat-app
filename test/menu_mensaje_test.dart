import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/ui/menu_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  testWidgets('el menú del mensaje: «Eliminar» solo si el rol administra el chat', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    final estado = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
    estado.alSondear({'mensajes': [mensajeJson(id: 40, contenido: 'Hola')], 'max_leido_id': 0});

    Future<void> abrir({required bool puedeBorrar}) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => mostrarMenuMensaje(
                  context,
                  mensaje: estado.mensajes.single,
                  estado: estado,
                  puedeBorrar: puedeBorrar,
                  destinos: const [],
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    await abrir(puedeBorrar: false);
    for (final opcion in ['Responder', 'Reenviar', 'Copiar', 'Fijar']) {
      expect(find.text(opcion), findsOneWidget, reason: 'falta «$opcion»');
    }
    for (final e in reaccionesRapidas) {
      expect(find.text(e), findsOneWidget);
    }
    expect(find.text('Eliminar para todos'), findsNothing);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await abrir(puedeBorrar: true);
    expect(find.text('Eliminar para todos'), findsOneWidget);

    await tester.tap(find.text('Responder'));
    await tester.pumpAndSettle();
    expect(estado.respondiendo?.id, 40);
  });
}
