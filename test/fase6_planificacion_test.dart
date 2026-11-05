import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/planificacion_estado.dart';
import 'package:chat_ghm/pantallas/planificacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> inicioJson({bool coordina = false, bool eliminar = false}) => {
      'ok': true,
      'vista': 'mi',
      'yo': {'id': 108, 'nombre': 'Ana Pérez', 'cargo': 'Analista'},
      'coordina': coordina,
      'puede': {'ver': true, 'crear': true, 'editar': true, 'eliminar': eliminar, 'coordinar': coordina},
      'hoy': '2026-10-22',
      'recurrencias': {'diaria': 'Diaria', 'semanal': 'Semanal', 'quincenal': 'Quincenal', 'mensual': 'Mensual'},
    };

Map<String, dynamic> datosJson({int? usuario}) => {
      'ok': true,
      'usuario': {'id': usuario ?? 108, 'nombre': usuario == null ? 'Ana Pérez' : 'Luis Gómez', 'cargo': 'Vendedor', 'es_yo': usuario == null},
      'periodo': '2026-10',
      'vista': 'mensual',
      'desde': '2026-10-01',
      'hasta': '2026-10-31',
      'q': '',
      'hoy': '2026-10-22',
      'contadores': {
        'visible': {'total': 2, 'cumplidas': 1, 'en_proceso': 0, 'pendientes': 1, 'postergadas': 0, 'avance': 50},
        'puntuacion': 88,
      },
      'tareas': [
        {
          'id': 501,
          'titulo': 'Visitas de la semana',
          'descripcion': '',
          'fecha': null,
          'estado': 'pendiente',
          'prioridad': 'media',
          'fijada': false,
          'es_diaria': false,
          'puntos': 100,
          'veces_pospuesta': 0,
          'vencida': false,
          'observaciones': [],
          'subtareas': [
            {'id': 9001, 'titulo': 'Llamar', 'descripcion': 'Llamar a los clientes de la ruta 3', 'fecha': '2026-10-20', 'estado': 'pendiente', 'prioridad': 'media', 'puntos': 90, 'veces_pospuesta': 1, 'vencida': true, 'serie': false, 'completada_en': null, 'observaciones': []},
            {'id': 9002, 'titulo': 'Cobrar', 'descripcion': 'Cobrar a Ferretería El Tornillo', 'fecha': '2026-10-25', 'estado': 'completada', 'prioridad': 'media', 'puntos': 100, 'veces_pospuesta': 0, 'vencida': false, 'serie': false, 'completada_en': '2026-10-21 09:14', 'observaciones': []},
          ],
          'programadas': [],
        },
      ],
    };

/// El tablero de [datos], que anota los pedidos y contesta bien a toda escritura.
Api apiDeTablero(List<http.Request> pedidos, {Map<String, dynamic>? datos, bool eliminar = false}) => Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/planificacion/chat/inicio')) return respuestaJson(inicioJson(eliminar: eliminar));
      if (r.url.path.endsWith('/planificacion/chat/datos')) return respuestaJson(datos ?? datosJson());
      return respuestaJson({'success': 1, 'ok': true, 'msg': 'Listo.'});
    }));

Future<void> abrirTema(WidgetTester tester, Api api) async {
  await tester.pumpWidget(MaterialApp(home: PlanificacionPantalla(api: api)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Visitas de la semana'));
  await tester.pumpAndSettle();
}

void main() {
  test('las fechas van como Y-m-d y la semana empieza el lunes', () {
    final e = PlanificacionEstado(Api());
    e.foco = fechaPlan('2026-10-22')!;
    expect(ymdPlan(e.lunes), '2026-10-19');
    expect(relativa('2026-10-23', fechaPlan('2026-10-22')!), 'mañana');
    expect(relativa('2026-10-21', fechaPlan('2026-10-22')!), 'ayer');
    expect(relativa('2026-10-19', fechaPlan('2026-10-22')!), 'lun 19 oct');
    e.dispose();
  });

  testWidgets('Mi planificación: el avance, el tema con sus tareas y marcar una cumplida', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/planificacion/chat/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/planificacion/chat/datos')) return respuestaJson(datosJson());
      return respuestaJson({'success': 1, 'ok': true, 'msg': 'Completada con 2 día(s) de retraso: cuesta 4 puntos.'});
    }));
    await tester.pumpWidget(MaterialApp(home: PlanificacionPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Octubre 2026'), findsOneWidget);
    expect(find.text('mes actual'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('88'), findsOneWidget, reason: 'la puntuación');
    expect(find.text('Visitas de la semana'), findsOneWidget);
    expect(find.text('⚠ 1 vencida'), findsOneWidget);
    expect(find.text('2 tareas · toca para ver'), findsOneWidget, reason: 'los temas nacen plegados');
    expect(find.text('Nuevo tema'), findsOneWidget);

    await tester.tap(find.text('Visitas de la semana'));
    await tester.pumpAndSettle();
    expect(find.text('Llamar a los clientes de la ruta 3'), findsOneWidget);

    // El círculo de la vencida la marca cumplida.
    await tester.tap(find.byKey(const ValueKey('estado-9001')));
    await tester.pumpAndSettle();
    final estado = pedidos.where((r) => r.url.path.endsWith('/planificacion/subtareas/9001/estado')).toList();
    expect(estado, hasLength(1));
    expect(estado.single.bodyFields['estado'], 'completada');
    expect(find.text('Completada con 2 día(s) de retraso: cuesta 4 puntos.'), findsOneWidget);
  });

  testWidgets('Panel del equipo: quien coordina ve a los suyos y abre la planificación de uno con su id de SIGEH', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/planificacion/chat/inicio')) return respuestaJson(inicioJson(coordina: true));
      if (r.url.path.endsWith('/planificacion/chat/equipo')) {
        return respuestaJson({
          'ok': true,
          'periodo': '2026-10',
          'cifras': {'colaboradores': 2, 'sin_postergadas': 1, 'puntuacion': 61},
          'total': {'porcentaje': 42.5},
          'miembros': [
            {'id': 77, 'nombre': 'Luis Gómez', 'cargo': 'Vendedor', 'tareas': 3, 'pendientes': 5, 'vencidas': 2, 'rendimiento': {'porcentaje': 60}, 'es_yo': false},
            {'id': 108, 'nombre': 'Ana Pérez', 'cargo': 'Analista', 'tareas': 1, 'pendientes': 0, 'vencidas': 0, 'rendimiento': {'porcentaje': 25}, 'es_yo': true},
          ],
        });
      }
      final usuario = r.url.queryParameters['usuario_id'];
      return respuestaJson(datosJson(usuario: usuario == null ? null : int.parse(usuario)));
    }));
    await tester.pumpWidget(MaterialApp(home: PlanificacionPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('👥 Panel del equipo'));
    await tester.pumpAndSettle();
    expect(find.text('42,5%'), findsOneWidget, reason: 'el avance del equipo, por puntos, con su decimal');
    expect(find.text('Luis Gómez'), findsOneWidget);
    expect(find.text('2 vencidas'), findsOneWidget);
    expect(find.text('tú'), findsOneWidget);

    await tester.tap(find.text('Luis Gómez'));
    await tester.pumpAndSettle();
    final datos = pedidos.lastWhere((r) => r.url.path.endsWith('/planificacion/chat/datos'));
    expect(datos.url.queryParameters['usuario_id'], '77', reason: 'el id de SIGEH del miembro, no el de users');
    expect(find.text('👤 Viendo la planificación de Luis Gómez'), findsOneWidget);
    expect(find.text('Asignar tema'), findsOneWidget);
  });

  testWidgets('Nuevo tema: se elige si se repite', (tester) async {
    final pedidos = <http.Request>[];
    await tester.pumpWidget(MaterialApp(home: PlanificacionPantalla(api: apiDeTablero(pedidos))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nuevo tema'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Cierre semanal');
    await tester.tap(find.byKey(const ValueKey('hoja-repite')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Semanal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear tema'));
    await tester.pumpAndSettle();

    final p = pedidos.singleWhere((r) => r.method == 'POST' && r.url.path.endsWith('/planificacion/tareas'));
    expect(p.bodyFields['titulo'], 'Cierre semanal');
    expect(p.bodyFields['recurrencia'], 'semanal');
  });

  testWidgets('Nueva tarea: no pide fecha', (tester) async {
    final pedidos = <http.Request>[];
    await abrirTema(tester, apiDeTablero(pedidos));
    await tester.ensureVisible(find.text('Agregar tarea a este tema'));
    await tester.tap(find.text('Agregar tarea a este tema'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.event_rounded), findsNothing, reason: 'la fecha se pone al editarla, si hace falta');
    await tester.enterText(find.byType(TextField).first, 'Llamar al banco');
    await tester.tap(find.text('Agregar tarea'));
    await tester.pumpAndSettle();

    final p = pedidos.singleWhere((r) => r.method == 'POST' && r.url.path.endsWith('/planificacion/tareas/501/subtareas'));
    expect(p.bodyFields['descripcion'], 'Llamar al banco');
    expect(p.bodyFields.containsKey('fecha_limite'), isFalse);
  });

  testWidgets('un tema que se repite lo dice, y su tarea nueva también', (tester) async {
    final d = datosJson();
    (d['tareas'] as List).first['recurrencia'] = 'semanal';
    await abrirTema(tester, apiDeTablero([], datos: d));
    expect(find.text('🔁 Semanal'), findsOneWidget);
    await tester.ensureVisible(find.text('Agregar tarea a este tema'));
    await tester.tap(find.text('Agregar tarea a este tema'));
    await tester.pumpAndSettle();
    expect(find.text('En el tema «Visitas de la semana» · se repite: Semanal'), findsOneWidget);
  });

  testWidgets('buscando, lo guardado que no coincide quita la búsqueda; si coincide, se queda', (tester) async {
    final pedidos = <http.Request>[];
    await abrirTema(tester, apiDeTablero(pedidos));
    await tester.tap(find.byTooltip('Buscar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Visitas');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    Future<void> agregar(String texto) async {
      await tester.ensureVisible(find.text('Agregar tarea a este tema'));
      await tester.tap(find.text('Agregar tarea a este tema'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, texto);
      await tester.tap(find.text('Agregar tarea'));
      await tester.pumpAndSettle();
    }

    await agregar('Llamar a los clientes de la ruta 3');
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/chat/datos')).url.queryParameters['q'], 'Visitas', reason: 'esa sale: se puede seguir agregando');

    await agregar('Otra cosa');
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/chat/datos')).url.queryParameters.containsKey('q'), isFalse, reason: 'se leía como que no se guardó');
    expect(find.byTooltip('Buscar'), findsOneWidget);
  });

  testWidgets('la fila que se propone se puede quitar', (tester) async {
    final pedidos = <http.Request>[];
    final d = datosJson();
    (d['tareas'] as List).first['programadas'] = [
      {'plantilla_id': 8962, 'titulo': 'Amonestaciones', 'fecha': '2026-10-22'},
    ];
    await abrirTema(tester, apiDeTablero(pedidos, datos: d, eliminar: true));
    await tester.ensureVisible(find.byKey(const ValueKey('quitar-serie-8962')));
    await tester.tap(find.byKey(const ValueKey('quitar-serie-8962')));
    await tester.pumpAndSettle();
    expect(find.text('¿Dejar de repetir «Amonestaciones»? Lo ya hecho se conserva.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Dejar de repetir'));
    await tester.pumpAndSettle();

    final p = pedidos.singleWhere((r) => r.url.path.endsWith('/planificacion/subtareas/8962'));
    expect(p.bodyFields['_method'], 'DELETE');
    expect(p.bodyFields.containsKey('serie'), isFalse);
  });

  testWidgets('sin permiso de eliminar no sale la X', (tester) async {
    final d = datosJson();
    (d['tareas'] as List).first['programadas'] = [
      {'plantilla_id': 8962, 'titulo': 'Amonestaciones', 'fecha': '2026-10-22'},
    ];
    await abrirTema(tester, apiDeTablero([], datos: d));
    expect(find.byKey(const ValueKey('quitar-serie-8962')), findsNothing);
  });

  testWidgets('de una tarea de una serie se elige si se va sola o con lo que viene', (tester) async {
    final d = datosJson();
    final sub = ((d['tareas'] as List).first['subtareas'] as List).first as Map<String, dynamic>;
    sub['serie'] = true;
    sub['plantilla_id'] = 9249;

    Future<http.Request> eliminar(WidgetTester tester, String opcion) async {
      final pedidos = <http.Request>[];
      await abrirTema(tester, apiDeTablero(pedidos, datos: d, eliminar: true));
      await tester.tap(find.byIcon(Icons.more_horiz_rounded).at(1));
      await tester.pumpAndSettle();
      expect(find.text('🗑 Eliminar'), findsNothing);
      await tester.tap(find.text(opcion));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
      await tester.pumpAndSettle();
      return pedidos.singleWhere((r) => r.url.path.endsWith('/planificacion/subtareas/9001'));
    }

    expect((await eliminar(tester, '🗑 Eliminar solo esta')).bodyFields.containsKey('serie'), isFalse);
    await tester.pumpWidget(const SizedBox());
    expect((await eliminar(tester, '🗑 Eliminar y dejar de repetir')).bodyFields['serie'], '1');
  });

  testWidgets('una tarea suelta se elimina sin preguntar por la serie', (tester) async {
    await abrirTema(tester, apiDeTablero([], eliminar: true));
    await tester.tap(find.byIcon(Icons.more_horiz_rounded).at(1));
    await tester.pumpAndSettle();
    expect(find.text('🗑 Eliminar'), findsOneWidget);
    expect(find.text('🗑 Eliminar solo esta'), findsNothing);
  });

  testWidgets('el menú de una tarea no se desborda en una pantalla baja', (tester) async {
    final d = datosJson();
    final sub = ((d['tareas'] as List).first['subtareas'] as List).first as Map<String, dynamic>;
    sub['plantilla_id'] = 9249;
    await abrirTema(tester, apiDeTablero([], datos: d, eliminar: true));
    // Después de abrir el tema, o su título queda fuera. Lo que se mide es el alto: la fuente de pruebas es más ancha que la real.
    tester.view.physicalSize = const Size(800, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final menu = find.byIcon(Icons.more_horiz_rounded).at(1);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('✅ Marcar cumplida'), findsOneWidget);
  });
}
