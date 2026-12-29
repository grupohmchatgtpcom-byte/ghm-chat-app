import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/revision_gratis_estado.dart';
import 'package:chat_ghm/pantallas/revision_gratis.dart';
import 'package:chat_ghm/pantallas/revision_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

const _filtros = [
  {'clave': 'MILLARD', 'nombre': 'Millard', 'ejemplo': 'ML-9443'},
  {'clave': 'WIX', 'nombre': 'Wix', 'ejemplo': '51060'},
  {'clave': 'WEB', 'nombre': 'Web', 'ejemplo': 'W-4558'},
];

/// Las de siempre: dos preguntas bajo el capó.
const _zonas = [
  {
    'clave': 'capo',
    'titulo': 'Bajo el capó',
    'puntos': [
      {'clave': 'bateria', 'titulo': 'Batería'},
      {'clave': 'refrigerante', 'titulo': 'Refrigerante'},
    ],
  },
];

Map<String, dynamic> _inicio({List<Map<String, dynamic>>? ubicaciones, List<Map<String, dynamic>> plantillas = const [], bool plantilla = false}) => {
      'ok': true,
      'zonas': _zonas,
      'aceites': ['VOLTEX', 'SHELL'],
      'viscosidades': ['15W40', '20W50'],
      'tipos': ['Mineral', 'Sintético'],
      'filtros': _filtros,
      'marcas_carro': ['TOYOTA', 'FORD'],
      'proximos_km': [3000, 5000],
      'proximos_meses': [1, 2],
      'ubicaciones': ubicaciones ??
          [
            {'id': 19, 'nombre': 'GHMOIL'},
          ],
      'plantillas': plantillas,
      'puede_plantilla': plantilla,
      'hoy': [],
    };

Map<String, dynamic> _carro() => {
      'id': 5,
      'titulo': 'TOYOTA COROLLA',
      'anio': 2015,
      'foto': null,
      'visitas': 0,
      'ultima': null,
      'revision': null,
      'cambio': null,
      'proximo': null,
    };

Map<String, dynamic> _compras([int n = 1]) => {
      'total': n,
      'filas': [
        for (var i = 0; i < n; i++)
          {
            'fecha': '${3 + i} nov 2026',
            'tienda': 'GHMOIL',
            'lineas': [
              {'nombre': 'ACEITE VOLTEX 15W40', 'cantidad': '4'},
            ],
            'mas': 0,
          },
      ],
    };

Map<String, dynamic> _ficha({bool conCarro = true, String? nombre = 'Zoila Prueba', bool compraAqui = true}) => {
      'ok': true,
      'cliente': {'id': nombre == null ? null : 7, 'cedula': '12345678', 'nombre': nombre, 'telefono': null, 'contact_id': null},
      'vehiculos': [if (conCarro) _carro()],
      'compra_aqui': compraAqui,
      'compras': compraAqui ? _compras(2) : {'total': 0, 'filas': []},
    };

/// «Revisión gratis» (app 0.9.22, y por tienda en la 0.9.27): lo que se manda y lo que se pide antes de guardar. Las reglas son
/// las del servidor (`App\RevisionGratis\Registro`); el recorrido, el de `chat/revision_gratis.blade.php`.
void main() {
  group('la cédula', () {
    test('solo dígitos, sin ceros delante y hasta 10', () {
      expect(limpiarCedula('V-27.941.664'), '27941664');
      expect(limpiarCedula('0027941664'), '27941664');
      expect(limpiarCedula('123456789012'), '1234567890');
      expect(cedulaLegible('27941664'), '27.941.664');
      expect(cedulaLegible('5123'), '5.123');
    });

    test('lo pegado: un RIF de persona pierde su dígito verificador, como en el servidor', () {
      expect(cedulaPegada('V-27941664-0'), '27941664');
      expect(cedulaPegada('V-27.941.664'), '27941664');
      expect(cedulaPegada(' 27.941.664 '), '27941664');
      expect(cedulaPegada('hola'), '');
    });

    test('el teclado: sin cero delante, hasta el tope, y ⌫ quita el último', () {
      expect(conTecla('', '0'), '');
      expect(conTecla('', '2'), '2');
      expect(conTecla('2', '0'), '20');
      expect(conTecla('1234567890', '1'), '1234567890');
      expect(conTecla('123', 'borrar'), '12');
      expect(conTecla('', 'borrar'), '');
    });
  });

  group('la revisión', () {
    final hoy = DateTime(2026, 11, 5);
    const titulos = {'bateria': 'Batería'};

    test('el token vale para el servidor y no cambia al pasar por el borrador', () {
      final r = RevisionNueva(vehiculoId: 5, token: tokenDeRevision(Random(1)));

      expect(RegExp(r'^[0-9a-zA-Z-]{16,40}$').hasMatch(r.token), isTrue);
      expect(RevisionNueva.desdeBorrador(r.aBorrador()).token, r.token);
    });

    test('la cantidad va siempre en potes', () {
      final r = RevisionNueva(vehiculoId: 5);
      expect(r.aEnvio()['aceite_cantidad'], '4 potes');
      r.potes = 1;
      expect(r.aEnvio()['aceite_cantidad'], '1 pote');
    });

    test('Atención y Cambiar exigen foto; Bien, no', () {
      final r = RevisionNueva(vehiculoId: 5)..marcar('bateria', estadoBien);
      expect(r.faltaEn('puntos', hoy: hoy, titulos: titulos), isNull);

      r.marcar('bateria', estadoAtencion);
      expect(r.faltaEn('puntos', hoy: hoy, titulos: titulos), 'Falta la foto de «Batería»: en Atención o Cambiar es obligatoria.');

      r.puntos['bateria']!.ref = 'firmada';
      expect(r.faltaEn('puntos', hoy: hoy, titulos: titulos), isNull);
    });

    test('tocar el mismo estado lo quita, y un punto sin marcar no se manda', () {
      final r = RevisionNueva(vehiculoId: 5)
        ..marcar('bateria', estadoBien)
        ..marcar('bateria', estadoBien);

      expect(r.aEnvio()['puntos'], isEmpty);
    });

    test('sin cambio de aceite hace falta al menos un punto', () {
      final r = RevisionNueva(vehiculoId: 5)..cambio = false;

      expect(r.pasos, ['km', 'puntos', 'revisar']);
      expect(r.faltaEn('puntos', hoy: hoy, titulos: titulos), 'Marca al menos un punto de la revisión.');
    });

    test('el kilometraje vacío solo con «No marca»', () {
      final r = RevisionNueva(vehiculoId: 5);
      expect(r.faltaEn('km', hoy: hoy, titulos: titulos), isNotNull);

      r.noMarca = true;
      expect(r.faltaEn('km', hoy: hoy, titulos: titulos), isNull);
      expect(r.aEnvio()['kilometraje'], '');
    });

    test('el próximo cambio propone +5.000 km y +2 meses, y tiene que ser después', () {
      final r = RevisionNueva(vehiculoId: 5)..km = '120000';
      r.proponerProximo(hoy);
      expect(r.proximoKm, 125000);
      expect(r.proximaFecha, '2027-01-05');

      r.proximoKm = 120000;
      expect(r.faltaEn('proximo', hoy: hoy, titulos: titulos), 'El próximo kilometraje tiene que ser mayor que el de hoy.');

      r
        ..proximoKm = 125000
        ..proximaFecha = '2026-11-05';
      expect(r.faltaEn('proximo', hoy: hoy, titulos: titulos), 'La fecha del próximo cambio tiene que ser después de hoy.');
    });

    test('sumar meses no se pasa de fin de mes', () {
      expect(sumarMeses(DateTime(2026, 12, 31), 2), '2027-02-28');
    });

    test('«Igual que la última vez» copia el aceite: una marca o un tipo que no están quedan como otros, y el filtro se parte', () {
      final r = RevisionNueva(vehiculoId: 5)
        ..igualQue({'aceite_marca': 'CASTROL', 'aceite_viscosidad': '20W50', 'aceite_tipo': 'Mineral 10W', 'aceite_cantidad': '5 potes', 'filtro': 'WIX 51060'}, ['VOLTEX'],
            tipos: ['Mineral', 'Sintético']);

      expect(r.aceiteOtra, isTrue);
      expect(r.aceiteTipoOtro, isTrue);
      expect(r.potes, 5);
      expect(r.filtroRef, 'WIX');
      expect(r.filtroNum, '51060');

      r.igualQue({'filtro': 'LP-101 LUBRIPLUS', 'aceite_tipo': 'Mineral'}, ['VOLTEX'], tipos: ['Mineral']);
      expect(r.filtroRef, 'OTRA', reason: 'lo que no empieza por una referencia');
      expect(r.filtroTexto, 'LP-101 LUBRIPLUS');
      expect(r.aceiteTipoOtro, isFalse);
    });

    test('el filtro se guarda como «WIX 51060»; sin elegir, no se anota', () {
      final r = RevisionNueva(vehiculoId: 5);
      expect(r.aEnvio()['filtro'], '');

      r
        ..filtroRef = 'WIX'
        ..filtroNum = ' 51060 ';
      expect(r.aEnvio()['filtro'], 'WIX 51060');

      r.filtroNum = '';
      expect(r.filtroTexto, 'WIX');

      r
        ..filtroRef = 'OTRA'
        ..filtroNum = 'lp-101';
      expect(r.filtroTexto, 'LP-101');
    });

    test('un borrador de antes del 7 nov trae el filtro entero, y se parte al leerlo', () {
      final viejo = RevisionNueva(vehiculoId: 5).aBorrador()
        ..remove('filtro_ref')
        ..remove('filtro_num')
        ..['filtro'] = 'MILLARD ML-9443';
      final r = RevisionNueva.desdeBorrador(viejo);

      expect(r.filtroRef, 'MILLARD');
      expect(r.filtroNum, 'ML-9443');
    });

    test('cada tienda con sus preguntas; sin plantilla propia, las de siempre', () {
      final c = CatalogoRevision(_inicio(plantillas: [
        {
          'location_id': 20,
          'propia': true,
          'zonas': [
            {
              'clave': 'capo',
              'titulo': 'Bajo el capó',
              'puntos': [
                {'clave': 'pabc', 'titulo': 'Goteras de caja'},
              ],
            },
          ],
        },
      ]));

      expect(c.titulosDe(20), {'pabc': 'Goteras de caja'});
      expect(c.titulosDe(19), {'bateria': 'Batería', 'refrigerante': 'Refrigerante'});
      expect(c.clavesFiltro, ['MILLARD', 'WIX', 'WEB']);
    });
  });

  group('la herramienta', () {
    late List<http.Request> enviados;
    late List<Uri> pedidas;
    late Directory carpeta;

    setUp(() {
      enviados = [];
      pedidas = [];
      carpeta = Directory.systemTemp.createTempSync('revision');
      final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
      camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    });

    tearDown(() {
      camaraDePrueba = null;
      carpeta.deleteSync(recursive: true);
    });

    Api api({Map<String, dynamic>? ficha, Map<String, dynamic>? inicio, List<Map<String, dynamic>>? porTelefono}) => Api(cliente: MockClient((r) async {
          final ruta = r.url.path;
          if (r.method == 'POST') {
            enviados.add(r);
            if (ruta.endsWith('/foto')) return respuestaJson({'ok': true, 'ref': 'firmada', 'url': 'https://x.test/foto.jpg'});
            if (ruta.endsWith('/vehiculo')) return respuestaJson({..._ficha(), 'vehiculo': _carro()});
            return respuestaJson({
              'ok': true,
              'visita': {'id': 1, 'zonas': [], 'proxima_fecha_txt': ''},
              'vehiculo': _carro(),
              'hoy': [],
            });
          }
          pedidas.add(r.url);
          if (ruta.endsWith('/inicio')) return respuestaJson(inicio ?? _inicio());
          if (ruta.endsWith('/ficha')) return respuestaJson(ficha ?? _ficha());
          if (ruta.contains('/carro/')) return respuestaJson({'ok': true, 'vehiculo': _carro(), 'visitas': []});
          if (ruta.endsWith('/telefono')) return respuestaJson({'ok': true, 'clientes': porTelefono ?? []});
          return respuestaJson({'ok': true, 'clientes': []});
        }));

    Future<void> abrir(WidgetTester tester, Api a) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (c, hijo) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: hijo!),
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(settings: const RouteSettings(name: 'revision_inicio'), builder: (_) => RevisionInicioPantalla(api: a))),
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

    /// Una foto: leer el archivo para subirlo es de verdad, y en una prueba de pantalla solo avanza con `runAsync`.
    Future<void> tomarFoto(WidgetTester tester, String clave) async {
      final antes = enviados.length;
      await tocar(tester, clave);
      for (var i = 0; i < 100 && enviados.length == antes; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    /// La cédula con el teclado de la pantalla.
    Future<void> marcar(WidgetTester tester, String cedula) async {
      for (final d in cedula.split('')) {
        await tester.tap(find.byKey(ValueKey('rv_tecla_$d')));
        await tester.pump();
      }
    }

    Future<void> buscar(WidgetTester tester) async {
      await marcar(tester, '12345678');
      await tocar(tester, 'rv_buscar');
    }

    /// El teléfono del cliente: la búsqueda espera a que se deje de escribir.
    Future<void> escribirTelefono(WidgetTester tester, String telefono) async {
      await tester.enterText(find.byKey(const ValueKey('rv_telefono')), telefono);
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
    }

    testWidgets('la cédula se marca con el teclado, con sus puntos, y se pega limpia', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (llamada) async {
        if (llamada.method == 'Clipboard.getData') return <String, dynamic>{'text': 'V-27941664-0'};
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await abrir(tester, api());

      await marcar(tester, '0123');
      expect(find.text('123'), findsOneWidget, reason: 'sin cero delante');
      await marcar(tester, '4567');
      expect(find.text('1.234.567'), findsOneWidget);
      await tocar(tester, 'rv_tecla_borrar');
      expect(find.text('123.456'), findsOneWidget);

      await tocar(tester, 'rv_cedula_borrar');
      expect(find.text('Cédula'), findsOneWidget);
      await tocar(tester, 'rv_pegar');
      expect(find.text('27.941.664'), findsOneWidget, reason: 'sin la V ni el dígito del RIF');

      await tester.longPress(find.byKey(const ValueKey('rv_tecla_borrar')));
      await tester.pumpAndSettle();
      expect(find.text('Cédula'), findsOneWidget, reason: 'mantener ⌫ borra todo');

      await marcar(tester, '123');
      await tocar(tester, 'rv_buscar');
      expect(find.text('Escribe la cédula completa.'), findsOneWidget);
      expect(pedidas.where((u) => u.path.endsWith('/ficha')), isEmpty);
    });

    testWidgets('con varias tiendas se elige al entrar: viaja en la búsqueda y trae sus preguntas', (tester) async {
      final inicio = _inicio(
        ubicaciones: [
          {'id': 19, 'nombre': 'GHMOIL'},
          {'id': 20, 'nombre': 'KIN-KIN'},
        ],
        plantillas: [
          {'location_id': 19, 'propia': false, 'zonas': _zonas},
          {
            'location_id': 20,
            'propia': true,
            'zonas': [
              {
                'clave': 'capo',
                'titulo': 'Bajo el capó',
                'puntos': [
                  {'clave': 'pabc', 'titulo': 'Goteras de caja'},
                ],
              },
            ],
          },
        ],
      );
      await abrir(tester, api(inicio: inicio));
      expect(find.text('Elige dónde estás'), findsOneWidget);

      await buscar(tester);
      expect(find.text('Elige la tienda donde estás.'), findsOneWidget);
      expect(pedidas.where((u) => u.path.endsWith('/ficha')), isEmpty);

      await tocar(tester, 'rv_tienda');
      await tocar(tester, 'rv_tienda_20');
      expect(find.text('KIN-KIN'), findsOneWidget);
      await tocar(tester, 'rv_buscar');
      expect(pedidas.lastWhere((u) => u.path.endsWith('/ficha')).queryParameters, {'cedula': '12345678', 'location_id': '20'});

      expect(find.text('Historial de compras'), findsOneWidget);
      await tocar(tester, 'rv_compras');
      expect(find.text('ACEITE VOLTEX 15W40'), findsNWidgets(2));
      await tester.tapAt(const Offset(400, 40));
      await tester.pumpAndSettle();

      await tocar(tester, 'rv_carro_5');
      await tocar(tester, 'rv_nueva');
      await tocar(tester, 'rv_solo_revision');
      await tocar(tester, 'rv_no_marca');
      await tocar(tester, 'rv_seguir');
      expect(find.text('Goteras de caja'), findsOneWidget, reason: 'las preguntas de KIN-KIN');
      expect(find.text('Batería'), findsNothing);
    });

    testWidgets('quien no compró aquí se busca por su teléfono; elegido, nace con su primer carro', (tester) async {
      await abrir(
        tester,
        api(ficha: _ficha(conCarro: false, nombre: null, compraAqui: false), porTelefono: [
          {'contact_id': 33, 'nombre': 'ZOILA PRUEBA', 'telefono': '04141234567', 'compras': _compras()},
        ]),
      );
      await buscar(tester);

      expect(find.text('Esa cédula no tiene compras aquí'), findsOneWidget);
      expect(find.byKey(const ValueKey('rv_cliente_seguir')), findsNothing, reason: 'sin elegir a uno que compró no se sigue');
      await escribirTelefono(tester, '04141234567');
      expect(pedidas.lastWhere((u) => u.path.endsWith('/telefono')).queryParameters['location_id'], '19');
      expect(find.text('04141234567 · compró el 3 nov 2026'), findsOneWidget);

      await tocar(tester, 'rv_sugerido_33');
      expect(find.text('Compró aquí el 3 nov 2026'), findsOneWidget);
      await tocar(tester, 'rv_cliente_seguir');
      expect(find.text('Ficha del cliente'), findsOneWidget);
      expect(find.text('Historial de compras'), findsOneWidget);
      expect(enviados, isEmpty, reason: 'todavía no se crea');

      await tocar(tester, 'rv_agregar_carro');
      await tocar(tester, 'rv_chip_TOYOTA');
      await tester.enterText(find.byKey(const ValueKey('rv_modelo')), 'Corolla');
      await tester.enterText(find.byKey(const ValueKey('rv_anio')), '2015');
      await tocar(tester, 'rv_guardar_carro');
      expect(find.text('Falta la foto frontal del carro.'), findsOneWidget);

      await tomarFoto(tester, 'rv_foto_carro');
      await tocar(tester, 'rv_guardar_carro');

      final c = enviados.last.bodyFields;
      expect(enviados.last.url.path, endsWith('/revision-gratis/vehiculo'));
      expect(c['nombre'], 'ZOILA PRUEBA');
      expect(c['contact_id'], '33');
      expect(c['marca'], 'TOYOTA');
      expect(c['foto'], 'firmada');
      expect(c['location_id'], '19');
      expect(find.text('TOYOTA COROLLA 2015'), findsOneWidget);
    });

    testWidgets('nadie con ese teléfono compró aquí: se dice, y no se puede seguir', (tester) async {
      await abrir(tester, api(ficha: _ficha(conCarro: false, nombre: null, compraAqui: false)));
      await buscar(tester);
      await escribirTelefono(tester, '04249999999');

      expect(find.text('Nadie con ese teléfono compró aquí'), findsOneWidget);
      expect(find.byKey(const ValueKey('rv_cliente_seguir')), findsNothing);
    });

    testWidgets('de la ficha a guardar una revisión sin cambio de aceite, con su foto', (tester) async {
      await abrir(tester, api());
      await buscar(tester);
      await tocar(tester, 'rv_carro_5');
      await tocar(tester, 'rv_nueva');

      await tocar(tester, 'rv_solo_revision');
      await tocar(tester, 'rv_no_marca');
      await tocar(tester, 'rv_seguir');

      await tocar(tester, 'rv_atencion_bateria');
      await tocar(tester, 'rv_seguir');
      expect(find.text('Falta la foto de «Batería»: en Atención o Cambiar es obligatoria.'), findsOneWidget);

      await tomarFoto(tester, 'rv_foto_bateria');
      await tocar(tester, 'rv_todo_bien');
      await tocar(tester, 'rv_seguir');
      await tocar(tester, 'rv_seguir');

      final c = jsonDecode(enviados.last.body) as Map<String, dynamic>;
      expect(enviados.last.url.path, endsWith('/revision-gratis/visita'));
      expect(c['cambio_aceite'], isFalse);
      expect(c['no_marca'], isTrue);
      expect(c['location_id'], 19);
      expect((c['puntos'] as Map)['bateria'], {'estado': 'atencion', 'nota': '', 'foto': 'firmada'});
      expect((c['puntos'] as Map)['refrigerante'], {'estado': 'bien', 'nota': '', 'foto': null});
      expect(find.text('Revisión guardada'), findsOneWidget);

      await tocar(tester, 'rv_otra');
      expect(find.byKey(const ValueKey('rv_cedula')), findsOneWidget);
    });

    testWidgets('el cambio de aceite: el filtro por su referencia y el tipo «Otro»', (tester) async {
      await abrir(tester, api());
      await buscar(tester);
      await tocar(tester, 'rv_carro_5');
      await tocar(tester, 'rv_nueva');

      await tester.enterText(find.byKey(const ValueKey('rv_km')), '120000');
      await tocar(tester, 'rv_seguir');

      await tocar(tester, 'rv_chip_VOLTEX');
      await tocar(tester, 'rv_chip_15W40');
      await tocar(tester, 'rv_chip_Otro');
      await tester.enterText(find.byKey(const ValueKey('rv_tipo_otro')), 'Mineral 10W');
      await tocar(tester, 'rv_filtro_WIX');
      await tester.enterText(find.byKey(const ValueKey('rv_filtro')), '51060');
      await tocar(tester, 'rv_seguir');

      await tocar(tester, 'rv_todo_bien');
      await tocar(tester, 'rv_seguir');
      await tocar(tester, 'rv_seguir');
      expect(find.text('WIX 51060'), findsOneWidget, reason: 'el resumen antes de guardar');
      await tocar(tester, 'rv_seguir');

      final c = jsonDecode(enviados.last.body) as Map<String, dynamic>;
      expect(c['filtro'], 'WIX 51060');
      expect(c['aceite_tipo'], 'Mineral 10W');
      expect(c['aceite_marca'], 'VOLTEX');
      expect(c['kilometraje'], '120000');
      expect(c['proximo_km'], 125000);
    });

    testWidgets('el error del servidor se enseña tal cual, y se puede reintentar con el mismo token', (tester) async {
      var intento = 0;
      final tokens = <String>[];
      final a = Api(cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (ruta.endsWith('/visita')) {
          tokens.add(aTokenDe(r.body));
          if (intento++ == 0) return respuestaJson({'ok': false, 'msg': 'Ese carro ya no está.'}, 422);
          return respuestaJson({'ok': true, 'visita': {'id': 1, 'zonas': []}, 'vehiculo': _carro(), 'hoy': []});
        }
        if (ruta.endsWith('/inicio')) return respuestaJson(_inicio());
        if (ruta.endsWith('/ficha')) return respuestaJson(_ficha());
        return respuestaJson({'ok': true, 'vehiculo': _carro(), 'visitas': []});
      }));
      await abrir(tester, a);
      await buscar(tester);
      await tocar(tester, 'rv_carro_5');
      await tocar(tester, 'rv_nueva');
      await tocar(tester, 'rv_solo_revision');
      await tocar(tester, 'rv_no_marca');
      await tocar(tester, 'rv_seguir');
      await tocar(tester, 'rv_todo_bien');
      await tocar(tester, 'rv_seguir');

      await tocar(tester, 'rv_seguir');
      expect(find.text('Ese carro ya no está.'), findsOneWidget);

      await tocar(tester, 'rv_seguir');
      expect(tokens, hasLength(2));
      expect(tokens.first, tokens.last);
    });
  });

  group('las preguntas de cada tienda', () {
    testWidgets('se mueven entre zonas, se agregan, y se guarda la lista entera en su orden', (tester) async {
      final enviados = <http.Request>[];
      final a = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'ok': true, 'plantillas': []});
        }
        return respuestaJson({
          'ok': true,
          'max_puntos': 40,
          'max_titulo': 80,
          'zonas': [
            ..._zonas,
            {'clave': 'frenos', 'titulo': 'Frenos y llantas', 'puntos': []},
          ],
        });
      }));
      List<Map<String, dynamic>>? guardadas;
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: PlantillaRevisionPantalla(
          api: a,
          ubicaciones: const [
            {'id': 19, 'nombre': 'GHMOIL'},
          ],
          tienda: 19,
          alGuardar: (p) => guardadas = p,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Bajo el capó · 2'), findsOneWidget);

      // Refrigerante es la última del capó: bajarla la pasa a la zona de abajo.
      await tester.tap(find.byKey(const ValueKey('pz_bajar_0_1')));
      await tester.pumpAndSettle();
      expect(find.text('Frenos y llantas · 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pz_agregar_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pz_guardar')));
      await tester.pumpAndSettle();
      expect(find.text('Hay una pregunta vacía. Escríbela o quítala.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('pz_campo_0_1')), 'Correa');
      await tester.tap(find.byKey(const ValueKey('pz_guardar')));
      await tester.pumpAndSettle();

      final c = jsonDecode(enviados.single.body) as Map<String, dynamic>;
      expect(enviados.single.url.path, endsWith('/mi-panel/revision-gratis/plantilla'));
      expect(c['location_id'], 19);
      expect(c['zonas'], [
        {
          'clave': 'capo',
          'puntos': [
            {'clave': 'bateria', 'titulo': 'Batería'},
            {'clave': '', 'titulo': 'Correa'},
          ],
        },
        {
          'clave': 'frenos',
          'puntos': [
            {'clave': 'refrigerante', 'titulo': 'Refrigerante'},
          ],
        },
      ]);
      expect(guardadas, isNotNull);
    });
  });

  group('el panel', () {
    late List<http.Request> enviados;

    Api api({bool ver = true, bool gestionar = true, bool plantilla = false}) => Api(cliente: MockClient((r) async {
          final ruta = r.url.path;
          if (r.method == 'POST') {
            enviados.add(r);
            return respuestaJson({'ok': true, 'tiendas': [], 'aviso': null});
          }
          if (ruta.endsWith('/inicio')) {
            return respuestaJson({
              'ok': true,
              'ver': ver,
              'gestionar': gestionar,
              'hacer': false,
              'plantilla': plantilla,
              'ubicaciones': [
                {'id': 19, 'nombre': 'GHMOIL'},
              ],
            });
          }
          if (ruta.endsWith('/datos')) {
            return respuestaJson({'ok': true, 'visitas': 12, 'cambios': 7, 'carros_nuevos': 2, 'por_contactar': 1, 'entradas': 3, 'escaneos': 4, 'puntos': [], 'tiendas': [], 'aceites': []});
          }
          if (ruta.endsWith('/por-contactar')) {
            return respuestaJson({
              'ok': true,
              'total': 1,
              'mas': false,
              'filas': [
                {
                  'id': 8,
                  'carro': 'FORD FIESTA',
                  'anio': 2010,
                  'cliente': 'Zoila Prueba',
                  'telefono': '04141234567',
                  'whatsapp': '584141234567',
                  'tienda': 'GHMOIL',
                  'ultimo': '5 sep 2026',
                  'proximo': {'estado': 'vencido', 'texto': 'Venció hace 3 días'},
                },
              ],
            });
          }
          if (ruta.endsWith('/clientes')) {
            return respuestaJson({
              'ok': true,
              'total': 1,
              'mas': false,
              'filas': [
                {'id': 7, 'nombre': 'Zoila Prueba', 'cedula': '12.345.678', 'carros': 0, 'ultima': '5 nov 2026'},
              ],
            });
          }
          if (ruta.endsWith('/clientes/7')) {
            return respuestaJson({
              'ok': true,
              'cliente': {'id': 7, 'nombre': 'Zoila Prueba', 'cedula': '12.345.678', 'telefono': null, 'whatsapp': null, 'compra': null, 'compras': _compras(4), 'vehiculos': []},
            });
          }
          if (ruta.endsWith('/tiendas')) {
            return respuestaJson({
              'ok': true,
              'tiendas': [
                {'id': 19, 'nombre': 'GHMOIL', 'portal': null},
              ],
            });
          }
          return respuestaJson({'ok': true, 'total': 0, 'mas': false, 'filas': []});
        }));

    setUp(() => enviados = []);

    Future<void> abrir(WidgetTester tester, Api a) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: RevisionPanelPantalla(api: a)));
      await tester.pumpAndSettle();
    }

    testWidgets('resume las cifras, y marcar contactado saca al cliente y pasa a seguimiento al día', (tester) async {
      await abrir(tester, api());
      expect(find.text('12'), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_plantilla')), findsNothing, reason: 'sin el permiso de las preguntas');
      expect(find.text('Venció hace 3 días'), findsOneWidget, reason: 'bloque Por contactar integrado en Resumen');

      await tester.tap(find.byKey(const ValueKey('rp_contactar_8')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_contactado_si')));
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/revision-gratis/contactar/8'));
      expect(find.text('Venció hace 3 días'), findsNothing);
      expect(find.byKey(const ValueKey('rp_contactar_aldia')), findsOneWidget);
    });

    testWidgets('la ficha del cliente trae su historial: las 3 últimas y el resto al pedirlo', (tester) async {
      await abrir(tester, api(plantilla: true));
      expect(find.byKey(const ValueKey('rp_plantilla')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rp_tab_actividad')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_act_tab_clientes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_cliente_7')));
      await tester.pumpAndSettle();

      expect(find.text('Compras · 4'), findsOneWidget);
      expect(find.text('5 nov 2026'), findsOneWidget);
      expect(find.text('6 nov 2026'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('rv_compras_todas')));
      await tester.pumpAndSettle();
      expect(find.text('6 nov 2026'), findsOneWidget);
    });

    testWidgets('quien solo gestiona ve las tiendas, y crea el portal', (tester) async {
      await abrir(tester, api(ver: false));

      expect(find.byKey(const ValueKey('rp_tab_resumen')), findsNothing);
      expect(find.byKey(const ValueKey('rp_tab_tiendas')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rp_crear_19')));
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/revision-gratis/tiendas/19'));
    });

    testWidgets('cápsula Liquid Glass + FAB separado, Bento 2x2 hacia Actividad, divulgación progresiva y Buzón de pedidos', (tester) async {
      var estadoPedido = 'enviado';
      final pedidosPost = <http.Request>[];
      final a = Api(cliente: MockClient((r) async {
        final ruta = r.url.path;
        if (r.method == 'POST' && ruta.endsWith('/pedidos/91/estado')) {
          pedidosPost.add(r);
          estadoPedido = 'atendido';
          return respuestaJson({
            'ok': true,
            'pendientes': 0,
            'fila': {
              'id': 91,
              'codigo': 'PED-0091',
              'cliente': 'Carlos Méndez',
              'cedula': '18.222.333',
              'tienda': 'GHMOIL',
              'vehiculo': 'Toyota Yaris 2018',
              'estado': estadoPedido,
              'estado_texto': 'Atendido',
              'fecha': '29 dic 2026',
              'total_fmt': '\$42,00',
              'items': [
                {'nombre': 'Aceite 20W50 Mineral', 'marca': 'Shell', 'cantidad': 4, 'subtotal_fmt': '\$32,00'},
              ],
            },
          });
        }
        if (ruta.endsWith('/inicio')) {
          return respuestaJson({
            'ok': true,
            'ver': true,
            'gestionar': true,
            'hacer': true,
            'plantilla': true,
            'ubicaciones': [
              {'id': 19, 'nombre': 'GHMOIL'},
              {'id': 4, 'nombre': 'EL MAYOR'},
            ],
          });
        }
        if (ruta.endsWith('/datos')) {
          return respuestaJson({
            'ok': true,
            'visitas': 24,
            'cambios': 19,
            'carros_nuevos': 5,
            'carros_total': 140,
            'por_contactar': 0,
            'sugerencias_nuevas': 2,
            'entradas': 15,
            'escaneos': 20,
            'portal_actividad': {
              'tiene_bitacora': true,
              'entradas_periodo': 15,
              'escaneos_periodo': 20,
              'anterior_entradas': 10,
            },
            'anterior': {'visitas': 20, 'carros_nuevos': 3, 'entradas': 10},
            'carros_recientes': [
              {
                'id': 31,
                'cliente_id': 7,
                'carro': 'CHEVROLET AVEO',
                'anio': 2012,
                'foto': '',
                'cliente': 'Luis Rojas',
                'cedula': '15.111.222',
                'tienda': 'GHMOIL',
                'fecha': '29 dic',
                'hora': '9:15 am',
                'aceite': '15W40 Semi',
                'proximo': {'estado': 'al_dia', 'texto': 'En 85 días'},
                'ultima_visita_id': 0,
              },
            ],
            'ingresos_recientes': [
              {
                'id': 1,
                'tipo': 'entrada',
                'cliente_id': 7,
                'cliente': 'Luis Rojas',
                'cedula': '15.111.222',
                'carros': ['Chevrolet Aveo 2012'],
                'tienda': 'GHMOIL',
                'fecha': '29 dic',
                'hora': '9:20 am',
              },
              {
                'id': 2,
                'tipo': 'escaneo',
                'cliente_id': 0,
                'tienda': 'EL MAYOR',
                'dispositivo': 'Android',
                'fecha': '29 dic',
                'hora': '9:22 am',
              },
            ],
            'por_tienda': [
              {'id': 19, 'nombre': 'GHMOIL', 'visitas': 16, 'carros_nuevos': 3, 'entradas_periodo': 10, 'por_contactar': 0, 'portal': 'abierto'},
              {'id': 4, 'nombre': 'EL MAYOR', 'visitas': 8, 'carros_nuevos': 2, 'entradas_periodo': 5, 'por_contactar': 0, 'portal': 'abierto'},
            ],
            'puntos': [
              {'titulo': 'Filtro de aire', 'cambiar': 4, 'atencion': 2},
            ],
            'aceites': [
              {'titulo': '20W50 Mineral', 'n': 11},
            ],
          });
        }
        if (ruta.endsWith('/pedidos')) {
          return respuestaJson({
            'ok': true,
            'pendientes': estadoPedido == 'enviado' ? 1 : 0,
            'mas': false,
            'filas': [
              {
                'id': 91,
                'codigo': 'PED-0091',
                'cliente': 'Carlos Méndez',
                'cedula': '18.222.333',
                'tienda': 'GHMOIL',
                'vehiculo': 'Toyota Yaris 2018',
                'estado': estadoPedido,
                'estado_texto': estadoPedido == 'enviado' ? 'Pendiente' : 'Atendido',
                'fecha': '29 dic 2026',
                'total_fmt': '\$42,00',
                'items': [
                  {'nombre': 'Aceite 20W50 Mineral', 'marca': 'Shell', 'cantidad': 4, 'subtotal_fmt': '\$32,00'},
                ],
              },
            ],
          });
        }
        if (ruta.endsWith('/ingresos')) {
          return respuestaJson({
            'ok': true,
            'tiene_bitacora': true,
            'total': 1,
            'mas': false,
            'entradas_periodo': 15,
            'escaneos_periodo': 20,
            'clientes_unicos': 12,
            'filas': [
              {
                'id': 1,
                'tipo': r.url.queryParameters['tipo'] == 'escaneo' ? 'escaneo' : 'entrada',
                'cliente_id': 7,
                'cliente': 'Luis Rojas',
                'cedula': '15.111.222',
                'carros': ['Chevrolet Aveo 2012'],
                'tienda': 'GHMOIL',
                'fecha': '29 dic',
                'hora': '9:20 am',
              },
            ],
          });
        }
        if (ruta.endsWith('/sugerencias')) {
          return respuestaJson({'ok': true, 'total': 0, 'nuevas': 2, 'mas': false, 'filas': []});
        }
        return respuestaJson({'ok': true, 'total': 0, 'mas': false, 'filas': []});
      }));

      await abrir(tester, a);

      // 4 pestañas de una palabra + FAB independiente + franja compacta "Seguimiento al día"
      expect(find.byKey(const ValueKey('rp_tab_resumen')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tab_actividad')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tab_buzon')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tab_tiendas')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_nueva')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_tienda')), findsOneWidget);
      expect(find.byKey(const ValueKey('rp_contactar_aldia')), findsOneWidget);
      expect(find.text('Entró con cédula'), findsOneWidget);
      expect(find.text('Escaneó QR'), findsOneWidget);

      // Badge de Buzón suma 2 sugerencias + 1 pedido = 3
      expect(find.descendant(of: find.byKey(const ValueKey('rp_tab_buzon')), matching: find.text('3')), findsOneWidget);

      // Analítica colapsada por defecto y desplegable con un toque
      expect(find.text('Filtro de aire'), findsNothing);
      await tester.ensureVisible(find.byKey(const ValueKey('rp_toggle_analitica')));
      await tester.tap(find.byKey(const ValueKey('rp_toggle_analitica')));
      await tester.pumpAndSettle();
      expect(find.text('Filtro de aire'), findsOneWidget);
      expect(find.text('20W50 Mineral'), findsOneWidget);

      // Tocar KPI Ingresos QR salta a Actividad › Ingresos QR
      await tester.ensureVisible(find.byKey(const ValueKey('rp_kpi_ingresos')));
      await tester.tap(find.byKey(const ValueKey('rp_kpi_ingresos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rp_ing_tipo_entrada')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rp_ing_tipo_escaneo')));
      await tester.pumpAndSettle();
      expect(find.text('Escaneó QR'), findsOneWidget);

      // Buzón › Pedidos del portal: marcar pedido atendido actualiza el estado y descuenta el badge
      await tester.tap(find.byKey(const ValueKey('rp_tab_buzon')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_buzon_pedidos')));
      await tester.pumpAndSettle();
      expect(find.text('PED-0091'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rp_pedido_atender_91')));
      await tester.pumpAndSettle();
      expect(pedidosPost, hasLength(1));
      expect(find.descendant(of: find.byKey(const ValueKey('rp_tab_buzon')), matching: find.text('2')), findsOneWidget);
    });
  });
}

String aTokenDe(String cuerpo) => (jsonDecode(cuerpo) as Map<String, dynamic>)['token'] as String;
