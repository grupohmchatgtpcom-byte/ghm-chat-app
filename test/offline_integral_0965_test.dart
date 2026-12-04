import 'dart:convert';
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
import 'package:chat_ghm/estado/checkin_diario_estado.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/bitacora_vehiculos.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late AlmacenEnMemoria local;
  late File fotoPrueba1;
  late File fotoPrueba2;

  setUp(() async {
    tmpDir = await Directory.systemTemp.createTemp('ghm_offline_0965_test_');
    CatalogoOffline.carpetaDePrueba = Directory('${tmpDir.path}/catalogo')..createSync(recursive: true);
    VisitasOffline.carpetaDePrueba = Directory('${tmpDir.path}/visitas')..createSync(recursive: true);
    ColaPedidosOffline.carpetaDePrueba = Directory('${tmpDir.path}/pos_cola')..createSync(recursive: true);
    CobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros')..createSync(recursive: true);
    ColaCobrosOffline.carpetaDePrueba = Directory('${tmpDir.path}/cobros_cola')..createSync(recursive: true);
    ConteosOffline.carpetaDePrueba = Directory('${tmpDir.path}/conteos')..createSync(recursive: true);
    ColaCheckinDiarioOffline.carpetaDePrueba = Directory('${tmpDir.path}/checkin_cola')..createSync(recursive: true);
    DescargaSegundoPlano.instancia.modoPrueba = true;

    fotoPrueba1 = File('${tmpDir.path}/comprobante1.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
    fotoPrueba2 = File('${tmpDir.path}/averia1.jpg')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xD9]);

    local = AlmacenEnMemoria();
    RedTelefono.instancia.wifiDePrueba = false;
    RedTelefono.instancia.conectadoDePrueba = true;
    SincronizadorOffline.instancia.ahora = () => DateTime(2026, 12, 4, 9, 0);
    SincronizadorOffline.instancia.detener(limpiarResumen: true);
  });

  tearDown(() async {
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
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  });

  Arranque arranqueAdmin() => Arranque.fromJson({
        'usuario': {'id': 77, 'username': 'operador', 'nombre': 'Carlos Operador'},
        'perfil': {'rol': 'Gerente'},
        'permisos': {'admin': true, 'administrar': true, 'crear_grupo': true, 'crear_privado': true},
        'herramientas_propias': ['catalogo', 'cobro', 'conteo_inventario', 'checkin_diario', 'pedido'],
        'servidor': {'ahora': '2026-12-04T09:00:00-04:00', 'zona': 'America/Caracas', 'capacidades': []},
        'cuenta': {'puede_cambiar': false},
      });

  test('Api.get sirve CacheOffline al instante (0 ms) cuando sinConexionConfirmada y captura HandshakeException', () async {
    final cache = CacheOffline(local, usuarioId: () => 77);
    await cache.guardar('/mi-panel/datos', null, {
      'ok': true,
      'secciones': {'pedidos': true},
      'pedidos': [],
      'filtros': {'alcance': 'mios', 'estado': 'todos', 'periodo': 'todo'},
    });

    // 1. Con sinConexionConfirmada = true, ni siquiera espera a un socket colgado de 10 s.
    RedTelefono.instancia.conectadoDePrueba = false;
    final apiColgada = Api(
      cliente: MockClient((_) async {
        await Future<void>.delayed(const Duration(seconds: 10));
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    final sw = Stopwatch()..start();
    final respRapida = await apiColgada.get('/mi-panel/datos');
    sw.stop();
    expect(esRespuestaOffline(respRapida), isTrue);
    expect(sw.elapsedMilliseconds, lessThan(400));

    // 2. Con red aparente pero fallo TLS (HandshakeException), también cae a CacheOffline sin explotar.
    RedTelefono.instancia.conectadoDePrueba = true;
    final apiTls = Api(
      cliente: MockClient((_) async => throw const HandshakeException('TLS cortado')),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    final respTls = await apiTls.get('/mi-panel/datos');
    expect(esRespuestaOffline(respTls), isTrue);
  });

  testWidgets('SincronizadorOffline usa servicio de segundo plano y deja Proceso, Pedidos, Conteo y Vehículo listos offline', (tester) async {
    RedTelefono.instancia.wifiDePrueba = true;
    RedTelefono.instancia.conectadoDePrueba = true;

    var vioServicioActivo = false;
    final rutasVistas = <String>[];

    Map<String, dynamic> datosPanel(String alcance) => {
          'ok': true,
          'conv_propia': 5,
          'control_diario': {'hechos': 1, 'total': 2, 'avisos': 0},
          'datos': {
            'secciones': {
              'pedidos': true,
              'proceso': true,
              'conteo': true,
              'checkin_diario': true,
              'vehiculos': true,
            },
            'pedidos': [
              {
                'id': 321,
                'folio': 'SO-321',
                'cliente': 'Repuestos Oriente',
                'vendedor': 'Carlos',
                'total': 180.0,
                'hace': 'hace 1h',
                'estado': 'ordered',
                'estado_label': 'Solicitado',
                'paso': 2,
                'denegado': false,
              }
            ],
            'filtros': {
              'alcance': alcance,
              'estado': 'todos',
              'periodo': 'todo',
              'equipo': true,
              'bandeja': true,
              'por_hacer': 1,
            },
          },
        };

    final cache = CacheOffline(local, usuarioId: () => 77);
    final apiOnline = Api(
      cliente: MockClient((r) async {
        if (DescargaSegundoPlano.instancia.activaEnPrueba) vioServicioActivo = true;
        final path = r.url.path;
        final qp = r.url.queryParameters;
        rutasVistas.add(qp.isEmpty ? path : '$path?${r.url.query}');

        if (path.endsWith('/mi-panel/datos')) {
          return respuestaJson(datosPanel(qp['alcance'] ?? 'mios'));
        }
        if (path.endsWith('/ajax/pedido')) {
          return respuestaJson({
            'ok': true,
            'conversacion_id': 5,
            'puede_ver': true,
            'acciones': [],
            'pedido': {'pedido_id': 321, 'folio': 'SO-321', 'cliente': 'Repuestos Oriente', 'total': 180.0, 'lineas': [], 'historial': []},
          });
        }
        if (path.endsWith('/mi-panel/proceso/inicio')) {
          return respuestaJson({
            'ok': true,
            'conv_propia': 5,
            'traslados': false,
            'pasos': [
              {
                'clave': 'facturar',
                'titulo': 'Facturación',
                'por_hacer': 1,
                'vistas': [
                  {'clave': 'pendientes', 'nombre': 'Por facturar'}
                ],
              }
            ],
            'conteos': {
              'facturar': {'pendientes': 1}
            },
          });
        }
        if (path.endsWith('/mi-panel/proceso/datos')) {
          return respuestaJson({
            'ok': true,
            'pedidos': [
              {'id': 321, 'folio': 'SO-321', 'cliente': 'Repuestos Oriente', 'total': 180.0, 'paso_accion': 'facturar'}
            ],
            'hay_mas': false,
          });
        }
        if (path.endsWith('/mi-panel/proceso/321')) {
          return respuestaJson({
            'ok': true,
            'id': 321,
            'folio': 'SO-321',
            'cliente': 'Repuestos Oriente',
            'lineas': [
              {'id': 1, 'producto': 'Pastilla de freno', 'cantidad': 2, 'ok': true}
            ],
          });
        }
        if (path.endsWith('/mi-panel/conteo-inventario')) {
          return respuestaJson({'ok': true, 'abiertos': [], 'de_otros': [], 'rechazados': [], 'enviados': []});
        }
        if (path.endsWith('/mi-panel/conteos/inicio') || path.endsWith('/mi-panel/conteos/datos')) {
          return respuestaJson({
            'ok': true,
            'titulo': 'Conteo de inventario',
            'vista': qp['vista'] ?? 'contando',
            'vistas': [
              {'clave': 'contando', 'nombre': 'Contando'},
              {'clave': 'revision', 'nombre': 'Revisión'},
            ],
            'fases': [],
            'conteos': {'contando': 0, 'revision': 1},
            'items': [],
            'de_otros': [],
            'ubicaciones': [
              {'id': 10, 'nombre': 'Almacén Valencia'}
            ],
          });
        }
        if (path.endsWith('/mi-panel/conteos/contar')) {
          return respuestaJson({
            'ok': true,
            'ubicaciones': [
              {'id': 10, 'nombre': 'Almacén Valencia', 'tienda': 'Valencia'}
            ],
          });
        }
        if (path.endsWith('/checkin-diario/inicio')) {
          if (path.contains('/mi-panel/')) {
            return respuestaJson({
              'ok': true,
              'lavado': true,
              'hoy': '2026-12-04',
              'vehiculos': [
                {'id': 9, 'placa': 'AB123CD', 'nombre': 'NPR Blanco'}
              ],
              'preguntas': [],
              'tipos': [],
            });
          }
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-04',
            'vehiculos': [
              {'id': 9, 'placa': 'AB123CD', 'nombre': 'NPR Blanco'}
            ],
            'preguntas': [],
          });
        }
        if (path.endsWith('/mi-panel/checkin-diario/bitacora')) {
          return respuestaJson({
            'ok': true,
            'fecha': '2026-12-04',
            'hoy': true,
            'hoy_es': '2026-12-04',
            'habil': true,
            'falta': {
              'chequeo': {'sin': 0, 'hechos': 2, 'total': 2, 'avisos': 0, 'justificados': 0},
              'avisos': 0,
            },
            'eventos': [],
          });
        }
        if (path.endsWith('/ajax/cobro')) {
          final acc = qp['accion'] ?? '';
          if (acc == 'inicio') {
            return respuestaJson({
              'ok': true,
              'hoy': '2026-12-04',
              'minima': '2026-11-28',
              'puede_multi_cliente': true,
              'bancos': ['Banesco'],
              'tasas': {
                'bcv': {'ok': true, 'valor': 50.0},
                'usdt': {'ok': true, 'valor': 55.0},
              },
              'recientes': [
                {'id': 501, 'nombre': 'Taller Los Andes', 'rif': 'J-111', 'deuda': 120.0}
              ],
            });
          }
          if (acc == 'mis_cobros') {
            return respuestaJson({'ok': true, 'cobros': []});
          }
          if (acc == 'clientes') {
            return respuestaJson({
              'ok': true,
              'clientes': [
                {'id': 501, 'nombre': 'Taller Los Andes', 'rif': 'J-111', 'deuda': 120.0}
              ],
            });
          }
          if (acc == 'cartera_offline') {
            return respuestaJson({
              'ok': true,
              'tasas_dias': {
                '2026-12-04': {
                  'bcv': {'ok': true, 'valor': 50.0},
                  'usdt': {'ok': true, 'valor': 55.0},
                }
              },
              'clientes': {
                '501': {
                  'facturas': [
                    {'numero': 'FAC-900', 'total': 120.0, 'pagado': 0.0, 'disponible': 120.0, 'elegible': true, 'moneda': 'divisa'}
                  ],
                  'tasa_habitual': 'usdt',
                  'vendedor': 'Carlos',
                  'en_revision': 0,
                }
              },
            });
          }
        }
        if (path.endsWith('/rutas/chat/mi-ruta')) {
          return respuestaJson({'ok': true, 'fecha': '2026-12-04', 'paradas': []});
        }
        if (path.endsWith('/rutas/chat/mis-clientes')) {
          return respuestaJson({'ok': true, 'items': []});
        }
        if (path.endsWith('/rutas/chat/mis-pedidos')) {
          return respuestaJson({'ok': true, 'conteos': {}, 'items': []});
        }
        if (path.endsWith('/catalogo/filtros') || path.endsWith('/catalogo/productos')) {
          return respuestaJson({'ok': true, 'ubicaciones': [], 'items': []});
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    await tester.runAsync(() async {
      await SincronizadorOffline.instancia.cargarPreferencia(local, usuarioId: 77);
      await SincronizadorOffline.instancia.descargarAhora(
        api: apiOnline,
        local: local,
        arranque: arranqueAdmin(),
      );
    });

    expect(vioServicioActivo, isTrue, reason: 'El servicio en segundo plano debe encenderse durante la descarga');
    expect(DescargaSegundoPlano.instancia.activaEnPrueba, isFalse, reason: 'Debe apagarse al concluir');
    expect(rutasVistas.any((r) => r.contains('/mi-panel/proceso/datos')), isTrue);
    expect(rutasVistas.any((r) => r.contains('/mi-panel/proceso/321')), isTrue);
    expect(rutasVistas.any((r) => r.contains('alcance=equipo')), isTrue);
    expect(rutasVistas.any((r) => r.contains('cartera_offline')), isTrue);

    // Ahora cortamos totalmente la red y abrimos ProcesoPantalla y ControlDiarioEntrada: deben pintar al instante.
    RedTelefono.instancia.wifiDePrueba = false;
    RedTelefono.instancia.conectadoDePrueba = false;
    final apiOffline = Api(
      cliente: MockClient((_) async => throw const SocketException('Modo avión')),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: apiOffline)));
    await tester.pumpAndSettle();
    expect(find.text('Facturación'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: ControlDiarioEntrada(api: apiOffline)));
    await tester.pumpAndSettle();
    expect(find.text('Todos con chequeo'), findsOneWidget);
  });

  testWidgets('Cobros offline (Varios clientes + foto) se encolan, se ven en Mis cobros y sincronizan al reconectar', (tester) async {
    final cache = CacheOffline(local, usuarioId: () => 77);
    await tester.runAsync(() async {
      await CobrosOffline.instancia.preparar();
      final apiPrep = Api(
        cliente: MockClient((r) async {
          final acc = r.url.queryParameters['accion'] ?? '';
          if (acc == 'inicio') {
            return respuestaJson({
              'ok': true,
              'hoy': '2026-12-04',
              'minima': '2026-11-28',
              'puede_multi_cliente': true,
              'bancos': ['Banesco'],
              'negociacion': {
                'divisa': ['divisa', 'transferencia', 'efectivo_bs'],
                'bcv': ['transferencia', 'efectivo_bs'],
              },
              'tasas': {
                'bcv': {'ok': true, 'valor': 50.0},
                'usdt': {'ok': true, 'valor': 55.0},
              },
              'recientes': [
                {'id': 101, 'nombre': 'Ferretería Norte', 'rif': 'J-101', 'deuda': 100.0},
                {'id': 102, 'nombre': 'Ferretería Sur', 'rif': 'J-102', 'deuda': 80.0},
              ],
            });
          }
          if (acc == 'mis_cobros') {
            return respuestaJson({'ok': true, 'cobros': []});
          }
          if (acc == 'clientes') {
            return respuestaJson({
              'ok': true,
              'clientes': [
                {'id': 101, 'nombre': 'Ferretería Norte', 'rif': 'J-101', 'deuda': 100.0},
                {'id': 102, 'nombre': 'Ferretería Sur', 'rif': 'J-102', 'deuda': 80.0},
              ],
            });
          }
          if (acc == 'cartera_offline') {
            return respuestaJson({
              'ok': true,
              'tasas_dias': {
                '2026-12-04': {
                  'bcv': {'ok': true, 'valor': 50.0},
                  'usdt': {'ok': true, 'valor': 55.0},
                }
              },
              'clientes': {
                '101': {
                  'facturas': [
                    {'numero': 'FAC-101', 'total': 100.0, 'pagado': 0.0, 'disponible': 100.0, 'elegible': true, 'moneda': 'divisa'}
                  ],
                  'tasa_habitual': 'usdt',
                  'vendedor': 'Carlos',
                  'en_revision': 0,
                },
                '102': {
                  'facturas': [
                    {'numero': 'FAC-102', 'total': 80.0, 'pagado': 0.0, 'disponible': 80.0, 'elegible': true, 'moneda': 'divisa'}
                  ],
                  'tasa_habitual': 'usdt',
                  'vendedor': 'Carlos',
                  'en_revision': 0,
                },
              },
            });
          }
          return respuestaJson({'ok': true});
        }),
      )
        ..token = 'tok-77'
        ..cacheOffline = cache;

      final n = await CobrosOffline.instancia.prepararCarteraOffline(apiPrep, usuarioId: 77);
      expect(n, 2);
    });

    // Ahora sin conexión registramos un cobro de Varios clientes con foto.
    RedTelefono.instancia.conectadoDePrueba = false;
    final apiSinRed = Api(
      cliente: MockClient((_) async => throw const SocketException('Sin señal')),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    await tester.runAsync(() async {
      final estado = CobroEstado(api: apiSinRed, local: local, miId: 77, conv: 12);
      await estado.iniciar();
      expect(estado.cargando, isFalse);
      expect(estado.error, isNull);
      expect(estado.modoOffline, isTrue);

      await estado.buscar('Ferretería');
      expect(estado.resultados.length, 2);

      estado.alternarModoMultiCliente(true);
      final errMulti = await estado.elegirClientesMultiples(estado.resultados);
      expect(errMulti, isNull);
      expect(estado.esMultiCliente, isTrue);
      expect(estado.facturas.map((f) => f.numero).toList(), ['FAC-101', 'FAC-102']);
      expect(estado.facturas.first.clienteNombre, 'Ferretería Norte');

      estado.marcar('FAC-101');
      estado.marcar('FAC-102');
      await estado.elegirMetodo('divisa', 'zelle');
      estado.monto = '180';
      estado.fotos.add(fotoPrueba1);

      await estado.revisar();
      expect(estado.errores, isEmpty);
      expect(estado.revision?['sin_red'], isTrue);

      final errEnvio = await estado.enviar();
      expect(errEnvio, isNull);
      expect(estado.enviado?['_encolado_offline'], isTrue);
      expect(ColaCobrosOffline.instancia.pendientesDe(77).length, 1);
    });

    // Verificamos que MisCobrosPantalla muestre la tarjeta de la cola offline sin conexión.
    final estadoMisCobros = CobroEstado(api: apiSinRed, local: local, miId: 77);
    final appOffline = AppEstado(api: apiSinRed, almacen: AlmacenFalso('tok-77'), local: local)..arranque = arranqueAdmin();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: appOffline,
        child: MaterialApp(home: MisCobrosPantalla(estado: estadoMisCobros)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mis_cobros_cola_offline')), findsOneWidget);
    expect(find.textContaining('Ferretería Norte'), findsWidgets);

    // Reconectamos y sincronizamos automáticamente la cola.
    RedTelefono.instancia.conectadoDePrueba = true;
    Map<String, String>? camposSubidos;
    await tester.runAsync(() async {
      final apiOnline = Api(
        cliente: MockClient((r) async {
          final bodyTxt = utf8.decode(r.bodyBytes, allowMalformed: true);
          if (bodyTxt.contains('contacts_multiples')) {
            camposSubidos = {'raw': bodyTxt};
          }
          return respuestaJson({'ok': true, 'id': 9001, 'referencia_interna': 'COB-9001'});
        }),
      )
        ..token = 'tok-77'
        ..cacheOffline = cache;

      final enviados = await ColaCobrosOffline.instancia.sincronizar(apiOnline, 77, local: local);
      expect(enviados, 1);
      expect(ColaCobrosOffline.instancia.pendientesDe(77), isEmpty);
      expect(camposSubidos?['raw'], contains('[101,102]'));
    });
  });

  test('Conteo de inventario offline busca en CatalogoOffline, guarda foto local, finaliza y sincroniza al volver internet', () async {
    await CatalogoOffline.instancia.preparar();
    // Sembramos un almacén descargado en CatalogoOffline usando su endpoint estándar.
    final apiSemilla = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/catalogo/inicio') || r.url.path.endsWith('/catalogo/filtros')) {
          return respuestaJson({
            'ok': true,
            'location_id': 20,
            'ubicaciones': [
              {'id': 20, 'nombre': 'Depósito Barquisimeto'}
            ],
          });
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          if (r.url.queryParameters['modo'] == 'filtros') {
            return respuestaJson({'ok': true, 'data': []});
          }
          return respuestaJson({
            'ok': true,
            'total': 2,
            'last_page': 1,
            'data': [
              {
                'id': 5001,
                'variation_id': 5001,
                'product_id': 4001,
                'nombre': 'Amortiguador Delantero Hilux',
                'sub_sku': '759000111',
                'stock': 8,
                'unidad': 'UND',
                'marca': 'KYB',
                'categoria': 'Suspensión',
                'price_detal': 45.0,
              },
              {
                'id': 5002,
                'variation_id': 5002,
                'product_id': 4002,
                'nombre': 'Bujía Iridium Corolla',
                'sub_sku': '759000222',
                'stock': 0,
                'unidad': 'UND',
                'marca': 'NGK',
                'categoria': 'Motor',
                'price_detal': 12.0,
              },
            ],
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..token = 'tok-77';

    await CatalogoOffline.instancia.descargarTodos(
      apiSemilla,
      usuarioId: 77,
      locationIds: const [20],
      incluirFotos: false,
    );

    // Sin conexión: abrimos conteo sin caché previa de /mi-panel/conteos/contar (usa fallback de CatalogoOffline).
    RedTelefono.instancia.conectadoDePrueba = false;
    final apiSinRed = Api(
      cliente: MockClient((_) async => throw const SocketException('Sin red en el galpón')),
    )
      ..token = 'tok-77'
      ..cacheOffline = CacheOffline(local, usuarioId: () => 77);

    final conteo = ConteoContarEstado(api: apiSinRed, local: local, miId: 77);
    await conteo.abrir();
    expect(conteo.etapa, EtapaContar.tienda);
    expect(conteo.ubicaciones.length, 1);
    expect(conteo.ubicaciones.first['id'], 20);

    conteo.empezarEn(conteo.ubicaciones.first);
    expect(conteo.etapa, EtapaContar.contando);

    // Productos con stock > 0 desde CatalogoOffline:
    final enStock = await conteo.productos('');
    expect(enStock.length, 1);
    expect(enStock.first['variation_id'], 5001);

    // Producto con stock 0 encontrado por lector de código de barras offline:
    final porCodigo = await conteo.buscarCodigo('759000222');
    expect(porCodigo, isNotNull);
    expect(porCodigo!['variation_id'], 5002);

    // Subimos foto sin red -> ruta `local:...` y agregamos la línea contada.
    final fotoLocal = await conteo.subirFoto(fotoPrueba1);
    expect(ConteosOffline.esFotoLocal(fotoLocal.path), isTrue);
    expect(ConteosOffline.archivoFotoLocal(fotoLocal.path).existsSync(), isTrue);

    final lin1 = LineaConteo.deProducto(enStock.first, 8)..fotos.add(fotoLocal);
    conteo.agregar(lin1);

    // Finalizamos el conteo sin red -> queda marcado pendiente_finalizar en ColaConteosOffline.
    final errFin = await conteo.terminar();
    expect(errFin, isNull);
    expect(conteo.etapa, EtapaContar.terminado);
    expect(conteo.msgFin, contains('sin conexión'));

    final pendientes = await ColaConteosOffline.instancia.listarPendientes(local, 77);
    expect(pendientes.length, 1);
    expect(pendientes.first['pendiente_finalizar'], isTrue);

    // Reconectamos y sincronizamos: foto -> /inventory-counts -> /mi-panel/conteos/888/accion (finalizar).
    RedTelefono.instancia.conectadoDePrueba = true;
    final pasosServidor = <String>[];
    String? bodyStore;
    final apiOnline = Api(
      cliente: MockClient((r) async {
        pasosServidor.add(r.url.path);
        if (r.url.path.endsWith('/inventory-counts/upload-photo')) {
          return respuestaJson({'ok': true, 'path': 'conteos/2026/remota_1.jpg', 'subida_at': '09:10'});
        }
        if (r.url.path.endsWith('/inventory-counts')) {
          bodyStore = r.body;
          return respuestaJson({'success': true, 'inventory_count_id': 888, 'revision': 1});
        }
        if (r.url.path.endsWith('/mi-panel/conteos/888/accion')) {
          return respuestaJson({'ok': true, 'msg': 'Conteo enviado a revisión.'});
        }
        return respuestaJson({'ok': true});
      }),
    )..token = 'tok-77';

    final subidos = await ColaConteosOffline.instancia.sincronizar(apiOnline, 77, local: local);
    expect(subidos, 1);
    expect(pasosServidor, [
      '/api/chat/v1/inventory-counts/upload-photo',
      '/api/chat/v1/inventory-counts',
      '/api/chat/v1/mi-panel/conteos/888/accion',
    ]);
    expect(bodyStore, contains('conteos/2026/remota_1.jpg'));
    expect(bodyStore, isNot(contains('local:')));
    expect(await ColaConteosOffline.instancia.listarPendientes(local, 77), isEmpty);
    conteo.dispose();
  });

  test('Check-in diario de vehículo funciona desde cualquier chat sin conexión, encola averías y sincroniza al reconectar', () async {
    final cache = CacheOffline(local, usuarioId: () => 77);
    // El sincronizador precarga con conv=0, y el alias permite abrir desde cualquier conv (ej. conv=99).
    await cache.guardar('/checkin-diario/inicio', const {'conv': '0'}, {
      'ok': true,
      'hoy': '2026-12-04',
      'motivos': ['En taller'],
      'averias': true,
      'urgencias': [
        {'clave': 'urgente', 'nombre': 'Urgente'}
      ],
      'vehiculos': [
        {'id': 14, 'placa': 'XY987ZT', 'nombre': 'Hilux Carga'}
      ],
      'preguntas': [
        {
          'id': 1,
          'texto': 'Estado de cauchos',
          'tipo': 'opciones',
          'obligatoria': true,
          'con_foto': true,
          'opciones': [
            {'t': 'Bien', 'mal': false},
            {'t': 'Liso', 'mal': true},
          ],
        }
      ],
    });

    RedTelefono.instancia.conectadoDePrueba = false;
    final apiSinRed = Api(
      cliente: MockClient((_) async => throw const SocketException('Sin cobertura')),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    final cd = CheckinDiarioEstado(apiSinRed, conv: 99, local: local, miId: 77);
    await cd.abrir();
    expect(cd.error, isNull);
    expect(cd.vehiculos.length, 1);

    cd.elegirVehiculo(cd.vehiculos.first);
    final preg = cd.preguntas.first;
    cd.responder(preg, 'Liso');
    cd.ponerFoto(preg, fotoPrueba1);
    expect(cd.siguiente(), isNull);

    final av = cd.nuevaAveria(preg)
      ..urgencia = 'urgente'
      ..fotos.clear()
      ..fotos.add(fotoPrueba2);
    expect(cd.faltaEnAveria(av), isNull);
    cd.averias.add(av);

    final errEnvioCd = await cd.enviar();
    expect(errEnvioCd, isNull);
    expect(cd.enviado?['_encolado_offline'], isTrue);
    expect(ColaCheckinDiarioOffline.instancia.pendientesDe(77).length, 1);

    // Al volver internet, ColaCheckinDiarioOffline sube el formulario multipart con cliente_uuid, fotos y averías.
    RedTelefono.instancia.conectadoDePrueba = true;
    String? cuerpoRecibido;
    final apiOnline = Api(
      cliente: MockClient((r) async {
        cuerpoRecibido = utf8.decode(r.bodyBytes, allowMalformed: true);
        return respuestaJson({'ok': true, 'id': 450});
      }),
    )
      ..token = 'tok-77'
      ..cacheOffline = cache;

    final subidos = await ColaCheckinDiarioOffline.instancia.sincronizar(apiOnline, 77, local: local);
    expect(subidos, 1);
    expect(ColaCheckinDiarioOffline.instancia.pendientesDe(77), isEmpty);
    expect(cuerpoRecibido, contains('cliente_uuid'));
    expect(cuerpoRecibido, contains('fotos[1]'));
    expect(cuerpoRecibido, contains('averia_fotos[0][]'));
  });
}
