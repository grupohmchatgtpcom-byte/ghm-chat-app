import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/planificacion_estado.dart';
import 'package:chat_ghm/pantallas/planificacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> inicioJson({bool coordina = false}) => {
      'ok': true,
      'vista': 'mi',
      'yo': {'id': 108, 'nombre': 'Ana Pérez', 'cargo': 'Analista'},
      'coordina': coordina,
      'puede': {'ver': true, 'crear': true, 'editar': true, 'eliminar': false, 'coordinar': coordina},
      'hoy': '2026-10-22',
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
}
