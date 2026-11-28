import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/cashea.dart' show MontoCz;
import 'package:chat_ghm/pantallas/ventas.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Ventas» de Mi panel (app 0.9.15, 3 nov 2026), contra lo que devuelven `MiPanelAppController::ventasInicio` y
// `VentasPanelController::datos`/`resumen`/`facturas`/`factura` (`ChatAppVentasTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> inicioJson({bool facturas = true, bool parcial = false}) => {'ok': true, 'hoy': '2026-11-03', 'facturas': facturas, 'parcial': parcial};

/// `PanelVentas::datos`, con el período y la tienda que se pidieron.
Map<String, dynamic> datosJson(Uri u) {
  final q = u.queryParameters;
  final periodo = q['periodo'] ?? 'dia';
  final ref = q['ref'] ?? '2026-11-03';
  // Una tienda («17») o varias («17,19», 7 nov 2026).
  final ids = (q['ubicacion'] ?? '').split(',').where((x) => x.isNotEmpty).map(int.parse).toList();
  final tienda = ids.length == 1 ? ids.first : null;
  final enCurso = periodo == 'rango' || ref == '2026-11-03';
  // «Cómo pagaron» y «Negociación» (878cbee9): con un filtro de pago, las devoluciones no cuentan.
  final metodo = q['metodo'];
  final negociacion = q['negociacion'];
  final filtraPago = metodo != null || negociacion != null;
  return {
    'hoy': '2026-11-03',
    'periodo': {
      'periodo': periodo,
      'ref': ref,
      'desde': periodo == 'rango' ? (q['desde'] ?? '2026-10-28') : ref,
      'hasta': periodo == 'rango' ? (q['hasta'] ?? '2026-11-03') : ref,
      'titulo': periodo == 'mes' ? 'Noviembre 2026' : (ref == '2026-11-03' ? 'Hoy' : 'Domingo 2 de noviembre'),
      'sub': periodo == 'mes' ? 'Del 1 al 3 de noviembre, en curso' : 'Martes 3 de noviembre de 2026',
      'en_curso': enCurso,
      'anterior': '2026-11-02',
      'siguiente': null,
    },
    'tira': periodo == 'rango'
        ? null
        : [
            {'ref': '2026-11-01', 'arriba': 'dom', 'abajo': '1', 'mes': 'nov', 'total': 0, 'facturas': 0, 'hoy': false, 'abierto': ref == '2026-11-01'},
            {'ref': '2026-11-02', 'arriba': 'lun', 'abajo': '2', 'mes': null, 'total': 800, 'facturas': 6, 'hoy': false, 'abierto': ref == '2026-11-02'},
            {'ref': '2026-11-03', 'arriba': 'mar', 'abajo': '3', 'mes': null, 'total': 1234.56, 'facturas': 3, 'hoy': true, 'abierto': ref == '2026-11-03'},
          ],
    'total': {
      'vendido': tienda == null ? 1234.56 : 500,
      'facturas': 3,
      'ticket': 411.52,
      'devoluciones': filtraPago ? 0 : 34.56,
      'devoluciones_n': filtraPago ? 0 : 1,
      'neto': filtraPago ? 1234.56 : 1200,
      'devoluciones_aplica': !filtraPago,
    },
    'metodos': [
      {'clave': 'custom_pay_8', 'nombre': 'Transferencia Banesco El Rey', 'monto': 700, 'pagos': 2, 'pct': 70},
      {'clave': 'cash', 'nombre': 'Efectivo', 'monto': 300, 'pagos': 1, 'pct': 30},
      {'clave': 'por_cobrar', 'nombre': 'Por cobrar', 'monto': 234.56, 'facturas': 1, 'pct': null},
    ],
    'negociaciones': [
      {'clave': 'credito_divisa', 'nombre': 'Crédito · Divisa', 'vendido': 500, 'facturas': 1, 'pct': 40.5},
      {'clave': 'sin', 'nombre': 'Sin negociación', 'vendido': 734.56, 'facturas': 2, 'pct': 59.5},
    ],
    'filtro_pago': {
      'metodo': metodo,
      'metodo_nombre': metodo == null ? null : (metodo == 'por_cobrar' ? 'Por cobrar' : (metodo == 'custom_pay_8' ? 'Transferencia Banesco El Rey' : 'Efectivo')),
      'negociacion': negociacion,
      'negociacion_nombre': negociacion == null ? null : (negociacion == 'sin' ? 'Sin negociación' : 'Crédito · Divisa'),
    },
    'anterior': {'vendido': 1097.39, 'texto': 'el martes pasado a esta hora', 'pct': 12.5},
    'evolucion': {
      'titulo': 'Hora a hora',
      'unidad': 'hora',
      'puntos': [
        for (var h = 7; h <= 19; h++)
          {'etiqueta': '${h}h', 'largo': 'De $h:00 a $h:59', 'total': h == 10 ? 734.56 : (h == 15 ? 500 : 0), 'facturas': h == 10 ? 2 : (h == 15 ? 1 : 0), 'futuro': h > 16},
      ],
    },
    'tiendas': [
      {'id': 19, 'nombre': 'GHMOIL', 'vendido': 734.56, 'facturas': 2, 'pct': 59.5},
      {'id': 17, 'nombre': 'TECNOGHM', 'vendido': 500, 'facturas': 1, 'pct': 40.5},
    ],
    'filtro': tienda == null ? null : {'id': tienda, 'nombre': tienda == 17 ? 'TECNOGHM' : 'GHMOIL'},
    'filtros': [for (final id in ids) {'id': id, 'nombre': id == 17 ? 'TECNOGHM' : 'GHMOIL'}],
    'ubicaciones': [
      {'id': 19, 'nombre': 'GHMOIL'},
      {'id': 17, 'nombre': 'TECNOGHM'},
    ],
  };
}

Map<String, dynamic> facturasJson(Uri u) => {
      'pagina': int.parse(u.queryParameters['pagina'] ?? '1'),
      'por_pagina': 40,
      'total': 3,
      'suma': 1234.56,
      'parcial': false,
      'facturas': [
        {
          'id': 501, 'numero': '125831', 'fecha': '2026-11-03 10:10:30', 'cliente': 'INVERSIONES PIO PIO CARS', 'tienda': 'TECNOGHM',
          'vendedor': 'Andrés Velázquez', 'total': 500, 'estado': 'due', 'pagos': '', 'negociacion': 'Crédito · Divisa',
        },
        {
          'id': 502, 'numero': '125830', 'fecha': '2026-11-03 09:40:00', 'cliente': 'Ferretería El Tornillo', 'tienda': 'GHMOIL',
          'vendedor': 'Margaret Arias', 'total': 600, 'estado': 'paid', 'pagos': 'Transferencia Banesco El Rey + Efectivo', 'negociacion': '',
        },
        {'id': 503, 'numero': '125829', 'fecha': '2026-11-03 08:05:00', 'cliente': 'Repuestos Oriente', 'tienda': 'GHMOIL', 'vendedor': 'Margaret Arias', 'total': 134.56, 'estado': 'partial'},
      ],
    };

Map<String, dynamic> facturaJson(int id) => {
      'id': id,
      'numero': '125831',
      'fecha': '2026-11-03 10:10:30',
      'cliente': 'INVERSIONES PIO PIO CARS',
      'codigo': 'GHM-1096',
      'tienda': 'TECNOGHM',
      'vendedor': 'FACT TECNO GHM',
      'agente': 'Andrés Velázquez',
      'estado': 'due',
      'negociacion': 'Crédito · Divisa',
      'lineas': [
        {'producto': 'MEMORIA MICROSD 256GB MICRON', 'variante': '', 'imagen': null, 'sku': '9885', 'cantidad': 2, 'unidad': 'und', 'precio': 17.95, 'importe': 35.9, 'descuento_pct': 10, 'devuelto': 1},
        {'producto': 'UPS-SMART (HIKVISION)', 'variante': '', 'imagen': null, 'sku': '3047', 'cantidad': 20, 'unidad': 'und', 'precio': 4.1295, 'importe': 82.59, 'descuento_pct': null, 'devuelto': 0},
      ],
      'subtotal': 118.49,
      'total': 118.49,
      'pagos': [
        {'metodo': 'Transferencia Banesco El Rey', 'monto': 100, 'fecha': '2026-11-03'},
        {'metodo': 'Cambio devuelto · Efectivo', 'monto': -1.51, 'fecha': '2026-11-03'},
      ],
    };

Api apiDeVentas(List<Uri> pedidas, {bool facturas = true, bool parcial = false}) => Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      final p = r.url.path;
      if (p.endsWith('/ventas/inicio')) return respuestaJson(inicioJson(facturas: facturas, parcial: parcial));
      if (p.endsWith('/ventas/datos')) return respuestaJson(datosJson(r.url));
      if (p.endsWith('/ventas/resumen')) return respuestaJson({'vendido': 1234.56, 'pct': 12.5});
      if (p.endsWith('/ventas/facturas')) return respuestaJson(facturasJson(r.url));
      final id = RegExp(r'/ventas/factura/(\d+)$').firstMatch(p)?.group(1);
      if (id != null) return respuestaJson(facturaJson(int.parse(id)));
      return respuestaJson({'ok': false}, 404);
    }));

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  test('Mi panel enciende «Ventas» cuando el servidor lo dice', () {
    expect(MiPanel.fromJson({'datos': {'secciones': {'ventas': true}}}).ve('ventas'), isTrue);
    expect(MiPanel.fromJson({'datos': {'secciones': {'ventas': false}}}).ve('ventas'), isFalse);
  });

  testWidgets('el botón de Mi panel dice lo vendido hoy y cómo va contra la semana pasada', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    var abierto = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 170, child: BotonVentasPanel(api: apiDeVentas(pedidas), alTocar: () => abierto = true))))));
    expect(find.text('Lo vendido hoy'), findsOneWidget, reason: 'mientras llega, sin número');
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/mi-panel/ventas/resumen'));
    expect(find.text('\$1.235'), findsOneWidget);
    expect(find.text('12,5 % vs la semana pasada'), findsOneWidget);
    expect(find.byIcon(Icons.trending_up_rounded), findsOneWidget);
    await tester.tap(find.byType(BotonVentasPanel));
    expect(abierto, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la lectura del día: lo vendido, cómo va, las devoluciones, las tiendas y la gráfica', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas))));
    await tester.pumpAndSettle();

    expect(pedidas.first.path, endsWith('/mi-panel/ventas/inicio'));
    final datos = pedidas.firstWhere((u) => u.path.endsWith('/ventas/datos'));
    expect(datos.queryParameters, {'periodo': 'dia'}, reason: 'arranca en el día de hoy del servidor');
    expect(find.text('Hoy   Martes 3 de noviembre de 2026'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is MontoCz && w.valor == 1234.56), findsOneWidget, reason: 'lo vendido, ya rodado hasta su valor');
    expect(find.text('+12,5 %'), findsOneWidget);
    expect(find.text('Ver las 3 facturas'), findsOneWidget);
    expect(find.text('1 devolución'), findsOneWidget);
    expect(find.text('−\$34,56'), findsOneWidget);
    expect(find.text('\$1.200,00'), findsOneWidget, reason: 'el neto');
    expect(find.text('Hora a hora'), findsOneWidget);
    expect(find.text('De 10:00 a 10:59'), findsOneWidget, reason: 'la barra más alta, elegida de entrada');
    expect(find.byKey(const ValueKey('v_hoy')), findsNothing, reason: 'en el día de hoy no hace falta «Hoy»');
    expect(find.text('Todas'), findsOneWidget, reason: 'el botón de la tienda, con dos para elegir');

    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_tienda_17')), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Por tienda'), findsOneWidget);
    expect(find.text('40,5 % · 1 fact.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la tira abre otro día, el segmento otro período, y una tienda deja solo esa', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('v_tira_2026-11-02')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters, {'periodo': 'dia', 'ref': '2026-11-02'});
    expect(find.text('Domingo 2 de noviembre'), findsOneWidget);
    expect(find.byKey(const ValueKey('v_hoy')), findsOneWidget, reason: 'fuera de hoy sale «Hoy»');

    await tester.tap(find.byKey(const ValueKey('v_hoy')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters, {'periodo': 'dia', 'ref': '2026-11-03'});

    await tester.tap(find.byKey(const ValueKey('v_per_mes')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters['periodo'], 'mes');
    expect(find.text('Noviembre 2026   Del 1 al 3 de noviembre, en curso'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_tienda_17')), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('v_tienda_17')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters['ubicacion'], '17');
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/facturas')).queryParameters['ubicacion'], '17', reason: 'las facturas, de la misma tienda');
    // Arriba del todo: la lectura (con «Solo TECNOGHM») queda lejos y la lista no la tiene construida.
    await tester.fling(find.byType(Scrollable).first, const Offset(0, 3000), 4000);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('v_quitar_tienda')));
    await tester.pumpAndSettle();
    expect(find.text('Solo TECNOGHM'), findsOneWidget);
    expect(find.text('Por tienda'), findsNothing, reason: 'con una elegida no sale «Por tienda»');

    await tester.tap(find.descendant(of: find.byKey(const ValueKey('v_quitar_tienda')), matching: find.byIcon(Icons.close_rounded)));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters.containsKey('ubicacion'), isFalse);

    await tester.tap(find.byKey(const ValueKey('v_per_rango')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters, {'periodo': 'rango'}, reason: 'el rango arranca en lo del servidor (7 días)');
    expect(find.text('28/10/2026 al 03/11/2026'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('v_atajo_30'))).dy, greaterThan(0), reason: 'al cambiar de período, la lista vuelve arriba');
    await tester.tap(find.byKey(const ValueKey('v_atajo_30')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters, {'periodo': 'rango', 'desde': '2026-10-05', 'hasta': '2026-11-03'});
    expect(tester.takeException(), isNull);
  });

  // 7 nov 2026 (el usuario: «poder seleccionar varias tiendas… modo checklist»).
  testWidgets('se marcan varias tiendas en la hoja y viajan juntas; «Todas las tiendas» las quita', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas))));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('v_tsel')));
    await tester.pumpAndSettle();
    expect(find.text('Ver todas las tiendas'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('v_hoja_tienda_17')));
    await tester.pumpAndSettle();
    expect(find.text('Ver esta tienda'), findsOneWidget, reason: 'marcar no cierra la hoja');
    await tester.tap(find.byKey(const ValueKey('v_hoja_tienda_19')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver estas 2 tiendas'));
    await tester.pumpAndSettle();

    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters['ubicacion'], '17,19');
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/facturas')).queryParameters['ubicacion'], '17,19');
    expect(find.text('2 tiendas'), findsOneWidget, reason: 'el botón de la cabecera');
    expect(find.text('Solo TECNOGHM y GHMOIL'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Las tiendas elegidas'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Las tiendas elegidas'), findsOneWidget, reason: 'con varias, «Por tienda» enseña solo esas');

    await tester.fling(find.byType(Scrollable).first, const Offset(0, 3000), 4000);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('v_tsel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('v_tienda_todas')));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters.containsKey('ubicacion'), isFalse);
    expect(find.text('Todas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('las facturas: la lista, buscar, y el detalle en la hoja con cada producto', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas))));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_fac_501')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('3 facturas · \$1.234,56'), findsOneWidget);
    expect(find.text('INVERSIONES PIO PIO CARS'), findsOneWidget);
    expect(find.text('N° 125831 · Crédito · Divisa · TECNOGHM · Andrés Velázquez'), findsOneWidget, reason: 'la negociación, antes de la tienda');
    expect(find.text('N° 125830 · Transferencia Banesco El Rey + Efectivo · GHMOIL · Margaret Arias'), findsOneWidget, reason: 'con qué se pagó');
    expect(find.text('10:10'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('v_fac_501')), matching: find.text('Por cobrar')), findsOneWidget);
    expect(find.text('Abonada'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('v_fac_q')), '125831');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/facturas')).queryParameters['q'], '125831');

    await tester.tap(find.byKey(const ValueKey('v_fac_501')));
    await tester.pumpAndSettle();
    expect(pedidas.last.path, endsWith('/mi-panel/ventas/factura/501'));
    expect(find.text('Factura N° 125831'), findsOneWidget);
    expect(find.text('INVERSIONES PIO PIO CARS · GHM-1096'), findsOneWidget);
    final hoja = find.byType(BottomSheet);
    expect(find.descendant(of: hoja, matching: find.text('Crédito · Divisa')), findsOneWidget);
    expect(find.descendant(of: hoja, matching: find.text('Cómo se pagó')), findsOneWidget);
    expect(find.descendant(of: hoja, matching: find.text('Cambio devuelto · Efectivo')), findsOneWidget);
    expect(find.descendant(of: hoja, matching: find.text('−\$1,51')), findsOneWidget, reason: 'el cambio devuelto, en negativo');
    final dentro = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('MEMORIA MICROSD 256GB MICRON'), 120, scrollable: dentro);
    await tester.pumpAndSettle();
    expect(find.text('2 productos'), findsOneWidget);
    expect(find.text('MEMORIA MICROSD 256GB MICRON'), findsOneWidget);
    expect(find.text('2 und × \$17,95'), findsOneWidget);
    expect(find.text('Desc. 10 %'), findsOneWidget);
    expect(find.text('Devuelto 1'), findsOneWidget);
    // «Cómo se pagó» va antes de los productos: el segundo queda más abajo en la hoja.
    await tester.scrollUntilVisible(find.text('20 und × \$4,13'), 120, scrollable: dentro);
    await tester.pumpAndSettle();
    expect(find.text('20 und × \$4,13'), findsOneWidget, reason: '20 son 20: sin quitarle el cero al entero');
    await tester.scrollUntilVisible(find.text('\$118,49'), 200, scrollable: dentro);
    await tester.pumpAndSettle();
    expect(find.text('\$118,49'), findsOneWidget, reason: 'el total, al final de la hoja');
    expect(tester.takeException(), isNull);
  });

  testWidgets('cómo pagaron y la negociación filtran toda la pantalla, y se quitan con su ✕ o tocándolos otra vez', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas))));
    await tester.pumpAndSettle();
    final lista = find.byType(Scrollable).first;
    Map<String, String> datos() => pedidas.lastWhere((u) => u.path.endsWith('/ventas/datos')).queryParameters;

    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_pago_custom_pay_8')), 200, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.text('Cómo pagaron'), findsOneWidget);
    expect(find.text('70 % de lo cobrado · 2 pagos'), findsOneWidget);
    expect(find.text('1 factura con saldo'), findsOneWidget, reason: '«Por cobrar» cuenta facturas, no pagos');

    await tester.tap(find.byKey(const ValueKey('v_pago_custom_pay_8')));
    await tester.pumpAndSettle();
    expect(datos()['metodo'], 'custom_pay_8');
    expect(pedidas.lastWhere((u) => u.path.endsWith('/ventas/facturas')).queryParameters['metodo'], 'custom_pay_8', reason: 'las facturas, con el mismo filtro');
    expect(find.text('Pagadas con Transferencia Banesco El Rey'), findsOneWidget, reason: 'bajo el monto, con su ✕; la lista volvió arriba');
    expect(find.text('Con este filtro no se cuentan las devoluciones: no tienen método de pago ni negociación.'), findsOneWidget);
    expect(find.text('1 devolución'), findsNothing);

    // La negociación se suma al método.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_neg_credito_divisa')), 200, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.text('40,5 % de lo vendido · 1 factura'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('v_neg_credito_divisa')));
    await tester.pumpAndSettle();
    expect(datos(), containsPair('negociacion', 'credito_divisa'));
    expect(datos(), containsPair('metodo', 'custom_pay_8'));
    expect(find.byKey(const ValueKey('v_quitar_negociacion')), findsOneWidget);

    // El método se quita con su ✕; la negociación, tocándola otra vez.
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('v_quitar_metodo')), matching: find.byIcon(Icons.close_rounded)));
    await tester.pumpAndSettle();
    expect(datos().containsKey('metodo'), isFalse);
    expect(datos()['negociacion'], 'credito_divisa');
    await tester.scrollUntilVisible(find.byKey(const ValueKey('v_neg_credito_divisa')), 200, scrollable: lista);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('v_neg_credito_divisa')));
    await tester.pumpAndSettle();
    expect(datos().containsKey('negociacion'), isFalse);
    expect(find.text('1 devolución'), findsOneWidget, reason: 'sin filtros, las devoluciones vuelven');
    expect(tester.takeException(), isNull);
  });

  testWidgets('quien solo ve los totales no tiene la lista de facturas', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas(pedidas, facturas: false))));
    await tester.pumpAndSettle();
    expect(find.text('3 facturas'), findsOneWidget, reason: 'el número, sin enlace');
    expect(find.text('Ver las 3 facturas'), findsNothing);
    expect(find.text('Facturas'), findsNothing);
    expect(pedidas.where((u) => u.path.endsWith('/ventas/facturas')), isEmpty);
  });

  testWidgets('sin el permiso, el motivo del servidor y «Reintentar»', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async => respuestaJson({'message': 'Tu rol no tiene los totales de ventas.'}, 403)));
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Tu rol no tiene los totales de ventas.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });

  testWidgets('de noche, la pantalla es oscura y sin errores', (tester) async {
    telefono(tester);
    Apariencia.instancia.ponerModo('nocturno');
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: apiDeVentas([]))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, pal.fondoAgrupado);
  });
}
