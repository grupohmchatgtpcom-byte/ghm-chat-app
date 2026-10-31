import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/checkin_panel_estado.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/checkin_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Check-in de vehículos» de Mi panel (app 0.9.15, 31 oct 2026), contra lo que devuelven
// `HerramientasDiaAppController::checkinPanelInicio` y `CheckinDiarioController::datos`/`detalle`/`plantilla`
// (`HerramientasDiaAppTest::test_panel_de_checkins_con_el_token` en el servidor).

Map<String, dynamic> inicioJson({bool editar = true}) => {
      'ok': true,
      'puede_editar': editar,
      'preguntas': [
        {
          'id': 11,
          'texto': 'Nivel de aceite',
          'tipo': 'opciones',
          'opciones': [
            {'t': 'Bien', 'mal': false},
            {'t': 'Bajo', 'mal': true},
          ],
          'con_foto': true,
          'obligatoria': true,
        },
        {'id': 12, 'texto': 'Kilometraje', 'tipo': 'numero', 'opciones': [], 'con_foto': false, 'obligatoria': false},
      ],
      'tipos': [
        {'clave': 'opciones', 'nombre': 'Elegir una opción'},
        {'clave': 'texto', 'nombre': 'Escribir'},
        {'clave': 'numero', 'nombre': 'Un número'},
        {'clave': 'solo_foto', 'nombre': 'Solo la foto'},
      ],
      'topes': {'preguntas': 20, 'fotos': 15, 'opciones': 12},
      'vehiculos': [
        {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
        {'id': 4, 'nombre': 'Ford Ranger', 'placa': 'XY999'},
      ],
      'hoy': '2026-10-31',
    };

Map<String, dynamic> datosJson() => {
      'ok': true,
      'desde': '2026-10-31',
      'hasta': '2026-10-31',
      'filas': [
        {
          'id': 77,
          'fecha': '2026-10-31',
          'hora': '8:10 am',
          'vehiculo': {'id': 4, 'nombre': 'Ford Ranger', 'placa': 'XY999'},
          'por': 'Juan Pérez',
          'alertas': 1,
          'observacion': '',
          'resumen': [
            {'p': 'Nivel de aceite', 'r': 'Bajo', 'mal': true},
            {'p': 'Kilometraje', 'r': '120500', 'mal': false},
          ],
          'fotos': 1,
        },
      ],
      'faltan_hoy': [
        {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
      ],
    };

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  test('Mi panel lee el número de los revisados hoy', () {
    final p = MiPanel.fromJson({
      'datos': {
        'secciones': {'checkin_diario': true},
      },
      'checkin_diario_hoy': 2,
      'checkin_diario_vehiculos': 5,
    });
    expect(p.ve('checkin_diario'), isTrue);
    expect(p.checkinHoy, 2);
    expect(p.checkinVehiculos, 5);
  });

  test('el rango del período sale del «hoy» del servidor', () {
    final e = CheckinPanelEstado(Api())..leerInicio(inicioJson());
    expect(e.rango(), ('2026-10-31', '2026-10-31'));
    e.periodo = 'ayer';
    expect(e.rango(), ('2026-10-30', '2026-10-30'));
    e.periodo = '7';
    expect(e.rango(), ('2026-10-25', '2026-10-31'));
    e.periodo = '30';
    expect(e.rango(), ('2026-10-02', '2026-10-31'));
    expect(e.nombreDia('2026-10-31'), 'Hoy');
    expect(e.nombreDia('2026-10-30'), 'Ayer');
    expect(e.nombreDia('2026-10-29'), 'jueves, 29 de octubre');
  });

  test('la plantilla: mover, fijar, quitar, y lo que se manda', () {
    final e = CheckinPanelEstado(Api())..leerInicio(inicioJson());
    e.mover(0, 1);
    expect(e.plantilla.map((p) => p.texto), ['Kilometraje', 'Nivel de aceite']);
    expect(e.sucia, isTrue);
    final k = e.agregar();
    final p = e.plantilla[k].copia()..texto = '  ';
    expect(e.fijar(k, p), 'Escribe la pregunta.');
    p
      ..texto = 'Luces'
      ..opciones = [(t: 'Bien', mal: false), (t: '', mal: true)];
    expect(e.fijar(k, p), 'Pon al menos dos opciones.');
    p
      ..tipo = 'solo_foto'
      ..conFoto = false;
    expect(e.fijar(k, p), isNull);
    expect(e.plantilla[k].toJson(), containsPair('con_foto', true));
    e.descartar();
    expect(e.plantilla.map((x) => x.texto), ['Nivel de aceite', 'Kilometraje']);
    expect(e.sucia, isFalse);
  });

  testWidgets('los check-ins: lo que falta hoy, la tarjeta y el detalle', (tester) async {
    telefono(tester);
    final pedidos = <String>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r.url.toString());
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/datos')) return respuestaJson(datosJson());
      if (r.url.path.endsWith('/77')) {
        return respuestaJson({
          'ok': true,
          'checkin': {
            ...(datosJson()['filas'] as List).first as Map<String, dynamic>,
            'observacion': 'Revisar el aceite mañana',
            'respuestas': [
              {'pregunta': 'Nivel de aceite', 'tipo': 'opciones', 'respuesta': 'Bajo', 'mal': true, 'foto': null},
              {'pregunta': 'Kilometraje', 'tipo': 'numero', 'respuesta': '120500', 'mal': false, 'foto': null},
            ],
          },
        });
      }
      return respuestaJson({'ok': false}, 404);
    }));
    await tester.pumpWidget(MaterialApp(home: CheckinPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Faltan 1 hoy'), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);
    expect(find.text('Toyota Hilux · AB123CD'), findsOneWidget);
    expect(find.text('1 por revisar'), findsOneWidget);
    expect(pedidos.any((u) => u.contains('desde=2026-10-31') && u.contains('vehiculo=0')), isTrue);

    await tester.tap(find.byKey(const ValueKey('cp_per_7')));
    await tester.pumpAndSettle();
    expect(pedidos.any((u) => u.contains('desde=2026-10-25')), isTrue);

    await tester.tap(find.byKey(const ValueKey('cp_checkin_77')));
    await tester.pumpAndSettle();
    expect(find.text('⚠ 1 por revisar'), findsOneWidget);
    expect(find.text('⚠ Bajo'), findsOneWidget);
    expect(find.text('Revisar el aceite mañana'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la plantilla: editar una pregunta y guardar', (tester) async {
    telefono(tester);
    Map<String, dynamic>? enviado;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/datos')) return respuestaJson(datosJson());
      if (r.url.path.endsWith('/plantilla')) {
        enviado = jsonDecode(r.body) as Map<String, dynamic>;
        return respuestaJson({'ok': true, 'msg': 'Plantilla guardada.', 'preguntas': enviado!['preguntas']});
      }
      return respuestaJson({'ok': false}, 404);
    }));
    await tester.pumpWidget(MaterialApp(home: CheckinPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cp_tab_plantilla')));
    await tester.pumpAndSettle();
    expect(find.text('📷 Con foto'), findsOneWidget);
    expect(find.text('Opcional'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cp_preg_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('cp_e_texto')), 'Kilometraje del día');
    await tester.tap(find.byKey(const ValueKey('cp_e_obligatoria')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cp_e_listo')));
    await tester.pumpAndSettle();
    expect(find.text('Kilometraje del día'), findsOneWidget);
    expect(find.text('Sin guardar'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cp_guardar')));
    await tester.pumpAndSettle();
    final lista = (enviado!['preguntas'] as List).cast<Map<String, dynamic>>();
    expect(lista.map((p) => p['texto']), ['Nivel de aceite', 'Kilometraje del día']);
    expect(lista[1]['obligatoria'], isTrue);
    expect(lista[0]['opciones'], [
      {'t': 'Bien', 'mal': false},
      {'t': 'Bajo', 'mal': true},
    ]);
    expect(find.text('Sin guardar'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin «Editar check-in» la plantilla solo se lee', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson(editar: false));
      return respuestaJson(datosJson());
    }));
    await tester.pumpWidget(MaterialApp(home: CheckinPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cp_tab_plantilla')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Solo quien tiene «Editar check-in»'), findsOneWidget);
    expect(find.byKey(const ValueKey('cp_agregar')), findsNothing);
  });
}
