import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/rastreo_ruta.dart';
import 'package:chat_ghm/pantallas/llamada_ruta.dart';
import 'package:chat_ghm/pantallas/mi_ruta.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/rostro_autoriza.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

/// Una foto PNG de 1×1, de verdad (la pantalla la pinta).
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

Map<String, dynamic> _parada(int id, String cliente, {Map<String, dynamic> mas = const {}}) => {
      'id': id,
      'pedido': id + 400,
      'estado': 'pendiente',
      'folio': '2026/0$id',
      'cliente': cliente,
      'telefono': '0414-123.45.67',
      'direccion': 'Av. Bolívar, Maturín',
      'mapa': 'https://www.google.com/maps/dir/?api=1&destination=9.7,-63.1',
      'km': 2.4,
      'tipo': '',
      'total': 321.5,
      'devolucion': null,
      'factura': '126$id',
      'fotos': {
        'factura': ['https://x.test/factura.jpg'],
      },
      'lineas': [
        {'id': id * 10 + 1, 'producto': 'Aceite 20W50', 'cantidad': 24, 'unidad': 'Und', 'imagen': null},
        {'id': id * 10 + 2, 'producto': 'Filtro PH-3593', 'cantidad': 2.5, 'unidad': 'Caja', 'imagen': null},
      ],
      'motivo': null,
      ...mas,
    };

Map<String, dynamic> _ruta(String estado, List<Map<String, dynamic>> lista) => {
      'id': 55,
      'estado': estado,
      'mia': true,
      'chofer': 'Luis Gómez',
      'nombre': estado,
      'paradas': lista.length,
      'hechas': lista.where((p) => p['estado'] != 'pendiente').length,
      'salida': {'nombre': 'GHM OIL', 'punto': [9.7, -63.1], 'mapa': 'https://www.google.com/maps/dir/?api=1&destination=9.7,-63.1'},
      'lista': lista,
    };

/// Lo que hace quien lleva la ruta (`App\Entregas\Recorrido`): atender, recibir la mercancía, ir parada por parada, entregar
/// con la factura firmada, avisar lo que no se pudo y regresar lo que se devuelve.
void main() {
  late Directory carpeta;
  late List<http.Request> enviados;
  late Map<String, dynamic> ruta;

  /// Responde como el servidor: lo que se manda cambia la ruta.
  Api api() => Api(cliente: MockClient((r) async {
        final lista = (ruta['lista'] as List).cast<Map<String, dynamic>>();
        if (r.method == 'POST') {
          enviados.add(r);
          final u = r.url.path;
          if (u.endsWith('/aceptar')) ruta['estado'] = 'aceptada';
          void marcar(Map<String, dynamic> p, String e) {
            p['estado'] = e;
            if (lista.every((x) => x['estado'] != 'pendiente')) ruta['estado'] = 'terminada';
          }

          final parada = RegExp(r'paradas/(\d+)/').firstMatch(u);
          if (parada != null && u.endsWith('/cargada')) {
            lista.firstWhere((p) => '${p['id']}' == parada[1])['cargada'] = true;
            if (lista.every((p) => p['cargada'] == true)) ruta['estado'] = 'en_curso';
          } else if (parada != null) {
            marcar(lista.firstWhere((p) => '${p['id']}' == parada[1]), u.endsWith('/devuelta') ? 'devuelta' : 'no_entregada');
          }
          final pedido = RegExp(r'proceso/(\d+)/entregar').firstMatch(u);
          if (pedido != null) marcar(lista.firstWhere((p) => '${p['pedido']}' == pedido[1]), 'entregada');
          return respuestaJson({'success': 1, 'msg': 'Entregado.'});
        }
        if (r.url.path.endsWith('/proceso/inicio')) {
          return respuestaJson({
            'ok': true,
            'pasos': [],
            'devoluciones': null,
            'conteos': {},
            'mis_rutas': [
              {'id': 55, 'estado': ruta['estado'], 'paradas': lista.length, 'hechas': 0, 'salida': 'GHM OIL'},
            ],
          });
        }
        if (r.url.path.endsWith('/camino')) {
          return respuestaJson({'success': 1, 'linea': [[-63.1, 9.7], [-63.2, 9.8]], 'exacta': true, 'metros': 3883, 'segundos': 474, 'desde': [9.7, -63.1]});
        }
        if (r.url.path.endsWith('/posicion')) return respuestaJson({'success': 1, 'posicion': null});
        return respuestaJson({'success': 1, 'ruta': ruta});
      }));

  setUp(() {
    carpeta = Directory.systemTemp.createTempSync('mi_ruta');
    final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    enviados = [];
    ruta = _ruta('en_curso', [_parada(21, 'Guillermo Motors'), _parada(22, 'El Tornillo')]);
  });

  tearDown(() {
    camaraDePrueba = null;
    carpeta.deleteSync(recursive: true);
  });

  /// Con una ruta debajo: «Listo» y la llamada vuelven a ella.
  Future<void> abrir(WidgetTester tester, Widget Function() pantalla) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      // Sin las ondas de la llamada, que no terminan nunca.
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

  Future<void> abrirRuta(
    WidgetTester tester, {
    Future<QuienAutoriza?> Function(BuildContext context, int rutaId)? identificarCargador,
  }) =>
      abrir(
        tester,
        () => MiRutaPantalla(
          api: api(),
          rutaId: 55,
          identificarCargador: identificarCargador ??
              (_, __) async => QuienAutoriza(
                    token: 'tok-carga-55',
                    nombre: 'Carlos Pérez',
                    cargo: 'Almacenista',
                    fotoUrl: 'https://x.test/rostro.jpg',
                    foto: _png,
                  ),
        ),
      );

  Future<void> tocar(WidgetTester tester, String clave) async {
    final b = find.byKey(ValueKey(clave));
    await tester.ensureVisible(b);
    await tester.pumpAndSettle();
    await tester.tap(b);
    await tester.pumpAndSettle();
  }

  Future<void> esperarEnvio(WidgetTester tester, int cuantos) async {
    for (var i = 0; i < 100 && enviados.length < cuantos; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  group('el orden', () {
    final cliente = _parada(1, 'A');
    final devuelve = _parada(2, 'B', mas: {
      'devolucion': {'solicitud': 9, 'motivo': 'x'},
    });
    final otro = _parada(3, 'C');
    final hecha = _parada(4, 'D', mas: {'estado': 'entregada'});

    test('primero los clientes, luego lo que se devuelve y al final lo hecho', () {
      expect(ordenDelHilo([hecha, devuelve, cliente, otro]).map((p) => p['id']), [1, 3, 2, 4]);
    });

    test('el turno no salta: cuenta lo hecho y el sitio entre lo que falta', () {
      final lista = [hecha, devuelve, cliente, otro];
      expect(turnoDeParada(lista, hecha), 1);
      expect(turnoDeParada(lista, cliente), 2);
      expect(turnoDeParada(lista, otro), 3);
      expect(turnoDeParada(lista, devuelve), 4);
    });

    test('las cantidades van con coma y sin ceros de sobra', () {
      expect(cantidadDeRuta(24), '24');
      expect(cantidadDeRuta(24.0), '24');
      expect(cantidadDeRuta('2.5'), '2,5');
    });
  });

  group('la llamada', () {
    testWidgets('dice cuántas entregas son y de dónde sale, y atender la acepta y sigue a la ruta', (tester) async {
      ruta['estado'] = 'cerrada';
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 55));

      expect(find.text('Ruta nueva'), findsOneWidget);
      expect(find.text('2 entregas · sale de GHM OIL'), findsOneWidget);

      await tocar(tester, 'll_atender');

      expect(enviados.single.url.path, endsWith('/rutas/55/aceptar'));
      expect(find.text('Ve por la mercancía'), findsOneWidget, reason: 'lo siguiente es ir por la mercancía');
    });

    testWidgets('«Ahora no» no acepta nada', (tester) async {
      ruta['estado'] = 'cerrada';
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 55));

      await tocar(tester, 'll_luego');

      expect(enviados, isEmpty);
      expect(find.text('abrir'), findsOneWidget);
    });

    testWidgets('si ya se atendió en otro sitio, va derecho a la ruta', (tester) async {
      ruta['estado'] = 'aceptada';
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 55));

      expect(find.text('Ve por la mercancía'), findsOneWidget);
      expect(enviados, isEmpty);
    });

    testWidgets('el proceso enseña la ruta y la que no se ha atendido suena al entrar', (tester) async {
      ruta['estado'] = 'cerrada';
      await abrir(tester, () => ProcesoPantalla(api: api()));

      expect(find.byKey(const ValueKey('ll_atender')), findsOneWidget);

      await tocar(tester, 'll_luego');

      // Queda en «Tus rutas», en su grupo. Un servidor sin las señas: la tarjeta de la 0.9.36, con de dónde sale.
      expect(find.text('Tus rutas'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_grupo_cerrada')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_ruta_55')), findsOneWidget, reason: 'queda en su grupo');
      expect(find.text('2 entregas · sale de GHM OIL'), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_atender')), findsNothing, reason: 'y no vuelve a sonar sola');
    });
  });

  group('la mercancía', () {
    setUp(() => ruta['estado'] = 'aceptada');

    testWidgets('dice adónde ir y qué falta por recibir', (tester) async {
      await abrirRuta(tester);

      expect(find.text('GHM OIL'), findsOneWidget);
      expect(find.text('Recibe cada pedido: cuando termines, te carga la ruta.'), findsOneWidget);
      expect(find.text('Factura 12621 · 2 productos'), findsOneWidget);
      expect(find.text('Recibir: Guillermo Motors'), findsOneWidget);
    });

    testWidgets('exige reconocimiento facial, marcar todo y foto de la mercancía, y reutiliza el rostro en la misma ruta', (tester) async {
      var escaneos = 0;
      await abrirRuta(
        tester,
        identificarCargador: (_, rid) async {
          escaneos++;
          return QuienAutoriza(
            token: 'tok-ruta-$rid-$escaneos',
            nombre: 'Carlos Pérez',
            cargo: 'Almacenista',
            fotoUrl: 'https://x.test/rostro.jpg',
            foto: _png,
          );
        },
      );
      await tocar(tester, 'mr_recibir');
      expect(find.text('Recibir · Guillermo Motors'), findsOneWidget);
      expect(find.text('24 Und'), findsOneWidget);
      expect(find.text('2,5 Caja'), findsOneWidget);

      await tocar(tester, 'mr_recibido');
      expect(find.text('Falta identificar con el rostro a quien está cargando la mercancía.'), findsOneWidget);

      await tocar(tester, 'mr_rostro_carga');
      expect(escaneos, 1);
      expect(find.text('Carlos Pérez'), findsOneWidget);
      expect(find.text('Almacenista'), findsOneWidget);
      expect(find.text('✓ Reconocido por su rostro'), findsOneWidget);

      await tocar(tester, 'mr_recibido');
      expect(find.text('Faltan 2 producto(s) por marcar como recibidos.'), findsOneWidget);

      await tocar(tester, 'mr_linea_211');
      await tocar(tester, 'mr_recibido');
      expect(find.text('Faltan 1 producto(s) por marcar como recibidos.'), findsOneWidget);

      await tocar(tester, 'mr_todo');
      await tocar(tester, 'mr_recibido');
      expect(find.text('Falta la foto de la mercancía: mínimo 1.'), findsOneWidget);

      expect(enviados, isEmpty);
      expect(find.byKey(const ValueKey('camara-carga_factura')), findsNothing);

      await tocar(tester, 'camara-carga');
      await tester.tap(find.byKey(const ValueKey('mr_recibido')));
      await esperarEnvio(tester, 1);

      expect(enviados.single.url.path, endsWith('/rutas/paradas/21/cargada'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect(cuerpo, isNot(contains('name="foto_factura"')));
      expect(cuerpo, contains('name="rostro_token"'));
      expect(cuerpo, contains('tok-ruta-55-1'));
      expect('name="fotos[]"'.allMatches(cuerpo).length, 1);
      expect(cuerpo, contains('"211":{"ok":1}'));
      expect(cuerpo, contains('"212":{"ok":1}'));
      expect(find.text('Recibido'), findsOneWidget, reason: 'vuelve a la lista con ese marcado');
      expect(find.text('Recibir: El Tornillo'), findsOneWidget);
      expect(find.text('Ve por la mercancía'), findsOneWidget, reason: 'la ruta no sale hasta recibir todos');

      // Al abrir el segundo pedido de la misma ruta, el rostro sigue guardado en memoria sin volver a escanear.
      await tocar(tester, 'mr_recibir');
      expect(find.text('Recibir · El Tornillo'), findsOneWidget);
      expect(find.text('Carlos Pérez'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_rostro_cambiar')), findsOneWidget);
      expect(escaneos, 1);
    });

    testWidgets('con el último pedido la ruta se carga sola', (tester) async {
      (ruta['lista'] as List).first['cargada'] = true;
      await abrirRuta(tester);
      await tocar(tester, 'mr_recibir');
      await tocar(tester, 'mr_rostro_carga');
      await tocar(tester, 'mr_todo');
      await tocar(tester, 'camara-carga');
      await tester.tap(find.byKey(const ValueKey('mr_recibido')));
      await esperarEnvio(tester, 1);

      expect(find.text('Tu ruta'), findsOneWidget);
    });

    testWidgets('ir atrás no pierde lo marcado ni las fotos', (tester) async {
      await abrirRuta(tester);
      await tocar(tester, 'mr_recibir');
      await tocar(tester, 'mr_todo');
      await tocar(tester, 'camara-carga');

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tocar(tester, 'mr_recibir');

      expect(find.text('Desmarcar todo'), findsOneWidget);
      expect(find.text('Tomar otra'), findsOneWidget);
    });

    testWidgets('lo que tiene una devolución no se recibe: se deja', (tester) async {
      (ruta['lista'] as List).first['devolucion'] = {'solicitud': 9, 'motivo': 'Otra viscosidad'};
      await abrirRuta(tester);

      expect(find.text('Devolución pedida: no lo cargues'), findsOneWidget);
      expect(find.text('Recibir: El Tornillo'), findsOneWidget, reason: 'el botón va al que sí se recibe');

      await tocar(tester, 'mr_carga_21');
      expect(find.text('No lo cargues: se queda en GHM OIL.'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_recibido')), findsNothing);

      await tocar(tester, 'mr_devuelto');
      expect(enviados.single.url.path, endsWith('/rutas/paradas/21/devuelta'));
    });
  });

  group('el mapa', () {
    final lista = [
      _parada(1, 'Hecha', mas: {'estado': 'entregada', 'punto': [9.7, -63.1]}),
      _parada(2, 'Sigue', mas: {'punto': [9.8, -63.2]}),
      _parada(3, 'Vuelve', mas: {
        'punto': [9.9, -63.3],
        'devolucion': {'solicitud': 9, 'motivo': 'x'},
      }),
      _parada(4, 'Sin punto'),
    ];
    final r = {
      ..._ruta('en_curso', lista),
      'mapa': {
        'linea': [[-63.1, 9.7], [-63.2, 9.8]],
        'regresos': {'3': [[-63.3, 9.9], [-63.1, 9.7]]},
      },
    };

    test('marca lo que sigue, lo hecho y lo que se devuelve, sin las paradas sin punto', () {
      final d = datosDelMapa(r);
      final paradas = (d['paradas'] as List).cast<Map<String, dynamic>>();

      expect(paradas.map((p) => p['clase']), ['hecha', 'sigue', 'dev']);
      expect(paradas.map((p) => p['etiqueta']), ['✓', '2', '↩']);
      expect(paradas.map((p) => p['nombre']), ['', 'Sigue', '']);
      expect(d['regreso'], isNull);
      expect((d['salida'] as Map)['punto'], [9.7, -63.1]);
    });

    test('al elegir un cliente se ve solo su camino, sin los demás', () {
      final camino = {
        'linea': [[-63.15, 9.75], [-63.2, 9.8]],
        'desde': [9.75, -63.15],
      };
      final carro = {'lat': 9.75, 'lng': -63.15};
      final d = datosDeParada(r, lista[1], camino, carro);

      expect((d['paradas'] as List).map((p) => p['nombre']), ['Sigue']);
      expect(d['linea'], camino['linea']);
      expect(d['salida'], isNull, reason: 'el carro ya dice de dónde sale');
      expect(d['carro'], carro);

      final sinCarro = datosDeParada(r, lista[1], camino, null);
      expect((sinCarro['salida'] as Map)['punto'], [9.75, -63.15]);
    });

    test('lo que se devuelve lleva el camino de vuelta a la salida, no a un cliente', () {
      final d = datosDeParada(r, lista[2], null, null);

      expect(d['regreso'], [[-63.3, 9.9], [-63.1, 9.7]]);
      expect(d['linea'], isEmpty);
      expect((d['salida'] as Map)['punto'], [9.7, -63.1]);
    });

    test('una posición imposible no es el carro', () {
      const ruta = [9.75, -63.18];

      expect(RastreoDeRuta.creible(9.72, -63.19, 12, ruta), isTrue);
      expect(RastreoDeRuta.creible(9.72, -63.19, 3000, ruta), isFalse, reason: 'demasiado imprecisa');
      expect(RastreoDeRuta.creible(25.76, -80.19, 12, ruta), isFalse, reason: 'en Miami');
      expect(RastreoDeRuta.creible(25.76, -80.19, 12, null), isTrue, reason: 'sin saber dónde es la ruta, no se juzga');
    });

    test('cada giro se dice una vez con tiempo y otra al llegar', () {
      final dicho = <int, int>{};
      Map<String, dynamic> g(int metros) => {'paso': 7, 'metros': metros, 'texto': 'Gira a la derecha', 'calle': 'Calle 6'};

      expect(fraseDelGiro(g(800), dicho), isNull, reason: 'todavía lejos');
      expect(fraseDelGiro(g(280), dicho), 'En 280 metros, gira a la derecha en Calle 6');
      expect(fraseDelGiro(g(200), dicho), isNull, reason: 'ya se dijo');
      expect(fraseDelGiro(g(50), dicho), 'Gira a la derecha en Calle 6');
      expect(fraseDelGiro(g(20), dicho), isNull);
    });

    test('las distancias y la hora se dicen como en la calle', () {
      expect(distanciaDicha(148), '150 m');
      expect(distanciaDicha(3), '10 m');
      expect(distanciaDicha(2340), '2,3 km');
      expect(horaDeLlegada(DateTime(2026, 11, 5, 15, 9)), '3:09 p. m.');
      expect(horaDeLlegada(DateTime(2026, 11, 5, 0, 5)), '12:05 a. m.');
    });

    test('la llegada se dice en minutos y kilómetros', () {
      expect(textoDeLlegada(474, 3883), '≈ 8 min · 3,9 km');
      expect(textoDeLlegada(20, 90), '≈ 1 min · 0,1 km');
    });

    testWidgets('con punto, la ficha va sobre el mapa, baja hasta dejarlo solo y deja navegar a quien la lleva', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {'punto': [9.8, -63.2]}),
      ]);
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');

      expect(find.text('≈ 8 min · 3,9 km'), findsOneWidget);
      expect(find.text('Navegar'), findsOneWidget);
      expect(find.text('Google Maps'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_llegue')).hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('hoja_asa')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('mr_llegue')).hitTestable(), findsNothing, reason: 'solo el mapa');

      await tester.tap(find.byKey(const ValueKey('hoja_asa')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('mr_llegue')).hitTestable(), findsOneWidget);
    });

    testWidgets('sin ubicación no navega, y lo dice', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {'punto': [9.8, -63.2]}),
      ]);
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');
      await tester.tap(find.byKey(const ValueKey('mr_navegar')));
      await tester.pumpAndSettle();

      expect(find.text('No tengo tu ubicación: activa el GPS del teléfono para navegar.'), findsOneWidget);
    });

    testWidgets('quien mira la ruta de otro no navega', (tester) async {
      ruta = {
        ..._ruta('en_curso', [
          _parada(21, 'Guillermo Motors', mas: {'punto': [9.8, -63.2]}),
        ]),
        'mia': false,
      };
      await abrirRuta(tester);
      await tocar(tester, 'mr_parada_21');

      expect(find.text('Navegar'), findsNothing);
      expect(find.text('Cómo llegar'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_llegue')), findsNothing);
    });

    test('sin ningún punto no hay mapa', () {
      expect(rutaConMapa(r), isTrue);
      expect(rutaConMapa({'salida': {}, 'lista': [_parada(1, 'A')]}), isFalse);
    });
  });

  group('el recorrido', () {
    testWidgets('propone la siguiente abajo, y lo que se devuelve queda para el final y en rojo', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {
          'devolucion': {'solicitud': 9, 'motivo': 'Otra viscosidad'},
        }),
        _parada(22, 'El Tornillo'),
      ]);
      await abrirRuta(tester);

      expect(find.text('0 de 2'), findsNothing);
      expect(find.textContaining('paradas'), findsOneWidget);
      expect(find.text('Ir a El Tornillo'), findsOneWidget);
      expect(find.text('Devolución: regrésalo a GHM OIL'), findsOneWidget);
    });

    testWidgets('sin más clientes, el botón de abajo es devolver', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {
          'devolucion': {'solicitud': 9, 'motivo': 'Otra viscosidad'},
        }),
        _parada(22, 'El Tornillo', mas: {'estado': 'entregada'}),
      ]);
      await abrirRuta(tester);

      expect(find.text('Devolver: Guillermo Motors'), findsOneWidget);
    });

    testWidgets('entregar pide las fotos y la factura firmada, y va por la puerta de siempre', (tester) async {
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');
      expect(find.text('Parada 1 de 2'), findsOneWidget);
      expect(find.text('Factura 12621 · \$321,50'), findsOneWidget);
      await tocar(tester, 'mr_llegue');

      await tocar(tester, 'mr_entregado');
      expect(find.text('Falta la foto de la entrega: mínimo 1.'), findsOneWidget);

      await tocar(tester, 'camara-entrega');
      await tocar(tester, 'camara-entrega');
      await tocar(tester, 'mr_entregado');
      expect(find.text('Falta la foto de la factura firmada: es obligatoria.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tocar(tester, 'camara-firmada');
      await tester.enterText(find.byKey(const ValueKey('mr_nota')), 'Recibió el encargado');
      await tester.tap(find.byKey(const ValueKey('mr_entregado')));
      await esperarEnvio(tester, 1);

      expect(enviados.single.url.path, endsWith('/proceso/421/entregar'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect('name="foto_firmada"'.allMatches(cuerpo).length, 1);
      expect('name="fotos[]"'.allMatches(cuerpo).length, 2);
      expect(cuerpo, contains('Recibió el encargado'));
      expect(find.text('Tu ruta'), findsOneWidget, reason: 'vuelve al recorrido');
      expect(find.text('Ir a El Tornillo'), findsOneWidget);
    });

    testWidgets('ir atrás no pierde lo que ya se hizo', (tester) async {
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');
      await tocar(tester, 'mr_llegue');
      await tocar(tester, 'camara-entrega');
      await tester.enterText(find.byKey(const ValueKey('mr_nota')), 'Portón azul');

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tocar(tester, 'mr_ir');
      await tocar(tester, 'mr_llegue');

      expect(find.text('Tomar otra'), findsOneWidget);
      expect(find.text('Portón azul'), findsOneWidget);
    });

    testWidgets('lo que no se pudo entregar pide qué pasó y una foto', (tester) async {
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');
      await tocar(tester, 'mr_no');

      await tocar(tester, 'mr_no_enviar');
      expect(find.text('Elige qué pasó.'), findsOneWidget);

      await tocar(tester, 'mr_motivo_Otro motivo');
      await tocar(tester, 'mr_no_enviar');
      expect(find.text('Cuenta qué pasó.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('mr_otro')), 'Árbol en la vía');
      await tocar(tester, 'mr_no_enviar');
      expect(find.text('Falta la foto de lo que pasó: es obligatoria.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tocar(tester, 'camara-motivo');
      await tester.tap(find.byKey(const ValueKey('mr_no_enviar')));
      await esperarEnvio(tester, 1);

      expect(enviados.single.url.path, endsWith('/rutas/paradas/21/no-entregada'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('Árbol en la vía'));
      expect('name="foto"'.allMatches(cuerpo).length, 1);
    });

    testWidgets('lo que se devuelve no se entrega: se regresa adonde salió', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {
          'devolucion': {'solicitud': 9, 'motivo': 'Otra viscosidad'},
        }),
      ]);
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');

      expect(find.text('Devolución pedida'), findsOneWidget);
      expect(find.text('No lo entregues: regrésalo a GHM OIL.'), findsOneWidget);
      expect(find.text('Otra viscosidad'), findsOneWidget);
      expect(find.text('Al almacén'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_llegue')), findsNothing);

      await tocar(tester, 'mr_devuelto');

      expect(enviados.single.url.path, endsWith('/rutas/paradas/21/devuelta'));
      expect(find.text('¡Terminaste la ruta!'), findsOneWidget);
      expect(find.text('1 devuelta'), findsOneWidget);
    });

    testWidgets('sin teléfono ni mapa ni foto de la factura, esos botones salen apagados', (tester) async {
      ruta = _ruta('en_curso', [
        _parada(21, 'Guillermo Motors', mas: {'telefono': '', 'mapa': null, 'fotos': {}}),
      ]);
      await abrirRuta(tester);
      await tocar(tester, 'mr_ir');

      for (final clave in ['mr_llamar', 'mr_llegar', 'mr_factura']) {
        expect(tester.widget<InkWell>(find.byKey(ValueKey(clave))).onTap, isNull, reason: clave);
      }
    });

    testWidgets('una ruta terminada se lee, pero ya no deja hacer nada', (tester) async {
      ruta = _ruta('terminada', [
        _parada(21, 'Guillermo Motors', mas: {'estado': 'entregada'}),
        _parada(22, 'El Tornillo', mas: {'estado': 'no_entregada', 'motivo': 'Estaba cerrado'}),
      ]);
      await abrirRuta(tester);

      expect(find.text('1 entregada · 1 sin entregar'), findsOneWidget);
      await tocar(tester, 'mr_parada_22');

      expect(find.text('Estaba cerrado'), findsOneWidget);
      expect(find.byKey(const ValueKey('mr_llegue')), findsNothing);
      expect(find.byKey(const ValueKey('mr_no')), findsNothing);
    });
  });
}
