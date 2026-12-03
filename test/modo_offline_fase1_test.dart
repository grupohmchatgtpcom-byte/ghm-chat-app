import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/pantallas/ficha_cotizacion.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/pantallas/ficha_tramite.dart';
import 'package:chat_ghm/pantallas/ficha_visita.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

Map<String, dynamic> _arranqueJson({required int id, required String nombre}) => {
      'ok': true,
      'usuario': {'id': id, 'username': nombre.toLowerCase(), 'nombre': nombre},
      'perfil': {},
      'permisos': {'admin': false},
      'herramientas_propias': [],
      'tiempo_real': null,
      'servidor': {'ahora': '2026-12-03 10:00:00', 'zona': 'America/Caracas'},
    };

Map<String, dynamic> _miPanelJson({int procesoPorHacer = 4}) => {
      'ok': true,
      'conv_propia': 1,
      'proceso_por_hacer': procesoPorHacer,
      'puede_solicitar': false,
      'puede_presupuestar': false,
      'puede_metas': true,
      'pasos_v2': {
        '1': {'label': 'Solicitado'},
      },
      'por_hacer_pasos': {},
      'estados_pedido': {},
      'periodos_pedido': {},
      'datos': {
        'secciones': {'proceso': true, 'pedidos': true},
        'pedidos': [],
        'filtros': {},
        'solicitudes': [],
        'presupuestos': [],
        'descuentos': [],
      },
    };

void main() {
  test('CacheOffline guarda GET permitidos, devuelve offline sin disparar alResponder y no pisa con errores lógicos', () async {
    var red = true;
    var modoErrorLogico = false;
    var antiBots = false;
    var respondio = 0;

    final local = AlmacenEnMemoria();
    var uid = 10;
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (antiBots) {
          return http.Response('<html><body>Checking your browser Imunify360</body></html>', 200);
        }
        if (r.url.path.endsWith('/mi-panel/datos')) {
          if (modoErrorLogico) return respuestaJson({'success': 0, 'msg': 'Error temporal'});
          return respuestaJson(_miPanelJson(procesoPorHacer: 7));
        }
        if (r.url.path.endsWith('/ajax/pedido')) {
          return respuestaJson({
            'ok': true,
            'pedido': {
              'pedido_id': 900,
              'folio': 'PED-900',
              'cliente': 'Ferretería Central',
              'vendedor': 'Ana',
              'total': 120.5,
              'estado': 'solicitado',
              'estado_label': 'Solicitado',
              'lineas': [
                {'producto': 'Aceite 20W50', 'cantidad': 2, 'unidad': 'cj', 'precio': 60.25, 'subtotal': 120.5},
              ],
              'historial': [
                {'fecha': '03/12', 'label': 'Solicitado', 'usuario': 'Ana'},
              ],
            },
            'acciones': [
              {'clave': 'autorizar', 'label': 'Autorizar'},
            ],
          });
        }
        if (r.url.path.endsWith('/ajax/ficha_info')) {
          return respuestaJson({
            'ok': true,
            'mensaje_id': 60,
            'entidad_tipo': 'egreso',
            'entidad_id': 321,
            'estado_vivo': 'aprobado',
            'snapshot': {'descripcion': 'Pago flete', 'monto_usd': 45.0},
            'detalles_completos': {'descripcion': 'Pago flete', 'monto_usd': 45.0},
            'acciones_disponibles': [],
          });
        }
        return respuestaJson({'ok': true, 'ruta': r.url.path});
      }),
    );
    api.alResponder = () => respondio++;
    api.cacheOffline = CacheOffline(local, usuarioId: () => uid);

    final panelOnline = await api.get('/mi-panel/datos');
    expect(esRespuestaOffline(panelOnline), isFalse);
    expect(panelOnline['proceso_por_hacer'], 7);
    expect(respondio, 1);

    // Respuesta lógica de error no debe sobrescribir la caché válida previa.
    modoErrorLogico = true;
    final panelErr = await api.get('/mi-panel/datos');
    expect(panelErr['success'], 0);
    modoErrorLogico = false;

    // Las rutas excluidas no se guardan ni se devuelven en caché.
    await api.get('/ajax/poll', query: {'conv': '5'});
    await api.get('/ajax/mensajes', query: {'conv': '5'});
    await api.get('/arranque');

    // Alias cruzados para pedido (mensaje_id=50 -> pedido_id=900) y trámite (mensaje_id=60 -> egreso #321).
    await api.get('/ajax/pedido', query: {'mensaje_id': '50'});
    await api.get('/ajax/ficha_info', query: {'mensaje_id': '60'});

    // Apagamos la red: debe servir desde caché sin incrementar alResponder.
    final respuestasOnline = respondio;
    red = false;
    final panelOffline = await api.get('/mi-panel/datos');
    expect(esRespuestaOffline(panelOffline), isTrue);
    expect(fechaRespuestaOffline(panelOffline), isNotEmpty);
    expect(panelOffline['proceso_por_hacer'], 7);
    expect(respondio, respuestasOnline, reason: 'una lectura offline NO debe disparar api.alResponder');

    final pedPorId = await api.get('/ajax/pedido', query: {'pedido_id': '900', 'conv': '1'});
    expect(esRespuestaOffline(pedPorId), isTrue);
    expect((pedPorId['pedido'] as Map)['folio'], 'PED-900');

    final tramPorEntidad = await api.get('/ajax/ficha_info', query: {'entidad_tipo': 'egreso', 'entidad_id': '321'});
    expect(esRespuestaOffline(tramPorEntidad), isTrue);
    expect((tramPorEntidad['snapshot'] as Map)['descripcion'], 'Pago flete');

    // Anti-bots también usa respaldo offline.
    red = true;
    antiBots = true;
    final panelAntiBots = await api.get('/mi-panel/datos');
    expect(esRespuestaOffline(panelAntiBots), isTrue);

    // Rutas excluidas sí lanzan ApiError.sinRed aunque hayan respondido antes.
    red = false;
    await expectLater(api.get('/ajax/poll', query: {'conv': '5'}), throwsA(isA<ApiError>()));
    await expectLater(api.get('/arranque'), throwsA(isA<ApiError>()));

    // Aislamiento por usuarioId: otro usuario no ve la caché del usuario 10.
    uid = 99;
    await expectLater(api.get('/mi-panel/datos'), throwsA(isA<ApiError>()));
  });

  test('AppEstado.cerrarSesion limpia caché offline del usuario', () async {
    var red = true;
    final local = AlmacenEnMemoria();
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/arranque')) return respuestaJson(_arranqueJson(id: 3, nombre: 'María'));
        if (r.url.path.endsWith('/mi-panel/datos')) return respuestaJson(_miPanelJson());
        return respuestaJson({'ok': true});
      }),
    );
    final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_t'), local: local);
    await app.iniciar();
    await api.get('/mi-panel/datos');
    expect(await api.tieneCache('/mi-panel/datos'), isTrue);

    await app.cerrarSesion();
    expect(local.datos, isEmpty);
    red = false;
    await expectLater(api.get('/mi-panel/datos'), throwsA(isA<ApiError>()));
  });

  testWidgets('MiPanelPantalla sin red abre con últimos datos guardados y muestra BannerDatosOffline', (tester) async {
    var red = true;
    final local = AlmacenEnMemoria()..datos['arranque'] = jsonEncode(_arranqueJson(id: 3, nombre: 'María'));
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/arranque')) return respuestaJson(_arranqueJson(id: 3, nombre: 'María'));
        if (r.url.path.endsWith('/mi-panel/datos')) return respuestaJson(_miPanelJson(procesoPorHacer: 9));
        return respuestaJson({'ok': true});
      }),
    );
    final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_t'), local: local);
    await app.iniciar();

    // Carga online inicial (se guarda en CacheOffline).
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(home: MiPanelPantalla()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Proceso de facturación'), findsOneWidget);
    expect(find.textContaining('Sin conexión'), findsNothing);

    // Desmontamos, apagamos la red y volvemos a montar MiPanelPantalla.
    await tester.pumpWidget(const SizedBox());
    red = false;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(home: MiPanelPantalla()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Proceso de facturación'), findsOneWidget);
    expect(find.textContaining('Sin conexión · mostrando últimos datos guardados'), findsOneWidget);
  });

  testWidgets('ProcesoPantalla offline enseña pasos guardados, muestra BannerDatosOffline y no dispara LlamadaRutaPantalla', (tester) async {
    var red = true;
    final local = AlmacenEnMemoria();
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/mi-panel/proceso/inicio')) {
          return respuestaJson({
            'ok': true,
            'mis_rutas': [
              {'id': 11, 'estado': 'cerrada', 'nombre': 'Ruta Este'},
            ],
            'pasos': [
              {'clave': 'autorizar', 'titulo': 'Autorizar', 'icono': '✅', 'color': '#2563EB'},
            ],
            'conteos': {
              'autorizar': {'esperan': 3},
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..cacheOffline = CacheOffline(local, usuarioId: () => 5);

    // Pre-cargamos /mi-panel/proceso/inicio estando online.
    await api.get('/mi-panel/proceso/inicio');
    red = false;

    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Proceso de facturación'), findsOneWidget);
    expect(find.text('Autorizar'), findsOneWidget);
    expect(find.textContaining('Sin conexión · mostrando últimos datos guardados'), findsOneWidget);
    // Sigue en ProcesoPantalla: no saltó a LlamadaRutaPantalla por la ruta cerrada guardada en caché.
    expect(find.text('Proceso de facturación'), findsOneWidget);
  });

  testWidgets('Precalentar herramientas ⊞ permite abrir menú offline en grupo no visitado y usa respaldo base si falta', (tester) async {
    var red = true;
    final local = AlmacenEnMemoria();
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/ajax/conversaciones')) {
          return respuestaJson({
            'ok': true,
            'conversaciones': [
              {...conversacionJson(id: 1, tipo: 'privada', titulo: 'Tú'), 'es_propia': true},
              conversacionJson(id: 20, tipo: 'grupo', titulo: 'VENTAS NORTE'),
            ],
          });
        }
        if (r.url.path.endsWith('/ajax/integraciones')) {
          final conv = r.url.queryParameters['conv'];
          return respuestaJson({
            'ok': true,
            'extensiones': [
              {
                'clave': 'pedido',
                'titulo': conv == '20' ? 'Nuevo pedido Norte' : 'Herramienta base',
                'icono': '🛒',
                'descripcion': 'Crear pedido.',
                'color': '#1D4ED8',
                'puede_crear': true,
              },
            ],
          });
        }
        if (r.url.path.endsWith('/ajax/mensajes')) {
          return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
        }
        return respuestaJson({'ok': true, 'carpetas': []});
      }),
    );

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local, miId: 4);
    try {
      await tester.runAsync(() async {
        await chats.cargar();
        await chats.precalentarHerramientas();
      });
      expect(local.datos.containsKey('u4_herramientas_20'), isTrue);
      expect(local.datos.containsKey('u4_herramientas_base'), isTrue);

      red = false;
      final app = AppEstado(
        api: api,
        almacen: AlmacenFalso(),
        local: local,
        archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))),
      )..arranque = Arranque.fromJson(_arranqueJson(id: 4, nombre: 'Luis'));

      // 1. Grupo 20 (precalentado pero nunca abierto antes en pantalla) -> abre con su menú propio.
      final grupo20 = Conversacion.fromJson(conversacionJson(id: 20, tipo: 'grupo', titulo: 'VENTAS NORTE'));
      await tester.pumpWidget(MultiProvider(
        key: const ValueKey('app-g20'),
        providers: [
          ChangeNotifierProvider.value(value: app),
          ChangeNotifierProvider.value(value: chats),
        ],
        child: MaterialApp(home: ConversacionPantalla(conversacion: grupo20, chats: chats)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo pedido Norte'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // 2. Grupo 99 (nuevo, sin clave propia) -> usa respaldo u{miId}_herramientas_base sin pantalla de error.
      final grupo99 = Conversacion.fromJson(conversacionJson(id: 99, tipo: 'grupo', titulo: 'GRUPO NUEVO'));
      await tester.pumpWidget(MultiProvider(
        key: const ValueKey('app-g99'),
        providers: [
          ChangeNotifierProvider.value(value: app),
          ChangeNotifierProvider.value(value: chats),
        ],
        child: MaterialApp(home: ConversacionPantalla(conversacion: grupo99, chats: chats)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Herramienta base'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    } finally {
      chats.dispose();
    }
  });

  testWidgets('Fichas precargadas se ven completas offline y fichas sin caché usan snapshotInicial como resumen', (tester) async {
    var red = true;
    final local = AlmacenEnMemoria();
    final api = Api(
      cliente: MockClient((r) async {
        if (!red) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/ajax/mensajes')) {
          return respuestaJson({
            'ok': true,
            'mensajes_fijados': [],
            'max_leido_id': 0,
            'hay_mas': false,
            'mensajes': [
              mensajeJson(
                id: 301,
                tipo: 'accion',
                accion: {
                  'clave': 'pedido',
                  'entidad_tipo': 'pedido',
                  'entidad_id': 501,
                  'snapshot': {'pedido_id': 501, 'folio': 'PED-501', 'cliente': 'Auto Repuestos'},
                },
              ),
            ],
          });
        }
        if (r.url.path.endsWith('/ajax/pedido')) {
          return respuestaJson({
            'ok': true,
            'pedido': {
              'pedido_id': 501,
              'folio': 'PED-501',
              'cliente': 'Auto Repuestos',
              'vendedor': 'Carlos',
              'total': 250.0,
              'estado': 'apartado',
              'estado_label': 'Apartado',
              'lineas': [
                {'producto': 'Filtro de aceite', 'cantidad': 5, 'unidad': 'und', 'precio': 50.0, 'subtotal': 250.0},
              ],
              'historial': [
                {'fecha': '02/12', 'label': 'Solicitado', 'usuario': 'Carlos'},
              ],
            },
            'acciones': [
              {'clave': 'verificar', 'label': 'Verificar'},
            ],
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..cacheOffline = CacheOffline(local, usuarioId: () => 8);

    final conv = Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo', titulo: 'Ventas'));
    final estadoConv = ConversacionEstado(api, conv, miId: 8, miNombre: 'Carlos', local: local, precalentarFichas: true);
    await estadoConv.cargar();
    await tester.runAsync(() => estadoConv.precalentarFichasRecientes());
    expect(await api.tieneCache('/ajax/pedido', query: {'mensaje_id': '301'}), isTrue);

    red = false;

    // 1. Pedido precargado: abre completo sin red, con productos e historial y sin botones de acción.
    await tester.pumpWidget(MaterialApp(key: const ValueKey('ficha-1'), home: FichaPedidoPantalla(api: api, mensajeId: 301, pedidoId: 501, conv: 5)));
    await tester.pumpAndSettle();
    expect(find.text('PED-501'), findsOneWidget);
    expect(find.text('Filtro de aceite'), findsOneWidget);
    expect(find.textContaining('Sin conexión · mostrando últimos datos guardados'), findsOneWidget);
    expect(find.textContaining('Las acciones se habilitan al recuperar internet'), findsOneWidget);

    // 2. Pedido nunca precargado con snapshotInicial: abre en modo resumen.
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('ficha-2'),
      home: FichaPedidoPantalla(
        api: api,
        mensajeId: 999,
        pedidoId: 999,
        conv: 5,
        snapshotInicial: const {
          'pedido_id': 999,
          'folio': 'PED-VIEJO',
          'cliente': 'Taller El Sol',
          'vendedor': 'Luis',
          'total': 88.0,
          'items_count': 3,
          'primer_item': 'Bujía Iridium',
          'estado': 'entregado',
          'estado_label': 'Entregado',
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('PED-VIEJO'), findsOneWidget);
    expect(find.text('Bujía Iridium'), findsOneWidget);
    expect(find.textContaining('mostrando el resumen guardado en el chat'), findsOneWidget);
    expect(find.textContaining('3 productos en total'), findsOneWidget);

    // 3. Cotización nunca precargada con snapshotInicial.
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('ficha-3'),
      home: FichaCotizacionPantalla(
        api: api,
        mensajeId: 998,
        conv: 5,
        snapshotInicial: const {
          'folio': 'COT-77',
          'cliente': 'Distribuidora Sur',
          'vendedor': 'Ana',
          'total': 310.0,
          'items_count': 2,
          'primer_item': 'Grasa Litio',
          'estado': 'solicitado',
          'estado_label': 'Solicitado',
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('COT-77'), findsOneWidget);
    expect(find.text('Grasa Litio'), findsOneWidget);
    expect(find.textContaining('mostrando el resumen guardado en el chat'), findsOneWidget);

    // 4. Visita nunca precargada con snapshotInicial.
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('ficha-4'),
      home: FichaVisitaPantalla(
        api: api,
        mensajeId: 997,
        conv: 5,
        snapshotInicial: const {
          'cliente': 'Lubricantes Lara',
          'vendedor': 'Pedro',
          'fecha': '01/12/2026',
          'nota': 'Cliente interesado en línea 5W30',
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Lubricantes Lara'), findsOneWidget);
    expect(find.text('Cliente interesado en línea 5W30'), findsOneWidget);
    expect(find.textContaining('mostrando el resumen guardado en el chat'), findsOneWidget);

    // 5. Trámite nunca precargado con snapshotInicial.
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('ficha-5'),
      home: FichaTramitePantalla(
        api: api,
        mensajeId: 996,
        entidadTipo: 'solicitud_pago',
        entidadId: 44,
        snapshotInicial: const {
          'descripcion': 'Compra papelería oficina',
          'proveedor': 'Papelera Centro',
          'monto_usd': 25.0,
          'estado': 'aprobado',
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Compra papelería oficina'), findsOneWidget);
    expect(find.textContaining('mostrando el resumen guardado en el chat'), findsOneWidget);
  });
}
