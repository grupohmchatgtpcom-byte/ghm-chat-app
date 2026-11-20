import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// El detalle de `mi-panel/proceso/{id}` de un pedido que espera la verificación de negociación.
Map<String, dynamic> _detalle({Map<String, dynamic>? negociacion = const {'condicion': 'credito', 'moneda': 'bcv', 'base': 'Crédito · BCV'}, String nota = 'Precio acordado con el gerente', Object? costoPop}) => {
      'success': true,
      'id': 77,
      'status': 'pending_neg',
      'oficina': false,
      'resumen': {
        'subtotal': 158,
        'descuento': 7.5,
        'descuento_etiqueta': '5 %',
        'impuesto': 0,
        'envio': 0,
        'total': 150.5,
        'negociacion': negociacion,
        'nota': nota,
        'nota_interna': '',
        'costo_pop': costoPop,
      },
      'lineas': [
        {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 79, 'subtotal': 158, 'ok': false},
      ],
      'historial': [
        {'etapa': 'autorizado', 'label': 'Autorizado', 'quien': 'Gerente Monagas', 'cuando': '07/11 10:00', 'notas': ''},
      ],
      'fotos': {},
      'acciones': ['verificar_negociacion'],
    };

/// «Verificación de negociación» (7 nov 2026): después del gerente y antes de facturar, alguien con
/// `so.verificar_negociacion` mira si la negociación y la nota corresponden. Aprobada, pasa a facturación; rechazada,
/// queda denegada y el vendedor lo monta de nuevo, así que el motivo es obligatorio.
void main() {
  group('La línea de ocho pasos', () {
    test('manda el `paso_v2` del servidor', () {
      expect(pasoPedidoV2({'paso': 2, 'paso_v2': 2, 'estado': 'pending_neg'}), 2);
      expect(pasoPedidoV2({'paso': 2, 'paso_v2': 3, 'estado': 'ordered'}), 3);
    });

    test('una ficha guardada antes (solo `paso`, la de siete) se corre uno desde Facturado', () {
      expect(pasoPedidoV2({'paso': 1, 'estado': 'pending_auth'}), 1);
      expect(pasoPedidoV2({'paso': 2, 'estado': 'ordered'}), 3, reason: 'Autorizado de antes: ya no espera la verificación');
      expect(pasoPedidoV2({'paso': 3, 'estado': 'processed'}), 4);
      expect(pasoPedidoV2({'paso': 7, 'estado': 'completed'}), 8);
      expect(pasoPedidoV2({'paso': 0, 'estado': 'draft'}), 0);
    });

    test('la verificación de negociación es el tercero; el «Verificado» sigue siendo el de logística', () {
      expect(pasosPedido, hasLength(8));
      expect(pasosPedido[2], 'Negociación');
      expect(pasosPedido[5], 'Verificado');
    });
  });

  group('Los días de crédito (20 nov 2026)', () {
    test('a crédito con días: salen del final de `base` y van aparte', () {
      final r = diasDeCredito({'condicion': 'credito', 'moneda': 'divisa', 'base': 'Crédito · Divisa · 1 mes', 'dias_credito': 30, 'plazo': '1 mes'});
      expect(r.base, 'Crédito · Divisa');
      expect(r.plazo, '1 mes');
      expect(r.faltan, isFalse);
    });

    test('sin `plazo`, se arma con los días; una `base` sin ellos al final queda igual', () {
      final r = diasDeCredito({'condicion': 'credito', 'base': 'Crédito · BCV', 'dias_credito': '15', 'plazo': null});
      expect(r.base, 'Crédito · BCV');
      expect(r.plazo, '15 días');
      expect(diasDeCredito({'condicion': 'credito', 'base': 'Crédito · BCV', 'dias_credito': 1}).plazo, '1 día');
    });

    test('a crédito sin días: faltan, y `base` pierde su «⚠ sin días de crédito»', () {
      final r = diasDeCredito({'condicion': 'credito', 'base': 'Crédito · Divisa · ⚠ sin días de crédito', 'dias_credito': null, 'plazo': null});
      expect(r.base, 'Crédito · Divisa');
      expect(r.plazo, isEmpty);
      expect(r.faltan, isTrue);
    });

    test('de contado, o de un servidor que no manda `dias_credito`, queda como estaba', () {
      expect(diasDeCredito({'condicion': 'contado', 'base': 'Contado · Divisa'}), (base: 'Contado · Divisa', plazo: '', faltan: false));
      expect(diasDeCredito({'condicion': 'credito', 'base': 'Crédito · BCV'}), (base: 'Crédito · BCV', plazo: '', faltan: false));
    });
  });

  group('La hoja de la verificación', () {
    late List<http.Request> enviados;

    setUp(() => enviados = []);

    Future<void> abrir(WidgetTester tester, {Map<String, dynamic> detalle = const {}, Map<String, dynamic> pedido = const {}}) async {
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': true, 'msg': 'Listo'});
        }
        return respuestaJson(detalle.isEmpty ? _detalle() : detalle);
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute(
              builder: (_) => PasoPedidoPantalla(api: api, paso: PasoPedido.verificarNegociacion, pedidoId: 77, folio: 'PED-0077', pedido: pedido),
            )),
            child: const Text('abrir'),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    Future<void> esperarEnvio(WidgetTester tester) async {
      for (var i = 0; i < 100 && enviados.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
    }

    testWidgets('a crédito con sus días: el título sin repetirlos y su fila «Días de crédito»', (tester) async {
      await abrir(tester,
          detalle: _detalle(negociacion: {'condicion': 'credito', 'moneda': 'divisa', 'base': 'Crédito · Divisa · 15 días', 'dias_credito': 15, 'plazo': '15 días'}));
      expect(find.text('Crédito · Divisa'), findsOneWidget, reason: 'el título, sin los días');
      expect(find.text('Días de crédito'), findsOneWidget);
      expect(find.text('15 días'), findsOneWidget);
      expect(find.byKey(const ValueKey('verificar_sin_dias')), findsNothing);
    });

    testWidgets('a crédito sin días: el aviso en ámbar, y el título sin el «⚠ sin días» de las apps de antes', (tester) async {
      await abrir(tester,
          detalle: _detalle(negociacion: {'condicion': 'credito', 'moneda': 'divisa', 'base': 'Crédito · Divisa · ⚠ sin días de crédito', 'dias_credito': null, 'plazo': null}));
      expect(find.text('Crédito · Divisa'), findsOneWidget);
      expect(find.byKey(const ValueKey('verificar_sin_dias')), findsOneWidget);
      expect(find.textContaining('El vendedor no puso los días de crédito'), findsOneWidget);
      expect(find.text('Días de crédito'), findsNothing);
    });

    testWidgets('el historial del paso va del primer paso al último, como llega', (tester) async {
      await abrir(tester, detalle: {
        ..._detalle(),
        'historial': [
          {'etapa': 'solicitado', 'label': 'Pedido solicitado', 'quien': 'Ana Pérez', 'cuando': '07/11 09:30', 'notas': ''},
          {'etapa': 'autorizado', 'label': 'Autorizado', 'quien': 'Gerente Monagas', 'cuando': '07/11 10:00', 'notas': ''},
        ],
      });
      final ultimo = find.text('Autorizado · Gerente Monagas');
      await tester.scrollUntilVisible(ultimo, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.getTopLeft(find.text('Pedido solicitado · Ana Pérez')).dy, lessThan(tester.getTopLeft(ultimo).dy));
    });

    testWidgets('lo que se verifica va arriba: la negociación, el descuento, el total y la nota', (tester) async {
      await abrir(tester);
      expect(find.text('Verificación de negociación · PED-0077'), findsOneWidget);
      expect(find.text('🤝 Lo que se verifica'), findsOneWidget);
      expect(find.text('Crédito · BCV'), findsWidgets);
      expect(find.text('5 % · − \$7,50'), findsWidgets);
      expect(find.text('\$150,50'), findsWidgets);
      expect(find.textContaining('Precio acordado con el gerente'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('🤝 Lo que se verifica')).dy,
        lessThan(tester.getTopLeft(find.text('Productos')).dy),
        reason: 'los productos van después',
      );
      expect(find.text('Rechazar'), findsOneWidget);
      expect(find.text('✓ Negociación correcta'), findsOneWidget);
    });

    testWidgets('sin negociación lo dice, y sin nota también', (tester) async {
      await abrir(tester, detalle: _detalle(negociacion: null, nota: ''));
      expect(find.text('⚠ Sin negociación registrada'), findsOneWidget);
      expect(find.text('Sin nota de venta'), findsOneWidget);
    });

    testWidgets('una solicitud de POP no tiene negociación: va a 0 al cliente', (tester) async {
      await abrir(tester, detalle: _detalle(negociacion: null, costoPop: 12), pedido: const {'pop': true});
      expect(find.text('Solicitud de POP · 0 al cliente'), findsOneWidget);
      expect(find.text('⚠ Sin negociación registrada'), findsNothing);
    });

    testWidgets('aprobar la manda a facturación', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('✓ Negociación correcta'));
      await esperarEnvio(tester);
      expect(enviados.single.url.path, endsWith('/sales-order/77/verificar-negociacion'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget, reason: 'hecho, vuelve');
    });

    testWidgets('rechazar pide el motivo: sin él no se manda', (tester) async {
      await abrir(tester);
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text('Rechazar'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Confirmar rechazo'), findsOneWidget);

      await tester.tap(find.text('Confirmar rechazo'));
      await tester.pump();
      expect(find.text('Escribe el motivo del rechazo: el vendedor lo necesita para montarlo de nuevo.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tester.enterText(find.byType(TextField), 'El descuento no es el acordado');
      await tester.tap(find.text('Confirmar rechazo'));
      await esperarEnvio(tester);
      expect(enviados.single.url.path, endsWith('/sales-order/77/rechazar-negociacion'));
      expect(enviados.single.bodyFields['motivo'], 'El descuento no es el acordado');
    });
  });

  testWidgets('en el proceso: su paso, el botón y la hoja', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/proceso/inicio')) {
        return respuestaJson({
          'ok': true,
          'pasos': [
            {'clave': 'solicitados', 'titulo': 'Solicitados', 'ico': '📝', 'fondo': '#ede9fe', 'tono': '#6d28d9', 'ayuda': 'Pedidos que esperan aprobación', 'vistas': [{'clave': 'por_aprobar', 'nombre': 'Por aprobar', 'hecho': false}]},
            {
              'clave': 'negociacion',
              'titulo': 'Verificación de negociación',
              'ico': '🤝',
              'fondo': '#fae8ff',
              'tono': '#a21caf',
              'ayuda': 'La negociación y la nota, antes de facturar',
              'vistas': [
                {'clave': 'por_verificar_neg', 'nombre': 'Por verificar', 'hecho': false},
                {'clave': 'verificadas_neg', 'nombre': 'Verificadas', 'hecho': true},
              ],
            },
            {'clave': 'facturacion', 'titulo': 'Facturación', 'ico': '🧾', 'fondo': '#dcfce7', 'tono': '#15803d', 'ayuda': 'Aprobados, listos para facturar', 'vistas': [{'clave': 'por_facturar', 'nombre': 'Por facturar', 'hecho': false}]},
          ],
          'conteos': {
            'solicitados': {'por_aprobar': 0},
            'negociacion': {'por_verificar_neg': 2},
            'facturacion': {'por_facturar': 0},
          },
          'conv_propia': 40,
          'dias_hechos': 45,
          'max_fotos': 4,
          'periodos': [
            {'clave': 'todo', 'nombre': 'Todos'},
          ],
        });
      }
      if (p.endsWith('/proceso/datos')) {
        return respuestaJson({
          'success': true,
          'pedidos': [
            {
              'id': 77,
              'folio': 'PED-0077',
              'cliente': 'Ferretería El Tornillo',
              'vendedor': 'Ana Pérez',
              'total': 150.5,
              'fecha': '2026-11-07',
              'hace': 'Hoy',
              'estado': 'pending_neg',
              'estado_label': 'Verificación de negociación',
              'paso': 2,
              'denegado': false,
              'tipo': null,
              'mora': false,
              'devuelto': null,
              'factura': null,
              'fotos': {},
              'acciones': ['verificar_negociacion'],
            },
          ],
          'desde': 0,
          'hay_mas': false,
          'conteos': {
            'negociacion': {'por_verificar_neg': 2},
          },
          'conteos_vista': null,
        });
      }
      return respuestaJson(_detalle());
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Verificación de negociación'), findsOneWidget);

    await tester.tap(find.text('Verificación de negociación'));
    await tester.pumpAndSettle();
    expect(find.text('PED-0077'), findsOneWidget);
    expect(find.text('🤝 Verificar negociación'), findsOneWidget);

    await tester.tap(find.text('🤝 Verificar negociación'));
    await tester.pumpAndSettle();
    expect(find.text('Verificación de negociación · PED-0077'), findsOneWidget);
    expect(find.text('🤝 Lo que se verifica'), findsOneWidget);
  });
}
