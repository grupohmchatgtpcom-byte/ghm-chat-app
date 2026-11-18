import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conteo_contar_estado.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Sin el checkin de tienda de HOY no se empieza un conteo ahí (18 nov 2026, el usuario; `App\Conteos\CheckinAntes` del
// servidor, afd1be12 + d122cd3b). Contra `falta_checkin` y `checkin_url` de cada tienda en `mi-panel/conteos/contar`, y
// `falta_checkin: true` del primer guardado (`InventoryCountController::store`).

const _porque = 'Para contar en KIN-KIN MOTORS, C.A. primero hay que hacer hoy su checkin de tienda (Checkins → Checkin de '
    'tiendas). Con el checkin de hoy, lo haga quien lo haga, ya pueden contar todos ahí.';

Map<String, dynamic> _contar({bool conUrl = true, bool falta = true}) => {
      'success': true,
      'conteo': null,
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false, 'falta_checkin': null, 'checkin_url': null},
        {
          'id': 7,
          'nombre': 'KIN-KIN MOTORS (BL0007)',
          'tienda': 'KIN-KIN MOTORS',
          'cuenta_por_empaque': false,
          'falta_checkin': falta ? _porque : null,
          'checkin_url': conUrl ? 'https://sistema.grupohmvenezuela.com/checkin-tiendas/evaluaciones/crear?tienda=12' : null,
        },
      ],
      'titulo': 'Nuevo conteo',
      'bloqueo': '',
    };

final _producto = {'product_id': 77, 'variation_id': 501, 'name': 'Aceite 20W50', 'sku': 'AC-20', 'unit': 'Und', 'marca': 'Shell', 'categoria': 'Aceites', 'qty_available': 5, 'sell_price': 10};

void main() {
  test('el guardado sin el checkin de hoy no crea el conteo, no insiste y lo contado queda en el teléfono; «Ya se hizo» vuelve a intentar', () async {
    final guardados = <Map<String, dynamic>>[];
    var hecho = false;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(_contar());
      if (r.url.path.endsWith('/inventory-counts')) {
        guardados.add(jsonDecode(r.body) as Map<String, dynamic>);
        if (!hecho) return respuestaJson({'success': false, 'msg': _porque, 'falta_checkin': true});
        return respuestaJson({'success': true, 'inventory_count_id': 61});
      }
      return respuestaJson({'success': true, 'items': []});
    }));
    final local = AlmacenEnMemoria();
    final e = ConteoContarEstado(api: api, local: local, miId: 3);
    await e.abrir();
    final kin = e.ubicaciones.firstWhere((u) => u['id'] == 7);
    expect(ConteoContarEstado.faltaCheckinEn(kin), _porque);
    expect(ConteoContarEstado.faltaCheckinEn(e.ubicaciones.first), '', reason: 'GHMOIL no lo pide');

    // «Ya se hizo»: la marca se va aquí y se puede empezar.
    final limpia = e.sinMarcaDeCheckin(kin);
    expect(ConteoContarEstado.faltaCheckinEn(e.ubicaciones.firstWhere((u) => u['id'] == 7)), '');
    e.empezarEn(limpia);
    e.agregar(LineaConteo.deProducto(_producto, 3));

    // Pero de verdad faltaba: el servidor lo dice y el conteo no nace.
    expect(await e.guardarYa(), isFalse);
    expect(guardados, hasLength(1));
    expect(e.faltaCheckin, _porque);
    expect(e.errorGuardar, isNull, reason: 'no es un error de red ni un «No se guardó»: es el checkin');
    expect(e.id, isNull);
    expect(e.urlCheckin, contains('/checkin-tiendas/evaluaciones/crear?tienda=12'));
    expect(ConteoContarEstado.faltaCheckinEn(e.ubicaciones.firstWhere((u) => u['id'] == 7)), _porque, reason: 'la lista lo vuelve a decir');
    expect(local.datos['u3_conteo_nuevo'], contains('Aceite 20W50'), reason: 'lo contado queda en el teléfono');

    // Se sigue contando, y no se manda a ciegas.
    e.poner(e.lineas.single, 4);
    expect(await e.guardarYa(), isFalse);
    expect(guardados, hasLength(1), reason: 'no insiste');

    // Se hizo el checkin: «Ya se hizo: guardar».
    hecho = true;
    expect(await e.reintentar(), isTrue);
    expect(guardados, hasLength(2));
    expect(guardados.last['location_id'], 7);
    expect(guardados.last['client_token'], guardados.first['client_token'], reason: 'el mismo conteo, que ahora nace');
    expect(e.faltaCheckin, '');
    expect(e.id, 61);
    e.dispose();
  });

  test('un servidor de antes no manda las claves: se empieza como siempre', () async {
    final api = Api(cliente: MockClient((r) async {
      return respuestaJson({
        'success': true,
        'ubicaciones': [
          {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
        ],
        'bloqueo': '',
      });
    }));
    final e = ConteoContarEstado(api: api);
    await e.abrir();
    expect(ConteoContarEstado.faltaCheckinEn(e.ubicaciones.single), '');
    expect(ConteoContarEstado.urlCheckinDe(e.ubicaciones.single), '');
    e.empezarEn(e.ubicaciones.single);
    expect(e.urlCheckin, '');
    e.dispose();
  });

  testWidgets('la tienda sin el checkin de hoy lleva su marca y pregunta; «Ya se hizo» deja empezar', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(_contar());
      return respuestaJson({'success': true, 'items': []});
    }));
    await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cc_falta_checkin_7')), findsOneWidget);
    expect(find.byKey(const ValueKey('cc_falta_checkin_4')), findsNothing);
    expect(find.text('Falta el checkin de hoy'), findsOneWidget);

    await tester.tap(find.text('KIN-KIN MOTORS (BL0007)'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Falta el checkin de hoy')), findsOneWidget);
    expect(find.text(_porque), findsOneWidget);
    expect(find.text('Hacer el checkin'), findsOneWidget);

    // Cerrar sin elegir: no empieza.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Elige dónde vas a contar'), findsOneWidget);

    await tester.tap(find.text('KIN-KIN MOTORS (BL0007)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya se hizo'));
    await tester.pumpAndSettle();
    expect(find.text('Vas a contar en KIN-KIN MOTORS'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin poder hacer checkins, el botón dice «Entendido» y solo cierra', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(_contar(conUrl: false));
      return respuestaJson({'success': true, 'items': []});
    }));
    await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KIN-KIN MOTORS (BL0007)'));
    await tester.pumpAndSettle();
    expect(find.text('Hacer el checkin'), findsNothing);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Elige dónde vas a contar'), findsOneWidget, reason: 'no empieza');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mientras se cuenta, el guardado que dice que falta enseña la nota con sus botones', (tester) async {
    var hecho = false;
    final guardados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/conteos/contar')) return respuestaJson(_contar(falta: false));
      if (r.url.path.endsWith('/inventory-counts')) {
        guardados.add(r);
        if (!hecho) return respuestaJson({'success': false, 'msg': _porque, 'falta_checkin': true});
        return respuestaJson({'success': true, 'inventory_count_id': 61});
      }
      return respuestaJson({'success': true, 'items': []});
    }));
    // Lo contado de antes en KIN-KIN, en el teléfono: recuperarlo lo guarda enseguida.
    final local = AlmacenEnMemoria();
    await local.guardar('u3_conteo_nuevo', jsonEncode({
      'v': 1,
      't': DateTime.now().millisecondsSinceEpoch,
      'id': null,
      'marca': 'a1b2c3d4e5f6a7b8c9d0',
      'ubicacion': {'id': 7, 'nombre': 'KIN-KIN MOTORS (BL0007)', 'tienda': 'KIN-KIN MOTORS', 'cuenta_por_empaque': false, 'checkin_url': '/checkin-tiendas/evaluaciones/crear?tienda=12'},
      'notas': '',
      'lineas': [LineaConteo.deProducto(_producto, 3).aBorrador()],
    }));
    await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api, local: local, miId: 3)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recuperarlo'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(guardados, hasLength(1));
    expect(find.text('Falta el checkin de hoy'), findsOneWidget);
    expect(find.textContaining('Lo contado está guardado en este teléfono.'), findsOneWidget);
    expect(find.byKey(const ValueKey('cc_hacer_checkin')), findsOneWidget);
    expect(find.text('Sin guardar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(guardados, hasLength(1), reason: 'no insiste solo');

    hecho = true;
    await tester.ensureVisible(find.byKey(const ValueKey('cc_ya_checkin')));
    await tester.tap(find.byKey(const ValueKey('cc_ya_checkin')));
    await tester.pumpAndSettle();
    expect(guardados, hasLength(2));
    expect(find.text('Falta el checkin de hoy'), findsNothing);
    expect(find.textContaining('Guardado ✓'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
