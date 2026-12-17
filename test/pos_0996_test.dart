import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/pos_estado.dart';
import 'package:chat_ghm/pantallas/pos_cobro.dart';
import 'package:chat_ghm/pantallas/pos_solicitud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  void pantallaAlta(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('POS 0.9.96: selector de 5 filtros de productos, etiqueta no en ubicación y agregar en cotización', (tester) async {
    pantallaAlta(tester);
    final queriesProductos = <Map<String, String>>[];
    final carritos = <Map<String, dynamic>>[];

    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/pos/inicio')) {
        return respuestaJson({
          'success': true,
          'tipo': 'cotizacion',
          'nombre': 'Cotización',
          'ubicaciones': [
            {'id': 3, 'nombre': 'TECNOGHM'},
          ],
          'ubicacion': 3,
          'puede_cotizar_sin_existencia': true,
          'filtros': {'categorias': [], 'marcas': [], 'referencias': []},
          'filtros_productos': [
            {'id': 'todos', 'nombre': 'Todos los productos'},
            {'id': 'sin_stock', 'nombre': 'Sin stock'},
            {'id': 'sin_precios', 'nombre': 'Sin precios'},
            {'id': 'sin_stock_sin_precios', 'nombre': 'Sin stock y sin precios'},
            {'id': 'no_en_ubicacion', 'nombre': 'No en esta ubicación'},
          ],
          'promociones': false,
          'negociacion': {'visible': true, 'condicion': 'contado', 'moneda': 'divisa', 'modalidades': [], 'modalidades_credito': []},
        });
      }
      if (p.endsWith('/pos/productos')) {
        queriesProductos.add(Map<String, String>.from(r.url.queryParameters));
        final filtro = r.url.queryParameters['filtro_productos'] ?? 'todos';
        return respuestaJson({
          'success': true,
          'pagina': 1,
          'hay_mas': false,
          'productos': [
            if (filtro == 'todos' || filtro == 'no_en_ubicacion')
              {
                'variation_id': 901,
                'product_id': 91,
                'nombre': 'Filtro Aceite Fuera',
                'sku': 'FIL-901',
                'tipo': 'single',
                'maneja_stock': true,
                'stock': 0,
                'stock_texto': '0 und',
                'precios': [
                  {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 12.0},
                ],
                'en_ubicacion': false,
                'solo_cotizar': true,
              },
            if (filtro == 'todos' || filtro == 'sin_stock')
              {
                'variation_id': 902,
                'product_id': 92,
                'nombre': 'Bujía Sin Stock',
                'sku': 'BUJ-902',
                'tipo': 'single',
                'maneja_stock': true,
                'stock': 0,
                'stock_texto': '0 und',
                'precios': [
                  {'tipo': 'pd1', 'nombre': 'TIENDAS', 'monto': 5.0},
                ],
                'en_ubicacion': true,
                'solo_cotizar': true,
              },
          ],
        });
      }
      if (p.endsWith('/pos/carrito')) {
        carritos.add(jsonDecode(r.body) as Map<String, dynamic>);
        return respuestaJson({
          'success': true,
          'lineas': [
            {'variation_id': 901, 'cantidad': 1, 'precio': 12.0, 'precio_lista': 12.0, 'total': 12.0, 'tipo_precio': 'pd1', 'solo_cotizar': true, 'opciones': [], 'empaques': []},
          ],
          'errores': [],
          'avisos_stock': [],
          'descuento': {'puede': false, 'pedido': 0, 'pct': 0, 'tope': 0, 'monto': 0},
          'descuentos': {'visible': false, 'modos': [], 'modo': 'ninguno'},
          'subtotal': 12.0,
          'total': 12.0,
          'dias': 0,
        });
      }
      return respuestaJson({'success': true});
    }));

    await tester.pumpWidget(MaterialApp(home: PosSolicitudPantalla(tipo: 'cotizacion', api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Filtro Aceite Fuera'), findsOneWidget);
    expect(find.text('No en tu ubicación'), findsOneWidget);
    expect(find.text('Solo cotización'), findsNWidgets(2));

    // Abrir selector de 5 opciones y elegir "No en esta ubicación"
    await tester.tap(find.byKey(const ValueKey('pos_filtro_productos')));
    await tester.pumpAndSettle();
    expect(find.text('Sin stock y sin precios'), findsOneWidget);
    expect(find.text('No en esta ubicación'), findsOneWidget);

    await tester.tap(find.text('No en esta ubicación'));
    await tester.pumpAndSettle();

    expect(queriesProductos.last['filtro_productos'], 'no_en_ubicacion');
    expect(queriesProductos.last['cotizar_sin_existencia'], '1');
    expect(find.text('Filtro Aceite Fuera'), findsOneWidget);
    expect(find.text('Bujía Sin Stock'), findsNothing);

    // Agregar el producto sin ubicación en cotización sí funciona y lo envía al carrito
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(find.text('1 producto · 1 uds'), findsOneWidget);
    expect((carritos.last['lineas'] as List).first['variation_id'], 901);
  });

  testWidgets('POS 0.9.96: Banesco API unificado, Bancamiga El Rey y descuento por ubicación en cobro', (tester) async {
    pantallaAlta(tester);
    final bodiesCarrito = <Map<String, dynamic>>[];

    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/pos/carrito')) {
        final b = jsonDecode(r.body) as Map<String, dynamic>;
        bodiesCarrito.add(b);
        final descAplicado = b['descuento_ubicacion_aplicado'] == true;
        final total = descAplicado ? 95.0 : 100.0;
        const tasa = 50.0;
        final pagosIn = (b['pagos'] as List? ?? const []);
        final filas = <Map<String, dynamic>>[];
        var pagado = 0.0;
        for (var i = 0; i < pagosIn.length; i++) {
          final m = pagosIn[i] as Map<String, dynamic>;
          final metodo = m['metodo'] as String;
          final enBs = metodo.startsWith('custom_pay_');
          final monto = (m['monto'] as num).toDouble();
          final usdVal = enBs ? ((monto / tasa) * 100).round() / 100 : monto;
          if (monto > 0) {
            pagado += usdVal;
            filas.add({'indice': i, 'metodo': metodo, 'monto': monto, 'usd': usdVal, 'tasa': enBs ? tasa : null});
          }
        }
        return respuestaJson({
          'success': true,
          'lineas': [
            {'variation_id': 700, 'cantidad': 1, 'precio': 100.0, 'precio_lista': 100.0, 'total': 100.0, 'tipo_precio': 'pd1', 'opciones': [], 'empaques': []},
          ],
          'errores': [],
          'avisos_stock': [],
          'descuento': {'puede': true, 'pedido': descAplicado ? 5 : 0, 'pct': descAplicado ? 5 : 0, 'tope': 5, 'monto': descAplicado ? 5.0 : 0.0},
          'descuento_ubicacion': {
            'disponible': true,
            'aplicado': descAplicado,
            'modo': 'metodo_pago',
            'pct': 5.0,
            'motivo': null,
          },
          'subtotal': 100.0,
          'total': total,
          'dias': 0,
          'cobro': {
            'tasa': tasa,
            'tasas': {'bcv': tasa, 'usdt': 60.0},
            'mezcla': false,
            'tipo_moneda': 'BCV',
            'total': total,
            'total_bs': total * tasa,
            'pagos': filas,
            'pagado': pagado,
            'faltante': (total - pagado).clamp(0, 999999),
            'sobrante': (pagado - total).clamp(0, 999999),
            'estado': (total - pagado).abs() <= 0.05 ? 'exacto' : (pagado < total ? 'falta' : 'sobra'),
            'bloqueos': [],
            'avisos': [],
            'descuento_ubicacion': {
              'disponible': true,
              'aplicado': descAplicado,
              'modo': 'metodo_pago',
              'pct': 5.0,
              'motivo': null,
            },
            'metodos': [
              {
                'clave': 'custom_pay_11',
                'nombre': 'Banesco API (Transferencia)',
                'en_bs': true,
                'campo': 'transaction_no_11',
                'campo_nombre': 'Referencia del banco',
                'referencia_obligatoria': true,
                'pide_punto': false,
                'banco_api': 'banesco',
                'banco_tipo': 'transferencia',
                'bancos_origen': {'0102': 'BANCO DE VENEZUELA'},
              },
              {
                'clave': 'custom_pay_12',
                'nombre': 'Banesco API (Pago Móvil)',
                'en_bs': true,
                'campo': 'transaction_no_12',
                'campo_nombre': 'Referencia del banco',
                'referencia_obligatoria': true,
                'pide_punto': false,
                'banco_api': 'banesco',
                'banco_tipo': 'pm',
                'bancos_origen': {'0102': 'BANCO DE VENEZUELA'},
              },
              {
                'clave': 'custom_pay_10',
                'nombre': 'Pago Móvil Bancamiga',
                'en_bs': true,
                'campo': 'transaction_no_10',
                'campo_nombre': 'Referencia del banco',
                'referencia_obligatoria': true,
                'pide_punto': false,
                'banco_api': 'bancamiga',
                'banco_tipo': 'pm',
                'min_digitos': 10,
                'bancos_origen': {'0172': 'BANCAMIGA'},
              },
              {
                'clave': 'custom_pay_13',
                'nombre': 'Transferencia Bancamiga API',
                'en_bs': true,
                'campo': 'transaction_no_13',
                'campo_nombre': 'Referencia del banco',
                'referencia_obligatoria': true,
                'pide_punto': false,
                'banco_api': 'bancamiga',
                'banco_tipo': 'transferencia',
                'min_digitos': 10,
              },
            ],
            'puntos': [],
            'puede': {'credito': false, 'remanente': false, 'anticipo': false, 'ver_bs': true},
          },
        });
      }
      return respuestaJson({'success': true});
    }));

    final estado = PosEstado(api: api, tipo: 'venta', espera: Duration.zero);
    estado.inicio = {
      'tipo': 'venta',
      'ubicacion': 3,
      'ubicaciones': [
        {'id': 3, 'nombre': 'TECNOGHM'},
      ],
      'caja': {'abierta': true, 'ubicacion': 3},
    };
    estado.ubicacion = 3;
    estado.lineas.add(LineaPos(ProductoPos.desde({'variation_id': 700, 'nombre': 'Producto 1', 'sku': 'P1'}), 1));
    await estado.recalcular();

    await tester.pumpWidget(MaterialApp(home: PosCobroPantalla(estado: estado, color: const Color(0xFF1E3A8A))));
    await tester.pumpAndSettle();

    // Arranca con custom_pay_11 (Banesco Transferencia) y muestra switch Transferencia / Pago Móvil + ID cliente emisor
    expect(find.byKey(const ValueKey('cobro_switch_banesco')), findsOneWidget);
    expect(find.byKey(const ValueKey('cobro_banesco_cliente_num')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('cobro_banesco_cliente_num')), '12345678');
    final switchDesc = find.byKey(const ValueKey('cobro_switch_desc_ubicacion'));
    await tester.ensureVisible(switchDesc);
    await tester.pumpAndSettle();
    await tester.tap(switchDesc);
    await tester.pumpAndSettle();

    expect(estado.aplicarDescuentoUbicacion, true);
    expect(bodiesCarrito.last['descuento_ubicacion_aplicado'], true);
    final pagoSent = (bodiesCarrito.last['pagos'] as List).first as Map<String, dynamic>;
    expect(pagoSent['metodo'], 'custom_pay_11');
    expect(pagoSent['banesco_cliente_id'], 'V12345678');
    expect(pagoSent['banesco_origen_tipo'], 'banesco');

    // Cambiar a Pago Móvil Banesco en el switch
    await tester.tap(find.text('Pago Móvil'));
    await tester.pumpAndSettle();
    expect(estado.pagos.first.metodo, 'custom_pay_12');
    expect(find.byKey(const ValueKey('cobro_banesco_telefono')), findsOneWidget);

    // Cambiar a Bancamiga Pago Móvil y verificar campos opcionales
    estado.cambiarMetodo(estado.pagos.first, 'custom_pay_10');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cobro_switch_bancamiga')), findsOneWidget);
    expect(find.byKey(const ValueKey('cobro_bancamiga_telefono')), findsOneWidget);
    expect(find.byKey(const ValueKey('cobro_bancamiga_banco_origen')), findsOneWidget);
  });
}
