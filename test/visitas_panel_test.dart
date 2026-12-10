import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/visitas_panel.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/visitas_mapa.dart';

http.Response _jsonOk(Map<String, dynamic> m) => http.Response.bytes(
      utf8.encode(jsonEncode(m)),
      200,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _datosMock() => {
      'ok': true,
      'periodo': {'periodo': 'mes', 'desde': '2026-12-01', 'hasta': '2026-12-10', 'etiqueta': 'Dic 2026', 'es_todo': false},
      'conteos_rol': {'todos': 14, 'vendedor': 10, 'gerente': 4},
      'resumen': {
        'total_visitas': 14,
        'clientes_unicos': 11,
        'vendedores_visitas': 10,
        'gerentes_visitas': 4,
        'clientes_con_deuda': 5,
        'deuda_total_visitada_usd': 1250.5,
        'clientes_deuda_vencida': 2,
        'con_gestion': 6,
        'pedidos_usd': 840.0,
        'cobros_usd': 410.0,
        'promedio_eval': 84,
        'en_sitio_gps': 12,
        'fuera_rango_gps': 2,
      },
      'conteos_filtros': {
        'todos': 14,
        'ultimos_clientes': 11,
        'con_deuda': 5,
        'deuda_vencida': 2,
        'con_gestion': 6,
        'evaluacion': 9,
        'sin_evaluacion': 3,
        'no_estaba': 2,
        'fuera_rango': 2,
      },
      'tira_dias': [
        {'fecha': '2026-12-09', 'dia_sem': 'Mié', 'dia_num': 9, 'mes_corto': 'dic', 'total': 6, 'vendedores': 4, 'gerentes': 2, 'es_hoy': false},
        {'fecha': '2026-12-10', 'dia_sem': 'Jue', 'dia_num': 10, 'mes_corto': 'dic', 'total': 8, 'vendedores': 6, 'gerentes': 2, 'es_hoy': true},
      ],
      'equipo': [
        {
          'sigeh_id': 11,
          'user_id': 21,
          'nombre': 'Carlos Mendoza',
          'iniciales': 'CM',
          'rol_tipo': 'vendedor',
          'rol_label': 'Vendedor',
          'visitas': 10,
          'clientes_unicos': 8,
          'con_deuda': 3,
          'deuda_usd': 750.0,
          'con_gestion': 4,
          'gestion_usd': 900.0,
          'promedio_eval': 86,
          'ultima_label': 'Hoy · 10 dic',
        },
        {
          'sigeh_id': 12,
          'user_id': 22,
          'nombre': 'María Pérez',
          'iniciales': 'MP',
          'rol_tipo': 'gerente',
          'rol_label': 'Gerente',
          'visitas': 4,
          'clientes_unicos': 4,
          'con_deuda': 2,
          'deuda_usd': 500.5,
          'con_gestion': 2,
          'gestion_usd': 350.0,
          'promedio_eval': 80,
          'ultima_label': 'Ayer · 9 dic',
        },
      ],
      'visitas': [
        {
          'id': 501,
          'cliente_id': 900,
          'cliente': 'AUTO REPUESTOS MONAGAS CA',
          'ci': 'J-40123456-7',
          'codigo': 'CLI-900',
          'zona': 'Maturín Centro',
          'vendedor_cartera': 'Carlos Mendoza',
          'usuario_sigeh_id': 11,
          'usuario_id': 21,
          'visitante': 'Carlos Mendoza',
          'visitante_ini': 'CM',
          'rol_tipo': 'vendedor',
          'rol_label': 'Vendedor',
          'tipo': 'evaluacion',
          'puntua': true,
          'porcentaje': 88,
          'puntuacion': 44,
          'total_puntos': 50,
          'fecha_ymd': '2026-12-10',
          'fecha_grupo': 'Hoy · 10 dic',
          'hora': '10:30 AM',
          'ts': 1796913000,
          'observacion': 'Cliente comprometido con pago de factura vencida.',
          'tiene_gps': true,
          'en_rango': false,
          'distancia_m': 320,
          'fotos_n': 0,
          'foto_thumb': null,
          'deuda_usd': 450.0,
          'deuda_docs': 2,
          'dias_vencidos': 12,
          'con_deuda': true,
          'deuda_vencida': true,
          'tiene_gestion': true,
          'pedidos_n': 1,
          'pedidos_usd': 220.0,
          'cobros_n': 0,
          'cobros_usd': 0.0,
          'gestion_tags': [
            {'tipo': 'pedido', 'texto': 'Pedido \$220,00'},
          ],
        },
      ],
      'paginacion': {'pagina': 1, 'por_pagina': 20, 'total': 1, 'hay_mas': false},
    };

Api _apiMock() {
  final client = MockClient((req) async {
    final p = req.url.path;
    if (p.endsWith('/mi-panel/visitas/resumen')) {
      return _jsonOk({'ok': true, 'mes': 27, 'hoy': 4, 'vendedores_mes': 20, 'gerentes_mes': 7, 'vencidos_ruta': 3});
    }
    if (p.endsWith('/mi-panel/visitas/inicio')) {
      return _jsonOk({
        'ok': true,
        'config': {
          'hoy': '2026-12-10',
          'alcance_etiqueta': 'Todo el equipo',
          'permisos': {'supervisa': true, 'es_gerente': true, 'gestionar': true, 'planificar': true, 'mi_ruta': true},
        },
        'datos_iniciales': _datosMock(),
      });
    }
    if (p.endsWith('/mi-panel/visitas/datos')) {
      return _jsonOk(_datosMock());
    }
    if (p.endsWith('/mi-panel/visitas/detalle/501')) {
      return _jsonOk({
        'ok': true,
        'visita': {
          'id': 501,
          'tipo': 'evaluacion',
          'fecha': '10/12/2026',
          'hora': '10:30 AM',
          'puntua': true,
          'porcentaje': 88,
          'puntuacion': 44,
          'total_puntos': 50,
          'observacion': 'Cliente comprometido con pago de factura vencida.',
          'visitante': 'Carlos Mendoza',
          'visitante_ini': 'CM',
          'rol_tipo': 'vendedor',
          'rol_label': 'Vendedor',
          'tiene_gps': true,
          'lat': 9.745612,
          'lng': -63.183245,
          'maps_url': 'https://maps.google.com/?q=9.745612,-63.183245',
          'en_rango': false,
          'distancia_m': 320,
          'confirmo_ubicacion': true,
          'fotos': [],
          'comprobantes': [],
          'categorias': [],
        },
        'cliente': {
          'id': 900,
          'nombre': 'AUTO REPUESTOS MONAGAS CA',
          'ci': 'J-40123456-7',
          'codigo': 'CLI-900',
          'zona': 'Maturín Centro',
          'direccion': 'Av. Bolívar #45',
          'lat': 9.748500,
          'lng': -63.185900,
          'maps_url': 'https://maps.google.com/?q=9.748500,-63.185900',
          'telefono': '04121234567',
          'whatsapp_url': 'https://wa.me/584121234567',
          'vendedor_cartera': 'Carlos Mendoza',
          'deuda_total': 450.0,
          'vencidas_n': 1,
          'vencidas_saldo': 250.0,
          'vigentes_n': 1,
          'facturas_pendientes': [
            {'id': 8801, 'numero': 'FAC-008801', 'estado': 'vencida', 'dias_vencidos': 12, 'vence': '2026-11-28', 'total': 300.0, 'pagado': 50.0, 'saldo': 250.0},
          ],
        },
      });
    }
    if (p.endsWith('/mi-panel/visitas/factura/8801')) {
      return _jsonOk({
        'ok': true,
        'moneda': '\$',
        'documento': {
          'id': 8801,
          'numero': 'FAC-008801',
          'tipo': 'Factura',
          'es_pedido': false,
          'fecha': '2026-11-10',
          'vence': '2026-11-28',
          'dias_vencidos': 12,
          'sede': 'GHM OIL MATURÍN',
          'estado': 'Vencida',
          'negociacion': 'Crédito · Divisa',
          'total': 300.0,
          'abonado': 50.0,
          'saldo': 250.0,
        },
        'cliente': {'id': 900, 'nombre': 'AUTO REPUESTOS MONAGAS CA', 'rif': 'J-40123456-7'},
        'vendedor': 'Carlos Mendoza',
        'lineas': [
          {'producto': 'ACEITE 15W40 VOLTEX 1LT', 'sku': 'VOL-1540', 'imagen': null, 'cantidad': 12, 'unidad': 'UND', 'precio': 25.0, 'subtotal': 300.0, 'descuento_pct': null, 'devuelto': 0},
        ],
        'unidades': 12,
        'pagos': [
          {'fecha': '2026-11-20', 'metodo': 'Zelle', 'referencia': 'Z-9912', 'nota': 'Abono inicial', 'monto': 50.0, 'devolucion': false},
        ],
        'nota': 'Entregado en mostrador.',
        'descuento': null,
      });
    }
    if (p.endsWith('/mi-panel/visitas/rutas')) {
      return _jsonOk({
        'ok': true,
        'resumen_rutas': {'asignadas_activas': 2, 'del_dia': 1, 'paradas_vencidas': 3, 'paradas_hoy': 2, 'deuda_sin_visita': 4},
        'rutas': [
          {
            'id': 77,
            'nombre': 'Ruta Norte Maturín',
            'origen': 'asignada',
            'estado': 'activa',
            'fecha': '2026-12-01',
            'fecha_label': '01/12/2026',
            'intervalo_dias': 7,
            'notas': 'Priorizar cobros vencidos.',
            'vendedor_id': 21,
            'vendedor': 'Carlos Mendoza',
            'vendedor_ini': 'CM',
            'rol_tipo': 'vendedor',
            'rol_label': 'Vendedor',
            'gerente': 'María Pérez',
            'total_paradas': 2,
            'hechas': 1,
            'vencidas': 1,
            'tocan_hoy': 0,
            'al_dia': 1,
            'con_deuda_n': 1,
            'deuda_ruta_usd': 450.0,
            'paradas': [
              {
                'id': 301,
                'contact_id': 900,
                'orden': 1,
                'nombre': 'AUTO REPUESTOS MONAGAS CA',
                'zona': 'Maturín Centro',
                'ciclo': 'vencido',
                'perdidos': 2,
                'deuda_usd': 450.0,
                'dias_vencidos': 12,
                'nota': 'Pasar en la mañana',
                'whatsapp_url': 'https://wa.me/584121234567',
              },
            ],
          },
        ],
        'cartera': [
          {
            'id': 905,
            'nombre': 'LUBRICANTES ORIENTE',
            'zona': 'Tipuro',
            'vendedor': 'Carlos Mendoza',
            'rol_tipo': 'vendedor',
            'rol_label': 'Vendedor',
            'ultima_visita': '15/11/2026',
            'dias_sin_visitar': 25,
            'deuda_usd': 620.0,
            'dias_vencidos': 10,
            'whatsapp_url': 'https://wa.me/584141112233',
          },
        ],
        'cartera_paginacion': {'pagina': 1, 'por_pagina': 20, 'total': 1, 'hay_mas': false},
      });
    }
    return _jsonOk({'ok': true, 'clientes': []});
  });
  return Api(cliente: client);
}

void main() {
  testWidgets('BotonVisitasPanel muestra total del mes, desglose y vencidos', (tester) async {
    final api = _apiMock();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BotonVisitasPanel(api: api, alTocar: () {}))));
    await tester.pumpAndSettle();

    expect(find.text('Visitas'), findsOneWidget);
    expect(find.text('27'), findsOneWidget);
    expect(find.textContaining('4 hoy · 20 vend. · 7 ger.'), findsOneWidget);
    expect(find.text('3 venc.'), findsOneWidget);
  });

  testWidgets('VisitasPanelPantalla abre detalle con mapa exacto (+), factura apilada, equipo y rutas', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = _apiMock();
    await tester.pumpWidget(MaterialApp(home: VisitasPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    // Desplazar hasta la visita y abrir detalle
    final visitaFinder = find.text('AUTO REPUESTOS MONAGAS CA');
    await tester.scrollUntilVisible(visitaFinder, 220, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('88%'), findsOneWidget);

    await tester.tap(visitaFinder);
    await tester.pumpAndSettle();

    expect(find.text('Visita #501'), findsOneWidget);
    expect(find.text('FAC-008801'), findsOneWidget);

    // Desplazar hasta el mapa OpenFreeMap y comprobar que "+" mantiene el punto exacto de la visita
    final mapaFinder = find.byType(MapaVisitaOpenFreeMap);
    await tester.scrollUntilVisible(mapaFinder, 250, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();

    final mapaState = tester.state<MapaVisitaOpenFreeMapState>(mapaFinder);
    expect(mapaState.mostrarAmbos, isTrue);
    expect(mapaState.zoomActual, 15.5);

    await tester.tap(find.byKey(const Key('visitas_mapa_zoom_in')));
    await tester.pumpAndSettle();

    expect(mapaState.zoomActual, 16.5);
    expect(mapaState.centroObjetivo.$1, closeTo(9.745612, 0.000001));
    expect(mapaState.centroObjetivo.$2, closeTo(-63.183245, 0.000001));

    // Volver arriba en la hoja sin cerrarla y abrir factura pendiente apilada
    final sheetScroll = find.byType(Scrollable).last;
    tester.state<ScrollableState>(sheetScroll).position.jumpTo(0);
    await tester.pumpAndSettle();

    await tester.tap(find.text('FAC-008801'));
    await tester.pumpAndSettle();

    expect(find.text('Factura FAC-008801'), findsOneWidget);
    expect(find.text('ACEITE 15W40 VOLTEX 1LT'), findsOneWidget);
    expect(find.text('Descargar PDF'), findsOneWidget);

    // Cerrar factura y detalle de visita
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cerrar').last);
    await tester.pumpAndSettle();

    // Cambiar a pestaña Equipo
    await tester.tap(find.text('Equipo').last);
    await tester.pumpAndSettle();
    expect(find.text('Equipo en calle'), findsOneWidget);
    expect(find.text('María Pérez'), findsOneWidget);

    // Cambiar a pestaña Rutas y probar subvista Cartera por visitar
    await tester.tap(find.text('Rutas').last);
    await tester.pumpAndSettle();
    expect(find.text('Ruta Norte Maturín'), findsOneWidget);

    await tester.tap(find.text('Cartera por visitar'));
    await tester.pumpAndSettle();
    expect(find.text('LUBRICANTES ORIENTE'), findsOneWidget);
  });

  testWidgets('VisitasPanelPantalla sin desborde en modo oscuro a 360dp con texto 1.3x', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final eraOscuro = Apariencia.instancia.nocturno;
    if (!eraOscuro) Apariencia.instancia.alternar();
    addTearDown(() {
      if (Apariencia.instancia.nocturno != eraOscuro) Apariencia.instancia.alternar();
    });

    final api = _apiMock();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(360, 780), textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: VisitasPanelPantalla(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('AUTO REPUESTOS MONAGAS CA'), 220, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('AUTO REPUESTOS MONAGAS CA'), findsOneWidget);
  });
}
