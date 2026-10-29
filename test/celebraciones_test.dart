import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/fotos.dart';
import 'package:chat_ghm/estado/celebraciones_estado.dart';
import 'package:chat_ghm/ui/avatar.dart';
import 'package:chat_ghm/ui/tarjeta_celebraciones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> cumple(int colaborador, String nombre, {int usuario = 0}) =>
    {'tipo': 'cumpleanos', 'colaborador_id': colaborador, 'nombre': nombre, 'cargo': 'VENDEDOR', 'anos': 0, 'usuario_id': usuario == 0 ? null : usuario, 'foto': null};

Map<String, dynamic> aniversario(int colaborador, String nombre, int anos, {int usuario = 0}) =>
    {'tipo': 'aniversario', 'colaborador_id': colaborador, 'nombre': nombre, 'cargo': 'VENDEDOR', 'anos': anos, 'usuario_id': usuario == 0 ? null : usuario, 'foto': null};

/// `celebraciones` del servidor (`App\Chat\Celebraciones`).
Api servidor(List<Map<String, dynamic>> lista, {String fecha = '2026-10-29'}) => Api(
      cliente: MockClient((r) async => r.url.path.endsWith('/celebraciones') ? respuestaJson({'ok': true, 'fecha': fecha, 'celebraciones': lista}) : respuestaJson({'ok': true})),
    );

Celebracion de(Map<String, dynamic> j) => Celebracion.desde(j);

Future<void> pintar(WidgetTester tester, List<Celebracion> lista, {required void Function(Celebracion) alFelicitar, VoidCallback? alVer, VoidCallback? alCerrar}) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          TarjetaCelebraciones(celebraciones: lista, alFelicitar: alFelicitar, alVer: alVer ?? () {}, alCerrar: alCerrar ?? () {}),
        ]),
      ),
    ));

/// La tarjeta de cumpleaños y aniversarios de la lista de chats (29 oct 2026), como la de Telegram, y la foto propia en
/// la pestaña «Perfil».
void main() {
  setUp(() {
    CacheFotos.api = null;
    FotosDeGente.instancia.reiniciar();
  });

  test('trae las de hoy, y la X las cierra hasta mañana (lo cerrado se guarda con su fecha)', () async {
    final local = AlmacenEnMemoria();
    final e = CelebracionesEstado(servidor([cumple(1, 'Ana Pérez', usuario: 7), aniversario(2, 'Luis Gómez', 3)]), local: local, miId: 3);
    await e.cargar();
    expect(e.visibles.map((c) => c.nombre), ['Ana Pérez', 'Luis Gómez']);
    expect(e.visibles.first.usuarioId, 7);
    expect(e.visibles.last.usuarioId, 0, reason: 'sin usuario enlazado');
    expect(e.visibles.last.motivo, '3 años en la empresa');
    e.cerrar();
    expect(e.visibles, isEmpty);
    await Future<void>.delayed(Duration.zero);

    final luego = CelebracionesEstado(servidor([cumple(1, 'Ana Pérez', usuario: 7)]), local: local, miId: 3);
    await luego.cargar();
    expect(luego.visibles, isEmpty, reason: 'el mismo día sigue cerrada');

    final manana = CelebracionesEstado(servidor([cumple(1, 'Ana Pérez', usuario: 7)], fecha: '2026-10-30'), local: local, miId: 3);
    await manana.cargar();
    expect(manana.visibles, hasLength(1), reason: 'otro día, vuelve');
    e.dispose();
    luego.dispose();
    manana.dispose();
  });

  test('sin la ruta en el servidor (404) no hay tarjeta ni error', () async {
    final e = CelebracionesEstado(Api(cliente: MockClient((r) async => http.Response('No existe', 404))));
    await e.cargar();
    expect(e.visibles, isEmpty);
    e.dispose();
  });

  testWidgets('una persona con chat: su cumpleaños con el nombre, tocar la felicita y la X la cierra', (tester) async {
    final felicitadas = <Celebracion>[];
    var vista = 0;
    var cerrada = 0;
    await pintar(tester, [de(cumple(1, 'Ana Pérez', usuario: 7))], alFelicitar: felicitadas.add, alVer: () => vista++, alCerrar: () => cerrada++);
    expect(find.text('¡Hoy es el cumpleaños de Ana Pérez! 🎂'), findsOneWidget);
    expect(find.text('Envíale un mensaje.'), findsOneWidget);

    await tester.tap(find.text('¡Hoy es el cumpleaños de Ana Pérez! 🎂'));
    expect(felicitadas.single.usuarioId, 7, reason: 'abre su chat');
    expect(vista, 0);
    await tester.tap(find.byTooltip('Cerrar hasta mañana'));
    expect(cerrada, 1);
  });

  testWidgets('varias personas: dos nombres o «y N más», y tocar abre la lista', (tester) async {
    var vista = 0;
    await pintar(tester, [de(cumple(1, 'Ana Pérez', usuario: 7)), de(cumple(2, 'Luis Gómez'))], alFelicitar: (_) {}, alVer: () => vista++);
    expect(find.text('¡Hoy cumplen años Ana Pérez y Luis Gómez! 🎂'), findsOneWidget);
    expect(find.text('Toca para felicitarlos.'), findsOneWidget);
    await tester.tap(find.text('¡Hoy cumplen años Ana Pérez y Luis Gómez! 🎂'));
    expect(vista, 1);

    await pintar(tester, [de(cumple(1, 'Ana Pérez')), de(aniversario(2, 'Luis Gómez', 3)), de(cumple(4, 'Rosa Díaz'))], alFelicitar: (_) {});
    expect(find.text('¡Hoy celebran Ana Pérez y 2 más! 🎉'), findsOneWidget, reason: 'con un aniversario, «celebran»');
  });

  testWidgets('el aniversario, y una persona que cumple años y aniversario el mismo día', (tester) async {
    await pintar(tester, [de(aniversario(2, 'Luis Gómez', 1))], alFelicitar: (_) {});
    expect(find.text('¡Hoy Luis Gómez cumple 1 año en la empresa! 🏅'), findsOneWidget);
    expect(find.text('VENDEDOR'), findsOneWidget, reason: 'sin chat, su cargo');

    await pintar(tester, [de(cumple(1, 'Ana Pérez', usuario: 7)), de(aniversario(1, 'Ana Pérez', 5, usuario: 7))], alFelicitar: (_) {});
    expect(find.text('¡Hoy es el cumpleaños de Ana Pérez y cumple 5 años en la empresa! 🎂'), findsOneWidget, reason: 'una persona, no dos');
  });

  testWidgets('la lista de quienes celebran: «Felicitar» solo para quien tiene chat', (tester) async {
    final felicitadas = <Celebracion>[];
    final lista = [de(cumple(1, 'Ana Pérez', usuario: 7)), de(aniversario(2, 'Luis Gómez', 3))];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => verCelebraciones(context, lista, felicitadas.add), child: const Text('ver')),
        ),
      ),
    ));
    await tester.tap(find.text('ver'));
    await tester.pumpAndSettle();
    expect(find.text('Hoy celebran'), findsOneWidget);
    expect(find.text('🎂 Cumpleaños · VENDEDOR'), findsOneWidget);
    expect(find.text('🏅 3 años en la empresa · VENDEDOR'), findsOneWidget);
    expect(find.text('Felicitar'), findsOneWidget, reason: 'Luis no tiene chat');
    await tester.tap(find.text('Felicitar'));
    await tester.pumpAndSettle();
    expect(felicitadas.single.nombre, 'Ana Pérez');
    expect(find.text('Hoy celebran'), findsNothing, reason: 'la lista se cierra');
  });

  testWidgets('la pestaña Perfil: sin foto, el icono; con foto, la foto', (tester) async {
    Widget icono({String propia = '', int miId = 3}) => MaterialApp(
          home: Scaffold(
            body: Center(child: IconoDePerfil(miId: miId, propia: propia, activa: true, icono: Icons.account_circle_rounded, color: Colors.blue)),
          ),
        );
    await tester.pumpWidget(icono());
    expect(find.byIcon(Icons.account_circle_rounded), findsOneWidget);
    expect(find.byType(FotoDeAvatar), findsNothing);

    FotosDeGente.instancia.poner(3, '/uploads/media/3_yo.jpg');
    await tester.pump();
    expect(find.byType(FotoDeAvatar), findsOneWidget, reason: 'la del mapa, en cuanto llega');

    await tester.pumpWidget(icono(miId: 4, propia: '/uploads/media/4_yo.jpg'));
    expect(find.byType(FotoDeAvatar), findsOneWidget, reason: 'la del arranque, mientras no llega el mapa');
  });
}
