import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/catalogo_chat.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/ui/filtro_de_lista.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  testWidgets('el catálogo del chat: checklist para varias categorías y varias marcas, referencia y exportación puntual', (tester) async {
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
            {'id': 2, 'nombre': 'Filtros'},
            {'id': 3, 'nombre': 'Baterías'},
          ],
          'marcas': [
            {'id': 12, 'nombre': 'Voltex'},
            {'id': 15, 'nombre': 'Venoco'},
            {'id': 18, 'nombre': 'Ferca'},
          ],
          'referencias': [
            {'id': 9, 'nombre': 'ML-13', 'detalle': 'Filtros'},
          ],
          'label_detal': 'Precio detal',
          'label_mayor': 'Precio mayor',
        });
      }
      if (r.url.path.endsWith('/catalogo/pdf') || r.url.path.endsWith('/catalogo/excel')) {
        return http.Response('%PDF-1.4 prueba', 200, headers: {'content-type': 'application/pdf'});
      }
      return respuestaJson({
        'data': [
          {
            'id': 501,
            'product_id': 50,
            'sub_sku': 'VX-2050',
            'product_name': 'Aceite Voltex 20W50',
            'brand_name': 'Voltex',
            'category_name': 'Aceites',
            'empaque': '1x6',
            'descripcion': 'Lubricante mineral multigrado de alta protección térmica.',
            'type': 'single',
            'es_promocion': 0,
            'stock': '10',
            'image_url': '/uploads/img/voltex_2050.jpg',
            'price_detal': 8.5,
            'price_mayor': 6.8,
          },
          {
            'id': 502,
            'product_id': 51,
            'sub_sku': 'VN-1540',
            'product_name': 'Aceite Venoco 15W40',
            'type': 'single',
            'es_promocion': 0,
            'stock': '6',
            'image_url': '',
            'price_detal': 9.0,
            'price_mayor': 7.2,
          },
        ],
        'current_page': 1,
        'last_page': 1,
        'total': 2,
        'label_detal': 'Precio detal',
        'label_mayor': 'Precio mayor',
      });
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

    // 1. Checklist directo de Categorías desde la barra superior: seleccionar varias categorías (1 y 2)
    await tester.tap(find.byKey(const ValueKey('cc_chip_categorias')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filtro_chk_1')));
    await tester.tap(find.byKey(const ValueKey('filtro_chk_2')));
    await tester.pumpAndSettle();
    expect(find.text('Aplicar (2 seleccionadas)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('filtro_checklist_aplicar')));
    await tester.pumpAndSettle();

    expect(listado()['category_ids'], '1,2');
    expect(find.byKey(const ValueKey('cc_cat_activa_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('cc_cat_activa_2')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('cc_chip_categorias')));
    expect(find.text('Categorías · 2'), findsOneWidget);

    // 2. Checklist directo de Marcas desde la barra superior: seleccionar varias marcas (12 y 15)
    await tester.ensureVisible(find.byKey(const ValueKey('cc_chip_marcas')));
    await tester.tap(find.byKey(const ValueKey('cc_chip_marcas')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filtro_chk_12')));
    await tester.tap(find.byKey(const ValueKey('filtro_chk_15')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filtro_checklist_aplicar')));
    await tester.pumpAndSettle();

    expect(listado()['category_ids'], '1,2');
    expect(listado()['brand_ids'], '12,15');
    await tester.ensureVisible(find.text('Filtros · 2'));
    expect(find.text('Filtros · 2'), findsOneWidget);

    // Quitar una sola categoría con su ✕ conserva la otra
    await tester.ensureVisible(find.byKey(const ValueKey('cc_cat_activa_1')));
    await tester.tap(find.byKey(const ValueKey('cc_cat_activa_1')));
    await tester.pumpAndSettle();
    expect(listado()['category_ids'], '2');

    // 3. Desde la hoja «Filtros»: elegir Referencia limpia las categorías pero conserva las marcas múltiples
    await tester.ensureVisible(find.text('Filtros · 2'));
    await tester.tap(find.text('Filtros · 2'));
    await tester.pumpAndSettle();
    expect(find.text('Voltex, Venoco'), findsOneWidget);
    await tester.tap(find.text('Referencia'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ML-13'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver productos'));
    await tester.pumpAndSettle();

    expect(listado()['brand_ids'], '12,15');
    expect(listado()['category_ids'], '9', reason: 'la referencia viaja por el mismo campo que las categorías');
    expect(find.text('ML-13'), findsOneWidget, reason: 'su chip, para quitarla sin abrir la hoja');

    await tester.tap(find.text('ML-13'));
    await tester.pumpAndSettle();
    expect(listado().containsKey('category_ids'), isFalse);
    expect(listado()['brand_ids'], '12,15');

    // 4. Tap en un producto abre su ficha con descripción, presentación e imagen en grande (y la casilla selecciona)
    await tester.tap(find.text('Aceite Voltex 20W50'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cc_detalle_imagen')), findsOneWidget);
    expect(find.byKey(const ValueKey('cc_detalle_presentacion')), findsOneWidget);
    expect(find.text('Presentación: 1x6'), findsWidgets);
    expect(find.byKey(const ValueKey('cc_detalle_descripcion')), findsOneWidget);
    expect(find.text('Lubricante mineral multigrado de alta protección térmica.'), findsOneWidget);

    // Tocar la imagen la abre en pantalla completa con zoom (VisorImagenes)
    await tester.tap(find.byKey(const ValueKey('cc_detalle_imagen')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // Desde la ficha o desde la casilla se puede seleccionar para exportar solo ese producto
    final tmp = Directory.systemTemp.createTempSync('catalogo_exp_test_');
    addTearDown(() {
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      } catch (_) {}
    });
    const canal = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (_) async => tmp.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
    Future<void> esperar(bool Function() listo) async {
      for (var i = 0; i < 100 && !listo(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    bool libre() => find.byIcon(Icons.ios_share_rounded).evaluate().isNotEmpty;

    await tester.tap(find.byKey(const ValueKey('cc_detalle_alternar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cc_exportar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cc_exportar_pdf')));
    await esperar(() => pedidos.any((r) => r.url.path.endsWith('/catalogo/pdf')) && libre());
    final pdfsAntes = pedidos.where((r) => r.url.path.endsWith('/catalogo/pdf')).toList();
    expect(pdfsAntes.length, 1);
    expect(pdfsAntes.single.url.queryParameters['variation_ids'], '501');

    // Segunda exportación del mismo filtro/selección reutiliza el archivo local en caché sin volver a pedir al servidor
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cc_exportar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cc_exportar_pdf')));
    await esperar(libre);
    expect(pedidos.where((r) => r.url.path.endsWith('/catalogo/pdf')).length, 1);
  });
}
