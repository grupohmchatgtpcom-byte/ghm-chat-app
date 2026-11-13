import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/avisos_push.dart';
import 'package:chat_ghm/api/bandeja_avisos.dart';
import 'package:chat_ghm/pantallas/llamada_ruta.dart';
import 'package:chat_ghm/pantallas/mi_ruta.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/rutas_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

const _aviso = 'Ya no llevas el pedido 2026/0499: ahora va con Lucas Hernández.';

/// Lo que manda el servidor a quien llevaba la ruta (`App\Entregas\CambioDeChofer`, 8b03f8a0): solo datos, sin chat.
Map<String, dynamic> _retirada(int ruta) => {
      'tipo': 'ruta_retirada',
      'ruta': '$ruta',
      'conv': '0',
      'mensaje': '0',
      'titulo': 'Ruta reasignada',
      'cuerpo': _aviso,
      'texto': _aviso,
      'autor': '',
      'grupo': '0',
      'no_leidos': '3',
    };

Map<String, dynamic> _ruta(int id, String estado) => {
      'id': id,
      'estado': estado,
      'nombre': estado == 'cerrada' ? 'Por aceptar' : (estado == 'aceptada' ? 'Por cargar' : 'Por entregar'),
      'paradas': 1,
      'hechas': 0,
      'cargadas': 0,
      'entregadas': 0,
      'clientes': ['MINI MARKET HILSAR CA'],
      'facturas': ['126767'],
      'folios': ['2026/0499'],
      'asigno': 'Zoar Rollings',
      'asignada': '12/11 09:28',
      'cambia_chofer': estado != 'en_curso',
    };

/// «Ruta reasignada» (12 nov 2026): a quien llevaba una ruta que pasó a otro chofer le llega `ruta_retirada`. Su llamada se
/// calla y avisa como un aviso normal; con la app delante, la llamada y la ruta se cierran y sus listas se ponen al día; con
/// la app en el fondo, al volver.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('el aviso dice qué ruta y qué pasó; sin texto, uno propio', () {
    final r = RutaRetirada.desde(_retirada(63));
    expect(r.ruta, 63);
    expect(r.titulo, 'Ruta reasignada');
    expect(r.texto, _aviso);

    final sinNada = RutaRetirada.desde({'tipo': 'ruta_retirada', 'ruta': 63});
    expect(sinNada.titulo, 'Ruta reasignada');
    expect(sinNada.texto, 'Esa ruta ahora la lleva otra persona.');
    expect(RutaRetirada.desde({'ruta': '7', 'cuerpo': '', 'texto': 'Ya no la llevas.'}).texto, 'Ya no la llevas.', reason: 'sin cuerpo, el texto');
  });

  group('la bandeja', () {
    late List<MethodCall> llamadas;
    const canal = MethodChannel('dexterous.com/flutter/local_notifications');
    final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      llamadas = [];
      mensajero.setMockMethodCallHandler(canal, (c) async {
        llamadas.add(c);
        return switch (c.method) {
          'initialize' => true,
          'getActiveNotifications' => <Object?>[],
          _ => null,
        };
      });
      // Las pruebas no corren en Android: el plugin de avisos habla por su canal, que aquí se escucha.
      AndroidFlutterLocalNotificationsPlugin.registerWith();
    });

    tearDown(() => mensajero.setMockMethodCallHandler(canal, null));

    List<MethodCall> de(String metodo) => llamadas.where((c) => c.method == metodo).toList();

    test('calla la llamada de esa ruta y avisa como un aviso normal, no como llamada', () async {
      await BandejaAvisos.recibir(_retirada(63));

      expect([for (final c in de('cancel')) (c.arguments as Map)['id']], [BandejaAvisos.idRuta + 63], reason: 'el timbre de esa ruta, nada más');
      final aviso = de('show').single.arguments as Map;
      expect(aviso['id'], BandejaAvisos.idRutaRetirada + 63, reason: 'aparte del de la llamada');
      expect(aviso['title'], 'Ruta reasignada');
      expect(aviso['body'], _aviso);
      final android = aviso['platformSpecifics'] as Map;
      expect(android['channelId'], 'mensajes', reason: 'el canal de los avisos de siempre, no el que suena como llamada');
      expect(android['fullScreenIntent'], isNot(true));
      expect(android['category'], isNot('call'));
      expect(leerCarga(aviso['payload'] as String)['ruta'], isNull, reason: 'tocarlo no abre una llamada');
    });

    test('tocarlo abre la app sin abrir ninguna llamada', () async {
      final rutas = <int>[];
      await BandejaAvisos.preparar(alRuta: rutas.add);
      await BandejaAvisos.atender(NotificationResponse(notificationResponseType: NotificationResponseType.selectedNotification, payload: jsonEncode({'retirada': 63})));
      expect(rutas, isEmpty);
    });

    test('sin ruta no hace nada, y la ruta nueva sigue sonando como una llamada', () async {
      await BandejaAvisos.recibir({..._retirada(0), 'ruta': '0'});
      expect(de('show'), isEmpty);
      expect(de('cancel'), isEmpty);

      await BandejaAvisos.recibir({'tipo': 'ruta_nueva', 'ruta': '58', 'titulo': 'Ruta nueva', 'cuerpo': 'Tienes una ruta nueva con 2 entrega(s).'});
      final llamada = de('show').single.arguments as Map;
      expect(llamada['id'], BandejaAvisos.idRuta + 58);
      expect((llamada['platformSpecifics'] as Map)['channelId'], 'rutas_llamada');
      expect(de('cancel'), isEmpty);
    });
  });

  group('las pantallas', () {
    late List<http.Request> pedidos;

    /// La ruta ya es de otro: el servidor contesta 403 a quien la llevaba.
    late bool yaNoEsSuya;
    late List<Map<String, dynamic>> misRutas;

    Api api() => Api(cliente: MockClient((r) async {
          pedidos.add(r);
          final p = r.url.path;
          if (p.endsWith('/proceso/inicio')) return respuestaJson({'ok': true, 'pasos': [], 'devoluciones': null, 'conteos': {}, 'mis_rutas': misRutas});
          if (p.endsWith('/rutas/panel')) return respuestaJson({'success': 1, 'todos': false, 'chofer': 'Luis', 'rutas': misRutas});
          final ruta = RegExp(r'/rutas/(\d+)$').firstMatch(p);
          if (ruta != null) {
            if (yaNoEsSuya) return respuestaJson({'message': 'Esa ruta no es tuya.'}, 403);
            final id = int.parse(ruta[1]!);
            return respuestaJson({
              'success': 1,
              'ruta': {
                ..._ruta(id, id == 58 ? 'cerrada' : 'aceptada'),
                'mia': true,
                'arma': false,
                'chofer': 'Luis',
                'salida': {'nombre': 'GHMOIL'},
                'lista': [
                  {'id': 21, 'pedido': 421, 'estado': 'pendiente', 'cargada': false, 'folio': '2026/0499', 'factura': '126767', 'cliente': 'MINI MARKET HILSAR CA', 'fotos': {}, 'lineas': []},
                ],
              },
            });
          }
          return respuestaJson({'success': 1});
        }));

    setUp(() {
      pedidos = [];
      yaNoEsSuya = false;
      misRutas = [_ruta(61, 'aceptada'), _ruta(62, 'en_curso')];
    });

    Future<void> abrir(WidgetTester tester, Widget Function() pantalla) async {
      tester.view.physicalSize = const Size(800, 1200);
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

    /// Lo que hace la app con el aviso delante (`AvisosPush`, al llegar por `onMessage`).
    Future<void> llega(WidgetTester tester, int ruta) async {
      AvisosPush.instancia.avisarRutaRetirada(_retirada(ruta));
      await tester.pumpAndSettle();
    }

    /// La app se va al fondo y vuelve, como lo dice Android.
    Future<void> alFondoYDeVuelta(WidgetTester tester) async {
      for (final e in [AppLifecycleState.paused, AppLifecycleState.resumed]) {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/lifecycle', const StringCodec().encodeMessage(e.toString()), (_) {});
      }
      await tester.pumpAndSettle();
    }

    int veces(String fin) => pedidos.where((r) => r.url.path.endsWith(fin)).length;

    testWidgets('con la app delante, la llamada de esa ruta se cuelga y dice por qué; la de otra ruta sigue', (tester) async {
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 58));
      expect(find.text('Ruta nueva'), findsOneWidget);

      await llega(tester, 99);
      expect(find.text('Ruta nueva'), findsOneWidget, reason: 'es de otra ruta');

      await llega(tester, 58);
      expect(find.text('Ruta nueva'), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
      expect(find.text(_aviso), findsOneWidget);
    });

    testWidgets('la ruta abierta de quien la llevaba se cierra, y con ella lo que tenía encima', (tester) async {
      await abrir(tester, () => MiRutaPantalla(api: api(), rutaId: 61));
      expect(find.text('Ve por la mercancía'), findsOneWidget);
      // Estaba recibiendo un pedido.
      await tester.tap(find.byKey(const ValueKey('mr_carga_21')));
      await tester.pumpAndSettle();
      expect(find.text('Recibir · MINI MARKET HILSAR CA'), findsOneWidget);

      await llega(tester, 61);

      expect(find.text('Recibir · MINI MARKET HILSAR CA'), findsNothing);
      expect(find.text('Ve por la mercancía'), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
      expect(find.text(_aviso), findsOneWidget);
    });

    testWidgets('el inicio del proceso y el panel del chofer se ponen al día', (tester) async {
      await abrir(tester, () => ProcesoPantalla(api: api()));
      expect(find.byKey(const ValueKey('rp_ruta_61')), findsOneWidget);
      final antes = veces('/proceso/inicio');

      misRutas = [_ruta(62, 'en_curso')];
      await llega(tester, 61);

      expect(veces('/proceso/inicio'), antes + 1);
      expect(find.byKey(const ValueKey('rp_ruta_61')), findsNothing, reason: 'ya no es suya');
      expect(find.byKey(const ValueKey('rp_ruta_62')), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      misRutas = [_ruta(61, 'aceptada')];
      await abrir(tester, () => Scaffold(body: ListView(children: [PanelDeRutas(api: api())])));
      final antesPanel = veces('/rutas/panel');
      misRutas = [];
      await llega(tester, 61);

      expect(veces('/rutas/panel'), antesPanel + 1);
      expect(find.text('Aún no tienes rutas'), findsOneWidget);
    });

    testWidgets('con la app en el fondo, al volver la llamada se vuelve a leer y se cuelga si ya no es suya', (tester) async {
      await abrir(tester, () => LlamadaRutaPantalla(api: api(), rutaId: 58));
      final antes = veces('/rutas/58');

      await alFondoYDeVuelta(tester);
      expect(veces('/rutas/58'), antes + 1, reason: 'al volver, se vuelve a leer');
      expect(find.text('Ruta nueva'), findsOneWidget, reason: 'sigue siendo suya');

      yaNoEsSuya = true;
      await alFondoYDeVuelta(tester);
      expect(find.text('Ruta nueva'), findsNothing);
      expect(find.text('Esa ruta no es tuya.'), findsOneWidget);
    });

    testWidgets('con la app en el fondo, al volver la ruta por cargar se cierra si ya no es suya', (tester) async {
      await abrir(tester, () => MiRutaPantalla(api: api(), rutaId: 61));
      yaNoEsSuya = true;

      await alFondoYDeVuelta(tester);

      expect(find.text('Ve por la mercancía'), findsNothing);
      expect(find.text('abrir'), findsOneWidget);
      expect(find.text('Esa ruta no es tuya.'), findsOneWidget);
    });

    testWidgets('al volver del fondo, el inicio del proceso vuelve a leer sus rutas', (tester) async {
      await abrir(tester, () => ProcesoPantalla(api: api()));
      final antes = veces('/proceso/inicio');

      await alFondoYDeVuelta(tester);

      expect(veces('/proceso/inicio'), antes + 1);
    });
  });
}
