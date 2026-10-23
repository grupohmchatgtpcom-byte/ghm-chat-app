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
  test('la cotización pide el carrito y guarda con su tipo (el permiso es el de cotizar)', () async {
    final cuerpos = <String, Map<String, dynamic>>{};
    final api = Api(cliente: MockClient((r) async {
      cuerpos[r.url.path.split('/').last] = jsonDecode(r.body) as Map<String, dynamic>;
      return respuestaJson({'success': true, 'lineas': [], 'total': 6, 'msg': 'Cotización guardada'});
    }));
    final e = PosEstado(api: api, tipo: 'cotizacion', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 77};
    e.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite'}), 3));
    await e.recalcular();
    expect(cuerpos['carrito']?['tipo'], 'cotizacion');
    expect(await e.guardar(), 'Cotización guardada');
    expect(cuerpos['guardar']?['tipo'], 'cotizacion');
    expect(cuerpos['guardar']?['lineas'], [
      {'variation_id': 700, 'cantidad': 3.0},
    ]);
    e.dispose();
  });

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
      {'variation_id': 501, 'cantidad': 2.0, 'editada': true},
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

  testWidgets('el pedido enseña lo que calcula el servidor y manda solo lo que eligió el vendedor', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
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
                {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 2},
                {'tipo': 'pm1', 'nombre': 'MAYOR', 'monto': 10},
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
        final pm = l['tipo_precio'] == 'pm1';
        final precio = pm ? 10.0 : 2.0;
        final cantidad = (l['cantidad'] as num).toDouble();
        final pedido = ((b['descuento_pct'] ?? 0) as num).toDouble();
        final pct = pedido > 40 ? 40.0 : pedido;
        final subtotal = precio * cantidad;
        return respuestaJson({
          'success': true,
          'lineas': [
            {
              'variation_id': 700,
              'cantidad': cantidad,
              'precio': precio,
              'precio_lista': precio,
              'total': subtotal,
              'tipo_precio': pm ? 'pm1' : 'pd1',
              'origen': pm ? 'elegido' : 'fila',
              'opciones': [
                {'tipo': 'pd1', 'clase': 'detal', 'nombre': 'TIENDAS', 'precio': 2, 'elegido': false},
                {'tipo': 'pm1', 'clase': 'mayor', 'nombre': 'MAYOR', 'precio': 10, 'elegido': pm},
              ],
              'empaques': [],
            },
          ],
          'errores': [],
          'descuento': {'puede': true, 'pedido': pedido, 'pct': pct, 'tope': 40, 'monto': subtotal * pct / 100},
          'negociacion_pct': 40,
          'subtotal': subtotal,
          'total': subtotal * (1 - pct / 100),
        });
      }
      guardado = r;
      return respuestaJson({'success': true, 'msg': 'Pedido registrado correctamente.'});
    }));
    String? devuelto;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => devuelto = await Navigator.of(context).push(
              MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: 40, espera: Duration.zero)),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo pedido'), findsOneWidget);
    expect(find.text('TIENDAS \$2,00'), findsOneWidget, reason: 'la tarjeta rotula los precios del usuario');

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    expect(find.text('Total \$2,00'), findsOneWidget, reason: 'el total que calculó el servidor');

    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('MAYOR \$10,00'));
    await tester.pumpAndSettle();
    expect(carritos.last['lineas'], [
      {'variation_id': 700, 'cantidad': 1.0, 'tipo_precio': 'pm1'},
    ]);
    expect(find.text('\$10,00 c/u  ·  \$10,00'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), '50');
    await tester.pumpAndSettle();
    expect(carritos.last['descuento_pct'], 50);
    expect(find.text('Se aplica 40 %: es lo más que permite esta negociación.'), findsOneWidget);
    expect(find.text('\$6,00'), findsOneWidget, reason: 'el total con el 40 %');

    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();
    final cuerpo = jsonDecode(guardado!.body) as Map<String, dynamic>;
    expect(guardado!.url.path, endsWith('/pos/guardar'));
    expect(cuerpo['tipo'], 'pedido');
    expect(cuerpo['contact_id'], 77);
    expect(cuerpo['condicion'], 'contado');
    expect(cuerpo['moneda'], 'divisa');
    expect(cuerpo['descuento_pct'], 50);
    expect(cuerpo['conv'], 40);
    expect(cuerpo['lineas'], [
      {'variation_id': 700, 'cantidad': 1.0, 'tipo_precio': 'pm1'},
    ]);
    // `tipo_precio` dice CUÁL de los precios del servidor se eligió; un precio sería uno de estos campos.
    expect(RegExp(r'"(precio|precio_lista|unit_price[a-z_]*|total|final_total|monto)"').hasMatch(guardado!.body), isFalse,
        reason: 'el teléfono no manda precios');
    expect(devuelto, 'Pedido registrado correctamente.');
  });
}
