import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/ritmo.dart' show Ritmo;
import 'package:chat_ghm/estado/lavados_salidas_estado.dart';
import 'package:chat_ghm/pantallas/control_diario.dart' show fechaLarga;
import 'package:chat_ghm/pantallas/lavados_panel.dart';
import 'package:chat_ghm/pantallas/salidas_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'apoyo.dart';
import 'bitacora_apoyo.dart';

// «Lavado» y «Salidas» del control diario de vehículo (app 0.9.43, 18 nov 2026), contra lo que devuelven
// `LavadoVehiculoController::estado`, `historial` y `detalle` y `SalidaVehiculoController::dia` y `detalle` con el token
// (`LavadoVehiculoTest`, `SalidaVehiculoTest`, `VehiculosControlAppTest`).

Future<void> _abrir(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

void main() {
  group('el lavado', () {
    test('el historial cuenta sus días desde el hoy del servidor, con hoy', () {
      final e = LavadosPanelEstado(Api(), hoy: hoyDePrueba);
      e.ver = '7';
      expect(e.rango(), ('2026-11-12', hoyDePrueba));
      e.ver = '30';
      expect(e.rango(), ('2026-10-20', hoyDePrueba));
      e.ver = '90';
      expect(e.rango(), ('2026-08-21', hoyDePrueba));
    });

    test('los carros en el orden de la web: lo que hay que lavar ya, primero', () {
      final e = LavadosPanelEstado(Api(), hoy: hoyDePrueba)..carros = lavadosJson();
      expect(e.carrosOrdenados.map((v) => v['estado']), ['vencido', 'toca', 'en_curso']);
    });

    testWidgets('cada carro con su estado y su tira; el último lavado y los suyos', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, LavadosPanelPantalla(api: apiDelPanel(pedidas), hoy: hoyDePrueba, vehiculos: [hilux(), ranger(), npr()]));

      expect(pedidasA(pedidas, 'lavados'), hasLength(1));
      expect(find.text('2 carros por lavar ya'), findsOneWidget);
      expect(find.text('0 de 3 al día'), findsOneWidget, reason: 'ninguno al día ni pronto');
      expect(find.text('1 vencido'), findsOneWidget);
      expect(find.text('Vencido hace 3 días'), findsOneWidget);
      expect(find.text('Le toca hoy'), findsOneWidget);
      expect(find.text('Lavándose'), findsOneWidget);
      expect(find.text('Lo empezó Ana Gil 10:05 am, faltan las fotos de después'), findsOneWidget);
      expect(find.text('Último: jue 5 nov · Ana Gil · le tocaba el dom 15 nov'), findsOneWidget);
      final y = [for (final id in [1, 3, 2]) tester.getTopLeft(find.byKey(ValueKey('lv_carro_$id'))).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue, reason: 'vencido, le toca hoy, lavándose');
      expect(find.byKey(const ValueKey('lv_vehiculo')), findsNothing, reason: '«Cada carro» los enseña todos');

      await tester.tap(find.byKey(const ValueKey('lv_ultimo_1')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/lavados/30'));
      expect(find.text('Antes y después'), findsOneWidget);
      expect(find.text('Tenía barro en el guardafango'), findsOneWidget);
      expect(find.text('El próximo'), findsOneWidget);
      await cerrarArriba(tester);

      await tester.tap(find.byKey(const ValueKey('lv_suyos_1')));
      await tester.pumpAndSettle();
      final h = pedidasA(pedidas, 'lavados/historial').single.url.queryParameters;
      expect(h, {'desde': '2026-08-21', 'hasta': hoyDePrueba, 'vehiculo': '1'}, reason: 'sus 90 días');
      expect(find.byKey(const ValueKey('lv_vehiculo')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el historial de 7 días, por día, con el detalle en la hoja', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, LavadosPanelPantalla(api: apiDelPanel(pedidas), hoy: hoyDePrueba, vehiculos: [hilux(), ranger(), npr()]));
      await tester.tap(find.byKey(const ValueKey('lv_ver_7')));
      await tester.pumpAndSettle();

      expect(pedidas.last.url.queryParameters, {'desde': '2026-11-12', 'hasta': hoyDePrueba, 'vehiculo': '0'});
      expect(find.text('2 lavados del 12 nov al 18 nov. Toca uno para ver sus 8 fotos.'), findsOneWidget);
      expect(find.text('Hoy'), findsOneWidget);
      expect(find.text('Jueves 5 nov'), findsOneWidget);
      expect(find.text('10:45 am · Luis Mora · tardó 45 min'), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('lv_lavado_31')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/lavados/31'));
      expect(find.text('Lavado hoy, 10:45 am'), findsOneWidget);
      expect(find.byKey(const ValueKey('lv_det_foto_0')), findsOneWidget);
      expect(find.text('Ana Gil lo empezó · Luis Mora lo terminó'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('las salidas', () {
    test('‹ › nunca pasa de hoy', () async {
      final pedidas = <http.Request>[];
      final e = SalidasPanelEstado(apiDelPanel(pedidas), hoy: hoyDePrueba);
      await e.cargar();
      await e.moverDia(1);
      expect(pedidasA(pedidas, 'salidas'), hasLength(1));
      await e.moverDia(-1);
      expect(pedidas.last.url.queryParameters['fecha'], '2026-11-17');
      await e.irA(DateTime(2027, 1, 1));
      expect(pedidas.last.url.queryParameters['fecha'], hoyDePrueba);
    });

    testWidgets('el día con ‹ ›, por carro, y el detalle en la hoja', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, SalidasPanelPantalla(api: apiDelPanel(pedidas), hoy: hoyDePrueba, vehiculos: [hilux(), ranger(), npr()]));

      expect(pedidasA(pedidas, 'salidas').single.url.queryParameters, {'fecha': hoyDePrueba, 'vehiculo': '0'});
      expect(find.text('2 salidas'), findsOneWidget);
      expect(find.text('2 carros'), findsOneWidget);
      expect(find.byKey(const ValueKey('sv_salida_22')), findsOneWidget);
      expect(find.byKey(const ValueKey('sv_salida_21')), findsOneWidget);
      expect(find.text('Galpón de Maturín'), findsNWidgets(2));
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('sv_dia_despues'))).onPressed, isNull, reason: 'nunca un día que no ha llegado');

      await tester.tap(find.byKey(const ValueKey('sv_dia_antes')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['fecha'], '2026-11-17');
      expect(find.text('Ayer'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sv_dia_despues')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['fecha'], hoyDePrueba);

      await tester.tap(find.byKey(const ValueKey('sv_vehiculo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Toyota Hilux · AB123CD').last);
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['vehiculo'], '1');
      expect(find.byKey(const ValueKey('sv_salida_21')), findsNothing);
      expect(find.text('1 salida'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sv_salida_22')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/salidas/22'));
      expect(find.text('A dónde va'), findsOneWidget);
      expect(find.text('Las 4 fotos de la salida'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('sv_det_foto_$i')), findsOneWidget);
      }
      expect(find.text('Salió hoy, 9:15 am'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('un día sin salidas lo dice', (tester) async {
      pantallaAlta(tester);
      final api = apiDelPanel([], propia: (r) {
        if (!r.url.path.endsWith('/mi-panel/checkin-diario/salidas')) return null;
        return respuestaJson({'ok': true, 'fecha': hoyDePrueba, 'hoy': true, 'resumen': {'salidas': 0, 'carros': 0}, 'salidas': []});
      });
      await _abrir(tester, SalidasPanelPantalla(api: api, hoy: hoyDePrueba));
      expect(find.text('Ningún carro ha salido hoy'), findsOneWidget);
    });
  });

  group('pasada la medianoche', () {
    testWidgets('Salidas mirando hoy pasa sola al día nuevo, cada minuto; el de antes queda como «Ayer»', (tester) async {
      Ritmo.instancia.reiniciar();
      final pedidas = <http.Request>[];
      var hoy = hoyDePrueba;
      var reloj = DateTime(2026, 11, 18, 23, 59);
      await _abrir(tester, SalidasPanelPantalla(api: apiConDia(pedidas, () => hoy), hoy: hoyDePrueba, vehiculos: [hilux(), ranger(), npr()], ahora: () => reloj));
      Finder enElDia(String texto) => find.descendant(of: find.byKey(const ValueKey('sv_dia_fecha')), matching: find.text(texto));

      hoy = '2026-11-19';
      reloj = DateTime(2026, 11, 19, 0, 1);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect([for (final r in pedidasA(pedidas, 'salidas')) r.url.queryParameters['fecha']], [hoyDePrueba, hoyDePrueba, null],
          reason: 'el 18 ya no es hoy: se piden las de hoy, sin fecha');
      expect(enElDia('Hoy'), findsOneWidget);
      expect(enElDia(fechaLarga('2026-11-19')), findsOneWidget);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('sv_dia_despues'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('sv_dia_antes')));
      await tester.pumpAndSettle();
      expect(enElDia('Ayer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('Salidas: ir con «›» al hoy de antes lo enseña, ya como «Ayer», y «›» llega al día nuevo', () async {
      final pedidas = <http.Request>[];
      var hoy = hoyDePrueba;
      final e = SalidasPanelEstado(apiConDia(pedidas, () => hoy), hoy: hoyDePrueba);
      await e.cargar();
      await e.moverDia(-1);
      expect(e.revisarDia(DateTime(2026, 11, 19, 0, 1)), isFalse, reason: 'un día pasado no cambia a medianoche');
      hoy = '2026-11-19';
      await e.moverDia(1);
      expect((e.fecha, e.hoy, e.esHoy, e.puedeAvanzar), (hoyDePrueba, '2026-11-19', false, true));
      await e.moverDia(1);
      expect((e.fecha, e.esHoy, e.puedeAvanzar), ('2026-11-19', true, false));
    });

    test('Lavado: pasada la medianoche, el historial cuenta desde el día nuevo; una vez por día del teléfono', () async {
      final pedidas = <http.Request>[];
      var hoy = hoyDePrueba;
      final e = LavadosPanelEstado(apiConDia(pedidas, () => hoy), hoy: hoyDePrueba)..ver = '7';
      await e.cargar();
      expect(pedidas.last.url.queryParameters, {'desde': '2026-11-12', 'hasta': hoyDePrueba, 'vehiculo': '0'});
      hoy = '2026-11-19';
      expect(e.revisarDia(DateTime(2026, 11, 18, 23, 59)), isFalse);
      expect(e.revisarDia(DateTime(2026, 11, 19, 0, 1)), isTrue);
      await hastaQueTermine(() => e.cargando);
      expect(pedidasA(pedidas, 'lavados'), hasLength(1), reason: '«Cada carro» trae el hoy del servidor');
      expect(pedidas.last.url.queryParameters, {'desde': '2026-11-13', 'hasta': '2026-11-19', 'vehiculo': '0'});
      expect(e.hoy, '2026-11-19');
      expect(e.revisarDia(DateTime(2026, 11, 19, 8)), isFalse);
    });
  });
}
