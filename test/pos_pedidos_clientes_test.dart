import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _inicioVenta() => {
      'success': true,
      'nombre': 'POS (vender)',
      'ubicacion': 3,
      'cambia_ubicacion': false,
      'ubicaciones': [
        {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.'},
      ],
      'caja': {'abierta': true},
      'cliente_generico': {'id': 1, 'text': 'Cliente Genérico', 'name': 'Cliente Genérico'},
      'negociacion': {'condicion': 'contado', 'moneda': 'bcv'},
      'impuesto': {'habilitado': false, 'defecto': 0, 'opciones': []},
      'filtros': {},
    };

void main() {
  testWidgets('POS de tienda muestra botón Pedidos de clientes con badge, permite montar y rechazar', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var marcoMontado = false;
    String? motivoRechazo;
    var carritoPedido = false;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/pos/inicio')) {
          return respuestaJson(_inicioVenta());
        }
        if (p.endsWith('/pos/productos')) {
          return respuestaJson({'productos': [], 'hay_mas': false});
        }
        if (p.endsWith('/pos/carrito')) {
          carritoPedido = true;
          return respuestaJson({
            'success': true,
            'total': 50.0,
            'subtotal': 50.0,
            'lineas': [
              {'variation_id': 701, 'cantidad': 2, 'precio': 25.0, 'total': 50.0},
            ],
            'descuentos': {},
          });
        }
        if (p.endsWith('/pos/pedidos-clientes') && r.url.queryParameters['solo_conteo'] == '1') {
          expect(r.url.queryParameters['location_id'], '3');
          expect(r.url.queryParameters['desde_pos'], '1');
          return respuestaJson({'ok': true, 'pendientes': 2});
        }
        if (p.endsWith('/pos/pedidos-clientes')) {
          return respuestaJson({
            'ok': true,
            'pendientes': marcoMontado ? 1 : 2,
            'conteos': {'enviado': marcoMontado ? 1 : 2, 'atendido': marcoMontado ? 1 : 0, 'rechazado': 0},
            'pedidos': [
              {
                'id': 10,
                'codigo': 'PED-0010',
                'location_id': 3,
                'tienda': 'KIN-KIN MOTORS C.A.',
                'cliente_nombre': 'Pedro Pérez',
                'cliente_cedula': 'V-12.345.678',
                'vehiculo': 'Toyota Corolla 2018',
                'nota': 'Retira a las 3pm',
                'estado': 'enviado',
                'estado_texto': 'Pendiente',
                'total_items': 1,
                'total_unidades': 2,
                'total_monto': 50.0,
                'total_fmt': '\$ 50,00',
                'total_bs_fmt': 'Bs 46.500,00',
                'fecha': '08/12/2026 02:10 pm',
                'items': [
                  {
                    'variation_id': 701,
                    'product_id': 70,
                    'sku': 'AC-530',
                    'nombre': 'Aceite Sintético 5W30',
                    'marca': 'VOLTEX',
                    'foto': null,
                    'cantidad': 2,
                    'precio_unitario': 25.0,
                    'subtotal': 50.0,
                    'subtotal_fmt': '\$ 50,00',
                    'subtotal_bs_fmt': 'Bs 46.500,00',
                  },
                ],
              },
              {
                'id': 11,
                'codigo': 'PED-0011',
                'location_id': 3,
                'tienda': 'KIN-KIN MOTORS C.A.',
                'cliente_nombre': 'Ana Rojas',
                'cliente_cedula': 'V-19.000.111',
                'estado': 'enviado',
                'estado_texto': 'Pendiente',
                'total_items': 1,
                'total_unidades': 1,
                'total_monto': 15.0,
                'total_fmt': '\$ 15,00',
                'fecha': '08/12/2026 02:20 pm',
                'items': [
                  {
                    'variation_id': 702,
                    'product_id': 71,
                    'sku': 'FL-10',
                    'nombre': 'Filtro de aceite',
                    'cantidad': 1,
                    'subtotal_fmt': '\$ 15,00',
                  },
                ],
              },
            ],
          });
        }
        if (p.endsWith('/pos/pedidos-clientes/10/montar-datos')) {
          expect(r.url.queryParameters['location_id'], '3');
          return respuestaJson({
            'ok': true,
            'datos': {
              'location_id': 3,
              'cliente': {'id': 55, 'text': 'Pedro Pérez (V12345678)', 'name': 'Pedro Pérez', 'tax_number': 'V12345678'},
              'items': [
                {
                  'variation_id': 701,
                  'product_id': 70,
                  'cantidad': 2,
                  'nombre': 'Aceite Sintético 5W30',
                  'sku': 'AC-530',
                  'producto': {
                    'variation_id': 701,
                    'product_id': 70,
                    'nombre': 'Aceite Sintético 5W30',
                    'sku': 'AC-530',
                    'tipo': 'single',
                    'imagen': null,
                    'combo': false,
                  },
                },
              ],
            },
          });
        }
        if (p.endsWith('/pos/pedidos-clientes/10/marcar-montado')) {
          marcoMontado = true;
          return respuestaJson({'ok': true, 'pendientes': 1});
        }
        if (p.endsWith('/pos/pedidos-clientes/11/rechazar')) {
          motivoRechazo = r.bodyFields['motivo'];
          return respuestaJson({'ok': true, 'pendientes': 0});
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'venta')));
    await tester.pumpAndSettle();

    // Botón Pedidos visible en el POS de tienda con insignia "2"
    expect(find.byKey(const ValueKey('pos_btn_pedidos_clientes')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);

    // Abrir hoja de Pedidos de clientes
    await tester.tap(find.byKey(const ValueKey('pos_btn_pedidos_clientes')));
    await tester.pumpAndSettle();

    expect(find.text('Pedidos de clientes (Revisión gratis)'), findsOneWidget);
    expect(find.text('PED-0010'), findsOneWidget);
    expect(find.text('Pedro Pérez'), findsOneWidget);
    expect(find.text('C.I. V-12.345.678'), findsOneWidget);
    expect(find.text('Aceite Sintético 5W30'), findsOneWidget);

    // Rechazar PED-0011 con motivo
    final listaScroll = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).last;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('pos_pc_rechazar_11')), 200, scrollable: listaScroll);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pos_pc_rechazar_11')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pos_pc_motivo_rechazo')), 'Sin existencia');
    await tester.tap(find.text('Rechazar pedido'));
    await tester.pumpAndSettle();
    expect(motivoRechazo, 'Sin existencia');

    // Montar PED-0010 en el POS
    await tester.scrollUntilVisible(find.byKey(const ValueKey('pos_pc_montar_10')), -200, scrollable: listaScroll);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pos_pc_montar_10')));
    await tester.pumpAndSettle();

    expect(marcoMontado, true);
    expect(carritoPedido, true);
    expect(find.textContaining('Pedido PED-0010 montado en el POS'), findsOneWidget);
    expect(find.textContaining('Pedro Pérez'), findsOneWidget);
  });
}
