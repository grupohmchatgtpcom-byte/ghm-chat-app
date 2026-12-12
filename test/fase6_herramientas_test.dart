import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/catalogo_chat.dart';
import 'package:chat_ghm/pantallas/observacion_nueva.dart';
import 'package:chat_ghm/pantallas/tramite_nuevo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// El valor de un campo de un `multipart/form-data` (con o sin las cabeceras de texto UTF-8 que pone `http`).
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

Map<String, dynamic> formData() => {
      'ok': true,
      'clave': 'solicitud_pago',
      'usuario': {'id': 3, 'nombre': 'Ana Pérez', 'email': 'ana@example.com', 'rol': 'Solicitante'},
      'fecha_hoy_iso': '2026-10-22',
      'fecha_hoy_fmt': '22/10/2026',
      'tasa_bcv': 36.5,
      'tiene_tasa_hoy': true,
      'categorias': [
        {'id': 3, 'nombre': 'Servicios', 'color': '#000'},
      ],
      'gastos_fijos': [],
      'cuentas_propias': [
        {'id': 2, 'nombre': 'Banesco 0134', 'numero_cuenta': '0134', 'titular': 'GHM', 'moneda': 'VES'},
      ],
      'bancos_nacionales': [],
      'productos': [],
      'proveedores': [
        {
          'proveedor_id': 45,
          'proveedor_nombre': 'Repuestos Oriente C.A.',
          'proveedor_telefono': '04141234567',
          'proveedor_documento': 'J-12345678-9',
          'proveedor_direccion': 'Maturín',
          'pm_banco': 'Banesco',
          'pm_cedula': 'V-1234567',
          'pm_telefono': '04141234567',
          'transf_banco': null,
          'transf_cuenta': null,
          'transf_titular': null,
          'transf_cedula': null,
          'transf_tipo_cuenta': null,
        },
      ],
    };

/// Un botón «abrir» que empuja la pantalla, como el ⊞ del chat: al guardar, la pantalla se cierra y devuelve su texto.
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

/// Toca algo que puede quedar tapado por el pie fijo.
Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('Las cuentas de los gastos', () {
    test('la comisión del pago móvil: 0,3 % y como mínimo Bs 2', () {
      expect(comisionEgreso(1000), 3.0);
      expect(comisionEgreso(100), 2.0);
      expect(comisionEgreso(0), 0);
    });

    test('cada forma de pago manda su monto en su campo', () {
      final porClave = {for (final f in formasEgreso) f.clave: f};
      expect(porClave['transferencia']!.cuenta, 'cuenta_bancaria_id');
      expect(porClave['pago_movil']!.monto, 'monto_pm');
      expect(porClave['pago_movil']!.comision, isTrue);
      expect(porClave['zelle']!.usd, isTrue);
      expect(porClave['zelle']!.tasa, isNull);
      expect(porClave['bs_efectivo']!.cuenta, isNull, reason: 'el efectivo no sale de ninguna cuenta');
    });

    test('buscar no mira tildes ni mayúsculas', () {
      expect(textoPlano('Ferretería ÑANDÚ '), 'ferreteria nandu');
    });
  });

  group('Solicitud de pago y presupuesto', () {
    testWidgets('el proveedor registrado completa sus datos y la solicitud sale con corchetes', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/ajax/form_data')) return respuestaJson(formData());
        return respuestaJson({'ok': true, 'mensaje_id': 9, 'solicitud_id': 5, 'mensaje': 'Solicitud de pago registrada exitosamente y publicada en el chat.'});
      }));
      String? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => resultado = await abrirTramiteNuevo(context, api: api, clave: 'solicitud_pago', conv: 77, titulo: 'Solicitud de pago'),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Ana Pérez · 22/10/2026'), findsOneWidget);

      await tocar(tester, find.text('Enviar solicitud de pago'));
      expect(find.text('El nombre del proveedor es obligatorio.'), findsOneWidget);

      await escribir(tester, 'Nombre o razón social *', 'repuestos oriente c.a.');
      await tester.pumpAndSettle();
      expect(find.text('✓ Proveedor registrado: se completan sus datos.'), findsOneWidget);
      expect(find.text('04141234567'), findsWidgets, reason: 'su teléfono y el del pago móvil');

      await escribir(tester, 'Descripción *', 'Filtro de aceite');
      await escribir(tester, 'Cantidad', '2');
      await escribir(tester, 'Precio unitario (\$)', '12,50');
      await tester.pumpAndSettle();
      expect(find.text('Total del ítem: \$25,00'), findsOneWidget);

      await tocar(tester, find.text('Enviar solicitud de pago'));
      expect(resultado, 'Solicitud de pago registrada exitosamente y publicada en el chat.');

      final envio = pedidos.last;
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(envio.url.path, endsWith('/ajax/ejecutar_integracion'));
      expect(campo(cuerpo, 'clave_integracion'), 'solicitud_pago');
      expect(campo(cuerpo, 'conversacion_id'), '77');
      expect(campo(cuerpo, 'payload[proveedor_id]'), '45');
      expect(campo(cuerpo, 'payload[proveedor_telefono]'), '04141234567');
      expect(campo(cuerpo, 'payload[metodo_bancario]'), 'pago_movil');
      expect(campo(cuerpo, 'payload[pm_banco]'), 'Banesco');
      expect(campo(cuerpo, 'payload[transf_banco]'), isNull, reason: 'solo los datos del método elegido');
      expect(campo(cuerpo, 'payload[items][0][descripcion]'), 'Filtro de aceite');
      expect(campo(cuerpo, 'payload[items][0][cantidad]'), '2');
      expect(campo(cuerpo, 'payload[items][0][precio_unitario]'), '12.5', reason: 'sin coma: el servidor leería «12,50» bien, pero «1.234,56» no');
    });

    testWidgets('el presupuesto se puede guardar como borrador sin proveedor', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/ajax/form_data')) return respuestaJson(formData());
        return respuestaJson({'ok': true, 'mensaje_id': 9, 'presupuesto_id': 6, 'mensaje': 'Presupuesto registrado exitosamente y publicado en el chat.'});
      }));
      await tester.pumpWidget(lanzador((c) => abrirTramiteNuevo(c, api: api, clave: 'presupuesto', conv: 77)));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Proveedor (opcional)'), findsOneWidget);
      await escribir(tester, 'Descripción *', 'Cauchos 205');
      await escribir(tester, 'Precio unitario (\$)', '80');
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Guardar borrador'));
      final cuerpo = utf8.decode(pedidos.last.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'clave_integracion'), 'presupuesto');
      expect(campo(cuerpo, 'payload[accion]'), 'borrador');
      expect(campo(cuerpo, 'payload[enviar_ahora]'), '0');
      expect(campo(cuerpo, 'payload[titulo]'), 'Presupuesto');
    });
  });

  group('Egreso', () {
    testWidgets('pide categoría, cuenta y soporte de pago obligatorio; y manda ambos archivos (pago + factura)', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('egreso_test_');
      final pagoPdf = File('${tmp.path}/pago.pdf')..writeAsStringSync('%PDF-pago');
      final facturaPdf = File('${tmp.path}/factura.pdf')..writeAsStringSync('%PDF-factura');
      addTearDown(() {
        TramiteNuevoPantalla.elegirDePrueba = null;
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/ajax/form_data')) return respuestaJson(formData());
        return respuestaJson({'ok': true, 'mensaje_id': 9, 'gasto_id': 7, 'mensaje': 'Egreso guardado exitosamente en Gastos y Flujo de Caja'});
      }));
      String? resultado;
      await tester.pumpWidget(lanzador((c) async => resultado = await abrirTramiteNuevo(c, api: api, clave: 'egreso', conv: 77)));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tasa diaria operativa: 36,50 Bs/\$'), findsOneWidget);

      await escribir(tester, 'Descripción *', 'Pago de internet');
      await escribir(tester, 'Monto en Bs *', '1.500,00');
      await tester.pumpAndSettle();
      await tocar(tester, find.widgetWithText(FilledButton, 'Registrar egreso'));
      expect(find.text('Selecciona un origen.'), findsOneWidget);

      // El origen está arriba: al escribir el monto la lista bajó y ya no está construida.
      await tester.scrollUntilVisible(find.text('Orígenes *'), -200, scrollable: find.byType(Scrollable).first);
      await tocar(tester, find.byType(DropdownButton<String>).first);
      await tester.tap(find.text('Servicios').last);
      await tester.pumpAndSettle();
      // Tipo de retiro: elegir Retiro muestra aviso, luego volvemos a Egreso
      expect(find.text('Tipo de retiro *'), findsOneWidget);
      expect(find.byKey(const ValueKey('aviso_no_gasto_egreso')), findsNothing);
      await tocar(tester, find.byType(DropdownButton<String>).at(1));
      await tester.tap(find.text('Retiro').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('aviso_no_gasto_egreso')), findsOneWidget);
      await tocar(tester, find.byType(DropdownButton<String>).at(1));
      await tester.tap(find.text('Egreso').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('aviso_no_gasto_egreso')), findsNothing);
      await tocar(tester, find.widgetWithText(FilledButton, 'Registrar egreso'));
      expect(find.text('Selecciona el banco: sin él, el movimiento no entra en el saldo de ninguna cuenta.'), findsOneWidget);

      await tester.scrollUntilVisible(find.byType(DropdownButton<int>), 200, scrollable: find.byType(Scrollable).first);
      await tocar(tester, find.byType(DropdownButton<int>).first);
      await tester.tap(find.text('Banesco 0134').last);
      await tester.pumpAndSettle();
      await tocar(tester, find.widgetWithText(FilledButton, 'Registrar egreso'));
      expect(find.text('Debes adjuntar el soporte de pago / referencia para registrar el egreso.'), findsOneWidget);

      TramiteNuevoPantalla.elegirDePrueba = (_) async => [pagoPdf.path];
      await tester.scrollUntilVisible(find.byKey(const ValueKey('egreso_soporte_archivo')), 200, scrollable: find.byType(Scrollable).first);
      await tocar(tester, find.byKey(const ValueKey('egreso_soporte_archivo')));
      expect(find.text('pago.pdf'), findsOneWidget);

      TramiteNuevoPantalla.elegirDePrueba = (_) async => [facturaPdf.path];
      await tester.scrollUntilVisible(find.byKey(const ValueKey('egreso_factura_archivo')), 200, scrollable: find.byType(Scrollable).first);
      await tocar(tester, find.byKey(const ValueKey('egreso_factura_archivo')));
      expect(find.text('factura.pdf'), findsOneWidget);

      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Registrar egreso'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Registrar egreso'));
      for (var i = 0; i < 100 && resultado == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(resultado, 'Egreso guardado exitosamente en Gastos y Flujo de Caja');

      final cuerpo = utf8.decode(pedidos.last.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'clave_integracion'), 'egreso');
      expect(campo(cuerpo, 'payload[fecha]'), '2026-10-22');
      expect(campo(cuerpo, 'payload[categoria_id]'), '3');
      expect(campo(cuerpo, 'payload[tipo_retiro]'), 'egreso');
      expect(campo(cuerpo, 'payload[forma_pago]'), 'transferencia');
      expect(campo(cuerpo, 'payload[cuenta_bancaria_id]'), '2');
      expect(campo(cuerpo, 'payload[total_bs_tr]'), '1500');
      expect(campo(cuerpo, 'payload[tasa_tr]'), '36.5');
      expect(cuerpo, contains('name="archivo_soporte"'));
      expect(cuerpo, contains('filename="pago.pdf"'));
      expect(cuerpo, contains('%PDF-pago'));
      expect(cuerpo, contains('name="archivo_factura"'));
      expect(cuerpo, contains('filename="factura.pdf"'));
      expect(cuerpo, contains('%PDF-factura'));
      // 7 nov 2026: el egreso ya no lleva observación (ni el campo ni lo que se manda), como la web y el chat.
      expect(campo(cuerpo, 'payload[observacion]'), isNull);
    });
  });

  group('Observación', () {
    testWidgets('un tipo con orígenes los exige, y sale con su ficha en el chat', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/observaciones/escribir')) {
          return respuestaJson({
            'success': true,
            'tipos': [
              {
                'id': 4,
                'nombre': 'Mantenimiento',
                'descripcion': 'Lo que se rompe en la tienda',
                'origenes': [
                  {'id': 8, 'nombre': 'GHM Maturín'},
                ],
                'categorias': [],
              },
            ],
            'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
            'max_fotos': 4,
            'ubicaciones': [
              {'id': 8, 'nombre': 'GHM Maturín'},
              {'id': 9, 'nombre': 'GHM Oil'},
            ],
          });
        }
        return respuestaJson({'success': true, 'id': 31, 'ficha_en': 'el grupo «Tienda Maturín»'});
      }));
      String? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () async => resultado = await abrirObservacionNueva(context, api: api, conv: 77), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que se rompe en la tienda'), findsOneWidget);
      expect(find.text('Origen *'), findsOneWidget);
      expect(find.text('Sin origen'), findsNothing, reason: 'el servidor lo rechazaría');

      await tester.enterText(find.byType(TextField), 'La santamaría no baja');
      await tocar(tester, find.text('Enviar observación'));
      expect(find.text('Elige el origen: este tipo lo pide.'), findsOneWidget);

      await tocar(tester, find.byType(DropdownButton<int?>).first);
      await tester.tap(find.text('GHM Maturín').last);
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Alta'));
      await tocar(tester, find.text('Enviar observación'));
      expect(resultado, 'Observación enviada. Ya les llegó a quienes corresponde. Su ficha quedó en el grupo «Tienda Maturín».');

      final cuerpo = utf8.decode(pedidos.last.bodyBytes, allowMalformed: true);
      expect(pedidos.last.url.path, endsWith('/observaciones/crear'));
      expect(campo(cuerpo, 'tipo_id'), '4');
      expect(campo(cuerpo, 'location_id'), '8');
      expect(campo(cuerpo, 'prioridad'), 'alta');
      expect(campo(cuerpo, 'desde_chat'), '1');
      expect(campo(cuerpo, 'conversacion_id'), '77');
    });
  });

  group('Catálogo', () {
    testWidgets('se eligen productos y se publican con los ids separados por comas', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicaciones': [
              {
                'id': 8,
                'nombre': 'GHM Maturín',
                'detal': [
                  {'k': 'pd1', 'label': 'Precio detal'},
                ],
                'mayor': [
                  {'k': 'pm1', 'label': 'Precio mayor'},
                ],
              },
            ],
            'location_id': 8,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'categorias': [
              {'id': 1, 'nombre': 'Aceites'},
            ],
            'marcas': [],
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({
            'data': [
              {'id': 101, 'sub_sku': 'AC-1', 'product_name': 'Aceite 20W50', 'type': 'single', 'es_promocion': 0, 'stock': '5.0000', 'image_url': '', 'price_detal': 12.5, 'price_mayor': 10},
              {'id': 102, 'sub_sku': 'FI-2', 'product_name': 'Filtro de aire', 'type': 'single', 'es_promocion': 1, 'stock': '0', 'image_url': '', 'price_detal': 7, 'price_mayor': null},
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 2,
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        return respuestaJson({'ok': true, 'mensaje_id': 50, 'total': 2});
      }));
      String? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () async => resultado = await abrirCatalogoChat(context, api: api, conv: 77), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('GHM Maturín · 2 productos'), findsOneWidget);
      expect(find.text('Aceite 20W50'), findsOneWidget);
      expect(find.text('Sin existencia'), findsOneWidget);
      final listado = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos'));
      expect(listado.url.queryParameters['stock_filter'], 'con', reason: 'como la web: por defecto, lo que tiene existencia');

      await tester.tap(find.byKey(const ValueKey('cc_sel_101')));
      await tester.tap(find.byKey(const ValueKey('cc_sel_102')));
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Enviar 2 al chat'));
      await tocar(tester, find.text('Publicar en el chat'));
      expect(resultado, '🏷️ 2 productos publicados en el chat');

      final publicar = pedidos.last;
      expect(publicar.url.path, endsWith('/ajax/catalogo_publicar'));
      expect(publicar.bodyFields['variation_ids'], '101,102');
      expect(publicar.bodyFields['conversacion_id'], '77');
      expect(publicar.bodyFields['location_id'], '8');
      expect(publicar.bodyFields['price_view'], 'ambos');
    });

    // 7 nov 2026 (el usuario): la presentación en la tarjeta, y varios almacenes marcados con casillas.
    testWidgets('la tarjeta dice la presentación y se marcan varios almacenes, que viajan en location_ids', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        Map<String, dynamic> ubic(int id, String nombre) => {
              'id': id,
              'nombre': nombre,
              'detal': [
                {'k': 'pd1', 'label': 'Precio detal'},
              ],
              'mayor': [],
            };
        if (r.url.path.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicaciones': [ubic(8, 'GHM Maturín'), ubic(9, 'GHM Anzoátegui'), ubic(10, 'Galpón')],
            'location_id': 8,
            'price_detal_type': 'pd1',
            'categorias': [],
            'marcas': [],
          });
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          final varios = (r.url.queryParameters['location_ids'] ?? '').isNotEmpty;
          return respuestaJson({
            'data': [
              {
                'id': 101, 'sub_sku': 'AC-1', 'product_name': 'Aceite 20W50', 'type': 'single', 'es_promocion': 0, 'image_url': '',
                'price_detal': 12.5, 'empaque': '1x6', 'stock': varios ? 13 : 11,
                if (varios) 'stock_detalle': 'GHM Maturín: 11 · Galpón: 2',
              },
            ],
            'current_page': 1,
            'last_page': 1,
            'total': 1,
            'location_name': varios ? 'GHM Maturín + 2 más' : 'GHM Maturín',
            'label_detal': 'Precio detal',
          });
        }
        return respuestaJson({'ok': true, 'mensaje_id': 50, 'total': 1});
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => abrirCatalogoChat(context, api: api, conv: 77), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Presentación: 1x6'), findsOneWidget);
      expect(find.text('GHM Maturín · 1 producto'), findsOneWidget);

      await tocar(tester, find.byKey(const ValueKey('cc_almacenes')));
      expect(find.text('Ver este almacén'), findsOneWidget);
      await tocar(tester, find.byKey(const ValueKey('cc_alm_9')));
      await tocar(tester, find.byKey(const ValueKey('cc_alm_10')));
      expect(find.text('Precios'), findsOneWidget, reason: 'el primero marcado manda en los precios');
      await tocar(tester, find.text('Ver estos 3 almacenes'));

      final listado = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/productos'));
      expect(listado.url.queryParameters['location_id'], '8');
      expect(listado.url.queryParameters['location_ids'], '9,10');
      expect(find.text('GHM Maturín + 2 más · 1 producto'), findsOneWidget);
      expect(find.text('GHM Maturín: 11 · Galpón: 2'), findsOneWidget);

      // La ficha del chat es de un almacén: lo dice antes de publicar.
      await tester.tap(find.byKey(const ValueKey('cc_sel_101')));
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Enviar 1 al chat'));
      expect(find.byKey(const ValueKey('cc_varios_aviso')), findsOneWidget);
    });

    /// «Seleccionar todos» (4 nov 2026). [total] es cuántos dice el servidor que hay con esos filtros; la página trae
    /// los dos de siempre.
    Future<(List<http.Request>, String? Function())> abrirConTotal(WidgetTester tester, int total) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicaciones': [
              {
                'id': 8,
                'nombre': 'GHM Maturín',
                'detal': [
                  {'k': 'pd1', 'label': 'Precio detal'},
                ],
                'mayor': [
                  {'k': 'pm1', 'label': 'Precio mayor'},
                ],
              },
            ],
            'location_id': 8,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'categorias': [],
            'marcas': [],
          });
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({
            'data': [
              {'id': 101, 'sub_sku': 'AC-1', 'product_name': 'Aceite 20W50', 'type': 'single', 'es_promocion': 0, 'stock': '5', 'image_url': '', 'price_detal': 12.5, 'price_mayor': 10},
              {'id': 102, 'sub_sku': 'FI-2', 'product_name': 'Filtro de aire', 'type': 'single', 'es_promocion': 1, 'stock': '3', 'image_url': '', 'price_detal': 7, 'price_mayor': 6},
            ],
            // Una sola página aunque el total sea mayor: con más páginas la rejilla deja su indicador girando al final
            // y la prueba no se asienta. Igual cuenta como «no está todo»: hay menos en pantalla que el total.
            'current_page': 1,
            'last_page': 1,
            'total': total,
          });
        }
        return respuestaJson({'ok': true, 'mensaje_id': 50, 'total': total});
      }));
      String? resultado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () async => resultado = await abrirCatalogoChat(context, api: api, conv: 77), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return (pedidos, () => resultado);
    }

    String cuenta(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('cc_todos_cuenta'))).data ?? '';

    testWidgets('«Seleccionar todos» con pocos: los marca uno por uno y se puede quitar cualquiera', (tester) async {
      final (pedidos, resultado) = await abrirConTotal(tester, 2);
      expect(find.text('Seleccionar todos'), findsOneWidget);
      expect(cuenta(tester), '2 productos');

      await tocar(tester, find.byKey(const ValueKey('cc_todos')));
      expect(cuenta(tester), '2 de 2');
      expect(find.text('Quitar la selección'), findsOneWidget, reason: 'con todos marcados, la misma fila los quita');
      expect(find.text('Enviar 2 al chat'), findsOneWidget);

      // Caben en una ficha: quitar uno se puede.
      await tocar(tester, find.byKey(const ValueKey('cc_sel_102')));
      expect(cuenta(tester), '1 de 2');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isNull, reason: 'a medias');
      await tocar(tester, find.byKey(const ValueKey('cc_todos')));
      expect(find.text('Enviar 2 al chat'), findsOneWidget);

      await tocar(tester, find.text('Enviar 2 al chat'));
      expect(find.byKey(const ValueKey('cc_todos_aviso')), findsNothing, reason: 'son ellos, no todo lo filtrado');
      await tocar(tester, find.text('Publicar en el chat'));
      expect(resultado(), '🏷️ 2 productos publicados en el chat');
      expect(pedidos.last.bodyFields['variation_ids'], '101,102');
    });

    testWidgets('«Seleccionar todos» con más de los que caben: va todo lo filtrado, con los filtros', (tester) async {
      final (pedidos, resultado) = await abrirConTotal(tester, 120);
      expect(cuenta(tester), '120 productos');

      // Uno marcado aparte no viaja con «todos»: se dice.
      await tocar(tester, find.byKey(const ValueKey('cc_sel_101')));
      await tocar(tester, find.byKey(const ValueKey('cc_todos')));
      expect(find.textContaining('lo que marcaste aparte se quitó'), findsOneWidget);
      expect(cuenta(tester), '120 de 120');
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      expect(find.text('Enviar los 120 al chat'), findsOneWidget);

      // Quitar uno solo no se puede: no caben en una ficha.
      await tocar(tester, find.byKey(const ValueKey('cc_sel_102')));
      expect(find.textContaining('Para elegir uno por uno, quítalo'), findsOneWidget);
      expect(find.text('Enviar los 120 al chat'), findsOneWidget);

      // Sigue a los filtros: con «Promociones», van las promociones.
      await tocar(tester, find.text('Promociones'));
      expect(find.text('Enviar los 120 al chat'), findsOneWidget);

      await tocar(tester, find.text('Enviar los 120 al chat'));
      expect(find.text('Publicar los 120 productos'), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_todos_aviso')), findsOneWidget, reason: 'dice que va todo lo filtrado');
      await tocar(tester, find.text('Publicar en el chat'));
      expect(resultado(), '🏷️ 120 productos publicados en el chat');

      final cuerpo = pedidos.last.bodyFields;
      expect(pedidos.last.url.path, endsWith('/ajax/catalogo_publicar'));
      expect(cuerpo.containsKey('variation_ids'), isFalse, reason: 'sin ids: el servidor publica todo lo filtrado');
      expect(cuerpo['stock_filter'], 'con');
      expect(cuerpo['promo'], '1');
      expect(cuerpo['search'], '');
      expect(cuerpo['page'], '1');
      expect(cuerpo['location_id'], '8');
    });

    testWidgets('el botón de exportar (⤴) manda el PDF y el Excel con los filtros que se están mirando', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicaciones': [
              {
                'id': 8,
                'nombre': 'GHM Maturín',
                'detal': [
                  {'k': 'pd1', 'label': 'Precio detal'},
                ],
                'mayor': [
                  {'k': 'pm1', 'label': 'Precio mayor'},
                ],
              },
            ],
            'location_id': 8,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'categorias': [
              {'id': 5, 'nombre': 'Aceites'},
            ],
            'marcas': [],
            'label_detal': 'Precio detal',
            'label_mayor': 'Precio mayor',
          });
        }
        if (r.url.path.endsWith('/catalogo/productos')) {
          return respuestaJson({'data': <Object>[], 'current_page': 1, 'last_page': 1, 'total': 0, 'label_detal': 'Precio detal', 'label_mayor': 'Precio mayor'});
        }
        if (r.url.path.endsWith('/catalogo/pdf') || r.url.path.endsWith('/catalogo/excel')) {
          return http.Response.bytes(List<int>.filled(10, 1), 200, headers: {'content-type': 'application/octet-stream'});
        }
        return respuestaJson({'ok': false}, 404);
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => abrirCatalogoChat(context, api: api, conv: 0), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      // El botón baja el archivo a la carpeta temporal (path_provider, que aquí no tiene plugin: se simula con una
      // carpeta de verdad) y lo comparte (share_plus, sin plugin: falla y lo avisa). Lo que importa es la URL. El disco
      // es de verdad, así que se espera con `runAsync` hasta que el botón vuelve a su icono.
      final tmp = Directory.systemTemp.createTempSync('catalogo_exportar_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      const canal = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (_) async => tmp.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
      Future<void> esperar(bool Function() listo) async {
        for (var i = 0; i < 100 && !listo(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      bool libre() => find.byIcon(Icons.ios_share_rounded).evaluate().isNotEmpty;

      await tester.tap(find.byKey(const ValueKey('cc_exportar')));
      await tester.pumpAndSettle(); // el menú abre (sin plugins de por medio): esto sí puede asentarse
      await tester.tap(find.byKey(const ValueKey('cc_exportar_excel')));
      await esperar(() => pedidos.any((r) => r.url.path.endsWith('/catalogo/excel')) && libre());
      final excel = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/excel'));
      expect(excel.url.queryParameters['location_id'], '8');
      expect(excel.url.queryParameters['price_detal_type'], 'pd1');
      expect(excel.url.queryParameters['price_mayor_type'], 'pm1');
      expect(excel.url.queryParameters['price_view'], 'ambos');
      expect(excel.url.queryParameters['stock_filter'], 'con', reason: 'como la lista: por defecto, solo con existencia');
      await tester.pumpAndSettle(); // el aviso de «no se pudo compartir» (sin plugin) se va solo

      await tester.enterText(find.byType(TextField).first, 'filtro aceite');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cc_exportar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cc_exportar_pdf')));
      await esperar(() => pedidos.any((r) => r.url.path.endsWith('/catalogo/pdf')) && libre());
      final pdf = pedidos.lastWhere((r) => r.url.path.endsWith('/catalogo/pdf'));
      expect(pdf.url.queryParameters['search'], 'filtro aceite');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('los filtros en una hoja: la fila ya no lleva las categorías, y elegir una la aplica y la deja con su ✕',
        (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/catalogo/inicio')) {
          return respuestaJson({
            'success': true,
            'ubicaciones': [
              {
                'id': 8,
                'nombre': 'GHMOIL',
                'detal': [
                  {'k': 'pd1', 'label': 'GHM OIL 1'},
                ],
                'mayor': [
                  {'k': 'pm1', 'label': 'Mayor 1'},
                ],
              },
            ],
            'location_id': 8,
            'price_detal_type': 'pd1',
            'price_mayor_type': 'pm1',
            'categorias': [
              for (var i = 1; i <= 30; i++) {'id': i, 'nombre': 'CATEGORIA $i'},
              {'id': 99, 'nombre': 'LIGA DE FRENO'},
            ],
            'marcas': [],
          });
        }
        return respuestaJson({'data': <Object>[], 'current_page': 1, 'last_page': 1, 'total': 0});
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => abrirCatalogoChat(context, api: api, conv: 77), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Filtros'), findsOneWidget);
      expect(find.text('LIGA DE FRENO'), findsNothing, reason: 'las categorías ya no van en la fila');
      expect(find.text('Detal y mayor'), findsNothing, reason: 'la vista de precios, tampoco');

      // La hoja: el buscador de categorías encuentra la que se busca y el checklist permite marcar una o varias.
      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      expect(find.text('CATEGORÍA · 31'), findsOneWidget, reason: 'los títulos de la hoja van en mayúsculas');
      await tester.enterText(find.widgetWithText(TextField, 'Buscar categoría'), 'freno');
      await tester.pumpAndSettle();
      expect(find.text('CATEGORIA 1'), findsNothing);
      await tester.tap(find.text('LIGA DE FRENO'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver productos'));
      await tester.pumpAndSettle();

      expect(pedidos.where((r) => r.url.path.endsWith('/catalogo/productos')).last.url.queryParameters['category_ids'], '99');
      expect(find.text('Filtros · 1'), findsOneWidget);
      expect(find.text('LIGA DE FRENO'), findsOneWidget, reason: 'la elegida, en la fila con su ✕');

      // El ✕ la quita sin abrir la hoja.
      await tester.tap(find.text('LIGA DE FRENO'));
      await tester.pumpAndSettle();
      expect(find.text('Filtros'), findsOneWidget);
      expect(pedidos.where((r) => r.url.path.endsWith('/catalogo/productos')).last.url.queryParameters.containsKey('category_ids'), isFalse);

      // «Ver productos» aplica lo de la hoja; deslizarla hacia abajo no habría cambiado nada.
      await tester.tap(find.text('Filtros'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mayor'));
      await tester.tap(find.text('Solo promociones'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver productos'));
      await tester.pumpAndSettle();
      final ultimo = pedidos.where((r) => r.url.path.endsWith('/catalogo/productos')).last.url.queryParameters;
      expect(ultimo['price_view'], 'mayor');
      expect(ultimo['promo'], '1');
      expect(find.text('Filtros · 2'), findsOneWidget);
    });
  });
}
