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

FacturaCobro factura(String numero, double disponible, {double desc2 = 0, bool reserva = false, bool ambigua = false, int vencida = 0}) => FacturaCobro(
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
    );

Map<String, dynamic> tasasJson() => {
      'bcv': {'valor': 40.0, 'ok': true, 'motivo': ''},
      'usdt': {'valor': 0, 'ok': false, 'motivo': 'No hay tasa USDT de ese día.'},
    };

/// `ajax/cobro`, como lo contesta `public/chat-module/ajax_cobro.php`.
MockClient servidorCobro({List<http.Request>? pedidos, Map<String, dynamic>? revisar}) => MockClient((r) async {
      pedidos?.add(r);
      final accion = r.url.queryParameters['accion'] ?? (r.method == 'POST' ? 'guardar' : '');
      switch (accion) {
        case 'inicio':
          return respuestaJson({
            'ok': true,
            'hoy': '2026-10-22',
            'minima': '2026-10-15',
            'billetes': [1, 5, 10, 20, 50, 100],
            'bancos': ['Banesco 0134'],
            'ultimo_banco': '',
            'tasas': tasasJson(),
            'max_fotos': 5,
            'max_bytes': 5242880,
            'es_cobranza': false,
            'recientes': [
              {'id': 9, 'nombre': 'Inversiones y Repuestos El Tornillo de Oriente C.A.', 'empresa': '', 'rif': 'J-40123456-7', 'telefono': '', 'deuda': 300, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
              {'id': 12, 'nombre': 'Taller Luis', 'empresa': '', 'rif': '', 'telefono': '0414', 'deuda': 0, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
            ],
          });
        case 'cliente':
          return respuestaJson({
            'ok': true,
            'facturas': [
              {'numero': '0001', 'fecha': '01/10/2026', 'total': 200, 'saldo': 200, 'vence': '2026-10-10', 'dias_vencida': 12, 'ya_reportado': 0, 'disponible': 200, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false},
              {'numero': '0002', 'fecha': '15/10/2026', 'total': 100, 'saldo': 100, 'vence': '2026-11-14', 'dias_vencida': 0, 'ya_reportado': 0, 'disponible': 100, 'desc2': 0, 'reserva_desc2': false, 'ambigua': false},
            ],
            'tasa_habitual': 'bcv',
            'tasas': tasasJson(),
            'vendedor': 'Ana Pérez',
            'en_revision': 0,
          });
        case 'tasas':
          return respuestaJson({'ok': true, 'tasas': tasasJson()});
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

    test('marcar con el pago ya repartido: se lo lleva la que se tocó', () {
      final f = [factura('0001', 200), factura('0002', 100)];
      expect(elegidasAlMarcar(f, 100, ['0001'], {}, '0002'), ['0002'], reason: 'la 0001 se queda sin nada y se desmarca');
      expect(elegidasAlMarcar(f, 250, ['0001'], {}, '0002'), ['0001', '0002'], reason: 'quedaba pago: va detrás');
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
      expect(e.pasos, [1, 2, 3, 4, 5, 6]);
      e.elegirMetodo('divisa', 'zelle');
      expect(e.pasos, [1, 2, 3, 5, 6], reason: 'Zelle no tiene paso 4');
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
    testWidgets('el paso 1 pide la foto; con un cobro a medias pregunta si seguirlo', (tester) async {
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
      expect(find.text('Toma la foto del pago'), findsOneWidget);
      expect(find.text('Paso 1 de 5'), findsOneWidget, reason: 'sin método elegido no hay paso de la cuenta');
      expect(find.text('Efectivo en Bs'), findsOneWidget);
      expect(find.text('Mis cobros'), findsOneWidget);
      expect(await local.leer('ghm_cobro_b_3'), '', reason: 'el borrador descartado se borra');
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
}
