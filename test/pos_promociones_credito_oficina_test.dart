import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

/// El POS de la app con lo de la web del 7 nov 2026 (0.9.29): «Crédito oficina» en la Negociación y las promociones
/// agotadas o con material POP en el catálogo.
void main() {
  test('Crédito oficina viaja con Crédito, se limpia con Contado y sin la lista del servidor no se ofrece', () async {
    final cuerpos = <Map<String, dynamic>>[];
    final api = Api(cliente: MockClient((r) async {
      cuerpos.add(jsonDecode(r.body) as Map<String, dynamic>);
      return respuestaJson({'success': true, 'lineas': [], 'total': 0});
    }));
    final e = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)
      ..ubicacion = 3
      ..cliente = {'id': 77}
      ..inicio = {
        'negociacion': {
          'visible': true,
          'modalidades': [
            {'clave': 'prepagado', 'nombre': 'Prepagado'},
            {'clave': 'contado_oficina', 'nombre': 'Contado oficina'},
          ],
          'modalidades_credito': [
            {'clave': 'credito_oficina', 'nombre': 'Crédito oficina'},
          ],
        },
      };
    e.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Aceite'}), 1));

    expect(e.modalidadesDeLaCondicion.map((m) => m['clave']), ['prepagado', 'contado_oficina']);
    e.cambiarModalidad('credito_oficina');
    expect(e.modalidad, '', reason: 'con Contado, la del crédito no vale');

    e.cambiarNegociacion(condicion: 'credito');
    expect(e.modalidadesDeLaCondicion.map((m) => m['clave']), ['credito_oficina']);
    e.cambiarModalidad('credito_oficina');
    expect(e.creditoOficina, isTrue);
    expect(e.etiquetaNegociacion, 'Crédito oficina');
    await e.recalcular();
    expect(cuerpos.last['condicion'], 'credito');
    expect(cuerpos.last['modalidad'], 'credito_oficina');

    e.cambiarNegociacion(condicion: 'contado');
    expect(e.modalidad, '', reason: 'al volver a Contado se limpia');
    expect(e.etiquetaNegociacion, 'Contado');
    await e.recalcular();
    expect(cuerpos.last.containsKey('modalidad'), isFalse);

    // Un servidor de antes no manda la del crédito (y la borraría): no se ofrece.
    e.inicio = {
      'negociacion': {'visible': true},
    };
    e.cambiarNegociacion(condicion: 'credito');
    expect(e.modalidadesDeLaCondicion, isEmpty);
    e.cambiarModalidad('credito_oficina');
    expect(e.modalidad, '');
    e.dispose();
  });

  test('la tarjeta de la promoción lee del catálogo si está agotada, cuántas alcanzan y si lleva POP, y el borrador lo guarda', () {
    final p = ProductoPos.desde({'variation_id': 9, 'nombre': 'Promo', 'combo': true, 'combo_pop': true, 'combo_alcanza': 0, 'agotado': true});
    expect(p.comboPop, isTrue);
    expect(p.agotado, isTrue);
    expect(p.comboAlcanza, 0);
    final otra = ProductoPos.desde(p.paraBorrador());
    expect([otra.comboPop, otra.agotado, otra.comboAlcanza], [true, true, 0]);
  });

  testWidgets('la promoción agotada no entra y la que lleva POP enseña su tope y lo que le queda al cliente', (tester) async {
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
          'negociacion': {
            'visible': true,
            'condicion': 'contado',
            'moneda': 'divisa',
            'modalidades_credito': [
              {'clave': 'credito_oficina', 'nombre': 'Crédito oficina'},
            ],
          },
          'puede_descuento': false,
          'puede_dias': true,
        });
      }
      if (p.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {'variation_id': 801, 'nombre': 'Promo paila agotada', 'sku': 'P-1', 'tipo': 'combo', 'combo': true, 'precio_combo': 60, 'combo_alcanza': 0, 'agotado': true},
            {'variation_id': 802, 'nombre': 'Promo con gorra', 'sku': 'P-2', 'tipo': 'combo', 'combo': true, 'precio_combo': 45, 'combo_alcanza': 3, 'agotado': false, 'combo_pop': true},
          ],
        });
      }
      if (p.endsWith('/pos/clientes')) {
        return respuestaJson([
          {'id': 77, 'text': 'ZZ Bodega (GHM-1)'},
        ]);
      }
      if (p.endsWith('/pos/carrito')) {
        final b = jsonDecode(r.body) as Map<String, dynamic>;
        carritos.add(b);
        return respuestaJson({
          'success': true,
          'lineas': [
            for (final l in (b['lineas'] as List).cast<Map<String, dynamic>>())
              {
                'variation_id': l['variation_id'],
                'cantidad': l['cantidad'],
                'precio': 45,
                'precio_lista': 45,
                'total': 45,
                'opciones': [],
                'empaques': [],
                'aviso_combo': 'La promoción «Promo con gorra» lleva material POP: máximo 2 por cliente al mes, y a este cliente le quedan 2.',
              },
          ],
          'errores': [],
          'modalidad': b['modalidad'] ?? '',
          'subtotal': 45,
          'total': 45,
        });
      }
      return respuestaJson({'success': true, 'msg': 'Pedido registrado correctamente.'});
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<String>(builder: (_) => PosSolicitudPantalla(api: api, tipo: 'pedido', conv: 40, espera: Duration.zero)),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Promoción \$60,00'), findsOneWidget, reason: '«Combo» se llama «Promoción»');
    expect(find.text('Agotada'), findsOneWidget);
    expect(find.text('Alcanzan 3'), findsOneWidget);
    expect(find.text('Máx. 2 por cliente al mes'), findsOneWidget);

    await tester.tap(find.byTooltip('Agotada'));
    await tester.pumpAndSettle();
    expect(find.textContaining('está agotada en esta tienda'), findsOneWidget);
    expect(carritos, isEmpty, reason: 'la agotada no entra');

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();
    expect(carritos.last['lineas'], [
      {'variation_id': 802, 'cantidad': 1.0},
    ]);

    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega (GHM-1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('🎁 La promoción «Promo con gorra» lleva material POP'), findsOneWidget);

    // Crédito → «Oficina»: el aviso de Dirección y la modalidad al servidor.
    await tester.tap(find.text('Crédito'));
    await tester.pumpAndSettle();
    final oficina = find.widgetWithText(ChoiceChip, 'Oficina');
    await tester.ensureVisible(oficina);
    await tester.pumpAndSettle();
    await tester.tap(oficina);
    await tester.pumpAndSettle();
    expect(carritos.last['condicion'], 'credito');
    expect(carritos.last['modalidad'], 'credito_oficina');
    expect(find.textContaining('Crédito oficina: lo aprueba Dirección'), findsOneWidget);
  });
}
