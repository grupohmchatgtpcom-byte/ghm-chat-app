import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('POS nativo muestra ficha completa del cliente y permite editar datos faltantes', (tester) async {
    Map<String, dynamic>? payloadEnviado;

    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/pos/inicio')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'tipo': 'venta',
              'nombre': 'Vender',
              'ubicaciones': [
                {'id': 3, 'nombre': 'CARVAJAL'}
              ],
              'ubicacion': 3,
              'cambia_ubicacion': false,
              'puede_crear_cliente': true,
              'puede_editar_cliente': true,
              'caja': {'abierta': true, 'ubicacion': 3, 'desde': '26/11/2026 08:00 am'},
              'cliente_generico': {'id': 1, 'text': 'Cliente Genérico', 'generico': true, 'is_default': 1},
              'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa', 'modalidades': [], 'modalidades_credito': []},
              'promociones': false,
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/pos/productos')) {
          return http.Response(
            jsonEncode({'success': true, 'productos': [], 'hay_mas': false}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/pos/clientes')) {
          return http.Response(
            jsonEncode({
              'lista': [
                {
                  'id': 16182,
                  'text': 'JACINTO MARQUEZ (CL-16182)',
                  'customer_name': 'JACINTO MARQUEZ',
                  'first_name': 'Jacinto',
                  'last_name': 'Marquez',
                  'codigo_cliente': 'CL-16182',
                  'tax_number': 'V-14555666',
                  'mobile': '',
                  'address_line_1': 'Sector El Amparo',
                  'balance': 128.42,
                  'is_default': 0,
                }
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/pos/clientes/16182/actualizar-datos') && req.method == 'POST') {
          payloadEnviado = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'success': true,
              'msg': 'Datos del cliente actualizados.',
              'cliente': {
                'id': 16182,
                'text': 'JACINTO MARQUEZ (CL-16182)',
                'customer_name': 'Jacinto Marquez',
                'first_name': 'Jacinto',
                'last_name': 'Marquez',
                'codigo_cliente': 'CL-16182',
                'tax_number': 'V14555666',
                'mobile': '04145551234',
                'address_line_1': 'Sector El Amparo, Carvajal',
                'balance': 128.42,
                'is_default': 0,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(api: api, tipo: 'venta')));
    await tester.pumpAndSettle();

    // Arranca con genérico → toca para elegir a Jacinto Marquez.
    await tester.tap(find.text('Cliente Genérico'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('JACINTO MARQUEZ (CL-16182)'));
    await tester.pumpAndSettle();

    // La ficha muestra código, cédula, dirección, saldo a favor y alerta Faltan datos (sin teléfono).
    expect(find.text('CL-16182'), findsOneWidget);
    expect(find.text('V-14555666'), findsOneWidget);
    expect(find.text('Sin teléfono'), findsOneWidget);
    expect(find.text('Faltan datos'), findsOneWidget);
    expect(find.textContaining('Saldo a favor:'), findsOneWidget);

    // Abre Editar datos y guarda el teléfono.
    await tester.tap(find.byKey(const ValueKey('pos_editar_cliente')));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Teléfono *'), '04145551234');
    await tester.enterText(find.widgetWithText(TextField, 'Dirección fiscal *'), 'Sector El Amparo, Carvajal');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pos_guardar_cliente')));
    await tester.pumpAndSettle();

    expect(payloadEnviado, isNotNull);
    expect(payloadEnviado!['mobile'], '04145551234');
    expect(find.text('04145551234'), findsOneWidget);
    expect(find.text('Faltan datos'), findsNothing);
  });
}
