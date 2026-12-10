import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/catalogo_chat.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/filtro_de_lista.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Future<void> _tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Map<String, dynamic> _inicioCatalogo({bool puedePedido = true}) => {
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
        {'id': 1, 'nombre': 'Lubricantes'},
      ],
      'marcas': [
        {'id': 12, 'nombre': 'Voltex'},
      ],
      'referencias': [],
      'vehiculos': {
        'Toyota': ['Corolla', 'Hilux'],
        'Ford': ['Fiesta'],
      },
      'anios': {'desde': 2005, 'hasta': 2026},
      'puede_pedido': puedePedido,
      'label_detal': 'Precio detal',
      'label_mayor': 'Precio mayor',
    };

Map<String, dynamic> _inicioPos({Map<String, dynamic>? vehiculos}) => {
      'success': true,
      'tipo': 'pedido',
      'nombre': 'Nuevo pedido',
      'ubicaciones': [
        {'id': 8, 'nombre': 'GHM Maturín'},
      ],
      'ubicacion': 8,
      'cambia_ubicacion': false,
      'filtros': {
        'categorias': [
          {'id': 7, 'nombre': 'Aceites', 'detalle': ''},
        ],
        'marcas': [
          {'id': 12, 'nombre': 'Voltex', 'detalle': ''},
        ],
        'referencias': [
          {'id': 'ref:ML-13', 'nombre': 'ML-13', 'detalle': ''},
        ],
        if (vehiculos != null) 'vehiculos': vehiculos,
        if (vehiculos != null) 'anios': {'desde': 2000, 'hasta': 2026},
      },
    };

void main() {
  tearDown(() => Apariencia.instancia.reiniciar());

  group('Catálogo tres modos y filtros por vehículo', () {
    testWidgets('cambia entre Productos, Ficha técnica y Por vehículo, usa hoja de vehículo y contadores', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioCatalogo());
        if (r.url.path.endsWith('/catalogo/vehiculos/bloque')) {
          return respuestaJson({'fichas': [], 'total': 0, 'desde': 0, 'corregida': ''});
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          final q = r.url.queryParameters;
          final modo = q['modo'] ?? 'productos';
          if (q['per_page'] == '1' && q['veh_modelo'] == 'Hilux') {
            return respuestaJson({
              'data': [],
              'current_page': 1,
              'last_page': 1,
              'total': 0,
              'motores': ['2.7L', '4.0L'],
            });
          }
          if (modo == 'filtros') {
            return respuestaJson({
              'data': [
                {
                  'id': 201,
                  'product_id': 21,
                  'sub_sku': 'PH-51515',
                  'product_name': 'Filtro Aceite Hilux',
                  'type': 'single',
                  'es_promocion': 0,
                  'stock': '9',
                  'image_url': '',
                  'price_detal': 14.0,
                  'price_mayor': 11.5,
                  'filtro_tipo': 'aceite',
                  'sirve_para': ['Toyota Hilux 2.7L (2006–2020)'],
                  'equivale_a': ['WIX 51515'],
                },
              ],
              'current_page': 1,
              'last_page': 1,
              'total': 45,
              'tipos': {'aceite': 4, 'aire': 2},
              if (q['veh_modelo'] == 'Hilux') 'motores': ['2.7L', '4.0L'],
              'label_detal': 'Precio detal',
              'label_mayor': 'Precio mayor',
            });
          }
          return respuestaJson({
            'data': [
              {
                'id': 101,
                'product_id': 11,
                'sub_sku': 'AC-1',
                'product_name': modo == 'ficha' ? 'Aceite Con Ficha PDF' : 'Aceite 20W50',
                'type': 'single',
                'es_promocion': 0,
                'stock': '5',
                'image_url': '',
                'price_detal': 12.5,
                'price_mayor': 10,
                if (modo == 'ficha') 'brochure_url': '/uploads/brochures/aceite.pdf',
              },
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 1,
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        return respuestaJson({'ok': true, 'total': 1});
      }));

      await tester.pumpWidget(MaterialApp(home: CatalogoChatPantalla(api: api, conv: 77)));
      await tester.pumpAndSettle();

      expect(find.text('Aceite 20W50'), findsOneWidget);

      // Modo Ficha técnica: manda modo=ficha y ficha_filter=con
      await _tocar(tester, find.byKey(const ValueKey('cc_modo_ficha')));
      final reqFicha = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos')).url.queryParameters;
      expect(reqFicha['modo'], 'ficha');
      expect(reqFicha['ficha_filter'], 'con');
      expect(find.text('Aceite Con Ficha PDF'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget);

      // Modo Por vehículo: muestra tipos con conteo, usos y hoja de vehículo
      await _tocar(tester, find.byKey(const ValueKey('cc_modo_filtros')));
      expect(find.text('Filtro Aceite Hilux'), findsOneWidget);
      expect(find.text('Aceite (4)'), findsOneWidget);
      expect(find.text('Aire (2)'), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_uso_liviano')), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_uso_industrial')), findsOneWidget);

      // Tocar chip de tipo y uso
      await _tocar(tester, find.byKey(const ValueKey('cc_tipo_aceite')));
      expect(pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos')).url.queryParameters['tipo'], 'aceite');
      await _tocar(tester, find.byKey(const ValueKey('cc_uso_liviano')));
      expect(pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos')).url.queryParameters['uso'], 'liviano');

      // Abrir hoja de vehículo, elegir Toyota -> Hilux -> Motor 2.7L -> Año 2015 -> Referencia WIX-51515
      await _tocar(tester, find.byKey(const ValueKey('cc_filtros_vehiculo')));
      await _tocar(tester, find.byKey(const ValueKey('fv_marca')));
      await _tocar(tester, find.text('Toyota'));
      await _tocar(tester, find.byKey(const ValueKey('fv_modelo')));
      await _tocar(tester, find.text('Hilux'));
      await _tocar(tester, find.byKey(const ValueKey('fv_motor')));
      await _tocar(tester, find.text('2.7L'));
      await _tocar(tester, find.byKey(const ValueKey('fv_anio')));
      await tester.scrollUntilVisible(find.text('2015'), 120, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      await _tocar(tester, find.text('2015'));
      await tester.enterText(find.byKey(const ValueKey('fv_referencia')), 'WIX-51515');
      await tester.pumpAndSettle();
      await _tocar(tester, find.byKey(const ValueKey('fv_aplicar')));

      final reqVeh = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos') && r.url.queryParameters['per_page'] == '50').url.queryParameters;
      expect(reqVeh['modo'], 'filtros');
      expect(reqVeh['veh_marca'], 'Toyota');
      expect(reqVeh['veh_modelo'], 'Hilux');
      expect(reqVeh['veh_motor'], '2.7L');
      expect(reqVeh['veh_anio'], '2015');
      expect(reqVeh['referencia'], 'WIX-51515');
      expect(find.byKey(const ValueKey('cc_nota_vehiculo')), findsOneWidget);

      // Publicar todos reenvía modo y parámetros de vehículo
      await _tocar(tester, find.byKey(const ValueKey('cc_todos')));
      await _tocar(tester, find.byKey(const ValueKey('cc_enviar')));
      await _tocar(tester, find.text('Publicar en el chat'));
      final pub = pedidos.lastWhere((r) => r.url.path.endsWith('/ajax/catalogo_publicar'));
      expect(pub.bodyFields['modo'], 'filtros');
      expect(pub.bodyFields['veh_marca'], 'Toyota');
      expect(pub.bodyFields['veh_modelo'], 'Hilux');
      expect(pub.bodyFields['tipo'], 'aceite');
    });

    testWidgets('sugerencias en modo filtros, vista en lista y detalle técnico con ficha de filtro', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioCatalogo());
        if (r.url.path.endsWith('/catalogo/vehiculos/sugerencias')) {
          return respuestaJson({
            'sugerencias': [
              {'label': 'Toyota Hilux 2015', 'sub': 'Vehículo', 'q': 'Toyota Hilux'},
            ],
          });
        }
        if (r.url.path.endsWith('/catalogo/vehiculos/ficha')) {
          return respuestaJson({
            'ficha': {
              'id': 91,
              'codigo': 'FA-201',
              'tipo': 'aire',
              'uso': 'liviano',
              'aplicacion': 'Toyota Hilux 2.7',
              'medidas': {'Altura': '180 mm', 'Diámetro ext.': '95 mm'},
              'productos': [
                {'id': 201, 'nombre': 'Filtro Aire Hilux', 'precio': r'$18.00', 'stock': '4'},
              ],
            },
          });
        }
        if (r.url.path.endsWith('/catalogo/vehiculos/bloque')) {
          return respuestaJson({'fichas': [], 'total': 0, 'desde': 0, 'corregida': ''});
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({
            'data': [
              {
                'id': 201,
                'product_id': 21,
                'sub_sku': 'FA-201',
                'product_name': 'Filtro Aire Hilux',
                'type': 'single',
                'es_promocion': 0,
                'stock': '4',
                'image_url': '',
                'price_detal': 18.0,
                'price_mayor': 15.0,
                'filtro_tipo': 'aire',
                'sirve_para': ['Toyota Hilux 2.7L (2010–2020)'],
                'equivale_a': ['FRAM CA10242'],
                'brochure_url': '/uploads/brochures/fa201.pdf',
              },
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 1,
            'tipos': {'aire': 1},
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        return respuestaJson({'ok': true});
      }));

      await tester.pumpWidget(MaterialApp(home: CatalogoChatPantalla(api: api, conv: 77)));
      await tester.pumpAndSettle();

      await _tocar(tester, find.byKey(const ValueKey('cc_modo_filtros')));

      // Autocompletado de sugerencias
      await tester.enterText(find.byType(TextField).first, 'Hil');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cc_sugerencias')), findsOneWidget);
      expect(find.text('Toyota Hilux 2015'), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cc_sug_0')));
      expect(pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos')).url.queryParameters['search'], 'Toyota Hilux');

      // Cambiar a vista en lista compacta
      await _tocar(tester, find.byKey(const ValueKey('cc_vista_lista')));
      expect(find.byKey(const ValueKey('cc_fila_201')), findsOneWidget);

      // Abrir detalle técnico y aplicaciones
      await _tocar(tester, find.byKey(const ValueKey('cc_detalle_201')));
      expect(find.text('Sirve para'), findsOneWidget);
      expect(find.text('• Toyota Hilux 2.7L (2010–2020)'), findsOneWidget);
      expect(find.text('Equivale a'), findsOneWidget);
      expect(find.text('FRAM CA10242'), findsOneWidget);
      expect(find.text('Ficha técnica FA-201'), findsOneWidget);
      expect(find.text('Altura: 180 mm'), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_detalle_pdf')), findsOneWidget);
    });

    testWidgets('bloque "No lo tenemos, solicítalo" con corregida, Ver más y envío de solicitud', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      Map<String, dynamic>? cuerpoSolicitud;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioCatalogo());
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({'data': [], 'current_page': 1, 'last_page': 1, 'total': 0});
        }
        if (r.url.path.endsWith('/catalogo/vehiculos/bloque')) {
          final desde = r.url.queryParameters['desde'] ?? '0';
          if (desde == '0') {
            return respuestaJson({
              'fichas': [
                {
                  'id': 301,
                  'codigo': 'FA-MISSING-1',
                  'tipo': 'aire',
                  'aplicacion': 'Ford Fiesta 1.6',
                  'vehiculos': ['Ford Fiesta (2011–2016)'],
                  'referencias': ['WIX 49000'],
                },
              ],
              'total': 2,
              'desde': 1,
              'corregida': 'Fiesta',
            });
          }
          return respuestaJson({
            'fichas': [
              {
                'id': 302,
                'codigo': 'FA-MISSING-2',
                'tipo': 'aceite',
                'aplicacion': 'Ford Fiesta Automatico',
              },
            ],
            'total': 2,
            'desde': 2,
            'corregida': 'Fiesta',
          });
        }
        if (r.url.path.endsWith('/pos/clientes')) {
          return respuestaJson({
            'lista': [
              {'id': 55, 'text': 'Autoservicio El Llano'},
            ],
          });
        }
        if (r.url.path.endsWith('/catalogo/vehiculos/solicitar')) {
          cuerpoSolicitud = jsonDecode(r.body) as Map<String, dynamic>;
          return respuestaJson({'ok': true, 'id': 889});
        }
        return respuestaJson({'ok': true});
      }));

      await tester.pumpWidget(MaterialApp(home: CatalogoChatPantalla(api: api, conv: 77)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Fyesta');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cc_sin_producto')), findsOneWidget);
      expect(find.textContaining('Fiesta'), findsWidgets);
      expect(find.text('FA-MISSING-1'), findsOneWidget);

      await _tocar(tester, find.byKey(const ValueKey('cc_sin_ver_mas')));
      expect(find.text('FA-MISSING-2'), findsOneWidget);

      await _tocar(tester, find.byKey(const ValueKey('cc_solicitar_301')));
      expect(find.text('Solicitar filtro FA-MISSING-1'), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cc_sol_cli_55')));
      await tester.enterText(find.byKey(const ValueKey('cc_solicitar_comentario')), 'Urgente cliente');
      await _tocar(tester, find.byKey(const ValueKey('cc_solicitar_enviar')));

      expect(cuerpoSolicitud?['contact_id'], 55);
      expect(cuerpoSolicitud?['condicion'], 'contado');
      expect(cuerpoSolicitud?['comentario'], 'Urgente cliente');
      expect((cuerpoSolicitud?['lineas'] as List).first['ficha_id'], 301);
      expect(find.text('Solicitud enviada (#889).'), findsOneWidget);
    });

    testWidgets('botón Pedido desde catálogo abre POS precargado con los seleccionados', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      Map<String, dynamic>? carritoEnviado;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioCatalogo());
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({
            'data': [
              {
                'id': 101,
                'product_id': 11,
                'sub_sku': 'AC-1',
                'product_name': 'Aceite 20W50',
                'type': 'single',
                'es_promocion': 0,
                'stock': '10',
                'image_url': '',
                'price_detal': 12.5,
                'price_mayor': 10,
              },
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 1,
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        if (r.url.path.endsWith('/pos/inicio')) return respuestaJson(_inicioPos());
        if (r.url.path.endsWith('/pos/productos')) return respuestaJson({'success': true, 'productos': [], 'pagina': 1, 'hay_mas': false});
        if (r.url.path.endsWith('/pos/carrito')) {
          carritoEnviado = jsonDecode(r.body) as Map<String, dynamic>;
          return respuestaJson({'success': true, 'lineas': [], 'totales': {}});
        }
        return respuestaJson({'ok': true});
      }));

      await tester.pumpWidget(MaterialApp(home: CatalogoChatPantalla(api: api, conv: 77)));
      await tester.pumpAndSettle();

      await _tocar(tester, find.byKey(const ValueKey('cc_sel_101')));
      expect(find.byKey(const ValueKey('cc_crear_pedido')), findsOneWidget);
      await _tocar(tester, find.byKey(const ValueKey('cc_crear_pedido')));

      expect(find.text('Nuevo pedido'), findsOneWidget);
      expect(carritoEnviado?['lineas'], isNotNull);
      expect((carritoEnviado!['lineas'] as List).first['variation_id'], 101);
    });
  });

  group('POS filtro por vehículo', () {
    testWidgets('oculta botón Filtros sin vehiculos; lo muestra cuando vienen, combina tipos y limpia otros filtros', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        if (r.url.path.endsWith('/pos/inicio')) {
          return respuestaJson(_inicioPos(vehiculos: {
            'Toyota': ['Hilux'],
          }));
        }
        return respuestaJson({'success': true, 'productos': [], 'pagina': 1, 'hay_mas': false});
      }));

      await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'pedido', espera: Duration.zero)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pos_boton_filtros_vehiculo')), findsOneWidget);
      expect(find.byType(BotonDeFiltro), findsNWidgets(4));

      await _tocar(tester, find.byKey(const ValueKey('pos_boton_filtros_vehiculo')));
      await _tocar(tester, find.byKey(const ValueKey('fv_tipo_aceite')));
      await _tocar(tester, find.byKey(const ValueKey('fv_tipo_aire')));
      await _tocar(tester, find.byKey(const ValueKey('fv_uso_liviano')));
      await _tocar(tester, find.byKey(const ValueKey('fv_marca')));
      await _tocar(tester, find.text('Toyota'));
      await _tocar(tester, find.byKey(const ValueKey('fv_aplicar')));

      final q = pedidas.lastWhere((u) => u.path.endsWith('/pos/productos')).queryParameters;
      expect(q['tipo'], 'aceite,aire');
      expect(q['uso'], 'liviano');
      expect(q['veh_marca'], 'Toyota');

      // Elegir Marca limpia filtros de vehículo
      await _tocar(tester, find.text('Marca'));
      await _tocar(tester, find.text('Voltex'));
      final q2 = pedidas.lastWhere((u) => u.path.endsWith('/pos/productos')).queryParameters;
      expect(q2['brand_id'], '12');
      expect(q2.containsKey('tipo'), isFalse);
      expect(q2.containsKey('veh_marca'), isFalse);
    });
  });

  group('Tema oscuro y escala de texto 1.3x sin desbordamiento', () {
    testWidgets('catálogo modos, lista y hoja de vehículo en oscuro a 360dp y 1.3x', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3; // 360 x 780 dp
      addTearDown(tester.view.reset);

      Apariencia.instancia.alternar();
      expect(pal.nocturno, isTrue);

      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioCatalogo());
        if (r.url.path.endsWith('/catalogo/vehiculos/bloque')) {
          return respuestaJson({'fichas': [], 'total': 0, 'desde': 0, 'corregida': ''});
        }
        return respuestaJson({
          'data': [
            {
              'id': 201,
              'product_id': 21,
              'sub_sku': 'PH-51515',
              'product_name': 'Filtro de Aceite Largo',
              'type': 'single',
              'es_promocion': 1,
              'stock': '6',
              'image_url': '',
              'price_detal': 14.0,
              'price_mayor': 11.5,
              'filtro_tipo': 'aceite',
              'sirve_para': ['Toyota Hilux 2.7L'],
              'equivale_a': ['WIX 51515'],
            },
          ],
          'current_page': 1,
          'last_page': 1,
          'total': 1,
          'tipos': {'aceite': 1},
          'label_detal': 'Detal',
          'label_mayor': 'Mayor',
        });
      }));

      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: CatalogoChatPantalla(api: api, conv: 77),
      ));
      await tester.pumpAndSettle();

      await _tocar(tester, find.byKey(const ValueKey('cc_modo_filtros')));
      await _tocar(tester, find.byKey(const ValueKey('cc_vista_lista')));
      await _tocar(tester, find.textContaining('Filtro de Aceite Largo').first);
      expect(tester.takeException(), isNull);

      await _tocar(tester, find.byKey(const ValueKey('cc_filtros_vehiculo')));
      expect(tester.takeException(), isNull);
    });
  });
}
