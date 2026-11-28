import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/solicitud_traslado_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/solicitud_traslado.dart';
import 'package:chat_ghm/pantallas/traslados_panel.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:chat_ghm/ui/ficha_precio_producto.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart' show ContextoFicha;
import 'package:chat_ghm/ui/traslado_comun.dart';

void main() {
  Api crearApiFalsa(Map<String, dynamic> Function(http.Request req) responder) {
    final cliente = MockClient((req) async {
      final res = responder(req);
      return http.Response(
        jsonEncode(res),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    return Api(cliente: cliente)..token = 'tok';
  }

  testWidgets('LineaDePasos para traslados muestra los 6 pasos numerados', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: LineaDePasos(
              paso: 3,
              denegado: false,
              etiquetas: ['Solicitada', 'Autorizada', 'Preparada', 'Verificada', 'En camino', 'Entregada'],
              colorActivo: cianTraslado,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (var n = 1; n <= 6; n++) {
      expect(find.text('$n'), findsOneWidget);
    }
    expect(find.text('Preparada'), findsOneWidget);
  });

  testWidgets('SolicitudTrasladoPantalla completa flujo 4 pasos (Sale de -> Llega a -> Productos -> Revisar)', (tester) async {
    String? bodyEnviado;
    final api = crearApiFalsa((req) {
      if (req.url.path.endsWith('/solicitud-traslado/inicio')) {
        return {
          'ok': true,
          'destinos': [
            {'id': 2, 'nombre': 'Tienda Norte', 'por_bulto': false},
            {'id': 3, 'nombre': 'Tienda Sur', 'por_bulto': false},
          ],
          'origenes': [
            {'id': 1, 'nombre': 'GHM Principal', 'por_bulto': true},
            {'id': 4, 'nombre': 'Abanico Motors', 'por_bulto': false},
          ],
          'destino_defecto': 0,
          'origen_defecto': 0,
          'sin_origenes': false,
          'sin_destinos': false,
        };
      }
      if (req.url.path.endsWith('/solicitud-traslado/productos')) {
        return {
          'ok': true,
          'productos': [
            {
              'variation_id': 501,
              'product_id': 50,
              'producto': 'Filtro de Aceite A1',
              'sku': 'FLT-A1',
              'imagen': '',
              'unidad': 'und',
              'box_units': 12,
              'pd1': 2.5,
              'tiene_p1': true,
              'con_stock': true,
              'stock_origenes': [
                {
                  'origen_id': 1,
                  'origen_nombre': 'GHM Principal',
                  'origen_por_bulto': true,
                  'disponible': 10,
                  'texto': '10 bultos 1×12',
                  'max_bultos': 10,
                  'max_sueltas': 120,
                  'metodos': [
                    {
                      'clave': 'caja_a_caja',
                      'nombre': 'Bulto a unidad',
                      'unidad_salida': 'bultos 1×12',
                      'unidad_entrada': 'und',
                      'factor_destino': 12,
                      'precio_unitario': 30.0,
                      'max': 10,
                      'aviso': null,
                    },
                  ],
                },
              ],
            },
          ],
        };
      }
      if (req.method == 'POST' && req.url.path.endsWith('/solicitud-traslado')) {
        bodyEnviado = req.body;
        return {
          'ok': true,
          'msg': 'Solicitud creada.',
          'folios': ['ST2026/999'],
          'ids': [88],
        };
      }
      return {'ok': true};
    });

    final estado = SolicitudTrasladoEstado(api, convId: 12);
    await tester.pumpWidget(MaterialApp(home: SolicitudTrasladoPantalla(estado: estado)));
    await tester.pumpAndSettle();

    // Paso 1 (Sale de): GHM Principal (por bultos) aparece primero; tocarlo avanza directo al Paso 2
    expect(find.text('¿De dónde sale la mercancía?'), findsOneWidget);
    await tester.tap(find.text('GHM Principal').last);
    await tester.pumpAndSettle();

    // Paso 2 (Llega a): elegir Tienda Norte y avanzar a Productos
    expect(find.text('¿A dónde llega desde GHM Principal?'), findsOneWidget);
    await tester.tap(find.text('Tienda Norte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Productos →'));
    await tester.pumpAndSettle();

    // Paso 3 (Productos)
    expect(find.text('Filtro de Aceite A1'), findsOneWidget);
    await tester.tap(find.text('Pedir'));
    await tester.pumpAndSettle();

    // Paso 4 (Revisar -> Enviar)
    await tester.tap(find.text('Revisar →'));
    await tester.pumpAndSettle();

    expect(find.text('Revisa antes de enviar'), findsOneWidget);
    await tester.tap(find.text('Enviar ✓'));
    await tester.pumpAndSettle();

    expect(find.text('¡Solicitud enviada!'), findsOneWidget);
    expect(find.text('ST2026/999'), findsOneWidget);
    expect(bodyEnviado, isNotNull);
  });

  testWidgets('TrasladosPanelPantalla filtra por ubicacion, muestra KPIs y abre detalle', (tester) async {
    final api = crearApiFalsa((req) {
      if (req.url.path.endsWith('/mi-panel/traslados/inicio') || req.url.path.endsWith('/mi-panel/traslados/datos')) {
        return {
          'ok': true,
          'vista': 'por_autorizar',
          'ubicaciones': [
            {'id': 1, 'nombre': 'GHM Principal', 'por_bulto': true},
            {'id': 2, 'nombre': 'Tienda Maturín', 'por_bulto': false},
          ],
          'periodos': [
            {'clave': '30d', 'nombre': 'Últimos 30 días'},
          ],
          'puede_solicitar': true,
          'vistas': [
            {'clave': 'por_hacer', 'nombre': 'Por hacer', 'icono': '⚡', 'total': 1},
            {'clave': 'por_autorizar', 'nombre': 'Por autorizar', 'icono': '1', 'total': 1},
          ],
          'conteos': {'por_hacer': 1, 'por_autorizar': 1, 'predespacho': 0, 'verificacion': 0, 'en_ruta': 0, 'alertas': 0},
          'items': [
            {
              'id': 55,
              'folio': 'ST2026/0055',
              'fecha': '28/11/2026',
              'hace': 'Hoy',
              'origen': 'GHM Principal',
              'destino': 'Tienda Maturín',
              'estado_label': 'Por autorizar',
              'paso': 1,
              'alerta': false,
              'solicitante': 'Juan',
              'total_texto': '\$ 90,00',
              'lineas': 2,
              'productos_preview': [],
              'acciones': ['autorizar_traslado'],
            },
          ],
        };
      }
      if (req.url.path.endsWith('/mi-panel/traslados/55')) {
        return {
          'ok': true,
          'id': 55,
          'folio': 'ST2026/0055',
          'estado': 'solicitud',
          'estado_label': 'Por autorizar',
          'paso': 1,
          'alerta': false,
          'origen': {'id': 1, 'nombre': 'GHM Principal'},
          'destino': {'id': 2, 'nombre': 'Tienda Maturín'},
          'total': 90.0,
          'puede': {'autorizar': true, 'rechazar': true},
          'lineas': [
            {
              'id': 701,
              'producto': 'Filtro A1',
              'sku': 'FLT-A1',
              'imagen': '',
              'cantidad': '3',
              'unidad': 'bultos',
              'entrada': '36 und',
              'subtotal': 90.0,
              'hay': '10 bultos',
              'alcanza': true,
            },
          ],
          'historial': [
            {'label': 'Solicitado', 'quien': 'Juan', 'cuando': 'Hoy 9:00 am', 'notas': ''},
          ],
        };
      }
      return {'ok': true};
    });

    await tester.pumpWidget(MaterialApp(home: TrasladosPanelPantalla(api: api, puedeSolicitar: true)));
    await tester.pumpAndSettle();

    expect(find.text('Traslados'), findsOneWidget);
    expect(find.text('ST2026/0055'), findsOneWidget);
    await tester.tap(find.text('Autorizar / Revisar'));
    await tester.pumpAndSettle();

    expect(find.text('Filtro A1'), findsOneWidget);
    expect(find.text('Autorizar y facturar'), findsOneWidget);
    expect(find.text('HISTORIAL NUMERADO DE AVANCE'), findsOneWidget);
  });

  testWidgets('TarjetaPrecioProducto mapea TipoFicha, diferencial, SKU y hoja de lote', (tester) async {
    final ficha = FichaAccion(
      clave: 'precio_producto',
      entidadTipo: 'precio_producto',
      entidadId: 42,
      snapshot: {
        'formato': 'precio_producto',
        'lote_id': 42,
        'titulo': 'Cambio de precios por diferencial',
        'origen': 'diferencial',
        'origen_label': 'Cambio por diferencial',
        'canal': 'ghm_oil',
        'canal_label': 'GHM OIL · Mayor',
        'nota': 'Ajuste semanal',
        'diferencial': {
          'cambio_dia': true,
          'dia_antes_txt': '10 %',
          'dia_despues_txt': '12 %',
          'cambio_cashea': false,
        },
        'quien': 'Carlos Admin',
        'fecha': '28/11/2026',
        'hora': '12:00 pm',
        'total_productos': 8,
        'items': [
          {
            'id': 10,
            'sku': 'OIL-2050',
            'nombre': 'Aceite Mineral 20W50',
            'marca': 'GHMOIL',
            'imagen': '',
            'tiendas': 'GHM Principal',
            'cambios': [
              {
                'clave': 'pm1',
                'etiqueta': 'PM1 Mayor',
                'antes': 10.0,
                'despues': 12.0,
              },
            ],
          },
        ],
      },
    );

    expect(tipoDeFicha(ficha), TipoFicha.precioProducto);
    final hilo = comentariosDe(ficha);
    expect(hilo, isNotNull);
    expect(hilo!.tipo, 'precio_producto');
    expect(hilo.id, 42);

    final api = crearApiFalsa((req) => {'ok': true, 'items': [], 'total': 0, 'pagina': 1, 'total_paginas': 1});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TarjetaPrecioProducto(
              ficha: ficha,
              c: ContextoFicha(api: api, mensajeId: 1, conv: 5),
              comentar: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OIL-2050'), findsOneWidget);
    expect(find.text('Aceite Mineral 20W50'), findsOneWidget);
    expect(find.text('GHM OIL · Mayor'), findsOneWidget);
    expect(find.text('\$ 10,00'), findsOneWidget);
    expect(find.text('\$ 12,00'), findsOneWidget);
    expect(find.text('▲ +20,0%'), findsOneWidget);
    expect(find.text('🔍 Ver los 8 productos'), findsOneWidget);
  });
}
