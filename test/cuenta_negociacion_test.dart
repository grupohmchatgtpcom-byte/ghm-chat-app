import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// La negociación de la cuenta del pedido (`TotalesPedido`, en la ficha y en «La cuenta» del Proceso). Desde el 20 nov
// 2026 la de un pedido a crédito trae los días (`PedidosChat`: «Crédito · Divisa · 15 días», o «… · ⚠ sin días de
// crédito»). Larga, la que se parte en líneas es ella. La etiqueta «🤝 Negociación» queda entera: con la fila de los
// montos se apretaba en una columna de 3 o 4 líneas en un teléfono de 360 dp.
//
// Con la letra de la app (Inter): la de las pruebas dibuja cada carácter como un cuadrado de 1 em, y con ella hasta
// «Contado · BCV» tendría que partirse.

Future<void> _cargarInter() async {
  final l = FontLoader('Inter');
  for (final f in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    l.addFont(rootBundle.load('assets/fuentes/Inter-$f.ttf'));
  }
  await l.load();
}

/// La cuenta con [base] de negociación, al ancho que tiene en la ficha de un teléfono de 360 dp (la lista lleva 18 de
/// margen a cada lado).
Future<void> _cuenta(WidgetTester tester, String base) async {
  await tester.runAsync(_cargarInter);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Inter'),
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 324,
          child: TotalesPedido(r: {'subtotal': 10, 'total': 10, 'negociacion': {'base': base}}, lineas: const []),
        ),
      ),
    ),
  ));
}

void main() {
  testWidgets('una negociación larga se parte ella y deja entera la etiqueta', (tester) async {
    const larga = 'Crédito oficina · Divisa · ⚠ sin días de crédito';
    await _cuenta(tester, larga);
    expect(tester.takeException(), isNull, reason: 'no desborda');
    final etiqueta = tester.getSize(find.text('🤝 Negociación'));
    final valor = tester.getSize(find.text(larga));
    expect(etiqueta.width, greaterThan(80), reason: 'la etiqueta, a su ancho (con la fila de los montos le quedaban 31 px)');
    expect(etiqueta.height, lessThan(24), reason: 'y en una sola línea');
    expect(valor.height, greaterThan(etiqueta.height * 1.5), reason: 'la negociación se parte en líneas');
  });

  testWidgets('una corta va en la misma línea que su etiqueta', (tester) async {
    await _cuenta(tester, 'Crédito · Divisa · 15 días');
    final etiqueta = find.text('🤝 Negociación');
    final valor = find.text('Crédito · Divisa · 15 días');
    expect(tester.getSize(valor).height, tester.getSize(etiqueta).height);
    expect(tester.getTopLeft(valor).dy, tester.getTopLeft(etiqueta).dy);
  });
}
