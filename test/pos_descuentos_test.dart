import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Los descuentos del POS en la app (0.7.2): el panel lo calcula el servidor (`App\PosApp\Descuentos`); la app manda
/// lo que eligió el cajero y se queda con el modo que el servidor devuelve, como las casillas de la web.
void main() {
  test('el modo que devuelve el servidor manda, lo escrito con otro modo se olvida y el cliente nuevo se avisa una vez', () async {
    final cuerpos = <Map<String, dynamic>>[];
    var modo = 'ninguno';
    final api = Api(cliente: MockClient((r) async {
      cuerpos.add(jsonDecode(r.body) as Map<String, dynamic>);
      return respuestaJson({
        'success': true,
        'lineas': [
          {'variation_id': 700, 'precio': 90, 'precio_lista': 100, 'total': 90},
        ],
        'total': 90,
        'descuentos': {
          'visible': true,
          'modos': ['ninguno', 'producto', 'general'],
          'modo': modo,
        },
      });
    }));
    final e = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 77};
    final l = LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite'}), 1);
    e.lineas.add(l);

    await e.recalcular();
    expect(cuerpos.last.containsKey('descuento_modo'), isFalse, reason: 'sin elegir, arranca como la web');
    expect(e.modoDescuento, 'ninguno');

    modo = 'producto';
    e.cambiarModoDescuento('producto');
    e.cambiarDto(l, 7.5);
    await e.recalcular();
    expect(cuerpos.last['descuento_modo'], 'producto');
    expect(cuerpos.last['lineas'], [
      {'variation_id': 700, 'cantidad': 1.0, 'dto_pct': 7.5},
    ]);

    // Contado + BCV: el servidor pasa a general y lo escrito por producto se olvida.
    modo = 'general';
    e.cambiarNegociacion(moneda: 'bcv');
    await e.recalcular();
    expect(e.modoDescuento, 'general');
    expect(l.dtoPct, isNull);
    e.cambiarDesc1(15);
    await e.recalcular();
    expect(cuerpos.last['desc1_pct'], 15);
    expect(cuerpos.last['lineas'], [
      {'variation_id': 700, 'cantidad': 1.0},
    ]);

    // Otro cliente: se avisa UNA vez y su Desc.2 vuelve al de la ficha.
    e.cambiarDesc2(3);
    e.elegirCliente({'id': 88});
    expect(e.desc2Pct, isNull);
    await e.recalcular();
    expect(cuerpos.last['cliente_nuevo'], isTrue);
    await e.recalcular();
    expect(cuerpos.last.containsKey('cliente_nuevo'), isFalse);

    // «Descuento: ON».
    e.cambiarAutomatico(true);
    await e.recalcular();
    expect(cuerpos.last['automatico'], isTrue);
    e.dispose();
  });

  test('la negociación nueva se avisa una vez, la modalidad del contado viaja y un modo olvida el descuento de la factura', () async {
    final cuerpos = <Map<String, dynamic>>[];
    var bloqueado = '';
    final api = Api(cliente: MockClient((r) async {
      cuerpos.add(jsonDecode(r.body) as Map<String, dynamic>);
      return respuestaJson({
        'success': true,
        'lineas': [
          {'variation_id': 700, 'precio': 100, 'precio_lista': 100, 'total': 100},
        ],
        'total': 100,
        'descuento': {'puede': true, 'pct': bloqueado.isEmpty ? 20 : 0, 'bloqueado': bloqueado.isEmpty ? null : bloqueado},
        'descuentos': {'visible': true, 'modos': ['ninguno', 'producto', 'general'], 'modo': bloqueado.isEmpty ? 'ninguno' : bloqueado},
      });
    }));
    final e = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 77};
    e.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite'}), 1));

    // Contado + BCV pasa a general al LLEGAR (30 oct 2026): la app lo avisa una sola vez.
    e.cambiarNegociacion(moneda: 'bcv');
    await e.recalcular();
    expect(cuerpos.last['negociacion_nueva'], isTrue);
    await e.recalcular();
    expect(cuerpos.last.containsKey('negociacion_nueva'), isFalse, reason: 'después se puede pasar a «Por producto»');

    // La modalidad del contado: una o ninguna, y con Crédito se limpia.
    e.cambiarModalidad('contado_oficina');
    await e.recalcular();
    expect(cuerpos.last['modalidad'], 'contado_oficina');
    expect(e.nombreModalidad, 'Contado oficina', reason: 'sin lista del servidor, la de la web');
    expect(e.modalidadConCobro, isTrue);
    e.cambiarModalidad('contado_oficina');
    expect(e.modalidad, '', reason: 'tocar la marcada la quita');
    e.cambiarModalidad('prepagado');
    e.cambiarNegociacion(condicion: 'credito');
    expect(e.modalidad, '');
    await e.recalcular();
    expect(cuerpos.last.containsKey('modalidad'), isFalse);
    e.cambiarNegociacion(condicion: 'contado');

    // El descuento de la factura no se suma a un modo: el servidor lo bloquea y la app lo olvida.
    e.cambiarDescuento(20);
    await e.recalcular();
    expect(cuerpos.last['descuento_pct'], 20);
    bloqueado = 'producto';
    e.cambiarModoDescuento('producto');
    await e.recalcular();
    expect(e.descuentoPct, 0, reason: 'con «Por producto», el de la factura vuelve a 0, como la web');
    await e.recalcular();
    expect(cuerpos.last.containsKey('descuento_pct'), isFalse);
    e.dispose();
  });

  testWidgets('Revisar: el modo, el Dto de la línea recortado a su máximo y el Desc.2 de pronto pago', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final carritos = <Map<String, dynamic>>[];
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
          'puede_descuento': false,
          'puede_dias': false,
        });
      }
      if (p.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {'variation_id': 700, 'nombre': 'Aceite 20W50', 'sku': 'A-1', 'tipo': 'single', 'precios': []},
          ],
        });
      }
      if (p.endsWith('/pos/clientes')) {
        return respuestaJson([
          {'id': 77, 'text': 'ZZ Bodega (GHM-1)'},
        ]);
      }
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      carritos.add(b);
      final modo = (b['descuento_modo'] ?? 'ninguno') as String;
      final l = (b['lineas'] as List).first as Map<String, dynamic>;
      final escrito = ((l['dto_pct'] ?? 0) as num).toDouble();
      final pct = modo == 'producto' ? (escrito > 5 ? 5.0 : escrito) : 0.0;
      final precio = 100 * (1 - pct / 100);
      return respuestaJson({
        'success': true,
        'lineas': [
          {
            'variation_id': 700,
            'cantidad': 1,
            'precio': precio,
            'precio_lista': 100,
            'total': precio,
            'marca': 'VOLTEX',
            'descuento': {'tipo': 'percentage', 'monto': pct},
            'dto': {'casilla': modo == 'producto', 'pct': pct, 'tope': 5, 'manual': l['dto_pct'] != null, 'origen': 'marca', 'propio': 5},
            'dto2': {'casilla': false, 'pct': 0, 'tope': 0},
            'opciones': [],
            'empaques': [],
          },
        ],
        'errores': [],
        'descuento': {'puede': false, 'pedido': 0, 'pct': 0, 'tope': 0, 'monto': 0},
        'descuentos': {
          'visible': true,
          'modos': ['ninguno', 'producto', 'general'],
          'modo': modo,
          'automatico': {'puede': true, 'activo': false},
          'desc1': {'visible': true, 'pct': 0, 'tope': 10, 'del_dia': false},
          'especial': {'activo': false, 'marcado': false, 'ficha': 0, 'tope': 0, 'pct': 0},
          'general_pct': 0,
          'excepciones': [],
          'pronto_pago': {'monto': modo == 'producto' ? 8 : 0, 'pct': null},
        },
        'subtotal': precio,
        'total': precio,
      });
    }));
    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'pedido', espera: Duration.zero)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    expect(find.text('Descuentos'), findsOneWidget);
    expect(find.text('Automático'), findsOneWidget);
    expect(find.text('Dto '), findsNothing, reason: 'sin modo no hay casilla en la línea');

    // Las casillas del contado (26 oct 2026, como la barra de la web): una o ninguna.
    expect(find.widgetWithText(ChoiceChip, 'Contado contra camión'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Contado oficina'));
    await tester.pumpAndSettle();
    expect(carritos.last['modalidad'], 'contado_oficina');
    expect(find.textContaining('Contado oficina · pago en divisas'), findsOneWidget);
    expect(find.text('Contado oficina: al agendarlo, facturación registra el cobro en CxC2.'), findsOneWidget);

    await tester.tap(find.text('Por producto'));
    await tester.pumpAndSettle();
    expect(carritos.last['descuento_modo'], 'producto');
    expect(find.text('Dto '), findsOneWidget);
    expect(find.text('  máx. 5 %'), findsOneWidget);

    final campo = find.descendant(of: find.ancestor(of: find.text('Dto '), matching: find.byType(Row)).first, matching: find.byType(TextField));
    await tester.enterText(campo, '20');
    await tester.pumpAndSettle();
    expect(carritos.last['lineas'], [
      {'variation_id': 700, 'cantidad': 1.0, 'dto_pct': 20},
    ]);
    expect(find.text('Se aplica 5 %: es lo más que permite este producto.'), findsOneWidget);
    expect(find.textContaining('Desc. 2 pronto pago: \$8,00'), findsOneWidget);
    // Los totales van debajo: la lista no los construye hasta bajar.
    await tester.scrollUntilVisible(find.text('Si paga a tiempo (Desc. 2)'), 200,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    expect(find.text('Si paga a tiempo (Desc. 2)'), findsOneWidget);
    expect(find.text('\$87,00'), findsOneWidget, reason: '95 menos los 8 del pronto pago');
  });
}
