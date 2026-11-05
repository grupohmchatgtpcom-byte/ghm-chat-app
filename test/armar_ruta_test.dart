import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/armar_ruta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _luis() => {
      'id': 77,
      'nombre': 'Luis Gómez',
      'chofer': true,
      'foto': null,
      'vehiculo': {'placa': 'A12BC3D', 'nombre': 'Chevrolet NPR', 'tipo': 'Camión', 'color': 'Blanco'},
      'rutas': [
        {'id': 9, 'estado': 'abierta', 'nombre': 'Abierta', 'paradas': 3, 'se_puede_sumar': true, 'clientes': ['Julio Vicente']},
        {'id': 7, 'estado': 'cerrada', 'nombre': 'Sin aceptar', 'paradas': 2, 'se_puede_sumar': false},
      ],
    };

Map<String, dynamic> _armar({String? guardada = 'https://maps.app.goo.gl/abc', List<Map<String, dynamic>>? gente, bool pop = false}) => {
      'success': 1,
      'pedido': {'id': 442, 'folio': '2026/0442'},
      'pop': pop,
      'entrega': {'guardada': guardada, 'mapa': guardada, 'buscar': 'https://www.google.com/maps/search/?api=1&query=x', 'visita': guardada == null ? '9.7,-63.1' : null},
      'gente': gente ??
          [
            _luis(),
            {'id': 78, 'nombre': 'José Marcano', 'chofer': true, 'foto': null, 'vehiculo': null, 'rutas': []},
            {'id': 79, 'nombre': 'Ana Pérez', 'chofer': false, 'foto': null, 'vehiculo': null, 'rutas': []},
          ],
    };

/// Lo que se ve al armar una ruta (`RutasEntregaController`): dónde, quién, y dejarla abierta o cerrarla.
void main() {
  late List<http.Request> enviados;

  Api apiCon(Map<String, dynamic> datos) => Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido agregado a la ruta.', 'ruta_id': 9});
        }
        return respuestaJson(datos);
      }));

  setUp(() => enviados = []);

  /// Con una ruta debajo: al terminar, la pantalla vuelve a ella.
  Future<void> abrir(WidgetTester tester, Api api, {bool existente = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => ArmarRutaPantalla(api: api, pedidoId: 442, folio: '2026/0442', existente: existente))),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String clave) async {
    final b = find.byKey(ValueKey(clave));
    await tester.ensureVisible(b);
    await tester.pumpAndSettle();
    await tester.tap(b);
    await tester.pumpAndSettle();
  }

  testWidgets('la ubicación guardada sale elegida, y salen los choferes con su vehículo y sus rutas', (tester) async {
    await abrir(tester, apiCon(_armar()));

    expect(find.text('Ubicación de Google Maps'), findsOneWidget);
    expect(find.text('Guardada del cliente'), findsOneWidget);
    expect(find.byKey(const ValueKey('ar_direccion')), findsNothing, reason: 'no se pide lo que ya está');
    expect(find.text('Chevrolet NPR · A12BC3D'), findsOneWidget);
    expect(find.text('Sin vehículo asignado'), findsOneWidget);
    expect(find.text('Ruta abierta · 3'), findsOneWidget);
    expect(find.text('Ruta sin aceptar · 2'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsNothing, reason: 'los que no son choferes van plegados');

    await tocar(tester, 'ar_otros');
    expect(find.text('Ana Pérez'), findsOneWidget);
  });

  testWidgets('sin elegir quién lo lleva no se manda nada', (tester) async {
    await abrir(tester, apiCon(_armar()));

    await tester.tap(find.byKey(const ValueKey('ar_enviar')));
    await tester.pump();

    expect(find.text('Elige quién lo lleva.'), findsOneWidget);
    expect(enviados, isEmpty);
  });

  testWidgets('a una ruta existente se asigna eligiéndola, y se reconoce por sus clientes', (tester) async {
    await abrir(tester, apiCon(_armar()));
    await tocar(tester, 'ar_existente');
    expect(find.text('Asignar a ruta · 2026/0442'), findsOneWidget);
    expect(find.text('3 pedidos · Julio Vicente y 2 más'), findsOneWidget);

    await tocar(tester, 'ar_dejar');

    final c = enviados.single.bodyFields;
    expect(enviados.single.url.path, endsWith('/mi-panel/rutas/pedido/442'));
    expect(c['chofer_id'], '77');
    expect(c['ruta_id'], '9');
    expect(c['shipping_address'], 'https://maps.app.goo.gl/abc');
    expect(c.containsKey('cerrar'), isFalse);
    expect(find.byType(ArmarRutaPantalla), findsNothing, reason: 'hecho, vuelve a la lista');
  });

  testWidgets('desde el botón del pedido abre en las rutas abiertas, y sin ninguna en armar una', (tester) async {
    await abrir(tester, apiCon(_armar()), existente: true);
    expect(find.text('¿A qué ruta va?'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await abrir(tester, apiCon(_armar(gente: [{'id': 78, 'nombre': 'José Marcano', 'chofer': true, 'foto': null, 'vehiculo': null, 'rutas': []}])), existente: true);
    expect(find.text('Armar ruta · 2026/0442'), findsOneWidget);
    expect(find.byKey(const ValueKey('ar_existente')), findsNothing);
  });

  testWidgets('quien tiene una ruta abierta también puede llevar una nueva, y cerrarla al momento', (tester) async {
    await abrir(tester, apiCon(_armar()));
    await tocar(tester, 'ar_persona_77');

    await tocar(tester, 'ar_enviar');

    final c = enviados.single.bodyFields;
    expect(c.containsKey('ruta_id'), isFalse);
    expect(c['cerrar'], '1');
  });

  testWidgets('sin ubicación guardada la pide, con el atajo de donde se le visita', (tester) async {
    await abrir(tester, apiCon(_armar(guardada: null)));
    await tocar(tester, 'ar_persona_78');

    await tocar(tester, 'ar_enviar');
    expect(find.textContaining('Falta la ubicación de entrega'), findsOneWidget);
    expect(enviados, isEmpty);

    await tocar(tester, 'ar_visita');
    await tocar(tester, 'ar_enviar');

    expect(enviados.single.bodyFields['shipping_address'], '9.7,-63.1');
  });

  testWidgets('la guardada se puede cambiar', (tester) async {
    await abrir(tester, apiCon(_armar()));
    await tocar(tester, 'ar_cambiar');
    await tester.enterText(find.byKey(const ValueKey('ar_direccion')), '9.75,-63.18');
    await tocar(tester, 'ar_persona_78');

    await tocar(tester, 'ar_dejar');

    expect(enviados.single.bodyFields['shipping_address'], '9.75,-63.18');
  });

  testWidgets('un POP sale con quien lo pidió ya elegido', (tester) async {
    await abrir(tester, apiCon(_armar(pop: true, gente: [
      {'id': 80, 'nombre': 'Alexander Pérez', 'chofer': false, 'foto': null, 'vehiculo': null, 'rutas': []},
    ])));
    expect(find.text('Lo lleva quien lo pidió'), findsOneWidget);

    await tocar(tester, 'ar_enviar');

    expect(enviados.single.bodyFields['chofer_id'], '80');
  });

  testWidgets('si el servidor dice que no, lo dice y se queda en la pantalla', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') return respuestaJson({'success': 0, 'msg': 'Esa ruta ya no admite pedidos: crea una nueva.'});
      return respuestaJson(_armar());
    }));
    await abrir(tester, api);
    await tocar(tester, 'ar_persona_77');

    await tocar(tester, 'ar_dejar');

    expect(find.text('Esa ruta ya no admite pedidos: crea una nueva.'), findsOneWidget);
    expect(find.byType(ArmarRutaPantalla), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byKey(const ValueKey('ar_dejar'))).onPressed, isNotNull, reason: 'se puede volver a intentar');
  });
}
