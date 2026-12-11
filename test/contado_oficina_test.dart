import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/rastreo_ruta.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

/// Una foto PNG de 1×1, de verdad (la pantalla la pinta).
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

Map<String, dynamic> _detalle({required String status, required bool oficina}) => {
      'success': true,
      'id': 77,
      'status': status,
      'oficina': oficina,
      'resumen': {'subtotal': 100, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 100, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': null},
      'lineas': [
        {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 50, 'subtotal': 100, 'ok': true},
      ],
      'historial': [],
      'fotos': {},
      'acciones': ['verificar'],
      'choferes': [],
      'entrega': {'guardada': 'Av. Bolívar'},
    };

/// Contado oficina (6 nov 2026): no lleva ruta, y aprobar la verificación lo deja entregado con su foto
/// (`ProcesoFacturacionController::verificarOficina`).
void main() {
  late Directory carpeta;
  late List<http.Request> enviados;

  setUp(() {
    carpeta = Directory.systemTemp.createTempSync('oficina');
    final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    enviados = [];
  });

  tearDown(() {
    camaraDePrueba = null;
    carpeta.deleteSync(recursive: true);
  });

  Future<void> abrir(WidgetTester tester, PasoPedido paso, {required String status, required bool oficina, VoidCallback? alAprobarSalida}) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': 1, 'msg': 'Estado cambiado a: Entregado'});
      }
      return respuestaJson(_detalle(status: status, oficina: oficina));
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(
            builder: (_) => PasoPedidoPantalla(api: api, paso: paso, pedidoId: 77, folio: 'FAC-77', alAprobarSalida: alAprobarSalida),
          )),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tomarFoto(WidgetTester tester, [String clave = 'entrega']) async {
    final boton = find.byKey(ValueKey('camara-$clave'));
    await tester.scrollUntilVisible(boton, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(boton);
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  Future<void> esperarEnvio(WidgetTester tester) async {
    for (var i = 0; i < 100 && enviados.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
  }

  testWidgets('verificar un Contado oficina pide la foto y lo deja entregado, sin ruta', (tester) async {
    var armarRuta = false;
    await abrir(tester, PasoPedido.verificar, status: 'apartado', oficina: true, alAprobarSalida: () => armarRuta = true);
    expect(find.text('✓ Aprobar salida'), findsNothing);
    expect(find.text('📷 Fotos de los productos'), findsOneWidget);
    expect(find.text('obligatoria · de 1 a 20'), findsOneWidget);

    await tester.tap(find.text('✓ Aprobar y entregar'));
    await tester.pump();
    expect(find.text('Falta la foto de la entrega: es obligatoria.'), findsOneWidget);
    expect(enviados, isEmpty);

    await tomarFoto(tester);
    await tester.tap(find.text('✓ Aprobar y entregar'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/verificar-oficina'));
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('name="lineas"'));
    expect('name="fotos[]"'.allMatches(cuerpo), hasLength(1));
    await tester.pumpAndSettle();
    expect(armarRuta, isFalse, reason: 'no hay ruta que armar');
  });

  testWidgets('un pedido normal se verifica como siempre y sigue a armar la ruta', (tester) async {
    var armarRuta = false;
    await abrir(tester, PasoPedido.verificar, status: 'apartado', oficina: false, alAprobarSalida: () => armarRuta = true);
    expect(find.byKey(const ValueKey('camara-entrega')), findsNothing);

    await tester.tap(find.text('✓ Aprobar salida'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/sales-order/77/verificar'));
    await tester.pumpAndSettle();
    expect(armarRuta, isTrue);
  });

  testWidgets('el que ya estaba verificado se entrega por su puerta', (tester) async {
    await abrir(tester, PasoPedido.entregar, status: 'verificado', oficina: true);
    expect(find.text('🏢 El cliente lo retira en la oficina'), findsOneWidget);

    await tomarFoto(tester);
    await tester.tap(find.text('🏢 Entregar a cliente por oficina'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/entregar-oficina'));
  });

  /// 7 nov 2026 (`RetiroEnOficina::APP_PREDESPACHO`): ya facturado, lo de oficina no va a Verificación; el almacén lo
  /// entrega en Predespacho con la foto de la entrega y la de la factura firmada, y pasa a Entregadas.
  testWidgets('lo de oficina ya facturado se entrega en Predespacho con la factura firmada', (tester) async {
    await abrir(tester, PasoPedido.entregar, status: 'processed', oficina: true);
    expect(find.text('🏢 El cliente lo retira en la oficina: se entrega aquí, sin Verificación ni ruta'), findsOneWidget);
    expect(find.text('obligatoria · de 1 a 3'), findsOneWidget, reason: 'hasta 3 fotos de factura firmada');
    expect(find.text('obligatoria · de 1 a 20'), findsOneWidget, reason: 'hasta 20 fotos de productos en oficina');
    expect(find.text('📷 Fotos de los productos'), findsOneWidget);

    await tomarFoto(tester);
    await tester.tap(find.text('🏢 Entregar al cliente'));
    await tester.pump();
    expect(find.text('Falta la foto de la factura firmada por el cliente: es obligatoria.'), findsOneWidget);
    expect(enviados, isEmpty);

    await tomarFoto(tester, 'firmada');
    await tester.tap(find.text('🏢 Entregar al cliente'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/entregar-oficina'));
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect('name="foto_firmada"'.allMatches(cuerpo), hasLength(1));
    expect('name="fotos[]"'.allMatches(cuerpo), hasLength(1));
  });

  testWidgets('retiro por oficina envía múltiples fotos de factura (foto_firmada[]) y productos (fotos[])', (tester) async {
    await abrir(tester, PasoPedido.entregar, status: 'processed', oficina: true);

    await tomarFoto(tester, 'firmada');
    await tomarFoto(tester, 'firmada');
    await tomarFoto(tester, 'entrega');
    await tomarFoto(tester, 'entrega');
    await tester.tap(find.text('🏢 Entregar al cliente'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/entregar-oficina'));
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect('name="foto_firmada[]"'.allMatches(cuerpo), hasLength(2));
    expect('name="fotos[]"'.allMatches(cuerpo), hasLength(2));
  });

  testWidgets('uno que ya iba en una ruta sigue con ella aunque sea de oficina', (tester) async {
    await abrir(tester, PasoPedido.entregar, status: 'ruta', oficina: true);

    await tomarFoto(tester);
    await tester.tap(find.text('✓ Marcar entregado'));
    await esperarEnvio(tester);

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/entregar'));
  });

  group('el GPS sin el servicio de Android', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('no pide nada y una ruta terminada no revienta', () async {
      final p = await RastreoDeRuta.instancia.permisos();
      expect(p.siempre && p.bateria, isTrue);
      await RastreoDeRuta.instancia.pararSiEs(1);
    });
  });
}
