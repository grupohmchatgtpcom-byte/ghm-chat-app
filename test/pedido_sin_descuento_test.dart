import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Una línea del carrito del servidor (`App\PosApp\Carrito`) con su Desc.1 y su Desc.2.
Map<String, dynamic> linea({double desc1 = 0, double desc2 = 0, String? error}) => {
      'variation_id': 700,
      'cantidad': 1.0,
      'precio': 10,
      'precio_lista': 10,
      'total': 10,
      'tipo_precio': 'pd1',
      'origen': 'fila',
      'descuento': {'tipo': 'percentage', 'monto': desc1, 'discount_id': null},
      'dto': {'casilla': false, 'pct': desc1},
      'dto2': {'casilla': false, 'pct': desc2, 'tope': 0},
      'opciones': [],
      'empaques': [],
      if (error != null) 'error': error,
    };

Map<String, dynamic> carrito({List<Map<String, dynamic>>? lineas, double factura = 0}) => {
      'success': true,
      'lineas': lineas ?? [linea()],
      'errores': [],
      'descuento': {'puede': true, 'pedido': factura, 'pct': factura, 'tope': 40, 'monto': 10 * factura / 100},
      'negociacion_pct': 40,
      'subtotal': 10,
      'total': 10 * (1 - factura / 100),
    };

/// El servidor de mentira del pedido: el catálogo, un cliente, el carrito SIN descuento y guardar.
Api servidor(List<http.Request> guardados, {String tipo = 'pedido'}) => Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': tipo,
          'nombre': tipo == 'pedido' ? 'Nuevo pedido' : 'Nueva cotización',
          'ubicaciones': [
            {'id': 19, 'nombre': 'GHMOIL'},
          ],
          'ubicacion': 19,
          'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa'},
          'puede_descuento': true,
          'puede_dias': false,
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
      if (p.endsWith('/pos/carrito')) return respuestaJson(carrito());
      guardados.add(r);
      return respuestaJson({'success': true, 'msg': tipo == 'pedido' ? 'Pedido registrado correctamente.' : 'Cotización guardada.'});
    }));

/// Abre la pantalla, añade el producto, elige el cliente y va a «Revisar y enviar».
Future<void> armar(WidgetTester tester, Api api, String tipo) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: tipo, conv: 40, espera: Duration.zero)),
          ),
          child: const Text('abrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Añadir'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Elegir el cliente'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('ZZ Bodega (GHM-1)'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Revisar y enviar'));
  await tester.pumpAndSettle();
}

/// «Pedido sin descuento» (29 oct 2026, Marcos): el mismo aviso que la web (6a7a899c) al crear un pedido que no lleva
/// ningún descuento.
void main() {
  test('cuenta como sin descuento solo si no hay Desc.1 ni Desc.2 en las líneas ni descuento en la factura', () {
    final e = PosEstado(api: Api(), tipo: 'pedido');
    expect(e.sinDescuento, isFalse, reason: 'sin carrito no se sabe: no estorba');
    e.carrito = carrito();
    expect(e.sinDescuento, isTrue);
    e.carrito = carrito(lineas: [linea(), linea(desc1: 5)]);
    expect(e.sinDescuento, isFalse, reason: 'una línea con Desc.1 (el de la marca cae ahí)');
    e.carrito = carrito(lineas: [linea(desc2: 3)]);
    expect(e.sinDescuento, isFalse, reason: 'Desc.2');
    e.carrito = carrito(factura: 10);
    expect(e.sinDescuento, isFalse, reason: 'el de la factura');
    e.carrito = carrito(lineas: [linea(), linea(desc1: 5, error: 'Ese producto no se puede pedir.')]);
    expect(e.sinDescuento, isTrue, reason: 'una línea que no se guarda no cuenta');
    e.dispose();
  });

  testWidgets('«Corregir» vuelve al pedido sin enviarlo; «Hacer pedido» lo envía igual', (tester) async {
    final guardados = <http.Request>[];
    await armar(tester, servidor(guardados), 'pedido');

    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido sin descuento'), findsOneWidget);
    expect(
      find.text('Está haciendo su pedido sin descuento aplicado. Los descuentos escritos en la observación ya no serán procesados. ¡Atentos!'),
      findsOneWidget,
    );
    await tester.tap(find.text('Corregir'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido sin descuento'), findsNothing);
    expect(guardados, isEmpty, reason: 'no se envió');
    expect(find.text('Agendar pedido'), findsOneWidget, reason: 'sigue en el pedido');

    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hacer pedido'));
    await tester.pumpAndSettle();
    expect(guardados, hasLength(1));
    expect((jsonDecode(guardados.single.body) as Map<String, dynamic>)['tipo'], 'pedido');
    expect(find.text('abrir'), findsOneWidget, reason: 'enviado, vuelve');
  });

  testWidgets('la cotización no avisa: no es un pedido', (tester) async {
    final guardados = <http.Request>[];
    await armar(tester, servidor(guardados, tipo: 'cotizacion'), 'cotizacion');
    await tester.tap(find.text('Guardar cotización'));
    await tester.pumpAndSettle();
    expect(find.text('Pedido sin descuento'), findsNothing);
    expect(guardados, hasLength(1));
  });
}
