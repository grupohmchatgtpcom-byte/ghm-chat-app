import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/eliminacion_cobro.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La solicitud de eliminación (contrato de 9037fc3a, 28 oct 2026): la ficha, su detalle y «Mis cobros». Solo para
/// DESCUENTOS desde 2aeb58c4: a un cobro el servidor le manda los permisos en false y la app no enseña nada.
Map<String, dynamic> cobro(int id, {Map<String, dynamic>? eliminacion}) => {
      'id': id,
      'existe': true,
      'clase': 'descuento',
      'descuento_tipo': 'general',
      'estado': 'procesado',
      'estado_label': 'Procesado',
      'cliente': {'id': 5, 'nombre': 'Inversiones Delta'},
      'metodo_label': 'Pago móvil',
      'banco': 'Banesco',
      'monto_bs': 0,
      'tasa': 0,
      'total_usd': 120,
      'ref': '7788',
      'fecha_pago': '2026-10-27',
      'facturas': [
        {'numero': 'F-9', 'monto': 120},
      ],
      'reporto': {'id': 3, 'nombre': 'Luis Gómez'},
      'registrado_en': '2026-10-27 12:00:00',
      'verificado': {'por': 'Ana Ruiz', 'fecha': '2026-10-27 12:30:00', 'nota': ''},
      'procesado': {'por': 'Ana Ruiz', 'fecha': '2026-10-27 13:00:00', 'nota': ''},
      'fotos': 0,
      'eliminacion': eliminacion,
    };

Map<String, dynamic> eliminacion({
  Map<String, dynamic>? pendiente,
  Map<String, dynamic>? ultima,
  bool solicitar = false,
  bool resolver = false,
  bool procesado = false,
  int? cierre,
}) =>
    {'pendiente': pendiente, 'ultima': ultima, 'puede_solicitar': solicitar, 'puede_resolver': resolver, 'procesado': procesado, 'en_cierre': cierre};

const pedida = {'motivo': 'Lo registré dos veces', 'por': 'Luis Gómez', 'fecha': '2026-10-28 15:10:00'};

/// El servidor de las fichas: `estado` con el cobro de cada prueba, y el POST de la eliminación con su respuesta.
MockClient servidor(Map<String, dynamic> enEstado, List<http.Request> posts, Future<http.Response> Function(http.Request) alPost) =>
    MockClient((r) async {
      if (r.method == 'POST') {
        posts.add(r);
        return alPost(r);
      }
      return respuestaJson({
        'ok': true,
        'cobros': {'${enEstado['id']}': enEstado},
        'puede_cxc2': false,
      });
    });

Future<void> pintarFicha(WidgetTester tester, Api api, Map<String, dynamic> s) async {
  final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': s['id'], 'snapshot': s});
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3)))),
  ));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
}

void main() {
  test('el texto de un cobro borrado a pedido de alguien, sin un punto de más tras la hora', () {
    expect(
      textoCobroEliminado({
        'eliminacion': {
          'ultima': {'estado': 'aprobada', 'motivo': 'Duplicado', 'por': 'Luis Gómez', 'resolvio': 'Lismaury Pérez', 'fecha': '2026-10-28 15:20:00'},
        },
      }),
      'Se eliminó a pedido de Luis Gómez; lo aprobó Lismaury Pérez · 28/10/2026 • 3:20 p. m. «Duplicado»',
    );
    expect(textoCobroEliminado({'eliminacion': {'ultima': {'estado': 'rechazada', 'por': 'Luis'}}}), '', reason: 'rechazada no es borrado');
    expect(textoCobroEliminado({'eliminacion': {'ultima': {'estado': 'revertida', 'por': 'Luis'}}}), '', reason: 'revertida: se restauró (#1482)');
    expect(textoCobroEliminado({'eliminacion': null}), '');
  });

  testWidgets('un cobro (un pago) no se elimina así: con los permisos en false, ni botón ni aviso (2aeb58c4)', (tester) async {
    final pago = {...cobro(900), 'clase': 'cobro', 'descuento_tipo': null};
    final api = Api(cliente: servidor({...pago, 'eliminacion': eliminacion()}, <http.Request>[], (r) async => respuestaJson({'ok': false}, 422)));
    await pintarFicha(tester, api, pago);
    expect(find.text('Cobro #900'), findsOneWidget);
    expect(find.text('Solicitar eliminación'), findsNothing);
    expect(find.textContaining('Eliminación pedida'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('una eliminación revertida sobre un registro que existe no enseña nada, como la web (#1482)', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ZonaEliminacionCobro(
          api: Api(),
          id: 1482,
          eliminacion: eliminacion(ultima: {'estado': 'revertida', 'motivo': 'Duplicado', 'por': 'Luis Gómez', 'resolvio': 'Lismaury Pérez', 'nota': ''}),
          alResponder: (_) {},
        ),
      ),
    ));
    expect(find.textContaining('liminó'), findsNothing);
    expect(find.byType(InkWell), findsNothing);
  });

  testWidgets('un cobro todavía registrado también se pide eliminar, y los textos dicen «cobro» (30 oct 2026)', (tester) async {
    // Un número propio: la ficha recuerda lo pedido de cada cobro unos segundos, y el 902 es de la prueba siguiente.
    final api = Api(cliente: servidor(cobro(912, eliminacion: {...eliminacion(solicitar: true), 'que': 'cobro'}), [], (r) async => respuestaJson({'ok': true})));
    await pintarFicha(tester, api, cobro(912));
    await tester.ensureVisible(find.text('Solicitar eliminación'));
    await tester.tap(find.text('Solicitar eliminación'));
    await tester.pumpAndSettle();
    expect(find.text('¿Por qué hay que eliminar este cobro?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('quien pidió el descuento pide eliminarlo con su motivo (mínimo 5 letras) y la ficha pasa a esperar a CxC', (tester) async {
    final posts = <http.Request>[];
    final api = Api(
      cliente: servidor(cobro(901, eliminacion: eliminacion(solicitar: true)), posts, (r) async {
        return respuestaJson({
          'ok': true,
          'msg': 'Solicitud enviada a CxC.',
          'cobro': cobro(901, eliminacion: eliminacion(pendiente: pedida)),
        });
      }),
    );
    await pintarFicha(tester, api, cobro(901));
    expect(find.text('Solicitar eliminación'), findsOneWidget);

    await tester.ensureVisible(find.text('Solicitar eliminación'));
    await tester.tap(find.text('Solicitar eliminación'));
    await tester.pumpAndSettle();
    expect(find.text('Enviar a CxC'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'dup');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Enviar a CxC')).onPressed, isNull, reason: 'el servidor pide 5 letras');
    await tester.enterText(find.byType(TextField), '  Lo registré dos veces ');
    await tester.pump();
    await tester.tap(find.text('Enviar a CxC'));
    await tester.pumpAndSettle();

    expect(posts.single.url.path, endsWith('/ajax/cobro'));
    expect(posts.single.bodyFields, {'accion': 'solicitar_eliminacion', 'id': '901', 'texto': 'Lo registré dos veces'});
    expect(find.text('✅ Solicitud enviada a CxC.'), findsOneWidget);
    expect(find.textContaining('Eliminación pedida'), findsOneWidget);
    expect(find.textContaining('Esperando la respuesta de CxC.'), findsOneWidget);
    expect(find.text('Solicitar eliminación'), findsNothing, reason: 'una pendiente a la vez');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('CxC ve los avisos de procesado y de cierre, aprueba y la ficha queda borrada con quién y por qué', (tester) async {
    final posts = <http.Request>[];
    final api = Api(
      cliente: servidor(cobro(902, eliminacion: eliminacion(pendiente: pedida, resolver: true, procesado: true, cierre: 14)), posts, (r) async {
        return respuestaJson({
          'ok': true,
          'msg': 'Cobro eliminado.',
          'cobro': {
            'id': 902,
            'existe': false,
            'estado': 'borrado',
            'estado_label': 'Borrado en CxC2',
            'eliminacion': eliminacion(ultima: {
              'estado': 'aprobada',
              'motivo': 'Lo registré dos veces',
              'por': 'Luis Gómez',
              'resolvio': 'Lismaury Pérez',
              'fecha': '2026-10-28 15:20:00',
              'nota': '',
            }),
          },
        });
      }),
    );
    await pintarFicha(tester, api, cobro(902));
    expect(find.textContaining('«Lo registré dos veces»'), findsOneWidget);
    expect(find.textContaining('Esperando la respuesta de CxC.'), findsNothing, reason: 'quien resuelve no espera');
    expect(find.text('Está procesado: al eliminarlo se quita de la factura y esta vuelve a deber ese monto.'), findsOneWidget);
    expect(find.text('Está en el cierre de cobranza #14: eliminarlo no cambia ese cierre. Avisa a Administración.'), findsOneWidget);
    expect(find.text('No eliminar'), findsOneWidget);

    await tester.ensureVisible(find.text('Aprobar y eliminar'));
    await tester.tap(find.text('Aprobar y eliminar'));
    await tester.pumpAndSettle();
    expect(find.text('Aprobar y eliminar el descuento'), findsOneWidget);
    expect(find.text('Está procesado: al eliminarlo se quita de la factura y esta vuelve a deber ese monto.'), findsNWidgets(2), reason: 'también en el cuadro');
    await tester.tap(find.text('Eliminar el descuento'));
    await tester.pumpAndSettle();

    expect(posts.single.bodyFields, {'accion': 'aprobar_eliminacion', 'id': '902', 'texto': ''}, reason: 'la nota es opcional');
    expect(find.text('Borrado'), findsOneWidget);
    expect(find.text('Se eliminó a pedido de Luis Gómez; lo aprobó Lismaury Pérez · 28/10/2026 • 3:20 p. m. «Lo registré dos veces»'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('un «no» del servidor sale en el aviso y el botón vuelve a quedar para intentarlo', (tester) async {
    final posts = <http.Request>[];
    final api = Api(
      cliente: servidor(cobro(903, eliminacion: eliminacion(pendiente: pedida, resolver: true)), posts, (r) async {
        return respuestaJson({'ok': false, 'error': 'Esa solicitud ya se respondió.'}, 422);
      }),
    );
    await pintarFicha(tester, api, cobro(903));
    await tester.ensureVisible(find.text('No eliminar'));
    await tester.tap(find.text('No eliminar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Está bien registrado');
    await tester.pump();
    await tester.tap(find.text('Responder'));
    await tester.pumpAndSettle();

    expect(posts.single.bodyFields['accion'], 'rechazar_eliminacion');
    expect(find.text('⚠️ Esa solicitud ya se respondió.'), findsOneWidget);
    final boton = tester.widget<InkWell>(find.ancestor(of: find.text('No eliminar'), matching: find.byType(InkWell)).first);
    expect(boton.onTap, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Mis cobros: la marca «Eliminación pedida»; en el detalle, la respuesta de CxC y pedirla otra vez', (tester) async {
    final pedidas = <String>[];
    final api = Api(cliente: MockClient((r) async {
      final accion = r.url.queryParameters['accion'] ?? '';
      pedidas.add(accion);
      switch (accion) {
        case 'mis_cobros':
          return respuestaJson({
            'ok': true,
            'mios': [
              {'id': 904, 'cliente': 'Inversiones Delta', 'fecha': '2026-10-27', 'total_usd': 120, 'estado': 'procesado', 'eliminacion_pendiente': true},
              {'id': 905, 'cliente': 'Taller Luis', 'fecha': '2026-10-26', 'total_usd': 80, 'estado': 'verificado', 'eliminacion_pendiente': false},
            ],
            'de_mis_clientes': [],
          });
        case 'detalle':
          return respuestaJson({
            'ok': true,
            'cobro': {
              ...cobro(905),
              'pasos': [
                {'label': 'Registrado', 'hecho': true, 'fecha': '2026-10-26 10:00:00', 'quien': 'Luis Gómez'},
              ],
              'eliminacion': eliminacion(
                solicitar: true,
                ultima: {'estado': 'rechazada', 'motivo': 'Duplicado', 'por': 'Luis Gómez', 'resolvio': 'Lismaury Pérez', 'fecha': '2026-10-28 15:30:00', 'nota': 'Ya está bien'},
              ),
            },
          });
      }
      return respuestaJson({'ok': false, 'error': 'Acción desconocida'}, 400);
    }));
    final e = CobroEstado(api: api, local: AlmacenEnMemoria(), miId: 3);
    await tester.pumpWidget(MaterialApp(home: MisCobrosPantalla(estado: e)));
    await tester.pumpAndSettle();
    expect(find.text('Eliminación pedida'), findsOneWidget, reason: 'solo en el que espera a CxC');

    await tester.tap(find.text('Taller Luis'));
    await tester.pumpAndSettle();
    expect(find.text('No se eliminó (Lismaury Pérez): «Ya está bien»'), findsOneWidget);
    expect(find.text('Solicitar eliminación'), findsOneWidget, reason: 'rechazada, se puede pedir otra vez');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(pedidas.where((a) => a == 'mis_cobros').length, 2, reason: 'al volver del detalle, la lista al día');
    e.dispose();
  });
}
