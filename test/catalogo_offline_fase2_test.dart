import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/api/catalogo_offline.dart';
import 'package:chat_ghm/api/pdf_catalogo_offline.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/pantallas/catalogo_chat.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/filtros_vehiculo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

import 'apoyo.dart';

Map<String, dynamic> _inicioEjemplo({int locId = 8}) => {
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
        {
          'id': 9,
          'nombre': 'GHM Anaco',
          'detal': [
            {'k': 'pd1', 'label': 'Precio detal'},
          ],
          'mayor': [
            {'k': 'pm1', 'label': 'Precio mayor'},
          ],
        },
      ],
      'location_id': locId,
      'price_detal_type': 'pd1',
      'price_mayor_type': 'pm1',
      'categorias': [
        {'id': 1, 'nombre': 'Lubricantes'},
        {'id': 2, 'nombre': 'Filtros'},
      ],
      'marcas': [
        {'id': 12, 'nombre': 'Voltex'},
        {'id': 15, 'nombre': 'WIX'},
      ],
      'referencias': [
        {'id': 9, 'nombre': 'ML-13', 'detalle': 'Filtros'},
      ],
      'vehiculos': {
        'Toyota': ['Corolla', 'Hilux'],
      },
      'anios': {'desde': 1990, 'hasta': 2026},
      'puede_pedido': true,
      'label_detal': 'Precio detal',
      'label_mayor': 'Precio mayor',
    };

List<Map<String, dynamic>> _productosEjemplo({bool conImagenes = false}) => [
      {
        'id': 101,
        'product_id': 11,
        'sub_sku': 'VLX-2050',
        'product_name': 'Aceite Mineral 20W50',
        'variation_name': '1L',
        'type': 'single',
        'es_promocion': 1,
        'category_name': 'Lubricantes',
        'brand_name': 'Voltex',
        'stock': 14,
        'image_url': conImagenes ? 'https://sistema.grupohmvenezuela.com/uploads/img/aceite.png' : '',
        'price_detal': 8.5,
        'price_mayor': 7.0,
        'empaque': '1x12',
        'brochure_url': '/uploads/media/ficha_2050.pdf',
        'sirve_para': <String>[],
        'equivale_a': <String>[],
      },
      {
        'id': 102,
        'product_id': 12,
        'sub_sku': 'ML-8',
        'product_name': 'Filtro de Aceite Hilux',
        'variation_name': '',
        'type': 'single',
        'es_promocion': 0,
        'category_name': 'Filtros',
        'brand_name': 'WIX',
        'stock': 6,
        'image_url': '',
        'price_detal': 12.0,
        'price_mayor': 9.5,
        'empaque': '1x6',
        'brochure_url': '',
        'sirve_para': ['Toyota Hilux 2.7 L (2006–2020)'],
        'equivale_a': ['PH51515', 'WIX 51515'],
      },
      {
        'id': 103,
        'product_id': 13,
        'sub_sku': 'FA-1998',
        'product_name': 'Filtro de Aire Viejo',
        'variation_name': '',
        'type': 'single',
        'es_promocion': 0,
        'category_name': 'Filtros',
        'brand_name': '',
        'stock': 0,
        'image_url': '',
        'price_detal': 5.0,
        'price_mayor': 4.0,
        'empaque': '1',
        'brochure_url': '',
        'sirve_para': ['Toyota Corolla 1.6 (1998–2005)'],
        'equivale_a': ['CA8000'],
      },
    ];

Future<Directory> _nuevaCarpetaTemp() async {
  final dir = await Directory.systemTemp.createTemp('cat_off_f2_');
  CatalogoOffline.carpetaDePrueba = dir;
  CatalogoOffline.olvidarCarpeta();
  return dir;
}

void main() {
  tearDown(() async {
    Apariencia.instancia.reiniciar();
    final d = CatalogoOffline.carpetaDePrueba;
    CatalogoOffline.carpetaDePrueba = null;
    CatalogoOffline.olvidarCarpeta();
    if (d != null && await d.exists()) {
      await d.delete(recursive: true);
    }
  });

  group('CatalogoOffline — descarga, búsqueda y filtros locales', () {
    test('descarga completa con modo filtros, persiste en disco y reproduce búsqueda + filtros offline', () async {
      await _nuevaCarpetaTemp();
      final items = _productosEjemplo();
      final pedidos = <String>[];

      final api = Api(
        cliente: MockClient((r) async {
          pedidos.add('${r.url.path}?${r.url.query}');
          if (r.url.path.endsWith('/catalogo/inicio')) {
            return respuestaJson(_inicioEjemplo());
          }
          if (r.url.path.endsWith('/catalogo/productos')) {
            final q = r.url.queryParameters;
            if (q['modo'] == 'filtros') {
              return respuestaJson({
                'data': [
                  {...items[1], 'filtro_tipo': 'aceite'},
                  {...items[2], 'filtro_tipo': 'aire'},
                ],
                'current_page': 1,
                'last_page': 1,
                'total': 2,
              });
            }
            // Página 1 (2 productos) y página 2 (1 producto)
            final p = int.tryParse(q['page'] ?? '1') ?? 1;
            if (p == 1) {
              return respuestaJson({
                'data': items.sublist(0, 2),
                'current_page': 1,
                'last_page': 2,
                'total': 3,
              });
            }
            return respuestaJson({
              'data': items.sublist(2),
              'current_page': 2,
              'last_page': 2,
              'total': 3,
            });
          }
          return respuestaJson({'ok': true});
        }),
      );

      final fases = <String>[];
      final res = await CatalogoOffline.instancia.descargarAlmacen(
        api,
        usuarioId: 5,
        locationId: 8,
        incluirFotos: false,
        alProgreso: (p) => fases.add(p.fase),
      );

      expect(res.totalProductos, 3);
      expect(res.locationId, 8);
      expect(fases, containsAll(['inicio', 'productos', 'filtros', 'guardando']));

      // Forzar lectura desde disco limpiando RAM
      CatalogoOffline.instancia.limpiarRam();

      // 1. Filtro con existencia (excluye id 103 con stock 0) y sin existencia (incluye los 3)
      final soloStock = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, conStock: true);
      expect(soloStock, isNotNull);
      expect(soloStock!['total'], 2);
      expect(soloStock['_offline'], isTrue);

      final todos = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, conStock: false);
      expect(todos!['total'], 3);

      // 2. Búsqueda con error tipográfico de 1 letra («voltx» -> Voltex)
      final porMarcaAprox = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, search: 'voltx');
      expect(porMarcaAprox!['total'], 1);
      expect((porMarcaAprox['data'] as List).first['id'], 101);

      // 3. Búsqueda de código con hueco de 1 carácter («m8» -> ML-8)
      final porHueco = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, search: 'm8');
      expect(porHueco!['total'], 1);
      expect((porHueco['data'] as List).first['id'], 102);

      // 4. Búsqueda con año acompañante («hilux 2015» -> encuentra Filtro Hilux) y equivalencia («ph51515»)
      final hiluxAnio = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, search: 'hilux 2015');
      expect(hiluxAnio!['total'], 1);
      expect((hiluxAnio['data'] as List).first['id'], 102);

      final eq = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, search: 'ph51515');
      expect(eq!['total'], 1);
      expect((eq['data'] as List).first['id'], 102);

      // 5. Filtro por categoría («Lubricantes» id 1) y marca «sin_marca»
      final catLub = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, categoria: 1);
      expect(catLub!['total'], 1);
      expect((catLub['data'] as List).first['id'], 101);

      final sinMarca = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, conStock: false, marca: 'sin_marca');
      expect(sinMarca!['total'], 1);
      expect((sinMarca['data'] as List).first['id'], 103);

      // 6. Modo ficha técnica
      final modoFicha = await CatalogoOffline.instancia.consultarLocal(usuarioId: 5, locationId: 8, modo: 'ficha');
      expect(modoFicha!['total'], 1);
      expect((modoFicha['data'] as List).first['id'], 101);

      // 7. Modo filtros por vehículo + rango de años + conteoTipos
      final filtros2015 = await CatalogoOffline.instancia.consultarLocal(
        usuarioId: 5,
        locationId: 8,
        modo: 'filtros',
        conStock: false,
        fv: const FiltroVehiculo(marca: 'Toyota', modelo: 'Hilux', anio: '2015'),
      );
      expect(filtros2015!['total'], 1);
      expect((filtros2015['data'] as List).first['id'], 102);
      expect((filtros2015['tipos'] as Map)['aceite'], 1);

      final fueraDeAnio = await CatalogoOffline.instancia.consultarLocal(
        usuarioId: 5,
        locationId: 8,
        modo: 'filtros',
        conStock: false,
        fv: const FiltroVehiculo(marca: 'Toyota', modelo: 'Hilux', anio: '1999'),
      );
      expect(fueraDeAnio!['total'], 0);
    });
  });

  group('PdfCatalogoOffline — generación nativa sin conexión', () {
    test('genera un PDF 1.4 válido con y sin miniaturas JPEG en caché', () async {
      final dir = await _nuevaCarpetaTemp();

      // Generar un PNG real en memoria y servirlo como foto cacheada de /uploads/img/aceite.png
      final pngImg = img.Image(width: 40, height: 40, numChannels: 4);
      img.fill(pngImg, color: img.ColorRgba8(24, 90, 210, 255));
      final pngBytes = img.encodePng(pngImg);

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioEjemplo());
          if (r.url.path.endsWith('/catalogo/productos')) {
            return respuestaJson({'data': _productosEjemplo(conImagenes: true), 'current_page': 1, 'last_page': 1, 'total': 3});
          }
          if (r.url.path.endsWith('/uploads/img/aceite.png')) {
            return http.Response.bytes(pngBytes, 200, headers: {'content-type': 'image/png'});
          }
          return respuestaJson({'ok': true});
        }),
      );

      final res = await CatalogoOffline.instancia.descargarAlmacen(
        api,
        usuarioId: 5,
        locationId: 8,
        incluirFotos: true,
      );
      expect(res.totalFotos, 1);

      final pdfBytes = PdfCatalogoOffline.generar(
        titulo: 'GHM · Maturín',
        ubicacion: 'GHM Maturín',
        vista: 'ambos',
        labelDetal: 'Precio detal',
        labelMayor: 'Precio mayor',
        items: _productosEjemplo(conImagenes: true),
        nota: 'Catálogo de prueba con acentos ñ y ü',
      );

      final cabecera = ascii.decode(pdfBytes.sublist(0, 8));
      final cola = ascii.decode(pdfBytes.sublist(pdfBytes.length - 40));
      expect(cabecera, startsWith('%PDF-1.4'));
      expect(cola, contains('startxref'));
      expect(cola, contains('%%EOF'));
      // Debe haber embebido la imagen como DCTDecode JPEG
      final crudoLatin = latin1.decode(pdfBytes);
      expect(crudoLatin, contains('/DCTDecode'));
      expect(crudoLatin, contains('/WinAnsiEncoding'));
      expect(await Directory('${dir.path}/fotos').exists(), isTrue);
    });
  });

  group('CatalogoChatPantalla offline + AppEstado limpiar al cerrar sesión', () {
    testWidgets('descarga desde la pantalla, navega sin red y encola envío al chat', (tester) async {
      await tester.runAsync(_nuevaCarpetaTemp);
      final local = AlmacenEnMemoria();
      var red = true;
      final posts = <(String, Map<String, String>)>[];

      final api = Api(
        cliente: MockClient((r) async {
          if (!red) throw http.ClientException('sin internet');
          if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioEjemplo());
          if (r.url.path.endsWith('/catalogo/productos')) {
            return respuestaJson({'data': _productosEjemplo(), 'current_page': 1, 'last_page': 1, 'total': 3});
          }
          if (r.url.path.endsWith('/ajax/catalogo_publicar')) {
            posts.add((r.url.path, r.bodyFields));
            return respuestaJson({'ok': true, 'total': 1});
          }
          return respuestaJson({'ok': true});
        }),
      )..cacheOffline = CacheOffline(local, usuarioId: () => 14);

      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      String? resultadoNav;
      await tester.pumpWidget(MaterialApp(
        home: Navigator(
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => CatalogoChatPantalla(api: api, conv: 42, local: local, miId: 14),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Abrir hoja de descarga desde el AppBar y descargar el almacén desde el botón
      await tester.tap(find.byKey(const ValueKey('cc_descarga_offline')));
      await tester.pumpAndSettle();
      final btnDescarga = find.byKey(const ValueKey('cc_offline_descargar_uno'));
      expect(btnDescarga, findsOneWidget);
      await tester.ensureVisible(btnDescarga);
      await tester.pumpAndSettle();

      await tester.tap(btnDescarga);
      await tester.pump();
      for (var i = 0; i < 40 && find.textContaining('Catálogo listo sin conexión').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Catálogo listo sin conexión'), findsOneWidget);

      // Cerrar hoja y desmontar la pantalla online
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      // Cortar la red y limpiar la caché Fase 1 para demostrar que carga 100 % desde CatalogoOffline
      red = false;
      local.datos.clear();
      api.cacheOffline?.limpiarMemoria();
      CatalogoOffline.instancia.limpiarRam();

      await tester.pumpWidget(MaterialApp(
        key: const ValueKey('app_offline'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                resultadoNav = await abrirCatalogoChat(context, api: api, conv: 42, local: local, miId: 14);
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Abrir'));
      for (var i = 0; i < 30 && find.textContaining('Aceite Mineral 20W50').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // Se muestran los productos descargados y el banner de datos sin conexión
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(find.textContaining('Aceite Mineral 20W50'), findsOneWidget);
      expect(find.textContaining('Filtro de Aceite Hilux'), findsOneWidget);

      // Buscar sin conexión («hilux») y verificar filtrado en vivo
      await tester.enterText(find.byType(TextField).first, 'hilux');
      await tester.pump(const Duration(milliseconds: 450));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Filtro de Aceite Hilux'), findsOneWidget);
      expect(find.textContaining('Aceite Mineral 20W50'), findsNothing);

      // Limpiar búsqueda y mostrar de nuevo todos
      await tester.tap(find.byKey(const ValueKey('cc_buscar_limpiar')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aceite Mineral 20W50'), findsOneWidget);

      // Seleccionar un producto (tocando su casilla) y enviarlo al chat sin red -> queda en cola
      await tester.tap(find.byKey(const ValueKey('cc_sel_101')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cc_enviar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publicar en el chat'));
      await tester.pumpAndSettle();

      expect(resultadoNav, contains('en cola'));
      expect(posts, isEmpty);

      final enCola = await CatalogoOffline.instancia.leerColaPublicaciones(local, 14);
      expect(enCola, hasLength(1));

      // Al volver internet, vaciarPublicaciones envía la ficha al servidor y limpia la cola
      red = true;
      final enviados = await tester.runAsync(() => CatalogoOffline.instancia.vaciarPublicaciones(api, local, 14));
      expect(enviados, 1);
      expect(posts, hasLength(1));
      expect(posts.first.$2['conversacion_id'], '42');
      expect(await CatalogoOffline.instancia.leerColaPublicaciones(local, 14), isEmpty);
    });

    test('cerrarSesion borra las descargas del catálogo offline', () async {
      final dir = await _nuevaCarpetaTemp();
      final local = AlmacenEnMemoria();
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/catalogo/inicio')) return respuestaJson(_inicioEjemplo());
          if (r.url.path.endsWith('/catalogo/productos')) {
            return respuestaJson({'data': _productosEjemplo(), 'current_page': 1, 'last_page': 1, 'total': 3});
          }
          if (r.url.path.endsWith('/desvincular')) return respuestaJson({'ok': true});
          return respuestaJson({'ok': true});
        }),
      );
      await CatalogoOffline.instancia.descargarAlmacen(api, usuarioId: 5, locationId: 8, incluirFotos: false);
      expect(await CatalogoOffline.instancia.tieneAlmacen(5, 8), isTrue);

      final app = AppEstado(
        api: api,
        almacen: AlmacenFalso('tok'),
        local: local,
        archivos: Archivos(api, carpeta: () async => dir),
      );
      await app.cerrarSesion();

      expect(await CatalogoOffline.instancia.tieneAlmacen(5, 8), isFalse);
      expect(await CatalogoOffline.instancia.listarResumenes(5), isEmpty);
    });
  });
}
