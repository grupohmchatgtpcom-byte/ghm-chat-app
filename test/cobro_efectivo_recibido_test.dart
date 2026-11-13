import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

const _pendiente = {'pendiente': true, 'por': null, 'fecha': null, 'nota': '', 'puede': true};
const _yaRecibido = {'pendiente': false, 'por': 'María Figueroa', 'fecha': '2026-11-13 10:05:00', 'nota': '', 'puede': false};

/// Un cobro en efectivo como lo manda `CobrosChat::snapshot` desde el 13 nov 2026 (`recibido`, `RecibidoEfectivo`).
/// Sin [recibido] y con [conClave] en false, como lo manda un servidor de antes.
Map<String, dynamic> _cobro(int id, {Map<String, dynamic>? recibido, bool conClave = true, List<String> facturas = const ['126767']}) => {
      'id': id,
      'existe': true,
      'clase': 'cobro',
      'estado': 'registrado',
      'estado_label': 'Registrado',
      'cliente': {'id': 5, 'nombre': 'MINI MARKET HILSAR CA'},
      'metodo': 'efectivo_usd',
      'metodo_label': 'Efectivo en dólares',
      'banco': '',
      'monto_bs': 0,
      'tasa': 0,
      'total_usd': 75,
      'ref': '',
      'fecha_pago': '2026-11-13',
      'facturas': [for (final f in facturas) {'numero': f, 'monto': 75 / facturas.length}],
      'reporto': {'id': 3, 'nombre': 'Luis Gómez'},
      'registrado_en': '2026-11-13 09:50:00',
      'verificado': null,
      'procesado': null,
      'fotos': 0,
      'eliminacion': null,
      if (conClave) 'recibido': recibido,
    };

/// «Marcar como recibido» y «Ver factura» de la ficha del cobro (servidor 50d96e92, 885b95dc, f43f52a1 y 2d5fdb5c, 13 nov
/// 2026, en producción): el paso «Recibido» de Administración entre Registrado y Verificado, el botón que pregunta antes
/// de mandar, la factura impresa, y un servidor de antes, con el que todo sigue como en la 0.9.36.
void main() {
  late List<http.Request> pedidos;

  /// El cobro que contesta `estado`, lo que contesta `recibir` y lo que contesta `factura_impresa`.
  late Map<String, dynamic> enEstado;
  late http.Response Function() alRecibir;
  late http.Response Function() alFactura;

  Api api() => Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.method == 'POST') return alRecibir();
        if (r.url.queryParameters['accion'] == 'factura_impresa') return alFactura();
        return respuestaJson({
          'ok': true,
          'cobros': {'${enEstado['id']}': enEstado},
          'puede_cxc2': false,
        });
      }));

  setUp(() {
    pedidos = [];
    alRecibir = () => respuestaJson({'ok': false, 'error': 'Sin respuesta.'}, 500);
    alFactura = () => respuestaJson({'ok': true, 'url': 'https://sistema.grupohmvenezuela.com/invoice/abc123'});
  });

  /// Lo que se abre con `launchUrl` (el canal de `url_launcher` en las pruebas).
  List<String> escucharEnlaces() {
    const canal = MethodChannel('plugins.flutter.io/url_launcher');
    final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final abiertos = <String>[];
    mensajero.setMockMethodCallHandler(canal, (c) async {
      if (c.method == 'launch') abiertos.add('${(c.arguments as Map)['url']}');
      return true;
    });
    addTearDown(() => mensajero.setMockMethodCallHandler(canal, null));
    return abiertos;
  }

  /// La ficha como llega en el mensaje (`recibido.puede` en false: el botón es de quien mira) y, al momento, la de `estado`.
  Future<void> pintar(WidgetTester tester, Map<String, dynamic> enMensaje) async {
    final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': enMensaje['id'], 'snapshot': enMensaje});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api(), mensajeId: 5, miId: 9)))),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  Future<void> tocar(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Dónde empieza un paso de la línea («Registrado» sale también en la etiqueta del estado, arriba: el paso es el último).
  double izquierda(WidgetTester tester, String t) => tester.getTopLeft(find.text(t).last).dx;

  testWidgets('por recibir: el paso «Recibido» entre Registrado y Verificado, la línea y, a Administración, el botón', (tester) async {
    enEstado = _cobro(1401, recibido: _pendiente);
    await pintar(tester, _cobro(1401, recibido: {..._pendiente, 'puede': false}));

    expect(find.text('Recibido'), findsOneWidget);
    expect(izquierda(tester, 'Registrado'), lessThan(izquierda(tester, 'Recibido')));
    expect(izquierda(tester, 'Recibido'), lessThan(izquierda(tester, 'Verificado')));
    expect(find.text('Efectivo por recibir en Administración'), findsOneWidget);
    expect(find.text('Marcar como recibido'), findsOneWidget, reason: '`estado` dice que quien mira puede');
    expect(find.text('Ver factura'), findsOneWidget);
    expect(find.text('Historial de la factura'), findsOneWidget, reason: 'el «Ver la factura» de antes');
    expect(find.text('Ver la factura'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sin `puede` no hay botón (no se añade otra condición); ya recibido, el paso hecho con quién y cuándo', (tester) async {
    enEstado = _cobro(1402, recibido: {..._pendiente, 'puede': false});
    await pintar(tester, enEstado);
    expect(find.text('Efectivo por recibir en Administración'), findsOneWidget);
    expect(find.text('Marcar como recibido'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    enEstado = _cobro(1403, recibido: _yaRecibido);
    await pintar(tester, enEstado);
    expect(find.text('Recibido'), findsOneWidget);
    expect(find.text('María · 13/11'), findsOneWidget);
    expect(find.text('Efectivo por recibir en Administración'), findsNothing);
    expect(find.text('Marcar como recibido'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('el botón pregunta antes de mandar nada; «Sí» manda `recibir` y pinta la ficha que devuelve el servidor', (tester) async {
    enEstado = _cobro(1404, recibido: _pendiente);
    alRecibir = () => respuestaJson({'ok': true, 'msg': 'Efectivo recibido. Ya se puede verificar.', 'cobro': _cobro(1404, recibido: _yaRecibido)});
    await pintar(tester, enEstado);

    await tocar(tester, find.byKey(const ValueKey('cobro_recibir')));
    expect(find.text(textoConfirmarRecibido), findsOneWidget);
    expect(textoConfirmarRecibido, '¿Ya tienes el efectivo de este cobro en la mano? Se marca como recibido y pasa a verificación.');
    await tocar(tester, find.byKey(const ValueKey('cobro_recibir_no')));
    expect(pedidos.where((r) => r.method == 'POST'), isEmpty, reason: '«Todavía no» no manda nada');

    await tocar(tester, find.byKey(const ValueKey('cobro_recibir')));
    await tocar(tester, find.byKey(const ValueKey('cobro_recibir_si')));

    final post = pedidos.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, endsWith('/ajax/cobro'));
    expect(post.bodyFields, {'accion': 'recibir', 'id': '1404'});
    expect(find.text('✅ Efectivo recibido. Ya se puede verificar.'), findsOneWidget);
    expect(find.text('Marcar como recibido'), findsNothing, reason: 'la ficha nueva, sin esperar al minuto');
    expect(find.text('Efectivo por recibir en Administración'), findsNothing);
    expect(find.text('María · 13/11'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('si el servidor dice que no, lo dice y el botón vuelve', (tester) async {
    enEstado = _cobro(1405, recibido: _pendiente);
    alRecibir = () => respuestaJson({'ok': false, 'error': 'Ese efectivo ya se marcó como recibido.'}, 422);
    await pintar(tester, enEstado);

    await tocar(tester, find.byKey(const ValueKey('cobro_recibir')));
    await tocar(tester, find.byKey(const ValueKey('cobro_recibir_si')));

    expect(find.text('⚠️ Ese efectivo ya se marcó como recibido.'), findsOneWidget);
    expect(find.text('Marcar como recibido'), findsOneWidget);
    final InkWell boton = tester.widget(find.descendant(of: find.byKey(const ValueKey('cobro_recibir')), matching: find.byType(InkWell)));
    expect(boton.onTap, isNotNull, reason: 'se puede volver a intentar');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Ver factura» pide la factura impresa de ese cobro y la abre; un error se dice', (tester) async {
    final abiertos = escucharEnlaces();
    enEstado = _cobro(1406, recibido: null);
    await pintar(tester, enEstado);
    expect(find.text('Recibido'), findsNothing, reason: 'este cobro no lleva el paso');

    await tocar(tester, find.text('Ver factura'));

    final pedido = pedidos.lastWhere((r) => r.url.queryParameters['accion'] == 'factura_impresa');
    expect(pedido.url.path, endsWith('/ajax/cobro'));
    expect(pedido.url.queryParameters, {'accion': 'factura_impresa', 'id': '1406', 'numero': '126767'});
    expect(abiertos, ['https://sistema.grupohmvenezuela.com/invoice/abc123']);

    alFactura = () => respuestaJson({'ok': false, 'error': 'No se encontró esa factura en el cobro.'}, 404);
    await tocar(tester, find.text('Ver factura'));
    expect(find.text('No se encontró esa factura en el cobro.'), findsOneWidget);
    expect(abiertos, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('con varias facturas, un botón por factura y hasta tres, y «Historial de las facturas»', (tester) async {
    enEstado = _cobro(1407, recibido: null, facturas: ['126801', '126802', '126803', '126804']);
    await pintar(tester, enEstado);

    for (final n in ['126801', '126802', '126803']) {
      expect(find.text('Factura $n'), findsOneWidget);
    }
    expect(find.text('Factura 126804'), findsNothing);
    expect(find.text('Ver factura'), findsNothing);
    expect(find.text('Historial de las facturas'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un servidor sin `recibido` ni las dos acciones: la ficha como en la 0.9.36', (tester) async {
    enEstado = _cobro(1408, conClave: false);
    await pintar(tester, enEstado);

    expect(find.text('Recibido'), findsNothing);
    expect(find.text('Efectivo por recibir en Administración'), findsNothing);
    expect(find.text('Marcar como recibido'), findsNothing);
    expect(find.text('Ver factura'), findsNothing);
    expect(find.text('Historial de la factura'), findsNothing);
    expect(find.text('Ver la factura'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
