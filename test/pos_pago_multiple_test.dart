import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/pos_offline.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  test('Pago múltiple (mixta): líneas BCV/Divisa, división, tramos y borrador', () async {
    final cuerpos = <Map<String, dynamic>>[];
    final api = Api(
      cliente: MockClient((r) async {
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        cuerpos.add(j);
        final lin = (j['lineas'] as List).cast<Map<String, dynamic>>();
        var bcv = 0.0;
        var div = 0.0;
        final resLineas = <Map<String, dynamic>>[];
        for (final l in lin) {
          final tot = (l['cantidad'] as num).toDouble() * 10.0;
          final mon = (l['negociacion_moneda'] as String?) == 'bcv' ? 'bcv' : 'divisa';
          if (mon == 'bcv') {
            bcv += tot;
          } else {
            div += tot;
          }
          resLineas.add({
            'variation_id': l['variation_id'],
            'nombre': 'Producto',
            'cantidad': l['cantidad'],
            'precio_lista': 10.0,
            'precio': 10.0,
            'total': tot,
            'negociacion_moneda': mon,
            'descuento': {'tipo': 'fixed', 'monto': 0},
            'dto': {'casilla': true, 'pct': 0, 'tope': 10, 'manual': false, 'excepcion': false, 'origen': 'usuario', 'propio': 0},
            'dto2': {'casilla': false, 'pct': 0, 'tope': 0},
            'opciones': const [],
            'empaques': const [],
          });
        }
        return respuestaJson({
          'success': true,
          'condicion': j['condicion'] ?? 'contado',
          'moneda': j['moneda'] ?? 'divisa',
          'tramos': j['moneda'] == 'mixta' ? {'bcv': bcv, 'divisa': div} : null,
          'descuento': {'puede': true, 'pct': 0, 'tope': 0, 'monto': 0, 'bloqueado': j['moneda'] == 'mixta' ? 'mixta' : null},
          'descuentos': {
            'visible': true,
            'modo': j['moneda'] == 'mixta' ? 'producto' : 'ninguno',
            'modos': j['moneda'] == 'mixta' ? ['ninguno', 'producto'] : ['ninguno', 'producto', 'general'],
            'automatico': {'puede': false, 'activo': false},
            'desc1': {'visible': false, 'pct': 0, 'tope': 0, 'del_dia': false},
            'especial': {'activo': false, 'marcado': false, 'ficha': 0, 'tope': 0, 'pct': 0},
            'pronto_pago': {'monto': 0, 'pct': null},
          },
          'impuesto': {'id': null, 'nombre': 'Ninguno', 'pct': 0, 'monto': 0},
          'subtotal': bcv + div,
          'total': bcv + div,
          'lineas': resLineas,
          'msg': 'Pedido mixto guardado',
        });
      }),
    );

    final e = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)
      ..ubicacion = 1
      ..cliente = {'id': 77, 'text': 'Cliente Demo'}
      ..modoDescuento = 'general'
      ..descuentoPct = 5;

    final prod = ProductoPos.desde({
      'variation_id': 700,
      'product_id': 70,
      'nombre': 'Aceite 20W50',
      'sku': 'AC-1',
      'tipo': 'single',
      'unidad': 'Und',
      'precios': [
        {'tipo': 'pd1', 'nombre': 'PD1', 'monto': 10.0},
      ],
    });
    e.lineas.add(LineaPos(prod, 4));
    e.cambiarNegociacion(moneda: 'mixta');
    expect(e.esMixta, true);
    expect(e.descuentoPct, 0);
    expect(e.modoDescuento, 'producto');

    // Dividir 4 unidades en 3 Divisa + 1 BCV
    e.dividirLinea(e.lineas.first, 1);
    expect(e.lineas.length, 2);
    expect(e.lineas[0].cantidad, 3);
    expect(e.lineas[0].negociacionMoneda, 'divisa');
    expect(e.lineas[1].cantidad, 1);
    expect(e.lineas[1].negociacionMoneda, 'bcv');

    await e.recalcular();
    expect(e.tramoDivisa, 30);
    expect(e.tramoBcv, 10);
    expect(cuerpos.last['moneda'], 'mixta');
    expect(cuerpos.last['lineas'][0]['negociacion_moneda'], 'divisa');
    expect(cuerpos.last['lineas'][1]['negociacion_moneda'], 'bcv');

    // Borrador guarda y restaura mixta + moneda de cada línea
    final borrador = e.paraBorrador();
    final restaurado = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero);
    restaurado.seguirBorrador(borrador);
    expect(restaurado.moneda, 'mixta');
    expect(restaurado.lineas.length, 2);
    expect(restaurado.lineas[0].negociacionMoneda, 'divisa');
    expect(restaurado.lineas[1].negociacionMoneda, 'bcv');

    // Estimación offline también respeta los tramos y bloquea descuento general
    final est = PosOffline.calcularCarritoEstimado(
      lineas: e.lineas,
      moneda: 'mixta',
      descuentoPct: 10,
      modoDescuento: 'general',
      desc1Pct: 10,
      taxRateId: null,
      opcionesImpuesto: const [],
      puedeDescuento: true,
    );
    expect(est['tramos'], {'bcv': 10.0, 'divisa': 30.0});
    expect((est['descuento'] as Map)['bloqueado'], 'mixta');
    expect((est['descuentos'] as Map)['modos'], ['ninguno', 'producto']);

    restaurado.dispose();
    e.dispose();
  });

  testWidgets('POS UI muestra Múltiple, totales BCV/Divisa, botones por línea y diálogo Dividir', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/pos/inicio')) {
          return respuestaJson({
            'success': true,
            'tipo': 'pedido',
            'nombre': 'Nuevo pedido',
            'ubicaciones': [
              {'id': 3, 'nombre': 'GHM Principal'},
            ],
            'ubicacion': 3,
            'cambia_ubicacion': false,
            'negociacion': {
              'visible': true,
              'condicion': 'contado',
              'moneda': 'divisa',
              'modalidades': [],
              'modalidades_credito': [],
            },
            'puede_descuento': true,
            'puede_dias': true,
            'impuesto': {'habilitado': false, 'defecto': null, 'opciones': []},
          });
        }
        if (p.endsWith('/pos/productos')) {
          return respuestaJson({
            'success': true,
            'pagina': 1,
            'hay_mas': false,
            'productos': [
              {
                'variation_id': 901,
                'product_id': 90,
                'nombre': 'Filtro Motor X',
                'sku': 'FM-90',
                'tipo': 'single',
                'unidad': 'Und',
                'precios': [
                  {'tipo': 'pd1', 'nombre': 'PD1', 'monto': 15.0},
                ],
              },
            ],
          });
        }
        if (p.endsWith('/pos/carrito')) {
          final j = jsonDecode(r.body) as Map<String, dynamic>;
          final lin = (j['lineas'] as List).cast<Map<String, dynamic>>();
          var bcv = 0.0;
          var div = 0.0;
          final out = <Map<String, dynamic>>[];
          for (final l in lin) {
            final qty = (l['cantidad'] as num).toDouble();
            final tot = qty * 15.0;
            final mon = (l['negociacion_moneda'] as String?) == 'bcv' ? 'bcv' : 'divisa';
            if (mon == 'bcv') {
              bcv += tot;
            } else {
              div += tot;
            }
            out.add({
              'variation_id': l['variation_id'],
              'nombre': 'Filtro Motor X',
              'cantidad': qty,
              'precio_lista': 15.0,
              'precio': 15.0,
              'total': tot,
              'negociacion_moneda': mon,
              'descuento': {'tipo': 'fixed', 'monto': 0},
              'dto': {'casilla': true, 'pct': 0, 'tope': 10, 'manual': false, 'excepcion': false, 'origen': 'usuario', 'propio': 0},
              'dto2': {'casilla': false, 'pct': 0, 'tope': 0},
              'opciones': const [],
              'empaques': const [],
            });
          }
          return respuestaJson({
            'success': true,
            'condicion': j['condicion'] ?? 'contado',
            'moneda': j['moneda'] ?? 'divisa',
            'tramos': j['moneda'] == 'mixta' ? {'bcv': bcv, 'divisa': div} : null,
            'descuento': {'puede': true, 'pct': 0, 'tope': 0, 'monto': 0, 'bloqueado': j['moneda'] == 'mixta' ? 'mixta' : null},
            'descuentos': {
              'visible': true,
              'modo': j['moneda'] == 'mixta' ? 'producto' : 'ninguno',
              'modos': j['moneda'] == 'mixta' ? ['ninguno', 'producto'] : ['ninguno', 'producto', 'general'],
              'automatico': {'puede': false, 'activo': false},
              'desc1': {'visible': false, 'pct': 0, 'tope': 0, 'del_dia': false},
              'especial': {'activo': false, 'marcado': false, 'ficha': 0, 'tope': 0, 'pct': 0},
              'pronto_pago': {'monto': 0, 'pct': null},
            },
            'impuesto': {'id': null, 'nombre': 'Ninguno', 'pct': 0, 'monto': 0},
            'subtotal': bcv + div,
            'total': bcv + div,
            'lineas': out,
          });
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PosSolicitudPantalla(api: api, tipo: 'pedido', espera: Duration.zero),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mixto'));
    await tester.pumpAndSettle();

    expect(find.text('BCV: \$0,00'), findsOneWidget);
    expect(find.text('Divisa: \$45,00'), findsOneWidget);
    expect(find.text('Dividir'), findsOneWidget);

    await tester.tap(find.text('Dividir'));
    await tester.pumpAndSettle();
    expect(find.text('Pasar unidades a BCV'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Dividir'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('BCV: \$15,00'),
      200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('BCV: \$15,00'), findsOneWidget);
    expect(find.text('Divisa: \$30,00'), findsOneWidget);
  });

  test('CobroEstado aísla facturas mixta y carga cupos BCV/Divisa', () {
    final e = CobroEstado(api: Api(cliente: MockClient((_) async => respuestaJson({'success': true}))), local: AlmacenEnMemoria(), miId: 1)
      ..negociacion = const {
        'divisa': ['divisa', 'transferencia', 'efectivo_bs'],
        'bcv': ['transferencia', 'efectivo_bs'],
        'mixta': ['divisa', 'transferencia', 'efectivo_bs'],
      }
      ..facturas = [
        FacturaCobro.fromJson({
          'numero': 'F-100',
          'fecha': '07/12/2026',
          'total': 100,
          'saldo': 100,
          'vence': '',
          'dias_vencida': 0,
          'ya_reportado': 0,
          'disponible': 100,
          'desc2': 0,
          'reserva_desc2': false,
          'ambigua': false,
          'moneda': 'mixta',
          'cupo_bcv': 40,
          'cupo_divisa': 60,
        }),
        FacturaCobro.fromJson({
          'numero': 'F-101',
          'fecha': '07/12/2026',
          'total': 50,
          'saldo': 50,
          'vence': '',
          'dias_vencida': 0,
          'ya_reportado': 0,
          'disponible': 50,
          'desc2': 0,
          'reserva_desc2': false,
          'ambigua': false,
          'moneda': 'divisa',
        }),
      ];

    expect(e.facturas[0].cupoBcv, 40);
    expect(e.facturas[0].cupoDivisa, 60);
    e.elegidas
      ..clear()
      ..add('F-100');
    expect(e.monedaElegida, 'mixta');
    expect(e.seCobraAparte(e.facturas[1]), true);
    e.elegidas
      ..clear()
      ..add('F-101');
    expect(e.seCobraAparte(e.facturas[0]), true);
    e.dispose();
  });
}
