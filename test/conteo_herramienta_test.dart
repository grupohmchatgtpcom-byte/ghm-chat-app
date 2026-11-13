import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:chat_ghm/pantallas/conteo_herramienta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Conteo de inventario», la herramienta del chat (app 0.9.32, 10 nov 2026), contra `mi-panel/conteo-inventario`
// (`HerramientaConteo::inicio`) y `mi-panel/conteos/contar/{id}` con `de_la_tienda` y `grupos_ficha`
// (`ConteoEnMiPanelAppTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> portadaJson({bool conAbiertos = true}) => {
      'success': true,
      'puede': true,
      'yo': 3,
      'bloqueo': null,
      'abiertos': conAbiertos
          ? [
              {'id': 70, 'numero': 'Conteo #70', 'tienda': 'KIN-KIN MOTORS', 'por_empaque': false, 'lineas': 305, 'sin_cantidad': 63, 'sin_foto': 4, 'listos': 238, 'de_la_tienda': 190, 'guardado_hace': 'hace 5 min'},
              {'id': 71, 'numero': 'Conteo #71', 'tienda': 'EL REY', 'por_empaque': false, 'lineas': 5, 'sin_cantidad': 0, 'sin_foto': 0, 'listos': 5, 'de_la_tienda': 0, 'guardado_hace': 'hace 2 h'},
            ]
          : [],
      'rechazados': [
        {'id': 9, 'numero': 'Conteo #9', 'tienda': 'GHMOIL', 'lineas': 10, 'sin_cantidad': 0, 'sin_foto': 0, 'listos': 10, 'motivo': 'Faltan los filtros del depósito', 'hace': 'ayer'},
      ],
      'enviados': [
        {'id': 5, 'numero': 'Conteo #5', 'tienda': 'GHMOIL', 'estado': 'Por revisar', 'fase': 'Revisión', 'color': 'info', 'hace': 'hace 3 días'},
      ],
      'grupos': ['Conteo de inventario'],
    };

Map<String, dynamic> linea(int v, String nombre, {double? contado, bool foto = true, double sistema = 5}) => {
      'product_id': v,
      'variation_id': v,
      'system_qty_snapshot': sistema,
      'counted_qty': contado,
      'observacion': '',
      'fotos': foto ? ['/uploads/conteos/$v.jpg'] : [],
      'miniaturas': [],
      'nombre': nombre,
      'sku': 'SKU$v',
      'unidad': 'Und',
      'precio': 10,
    };

Map<String, dynamic> contarJson(List<Map<String, dynamic>> lineas, {int? deLaTienda}) => {
      'success': true,
      'puede_crear': true,
      'motivo': null,
      'conteo': {
        'id': 70,
        'numero': 'Conteo #70',
        'ubicacion_id': 4,
        'tienda': 'KIN-KIN MOTORS',
        'cuenta_por_empaque': false,
        'notas': '',
        'supervisor': '',
        'es_mio': true,
        'lineas': lineas,
        'de_la_tienda': deLaTienda,
      },
      'ubicaciones': [
        {'id': 4, 'nombre': 'KIN-KIN MOTORS', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false},
      ],
      'titulo': 'Conteo #70',
      'bloqueo': null,
      'grupos_ficha': ['Conteo de inventario'],
    };

void main() {
  group('la portada', () {
    testWidgets('sigue donde quedaste, los otros abiertos, reabrir un rechazado y lo enviado', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteo-inventario')) return respuestaJson(portadaJson());
        if (p.endsWith('/mi-panel/conteos/9/accion')) return respuestaJson({'success': true, 'msg': 'Conteo reabierto.'});
        if (p.endsWith('/mi-panel/conteos/contar/9')) return respuestaJson({'success': false, 'msg': 'Ese conteo no se puede seguir.'}, 422);
        return respuestaJson({'success': false, 'msg': 'no'}, 404);
      }));
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('Sigue donde quedaste'), findsOneWidget);
      expect(find.text('KIN-KIN MOTORS'), findsOneWidget);
      expect(find.text('238 de 305 listos', findRichText: true), findsOneWidget);
      expect(find.text('63 sin cantidad'), findsOneWidget);
      expect(find.text('4 sin foto'), findsOneWidget);
      expect(find.text('190 de la tienda sin agregar'), findsOneWidget);
      expect(find.text('Seguir contando'), findsOneWidget, reason: 'le falta: no es «Seguir y terminar»');

      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('ci_abierto_71')), 200, scrollable: lista);
      await tester.pumpAndSettle();
      expect(find.text('5/5 listos'), findsOneWidget);

      await tester.scrollUntilVisible(find.byKey(const ValueKey('ci_reabrir_9')), 200, scrollable: lista);
      await tester.pumpAndSettle();
      expect(find.text('«Faltan los filtros del depósito»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ci_reabrir_9')));
      await tester.pumpAndSettle();
      final reabrir = pedidas.firstWhere((r) => r.method == 'POST');
      expect(reabrir.url.path, endsWith('/mi-panel/conteos/9/accion'));
      expect(reabrir.bodyFields['accion'], 'reabrir');
      expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/conteos/contar/9')), isTrue, reason: 'reabierto, se abre para contar');
      expect(find.text('Ese conteo no se puede seguir.'), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(pedidas.where((r) => r.url.path.endsWith('/mi-panel/conteo-inventario')).length, 2, reason: 'al volver, la portada se recarga');

      await tester.scrollUntilVisible(find.byKey(const ValueKey('ci_enviado_5')), 200, scrollable: lista);
      await tester.pumpAndSettle();
      expect(find.text('Por revisar'), findsOneWidget);
      expect(find.text('Al terminar, la ficha sale en «Conteo de inventario».'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin abiertos: «Empieza un conteo» grande', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(portadaJson(conAbiertos: false))));
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Empieza un conteo'), findsOneWidget);
      expect(find.text('Sigue donde quedaste'), findsNothing);
      expect(find.byKey(const ValueKey('ci_empezar')), findsOneWidget);
    });

    testWidgets('sin el permiso lo dice', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'msg': 'Tu rol no tiene permiso para contar inventario.'}, 403)));
      await tester.pumpWidget(MaterialApp(home: ConteoInventarioPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Tu rol no tiene permiso para contar inventario.'), findsOneWidget);
    });
  });

  group('contar', () {
    Api apiDeContar(List<Map<String, dynamic>> lineas, {int? deLaTienda, List<http.Request>? pedidas}) => Api(cliente: MockClient((r) async {
          pedidas?.add(r);
          final p = r.url.path;
          if (p.endsWith('/mi-panel/conteos/contar/70')) return respuestaJson(contarJson(lineas, deLaTienda: deLaTienda));
          if (p.endsWith('/inventory-counts')) return respuestaJson({'success': true, 'inventory_count_id': 70, 'saved_at': '10:00:00 AM', 'total_lines': lineas.length});
          if (p.endsWith('/mi-panel/conteos/70/accion')) return respuestaJson({'success': true, 'msg': 'Conteo enviado a revisión.'});
          return respuestaJson({'success': true});
        }));

    testWidgets('el avance arriba, abre en «Falta», sin «Quitar» en la fila; lo completado sale a los 2,5 s', (tester) async {
      telefono(tester);
      final api = apiDeContar([
        linea(501, 'Aceite listo', contado: 5),
        linea(502, 'Grasa sin cantidad'),
        linea(503, 'Filtro sin foto', contado: 2, foto: false),
      ], deLaTienda: 12);
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api, id: 70)));
      await tester.pumpAndSettle();

      expect(find.text('1 de 3 listos', findRichText: true), findsOneWidget);
      expect(find.text('Falta: 1 sin cantidad · 1 sin foto'), findsOneWidget);
      expect(find.text('12 productos de la tienda sin agregar'), findsOneWidget);
      expect(find.text('Falta · 2'), findsOneWidget);
      expect(find.text('Hecho · 1'), findsOneWidget);
      expect(find.text('Todo · 3'), findsOneWidget);
      expect(find.text('Grasa sin cantidad'), findsOneWidget);
      expect(find.text('Filtro sin foto'), findsOneWidget);
      expect(find.text('Aceite listo'), findsNothing, reason: 'abre en «Falta»: lo listo no sale');
      expect(find.text('Quitar'), findsNothing, reason: '«Quitar» va en la hoja del producto, no en la fila');

      // «+» desde el blanco deja 1: con su foto, ya está lista. Se queda un momento y sale.
      await tester.tap(find.descendant(of: find.byKey(const ValueKey(502)), matching: find.text('+')));
      await tester.pump();
      expect(find.text('Grasa sin cantidad'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Grasa sin cantidad'), findsOneWidget, reason: 'espera 2,5 s sin tocarla');
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.text('Grasa sin cantidad'), findsNothing, reason: 'completada, salió de «Falta»');
      expect(find.text('Hecho · 2'), findsOneWidget);
      expect(find.text('2 de 3 listos', findRichText: true), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cc_vista_hecho')));
      await tester.pumpAndSettle();
      expect(find.text('Aceite listo'), findsOneWidget);
      expect(find.text('Grasa sin cantidad'), findsOneWidget);
      expect(find.text('Filtro sin foto'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('tocar otra fila suelta ya la que esperaba', (tester) async {
      telefono(tester);
      final api = apiDeContar([
        linea(502, 'Grasa sin cantidad'),
        linea(503, 'Filtro sin foto', contado: 2, foto: false),
      ]);
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api, id: 70)));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const ValueKey(502)), matching: find.text('+')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Grasa sin cantidad'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey(503)), matching: find.text('+')));
      await tester.pumpAndSettle();
      expect(find.text('Grasa sin cantidad'), findsNothing, reason: 'al tocar otra, sale sin esperar');
      expect(find.text('Filtro sin foto'), findsOneWidget, reason: 'sin foto sigue en «Falta»');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('terminado desde la herramienta: dice en qué grupo salió la ficha y «Volver al chat»', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = apiDeContar([linea(501, 'Aceite listo', contado: 5)], deLaTienda: 0, pedidas: pedidas);
      final vueltas = <bool>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => vueltas.add(await abrirContarConteo(c, api, id: 70, desdeHerramienta: true)),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Todo · 1'), findsOneWidget);
      expect(find.text('Todo tiene su cantidad y su foto: ya puedes terminar.'), findsOneWidget);
      expect(find.byKey(const ValueKey('cc_de_la_tienda')), findsNothing, reason: 'no queda nada de la tienda');

      // La barra de abajo: «Reconocer», «Buscar» y «Terminar» (0.9.37); en la hoja, «🏁 Terminar el conteo».
      await tester.tap(find.byKey(const ValueKey('cc_terminar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('🏁 Terminar el conteo').last);
      await tester.pumpAndSettle();
      expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/conteos/70/accion') && r.bodyFields['accion'] == 'finalizar'), isTrue);
      expect(find.text('La ficha salió en «Conteo de inventario»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cc_al_chat')));
      await tester.pumpAndSettle();
      expect(vueltas, [true]);
    });
  });
}
