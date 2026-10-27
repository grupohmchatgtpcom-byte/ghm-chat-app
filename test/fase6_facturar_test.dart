import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// «🧾 Facturar» un pedido en la app (27 oct 2026, `App\PosApp\FacturarPedido`): el POS de venta con el pedido
/// cargado, como el POS web con `?so_id=`. El servidor de mentira responde como `pos/inicio`, `pos/carrito` y
/// `pos/guardar` con `pedido_id`.
class _Servidor {
  _Servidor({this.material, this.credito = true, this.folio = '2026/0042', this.id = 42});

  final String? material;
  final bool credito;
  final String folio;
  final int id;
  final inicios = <Uri>[];
  final carritos = <Map<String, dynamic>>[];
  final guardados = <Map<String, dynamic>>[];
  final otros = <String>[];

  bool get _pop => material != null;

  Map<String, dynamic> _inicio() => {
        'success': true,
        'tipo': 'venta',
        'nombre': 'Facturar $folio',
        'ubicaciones': [
          {'id': 3, 'nombre': 'GHM Maturín'},
        ],
        'ubicacion': 3,
        'cambia_ubicacion': false,
        'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa'},
        'puede_descuento': true,
        'puede_dias': true,
        'caja': {'abierta': true, 'ubicacion': 3},
        'cliente_generico': {'id': 1, 'text': 'Cliente genérico', 'generico': true},
        'pedido': {
          'id': id,
          'folio': folio,
          'bloqueado': true,
          'material': material,
          'cliente': {'id': 55, 'text': 'Ferretería El Tornillo (GHM-0055)', 'mobile': '04141234567', 'pay_term_number': 15},
          'condicion': 'credito',
          'moneda': 'bcv',
          'dias': 15,
          'nota': 'Entregar el lunes',
          'descuento_pct': _pop ? 0 : 5,
          'puede_credito': credito,
          'lineas': [
            {
              'so_line_id': 501,
              'variation_id': 700,
              'cantidad': _pop ? 2 : 5,
              'pendiente': _pop ? 2 : 5,
              'producto': {'variation_id': 700, 'product_id': 70, 'nombre': _pop ? 'Exhibidor GHM' : 'Aceite 20W50', 'sku': 'A-1', 'costo': _pop ? 12.5 : null},
            },
          ],
        },
      };

  Map<String, dynamic> _carrito(Map<String, dynamic> b) {
    final l = (b['lineas'] as List).first as Map<String, dynamic>;
    final cant = (l['cantidad'] as num).toDouble();
    final precio = _pop ? 0.0 : 1.8;
    final sub = ((cant * precio) * 100).round() / 100;
    final desc = _pop ? 0.0 : ((sub * 0.05) * 100).round() / 100;
    return {
      'success': true,
      'lineas': [
        {
          'so_line_id': 501,
          'pendiente': _pop ? 2 : 5,
          'variation_id': 700,
          'nombre': _pop ? 'Exhibidor GHM' : 'Aceite 20W50',
          'cantidad': cant,
          'precio_lista': _pop ? 0 : 2,
          'precio': precio,
          'total': sub,
          'tipo_precio': 'pd1',
          'origen': 'pedido',
          'opciones': [],
          'empaques': [],
          'dto': {'casilla': false},
          'dto2': {'casilla': false},
          'costo': _pop ? 12.5 : null,
        },
      ],
      'errores': [],
      'avisos_stock': [],
      'condicion': 'credito',
      'moneda': 'bcv',
      'dias': 15,
      'descuento': {'puede': false, 'editable': false, 'pedido': _pop ? 0 : 5, 'pct': _pop ? 0 : 5, 'tope': null, 'monto': desc, 'del_pedido': _pop ? 0 : 5, 'recortado': false},
      'descuentos': {'visible': false, 'modos': [], 'modo': 'ninguno', 'pronto_pago': {'monto': 0}},
      'subtotal': sub,
      'total': ((sub - desc) * 100).round() / 100,
      'cobro': {'tasa': 40, 'metodos': [], 'pagos': [], 'bloqueos': []},
      'pedido': {'id': id, 'folio': folio, 'bloqueado': true, 'material': material, 'puede_credito': credito},
    };
  }

  Future<http.Response> responder(http.Request r) async {
    final p = r.url.path;
    if (p.endsWith('/pos/inicio')) {
      inicios.add(r.url);
      return respuestaJson(_inicio());
    }
    if (p.endsWith('/pos/carrito')) {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      carritos.add(b);
      return respuestaJson(_carrito(b));
    }
    if (p.endsWith('/pos/guardar')) {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      guardados.add(b);
      return respuestaJson({
        'success': true,
        'msg': 'Venta añadida',
        'venta': {'id': 9100, 'folio': '0099', 'total': _pop ? 0 : 8.55, 'url': 'https://sistema.example/invoice/xyz'},
        'pedido': {'id': id, 'folio': folio, 'estado': 'processed'},
      });
    }
    otros.add(p);
    return respuestaJson({'success': true});
  }
}

void _pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('un pedido autorizado se factura con lo del pedido y, con el botón del rol, a crédito', (tester) async {
    _pantallaGrande(tester);
    final s = _Servidor();
    final api = Api(cliente: MockClient(s.responder));
    String? devuelto;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => devuelto = await abrirFacturarPedido(context, api: api, pedidoId: 42, conv: 7),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // Abre directo en revisar y cobrar: los productos son los del pedido, sin catálogo.
    expect(s.inicios.single.queryParameters, {'tipo': 'venta', 'pedido': '42'});
    expect(s.otros.where((p) => p.endsWith('/pos/productos')), isEmpty, reason: 'no se pide el catálogo');
    expect(find.text('Facturar 2026/0042'), findsWidgets);
    expect(find.text('Ferretería El Tornillo (GHM-0055)'), findsOneWidget, reason: 'el cliente es el del pedido');
    expect(find.text('🔒 Autorizado: se cobra lo aprobado'), findsOneWidget);
    expect(find.text('Del pedido: 5 por facturar'), findsOneWidget);
    expect(find.text('Negociación del pedido: Crédito · pago en Bs a tasa BCV · a 15 días'), findsOneWidget);
    expect(find.text('Descuento del pedido (5 %)'), findsOneWidget);
    expect(find.text('−\$0,45'), findsOneWidget);
    expect(find.text('Contado'), findsNothing, reason: 'la negociación no se elige al facturar');
    expect(find.text('A crédito'), findsOneWidget);
    expect(find.text('Cobrar \$8,55'), findsOneWidget);
    expect(s.carritos.last['pedido_id'], 42);
    expect(s.carritos.last['descuento_pct'], 5);
    expect(s.carritos.last['lineas'], [
      {'variation_id': 700, 'so_line_id': 501, 'cantidad': 5.0},
    ]);

    // No pasa de lo que queda por facturar de la línea (el carrito se vuelve a pedir tras la espera de 400 ms).
    final antes = s.carritos.length;
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(s.carritos.length, antes + 1);
    expect((s.carritos.last['lineas'] as List).single['cantidad'], 5.0);

    await tester.tap(find.text('A crédito'));
    await tester.pumpAndSettle();
    expect(find.text('¿Facturar a crédito?'), findsOneWidget);
    expect(find.text('La factura queda por cobrar, a 15 días, sin pasar por la caja: \$8,55.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Facturar a crédito'));
    await tester.pumpAndSettle();

    expect(find.text('Pedido facturado'), findsOneWidget);
    expect(find.text('Pedido 2026/0042 · Factura 0099'), findsOneWidget);
    expect(find.text('A crédito: la factura queda por cobrar.'), findsOneWidget);
    expect(find.text('Ver la factura'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(devuelto, 'Pedido 2026/0042 facturado: factura 0099.');

    final g = s.guardados.single;
    expect(g['tipo'], 'venta');
    expect(g['pedido_id'], 42);
    expect(g['a_credito'], true);
    expect(g['conv'], 7, reason: 'la ficha del pedido pasa a Facturado en el chat de donde se abrió');
    expect(g['contact_id'], 55);
    expect(g['nota'], 'Entregar el lunes');
    expect(jsonEncode(g).contains('"precio"'), isFalse, reason: 'el teléfono no manda precios');
  });

  testWidgets('sin el botón de crédito solo se cobra, y una solicitud de POP se factura en 0', (tester) async {
    _pantallaGrande(tester);
    final sinCredito = _Servidor(credito: false);
    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: Api(cliente: MockClient(sinCredito.responder)), tipo: 'venta', pedidoId: 42, espera: Duration.zero)));
    await tester.pumpAndSettle();
    expect(find.text('Cobrar \$8,55'), findsOneWidget);
    expect(find.text('A crédito'), findsNothing);

    final pop = _Servidor(material: 'pop', folio: '2026/0050', id: 50);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => abrirFacturarPedido(context, api: Api(cliente: MockClient(pop.responder)), pedidoId: 50),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('🎁 POP · 0 al cliente'), findsOneWidget);
    expect(find.text('🔒 Autorizado: se cobra lo aprobado'), findsNothing);
    expect(find.text('Costo interno \$12,50 c/u'), findsOneWidget);
    expect(find.text('Costo interno total \$25,00 · para el cliente vale 0'), findsOneWidget);
    expect(find.textContaining('Negociación del pedido'), findsNothing, reason: 'el material no lleva negociación');
    expect(find.text('A crédito'), findsNothing);
    await tester.tap(find.text('Facturar en 0'));
    await tester.pumpAndSettle();
    expect(find.text('En 0 para el cliente: queda en Material POP.'), findsOneWidget);
    expect(pop.guardados.single['a_credito'], true);
    expect(pop.guardados.single['pedido_id'], 50);
    expect(pop.guardados.single.containsKey('conv'), isFalse, reason: 'sin conversación no se manda');
  });

  testWidgets('«Facturar en el POS» de la ficha abre el POS con el pedido y avisa en su conversación', (tester) async {
    _pantallaGrande(tester);
    final s = _Servidor(folio: 'PED-0077', id: 77);
    var fichas = 0;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/pedido')) {
        fichas++;
        return respuestaJson({
          'ok': true,
          'mensaje_id': 5,
          'conversacion_id': 30,
          'pedido': {'tipo': 'pedido', 'pedido_id': 77, 'folio': 'PED-0077', 'cliente': 'Ferretería El Tornillo', 'estado': 'ordered', 'estado_label': 'Autorizado', 'paso': 2, 'total': 9, 'lineas': [], 'historial': []},
          'acciones': [
            {'clave': 'facturar', 'label': 'Facturar en el POS', 'icono': '🧾', 'color': '#15803d', 'tipo': 'iframe', 'url': 'https://sistema.example/pos/create?so_id=77&chat=30'},
          ],
          'puede_ver': true,
        });
      }
      return s.responder(r);
    }));
    await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🧾 Facturar en el POS'));
    await tester.pumpAndSettle();
    expect(s.inicios.single.queryParameters['pedido'], '77');

    await tester.tap(find.text('A crédito'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Facturar a crédito'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();

    expect(s.guardados.single['conv'], 30, reason: 'la conversación de la ficha');
    expect(find.text('Pedido PED-0077 facturado: factura 0099.'), findsOneWidget);
    expect(fichas, 2, reason: 'la ficha se vuelve a pedir: ya no está por facturar');
  });

  testWidgets('«🧾 Facturar» del Proceso de facturación abre el POS con el pedido, en el chat propio', (tester) async {
    _pantallaGrande(tester);
    final s = _Servidor(folio: 'PED-0077', id: 77);
    var listas = 0;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/proceso/datos')) {
        listas++;
        return respuestaJson({
          'success': true,
          'pedidos': [
            {'id': 77, 'folio': 'PED-0077', 'cliente': 'Ferretería El Tornillo', 'total': 9, 'estado': 'ordered', 'acciones': ['facturar', 'sin_factura']},
          ],
          'hay_mas': false,
        });
      }
      return s.responder(r);
    }));
    await tester.pumpWidget(MaterialApp(
      home: ProcesoPasoPantalla(
        api: api,
        paso: const {
          'clave': 'facturacion',
          'titulo': 'Facturación',
          'ico': '🧾',
          'vistas': [
            {'clave': 'por_facturar', 'nombre': 'Por facturar'},
          ],
        },
        inicio: const {'conv_propia': 9, 'periodos': [], 'conteos': {}},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🧾 Facturar'));
    await tester.pumpAndSettle();
    expect(s.inicios.single.queryParameters['pedido'], '77');
    expect(find.text('Facturar PED-0077'), findsWidgets);

    await tester.tap(find.text('A crédito'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Facturar a crédito'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();

    expect(s.guardados.single['conv'], 9);
    expect(find.text('Pedido PED-0077 facturado: factura 0099.'), findsOneWidget);
    expect(listas, 2, reason: 'la lista se vuelve a pedir');
  });
}
