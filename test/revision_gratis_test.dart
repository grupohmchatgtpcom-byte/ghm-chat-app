import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/revision_gratis_estado.dart';
import 'package:chat_ghm/pantallas/revision_gratis.dart';
import 'package:chat_ghm/pantallas/revision_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

Map<String, dynamic> _inicio() => {
      'ok': true,
      'zonas': [
        {
          'clave': 'capo',
          'titulo': 'Bajo el capó',
          'puntos': [
            {'clave': 'bateria', 'titulo': 'Batería'},
            {'clave': 'refrigerante', 'titulo': 'Refrigerante'},
          ],
        },
      ],
      'aceites': ['VOLTEX', 'SHELL'],
      'viscosidades': ['15W40', '20W50'],
      'tipos': ['Mineral', 'Sintético'],
      'marcas_carro': ['TOYOTA', 'FORD'],
      'proximos_km': [3000, 5000],
      'proximos_meses': [1, 2],
      'ubicaciones': [
        {'id': 19, 'nombre': 'GHMOIL'},
      ],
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

Map<String, dynamic> _ficha({bool conCarro = true, String? nombre = 'Zoila Prueba'}) => {
      'ok': true,
      'cliente': {'id': nombre == null ? null : 7, 'cedula': '12345678', 'nombre': nombre, 'telefono': null, 'contact_id': null},
      'vehiculos': [if (conCarro) _carro()],
    };

/// «Revisión gratis» (app 0.9.22): lo que se manda y lo que se pide antes de guardar. Las reglas son las del servidor
/// (`App\RevisionGratis\Registro`); el recorrido, el de `chat/revision_gratis.blade.php`.
void main() {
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

    test('«Igual que la última vez» copia el aceite, y una marca que no está queda como otra', () {
      final r = RevisionNueva(vehiculoId: 5)
        ..igualQue({'aceite_marca': 'CASTROL', 'aceite_viscosidad': '20W50', 'aceite_tipo': 'Mineral', 'aceite_cantidad': '5 potes', 'filtro': 'LP-101'}, ['VOLTEX']);

      expect(r.aceiteOtra, isTrue);
      expect(r.potes, 5);
      expect(r.filtro, 'LP-101');
    });
  });

  group('la herramienta', () {
    late List<http.Request> enviados;
    late Directory carpeta;

    setUp(() {
      enviados = [];
      carpeta = Directory.systemTemp.createTempSync('revision');
      final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
      camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    });

    tearDown(() {
      camaraDePrueba = null;
      carpeta.deleteSync(recursive: true);
    });

    Api api({Map<String, dynamic>? ficha}) => Api(cliente: MockClient((r) async {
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
          if (ruta.endsWith('/inicio')) return respuestaJson(_inicio());
          if (ruta.endsWith('/ficha')) return respuestaJson(ficha ?? _ficha());
          if (ruta.contains('/carro/')) return respuestaJson({'ok': true, 'vehiculo': _carro(), 'visitas': []});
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

    Future<void> buscar(WidgetTester tester) async {
      await tester.enterText(find.byKey(const ValueKey('rv_cedula')), '12345678');
      await tocar(tester, 'rv_buscar');
    }

    testWidgets('una cédula que no está pide el nombre, y el cliente nace con su primer carro', (tester) async {
      await abrir(tester, api(ficha: _ficha(conCarro: false, nombre: null)));
      await buscar(tester);

      expect(find.text('Cliente nuevo'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('rv_nombre')), 'Zoila Prueba');
      await tocar(tester, 'rv_cliente_seguir');
      expect(find.text('Ficha del cliente'), findsOneWidget);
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
      expect(c['nombre'], 'Zoila Prueba');
      expect(c['marca'], 'TOYOTA');
      expect(c['foto'], 'firmada');
      expect(c['location_id'], '19');
      expect(find.text('TOYOTA COROLLA 2015'), findsOneWidget);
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

  group('el panel', () {
    late List<http.Request> enviados;

    Api api({bool ver = true, bool gestionar = true}) => Api(cliente: MockClient((r) async {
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

    testWidgets('resume las cifras, y marcar contactado saca al cliente de la lista', (tester) async {
      await abrir(tester, api());
      expect(find.text('12'), findsOneWidget);

      await tester.tap(find.widgetWithText(Tab, 'Por contactar'));
      await tester.pumpAndSettle();
      expect(find.text('Venció hace 3 días'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rp_contactar_8')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rp_contactado_si')));
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/revision-gratis/contactar/8'));
      expect(find.text('Venció hace 3 días'), findsNothing);
    });

    testWidgets('quien solo gestiona ve las tiendas, y crea el portal', (tester) async {
      await abrir(tester, api(ver: false));

      expect(find.text('Resumen'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('rp_crear_19')));
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/revision-gratis/tiendas/19'));
    });
  });
}

String aTokenDe(String cuerpo) => (jsonDecode(cuerpo) as Map<String, dynamic>)['token'] as String;
