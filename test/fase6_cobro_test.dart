import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/pantallas/cobro.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

FacturaCobro factura(String numero, double disponible, {double desc2 = 0, bool reserva = false, bool ambigua = false, int vencida = 0, String? moneda}) => FacturaCobro(
      numero: numero,
      fecha: '01/10/2026',
      total: disponible,
      saldo: disponible,
      vence: '2026-10-10',
      diasVencida: vencida,
      yaReportado: 0,
      disponible: disponible,
      desc2: desc2,
      reservaDesc2: reserva,
      ambigua: ambigua,
      moneda: moneda,
    );

/// [usdt] 0: ese día no hay USDT.
Map<String, dynamic> tasasJson({double usdt = 0}) => {
      'bcv': {'valor': 40.0, 'ok': true, 'motivo': ''},
      'usdt': usdt > 0 ? {'valor': usdt, 'ok': true, 'motivo': ''} : {'valor': 0, 'ok': false, 'motivo': 'No hay tasa USDT de ese día.'},
    };

/// `inicio.negociacion` desde el 27 oct 2026 (`MetodoPorNegociacion::METODOS`, con `c235f73c`: en divisa también en
/// bolívares, a la USDT o más).
const negociacionJson = {
  'divisa': ['divisa', 'transferencia', 'efectivo_bs'],
  'bcv': ['transferencia', 'efectivo_bs'],
};

/// Las dos facturas de antes, sin `moneda` (un servidor de antes del 27 oct 2026, o facturas migradas).
List<Map<String, dynamic>> facturasDeAntes() => [
      {'numero': '0001', 'fecha': '01/10/2026', 'total': 200, 'saldo': 200, 'vence': '2026-10-10', 'dias_vencida': 12, 'ya_reportado': 0, 'disponible': 200, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false},
      {'numero': '0002', 'fecha': '15/10/2026', 'total': 100, 'saldo': 100, 'vence': '2026-11-14', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 100, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false},
    ];

/// Una factura de cada negociación: la 0001 en divisa, la 0002 a BCV y la 0003 sin negociación (de antes).
List<Map<String, dynamic>> facturasNegociadas() => [
      {...facturasDeAntes()[0], 'moneda': 'divisa'},
      {...facturasDeAntes()[1], 'moneda': 'bcv'},
      {'numero': '0003', 'fecha': '20/10/2026', 'total': 50, 'saldo': 50, 'vence': '2026-11-19', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 50, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false, 'moneda': null},
    ];

/// `ajax/cobro`, como lo contesta `public/chat-module/ajax_cobro.php`. [negociacion] null: un servidor de antes, que no
/// la manda. [remanente]: el saldo a favor que trae `cliente` (11 nov 2026; null, el cliente no tiene), o
/// [remanenteAhora], el de ese momento (cambia entre una petición y otra). [guardar]: otra respuesta para el POST (un 422
/// con sus `errores`). [mios] y [detalle]: lo que contestan «Mis cobros» y su detalle.
MockClient servidorCobro({
  List<http.Request>? pedidos,
  Map<String, dynamic>? revisar,
  List<Map<String, dynamic>>? facturas,
  Object? negociacion = negociacionJson,
  double usdt = 0,
  bool esCobranza = false,
  Map<String, dynamic>? remanente,
  Map<String, dynamic>? Function()? remanenteAhora,
  http.Response Function()? guardar,
  List<Map<String, dynamic>>? mios,
  Map<String, dynamic>? detalle,
}) =>
    MockClient((r) async {
      pedidos?.add(r);
      final accion = r.url.queryParameters['accion'] ?? (r.method == 'POST' ? 'guardar' : '');
      if (accion == 'guardar' && guardar != null) return guardar();
      if (accion == 'mis_cobros' && mios != null) return respuestaJson({'ok': true, 'mios': mios, 'de_mis_clientes': []});
      if (accion == 'detalle' && detalle != null) return respuestaJson({'ok': true, 'cobro': detalle});
      switch (accion) {
        case 'inicio':
          return respuestaJson({
            'ok': true,
            'hoy': '2026-10-22',
            'minima': '2026-10-15',
            'billetes': [1, 5, 10, 20, 50, 100],
            'bancos': ['Banesco 0134'],
            'ultimo_banco': '',
            'tasas': tasasJson(usdt: usdt),
            'max_fotos': 5,
            'max_bytes': 5242880,
            'es_cobranza': esCobranza,
            if (negociacion != null) 'negociacion': negociacion,
            'recientes': [
              {'id': 9, 'nombre': 'Inversiones y Repuestos El Tornillo de Oriente C.A.', 'empresa': '', 'rif': 'J-40123456-7', 'telefono': '', 'deuda': 300, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
              {'id': 12, 'nombre': 'Taller Luis', 'empresa': '', 'rif': '', 'telefono': '0414', 'deuda': 0, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
            ],
          });
        case 'cliente':
          return respuestaJson({
            'ok': true,
            'facturas': facturas ?? facturasDeAntes(),
            'remanente': remanenteAhora != null ? remanenteAhora() : remanente,
            'tasa_habitual': 'bcv',
            'tasas': tasasJson(usdt: usdt),
            'vendedor': 'Ana Pérez',
            'en_revision': 0,
          });
        case 'tasas':
          return respuestaJson({'ok': true, 'tasas': tasasJson(usdt: usdt)});
        case 'revisar':
          return respuestaJson(revisar ?? {'ok': true, 'total_usd': 100, 'sobrante': 0, 'vendedor': 'Ana Pérez', 'bloqueos': [], 'avisos': []});
        case 'guardar':
          return respuestaJson({
            'ok': true,
            'id': 501,
            'ya_estaba': false,
            'mensaje_id': 9001,
            'avisados': 2,
            'ficha': {
              'id': 501,
              'existe': true,
              'estado': 'registrado',
              'total_usd': 100,
              'cliente': {'id': 9, 'nombre': 'Inversiones y Repuestos El Tornillo de Oriente C.A.'},
            },
            'ficha_en': {'grupo': true, 'nombre': 'GHM OIL Ana'},
          });
        case 'mis_cobros':
          return respuestaJson({
            'ok': true,
            'mios': [
              {'id': 501, 'cliente': 'Taller Luis', 'fecha': '2026-10-22', 'total_usd': 100, 'metodo': 'transferencia', 'estado': 'verificado', 'factura': '0001', 'nota': 'Llegó bien', 'registro': 'Ana Pérez'},
            ],
            'de_mis_clientes': [],
          });
        case 'detalle':
          return respuestaJson({
            'ok': true,
            'cobro': {
              'id': 501,
              'existe': true,
              'estado': 'verificado',
              'estado_label': 'Verificado',
              'cliente': {'id': 12, 'nombre': 'Taller Luis'},
              'metodo_label': 'Transferencia',
              'monto_bs': 4000,
              'tasa': 40,
              'tasa_tipo': 'bcv',
              'total_usd': 100,
              'iva_usd': 0,
              'banco': 'Banesco 0134',
              'ref': '123456',
              'fecha_pago': '2026-10-22',
              'facturas': [
                {'numero': '0001', 'monto': 100},
              ],
              'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
              'vendedor': 'Ana Pérez',
              'fotos': 1,
              'anticipo_exceso': false,
              'pago_con_descuento': false,
              'del_chat': true,
              'pasos': [
                {'label': 'Registrado', 'hecho': true, 'actual': false, 'fecha': '2026-10-22 09:10:00', 'quien': 'Ana Pérez', 'nota': ''},
                {'label': 'Verificado', 'hecho': true, 'actual': false, 'fecha': '2026-10-22 10:00:00', 'quien': 'Cobranza', 'nota': 'Llegó bien'},
                {'label': 'Procesado', 'hecho': false, 'actual': true, 'fecha': null, 'quien': null, 'nota': ''},
              ],
              'que_falta': 'Falta que la cobranza lo procese.',
              'aprobado': null,
              'hilo': {'comentarios': 2, 'sin_leer': 1, 'autores': []},
            },
          });
        case 'factura':
          return respuestaJson({
            'ok': true,
            'factura': {'numero': '0001', 'fecha': '2026-10-01', 'total': 200, 'pagado': 50, 'saldo': 150, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'ubicacion': 'GHM OIL', 'vendedor': 'Ana', 'notas': ''},
            'lineas': [
              {'codigo': 'AC-20W50', 'producto': 'Aceite 20W50 1/4', 'unidad': 'Unidad', 'cantidad': 4, 'precio': 50, 'precio_neto': 50, 'descuento': 0, 'subtotal': 200},
            ],
            'movimientos': [
              {'fecha': '2026-10-05', 'tipo': 'pago', 'titulo': 'Pago', 'detalle': 'Transferencia', 'monto': 50, 'signo': -1},
            ],
          });
      }
      return respuestaJson({'ok': false, 'error': 'Acción desconocida'}, 400);
    });

/// Un cobro abierto con el cliente 9 ya elegido y sus facturas.
Future<CobroEstado> abiertoCon({
  Object? negociacion = negociacionJson,
  List<Map<String, dynamic>>? facturas,
  double usdt = 0,
  bool esCobranza = false,
  Map<String, dynamic>? revisar,
  Map<String, dynamic>? remanente,
  List<http.Request>? pedidos,
  http.Response Function()? guardar,
  AlmacenLocal? local,
}) async {
  final e = CobroEstado(
    api: Api(
      cliente: servidorCobro(
        negociacion: negociacion,
        facturas: facturas ?? facturasNegociadas(),
        usdt: usdt,
        esCobranza: esCobranza,
        revisar: revisar,
        remanente: remanente,
        pedidos: pedidos,
        guardar: guardar,
      ),
    ),
    local: local ?? AlmacenEnMemoria(),
    miId: 3,
  );
  await e.iniciar();
  await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'El Tornillo', 'deuda': 350}));
  return e;
}

List<String> metodosDe(CobroEstado e) => [for (final m in e.metodosPermitidos) m.texto];

const losSeis = ['Transferencia o pago móvil', 'Efectivo en Bs', 'Dólares en efectivo', 'Binance', 'Zelle', 'Banesco Panamá'];

// Los errores como los escribe `MetodoPorNegociacion` (errorDeMetodo, errorDeTasa y errorDeMezcla).
const errMonto = 'La factura 0002 se vendió a BCV: se cobra en bolívares: transferencia o pago móvil a un banco nacional, o efectivo en Bs.';
const errTasa = 'La factura 0001 se vendió en divisa: en bolívares se cobra a la tasa USDT (50,00) o más, no a la BCV.';
const errFacturas = 'La factura 0001 se vendió en divisa y la 0002 a BCV: se cobran por separado.';

/// Abre la pantalla con un borrador que ya trae la foto (un PDF: una imagen de mentira no se decodifica en la prueba) y
/// el cliente: desde el 11 nov 2026 sigue directo en «¿Qué factura paga?», como la web. [local]: otro almacén, para
/// leer después lo guardado.
Future<void> hastaLasFacturas(WidgetTester tester, {required Api api, Map<String, dynamic> borrador = const {}, AlmacenEnMemoria? local}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final carpeta = Directory.systemTemp.createTempSync('cobro');
  addTearDown(() => carpeta.deleteSync(recursive: true));
  final pdf = File('${carpeta.path}/comprobante.pdf')..writeAsBytesSync([37, 80, 68, 70]);
  final almacen = local ?? AlmacenEnMemoria();
  await almacen.guardar(
    'ghm_cobro_b_3',
    jsonEncode({
      'uuid': 'abc',
      'guardado': DateTime.now().toIso8601String(),
      'cliente': {'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 350},
      'fecha': '2026-10-22',
      'fotos': [pdf.path],
      ...borrador,
    }),
  );
  await tester.pumpWidget(MaterialApp(home: CobroPantalla(api: api, local: almacen, miId: 3)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Seguir'));
  await tester.pumpAndSettle();
  expect(find.text('¿Qué factura paga?'), findsOneWidget, reason: 'un borrador con su cliente sigue en las facturas (11 nov 2026)');
}

/// El «Corregir» del aviso de ese error.
Finder corregirDe(String error) => find.descendant(
      of: find.ancestor(of: find.text(error, skipOffstage: false), matching: find.byType(Row, skipOffstage: false)).first,
      matching: find.text('Corregir', skipOffstage: false),
      skipOffstage: false,
    );

/// Si el botón con ese texto se puede tocar.
bool botonActivo(WidgetTester tester, String texto) => tester.widget<InkWell>(find.ancestor(of: find.text(texto), matching: find.byType(InkWell)).first).onTap != null;

void pruebasDeLaNegociacion() {
  test('Binance pide su referencia: mínimo 6 dígitos, solo números, y viaja en `ref` (30 oct 2026)', () {
    final e = CobroEstado(api: Api(cliente: servidorCobro()), local: AlmacenEnMemoria(), miId: 3)
      ..metodo = 'divisa'
      ..divisa = 'binance';
    expect(e.esBinance, isTrue);
    expect(e.conDatos, isTrue, reason: 'tiene su paso 5, como la web');
    expect(e.pasos, contains(5));
    e.ref = '12345';
    expect(e.puedeSeguirDeDatos, isFalse, reason: 'cinco no alcanzan');
    e.ref = '1234567890123456';
    expect(e.puedeSeguirDeDatos, isTrue, reason: 'sin tope de dígitos');
    expect(e.campos()['ref'], '1234567890123456');
    e.divisa = 'zelle';
    expect(e.conDatos, isFalse);
    expect(e.campos()['ref'], '', reason: 'Zelle no la lleva');
    e.dispose();
  });

  group('La negociación de la venta manda en el método (27 oct 2026)', () {
    test('cada factura trae su negociación, y el inicio la tabla de los métodos', () {
      expect(FacturaCobro.fromJson({'numero': '1', 'moneda': 'divisa'}).moneda, 'divisa');
      expect(FacturaCobro.fromJson({'numero': '1', 'moneda': ' BCV '}).moneda, 'bcv');
      expect(FacturaCobro.fromJson({'numero': '1', 'moneda': null}).moneda, isNull);
      expect(FacturaCobro.fromJson({'numero': '1'}).moneda, isNull, reason: 'un servidor de antes no la manda');
      expect(leerNegociacion(negociacionJson), {
        'divisa': ['divisa', 'transferencia', 'efectivo_bs'],
        'bcv': ['transferencia', 'efectivo_bs'],
      });
      expect(leerNegociacion(null), isEmpty);
    });

    test('los métodos los dice la tabla del servidor: a BCV en bolívares; en divisa también; sin negociación, todos', () async {
      final e = await abiertoCon();
      expect(metodosDe(e), losSeis, reason: 'sin factura elegida, todos');
      e.marcar('0002');
      expect(e.monedaElegida, 'bcv');
      expect(metodosDe(e), ['Transferencia o pago móvil', 'Efectivo en Bs']);
      e.marcar('0002');
      e.marcar('0001');
      expect(e.monedaElegida, 'divisa');
      expect(metodosDe(e), losSeis, reason: 'desde c235f73c lo vendido en divisa también se cobra en bolívares');
      e.marcar('0001');
      e.marcar('0003');
      expect(e.monedaElegida, isNull, reason: 'la 0003 es de antes');
      expect(metodosDe(e), losSeis);
      e.dispose();

      // No está escrita en la app: con la tabla del primer despliegue (divisa solo en divisa) salen solo esos cuatro.
      final vieja = await abiertoCon(negociacion: {
        'divisa': ['divisa'],
        'bcv': ['transferencia', 'efectivo_bs'],
      });
      vieja.marcar('0001');
      expect(metodosDe(vieja), ['Dólares en efectivo', 'Binance', 'Zelle', 'Banesco Panamá']);
      vieja.dispose();
    });

    test('las facturas de distinta negociación sí se pueden marcar juntas con mezcla en bolívares (Desglose BCV + USDT)', () async {
      final e = await abiertoCon(usdt: 50);
      final f = {for (final x in e.facturas) x.numero: x};
      e.marcar('0001');
      expect(e.seCobraAparte(f['0002']!), isFalse);
      expect(e.seCobraAparte(f['0003']!), isFalse);
      e.marcar('0002');
      expect(e.elegidas, ['0001', '0002'], reason: 'ahora sí se marcan juntas divisa + BCV');
      expect(e.mezcla, isTrue);
      expect(e.monedaElegida, 'mezcla');
      expect(metodosDe(e), ['Transferencia o pago móvil', 'Efectivo en Bs']);
      e.marcar('0003');
      expect(e.elegidas, ['0001', '0002', '0003']);
      expect(e.sumaElegidas, 350);
      e.marcar('0001');
      expect(e.elegidas, ['0002', '0003']);
      expect(e.mezcla, isFalse);
      expect(e.monedaElegida, 'bcv');
      e.dispose();
    });

    test('un método que la negociación no deja se quita al llegar a «Cómo pagó»', () async {
      final e = await abiertoCon();
      e.elegirMetodo('divisa', 'zelle');
      e.monto = '4.000';
      e.marcar('0002');
      expect(e.metodoPermitido, isFalse, reason: 'Zelle no vale para lo vendido a BCV');
      expect(e.puedeSeguirDelMonto, isFalse);
      e.ajustarALaNegociacion();
      expect(e.metodo, isNull, reason: 'hay que elegir otro');
      e.elegirMetodo('transferencia', null);
      e.ajustarALaNegociacion();
      expect(e.metodo, 'transferencia', reason: 'uno que vale se queda');
      expect(e.tasaTipo, 'bcv', reason: 'a BCV, la BCV vale');
      expect(e.puedeSeguirDelMonto, isTrue);
      e.dispose();
    });

    test('en divisa y en bolívares, a la USDT o más: la BCV pasa a la USDT y una tasa a mano menor no deja seguir', () async {
      final e = await abiertoCon(usdt: 50, esCobranza: true);
      e.marcar('0001');
      expect(e.tasaTipo, 'bcv', reason: 'la habitual del cliente');
      e.elegirMetodo('transferencia', null);
      expect(e.soloUsdt, isTrue);
      expect(e.tasaTipo, 'usdt', reason: 'lo vendido en divisa no se cobra a la BCV');
      expect(e.tasa, 50);
      e.monto = '5.000';
      expect(e.totalUsd, 100);
      expect(e.puedeSeguirDelMonto, isTrue);
      e.elegirTasa('bcv');
      expect(e.tasaTipo, 'usdt', reason: 'la BCV no se puede elegir');
      e.elegirTasa('otra');
      e.ponerOtraTasa('45');
      expect(e.tasaBajoUsdt, isTrue);
      expect(e.puedeSeguirDelMonto, isFalse);
      e.ponerOtraTasa('52');
      expect(e.tasaBajoUsdt, isFalse, reason: 'más que la USDT sí vale');
      expect(e.puedeSeguirDelMonto, isTrue);
      e.elegirMetodo('divisa', 'zelle');
      expect(e.soloUsdt, isFalse, reason: 'pagado en divisa no hay tasa');
      e.dispose();

      final bcv = await abiertoCon(usdt: 50);
      bcv.marcar('0002');
      bcv.elegirMetodo('transferencia', null);
      expect(bcv.soloUsdt, isFalse);
      expect(bcv.tasaTipo, 'bcv', reason: 'lo vendido a BCV, a la BCV');
      bcv.dispose();

      // Sin la USDT de ese día no hay con qué cobrarlo en bolívares (salvo cobranza, con la suya), como la web.
      final sinUsdt = await abiertoCon();
      sinUsdt.marcar('0001');
      sinUsdt.elegirMetodo('efectivo_bs', null);
      sinUsdt.monto = '5.000';
      expect(sinUsdt.tasaTipo, 'usdt');
      expect(sinUsdt.tasa, 0);
      expect(sinUsdt.puedeSeguirDelMonto, isFalse);
      sinUsdt.dispose();
    });

    test('sin la tabla del servidor (uno de antes) o sin `moneda`, cualquier método y nada se bloquea', () async {
      final e = await abiertoCon(negociacion: null);
      expect(e.negociacion, isEmpty);
      e.marcar('0001');
      e.marcar('0002');
      expect(e.elegidas, ['0001', '0002'], reason: 'sin la tabla no hay regla');
      expect(e.monedaElegida, isNull);
      expect(metodosDe(e), losSeis);
      e.elegirMetodo('transferencia', null);
      expect(e.soloUsdt, isFalse);
      expect(e.tasaTipo, 'bcv');
      e.dispose();

      final sinMoneda = await abiertoCon(facturas: facturasDeAntes());
      sinMoneda.marcar('0001');
      sinMoneda.marcar('0002');
      expect(sinMoneda.elegidas, ['0001', '0002']);
      expect(metodosDe(sinMoneda), losSeis);
      sinMoneda.dispose();
    });

    test('el error del servidor lleva a su paso: el método y la tasa a «Cómo pagó», la mezcla al reparto', () async {
      final e = await abiertoCon(revisar: {
        'ok': false,
        'errores': {'monto': errMonto, 'tasa': errTasa, 'facturas': errFacturas},
      });
      await e.revisar();
      expect(e.errores, {'monto': errMonto, 'tasa': errTasa, 'facturas': errFacturas});
      // 11 nov 2026: «Cómo pagó» es el paso 3 (antes, el 4).
      expect(pasoDelError['monto'], 3);
      expect(pasoDelError['tasa'], 3);
      expect(pasoDelError['facturas'], 6);
      e.dispose();
    });
  });

  group('Las pantallas del cobro por negociación (27 oct 2026)', () {
    testWidgets('primero las facturas: se pueden combinar negociaciones (con banner de Desglose), y a BCV solo bolívares', (tester) async {
      await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(facturas: facturasNegociadas(), usdt: 50)));
      expect(find.text('Divisa'), findsOneWidget);
      expect(find.text('BCV'), findsOneWidget);
      expect(find.text('Se cobra aparte'), findsNothing);
      expect(botonActivo(tester, 'Siguiente'), isFalse, reason: 'sin factura no se sigue');

      await tester.tap(find.text('0002'));
      await tester.pumpAndSettle();
      expect(find.text('Se cobra aparte'), findsNothing, reason: 'ya no se bloquea combinar negociaciones');
      expect(find.text('1 factura · \$100,00'), findsOneWidget);

      await tester.tap(find.text('0001'));
      await tester.pumpAndSettle();
      expect(find.text('2 facturas · \$300,00'), findsOneWidget);
      expect(find.byKey(const ValueKey('cobro_banner_mezcla')), findsOneWidget);

      // Desmarca la 0001 para probar flujo BCV + factura antigua sin negociación (0003).
      await tester.tap(find.text('0001'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cobro_banner_mezcla')), findsNothing);

      await tester.ensureVisible(find.text('0003', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0003'));
      await tester.pumpAndSettle();
      expect(find.text('2 facturas · \$150,00'), findsOneWidget);
      expect(find.text('1', skipOffstage: false), findsOneWidget, reason: 'con varias, el orden en que el pago las llena');
      expect(find.text('2', skipOffstage: false), findsOneWidget);

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo pagó?'), findsOneWidget);
      expect(find.textContaining('por transferencia a un banco nacional o en efectivo'), findsOneWidget);
      expect(find.text('Transferencia o pago móvil'), findsOneWidget);
      expect(find.text('Efectivo en Bs'), findsOneWidget);
      for (final m in ['Dólares en efectivo', 'Binance', 'Zelle', 'Banesco Panamá']) {
        expect(find.text(m, skipOffstage: false), findsNothing, reason: '$m no vale para lo vendido a BCV');
      }
    });

    testWidgets('en divisa, todos los métodos con su aviso; en bolívares, sin la BCV y la tasa a mano no menor que la USDT', (tester) async {
      await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(facturas: facturasNegociadas(), usdt: 50, esCobranza: true)));
      await tester.tap(find.text('0001'));
      await tester.pumpAndSettle();
      expect(find.text('Se cobra aparte'), findsNothing);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('se cobra en divisa, o en bolívares a la tasa USDT'), findsOneWidget);
      for (final m in losSeis) {
        expect(find.text(m), findsOneWidget);
      }

      await tester.tap(find.text('Transferencia o pago móvil'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '5.000');
      await tester.pumpAndSettle();
      expect(find.text('\$100,00'), findsOneWidget, reason: '5.000 Bs a la USDT de 50, en el botón');
      expect(botonActivo(tester, 'Siguiente'), isTrue);
      await tester.scrollUntilVisible(find.text('USDT'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('BCV', skipOffstage: false), findsNothing, reason: 'lo vendido en divisa no se cobra a la BCV');

      await tester.ensureVisible(find.text('OTRA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OTRA'));
      await tester.pumpAndSettle();
      final campoTasa = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Bs por \$', skipOffstage: false);
      await tester.ensureVisible(campoTasa);
      await tester.pumpAndSettle();
      await tester.enterText(campoTasa, '45');
      await tester.pumpAndSettle();
      expect(find.text('Se vendió en divisa: la tasa no puede ser menor que la USDT del día (50,00).', skipOffstage: false), findsOneWidget);
      expect(botonActivo(tester, 'Siguiente'), isFalse);
      await tester.enterText(campoTasa, '52');
      await tester.pumpAndSettle();
      expect(find.textContaining('no puede ser menor que la USDT', skipOffstage: false), findsNothing);
      expect(botonActivo(tester, 'Siguiente'), isTrue);
    });

    testWidgets('un servidor sin la negociación: ni etiquetas ni bloqueos; el reparto quita facturas hasta volver a elegir', (tester) async {
      await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(negociacion: null)));
      expect(find.text('Divisa'), findsNothing);
      expect(find.text('BCV'), findsNothing);
      await tester.tap(find.text('0001'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0002'));
      await tester.pumpAndSettle();
      expect(find.text('Se cobra aparte'), findsNothing);
      expect(find.text('2 facturas · \$300,00'), findsOneWidget);

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Se vendió'), findsNothing);
      for (final m in losSeis) {
        expect(find.text(m), findsOneWidget);
      }
      await tester.tap(find.text('Zelle'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '100');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto del comprobante'), findsOneWidget, reason: 'la foto va después del método (11 nov 2026)');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      expect(find.text('Así se reparte'), findsOneWidget, reason: 'Zelle no tiene el paso de los datos');
      expect(find.text('el pago no alcanza', skipOffstage: false), findsOneWidget, reason: 'la 0002 sigue elegida aunque no le llegue nada');
      await tester.tap(find.text('Quitar').first);
      await tester.pumpAndSettle();
      expect(find.text('el pago no alcanza', skipOffstage: false), findsNothing);
      expect(find.text('completa', skipOffstage: false), findsOneWidget, reason: 'los 100 van ahora a la 0002');
      await tester.tap(find.text('Quitar'));
      await tester.pumpAndSettle();
      expect(find.text('No queda ninguna factura elegida.'), findsOneWidget);
      expect(botonActivo(tester, 'Revisar y enviar'), isFalse);
      await tester.tap(find.text('Elegir'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué factura paga?'), findsOneWidget);
    });

    testWidgets('los errores del servidor (método, tasa, mezcla) se enseñan con su «Corregir» al paso que toca', (tester) async {
      await hastaLasFacturas(
        tester,
        api: Api(
          cliente: servidorCobro(facturas: facturasNegociadas(), usdt: 50, revisar: {
            'ok': false,
            'errores': {'monto': errMonto, 'tasa': errTasa, 'facturas': errFacturas},
          }),
        ),
        borrador: {
          'metodo': 'divisa',
          'divisa': 'zelle',
          'monto': '100',
          'elegidas': ['0001'],
        },
      );
      expect(find.text('1 factura · \$200,00'), findsOneWidget, reason: 'la del borrador sigue elegida');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo pagó?'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto del comprobante'), findsOneWidget, reason: 'la foto del borrador sigue ahí');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Así se reparte'), findsOneWidget);
      expect(find.text('Puedes cambiar cuánto va a la factura.'), findsOneWidget);
      await tester.tap(find.text('Revisar y enviar'));
      await tester.pumpAndSettle();

      expect(find.text('Revisa y envía'), findsOneWidget);
      for (final err in [errMonto, errTasa, errFacturas]) {
        await tester.scrollUntilVisible(find.text(err), 200, scrollable: find.byType(Scrollable).first);
        expect(corregirDe(err), findsOneWidget);
      }
      expect(botonActivo(tester, 'Enviar a cobranza'), isFalse);

      await tester.ensureVisible(corregirDe(errTasa));
      await tester.pumpAndSettle();
      await tester.tap(corregirDe(errTasa));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo pagó?'), findsOneWidget, reason: 'la tasa se corrige en «Cómo pagó»');

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revisar y enviar'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(errFacturas), 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(corregirDe(errFacturas));
      await tester.pumpAndSettle();
      await tester.tap(corregirDe(errFacturas));
      await tester.pumpAndSettle();
      expect(find.text('Así se reparte'), findsOneWidget, reason: 'la mezcla se arregla quitando una factura');
    });
  });
}

void main() {
  group('Las cuentas del cobro (copias de la web)', () {
    test('leerMonto entiende lo que se teclea o se pega', () {
      expect(leerMonto('117.512,23'), 117512.23);
      expect(leerMonto('117512,23'), 117512.23);
      expect(leerMonto('117,512.23'), 117512.23);
      expect(leerMonto('20.000'), 20000, reason: 'tres cifras tras el punto son miles, como se escribe aquí');
      expect(leerMonto('1.500'), 1500, reason: 'si no, serían 1,5 \$');
      expect(leerMonto('12.5'), 12.5);
      expect(leerMonto('1,5'), 1.5);
      expect(leerMonto('1,234,567'), 1234567);
      expect(leerMonto('Bs. 2.000,50'), 2000.5, reason: 'pegado del mensaje del banco');
      expect(leerMonto(''), 0);
      expect(leerMonto('abc'), 0);
    });

    test('al servidor van números con punto, sin miles ni restos de coma flotante', () {
      expect(numeroParaServidor(0.1 + 0.2), '0.3');
      expect(numeroParaServidor(100), '100');
      expect(numeroParaServidor(36.5, 4), '36.5');
      expect(numeroParaServidor(1234567.891), '1234567.89');
    });

    test('el reparto va en el orden en que se tocaron y sobra lo que no cabe', () {
      final f = [factura('0001', 200), factura('0002', 100)];
      final a = calcularReparto(f, 250, ['0001', '0002'], {});
      expect(a.rep.map((x) => '${x.numero}:${x.monto}'), ['0001:200.0', '0002:50.0']);
      expect(a.sobra, 0);
      final b = calcularReparto(f, 350, ['0002', '0001'], {});
      expect(b.rep.map((x) => x.numero), ['0002', '0001']);
      expect(b.sobra, 50);
      final c = calcularReparto(f, 250, ['0001', '0002'], {'0001': 120});
      expect(c.rep.map((x) => x.monto), [120, 100]);
      expect(c.sobra, 30);
    });

    test('el Desc.2 que se reserva no se cobra; una factura ambigua no recibe nada', () {
      final r = calcularReparto([factura('0003', 100, desc2: 5, reserva: true), factura('0004', 50, ambigua: true)], 100, ['0003', '0004'], {});
      expect(r.rep.single.numero, '0003');
      expect(r.rep.single.monto, 95);
      expect(r.sobra, 5);
    });

    test('una elegida a la que el pago no le alcanza no recibe nada, pero sigue en el orden', () {
      // 27 oct 2026: las facturas se eligen antes que el monto; ya no se desmarcan solas (se fue `elegidasAlMarcar`).
      final r = calcularReparto([factura('0001', 200, moneda: 'divisa'), factura('0003', 50)], 150, ['0001', '0003'], {});
      expect(r.rep.map((x) => '${x.numero}:${x.monto}'), ['0001:150.0']);
      expect(r.sobra, 0);
    });
  });

  group('El estado del cobro', () {
    test('Bs: el total en dólares sale de la tasa; el efectivo va con la fecha de hoy', () async {
      final e = CobroEstado(api: Api(cliente: servidorCobro()), local: AlmacenEnMemoria(), miId: 3);
      await e.iniciar();
      expect(e.fecha, '2026-10-22');
      expect(e.ayer, '2026-10-21');
      e.elegirMetodo('transferencia', null);
      e.tasaTipo = 'bcv';
      e.ajustarTasa();
      e.monto = '4.000,00';
      expect(e.totalUsd, 100);
      expect(e.pasos, [1, 2, 3, 4, 5, 6, 7], reason: 'cliente (1), facturas (2), cómo pagó (3), la foto (4) y los datos (5), y el reparto (6) aparte');
      e.elegirMetodo('divisa', 'zelle');
      expect(e.pasos, [1, 2, 3, 4, 6, 7], reason: 'Zelle no tiene el paso de los datos (5)');
      expect(e.esEfectivo, isFalse);
      e.dispose();
    });

    test('el borrador guarda el cobro y su clave de envío, y vuelve a cargarse', () async {
      final local = AlmacenEnMemoria();
      final api = Api(cliente: servidorCobro());
      final e = CobroEstado(api: api, local: local, miId: 3);
      await e.iniciar();
      final uuid = e.uuid;
      await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'El Tornillo', 'deuda': 300}));
      e.elegirMetodo('transferencia', null);
      e.monto = '4.000';
      e.ref = '12345678';
      e.cambio();
      await Future<void>.delayed(Duration.zero);
      e.dispose();

      final otra = CobroEstado(api: api, local: local, miId: 3);
      expect(await otra.iniciar(), isTrue, reason: 'hay un cobro a medias');
      await otra.seguirBorrador();
      expect(otra.uuid, uuid, reason: 'un reintento con la misma clave no duplica el cobro');
      expect(otra.cliente?.id, 9);
      expect(otra.monto, '4.000');
      expect(otra.ref, '12345678');
      expect(otra.facturas, hasLength(2));
      otra.dispose();
    });

    test('enviar manda el cobro con sus fotos, cada una con su extensión', () async {
      final pedidos = <http.Request>[];
      final e = CobroEstado(api: Api(cliente: servidorCobro(pedidos: pedidos)), local: AlmacenEnMemoria(), miId: 3, conv: 77);
      await e.iniciar();
      final carpeta = Directory.systemTemp.createTempSync('cobro');
      final foto = File('${carpeta.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
      final pdf = File('${carpeta.path}/b.pdf')..writeAsBytesSync([4, 5]);
      expect(e.agregarFotos([foto, pdf]), isNull);
      await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'El Tornillo', 'deuda': 300}));
      e.elegirMetodo('transferencia', null);
      e.monto = '4.000,00';
      e.banco = 'Banesco 0134';
      e.ref = '123456';
      e.marcar('0002');
      expect(e.reparto.rep.single.monto, 100);
      expect(await e.enviar(), isNull);
      expect(e.enviado?['id'], 501);

      final envio = pedidos.last;
      final cuerpo = latin1.decode(envio.bodyBytes);
      expect(envio.method, 'POST');
      expect(cuerpo, contains('name="accion"\r\n\r\nguardar'));
      expect(cuerpo, contains('name="conv"\r\n\r\n77'));
      expect(cuerpo, contains('name="cliente_uuid"\r\n\r\n${e.uuid}'));
      expect(cuerpo, contains('name="monto"\r\n\r\n4000'));
      expect(cuerpo, contains('name="tasa"\r\n\r\n40'));
      expect(cuerpo, contains('name="ref"\r\n\r\n123456'));
      expect(cuerpo, contains('filename="comprobante-1.jpg"'));
      expect(cuerpo, contains('filename="comprobante-2.pdf"'));
      final reparto = RegExp(r'name="reparto"\r\n\r\n(.*?)\r\n').firstMatch(cuerpo)!.group(1)!;
      expect(jsonDecode(reparto), [
        {'numero': '0002', 'monto': 100.0},
      ]);
      e.dispose();
      carpeta.deleteSync(recursive: true);
    });
  });

  group('Las pantallas', () {
    testWidgets('el paso 1 es el cliente, con «Mis cobros» arriba; con un cobro a medias pregunta si seguirlo', (tester) async {
      final local = AlmacenEnMemoria();
      await local.guardar(
        'ghm_cobro_b_3',
        jsonEncode({
          'uuid': 'abc',
          'guardado': DateTime.now().toIso8601String(),
          'cliente': {'id': 9, 'nombre': 'Inversiones y Repuestos El Tornillo de Oriente C.A.', 'deuda': 300},
          'metodo': 'transferencia',
          'monto': '4.000,00',
          'tasa_tipo': 'bcv',
          'tasa': 40,
          'fecha': '2026-10-22',
          'fotos': [],
        }),
      );
      final api = Api(cliente: servidorCobro());
      await tester.pumpWidget(MaterialApp(home: CobroPantalla(api: api, local: local, miId: 3)));
      await tester.pumpAndSettle();
      expect(find.text('Tienes un cobro a medias'), findsOneWidget);
      await tester.tap(find.text('Empezar otro'));
      await tester.pumpAndSettle();
      // 11 nov 2026 (Marcos): al principio solo se elige el cliente; la foto va después de la factura y el método.
      expect(find.text('¿Quién te pagó?'), findsOneWidget);
      expect(find.text('Toma la foto del pago'), findsNothing);
      expect(find.text('Paso 1 de 6'), findsOneWidget, reason: 'sin método elegido no hay paso de la cuenta');
      expect(find.text('Efectivo en Bs'), findsNothing, reason: 'el atajo del paso de la foto se quitó');
      expect(find.byKey(const ValueKey('cobro_mis_cobros')), findsOneWidget, reason: '«Mis cobros» va en la cabecera del paso 1');
      expect(find.text('Con deuda: 1'), findsOneWidget);
      expect(await local.leer('ghm_cobro_b_3'), '', reason: 'el borrador descartado se borra');

      await tester.tap(find.byKey(const ValueKey('cobro_mis_cobros')));
      await tester.pumpAndSettle();
      expect(find.text('Últimos 30 días'), findsOneWidget, reason: 'abre «Mis cobros»');
    });

    testWidgets('Mis cobros: la lista, el detalle con su línea de tiempo y «Ver qué compró»', (tester) async {
      final e = CobroEstado(api: Api(cliente: servidorCobro()), local: AlmacenEnMemoria(), miId: 3);
      await tester.pumpWidget(MaterialApp(home: MisCobrosPantalla(estado: e)));
      await tester.pumpAndSettle();
      expect(find.text('Taller Luis'), findsOneWidget);
      expect(find.text('Verificado'), findsOneWidget);
      expect(find.text('«Llegó bien»'), findsOneWidget);

      await tester.tap(find.text('Taller Luis'));
      await tester.pumpAndSettle();
      expect(find.text('Cobro #501'), findsOneWidget);
      expect(find.text('Estatus'), findsOneWidget);
      expect(find.text('Falta que la cobranza lo procese.'), findsOneWidget);
      expect(find.text('Comentarios · 1 nuevo'), findsOneWidget);
      expect(find.text('Escribirle'), findsNothing, reason: 'lo registró uno mismo');

      await tester.scrollUntilVisible(find.text('Ver qué compró'), 200, scrollable: find.byType(Scrollable).first);
      // Construido no es a la vista: el pie de «Comentarios» lo taparía.
      await tester.ensureVisible(find.text('Ver qué compró'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver qué compró'));
      await tester.pumpAndSettle();
      expect(find.text('Factura 0001'), findsOneWidget);
      expect(find.text('Aceite 20W50 1/4'), findsOneWidget);
      expect(find.text('Debe'), findsOneWidget);
      await tester.tap(find.text('Movimientos'));
      await tester.pumpAndSettle();
      expect(find.text('−\$50,00'), findsOneWidget);
      e.dispose();
    });
  });

  pruebasDeLaNegociacion();
}
