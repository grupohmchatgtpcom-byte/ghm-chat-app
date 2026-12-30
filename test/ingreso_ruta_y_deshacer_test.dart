import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/pantallas/tramite_nuevo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo que la app trae de la web del chat en la 0.8.2 (26 oct 2026): «Nuevo ingreso», deshacer el pedido desde su
/// ficha y «Poner en ruta» un POP, que lo entrega el vendedor que lo pidió.
void main() {
  test('cada petición dice la versión de la app: el servidor solo le da los botones nuevos a la que los atiende', () {
    expect(Api().cabeceras['X-App-Version'], versionApp);
  });

  group('Nuevo ingreso', () {
    test('las formas de pago son las de la web, sin comisión, y las de dólares no llevan tasa', () {
      expect([for (final f in formasIngreso) f.clave], ['transferencia', 'pago_movil', 'bs_efectivo', 'divisas', 'zelle', 'banesco_panama', 'binance', 'cashea', 'otros']);
      expect(formasIngreso.where((f) => f.comision), isEmpty);
      expect(formasIngreso.where((f) => f.usd && f.tasa != null), isEmpty);
      expect(formasIngreso.firstWhere((f) => f.clave == 'pago_movil').cuentaTexto, 'Banco destino');
    });

    test('los campos van como los lee storeIngreso: sin corchetes y los montos sin miles', () {
      final c = camposDeIngreso(
        forma: formasIngreso.firstWhere((f) => f.clave == 'pago_movil'),
        conv: 77,
        fecha: '2026-10-26',
        descripcion: 'Aporte del socio',
        referencia: '0099',
        cuenta: 2,
        monto: 1234.5,
        tasa: 36.5,
      );
      expect(c['desde_chat'], '1');
      expect(c['conversacion_id'], '77');
      expect(c.containsKey('categoria_id'), isFalse, reason: 'el ingreso ya no lleva categoría (31 oct 2026)');
      expect(c.containsKey('categoria_otro_nombre'), isFalse);
      expect(c['forma_pago'], 'pago_movil');
      expect(c['pm_cuenta_id'], '2');
      expect(c['monto_pm'], '1234.5');
      expect(c['tasa_pm'], '36.5');
      expect(c.keys.where((k) => k.contains('[')), isEmpty);

      final zelle = camposDeIngreso(forma: formasIngreso.firstWhere((f) => f.clave == 'zelle'), conv: 0, fecha: '2026-10-26', descripcion: 'x', monto: 50);
      expect(zelle['monto_usd_fp'], '50');
      expect(zelle.containsKey('cuenta_bancaria_id'), isFalse);
    });

    test('un soporte se nombra por lo que ES, no por cómo se llamaba: el servidor solo mira la extensión', () async {
      final dir = await Directory.systemTemp.createTemp('soportes');
      addTearDown(() => dir.delete(recursive: true));
      Future<String?> de(String nombre, List<int> bytes) {
        final f = File('${dir.path}/$nombre')..writeAsBytesSync(bytes);
        return extensionDeImagen(f);
      }

      expect(await de('foto.heic', [0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0]), 'jpg', reason: 'el selector la pasó a JPEG y dejó su nombre');
      expect(await de('a.jpg', [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), 'png');
      expect(await de('b.png', [...ascii.encode('RIFF'), 0, 0, 0, 0, ...ascii.encode('WEBP')]), 'webp');
      expect(await de('c.heic', [0, 0, 0, 0x18, ...ascii.encode('ftypheic')]), isNull, reason: 'un HEIC de verdad: el servidor no lo acepta');
      expect(await de('vacio.jpg', []), isNull);
    });

    testWidgets('el monto en dólares calcula los Bs, pasar a Zelle no lo reinterpreta y sin soporte no se guarda', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        return respuestaJson({
          'ok': true,
          'clave': 'ingreso',
          'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
          'fecha_hoy_iso': '2026-10-26',
          'fecha_hoy_fmt': '26/10/2026',
          'tasa_bcv': 36.5,
          'tiene_tasa_hoy': true,
          'categorias': [
            {'id': 3, 'nombre': 'Aportes', 'color': '#000'},
          ],
          'gastos_fijos': [],
          'cuentas_propias': [
            {'id': 2, 'nombre': 'Banesco 0134'},
          ],
          'bancos_nacionales': [],
          'productos': [],
          'proveedores': [],
        });
      }));
      await tester.pumpWidget(MaterialApp(home: TramiteNuevoPantalla(api: api, clave: 'ingreso', conv: 77)));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo ingreso'), findsOneWidget);
      expect(pedidos.single.url.queryParameters['clave'], 'ingreso');

      // La descripción primero: está arriba, y al bajar al monto deja de estar construida.
      await escribir(tester, 'Descripción del ingreso *', 'Aporte del socio');
      await escribir(tester, 'Monto en \$', '10');
      expect(find.text('Tasa: 36,50 Bs/\$, la del día.'), findsOneWidget, reason: 'con tasa del día, el servidor usa esa');
      expect(controlador(tester, 'Total Bs *').text, '365,00');
      expect(find.text('Total USD del ingreso: \$10,00'), findsOneWidget);

      // De transferencia (en Bs) a Zelle (en dólares): los 10 $ siguen siendo 10 $, no 365.
      await tocar(tester, find.text('Transferencia bancaria'));
      await tester.tap(find.text('Zelle').last);
      await tester.pumpAndSettle();
      expect(controlador(tester, 'Monto en USD (\$) *').text, '10,00');

      expect(find.text('Categoría *'), findsNothing, reason: 'el ingreso ya no pide categoría');
      await tocar(tester, find.widgetWithText(FilledButton, 'Guardar ingreso'));
      expect(find.text('Adjunta por lo menos un soporte del ingreso (foto o PDF).'), findsOneWidget);
      expect(pedidos, hasLength(1), reason: 'sin soporte no se manda nada');
    });
  });

  group('Deshacer el pedido desde su ficha', () {
    testWidgets('«Solicitar eliminación» pide el motivo y lo manda a la dirección de la web, bajo la API', (tester) async {
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Solicitud enviada. Quien puede eliminar pedidos la revisará.'});
        }
        return respuestaJson({
          'ok': true,
          'mensaje_id': 5,
          'conversacion_id': 30,
          'pedido': {
            'tipo': 'pedido', 'pedido_id': 77, 'folio': 'PED-0077', 'cliente': 'Ferretería El Tornillo', 'total': 150.5, 'estado': 'ordered',
            'estado_label': 'Aprobado', 'paso': 2, 'denegado': false, 'vendedor': 'Ana Pérez', 'fecha': '26/10/2026 09:30', 'lineas': [], 'historial': [],
          },
          'acciones': [
            {
              'clave': 'solicitar_eliminacion', 'label': 'Solicitar eliminación', 'icono': '🗑️', 'color': '#b91c1c', 'tipo': 'motivo',
              'url': 'https://sistema.grupohmvenezuela.com/sales-order/77/solicitar-eliminacion', 'titulo': 'Solicitar la eliminación del pedido',
              'texto': '¿Por qué hay que eliminar el pedido PED-0077? Quien puede eliminar pedidos lo revisará.', 'obligatorio': true, 'boton': 'Enviar la solicitud',
            },
          ],
          'puede_ver': true,
        });
      }));
      await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
      await tester.pumpAndSettle();
      await tocar(tester, find.text('🗑️ Solicitar eliminación'));
      expect(find.text('Solicitar la eliminación del pedido'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Enviar la solicitud')).onPressed, isNull, reason: 'el motivo es obligatorio');

      await tester.enterText(find.byType(TextField).last, 'Se cargó dos veces');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Enviar la solicitud'));
      await tester.pumpAndSettle();
      expect(enviados.single.url.path, '/api/chat/v1/sales-order/77/solicitar-eliminacion');
      expect(enviados.single.bodyFields['motivo'], 'Se cargó dos veces');
      expect(find.text('Solicitud enviada. Quien puede eliminar pedidos la revisará.'), findsOneWidget);
    });

    testWidgets('«Solicitar devolución» y la franja de devolución del pedido abren las pantallas nativas', (tester) async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/devolucion-factura/factura/901')) {
          return respuestaJson({
            'ok': true,
            'factura': {
              'id': 901,
              'folio': '136107',
              'fecha': '30/12/2026 09:00 AM',
              'tienda': 'GHM OIL GTO',
              'cliente': 'GABRIEL ALEJANDRO RUIZ ROJAS',
              'total': 61.75,
              'pagada': 61.75,
              'es_credito': false,
              'cliente_generico': false,
              'vencida': false,
              'puede_solicitar': true,
            },
            'lineas': [
              {'sell_line_id': 10, 'producto': 'VOLTEX 20W50 4T', 'cantidad': 1, 'devuelto': 0, 'reservado': 0, 'disponible': 1, 'precio': 61.75},
            ],
            'permisos': {'puede_solicitar': true, 'puede_reembolso': false},
            'tasa_dia': 50.0,
          });
        }
        if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/113')) {
          return respuestaJson({
            'success': true,
            'id': 113,
            'folio': 'Devolución #113',
            'factura': '136107',
            'cliente': 'GABRIEL ALEJANDRO RUIZ ROJAS',
            'tipo': 'contado',
            'tipo_label': 'Contado',
            'monto': 61.75,
            'tienda': 'GHM OIL GTO',
            'solicitante': 'DAVID CONTRERAS',
            'hace': 'Hoy',
            'estado': 'pendiente',
            'estado_label': 'Pendiente',
            'motivo': 'Cambio de producto',
            'acciones': ['verificar', 'rechazar'],
            'lineas': [],
            'factura_info': {'numero': '136107', 'fecha': '30/12/2026', 'total': 61.75},
            'historial': [],
            'admite_fotos': true,
            'pide_rostro': false,
            'url': 'https://sistema.grupohmvenezuela.com/return-requests/113',
          });
        }
        return respuestaJson({
          'ok': true,
          'mensaje_id': 5,
          'conversacion_id': 30,
          'pedido': {
            'tipo': 'pedido',
            'pedido_id': 77,
            'folio': 'PED-0077',
            'cliente': 'GABRIEL ALEJANDRO RUIZ ROJAS',
            'total': 61.75,
            'estado': 'completed',
            'estado_label': 'Entregado',
            'paso': 8,
            'denegado': false,
            'vendedor': 'DAVID CONTRERAS',
            'fecha': '30/12/2026 09:30',
            'devolucion_solicitada': true,
            'devolucion': {'id': 113, 'estado_label': 'Pendiente'},
            'lineas': [],
            'historial': [],
          },
          'acciones': [
            {
              'clave': 'solicitar_devolucion',
              'label': 'Solicitar devolución',
              'icono': '↩️',
              'color': '#c2410c',
              'tipo': 'pantalla',
              'url': 'https://sistema.grupohmvenezuela.com/return-requests/create?transaction_id=901',
              'titulo': 'Devolución de la factura 136107',
            },
          ],
          'puede_ver': true,
        });
      }));

      await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
      await tester.pumpAndSettle();

      // 1. Tocar la franja ámbar abre ProcesoDevolucionPantalla nativo.
      await tocar(tester, find.byKey(const ValueKey('franja_devolucion_pedido')));
      expect(find.text('Verificar la mercancía · #113'), findsOneWidget);
      expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/proceso/devoluciones/113')), isTrue);

      await tester.pageBack();
      await tester.pumpAndSettle();

      // 2. Tocar «Solicitar devolución» abre DetalleFacturaDevolucionPantalla nativo en vez de «se hace en el sistema web».
      await tocar(tester, find.text('↩️ Solicitar devolución'));
      expect(find.textContaining('se hace en el sistema web'), findsNothing);
      expect(pedidas.any((r) => r.url.path.endsWith('/devolucion-factura/factura/901')), isTrue);
    });
  });

  group('Poner en ruta un POP', () {
    testWidgets('no se elige chofer y, sin ubicación guardada, sale con la de Google Maps', (tester) async {
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido en ruta.'});
        }
        return respuestaJson({
          'success': true,
          'id': 77,
          'status': 'verificado',
          'resumen': {'subtotal': 0, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 0, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': 12},
          'lineas': [],
          'historial': [],
          'fotos': {},
          'acciones': ['ruta'],
          'choferes': [
            {'id': 4, 'nombre': 'Luis Chofer', 'chofer': true},
          ],
          'direccion': null,
          'entrega': {
            'guardada': null,
            'mapa': null,
            'buscar': 'https://www.google.com/maps/search/?api=1&query=Ferreter%C3%ADa',
            'visita': 'https://www.google.com/maps?q=9.75,-63.18',
          },
          'pop_vendedor': 'Ana Pérez',
        });
      }));
      // Empujada, como desde la lista: al ponerla en ruta, la pantalla se cierra.
      await tester.pumpWidget(lanzador((c) => Navigator.of(c).push(MaterialPageRoute<bool>(
            builder: (_) => PasoPedidoPantalla(api: api, paso: PasoPedido.ruta, pedidoId: 77, folio: 'PED-0077'),
          ))));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Entregar al vendedor · PED-0077'), findsOneWidget);
      expect(find.byType(DropdownButton<int>), findsNothing, reason: 'un POP no lleva chofer');
      expect(find.textContaining('se le entrega a Ana Pérez'), findsOneWidget);

      await tester.tap(find.text('🎁 Entregar al vendedor'));
      await tester.pump();
      expect(find.text('Falta la ubicación de entrega: pega el enlace de Google Maps de donde recibe el cliente.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tocar(tester, find.text('Es donde se le visita'));
      await tester.tap(find.text('🎁 Entregar al vendedor'));
      await tester.pumpAndSettle();
      expect(enviados.single.url.path, endsWith('/sales-order/77/advance-status'));
      expect(enviados.single.bodyFields['delivery_person'], '', reason: 'el servidor lo pone a nombre del vendedor');
      expect(enviados.single.bodyFields['shipping_address'], 'https://www.google.com/maps?q=9.75,-63.18');
      expect(find.text('abrir'), findsOneWidget, reason: 'hecho, se cierra');
    });
  });
}

/// Un botón «abrir» que empuja la pantalla, como la lista o el ⊞ del chat.
Widget lanzador(Future<void> Function(BuildContext context) abrir) => MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => abrir(context), child: const Text('abrir'))))),
    );

/// Escribe en el campo de esa etiqueta, bajando la lista hasta él (los de abajo no se construyen hasta verse).
Future<void> escribir(WidgetTester tester, String etiqueta, String texto) async {
  final f = find.widgetWithText(TextField, etiqueta);
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.enterText(f, texto);
  await tester.pump();
}

TextEditingController controlador(WidgetTester tester, String etiqueta) => tester.widget<TextField>(find.widgetWithText(TextField, etiqueta)).controller!;

/// Toca algo que puede quedar tapado por el pie fijo.
Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}
