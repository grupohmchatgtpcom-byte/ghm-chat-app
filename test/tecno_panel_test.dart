import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/campana_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/inicio.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/pantallas/tecno_catalogo.dart';
import 'package:chat_ghm/pantallas/tecno_panel.dart';
import 'package:chat_ghm/pantallas/vincular.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

Map<String, dynamic> _arranqueTecnoJson({bool esTecno = true}) => {
      'ok': true,
      'usuario': {'id': 91, 'username': 'tecno1', 'nombre': 'Carlos Tecno'},
      'perfil': {'iniciales': 'CT', 'color': '#0891B2', 'rol': 'Vendedor tecno'},
      'permisos': {
        'admin': false,
        'administrar': false,
        'crear_grupo': false,
        'crear_privado': true,
        'enviar_archivos': true,
        'gestionar_grupos': false,
        'gestiona_asistencia': false,
      },
      'herramientas_propias': ['catalogo_tecno'],
      'tiempo_real': null,
      'servidor': {'ahora': '2026-12-17 12:00:00', 'zona': 'America/Caracas', 'capacidades': []},
      'cuenta': {'puede_cambiar': false},
      'tecno': {
        'es_vendedor': esTecno,
        'puede_panel': esTecno,
        'ocultar_sistema': esTecno,
        'secciones': {
          'ventas': true,
          'comisiones': true,
          'catalogo': true,
          'estadisticas': true,
        },
      },
    };

void main() {
  test('Arranque parsea el bloque tecno y por defecto lo deja apagado', () {
    final conTecno = Arranque.fromJson(_arranqueTecnoJson());
    expect(conTecno.esVendedorTecno, isTrue);
    expect(conTecno.puedePanelTecno, isTrue);
    expect(conTecno.ocultarSistema, isTrue);
    expect(conTecno.tecno.catalogo, isTrue);

    final sinTecno = Arranque.fromJson({
      'usuario': {'id': 1, 'username': 'u', 'nombre': 'U'},
      'permisos': {},
      'servidor': {},
    });
    expect(sinTecno.esVendedorTecno, isFalse);
    expect(sinTecno.ocultarSistema, isFalse);
    expect(sinTecno.tecno.ventas, isFalse);
  });

  testWidgets('VincularPantalla autentica a Vendedor TECNOGHM usando el login único /vincular', (tester) async {
    String? rutaUsada;
    final mock = MockClient((req) async {
      rutaUsada = req.url.path;
      if (req.url.path.endsWith('/vincular')) {
        return respuestaJson({'ok': true, 'token': 'tok-tecno-1'});
      }
      if (req.url.path.endsWith('/arranque')) {
        return respuestaJson(_arranqueTecnoJson());
      }
      return respuestaJson({'error': 'no'}, 404);
    });

    final estado = AppEstado(api: Api(cliente: mock), almacen: AlmacenFalso());
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: estado,
        child: const MaterialApp(home: VincularPantalla(modelo: 'TestPhone')),
      ),
    );

    expect(find.text('GHM Chat'), findsOneWidget);
    expect(find.byKey(const Key('selector_acceso_chat')), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), 'tecno1');
    await tester.enterText(find.byType(TextField).at(1), 'secreto');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();

    expect(rutaUsada, endsWith('/arranque'));
    expect(estado.esVendedorTecno, isTrue);
  });

  testWidgets('TecnoCatalogoPantalla oculta comisiones al activar Modo cliente', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/tecno/catalogo')) {
        return respuestaJson({
          'ok': true,
          'productos': [
            {
              'id': 501,
              'product_id': 50,
              'nombre': 'Inversor Híbrido 5kW',
              'sku': 'INV-5000',
              'modelo': 'PRO',
              'marca': 'TECNOGHM',
              'categoria': 'Inversores',
              'imagen': null,
              'stock': 4,
              'precio_principal': 650,
              'tiene_comision': true,
              'comision_max_usd': 12.5,
              'precios': [
                {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 650, 'comision_usd': 12.5, 'comision_pct': 1.92},
              ],
            },
          ],
          'paginacion': {'pagina': 1, 'ultima': 1, 'total': 1},
          'precios_meta': [
            {'clave': 'pm6', 'etiqueta': 'Precio Público'},
          ],
          'marcas': [],
          'categorias': [],
          'ubicacion': {'id': 17, 'nombre': 'TECNOGHM'},
          'tasa_bcv': 50.0,
        });
      }
      return respuestaJson({'ok': true});
    });

    await tester.pumpWidget(
      MaterialApp(home: TecnoCatalogoPantalla(api: Api(cliente: mock))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inversor Híbrido 5kW'), findsOneWidget);
    expect(find.text('Hasta \$12.50 com.'), findsOneWidget);
    expect(find.text('+\$12.50 (1.92%)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chip_modo_cliente')));
    await tester.pumpAndSettle();

    expect(find.text('Hasta \$12.50 com.'), findsNothing);
    expect(find.text('+\$12.50 (1.92%)'), findsNothing);
  });

  testWidgets('TecnoCatalogoPantalla usa SelectorBuscable y permite marcar/desmarcar todos', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/api/chat/v1/tecno/catalogo')) {
        return respuestaJson({
          'ok': true,
          'productos': [
            {
              'id': 501,
              'product_id': 50,
              'nombre': 'Inversor Híbrido 5kW',
              'sku': 'INV-5000',
              'modelo': 'PRO',
              'marca': 'EZVIZ',
              'categoria': 'Cámaras',
              'imagen': null,
              'stock': 4,
              'precio_principal': 650,
              'tiene_comision': true,
              'comision_max_usd': 12.5,
              'precios': [
                {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 650, 'comision_usd': 12.5, 'comision_pct': 1.92},
              ],
            },
            {
              'id': 502,
              'product_id': 51,
              'nombre': 'UPS 1000VA',
              'sku': 'UPS-1000',
              'modelo': 'R1000',
              'marca': 'CDP',
              'categoria': 'UPS',
              'imagen': null,
              'stock': 6,
              'precio_principal': 120,
              'tiene_comision': false,
              'comision_max_usd': 0,
              'precios': [
                {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 120, 'comision_usd': 0, 'comision_pct': 0},
              ],
            },
          ],
          'paginacion': {'pagina': 1, 'ultima': 1, 'total': 2},
          'precios_meta': [
            {'clave': 'pm6', 'etiqueta': 'Precio Público'},
            {'clave': 'pm7', 'etiqueta': 'Precio Instalador'},
          ],
          'marcas': [{'id': 1, 'nombre': 'EZVIZ'}, {'id': 2, 'nombre': 'CDP'}],
          'categorias': [{'id': 10, 'nombre': 'Cámaras'}, {'id': 11, 'nombre': 'UPS'}],
          'ubicacion': {'id': 17, 'nombre': 'TECNOGHM'},
          'tasa_bcv': 50.0,
        });
      }
      return respuestaJson({'ok': true});
    });

    await tester.pumpWidget(
      MaterialApp(home: TecnoCatalogoPantalla(api: Api(cliente: mock))),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('s2_tecno_stock')), findsOneWidget);
    expect(find.byKey(const Key('s2_tecno_orden')), findsOneWidget);
    expect(find.byKey(const Key('s2_tecno_precio')), findsOneWidget);
    expect(find.byKey(const Key('s2_tecno_categoria')), findsOneWidget);
    expect(find.byKey(const Key('s2_tecno_marca')), findsOneWidget);
    expect(find.text('Marcar todos (2)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_marcar_todos_tecno')));
    await tester.pumpAndSettle();
    expect(find.text('Desmarcar todos (2)'), findsOneWidget);
    expect(find.text('2 selec.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('btn_marcar_todos_tecno')));
    await tester.pumpAndSettle();
    expect(find.text('Marcar todos (2)'), findsOneWidget);
    expect(find.text('2 selec.'), findsNothing);
  });

  testWidgets('TecnoCatalogoPantalla marca todos multi-pagina y filtra con SelectorBuscable sin acentos', (tester) async {
    final consultas = <Map<String, String>>[];
    final prod1 = {
      'id': 601,
      'product_id': 60,
      'nombre': 'Cámara Exterior WiFi',
      'sku': 'CAM-1',
      'modelo': 'C3',
      'marca': 'HIKVISION',
      'categoria': 'Cámaras',
      'imagen': null,
      'stock': 5,
      'precio_principal': 80,
      'tiene_comision': true,
      'comision_max_usd': 5,
      'precios': [
        {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 80, 'comision_usd': 5, 'comision_pct': 6.25},
      ],
    };
    final prod2 = {
      'id': 602,
      'product_id': 61,
      'nombre': 'UPS 1500VA',
      'sku': 'UPS-1500',
      'modelo': 'U15',
      'marca': 'CDP',
      'categoria': 'UPS',
      'imagen': null,
      'stock': 3,
      'precio_principal': 150,
      'tiene_comision': false,
      'comision_max_usd': 0,
      'precios': [
        {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 150, 'comision_usd': 0, 'comision_pct': 0},
      ],
    };
    final prod3 = {
      'id': 603,
      'product_id': 62,
      'nombre': 'Router WiFi 6',
      'sku': 'RTR-6',
      'modelo': 'AX',
      'marca': 'HIKVISION',
      'categoria': 'Redes',
      'imagen': null,
      'stock': 8,
      'precio_principal': 95,
      'tiene_comision': true,
      'comision_max_usd': 4,
      'precios': [
        {'clave': 'pm6', 'etiqueta': 'Precio Público', 'precio': 95, 'comision_usd': 4, 'comision_pct': 4.21},
      ],
    };

    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/api/chat/v1/tecno/catalogo')) {
        consultas.add(Map<String, String>.from(req.url.queryParameters));
        final porPag = req.url.queryParameters['por_pagina'];
        final marca = req.url.queryParameters['marca_id'];
        final lista = marca == '469'
            ? [prod1, prod3]
            : (porPag == '0' ? [prod1, prod2, prod3] : [prod1, prod2]);
        return respuestaJson({
          'ok': true,
          'productos': lista,
          'paginacion': {
            'pagina': 1,
            'ultima': marca == '469' || porPag == '0' ? 1 : 2,
            'total': marca == '469' ? 2 : 3,
          },
          'precios_meta': [
            {'clave': 'pm6', 'etiqueta': 'Precio Público'},
          ],
          'marcas': [
            {'id': 469, 'nombre': 'HIKVISION'},
            {'id': 539, 'nombre': 'CDP'},
          ],
          'categorias': [
            {'id': 10, 'nombre': 'Cámaras de exterior'},
            {'id': 11, 'nombre': 'UPS'},
          ],
          'ubicacion': {'id': 17, 'nombre': 'TECNOGHM'},
          'tasa_bcv': 50.0,
        });
      }
      return respuestaJson({'ok': true});
    });

    await tester.pumpWidget(
      MaterialApp(home: TecnoCatalogoPantalla(api: Api(cliente: mock))),
    );
    await tester.pumpAndSettle();

    expect(find.text('Marcar todos (3)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_marcar_todos_tecno')));
    await tester.pumpAndSettle();

    expect(consultas.any((q) => q['por_pagina'] == '0'), isTrue);
    expect(find.text('Desmarcar todos (3)'), findsOneWidget);
    expect(find.text('3 selec.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('s2_tecno_categoria')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'camaras');
    await tester.pumpAndSettle();
    expect(find.text('Cámaras de exterior'), findsOneWidget);
    await tester.tap(find.text('Cámaras de exterior'));
    await tester.pumpAndSettle();
    expect(consultas.any((q) => q['categoria_id'] == '10'), isTrue);

    await tester.tap(find.byKey(const Key('s2_tecno_marca')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'hik');
    await tester.pumpAndSettle();
    expect(find.text('HIKVISION'), findsOneWidget);
    await tester.tap(find.text('HIKVISION'));
    await tester.pumpAndSettle();
    expect(consultas.any((q) => q['marca_id'] == '469'), isTrue);
  });

  testWidgets('InicioPantalla oculta Sistema y conserva Dashboard para Vendedor tecno', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/ajax/conversaciones')) {
        return respuestaJson({'ok': true, 'conversaciones': [], 'carpetas': []});
      }
      if (req.url.path.endsWith('/notificaciones/resumen')) {
        return respuestaJson({'ok': true, 'sin_leer': 0, 'items': []});
      }
      return respuestaJson({'ok': true});
    });

    final api = Api(cliente: mock)..token = 'tok-test';
    final estado = AppEstado(api: api, almacen: AlmacenFalso('tok-test'))
      ..arranque = Arranque.fromJson(_arranqueTecnoJson())
      ..fase = Fase.lista;
    final chats = ChatsEstado(api);
    final campana = CampanaEstado(api);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: estado),
          ChangeNotifierProvider.value(value: chats),
          ChangeNotifierProvider.value(value: campana),
        ],
        child: const MaterialApp(home: InicioPantalla()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));

    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Sistema'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('MiPanelPantalla muestra las 4 herramientas TECNOGHM cuando tecno_solo es true', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'tecno_solo': true,
          'tecno_resumen': {
            'kpis': {
              'ventas_netas': 1250.0,
              'comision_ganada': 85.5,
              'pagar': 80.0,
              'facturas_total': 4,
              'facturas_pendientes': 1,
              'productos_con_stock': 67,
              'tasa_cobro': 92.5,
            },
          },
          'datos': {
            'secciones': {
              'tecno_ventas': true,
              'tecno_comisiones': true,
              'tecno_catalogo': true,
              'tecno_estadisticas': true,
              'pedidos': false,
              'metas': false,
            },
            'pedidos': [],
            'filtros': {},
            'solicitudes': [],
            'presupuestos': [],
            'descuentos': [],
            'asistencias': null,
            'mi_aviso': null,
          },
          'conv_propia': 10,
          'pasos': {},
          'proceso_por_hacer': 0,
          'por_hacer_pasos': {},
          'estados_pedido': {},
          'periodos_pedido': {},
          'puede_solicitar': false,
          'puede_presupuestar': false,
          'puede_metas': false,
        });
      }
      return respuestaJson({'ok': true});
    });

    final api = Api(cliente: mock)..token = 'tok-tec';
    final estado = AppEstado(api: api, almacen: AlmacenFalso('tok-tec'))
      ..arranque = Arranque.fromJson(_arranqueTecnoJson())
      ..fase = Fase.lista;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: estado,
        child: const MaterialApp(home: MiPanelPantalla(vez: 1)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TECNOGHM · Corte 21–20'), findsOneWidget);
    expect(find.text('Mis Ventas'), findsOneWidget);
    expect(find.text('Mis Comisiones'), findsOneWidget);
    expect(find.text('Catálogo TECNOGHM'), findsOneWidget);
    expect(find.text('Mis Estadísticas'), findsOneWidget);
    expect(find.text('Tu rol todavía no tiene nada que mostrar aquí.'), findsNothing);
  });

  testWidgets('Admin ve informe consolidado por vendedor en TecnoPanelPantalla', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/api/chat/v1/tecno/resumen')) {
        return respuestaJson({
          'ok': true,
          'es_admin': true,
          'vendedor_id': null,
          'vendedores': [
            {'id': 20, 'nombre': 'Carlos Tecno'},
            {'id': 21, 'nombre': 'Ana Tecno'},
          ],
          'vendedor': {'id': 7, 'nombre': 'Informatica', 'rol': 'Administrador'},
          'secciones': {'ventas': true, 'comisiones': true, 'catalogo': true, 'estadisticas': true},
          'periodo': {'desde': '2026-11-21', 'hasta': '2026-12-20', 'etiqueta': '21/11 – 20/12'},
          'periodos': [
            {'desde': '2026-11-21', 'hasta': '2026-12-20', 'etiqueta': '21/11 – 20/12'},
          ],
          'kpis': {
            'ventas_netas': 250.0,
            'cobrado': 250.0,
            'por_cobrar': 0.0,
            'tasa_cobro': 100.0,
            'facturas_total': 2,
            'facturas_canceladas': 2,
            'facturas_pendientes': 0,
            'comision_ganada': 25.0,
            'comision_pendiente': 0.0,
            'pagar': 25.0,
            'estado_pago': 'pendiente',
            'productos_con_stock': 5,
          },
          'por_vendedor': [
            {
              'vendedor_id': 21,
              'vendedor': 'Ana Tecno',
              'facturas_total': 1,
              'unidades_con_comision': 2,
              'total_ventas': 150.0,
              'total_cobrado': 150.0,
              'tasa_cobro': 100.0,
              'comision_ganada': 15.0,
              'pagar': 15.0,
              'meta_unidades': 4,
              'cumplimiento_pct': 50.0,
            },
            {
              'vendedor_id': 20,
              'vendedor': 'Carlos Tecno',
              'facturas_total': 1,
              'unidades_con_comision': 1,
              'total_ventas': 100.0,
              'total_cobrado': 100.0,
              'tasa_cobro': 100.0,
              'comision_ganada': 10.0,
              'pagar': 10.0,
              'meta_unidades': 0,
              'cumplimiento_pct': null,
            },
          ],
        });
      }
      return respuestaJson({'ok': true});
    });

    final api = Api(cliente: mock)..token = 'tok-adm';
    await tester.pumpWidget(
      MaterialApp(home: TecnoPanelPantalla(api: api)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Consolidado de todos los vendedores TECNOGHM'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Informe Agrupado por Vendedor'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Informe Agrupado por Vendedor'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Ana Tecno'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Ana Tecno'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Carlos Tecno'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Carlos Tecno'), findsOneWidget);
  });
}
