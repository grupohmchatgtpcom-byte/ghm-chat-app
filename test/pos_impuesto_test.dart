import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  void pantallaAlta(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('POS pedido permite elegir Impuesto del pedido (+), recalcula total y lo guarda', (tester) async {
    pantallaAlta(tester);
    final carritos = <Map<String, dynamic>>[];
    http.Request? guardado;

    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': 'pedido',
          'nombre': 'Nuevo pedido',
          'ubicaciones': [
            {'id': 19, 'nombre': 'EL PUNTO MOTORS'},
          ],
          'ubicacion': 19,
          'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa'},
          'puede_descuento': true,
          'puede_dias': false,
          'impuesto': {
            'habilitado': true,
            'defecto': null,
            'opciones': [
              {'id': 1, 'nombre': 'I.V.A. 16%', 'pct': 16},
              {'id': 2, 'nombre': 'IMPUESTO PARA AGENTES DE RETENCION', 'pct': 4},
            ],
          },
        });
      }
      if (p.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {
              'variation_id': 700,
              'nombre': 'Aceite 20W50',
              'sku': 'A-1',
              'tipo': 'single',
              'precios': [
                {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 10},
              ],
            },
          ],
        });
      }
      if (p.endsWith('/pos/clientes')) {
        return respuestaJson([
          {'id': 77, 'text': 'ZZ Bodega (GHM-1)'},
        ]);
      }
      if (p.endsWith('/pos/carrito')) {
        final b = jsonDecode(r.body) as Map<String, dynamic>;
        carritos.add(b);
        final l = (b['lineas'] as List).first as Map<String, dynamic>;
        final cant = (l['cantidad'] as num).toDouble();
        final subtotal = 10.0 * cant;
        final taxId = b['tax_rate_id'] as int?;
        final taxPct = taxId == 1 ? 16.0 : (taxId == 2 ? 4.0 : 0.0);
        final taxNombre = taxId == 1 ? 'I.V.A. 16%' : (taxId == 2 ? 'IMPUESTO PARA AGENTES DE RETENCION' : null);
        final taxMonto = ((subtotal * taxPct / 100) * 100).round() / 100;
        return respuestaJson({
          'success': true,
          'lineas': [
            {
              'variation_id': 700,
              'cantidad': cant,
              'precio': 10.0,
              'precio_lista': 10.0,
              'total': subtotal,
              'tipo_precio': 'pd1',
              'origen': 'fila',
              'opciones': [],
              'empaques': [],
            },
          ],
          'errores': [],
          'descuento': {'puede': true, 'pedido': 0, 'pct': 0, 'tope': 40, 'monto': 0},
          'impuesto': {'id': taxId, 'nombre': taxNombre, 'pct': taxPct, 'monto': taxMonto},
          'subtotal': subtotal,
          'total': subtotal + taxMonto,
        });
      }
      guardado = r;
      return respuestaJson({'success': true, 'msg': 'Pedido registrado correctamente.'});
    }));

    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'pedido', espera: Duration.zero)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    // Arranca en Ninguno ($0,00)
    expect(find.text('Impuesto del pedido (+)'), findsOneWidget);
    expect(find.text('Ninguno'), findsOneWidget);
    expect(carritos.last['tax_rate_id'], isNull);

    // Abrir selector y elegir I.V.A. 16%
    await tester.tap(find.byKey(const ValueKey('pos_impuesto_selector')));
    await tester.pumpAndSettle();
    expect(find.text('IMPUESTO PARA AGENTES DE RETENCION'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pos_impuesto_opcion_1')));
    await tester.pumpAndSettle();

    expect(carritos.last['tax_rate_id'], 1);
    expect(find.text('I.V.A. 16%'), findsOneWidget);
    expect(find.text('+\$1,60'), findsOneWidget);
    expect(find.text('\$11,60'), findsOneWidget);

    // Guardar el pedido y verificar que manda tax_rate_id = 1
    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();
    // Sale aviso "Pedido sin descuento" -> tocar "Hacer pedido"
    if (find.text('Hacer pedido').evaluate().isNotEmpty) {
      await tester.tap(find.text('Hacer pedido'));
      await tester.pumpAndSettle();
    }

    final cuerpo = jsonDecode(guardado!.body) as Map<String, dynamic>;
    expect(cuerpo['tax_rate_id'], 1);
  });

  test('PosEstado guarda y restaura tax_rate_id en el borrador y al facturar un pedido lo hereda', () async {
    final carritos = <Map<String, dynamic>>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': 'venta',
          'nombre': 'Facturar 2026/0099',
          'ubicaciones': [
            {'id': 3, 'nombre': 'GHM Maturín'},
          ],
          'ubicacion': 3,
          'cambia_ubicacion': false,
          'caja': {'abierta': true, 'ubicacion': 3},
          'impuesto': {
            'habilitado': true,
            'defecto': null,
            'opciones': [
              {'id': 1, 'nombre': 'I.V.A. 16%', 'pct': 16},
            ],
          },
          'pedido': {
            'id': 99,
            'folio': '2026/0099',
            'bloqueado': true,
            'cliente': {'id': 55, 'text': 'Ferretería (GHM-55)'},
            'condicion': 'contado',
            'moneda': 'divisa',
            'dias': 0,
            'descuento_pct': 0,
            'tax_rate_id': 1,
            'puede_credito': true,
            'lineas': [
              {
                'so_line_id': 501,
                'variation_id': 700,
                'cantidad': 2,
                'pendiente': 2,
                'producto': {'variation_id': 700, 'product_id': 70, 'nombre': 'Aceite', 'sku': 'A-1'},
              },
            ],
          },
        });
      }
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      carritos.add(b);
      return respuestaJson({'success': true, 'lineas': [], 'total': 23.2});
    }));

    // 1. Borrador conserva tax_rate_id
    final e1 = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 55}
      ..cambiarImpuesto(2);
    final b = e1.paraBorrador();
    expect(b['tax_rate_id'], 2);

    final e2 = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)..seguirBorrador(b);
    expect(e2.taxRateId, 2);
    e1.dispose();
    e2.dispose();

    // 2. FacturarPedido hereda tax_rate_id = 1 del pedido y permite quitarlo (null)
    final ef = PosEstado(api: api, tipo: 'venta', pedidoId: 99, espera: Duration.zero);
    await ef.cargar();
    expect(ef.taxRateId, 1);
    await ef.recalcular();
    expect(carritos.last['tax_rate_id'], 1);

    ef.cambiarImpuesto(null);
    await ef.recalcular();
    expect(carritos.last.containsKey('tax_rate_id'), isTrue);
    expect(carritos.last['tax_rate_id'], isNull);
    ef.dispose();
  });
}
