import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/api/catalogo_offline.dart';
import 'package:chat_ghm/api/checkin_diario_offline.dart';
import 'package:chat_ghm/api/cobros_offline.dart';
import 'package:chat_ghm/api/conteos_offline.dart';
import 'package:chat_ghm/api/descarga_segundo_plano.dart';
import 'package:chat_ghm/api/pos_offline.dart';
import 'package:chat_ghm/api/red_telefono.dart';
import 'package:chat_ghm/api/sincronizador_offline.dart';
import 'package:chat_ghm/api/visitas_offline.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/ajustes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late AlmacenEnMemoria local;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('ghm_sync_wifi_test_');
    CatalogoOffline.carpetaDePrueba = Directory('${tmpDir.path}/catalogo')..createSync(recursive: true);
    VisitasOffline.carpetaDePrueba = Directory('${tmpDir.path}/visitas')..createSync(recursive: true);
    ColaPedidosOffline.carpetaDePrueba = Directory('${tmpDir.path}/pos_cola')..createSync(recursive: true);
    CobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros')..createSync(recursive: true);
    ColaCobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros_cola')..createSync(recursive: true);
    ConteosOffline.carpetaDePrueba = Directory('${tmpDir.path}/conteos')..createSync(recursive: true);
    ColaCheckinDiarioOffline.carpetaDePrueba = Directory('${tmpDir.path}/checkin_cola')..createSync(recursive: true);
    DescargaSegundoPlano.instancia.modoPrueba = true;
    local = AlmacenEnMemoria();
    RedTelefono.instancia.wifiDePrueba = false;
    RedTelefono.instancia.conectadoDePrueba = true;
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 12, 5);
    SincronizadorOffline.instancia.detener(limpiarResumen: true);
  });

  tearDown(() {
    SincronizadorOffline.instancia.reiniciarParaPruebas();
    DescargaSegundoPlano.instancia.reiniciarParaPruebas();
    RedTelefono.instancia.wifiDePrueba = null;
    RedTelefono.instancia.conectadoDePrueba = null;
    CatalogoOffline.olvidarCarpeta();
    CatalogoOffline.carpetaDePrueba = null;
    VisitasOffline.reiniciarParaPruebas();
    ColaPedidosOffline.reiniciarParaPruebas();
    CobrosOffline.reiniciarParaPruebas();
    ConteosOffline.reiniciarParaPruebas();
    ColaCheckinDiarioOffline.reiniciarParaPruebas();
    try {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  Arranque arranquePrueba() => Arranque.fromJson({
        'usuario': {'id': 55, 'username': 'vendedor1', 'nombre': 'Pedro Vendedor'},
        'perfil': {'rol': 'Vendedor'},
        'permisos': {'admin': false, 'administrar': false, 'crear_grupo': true, 'crear_privado': true},
        'herramientas_propias': ['catalogo', 'mi_ruta', 'pedido', 'cotizacion'],
        'servidor': {'ahora': '2026-12-04T08:15:00-04:00', 'zona': 'America/Caracas', 'capacidades': []},
        'cuenta': {'puede_cambiar': false},
      });

  testWidgets('Interruptor en Ajustes viene encendido por defecto y persiste apagar/encender', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})))
      ..token = 'tok-sync'
      ..cacheOffline = CacheOffline(local, usuarioId: () => 55);
    final app = AppEstado(api: api, almacen: AlmacenFalso('tok-sync'), local: local)..arranque = arranquePrueba();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: const MaterialApp(home: AjustesPantalla(cuentas: SizedBox.shrink())),
      ),
    );
    await tester.pumpAndSettle();

    final swFinder = find.byKey(const ValueKey('ajuste_offline_wifi_switch'));
    expect(swFinder, findsOneWidget);
    expect(tester.widget<Switch>(swFinder).value, isTrue);

    await tester.tap(swFinder);
    await tester.pumpAndSettle();
    expect(SincronizadorOffline.instancia.activo, isFalse);
    expect(await local.leer(SincronizadorOffline.claveActivo), '0');

    await tester.tap(swFinder);
    await tester.pumpAndSettle();
    expect(SincronizadorOffline.instancia.activo, isTrue);
    expect(await local.leer(SincronizadorOffline.claveActivo), '1');
  });

  test('Horario estilo WhatsApp: fuera de 12pm/1am no descarga automático; a las 12pm y 1am sí descarga todo y una vez por turno', () async {
    RedTelefono.instancia.wifiDePrueba = true;
    final rutasPedidas = <String>[];
    final pngFalso = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

    final api = Api(
      cliente: MockClient((r) async {
        final path = r.url.path;
        rutasPedidas.add('$path${r.url.hasQuery ? '?${r.url.query}' : ''}');
        if (path.endsWith('/ajax/integraciones')) {
          return respuestaJson({
            'ok': true,
            'extensiones': [
              {'clave': 'catalogo', 'nombre': 'Catálogo'},
              {'clave': 'mi_ruta', 'nombre': 'Mi ruta'},
              {'clave': 'pedido', 'nombre': 'Nuevo pedido'},
              {'clave': 'cotizacion', 'nombre': 'Cotización'},
            ],
          });
        }
        if (path.endsWith('/ajax/mensajes')) {
          return respuestaJson({
            'ok': true,
            'mensajes': [
              mensajeJson(
                id: 700,
                tipo: 'ficha',
                accion: {
                  'clave': 'pedido',
                  'entidad_tipo': 'pedido',
                  'entidad_id': 88,
                  'snapshot': {'pedido_id': 88, 'folio': 'PED-0088', 'cliente': 'Cliente Demo'},
                },
              ),
            ],
            'hay_mas': false,
            'ediciones': 1,
          });
        }
        if (path.endsWith('/ajax/pedido')) {
          return respuestaJson({'ok': true, 'pedido': {'pedido_id': 88, 'folio': 'PED-0088'}});
        }
        if (path.endsWith('/mi-panel/datos')) {
          return respuestaJson({
            'ok': true,
            'datos': {
              'secciones': {'ventas': true, 'proceso': true, 'cashea': true, 'pedidos': true},
              'pedidos': [],
            },
            'puede_metas': true,
          });
        }
        if (path.endsWith('/mi-panel/metas/inicio')) {
          return respuestaJson({
            'ok': true,
            'yo': 55,
            'inicial': 55,
            'periodos': [
              {'clave': '2026-12', 'nombre': 'Dic 2026'},
              {'clave': '2026-11', 'nombre': 'Nov 2026'},
            ],
          });
        }
        if (path.endsWith('/mi-panel/metas/datos')) {
          if (r.url.queryParameters['seccion'] == 'comisiones') {
            return respuestaJson({'ok': true, 'success': true, 'tiene': true, 'cobrado': 1000, 'comision': 50, 'pagar': 50});
          }
          return respuestaJson({'ok': true, 'metas': []});
        }
        if (path.endsWith('/mi-panel/ventas/resumen')) {
          return respuestaJson({'ok': true, 'vendido': 1200, 'pct': 10});
        }
        if (path.endsWith('/mi-panel/ventas/inicio')) {
          return respuestaJson({'ok': true, 'hoy': '2026-12-04', 'facturas': true});
        }
        if (path.endsWith('/mi-panel/ventas/datos')) {
          final per = r.url.queryParameters['periodo'] ?? 'dia';
          return respuestaJson({
            'ok': true,
            'periodo': {'periodo': per, 'ref': per == 'mes' ? '2026-12' : (per == 'anio' ? '2026' : '2026-12-04')},
            'total': {'vendido': 1200, 'facturas': 1},
          });
        }
        if (path.endsWith('/mi-panel/ventas/facturas')) {
          return respuestaJson({
            'ok': true,
            'pagina': 1,
            'total': 1,
            'suma': 500,
            'facturas': [
              {'id': 901, 'numero': 'F-901', 'cliente': 'El Tornillo', 'total': 500},
            ],
          });
        }
        if (path.endsWith('/mi-panel/ventas/factura/901')) {
          return respuestaJson({'ok': true, 'id': 901, 'numero': 'F-901', 'cliente': 'El Tornillo', 'total': 500, 'lineas': []});
        }
        if (path.endsWith('/mi-panel/proceso/inicio')) {
          return respuestaJson({
            'ok': true,
            'traslados': true,
            'pasos': [
              {
                'clave': 'predespacho',
                'titulo': 'Predespacho',
                'vistas': [
                  {'clave': 'por_preparar', 'nombre': 'Por preparar'},
                  {'clave': 'devueltos', 'nombre': 'Devueltos'},
                ],
              },
            ],
            'conteos': {
              'predespacho': {'por_preparar': 2, 'devueltos': 0},
            },
            'mis_rutas': [],
          });
        }
        if (path.endsWith('/mi-panel/proceso/datos')) {
          return respuestaJson({
            'ok': true,
            'pedidos': [
              {'id': 301, 'folio': 'PED-301', 'clase': 'pedido'},
              {'id': 402, 'folio': 'TR-402', 'clase': 'traslado'},
            ],
            'hay_mas': false,
          });
        }
        if (path.endsWith('/mi-panel/proceso/301') || path.endsWith('/mi-panel/proceso/402')) {
          final id = path.endsWith('402') ? 402 : 301;
          return respuestaJson({
            'ok': true,
            'id': id,
            'lineas': [
              {'id': 1, 'producto': 'Aceite 20W50', 'cantidad': 2, 'apartado': false},
            ],
          });
        }
        if (path.endsWith('/mi-panel/cashea/resumen')) {
          return respuestaJson({'ok': true, 'saldo': 500});
        }
        if (path.endsWith('/mi-panel/cashea/inicio')) {
          return respuestaJson({'ok': true, 'hoy': '2026-12-04', 'ubicaciones': []});
        }
        if (path.endsWith('/mi-panel/cashea/datos')) {
          return respuestaJson({'ok': true, 'deuda': 500});
        }
        if (path.endsWith('/rutas/chat/inicio')) {
          return respuestaJson({'success': true, 'hoy': '2026-12-04'});
        }
        if (path.endsWith('/rutas/chat/mi-ruta')) {
          return respuestaJson({
            'success': true,
            'ruta': {
              'id': 10,
              'paradas': [
                {'id': 100, 'contact_id': 9, 'nombre': 'El Tornillo'},
              ],
            },
          });
        }
        if (path.endsWith('/rutas/chat/ruta-asignada')) {
          return respuestaJson({'success': true, 'rutas': []});
        }
        if (path.endsWith('/rutas/chat/mis-clientes')) {
          return respuestaJson({
            'success': true,
            'clientes': [
              {'id': 9, 'nombre': 'El Tornillo', 'rif': 'J-123', 'mobile': '0414'},
            ],
            'hay_mas': false,
          });
        }
        if (path.contains('/rutas/evaluar/')) {
          return respuestaJson({
            'success': true,
            'plantilla': [
              {'clave': 'exhibicion', 'etiqueta': 'Exhibición', 'tipo': 'si_no'},
            ],
            'facturas_vencidas': [],
            'cliente': {'id': 9, 'nombre': 'El Tornillo'},
          });
        }
        if (path.endsWith('/rutas/chat/mis-pedidos')) {
          return respuestaJson({'success': true, 'items': []});
        }
        if (path.endsWith('/pos/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicacion': 1,
            'ubicaciones': [
              {'id': 1, 'nombre': 'Galpón'},
              {'id': 2, 'nombre': 'Tienda'},
            ],
          });
        }
        if (path.endsWith('/pos/clientes')) {
          return respuestaJson({
            'success': true,
            'clientes': [
              {'id': 9, 'text': 'El Tornillo', 'customer_name': 'El Tornillo'},
            ],
          });
        }
        if (path.endsWith('/catalogo/inicio')) {
          final locQ = int.tryParse(r.url.queryParameters['location_id'] ?? '') ?? 1;
          return respuestaJson({
            'ok': true,
            'location_id': locQ,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'label_detal': 'Detal',
            'label_mayor': 'Mayor',
            'ubicaciones': [
              {'id': 1, 'nombre': 'Galpón', 'detal': [{'k': 'pd1', 'n': 'Detal'}], 'mayor': [{'k': 'pm1', 'n': 'Mayor'}]},
              {'id': 2, 'nombre': 'Tienda', 'detal': [{'k': 'pd1', 'n': 'Detal'}], 'mayor': [{'k': 'pm1', 'n': 'Mayor'}]},
            ],
          });
        }
        if (path.endsWith('/catalogo/productos')) {
          final loc = r.url.queryParameters['location_id'] ?? '1';
          return respuestaJson({
            'ok': true,
            'current_page': 1,
            'last_page': 1,
            'total': 1,
            'data': [
              {
                'id': loc == '1' ? 101 : 201,
                'product_id': loc == '1' ? 11 : 21,
                'product_name': 'Filtro $loc',
                'sub_sku': 'FIL-$loc',
                'price_detal': 12.5,
                'price_mayor': 10.0,
                'stock': 8,
                'image_url': '/img/filtro_$loc.png',
              },
            ],
          });
        }
        if (path.endsWith('.png')) {
          return http.Response.bytes(pngFalso, 200);
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-sync'
      ..cacheOffline = CacheOffline(local, usuarioId: () => 55);

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local, miId: 55)
      ..conversaciones = [
        Conversacion.fromJson(conversacionJson(id: 1, tipo: 'grupo', titulo: 'Ventas')),
      ];

    // 1) A las 8:15 a. m. (fuera de 12pm y 1am): NO dispara descarga automática.
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 8, 15);
    await SincronizadorOffline.instancia.intentarAutomatico(
      api: api,
      local: local,
      arranque: arranquePrueba(),
      chats: chats,
    );
    expect(rutasPedidas, isEmpty);

    // 2) A las 12:05 p. m. (turno automático del mediodía): descarga todo.
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 12, 5);
    await SincronizadorOffline.instancia.intentarAutomatico(
      api: api,
      local: local,
      arranque: arranquePrueba(),
      chats: chats,
    );

    // Verifica que descargó almacenes + fotos, POS, ruta, Proceso + Predespacho (pedido y traslado), Ventas (día/mes/año + factura) y Metas (con comisiones).
    final resumenes = await CatalogoOffline.instancia.listarResumenes(55);
    expect(resumenes.keys.toSet(), {1, 2});
    expect(resumenes[1]?.totalFotos, 1);
    expect(resumenes[2]?.totalFotos, 1);
    expect(await PosOffline.leerInicioCache(55, 'pedido'), isNotNull);
    expect(await PosOffline.leerClientesCache(55, 2, ''), isNotEmpty);
    expect(await api.leerCache('/mi-panel/datos'), isNotNull);
    expect(await api.leerCache('/mi-panel/metas/datos', query: {'vendedor': '55', 'periodo': '2026-12'}), isNotNull);
    expect(await api.leerCache('/mi-panel/metas/datos', query: {'seccion': 'comisiones', 'cierre': '2026-12'}), isNotNull);
    expect(await api.leerCache('/mi-panel/ventas/datos', query: {'periodo': 'mes'}), isNotNull);
    expect(await api.leerCache('/mi-panel/ventas/datos', query: {'periodo': 'anio'}), isNotNull);
    expect(await api.leerCache('/mi-panel/ventas/factura/901'), isNotNull);
    expect(await api.leerCache('/mi-panel/proceso/301'), isNotNull);
    expect(await api.leerCache('/mi-panel/proceso/402'), isNotNull);
    expect(await api.leerCache('/ajax/pedido', query: {'mensaje_id': '700'}), isNotNull);
    expect(await VisitasOffline.instancia.cargarResumen(55), isNotNull);
    expect(SincronizadorOffline.instancia.ultimaSincronizacionIso, isNotNull);

    // 3) Segunda apertura a las 12:30 p. m. del mismo turno no vuelve a disparar ninguna petición.
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 12, 30);
    final totalAntes = rutasPedidas.length;
    await SincronizadorOffline.instancia.intentarAutomatico(
      api: api,
      local: local,
      arranque: arranquePrueba(),
      chats: chats,
    );
    expect(rutasPedidas.length, totalAntes);

    // 4) A las 4:00 p. m. el vendedor puede descargar manualmente cuando quiera.
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 16, 0);
    await SincronizadorOffline.instancia.descargarAhora(
      api: api,
      local: local,
      arranque: arranquePrueba(),
      chats: chats,
    );
    expect(rutasPedidas.length, greaterThan(totalAntes));
  });

  test('Sin Wi-Fi no arranca y al perder Wi-Fi en medio detiene la descarga cooperativa', () async {
    final llamadas = <String>[];
    final api = Api(
      cliente: MockClient((r) async {
        llamadas.add(r.url.path);
        if (r.url.path.endsWith('/mi-panel/datos')) {
          // Simula que el teléfono salió a datos móviles a mitad de la descarga.
          RedTelefono.instancia.enWifiActual.value = false;
          return respuestaJson({
            'ok': true,
            'datos': {'secciones': {}},
            'puede_metas': false,
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-sync'
      ..cacheOffline = CacheOffline(local, usuarioId: () => 55);

    // Con Wi-Fi apagado: cero peticiones.
    RedTelefono.instancia.wifiDePrueba = false;
    await SincronizadorOffline.instancia.intentarAutomatico(api: api, local: local, arranque: arranquePrueba());
    expect(llamadas, isEmpty);

    // Con Wi-Fi encendido y caída a mitad: se detiene antes de bajar catálogo.
    RedTelefono.instancia.wifiDePrueba = true;
    await SincronizadorOffline.instancia.intentarAutomatico(api: api, local: local, arranque: arranquePrueba());
    expect(llamadas.any((p) => p.endsWith('/catalogo/inicio')), isFalse);
    expect(SincronizadorOffline.instancia.descargando, isFalse);
    expect(SincronizadorOffline.instancia.ultimoError, isNull);
  });
}
