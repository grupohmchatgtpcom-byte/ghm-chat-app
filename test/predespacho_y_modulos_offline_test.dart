import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/api/predespacho_offline.dart';
import 'package:chat_ghm/api/red_telefono.dart';
import 'package:chat_ghm/api/sincronizador_offline.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/pantallas/metas.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/ventas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmpDir;
  late AlmacenEnMemoria local;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('ghm_predespacho_off_test_');
    ColaPredespachoOffline.carpetaDePrueba = Directory('${tmpDir.path}/predespacho')..createSync(recursive: true);
    local = AlmacenEnMemoria();
    RedTelefono.instancia.conectadoDePrueba = true;
    RedTelefono.instancia.wifiDePrueba = true;
  });

  tearDown(() {
    ColaPredespachoOffline.reiniciarParaPruebas();
    RedTelefono.instancia.conectadoDePrueba = null;
    RedTelefono.instancia.wifiDePrueba = null;
    try {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('Turnos automáticos estilo WhatsApp solo activan 1:00 a. m. y 12:00 p. m.', () {
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 0, 45)), isNull);
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 1, 0)), '2026-12-21_01');
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 3, 30)), '2026-12-21_01');
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 8, 30)), isNull);
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 11, 59)), isNull);
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 12, 0)), '2026-12-21_12');
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 12, 50)), '2026-12-21_12');
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 13, 1)), isNull);
    expect(SincronizadorOffline.turnoAutomaticoEn(DateTime(2026, 12, 21, 19, 15)), isNull);

    final proxManana = SincronizadorOffline.proximoHorarioAutomatico(DateTime(2026, 12, 21, 9, 20));
    expect(proxManana.hour, 12);
    expect(proxManana.day, 21);

    final proxNoche = SincronizadorOffline.proximoHorarioAutomatico(DateTime(2026, 12, 21, 15, 0));
    expect(proxNoche.hour, 1);
    expect(proxNoche.day, 22);
  });

  test('CacheOffline cachea endpoints de TECNOGHM y resuelve alias cruzados de Ventas por período', () async {
    final cache = CacheOffline(local, usuarioId: () => 77);
    expect(cache.esCacheable('/tecno/resumen', null), isTrue);
    expect(cache.esCacheable('/tecno/comisiones', {'corte': '2026-12'}), isTrue);
    expect(cache.esCacheable('/entregas-ghm/15', null), isTrue);

    await cache.guardar('/mi-panel/ventas/datos', {'periodo': 'mes'}, {
      'ok': true,
      'periodo': {'periodo': 'mes', 'ref': '2026-12'},
      'total': {'vendido': 9500, 'facturas': 12},
    });
    // Si la UI consulta `periodo=mes&ref=2026-12-21` tras cambiar desde la pestaña Día sin conexión, resuelve el alias.
    final leido = await cache.leer('/mi-panel/ventas/datos', {'periodo': 'mes', 'ref': '2026-12-21'});
    expect(leido, isNotNull);
    expect((leido!.datos['total'] as Map)['vendido'], 9500);
  });

  test('ColaPredespachoOffline encola pedido y transferencia con fotos y vaciarCola los sube al reconectar', () async {
    final fotoFac = File('${tmpDir.path}/fac_src.jpg')..writeAsBytesSync([1, 2, 3, 4]);
    final fotoProd = File('${tmpDir.path}/prod_src.jpg')..writeAsBytesSync([5, 6, 7, 8]);

    final facCopia = await ColaPredespachoOffline.instancia.copiarFotos(
      55,
      clave: 'ped_301',
      prefijo: 'fac',
      archivos: [fotoFac],
    );
    final prodCopia = await ColaPredespachoOffline.instancia.copiarFotos(
      55,
      clave: 'ped_301',
      prefijo: 'prod',
      archivos: [fotoProd],
    );

    await ColaPredespachoOffline.instancia.encolar(
      PredespachoPendiente(
        usuarioId: 55,
        esTraslado: false,
        entidadId: 301,
        folio: 'PED-301',
        clienteODestino: 'Repuestos Sur',
        confirmar: true,
        marcas: const {10: true},
        lineasJson: '{"10":{"apartado":1}}',
        notas: 'Todo completo',
        fotosFactura: facCopia,
        fotosProductos: prodCopia,
        timestampMs: 1000,
        creadoEnIso: '2026-12-21T10:00:00Z',
      ),
      local: local,
    );

    await ColaPredespachoOffline.instancia.encolar(
      PredespachoPendiente(
        usuarioId: 55,
        esTraslado: true,
        entidadId: 402,
        folio: 'TR-402',
        clienteODestino: 'Tienda Centro',
        confirmar: true,
        marcas: const {20: true},
        lineasJson: '{"20":{"apartado":1}}',
        notas: 'Cajas selladas',
        fotosFactura: facCopia,
        fotosProductos: prodCopia,
        timestampMs: 2000,
        creadoEnIso: '2026-12-21T10:05:00Z',
      ),
      local: local,
    );

    expect(ColaPredespachoOffline.instancia.pendientesDe(55).length, 2);

    final subidosRutas = <String>[];
    final api = Api(
      cliente: MockClient((r) async {
        subidosRutas.add(r.url.path);
        if (r.url.path.endsWith('/mi-panel/proceso/301/apartar') ||
            r.url.path.endsWith('/mi-panel/proceso/traslado/402/apartar')) {
          return respuestaJson({'ok': true, 'success': 1, 'msg': 'Apartado'});
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-55'
      ..cacheOffline = CacheOffline(local, usuarioId: () => 55);

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local, miId: 55);
    await chats.vaciarCola();

    expect(subidosRutas.any((p) => p.endsWith('/mi-panel/proceso/301/apartar')), isTrue);
    expect(subidosRutas.any((p) => p.endsWith('/mi-panel/proceso/traslado/402/apartar')), isTrue);
    expect(ColaPredespachoOffline.instancia.pendientesDe(55), isEmpty);
  });

  testWidgets('ProcesoPasoPantalla filtra localmente por búsqueda y clase sin conexión', (tester) async {
    final cache = CacheOffline(local, usuarioId: () => 55);
    final inicioProc = {
      'ok': true,
      'traslados': true,
      'conv_propia': 1,
      'periodos': [
        {'clave': 'todo', 'nombre': 'Todo'},
      ],
      'pasos': [
        {
          'clave': 'predespacho',
          'ico': '📦',
          'titulo': 'Predespacho',
          'vistas': [
            {'clave': 'por_preparar', 'nombre': 'Por preparar'},
          ],
        },
      ],
      'conteos': {
        'predespacho': {'por_preparar': 2},
      },
    };
    await cache.guardar(
      '/mi-panel/proceso/datos',
      {'paso': 'predespacho', 'vista': 'por_preparar', 'desde': '0', 'periodo': 'todo', 'clase': 'todos'},
      {
        'ok': true,
        'pedidos': [
          {
            'id': 301,
            'folio': '2026/0301',
            'cliente': 'LUBRICANTES EL REY',
            'total': 240.0,
            'estado': 'processed',
            'estado_label': 'En predespacho',
            'acciones': ['apartar'],
          },
          {
            'id': 402,
            'clase': 'traslado',
            'folio': 'ST2026/0402',
            'total': 180.0,
            'estado': 'pre_despacho',
            'estado_label': 'En predespacho',
            'traslado': {'origen': 'GALPON', 'destino': 'JUNCAL MOTORS', 'lineas': 3},
            'acciones': ['apartar_traslado'],
          },
        ],
        'hay_mas': false,
      },
    );

    RedTelefono.instancia.conectadoDePrueba = false;
    final api = Api(cliente: MockClient((_) async => throw const SocketException('offline')))
      ..token = 'tok-55'
      ..cacheOffline = cache;

    await tester.pumpWidget(
      MaterialApp(
        home: ProcesoPasoPantalla(
          api: api,
          paso: (inicioProc['pasos'] as List).first as Map<String, dynamic>,
          inicio: inicioProc,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026/0301'), findsOneWidget);
    expect(find.text('ST2026/0402'), findsOneWidget);

    // Filtra solo Transferencias sin conexión:
    await tester.tap(find.byKey(const ValueKey('proceso_clase_traslados')));
    await tester.pumpAndSettle();
    expect(find.text('2026/0301'), findsNothing);
    expect(find.text('ST2026/0402'), findsOneWidget);
  });

  testWidgets('Ventas y Metas (con comisiones) abren y cambian período sin conexión desde caché', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final cache = CacheOffline(local, usuarioId: () => 55);
    await cache.guardar('/mi-panel/ventas/inicio', null, {'ok': true, 'hoy': '2026-12-21', 'facturas': true, 'parcial': false});
    await cache.guardar('/mi-panel/ventas/datos', {'periodo': 'dia'}, {
      'hoy': '2026-12-21',
      'periodo': {'periodo': 'dia', 'ref': '2026-12-21', 'titulo': 'Hoy', 'sub': '21 dic', 'en_curso': true},
      'total': {'vendido': 1500, 'facturas': 1, 'ticket': 1500, 'neto': 1500, 'devoluciones': 0, 'devoluciones_n': 0, 'devoluciones_aplica': true},
      'anterior': {'vendido': 1000, 'texto': 'semana pasada', 'pct': 50},
      'evolucion': {'titulo': 'Hora a hora', 'unidad': 'hora', 'puntos': []},
      'tiendas': [],
      'ubicaciones': [],
    });
    await cache.guardar('/mi-panel/ventas/datos', {'periodo': 'mes'}, {
      'hoy': '2026-12-21',
      'periodo': {'periodo': 'mes', 'ref': '2026-12', 'titulo': 'Diciembre 2026', 'sub': 'En curso', 'en_curso': true},
      'total': {'vendido': 42000, 'facturas': 30, 'ticket': 1400, 'neto': 42000, 'devoluciones': 0, 'devoluciones_n': 0, 'devoluciones_aplica': true},
      'anterior': {'vendido': 35000, 'texto': 'mes pasado', 'pct': 20},
      'evolucion': {'titulo': 'Día a día', 'unidad': 'dia', 'puntos': []},
      'tiendas': [],
      'ubicaciones': [],
    });
    await cache.guardar('/mi-panel/ventas/facturas', {'periodo': 'dia', 'pagina': '1'}, {
      'pagina': 1,
      'total': 1,
      'suma': 1500,
      'facturas': [
        {'id': 1, 'numero': 'FAC-7788', 'fecha': '2026-12-21 09:00:00', 'cliente': 'AUTO REPUESTOS NORTE', 'tienda': 'GHMOIL', 'vendedor': 'Pedro', 'total': 1500, 'estado': 'paid'},
      ],
    });

    await cache.guardar('/mi-panel/metas/inicio', null, {
      'ok': true,
      'yo': 55,
      'inicial': 55,
      'hoy': '2026-12-21',
      'filtros': false,
      'periodos': [
        {'clave': '2026-12', 'nombre': '21 nov – 20 dic'},
      ],
      'opciones': [
        {'id': 55, 'nombre': 'Pedro Vendedor'},
      ],
    });
    await cache.guardar('/mi-panel/metas/datos', {'vendedor': '55', 'periodo': '2026-12'}, {
      'ok': true,
      'vendedor': {'id': 55, 'nombre': 'Pedro Vendedor'},
      'periodo': {'clave': '2026-12', 'nombre': '21 nov – 20 dic', 'en_curso': true, 'ritmo_pct': 80},
      'resumen': {'vendido_usd': 18500, 'meta_usd': 20000, 'pct': 92.5},
      'kpis': {'facturas': 14, 'ticket_usd': 1321, 'clientes': 9, 'clientes_nuevos': 2, 'foco_usd': 5000, 'participacion_pct': 27, 'cobertura': {'vendidos': 5, 'total': 8, 'pct': 62.5}, 'ventas_antes_usd': 15000},
      'metas': [],
      'ranking': [],
      'top': {'yo': [], 'equipo': []},
      'nuevos': [],
    });
    await cache.guardar('/mi-panel/metas/datos', {'seccion': 'comisiones', 'cierre': '2026-12'}, {
      'ok': true,
      'success': true,
      'tiene': true,
      'estado': 'pendiente',
      'cobrado': 14000,
      'comision': 420,
      'pagar': 420,
      'lineas': [
        {'tipo': 'Lubricantes', 'pct': 3, 'cobrado': 14000, 'comision': 420},
      ],
    });

    RedTelefono.instancia.conectadoDePrueba = false;
    final api = Api(cliente: MockClient((_) async => throw const SocketException('offline')))
      ..token = 'tok-55'
      ..cacheOffline = cache;

    // 1. Ventas offline + cambio a pestaña Mes:
    await tester.pumpWidget(MaterialApp(home: VentasPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hoy'), findsWidgets);
    await tester.tap(find.text('Mes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Diciembre 2026'), findsOneWidget);

    // 2. Metas offline con tarjeta de comisiones cargada:
    await tester.pumpWidget(MaterialApp(home: MetasPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -360));
    await tester.pumpAndSettle();
    expect(find.text('Te toca cobrar'), findsOneWidget);
    expect(find.text('Lubricantes'), findsOneWidget);
  });
}
