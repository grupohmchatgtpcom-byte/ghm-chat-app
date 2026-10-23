import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// El cobro como lo calcula `App\PosApp\Cobro`: total 7,05 a tasa 40, efectivo en $ y «Bs efectivo» en Bs.
Map<String, dynamic> _carrito(Map<String, dynamic> b) {
  const total = 7.05;
  final pagos = <Map<String, dynamic>>[];
  var i = 0;
  for (final p in (b['pagos'] as List? ?? const [])) {
    final m = p as Map<String, dynamic>;
    final monto = (m['monto'] as num).toDouble();
    final enBs = m['metodo'] == 'custom_pay_2';
    if (monto > 0) pagos.add({'indice': i, 'metodo': m['metodo'], 'monto': monto, 'usd': enBs ? ((monto / 40) * 100).round() / 100 : monto, 'tasa': enBs ? 40 : null});
    i++;
  }
  final pagado = pagos.fold<double>(0, (a, p) => a + (p['usd'] as num).toDouble());
  final falta = ((total - pagado) * 100).round() / 100;
  return {
    'success': true,
    'lineas': [
      {'variation_id': 700, 'cantidad': 3, 'precio': 2.35, 'precio_lista': 2.35, 'total': total, 'tipo_precio': 'pd1', 'opciones': [], 'empaques': []},
    ],
    'errores': [],
    'avisos_stock': [],
    'descuento': {'puede': false, 'pedido': 0, 'pct': 0, 'tope': 0, 'monto': 0},
    'subtotal': total,
    'total': total,
    'dias': 0,
    'cobro': {
      'tasa': 40,
      'total': total,
      'total_bs': 282,
      'pagos': pagos,
      'pagado': pagado,
      'faltante': falta > 0 ? falta : 0,
      'sobrante': falta < 0 ? -falta : 0,
      'estado': falta.abs() <= 0.05 ? 'exacto' : (falta > 0 ? 'falta' : 'sobra'),
      'bloqueos': falta > 0.05 ? ['No se permite finalizar con saldo pendiente.'] : [],
      'avisos': [],
      'metodos': [
        {'clave': 'cash', 'nombre': 'Efectivo \$', 'en_bs': false, 'campo': null},
        {'clave': 'custom_pay_2', 'nombre': 'Bs efectivo', 'en_bs': true, 'campo': null},
      ],
      'puntos': [],
      'puede': {'credito': false, 'remanente': false, 'anticipo': false, 'ver_bs': true},
    },
  };
}

void main() {
  test('un pago nuevo trae lo que falta en la moneda de su método (en Bs, a la tasa de la venta)', () async {
    final api = Api(cliente: MockClient((r) async => respuestaJson(_carrito(jsonDecode(r.body) as Map<String, dynamic>))));
    final e = PosEstado(api: api, tipo: 'venta', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 1};
    e.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite'}), 3));
    await e.recalcular();
    e.agregarPago('custom_pay_2');
    expect(e.pagos.single.monto, 282.0, reason: r'faltan $7,05 a 40');
    await e.recalcular();
    expect(e.cobro['estado'], 'exacto');
    e.agregarPago('cash');
    expect(e.pagos.last.monto, isNull, reason: 'ya no falta nada');
    e.dispose();
  });

  testWidgets('vender: abrir la caja, cobrar lo que falta, confirmar la sobreventa y la factura', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    var cajaAbierta = false;
    final guardados = <Map<String, dynamic>>[];
    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': 'venta',
          'nombre': 'Vender',
          'ubicaciones': [
            {'id': 3, 'nombre': 'GHM Maturín'},
          ],
          'ubicacion': 3,
          'cambia_ubicacion': false,
          'negociacion': {'visible': false, 'condicion': 'contado', 'moneda': 'divisa'},
          'puede_descuento': false,
          'puede_dias': false,
          'caja': {'abierta': cajaAbierta, 'ubicacion': cajaAbierta ? 3 : null},
          'cliente_generico': {'id': 1, 'text': 'Cliente genérico', 'generico': true},
        });
      }
      if (p.endsWith('/pos/caja')) {
        cajaAbierta = true;
        return respuestaJson({'success': true, 'msg': 'Caja abierta.', 'caja': {'abierta': true, 'ubicacion': 3}});
      }
      if (p.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {'variation_id': 700, 'nombre': 'Aceite 20W50', 'sku': 'A-1', 'tipo': 'single', 'precios': [{'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 2.35}]},
          ],
        });
      }
      if (p.endsWith('/pos/carrito')) return respuestaJson(_carrito(jsonDecode(r.body) as Map<String, dynamic>));
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      guardados.add(b);
      if (b['confirmar_stock'] != true) {
        return respuestaJson({'success': false, 'codigo': 'stock', 'msg': 'Hay 2 Pc(s): vas a vender más de lo que hay.', 'carrito': _carrito(b)}, 409);
      }
      return respuestaJson({
        'success': true,
        'msg': 'Venta añadida',
        'venta': {'id': 9001, 'folio': '0001', 'total': 7.05, 'url': 'https://sistema.example/invoice/abc'},
      });
    }));
    String? devuelto;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => devuelto = await Navigator.of(context).push(
              MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'venta', espera: Duration.zero)),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    // Sin caja no hay catálogo: se abre aquí.
    expect(find.text('Tu caja está cerrada'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '20');
    await tester.tap(find.text('Abrir caja'));
    await tester.pumpAndSettle();
    expect(find.text('Cliente genérico'), findsOneWidget, reason: 'la venta arranca con el cliente genérico, como el POS');

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y cobrar'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar la venta'), findsOneWidget);
    await tester.tap(find.text('Cobrar \$7,05'));
    await tester.pumpAndSettle();

    // El cobro abre con un pago en efectivo por lo que falta, y el servidor dice que cuadra.
    expect(find.text('Total a cobrar'), findsOneWidget);
    expect(find.text('≈ Bs 282,00 · tasa 40,00'), findsOneWidget);
    expect(find.text('7,05'), findsOneWidget);
    expect(find.text('Cuadra con el total'), findsOneWidget);

    await tester.tap(find.text('Finalizar venta'));
    await tester.pumpAndSettle();
    expect(find.text('¿Vender igual?'), findsOneWidget, reason: 'con la sobreventa, el POS pide confirmar');
    await tester.tap(find.text('Vender igual'));
    await tester.pumpAndSettle();

    expect(find.text('Venta registrada'), findsOneWidget);
    expect(find.text('Factura 0001'), findsOneWidget);
    expect(find.text('Ver la factura'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(devuelto, 'Venta 0001 registrada.');

    expect(guardados, hasLength(2));
    expect(guardados.last['confirmar_stock'], true);
    expect(guardados.last['tasa'], 40);
    expect(guardados.last['pagos'], [
      {'metodo': 'cash', 'monto': 7.05},
    ]);
    expect(guardados.last['contact_id'], 1);
    expect(jsonEncode(guardados.last).contains('"precio"'), isFalse, reason: 'el teléfono no manda precios');
  });
}
