import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/catalogo_chat.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/ui/filtro_de_lista.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Categoría, Marca y Referencia en la app (6 nov 2026), como los filtros del POS web (`pos_sidebar`).
void main() {
  group('El pedido', () {
    test('los filtros viajan como en el POS web, y categoría y referencia se quitan una a la otra', () async {
      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        return respuestaJson({'success': true, 'productos': [], 'pagina': 1, 'hay_mas': false});
      }));
      final e = PosEstado(api: api, tipo: 'pedido', espera: Duration.zero)..ubicacion = 3;
      Map<String, String> ultima() => pedidas.last.queryParameters;

      e.ponerFiltro(categoria: '7');
      await pumpEventQueue();
      expect(ultima()['category_id'], '7');
      expect(e.conFiltros, isTrue);

      e.ponerFiltro(referencia: '9');
      await pumpEventQueue();
      expect(ultima()['category_id'], '9', reason: 'la referencia viaja por el mismo campo');
      expect(e.filtroCategoria, isEmpty, reason: 'elegir una quita la otra');

      e.ponerFiltro(marca: 'sin_marca');
      await pumpEventQueue();
      expect(ultima()['brand_id'], 'sin_marca');
      expect(ultima()['category_id'], '9', reason: 'la marca se suma');

      e.ponerFiltro(referencia: '');
      e.ponerFiltro(marca: '');
      await pumpEventQueue();
      expect(ultima().containsKey('category_id'), isFalse);
      expect(ultima().containsKey('brand_id'), isFalse);
      expect(e.conFiltros, isFalse);
    });

    testWidgets('salen los tres botones, y una solicitud de material no los lleva', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final pedidas = <Uri>[];
      Api apiCon(Map<String, dynamic>? filtros) => Api(cliente: MockClient((r) async {
            pedidas.add(r.url);
            if (r.url.path.endsWith('/pos/inicio')) {
              return respuestaJson({
                'success': true,
                'tipo': 'pedido',
                'nombre': 'Nuevo pedido',
                'ubicaciones': [
                  {'id': 3, 'nombre': 'GHM Maturín'},
                ],
                'ubicacion': 3,
                'cambia_ubicacion': false,
                'filtros': filtros,
              });
            }
            return respuestaJson({'success': true, 'productos': [], 'pagina': 1, 'hay_mas': false});
          }));

      await tester.pumpWidget(MaterialApp(
        home: PosSolicitudPantalla(
          api: apiCon({
            'categorias': [
              {'id': 7, 'nombre': 'Aceites', 'detalle': ''},
            ],
            'marcas': [
              {'id': 'sin_marca', 'nombre': 'Sin marca', 'detalle': ''},
              {'id': 12, 'nombre': 'Voltex', 'detalle': ''},
            ],
            'referencias': [
              {'id': 9, 'nombre': 'ML-13', 'detalle': 'Filtros'},
            ],
          }),
          tipo: 'pedido',
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(BotonDeFiltro), findsNWidgets(3));

      await tester.tap(find.text('Marca'));
      await tester.pumpAndSettle();
      expect(find.text('Sin marca'), findsOneWidget);
      await tester.tap(find.text('Voltex'));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['brand_id'], '12');
      expect(find.text('Voltex'), findsOneWidget, reason: 'el botón dice lo elegido');
      expect(find.text('Nada con estos filtros en esta tienda.'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters.containsKey('brand_id'), isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: apiCon(null), tipo: 'pedido')));
      await tester.pumpAndSettle();
      expect(find.byType(BotonDeFiltro), findsNothing, reason: 'un servidor de antes o una solicitud de material no los trae');
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('la lista del filtro se busca, marca lo elegido y «Todas» lo quita', (tester) async {
    String? r = 'nada';
    const opciones = [
      OpcionDeFiltro(id: '4', nombre: 'ML-13', detalle: 'Filtros'),
      OpcionDeFiltro(id: '9', nombre: 'FGI-171', detalle: 'Aceites'),
    ];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => r = await elegirDeLista(context, titulo: 'Referencia', todas: 'Todas las referencias', opciones: opciones, elegida: '9'),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Todas las referencias'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget, reason: 'la elegida lleva su marca');

    await tester.enterText(find.byType(TextField), 'filtr');
    await tester.pump();
    expect(find.text('FGI-171'), findsNothing);
    expect(find.text('ML-13'), findsOneWidget, reason: 'también se busca por su categoría');

    await tester.tap(find.text('ML-13'));
    await tester.pumpAndSettle();
    expect(r, '4');

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Todas las referencias'));
    await tester.pumpAndSettle();
    expect(r, '', reason: 'vacío es sin filtro');
  });

  testWidgets('el catálogo del chat: marca y referencia viajan en el listado y en la ficha', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/catalogo/inicio')) {
        return respuestaJson({
          'success': true,
          'ubicaciones': [
            {
              'id': 8,
              'nombre': 'GHM Maturín',
              'detal': [
                {'k': 'pd1', 'label': 'Precio detal'},
              ],
              'mayor': [
                {'k': 'pm1', 'label': 'Precio mayor'},
              ],
            },
          ],
          'location_id': 8,
          'price_detal_type': 'pd1',
          'price_mayor_type': 'pm1',
          'categorias': [
            {'id': 1, 'nombre': 'Aceites'},
          ],
          'marcas': [
            {'id': 12, 'nombre': 'Voltex'},
          ],
          'referencias': [
            {'id': 9, 'nombre': 'ML-13', 'detalle': 'Filtros'},
          ],
          'label_detal': 'Precio detal',
          'label_mayor': 'Precio mayor',
        });
      }
      return respuestaJson({'data': [], 'current_page': 1, 'last_page': 1, 'total': 0, 'label_detal': 'Precio detal', 'label_mayor': 'Precio mayor'});
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => abrirCatalogoChat(context, api: api, conv: 77), child: const Text('abrir')),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    Map<String, String> listado() => pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos')).url.queryParameters;

    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marca'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voltex'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Referencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ML-13'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();

    expect(listado()['brand_ids'], '12');
    expect(listado()['category_ids'], '9', reason: 'la referencia viaja por el mismo campo que la categoría');
    expect(find.text('Filtros · 2'), findsOneWidget);
    expect(find.text('ML-13'), findsOneWidget, reason: 'su chip, para quitarla sin abrir la hoja');

    await tester.tap(find.text('ML-13'));
    await tester.pumpAndSettle();
    expect(listado().containsKey('category_ids'), isFalse);
    expect(listado()['brand_ids'], '12');
  });
}
