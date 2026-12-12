import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/ubicaciones_panel.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/flujo_caja_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _jsonOk(Map<String, dynamic> m) => http.Response.bytes(
      utf8.encode(jsonEncode(m)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _payloadBase({bool pedroEnGto = true, bool anaEnGto = false}) {
  final pedro = {
    'user_id': 101,
    'username': 'pedro.l',
    'colaborador_id': 501,
    'nombre_completo': 'Pedro López',
    'nombre_corto': 'Pedro',
    'iniciales': 'PL',
    'cedula': 'V-18000111',
    'cargo': 'Cajero',
    'rol': 'Cajero',
    'telefono': '04121234567',
    'whatsapp_url': 'https://wa.me/584121234567',
    'foto_url': null,
    'es_admin': false,
    'acceso_todas': false,
    'todas_via_rol': false,
    'via_rol': false,
    'location_ids': pedroEnGto ? [1] : <int>[],
    'ubicaciones': pedroEnGto
        ? [
            {'id': 1, 'nombre': 'GHM OIL GTO', 'iniciales': 'GO', 'logo_url': null, 'via_rol': false},
          ]
        : <Map<String, dynamic>>[],
  };
  final ana = {
    'user_id': 102,
    'username': 'ana.g',
    'colaborador_id': 502,
    'nombre_completo': 'Ana Gómez',
    'nombre_corto': 'Ana',
    'iniciales': 'AG',
    'cedula': 'V-20999888',
    'cargo': 'Asesora',
    'rol': 'Vendedor',
    'telefono': '04141112233',
    'whatsapp_url': 'https://wa.me/584141112233',
    'foto_url': null,
    'es_admin': false,
    'acceso_todas': false,
    'todas_via_rol': false,
    'via_rol': false,
    'location_ids': anaEnGto ? [1] : <int>[],
    'ubicaciones': anaEnGto
        ? [
            {'id': 1, 'nombre': 'GHM OIL GTO', 'iniciales': 'GO', 'logo_url': null, 'via_rol': false},
          ]
        : <Map<String, dynamic>>[],
  };
  final isaac = {
    'user_id': 103,
    'username': 'isaac.adm',
    'colaborador_id': 503,
    'nombre_completo': 'Isaac Morales',
    'nombre_corto': 'Isaac',
    'iniciales': 'IM',
    'cedula': 'V-15000222',
    'cargo': 'Director',
    'rol': 'Admin',
    'telefono': '',
    'whatsapp_url': null,
    'foto_url': null,
    'es_admin': true,
    'acceso_todas': true,
    'todas_via_rol': false,
    'via_rol': false,
    'location_ids': <int>[],
    'ubicaciones': <Map<String, dynamic>>[],
  };

  final asigGto = [
    if (pedroEnGto) pedro,
    if (anaEnGto) ana,
  ];
  final fijas = (pedroEnGto ? 1 : 0) + (anaEnGto ? 1 : 0);
  final sin = 2 - fijas;

  return {
    'ok': true,
    'puede_gestionar': true,
    'resumen': {
      'ubicaciones_total': 2,
      'ubicaciones_con_asignados': asigGto.isNotEmpty ? 1 : 0,
      'ubicaciones_sin_asignados': asigGto.isNotEmpty ? 1 : 2,
      'usuarios_total': 3,
      'usuarios_con_ubicacion_fija': fijas,
      'usuarios_todas_ubicaciones': 1,
      'usuarios_sin_ubicacion': sin,
      'ciudades': [
        {'nombre': 'Maturin', 'total': 1},
        {'nombre': 'Barcelona', 'total': 1},
      ],
    },
    'ubicaciones': [
      {
        'id': 1,
        'nombre': 'GHM OIL GTO',
        'codigo': 'GTO-01',
        'ciudad': 'Maturin',
        'logo_url': null,
        'iniciales': 'GO',
        'lider_id': 503,
        'lider_nombre': 'Isaac Morales',
        'asignados': asigGto,
        'total_asignados': asigGto.length,
        'total_con_acceso': asigGto.length + 1,
      },
      {
        'id': 2,
        'nombre': 'ANZOATEGUI AUTOMOTRIZ',
        'codigo': 'ANZ-01',
        'ciudad': 'Barcelona',
        'logo_url': null,
        'iniciales': 'AA',
        'lider_id': null,
        'lider_nombre': null,
        'asignados': <Map<String, dynamic>>[],
        'total_asignados': 0,
        'total_con_acceso': 1,
      },
    ],
    'globales': [isaac],
    'usuarios': [ana, isaac, pedro],
  };
}

void main() {
  test('fcResolverUrlArchivo reescribe fotos de ubicaciones a api/chat/v1 con token', () {
    final res = fcResolverUrlArchivo('https://sistema.grupohmvenezuela.com/chat/mi-panel/ubicaciones-usuarios/foto/501?v=99');
    expect(res.requiereToken, isTrue);
    expect(res.url, endsWith('/api/chat/v1/mi-panel/ubicaciones-usuarios/foto/501?v=99'));
  });

  testWidgets('BotonUbicacionesPanel muestra total de sedes y resumen de usuarios', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/ubicaciones-usuarios/resumen')) {
          return _jsonOk({
            'ok': true,
            'ubicaciones_total': 20,
            'usuarios_con_ubicacion_fija': 34,
            'usuarios_todas_ubicaciones': 31,
            'usuarios_sin_ubicacion': 59,
          });
        }
        return _jsonOk({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BotonUbicacionesPanel(api: api, alTocar: () {}))));
    await tester.pumpAndSettle();

    expect(find.text('Ubicaciones de colaboradores'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(find.text('65 con sede · 59 sin sede'), findsOneWidget);
  });

  testWidgets('UbicacionesPanelPantalla filtra, abre detalle, saca, agrega y edita sedes de usuario', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var pedroEnGto = true;
    var anaEnGto = false;
    final posts = <String>[];

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/inicio')) {
          return _jsonOk({
            'ok': true,
            'config': {'hoy': '2026-12-11', 'puede_gestionar': true},
            'datos_iniciales': _payloadBase(pedroEnGto: pedroEnGto, anaEnGto: anaEnGto),
          });
        }
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/sacar')) {
          posts.add('sacar');
          pedroEnGto = false;
          return _jsonOk({'msg': 'Ubicación GHM OIL GTO retirada.', ..._payloadBase(pedroEnGto: pedroEnGto, anaEnGto: anaEnGto)});
        }
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/agregar')) {
          posts.add('agregar');
          anaEnGto = true;
          return _jsonOk({'msg': '1 colaborador agregado a GHM OIL GTO.', ..._payloadBase(pedroEnGto: pedroEnGto, anaEnGto: anaEnGto)});
        }
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/usuario/102/ubicaciones')) {
          posts.add('usuario_ubicaciones');
          return _jsonOk({'msg': 'Ubicaciones actualizadas.', ..._payloadBase(pedroEnGto: pedroEnGto, anaEnGto: anaEnGto)});
        }
        return _jsonOk(_payloadBase(pedroEnGto: pedroEnGto, anaEnGto: anaEnGto));
      }),
    );

    await tester.pumpWidget(MaterialApp(home: UbicacionesPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Ubicaciones de colaboradores'), findsOneWidget);
    expect(find.text('GHM OIL GTO'), findsOneWidget);
    expect(find.text('ANZOATEGUI AUTOMOTRIZ'), findsOneWidget);
    expect(find.text('1 con sede fija'), findsOneWidget);
    expect(find.text('1 en todas'), findsOneWidget);
    expect(find.text('1 sin sede'), findsOneWidget);

    // Filtrar por ciudad Barcelona (desplazando la barra horizontal de chips si es necesario)
    final chipsScroll = find.descendant(of: find.byKey(const Key('ubicaciones_chips')), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(find.text('Barcelona'), 150, scrollable: chipsScroll);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barcelona'));
    await tester.pumpAndSettle();
    expect(find.text('ANZOATEGUI AUTOMOTRIZ'), findsOneWidget);
    expect(find.text('GHM OIL GTO'), findsNothing);

    // Volver a Todas
    await tester.scrollUntilVisible(find.text('Todas'), -150, scrollable: chipsScroll);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todas'));
    await tester.pumpAndSettle();
    expect(find.text('GHM OIL GTO'), findsOneWidget);

    // Abrir detalle de GHM OIL GTO
    await tester.tap(find.text('GHM OIL GTO'));
    await tester.pumpAndSettle();
    expect(find.text('Con esta ubicación en su usuario'), findsOneWidget);
    expect(find.text('Pedro López'), findsWidgets);

    // Expandir sección de acceso global
    await tester.tap(find.text('Con acceso a todas las ubicaciones (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Isaac Morales'), findsOneWidget);

    // Sacar a Pedro López (2 pasos: Sacar -> Confirmar)
    await tester.tap(find.text('Sacar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(posts, contains('sacar'));

    // Abrir hoja Agregar colaborador y asignar a Ana Gómez
    await tester.tap(find.text('Agregar colaborador'));
    await tester.pumpAndSettle();
    expect(find.text('Agregar a GHM OIL GTO'), findsOneWidget);

    await tester.tap(find.text('Ana Gómez'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar (1)'));
    await tester.pumpAndSettle();
    expect(posts, contains('agregar'));

    // Cerrar hoja de detalle de ubicación
    await tester.tap(find.bySemanticsLabel('Cerrar').last);
    await tester.pumpAndSettle();

    // Cambiar a pestaña Colaboradores y abrir Editar sedes de Ana Gómez
    await tester.tap(find.text('Colaboradores'));
    await tester.pumpAndSettle();
    expect(find.text('Editar sedes'), findsWidgets);

    await tester.tap(find.text('Editar sedes').first);
    await tester.pumpAndSettle();
    expect(find.text('Todas las ubicaciones'), findsOneWidget);

    await tester.tap(find.text('Todas las ubicaciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar ubicaciones'));
    await tester.pumpAndSettle();
    expect(posts, contains('usuario_ubicaciones'));
  });

  testWidgets('UbicacionesPanelPantalla sin desborde en modo oscuro a 360dp con texto 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final eraOscuro = Apariencia.instancia.nocturno;
    if (!eraOscuro) Apariencia.instancia.alternar();
    addTearDown(() {
      if (Apariencia.instancia.nocturno != eraOscuro) Apariencia.instancia.alternar();
    });

    final api = Api(
      cliente: MockClient((req) async => _jsonOk({
            'ok': true,
            'config': {'hoy': '2026-12-11', 'puede_gestionar': true},
            'datos_iniciales': _payloadBase(),
          })),
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(360, 780), textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: UbicacionesPanelPantalla(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('GHM OIL GTO'), findsOneWidget);
  });

  testWidgets('Hoja Agregar muestra todas las otras sedes del usuario y permite quitarlas inline', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var pedroEnGto = true;
    Map<String, dynamic>? payloadSacar;

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/inicio')) {
          return _jsonOk({
            'ok': true,
            'config': {'hoy': '2026-12-11', 'puede_gestionar': true},
            'datos_iniciales': _payloadBase(pedroEnGto: pedroEnGto),
          });
        }
        if (p.endsWith('/mi-panel/ubicaciones-usuarios/sacar')) {
          payloadSacar = jsonDecode(req.body) as Map<String, dynamic>;
          pedroEnGto = false;
          return _jsonOk({
            'msg': 'Ubicación GHM OIL GTO retirada.',
            ..._payloadBase(pedroEnGto: false),
          });
        }
        return _jsonOk(_payloadBase(pedroEnGto: pedroEnGto));
      }),
    );

    await tester.pumpWidget(MaterialApp(home: UbicacionesPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    // Abrir detalle de ANZOATEGUI AUTOMOTRIZ (id=2) y pulsar Agregar colaborador
    await tester.tap(find.text('ANZOATEGUI AUTOMOTRIZ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Agregar colaborador'));
    await tester.pumpAndSettle();

    expect(find.text('Agregar a ANZOATEGUI AUTOMOTRIZ'), findsOneWidget);
    // Pedro López (101) está en GHM OIL GTO (1): aparece su chip ámbar con botón ×
    expect(find.byKey(const Key('ubic_agr_sacar_101_1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('ubic_agr_sacar_101_1')));
    await tester.pumpAndSettle();
    expect(find.text('¿Quitar GHM OIL GTO?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('ubic_agr_sacar_ok_101_1')));
    await tester.pumpAndSettle();

    expect(payloadSacar, {'location_id': 1, 'user_id': 101});
    // La hoja sigue abierta y el chip ya desapareció
    expect(find.text('Agregar a ANZOATEGUI AUTOMOTRIZ'), findsOneWidget);
    expect(find.byKey(const Key('ubic_agr_sacar_101_1')), findsNothing);
  });
}
