import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/meta_tienda.dart';
import 'package:chat_ghm/pantallas/meta_tienda_gestion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Meta de la tienda» de Mi panel (app 0.9.31, 9 nov 2026), contra lo que devuelven `MiPanelAppController::metaTiendaInicio`
// y `MetaTiendaPanelController::datos`/`resumen`/`facturas`/`factura` (`MetasTiendaTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

List<Map<String, dynamic>> tiraJson({int hoy = 20}) => [
      for (var d = 1; d <= 30; d++)
        {
          'dia': '2026-09-${d.toString().padLeft(2, '0')}',
          'd': d,
          'sem': const ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'][(d) % 7],
          'neto': d < hoy ? (d == 19 ? 900.0 : 400.0) : (d == hoy ? 120.0 : 0),
          'facturas': d <= hoy ? 20 : 0,
          'hoy': d == hoy,
          'futuro': d > hoy,
          'cumplio': d == 19,
        },
    ];

/// El ranking de las tiendas del mes (18 nov 2026), como `MetaTienda::ranking`: ocho tiendas y la propia en el 7.º puesto.
Map<String, dynamic> rankingJson({String estado = 'en_curso', int filas = 8, int tuyaEn = 7}) => {
      'estado': estado,
      'esperado': estado == 'en_curso' ? 66 : null,
      'filas': [
        for (var i = 1; i <= filas; i++)
          {
            'posicion': i,
            'id': 100 + i,
            'nombre': i == tuyaEn ? 'KIN-KIN MOTORS C.A.' : 'TIENDA $i',
            'pct': i == 1 ? 104.2 : 90.0 - i * 9.3,
            'llego': i == 1,
            'ritmo_pct': i == 1 ? 156.3 : (i == 8 ? 0.4 : 96.1 - i),
            'tuya': i == tuyaEn,
          },
      ],
    };

Map<String, dynamic> datosJson({bool conMeta = true, bool lograda = false, int tiendas = 2, Map<String, dynamic>? ranking}) => {
      'ranking': ranking,
      'mes': '2026-09',
      'titulo': 'septiembre 2026',
      'nombre_mes': 'septiembre',
      'hoy': '2026-09-20',
      'anterior': '2026-08',
      'siguiente': null,
      'tiendas': [
        {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.', 'meta': 20000, 'neto': 14984.4, 'pct': 74.9},
        if (tiendas > 1) {'id': 4, 'nombre': 'EL REY AUTO MOTORS', 'meta': 14000, 'neto': 14513, 'pct': 103.7},
      ],
      'tienda': {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.'},
      'tablero': !conMeta
          ? null
          : {
              'estado': 'en_curso',
              'meta': 20000,
              'pct': lograda ? 104.2 : 74.9,
              'falta': lograda ? 0 : 5015.6,
              'superado': lograda ? 840 : 0,
              'llego': lograda,
              'dias': {'mes': 30, 'hoy': 20, 'quedan': 11},
              'por_dia': lograda ? 0 : 455.96,
              'ritmo_meta': 666.67,
              'proyeccion': {'monto': 19817.45, 'llega': false, 'diferencia': -182.55, 'ritmo': 483.31},
              'vendido': 15008.04,
              'devuelto': 23.64,
              'neto': lograda ? 20840 : 14984.4,
              'facturas': 678,
              'ticket': 22.14,
              'hoy': {'fecha': '2026-09-20', 'neto': 120, 'facturas': 3},
              'productos': null,
              'recomendados': lograda
                  ? null
                  : {
                      'dias': 90,
                      'cubre': 3395.67,
                      'lista': [
                        {'producto_id': 1305, 'nombre': 'ACEITE 20w50 TAMBOR MOGULLF (920ml)', 'imagen': null, 'precio': 5, 'existencia': 90, 'vendidos': 730, 'vender': 90, 'aporte': 450},
                        {'producto_id': 1240, 'nombre': 'PAILA 20W50 MINERAL DROP OIL 20LT', 'imagen': null, 'precio': 55, 'existencia': 10, 'vendidos': 41, 'vender': 10, 'aporte': 550},
                      ],
                    },
              'cmcx': {
                'CM': {'unidades': 260, 'monto': 2333.73},
                'CX': {'unidades': 7, 'monto': 31},
              },
              'top': [
                {'producto_id': 1240, 'nombre': 'PAILA 20W50 MINERAL DROP OIL 20LT', 'imagen': null, 'unidades': 23, 'monto': 1265, 'precio': 55, 'faltan': 92},
              ],
              'top_de': 'mes',
              'tira': tiraJson(),
              'comparacion': {'texto': 'En agosto a esta altura', 'neto': 11597.8, 'pct': 29.2},
            },
    };

Map<String, dynamic> facturasJson(String dia) => {
      'pagina': 1,
      'por_pagina': 40,
      'total': 1,
      'suma': 7.59,
      'parcial': false,
      'facturas': [
        {'id': 501, 'numero': '118880', 'fecha': '$dia 16:51:00', 'cliente': 'SAMUEL', 'tienda': 'KIN-KIN', 'vendedor': '', 'total': 7.59, 'estado': 'paid', 'pagos': 'Tarjeta', 'negociacion': ''},
      ],
    };

Api apiDeMeta(List<Uri> pedidas, {bool conMeta = true, bool lograda = false, bool fallaOtraTienda = false, Map<String, dynamic>? ranking}) =>
    Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      final p = r.url.path;
      if (fallaOtraTienda && p.endsWith('/mi-panel/meta-tienda/datos') && r.url.queryParameters['ubicacion'] == '4') {
        return respuestaJson({'ok': false, 'msg': 'El servidor dio un error.'}, 500);
      }
      if (p.endsWith('/mi-panel/meta-tienda/inicio')) {
        return respuestaJson({'ok': true, 'hoy': '2026-09-20', 'mes': '2026-09', 'facturas': true, 'parcial': false, 'gestionar': false});
      }
      if (p.endsWith('/mi-panel/meta-tienda/datos')) return respuestaJson(datosJson(conMeta: conMeta, lograda: lograda, ranking: ranking));
      if (p.endsWith('/mi-panel/meta-tienda/resumen')) {
        return respuestaJson({'tiendas': 1, 'nombre': 'KIN-KIN', 'meta': 20000, 'neto': 14984.4, 'pct': 74.9, 'falta': 5015.6, 'lograron': 0, 'quedan': 11, 'dias_mes': 30, 'hoy': 20});
      }
      if (p.endsWith('/mi-panel/meta-tienda/facturas')) return respuestaJson(facturasJson(r.url.queryParameters['dia'] ?? ''));
      if (p.contains('/mi-panel/meta-tienda/factura/')) {
        return respuestaJson({'id': 501, 'numero': '118880', 'fecha': '2026-09-20 16:51:00', 'cliente': 'SAMUEL', 'total': 7.59, 'subtotal': 7.59, 'lineas': [], 'pagos': []});
      }
      return respuestaJson({'ok': false, 'msg': 'no'}, 404);
    }));

void main() {
  test('Mi panel enciende «Meta de la tienda» cuando el servidor lo dice, como franja o como botón', () {
    expect(MiPanel.fromJson({'datos': {'secciones': {'meta_tienda': true}}}).ve('meta_tienda'), isTrue);
    expect(MiPanel.fromJson({'datos': {'secciones': {'meta_tienda': true}}, 'meta_tienda_franja': true}).metaTiendaFranja, isTrue);
    expect(MiPanel.fromJson({'datos': {'secciones': {'meta_tienda': true}}}).metaTiendaFranja, isFalse, reason: 'un servidor de antes: el botón');
    expect(MiPanel.fromJson({'datos': {'secciones': {}}}).ve('meta_tienda'), isFalse);
  });

  test('el día que se abre: el pedido si ya pasó, si no hoy, y en un mes cerrado el último con ventas', () {
    final tira = tiraJson();
    expect(metaDiaInicial(tira, '2026-09-05'), '2026-09-05');
    expect(metaDiaInicial(tira, '2026-09-25'), '2026-09-20', reason: 'un día que no ha llegado no se abre');
    expect(metaDiaInicial(tira, ''), '2026-09-20');
    final cerrado = [
      for (final x in tiraJson(hoy: 99)) {...x, 'hoy': false, 'futuro': false, 'facturas': x['d'] == 30 ? 0 : 5},
    ];
    expect(metaDiaInicial(cerrado, ''), '2026-09-29', reason: 'el 30 no tuvo ventas');
    expect(metaDiaInicial([for (final x in tiraJson(hoy: 0)) x], ''), '', reason: 'un mes que no empieza no abre ninguno');
  });

  test('los textos de la fecha y el monto', () {
    expect(metaDiaLargo('2026-09-19'), 'Sábado 19 de septiembre');
    expect(metaNombreMes('2026-11'), 'noviembre 2026');
    expect(metaUsd0(5015.6), '\$5.016');
    expect(metaUsd0(-182.55), '−\$183');
    expect(metaFaltaTxt(0.4), '\$0,40', reason: '«\$0» diría que ya se llegó');
    expect(metaFaltaTxt(5015.6), '\$5.016');
    expect(metaPct(-0.2), '0', reason: 'con más devoluciones que ventas, 0 %, no «1 %»');
    expect(metaPct(99.9), '99');
  });

  testWidgets('la franja de la tienda dice el %, lo que falta y los días que quedan', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    var abierto = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Padding(padding: const EdgeInsets.all(12), child: FranjaMetaTiendaPanel(api: apiDeMeta(pedidas), alTocar: () => abierto = true)))));
    expect(find.text('La meta del mes'), findsOneWidget, reason: 'mientras llega, sin número');
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/mi-panel/meta-tienda/resumen'));
    expect(find.text('74 %'), findsOneWidget);
    expect(find.text('Faltan \$5.016 · quedan 11 días'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_franja')));
    expect(abierto, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el botón de Mi panel dice el % del mes y lo que falta', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    var abierto = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 170, child: BotonMetaTiendaPanel(api: apiDeMeta(pedidas), alTocar: () => abierto = true))))));
    expect(find.text('La meta del mes'), findsOneWidget, reason: 'mientras llega, sin número');
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/mi-panel/meta-tienda/resumen'));
    expect(find.text('74 %'), findsOneWidget);
    expect(find.text('Faltan \$5.016'), findsOneWidget);
    await tester.tap(find.byType(BotonMetaTiendaPanel));
    expect(abierto, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('el tablero: el anillo, lo que falta en dólares y en productos, el ritmo, y las facturas de hoy', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta(pedidas))));
    await tester.pumpAndSettle();

    expect(pedidas.first.path, endsWith('/mi-panel/meta-tienda/inicio'));
    final datos = pedidas.firstWhere((u) => u.path.endsWith('/meta-tienda/datos'));
    expect(datos.queryParameters, {'mes': '2026-09'});
    expect(find.text('Septiembre 2026'), findsOneWidget);
    expect(find.text('Día 20 de 30'), findsOneWidget);
    expect(find.text('KIN-KIN MOTORS C.A.'), findsOneWidget);
    expect(find.text('de la meta'), findsOneWidget);
    expect(find.text('Te faltan \$5.016'), findsOneWidget);
    expect(find.text('Quedan 11 días, hoy incluido'), findsOneWidget);
    expect(find.text('Productos que faltan'), findsNothing, reason: 'se quitó (10 nov 2026)');
    expect(find.text('\$456'), findsOneWidget, reason: 'por día');
    expect(find.text('Productos CM vendidos'), findsOneWidget);
    expect(find.text('\$2.333,73'), findsOneWidget);
    expect(find.text('260 vendidos este mes'), findsOneWidget);
    expect(find.text('Productos CX vendidos'), findsOneWidget);
    expect(find.text('\$31,00'), findsOneWidget);
    expect(find.text('7 vendidos este mes'), findsOneWidget);
    expect(find.text('Faltarían \$183'), findsOneWidget);
    expect(find.text('+29,2 %'), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_este_mes')), findsNothing, reason: 'ya es este mes');

    // Los recomendados, debajo de la meta: cuántos vender de cada uno, y lo que suman contra lo que falta.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_rec_pie')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Te recomendamos vender'), findsOneWidget);
    expect(find.text('a \$5,00 · tienes 90'), findsOneWidget);
    expect(find.text('+\$550'), findsOneWidget);
    expect(find.textContaining('Vendiendo esto suman \$3.396 de los \$5.016 que faltan'), findsOneWidget);

    // Las facturas del día abierto (hoy), con su tienda y su día.
    final fac = pedidas.firstWhere((u) => u.path.endsWith('/meta-tienda/facturas'));
    expect(fac.queryParameters['ubicacion'], '3');
    expect(fac.queryParameters['dia'], '2026-09-20');
    await tester.scrollUntilVisible(find.text('SAMUEL'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Hoy'), findsWidgets);

    // Otro día de la tira (el de ayer, al lado de hoy) pide sus facturas.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_dia_2026-09-19')), -200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_dia_2026-09-19')));
    await tester.pumpAndSettle();
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/facturas')).last.queryParameters['dia'], '2026-09-19');
    expect(find.text('Sábado 19 de septiembre'), findsOneWidget);
    expect(find.text('Pasó la raya'), findsOneWidget);

    // Un día que no ha llegado no se abre.
    final antes = pedidas.length;
    await tester.tap(find.byKey(const ValueKey('mt_dia_2026-09-21')), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(pedidas.length, antes);
    expect(tester.takeException(), isNull);
  });

  testWidgets('una factura abre su hoja por la ruta de la meta, y con varias tiendas se elige otra', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta(pedidas))));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('SAMUEL'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('SAMUEL'));
    await tester.pumpAndSettle();
    expect(pedidas.last.path, endsWith('/mi-panel/meta-tienda/factura/501'));
    expect(find.text('Factura N° 118880'), findsOneWidget);
    Navigator.of(tester.element(find.text('Factura N° 118880'))).pop();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_tienda')), -300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_tienda')));
    await tester.pumpAndSettle();
    expect(find.text('Ver la meta de'), findsOneWidget);
    expect(find.text('103 %'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_tienda_4')));
    await tester.pumpAndSettle();
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last.queryParameters['ubicacion'], '4');
    expect(tester.takeException(), isNull);
  });

  testWidgets('si falla el cambio de tienda, todo sigue en la de antes: las facturas de un día son las suyas', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta(pedidas, fallaOtraTienda: true))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_tienda')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_tienda_4')));
    await tester.pumpAndSettle();
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last.queryParameters['ubicacion'], '4');
    await tester.pump(const Duration(seconds: 5));

    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_dia_2026-09-19')), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_dia_2026-09-19')));
    await tester.pumpAndSettle();
    final fac = pedidas.where((u) => u.path.endsWith('/meta-tienda/facturas')).last;
    expect(fac.queryParameters['ubicacion'], '3', reason: 'el tablero sigue siendo el de la tienda 3');
    expect(fac.queryParameters['dia'], '2026-09-19');
    expect(tester.takeException(), isNull);
  });

  testWidgets('lograda: el anillo en verde y lo que se pasó', (tester) async {
    telefono(tester);
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta([], lograda: true))));
    await tester.pumpAndSettle();
    expect(find.text('¡Meta lograda!'), findsWidgets);
    expect(find.text('Van \$840 por encima'), findsOneWidget);
    expect(find.text('Productos que faltan'), findsNothing);
    // Lograda no hay recomendados: lo que más se vendió, y de ESTE mes (`top_de`).
    await tester.scrollUntilVisible(find.text('En septiembre, por lo cobrado'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Lo que más se vendió'), findsOneWidget);
    expect(find.text('Te recomendamos vender'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('el ranking sale con dos o más tiendas y un mes que ya empezó; lo que dice arriba y debajo de cada barra', () {
    expect(metaRanking(datosJson()), isNull, reason: 'un servidor de antes no lo manda');
    expect(metaRanking(datosJson(ranking: rankingJson(filas: 1))), isNull, reason: 'con una sola tienda no hay ranking');
    expect(metaRanking(datosJson(ranking: rankingJson(estado: 'futuro'))), isNull, reason: 'un mes que no empieza');
    expect(metaRanking(datosJson(ranking: rankingJson(filas: 2))), isNotNull);

    final d = datosJson();
    expect(metaRankingIntro(d, rankingJson()), 'Cada tienda contra su propia meta de septiembre. La raya de cada barra es lo que toca a hoy: el 66 % del mes.');
    expect(metaRankingIntro(d, rankingJson(estado: 'cerrado')), 'Cada tienda contra su propia meta de septiembre. Así cerró el mes.');

    expect(metaRankingSub({'llego': true, 'ritmo_pct': 150}, 'en_curso'), 'Llegó a su meta');
    expect(metaRankingSub({'llego': false, 'ritmo_pct': 96.1}, 'en_curso'), 'Al ritmo que va, cierra en 96 %');
    expect(metaRankingSub({'llego': false, 'ritmo_pct': 0.4}, 'en_curso'), '', reason: 'menos de 1 % no dice nada');
    expect(metaRankingSub({'llego': false, 'ritmo_pct': null}, 'en_curso'), '');
    expect(metaRankingSub({'llego': false, 'ritmo_pct': 96.1}, 'cerrado'), '', reason: 'cerrado, a quien no llegó no se le pone nada');
  });

  testWidgets('el ranking: la copa en la cabecera y la hoja con las tiendas, la propia marcada y a la vista', (tester) async {
    telefono(tester); // 360 de ancho: solo la copa
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta([], ranking: rankingJson(filas: 14, tuyaEn: 12)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_ranking')), findsOneWidget);
    expect(find.text('Ranking'), findsNothing, reason: 'en un teléfono angosto, solo la copa');

    await tester.tap(find.byKey(const ValueKey('mt_ranking')));
    await tester.pumpAndSettle();
    expect(find.text('Ranking de tiendas'), findsOneWidget);
    expect(find.textContaining('Cada tienda contra su propia meta de septiembre.'), findsOneWidget);
    expect(find.text('Llegó a su meta'), findsOneWidget);
    expect(find.text('Al ritmo que va, cierra en 94 %'), findsOneWidget, reason: 'la del 2.º puesto');
    expect(find.text('Tu tienda'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.textContaining('\$')), findsNothing, reason: 'solo %, nunca los dólares de las otras tiendas');

    // La propia (12.º de 14, que no cabe) queda a la vista al abrir.
    final alto = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final tuya = tester.getRect(find.byKey(const ValueKey('mt_rk_112')));
    expect(tuya.bottom, lessThanOrEqualTo(alto));
    expect(tuya.top, greaterThan(tester.getRect(find.text('Ranking de tiendas')).bottom), reason: 'el título se queda arriba y la propia, debajo');
    expect(find.text('Ranking de tiendas').hitTestable(), findsOneWidget, reason: 'el título no se va al bajar');
    expect(find.byKey(const ValueKey('mt_rk_101')).hitTestable(), findsNothing, reason: 'la primera quedó arriba, fuera de la vista');
    expect(tester.takeException(), isNull);
  });

  testWidgets('en un teléfono ancho el botón dice «Ranking», y sin otras tiendas con meta no sale', (tester) async {
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta([], ranking: rankingJson(estado: 'cerrado')))));
    await tester.pumpAndSettle();
    expect(find.text('Ranking'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_ranking')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Así cerró el mes.'), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.textContaining('Al ritmo que va')), findsNothing, reason: 'cerrado, no hay ritmo');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta([], ranking: rankingJson(filas: 1)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_ranking')), findsNothing, reason: 'hoy en producción: una sola tienda con meta');
    expect(tester.takeException(), isNull);
  });

  testWidgets('sin meta este mes lo dice y lleva al mes anterior', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiDeMeta(pedidas, conMeta: false))));
    await tester.pumpAndSettle();
    expect(find.text('Sin meta en septiembre 2026'), findsOneWidget);
    expect(find.text('La meta de cada tienda la pone la oficina. Cuando la pongan, sale aquí.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_sin_ant')));
    await tester.pumpAndSettle();
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last.queryParameters['mes'], '2026-08');
    expect(tester.takeException(), isNull);
  });

  testWidgets('CM y CX muestran singular (1 vendido), cero (ninguno) y mes cerrado', (tester) async {
    telefono(tester);
    Api apiConCmcx(String estado) => Api(cliente: MockClient((r) async {
          final p = r.url.path;
          if (p.endsWith('/mi-panel/meta-tienda/inicio')) {
            return respuestaJson({'ok': true, 'hoy': '2026-09-20', 'mes': '2026-09', 'facturas': true, 'parcial': false, 'gestionar': false});
          }
          if (p.endsWith('/mi-panel/meta-tienda/datos')) {
            final d = datosJson();
            final tb = Map<String, dynamic>.from(d['tablero'] as Map);
            tb['estado'] = estado;
            tb['cmcx'] = {
              'CM': {'unidades': 1, 'monto': 12.5},
              'CX': {'unidades': 0, 'monto': 0},
            };
            d['tablero'] = tb;
            return respuestaJson(d);
          }
          if (p.endsWith('/mi-panel/meta-tienda/facturas')) return respuestaJson(facturasJson(r.url.queryParameters['dia'] ?? ''));
          return respuestaJson({'ok': false, 'msg': 'no'}, 404);
        }));

    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiConCmcx('en_curso'))));
    await tester.pumpAndSettle();
    expect(find.text('\$12,50'), findsOneWidget);
    expect(find.text('1 vendido este mes'), findsOneWidget);
    expect(find.text('\$0,00'), findsOneWidget);
    expect(find.text('ninguno este mes'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: apiConCmcx('cerrado'))));
    await tester.pumpAndSettle();
    expect(find.text('\$12,50'), findsOneWidget);
    expect(find.text('1 vendido en septiembre'), findsOneWidget);
    expect(find.text('\$0,00'), findsOneWidget);
    expect(find.text('ninguno en septiembre'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('metaLeerMonto, metaEscribirMonto y metaPayloadGuardar respetan separadores y num_uf', () {
    expect(metaLeerMonto(''), (valido: true, monto: null));
    expect(metaLeerMonto('25.000,50'), (valido: true, monto: 25000.5));
    expect(metaLeerMonto('14126.89'), (valido: true, monto: 14126.89));
    expect(metaLeerMonto('\$ 20.000'), (valido: true, monto: 20000.0));
    expect(metaLeerMonto('abc').valido, isFalse);
    expect(metaEscribirMonto(null), '');
    expect(metaEscribirMonto(20000), '20.000');
    expect(metaPayloadGuardar('2026-09', {3: 25000.5, 4: null, 5: 0}), {
      'mes': '2026-09',
      'metas[3]': '25000.50',
      'metas[4]': '',
      'metas[5]': '',
    });
  });

  testWidgets('vista Todas las tiendas y edición rápida / masiva de metas para gestores', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final posts = <Map<String, String>>[];

    Map<String, dynamic> datosTodas() {
      final base = datosJson(ranking: rankingJson(filas: 2));
      final tb = Map<String, dynamic>.from(base['tablero'] as Map);
      tb['total_tiendas'] = 2;
      tb['lograron'] = 1;
      return {
        ...base,
        'todas': true,
        'tienda': {'id': 'todas', 'nombre': 'Todas las tiendas'},
        'tablero': tb,
        'detalle_tiendas': [
          {
            'posicion': 1,
            'id': 4,
            'nombre': 'EL REY AUTO MOTORS',
            'meta': 14000,
            'meta_anterior': 13000,
            'vendido': 14513,
            'devuelto': 0,
            'neto': 14513,
            'pct': 103.7,
            'falta': 0,
            'superado': 513,
            'llego': true,
            'estado': 'en_curso',
            'por_dia': 0,
            'ritmo_meta': 466.67,
            'proyeccion': {'monto': 21000, 'llega': true, 'diferencia': 7000},
            'hoy': {'fecha': '2026-09-20', 'neto': 210, 'facturas': 5},
            'facturas': 320,
            'ticket': 45.35,
            'cmcx': {'CM': {'unidades': 40, 'monto': 500}, 'CX': {'unidades': 2, 'monto': 20}},
            'comparacion': {'texto': 'En agosto', 'neto': 12000, 'pct': 20.9},
          },
          {
            'posicion': 2,
            'id': 3,
            'nombre': 'KIN-KIN MOTORS C.A.',
            'meta': 20000,
            'meta_anterior': 18000,
            'vendido': 15008.04,
            'devuelto': 23.64,
            'neto': 14984.4,
            'pct': 74.9,
            'falta': 5015.6,
            'superado': 0,
            'llego': false,
            'estado': 'en_curso',
            'por_dia': 455.96,
            'ritmo_meta': 666.67,
            'proyeccion': {'monto': 19817.45, 'llega': false, 'diferencia': -182.55},
            'hoy': {'fecha': '2026-09-20', 'neto': 120, 'facturas': 3},
            'facturas': 678,
            'ticket': 22.14,
            'cmcx': null,
            'comparacion': {'texto': 'En agosto', 'neto': 11597.8, 'pct': 29.2},
          },
        ],
        'sin_meta': [
          {'id': 7, 'nombre': 'TIENDA NUEVA', 'meta_anterior': 9500, 'vendido': 1200, 'devuelto': 0, 'neto': 1200, 'facturas': 14},
        ],
      };
    }

    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      final p = r.url.path;
      if (p.endsWith('/mi-panel/meta-tienda/inicio')) {
        return respuestaJson({
          'ok': true,
          'hoy': '2026-09-20',
          'mes': '2026-09',
          'facturas': true,
          'parcial': false,
          'gestionar': true,
          'separadores': {'miles': '.', 'decimal': ','},
        });
      }
      if (p.endsWith('/mi-panel/meta-tienda/datos')) {
        if (r.url.queryParameters['ubicacion'] == 'todas') {
          return respuestaJson(datosTodas());
        }
        return respuestaJson(datosJson(ranking: rankingJson(filas: 2)));
      }
      if (p.endsWith('/mi-panel/meta-tienda/facturas')) return respuestaJson(facturasJson(r.url.queryParameters['dia'] ?? ''));
      if (p.endsWith('/mi-panel/meta-tienda/gestion')) {
        return respuestaJson({
          'mes': '2026-09',
          'titulo': 'septiembre 2026',
          'anterior': '2026-08',
          'nombre_anterior': 'agosto',
          'siguiente': '2026-10',
          'estado': 'en_curso',
          'dias': {'mes': 30, 'hoy': 20, 'quedan': 11},
          'filas': [
            {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.', 'activa': true, 'meta': 20000, 'meta_anterior': 18000, 'neto': 14984.4, 'facturas': 678},
            {'id': 7, 'nombre': 'TIENDA NUEVA', 'activa': true, 'meta': null, 'meta_anterior': 9500, 'neto': 1200, 'facturas': 14},
          ],
          'totales': {'meta': 20000, 'neto': 14984.4, 'con_meta': 1, 'lograron': 0, 'pct': 74.9},
        });
      }
      if (p.endsWith('/mi-panel/meta-tienda/guardar')) {
        posts.add(Uri.splitQueryString(r.body));
        return respuestaJson({'ok': true, 'msg': '1 meta guardada en septiembre 2026.'});
      }
      return respuestaJson({'ok': false, 'msg': 'no'}, 404);
    }));

    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: api)));
    await tester.pumpAndSettle();

    // Con gestionar=true sale el botón de cabecera y el botón «Cambiar» junto a la tienda.
    expect(find.byKey(const ValueKey('mt_editar')), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_edit_uno')), findsOneWidget);

    // 1. Edición rápida de una tienda.
    await tester.tap(find.byKey(const ValueKey('mt_edit_uno')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('mt_ed1_inp')), '25000');
    await tester.pump();
    expect(find.byKey(const ValueKey('mt_ed1_prev')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_ed1_guardar')));
    await tester.pumpAndSettle();
    expect(posts.last, {'mes': '2026-09', 'metas[3]': '25000.00'});

    // 2. Cambiar a «Todas las tiendas» desde el selector y verificar detalle por tienda + sin meta.
    await tester.tap(find.byKey(const ValueKey('mt_tienda')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_tienda_todas')));
    await tester.pumpAndSettle();
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last.queryParameters['ubicacion'], 'todas');
    expect(pedidas.where((u) => u.path.endsWith('/meta-tienda/facturas')).last.queryParameters['ubicacion'], 'todas');
    expect(find.text('Todas las tiendas (2)'), findsOneWidget);
    expect(find.text('Tiendas en meta'), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_sin_meta_toggle')), 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_td_card_4')), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_td_card_3')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_sin_meta_toggle')));
    await tester.pumpAndSettle();
    expect(find.text('TIENDA NUEVA'), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_poner_meta_7')), findsOneWidget);

    // 3. Edición masiva desde la cabecera: copiar mes anterior para tienda sin meta y guardar.
    await tester.tap(find.byKey(const ValueKey('mt_editar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_ed_copiar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_ed_copiar')));
    await tester.pump();
    expect(find.text('1 meta copiada'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_ed_guardar')));
    await tester.pumpAndSettle();
    expect(posts.last, {'mes': '2026-09', 'metas[7]': '9500.00'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('catálogo CM/CX, facturas por producto con línea Seleccionado y nuevo Ranking en USD', (tester) async {
    telefono(tester);

    Map<String, dynamic> datosConCatalogoYRankingUsd() {
      final base = datosJson();
      final tb = Map<String, dynamic>.from(base['tablero'] as Map);
      tb['catalogo_mes'] = {
        'mas_vendidos': [
          {
            'variation_id': 901,
            'producto_id': 1240,
            'nombre': 'PAILA 20W50 MINERAL DROP OIL 20LT',
            'imagen': null,
            'unidades': 23,
            'monto': 1265.0,
            'precio': 55.0,
            'tipo': 'CM',
          },
          {
            'variation_id': 902,
            'producto_id': 1305,
            'nombre': 'FILTRO DE ACEITE PH-8A',
            'imagen': null,
            'unidades': 40,
            'monto': 280.0,
            'precio': 7.0,
            'tipo': 'CX',
          },
        ],
        'cm': [
          {
            'variation_id': 901,
            'producto_id': 1240,
            'nombre': 'PAILA 20W50 MINERAL DROP OIL 20LT',
            'imagen': null,
            'unidades': 23,
            'monto': 1265.0,
            'precio': 55.0,
            'tipo': 'CM',
          },
        ],
        'cx': [
          {
            'variation_id': 902,
            'producto_id': 1305,
            'nombre': 'FILTRO DE ACEITE PH-8A',
            'imagen': null,
            'unidades': 40,
            'monto': 280.0,
            'precio': 7.0,
            'tipo': 'CX',
          },
        ],
        'totales': {
          'mas_vendidos': {'productos': 2, 'unidades': 63, 'monto': 1545.0},
          'cm': {'productos': 1, 'unidades': 23, 'monto': 1265.0},
          'cx': {'productos': 1, 'unidades': 40, 'monto': 280.0},
        },
      };
      return {
        ...base,
        'tablero': tb,
        'ranking': {
          'estado': 'en_curso',
          'esperado': 66,
          'totales': {
            'tiendas': 2,
            'lograron': 1,
            'neto': 29497.4,
            'meta': 34000.0,
            'pct': 86.7,
            'cm_monto': 4100.0,
            'cm_unidades': 300,
            'cx_monto': 520.0,
            'cx_unidades': 49,
          },
          'filas': [
            {
              'posicion': 1,
              'id': 4,
              'nombre': 'EL REY AUTO MOTORS',
              'pct': 103.7,
              'llego': true,
              'ritmo_pct': 155.0,
              'neto': 14513.0,
              'meta': 14000.0,
              'falta': 0.0,
              'superado': 513.0,
              'facturas': 320,
              'hoy_neto': 210.0,
              'cm_monto': 1766.27,
              'cm_unidades': 40,
              'cx_monto': 489.0,
              'cx_unidades': 42,
              'tuya': false,
            },
            {
              'posicion': 2,
              'id': 3,
              'nombre': 'KIN-KIN MOTORS C.A.',
              'pct': 74.9,
              'llego': false,
              'ritmo_pct': 99.1,
              'neto': 14984.4,
              'meta': 20000.0,
              'falta': 5015.6,
              'superado': 0.0,
              'facturas': 678,
              'hoy_neto': 120.0,
              'cm_monto': 2333.73,
              'cm_unidades': 260,
              'cx_monto': 31.0,
              'cx_unidades': 7,
              'tuya': true,
            },
          ],
        },
      };
    }

    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/mi-panel/meta-tienda/inicio')) {
        return respuestaJson({'ok': true, 'hoy': '2026-09-20', 'mes': '2026-09', 'facturas': true, 'parcial': false, 'gestionar': false});
      }
      if (p.endsWith('/mi-panel/meta-tienda/datos')) return respuestaJson(datosConCatalogoYRankingUsd());
      if (p.endsWith('/mi-panel/meta-tienda/facturas')) {
        if (r.url.queryParameters['variation_id'] == '901') {
          return respuestaJson({
            'producto': {'variation_id': 901, 'producto_id': 1240, 'nombre': 'PAILA 20W50 MINERAL DROP OIL 20LT', 'imagen': null},
            'total': 1,
            'unidades': 2,
            'monto': 110.0,
            'parcial': false,
            'facturas': [
              {
                'id': 777,
                'numero': '133999',
                'fecha': '2026-09-18 14:20:00',
                'cliente': 'TRANSPORTE MONAGAS C.A.',
                'tienda': 'KIN-KIN MOTORS C.A.',
                'vendedor': 'Miguel',
                'total': 145.0,
                'estado': 'paid',
                'pagos': 'Pago móvil',
                'negociacion': 'Contado BCV',
                'unidades_producto': 2,
                'monto_producto': 110.0,
                'precio_producto': 55.0,
                'devuelto_producto': 0,
              },
            ],
          });
        }
        return respuestaJson(facturasJson(r.url.queryParameters['dia'] ?? ''));
      }
      if (p.endsWith('/mi-panel/meta-tienda/factura/777')) {
        return respuestaJson({
          'id': 777,
          'numero': '133999',
          'fecha': '2026-09-18 14:20:00',
          'cliente': 'TRANSPORTE MONAGAS C.A.',
          'total': 145.0,
          'subtotal': 145.0,
          'pagos': [
            {'metodo': 'Pago móvil', 'monto': 145.0},
          ],
          'lineas': [
            {
              'producto': 'PAILA 20W50 MINERAL DROP OIL 20LT',
              'variante': '',
              'sku': '1240',
              'cantidad': 2,
              'unidad': 'Und',
              'precio': 55.0,
              'importe': 110.0,
              'imagen': null,
            },
            {
              'producto': 'REFRIGERANTE ROJO GALON',
              'variante': '',
              'sku': '889',
              'cantidad': 1,
              'unidad': 'Und',
              'precio': 35.0,
              'importe': 35.0,
              'imagen': null,
            },
          ],
        });
      }
      return respuestaJson({'ok': false, 'msg': 'no'}, 404);
    }));

    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: api)));
    await tester.pumpAndSettle();

    // 1. Filas CM/CX interactivas abren la hoja de catálogo filtrable.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_cifra_cm')), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_cifra_cm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_cat_buscar')), findsOneWidget);
    expect(find.text('Productos CM vendidos'), findsWidgets);
    Navigator.of(tester.element(find.byKey(const ValueKey('mt_cat_buscar')))).pop();
    await tester.pumpAndSettle();

    // 2. Pestañas del catálogo en el tablero + abrir facturas de un producto + abrir factura con línea «Seleccionado».
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_panel_catalogo')), 250, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_top_tab_mas_vendidos')), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_top_tab_cm')), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_top_tab_cx')), findsOneWidget);
    expect(find.byKey(const ValueKey('mt_top_tab_recomendados')), findsOneWidget);

    // Ordenar por unidades coloca primero el filtro de 40 unidades.
    await tester.tap(find.byKey(const ValueKey('mt_top_ord_unidades')));
    await tester.pumpAndSettle();
    expect(find.text('40'), findsWidgets);

    // Tocar un producto abre sus facturas del mes y tocar la factura resalta el producto con «Seleccionado».
    await tester.ensureVisible(find.byKey(const ValueKey('mt_prod_ver_901')));
    await tester.tap(find.byKey(const ValueKey('mt_prod_ver_901')));
    await tester.pumpAndSettle();

    expect(find.text('Facturas del producto'), findsOneWidget);
    expect(find.text('TRANSPORTE MONAGAS C.A.'), findsOneWidget);
    expect(find.textContaining('2 uds. × \$55,00'), findsOneWidget);
    expect(find.text('Fact. \$145,00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mt_pf_fac_777')));
    await tester.pumpAndSettle();

    expect(find.text('Factura N° 133999'), findsOneWidget);
    expect(find.byKey(const ValueKey('v_fac_linea_seleccionada')), findsOneWidget);
    expect(find.text('Seleccionado'), findsOneWidget);

    Navigator.of(tester.element(find.text('Factura N° 133999'))).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Facturas del producto'))).pop();
    await tester.pumpAndSettle();

    // 3. Nuevo Ranking en USD con consolidado global y orden por Vendido $, CM $ y CX $.
    await tester.tap(find.byKey(const ValueKey('mt_ranking')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mt_rk_resumen')), findsOneWidget);
    expect(find.text('1 de 2 en meta'), findsOneWidget);
    expect(find.text('Total CM'), findsOneWidget);
    expect(find.text('Total CX'), findsOneWidget);

    // Al ordenar por Vendido $, KIN-KIN ($14.984,40) pasa arriba de EL REY ($14.513,00) mostrando su puesto en % meta.
    await tester.tap(find.byKey(const ValueKey('mt_rk_ord_neto')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Puesto #2 en % meta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selector de fechas: presets rápidos, rango personalizado, flechas y drill-down de mes', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];

    Map<String, dynamic> datosPeriodo(Uri u) {
      final per = u.queryParameters['periodo'] ?? 'mes';
      if (per == 'dia') {
        final d = u.queryParameters['desde'] ?? '2026-09-20';
        return {
          'periodo': 'dia',
          'mes': '2026-09',
          'desde': d,
          'hasta': d,
          'es_mes': false,
          'es_actual': d == '2026-09-20',
          'titulo': d == '2026-09-20' ? 'hoy · 20 sep' : 'sáb 19 sep',
          'nombre_mes': 'septiembre',
          'nombre_corto': d == '2026-09-20' ? 'hoy' : 'ayer',
          'hoy': '2026-09-20',
          'anterior': null,
          'siguiente': null,
          'anterior_nav': {'periodo': 'dia', 'mes': '2026-09', 'desde': '2026-09-19', 'hasta': '2026-09-19'},
          'siguiente_nav': {'periodo': 'dia', 'mes': '2026-09', 'desde': '2026-09-21', 'hasta': '2026-09-21'},
          'tiendas': [
            {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.', 'meta': 666.67, 'neto': 120, 'pct': 18.0},
          ],
          'tienda': {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.'},
          'tablero': {
            'estado': 'en_curso',
            'meta': 666.67,
            'pct': 18.0,
            'falta': 546.67,
            'superado': 0,
            'llego': false,
            'dias': {'mes': 1, 'hoy': 1, 'quedan': 1},
            'por_dia': 546.67,
            'ritmo_meta': 666.67,
            'proyeccion': null,
            'vendido': 120.0,
            'devuelto': 0.0,
            'neto': 120.0,
            'facturas': 3,
            'ticket': 40.0,
            'hoy': {'fecha': '2026-09-20', 'neto': 120, 'facturas': 3},
            'productos': null,
            'recomendados': null,
            'cmcx': null,
            'top': [],
            'top_de': null,
            'tira_tipo': 'dia',
            'tira': [tiraJson().firstWhere((x) => x['dia'] == '2026-09-20')],
            'comparacion': {'texto': 'El domingo pasado a esta hora', 'neto': 100, 'pct': 20.0},
          },
        };
      }
      if (per == 'anio') {
        return {
          'periodo': 'anio',
          'mes': '2026-09',
          'desde': '2026-01-01',
          'hasta': '2026-12-31',
          'es_mes': false,
          'es_actual': true,
          'titulo': 'año 2026',
          'nombre_mes': 'septiembre',
          'nombre_corto': '2026',
          'hoy': '2026-09-20',
          'anterior': null,
          'siguiente': null,
          'anterior_nav': {'periodo': 'anio', 'mes': '2025-12', 'desde': '2025-01-01', 'hasta': '2025-12-31'},
          'siguiente_nav': {'periodo': 'anio', 'mes': '2027-12', 'desde': '2027-01-01', 'hasta': '2027-12-31'},
          'tiendas': [
            {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.', 'meta': 100000, 'neto': 75000, 'pct': 75.0},
          ],
          'tienda': {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.'},
          'tablero': {
            'estado': 'en_curso',
            'meta': 100000,
            'pct': 75.0,
            'falta': 25000,
            'superado': 0,
            'llego': false,
            'dias': {'mes': 365, 'hoy': 263, 'quedan': 103},
            'por_dia': 242.72,
            'ritmo_meta': 273.97,
            'proyeccion': null,
            'vendido': 75000,
            'devuelto': 0,
            'neto': 75000,
            'facturas': 1200,
            'ticket': 62.5,
            'hoy': {'fecha': '2026-09-20', 'neto': 120, 'facturas': 3},
            'productos': null,
            'recomendados': null,
            'cmcx': null,
            'top': [],
            'top_de': null,
            'tira_tipo': 'mes',
            'tira': [
              {'mes': '2026-08', 'titulo': 'agosto 2026', 'dia': '', 'd': 'ago', 'sem': '', 'neto': 18000, 'meta': 20000, 'facturas': 400, 'hoy': false, 'futuro': false, 'cumplio': false},
              {'mes': '2026-09', 'titulo': 'septiembre 2026', 'dia': '', 'd': 'sep', 'sem': '', 'neto': 14984.4, 'meta': 20000, 'facturas': 678, 'hoy': true, 'futuro': false, 'cumplio': false},
            ],
            'comparacion': null,
          },
        };
      }
      return datosJson();
    }

    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      final p = r.url.path;
      if (p.endsWith('/mi-panel/meta-tienda/inicio')) {
        return respuestaJson({'ok': true, 'hoy': '2026-09-20', 'mes': '2026-09', 'facturas': true, 'parcial': false, 'gestionar': false});
      }
      if (p.endsWith('/mi-panel/meta-tienda/datos')) return respuestaJson(datosPeriodo(r.url));
      if (p.endsWith('/mi-panel/meta-tienda/facturas')) return respuestaJson(facturasJson(r.url.queryParameters['dia'] ?? ''));
      return respuestaJson({'ok': false, 'msg': 'no'}, 404);
    }));

    await tester.pumpWidget(MaterialApp(home: MetaTiendaPantalla(api: api)));
    await tester.pumpAndSettle();

    // 1. Abrir el selector de fechas y elegir "Hoy".
    await tester.tap(find.byKey(const ValueKey('mt_selector_fecha')));
    await tester.pumpAndSettle();
    expect(find.text('Elegir fechas'), findsOneWidget);
    expect(find.text('Rango personalizado'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_fp_hoy')));
    await tester.pumpAndSettle();

    var ult = pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last;
    expect(ult.queryParameters['periodo'], 'dia');
    expect(ult.queryParameters['desde'], '2026-09-20');
    expect(ult.queryParameters['hasta'], '2026-09-20');
    expect(find.text('de \$667 de meta diaria'), findsOneWidget);
    expect(find.text('El día'), findsOneWidget);

    // 2. Navegar hacia atrás con la flecha < usando anterior_nav.
    await tester.tap(find.byKey(const ValueKey('mt_mes_ant')));
    await tester.pumpAndSettle();
    ult = pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last;
    expect(ult.queryParameters['periodo'], 'dia');
    expect(ult.queryParameters['desde'], '2026-09-19');
    expect(find.byKey(const ValueKey('mt_este_mes')), findsOneWidget);

    // 3. Elegir "Este año", ver barra mensual ("Los meses") y hacer drill-down a agosto 2026.
    await tester.tap(find.byKey(const ValueKey('mt_selector_fecha')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_fp_anio')));
    await tester.pumpAndSettle();

    ult = pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last;
    expect(ult.queryParameters['periodo'], 'anio');
    expect(find.text('de \$100.000 de meta anual'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_mes_tira_2026-08')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mt_mes_tira_2026-08')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mt_ir_mes_2026-08')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mt_ir_mes_2026-08')));
    await tester.pumpAndSettle();

    ult = pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last;
    expect(ult.queryParameters['mes'], '2026-08');
    expect(ult.queryParameters.containsKey('periodo'), isFalse);

    // 4. Aplicar rango personalizado desde la hoja.
    await tester.tap(find.byKey(const ValueKey('mt_selector_fecha')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('mt_fp_aplicar')), 300, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const ValueKey('mt_fp_aplicar')));
    await tester.pumpAndSettle();
    ult = pedidas.where((u) => u.path.endsWith('/meta-tienda/datos')).last;
    expect(ult.queryParameters['periodo'], 'rango');
    expect(tester.takeException(), isNull);
  });
}
