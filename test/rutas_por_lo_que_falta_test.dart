import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/llamada_ruta.dart';
import 'package:chat_ghm/pantallas/mi_ruta.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/rutas_panel.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/rutas_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Los nombres de `Ruta::NOMBRES`, como los manda el servidor.
const _nombres = {'cerrada': 'Por aceptar', 'aceptada': 'Por cargar', 'en_curso': 'Por entregar', 'abierta': 'Abierta', 'terminada': 'Terminada'};

const _yaCargo = 'Ya recibió mercancía de esta ruta: no se le puede cambiar el chofer.';
const _yaSalio = 'Ya salió con la mercancía: no se le puede cambiar el chofer.';
const _paso = 'La ruta pasó a Luis Enrique Martínez: le llega para que la acepte.';

/// Una ruta como `Recorrido::resumen` con sus señas (`Recorrido::senas`, 12 nov 2026).
Map<String, dynamic> _ruta(
  int id,
  String estado, {
  List<String> clientes = const ['MINI MARKET HILSAR CA'],
  List<String> facturas = const ['126767'],
  List<String> folios = const [],
  int paradas = 1,
  String asignada = '12/11 09:28',
  bool? cambia,
  Map<String, dynamic> mas = const {},
}) =>
    {
      'id': id,
      'estado': estado,
      'nombre': _nombres[estado],
      'paradas': paradas,
      'hechas': 0,
      'cargadas': 0,
      'entregadas': 0,
      'no_entregadas': 0,
      'devueltas': 0,
      'cerrada_en': '2026-11-12 09:28',
      'fecha': '12/11 09:28',
      'clientes': clientes,
      'facturas': facturas,
      'folios': folios,
      'asigno': 'Zoar Rollings',
      'asignada': asignada,
      'cambia_chofer': cambia ?? const ['cerrada', 'aceptada', 'abierta'].contains(estado),
      ...mas,
    };

/// Las rutas de Lucas, como en la captura de la web (`k7_rutas_de_lucas.png`).
List<Map<String, dynamic>> _deLucas() => [
      _ruta(58, 'cerrada', clientes: ['AUTOREPUESTOS EL TIGRE', 'LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.'], facturas: ['126801', '126802'], paradas: 2, asignada: '12/11 11:00'),
      _ruta(59, 'cerrada', facturas: ['126564'], asignada: '12/11 10:57'),
      _ruta(60, 'aceptada',
          clientes: ['LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.', 'AUTOREPUESTOS EL TIGRE', 'MINI MARKET HILSAR CA'],
          facturas: ['126810', '126811', '126812'],
          paradas: 3,
          cambia: false,
          mas: {'cargadas': 1}),
      _ruta(61, 'aceptada'),
      _ruta(62, 'en_curso',
          clientes: ['LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.', 'MINI MARKET HILSAR CA', 'AUTOREPUESTOS EL TIGRE'],
          facturas: ['126701', '126702', '126703'],
          paradas: 3,
          mas: {'hechas': 2, 'entregadas': 1, 'no_entregadas': 1}),
      _ruta(63, 'abierta', clientes: ['LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.'], facturas: [], folios: ['2026/0499']),
      _ruta(44, 'terminada',
          clientes: ['MINI MARKET HILSAR CA', 'AUTOREPUESTOS EL TIGRE'],
          facturas: ['126650', '126651'],
          paradas: 2,
          cambia: false,
          mas: {'hechas': 2, 'entregadas': 1, 'devueltas': 1, 'fecha': '12/11 10:58'}),
    ];

/// A quién se le puede pasar la ruta 61 (`CambioDeChofer::candidatos`): los choferes primero, sin quien ya la lleva.
List<Map<String, dynamic>> _gente() => [
      {
        'id': 90,
        'nombre': 'Luis Maurera',
        'chofer': true,
        'foto': null,
        'vehiculo': null,
        'rutas': [
          {'id': 70, 'estado': 'en_curso', 'nombre': 'Por entregar', 'paradas': 3, 'se_puede_sumar': false, 'clientes': []},
        ],
      },
      {
        'id': 91,
        'nombre': 'Luis Enrique Martínez',
        'chofer': true,
        'foto': null,
        'vehiculo': {'placa': 'A12BC3D', 'nombre': 'Chevrolet NPR', 'tipo': 'camion', 'color': 'blanco'},
        'rutas': [
          {'id': 71, 'estado': 'cerrada', 'nombre': 'Por aceptar', 'paradas': 1, 'se_puede_sumar': false, 'clientes': []},
          {'id': 72, 'estado': 'aceptada', 'nombre': 'Por cargar', 'paradas': 2, 'se_puede_sumar': false, 'clientes': []},
          {'id': 73, 'estado': 'cerrada', 'nombre': 'Por aceptar', 'paradas': 1, 'se_puede_sumar': false, 'clientes': []},
        ],
      },
      {'id': 92, 'nombre': 'Ana Pérez', 'chofer': false, 'foto': null, 'vehiculo': null, 'rutas': []},
    ];

/// «Las rutas por lo que les falta, y el cambio de chofer» (`docs/modulos.md`, 12 nov 2026): los grupos por estado, las
/// señas de cada ruta, la lista de choferes por estado, la llamada que dice a quién va, el detalle de una ruta ajena y la
/// pantalla de cambiar el chofer. Y un servidor sin las claves nuevas, que se ve como en la 0.9.36.
void main() {
  late List<http.Request> pedidos;
  late List<Map<String, dynamic>> deLucas;
  late Map<String, dynamic> detalle;
  late Map<String, dynamic> misRutas;

  /// La hoja de cambiar: `null`, la de siempre; un número, ese código de error.
  late int? choferEstado;
  late String? noCambiaPor;

  /// Lo que contesta pasar la ruta: `null`, que sí.
  late String? rechazo;

  /// Quien mira arma rutas (`Panel::veATodos`): el panel le enseña los choferes. Si no, sus rutas.
  late bool todos;

  Api api() => Api(cliente: MockClient((r) async {
        pedidos.add(r);
        final p = r.url.path;
        if (r.method == 'POST' && p.endsWith('/rutas/61/chofer')) {
          if (rechazo != null) {
            // Mientras tanto el chofer recibió mercancía: la hoja, al volver a leer, ya dice que no se puede.
            noCambiaPor = rechazo;
            return respuestaJson({'success': 0, 'msg': rechazo});
          }
          deLucas.removeWhere((x) => x['id'] == 61);
          return respuestaJson({'success': 1, 'msg': _paso, 'ruta': _ruta(61, 'cerrada')});
        }
        if (p.endsWith('/rutas/61/chofer')) {
          if (choferEstado != null) return respuestaJson({'message': 'No tienes permiso para armar rutas.'}, choferEstado!);
          return respuestaJson({
            'success': 1,
            'ruta': {..._ruta(61, 'aceptada'), 'chofer': 'Lucas Hernández'},
            'no_cambia_por': noCambiaPor,
            'gente': _gente(),
          });
        }
        if (p.endsWith('/rutas/panel')) {
          if (r.url.queryParameters['chofer'] == '77' || !todos) return respuestaJson({'success': 1, 'todos': false, 'chofer': 'Lucas Hernández', 'rutas': deLucas});
          return respuestaJson({
            'success': 1,
            'todos': true,
            'choferes': [
              {
                'id': 77,
                'nombre': 'Lucas Hernández',
                'foto': null,
                'vehiculo': null,
                'hoy': 3,
                // En la lista de choferes solo se cuentan: sin señas (`resumen($r, [])`).
                'rutas': [
                  for (final x in deLucas.where((x) => x['estado'] != 'terminada'))
                    {'id': x['id'], 'estado': x['estado'], 'nombre': x['nombre'], 'paradas': x['paradas']},
                ],
              },
              {'id': 79, 'nombre': 'Ana Pérez', 'foto': null, 'vehiculo': null, 'hoy': 0, 'rutas': []},
            ],
          });
        }
        if (p.endsWith('/proceso/inicio')) return respuestaJson(misRutas);
        if (p.endsWith('/posicion')) return respuestaJson({'success': 1, 'posicion': null});
        if (RegExp(r'/rutas/\d+$').hasMatch(p)) {
          if (choferEstado == 403 && detalle['estado'] == 'cerrada') return respuestaJson({'message': 'Esa ruta no es tuya.'}, 403);
          return respuestaJson({'success': 1, 'ruta': detalle});
        }
        return respuestaJson({'success': 1});
      }));

  setUp(() {
    Apariencia.instancia.reiniciar();
    pedidos = [];
    deLucas = _deLucas();
    choferEstado = null;
    noCambiaPor = null;
    rechazo = null;
    todos = true;
    detalle = {
      ..._ruta(61, 'aceptada'),
      'mia': false,
      'arma': true,
      'no_cambia_por': null,
      'chofer': 'Lucas Hernández',
      'chofer_id': 77,
      'salida': {'nombre': 'GHMOIL'},
      'mapa': {},
      'lista': [
        {'id': 21, 'pedido': 421, 'estado': 'pendiente', 'cliente': 'MINI MARKET HILSAR CA', 'direccion': 'Av. Bolívar', 'fotos': {}, 'lineas': []},
      ],
    };
    misRutas = {'ok': true, 'pasos': [], 'devoluciones': null, 'conteos': {}, 'mis_rutas': []};
  });

  Future<void> abrir(WidgetTester tester, Widget Function() pantalla, {double alto = 1200}) async {
    tester.view.physicalSize = Size(800, alto);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      // Sin las ondas de la llamada, que no terminan nunca.
      builder: (c, hijo) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: hijo!),
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => pantalla())),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Finder clave(String k) => find.byKey(ValueKey(k));
  Finder en(String tarjeta, String texto) => find.descendant(of: clave(tarjeta), matching: find.text(texto));
  double arriba(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;
  FilledButton pasar(WidgetTester tester) => tester.widget<FilledButton>(clave('cc_pasar'));

  group('las señas', () {
    test('se dicen como en la web', () {
      expect(documentosDeRuta({'facturas': ['126767']}), 'Factura 126767');
      expect(documentosDeRuta({'facturas': ['1', '2', '3', '4', '5']}), 'Facturas 1, 2, 3 y 2 más');
      expect(documentosDeRuta({'facturas': [], 'folios': ['2026/0499']}), 'Pedido 2026/0499', reason: 'sin factura, sus pedidos');
      expect(documentosDeRuta({'facturas': [], 'folios': ['2026/0499', '2026/0495']}), 'Pedidos 2026/0499, 2026/0495');
      expect(documentosDeRuta({}), '');

      final r = {'clientes': ['A', 'B, C.A.', 'C', 'D']};
      expect(clientesDeRuta(r, 2, '\n'), 'A\nB, C.A.\ny 2 clientes más', reason: 'cada cliente en su línea: la coma es de «C.A.»');
      expect(clientesDeRuta({'clientes': ['A', 'B']}, 1, ' · '), 'A · y 1 cliente más');

      expect(asignoDeRuta({'asigno': 'Zoar Rollings', 'asignada': '12/11 09:28'}), 'Asignó Zoar Rollings · 12/11 09:28');
      expect(asignoDeRuta({'asigno': null, 'asignada': '12/11 09:28'}), '12/11 09:28');
      expect(asignoDeRuta({}), '');

      expect(avanceDeRuta({'estado': 'cerrada', 'paradas': 2}), ('2', 'entregas'));
      expect(avanceDeRuta({'estado': 'cerrada', 'paradas': 1}), ('1', 'entrega'));
      expect(avanceDeRuta({'estado': 'aceptada', 'paradas': 3, 'cargadas': 1}), ('1/3', 'cargados'));
      expect(avanceDeRuta({'estado': 'aceptada', 'paradas': 1, 'cargadas': 0}), ('0/1', 'cargado'));
      expect(avanceDeRuta({'estado': 'en_curso', 'paradas': 3, 'entregadas': 1}), ('1/3', 'entregadas'));
      expect(avanceDeRuta({'estado': 'terminada', 'paradas': 1, 'entregadas': 1}), ('1/1', 'entregada'));

      final rutas = [
        for (final e in ['cerrada', 'aceptada', 'cerrada', 'abierta', 'terminada']) {'estado': e},
      ];
      expect(cargaDe(rutas), '2 por aceptar · 1 por cargar · 1 abierta', reason: 'en el orden del proceso, sin las terminadas');
      expect(cargaDe(const []), 'Sin rutas activas');
      expect(cuentasDeRutas(rutas), [('cerrada', 2), ('aceptada', 1), ('abierta', 1)]);

      expect(nombreDeRuta({'estado': 'aceptada'}), 'Por cargar', reason: 'sin nombre, el de `Ruta::NOMBRES`');
      expect(nombreDeRuta({'estado': 'aceptada', 'nombre': 'Aceptada'}), 'Aceptada', reason: 'el del servidor manda');
    });

    test('cada grupo se lee de día y de noche, y la cuenta en blanco sobre su color', () {
      for (final noche in [false, true]) {
        Apariencia.instancia.ponerModo(noche ? 'nocturno' : 'diurno');
        for (final e in [...ordenDeRutas, 'terminada']) {
          final t = tocaDe(e);
          final fondo = pal.claro(t.velo);
          expect(Paleta.contraste(pal.oscuro(t.tono), fondo), greaterThanOrEqualTo(4.5), reason: '$e ${noche ? 'de noche' : 'de día'}: el nombre');
          expect(Paleta.contraste(pal.oscuro(t.tono2), fondo), greaterThanOrEqualTo(4.5), reason: '$e: la ayuda y lo de la derecha');
          expect(Paleta.contraste(Colors.white, t.lleno), greaterThanOrEqualTo(4.5), reason: '$e: la cuenta');
        }
      }
      Apariencia.instancia.reiniciar();
    });
  });

  testWidgets('quien arma rutas ve las de un chofer por lo que les falta, con sus señas y «Cambiar chofer»', (tester) async {
    await abrir(tester, () => RutasDeChoferPantalla(api: api(), choferId: 77, nombre: 'Lucas Hernández'), alto: 2600);

    // Los grupos, en el orden en que le tocan, y las terminadas al final.
    final grupos = ['rp_grupo_cerrada', 'rp_grupo_aceptada', 'rp_grupo_en_curso', 'rp_grupo_abierta'];
    for (var i = 1; i < grupos.length; i++) {
      expect(arriba(tester, clave(grupos[i - 1])), lessThan(arriba(tester, clave(grupos[i]))));
    }
    expect(arriba(tester, clave('rp_grupo_abierta')), lessThan(arriba(tester, find.text('Terminadas'))));
    // A quien mira las de otro se le dice en qué va él.
    expect(find.text('Todavía no las acepta.'), findsOneWidget);
    expect(find.text('Aceptadas: falta que reciba la mercancía.'), findsOneWidget);
    expect(find.text('Ya cargó: va entregando.'), findsOneWidget);
    expect(find.text('Aún admiten pedidos: no le han llegado.'), findsOneWidget);
    expect(find.text('Toca una para aceptarla.'), findsNothing);
    expect(find.descendant(of: clave('rp_grupo_cerrada'), matching: find.text('2')), findsOneWidget, reason: 'su cuenta');
    expect(find.descendant(of: clave('rp_grupo_abierta'), matching: find.text('Abiertas')), findsOneWidget);

    // Cada ruta: a quién va, con qué facturas, quién la asignó y cuánto lleva.
    expect(en('rp_ruta_58', 'AUTOREPUESTOS EL TIGRE'), findsOneWidget);
    expect(en('rp_ruta_58', 'LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.'), findsOneWidget);
    expect(en('rp_ruta_58', 'Facturas 126801, 126802'), findsOneWidget);
    expect(en('rp_ruta_58', 'Asignó Zoar Rollings · 12/11 11:00'), findsOneWidget);
    expect(en('rp_ruta_58', '2'), findsOneWidget);
    expect(en('rp_ruta_58', 'entregas'), findsOneWidget);
    expect(en('rp_ruta_60', 'y 1 cliente más'), findsOneWidget, reason: 'dos clientes, y cuántos más');
    expect(en('rp_ruta_60', 'Facturas 126810, 126811, 126812'), findsOneWidget);
    expect(en('rp_ruta_60', '1/3'), findsOneWidget);
    expect(en('rp_ruta_60', 'cargados'), findsOneWidget);
    expect(en('rp_ruta_61', '0/1'), findsOneWidget);
    expect(en('rp_ruta_61', 'cargado'), findsOneWidget);
    expect(en('rp_ruta_62', '1/3'), findsOneWidget);
    expect(en('rp_ruta_62', 'entregadas'), findsOneWidget);
    expect(en('rp_ruta_62', '1 sin entregar'), findsOneWidget, reason: 'lo que no se entregó va marcado');
    expect(en('rp_ruta_63', 'Pedido 2026/0499'), findsOneWidget, reason: 'sin factura todavía, su pedido');
    expect(en('rp_ruta_44', 'Terminó el 12/11 10:58'), findsOneWidget);
    expect(en('rp_ruta_44', '↩ 1 devuelta'), findsOneWidget);
    expect(en('rp_ruta_44', '1/2'), findsOneWidget);
    expect(find.textContaining('sale de'), findsNothing, reason: 'de dónde sale es para quien la lleva');

    // «Cambiar chofer» solo en las que aún no han recibido mercancía.
    for (final id in [58, 59, 61, 63]) {
      expect(clave('rp_cambiar_$id'), findsOneWidget, reason: 'la $id se puede pasar');
    }
    for (final id in [60, 62, 44]) {
      expect(clave('rp_cambiar_$id'), findsNothing, reason: 'la $id ya cargó, va entregando o terminó');
    }
  });

  testWidgets('el chofer ve las suyas con lo que le toca hacer, y sin «Cambiar chofer»', (tester) async {
    // Un chofer no ve a los demás: el panel le contesta sus rutas (sin las abiertas, que aún no le llegan).
    todos = false;
    deLucas.removeWhere((x) => x['estado'] == 'abierta');
    await abrir(tester, () => Scaffold(body: ListView(children: [PanelDeRutas(api: api())])), alto: 2600);

    expect(find.text('Toca una para aceptarla.'), findsOneWidget);
    expect(find.text('Ve al almacén a recibir la mercancía.'), findsOneWidget);
    expect(find.text('Ya llevas la mercancía: ve a entregar.'), findsOneWidget);
    expect(find.text('Todavía no las acepta.'), findsNothing);
    expect(find.text('Cambiar chofer'), findsNothing, reason: 'sus rutas no se las cambia él');
  });

  testWidgets('en la lista de choferes, una ficha por estado con su cuenta', (tester) async {
    await abrir(tester, () => Scaffold(body: ListView(children: [PanelDeRutas(api: api())])));

    expect(find.text('Por aceptar · 2'), findsOneWidget);
    expect(find.text('Por cargar · 2'), findsOneWidget);
    expect(find.text('Por entregar · 1'), findsOneWidget);
    expect(find.text('Abiertas · 1'), findsOneWidget);
    expect(find.text('Sin ruta activa'), findsOneWidget, reason: 'Ana no lleva ninguna');
    expect(find.textContaining('MINI MARKET'), findsNothing, reason: 'las señas se ven al abrir al chofer');
  });

  testWidgets('sin las claves nuevas la tarjeta sale como en la 0.9.36, y sin botón', (tester) async {
    deLucas = [
      {'id': 58, 'estado': 'cerrada', 'nombre': 'Sin aceptar', 'paradas': 5, 'hechas': 0, 'entregadas': 0, 'no_entregadas': 0, 'devueltas': 0, 'fecha': '05/11 11:00'},
      {'id': 44, 'estado': 'terminada', 'nombre': 'Terminada', 'paradas': 5, 'hechas': 5, 'entregadas': 4, 'no_entregadas': 0, 'devueltas': 1, 'fecha': '04/11 16:20'},
    ];
    await abrir(tester, () => RutasDeChoferPantalla(api: api(), choferId: 77, nombre: 'Lucas Hernández'));

    expect(en('rp_ruta_58', 'Sin aceptar'), findsOneWidget);
    expect(en('rp_ruta_58', '5 entregas'), findsOneWidget);
    expect(en('rp_ruta_44', '04/11 16:20'), findsOneWidget);
    expect(en('rp_ruta_44', '4 de 5 entregas · 1 devuelta'), findsOneWidget);
    expect(find.text('Cambiar chofer'), findsNothing);
    expect(find.textContaining('Asignó'), findsNothing);

    // Y su detalle, sin `arma` ni quién la asignó, se ve como antes.
    detalle = {
      for (final e in detalle.entries)
        if (!const ['clientes', 'facturas', 'folios', 'asigno', 'asignada', 'cambia_chofer', 'arma', 'no_cambia_por', 'chofer_id'].contains(e.key)) e.key: e.value,
    };
    await tocar(tester, clave('rp_ruta_58'));
    expect(find.text('Ruta de Lucas Hernández'), findsOneWidget);
    expect(clave('mr_lleva'), findsNothing);
  });

  group('cambiar el chofer', () {
    Future<void> abrirHoja(WidgetTester tester) async {
      await abrir(tester, () => RutasDeChoferPantalla(api: api(), choferId: 77, nombre: 'Lucas Hernández'), alto: 2600);
      await tocar(tester, clave('rp_cambiar_61'));
    }

    testWidgets('dice cuál es, elige entre los choferes y pasa la ruta; la lista se pone al día', (tester) async {
      await abrirHoja(tester);

      expect(find.text('Cambiar chofer'), findsOneWidget);
      expect(find.text('Por cargar'), findsOneWidget);
      expect(find.text('MINI MARKET HILSAR CA'), findsOneWidget);
      expect(find.text('Factura 126767 · La lleva Lucas Hernández'), findsOneWidget);
      expect(find.text('¿Quién la lleva ahora?'), findsOneWidget);
      // Los choferes, con su vehículo y lo que ya llevan; los demás, plegados.
      expect(find.text('Luis Maurera'), findsOneWidget);
      expect(find.text('1 por entregar'), findsOneWidget);
      expect(find.text('Chevrolet NPR · A12BC3D'), findsOneWidget);
      expect(find.text('2 por aceptar · 1 por cargar'), findsOneWidget);
      expect(find.text('▸ Otros usuarios · 1'), findsOneWidget);
      expect(find.text('Ana Pérez'), findsNothing);
      expect(find.text('Le llega como una ruta nueva, para que la acepte, y Lucas Hernández deja de verla.'), findsOneWidget);
      // Sin elegir, apagado.
      expect(find.text('Elige quién la lleva'), findsOneWidget);
      expect(pasar(tester).onPressed, isNull);

      await tocar(tester, find.text('▸ Otros usuarios · 1'));
      expect(find.text('Ana Pérez'), findsOneWidget);
      expect(find.text('Sin rutas activas'), findsOneWidget);

      await tocar(tester, clave('cc_persona_91'));
      expect(find.text('Pasar la ruta a Luis Enrique Martínez'), findsOneWidget);
      expect(pasar(tester).onPressed, isNotNull);

      final antes = pedidos.where((r) => r.url.queryParameters['chofer'] == '77').length;
      await tocar(tester, clave('cc_pasar'));

      final enviado = pedidos.lastWhere((r) => r.method == 'POST');
      expect(enviado.url.path, endsWith('/mi-panel/rutas/61/chofer'));
      expect(enviado.bodyFields, {'chofer_id': '91'});
      expect(find.text('Cambiar chofer'), findsWidgets, reason: 'el botón de las otras rutas');
      expect(clave('cc_pasar'), findsNothing, reason: 'la hoja se cerró');
      expect(find.text(_paso), findsOneWidget, reason: 'lo que dijo el servidor');
      expect(pedidos.where((r) => r.url.queryParameters['chofer'] == '77').length, antes + 1, reason: 'la lista se vuelve a pedir');
      expect(clave('rp_ruta_61'), findsNothing, reason: 'ya no es de Lucas');
    });

    testWidgets('quien se elige entre los otros deja la lista abierta', (tester) async {
      await abrirHoja(tester);
      await tocar(tester, find.text('▸ Otros usuarios · 1'));
      await tocar(tester, clave('cc_persona_92'));

      expect(find.text('▾ Otros usuarios · 1'), findsOneWidget);
      await tocar(tester, find.text('▾ Otros usuarios · 1'));
      expect(find.text('Ana Pérez'), findsOneWidget, reason: 'no se esconde lo elegido');
      expect(find.text('Pasar la ruta a Ana Pérez'), findsOneWidget);
    });

    testWidgets('si el servidor dice que no, lo dice, deja la hoja abierta y la vuelve a leer', (tester) async {
      rechazo = _yaCargo;
      await abrirHoja(tester);
      await tocar(tester, clave('cc_persona_90'));
      await tocar(tester, clave('cc_pasar'));

      expect(find.text('Cambiar chofer'), findsOneWidget, reason: 'sigue en la hoja');
      // El aviso de abajo y, al volver a leerla, el motivo en lugar de la lista.
      expect(find.text(_yaCargo), findsNWidgets(2));
      expect(clave('cc_no_se_puede'), findsOneWidget);
      expect(clave('cc_pasar'), findsNothing);
      expect(pedidos.where((r) => r.url.path.endsWith('/rutas/61/chofer') && r.method == 'GET').length, 2);
    });

    testWidgets('una ruta que ya no se puede pasar dice por qué, sin lista ni botón', (tester) async {
      noCambiaPor = _yaSalio;
      await abrirHoja(tester);

      expect(find.text(_yaSalio), findsOneWidget);
      expect(find.text('¿Quién la lleva ahora?'), findsNothing);
      expect(clave('cc_pasar'), findsNothing);
    });

    testWidgets('a quien no arma rutas, el 403 lo dice y no ofrece reintentar', (tester) async {
      choferEstado = 403;
      await abrirHoja(tester);

      expect(find.text('No tienes permiso para armar rutas.'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(clave('cc_pasar'), findsNothing);
    });
  });

  group('el detalle de una ruta ajena', () {
    Future<void> abrirDetalle(WidgetTester tester) => abrir(tester, () => MiRutaPantalla(api: api(), rutaId: 61));

    testWidgets('dice en qué va y quién la asignó, y quien arma rutas se la pasa a otro', (tester) async {
      await abrirDetalle(tester);

      expect(find.text('Ruta de Lucas Hernández'), findsOneWidget);
      expect(find.descendant(of: clave('mr_lleva'), matching: find.text('Por cargar')), findsOneWidget);
      expect(find.text('Asignó Zoar Rollings · 12/11 09:28'), findsOneWidget);

      await tocar(tester, clave('mr_cambiar_chofer'));
      await tocar(tester, clave('cc_persona_91'));
      await tocar(tester, clave('cc_pasar'));

      expect(find.text('abrir'), findsOneWidget, reason: 'la ruta ya es de otro: el detalle también se cierra');
      expect(find.text(_paso), findsOneWidget);
    });

    testWidgets('si ya no se puede, dice por qué en lugar del botón', (tester) async {
      detalle = {...detalle, 'estado': 'en_curso', 'nombre': 'Por entregar', 'no_cambia_por': _yaSalio};
      await abrirDetalle(tester);

      expect(find.text(_yaSalio), findsOneWidget);
      expect(clave('mr_cambiar_chofer'), findsNothing);
    });

    testWidgets('a quien no arma rutas no le ofrece nada', (tester) async {
      detalle = {...detalle, 'arma': false};
      await abrirDetalle(tester);

      expect(find.text('Asignó Zoar Rollings · 12/11 09:28'), findsOneWidget);
      expect(clave('mr_cambiar_chofer'), findsNothing);
      expect(clave('mr_no_cambia'), findsNothing);
    });
  });

  group('el chofer', () {
    testWidgets('la llamada dice a quién va, con qué facturas, de dónde sale y quién la asignó', (tester) async {
      detalle = {
        ...detalle,
        ..._ruta(58, 'cerrada', clientes: ['AUTOREPUESTOS EL TIGRE', 'LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.', 'MINI MARKET HILSAR CA'], facturas: ['126801', '126802'], paradas: 2),
        'mia': true,
        'arma': false,
      };
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 58));

      expect(find.text('Ruta nueva'), findsOneWidget);
      expect(find.text('AUTOREPUESTOS EL TIGRE'), findsOneWidget);
      expect(find.text('LUBRICANTES Y FILTROS LA FLORESTA 2021, C.A.'), findsOneWidget);
      expect(find.text('y 1 cliente más'), findsOneWidget);
      expect(find.text('Facturas 126801, 126802'), findsOneWidget);
      expect(find.text('1 entrega · sale de GHMOIL'), findsOneWidget, reason: 'las de su lista');
      expect(find.text('Asignó Zoar Rollings'), findsOneWidget);
    });

    testWidgets('la llamada de una ruta que ya no es suya se cuelga sola', (tester) async {
      detalle = {...detalle, 'estado': 'cerrada', 'mia': true};
      choferEstado = 403;
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 61));

      expect(find.text('Ruta nueva'), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
      expect(find.text('Esa ruta no es tuya.'), findsOneWidget);
    });

    testWidgets('el inicio: «Tus rutas» por lo que les falta, con de dónde sale y sin «Cambiar chofer»', (tester) async {
      misRutas = {
        ...misRutas,
        'mis_rutas': [
          {..._ruta(58, 'cerrada', facturas: ['126801', '126802'], paradas: 2), 'salida': 'GHMOIL'},
          {..._ruta(61, 'aceptada'), 'salida': 'GHMOIL'},
          {..._ruta(62, 'en_curso', facturas: ['126701'], mas: {'hechas': 1, 'entregadas': 1}), 'salida': 'GHMOIL'},
        ],
      };
      detalle = {...detalle, ..._ruta(58, 'cerrada', facturas: ['126801', '126802'], paradas: 2), 'mia': true};
      await abrir(tester, () => ProcesoPantalla(api: api()), alto: 2000);
      // La que no ha atendido suena al entrar.
      await tocar(tester, clave('ll_luego'));

      expect(find.text('Tus rutas'), findsOneWidget);
      expect(find.text('Toca una para aceptarla.'), findsOneWidget);
      expect(find.text('Ve al almacén a recibir la mercancía.'), findsOneWidget);
      expect(find.text('Ya llevas la mercancía: ve a entregar.'), findsOneWidget);
      expect(en('rp_ruta_58', 'Facturas 126801, 126802 · sale de GHMOIL'), findsOneWidget);
      expect(en('rp_ruta_61', 'Factura 126767 · sale de GHMOIL'), findsOneWidget);
      expect(en('rp_ruta_62', 'Factura 126701'), findsOneWidget, reason: 'la que ya va entregando no dice de dónde sale');
      expect(find.text('Cambiar chofer'), findsNothing);

      // Tocar la que espera abre la llamada; la que ya aceptó, la ruta.
      await tocar(tester, clave('rp_ruta_58'));
      expect(clave('ll_atender'), findsOneWidget);
    });
  });
}
