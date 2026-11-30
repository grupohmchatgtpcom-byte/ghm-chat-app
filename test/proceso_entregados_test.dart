import 'package:chat_ghm/api/api.dart';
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
    expect(find.text('📄 Factura firmada'), findsOneWidget);
    expect(find.text('1 foto'), findsOneWidget);
    expect(find.text('📦 Entrega'), findsOneWidget);
    expect(find.text('2 fotos'), findsOneWidget);
    expect(find.text('Predespacho'), findsNothing);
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
    expect(find.text('📄 Factura firmada por el cliente'), findsOneWidget);
    expect(find.text('📦 Fotos de la entrega'), findsOneWidget);
    expect(find.text('🏭 Evidencia de predespacho y carga (2 fotos)'), findsOneWidget);

    final scroller = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('🏭 Evidencia de predespacho y carga (2 fotos)'), 200, scrollable: scroller);
    await tester.tap(find.text('🏭 Evidencia de predespacho y carga (2 fotos)'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('FACTURA DE PREDESPACHO (ALMACÉN)'), 200, scrollable: scroller);
    expect(find.text('FACTURA DE PREDESPACHO (ALMACÉN)'), findsOneWidget);
    expect(find.text('PREDESPACHO (ALMACÉN)'), findsOneWidget);
  });
}
