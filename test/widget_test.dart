import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/main.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/vincular.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  testWidgets('sin token abre la pantalla de vincular', (tester) async {
    final estado = AppEstado(api: Api(cliente: MockClient((_) async => respuestaJson({}))), almacen: AlmacenFalso());
    await estado.iniciar();
    await tester.pumpWidget(ChatGhmApp(estado: estado));

    expect(find.text('GHM Chat'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
    expect(find.byKey(const Key('campo_enlace')), findsNothing);
  });

  testWidgets('si la cuenta exige dispositivo, pide el enlace de «Teléfono»', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson(
          {'ok': false, 'error': 'Tu cuenta exige un teléfono vinculado.', 'motivo': 'requiere_enlace'},
          403,
        )));
    final estado = AppEstado(api: api, almacen: AlmacenFalso());
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: estado,
      child: const MaterialApp(home: VincularPantalla(modelo: 'Prueba')),
    ));

    await tester.enterText(find.byType(TextField).at(0), 'jperez');
    await tester.enterText(find.byType(TextField).at(1), 'clave');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('campo_enlace')), findsOneWidget);
    expect(find.text('Tu cuenta exige un teléfono vinculado.'), findsOneWidget);
  });

  testWidgets('vincular guarda el token y entra', (tester) async {
    final almacen = AlmacenFalso();
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/vincular')) {
        return respuestaJson({'ok': true, 'token': 'ghmc_nuevo', 'dispositivo_id': 1, 'usuario': {'id': 35, 'username': 'jperez'}});
      }
      return respuestaJson({
        'ok': true,
        'usuario': {'id': 35, 'username': 'jperez', 'nombre': 'Juan Pérez'},
        'perfil': {'nombre': 'Juan Pérez'},
        'permisos': {},
        'herramientas_propias': [],
        'tiempo_real': null,
        'servidor': {'zona': 'America/Caracas'},
      });
    }));
    final estado = AppEstado(api: api, almacen: almacen);

    final r = await estado.vincular('jperez', 'clave', modelo: 'Prueba');

    expect(r.ok, isTrue);
    expect(almacen.token, 'ghmc_nuevo');
    expect(estado.fase, Fase.lista);
    expect(estado.arranque!.nombre, 'Juan Pérez');
  });

  testWidgets('la lista de chats con sus no leídos y la fila de archivados', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({
          'ok': true,
          'conversaciones': [
            conversacionJson(id: 1, titulo: 'Ventas Oriente', tipo: 'grupo', noLeidos: 3),
            conversacionJson(id: 2, titulo: 'Ana Pérez'),
            conversacionJson(id: 3, titulo: 'Viejo', archivado: true),
          ],
        })));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));

    expect(find.text('Ventas Oriente'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Chats archivados'), findsOneWidget);
    // «Viejo» solo sale como nombre DENTRO de la fila de archivados (como la
    // web), no como un chat suelto de la lista.
    expect(find.text('Viejo'), findsOneWidget);

    await tester.tap(find.text('Chats archivados'));
    await tester.pump();
    expect(find.text('Ventas Oriente'), findsNothing, reason: 'en archivados sale un chat que no lo está');
    expect(find.text('Viejo'), findsOneWidget);

    chats.dispose();
  });

  testWidgets('las burbujas: texto con negrita, ficha y aviso del sistema', (tester) async {
    final api = Api();
    Widget burbuja(Map<String, dynamic> j) => Burbuja(mensaje: Mensaje.fromJson(j), api: api, esGrupo: true);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          burbuja(mensajeJson(id: 1, contenido: 'Hola **equipo**')),
          burbuja(mensajeJson(id: 2, tipo: 'accion', contenido: 'Pedido 2026/0002', accion: {'entidad_tipo': 'pedido', 'entidad_id': 33, 'snapshot': {}})),
          burbuja(mensajeJson(id: 3, tipo: 'sistema', usuarioId: 0, contenido: 'Ana creó el grupo')),
        ]),
      ),
    ));

    expect(find.textContaining('equipo'), findsOneWidget);
    expect(find.text('📋 Pedido #33'), findsOneWidget);
    expect(find.text('Ana creó el grupo'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsNWidgets(2), reason: 'en un grupo, la primera burbuja de cada tanda ajena lleva el nombre');
  });
}
