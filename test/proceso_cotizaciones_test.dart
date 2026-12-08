import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_cotizacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _inicioConCotizaciones({int vigentes = 2}) => {
      'ok': true,
      'pasos': [
        {
          'clave': 'cotizaciones',
          'titulo': 'Cotizaciones',
          'ico': '📄',
          'fondo': '#e0f2fe',
          'tono': '#0369a1',
          'ayuda': 'Cotizaciones generadas a clientes',
          'vistas': [
            {'clave': 'vigentes', 'nombre': 'Vigentes', 'hecho': false, 'todos': false},
            {'clave': 'convertidas', 'nombre': 'Convertidas', 'hecho': true, 'todos': false},
          ],
        },
        {
          'clave': 'solicitados',
          'titulo': 'Solicitados',
          'ico': '📝',
          'fondo': '#ede9fe',
          'tono': '#6d28d9',
          'ayuda': 'Pedidos y transferencias que esperan aprobación',
          'vistas': [
            {'clave': 'por_aprobar', 'nombre': 'Por aprobar', 'hecho': false, 'todos': false},
          ],
        },
      ],
      'conteos': {
        'cotizaciones': {'vigentes': vigentes, 'convertidas': 1},
        'solicitados': {'por_aprobar': 1},
      },
      'devoluciones': null,
      'conv_propia': 40,
      'dias_hechos': 45,
      'max_fotos': 10,
      'max_predespacho': 10,
      'mis_rutas': [],
      'rutas_panel': null,
      'periodos': [
        {'clave': 'todo', 'nombre': 'Todos'},
        {'clave': 'hoy', 'nombre': 'Hoy'},
      ],
      'traslados': true,
    };

Map<String, dynamic> _filaCotizacion({
  int id = 501,
  bool vigente = true,
  bool puedePasar = true,
  Map<String, dynamic>? pedidoConvertido,
}) =>
    {
      'id': id,
      'clase': 'cotizacion',
      'estado': vigente ? 'cotizacion' : 'cotizacion_convertida',
      'estado_label': vigente ? 'Vigente' : 'Pasó a pedido 2026/0901',
      'folio': 'COT-2026-$id',
      'cliente': 'Lubricantes El Sol C.A.',
      'vendedor': 'Luis Gómez',
      'tienda': 'GHM Maturín',
      'total': 125.0,
      'fecha': '2026-12-08',
      'hace': 'Hoy',
      'vigente': vigente,
      'lineas_count': 2,
      'pedido_convertido': pedidoConvertido,
      'cotizacion_url': vigente ? 'https://sistema.grupohmvenezuela.com/quote/tok$id' : null,
      'puede_pasar': vigente && puedePasar,
      'acciones': const [],
    };

void main() {
  testWidgets('ProcesoPantalla muestra el peldaño Cotizaciones y el subtítulo De la cotización a la entrega', (tester) async {
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/proceso/inicio')) {
          return respuestaJson(_inicioConCotizaciones(vigentes: 3));
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.textContaining('De la cotización a la entrega:'), findsOneWidget);
    expect(find.text('Cotizaciones'), findsOneWidget);
    expect(find.text('Cotizaciones generadas a clientes'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('ProcesoPasoPantalla en cotizaciones oculta filtro de traslados, lista Vigentes/Convertidas y abre detalle', (tester) async {
    final consultas = <Uri>[];
    final api = Api(
      cliente: MockClient((r) async {
        consultas.add(r.url);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/proceso/datos')) {
          final vista = r.url.queryParameters['vista'] ?? 'vigentes';
          return respuestaJson({
            'success': true,
            'pedidos': [
              if (vista == 'vigentes')
                _filaCotizacion(id: 501, vigente: true, puedePasar: true)
              else
                _filaCotizacion(
                  id: 502,
                  vigente: false,
                  puedePasar: false,
                  pedidoConvertido: {'id': 901, 'folio': '2026/0901'},
                ),
            ],
            'hay_mas': false,
            'conteos': {'cotizaciones': {'vigentes': 1, 'convertidas': 1}},
          });
        }
        if (p.endsWith('/mi-panel/proceso/501')) {
          return respuestaJson({
            'success': true,
            'id': 501,
            'clase': 'cotizacion',
            'status': 'cotizacion',
            'vigente': true,
            'folio': 'COT-2026-501',
            'cliente': 'Lubricantes El Sol C.A.',
            'vendedor': 'Luis Gómez',
            'tienda': 'GHM Maturín',
            'fecha_completa': '08/12/2026 08:15 AM',
            'enlace': 'https://sistema.grupohmvenezuela.com/quote/tok501',
            'whatsapp': '584141234567',
            'puede_pasar': true,
            'resumen': {
              'subtotal': 125.0,
              'descuento': 0.0,
              'impuesto': 0.0,
              'envio': 0.0,
              'total': 125.0,
              'negociacion': {'base': 'Contado · Divisa'},
              'nota': 'Entregar mañana temprano',
            },
            'lineas': [
              {
                'id': 1,
                'producto': 'Aceite Sintético 5W30',
                'sku': 'AC-530',
                'cantidad': 5,
                'unidad': 'Und',
                'precio': 25.0,
                'subtotal': 125.0,
              },
            ],
          });
        }
        return respuestaJson({'success': true});
      }),
    );

    final ini = _inicioConCotizaciones(vigentes: 1);
    final pasoCot = (ini['pasos'] as List).first as Map<String, dynamic>;
    await tester.pumpWidget(MaterialApp(home: ProcesoPasoPantalla(api: api, paso: pasoCot, inicio: ini)));
    await tester.pumpAndSettle();

    // No debe mostrar el filtro Todo / Pedidos / Transferencias ni mandar `clase` en cotizaciones.
    expect(find.byKey(const ValueKey('proceso_clase_traslados')), findsNothing);
    expect(consultas.first.queryParameters.containsKey('clase'), false);
    expect(find.text('Buscar por cotización, cliente o producto'), findsOneWidget);

    expect(find.text('COT-2026-501'), findsOneWidget);
    expect(find.text('📄 Cotización vigente'), findsOneWidget);
    expect(find.byKey(const ValueKey('proceso_cot_ver_501')), findsOneWidget);
    expect(find.byKey(const ValueKey('proceso_cot_pasar_501')), findsOneWidget);

    // Cambia a pestaña Convertidas
    await tester.tap(find.text('Convertidas'));
    await tester.pumpAndSettle();
    expect(find.text('COT-2026-502'), findsOneWidget);
    expect(find.text('✅ Pasó a pedido 2026/0901'), findsOneWidget);
    expect(find.byKey(const ValueKey('proceso_cot_pedido_502')), findsOneWidget);

    // Regresa a Vigentes y abre el detalle
    await tester.tap(find.textContaining('Vigentes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('proceso_cot_ver_501')));
    await tester.pumpAndSettle();

    expect(find.text('Cotización COT-2026-501'), findsOneWidget);
    expect(find.text('Aceite Sintético 5W30'), findsOneWidget);
    expect(find.text('💬 WhatsApp'), findsOneWidget);
    expect(find.byKey(const ValueKey('detalle_cot_pasar_501')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Entregar mañana temprano'), 200);
    await tester.pumpAndSettle();
    expect(find.text('Entregar mañana temprano'), findsOneWidget);
  });

  testWidgets('Pasar a pedido desde detalle de cotización abre POS con desde_cotizacion y lo envía al guardar', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Map<String, dynamic>? payloadGuardar;
    Uri? urlInicioPos;
    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/proceso/501')) {
          return respuestaJson({
            'success': true,
            'id': 501,
            'clase': 'cotizacion',
            'status': 'cotizacion',
            'vigente': true,
            'folio': 'COT-2026-501',
            'cliente': 'Lubricantes El Sol C.A.',
            'vendedor': 'Luis Gómez',
            'tienda': 'GHM Maturín',
            'fecha_completa': '08/12/2026 08:15 AM',
            'enlace': 'https://sistema.grupohmvenezuela.com/quote/tok501',
            'whatsapp': '584141234567',
            'puede_pasar': true,
            'resumen': {
              'subtotal': 30.0,
              'descuento': 0.0,
              'impuesto': 0.0,
              'envio': 0.0,
              'total': 30.0,
              'negociacion': {'base': 'Contado · Divisa'},
              'nota': 'Despachar hoy',
            },
            'lineas': [
              {'id': 1, 'producto': 'Filtro Motor X', 'cantidad': 2, 'unidad': 'Und', 'precio': 15.0, 'subtotal': 30.0},
            ],
          });
        }
        if (p.endsWith('/pos/inicio')) {
          urlInicioPos = r.url;
          return respuestaJson({
            'success': true,
            'tipo': 'pedido',
            'nombre': 'Pasar a pedido · COT-2026-501',
            'ubicaciones': [
              {'id': 3, 'nombre': 'GHM Maturín'},
            ],
            'ubicacion': 3,
            'cambia_ubicacion': false,
            'negociacion': {
              'visible': true,
              'condicion': 'contado',
              'moneda': 'divisa',
              'modalidades': [],
              'modalidades_credito': [],
            },
            'puede_descuento': false,
            'puede_dias': false,
            'impuesto': {'habilitado': false, 'defecto': null, 'opciones': []},
            'cotizacion': {
              'id': 501,
              'folio': 'COT-2026-501',
              'location_id': 3,
              'cliente': {'id': 77, 'text': 'Lubricantes El Sol C.A.'},
              'condicion': 'contado',
              'moneda': 'divisa',
              'dias': 0,
              'nota': 'Despachar hoy',
              'lineas': [
                {
                  'variation_id': 901,
                  'cantidad': 2,
                  'negociacion_moneda': 'divisa',
                  'producto': {
                    'variation_id': 901,
                    'product_id': 90,
                    'nombre': 'Filtro Motor X',
                    'sku': 'FM-90',
                    'tipo': 'single',
                    'combo': false,
                  },
                },
              ],
            },
          });
        }
        if (p.endsWith('/pos/productos')) {
          return respuestaJson({'success': true, 'pagina': 1, 'hay_mas': false, 'productos': []});
        }
        if (p.endsWith('/pos/carrito')) {
          return respuestaJson({
            'success': true,
            'condicion': 'contado',
            'moneda': 'divisa',
            'descuento': {'puede': false, 'pct': 0, 'tope': 0, 'monto': 0},
            'descuentos': {'visible': false, 'modo': 'ninguno', 'modos': []},
            'impuesto': {'id': null, 'nombre': 'Ninguno', 'pct': 0, 'monto': 0},
            'subtotal': 30.0,
            'total': 30.0,
            'lineas': [
              {
                'variation_id': 901,
                'nombre': 'Filtro Motor X',
                'cantidad': 2,
                'precio_lista': 15.0,
                'precio': 15.0,
                'total': 30.0,
                'descuento': {'tipo': 'fixed', 'monto': 0},
                'dto': {'casilla': false, 'pct': 0, 'tope': 0},
                'dto2': {'casilla': false, 'pct': 0, 'tope': 0},
                'opciones': const [],
                'empaques': const [],
              },
            ],
          });
        }
        if (p.endsWith('/pos/guardar')) {
          payloadGuardar = jsonDecode(r.body) as Map<String, dynamic>;
          return respuestaJson({'success': true, 'msg': 'Pedido creado desde cotización.'});
        }
        return respuestaJson({'success': true});
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ProcesoCotizacionDetallePantalla(api: api, cotizacionId: 501, folio: 'COT-2026-501', conv: 40),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('detalle_cot_pasar_501')));
    await tester.pumpAndSettle();

    expect(urlInicioPos?.queryParameters['tipo'], 'pedido');
    expect(urlInicioPos?.queryParameters['desde_cotizacion'], '501');
    expect(find.text('📄 Desde cotización COT-2026-501'), findsOneWidget);
    expect(find.text('Agendar pedido'), findsOneWidget);

    await tester.tap(find.text('Agendar pedido'));
    await tester.pumpAndSettle();

    // Aviso «Pedido sin descuento»: tocar «Hacer pedido»
    if (find.text('Hacer pedido').evaluate().isNotEmpty) {
      await tester.tap(find.text('Hacer pedido'));
      await tester.pumpAndSettle();
    }

    expect(payloadGuardar?['desde_cotizacion'], 501);
    expect(payloadGuardar?['contact_id'], 77);
    expect(payloadGuardar?['conv'], 40);
  });
}
