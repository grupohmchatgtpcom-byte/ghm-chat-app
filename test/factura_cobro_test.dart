import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/foto_producto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La factura de un cobro como la manda `CobroFormulario::contenidoDelHistorial` (4 nov 2026: con `imagen` y
/// `descuento_pct` en cada línea).
Map<String, dynamic> facturaJson() => {
      'ok': true,
      'cobro': 31,
      'factura': {
        'numero': '125830',
        'fecha': '2026-11-03 10:09:00',
        'ubicacion': 'GHMOIL',
        'vendedor': 'DAVID',
        'total': 110,
        'pagado': 110,
        'saldo': 0,
        'subtotal': 120,
        'descuento': 10,
        'notas': '',
      },
      'lineas': [
        {
          'codigo': '2677',
          'producto': 'PAILA 50 DIESEL MOGULLF',
          'unidad': 'Pc(s)',
          'cantidad': 1,
          'precio': 114,
          'descuento': 49,
          'descuento_pct': 42.98,
          'subtotal': 65,
          'imagen': '/uploads/img/paila.jpg',
        },
        // Sin `descuento_pct`, como lo manda un servidor de antes: la app lo cuenta con el precio de lista.
        {'codigo': 'AC-1', 'producto': 'ACEITE 20W50', 'unidad': 'Und', 'cantidad': 2, 'precio': 25, 'descuento': 5, 'subtotal': 45, 'imagen': null},
        {'codigo': 'FI-1', 'producto': 'FILTRO', 'unidad': 'Und', 'cantidad': 1, 'precio': 10, 'descuento': 0, 'descuento_pct': null, 'subtotal': 10},
      ],
      'movimientos': [
        {'fecha': '2026-11-03 10:09:00', 'tipo': 'factura', 'titulo': 'Factura emitida', 'detalle': 'N° 125830', 'monto': 110, 'signo': 0},
      ],
    };

void main() {
  test('el % de una línea: el del servidor, o la cuenta con el precio de lista; sin descuento, nada', () {
    expect(pctDeLineaFactura({'descuento': 49, 'descuento_pct': 42.98, 'precio': 114, 'cantidad': 1}), 42.98);
    expect(pctDeLineaFactura({'descuento': 5, 'precio': 25, 'cantidad': 2}), closeTo(10, 0.0001));
    expect(pctDeLineaFactura({'descuento': 0, 'descuento_pct': 10, 'precio': 25, 'cantidad': 2}), isNull);
    expect(pctDeLineaFactura({'descuento': 3, 'precio': 0, 'cantidad': 1}), isNull, reason: 'sin precio no hay % que contar');
  });

  testWidgets('la hoja de la factura: la foto al lado de cada producto y el descuento en dólares y en %', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final api = Api(cliente: MockClient((r) async => respuestaJson(facturaJson())));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => verFacturaDeLaFicha(c, api, 31, ['125830']), child: const Text('abrir'))),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Factura 125830'), findsOneWidget);
    await tester.tap(find.text('Productos'));
    await tester.pumpAndSettle();

    // La foto de cada producto, al lado; sin foto, el hueco.
    expect(tester.widgetList<FotoProducto>(find.byType(FotoProducto)).map((f) => f.ruta).toList(), ['/uploads/img/paila.jpg', '', '']);
    expect(
      find.byWidgetPredicate((w) => w is Semantics && w.properties.button == true && w.properties.label == 'Ver la foto de PAILA 50 DIESEL MOGULLF'),
      findsOneWidget,
      reason: 'tocarla la abre en grande',
    );

    // El descuento en dólares y en %, aparte de la cantidad por el precio.
    expect(find.text('2677 · 1 Pc(s) × \$114,00'), findsOneWidget);
    expect(find.text('Descuento −\$49,00 · 42,98 %'), findsOneWidget);
    expect(find.text('Descuento −\$5,00 · 10 %'), findsOneWidget, reason: 'sin el % del servidor, lo cuenta la app');
    expect(find.textContaining('Descuento −\$0'), findsNothing, reason: 'el que no tiene descuento no lo dice');

    // El de la factura, también con su % sobre lo que sumaban los productos.
    expect(find.text('−\$10,00 · 8,33 %'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'nada se desborda a 360');
  });
}
