import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cambio_negociacion.dart';
import 'package:chat_ghm/ui/ficha_cambio_negociacion.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Cambio de negociación» (0.9.17, 4 nov 2026): la ficha del chat con su estado de hoy y sus botones, y la herramienta del
// ⊞ (pedir en cuatro pasos, con el buscador de facturas, y responder). Las respuestas son las de
// `CambioNegociacionController` (`App\Negociacion\AvisoCambio::ficha` y `estados`, `Cartera`).

Map<String, dynamic> negociacion(String condicion, String moneda) => {
      'nombre': '${condicion == 'contado' ? 'Contado' : 'Crédito'} · ${moneda == 'bcv' ? 'BCV' : 'Divisa'}',
      'condicion': condicion,
      'moneda': moneda,
      'modalidad': null,
      'vacia': false,
    };

final pasosPorAprobar = [
  {'clave': 'solicitada', 't': 'Solicitada', 'hecho': true, 'quien': 'Luis Gómez', 'cuando': '2026-11-04 09:00:00', 'nota': 'El cliente pagará en divisas esta semana'},
  {'clave': 'gerente', 't': 'Aprobación del gerente', 'hecho': false},
  {'clave': 'direccion', 't': 'Procesada por Dirección', 'hecho': false},
];

final acciones = [
  {'clave': 'aprobar', 'etiqueta': 'Aprobar', 'estilo': 'principal', 'pregunta': '¿Por qué la apruebas?', 'ayuda': 'La lee el vendedor.', 'obligatoria': true, 'min': 5},
  {'clave': 'rechazar', 'etiqueta': 'Rechazar', 'estilo': 'peligro', 'pregunta': '¿Por qué la rechazas?', 'ayuda': '', 'obligatoria': true, 'min': 5},
];

Map<String, dynamic> estadoPorAprobar({bool conAcciones = true}) => {
      'existe': true,
      'estado': 'por_aprobar',
      'estado_label': 'Por aprobar',
      'estado_color': '#93540a',
      'estado_fondo': '#fff4e2',
      'pasos': pasosPorAprobar,
      'acciones': conAcciones ? acciones : <Object>[],
      'descuento': {
        'items': [
          {'clave': 'producto', 'nombre': 'Por producto', 'pct': 10, 'usd': 20},
        ],
        'total_pct': 10,
        'total_usd': 20,
      },
    };

Map<String, dynamic> estadoPorProcesar() => {
      'existe': true,
      'estado': 'por_procesar',
      'estado_label': 'Por procesar',
      'estado_color': '#00286a',
      'estado_fondo': '#e9eff9',
      'pasos': [
        pasosPorAprobar[0],
        {'clave': 'gerente', 't': 'Aprobación del gerente', 'hecho': true, 'quien': 'Ana Gerente', 'cuando': '2026-11-04 10:00:00', 'nota': 'De acuerdo'},
        pasosPorAprobar[2],
      ],
      'acciones': <Object>[],
    };

/// La foto de la ficha, como la publica `AvisoCambio::ficha` (sin el descuento: las viejas no lo traen).
Map<String, dynamic> snapshot() => {
      'formato': 'cambio_negociacion',
      'id': 12,
      'estado': 'por_aprobar',
      'estado_label': 'Por aprobar',
      'estado_color': '#93540a',
      'estado_fondo': '#fff4e2',
      'antes': negociacion('credito', 'bcv'),
      'nueva': negociacion('contado', 'divisa'),
      'motivo': 'El cliente pagará en divisas esta semana',
      'pasos': pasosPorAprobar,
      'solicitante': {'id': 8, 'nombre': 'Luis Gómez'},
      'cliente': {'nombre': 'Inversiones Delta', 'codigo': 'GHM-1'},
      'factura': {
        'id': 501,
        'numero': 'F-1',
        'fecha': '2026-10-01 10:00:00',
        'total': 200,
        'saldo': 150,
        'dias_vencida': 12,
        'ubicacion': 'GHMOIL',
        'lineas': [
          {'producto': 'Aceite 20W50', 'imagen': null, 'cantidad': 2, 'subtotal': 100},
        ],
        'mas_lineas': 0,
      },
    };

/// La factura entera (`Cartera::detalle`).
Map<String, dynamic> facturaEntera() => {
      'id': 501,
      'numero': 'F-1',
      'fecha': '2026-10-01 10:00:00',
      'total': 200,
      'saldo': 150,
      'pagado': 50,
      'vence': '2026-10-15',
      'dias_vencida': 12,
      'ubicacion': 'GHMOIL',
      'vendedor': 'Luis Gómez',
      'cliente': 'Inversiones Delta',
      'negociacion': negociacion('credito', 'bcv'),
      'descuento': estadoPorAprobar()['descuento'],
      'nota': '',
      'lineas': [
        {'producto': 'Aceite 20W50', 'sku': 'AC-1', 'imagen': null, 'cantidad': 2, 'precio': 50, 'precio_lista': 55, 'descuento_pct': 10, 'subtotal': 100},
      ],
      'mas_lineas': 0,
      'pagos': [
        {'metodo': 'Efectivo', 'monto': 50, 'fecha': '2026-10-02', 'referencia': ''},
      ],
    };

void pantallaDeTelefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  setUp(EstadosNegociacion.olvidar);

  test('la ficha `cambio_negociacion` tiene su tarjeta, antes que el cobro', () {
    final f = FichaAccion(clave: 'cambio_negociacion', entidadTipo: 'cambio_negociacion', entidadId: 12, snapshot: snapshot());
    expect(tipoDeFicha(f), TipoFicha.cambioNegociacion);
    expect(pctNeg(12.5), '12,5 %');
    expect(pctNeg(10), '10 %');
    expect(sinAcentosNeg('Crédito Ñandú'), 'credito nandu');
  });

  testWidgets('la ficha: su estado de hoy, el descuento, los botones de quien mira y aprobar con la observación', (tester) async {
    pantallaDeTelefono(tester);
    final pedidos = <http.Request>[];
    var estado = estadoPorAprobar();
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      final p = r.url.path;
      if (p.endsWith('/cambios-negociacion/api/estados')) {
        return respuestaJson({
          'ok': true,
          'estados': {'12': estado},
        });
      }
      if (p.endsWith('/cambios-negociacion/12/aprobar')) {
        estado = estadoPorProcesar();
        return respuestaJson({'ok': true, 'msg': 'Aprobada: pasa a Dirección.', 'estado': estado});
      }
      if (p.endsWith('/cambios-negociacion/api/12/factura')) {
        return respuestaJson({'ok': true, 'factura': facturaEntera(), 'solicitud': snapshot()});
      }
      return respuestaJson({'ok': false, 'msg': 'No esperada: $p'}, 404);
    }));
    final ficha = FichaAccion(clave: 'cambio_negociacion', entidadTipo: 'cambio_negociacion', entidadId: 12, snapshot: snapshot());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3))),
      ),
    ));

    // Lo de la foto, mientras llega lo de hoy.
    expect(find.text('Cambio de negociación #12'), findsOneWidget);
    expect(find.text('Por aprobar'), findsOneWidget);
    expect(find.text('Inversiones Delta'), findsOneWidget);
    expect(find.text('Crédito · BCV'), findsOneWidget);
    expect(find.text('Contado · Divisa'), findsOneWidget);
    expect(find.text('Vencida 12 d'), findsOneWidget);
    expect(find.text('«El cliente pagará en divisas esta semana»'), findsOneWidget);
    expect(find.text('Aceite 20W50'), findsOneWidget);
    expect(find.text('× 2'), findsOneWidget);
    expect(find.text('Escribirle'), findsOneWidget, reason: 'quien mira no es quien la pidió');
    expect(find.text('Aprobar'), findsNothing, reason: 'los botones salen del estado de hoy, no de la foto');

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final estados = pedidos.where((r) => r.url.path.endsWith('/api/estados')).toList();
    expect(estados.single.url.queryParameters['ids'], '12', reason: 'una petición para las fichas que se ven');
    expect(find.text('Descuento'), findsOneWidget, reason: 'el descuento llega con el estado (la foto vieja no lo trae)');
    expect(find.text('10 % · \$20,00'), findsWidgets);
    expect(find.text('Aprobar'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);

    // Aprobar: la observación es obligatoria (mínimo 5) y lo que contesta el servidor se pinta ya.
    await tocar(tester, find.byKey(const ValueKey('neg_accion_aprobar')));
    expect(find.text('¿Por qué la apruebas?'), findsOneWidget);
    expect(find.text('La lee el vendedor.'), findsOneWidget);
    final si = find.byKey(const ValueKey('neg_nota_si'));
    expect(tester.widget<BotonNegociacion>(si).alTocar, isNull);
    await tester.enterText(find.byKey(const ValueKey('neg_nota')), 'De acuerdo');
    await tester.pump();
    expect(tester.widget<BotonNegociacion>(si).alTocar, isNotNull);
    await tocar(tester, si);
    final aprobar = pedidos.lastWhere((r) => r.url.path.endsWith('/aprobar'));
    expect(aprobar.method, 'POST');
    expect(aprobar.bodyFields['nota'], 'De acuerdo');
    expect(find.text('Aprobada: pasa a Dirección.'), findsOneWidget);
    expect(find.text('Por procesar'), findsOneWidget);
    expect(find.byKey(const ValueKey('neg_accion_aprobar')), findsNothing, reason: 'ya no le toca');
    expect(find.text('De acuerdo'), findsNothing, reason: 'la nota del gerente sale citada');
    expect(find.text('«De acuerdo»'), findsOneWidget);

    // «Ver la factura»: la factura entera, con el descuento de cada producto y los pagos.
    await tocar(tester, find.byKey(const ValueKey('neg_ver_factura')));
    expect(find.text('Factura F-1'), findsOneWidget);
    final hoja = find.byKey(const ValueKey('neg_hoja_factura'));
    expect(find.descendant(of: hoja, matching: find.text('2 × \$50,00 · −10 % · AC-1', skipOffstage: false), skipOffstage: false), findsOneWidget);
    expect(find.descendant(of: hoja, matching: find.text('Pagos', skipOffstage: false), skipOffstage: false), findsOneWidget);
    expect(find.descendant(of: hoja, matching: find.text('\$100,00', skipOffstage: false), skipOffstage: false), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pedir en cuatro pasos: el cliente, la factura (con buscador), la negociación nueva y por qué', (tester) async {
    pantallaDeTelefono(tester);
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      final p = r.url.path;
      if (p.endsWith('/cambios-negociacion/inicio')) {
        return respuestaJson({
          'ok': true,
          'condiciones': {'contado': 'Contado', 'credito': 'Crédito'},
          'monedas': {'divisa': 'Divisa', 'bcv': 'BCV'},
          'modalidades': {'prepagado': 'Prepagado', 'contado_oficina': 'Contado oficina', 'contado_camion': 'Contado camión'},
          'motivo_min': 10,
          'obs_min': 5,
          'puede_solicitar': true,
          'puede_responder': false,
          'por_hacer': 0,
          've_vendedor': false,
          'gerentes': ['Ana Gerente'],
          'conv': 77,
        });
      }
      if (p.endsWith('/cambios-negociacion/api/clientes')) {
        return respuestaJson({
          'ok': true,
          'clientes': [
            {'id': 11, 'nombre': 'Inversiones Delta', 'codigo': 'GHM-1', 'vendedor': 'Luis', 'facturas': 2, 'saldo': 230},
            {'id': 12, 'nombre': 'Ferretería Al Día', 'codigo': 'GHM-2', 'vendedor': 'Luis', 'facturas': 0, 'saldo': 0},
          ],
        });
      }
      if (p.endsWith('/cambios-negociacion/api/clientes/11/facturas')) {
        return respuestaJson({
          'ok': true,
          'facturas': [
            {
              'id': 501, 'numero': 'F-1', 'fecha': '2026-02-05 10:00:00', 'total': 1150, 'saldo': 150, 'pagado': 1000, 'dias_vencida': 12,
              'valery': false, 'ubicacion': 'GHMOIL', 'negociacion': negociacion('credito', 'bcv'), 'solicitud_abierta': null,
            },
            {
              'id': 502, 'numero': 'F-2', 'fecha': '2026-03-07 10:00:00', 'total': 80, 'saldo': 80, 'pagado': 0, 'dias_vencida': 0,
              'valery': false, 'ubicacion': 'Tienda Maturín', 'negociacion': negociacion('contado', 'divisa'), 'solicitud_abierta': 9,
            },
          ],
        });
      }
      if (p.endsWith('/cambios-negociacion') && r.method == 'POST') {
        return respuestaJson({'ok': true, 'msg': 'Le llegó a Ana Gerente para aprobarla.', 'solicitud': {'id': 44, 'estado': 'por_aprobar'}});
      }
      return respuestaJson({'ok': false, 'msg': 'No esperada: $p'}, 404);
    }));
    String? resultado;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () async => resultado = await abrirCambioNegociacion(context, api: api, conv: 77), child: const Text('abrir')),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(pedidos.first.url.queryParameters['conv'], '77');
    expect(find.text('Pedir'), findsOneWidget);
    expect(find.text('Mis solicitudes'), findsOneWidget);
    expect(find.text('Responder'), findsNothing, reason: 'no responde y no tiene nada por responder');
    final clientes = pedidos.lastWhere((r) => r.url.path.endsWith('/api/clientes'));
    expect(clientes.url.queryParameters['deben'], '1', reason: 'sin buscar, los que deben');
    expect(find.text('Al día'), findsOneWidget);

    // Paso 1 → 2: el cliente al día no se elige; el que debe, sí.
    await tocar(tester, find.byKey(const ValueKey('neg_cliente_12')));
    expect(find.text('¿Qué factura?'), findsNothing);
    await tocar(tester, find.byKey(const ValueKey('neg_cliente_11')));
    expect(find.text('¿Qué factura?'), findsOneWidget);
    expect(find.byKey(const ValueKey('neg_subtitulo')), findsOneWidget);
    expect(find.text('Ya tiene un cambio esperando respuesta (#9)'), findsOneWidget);

    // El buscador de facturas: palabras sueltas, sin acentos, por número, fecha, tienda, «vencida» o monto.
    final buscar = find.byKey(const ValueKey('neg_buscar_factura'));
    await tester.enterText(buscar, 'vencida');
    await tester.pumpAndSettle();
    expect(find.text('1 de 2 facturas'), findsOneWidget);
    expect(find.byKey(const ValueKey('neg_factura_502')), findsNothing);
    await tester.enterText(buscar, 'maturin');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('neg_factura_501')), findsNothing);
    expect(find.byKey(const ValueKey('neg_factura_502')), findsOneWidget);
    for (final q in ['05/02/2026', '1150,00', '1150', 'f 1']) {
      await tester.enterText(buscar, q);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('neg_factura_501')), findsOneWidget, reason: '«$q»');
    }
    await tester.enterText(buscar, 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Ninguna factura con «xyz»'), findsOneWidget);
    await tester.enterText(buscar, '');
    await tester.pumpAndSettle();

    // La que ya tiene un cambio esperando no se elige.
    await tocar(tester, find.byKey(const ValueKey('neg_factura_502')));
    expect(find.text('¿Qué factura?'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('neg_factura_501')));
    expect(find.text('¿A qué negociación?'), findsOneWidget);

    // Paso 3: la de hoy dice «Hoy» y no se puede pedir; con Contado, su modalidad.
    expect(find.descendant(of: find.byKey(const ValueKey('neg_op_credito_bcv')), matching: find.text('Hoy')), findsOneWidget);
    final seguir = find.byKey(const ValueKey('neg_seguir'));
    expect(tester.widget<FilledButton>(seguir).onPressed, isNull);
    await tocar(tester, find.byKey(const ValueKey('neg_op_credito_bcv')));
    expect(find.text('La factura ya está en Crédito · BCV: elige otra.'), findsOneWidget);
    expect(tester.widget<FilledButton>(seguir).onPressed, isNull);
    await tocar(tester, find.byKey(const ValueKey('neg_op_contado_divisa')));
    expect(find.text('¿Qué contado?'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('neg_mod_contado_oficina')));
    expect(tester.widget<FilledButton>(seguir).onPressed, isNotNull);

    // Atrás vuelve un paso, y lo elegido se queda.
    await tocar(tester, find.byIcon(Icons.arrow_back_rounded));
    expect(find.text('¿Qué factura?'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('neg_factura_501')));
    await tocar(tester, seguir);

    // Paso 4: el resumen, quién la recibe y el motivo con su mínimo.
    expect(find.text('¿Por qué el cambio?'), findsOneWidget);
    expect(find.text('Contado oficina · Divisa'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('neg_quien'))).data, 'La recibe Ana Gerente para aprobarla; después Dirección la procesa.');
    expect(tester.widget<Text>(find.byKey(const ValueKey('neg_contador'))).data, 'Faltan 10 letras');
    final enviar = find.byKey(const ValueKey('neg_enviar'));
    expect(tester.widget<FilledButton>(enviar).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('neg_motivo')), 'El cliente paga en divisas');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('neg_contador'))).data, 'Listo');
    await tocar(tester, enviar);

    final guardar = pedidos.lastWhere((r) => r.method == 'POST');
    expect(guardar.url.path, endsWith('/cambios-negociacion'));
    expect(guardar.bodyFields, {
      'transaction_id': '501',
      'condicion': 'contado',
      'moneda': 'divisa',
      'modalidad': 'contado_oficina',
      'motivo': 'El cliente paga en divisas',
      'conv': '77',
    });

    // Paso 5: listo, y el aviso para el chat.
    expect(find.text('Solicitud #44 enviada'), findsOneWidget);
    expect(find.textContaining('Le llegó a Ana Gerente para aprobarla.'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('neg_listo')));
    expect(resultado, '🔁 Solicitud #44 de cambio de negociación enviada');
  });

  testWidgets('responder: abre en lo que le toca, la factura con sus botones, y al responder la lista se pone al día', (tester) async {
    pantallaDeTelefono(tester);
    final pedidos = <http.Request>[];
    var porHacer = <Object>[
      {
        'id': 12, 'factura': 'F-1', 'cliente': 'Inversiones Delta', 'solicitante': 'Luis Gómez', 'antes': negociacion('credito', 'bcv'),
        'nueva': negociacion('contado', 'divisa'), 'estado': 'por_aprobar', 'estado_label': 'Por aprobar', 'estado_color': '#93540a',
        'estado_fondo': '#fff4e2', 'fecha': '2026-11-04 09:00:00',
      },
    ];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      final p = r.url.path;
      if (p.endsWith('/cambios-negociacion/inicio')) {
        return respuestaJson({
          'ok': true, 'condiciones': {'contado': 'Contado', 'credito': 'Crédito'}, 'monedas': {'divisa': 'Divisa', 'bcv': 'BCV'},
          'modalidades': <String, String>{}, 'motivo_min': 10, 'obs_min': 5, 'puede_solicitar': false, 'puede_responder': true,
          'por_hacer': 1, 've_vendedor': true, 'gerentes': <String>[], 'conv': 0,
        });
      }
      if (p.endsWith('/cambios-negociacion/api/mias')) return respuestaJson({'ok': true, 'mias': <Object>[], 'por_hacer': porHacer});
      if (p.endsWith('/cambios-negociacion/api/12/factura')) return respuestaJson({'ok': true, 'factura': facturaEntera(), 'solicitud': snapshot()});
      if (p.endsWith('/cambios-negociacion/api/estados')) {
        return respuestaJson({
          'ok': true,
          'estados': {'12': estadoPorAprobar()},
        });
      }
      if (p.endsWith('/cambios-negociacion/12/aprobar')) {
        porHacer = <Object>[];
        return respuestaJson({'ok': true, 'msg': 'Aprobada: pasa a Dirección.', 'estado': estadoPorProcesar()});
      }
      return respuestaJson({'ok': false, 'msg': 'No esperada: $p'}, 404);
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => abrirCambioNegociacion(context, api: api), child: const Text('abrir')),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('neg_seg')), findsNothing, reason: 'solo responde: no hay nada que elegir');
    expect(find.text('Toca una para ver la factura y responderla.'), findsOneWidget);
    expect(find.textContaining('pide Luis Gómez'), findsOneWidget);

    await tocar(tester, find.byKey(const ValueKey('neg_sol_12')));
    expect(find.text('Factura F-1'), findsOneWidget);
    // «En qué va» es lo último de la hoja: la lista solo arma lo que se ve, así que se baja dentro de ella.
    await tester.scrollUntilVisible(
      find.text('En qué va'),
      200,
      scrollable: find.descendant(of: find.byKey(const ValueKey('neg_hoja_factura')), matching: find.byType(Scrollable)).first,
    );
    expect(find.text('En qué va'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('neg_hoja_accion_aprobar')));
    await tester.enterText(find.byKey(const ValueKey('neg_nota')), 'Hablé con él');
    await tester.pump();
    await tocar(tester, find.byKey(const ValueKey('neg_nota_si')));

    expect(find.text('Aprobada: pasa a Dirección.'), findsOneWidget);
    expect(pedidos.where((r) => r.url.path.endsWith('/api/mias')).length, 2, reason: 'la lista se pide otra vez');
    expect(find.text('Nada por responder'), findsOneWidget);
    expect(EstadosNegociacion.de(12)?['estado'], 'por_procesar', reason: 'la ficha del chat también se entera');
  });
}
