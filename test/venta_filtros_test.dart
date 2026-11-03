import 'dart:async';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/metas.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Venta de filtros» de Metas y logros en la app (0.9.7, 28 oct 2026), como la capa de `chat/metas.blade.php`: el botón
// solo a quien el servidor se lo da, Hoy / Período (del 21 al 20, desde el 2 nov 2026) / Fechas, quién vende más con sus filtros al tocarlo, los que no vendieron
// y los más vendidos. El servidor simulado contesta el rango que se le pidió, como `mi-panel/metas/filtros`.

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// `mi-panel/metas/inicio`, como lo arma `MiPanelAppController::metasInicio`.
Map<String, dynamic> inicioJson({bool? filtros = true}) => {
      'ok': true,
      'periodos': [
        {'clave': '2026-11-20', 'nombre': '21 oct – 20 nov 2026'},
      ],
      'opciones': [
        {'id': 3, 'nombre': 'Marta Gerente'},
        {'id': 5, 'nombre': 'Ana Pérez'},
      ],
      'inicial': 5,
      'yo': 3,
      if (filtros != null) 'filtros': filtros,
      'hoy': '2026-10-28',
    };

/// `mi-panel/metas/datos` de un vendedor del equipo, lo justo para pintar Metas.
Map<String, dynamic> metasJson() => {
      'success': true,
      'yo': 3,
      'de_todos': false,
      'vendedor': {'id': 5, 'nombre': 'Ana Pérez'},
      'periodo': {'clave': '2026-11-20', 'nombre': '21 oct – 20 nov 2026', 'en_curso': true, 'dias': 8, 'dias_periodo': 31, 'ritmo_pct': 25.8, 'anterior': '21 sep – 20 oct 2026'},
      'kpis': {
        'ventas_usd': 500,
        'ventas_antes_usd': 400,
        'variacion_pct': 25,
        'facturas': 4,
        'ticket_usd': 125,
        'clientes': 3,
        'clientes_nuevos': 0,
        'foco_usd': 100,
        'participacion_pct': 20,
        'cobertura': {'vendidos': 1, 'total': 5, 'pct': 20, 'de_metas': true},
      },
      'metas': {'meta': 0, 'cumplido': 0, 'vendido': 0, 'pct': null, 'productos': []},
      'ranking': [],
      'top': [],
      'top_equipo': [],
      'clientes_nuevos': [],
    };

Map<String, dynamic> producto(int id, String nombre, double unidades, double usd) => {'product_id': id, 'nombre': nombre, 'sku': 'F$id', 'unidades': unidades, 'usd': usd};

/// `mi-panel/metas/filtros`, como lo arma `VentaFiltros::datos`, con el rango que se le pidió.
Map<String, dynamic> filtrosJson(Uri u, {double unidadesAna = 8}) {
  final desde = u.queryParameters['desde'] ?? '2026-10-28';
  final hasta = u.queryParameters['hasta'] ?? desde;
  return {
    'success': true,
    'rango': {'desde': desde, 'hasta': hasta},
    'de_todos': false,
    'totales': {'unidades': unidadesAna + 4, 'usd': 140, 'facturas': 5, 'clientes': 4, 'vendieron': 2, 'vendedores': 3, 'productos': 3},
    'ranking': [
      {
        'id': 5,
        'nombre': 'Ana Pérez',
        'unidades': unidadesAna,
        'usd': 90,
        'facturas': 3,
        'clientes': 2,
        'posicion': 1,
        'productos': [producto(40, 'FILTRO ACEITE LP-120', unidadesAna - 2, 60), producto(41, 'FILTRO AIRE A-9', 2, 30)],
        'mas_productos': 0,
      },
      {
        'id': 9,
        'nombre': 'Luis Gómez',
        'unidades': 4,
        'usd': 50,
        'facturas': 2,
        'clientes': 2,
        'posicion': 2,
        'productos': [producto(42, 'FILTRO GASOIL G-3', 4, 50)],
        'mas_productos': 0,
      },
      {'id': 12, 'nombre': 'Rosa Mar', 'unidades': 0, 'usd': 0, 'facturas': 0, 'clientes': 0, 'posicion': null, 'productos': [], 'mas_productos': 0},
    ],
    'top': [
      {...producto(40, 'FILTRO ACEITE LP-120', unidadesAna - 2, 60), 'vendedores': 1},
      {...producto(42, 'FILTRO GASOIL G-3', 4, 50), 'vendedores': 1},
      {...producto(41, 'FILTRO AIRE A-9', 2, 30), 'vendedores': 1},
    ],
  };
}

/// `mi-panel/metas/filtros/facturas`, como `VentaFiltros::facturas`: las del filtro pedido (el 41, de Ana; el 42, de
/// Luis) y, si se pidió, solo las de ese vendedor; de la más nueva a la más vieja.
Map<String, dynamic> facturasJson(Uri u) {
  final q = u.queryParameters;
  final pid = int.parse(q['producto'] ?? '0');
  final vendedor = q['vendedor'] == null ? null : int.parse(q['vendedor']!);
  const nombres = {5: 'Ana Pérez', 9: 'Luis Gómez'};
  const productos = {40: 'FILTRO ACEITE LP-120', 41: 'FILTRO AIRE A-9', 42: 'FILTRO GASOIL G-3'};
  final todas = <Map<String, dynamic>>[
    if (pid == 41) ...[
      {
        'id': 701,
        'numero': 'F-701',
        'fecha': '2026-10-27 15:40',
        'cliente': 'Ferretería El Tornillo',
        'cliente_id': 31,
        'tienda': 'GHM OIL',
        'vendedor': {'id': 5, 'nombre': 'Ana Pérez'},
        'unidades': 2,
        'total': 18,
        'precio_lista': 10,
        'precio': 9,
        'descuento': {'tipo': 'pct', 'valor': 10},
        'tipo_precio': 'PD1',
        'negociacion': {'condicion': 'contado', 'moneda': 'divisa', 'pct': 40},
        'plazo': {'numero': 0, 'tipo': 'dias', 'vence': '2026-10-27'},
        'total_factura': 118,
        'estado': 'pagada',
        'dias': null,
        'saldo': 0,
      },
      {
        'id': 655,
        'numero': 'F-655',
        'fecha': '2026-10-10 09:15',
        'cliente': 'Repuestos Oriente',
        'cliente_id': 32,
        'tienda': 'GHM OIL',
        'vendedor': {'id': 5, 'nombre': 'Ana Pérez'},
        'unidades': 1,
        'total': 10,
        'precio_lista': 10,
        'precio': 10,
        'descuento': null,
        'tipo_precio': 'PD1',
        'negociacion': {'condicion': 'credito', 'moneda': 'bcv', 'pct': 0},
        'plazo': {'numero': 15, 'tipo': 'dias', 'vence': '2026-10-25'},
        'total_factura': 40,
        'estado': 'vencida',
        'dias': 3,
        'saldo': 40,
      },
    ],
    if (pid == 42)
      {
        'id': 640,
        'numero': 'F-640',
        'fecha': '2026-10-15 11:00',
        'cliente': 'Lubricantes Delta',
        'cliente_id': 33,
        'tienda': 'GHM OIL',
        'vendedor': {'id': 9, 'nombre': 'Luis Gómez'},
        'unidades': 4,
        'total': 50,
        'precio_lista': 12.5,
        'precio': 12.5,
        'descuento': null,
        'tipo_precio': 'PD2',
        'negociacion': {'condicion': 'credito', 'moneda': 'bcv', 'pct': 0},
        'plazo': {'numero': 30, 'tipo': 'dias', 'vence': '2026-11-14'},
        'total_factura': 50,
        'estado': 'vigente',
        'dias': 17,
        'saldo': 50,
      },
  ].where((f) => vendedor == null || (f['vendedor'] as Map)['id'] == vendedor).toList();
  double suma(String k) => todas.fold<double>(0, (s, f) => s + (f[k] as num).toDouble());
  return {
    'success': true,
    'rango': {'desde': q['desde'], 'hasta': q['hasta']},
    'producto': {'id': pid, 'nombre': productos[pid] ?? 'FILTRO', 'sku': 'F$pid'},
    'vendedor': vendedor == null ? null : {'id': vendedor, 'nombre': nombres[vendedor]},
    'de_todos': false,
    'totales': {'unidades': suma('unidades'), 'usd': suma('total'), 'facturas': todas.length, 'clientes': todas.map((f) => f['cliente_id']).toSet().length},
    'facturas': todas,
  };
}

/// `mi-panel/metas/filtros/factura/{id}`, como `VentaFiltros::factura`: todas sus líneas (el filtro, marcado), los
/// totales, los pagos y la nota.
Map<String, dynamic> facturaJson(int id) => {
      'success': true,
      'id': id,
      'numero': 'F-$id',
      'fecha': '2026-10-27 15:40',
      'tienda': 'GHM OIL',
      'cliente': {'nombre': 'Ferretería El Tornillo', 'rif': 'J-12345678-9'},
      'vendedor': {'id': 5, 'nombre': 'Ana Pérez'},
      'facturo': 'Caja Uno',
      'pedido': 'PED-0077',
      'negociacion': {'condicion': 'contado', 'moneda': 'divisa', 'pct': 40},
      'desc2': {'pct': 2, 'usd': 2.36, 'estado': 'aplicado'},
      'plazo': {'numero': 0, 'tipo': 'dias', 'vence': '2026-10-27'},
      'lineas': [
        {'producto_id': 41, 'nombre': 'FILTRO AIRE A-9', 'sku': 'F41', 'cantidad': 2, 'devuelto': 0, 'precio_lista': 10, 'descuento': {'tipo': 'pct', 'valor': 10}, 'precio': 9, 'total': 18, 'tipo_precio': 'PD1', 'uds_pm': null, 'es_filtro': true},
        {'producto_id': 77, 'nombre': 'ACEITE 20W50 GALÓN', 'sku': 'A77', 'cantidad': 5, 'devuelto': 1, 'precio_lista': 20, 'descuento': null, 'precio': 20, 'total': 100, 'tipo_precio': 'PM1', 'uds_pm': 6, 'es_filtro': false},
      ],
      'subtotal': 118,
      'descuento_factura': null,
      'impuesto': 0,
      'total': 118,
      'pagado': 118,
      'pagos': [
        {'fecha': '2026-10-27 15:45', 'metodo': 'Efectivo', 'monto': 118, 'monto_bs': null, 'tasa': null, 'referencia': 'REF-9'},
      ],
      'nota': 'Entregar en la tarde',
      'estado': 'pagada',
      'dias': null,
      'saldo': 0,
    };

/// ¿El primer [texto] de la pantalla queda entre [arriba] y [abajo]? (El detalle de un vendedor va debajo de él y antes
/// del siguiente; el mismo filtro sale también en «Los más vendidos», más abajo.)
bool entre(WidgetTester tester, String texto, String arriba, String abajo) {
  final f = find.text(texto);
  if (f.evaluate().isEmpty) return false;
  final y = tester.getTopLeft(f.first).dy;
  return y > tester.getTopLeft(find.text(arriba)).dy && y < tester.getTopLeft(find.text(abajo)).dy;
}

/// Baja hasta [f] y deja que la pantalla se redibuje: sin el `pumpAndSettle`, un `tap` justo después usa la posición
/// de antes de desplazarse y cae fuera (28 oct 2026, así fallaron dos pruebas en la CI).
Future<void> bajarHasta(WidgetTester tester, Finder f, double paso) async {
  await tester.scrollUntilVisible(f, paso, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  testWidgets('el botón «Filtros» de Metas abre la venta del período: los totales, quién vende más y sus filtros al tocarlo', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      if (r.url.path.endsWith('/metas/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/metas/filtros')) return respuestaJson(filtrosJson(r.url));
      return respuestaJson(metasJson());
    }));
    await tester.pumpWidget(MaterialApp(home: MetasPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Filtros'), findsOneWidget, reason: 'el gerente lo ve en la tarjeta morada');
    expect(pedidas.where((u) => u.path.endsWith('/metas/filtros')), isEmpty, reason: 'no se pide hasta abrirla');

    await tester.tap(find.text('Filtros'));
    await tester.pumpAndSettle();
    final f = pedidas.lastWhere((u) => u.path.endsWith('/metas/filtros'));
    expect(f.queryParameters, {'desde': '2026-10-21', 'hasta': '2026-10-28'}, reason: 'el período que se mira en Metas, en curso: hasta el «hoy» del servidor');
    expect(find.text('Venta de filtros'), findsOneWidget);
    expect(find.text('21 oct – 20 nov 2026 · hasta hoy'), findsOneWidget, reason: 'debajo del título');
    expect(find.text('21 oct – 20 nov 2026'), findsOneWidget, reason: 'en el selector del período');
    expect(find.text('12  filtros vendidos'), findsOneWidget);
    expect(find.text('\$140,00'), findsOneWidget);
    expect(find.text('2 de 3 vendedores de tu equipo vendieron filtros'), findsOneWidget);
    expect(find.text('🥇'), findsOneWidget);
    expect(find.text('\$90,00 · 3 fact. · 2 cli. · 2 filtros distintos'), findsOneWidget);

    // Sus filtros, debajo de ella al tocarla; otra vez, se recogen.
    expect(entre(tester, 'FILTRO AIRE A-9', 'Ana Pérez', 'Luis Gómez'), isFalse);
    await tester.tap(find.text('Ana Pérez'));
    await tester.pumpAndSettle();
    expect(entre(tester, 'FILTRO AIRE A-9', 'Ana Pérez', 'Luis Gómez'), isTrue);
    expect(find.textContaining(RegExp(r'^y \d+ filtros? más$')), findsNothing, reason: 'sin «y N más» si no queda nada fuera');
    await tester.tap(find.text('Ana Pérez'));
    await tester.pumpAndSettle();
    expect(entre(tester, 'FILTRO AIRE A-9', 'Ana Pérez', 'Luis Gómez'), isFalse);

    // Quien no vendió ninguno sale aparte, y abajo los más vendidos.
    await bajarHasta(tester, find.text('Rosa Mar'), 300);
    expect(find.text('⛔ Sin filtros en este período'), findsOneWidget);
    await bajarHasta(tester, find.text('Cód. F41 · lo vendieron 1 vendedor'), 300);
    expect(find.text('🔩 Los filtros más vendidos'), findsOneWidget);
  });

  testWidgets('al vendedor no le sale el botón', (tester) async {
    telefono(tester);
    for (final filtros in [false, null]) {
      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        if (r.url.path.endsWith('/metas/inicio')) return respuestaJson(inicioJson(filtros: filtros));
        return respuestaJson(metasJson());
      }));
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: MetasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Ana Pérez'), findsWidgets, reason: 'Metas se pinta');
      expect(find.text('Filtros'), findsNothing, reason: 'filtros: $filtros');
      expect(pedidas.where((u) => u.path.endsWith('/metas/filtros')), isEmpty);
    }
  });

  testWidgets('al cambiar de período, la respuesta del anterior no pisa la nueva', (tester) async {
    telefono(tester);
    final soltarPeriodo = Completer<void>();
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      if (r.url.queryParameters['desde'] == '2026-10-21') {
        await soltarPeriodo.future; // el período tarda
        return respuestaJson(filtrosJson(r.url, unidadesAna: 30));
      }
      return respuestaJson(filtrosJson(r.url, unidadesAna: 2));
    }));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Hoy'));
    await tester.pumpAndSettle();
    expect(pedidas.last.queryParameters, {'desde': '2026-10-28', 'hasta': '2026-10-28'});
    expect(find.text('Hoy, 28/10/2026'), findsOneWidget);
    expect(find.text('6  filtros vendidos'), findsOneWidget);

    soltarPeriodo.complete();
    await tester.pumpAndSettle();
    expect(find.text('6  filtros vendidos'), findsOneWidget, reason: 'la del período llegó tarde y se descarta');
    expect(find.text('34  filtros vendidos'), findsNothing);
  });

  testWidgets('el período anterior con la flecha, sin pasar del de hoy, y «Fechas» con lo que va de mes', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson(filtrosJson(r.url));
    }));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    expect(pedidas.single.queryParameters, {'desde': '2026-10-21', 'hasta': '2026-10-28'});
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull, reason: 'no hay período siguiente al de hoy');

    await tester.tap(find.byTooltip('Período anterior'));
    await tester.pumpAndSettle();
    expect(pedidas.last.queryParameters, {'desde': '2026-09-21', 'hasta': '2026-10-20'}, reason: 'cerrado: entero, hasta su 20');
    expect(find.text('21 sep – 20 oct 2026'), findsNWidgets(2), reason: 'debajo del título (sin «hasta hoy») y en el selector');
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNotNull);

    await tester.tap(find.text('Fechas'));
    await tester.pumpAndSettle();
    expect(pedidas.last.queryParameters, {'desde': '2026-10-01', 'hasta': '2026-10-28'});
    expect(find.text('01/10/2026 al 28/10/2026'), findsNWidgets(2), reason: 'debajo del título y en el campo de las fechas');
    expect(find.text('12  filtros vendidos'), findsOneWidget);
  });

  testWidgets('sin tope: todos los filtros de cada vendedor y todos los más vendidos, sin «y N más»', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      final ana = [for (var i = 1; i <= 40; i++) producto(100 + i, 'FILTRO N° $i', 1, 10)];
      final luis = [for (var i = 1; i <= 15; i++) producto(200 + i, 'FILTRO L-$i', 1, 10)];
      return respuestaJson({
        'success': true,
        'rango': {'desde': r.url.queryParameters['desde'], 'hasta': r.url.queryParameters['hasta']},
        'de_todos': true,
        'totales': {'unidades': 55, 'usd': 550, 'facturas': 30, 'clientes': 20, 'vendieron': 2, 'vendedores': 2, 'productos': 55},
        // `mas_productos` sigue llegando, siempre en 0 (28 oct 2026): ya no hay tope.
        'ranking': [
          {'id': 5, 'nombre': 'Ana Pérez', 'unidades': 40, 'usd': 400, 'facturas': 20, 'clientes': 12, 'posicion': 1, 'productos': ana, 'mas_productos': 0},
          {'id': 9, 'nombre': 'Luis Gómez', 'unidades': 15, 'usd': 150, 'facturas': 10, 'clientes': 8, 'posicion': 2, 'productos': luis, 'mas_productos': 0},
        ],
        'top': [
          for (final p in [...ana, ...luis]) {...p, 'vendedores': 1},
        ],
      });
    }));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    expect(find.text('2 de 2 vendedores vendieron filtros'), findsOneWidget, reason: 'el Admin ve a todos');
    expect(find.text('\$400,00 · 20 fact. · 12 cli. · 40 filtros distintos'), findsOneWidget);
    expect(find.text('\$150,00 · 10 fact. · 8 cli. · 15 filtros distintos'), findsOneWidget);

    await tester.tap(find.text('Ana Pérez'));
    await tester.pumpAndSettle();
    await bajarHasta(tester, find.text('FILTRO N° 40'), 300);
    expect(find.text('FILTRO N° 40'), findsWidgets, reason: 'el último de los 40');
    expect(find.textContaining(RegExp(r'^y \d+ filtros? más$')), findsNothing);

    await bajarHasta(tester, find.text('Luis Gómez'), 300);
    await tester.tap(find.text('Luis Gómez'));
    await tester.pumpAndSettle();
    await bajarHasta(tester, find.text('FILTRO L-15'), 300);
    expect(find.textContaining(RegExp(r'^y \d+ filtros? más$')), findsNothing);

    // Y abajo, los 55 más vendidos: el último también.
    await bajarHasta(tester, find.text('🔩 Los filtros más vendidos'), 400);
    expect(find.text('55'), findsOneWidget, reason: 'cuántos, al lado del título');
    await bajarHasta(tester, find.text('Cód. F215 · lo vendieron 1 vendedor'), 400);
  });

  testWidgets('un filtro del vendedor abre sus facturas, una factura su detalle, y el atrás cierra de una en una', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      if (r.url.path.endsWith('/metas/filtros/facturas')) return respuestaJson(facturasJson(r.url));
      final id = RegExp(r'/metas/filtros/factura/(\d+)$').firstMatch(r.url.path)?.group(1);
      if (id != null) return respuestaJson(facturaJson(int.parse(id)));
      return respuestaJson(filtrosJson(r.url));
    }));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ana Pérez'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FILTRO AIRE A-9').first); // el de su detalle (el de «Los más vendidos» va después)
    await tester.pumpAndSettle();

    expect(pedidas.last.path, endsWith('/mi-panel/metas/filtros/facturas'));
    expect(pedidas.last.queryParameters, {'producto': '41', 'vendedor': '5', 'desde': '2026-10-21', 'hasta': '2026-10-28'}, reason: 'el filtro, ella y el mismo período');
    expect(find.text('Facturas'), findsOneWidget);
    expect(find.text('Ana Pérez · 21 oct – 20 nov 2026 · hasta hoy'), findsOneWidget);
    expect(find.text('FILTRO AIRE A-9'), findsOneWidget, reason: 'el resumen');
    expect(find.text('Cód. F41'), findsOneWidget);
    expect(find.text('N° F-701'), findsOneWidget);
    expect(find.text('27/10/2026 · 15:40'), findsOneWidget);
    expect(find.text('2 u × \$9,00  \$10,00 −10 %'), findsOneWidget, reason: 'el precio cobrado, el de lista tachado y el descuento');
    expect(find.text('Contado · Divisa · desc. 40 %'), findsOneWidget);
    expect(find.text('Pagada'), findsOneWidget);
    expect(find.text('Crédito · BCV'), findsOneWidget);
    expect(find.text('Vencida · 3 días'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsNothing, reason: 'de un solo vendedor, las tarjetas no lo repiten');

    await tester.tap(find.text('Ferretería El Tornillo'));
    await tester.pumpAndSettle();
    expect(pedidas.last.path, endsWith('/mi-panel/metas/filtros/factura/701'));
    expect(find.text('Factura F-701'), findsOneWidget);
    expect(find.text('27/10/2026 · 15:40 · GHM OIL'), findsOneWidget);
    expect(find.text('RIF J-12345678-9'), findsOneWidget);
    expect(find.text('Caja Uno'), findsOneWidget, reason: 'quién facturó');
    expect(find.text('PED-0077'), findsOneWidget);
    expect(find.text('Negociación y pago'), findsOneWidget);
    expect(find.text('0 días'), findsOneWidget, reason: 'el plazo de contado');
    expect(find.text('2 % · aplicado'), findsOneWidget, reason: 'el Desc. 2');
    await bajarHasta(tester, find.text('Cód. A77 · PM1 de 6 u'), 300);
    expect(find.text('Filtro'), findsOneWidget, reason: 'solo la línea del filtro lleva la etiqueta');
    expect(find.text('Devolvió 1 u'), findsOneWidget);
    await bajarHasta(tester, find.text('27/10/2026 · 15:45 · Ref. REF-9'), 300);
    expect(find.text('Efectivo'), findsOneWidget);
    await bajarHasta(tester, find.text('Entregar en la tarde'), 300);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Facturas'), findsOneWidget, reason: 'el atrás vuelve a las facturas');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Venta de filtros'), findsOneWidget, reason: 'y luego a la venta de filtros');
  });

  testWidgets('un filtro de «Los más vendidos» abre las facturas de todos, con el vendedor en cada una', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      if (r.url.path.endsWith('/metas/filtros/facturas')) return respuestaJson(facturasJson(r.url));
      return respuestaJson(filtrosJson(r.url));
    }));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    await bajarHasta(tester, find.text('Cód. F42 · lo vendieron 1 vendedor'), 300);
    await tester.tap(find.text('Cód. F42 · lo vendieron 1 vendedor'));
    await tester.pumpAndSettle();

    expect(pedidas.last.queryParameters, {'producto': '42', 'desde': '2026-10-21', 'hasta': '2026-10-28'}, reason: 'sin vendedor: las de todos');
    expect(find.text('Tu equipo · 21 oct – 20 nov 2026 · hasta hoy'), findsOneWidget);
    expect(find.text('Luis Gómez'), findsOneWidget, reason: 'cada tarjeta dice de quién es');
    expect(find.text('Por cobrar · vence 14/11/2026'), findsOneWidget);
  });

  testWidgets('sin facturas del filtro, lo dice; y una factura que no le toca, el motivo del servidor', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/metas/filtros/facturas')) {
        return respuestaJson({...facturasJson(r.url), 'facturas': [], 'totales': {'unidades': 0, 'usd': 0, 'facturas': 0, 'clientes': 0}});
      }
      return respuestaJson({'success': false, 'msg': 'Esa factura es de un vendedor que no es de tu equipo.'}, 403);
    }));
    await tester.pumpWidget(MaterialApp(
      home: FacturasDeFiltroPantalla(api: api, producto: 41, vendedor: 5, desde: '2026-10-01', hasta: '2026-10-31', subtitulo: 'Ana Pérez · Octubre 2026'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('No hay facturas de este filtro en el período.'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: FacturaDeFiltroPantalla(api: api, id: 9, numero: 'F-9')));
    await tester.pumpAndSettle();
    expect(find.text('Factura F-9'), findsOneWidget, reason: 'el número de la lista, mientras tanto');
    expect(find.text('Esa factura es de un vendedor que no es de tu equipo.'), findsOneWidget);
  });

  testWidgets('un vendedor que la pide recibe el motivo del servidor', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'msg': 'La venta de filtros es para los gerentes y el Admin.'}, 403)));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    expect(find.text('La venta de filtros es para los gerentes y el Admin.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });

  test('los períodos de los vendedores van del 21 al 20, del más nuevo al más viejo', () {
    final p = periodosDeVendedores(DateTime(2026, 10, 28), n: 3);
    expect(p.map((x) => x.clave), ['2026-11-20', '2026-10-20', '2026-09-20']);
    expect(p.map((x) => x.nombre), ['21 oct – 20 nov 2026', '21 sep – 20 oct 2026', '21 ago – 20 sep 2026']);
    expect(periodosDeVendedores(DateTime(2026, 11, 20), n: 1).single.clave, '2026-11-20', reason: 'el 20 todavía es del período que cierra');
    expect(periodosDeVendedores(DateTime(2026, 11, 21), n: 1).single.nombre, '21 nov – 20 dic 2026', reason: 'el 21 abre el siguiente');
    expect(periodosDeVendedores(DateTime(2027, 1, 5), n: 1).single.nombre, '21 dic – 20 ene 2027', reason: 'cruza el año');
  });

  testWidgets('abre en el período que se mira en Metas, cerrado y entero', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson(filtrosJson(r.url));
    }));
    await tester.pumpWidget(MaterialApp(
      home: VentaFiltrosPantalla(
        api: api,
        hoy: '2026-10-28',
        periodos: const [(clave: '2026-11-20', nombre: '21 oct – 20 nov 2026'), (clave: '2026-10-20', nombre: '21 sep – 20 oct 2026')],
        periodo: '2026-10-20',
      ),
    ));
    await tester.pumpAndSettle();
    expect(pedidas.single.queryParameters, {'desde': '2026-09-21', 'hasta': '2026-10-20'});
    expect(find.text('21 sep – 20 oct 2026'), findsNWidgets(2));
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left)).onPressed, isNull, reason: 'es el más viejo de la lista');
    await tester.tap(find.byTooltip('Período siguiente'));
    await tester.pumpAndSettle();
    expect(pedidas.last.queryParameters, {'desde': '2026-10-21', 'hasta': '2026-10-28'});
    expect(find.text('21 oct – 20 nov 2026 · hasta hoy'), findsOneWidget);
  });

  testWidgets('de noche, la pantalla es oscura', (tester) async {
    telefono(tester);
    Apariencia.instancia.ponerModo('nocturno');
    final api = Api(cliente: MockClient((r) async => respuestaJson(filtrosJson(r.url))));
    await tester.pumpWidget(MaterialApp(home: VentaFiltrosPantalla(api: api, hoy: '2026-10-28')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor, pal.fondoAgrupado);
    expect(tester.widget<Text>(find.text('Ana Pérez')).style?.color, pal.tinta);
  });
}
