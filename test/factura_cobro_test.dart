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

  testWidgets('19 nov: el descuento que tenía con su historial, y los movimientos como una historia por día', (tester) async {
    // Alta, para que la lista de la hoja construya hasta el último movimiento.
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Lo que arman `DescuentoDeLaFactura` y `HistoriaDeFactura` para una factura que perdió el descuento.
    final json = facturaJson()
      ..['descuento'] = {
        'tenia': 15.78,
        'pct': 10,
        'con_descuento': 142,
        'sin_descuento': 157.78,
        'estado': 'perdido',
        'titulo': 'Se le perdió el descuento',
        'etiqueta': '',
        'tono': 'rojo',
        'resumen': 'No se pagó completa antes de que terminara el miércoles 19 de noviembre. El total pasó de \$142,00 a \$157,78.',
        'historial': [
          {'dia': '16 nov', 'hora': '3:20 pm', 'titulo': 'Se facturó con descuento', 'detalle': '\$142,00 en vez de \$157,78.', 'tono': 'verde', 'futuro': false},
          {'dia': '19 nov', 'hora': '', 'titulo': 'Venció el plazo', 'detalle': 'Había pagado \$124,11 de \$142,00.', 'tono': 'rojo', 'futuro': false},
          {'dia': '20 nov', 'hora': '2:40 am', 'titulo': 'Se le perdió el descuento', 'detalle': 'El total pasó de \$142,00 a \$157,78 (+\$15,78).', 'tono': 'rojo', 'futuro': false},
        ],
      }
      ..['historia'] = {
        'saldo': 33.67,
        'items': [
          {'clase': 'factura', 'titulo': 'Se facturó', 'detalle': 'N.º 127957 · con descuento de \$15,78', 'quien': '', 'extra': '', 'estado': '', 'monto': 142,
            'signo': 0, 'saldo': 142, 'dia': '2026-11-16', 'dia_titulo': 'Domingo 16 de noviembre', 'hora': '3:20 pm', 'cashea': false},
          {'clase': 'pago', 'titulo': 'Pagó', 'detalle': 'Transferencia · Venezuela · Ref 650340', 'quien': 'Lo reportó ALEXANDER · lo procesó LISMAURY',
            'extra': 'De un cobro de \$130,00, \$124,11 fueron para esta factura.', 'estado': '', 'monto': 124.11, 'signo': -1, 'saldo': 17.89,
            'dia': '2026-11-17', 'dia_titulo': 'Lunes 17 de noviembre', 'hora': '', 'cashea': false},
          {'clase': 'descuento_perdido', 'titulo': 'Se le perdió el descuento', 'detalle': 'No se pagó completa a tiempo.', 'quien': '', 'extra': '', 'estado': '',
            'monto': 15.78, 'signo': 1, 'saldo': 33.67, 'dia': '2026-11-20', 'dia_titulo': 'Jueves 20 de noviembre', 'hora': '2:40 am', 'cashea': false},
          {'clase': 'cobro_pendiente', 'titulo': 'Cobro por procesar', 'detalle': 'Transferencia · Venezuela · Ref 632283', 'quien': 'Lo reportó ALEXANDER',
            'extra': 'Todavía no baja la deuda: falta que cobranza lo procese.', 'estado': 'Registrado', 'monto': 18.45, 'signo': 0, 'saldo': null,
            'dia': '2026-11-20', 'dia_titulo': 'Jueves 20 de noviembre', 'hora': '', 'cashea': false},
        ],
      };
    final api = Api(cliente: MockClient((r) async => respuestaJson(json)));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => verFacturaDeLaFicha(c, api, 31, ['127957']), child: const Text('abrir'))),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // La tarjeta del descuento: lo dice su título (el usuario: «que digan que se le perdió el descuento»), con lo que
    // tenía tachado y su frase.
    expect(tester.widget<Text>(find.byKey(const ValueKey('dto_titulo'))).data, 'Se le perdió el descuento');
    expect(find.byKey(const ValueKey('dto_etiqueta')), findsNothing, reason: 'sin etiqueta: ya lo dice el título');
    final monto = tester.widget<Text>(find.byKey(const ValueKey('dto_monto')));
    expect(monto.data, '\$15,78');
    expect(monto.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('10 %'), findsOneWidget);
    expect(find.textContaining('El total pasó de \$142,00 a \$157,78.'), findsOneWidget);
    // Lo perdió: su historial sale abierto, y se pliega al tocarlo.
    expect(find.text('Venció el plazo'), findsOneWidget);
    expect(find.text('20 nov · 2:40 am'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dto_historial')));
    await tester.pumpAndSettle();
    expect(find.text('Venció el plazo'), findsNothing);

    // Los movimientos: por día, cada uno con lo que quedaba, y el cobro sin procesar con su etiqueta.
    expect(find.text('4'), findsOneWidget, reason: 'cuántos movimientos tiene la historia');
    expect(find.text('Domingo 16 de noviembre'), findsOneWidget);
    expect(find.text('Lunes 17 de noviembre'), findsOneWidget);
    expect(find.text('Queda \$142,00'), findsOneWidget);
    expect(find.text('−\$124,11'), findsOneWidget);
    expect(find.text('Queda \$17,89'), findsOneWidget);
    expect(find.text('De un cobro de \$130,00, \$124,11 fueron para esta factura.'), findsOneWidget);
    // La lista de la hoja construye lo que se ve: lo de abajo, bajando.
    final lista = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Registrado'), 200, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.text('Jueves 20 de noviembre'), findsOneWidget, reason: 'los del mismo día van juntos');
    expect(find.text('+\$15,78'), findsOneWidget, reason: 'perderlo sube lo que debe');
    expect(find.text('Queda \$33,67'), findsOneWidget);
    expect(find.text('Registrado'), findsOneWidget);
    expect(find.text('Factura emitida'), findsNothing, reason: 'con historia, los movimientos de antes no salen');
    expect(tester.takeException(), isNull, reason: 'nada se desborda a 360');
  });

  testWidgets('19 nov: al tocar un cobro o la factura sale su proceso, con quién dio cada paso y lo que falta', (tester) async {
    tester.view.physicalSize = const Size(1080, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Map<String, dynamic> paso(String titulo, String detalle, {String dia = '', String tono = 'verde', bool futuro = false}) =>
        {'dia': dia, 'hora': '', 'titulo': titulo, 'detalle': detalle, 'tono': tono, 'futuro': futuro};
    final json = facturaJson()
      ..['historia'] = {
        'saldo': 0,
        'items': [
          {'clase': 'factura', 'titulo': 'Se facturó', 'detalle': 'N.º 125830', 'monto': 110, 'signo': 0, 'saldo': 110,
            'dia': '2026-11-03', 'dia_titulo': 'Martes 3 de noviembre', 'hora': '10:09 am',
            'proceso': [
              paso('Pedido solicitado', 'DAVID', dia: '2 nov'),
              paso('Autorizado', 'HENRY · «Cliente al día»', dia: '2 nov'),
              paso('Falta entregarlo', 'Ahora está en «En ruta».', tono: 'ambar', futuro: true),
            ]},
          {'clase': 'pago', 'titulo': 'Pagó', 'detalle': 'Transferencia · Ref 650340', 'quien': 'Lo reportó DAVID · lo procesó LISMAURY',
            'monto': 110, 'signo': -1, 'saldo': 0, 'dia': '2026-11-03', 'dia_titulo': 'Martes 3 de noviembre', 'hora': '',
            'proceso': [
              paso('Registrado', 'DAVID', dia: '3 nov'),
              paso('Verificado', 'LISMAURY · «Llegó la transferencia»', dia: '3 nov'),
              paso('Procesado', 'LISMAURY', dia: '4 nov'),
            ]},
        ],
      };
    // Otro cobro (32): la hoja guarda lo que ya abrió por cobro y número, y el 31 lo abrió otra prueba sin proceso.
    final api = Api(cliente: MockClient((r) async => respuestaJson(json)));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => verFacturaDeLaFicha(c, api, 32, ['125830']), child: const Text('abrir'))),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // Cerrados al abrir la hoja: cada línea dice que tiene su proceso.
    expect(find.text('Ver el proceso del pedido'), findsOneWidget);
    expect(find.text('Ver el proceso del cobro'), findsOneWidget);
    expect(find.text('Verificado'), findsNothing);

    await tester.tap(find.text('Ver el proceso del cobro'));
    await tester.pumpAndSettle();
    expect(find.text('Verificado'), findsOneWidget);
    expect(find.text('LISMAURY · «Llegó la transferencia»'), findsOneWidget, reason: 'quién dio el paso y su nota');
    expect(find.text('Ocultar el proceso'), findsOneWidget);

    await tester.tap(find.text('Ver el proceso del pedido'));
    await tester.pumpAndSettle();
    expect(find.text('HENRY · «Cliente al día»'), findsOneWidget, reason: 'quién aprobó el paso del pedido');
    expect(find.text('Falta entregarlo'), findsOneWidget);
    expect(find.text('Ahora está en «En ruta».'), findsOneWidget);

    // Se oculta otra vez al tocarla.
    await tester.tap(find.text('Ocultar el proceso').last);
    await tester.pumpAndSettle();
    expect(find.text('Verificado'), findsNothing);
    expect(tester.takeException(), isNull, reason: 'nada se desborda a 360');
  });

  testWidgets('19 nov: un servidor de antes, sin historia ni descuento, sigue con los movimientos de siempre', (tester) async {
    final api = Api(cliente: MockClient((r) async => respuestaJson(facturaJson())));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (c) => TextButton(onPressed: () => verFacturaDeLaFicha(c, api, 31, ['125830']), child: const Text('abrir'))),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Factura emitida'), findsOneWidget);
    expect(find.byKey(const ValueKey('dto_tarjeta')), findsNothing);
  });
}
