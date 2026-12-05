import 'dart:convert';
import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/devolucion_factura.dart';
import 'package:chat_ghm/pantallas/rostro_autoriza.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('devolucion_factura esta registrada en herramientas nativas y de grupo', () {
    expect(herramientasNativas.contains('devolucion_factura'), isTrue);
    expect(nombreDeHerramienta('devolucion_factura'), '↩️ Devolución de factura');
  });

  testWidgets('DevolucionFacturaPantalla lista, filtra y abre en proceso', (tester) async {
    final queriesVistas = <Map<String, String>>[];
    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/devolucion-factura/facturas')) {
          queriesVistas.add(req.url.queryParameters);
          final filtrar = req.url.queryParameters['buscar'] == '987';
          return http.Response(
            jsonEncode({
              'success': true,
              'facturas': [
                {
                  'id': 987,
                  'folio': 'FAC-00987',
                  'fecha': '26/11/2026 02:15 PM',
                  'tienda': 'BICENTENARIO MOTORS',
                  'cliente': 'Carlos Perez',
                  'cliente_doc': 'V-18222333',
                  'cajero': 'ANA NAAR',
                  'total': 125.50,
                  'estado_pago': 'paid',
                  'estado_pago_label': 'Pagada',
                  'vencida': false,
                  'disponible_total': 3,
                  'devolvible': true,
                  'items_preview': [
                    {'nombre': 'Aceite 20W50 Mineral', 'imagen': '', 'cantidad': 2, 'disponible': 2},
                  ],
                },
                if (!filtrar)
                  {
                    'id': 986,
                    'folio': 'FAC-00986',
                    'fecha': '25/11/2026 11:00 AM',
                    'tienda': 'BICENTENARIO MOTORS',
                    'cliente': 'Maria Gomez',
                    'cliente_doc': 'V-15000111',
                    'cajero': 'ANA NAAR',
                    'total': 40.00,
                    'estado_pago': 'paid',
                    'estado_pago_label': 'Pagada',
                    'vencida': false,
                    'disponible_total': 1,
                    'devolvible': true,
                    'items_preview': [],
                  },
              ],
              'permisos': {'puede_solicitar': true, 'puede_parcial': true, 'puede_verificar': true, 've_proceso': true},
              'proceso_conteos': {'verificar': 2, 'aprobar': 1, 'procesar': 0, 'hechas': 4},
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'success': true, 'devoluciones': [], 'conteos': {'verificar': 2}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: DevolucionFacturaPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('FAC-00987'), findsOneWidget);
    expect(find.text('FAC-00986'), findsOneWidget);
    expect(find.text('En proceso (3)'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '987');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(queriesVistas.last['buscar'], '987');
    expect(find.text('FAC-00987'), findsOneWidget);
    expect(find.text('FAC-00986'), findsNothing);
  });

  testWidgets('DetalleFacturaDevolucionPantalla exige Face ID y envia la solicitud verificada en tienda', (tester) async {
    Map<String, String>? enviado;
    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/devolucion-factura/factura/987')) {
          return http.Response(
            jsonEncode({
              'success': 1,
              'factura': {
                'transaction_id': 987,
                'folio': 'FAC-00987',
                'fecha': '26/11/2026 02:15 PM',
                'tienda': 'BICENTENARIO MOTORS',
                'cliente': 'Carlos Perez',
                'cliente_doc': 'V-18222333',
                'cliente_tel': '0414-5550199',
                'cliente_dir': 'Av. Bolívar Local 4',
                'cliente_total_gastado': 485.25,
                'cliente_compras_count': 6,
                'cajero': 'ANA NAAR',
                'estado_label': 'Pagada',
                'total': 50.0,
              },
              'lineas': [
                {
                  'sell_line_id': 501,
                  'producto': 'Aceite 20W50 Mineral',
                  'sku': 'ACE-2050',
                  'imagen': '',
                  'vendido': 2,
                  'devuelto': 0,
                  'disponible': 2,
                  'precio': 25.0,
                  'subtotal': 50.0,
                },
              ],
              'tipo_sugerido': 'contado',
              'vencida': false,
              'cliente_es_generico': false,
              'puede_parcial': true,
              'puede_solicitar': true,
              'puede_verificar_aqui': true,
              'rostro_obligatorio': true,
              'max_fotos': 5,
              'solicitudes': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/devolucion-factura/solicitar')) {
          enviado = Map<String, String>.from(req.bodyFields);
          return http.Response(
            jsonEncode({
              'success': 1,
              'devolucion_id': 321,
              'msg': 'Devolución #321 registrada y verificada con Face ID. Pasó a Coordinación.',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    String? resultado;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultado = await abrirDevolucionFactura(
                    context,
                    api: api,
                    facturaInicialId: 987,
                    identificar: (_, __) async => QuienAutoriza(
                      token: 'tok-face-987',
                      nombre: 'Ana Store',
                      cargo: 'Encargada',
                      foto: Uint8List(0),
                    ),
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Total gastado:'), findsOneWidget);
    expect(find.text('Aceite 20W50 Mineral'), findsOneWidget);

    // Intenta enviar sin motivo ni Face ID → no dispara el POST todavía.
    await tester.tap(find.byKey(const ValueKey('enviar_devolucion')));
    await tester.pumpAndSettle();
    expect(enviado, isNull);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    // Llena motivo e intenta enviar sin Face ID → tampoco dispara el POST.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('motivo_input')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('motivo_input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('motivo_input')), 'Envase abollado');
    await tester.tap(find.byKey(const ValueKey('enviar_devolucion')));
    await tester.pumpAndSettle();
    expect(enviado, isNull);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    // Toma Face ID y luego envía.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('rostro_factura')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('rostro_factura')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rostro_factura')));
    await tester.pumpAndSettle();
    expect(find.text('Ana Store'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('enviar_devolucion')));
    await tester.pumpAndSettle();

    expect(enviado, isNotNull);
    expect(enviado!['transaction_id'], '987');
    expect(enviado!['reason'], 'Envase abollado');
    expect(enviado!['verificar_en_acto'], '1');
    expect(enviado!['autoriza_token'], 'tok-face-987');
    expect(jsonDecode(enviado!['lines_json']!), {'501': 2});
    expect(resultado, contains('Devolución #321'));
  });

  testWidgets('DetalleFacturaDevolucionPantalla permite reembolso por Administracion con datos bancarios sin Face ID', (tester) async {
    Map<String, String>? enviado;
    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/devolucion-factura/factura/654')) {
          return http.Response(
            jsonEncode({
              'success': 1,
              'factura': {
                'transaction_id': 654,
                'folio': 'FAC-00654',
                'fecha': '26/11/2026 03:00 PM',
                'tienda': 'CARVAJAL',
                'cliente': 'Luis Mendoza',
                'cliente_doc': 'V-19111222',
                'cliente_total_gastado': 150.0,
                'cliente_compras_count': 2,
                'estado_label': 'Pagada',
                'total': 40.0,
              },
              'lineas': [
                {
                  'sell_line_id': 601,
                  'producto': 'Filtro de aceite PH2870A',
                  'sku': 'FIL-2870',
                  'imagen': '',
                  'vendido': 2,
                  'devuelto': 0,
                  'disponible': 2,
                  'precio': 20.0,
                  'subtotal': 40.0,
                },
              ],
              'tipo_sugerido': 'contado',
              'vencida': false,
              'cliente_es_generico': false,
              'puede_parcial': false,
              'puede_solicitar': true,
              'puede_reembolso': true,
              'puede_verificar_aqui': true,
              'rostro_obligatorio': true,
              'metodos_permitidos': {'transferencia': 'Transferencia bancaria / Pago Móvil'},
              'metodos_tienda': ['efectivo'],
              'metodos_en_usd': ['efectivo_usd', 'binance'],
              'bancos_beneficiario': ['Banesco', 'Venezuela', 'Mercantil'],
              'topes': {'transferencia': null, 'efectivo_usd': 0, 'efectivo': 0, 'binance': 0, '_fisico': 0},
              'pendiente': 0,
              'fraccion_pagada': 1.0,
              'tasa_dia': 50.0,
              'max_fotos': 5,
              'max_fotos_factura': 3,
              'solicitudes': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/devolucion-factura/solicitar')) {
          enviado = Map<String, String>.from(req.bodyFields);
          return http.Response(
            jsonEncode({
              'success': 1,
              'devolucion_id': 401,
              'msg': 'Reembolso #401 enviado a Administración.',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    String? resultado;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultado = await abrirDevolucionFactura(context, api: api, facturaInicialId: 654);
                },
                child: const Text('AbrirReembolso'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('AbrirReembolso'));
    await tester.pumpAndSettle();

    // Selecciona Reembolso de dinero -> desaparece Face ID y aparecen modalidades.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('opt_reembolso')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('opt_reembolso')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('opt_reembolso')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('rostro_factura')), findsNothing);
    expect(find.textContaining('no tuvo pagos en efectivo físico'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('mod_administracion')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('mod_administracion')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mod_administracion')));
    await tester.pumpAndSettle();

    // Selecciona banco Banesco y llena cuenta, cédula, titular y motivo.
    await tester.scrollUntilVisible(find.text('Banco *'), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Banco *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Banco *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Banesco').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(TextField, 'Teléfono Pago Móvil *'));
    await tester.enterText(find.widgetWithText(TextField, 'Teléfono Pago Móvil *'), '04141234567');
    await tester.ensureVisible(find.widgetWithText(TextField, 'Cédula / RIF *'));
    await tester.enterText(find.widgetWithText(TextField, 'Cédula / RIF *'), 'V-19111222');
    await tester.ensureVisible(find.widgetWithText(TextField, 'Titular de la cuenta *'));
    await tester.enterText(find.widgetWithText(TextField, 'Titular de la cuenta *'), 'Luis Mendoza');

    await tester.scrollUntilVisible(find.byKey(const ValueKey('motivo_input')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('motivo_input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('motivo_input')), 'No aplicaba al modelo');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enviar_devolucion')));
    await tester.pumpAndSettle();

    expect(enviado, isNotNull);
    expect(enviado!['maneja_anticipo'], '0');
    expect(enviado!['tipo'], 'reembolso');
    expect(enviado!['modalidad_reembolso'], 'administracion');
    expect(enviado!.containsKey('autoriza_token'), isFalse);
    final rep = jsonDecode(enviado!['reparto_json']!) as List;
    expect(rep.length, 1);
    expect(rep.first['metodo'], 'transferencia');
    expect(rep.first['monto'], 40);
    expect(rep.first['benef']['banco'], 'Banesco');
    expect(resultado, contains('Reembolso #401'));
  });

  testWidgets('DetalleFacturaDevolucionPantalla permite Devolucion por mala facturacion incluso en cliente generico sin reembolso', (tester) async {
    Map<String, String>? enviado;
    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/devolucion-factura/factura/777')) {
          return http.Response(
            jsonEncode({
              'success': 1,
              'factura': {
                'transaction_id': 777,
                'folio': 'FAC-00777',
                'fecha': '05/12/2026 01:10 PM',
                'tienda': 'TIENDA CENTRO',
                'cliente': 'CLIENTE CONTADO',
                'estado_label': 'Pagada',
                'total': 30.0,
              },
              'lineas': [
                {
                  'sell_line_id': 701,
                  'producto': 'Bujía Iridium',
                  'sku': 'BUJ-01',
                  'imagen': '',
                  'vendido': 1,
                  'devuelto': 0,
                  'disponible': 1,
                  'precio': 30.0,
                  'subtotal': 30.0,
                },
              ],
              'tipo_sugerido': 'contado',
              'vencida': false,
              'cliente_es_generico': true,
              'puede_parcial': false,
              'puede_solicitar': true,
              'puede_reembolso': false,
              'puede_verificar_aqui': false,
              'rostro_obligatorio': false,
              'pendiente': 0,
              'fraccion_pagada': 1.0,
              'tasa_dia': 50.0,
              'max_fotos': 5,
              'max_fotos_factura': 3,
              'solicitudes': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/devolucion-factura/solicitar')) {
          enviado = Map<String, String>.from(req.bodyFields);
          return http.Response(
            jsonEncode({
              'success': 1,
              'devolucion_id': 512,
              'msg': 'Devolución por mala facturación #512 registrada.',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    String? resultado;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  resultado = await abrirDevolucionFactura(context, api: api, facturaInicialId: 777);
                },
                child: const Text('AbrirMalaFactura'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('AbrirMalaFactura'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('no solicita datos bancarios ni genera saldo a favor'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('opt_mala_factura')), findsOneWidget);
    expect(find.textContaining('no solicita datos bancarios ni genera saldo a favor'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('motivo_input')), 120, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const ValueKey('motivo_input')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('motivo_input')), 'Factura emitida doble por error');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('enviar_devolucion')));
    await tester.pumpAndSettle();

    expect(enviado, isNotNull);
    expect(enviado!['maneja_anticipo'], 'mala_factura');
    expect(enviado!['mala_facturacion'], '1');
    expect(enviado!['tipo'], 'contado');
    expect(resultado, contains('Devolución por mala facturación #512'));
  });

  testWidgets('devolucion por mala facturacion en tienda (es_de_tienda) muestra verificacion propia sin Predespacho',
      (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/devolucion-factura/factura/778')) {
          return http.Response(
            jsonEncode({
              'success': 1,
              'es_de_tienda': true,
              'factura': {
                'transaction_id': 778,
                'folio': 'FAC-00778',
                'fecha': '05/12/2026 02:15 PM',
                'tienda': 'TIENDA VALENCIA',
                'cliente': 'CLIENTE CONTADO',
                'estado_label': 'Pagada',
                'total': 45.0,
              },
              'lineas': [
                {
                  'sell_line_id': 702,
                  'producto': 'Filtro de Aceite',
                  'sku': 'FIL-02',
                  'imagen': '',
                  'vendido': 1,
                  'devuelto': 0,
                  'disponible': 1,
                  'precio': 45.0,
                  'subtotal': 45.0,
                },
              ],
              'tipo_sugerido': 'contado',
              'vencida': false,
              'cliente_es_generico': true,
              'puede_parcial': false,
              'puede_solicitar': true,
              'puede_reembolso': false,
              'puede_verificar_aqui': false,
              'rostro_obligatorio': false,
              'pendiente': 0,
              'fraccion_pagada': 1.0,
              'tasa_dia': 50.0,
              'max_fotos': 5,
              'max_fotos_factura': 3,
              'solicitudes': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  abrirDevolucionFactura(context, api: api, facturaInicialId: 778);
                },
                child: const Text('AbrirMalaFacturaTienda'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('AbrirMalaFacturaTienda'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('verifica la propia tienda con rostro (no pasa por Predespacho)'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('opt_mala_factura')), findsOneWidget);
    expect(find.textContaining('verifica la propia tienda con rostro (no pasa por Predespacho)'), findsOneWidget);
  });
}
