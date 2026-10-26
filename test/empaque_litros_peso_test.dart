import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// La caja de cada producto en los pedidos y los litros y el peso en la cotización (26 oct 2026): «1x6» bajo la
/// cantidad, el código y las medidas en la línea gris, y «Total litros» / «Total peso» en el pie, como la factura.
void main() {
  Widget envolver(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)));

  final linea = <String, dynamic>{
    'producto': 'LP-112 FDA LUBRIPLUS',
    'cantidad': 4,
    'unidad': 'Pc(s)',
    'precio': 20,
    'subtotal': 80,
    'sku': '2257',
    'empaque': '1x6',
    'litros': 3.78,
    'peso': 6,
  };

  testWidgets('la fila lleva la caja bajo la cantidad y el código en gris', (t) async {
    await t.pumpWidget(envolver(FilaProducto(l: linea)));
    expect(find.text('4 Pc(s)'), findsOneWidget);
    expect(find.text('1x6'), findsOneWidget);
    expect(find.text('Cód. 2257'), findsOneWidget, reason: 'en un pedido, sin litros ni peso');
  });

  testWidgets('en la cotización la línea gris suma los litros y el peso', (t) async {
    await t.pumpWidget(envolver(FilaProducto(l: linea, conMedidas: true)));
    expect(find.text('Cód. 2257 · 3,78 L · 6 Kg'), findsOneWidget);
  });

  testWidgets('sin caja no sale ningún chip', (t) async {
    await t.pumpWidget(envolver(FilaProducto(l: {...linea, 'empaque': null})));
    expect(find.text('1x6'), findsNothing);
  });

  testWidgets('el pie de la cotización dice los litros y el peso antes del dinero, con «—» si no hay', (t) async {
    final r = {'subtotal': 80, 'total': 80, 'litros_total': 3.78, 'peso_total': null};
    await t.pumpWidget(envolver(TotalesPedido(r: r, lineas: [linea], conMedidas: true, etiquetaTotal: 'Total de la cotización')));
    expect(find.text('Total litros'), findsOneWidget);
    expect(find.text('3,78 L'), findsOneWidget);
    expect(find.text('Total peso'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(t.getTopLeft(find.text('Total litros')).dy, lessThan(t.getTopLeft(find.text('Subtotal')).dy));
  });

  testWidgets('el pie de un pedido no los enseña', (t) async {
    await t.pumpWidget(envolver(TotalesPedido(r: const {'subtotal': 80, 'total': 80, 'litros_total': 3.78}, lineas: [linea])));
    expect(find.text('Total litros'), findsNothing);
  });
}
