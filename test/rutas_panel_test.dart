import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/rutas_panel.dart';
import 'package:chat_ghm/ui/rutas_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> _resumen(int id, String estado, String nombre, {Map<String, dynamic> mas = const {}}) => {
      'id': id,
      'estado': estado,
      'nombre': nombre,
      'paradas': 5,
      'hechas': 0,
      'entregadas': 0,
      'no_entregadas': 0,
      'devueltas': 0,
      'fecha': '05/11 11:00',
      ...mas,
    };

Map<String, dynamic> _paso() => {
      'clave': 'ruta',
      'titulo': 'Ruta de entrega',
      'ico': '🚚',
      'vistas': [
        {'clave': 'en_camino', 'nombre': 'En camino'},
        {'clave': 'entregados', 'nombre': 'Entregados', 'hecho': true},
      ],
    };

Map<String, dynamic> _verificacion({bool conRutas = true}) => {
      'clave': 'verificacion',
      'titulo': 'Verificación',
      'ico': '🔍',
      'vistas': [
        {'clave': 'por_verificar', 'nombre': 'Por verificar'},
        if (conRutas) {'clave': 'por_asignar', 'nombre': 'Por asignar'},
        {'clave': 'verificados', 'nombre': 'Verificados', 'hecho': true},
      ],
    };

/// «Ruta de entrega» por chofer (`App\Entregas\Panel`): quien ve todo, a los choferes; cada chofer, sus rutas.
void main() {
  late List<String> pedidos;
  late bool todos;

  Api api() => Api(cliente: MockClient((r) async {
        pedidos.add('${r.url.path}?${r.url.query}');
        if (r.url.path.endsWith('/rutas/panel')) {
          if (todos && !r.url.queryParameters.containsKey('chofer')) {
            return respuestaJson({
              'success': 1,
              'todos': true,
              'choferes': [
                {
                  'id': 77,
                  'nombre': 'Luis Gómez',
                  'foto': null,
                  'vehiculo': {'placa': 'A12BC3D', 'nombre': 'Chevrolet NPR'},
                  'hoy': 3,
                  'rutas': [
                    _resumen(55, 'en_curso', 'En curso', mas: {'hechas': 3, 'entregadas': 3}),
                  ],
                },
                {'id': 79, 'nombre': 'Ana Pérez', 'foto': null, 'vehiculo': null, 'hoy': 0, 'rutas': []},
              ],
            });
          }
          return respuestaJson({
            'success': 1,
            'todos': false,
            'chofer': 'Luis Gómez',
            'rutas': [
              _resumen(58, 'cerrada', 'Sin aceptar'),
              _resumen(44, 'terminada', 'Terminada', mas: {'hechas': 5, 'entregadas': 4, 'devueltas': 1, 'fecha': '04/11 16:20'}),
            ],
          });
        }
        if (r.url.path.contains('/rutas/')) {
          return respuestaJson({
            'success': 1,
            'ruta': {
              'id': 58,
              'estado': 'cerrada',
              'mia': !todos,
              'chofer': 'Luis Gómez',
              'salida': {'nombre': 'GHMOIL'},
              'lista': [
                {'id': 21, 'pedido': 421, 'estado': 'pendiente', 'cliente': 'El Tornillo', 'fotos': {}, 'lineas': []},
              ],
            },
          });
        }
        return respuestaJson({'success': true, 'pedidos': [], 'hay_mas': false, 'conteos': {}});
      }));

  setUp(() {
    pedidos = [];
    todos = true;
  });

  Future<void> abrir(WidgetTester tester, Widget Function() pantalla) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (c, hijo) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: hijo!),
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => pantalla())),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String clave) async {
    await tester.tap(find.byKey(ValueKey(clave)));
    await tester.pumpAndSettle();
  }

  Widget panel() => Scaffold(body: ListView(children: [PanelDeRutas(api: api())]));

  test('la cuenta de una ruta dice lo que pasó', () {
    expect(cuentaDeRuta({'paradas': 5, 'hechas': 0}), '5 entregas');
    expect(cuentaDeRuta({'paradas': 1, 'hechas': 0}), '1 entrega');
    expect(cuentaDeRuta({'paradas': 5, 'hechas': 4, 'entregadas': 2, 'no_entregadas': 1, 'devueltas': 1}), '2 de 5 entregas · 1 sin entregar · 1 devuelta');
  });

  testWidgets('quien ve todo ve a los choferes con su vehículo, sus rutas y lo de hoy', (tester) async {
    await abrir(tester, panel);

    expect(find.text('Luis Gómez'), findsOneWidget);
    expect(find.text('Chevrolet NPR · A12BC3D'), findsOneWidget);
    // Una ficha por estado con su cuenta (12 nov 2026), con el nombre de lo que le falta aunque el servidor diga otro.
    expect(find.text('Por entregar · 1'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Sin ruta activa'), findsOneWidget);
  });

  testWidgets('al abrir un chofer salen sus rutas, y las de otro se leen sin poder llevarlas', (tester) async {
    await abrir(tester, panel);

    await tocar(tester, 'rp_chofer_77');
    expect(pedidos.last, contains('chofer=77'));
    // Un servidor sin las señas: los grupos sí, y cada tarjeta como en la 0.9.36.
    expect(find.text('Por aceptar'), findsOneWidget);
    expect(find.text('Terminadas'), findsOneWidget);
    expect(find.text('4 de 5 entregas · 1 devuelta'), findsOneWidget);

    await tocar(tester, 'rp_ruta_58');
    expect(find.text('Ruta de Luis Gómez'), findsOneWidget);
    expect(find.byKey(const ValueKey('ll_atender')), findsNothing, reason: 'no es su llamada');
    expect(find.byKey(const ValueKey('mr_atender')), findsNothing);
  });

  testWidgets('el chofer ve sus rutas, y la que está sin atender abre la llamada', (tester) async {
    todos = false;
    await abrir(tester, panel);

    expect(find.text('Sin aceptar'), findsOneWidget);
    await tocar(tester, 'rp_ruta_58');

    expect(find.byKey(const ValueKey('ll_atender')), findsOneWidget);
  });

  group('el paso', () {
    Map<String, dynamic> inicio(Map<String, dynamic>? panel) => {'rutas_panel': panel, 'periodos': [], 'conteos': {}, 'dias_hechos': 45, 'conv_propia': 0};

    testWidgets('con panel abre en las rutas, sin buscador y con solo las listas que le quedan', (tester) async {
      await abrir(
        tester,
        () => ProcesoPasoPantalla(api: api(), paso: _paso(), inicio: inicio({'todos': true, 'vistas': ['en_camino']})),
      );

      expect(find.text('Rutas'), findsOneWidget);
      expect(find.text('En camino'), findsOneWidget);
      expect(find.text('Entregados'), findsNothing);
      expect(find.text('Luis Gómez'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(pedidos.where((p) => p.contains('/proceso/datos')), isEmpty, reason: 'las rutas no piden pedidos');

      await tester.tap(find.text('En camino'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(pedidos.last, contains('vista=en_camino'));
    });

    testWidgets('a quien solo lleva rutas no le salen pestañas', (tester) async {
      todos = false;
      await abrir(tester, () => ProcesoPasoPantalla(api: api(), paso: _paso(), inicio: inicio({'todos': false, 'vistas': []})));

      expect(find.text('Rutas'), findsNothing);
      expect(find.text('Sin aceptar'), findsOneWidget);
    });

    testWidgets('sin panel, el paso sigue como estaba', (tester) async {
      await abrir(tester, () => ProcesoPasoPantalla(api: api(), paso: _paso(), inicio: inicio(null)));

      expect(find.text('Rutas'), findsNothing);
      expect(find.text('En camino'), findsOneWidget);
      expect(find.text('Entregados'), findsOneWidget);
      expect(pedidos.last, contains('vista=en_camino'));
    });
  });

  group('verificar y armar la ruta', () {
    late List<String> escritos;

    Map<String, dynamic> inicio({Map<String, dynamic> conteos = const {}}) => {'rutas_panel': null, 'periodos': [], 'conteos': conteos, 'dias_hechos': 45, 'conv_propia': 0};

    Api apiDelPaso({int abiertas = 0}) => Api(cliente: MockClient((r) async {
          pedidos.add('${r.url.path}?${r.url.query}');
          if (r.method == 'POST') {
            escritos.add(r.url.path);
            return respuestaJson({'success': 1, 'msg': 'Salida aprobada.'});
          }
          if (r.url.path.endsWith('/proceso/datos')) {
            final asignar = r.url.queryParameters['vista'] == 'por_asignar';
            return respuestaJson({
              'success': true,
              'pedidos': [
                {'id': 442, 'folio': '2026/0442', 'cliente': 'Julio Vicente', 'estado': asignar ? 'verificado' : 'apartado', 'acciones': asignar ? ['ruta', 'armar_ruta'] : ['verificar'], 'fotos': {}},
              ],
              'hay_mas': false,
              'conteos': {},
              'rutas_abiertas': asignar ? abiertas : 0,
            });
          }
          if (r.url.path.contains('/rutas/pedido/')) {
            return respuestaJson({
              'success': 1,
              'pedido': {'id': 442, 'folio': '2026/0442'},
              'pop': false,
              'entrega': {'guardada': 'https://maps.app.goo.gl/abc', 'mapa': 'https://maps.app.goo.gl/abc'},
              'gente': [
                if (abiertas > 0)
                  {
                    'id': 77,
                    'nombre': 'Luis Gómez',
                    'chofer': true,
                    'foto': null,
                    'vehiculo': null,
                    'rutas': [
                      {'id': 9, 'estado': 'abierta', 'nombre': 'Abierta', 'paradas': 3, 'se_puede_sumar': true, 'clientes': []},
                    ],
                  },
              ],
            });
          }
          return respuestaJson({
            'success': true,
            'id': 442,
            'status': 'apartado',
            'resumen': {'subtotal': 100, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 100, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': null},
            'lineas': [
              {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 50, 'subtotal': 100, 'apartado': false, 'ok': false, 'nota': ''},
            ],
            'historial': [],
            'fotos': {},
            'acciones': ['verificar'],
          });
        }));

    setUp(() => escritos = []);

    Future<void> aprobar(WidgetTester tester) async {
      await tester.tap(find.text('🔍 Verificar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar todo'));
      await tester.pump();
      await tester.tap(find.text('✓ Aprobar salida'));
      await tester.pumpAndSettle();
    }

    testWidgets('al aprobar la salida siguen las opciones de la ruta, y se puede dejar para después', (tester) async {
      await abrir(tester, () => ProcesoPasoPantalla(api: apiDelPaso(), paso: _verificacion(), inicio: inicio()));
      await aprobar(tester);

      expect(escritos.single, endsWith('/sales-order/442/verificar'));
      expect(find.text('Armar ruta · 2026/0442'), findsOneWidget);
      expect(find.text('✓ Pedido verificado'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ar_despues')));
      await tester.pumpAndSettle();

      expect(find.text('🔍 Verificación'), findsOneWidget);
      expect(escritos, hasLength(1), reason: 'después no arma nada');
    });

    testWidgets('con un servidor sin rutas vuelve a la lista', (tester) async {
      await abrir(tester, () => ProcesoPasoPantalla(api: apiDelPaso(), paso: _verificacion(conRutas: false), inicio: inicio()));
      await aprobar(tester);

      expect(find.text('🔍 Verificación'), findsOneWidget);
      expect(find.text('✓ Pedido verificado'), findsNothing);
    });

    testWidgets('sin nada por revisar abre en lo que falta por asignar', (tester) async {
      final conteos = {
        'verificacion': {'por_verificar': 0, 'por_asignar': 3},
      };
      await abrir(tester, () => ProcesoPasoPantalla(api: apiDelPaso(), paso: _verificacion(), inicio: inicio(conteos: conteos)));

      expect(pedidos.last, contains('vista=por_asignar'));
    });

    testWidgets('con una ruta abierta el pedido ofrece asignarse a ella; sin ninguna, no', (tester) async {
      final conteos = {
        'verificacion': {'por_verificar': 0, 'por_asignar': 1},
      };
      await abrir(tester, () => ProcesoPasoPantalla(api: apiDelPaso(abiertas: 1), paso: _verificacion(), inicio: inicio(conteos: conteos)));

      await tester.tap(find.text('➕ Asignar a ruta existente'));
      await tester.pumpAndSettle();

      expect(find.text('Asignar a ruta · 2026/0442'), findsOneWidget);
      expect(find.text('¿A qué ruta va?'), findsOneWidget);
    });

    testWidgets('sin rutas abiertas solo se arma una', (tester) async {
      final conteos = {
        'verificacion': {'por_verificar': 0, 'por_asignar': 1},
      };
      await abrir(tester, () => ProcesoPasoPantalla(api: apiDelPaso(), paso: _verificacion(), inicio: inicio(conteos: conteos)));

      expect(find.text('🚚 Armar ruta'), findsOneWidget);
      expect(find.text('➕ Asignar a ruta existente'), findsNothing);
    });

    test('el número del botón cuenta lo que espera a quien mira', () {
      final mias = {'rutas_panel': {'todos': false, 'vistas': []}, 'mis_rutas': [{'id': 1}, {'id': 2}]};
      expect(esperanEnElPaso(_verificacion(), {'por_verificar': 2, 'por_asignar': 3}, const {}), 5);
      expect(esperanEnElPaso(_paso(), {'en_camino': 9}, mias), 2, reason: 'sin listas, sus rutas');
      expect(esperanEnElPaso(_paso(), {'en_camino': 9}, const {}), 9, reason: 'sin panel, la primera lista');
    });
  });
}
