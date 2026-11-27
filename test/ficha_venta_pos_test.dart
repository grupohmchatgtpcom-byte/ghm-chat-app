import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/comentarios_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/ficha_venta_pos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

FichaAccion _fichaVentaPos({String estadoPago = 'paid', bool esCashea = false}) {
  return FichaAccion.fromJson({
    'clave': 'venta_pos',
    'entidad_tipo': 'venta_pos',
    'entidad_id': 987,
    'estado': 'PAGADA',
    'snapshot': {
      'tipo': 'venta_pos',
      'formato': 'venta_pos',
      'transaction_id': 987,
      'folio': 'FAC-00987',
      'fecha': '26/11/2026 02:15 PM',
      'tienda': 'BICENTENARIO MOTORS',
      'cliente': 'Carlos Perez',
      'cliente_doc': 'V-18222333',
      'cliente_tel': '0414-5550199',
      'cliente_dir': 'Av. Bolívar Local 4',
      'cliente_total_gastado': 485.25,
      'cliente_compras_count': 6,
      'devolvible': true,
      'cajero': 'ANA NAAR',
      'estado_pago': estadoPago,
      'estado': estadoPago == 'paid' ? 'PAGADA' : 'CREDITO',
      'estado_label': esCashea ? 'Cashea' : (estadoPago == 'paid' ? 'Pagada' : 'Crédito'),
      'es_cashea': esCashea,
      'total': 125.50,
      'total_bs': 7304.10,
      'tasa': 58.20,
      'descuento': 5.00,
      'items_count': 4,
      'pagos': [
        {'metodo': 'cash', 'etiqueta': 'Efectivo', 'monto': 50.0},
        {'metodo': 'pago_movil', 'etiqueta': 'Pago móvil', 'monto': 75.50, 'monto_bs': 4394.10, 'referencia': '998877'},
      ],
      'items': [
        {'nombre': 'Aceite 20W50 Mineral', 'sku': 'ACE-2050', 'imagen': '/uploads/img/aceite.jpg', 'cantidad': 2, 'precio': 25.0, 'subtotal': 50.0, 'descuento_linea': 10, 'descuento_linea_tipo': 'percentage'},
        {'nombre': 'Filtro de aceite PH8A', 'sku': 'FIL-008', 'imagen': '', 'cantidad': 1, 'precio': 15.5, 'subtotal': 15.5},
        {'nombre': 'Bujia NGK BKR6E', 'sku': 'BUJ-006', 'imagen': '', 'cantidad': 4, 'precio': 10.0, 'subtotal': 40.0},
        {'nombre': 'Refrigerante 1L', 'sku': 'REF-001', 'imagen': '', 'cantidad': 1, 'precio': 20.0, 'subtotal': 20.0},
      ],
      'nota': 'Entrega inmediata en tienda',
      'link': '/sells/987',
    },
  });
}

void main() {
  test('tipoDeFicha y comentariosDe reconocen venta_pos', () {
    final f = _fichaVentaPos();
    expect(tipoDeFicha(f), TipoFicha.ventaPos);
    final com = comentariosDe(f);
    expect(com, isNotNull);
    expect(com!.tipo, 'venta_pos');
    expect(com.id, 987);
    expect(com.titulo, 'Factura FAC-00987 · Carlos Perez');
  });

  testWidgets('TarjetaVentaPos pinta datos principales y abre hoja completa', (tester) async {
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));
    final f = _fichaVentaPos();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaVentaPos(
              ficha: f,
              c: ContextoFicha(api: api, mensajeId: 55, conv: 10),
              comentar: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Factura POS'), findsOneWidget);
    expect(find.text('FAC-00987'), findsOneWidget);
    expect(find.text('Pagada'), findsOneWidget);
    expect(find.textContaining('Carlos Perez'), findsOneWidget);
    expect(find.textContaining('0414-5550199'), findsOneWidget);
    expect(find.textContaining('Gastado:'), findsOneWidget);
    expect(find.textContaining('BICENTENARIO MOTORS'), findsOneWidget);
    expect(find.text('4 ítems'), findsOneWidget);
    expect(find.text('+1 producto(s) más'), findsOneWidget);
    expect(find.text('↩️ Devolver'), findsOneWidget);

    await tester.tap(find.text('Ver factura completa'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Av. Bolívar Local 4'), findsOneWidget);
    expect(find.textContaining('Total gastado histórico'), findsOneWidget);
    expect(find.textContaining('Refrigerante 1L'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('↩️ Devolver esta factura'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('PAGOS REGISTRADOS'), findsOneWidget);
    expect(find.textContaining('Entrega inmediata en tienda'), findsOneWidget);
    expect(find.text('↩️ Devolver esta factura'), findsOneWidget);
  });

  testWidgets('TarjetaVentaPos muestra marca C de Cashea, inicial 40%, asume 60% y referencias reales', (tester) async {
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));
    final f = FichaAccion.fromJson({
      'clave': 'venta_pos',
      'entidad_tipo': 'venta_pos',
      'entidad_id': 173657,
      'estado': 'PAGADA',
      'snapshot': {
        'tipo': 'venta_pos',
        'formato': 'venta_pos',
        'transaction_id': 173657,
        'folio': '129877',
        'fecha': '26/11/2026 02:41 PM',
        'tienda': 'KIN-KIN MOTORS',
        'cliente': 'Luis Rojas',
        'estado_pago': 'paid',
        'estado': 'PAGADA',
        'estado_label': 'Cashea',
        'es_cashea': true,
        'cashea': {
          'inicial_monto': 39.43,
          'inicial_pct': 40,
          'financiado_monto': 59.15,
          'financiado_pct': 60,
          'orden': '253741272',
        },
        'total': 98.58,
        'total_bs': 36448.0,
        'tasa': 924.35,
        'items_count': 1,
        'pagos': [
          {'metodo': 'custom_pay_1', 'etiqueta': 'Cashea', 'es_cashea': true, 'rol_pago': 'cashea', 'monto': 59.15, 'referencia': '253741272'},
          {'metodo': 'card', 'etiqueta': 'Tarjeta / Punto', 'es_cashea': false, 'rol_pago': 'inicial', 'monto': 39.43, 'monto_bs': 36448.0, 'referencia': '1136', 'punto_venta': 'MERCANTIL 1'},
        ],
        'items': [
          {'nombre': 'Batería Duncan 950', 'sku': 'BAT-950', 'cantidad': 1, 'precio': 98.58, 'subtotal': 98.58},
        ],
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaVentaPos(
              ficha: f,
              c: ContextoFicha(api: api, mensajeId: 90, conv: 10),
              comentar: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    expect(find.text('C'), findsAtLeastNWidgets(2));
    expect(find.text('Pago con Cashea'), findsOneWidget);
    expect(find.text('Inicial pagada (40%)'), findsOneWidget);
    expect(find.text('Asume Cashea (60%)'), findsOneWidget);
    expect(find.textContaining('Orden: 253741272'), findsOneWidget);
    expect(find.textContaining('Ref: 1136'), findsOneWidget);
    expect(find.text('MERCANTIL 1'), findsOneWidget);
    expect(find.text('Custom pay 1'), findsNothing);
  });

  testWidgets('En burbuja móvil angosta los botones Ver factura, Devolver y Comentar quedan alineados y sin aplastarse', (tester) async {
    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));
    final f = _fichaVentaPos();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: 260,
                child: TarjetaVentaPos(
                  ficha: f,
                  c: ContextoFicha(api: api, mensajeId: 55, conv: 10),
                  comentar: BotonComentarios(
                    info: const InfoComentarios(conteo: 0, sinLeer: 0, autores: []),
                    alTocar: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rVer = tester.getRect(find.byKey(const ValueKey('vpos_ver_987')));
    final rDev = tester.getRect(find.byKey(const ValueKey('vpos_devolver_987')));
    final rCom = tester.getRect(find.byType(BotonComentarios));

    // Ver factura completa no se aplasta ni se estira verticalmente en 20 líneas
    expect(rVer.width, greaterThan(200));
    expect(rVer.height, lessThan(56));
    expect(rDev.width, greaterThan(200));
    expect(rDev.height, lessThan(56));
    expect(rCom.width, greaterThan(200));
    expect(rCom.height, lessThan(60));

    // Alineados verticalmente en columna con bordes coincidentes y sin huecos grandes
    expect((rVer.left - rDev.left).abs(), lessThan(1));
    expect((rVer.right - rDev.right).abs(), lessThan(1));
    expect((rVer.left - rCom.left).abs(), lessThan(1));
    expect((rVer.right - rCom.right).abs(), lessThan(1));
    expect(rDev.top - rVer.bottom, inInclusiveRange(4, 14));
    expect(rCom.top - rDev.bottom, inInclusiveRange(0, 14));
  });
}
