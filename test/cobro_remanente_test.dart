import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/cobro_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/cobro.dart';
import 'package:chat_ghm/pantallas/cobro_mis.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'fase6_cobro_test.dart' show abiertoCon, botonActivo, factura, facturasDeAntes, hastaLasFacturas, servidorCobro;

// «Registrar un cobro» desde el 11 nov 2026 (web `f5204db8`, contrato de la sesión del servidor): primero el cliente, la
// foto después de la factura y el método, y «Usar remanente» (el saldo a favor del cliente, `App\Cxc2\SaldoAFavor`).

/// El remanente del contrato: $65 a favor, $48,50 ya en otro cobro sin procesar, $16,50 disponibles.
Map<String, dynamic> remanenteJson({double disponible = 16.5, double pendiente = 48.5, Object? cubre}) => {
      'saldo': 65,
      'pendiente': pendiente,
      'disponible': disponible,
      'origen': [
        {'tipo': 'devolucion', 'texto': 'Devolución de la factura ZZR-0850 (nota ZZCN-0012)', 'monto': 25, 'fecha': '2026-11-09'},
        {'tipo': 'sobrante', 'texto': 'Sobró del cobro #14704 de la factura ZZR-0900', 'monto': 40, 'fecha': '2026-11-06'},
      ],
      'cubre': cubre ?? {'ZZR-1001': 16.5, 'ZZR-1002': 16.5},
    };

Map<String, dynamic> facturaJson(String numero, double disponible, {String fecha = '01/11/2026'}) => {
      'numero': numero,
      'fecha': fecha,
      'total': disponible,
      'saldo': disponible,
      'vence': '2026-11-30',
      'dias_vencida': 0,
      'ya_reportado': 0,
      'disponible': disponible,
      'desc2': 0,
      'reserva_desc2': false,
      'ambigua': false,
      'moneda': 'divisa',
    };

/// Tres facturas vendidas en divisa: las dos primeras las cubre el remanente; la ZZR-1003 no viene en `cubre`.
List<Map<String, dynamic>> facturasRem() => [
      facturaJson('ZZR-1001', 10),
      facturaJson('ZZR-1002', 30, fecha: '03/11/2026'),
      facturaJson('ZZR-1003', 20, fecha: '05/11/2026'),
    ];

/// Un PNG de 1×1 de verdad (la miniatura de la cabecera es un `Image.file`).
const png1x1 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMQLrUBAAFjAMVhKWhxAAAAAElFTkSuQmCC';

String repartoDe(({List<({String numero, double monto})> rep, double sobra}) r) => r.rep.map((x) => '${x.numero}:${x.monto}').join(' ');

/// Los campos de un `multipart/form-data` (sin los archivos), nombre => valor. Un valor vacío lleva sus cabeceras de
/// texto (`http` no lo da por ASCII), así que se lee la parte, no se busca el texto.
Map<String, String> camposDelCuerpo(http.Request r) {
  final out = <String, String>{};
  for (final parte in utf8.decode(r.bodyBytes, allowMalformed: true).split(RegExp(r'--dart-http-boundary-[^\r\n]*'))) {
    final i = parte.indexOf('\r\n\r\n');
    if (i < 0) continue;
    final cabeza = parte.substring(0, i);
    final nombre = RegExp(r'name="([^"]*)"').firstMatch(cabeza)?.group(1);
    if (nombre == null || cabeza.contains('filename=')) continue;
    final valor = parte.substring(i + 4);
    out[nombre] = valor.endsWith('\r\n') ? valor.substring(0, valor.length - 2) : valor;
  }
  return out;
}

/// Cuántas partes del cuerpo son archivos (`fotos[]`).
int archivosDelCuerpo(http.Request r) => 'filename='.allMatches(latin1.decode(r.bodyBytes)).length;

Finder botonRemanente() => find.byKey(const ValueKey('cobro_usar_remanente'));

/// Del paso de las facturas a «Cómo pagó», con esas marcadas.
Future<void> marcarYSeguir(WidgetTester tester, List<String> numeros) async {
  for (final n in numeros) {
    await tester.tap(find.text(n));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Siguiente'));
  await tester.pumpAndSettle();
  expect(find.text('¿Cómo pagó?'), findsOneWidget);
}

Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  group('El remanente del cliente (las cuentas)', () {
    test('se lee el de `cliente`: cuánto, lo pendiente, de dónde viene y cuánto cubre de cada factura', () {
      final r = RemanenteCobro.fromJson(remanenteJson())!;
      expect(r.saldo, 65);
      expect(r.pendiente, 48.5);
      expect(r.disponible, 16.5);
      expect(r.origen.map((o) => o.tipo), ['devolucion', 'sobrante']);
      expect(r.origen.first.texto, 'Devolución de la factura ZZR-0850 (nota ZZCN-0012)');
      expect(r.origen.first.monto, 25);
      expect(r.origen.first.fecha, '2026-11-09');
      expect(r.cubre, {'ZZR-1001': 16.5, 'ZZR-1002': 16.5});
      expect(RemanenteCobro.fromJson(null), isNull, reason: 'sin saldo a favor (o un servidor de antes): no hay remanente');
      expect(RemanenteCobro.fromJson({...remanenteJson(), 'cubre': []})!.cubre, isEmpty, reason: 'sin facturas, el PHP lo manda como lista');
      expect(OrigenRemanente.fromJson({'tipo': 'anterior', 'texto': 'Saldo de antes', 'monto': 5}).fecha, '', reason: 'el de antes no trae fecha');
    });

    test('el reparto con remanente: cada factura hasta lo que cubre, y lo que gasta una ya no está para la otra', () {
      final f = [factura('ZZR-1001', 10), factura('ZZR-1002', 30), factura('ZZR-1003', 20)];
      const cubre = {'ZZR-1001': 16.5, 'ZZR-1002': 16.5};

      // El ejemplo del contrato: la primera toma lo que le falta (10) y la segunda lo que queda: 16,5 × (1 − 10/16,5).
      final a = calcularReparto(f, 0, ['ZZR-1001', 'ZZR-1002'], {}, cubre: cubre);
      expect(repartoDe(a), 'ZZR-1001:10.0 ZZR-1002:6.5');
      expect(a.sobra, 0, reason: 'con remanente no sobra nada');

      // Una factura que no viene en `cubre` no recibe nada ni gasta: la siguiente recibe lo suyo.
      final b = calcularReparto(f, 0, ['ZZR-1003', 'ZZR-1002'], {}, cubre: cubre);
      expect(repartoDe(b), 'ZZR-1002:16.5');

      // Una factura de la otra tasa se cubre por menos dólares: lo que queda es la parte del remanente, no su resto.
      final c = calcularReparto(f, 0, ['ZZR-1001', 'ZZR-1002'], {}, cubre: {'ZZR-1001': 16.5, 'ZZR-1002': 12});
      expect(repartoDe(c), 'ZZR-1001:10.0 ZZR-1002:4.72', reason: 'floor(12 × (1 − 10/16,5) × 100) / 100');

      // «Cambiar monto» para usar menos: lo escrito manda, y lo que no se usó queda para la siguiente.
      final d = calcularReparto(f, 0, ['ZZR-1001', 'ZZR-1002'], {'ZZR-1001': 4}, cubre: cubre);
      expect(repartoDe(d), 'ZZR-1001:4.0 ZZR-1002:12.5');

      // El Desc.2 que se reserva no se cobra, como sin remanente; y el total escrito no cuenta.
      final e = calcularReparto([factura('ZZR-1001', 10, desc2: 1, reserva: true)], 500, ['ZZR-1001'], {}, cubre: cubre);
      expect(repartoDe(e), 'ZZR-1001:9.0');
      expect(calcularReparto(f, 0, ['ZZR-1001'], {}, cubre: const {}).rep, isEmpty, reason: 'sin `cubre`, nada');
    });

    test('el botón solo con algo disponible: sin saldo a favor, o con todo en otro cobro sin procesar, no sale', () async {
      final sin = await abiertoCon(facturas: facturasRem());
      expect(sin.remanente, isNull);
      expect(sin.remanenteDisponible, isNull);
      sin.dispose();

      final todoEnOtro = await abiertoCon(facturas: facturasRem(), remanente: remanenteJson(disponible: 0, pendiente: 65));
      expect(todoEnOtro.remanente, isNotNull, reason: 'tiene saldo a favor...');
      expect(todoEnOtro.remanenteDisponible, isNull, reason: '...pero todo va en otro cobro sin procesar');
      todoEnOtro.dispose();

      final con = await abiertoCon(facturas: facturasRem(), remanente: remanenteJson());
      expect(con.remanenteDisponible?.disponible, 16.5);
      con.dispose();
    });

    test('elegirlo: sin foto ni datos del pago, sin IVA ni sobrante ni otra fecha, y no queda como «el último método»', () async {
      final local = AlmacenEnMemoria();
      final e = await abiertoCon(facturas: facturasRem(), remanente: remanenteJson(), local: local);
      await e.elegirMetodo('divisa', 'zelle');
      expect(await local.leer('ghm_cobro_metodo_3'), 'divisa|zelle');
      e.marcar('ZZR-1001');
      e.marcar('ZZR-1002');
      e
        ..conIva = true
        ..iva = '5'
        ..pagoConDescuento = true
        ..sobrante = '1'
        ..otraFecha = true
        ..fecha = e.ayer;

      await e.elegirMetodo(metodoRemanente, null);
      expect(e.esRemanente, isTrue);
      expect(e.pasos, [1, 2, 3, 6, 7], reason: 'de «Cómo pagó» al reparto, sin la foto (4) ni los datos del pago (5)');
      expect(e.conIva, isFalse);
      expect(e.ivaUsd, 0);
      expect(e.pagoConDescuento, isFalse);
      expect(e.sobrante, isNull);
      expect(e.otraFecha, isFalse);
      expect(e.fecha, e.hoy, reason: 'con remanente la fecha es hoy');
      expect(await local.leer('ghm_cobro_metodo_3'), 'divisa|zelle', reason: 'el remanente no se recuerda como el último método');
      expect(repartoDe(e.reparto), 'ZZR-1001:10.0 ZZR-1002:6.5');
      expect(e.totalRemanente, 16.5);
      expect(e.pagado, 16.5, reason: 'el total del cobro es lo que se usa del remanente');
      expect(e.faltaRemanente, 23.5, reason: 'a las dos les faltan 40 y el remanente cubre 16,50');
      expect(e.puedeSeguirDelMonto, isTrue);

      // La negociación no lo quita; quedarse sin remanente, sí.
      e.ajustarALaNegociacion();
      expect(e.metodo, metodoRemanente);
      e.remanente = RemanenteCobro.fromJson(remanenteJson(disponible: 0, pendiente: 65));
      expect(e.puedeSeguirDelMonto, isFalse);
      e.ajustarALaNegociacion();
      expect(e.metodo, isNull, reason: 'ya no hay remanente que usar: hay que elegir otra forma de pago');

      // Un cobro nuevo empieza con el último método de verdad, no con el remanente.
      e.metodo = metodoRemanente;
      e.nuevo();
      expect((e.metodo, e.divisa), ('divisa', 'zelle'));
      expect(e.remanente, isNull);
      e.dispose();
    });

    test('lo que va a revisar y guardar: el monto es la suma del reparto, sin tasa, cuenta, referencia, IVA ni fotos', () async {
      final pedidos = <http.Request>[];
      final e = await abiertoCon(facturas: facturasRem(), remanente: remanenteJson(), pedidos: pedidos);
      final carpeta = Directory.systemTemp.createTempSync('cobro_rem');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      // Una foto y una referencia de antes de cambiar de método: con remanente no viajan.
      expect(e.agregarFotos([File('${carpeta.path}/pago.jpg')..writeAsBytesSync([1, 2, 3])]), isNull);
      await e.elegirMetodo('transferencia', null);
      e
        ..banco = 'Banesco 0134'
        ..ref = '123456'
        ..monto = '4.000';
      e.marcar('ZZR-1001');
      e.marcar('ZZR-1002');
      await e.elegirMetodo(metodoRemanente, null);
      e.nota = 'Lo de la devolución';

      final c = e.campos();
      expect(c['metodo'], 'anticipo_cliente');
      expect(c['tipo_divisa'], '');
      expect(c['monto'], '16.5');
      expect(c['tasa'], '');
      expect(c['tasa_tipo'], '');
      expect(c['banco'], '');
      expect(c['ref'], '');
      expect(c['iva'], '0');
      expect(c['pago_con_descuento'], '0');
      expect(c['n_fotos'], '0');
      expect(c['fecha'], '2026-10-22', reason: 'hoy (el servidor la pone igual)');
      expect(c['nota'], 'Lo de la devolución');
      expect(c.containsKey('anticipo_exceso'), isFalse, reason: 'no sobra nada');
      expect(c.keys.where((k) => k.startsWith('billetes_')), isEmpty);
      expect(jsonDecode(c['reparto']!), [
        {'numero': 'ZZR-1001', 'monto': 10.0},
        {'numero': 'ZZR-1002', 'monto': 6.5},
      ]);

      expect(await e.enviar(), isNull);
      final envio = pedidos.lastWhere((r) => r.method == 'POST');
      final enviados = camposDelCuerpo(envio);
      expect(enviados['accion'], 'guardar');
      expect(enviados['metodo'], 'anticipo_cliente');
      expect(enviados['monto'], '16.5');
      expect(enviados['ref'], '');
      expect(enviados['banco'], '');
      expect(enviados['tasa'], '');
      expect(enviados['n_fotos'], '0');
      expect(enviados.containsKey('anticipo_exceso'), isFalse);
      expect(archivosDelCuerpo(envio), 0, reason: 'sin fotos[], aunque quedara una de antes');
      e.dispose();
    });

    test('los errores del remanente al guardar (422) quedan en su paso: «no tiene» y «ya va en otro» a 3, «cubre» a 6', () async {
      expect(pasoDelError, {'foto': 4, 'cliente': 1, 'monto': 3, 'fecha': 3, 'tasa': 3, 'datos': 5, 'facturas': 6, 'revisar': 7, 'general': 7});
      for (final (clave, texto) in [
        ('monto', 'Este cliente no tiene remanente.'),
        ('monto', 'El remanente de este cliente ya está en otro cobro sin procesar.'),
        ('facturas', 'El remanente cubre \$5,00 de la factura ZZR-1001: baja el monto.'),
      ]) {
        final e = await abiertoCon(
          facturas: facturasRem(),
          remanente: remanenteJson(),
          guardar: () => respuestaJson({'ok': false, 'errores': {clave: texto}, 'msg': texto}, 422),
        );
        e.marcar('ZZR-1001');
        await e.elegirMetodo(metodoRemanente, null);
        expect(await e.enviar(), texto);
        expect(e.enviado, isNull);
        expect(e.errores, {clave: texto}, reason: 'con su «Corregir» al paso ${pasoDelError[clave]}');
        e.dispose();
      }
    });
  });

  group('La pantalla del cobro desde el 11 nov 2026', () {
    testWidgets('primero el cliente; la foto va después de la factura y el método, y dice cuál es', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: CobroPantalla(api: Api(cliente: servidorCobro(facturas: facturasDeAntes())), local: AlmacenEnMemoria(), miId: 3)));
      await tester.pumpAndSettle();
      expect(find.text('¿Quién te pagó?'), findsOneWidget);
      expect(find.text('Paso 1 de 6'), findsOneWidget);
      expect(find.text('Toma la foto del pago'), findsNothing);

      await tester.tap(find.text('Inversiones y Repuestos El Tornillo de Oriente C.A.'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué factura paga?'), findsOneWidget, reason: 'elegir el cliente ya es avanzar');
      expect(find.byKey(const ValueKey('cobro_mis_cobros')), findsNothing, reason: '«Mis cobros» solo en la cabecera del paso 1');
      await marcarYSeguir(tester, ['0002']);

      await tester.tap(find.text('Transferencia o pago móvil'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '4.000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto del comprobante'), findsOneWidget, reason: 'la foto, después de la factura y el método');
      expect(find.text('Toma la foto del pago'), findsOneWidget);
      expect(find.text('La pantalla del pago que te enseñó el cliente, o la captura que te mandó por WhatsApp.'), findsOneWidget);
      expect(find.text('Efectivo en Bs'), findsNothing, reason: 'el atajo se quitó: el método se elige en su paso');
      expect(botonActivo(tester, 'Siguiente'), isFalse, reason: 'sin foto no se sigue');

      // En efectivo, la foto es la de los billetes.
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Efectivo en Bs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto de los billetes'), findsOneWidget);
      expect(find.text('Toma la foto de los billetes'), findsOneWidget);
      expect(find.text('Los billetes que recibiste, o el recibo que le diste al cliente.'), findsOneWidget);
    });

    testWidgets('un borrador del orden de antes abre en las facturas; su foto está en el paso 4 y arriba desde los datos', (tester) async {
      final carpeta = Directory.systemTemp.createTempSync('cobro_png');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      final png = File('${carpeta.path}/pago.png')..writeAsBytesSync(base64Decode(png1x1));
      // Lo que guardaba la 0.9.35, con la foto primero: las mismas claves, sin el paso.
      await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(facturas: facturasDeAntes())), borrador: {
        'metodo': 'transferencia',
        'divisa': null,
        'monto': '4.000',
        'tasa_tipo': 'bcv',
        'tasa': 40,
        'otra_fecha': false,
        'banco': 'Banesco 0134',
        'ref': '123456',
        'billetes': <String, int>{},
        'elegidas': ['0002'],
        'manual': <String, double>{},
        'sobrante': null,
        'pago_con_descuento': false,
        'nota': '',
        'con_iva': false,
        'iva': '',
        'fotos': [png.path],
      });
      expect(find.text('1 factura · \$100,00'), findsOneWidget, reason: 'lo elegido sigue elegido');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo pagó?'), findsOneWidget);
      expect(find.byKey(const ValueKey('cobro_foto_cabecera')), findsNothing, reason: 'antes de la foto no sale arriba');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto del comprobante'), findsOneWidget);
      expect(find.text('Toma la foto del pago'), findsNothing, reason: 'la foto del borrador sigue ahí');
      expect(find.textContaining('1 de 5'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué cuenta entró?'), findsOneWidget);
      expect(find.byKey(const ValueKey('cobro_foto_cabecera')), findsOneWidget, reason: 'la foto arriba, para copiar la referencia');
    });

    // Con remanente: así el envío no lleva fotos (la E/S de un archivo no termina dentro del reloj de una prueba de
    // pantalla), y de paso el siguiente cobro no arrastra el remanente.
    testWidgets('«Otro de este cliente» va directo a sus facturas, pedidas otra vez, sin nada elegido ni el remanente', (tester) async {
      final pedidos = <http.Request>[];
      final local = AlmacenEnMemoria();
      await local.guardar('ghm_cobro_metodo_3', 'divisa|zelle');
      await hastaLasFacturas(
        tester,
        api: Api(cliente: servidorCobro(pedidos: pedidos, facturas: facturasRem(), remanente: remanenteJson())),
        borrador: {'metodo': 'anticipo_cliente', 'elegidas': ['ZZR-1001']},
        local: local,
      );
      for (final t in ['¿Cómo pagó?', 'Así se reparte']) {
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();
        expect(find.text(t), findsOneWidget);
      }
      await tocar(tester, find.text('Revisar y enviar'));
      await tocar(tester, find.text('Enviar a cobranza'));
      expect(find.text('Cobro #501 enviado'), findsOneWidget);

      int pedidasDelCliente() => pedidos.where((r) => r.url.queryParameters['accion'] == 'cliente').length;
      final antes = pedidasDelCliente();
      await tester.tap(find.text('Otro de este cliente'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué factura paga?'), findsOneWidget);
      expect(pedidasDelCliente(), antes + 1, reason: 'lo de antes ya no dice lo que queda');
      expect(botonActivo(tester, 'Siguiente'), isFalse, reason: 'de cero: ninguna factura elegida');

      await marcarYSeguir(tester, ['ZZR-1001']);
      expect(botonRemanente(), findsOneWidget, reason: 'le queda remanente: el botón sigue');
      expect(find.byKey(const ValueKey('cobro_remanente_detalle')), findsNothing, reason: 'pero no viene elegido');
      expect(find.text('Cuánto pagó'), findsOneWidget, reason: 'empieza con el último método de verdad (Zelle)');

      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.text('¿Quién te pagó?'), findsOneWidget, reason: 'el cliente queda atrás');
      expect(find.text('Cliente elegido'), findsOneWidget);
    });
  });

  group('«Usar remanente» en la pantalla', () {
    testWidgets('sale de primero y a lo ancho; elegido, dice de dónde viene, salta al reparto y se envía sin fotos', (tester) async {
      final pedidos = <http.Request>[];
      await hastaLasFacturas(
        tester,
        api: Api(cliente: servidorCobro(pedidos: pedidos, facturas: facturasRem(), remanente: remanenteJson())),
        borrador: {'metodo': 'transferencia', 'monto': '4.000', 'banco': 'Banesco 0134', 'ref': '123456'},
      );
      await marcarYSeguir(tester, ['ZZR-1001', 'ZZR-1002']);

      expect(botonRemanente(), findsOneWidget);
      expect(find.descendant(of: botonRemanente(), matching: find.text('Usar remanente')), findsOneWidget);
      expect(find.descendant(of: botonRemanente(), matching: find.text('Saldo a favor del cliente')), findsOneWidget);
      expect(find.descendant(of: botonRemanente(), matching: find.text('\$16,50')), findsOneWidget);
      expect(tester.getTopLeft(botonRemanente()).dy, lessThan(tester.getTopLeft(find.text('Transferencia o pago móvil')).dy), reason: 'de primero');
      final zelle = find.ancestor(of: find.text('Zelle'), matching: find.byType(Material)).first;
      expect(tester.getSize(botonRemanente()).width, greaterThan(tester.getSize(zelle).width * 1.8), reason: 'a lo ancho');
      expect(find.textContaining('Se vendió'), findsOneWidget, reason: 'con otro método, el aviso de la negociación');

      await tester.tap(botonRemanente());
      await tester.pumpAndSettle();
      expect(find.textContaining('Se vendió'), findsNothing, reason: 'el remanente no mira la negociación');
      expect(find.text('Cuánto pagó'), findsNothing, reason: 'sin monto');
      expect(find.text('Tasa'), findsNothing);
      expect(find.text('Fecha del pago'), findsNothing, reason: 'sin fecha');
      final detalle = find.byKey(const ValueKey('cobro_remanente_detalle'));
      expect(find.descendant(of: detalle, matching: find.text('Remanente del cliente')), findsOneWidget);
      expect(find.descendant(of: detalle, matching: find.text('\$16,50')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('\$40,00'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Tiene \$65,00 a favor, pero \$48,50 ya van en otro cobro sin procesar.'), findsOneWidget);
      expect(find.text('De dónde viene'), findsOneWidget);
      expect(find.text('Devolución de la factura ZZR-0850 (nota ZZCN-0012)'), findsOneWidget);
      expect(find.text('09/11/2026'), findsOneWidget);
      expect(find.text('\$25,00'), findsOneWidget);
      expect(find.text('Sobró del cobro #14704 de la factura ZZR-0900'), findsOneWidget);
      expect(find.text('06/11/2026'), findsOneWidget);
      const verde = 'Se usan \$16,50 del remanente en 2 facturas. No lleva foto ni referencia: cobranza lo verifica y lo procesa como siempre.';
      const ambar = 'No alcanza para todo: quedan \$23,50 por pagar. Eso se registra después como otro cobro.';
      await tester.scrollUntilVisible(find.text(ambar), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(verde), findsOneWidget);
      expect(find.text(ambar), findsOneWidget);
      expect(botonActivo(tester, 'Siguiente'), isTrue);
      final pie = find.ancestor(of: find.text('Siguiente'), matching: find.byType(InkWell)).first;
      expect(find.descendant(of: pie, matching: find.text('\$16,50')), findsOneWidget, reason: 'en el botón, lo que se usa');

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Foto del comprobante'), findsNothing);
      expect(find.text('Así se reparte'), findsOneWidget, reason: 'de «Cómo pagó» directo al reparto: sin foto ni datos del pago');
      expect(find.byKey(const ValueKey('cobro_reparto_remanente')), findsOneWidget);
      expect(find.text('Del remanente \$16,50'), findsOneWidget);
      expect(find.text('El cliente tiene \$16,50 a favor'), findsOneWidget, reason: 'se usa todo: no le queda');
      expect(
        find.text('El remanente llena primero la primera factura que elegiste y lo que queda pasa a la siguiente. Puedes cambiar cuánto va a cada una.'),
        findsOneWidget,
      );
      expect(find.text('queda \$23,50'), findsOneWidget, reason: 'a la ZZR-1002 le llegan 6,50 de sus 30');
      expect(find.text('El pago incluye IVA', skipOffstage: false), findsNothing, reason: 'sin IVA: no entra dinero');
      expect(find.text('El cliente pagó con descuento: avisar a cobranza', skipOffstage: false), findsNothing);

      // Usar menos: «Cambiar monto» de la segunda.
      await tocar(tester, find.text('Cambiar monto').last);
      await tester.enterText(find.byType(TextField).last, '5');
      await tocar(tester, find.text('Listo'));
      expect(find.text('Del remanente \$15,00'), findsOneWidget);
      expect(find.text('El cliente tiene \$16,50 a favor · le quedan \$1,50'), findsOneWidget);

      await tocar(tester, find.text('Revisar y enviar'));
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('Remanente del cliente'), findsOneWidget, reason: '«Cómo pagó»');
      expect(find.text('Viene de'), findsOneWidget);
      expect(find.text('Devolución de la factura ZZR-0850 (nota ZZCN-0012)\nSobró del cobro #14704 de la factura ZZR-0900'), findsOneWidget);
      expect(find.text('No lleva: es saldo a favor'), findsOneWidget);
      expect(find.text('Fecha del pago'), findsNothing, reason: 'la pone el servidor: hoy');
      expect(find.text('Referencia'), findsNothing);
      final revisar = pedidos.lastWhere((r) => r.url.queryParameters['accion'] == 'revisar').url.queryParameters;
      expect(revisar['metodo'], 'anticipo_cliente');
      expect(revisar['monto'], '15');
      expect(revisar['n_fotos'], '0');
      expect(jsonDecode(revisar['reparto']!), [
        {'numero': 'ZZR-1001', 'monto': 10.0},
        {'numero': 'ZZR-1002', 'monto': 5.0},
      ]);

      await tocar(tester, find.text('Enviar a cobranza'));
      expect(find.text('Cobro #501 enviado'), findsOneWidget);
      final envio = pedidos.lastWhere((r) => r.method == 'POST');
      final enviados = camposDelCuerpo(envio);
      expect(enviados['metodo'], 'anticipo_cliente');
      expect(enviados['monto'], '15');
      expect(enviados['ref'], '', reason: 'la referencia de la transferencia de antes no viaja');
      expect(enviados['banco'], '');
      expect(enviados['n_fotos'], '0');
      expect(enviados.containsKey('anticipo_exceso'), isFalse);
      expect(archivosDelCuerpo(envio), 0, reason: 'la foto del borrador no viaja con remanente');
    });

    testWidgets('no sale sin saldo a favor ni con todo el saldo ya en otro cobro sin procesar', (tester) async {
      for (final rem in [null, remanenteJson(disponible: 0, pendiente: 65)]) {
        await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(facturas: facturasRem(), remanente: rem)));
        await marcarYSeguir(tester, ['ZZR-1001']);
        expect(botonRemanente(), findsNothing);
        expect(find.text('Usar remanente'), findsNothing);
        expect(find.text('Transferencia o pago móvil'), findsOneWidget, reason: 'los demás métodos, como siempre');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('si no cubre nada de las elegidas, sale en rojo y no deja seguir', (tester) async {
      await hastaLasFacturas(tester, api: Api(cliente: servidorCobro(facturas: facturasRem(), remanente: remanenteJson())));
      await marcarYSeguir(tester, ['ZZR-1003']);
      await tester.tap(botonRemanente());
      await tester.pumpAndSettle();
      const rojo = 'El remanente no cubre nada de las facturas elegidas. Elige otra forma de pago.';
      await tester.scrollUntilVisible(find.text(rojo), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(rojo), findsOneWidget);
      expect(find.textContaining('Se usan'), findsNothing);
      expect(botonActivo(tester, 'Siguiente'), isFalse);
    });

    testWidgets('al guardar, «ya va en otro cobro» lleva a «Cómo pagó» con el remanente pedido otra vez: el botón ya no está', (tester) async {
      var rem = remanenteJson();
      const yaVa = 'El remanente de este cliente ya está en otro cobro sin procesar.';
      await hastaLasFacturas(
        tester,
        api: Api(
          cliente: servidorCobro(
            facturas: facturasRem(),
            remanenteAhora: () => rem,
            guardar: () => respuestaJson({'ok': false, 'errores': {'monto': yaVa}, 'msg': yaVa}, 422),
          ),
        ),
        // Un borrador con remanente sigue con él.
        borrador: {'metodo': 'anticipo_cliente', 'elegidas': ['ZZR-1001']},
      );
      expect(find.text('1 factura · \$10,00'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cobro_remanente_detalle')), findsOneWidget, reason: 'el borrador sigue con el remanente');
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Revisar y enviar'));
      await tocar(tester, find.text('Enviar a cobranza'));
      expect(find.text('Corregir'), findsOneWidget, reason: 'el error del guardado, en la lista con su «Corregir»');
      expect(botonActivo(tester, 'Enviar a cobranza'), isFalse);

      rem = remanenteJson(disponible: 0, pendiente: 65);
      await tocar(tester, find.text('Corregir'));
      expect(find.text('¿Cómo pagó?'), findsOneWidget);
      expect(botonRemanente(), findsNothing, reason: 'se volvió a pedir el remanente: ya no hay disponible');
      expect(botonActivo(tester, 'Siguiente'), isFalse, reason: 'hay que elegir otra forma de pago');
    });

    testWidgets('al guardar, «el remanente cubre \$X de la factura» lleva al reparto, ya con lo que cubre', (tester) async {
      var rem = remanenteJson();
      const cubreMenos = 'El remanente cubre \$5,00 de la factura ZZR-1001: baja el monto.';
      await hastaLasFacturas(
        tester,
        api: Api(
          cliente: servidorCobro(
            facturas: facturasRem(),
            remanenteAhora: () => rem,
            guardar: () => respuestaJson({'ok': false, 'errores': {'facturas': cubreMenos}, 'msg': cubreMenos}, 422),
          ),
        ),
        borrador: {'metodo': 'anticipo_cliente', 'elegidas': ['ZZR-1001']},
      );
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Del remanente \$10,00'), findsOneWidget);
      await tocar(tester, find.text('Revisar y enviar'));
      await tocar(tester, find.text('Enviar a cobranza'));
      expect(find.text('Corregir'), findsOneWidget);

      rem = remanenteJson(cubre: {'ZZR-1001': 5});
      await tocar(tester, find.text('Corregir'));
      expect(find.text('Así se reparte'), findsOneWidget, reason: 'se baja el monto en el reparto');
      expect(find.text('Del remanente \$5,00'), findsOneWidget, reason: 'con lo que el remanente cubre de verdad');
    });
  });

  group('La ficha y «Mis cobros» de un cobro con remanente', () {
    final ficha = <String, dynamic>{
      'id': 14705,
      'existe': true,
      'clase': 'cobro',
      'estado': 'registrado',
      'estado_label': 'Registrado',
      'cliente': {'id': 9, 'nombre': 'Taller Luis'},
      'metodo': 'anticipo_cliente',
      'metodo_label': 'Saldo a favor del cliente',
      'monto_bs': null,
      'tasa': 0,
      'tasa_tipo': null,
      'total_usd': 16.5,
      'iva_usd': 0,
      'banco': '',
      'ref': '',
      'fecha_pago': '2026-11-11',
      'registrado_en': '2026-11-11 15:30:00',
      'facturas': [
        {'numero': 'ZZR-1001', 'monto': 10},
        {'numero': 'ZZR-1002', 'monto': 6.5},
      ],
      'reporto': {'id': 3, 'nombre': 'Ana Pérez'},
      'vendedor': 'Ana Pérez',
      'observacion': 'Pagado con remanente del cliente: Devolución de la factura ZZR-0850 (nota ZZCN-0012) (\$25,00).',
      'fotos': 0,
      'anticipo_exceso': false,
      'pago_con_descuento': false,
      'del_chat': true,
      'verificado': null,
      'procesado': null,
    };

    testWidgets('la ficha dice «Saldo a favor del cliente» y no tiene comprobante', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'cobros': {'14705': ficha}, 'puede_cxc2': false})));
      final f = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': 14705, 'snapshot': ficha});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3)))),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text('Saldo a favor del cliente'), findsOneWidget);
      expect(find.textContaining('pagó el 11/11'), findsOneWidget);
      expect(find.text('Comprobante'), findsNothing, reason: 'sin foto no hay botón del comprobante');
      expect(find.text('Comprobante PDF'), findsOneWidget, reason: 'el PDF del cobro sí, como todos');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«Mis cobros» lo rotula, y su detalle dice que no lleva comprobante', (tester) async {
      final e = CobroEstado(
        api: Api(
          cliente: servidorCobro(
            mios: [
              {'id': 14705, 'cliente': 'Taller Luis', 'fecha': '2026-11-11', 'total_usd': 16.5, 'metodo': 'anticipo_cliente', 'estado': 'registrado', 'factura': 'ZZR-1001', 'nota': '', 'registro': 'Ana Pérez'},
              {'id': 14700, 'cliente': 'Repuestos Oriente', 'fecha': '2026-11-10', 'total_usd': 80, 'metodo': 'transferencia', 'estado': 'verificado', 'factura': 'ZZR-0990', 'nota': '', 'registro': 'Ana Pérez'},
            ],
            detalle: {
              ...ficha,
              'pasos': [
                {'label': 'Registrado', 'hecho': true, 'actual': false, 'fecha': '2026-11-11 15:30:00', 'quien': 'Ana Pérez', 'nota': ''},
                {'label': 'Verificado', 'hecho': false, 'actual': true, 'fecha': null, 'quien': null, 'nota': ''},
                {'label': 'Procesado', 'hecho': false, 'actual': false, 'fecha': null, 'quien': null, 'nota': ''},
              ],
              'que_falta': 'Falta que la cobranza lo verifique.',
              'aprobado': null,
              'hilo': null,
            },
          ),
        ),
        local: AlmacenEnMemoria(),
        miId: 3,
      );
      await tester.pumpWidget(MaterialApp(home: MisCobrosPantalla(estado: e)));
      await tester.pumpAndSettle();
      expect(find.text('Saldo a favor del cliente'), findsOneWidget, reason: 'solo el cobro con remanente lleva el rótulo');

      await tester.tap(find.text('Taller Luis'));
      await tester.pumpAndSettle();
      expect(find.text('Cobro #14705'), findsOneWidget);
      expect(find.text('Saldo a favor del cliente'), findsOneWidget, reason: '«Cómo pagó»');
      await tester.scrollUntilVisible(find.text('No lleva: es saldo a favor'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('No lleva: es saldo a favor'), findsOneWidget);
      expect(find.text('Toca para verlo en grande', skipOffstage: false), findsNothing, reason: 'sin fotos');
      e.dispose();
    });
  });
}
