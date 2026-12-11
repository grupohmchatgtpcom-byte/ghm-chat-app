import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void _telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('pedido entregado muestra factura firmada, fotos de entrega y abre detalle completo', (tester) async {
    _telefonoAlto(tester);
    final pedidas = <String>[];

    final inicio = {
      'success': true,
      'pasos': [
        {
          'clave': 'entregado',
          'titulo': 'Entregadas',
          'ico': '✅',
          'vistas': [
            {'clave': 'entregados', 'nombre': 'Entregadas', 'hecho': true},
          ],
          'traslados': false,
        },
      ],
      'conteos': {'entregado': {'entregados': 1}},
      'periodos': [
        {'clave': 'hoy', 'nombre': 'Hoy'},
        {'clave': 'todo', 'nombre': 'Todo'},
      ],
      'periodo_defecto': 'hoy',
      'dias_hechos': 30,
      'max_fotos': 5,
    };

    final pedidoLista = {
      'id': 501,
      'folio': 'PED-0501',
      'cliente': 'Repuestos El Sol',
      'vendedor': 'Ana Pérez',
      'hace': 'hoy',
      'estado': 'completed',
      'estado_label': 'Entregado',
      'total': 185.5,
      'oficina': false,
      'chofer': 'Carlos Chofer',
      'factura': 'FAC-9001',
      'direccion': 'Av. Bolívar 123',
      'mapa': 'https://maps.google.com/?q=10.1,-68.0',
      'acciones': <String>[],
      'entregado': {
        'cuando': 'hoy 10:15 AM',
        'fecha_completa': '30/11/2026 10:15 AM',
        'quien': 'Carlos Chofer',
        'notas': 'Recibió el encargado',
      },
      'fotos': {
        'firmada': ['https://example.com/firmada1.jpg'],
        'entregado': ['https://example.com/entrega1.jpg', 'https://example.com/entrega2.jpg'],
        'factura': ['https://example.com/fac_pre.jpg'],
        'apartado': ['https://example.com/apartado1.jpg'],
      },
    };

    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url.path);
      if (r.url.path.endsWith('/proceso/inicio')) {
        return respuestaJson(inicio);
      }
      if (r.url.path.endsWith('/proceso/datos')) {
        return respuestaJson({
          'success': true,
          'pedidos': [pedidoLista],
          'desde': 0,
          'hay_mas': false,
          'conteos': inicio['conteos'],
          'rutas_abiertas': 0,
        });
      }
      if (r.url.path.endsWith('/mi-panel/proceso/501')) {
        return respuestaJson({
          'success': true,
          ...pedidoLista,
          'lineas': [
            {'id': 1, 'producto': 'Aceite 20W50', 'cantidad': 2},
          ],
          'historial': [
            {'label': 'Entregado', 'quien': 'Carlos Chofer', 'cuando': '30/11/2026 10:15 AM'},
          ],
        });
      }
      return respuestaJson({'success': true});
    }));

    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entregadas'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('proceso_entregado_501')), findsOneWidget);
    expect(find.textContaining('✅ Entregado hoy 10:15 AM · Carlos Chofer'), findsOneWidget);
    expect(find.text('🚚 Ruta'), findsOneWidget);
    expect(find.byKey(const ValueKey('soportes_del_pedido')), findsOneWidget);
    expect(find.text('5 fotos · 4 etapas'), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_todas')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_factura')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_apartado')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_entregado')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_firmada')), findsOneWidget);
    expect(find.byKey(const ValueKey('ver-entrega-501')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ver-entrega-501')));
    await tester.pumpAndSettle();

    expect(pedidas.any((p) => p.endsWith('/mi-panel/proceso/501')), isTrue);
    expect(find.text('Detalle de entrega · PED-0501'), findsOneWidget);
    expect(find.text('✅ Pedido entregado'), findsOneWidget);
    expect(find.text('30/11/2026 10:15 AM'), findsAtLeastNWidgets(1));
    expect(find.text('Carlos Chofer'), findsOneWidget);
    expect(find.text('🚚 Entrega en ruta'), findsOneWidget);
    expect(find.text('🧾 FAC-9001'), findsOneWidget);
    expect(find.text('Av. Bolívar 123'), findsOneWidget);
    expect(find.text('Nota de entrega: Recibió el encargado'), findsOneWidget);
    expect(find.text('📍 Ver ubicación en el mapa'), findsOneWidget);
    expect(find.text('📷 Soportes de todos los procesos'), findsOneWidget);
    expect(find.text('5 fotos · 4 etapas'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sop_pill_factura')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sop_foto_factura_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_foto_apartado_1')), findsNothing);
  });

  testWidgets('transferencia entregada usa fotos_mini en tarjeta y abre PasoTraslado.verEntrega', (tester) async {
    _telefonoAlto(tester);
    final pedidas = <String>[];

    final inicio = {
      'success': true,
      'pasos': [
        {
          'clave': 'entregado',
          'titulo': 'Entregadas',
          'ico': '✅',
          'vistas': [
            {'clave': 'entregados', 'nombre': 'Entregadas', 'hecho': true},
          ],
          'traslados': true,
        },
      ],
      'conteos': {'entregado': {'entregados': 1}},
      'periodos': [
        {'clave': 'hoy', 'nombre': 'Hoy'},
      ],
      'periodo_defecto': 'hoy',
      'dias_hechos': 30,
      'max_fotos': 5,
    };

    final trasladoLista = {
      'id': 602,
      'clase': 'traslado',
      'folio': 'TR-0602',
      'vendedor': 'Luis Vendedor',
      'hace': 'hoy',
      'estado': 'entregado',
      'estado_label': 'Entregada',
      'total': 95.0,
      'chofer': 'Pedro Chofer',
      'factura': 'FAC-TR-602',
      'factura_url': 'https://example.com/tr602.pdf',
      'direccion': 'Av. Principal Maracay',
      'mapa': 'https://maps.google.com/?q=10.2,-67.6',
      'acciones': <String>[],
      'traslado': {
        'origen': 'Almacén Central',
        'destino': 'Tienda Maracay',
        'lineas': 1,
      },
      'entregado': {
        'cuando': 'hoy 02:15 PM',
        'fecha_completa': '01/12/2026 02:15 PM',
        'quien': 'Pedro Chofer',
        'notas': 'Recibido completo',
      },
      'fotos': {
        'firmada': ['https://example.com/full/firmada_tr.jpg'],
        'entregado': ['https://example.com/full/entrega_tr.jpg'],
        'apartado': ['https://example.com/full/apartado_tr.jpg'],
      },
      'fotos_mini': {
        'firmada': ['https://example.com/mini/firmada_tr.jpg'],
        'entregado': ['https://example.com/mini/entrega_tr.jpg'],
        'apartado': ['https://example.com/mini/apartado_tr.jpg'],
      },
    };

    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url.path);
      if (r.url.path.endsWith('/proceso/inicio')) return respuestaJson(inicio);
      if (r.url.path.endsWith('/proceso/datos')) {
        return respuestaJson({'success': true, 'pedidos': [trasladoLista], 'desde': 0, 'hay_mas': false, 'conteos': inicio['conteos'], 'rutas_abiertas': 0});
      }
      if (r.url.path.endsWith('/mi-panel/proceso/602')) {
        return respuestaJson({
          'success': true,
          ...trasladoLista,
          'lineas': [
            {'id': 1, 'producto': 'Bujía NGK', 'cantidad': 10, 'precio': 9.5, 'subtotal': 95.0},
          ],
          'historial': [
            {'label': 'Entregada', 'quien': 'Pedro Chofer', 'cuando': '01/12/2026 02:15 PM'},
          ],
        });
      }
      return respuestaJson({'success': true});
    }));

    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entregadas'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('proceso_traslado_entregado_602')), findsOneWidget);
    expect(find.text('🔁 Transferencia'), findsNWidgets(2));
    expect(find.text('✅ Entregado hoy 02:15 PM · Pedro Chofer'), findsOneWidget);
    expect(find.text('3 fotos · 3 etapas'), findsOneWidget);
    expect(find.byKey(const ValueKey('ver-entrega-traslado-602')), findsOneWidget);

    // Verifica que la miniatura en la tarjeta usa la URL de fotos_mini.
    final imgs = tester.widgetList<Image>(find.byType(Image)).map((im) => im.image).whereType<NetworkImage>().map((n) => n.url).toList();
    expect(imgs, contains('https://example.com/mini/firmada_tr.jpg'));
    expect(imgs, contains('https://example.com/mini/entrega_tr.jpg'));
    expect(imgs, isNot(contains('https://example.com/full/firmada_tr.jpg')));

    await tester.tap(find.byKey(const ValueKey('ver-entrega-traslado-602')));
    await tester.pumpAndSettle();

    expect(pedidas.any((p) => p.endsWith('/mi-panel/proceso/602')), isTrue);
    expect(find.text('Detalle de entrega · TR-0602'), findsOneWidget);
    expect(find.text('✅ Transferencia entregada'), findsOneWidget);
    expect(find.text('📷 Soportes de todos los procesos'), findsOneWidget);
    expect(find.text('3 fotos · 3 etapas'), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_apartado')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_entregado')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_pill_firmada')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sop_pill_apartado')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sop_foto_apartado_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('sop_foto_firmada_2')), findsNothing);
  });

  testWidgets('comodato muestra boton contrato y exige foto de contrato firmado al entregar', (tester) async {
    _telefonoAlto(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/proceso/703')) {
        return respuestaJson({
          'success': true,
          'id': 703,
          'status': 'ruta',
          'tipo': 'comodato',
          'comodato': true,
          'con_firmada': true,
          'contrato_comodato_url': 'https://example.com/comodato/703',
          'oficina': false,
          'chofer': 'Juan Chofer',
          'lineas': [
            {'id': 1, 'producto': 'Exhibidor GHM', 'cantidad': 1},
          ],
          'historial': <dynamic>[],
        });
      }
      return respuestaJson({'success': true});
    }));

    await tester.pumpWidget(MaterialApp(
      home: PasoPedidoPantalla(
        api: api,
        paso: PasoPedido.entregar,
        pedidoId: 703,
        folio: 'PED-0703',
        pedido: const {'id': 703, 'tipo': 'comodato', 'contrato_comodato_url': 'https://example.com/comodato/703'},
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('📄 Contrato de comodato'), findsOneWidget);
    expect(find.text('📷 Foto del Contrato de Comodato firmado por el cliente'), findsOneWidget);
  });

  testWidgets('POS solicitud de comodato muestra duracion del prestamo y envia comodato_plazo', (tester) async {
    _telefonoAlto(tester);
    Map<String, dynamic>? enviado;

    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tiendas': [
            {'id': 1, 'nombre': 'Principal', 'puede': true},
          ],
        });
      }
      if (r.url.path.endsWith('/pos/productos')) {
        return respuestaJson({
          'success': true,
          'productos': [
            {'variation_id': 100, 'product_id': 10, 'nombre': 'Exhibidor GHM', 'sku': 'EXH-1', 'tipo': 'single', 'precio': 0, 'costo': 45, 'stock': 5, 'material': 'comodato'},
          ],
        });
      }
      if (r.url.path.endsWith('/pos/clientes')) {
        return respuestaJson([
          {'id': 50, 'text': 'Cliente Demo', 'mobile': '04141234567'},
        ]);
      }
      if (r.url.path.endsWith('/pos/guardar')) {
        enviado = jsonDecode(r.body) as Map<String, dynamic>;
        return respuestaJson({'success': true, 'msg': 'Solicitud registrada.'});
      }
      return respuestaJson({'success': true});
    }));

    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'comodato')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Añadir'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Elegir el cliente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cliente Demo'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revisar y enviar'));
    await tester.pumpAndSettle();

    expect(find.text('⏱ Duración del préstamo'), findsOneWidget);
    expect(find.byKey(const ValueKey('comodato_plazo_dropdown')), findsOneWidget);

    await tester.tap(find.text('Enviar solicitud'));
    await tester.pumpAndSettle();

    expect(enviado?['tipo'], 'comodato');
    expect(enviado?['comodato_plazo'], 'indefinido');
  });
}
