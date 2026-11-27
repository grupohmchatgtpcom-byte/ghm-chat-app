import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/fotos.dart';
import 'package:chat_ghm/estado/celebraciones_estado.dart';
import 'package:chat_ghm/ui/avatar.dart';
import 'package:chat_ghm/ui/cumpleanos.dart';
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
Api servidor(List<Map<String, dynamic>> lista, {String fecha = '2026-10-29', Map<String, dynamic>? miCumpleanos}) => Api(
      cliente: MockClient((r) async => r.url.path.endsWith('/celebraciones')
          ? respuestaJson({'ok': true, 'fecha': fecha, 'celebraciones': lista, if (miCumpleanos != null) 'mi_cumpleanos': miCumpleanos})
          : respuestaJson({'ok': true})),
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

  test('mi_cumpleanos se toma una sola vez por año, vuelve al año siguiente y en prueba siempre abre', () async {
    final local = AlmacenEnMemoria();
    Map<String, dynamic> payload({int anio = 2026, bool prueba = false}) => {
          'uid': 103,
          'nombre': 'Jesus',
          'anio': anio,
          'titulo': '¡Feliz Cumpleaños, Jesus!',
          'mensaje': 'Muy feliz cumpleaños te desea Grupo GHM. Gracias por todo lo que brindas a esta empresa, el equipo de GHM te desea un Feliz Cumpleaños.',
          'prueba': prueba,
        };

    final e1 = CelebracionesEstado(servidor([], miCumpleanos: payload()), local: local, miId: 103);
    await e1.cargar();
    expect(e1.miCumpleanos, isNotNull);
    final tomado = e1.tomarSaludoCumpleanos();
    expect(tomado?.titulo, '¡Feliz Cumpleaños, Jesus!');
    expect(e1.tomarSaludoCumpleanos(), isNull, reason: 'una vez en la sesión');
    expect(e1.miCumpleanos, isNotNull, reason: 'sigue disponible para el botón 🎂');
    await Future<void>.delayed(Duration.zero);

    final e2 = CelebracionesEstado(servidor([], miCumpleanos: payload()), local: local, miId: 103);
    await e2.cargar();
    expect(e2.tomarSaludoCumpleanos(), isNull, reason: 'el mismo año ya quedó guardado en el teléfono');
    expect(e2.miCumpleanos, isNotNull);

    final e2027 = CelebracionesEstado(servidor([], fecha: '2027-11-26', miCumpleanos: payload(anio: 2027)), local: local, miId: 103);
    await e2027.cargar();
    expect(e2027.tomarSaludoCumpleanos()?.anio, 2027, reason: 'al año siguiente vuelve a salir');

    final ePrueba = CelebracionesEstado(servidor([], miCumpleanos: payload(prueba: true)), local: local, miId: 103);
    await ePrueba.cargar();
    expect(ePrueba.tomarSaludoCumpleanos()?.prueba, isTrue, reason: 'con prueba=true siempre abre');

    e1.dispose();
    e2.dispose();
    e2027.dispose();
    ePrueba.dispose();
  });

  testWidgets('el saludo de cumpleaños enseña título, mensaje, repite la animación y cierra con ¡Gracias!', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final datos = MiCumpleanos.desde({
      'uid': 103,
      'nombre': 'Jesus',
      'anio': 2026,
      'titulo': '¡Feliz Cumpleaños, Jesus!',
      'mensaje': 'Muy feliz cumpleaños te desea Grupo GHM. Gracias por todo lo que brindas a esta empresa, el equipo de GHM te desea un Feliz Cumpleaños.',
      'prueba': false,
    });

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => mostrarSaludoCumpleanos(context, datos), child: const Text('abrir')),
        ),
      ),
    ));

    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2400));

    expect(find.text('GRUPO GHM · HOY CELEBRAMOS TU DÍA'), findsOneWidget);
    expect(find.text('¡Feliz Cumpleaños, Jesus!'), findsOneWidget);
    expect(
      find.text('Muy feliz cumpleaños te desea Grupo GHM. Gracias por todo lo que brindas a esta empresa, el equipo de GHM te desea un Feliz Cumpleaños.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('cumpleanos_gracias')), findsOneWidget);
    expect(find.byKey(const ValueKey('cumpleanos_repetir')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cumpleanos_repetir')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2400));
    expect(find.text('¡Feliz Cumpleaños, Jesus!'), findsOneWidget, reason: 'repetir no cierra el saludo');

    await tester.tap(find.byKey(const ValueKey('cumpleanos_gracias')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('¡Feliz Cumpleaños, Jesus!'), findsNothing);
  });

  testWidgets('con «quitar animaciones» el saludo de cumpleaños se queda quieto', (tester) async {
    final datos = MiCumpleanos.desde({'uid': 103, 'nombre': 'Jesus', 'anio': 2026, 'prueba': false});
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => mostrarSaludoCumpleanos(context, datos), child: const Text('abrir')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('¡Feliz Cumpleaños, Jesus!'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
