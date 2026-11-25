import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/tareas_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/pantallas/tareas.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';
import 'tareas_apoyo.dart';

// Las pantallas de «Tareas asignadas» (app 0.9.38) en un teléfono de 360 de ancho: la portada de Mi panel, «Mis tareas»,
// «Mi equipo», la persona, las hojas (detalle, marcar hecha, pedir más tiempo, no dar el tiempo, asignar, agregar y los
// equipos), con el reloj inyectado: la cuenta corre sin esperar.

/// Un teléfono de 360 × 780.
void telefono360(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Finder get _lista => find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;

/// Toca [f] después de traerlo a la vista (en la lista o en la hoja).
Future<void> tocar(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

/// Nada se sale del ancho: ni un error de Flutter ni una fila que desborda (y si la hay, dice cuál).
void sinDesbordes(WidgetTester t) {
  final desbordan = [
    for (final r in t.allRenderObjects.whereType<RenderFlex>())
      if (r.toStringShort().contains('OVERFLOWING')) '${r.debugCreator}',
  ];
  expect(t.takeException(), isNull, reason: desbordan.join(' | '));
  expect(desbordan, isEmpty);
}

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  late List<http.Request> pedidas;
  late DateTime telefono;

  /// Monta la página con su estado (y el reloj del teléfono en [telefono]).
  Future<TareasEstado> montar(WidgetTester tester, Map<String, dynamic> datos, {Map<String, dynamic>? datosTras, Future<http.Response?> Function(http.Request r)? responder}) async {
    telefono360(tester);
    pedidas = [];
    telefono = ahoraServidor;
    final e = TareasEstado(apiTareas(pedidas, datos: datos, datosTras: datosTras, responder: responder), reloj: () => telefono);
    await tester.pumpWidget(MaterialApp(home: TareasPantalla(api: e.api, estado: e)));
    await tester.pumpAndSettle();
    return e;
  }

  Future<void> desmontar(WidgetTester tester, TareasEstado e) async {
    await tester.pumpWidget(const SizedBox());
    e.dispose();
  }

  testWidgets('Mi panel: el cuadro «Tareas» con lo mío por hacer y la píldora roja, y abre la página', (tester) async {
    telefono360(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'datos': {
            'secciones': {'tareas': true},
          },
          'tareas_resumen': {'pendientes': 3, 'vencidas': 2, 'prorrogas': 1, 'equipo_vencidas': 0},
        });
      }
      return respuestaJson({'ok': true, ...datosDeColaborador()});
    }));
    final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 1, 'nombre': 'Marcos Rivas'},
        'permisos': {},
        'herramientas_propias': [],
      });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Tareas'), findsOneWidget);
    expect(find.text('✅'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    final pildora = tester.widget<Pastilla>(find.widgetWithText(Pastilla, '2 vencidas'));
    expect(pildora.fondo, const Color(0xFFFEE2E2));
    expect(pildora.letra, const Color(0xFFB91C1C));
    expect(find.text('Tu rol todavía no tiene nada que mostrar aquí.'), findsNothing);

    await tester.tap(find.text('Tareas'));
    await tester.pumpAndSettle();
    expect(find.byType(TareasPantalla), findsOneWidget);
    expect([for (final r in pedidas) r.url.path].where((p) => p.endsWith('/mi-panel/tareas')).length, 1);
    Navigator.of(tester.element(find.byType(TareasPantalla))).pop();
    await tester.pumpAndSettle();
    expect([for (final r in pedidas) r.url.path].where((p) => p.endsWith('/mi-panel/datos')).length, 2, reason: 'al volver se pone al día');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Mis tareas»: la próxima en grande, los grupos, lo hecho plegado; y la cuenta corre sola cada 30 s', (tester) async {
    final e = await montar(tester, datosDeColaborador());
    sinDesbordes(tester);
    expect(find.byKey(const ValueKey('t_seg_mias')), findsNothing, reason: 'sin equipo no hay pestañas');
    // La que vence antes es la vencida de las 12:00.
    final proxima = find.byKey(const ValueKey('t_proxima'));
    expect(find.descendant(of: proxima, matching: find.text('Limpiar la vitrina')), findsOneWidget);
    expect(find.descendant(of: proxima, matching: find.text('Vencida')), findsOneWidget);
    expect(find.descendant(of: proxima, matching: find.text('De Ana')), findsOneWidget);
    expect(find.text('Venció hace'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('t_reloj_12'))).data, '2 h');
    expect(find.text('Vence hoy 12:00 pm', findRichText: true), findsOneWidget);
    expect(find.text('Sin marcar'), findsOneWidget);
    expect(find.text('Vencidas'), findsNothing);
    expect(find.text('Por vencer'), findsOneWidget);
    expect(find.text('A tiempo'), findsOneWidget);
    expect(find.text('Llamar al proveedor de filtros'), findsOneWidget);
    expect(find.text('De Beto · vence hoy 2:45 pm'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('2 días'), findsOneWidget);

    // Lo hecho, plegado al final.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('t_hechas')), 200, scrollable: _lista);
    expect(find.text('Pintar el letrero'), findsNothing);
    await tocar(tester, find.byKey(const ValueKey('t_hechas')));
    expect(find.text('Pintar el letrero'), findsOneWidget);
    expect(find.text('Hecha hoy 1:00 pm'), findsOneWidget);
    expect(find.text('Mover los estantes'), findsOneWidget);

    // Pasan 50 minutos: la del proveedor vence y pasa a «Vencidas», y la grande cuenta sola.
    telefono = telefono.add(const Duration(minutes: 50));
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const ValueKey('t_reloj_12'))).data, '2 h 50 min');
    expect(find.text('Vencidas'), findsOneWidget);
    expect(find.text('hace 5 min'), findsOneWidget);
    expect(e.latido, 1);
    await desmontar(tester, e);
  });

  testWidgets('sin tareas: «Todo al día»; sin red al abrir: el error y «Reintentar»', (tester) async {
    var falla = true;
    final e = await montar(tester, datosTareas(), responder: (r) async => falla ? respuestaJson({'message': 'Server Error'}, 503) : null);
    expect(find.text('No se pudo cargar'), findsOneWidget);
    expect(find.text('El servidor tuvo un problema. Inténtalo otra vez.'), findsOneWidget);
    falla = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Todo al día'), findsOneWidget);
    expect(find.text('Cuando te asignen una tarea, aparece aquí con el tiempo que tienes para hacerla.'), findsOneWidget);
    await desmontar(tester, e);
  });

  testWidgets('marcar hecha desde la tarjeta grande: sin prueba avisa; con la nota se guarda y repinta con lo que contestó', (tester) async {
    final a = ahoraServidor;
    final tras = datosTareas(mias: [
      tareaJson(id: 13, titulo: 'Llamar al proveedor de filtros', para: yo, de: beto, asignada: a.subtract(const Duration(hours: 2)), vence: a.add(const Duration(minutes: 45)), venceTexto: 'hoy 2:45 pm', hecha: true, pedir: true),
    ]);
    final e = await montar(tester, datosDeColaborador(), datosTras: tras);
    await tocar(tester, find.byKey(const ValueKey('t_marcar_12')));
    expect(find.text('¿Cómo quedó?'), findsOneWidget);
    sinDesbordes(tester);
    expect(find.text('Fotos de cómo quedó · hasta 3', findRichText: true), findsOneWidget);
    expect(find.text('Agregar foto'), findsOneWidget);
    expect(find.text('Hace falta la nota, una foto o las dos.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    expect(find.text('Deja una prueba: una foto o una nota de cómo quedó.'), findsOneWidget);
    expect(posts(pedidas), isEmpty);

    await tester.enterText(find.byKey(const ValueKey('t_nota')), 'Quedó limpia');
    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    final p = posts(pedidas).single;
    expect(p.url.path, '/api/chat/v1/mi-panel/tareas/12/hecha');
    expect(p.headers['content-type'], startsWith('multipart/form-data'));
    expect(cuerpoDe(p), contains('Quedó limpia'));
    expect(find.text('¿Cómo quedó?'), findsNothing, reason: 'la hoja se cerró');
    expect(find.text('Listo desde el servidor.'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('t_proxima')), matching: find.text('Llamar al proveedor de filtros')), findsOneWidget);
    expect(gets(pedidas).length, 1, reason: 'sin otra vuelta');
    await desmontar(tester, e);
  });

  testWidgets('el detalle: sus datos y las acciones de quien la tiene; pedir más tiempo con un atajo y volver', (tester) async {
    final e = await montar(tester, datosDeColaborador());
    await tocar(tester, find.byKey(const ValueKey('t_detalle_12')));
    sinDesbordes(tester);
    expect(find.text('Para'), findsOneWidget);
    expect(find.text('La asignó'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.text('Asignada'), findsOneWidget);
    expect(find.text('hoy 9:00 am'), findsOneWidget, reason: 'asignada 5 horas antes, con la hora de Caracas');
    expect(find.byKey(const ValueKey('t_ir_hecha')), findsOneWidget);
    expect(find.byKey(const ValueKey('t_ir_prorroga')), findsOneWidget);
    expect(find.byKey(const ValueKey('t_ir_editar')), findsNothing, reason: 'no la asignó');
    expect(find.byKey(const ValueKey('t_ir_cancelar')), findsNothing);

    await tocar(tester, find.byKey(const ValueKey('t_ir_prorroga')));
    expect(find.text('¿Hasta cuándo?'), findsOneWidget);
    sinDesbordes(tester);
    expect(find.text('Elige la fecha y la hora.'), findsOneWidget);
    // Venció a las 12:00: «+1 hora» sale desde ahora (2:00 pm).
    await tocar(tester, find.text('+1 hora'));
    expect(find.text('Vence hoy 3:00 pm · en 1 h', findRichText: true), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('t_motivo')), 'Falta el repuesto');
    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    final p = posts(pedidas).single;
    expect(p.url.path, '/api/chat/v1/mi-panel/tareas/12/prorroga');
    expect(p.bodyFields, {'hasta': '2026-11-13T15:00', 'motivo': 'Falta el repuesto'});

    // Otra vez el detalle, y del formulario se vuelve a la tarea.
    await tocar(tester, find.byKey(const ValueKey('t_detalle_12')));
    await tocar(tester, find.byKey(const ValueKey('t_ir_prorroga')));
    await tocar(tester, find.byKey(const ValueKey('t_volver')));
    expect(find.byKey(const ValueKey('t_ir_prorroga')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_hoja_cerrar')));
    await tester.pumpAndSettle();
    expect(find.text('La asignó'), findsNothing);
    await desmontar(tester, e);
  });

  testWidgets('«Mi equipo»: las prórrogas arriba, la gente por urgencia, «Dar el tiempo», y «Agregar» abre Asignar con esa persona', (tester) async {
    final e = await montar(tester, datosDeCoordinador());
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    sinDesbordes(tester);
    expect(find.text('Piden más tiempo'), findsOneWidget);
    expect(find.text('Beto pide hasta mañana 9:00 am · vencía hoy 5:00 pm'), findsOneWidget);
    expect(find.text('«Falta el repuesto»'), findsOneWidget);
    expect(find.text('Tu equipo'), findsOneWidget);
    expect(find.text('2 por hacer · 1 vencida', findRichText: true), findsOneWidget);
    final yAna = tester.getTopLeft(find.byKey(const ValueKey('t_persona_2'))).dy;
    final yBeto = tester.getTopLeft(find.byKey(const ValueKey('t_persona_3'))).dy;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('t_agregar')), 200, scrollable: _lista);
    final yCarla = tester.getTopLeft(find.byKey(const ValueKey('t_persona_4'))).dy;
    expect(yAna < yBeto, isTrue);
    expect(yBeto < yCarla, isTrue);
    expect(find.text('2 más de tu equipo, sin tareas'), findsOneWidget);
    expect(find.byKey(const ValueKey('t_asignar')), findsOneWidget, reason: 'el botón de asignar, abajo');

    // Dar el tiempo desde la lista.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('t_dar_70')), -200, scrollable: _lista);
    await tocar(tester, find.byKey(const ValueKey('t_dar_70')));
    expect(posts(pedidas).single.url.path, '/api/chat/v1/mi-panel/tareas/prorrogas/70/resolver');
    expect(posts(pedidas).single.bodyFields, {'acepta': '1'});
    expect(find.text('Listo desde el servidor.'), findsOneWidget);

    // «Agregar» → Dora → Paso 1 de Asignar con ella ya elegida.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('t_agregar')), 200, scrollable: _lista);
    await tocar(tester, find.byKey(const ValueKey('t_agregar')));
    expect(find.text('Ángel Suárez'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_agregar_6')));
    expect(find.text('Asignar tarea'), findsWidgets);
    expect(find.text('¿Para quién? · 1 elegida', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('t_titulo')), findsNothing, reason: 'el formulario va en el paso 2');
    sinDesbordes(tester);
    // Otra persona más en paso 1: el botón dice Siguiente (2).
    await tocar(tester, find.byKey(const ValueKey('t_para_5')));
    expect(find.text('Siguiente (2)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_asignar_siguiente')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paso 2 de 2'), findsOneWidget);
    expect(find.text('Asignar a 2'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('t_titulo')), 'Contar las cajas');
    await tocar(tester, find.byKey(const ValueKey('t_atajo_0')));
    expect(find.text('Vence hoy 4:00 pm · en 2 h', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    final p = posts(pedidas).last;
    expect(p.url.path, '/api/chat/v1/mi-panel/tareas');
    expect(p.bodyFields, {'para[0]': '6', 'para[1]': '5', 'titulo': 'Contar las cajas', 'detalle': '', 'vence': '2026-11-13T16:00'});
    expect(find.text('¿Para quién?', findRichText: true), findsNothing, reason: 'la hoja se cerró');
    await desmontar(tester, e);
  });

  testWidgets('un 422 al asignar enseña su texto en la hoja, que se queda abierta con lo escrito', (tester) async {
    const msg = 'La hora límite tiene que ser dentro de 10 minutos como mínimo.';
    final e = await montar(tester, datosDeCoordinador(), responder: (r) async => r.method == 'POST' ? respuestaJson({'ok': false, 'msg': msg}, 422) : null);
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    await tester.tap(find.byKey(const ValueKey('t_asignar')));
    await tester.pumpAndSettle();
    await tocar(tester, find.byKey(const ValueKey('t_para_2')));
    await tester.tap(find.byKey(const ValueKey('t_asignar_siguiente')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('t_titulo')), 'Contar las cajas');
    await tocar(tester, find.byKey(const ValueKey('t_atajo_0')));
    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    expect(find.text(msg), findsOneWidget);
    expect(find.text('Contar las cajas'), findsOneWidget);
    await desmontar(tester, e);
  });

  testWidgets('asignar tarea en dos pasos: exige colaborador en paso 1 y conserva lo escrito al volver', (tester) async {
    final e = await montar(tester, datosDeCoordinador());
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    await tester.tap(find.byKey(const ValueKey('t_asignar')));
    await tester.pumpAndSettle();

    // Sin elegir nadie no deja pasar al paso 2.
    expect(find.text('Siguiente'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_asignar_siguiente')));
    await tester.pumpAndSettle();
    expect(find.text('Elige a quién se la asignas.'), findsOneWidget);
    expect(find.byKey(const ValueKey('t_titulo')), findsNothing);

    // Elige a Ana y avanza al paso 2.
    await tocar(tester, find.byKey(const ValueKey('t_para_2')));
    expect(find.text('Siguiente (1)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_asignar_siguiente')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('t_titulo')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('t_titulo')), 'Revisar inventario');
    await tocar(tester, find.byKey(const ValueKey('t_atajo_0')));
    sinDesbordes(tester);

    // Vuelve al paso 1 a sumar a Beto: conserva título y hora al regresar al paso 2.
    await tocar(tester, find.byKey(const ValueKey('t_asignar_atras')));
    expect(find.byKey(const ValueKey('t_titulo')), findsNothing);
    await tocar(tester, find.byKey(const ValueKey('t_para_3')));
    await tester.tap(find.byKey(const ValueKey('t_asignar_siguiente')));
    await tester.pumpAndSettle();
    expect(find.text('Revisar inventario'), findsOneWidget);
    expect(find.text('Asignar a 2'), findsOneWidget);
    sinDesbordes(tester);

    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    expect(posts(pedidas).last.bodyFields, {'para[0]': '2', 'para[1]': '3', 'titulo': 'Revisar inventario', 'detalle': '', 'vence': '2026-11-13T16:00'});
    await desmontar(tester, e);
  });

  testWidgets('la persona: su resumen, «Asignarle una tarea» y sus tareas por urgencia; «No» pide la respuesta', (tester) async {
    final e = await montar(tester, datosDeCoordinador());
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    await tocar(tester, find.byKey(const ValueKey('t_persona_2')));
    expect(find.byType(PersonaTareasPantalla), findsOneWidget);
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.byKey(const ValueKey('t_asignarle')), findsOneWidget);
    expect(find.text('Vencidas'), findsOneWidget);
    expect(find.text('Inventario de baterías'), findsOneWidget);
    expect(find.text('vence hoy 1:00 pm'), findsOneWidget, reason: 'la asigné yo: sin «De»');
    expect(find.text('Fotos de la fachada'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tocar(tester, find.byKey(const ValueKey('t_no_23')));
    expect(find.text('No dar más tiempo'), findsWidgets);
    expect(find.text('Beto pide hasta mañana 9:00 am'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('t_respuesta')), 'Es para hoy');
    await tester.tap(find.byKey(const ValueKey('t_hoja_enviar')));
    await tester.pumpAndSettle();
    expect(posts(pedidas).single.bodyFields, {'acepta': '0', 'respuesta': 'Es para hoy'});
    await desmontar(tester, e);
  });

  testWidgets('los equipos: ver uno y sus tareas, editarlo, crearlo en dos pasos y deshacerlo', (tester) async {
    final e = await montar(tester, datosDeCoordinador(gestiona: true, esAdmin: true));
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    expect(find.text('Ver equipos (2)'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_ver_equipos')));
    expect(find.text('Coordina a 1 persona · 2 sin cuenta'), findsOneWidget);
    expect(find.text('Coordina a 5 personas'), findsOneWidget);
    sinDesbordes(tester);
    expect(find.text('Son los mismos equipos de Planificación: lo que cambies aquí cambia también allá.'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_eq_6')));
    expect(find.text('Equipo de Dora'), findsOneWidget);
    expect(find.text('Nada por hacer'), findsOneWidget, reason: 'Carla solo tiene una hecha');
    await tocar(tester, find.byKey(const ValueKey('t_eq_ver_tareas')));
    // El equipo de Dora: solo Carla.
    expect(find.text('Equipo de Dora Lima'), findsOneWidget);
    expect(find.byKey(const ValueKey('t_persona_4')), findsOneWidget);
    expect(find.byKey(const ValueKey('t_persona_2')), findsNothing);

    // Editarlo: Carla ya está marcada; se suma Ángel.
    await tocar(tester, find.byKey(const ValueKey('t_editar_equipo')));
    expect(find.text('Editar equipo'), findsOneWidget);
    sinDesbordes(tester);
    expect(find.text('Además tiene 2 sin cuenta activa en el sistema: no se tocan.'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_miembro_5')));
    await tester.tap(find.byKey(const ValueKey('t_guardar_equipo')));
    await tester.pumpAndSettle();
    expect(posts(pedidas).last.bodyFields, {'coordinador': '6', 'miembros[0]': '4', 'miembros[1]': '5'});
    expect(e.coord, 6);

    // Crear: paso 1, quién coordina; paso 2, su gente (sin nadie no se guarda).
    await tocar(tester, find.byKey(const ValueKey('t_quitar_equipo')));
    await tocar(tester, find.byKey(const ValueKey('t_crear_equipo')));
    expect(find.text('Paso 1 de 2. ', findRichText: true), findsNothing);
    expect(find.textContaining('Paso 1 de 2.', findRichText: true), findsOneWidget);
    expect(find.text('Ya coordina a 5 personas'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_coord_2')));
    expect(find.textContaining('Paso 2 de 2.', findRichText: true), findsOneWidget);
    expect(find.text('En el equipo de Marcos'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('t_guardar_equipo')));
    await tester.pumpAndSettle();
    expect(find.text('Elige al menos una persona para su equipo.'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('t_miembro_3')));
    await tester.tap(find.byKey(const ValueKey('t_guardar_equipo')));
    await tester.pumpAndSettle();
    expect(posts(pedidas).last.bodyFields, {'coordinador': '2', 'miembros[0]': '3'});

    // Deshacer, con su confirmación.
    await tocar(tester, find.byKey(const ValueKey('t_ver_equipos')));
    await tocar(tester, find.byKey(const ValueKey('t_eq_6')));
    await tocar(tester, find.byKey(const ValueKey('t_eq_deshacer')));
    expect(find.text('Dora Lima deja de coordinar a 1 persona, aquí y en Planificación. Las tareas que ya asignó siguen como están.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('t_deshacer_ok')));
    await tester.pumpAndSettle();
    expect(posts(pedidas).last.bodyFields, {'coordinador': '6', 'deshacer': '1'});
    await desmontar(tester, e);
  });

  testWidgets('títulos de 160 letras y nombres largos caben en 360; de noche se pinta entera', (tester) async {
    Apariencia.instancia.ponerModo('nocturno');
    final a = ahoraServidor;
    final largo = 'Revisar ${'y ordenar los filtros de aceite ' * 5}'.substring(0, 160);
    final nombre = persona(9, 'María Alejandra de los Ángeles Rodríguez Fernández');
    final datos = datosTareas(
      puedeAsignar: true,
      equipo: [nombre],
      mias: [
        tareaJson(id: 31, titulo: largo, para: yo, de: nombre, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(days: 3, hours: 23)), venceTexto: 'mar 17 nov, 1:00 pm', prorroga: prorrogaJson(id: 80), hecha: true),
        tareaJson(id: 32, titulo: largo, para: yo, de: nombre, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(days: 4, hours: 23)), venceTexto: 'mié 18 nov, 1:00 pm', prorroga: prorrogaJson(id: 81)),
      ],
      delEquipo: [
        tareaJson(id: 33, titulo: largo, para: nombre, de: yo, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(days: 2, hours: 23)), venceTexto: 'lun 16 nov, 1:00 pm', prorroga: prorrogaJson(id: 82, motivo: largo), gestiona: true),
      ],
    );
    final e = await montar(tester, datos);
    sinDesbordes(tester);
    expect(find.text('Pediste más tiempo hasta mañana 9:00 am. Esperando respuesta.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Pidió más tiempo'), 200, scrollable: _lista);
    expect(find.text('Pidió más tiempo'), findsOneWidget, reason: 'la otra, en su fila');
    sinDesbordes(tester);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('t_detalle_31')), -200, scrollable: _lista);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor, pal.fondoAgrupado);
    await tocar(tester, find.byKey(const ValueKey('t_detalle_31')));
    sinDesbordes(tester);
    await tester.tap(find.byKey(const ValueKey('t_hoja_cerrar')));
    await tester.pumpAndSettle();
    await tocar(tester, find.byKey(const ValueKey('t_seg_equipo')));
    sinDesbordes(tester);
    expect(find.text(nombre['nombre'] as String), findsWidgets);
    await tocar(tester, find.byKey(const ValueKey('t_persona_9')));
    sinDesbordes(tester);
    await desmontar(tester, e);
  });
}
