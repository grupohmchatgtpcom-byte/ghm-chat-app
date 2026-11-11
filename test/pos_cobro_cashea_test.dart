import 'dart:convert';
import 'dart:math' as math;

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_cobro.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Cobrar con Cashea en el POS de la app (0.9.36), como el modal de la web (`pos.js`, «VENTA CASHEA») y con el bloque
/// `cobro.cashea` del contrato: el método es un candado, entra con el 60 % y la inicial «sin tocar» se rehace con el
/// resto, no pasa del tope al teclear ni baja del piso al salir del campo, y sin el bloque (producción de hoy) Cashea es
/// un método más.

const _sinPrecio = '«Aceite 20W50» no tiene precio Cashea en PD1';
const _aCredito = 'En esta tienda no se cobra con Cashea: vende a crédito.';
const _orden = 'Escribe el N.º de orden Cashea: solo números, mínimo 9 dígitos, sin espacios.';

double _r2(double v) => (v * 100).round() / 100;

/// El carrito con el cobro como lo calcularía `App\PosApp\Cobro` con el contrato: tasa 40, efectivo en $, «Bs efectivo»
/// en Bs y Cashea (`custom_pay_1`) en $ con su N.º de orden. Los bloqueos de Cashea son los de `VentaCashea::validarVenta`,
/// en su orden, y salen con cualquier fila Cashea (aunque su monto sea 0), como el `es_cashea` del modo Cashea de la web.
Map<String, dynamic> _carrito(
  Map<String, dynamic> b, {
  double total = 70.5,
  bool conCashea = true,
  bool disponible = true,
  List<String> motivos = const [],
}) {
  const tasa = 40.0;
  final pagos = <Map<String, dynamic>>[];
  var financia = 0.0;
  var hayCashea = false;
  var orden = '';
  var i = 0;
  for (final p in (b['pagos'] as List? ?? const [])) {
    final m = p as Map<String, dynamic>;
    final monto = (m['monto'] as num).toDouble();
    final enBs = m['metodo'] == 'custom_pay_2';
    final usd = enBs ? _r2(monto / tasa) : monto;
    if (m['metodo'] == 'custom_pay_1') {
      hayCashea = true;
      financia += usd;
      orden = (m['referencia'] ?? '') as String;
    }
    if (monto > 0) pagos.add({'indice': i, 'metodo': m['metodo'], 'monto': monto, 'usd': usd, 'tasa': enBs ? tasa : null});
    i++;
  }
  final pagado = _r2(pagos.fold<double>(0, (a, p) => a + (p['usd'] as num).toDouble()));
  final falta = _r2(total - pagado);
  final maximo = _r2(total * 0.6);
  final minimo = _r2(total * 0.1);
  final cents = (financia * 100).round();
  final bloqueos = <String>[
    if (falta > 0) 'No se permite finalizar con saldo pendiente.',
    if (conCashea && hayCashea) ...[
      if (!disponible) ...motivos,
      if (cents <= 0)
        'Una venta Cashea necesita el monto que financia Cashea'
      else if (financia >= total)
        'El cliente tiene que dar una inicial: el monto Cashea debe ser menor que el total'
      else if (cents > (maximo * 100).round() + 1)
        'Cashea financia como máximo el 60 %: el cliente da el resto de inicial'
      else if (cents < (minimo * 100).round() - 1)
        'Cashea financia como mínimo el 10 %: baja la inicial o cobra sin Cashea',
      if (cents > 0 && !RegExp(r'^\d{9,80}(/\d{9,80})*$').hasMatch(orden)) _orden,
    ],
  ];
  return {
    'success': true,
    'lineas': [
      {'variation_id': 700, 'cantidad': 3, 'precio': _r2(total / 3), 'precio_lista': _r2(total / 3), 'total': total, 'tipo_precio': 'pd1', 'opciones': [], 'empaques': []},
    ],
    'errores': [],
    'avisos_stock': [],
    'descuento': {'puede': false, 'pedido': 0, 'pct': 0, 'tope': 0, 'monto': 0},
    'subtotal': total,
    'total': total,
    'dias': 0,
    'cobro': {
      'tasa': tasa,
      'total': total,
      'total_bs': _r2(total * tasa),
      'pagos': pagos,
      'pagado': pagado,
      'faltante': falta > 0 ? falta : 0,
      'sobrante': falta < 0 ? -falta : 0,
      'estado': falta > 0 ? 'falta' : (falta < -0.05 ? 'sobra' : 'exacto'),
      'bloqueos': bloqueos,
      'avisos': [],
      'metodos': [
        {'clave': 'cash', 'nombre': 'Efectivo \$', 'en_bs': false, 'campo': null},
        {'clave': 'custom_pay_2', 'nombre': 'Bs efectivo', 'en_bs': true, 'campo': null},
        {
          'clave': 'custom_pay_1',
          'nombre': 'Cashea',
          'en_bs': false,
          'campo': 'transaction_no_1',
          'campo_nombre': 'N.º de orden Cashea',
          'referencia_obligatoria': true,
          if (conCashea) 'ayuda': 'Solo números, mínimo 9 dígitos, sin espacios (varias: con «/»).',
        },
      ],
      'puntos': [],
      'puede': {'credito': false, 'remanente': false, 'anticipo': false, 'ver_bs': true},
      if (conCashea)
        'cashea': {
          'metodo': 'custom_pay_1',
          'disponible': disponible,
          'motivos': motivos,
          'pct_maximo': 60,
          'pct_minimo': 10,
          'maximo': maximo,
          'minimo': minimo,
          'propuesto': maximo,
          'financia': _r2(financia),
          'inicial': _r2(math.max(0, total - financia)),
        },
    },
  };
}

PosEstado _venta(Api api) => PosEstado(api: api, tipo: 'venta', espera: Duration.zero)
  ..ubicacion = 3
  ..cliente = {'id': 1, 'text': 'Cliente genérico'}
  ..lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite 20W50'}), 3));

Api _api({double Function()? total, bool conCashea = true, bool disponible = true, List<String> motivos = const [], List<Map<String, dynamic>>? guardados}) =>
    Api(cliente: MockClient((r) async {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      if (r.url.path.endsWith('/pos/guardar')) {
        guardados?.add(b);
        return respuestaJson({
          'success': true,
          'msg': 'Venta añadida',
          'venta': {'id': 9002, 'folio': '0002', 'total': total?.call() ?? 70.5, 'url': ''},
        });
      }
      return respuestaJson(_carrito(b, total: total?.call() ?? 70.5, conCashea: conCashea, disponible: disponible, motivos: motivos));
    }));

/// La venta con el efectivo que abrió el cobro (lo que faltaba, «sin tocar») y, si se pide, Cashea.
Future<PosEstado> _conEfectivo(Api api, {bool cashea = false}) async {
  final e = _venta(api);
  await e.recalcular();
  e.agregarPago('cash');
  await e.recalcular();
  if (cashea) {
    e.agregarPago('custom_pay_1');
    await e.recalcular();
  }
  return e;
}

List<List<Object?>> _filas(PosEstado e) => [for (final p in e.pagos) [p.metodo, p.monto]];

void main() {
  group('El estado del cobro', () {
    test('sin «cobro.cashea» (producción de hoy) Cashea es un método más, como hasta la 0.9.35', () async {
      final e = await _conEfectivo(_api(conCashea: false));
      expect(e.cashea, isNull);
      expect(e.esCashea('custom_pay_1'), isFalse);
      expect(e.agregarPago('custom_pay_1'), isTrue);
      expect(_filas(e), [
        ['cash', 70.5],
        ['custom_pay_1', null],
      ], reason: 'entra con lo que falta (nada), sin 60 % y sin tocar el efectivo');
      await e.recalcular();
      e.dispose();
    });

    test('Cashea entra con lo propuesto (el 60 %) y la inicial «sin tocar» se rehace con el resto', () async {
      final e = await _conEfectivo(_api());
      expect(e.esCashea('custom_pay_1'), isTrue);
      expect(e.casheaDisponible, isTrue);
      expect(e.pagos.single.auto, isTrue, reason: 'la fila que abre el cobro la pone la app');

      expect(e.agregarPago('custom_pay_1'), isTrue);
      expect(_filas(e), [
        ['cash', 28.2],
        ['custom_pay_1', 42.3],
      ]);
      await e.recalcular();
      expect(e.casheaFinancia, 42.3);
      expect(e.casheaInicial, 28.2);
      expect(e.pctDelTotal(e.casheaFinancia), 60);
      expect(e.cobro['estado'], 'exacto');
      expect(e.agregarPago('custom_pay_1'), isFalse, reason: 'una sola fila Cashea: el tope se mide sobre la suma');
      expect(e.pagos, hasLength(2));
      e.dispose();
    });

    test('teclear más del 60 % vuelve al tope y lo dice; debajo del 10 % sube al piso solo al salir del campo', () async {
      final e = await _conEfectivo(_api(), cashea: true);
      final efectivo = e.pagos.first;
      final cashea = e.pagoCashea!;
      final antes = cashea.version;

      e.cambiarPago(cashea, monto: 50);
      expect(cashea.monto, 42.3);
      expect(cashea.version, greaterThan(antes), reason: 'la pantalla repinta el campo con el tope');
      expect(e.avisoCobro, 'Cashea financia como máximo el 60 % (\$42,30): el cliente da el resto de inicial.');
      expect(efectivo.monto, 28.2);
      e.avisoCobro = null;

      e.cambiarPago(cashea, monto: 42.31);
      expect(cashea.monto, 42.31, reason: 'un centavo de tolerancia, como VentaCashea::errorTope');
      expect(e.avisoCobro, isNull);

      e.cambiarPago(cashea, monto: 5);
      expect(cashea.monto, 5, reason: 'el piso no se aplica al teclear: el «5» de «50» quedaría debajo');
      expect(efectivo.monto, 65.5, reason: 'la inicial sin tocar sigue a lo que financia Cashea');
      e.alSalirDelMonto(cashea);
      expect(cashea.monto, 7.05);
      expect(e.avisoCobro, 'Cashea financia como mínimo el 10 % (\$7,05): baja la inicial o cobra sin Cashea.');
      expect(efectivo.monto, 63.45);

      e.avisoCobro = null;
      e.alSalirDelMonto(efectivo);
      expect(e.avisoCobro, isNull, reason: 'el piso es solo de la fila Cashea');
      await e.recalcular();
      e.dispose();
    });

    test('una fila que escribió el cajero no se toca: solo la «sin tocar» sigue a Cashea', () async {
      final e = await _conEfectivo(_api());
      final efectivo = e.pagos.single;
      e.cambiarPago(efectivo, monto: 30);
      expect(efectivo.auto, isFalse);
      await e.recalcular();
      e.agregarPago('custom_pay_1');
      expect(_filas(e), [
        ['cash', 30.0],
        ['custom_pay_1', 42.3],
      ]);
      await e.recalcular();
      expect(e.cobro['estado'], 'sobra', reason: r'30 + 42,30 pasa del total: lo dice el resumen, no se corrige solo');
      e.dispose();
    });

    for (final caso in [
      (titulo: 'una línea sin precio Cashea', motivos: const [_sinPrecio]),
      (titulo: 'una tienda que vende a crédito', motivos: const [_aCredito]),
    ]) {
      test('con ${caso.titulo} no se puede elegir Cashea, ni agregarlo ni pasar una fila a él, y dice por qué', () async {
        final e = await _conEfectivo(_api(disponible: false, motivos: caso.motivos));
        expect(e.esCashea('custom_pay_1'), isTrue);
        expect(e.casheaDisponible, isFalse);
        expect(e.motivosCashea, caso.motivos);
        expect(e.agregarPago('custom_pay_1'), isFalse);
        expect(e.cambiarMetodo(e.pagos.single, 'custom_pay_1'), isFalse);
        expect(_filas(e), [
          ['cash', 70.5],
        ]);
        e.dispose();
      });
    }

    test('si cambia el total, Cashea vuelve al 60 % del total nuevo; con el mismo total se respeta lo tecleado', () async {
      var total = 70.5;
      final cuerpos = <Map<String, dynamic>>[];
      final e = await _conEfectivo(Api(cliente: MockClient((r) async {
        final b = jsonDecode(r.body) as Map<String, dynamic>;
        cuerpos.add(b);
        return respuestaJson(_carrito(b, total: total));
      })), cashea: true);
      final efectivo = e.pagos.first;
      final cashea = e.pagoCashea!;
      e.cambiarPago(cashea, monto: 30);
      expect(efectivo.monto, 40.5);
      await e.recalcular();
      expect(cashea.monto, 30, reason: 'el mismo total: se queda lo que tecleó');

      total = 100;
      final pedidosAntes = cuerpos.length;
      await e.recalcular();
      expect(cashea.monto, 60.0);
      expect(efectivo.monto, 40.0);
      expect(cuerpos.length, pedidosAntes + 2, reason: 'el cobro se vuelve a pedir con la fila Cashea nueva');
      expect((cuerpos.last['pagos'] as List).last, {'metodo': 'custom_pay_1', 'monto': 60.0});
      expect(e.casheaFinancia, 60.0);
      e.dispose();
    });

    test('en una venta Cashea, la inicial que pasa a Bs vuelve con lo que falta de ella, ya en Bs', () async {
      final e = await _conEfectivo(_api(), cashea: true);
      final inicial = e.pagos.first;
      expect(e.cambiarMetodo(inicial, 'custom_pay_2'), isTrue);
      expect(inicial.monto, 1128.0, reason: r'$28,20 a 40');
      await e.recalcular();
      expect(e.cobro['estado'], 'exacto');
      e.dispose();
    });

    test('quitar Cashea devuelve la inicial «sin tocar» al total; pasar la inicial a Cashea la deja sola, a pagar el resto', () async {
      final e = await _conEfectivo(_api(), cashea: true);
      e.quitarPago(e.pagoCashea!);
      expect(_filas(e), [
        ['cash', 70.5],
      ]);
      await e.recalcular();

      expect(e.cambiarMetodo(e.pagos.single, 'custom_pay_1'), isTrue);
      expect(_filas(e), [
        ['custom_pay_1', 42.3],
      ]);
      await e.recalcular();
      expect(e.cobro['faltante'], 28.2, reason: 'la inicial falta por cobrar');
      expect(e.casheaInicial, 28.2);
      e.dispose();
    });
  });

  group('La pantalla del cobro', () {
    Future<PosEstado> abrir(WidgetTester tester, Api api) async {
      // Alto de sobra: la lista del cobro construye solo lo que se ve, y los bloqueos van al final.
      tester.view.physicalSize = const Size(1170, 3900);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final e = _venta(api);
      await tester.pumpWidget(MaterialApp(home: PosCobroPantalla(estado: e, color: const Color(0xFFB45309))));
      await tester.pumpAndSettle();
      return e;
    }

    Future<void> elegirCashea(WidgetTester tester) async {
      await tester.tap(find.text('Agregar otro pago'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cobro_opcion_cashea')));
      await tester.pumpAndSettle();
    }

    testWidgets('cobrar con Cashea: la opción, el 60 %, el reparto, la orden y lo que se manda', (tester) async {
      final guardados = <Map<String, dynamic>>[];
      final e = await abrir(tester, _api(guardados: guardados));
      expect(find.text('70,50'), findsOneWidget, reason: 'el cobro abre con el efectivo por lo que falta');
      expect(find.byKey(const ValueKey('cobro_cashea_reparto')), findsNothing);

      await tester.tap(find.text('Agregar otro pago'));
      await tester.pumpAndSettle();
      final opcion = find.byKey(const ValueKey('cobro_opcion_cashea'));
      expect(opcion, findsOneWidget);
      expect(find.descendant(of: opcion, matching: find.text('Financia hasta el 60 % (\$42,30); el cliente da el resto de inicial.')), findsOneWidget);
      await tester.tap(opcion);
      await tester.pumpAndSettle();

      expect(find.text('42,30'), findsOneWidget, reason: 'Cashea entra con el 60 %');
      expect(find.text('28,20'), findsOneWidget, reason: 'y el efectivo queda de inicial');
      expect(find.text('Lo que financia Cashea'), findsOneWidget);
      expect(find.text('Cashea financia entre \$7,05 (10 %) y \$42,30 (60 %) del total; el resto es la inicial del cliente.'), findsOneWidget);
      final reparto = find.byKey(const ValueKey('cobro_cashea_reparto'));
      expect(find.descendant(of: reparto, matching: find.text('Financia Cashea')), findsOneWidget);
      expect(find.descendant(of: reparto, matching: find.text('\$42,30')), findsOneWidget);
      expect(find.descendant(of: reparto, matching: find.text('60 %')), findsOneWidget);
      expect(find.descendant(of: reparto, matching: find.text('Inicial del cliente')), findsOneWidget);
      expect(find.descendant(of: reparto, matching: find.text('\$28,20')), findsOneWidget);
      expect(find.descendant(of: reparto, matching: find.text('40 %')), findsOneWidget);

      // La orden: la pista del servidor, solo números y «/», y lo que dice store() si no vale.
      final orden = find.byKey(const ValueKey('cobro_cashea_orden'));
      expect(find.descendant(of: orden, matching: find.text('N.º de orden Cashea *')), findsOneWidget);
      expect(find.descendant(of: orden, matching: find.text('Solo números, mínimo 9 dígitos, sin espacios (varias: con «/»).')), findsOneWidget);
      expect(find.text(_orden), findsOneWidget);
      final finalizar = find.widgetWithText(FilledButton, 'Finalizar venta');
      expect(tester.widget<FilledButton>(finalizar).onPressed, isNull, reason: 'sin orden, store() no la deja pasar');
      await tester.enterText(orden, '12345678');
      await tester.pumpAndSettle();
      expect(find.text(_orden), findsOneWidget, reason: '8 dígitos no bastan');
      await tester.enterText(orden, '1234 5678-9');
      await tester.pumpAndSettle();
      expect(find.text('123456789'), findsOneWidget, reason: 'solo números y «/»');
      expect(find.text(_orden), findsNothing);
      expect(find.text('Cuadra con el total'), findsOneWidget);
      expect(tester.widget<FilledButton>(finalizar).onPressed, isNotNull);

      await tester.tap(finalizar);
      await tester.pumpAndSettle();
      expect(find.text('Venta registrada'), findsOneWidget);
      expect(guardados.single['pagos'], [
        {'metodo': 'cash', 'monto': 28.2},
        {'metodo': 'custom_pay_1', 'monto': 42.3, 'referencia': '123456789'},
      ]);
      expect(jsonEncode(guardados.single).contains('"precio"'), isFalse, reason: 'el teléfono no manda precios');
      expect(e.pagos, hasLength(2));
    });

    testWidgets('teclear más del 60 % vuelve al tope con su aviso, y debajo del 10 % sube al piso al salir del campo', (tester) async {
      await abrir(tester, _api());
      await elegirCashea(tester);
      final monto = find.byKey(const ValueKey('cobro_cashea_monto'));

      await tester.enterText(monto, '50');
      await tester.pump();
      expect(find.text('Cashea financia como máximo el 60 % (\$42,30): el cliente da el resto de inicial.'), findsOneWidget);
      expect(tester.widget<TextField>(monto).controller!.text, '42,30');
      await tester.pumpAndSettle();
      expect(find.text('28,20'), findsOneWidget);

      await tester.enterText(monto, '5');
      await tester.pumpAndSettle();
      expect(find.text('65,50'), findsOneWidget, reason: 'la inicial sin tocar sigue a Cashea');
      // Salir del campo con el ✓ del teclado.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(monto).controller!.text, '7,05');
      expect(find.text('63,45'), findsOneWidget);
      expect(find.text('Cashea financia como mínimo el 10 % (\$7,05): baja la inicial o cobra sin Cashea.'), findsOneWidget);
    });

    testWidgets('sin precio Cashea la opción sale apagada y nombra el producto; tocarla no agrega nada', (tester) async {
      final e = await abrir(tester, _api(disponible: false, motivos: const [_sinPrecio]));
      await tester.tap(find.text('Agregar otro pago'));
      await tester.pumpAndSettle();
      final opcion = find.byKey(const ValueKey('cobro_opcion_cashea'));
      expect(find.descendant(of: opcion, matching: find.text(_sinPrecio)), findsOneWidget);
      expect(tester.widget<ListTile>(find.descendant(of: opcion, matching: find.byType(ListTile))).onTap, isNull);
      await tester.tap(opcion);
      await tester.pumpAndSettle();
      expect(e.pagos, hasLength(1));
      expect(find.byKey(const ValueKey('cobro_cashea_reparto')), findsNothing);
    });

    testWidgets('en una tienda a crédito, la opción dice que ahí no se cobra con Cashea', (tester) async {
      await abrir(tester, _api(disponible: false, motivos: const [_aCredito]));
      await tester.tap(find.text('Agregar otro pago'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('cobro_opcion_cashea')), matching: find.text(_aCredito)), findsOneWidget);
    });

    testWidgets('sin el bloque del servidor, Cashea es un método más: sin 60 %, sin reparto y con la pista de siempre', (tester) async {
      final e = await abrir(tester, _api(conCashea: false));
      await tester.tap(find.text('Agregar otro pago'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cobro_opcion_cashea')), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, 'Cashea'));
      await tester.pumpAndSettle();
      expect(e.pagos.map((p) => p.metodo), ['cash', 'custom_pay_1']);
      expect(e.pagos.last.monto, isNull, reason: 'lo que falta, como hasta la 0.9.35: nada');
      expect(find.text('70,50'), findsOneWidget, reason: 'el efectivo no se toca');
      expect(find.byKey(const ValueKey('cobro_cashea_reparto')), findsNothing);
      expect(find.byKey(const ValueKey('cobro_cashea_orden')), findsNothing);
      expect(find.text('6 a 12 dígitos (varias: con «/»)'), findsOneWidget);
    });
  });
}
