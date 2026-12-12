import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/ficha_cotizacion.dart';
import 'package:chat_ghm/pantallas/proceso_cotizacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EstadoMockCotizacion {
  int getCotizacionCalls = 0;
  int getProcesoCalls = 0;
  Map<String, String>? ultimaQueryInicio;
  Map<String, dynamic>? ultimoPayloadGuardar;
  bool editada = false;

  Api crearApi() {
    final cliente = MockClient((req) async {
      final path = req.url.path;
      if (path.endsWith('/ajax/cotizacion')) {
        getCotizacionCalls++;
        return http.Response(
          jsonEncode({
            'ok': true,
            'mensaje_id': 77,
            'conversacion_id': 5,
            'enlace': 'https://test.local/quote/abc123',
            'whatsapp': '584141234567',
            'puede_pasar': true,
            'puede_editar': true,
            'cotizacion': {
              'id': 900,
              'cotizacion_id': 900,
              'folio': 'COT-0090',
              'estado': 'cotizacion',
              'estado_label': 'Pendiente',
              'vigente': true,
              'cliente': 'DISTRIBUIDORA PRUEBA',
              'vendedor': 'Fabiola',
              'ubicacion': 'GHM OIL GTO',
              'fecha': '12/12/2026',
              'total': editada ? 240.0 : 120.0,
              'subtotal': editada ? 240.0 : 120.0,
              'lineas': [
                {
                  'producto': 'ACEITE 15W40 VOLTEX',
                  'cantidad': editada ? 2 : 1,
                  'unidad': 'ud',
                  'precio': 120.0,
                  'subtotal': editada ? 240.0 : 120.0,
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/mi-panel/proceso/900')) {
        getProcesoCalls++;
        return http.Response(
          jsonEncode({
            'ok': true,
            'id': 900,
            'clase': 'cotizacion',
            'status': 'cotizacion',
            'vigente': true,
            'folio': 'COT-0090',
            'cliente': 'DISTRIBUIDORA PRUEBA',
            'vendedor': 'Fabiola',
            'tienda': 'GHM OIL GTO',
            'fecha_completa': '12/12/2026 10:00 AM',
            'enlace': 'https://test.local/quote/abc123',
            'whatsapp': '584141234567',
            'puede_pasar': true,
            'puede_editar': true,
            'resumen': {
              'subtotal': editada ? 240.0 : 120.0,
              'descuento': 0,
              'impuesto': 0,
              'envio': 0,
              'total': editada ? 240.0 : 120.0,
            },
            'lineas': [
              {
                'producto': 'ACEITE 15W40 VOLTEX',
                'cantidad': editada ? 2 : 1,
                'unidad': 'ud',
                'precio': 120.0,
                'subtotal': editada ? 240.0 : 120.0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/pos/inicio')) {
        ultimaQueryInicio = Map<String, String>.from(req.url.queryParameters);
        return http.Response(
          jsonEncode({
            'success': true,
            'tipo': 'cotizacion',
            'nombre': 'Editar COT-0090',
            'ubicaciones': [
              {'id': 2, 'nombre': 'GHM OIL GTO'},
            ],
            'ubicacion': 2,
            'cambia_ubicacion': false,
            'promociones': false,
            'negociacion': {
              'visible': true,
              'condicion': 'contado',
              'moneda': 'divisa',
              'modalidades': [],
              'modalidades_credito': [],
            },
            'puede_descuento': false,
            'puede_dias': false,
            'cotizacion': {
              'id': 900,
              'folio': 'COT-0090',
              'location_id': 2,
              'cliente': {'id': 45, 'text': 'DISTRIBUIDORA PRUEBA'},
              'condicion': 'contado',
              'moneda': 'divisa',
              'modalidad': '',
              'dias': 0,
              'descuento_pct': 0,
              'tax_rate_id': null,
              'nota': 'Entregar temprano',
              'lineas': [
                {
                  'variation_id': 501,
                  'producto': {
                    'variation_id': 501,
                    'product_id': 301,
                    'nombre': 'ACEITE 15W40 VOLTEX',
                    'sku': 'AC-1540',
                    'tipo': 'single',
                    'combo': false,
                  },
                  'cantidad': 1,
                  'sub_unit_id': null,
                  'price_type': null,
                  'descuento_tipo': null,
                  'descuento': 0,
                  'precio': 120.0,
                  'negociacion_moneda': 'divisa',
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/pos/productos')) {
        return http.Response(
          jsonEncode({'success': true, 'lista': [], 'hay_mas': false}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/pos/carrito')) {
        return http.Response(
          jsonEncode({
            'success': true,
            'subtotal': 240.0,
            'total': 240.0,
            'condicion': 'contado',
            'moneda': 'divisa',
            'dias': 0,
            'descuentos': {'modo': 'ninguno', 'modos': []},
            'descuento': {'pct': 0, 'monto': 0},
            'lineas': [
              {
                'variation_id': 501,
                'cantidad': 2,
                'precio': 120.0,
                'total': 240.0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/pos/guardar')) {
        ultimoPayloadGuardar = jsonDecode(req.body) as Map<String, dynamic>;
        editada = true;
        return http.Response(
          jsonEncode({
            'success': true,
            'msg': 'Cotización actualizada con éxito.',
            'chat_cotizacion': {'id': 900, 'folio': 'COT-0090'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    return Api(cliente: cliente);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('FichaCotizacionPantalla muestra Editar cotización, abre POS en modo edición y refresca al guardar', (tester) async {
    final mock = _EstadoMockCotizacion();
    final api = mock.crearApi();

    await tester.pumpWidget(
      MaterialApp(
        home: FichaCotizacionPantalla(api: api, mensajeId: 77, conv: 5),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('COT-0090'), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_cot_editar')), findsOneWidget);
    expect(find.textContaining('120,00'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ficha_cot_editar')));
    await tester.pumpAndSettle(const Duration(milliseconds: 600));

    expect(mock.ultimaQueryInicio, {'tipo': 'cotizacion', 'editar_cotizacion': '900'});
    expect(find.text('✏️ Editando COT-0090'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsOneWidget);

    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    expect(mock.ultimoPayloadGuardar?['editar_cotizacion'], 900);
    expect(mock.ultimoPayloadGuardar?['tipo'], 'cotizacion');
    expect(mock.getCotizacionCalls, greaterThanOrEqualTo(2));
    expect(find.textContaining('240,00'), findsWidgets);
  });

  testWidgets('ProcesoCotizacionDetallePantalla muestra Editar cotización cuando puede_editar es true', (tester) async {
    final mock = _EstadoMockCotizacion();
    final api = mock.crearApi();

    await tester.pumpWidget(
      MaterialApp(
        home: ProcesoCotizacionDetallePantalla(api: api, cotizacionId: 900, folio: 'COT-0090', conv: 5),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('detalle_cot_editar_900')), findsOneWidget);
    expect(find.text('✏️ Editar cotización'), findsOneWidget);
  });
}
