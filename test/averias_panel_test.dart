import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/averias_panel_estado.dart';
import 'package:chat_ghm/pantallas/averias_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'bitacora_apoyo.dart';

// «Averías» del control diario de vehículo (app 0.9.43, 18 nov 2026), contra lo que devuelven
// `CheckinDiarioController::averias`, `averia` y `seguirAveria` con el token (`AveriaVehiculoTest`,
// `VehiculosControlAppTest::test_averias_y_bitacora_con_el_token`): los filtros, la hoja con su historial y el
// seguimiento, que se cambia SOLO por `averias/{id}/seguir`.

Future<void> _abrir(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

Widget _pantalla(Api api, {VerChequeo? alVerChequeo}) =>
    AveriasPanelPantalla(api: api, hoy: hoyDePrueba, vehiculos: [hilux(), ranger(), npr()], alVerChequeo: alVerChequeo);

void main() {
  group('lo que pide el servidor para seguirla', () {
    test('descartar pide el motivo; la nota sola, su texto; nada pasa de 1.000', () {
      expect(faltaParaSeguir('', ''), 'Escribe la nota.');
      expect(faltaParaSeguir('', 'x'), 'Escribe la nota.');
      expect(faltaParaSeguir('', 'ok'), isNull);
      expect(faltaParaSeguir('descartada', ''), 'Escribe por qué se descarta.');
      expect(faltaParaSeguir('descartada', ' mal '), 'Escribe por qué se descarta.');
      expect(faltaParaSeguir('descartada', 'Era el bombillo'), isNull);
      expect(faltaParaSeguir('en_revision', ''), isNull, reason: 'la nota es opcional');
      expect(faltaParaSeguir('reparada', ''), isNull);
      expect(faltaParaSeguir('', 'á' * 1001), 'La nota es demasiado larga (hasta 1.000 letras).');
      expect(faltaParaSeguir('', 'á' * 1000), isNull, reason: 'cuenta letras, como mb_strlen');
    });

    test('lo que falta no llega al servidor', () async {
      var pedidas = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidas++;
        return respuestaJson({'ok': true});
      }));
      await expectLater(seguirAveria(api, 41, estado: 'descartada', nota: 'no'), throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'Escribe por qué se descarta.')));
      expect(pedidas, 0);
    });

    test('los filtros van en singular: el servidor filtra por las claves de `Averia::ESTADOS`', () {
      expect(filtrosDeAverias.map((f) => f.$1), ['abiertas', 'reparada', 'descartada', 'todas']);
    });
  });

  group('la pantalla', () {
    testWidgets('las abiertas, los filtros y el carro', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, _pantalla(apiDelPanel(pedidas)));

      expect(pedidasA(pedidas, 'averias').single.url.queryParameters, {'ver': 'abiertas', 'vehiculo': '0'});
      expect(find.byKey(const ValueKey('av_averia_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('av_averia_42')), findsOneWidget);
      expect(find.text('Pastillas de freno gastadas'), findsOneWidget);
      expect(find.text('El carro no debe salir'), findsOneWidget, reason: 'la urgencia de la abierta');
      expect(find.text('+1'), findsOneWidget, reason: 'la de dos fotos dice cuántas más tiene');
      expect(find.text('Abiertas  2'), findsOneWidget, reason: 'el chip de las abiertas lleva su cuenta');

      await tester.tap(find.byKey(const ValueKey('av_ver_reparada')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['ver'], 'reparada');
      expect(find.byKey(const ValueKey('av_averia_43')), findsOneWidget);
      expect(find.byKey(const ValueKey('av_averia_41')), findsNothing);
      expect(find.text('Urgente'), findsNothing, reason: 'una cerrada no dice su urgencia en la lista');

      await tester.tap(find.byKey(const ValueKey('av_ver_descartada')));
      await tester.pumpAndSettle();
      expect(find.text('Ninguna descartada'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('av_ver_abiertas')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('av_vehiculo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ford Ranger · XY999').last);
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters, {'ver': 'abiertas', 'vehiculo': '2'});
      expect(tester.takeException(), isNull);
    });

    testWidgets('la hoja: sus fotos, el historial y los botones del paso siguiente; descartar exige el motivo', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      var detalles = 0;
      final api = apiDelPanel(pedidas, propia: (r) {
        if (!r.url.path.endsWith('/averias/41')) return null;
        // Después de seguirla, el historial trae el paso nuevo.
        return respuestaJson({
          'ok': true,
          'averia': ++detalles == 1
              ? averiaDetalleJson(41)
              : averiaDetalleJson(41, estado: 'descartada', pasos: [pasoJson('reportada'), pasoJson('descartada', nota: 'Era el bombillo suelto', por: 'Marcos Díaz')]),
        });
      });
      await _abrir(tester, _pantalla(api));
      await tester.tap(find.byKey(const ValueKey('av_averia_41')));
      await tester.pumpAndSettle();

      expect(find.text('Toyota Hilux · AB123CD'), findsOneWidget);
      expect(find.text('Reportada hoy, 8:20 am · Juan Pérez'), findsOneWidget);
      expect(find.byKey(const ValueKey('av_foto_1')), findsOneWidget, reason: 'sus dos fotos');
      expect(find.text('El seguimiento'), findsOneWidget);
      expect(find.text('Juan Pérez · hoy, 8:20 am'), findsOneWidget);
      for (final k in ['en_revision', 'reparada', 'nota', 'descartada']) {
        expect(find.byKey(ValueKey('av_paso_$k')), findsOneWidget, reason: k);
      }

      // Descartar: sin el motivo, el botón no se enciende y nada sale.
      await tester.tap(find.byKey(const ValueKey('av_paso_descartada')));
      await tester.pumpAndSettle();
      expect(find.text('Descartar la avería'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('av_ok'))).onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('av_nota')), 'no');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('av_ok'))).onPressed, isNull, reason: 'el motivo, de 4 letras o más');
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
      await tester.enterText(find.byKey(const ValueKey('av_nota')), 'Era el bombillo suelto');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('av_ok')));
      await tester.pumpAndSettle();

      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/mi-panel/checkin-diario/averias/41/seguir'));
      expect(envio.bodyFields, {'estado': 'descartada', 'nota': 'Era el bombillo suelto'});
      expect(find.text('✓ Avería descartada.'), findsOneWidget, reason: 'la hoja se pone al día ahí mismo');
      expect(find.text('Era el bombillo suelto'), findsOneWidget, reason: 'el paso nuevo, con su nota, en el historial');
      expect(find.byKey(const ValueKey('av_paso_reparada')), findsNothing, reason: 'descartada es el final: solo queda la nota');
      expect(find.byKey(const ValueKey('av_paso_nota')), findsOneWidget);

      // Al cerrar la hoja, la lista se pone al día.
      final listas = pedidasA(pedidas, 'averias').length;
      await cerrarArriba(tester);
      expect(pedidasA(pedidas, 'averias').length, listas + 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la nota sola va con el estado vacío; el servidor que no la acepta lo dice en la hoja', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      var intentos = 0;
      final api = apiDelPanel(pedidas, propia: (r) {
        if (r.url.path.endsWith('/seguir') && ++intentos == 1) {
          return respuestaJson({'ok': false, 'msg': 'Esa avería ya está reparada: no puede pasar a en revisión.'}, 422);
        }
        return null;
      });
      await _abrir(tester, _pantalla(api));
      await tester.tap(find.byKey(const ValueKey('av_averia_41')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('av_paso_en_revision')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('av_ok'))).onPressed, isNotNull, reason: 'la nota es opcional');
      await tester.tap(find.byKey(const ValueKey('av_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Esa avería ya está reparada: no puede pasar a en revisión.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('av_paso_nota')));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('av_ok'))).onPressed, isNull);
      await tester.enterText(find.byKey(const ValueKey('av_nota')), 'Piden el repuesto');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('av_ok')));
      await tester.pumpAndSettle();
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.bodyFields, {'estado': '', 'nota': 'Piden el repuesto'});
      expect(find.text('✓ Nota guardada.'), findsOneWidget);
    });

    testWidgets('una cerrada solo admite la nota, y desde la hoja se ve el chequeo donde se reportó', (tester) async {
      pantallaAlta(tester);
      final vistos = <int>[];
      await _abrir(tester, _pantalla(apiDelPanel([]), alVerChequeo: (context, id) async => vistos.add(id)));
      await tester.tap(find.byKey(const ValueKey('av_ver_reparada')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('av_averia_43')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('av_paso_nota')), findsOneWidget);
      expect(find.byKey(const ValueKey('av_paso_reparada')), findsNothing);
      expect(find.byKey(const ValueKey('av_paso_descartada')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('av_ver_chequeo')));
      await tester.pumpAndSettle();
      expect(vistos, [77]);
    });
  });
}
