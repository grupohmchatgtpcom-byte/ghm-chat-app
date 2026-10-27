import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo del POS del 27 oct 2026 (Marcos): el «+» para registrar un cliente desde el buscador, como el del POS web, y el
/// renglón «Descuento» de la factura, que ya no deja llegar al 100 %: siempre con su tope, y sin renglón si es 0.
void main() {
  Map<String, dynamic> carrito(num tope) => {
        'success': true,
        'lineas': [
          {
            'variation_id': 700,
            'cantidad': 1,
            'precio': 2,
            'precio_lista': 2,
            'total': 2,
            'tipo_precio': 'pd1',
            'origen': 'fila',
            'opciones': [
              {'tipo': 'pd1', 'clase': 'detal', 'nombre': 'TIENDAS', 'precio': 2, 'elegido': true},
            ],
            'empaques': [],
          },
        ],
        'errores': [],
        'descuento': {'puede': true, 'pedido': 0, 'pct': 0, 'tope': tope, 'monto': 0},
        'negociacion_pct': 0,
        'subtotal': 2,
        'total': 2,
      };

  Api apiDelPos({required List<http.Request> pedidas, num tope = 40, bool puedeCrear = true}) => Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/pos/inicio')) {
          return respuestaJson({
            'success': true,
            'tipo': 'pedido',
            'nombre': 'Nuevo pedido',
            'ubicaciones': [
              {'id': 19, 'nombre': 'ALMACEN GHM'},
            ],
            'ubicacion': 19,
            'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa'},
            'puede_descuento': true,
            'puede_dias': false,
            'puede_crear_cliente': puedeCrear,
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
                ],
              },
            ],
          });
        }
        if (p.endsWith('/pos/clientes') && r.method == 'POST') {
          return respuestaJson({
            'success': true,
            'msg': 'Cliente registrado.',
            'cliente': {'id': 901, 'text': 'ZZ Nuevo Cliente (BL-0009)', 'mobile': '04141234567'},
          });
        }
        if (p.endsWith('/pos/clientes')) return respuestaJson(<Object>[]);
        if (p.endsWith('/pos/carrito')) return respuestaJson(carrito(tope));
        return respuestaJson({'success': true});
      }));

  Future<void> abrir(WidgetTester tester, Api api) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: 40, espera: Duration.zero)),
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
  }

  testWidgets('el «+» registra al cliente con lo que pide la web y lo deja elegido', (tester) async {
    final pedidas = <http.Request>[];
    await abrir(tester, apiDelPos(pedidas: pedidas));

    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    expect(find.text('Registrar cliente nuevo'), findsOneWidget, reason: 'sin resultados, el atajo para registrarlo');

    // Lo que se buscó pasa al formulario: 11 cifras son un teléfono.
    // El buscador de la hoja (el del catálogo sigue debajo, también en pantalla).
    await tester.enterText(find.widgetWithText(TextField, 'Nombre, teléfono, código o RIF…'), '04141234567');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cliente nuevo'));
    await tester.pumpAndSettle();
    expect(find.text('ALMACEN GHM'), findsOneWidget, reason: 'en qué tienda queda');
    expect(find.widgetWithText(TextField, '04141234567'), findsOneWidget);

    // Sin lo obligatorio no se manda nada.
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el nombre.'), findsOneWidget);
    expect(find.text('La dirección fiscal es obligatoria.'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'POST' && r.url.path.endsWith('/pos/clientes')), isEmpty);

    await tester.enterText(find.widgetWithText(TextField, 'Nombre o razón social *'), 'ZZ Nuevo');
    await tester.enterText(find.widgetWithText(TextField, 'Apellido'), 'Cliente');
    await tester.enterText(find.widgetWithText(TextField, 'Dirección fiscal *'), 'Av. Principal, local 3');
    await tester.tap(find.text('Guardar cliente'));
    await tester.pumpAndSettle();

    final post = pedidas.singleWhere((r) => r.method == 'POST' && r.url.path.endsWith('/pos/clientes'));
    expect(jsonDecode(post.body), {
      'location_id': 19,
      'nombre': 'ZZ Nuevo',
      'apellido': 'Cliente',
      'cedula': '',
      'telefono': '04141234567',
      'direccion': 'Av. Principal, local 3',
      'correo': '',
    });
    expect(find.text('ZZ Nuevo Cliente (BL-0009)'), findsOneWidget, reason: 'queda elegido en el pedido');
    expect(find.text('Elegir el cliente'), findsNothing);
  });

  testWidgets('sin «customer.create» no sale el «+»', (tester) async {
    await abrir(tester, apiDelPos(pedidas: [], puedeCrear: false));
    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cliente nuevo'), findsNothing);
    expect(find.text('Registrar cliente nuevo'), findsNothing);
  });

  testWidgets('el descuento de la factura enseña su tope y, con tope 0, no sale', (tester) async {
    await abrir(tester, apiDelPos(pedidas: [], tope: 40));
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Descuento (máx. 40 %)'), findsOneWidget);
  });

  testWidgets('con tope 0 no hay renglón de descuento', (tester) async {
    await abrir(tester, apiDelPos(pedidas: [], tope: 0));
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Subtotal'), findsOneWidget);
    expect(find.textContaining('Descuento ('), findsNothing);
    expect(find.text('Descuento'), findsNothing);
  });
}
