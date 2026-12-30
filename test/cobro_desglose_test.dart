import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/cobros_offline.dart';
import 'package:chat_ghm/api/pdf_comprobante_offline.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'fase6_cobro_test.dart' show botonActivo, factura, hastaLasFacturas, negociacionJson;

Map<String, dynamic> _tasasReales({double bcv = 950.64, double usdt = 1140.0}) => {
      'bcv': {'valor': bcv, 'ok': bcv > 0, 'motivo': bcv > 0 ? '' : 'Sin BCV'},
      'usdt': {'valor': usdt, 'ok': usdt > 0, 'motivo': usdt > 0 ? '' : 'Sin USDT'},
    };

List<Map<String, dynamic>> _facturasMezcla() => [
      {
        'numero': '131647',
        'fecha': '20/12/2026',
        'total': 10.0,
        'saldo': 10.0,
        'vence': '2026-12-30',
        'dias_vencida': 0,
        'ya_reportado': 0,
        'disponible': 10.0,
        'desc2': 0,
        'reserva_desc2': false,
        'ambigua': false,
        'moneda': 'divisa',
      },
      {
        'numero': '134358',
        'fecha': '21/12/2026',
        'total': 10.0,
        'saldo': 10.0,
        'vence': '2026-12-31',
        'dias_vencida': 0,
        'ya_reportado': 0,
        'disponible': 10.0,
        'desc2': 0,
        'reserva_desc2': false,
        'ambigua': false,
        'moneda': 'bcv',
      },
      {
        'numero': '140001',
        'fecha': '22/12/2026',
        'total': 20.0,
        'saldo': 20.0,
        'vence': '2026-12-31',
        'dias_vencida': 0,
        'ya_reportado': 0,
        'disponible': 20.0,
        'desc2': 0,
        'reserva_desc2': false,
        'ambigua': false,
        'moneda': 'mixta',
        'cupo_bcv': 12.0,
        'cupo_divisa': 8.0,
      },
      {
        'numero': '110099',
        'fecha': '01/10/2026',
        'total': 15.0,
        'saldo': 15.0,
        'vence': '2026-10-15',
        'dias_vencida': 10,
        'ya_reportado': 0,
        'disponible': 15.0,
        'desc2': 0,
        'reserva_desc2': false,
        'ambigua': false,
        'moneda': null,
      },
    ];

MockClient _servidorDesglose({
  List<http.Request>? pedidos,
  List<Map<String, dynamic>>? facturas,
  double bcv = 950.64,
  double usdt = 1140.0,
  Map<String, dynamic>? detalle,
  Map<String, dynamic>? estadoSnap,
}) =>
    MockClient((r) async {
      pedidos?.add(r);
      final accion = r.url.queryParameters['accion'] ?? (r.method == 'POST' ? 'guardar' : '');
      switch (accion) {
        case 'inicio':
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-30',
            'minima': '2026-12-23',
            'billetes': [1, 5, 10, 20, 50, 100],
            'bancos': ['Banesco 0134'],
            'ultimo_banco': 'Banesco 0134',
            'tasas': _tasasReales(bcv: bcv, usdt: usdt),
            'max_fotos': 5,
            'max_bytes': 5242880,
            'es_cobranza': false,
            'negociacion': {
              ...negociacionJson,
              'mixta': ['divisa', 'transferencia', 'efectivo_bs'],
            },
            'recientes': [
              {
                'id': 9,
                'nombre': 'Taller El Tornillo',
                'empresa': '',
                'rif': 'J-40123456-7',
                'telefono': '',
                'deuda': 55.0,
                'en_revision': 0,
                'vendedor': 'Ana',
                'reciente': true,
              },
            ],
          });
        case 'cliente':
          return respuestaJson({
            'ok': true,
            'facturas': facturas ?? _facturasMezcla(),
            'remanente': null,
            'tasa_habitual': 'bcv',
            'tasas': _tasasReales(bcv: bcv, usdt: usdt),
            'vendedor': 'Ana Pérez',
            'en_revision': 0,
          });
        case 'para_editar':
          return respuestaJson({
            'ok': true,
            'inicio': {
              'ok': true,
              'hoy': '2026-12-30',
              'minima': '2026-12-23',
              'billetes': [1, 5, 10, 20, 50, 100],
              'bancos': ['Banesco 0134'],
              'ultimo_banco': 'Banesco 0134',
              'tasas': _tasasReales(bcv: bcv, usdt: usdt),
              'max_fotos': 5,
              'max_bytes': 5242880,
              'negociacion': {
                ...negociacionJson,
                'mixta': ['divisa', 'transferencia', 'efectivo_bs'],
              },
            },
            'datos_cliente': {
              'deuda': 55.0,
              'en_revision': 0,
              'facturas': facturas ?? _facturasMezcla(),
              'remanente': null,
              'tasa_habitual': 'bcv',
              'tasas': _tasasReales(bcv: bcv, usdt: usdt),
            },
            'cobro': {
              'id': 912,
              'fotos_existentes': 1,
              'cliente': {'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 55.0},
              'metodo': 'transferencia',
              'divisa': null,
              'monto': 10000.0,
              'fecha': '2026-12-30',
              'tasa_tipo': 'desglose',
              'tasa': 1036.2694,
              'desglose': {
                'bcv_bs': 5000.0,
                'bcv_tasa': 950.64,
                'bcv_usd': 5.26,
                'usdt_bs': 5000.0,
                'usdt_tasa': 1140.0,
                'usdt_usd': 4.39,
              },
              'banco': 'Banesco 0134',
              'ref': '654321',
              'reparto': [
                {'numero': '131647', 'monto': 4.39, 'usdt': 4.39},
                {'numero': '134358', 'monto': 5.26, 'bcv': 5.26},
              ],
              'iva': 0,
              'pago_con_descuento': false,
              'nota': '',
            },
          });
        case 'revisar':
          return respuestaJson({
            'ok': true,
            'total_usd': 9.65,
            'sobrante': 0,
            'vendedor': 'Ana Pérez',
            'bloqueos': [],
            'avisos': [],
          });
        case 'guardar':
          return respuestaJson({
            'ok': true,
            'id': 912,
            'ya_estaba': false,
            'mensaje_id': 9901,
            'avisados': 1,
            'ficha': {
              'id': 912,
              'existe': true,
              'estado': 'registrado',
              'total_usd': 9.65,
              'cliente': {'id': 9, 'nombre': 'Taller El Tornillo'},
            },
            'ficha_en': {'grupo': true, 'nombre': 'Cobranza'},
          });
        case 'estado':
          final snap = estadoSnap ?? _snapshotDesglose(912);
          return respuestaJson({
            'ok': true,
            'puede_cxc2': false,
            'cobros': {'${snap['id']}': snap},
          });
        case 'detalle':
          return respuestaJson({
            'ok': true,
            'cobro': detalle ?? _detalleDesglose(912),
          });
      }
      return respuestaJson({'ok': true});
    });

Map<String, dynamic> _snapshotDesglose(int id) => {
      'id': id,
      'existe': true,
      'clase': 'cobro',
      'estado': 'registrado',
      'estado_label': 'Registrado',
      'cliente': {'id': 9, 'nombre': 'Taller El Tornillo'},
      'metodo': 'transferencia',
      'metodo_label': 'Transferencia',
      'banco': 'Banesco 0134',
      'monto_bs': 10000.0,
      'tasa': 1036.2694,
      'tasa_tipo': 'desglose',
      'desglose': {
        'bcv_bs': 5000.0,
        'bcv_tasa': 950.64,
        'bcv_usd': 5.26,
        'usdt_bs': 5000.0,
        'usdt_tasa': 1140.0,
        'usdt_usd': 4.39,
      },
      'total_usd': 9.65,
      'iva_usd': 0,
      'ref': '654321',
      'fecha_pago': '2026-12-30',
      'facturas': [
        {'numero': '131647', 'monto': 4.39, 'usdt': 4.39},
        {'numero': '134358', 'monto': 5.26, 'bcv': 5.26},
      ],
      'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
      'vendedor': 'Ana Pérez',
      'registrado_en': '2026-12-30 10:00:00',
      'fotos': 0,
      'recibido': null,
    };

Map<String, dynamic> _detalleDesglose(int id) => {
      ..._snapshotDesglose(id),
      'facturas': [
        {'numero': '131647', 'monto': 4.39, 'usdt': 4.39, 'saldo': 5.61, 'pagada': false},
        {'numero': '134358', 'monto': 5.26, 'bcv': 5.26, 'saldo': 4.74, 'pagada': false},
      ],
      'pasos': [
        {'label': 'Registrado', 'hecho': true, 'actual': true, 'fecha': '2026-12-30 10:00:00', 'quien': 'Ana Pérez', 'nota': ''},
      ],
      'que_falta': 'Falta verificación.',
      'hilo': {'comentarios': 0, 'sin_leer': 0, 'autores': []},
    };

void main() {
  group('Prioridad manual en calcularReparto', () {
    test('las facturas con monto manual reservan primero su monto conservando el orden de elegidas', () {
      final facs = [factura('0001', 1000), factura('0002', 200)];
      final res = calcularReparto(facs, 300, ['0001', '0002'], {'0002': 80});
      expect(
        res.rep.map((x) => '${x.numero}:${x.monto}').toList(),
        ['0001:220.0', '0002:80.0'],
      );
      expect(res.sobra, 0);
    });
  });

  group('Lógica de Desglose de pago (BCV + USDT) en CobroEstado', () {
    test('mezcla divisa + BCV fuerza Bs + desglose, cambia método divisa previo a transferencia y arma campos()', () async {
      final e = CobroEstado(
        api: Api(cliente: _servidorDesglose()),
        local: AlmacenEnMemoria(),
        miId: 3,
      );
      await e.iniciar();
      await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 55}));

      // Método previo en divisa antes de combinar negociaciones.
      await e.elegirMetodo('divisa', 'zelle');
      e.marcar('131647'); // divisa
      e.marcar('134358'); // bcv

      expect(e.mezcla, isTrue);
      expect(e.obligaDesglose, isTrue);
      expect(e.monedaElegida, 'mezcla');
      expect(e.metodosPermitidos.map((m) => m.metodo).toList(), ['transferencia', 'efectivo_bs']);

      // Al entrar al Paso 3, cambia automáticamente de divisa a transferencia y activa tasaTipo = 'desglose'.
      e.ajustarALaNegociacion();
      expect(e.metodo, 'transferencia');
      expect(e.divisa, isNull);
      expect(e.tasaTipo, 'desglose');
      expect(e.esDesglose, isTrue);

      // Repartir Bs 10.000: 5.000 a USDT (1140) y 5.000 a BCV (950,64).
      e.actualizarMontoPrincipal('10000');
      e.repartirDesglosePartesIguales();

      final dg = e.datosDesglose;
      expect(dg.usdtBs, 5000.0);
      expect(dg.bcvBs, 5000.0);
      expect(dg.usdtUsd, 4.39);
      expect(dg.bcvUsd, 5.26);
      expect(dg.totalUsd, 9.65);
      expect(dg.tasaEfectiva, 1036.2694);
      expect(e.puedeSeguirDelMonto, isTrue);

      final c = e.campos();
      expect(c['tasa_tipo'], 'desglose');
      expect(c['tasa'], '1036.2694');
      expect(c['desglose_bcv_bs'], '5000.00');
      expect(c['desglose_usdt_bs'], '5000.00');
      expect(jsonDecode(c['reparto']!), [
        {'numero': '131647', 'monto': 4.39, 'usdt': 4.39},
        {'numero': '134358', 'monto': 5.26, 'bcv': 5.26},
      ]);
      e.dispose();
    });

    test('factura mixta genera 2 filas fijas (__usdt y __bcv) y factura sin negociación preselecciona USDT junto a BCV', () async {
      final e = CobroEstado(
        api: Api(cliente: _servidorDesglose()),
        local: AlmacenEnMemoria(),
        miId: 3,
      );
      await e.iniciar();
      await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 55}));

      // 1) Factura mixta sola: puedeDesglosar = true (opcional) y genera 2 filas con sus cupos.
      e.marcar('140001');
      await e.elegirMetodo('transferencia', null);
      expect(e.obligaDesglose, isFalse);
      expect(e.puedeDesglosar, isTrue);
      e.alternarDesglose();
      expect(e.esDesglose, isTrue);
      final lnsMixta = e.datosDesglose.lineas;
      expect(lnsMixta.map((l) => l.clave).toList(), ['140001__usdt', '140001__bcv']);
      expect(lnsMixta[0].fijaTasa, isTrue);
      expect(lnsMixta[0].tasa, 'usdt');
      expect(lnsMixta[0].topeUsd, 8.0);
      expect(lnsMixta[1].fijaTasa, isTrue);
      expect(lnsMixta[1].tasa, 'bcv');
      expect(lnsMixta[1].topeUsd, 12.0);

      // 2) Factura BCV + factura antigua sin negociación (null): la libre preselecciona USDT.
      e.marcar('140001'); // desmarca mixta
      e.marcar('134358'); // bcv
      e.marcar('110099'); // null
      e.alternarDesglose(); // si seguía activo o no, aseguremos activo
      if (!e.esDesglose) e.alternarDesglose();
      final lnsLibre = e.datosDesglose.lineas;
      expect(lnsLibre.map((l) => '${l.clave}:${l.tasa}:${l.fijaTasa}').toList(), [
        '134358:bcv:false',
        '110099:usdt:false',
      ]);
      e.dispose();
    });

    test('ajuste de ±\$0,01 en varias líneas del mismo tramo y descuento proporcional de IVA entre bolsas', () async {
      final facs3Bcv = [
        for (final n in ['F1', 'F2', 'F3'])
          {
            'numero': n,
            'fecha': '20/12/2026',
            'total': 10.0,
            'saldo': 10.0,
            'vence': '2026-12-30',
            'dias_vencida': 0,
            'ya_reportado': 0,
            'disponible': 10.0,
            'desc2': 0,
            'reserva_desc2': false,
            'ambigua': false,
            'moneda': 'bcv',
          },
      ];
      // Con tasa BCV = 300: 100 Bs / 300 = $0.33 cada una (suma 0.99), pero 300 Bs / 300 = $1.00 -> última línea ajusta a $0.34.
      final e = CobroEstado(
        api: Api(cliente: _servidorDesglose(facturas: facs3Bcv, bcv: 300, usdt: 400)),
        local: AlmacenEnMemoria(),
        miId: 3,
      );
      await e.iniciar();
      await e.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 30}));
      await e.elegirMetodo('transferencia', null);
      e.marcar('F1');
      e.marcar('F2');
      e.marcar('F3');
      e.alternarDesglose();
      e.actualizarMontoPrincipal('300');
      e.repartirDesglosePartesIguales();

      final dg = e.datosDesglose;
      expect(dg.bcvUsd, 1.00);
      expect(dg.lineas.map((l) => l.usd).toList(), [0.33, 0.33, 0.34]);
      expect(e.reparto.rep.fold<double>(0, (a, x) => a + x.monto), 1.00);

      // Ahora probamos descuento proporcional de IVA en mezcla 50/50 USD.
      final eIva = CobroEstado(
        api: Api(cliente: _servidorDesglose(bcv: 100, usdt: 200)),
        local: AlmacenEnMemoria(),
        miId: 3,
      );
      await eIva.iniciar();
      await eIva.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 55}));
      await eIva.elegirMetodo('transferencia', null);
      eIva.marcar('131647'); // divisa (tope 10)
      eIva.marcar('134358'); // bcv (tope 10)
      eIva.ajustarALaNegociacion();
      // 1000 Bs USDT ($5) + 500 Bs BCV ($5) = 1500 Bs ($10 total).
      eIva.actualizarMontoPrincipal('1500');
      eIva.editarLineaDesglose('131647', '1000'); // la otra queda en 500 automáticamente
      expect(eIva.datosDesglose.usdtUsd, 5.0);
      expect(eIva.datosDesglose.bcvUsd, 5.0);
      expect(eIva.totalUsd, 10.0);

      eIva.conIva = true;
      eIva.iva = '2'; // $2 IVA -> quedan $8 para facturas ($4 USDT y $4 BCV).
      final rt = eIva.repartoConTramos;
      expect(rt.bolsaBcv, 4.0);
      expect(rt.bolsaUsdt, 4.0);
      expect(rt.rep.map((x) => '${x.numero}:${x.monto}:u${x.usdt}:b${x.bcv}').toList(), [
        '131647:4.0:u4.0:b0.0',
        '134358:4.0:u0.0:b4.0',
      ]);

      e.dispose();
      eIva.dispose();
    });

    test('cargarParaEditar reconstruye desgloseLineas exactas y borrador local de 12h persiste el desglose', () async {
      final local = AlmacenEnMemoria();
      final api = Api(cliente: _servidorDesglose());
      final edit = CobroEstado(api: api, local: local, miId: 3);
      expect(await edit.cargarParaEditar(912), isTrue);
      expect(edit.tasaTipo, 'desglose');
      expect(edit.esDesglose, isTrue);
      final dgEdit = edit.datosDesglose;
      expect(dgEdit.usdtBs, 5000.0);
      expect(dgEdit.bcvBs, 5000.0);
      expect(dgEdit.cuadraBs, isTrue);
      expect(edit.puedeSeguirDelMonto, isTrue);
      edit.dispose();

      // Persistencia en borrador local (12h).
      final borradorEst = CobroEstado(api: api, local: local, miId: 3);
      await borradorEst.iniciar();
      await borradorEst.elegirCliente(ClienteCobro.fromJson({'id': 9, 'nombre': 'Taller El Tornillo', 'deuda': 55}));
      borradorEst.marcar('131647');
      borradorEst.marcar('134358');
      await borradorEst.elegirMetodo('transferencia', null);
      borradorEst.ajustarALaNegociacion();
      borradorEst.actualizarMontoPrincipal('10000');
      borradorEst.editarLineaDesglose('131647', '4000');
      await Future<void>.delayed(Duration.zero);
      borradorEst.dispose();

      final restaurado = CobroEstado(api: api, local: local, miId: 3);
      expect(await restaurado.iniciar(), isTrue);
      expect(await restaurado.seguirBorrador(), isTrue);
      expect(restaurado.tasaTipo, 'desglose');
      expect(restaurado.desgloseManual, isTrue);
      expect(restaurado.datosDesglose.usdtBs, 4000.0);
      expect(restaurado.datosDesglose.bcvBs, 6000.0);
      restaurado.dispose();
    });

    test('PDF provisional offline muestra Desglose BCV + USDT y sus tramos en vez de Tasa DESGLOSE', () {
      final item = CobroPendiente(
        usuarioId: 3,
        claveUuid: 'uuid-desglose-1234',
        conv: 0,
        timestampMs: 1700000000000,
        creadoEnIso: '2026-12-30T10:00:00',
        clienteNombre: 'Taller El Tornillo',
        clientes: const [(id: 9, nombre: 'Taller El Tornillo')],
        totalUsd: 9.65,
        metodo: 'transferencia',
        divisa: '',
        fecha: '2026-12-30',
        facturasResumen: '131647, 134358',
        campos: {
          'monto': '10000',
          'tasa': '1036.2694',
          'tasa_tipo': 'desglose',
          'desglose_usdt_bs': '5000.00',
          'desglose_bcv_bs': '5000.00',
          'banco': 'Banesco 0134',
          'ref': '654321',
          'reparto': jsonEncode([
            {'numero': '131647', 'monto': 4.39, 'usdt': 4.39},
            {'numero': '134358', 'monto': 5.26, 'bcv': 5.26},
          ]),
        },
        fotosLocales: const [],
      );
      final bytes = PdfComprobanteOffline.generarDeCobro(item);
      final rawPdf = latin1.decode(bytes);
      expect(rawPdf, contains('Desglose BCV + USDT'));
      expect(rawPdf, contains('Tramo Divisa: Bs 5.000,00'));
      expect(rawPdf, contains('Tramo BCV: Bs 5.000,00'));
      expect(rawPdf.contains('Tasa DESGLOSE'), isFalse);
    });
  });

  group('UI nativa de Desglose de pago, ficha del chat y detalle', () {
    testWidgets(
      'flujo completo Paso 2 -> Paso 3 (campos 0 vacíos y sincronización 2 líneas sin perder foco) -> Paso 6 -> Paso 7',
      (tester) async {
        final api = Api(cliente: _servidorDesglose());
        await hastaLasFacturas(tester, api: api);

        // Paso 2: marcar factura Divisa + factura BCV muestra el banner azul de mezcla.
        await tester.tap(find.text('131647'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('134358'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('cobro_banner_mezcla')), findsOneWidget);
        expect(find.textContaining('Desglose de pago (BCV + USDT)'), findsOneWidget);

        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        // Paso 3: elegir Transferencia; con obligaDesglose oculta botones simples y muestra la tarjeta del desglose.
        await tester.tap(find.text('Transferencia o pago móvil'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('cobro_tarjeta_desglose')), findsOneWidget);
        final campo1 = find.byKey(const ValueKey('desg_campo_131647'));
        final campo2 = find.byKey(const ValueKey('desg_campo_134358'));

        // Cuando el monto es 0, el texto de cada línea debe estar vacío (''), NUNCA '0,00'.
        expect(tester.widget<TextField>(campo1).controller!.text, '');
        expect(tester.widget<TextField>(campo2).controller!.text, '');

        // Escribir monto total Bs 10.000 reparte automáticamente entre las 2 líneas.
        await tester.enterText(find.byKey(const ValueKey('cobro_monto_input')), '10000');
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(campo1).controller!.text, isNotEmpty);
        expect(tester.widget<TextField>(campo2).controller!.text, isNotEmpty);

        // Al escribir 10000 en la primera línea (de 2), la segunda queda en 0 -> su text pasa a '' (no '0,00') y la primera conserva el foco.
        await tester.ensureVisible(campo1);
        await tester.pumpAndSettle();
        await tester.tap(campo1);
        await tester.pump();
        await tester.enterText(campo1, '10000');
        await tester.pump();
        expect(tester.widget<TextField>(campo1).focusNode!.hasFocus, isTrue);
        expect(tester.widget<TextField>(campo2).controller!.text, '');

        // Ahora escribir 5000 en la primera línea autocompleta 5.000,00 en la segunda sin perder foco.
        await tester.enterText(campo1, '5000');
        await tester.pump();
        expect(tester.widget<TextField>(campo1).focusNode!.hasFocus, isTrue);
        expect(tester.widget<TextField>(campo2).controller!.text, '5.000,00');
        expect(botonActivo(tester, 'Siguiente'), isTrue);

        // Paso 4 (foto ya precargada en el borrador de hastaLasFacturas) -> Paso 5 (referencia) -> Paso 6 (reparto).
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '654321');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        // Paso 6: muestra pastillas USDT y BCV, pastillas en Bs por factura y botón «Editar desglose en Bs».
        expect(find.text('Así se reparte'), findsOneWidget);
        expect(find.textContaining('USDT \$4,39 (Bs 5.000,00)'), findsOneWidget);
        expect(find.textContaining('BCV \$5,26 (Bs 5.000,00)'), findsOneWidget);
        expect(find.text('Bs 5.000,00 · USDT'), findsOneWidget);
        expect(find.text('Bs 5.000,00 · BCV'), findsOneWidget);
        expect(find.text('Editar desglose en Bs'), findsWidgets);

        // Paso 7: muestra «Desglose BCV + USDT», «Tramo Divisa» y «Tramo BCV» en vez de «DESGLOSE 1.036,27».
        await tester.tap(find.text('Revisar y enviar'));
        await tester.pumpAndSettle();
        expect(find.text('Revisa y envía'), findsOneWidget);
        expect(find.textContaining('Desglose BCV + USDT'), findsOneWidget);
        expect(find.text('Tramo Divisa'), findsOneWidget);
        expect(find.text('Tramo BCV'), findsOneWidget);
        expect(find.textContaining('Bs 5.000,00 a USDT 1.140,00 (\$4,39)'), findsOneWidget);
        expect(find.textContaining('Bs 5.000,00 a BCV 950,64 (\$5,26)'), findsOneWidget);
        expect(find.textContaining('DESGLOSE 1.036'), findsNothing);
      },
    );

    testWidgets('Ficha del chat y DetalleCobroPantalla muestran Desglose BCV + USDT y los dos tramos', (tester) async {
      final api = Api(cliente: _servidorDesglose());
      final snap = _snapshotDesglose(912);
      final ficha = FichaAccion.fromJson({
        'clave': 'cobro',
        'entidad_tipo': 'cobro',
        'entidad_id': 912,
        'snapshot': snap,
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TarjetaFicha(
                ficha: ficha,
                contexto: ContextoFicha(api: api, mensajeId: 55, miId: 3, conv: 1),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.textContaining('Desglose BCV + USDT'), findsOneWidget);
      expect(find.text('Tramo Divisa: Bs 5.000,00 a USDT 1.140,00 (\$4,39)'), findsOneWidget);
      expect(find.text('Tramo BCV: Bs 5.000,00 a BCV 950,64 (\$5,26)'), findsOneWidget);
      expect(find.textContaining('DESGLOSE'), findsNothing);

      // Desmonta la ficha antes de abrir DetalleCobroPantalla para cancelar su Timer periódico.
      await tester.pumpWidget(const SizedBox());

      // Ahora abrimos DetalleCobroPantalla («Mis cobros» -> detalle).
      final est = CobroEstado(api: api, local: AlmacenEnMemoria(), miId: 3);
      await tester.pumpWidget(MaterialApp(home: DetalleCobroPantalla(estado: est, id: 912)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Bs 10.000,00 · Desglose BCV + USDT'), findsOneWidget);
      expect(find.text('Tramo Divisa'), findsOneWidget);
      expect(find.text('Tramo BCV'), findsOneWidget);
      expect(find.textContaining('Bs 5.000,00 a USDT 1.140,00 (\$4,39)'), findsOneWidget);
      expect(find.textContaining('Bs 5.000,00 a BCV 950,64 (\$5,26)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('USDT \$4,39'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('USDT \$4,39'), findsOneWidget);
      expect(find.text('BCV \$5,26'), findsOneWidget);
      est.dispose();
    });
  });
}
