import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

FichaAccion _fichaRevisionPedido({String estado = 'enviado'}) {
  final estadoLabel = switch (estado) {
    'atendido' => 'Montado y procesado',
    'rechazado' => 'Rechazado',
    'eliminado' => 'Eliminado por el cliente',
    _ => 'Pendiente',
  };
  return FichaAccion.fromJson({
    'clave': 'regla_revision_pedido',
    'entidad_tipo': 'revision_pedido',
    'entidad_id': 42,
    'estado': estado,
    'snapshot': {
      'tipo': 'revision_pedido',
      'formato': 'revision_pedido',
      'titulo': 'Pedido de cliente',
      'pedido_id': 42,
      'codigo': 'PED-0042',
      'fecha': '10/12/2026 01:15 PM',
      'tienda': 'KIN-KIN MOTORS C.A.',
      'location_id': 3,
      'cliente': 'Pedro Pérez',
      'cliente_cedula': 'V-12.345.678',
      'cliente_tel': '0414-9991122',
      'whatsapp_cliente': 'https://wa.me/584149991122',
      'vehiculo': 'Toyota Corolla 2018',
      'nota': 'Retira a las 3:00 pm',
      'estado': estado,
      'estado_label': estadoLabel,
      'atendido_por': estado == 'atendido' ? 'María Figueroa' : '',
      'atendido_en': estado == 'atendido' ? '10/12/2026 01:20 PM' : '',
      'rechazado_por': estado == 'rechazado' ? 'Ana Naar' : '',
      'rechazado_en': estado == 'rechazado' ? '10/12/2026 01:22 PM' : '',
      'motivo_rechazo': estado == 'rechazado' ? 'Cliente canceló por teléfono' : '',
      'items_count': 5,
      'total_unidades': 8,
      'total': 95.0,
      'total_fmt': r'$ 95,00',
      'tasa': 58.5,
      'total_bs': 5557.5,
      'total_bs_fmt': 'Bs. 5.557,50',
      'items': [
        {
          'variation_id': 701,
          'product_id': 70,
          'sku': 'AC-530',
          'nombre': 'Aceite Sintético 5W30',
          'marca': 'VOLTEX',
          'imagen': '',
          'cantidad': 2,
          'precio': 25.0,
          'subtotal': 50.0,
          'subtotal_fmt': r'$ 50,00',
        },
        {
          'variation_id': 702,
          'product_id': 71,
          'sku': 'FL-001',
          'nombre': 'Filtro de Aceite',
          'marca': 'FERCA',
          'imagen': '',
          'cantidad': 1,
          'precio': 10.0,
          'subtotal': 10.0,
          'subtotal_fmt': r'$ 10,00',
        },
        {
          'variation_id': 703,
          'product_id': 72,
          'sku': 'FL-002',
          'nombre': 'Filtro de Aire',
          'marca': 'FERCA',
          'imagen': '',
          'cantidad': 1,
          'precio': 12.0,
          'subtotal': 12.0,
          'subtotal_fmt': r'$ 12,00',
        },
        {
          'variation_id': 704,
          'product_id': 73,
          'sku': 'BUJ-04',
          'nombre': 'Bujía Iridium',
          'marca': 'NGK',
          'imagen': '',
          'cantidad': 3,
          'precio': 5.0,
          'subtotal': 15.0,
          'subtotal_fmt': r'$ 15,00',
        },
        {
          'variation_id': 705,
          'product_id': 74,
          'sku': 'REF-09',
          'nombre': 'Refrigerante Verde 1L',
          'marca': 'GHM',
          'imagen': '',
          'cantidad': 1,
          'precio': 8.0,
          'subtotal': 8.0,
          'subtotal_fmt': r'$ 8,00',
        },
      ],
      'link': '/sales-order?tab=clientes',
    },
  });
}

void main() {
  test('tipoDeFicha, FichaAccion.tituloDe y comentariosDe reconocen revision_pedido', () {
    final f = _fichaRevisionPedido();
    expect(FichaAccion.tituloDe('revision_pedido'), 'Pedido de cliente');
    expect(tipoDeFicha(f), TipoFicha.revisionPedido);
    final com = comentariosDe(f);
    expect(com, isNotNull);
    expect(com!.tipo, 'revision_pedido');
    expect(com.id, 42);
    expect(com.titulo, 'Pedido PED-0042 · Pedro Pérez');
  });

  testWidgets('TarjetaFicha operativa copia C.I., expande productos en sitio, abre detalle y rechaza con chip rápido', (tester) async {
    String? copiadoPortapapeles;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiadoPortapapeles = args['text']?.toString();
        }
        return null;
      },
    );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    var cambios = 0;
    String? motivoEnviado;
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/pos/pedidos-clientes/42/rechazar')) {
          motivoEnviado = r.bodyFields['motivo'];
          expect(r.bodyFields['location_id'], '3');
          return respuestaJson({
            'ok': true,
            'pendientes': 0,
            'pedido': {
              'id': 42,
              'estado': 'rechazado',
              'motivo_rechazo': motivoEnviado,
              'rechazado_por': 'Cajero Prueba',
            },
          });
        }
        throw UnimplementedError('Ruta no esperada: ${r.url}');
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: TarjetaFicha(
              ficha: _fichaRevisionPedido(),
              contexto: ContextoFicha(
                api: api,
                mensajeId: 100,
                conv: 5,
                alCambiar: () => cambios++,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Pedido de cliente'), findsOneWidget);
    expect(find.text('PED-0042'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.textContaining('KIN-KIN MOTORS C.A.'), findsOneWidget);
    expect(find.text('Pedro Pérez'), findsOneWidget);
    expect(find.text('2×'), findsOneWidget);
    expect(find.textContaining('VOLTEX · AC-530'), findsOneWidget);
    expect(find.textContaining('Toyota Corolla 2018'), findsOneWidget);
    expect(find.text('Retira a las 3:00 pm'), findsOneWidget);
    expect(find.text(r'$ 95,00'), findsOneWidget);
    expect(find.text('Bs. 5.557,50'), findsOneWidget);
    expect(find.text('5 ítems · 8 uds.'), findsOneWidget);
    expect(find.byKey(const ValueKey('rped_wa_42')), findsOneWidget);
    expect(find.byKey(const ValueKey('rped_tel_42')), findsOneWidget);
    expect(find.byKey(const ValueKey('rped_montar_42')), findsOneWidget);

    // Copiar C.I. en 1 toque desde la tarjeta.
    await tester.tap(find.byKey(const ValueKey('rped_copiar_ci_42')));
    await tester.pump();
    expect(copiadoPortapapeles, 'V-12.345.678');
    expect(find.text('Cédula copiada: V-12.345.678'), findsOneWidget);

    // Expandir productos en sitio sin abrir modal: revela los 2 productos restantes.
    expect(find.text('Ver 2 productos más'), findsOneWidget);
    expect(find.text('Refrigerante Verde 1L'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('rped_mas_42')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rped_mas_42')));
    await tester.pumpAndSettle();
    expect(find.text('Refrigerante Verde 1L'), findsOneWidget);
    expect(find.text('3×'), findsOneWidget);
    expect(find.text('Mostrar menos'), findsOneWidget);

    // Abrir hoja de detalle completo desde el botón «Detalle».
    await tester.ensureVisible(find.byKey(const ValueKey('rped_ver_42')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rped_ver_42')));
    await tester.pumpAndSettle();
    expect(find.text('PRODUCTOS SOLICITADOS'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    Navigator.of(tester.element(find.text('PRODUCTOS SOLICITADOS'))).pop();
    await tester.pumpAndSettle();

    // Rechazar seleccionando chip rápido de 1 toque («Sin existencia en tienda»).
    await tester.ensureVisible(find.byKey(const ValueKey('rped_rechazar_42')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rped_rechazar_42')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sin existencia en tienda'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rped_confirmar_rechazo_42')));
    await tester.pumpAndSettle();

    expect(motivoEnviado, 'Sin existencia en tienda');
    expect(cambios, 1);
    expect(find.text('Motivo: Sin existencia en tienda'), findsOneWidget);
    expect(find.byKey(const ValueKey('rped_montar_42')), findsNothing);
  });

  testWidgets('botón Montar en POS abre PosSolicitudPantalla y monta cliente y productos del pedido', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var pidioMontarDatos = false;
    var marcoMontado = false;
    var pidioCarrito = false;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/pos/inicio')) {
          return respuestaJson({
            'success': true,
            'nombre': 'Vender',
            'ubicacion': 3,
            'cambia_ubicacion': false,
            'ubicaciones': [
              {'id': 3, 'nombre': 'KIN-KIN MOTORS C.A.'},
            ],
            'caja': {'abierta': true, 'ubicacion': 3},
            'cliente_generico': {'id': 1, 'text': 'Cliente Genérico', 'name': 'Cliente Genérico'},
            'negociacion': {'condicion': 'contado', 'moneda': 'bcv'},
            'impuesto': {'habilitado': false, 'defecto': 0, 'opciones': []},
            'filtros': {},
          });
        }
        if (p.endsWith('/pos/pedidos-clientes/42/montar-datos')) {
          pidioMontarDatos = true;
          expect(r.url.queryParameters['location_id'], '3');
          return respuestaJson({
            'ok': true,
            'datos': {
              'pedido': {
                'id': 42,
                'codigo': 'PED-0042',
                'cliente_nombre': 'Pedro Pérez',
                'nota': 'Retira a las 3:00 pm',
              },
              'location_id': 3,
              'contact': {'id': 88, 'text': 'Pedro Pérez (V-12345678)', 'name': 'Pedro Pérez'},
              'cliente': {'id': 88, 'text': 'Pedro Pérez (V-12345678)', 'name': 'Pedro Pérez'},
              'items': [
                {
                  'variation_id': 701,
                  'product_id': 70,
                  'cantidad': 2,
                  'nombre': 'Aceite Sintético 5W30',
                  'sku': 'AC-530',
                  'producto': {
                    'variation_id': 701,
                    'product_id': 70,
                    'nombre': 'Aceite Sintético 5W30',
                    'sku': 'AC-530',
                    'tipo': 'single',
                    'combo': false,
                  },
                },
              ],
            },
          });
        }
        if (p.endsWith('/pos/pedidos-clientes/42/marcar-montado')) {
          marcoMontado = true;
          expect(r.bodyFields['location_id'], '3');
          return respuestaJson({'ok': true, 'pendientes': 0});
        }
        if (p.endsWith('/pos/carrito')) {
          pidioCarrito = true;
          return respuestaJson({
            'success': true,
            'total': 50.0,
            'subtotal': 50.0,
            'lineas': [
              {'variation_id': 701, 'cantidad': 2, 'precio': 25.0, 'total': 50.0},
            ],
            'descuentos': {},
          });
        }
        if (p.endsWith('/pos/productos')) {
          return respuestaJson({'productos': [], 'hay_mas': false});
        }
        if (p.endsWith('/pos/pedidos-clientes')) {
          return respuestaJson({'ok': true, 'pendientes': 0});
        }
        throw UnimplementedError('Ruta no esperada: ${r.url}');
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: TarjetaFicha(
              ficha: _fichaRevisionPedido(),
              contexto: ContextoFicha(api: api, mensajeId: 101, conv: 5),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('rped_montar_42')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.byType(PosSolicitudPantalla), findsOneWidget);
    expect(pidioMontarDatos, isTrue);
    expect(marcoMontado, isTrue);
    expect(pidioCarrito, isTrue);
    expect(find.textContaining('Pedro Pérez'), findsWidgets);
    expect(find.textContaining('Pedido PED-0042 montado en el POS'), findsOneWidget);
  });

  testWidgets('estados pendiente, atendido y eliminado en modo nocturno y burbuja angosta 240dp a 1.3x sin desbordar', (tester) async {
    if (!pal.nocturno) Apariencia.instancia.alternar();
    addTearDown(() {
      if (pal.nocturno) Apariencia.instancia.alternar();
    });

    final api = Api(cliente: MockClient((_) async => throw UnimplementedError()));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: 240,
                  child: Column(
                    children: [
                      TarjetaFicha(
                        ficha: _fichaRevisionPedido(),
                        contexto: ContextoFicha(api: api),
                      ),
                      const SizedBox(height: 12),
                      TarjetaFicha(
                        ficha: _fichaRevisionPedido(estado: 'atendido'),
                        contexto: ContextoFicha(api: api),
                      ),
                      const SizedBox(height: 12),
                      TarjetaFicha(
                        ficha: _fichaRevisionPedido(estado: 'eliminado'),
                        contexto: ContextoFicha(api: api),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('María Figueroa'), findsOneWidget);
    expect(find.text('Volver a montar en POS'), findsOneWidget);
    expect(find.textContaining('El cliente eliminó este pedido desde el portal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
