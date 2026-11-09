import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/checkin_diario_estado.dart';
import 'package:chat_ghm/estado/control_diario_estado.dart';
import 'package:chat_ghm/pantallas/checkin_diario.dart';
import 'package:chat_ghm/pantallas/checkin_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Control diario de vehículo» (app 0.9.31, 9 nov 2026), contra lo que devuelven `CheckinDiarioController::dia`,
// `avisos`, `ranking`, `aviso` y `resolverAviso` con el token (`HerramientasDiaAppTest::test_control_diario_con_el_token`).

Map<String, dynamic> _inicioPanel() => {
      'ok': true,
      'puede_editar': false,
      'preguntas': [],
      'tipos': [],
      'topes': {'preguntas': 20, 'opciones': 12},
      'vehiculos': [],
      'hoy': '2026-11-11',
      'puede_aprobar': true,
      'puede_avisar': true,
      'desde_control': '2026-11-09',
      'motivos': ['En el taller', 'Sin chofer hoy'],
    };

Map<String, dynamic> _carro(int id, String nombre, String estado, {Map<String, dynamic>? checkin, Map<String, dynamic>? aviso}) =>
    {'id': id, 'nombre': nombre, 'placa': 'P$id', 'estado': estado, 'checkin': checkin, 'aviso': aviso};

Map<String, dynamic> _avisoJson(int id, {String estado = 'pendiente'}) => {
      'id': id,
      'fecha': '2026-11-10',
      'motivo': 'En el taller',
      'estado': estado,
      'estado_label': estado == 'pendiente' ? 'Por aprobar' : 'Aprobado',
      'por': 'Juan Pérez',
      'cuando': '10/11 8:15 am',
      'resuelto_por': '',
      'resuelto_en': '',
      'nota': '',
      'vehiculo': {'id': 5, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
    };

Map<String, dynamic> _dia() => {
      'ok': true,
      'fecha': '2026-11-11',
      'habil': true,
      'hoy': true,
      'resumen': {'total': 5, 'hechos': 1, 'pendientes': 2, 'faltas': 0, 'avisos': 1, 'justificados': 1},
      'vehiculos': [
        _carro(1, 'Toyota Hilux', 'hecho', checkin: {'id': 77, 'hora': '8:10 am', 'por': 'Juan', 'alertas': 0, 'cuantos': 1}),
        _carro(2, 'Ford Ranger', 'pendiente'),
        _carro(3, 'Chevrolet NPR', 'aviso_pendiente', aviso: _avisoJson(9)),
        _carro(4, 'Aveo', 'pendiente'),
        _carro(6, 'Iveco', 'justificado', aviso: _avisoJson(8, estado: 'aprobado')),
      ],
      'avisos_pendientes': 1,
    };

Future<void> _pintar(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

void main() {
  group('el estado', () {
    test('el día va como la web: primero lo no hecho, y dentro de cada estado por nombre', () {
      final e = ControlDiarioEstado(Api())
        ..leerInicio(_inicioPanel())
        ..dia = _dia();
      expect(e.vehiculosDelDia.map((v) => v['nombre']), ['Aveo', 'Ford Ranger', 'Chevrolet NPR', 'Iveco', 'Toyota Hilux']);
      expect(e.sePuedeAvisar(e.vehiculosDelDia.first), isTrue, reason: 'pendiente');
      expect(e.sePuedeAvisar(e.vehiculosDelDia[2]), isFalse, reason: 'ya tiene un aviso por aprobar');
      expect(e.porAprobar, 1);
    });

    test('los rangos del ranking salen del hoy del servidor', () {
      final e = ControlDiarioEstado(Api())..leerInicio(_inicioPanel());
      expect(e.fechasDe('semana'), ('2026-11-09', '2026-11-15'), reason: 'de lunes a domingo');
      expect(e.fechasDe('semana_pasada'), ('2026-11-02', '2026-11-08'));
      expect(e.fechasDe('mes'), ('2026-11-01', '2026-11-30'), reason: 'entero: el servidor corta en hoy');
      expect(e.fechasDe('mes_pasado'), ('2026-10-01', '2026-10-31'));
      expect(e.fechasDe('anio'), ('2026-01-01', '2026-12-31'));
    });

    test('rechazar sin nota no sale', () async {
      var pedidos = 0;
      final e = ControlDiarioEstado(Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson({'ok': true});
      })));
      expect(await e.resolver(9, aprobar: false), 'Escribe por qué se rechaza.');
      expect(pedidos, 0);
    });
  });

  group('el panel', () {
    testWidgets('abre en «El día» y el aviso se aprueba en «Avisos»', (tester) async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/checkin-diario/inicio')) return respuestaJson(_inicioPanel());
        if (p.endsWith('/mi-panel/checkin-diario/dia')) return respuestaJson(_dia());
        if (p.endsWith('/mi-panel/checkin-diario/avisos')) return respuestaJson({'ok': true, 'avisos': [_avisoJson(9)]});
        if (p.endsWith('/resolver')) return respuestaJson({'ok': true, 'msg': 'Aviso aprobado.'});
        return respuestaJson({'ok': true, 'desde': '2026-11-11', 'hasta': '2026-11-11', 'filas': [], 'faltan_hoy': []});
      }));
      await _pintar(tester, CheckinPanelPantalla(api: api));

      expect(find.text('Control diario de vehículo'), findsOneWidget);
      expect(find.text('Avisos · 1'), findsOneWidget);
      expect(find.text('1 de 5'), findsOneWidget);
      expect(find.byKey(const ValueKey('cd_avisar_2')), findsOneWidget, reason: 'pendiente: se puede avisar');
      expect(find.byKey(const ValueKey('cd_avisar_3')), findsNothing, reason: 'ya tiene su aviso');
      expect(find.byKey(const ValueKey('cd_avisar_1')), findsNothing, reason: 'hecho');

      await tester.tap(find.byKey(const ValueKey('cp_tab_avisos')));
      await tester.pumpAndSettle();
      expect(find.text('«En el taller»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cd_aprobar_9')));
      await tester.pumpAndSettle();
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/mi-panel/checkin-diario/avisos/9/resolver'));
      expect(envio.bodyFields['aprobar'], '1');
    });

    testWidgets('un servidor sin control diario sigue con sus dos pestañas', (tester) async {
      final inicio = _inicioPanel()..remove('puede_aprobar');
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/inicio')) return respuestaJson(inicio);
        return respuestaJson({'ok': true, 'desde': '2026-11-11', 'hasta': '2026-11-11', 'filas': [], 'faltan_hoy': []});
      }));
      await _pintar(tester, CheckinPanelPantalla(api: api));
      expect(find.text('Check-in de vehículos'), findsOneWidget);
      expect(find.byKey(const ValueKey('cp_tab_dia')), findsNothing);
      expect(find.byKey(const ValueKey('cp_tab_checkins')), findsOneWidget);
    });
  });

  group('la herramienta', () {
    Map<String, dynamic> inicio({String hoy = '2026-11-11'}) => {
          'ok': true,
          'vehiculos': [
            {'id': 1, 'nombre': 'Toyota Hilux', 'placa': 'AB1', 'detalle': '', 'hoy': {'hora': '8:10 am', 'por': 'Juan', 'alertas': 0}, 'aviso_hoy': null},
            {'id': 2, 'nombre': 'Ford Ranger', 'placa': 'XY2', 'detalle': '', 'hoy': null, 'aviso_hoy': {'estado': 'pendiente', 'motivo': 'En el taller'}},
            {'id': 3, 'nombre': 'Aveo', 'placa': 'AV3', 'detalle': '', 'hoy': null, 'aviso_hoy': {'estado': 'rechazado', 'motivo': 'x'}},
          ],
          'preguntas': [],
          'motivos': ['En el taller', 'Sin chofer hoy'],
          'hoy': hoy,
        };

    test('se ofrece el aviso con carros sin chequeo ni aviso vivo, y nunca el domingo', () {
      final e = CheckinDiarioEstado(Api())..leer(inicio());
      expect(e.sinHacerHoy.map((v) => v['id']), [3], reason: 'el rechazado es como si no hubiera');
      expect(e.ofreceAviso, isTrue);
      final domingo = CheckinDiarioEstado(Api())..leer(inicio(hoy: '2026-11-15'));
      expect(domingo.ofreceAviso, isFalse);
    });

    testWidgets('los chips de cada carro y el aviso va al servidor', (tester) async {
      http.Request? enviado;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviado = r;
          return respuestaJson({'ok': true, 'msg': 'Aviso enviado: queda por aprobar.', 'id': 12});
        }
        return respuestaJson(inicio());
      }));
      await _pintar(tester, CheckinDiarioPantalla(estado: CheckinDiarioEstado(api, conv: 80)));
      expect(find.text('⚠ Aviso por aprobar'), findsOneWidget);
      expect(find.text('Pendiente hoy'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cd_no_se_pudo')));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué carro no se le pudo hacer hoy?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cd_motivo_Sin chofer hoy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cd_enviar_aviso')));
      await tester.pumpAndSettle();

      expect(enviado?.url.path, endsWith('/checkin-diario/aviso'));
      expect(enviado?.bodyFields['vehiculo_id'], '3', reason: 'el único que se puede avisar sale ya elegido');
      expect(enviado?.bodyFields['fecha'], '2026-11-11');
      expect(enviado?.bodyFields['motivo'], 'Sin chofer hoy');
      expect(enviado?.bodyFields['conv'], '80');
    });
  });
}
