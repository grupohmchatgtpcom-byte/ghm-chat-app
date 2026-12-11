import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/soportes_pedido.dart';

import 'apoyo.dart';

void main() {
  testWidgets('SoportesDelPedido muestra todos los procesos y filtra por etapa', (tester) async {
    final soportes = <Map<String, dynamic>>[
      {
        'etapa': 'factura',
        'label': 'Factura de predespacho (almacén)',
        'corto': 'Factura alm.',
        'icono': '🧾',
        'tono': 'ambar',
        'fotos': [
          {'url': '/uploads/pedidos/2026-12/f1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/f1.jpg', 'quien': 'ALMACEN', 'fecha': '07/12 11:11 AM'},
        ],
      },
      {
        'etapa': 'apartado',
        'label': 'Fotos de predespacho (almacén)',
        'corto': 'Predespacho',
        'icono': '📦',
        'tono': 'azul',
        'fotos': [
          {'url': '/uploads/pedidos/2026-12/a1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/a1.jpg', 'quien': 'ALMACEN', 'fecha': '07/12 11:11 AM'},
        ],
      },
      {
        'etapa': 'carga',
        'label': 'Carga del chofer',
        'corto': 'Carga chofer',
        'icono': '🚚',
        'tono': 'cian',
        'fotos': [
          {'url': '/uploads/pedidos/2026-12/c1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/c1.jpg', 'quien': 'Legnis', 'fecha': '07/12 01:25 PM'},
        ],
      },
      {
        'etapa': 'entregado',
        'label': 'Fotos de la entrega',
        'corto': 'Entrega',
        'icono': '🏁',
        'tono': 'verde',
        'fotos': [
          {'url': '/uploads/pedidos/2026-12/e1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/e1.jpg', 'quien': 'Legnis', 'fecha': '07/12 05:09 PM'},
        ],
      },
      {
        'etapa': 'firmada',
        'label': 'Factura firmada por el cliente',
        'corto': 'Firmada',
        'icono': '✍️',
        'tono': 'verde',
        'fotos': [
          {'url': '/uploads/pedidos/2026-12/fi1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/fi1.jpg', 'quien': 'Legnis', 'fecha': '07/12 05:09 PM'},
        ],
      },
    ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SoportesDelPedido(soportes: soportes, entregado: true),
      ),
    ));

    expect(find.byKey(const ValueKey('soportes_del_pedido')), findsOneWidget);
    expect(find.text('5 fotos · 5 etapas'), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_todas')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_carga')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_sin_firmada')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sop_pill_carga')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('sop_foto_carga_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_foto_factura_0')), findsNothing);
  });

  testWidgets('SoportesDelPedido normaliza mapa legacy de fotos e indica sin factura firmada si entregado', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SoportesDelPedido(
          fotos: const {
            'apartado': ['https://sistema.grupohmvenezuela.com/uploads/pedidos/a.jpg'],
            'carga': ['https://sistema.grupohmvenezuela.com/uploads/pedidos/c.jpg'],
          },
          entregado: true,
        ),
      ),
    ));

    expect(find.text('2 fotos · 2 etapas'), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_sin_firmada')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_apartado')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_carga')), findsOneWidget);
  });

  testWidgets('SoportesDelPedido no ocupa espacio si no hay fotos y no esta entregado', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SoportesDelPedido()),
    ));

    expect(find.byKey(const ValueKey('soportes_del_pedido')), findsNothing);
  });

  testWidgets('TarjetaFicha de pedido muestra soportes compactos, filtra etapas y no desborda en nocturno', (tester) async {
    final api = Api(
      cliente: MockClient((_) async => respuestaJson({'ok': true})),
    );
    final fichaConSoportes = FichaAccion(
      clave: 'pedido',
      entidadTipo: 'pedido',
      entidadId: 901,
      snapshot: {
        'pedido_id': 901,
        'folio': 'SO-0901',
        'cliente': 'Repuestos Oriente C.A.',
        'vendedor': 'Carlos Pérez',
        'ubicacion': 'Maturín',
        'estado': 'entregado',
        'estado_label': 'Entregado',
        'paso_v2': 8,
        'total': 125.50,
        'items_count': 2,
        'primer_item': 'Aceite 20W50',
        'soportes': [
          {
            'etapa': 'apartado',
            'label': 'Fotos de predespacho (almacén)',
            'corto': 'Predespacho',
            'icono': '📦',
            'tono': 'azul',
            'fotos': [
              {'url': '/uploads/pedidos/2026-12/a1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/a1.jpg', 'quien': 'Almacén', 'fecha': '11/12 09:00 AM'},
            ],
          },
          {
            'etapa': 'firmada',
            'label': 'Factura firmada por el cliente',
            'corto': 'Firmada',
            'icono': '✍️',
            'tono': 'verde',
            'fotos': [
              {'url': '/uploads/pedidos/2026-12/f1.jpg', 'mini': '/uploads/pedidos_mini/2026-12/f1.jpg', 'quien': 'Chofer', 'fecha': '11/12 11:30 AM'},
            ],
          },
        ],
      },
    );

    final eraOscuro = Apariencia.instancia.nocturno;
    if (!eraOscuro) Apariencia.instancia.alternar();
    addTearDown(() {
      if (Apariencia.instancia.nocturno != eraOscuro) Apariencia.instancia.alternar();
    });

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                // SoportesDelPedido solo en 240dp @ 1.3x sin desborde.
                SizedBox(
                  width: 240,
                  child: SoportesDelPedido(
                    soportes: (fichaConSoportes.snapshot['soportes'] as List).cast<Map<String, dynamic>>(),
                    entregado: true,
                    compacto: true,
                  ),
                ),
                SizedBox(
                  width: 310,
                  child: TarjetaFicha(
                    ficha: fichaConSoportes,
                    contexto: ContextoFicha(api: api, mensajeId: 10, conv: 1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final dentroTarjeta = find.descendant(of: find.byType(TarjetaFicha), matching: find.byKey(const ValueKey('soportes_del_pedido')));
    expect(dentroTarjeta, findsOneWidget);
    expect(find.descendant(of: dentroTarjeta, matching: find.text('2 fotos · 2 etapas')), findsOneWidget);

    final pillFirmada = find.descendant(of: dentroTarjeta, matching: find.byKey(const ValueKey('sop_pill_firmada')));
    await tester.ensureVisible(pillFirmada);
    await tester.pumpAndSettle();
    await tester.tap(pillFirmada);
    await tester.pumpAndSettle();
    expect(find.descendant(of: dentroTarjeta, matching: find.byKey(const ValueKey('sop_foto_firmada_0'))), findsOneWidget);
    expect(find.descendant(of: dentroTarjeta, matching: find.byKey(const ValueKey('sop_foto_apartado_0'))), findsNothing);

    // Snapshot histórico sin clave `soportes` no debe mostrar falso estado vacío en la burbuja del chat.
    final fichaLegacy = FichaAccion(
      clave: 'pedido',
      entidadTipo: 'pedido',
      entidadId: 902,
      snapshot: const {
        'pedido_id': 902,
        'folio': 'SO-0902',
        'cliente': 'Cliente Antiguo',
        'estado': 'entregado',
        'estado_label': 'Entregado',
        'total': 50.0,
        'items_count': 1,
      },
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 320,
            child: TarjetaFicha(
              ficha: fichaLegacy,
              contexto: ContextoFicha(api: api, mensajeId: 11, conv: 1),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('soportes_del_pedido')), findsNothing);
  });

  testWidgets('FichaPedidoPantalla muestra soportes del proceso devueltos por /ajax/pedido', (tester) async {
    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/pedido')) {
          return respuestaJson({
            'ok': true,
            'mensaje_id': 77,
            'conversacion_id': 3,
            'inhabilitada': false,
            'puede_ver': true,
            'acciones': <dynamic>[],
            'pedido': {
              'pedido_id': 950,
              'folio': 'SO-0950',
              'cliente': 'Autopartes Monagas',
              'vendedor': 'Ana Ruiz',
              'ubicacion': 'GHM OIL GTO',
              'fecha': '11/12/2026 09:00 AM',
              'estado': 'entregado',
              'estado_label': 'Entregado',
              'paso_v2': 8,
              'total': 210.0,
              'subtotal': 210.0,
              'items_count': 1,
              'lineas': [
                {'producto': 'Filtro de aceite', 'cantidad': 2, 'unidad': 'und', 'precio': 105.0, 'subtotal': 210.0},
              ],
              'historial': <dynamic>[],
              'soportes': [
                {
                  'etapa': 'carga',
                  'label': 'Carga del chofer',
                  'corto': 'Carga chofer',
                  'icono': '🚚',
                  'tono': 'cian',
                  'fotos': [
                    {'url': '/uploads/pedidos/2026-12/c950.jpg', 'mini': '/uploads/pedidos_mini/2026-12/c950.jpg', 'quien': 'Pedro', 'fecha': '11/12 10:15 AM'},
                  ],
                },
              ],
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: FichaPedidoPantalla(api: api, mensajeId: 77, pedidoId: 950, conv: 3),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('soportes_del_pedido')), findsOneWidget);
    expect(find.text('1 foto · 1 etapa'), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_sin_firmada')), findsOneWidget);
  });
}
