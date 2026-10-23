import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  testWidgets('la Solicitud de POP: el catálogo con su costo, el cliente y enviar sin mandar ningún precio', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      final p = r.url.path;
      if (p.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': 'pop',
          'nombre': 'Solicitud de POP',
          'ubicaciones': [
            {'id': 3, 'nombre': 'GHM Maturín'},
          ],
          'ubicacion': 3,
          'cambia_ubicacion': false,
          'parametro': 'pedido_pop',
        });
      }
      if (p.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'pagina': 1,
          'hay_mas': false,
          'productos': [
            {
              'variation_id': 501,
              'product_id': 50,
              'nombre': 'Afiche GHM',
              'sku': 'POP-1',
              'tipo': 'single',
              'imagen': null,
              'maneja_stock': false,
              'stock': null,
              'stock_texto': null,
              'unidad': 'Und',
              'precios': [],
              'combo': false,
              'costo': 12.5,
              'material': 'pop',
            },
          ],
        });
      }
      // La búsqueda de clientes del POS contesta una lista suelta.
      if (p.endsWith('/pos/clientes')) {
        return respuestaJson([
          {'id': 77, 'text': 'ZZ Bodega (GHM-1)', 'mobile': '04141234567'},
        ]);
      }
      return respuestaJson({'success': true, 'msg': 'Pedido registrado correctamente.'});
    }));
    String? devuelto;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => devuelto = await abrirSolicitudMaterial(context, api: api, tipo: 'pop', conv: 40),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Solicitud de POP'), findsOneWidget);
    expect(find.text('Afiche GHM'), findsOneWidget);
    expect(find.text('Costo \$12,50'), findsOneWidget, reason: 'el costo interno, que es el PD1');
    final catalogo = pedidos.firstWhere((r) => r.url.path.endsWith('/pos/productos')).url.queryParameters;
    expect(catalogo['formato'], 'json');
    expect(catalogo['pedido_pop'], '1', reason: 'solo sus productos');
    expect(catalogo['location_id'], '3');

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pumpAndSettle();
    expect(find.text('1 producto · 2 uds'), findsOneWidget);
    expect(find.text('Costo interno \$25,00'), findsOneWidget);

    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Para la vitrina');
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();

    final envio = pedidos.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/pos/guardar'));
    final cuerpo = jsonDecode(envio.body) as Map<String, dynamic>;
    expect(cuerpo['tipo'], 'pop');
    expect(cuerpo['location_id'], 3);
    expect(cuerpo['contact_id'], 77);
    expect(cuerpo['conv'], 40);
    expect(cuerpo['nota'], 'Para la vitrina');
    expect(cuerpo['lineas'], [
      {'variation_id': 501, 'cantidad': 2.0},
    ]);
    expect(envio.body.contains('price'), isFalse, reason: 'el teléfono nunca manda un precio');
    expect(devuelto, 'Pedido registrado correctamente.');
  });

  testWidgets('sin cliente no se envía', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'nombre': 'Solicitud de comodato',
          'ubicaciones': [
            {'id': 3, 'nombre': 'GHM Maturín'},
          ],
          'ubicacion': 3,
          'parametro': 'pedido_comodato',
        });
      }
      return respuestaJson({
        'success': true,
        'productos': [
          {'variation_id': 9, 'nombre': 'Exhibidor', 'sku': 'C-1', 'costo': 80, 'material': 'comodato'},
        ],
      });
    }));
    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'comodato')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();
    expect(find.text('Elige el cliente.'), findsOneWidget);
  });
}
