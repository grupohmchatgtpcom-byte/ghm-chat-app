import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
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

Map<String, dynamic> _detalle({Map<String, dynamic> fotos = const {}}) => {
      'success': true,
      'id': 77,
      'status': 'processed',
      'resumen': {'subtotal': 100, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 100, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': null},
      'lineas': [
        {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 50, 'subtotal': 100, 'apartado': true, 'ok': true, 'nota': ''},
      ],
      'historial': [],
      'fotos': fotos,
      'acciones': ['apartar'],
      'choferes': [],
      'entrega': {'guardada': 'Av. Bolívar'},
    };

/// Lo que dice el predespacho desde el 5 nov 2026 (`ProcesoFacturacionController::apartar`): la factura en `foto_factura`
/// y de 1 a 10 fotos de los productos en `fotos[]`.
void main() {
  late Directory carpeta;
  late List<http.Request> enviados;
  late Api api;

  setUp(() {
    carpeta = Directory.systemTemp.createTempSync('predespacho');
    final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    enviados = [];
    api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': 1, 'msg': 'Predespacho confirmado.'});
      }
      return respuestaJson(_detalle());
    }));
  });

  tearDown(() {
    camaraDePrueba = null;
    try {
      carpeta.deleteSync(recursive: true);
    } on FileSystemException {
      // En Windows el decodificador de imágenes puede soltar el archivo unos ms después.
    }
  });

  /// Con una ruta debajo: al terminar, el paso vuelve a ella.
  Future<void> abrir(WidgetTester tester, PasoPedido paso, {Api? con}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => PasoPedidoPantalla(api: con ?? api, paso: paso, pedidoId: 77, folio: 'PED-0077'))),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> tomar(WidgetTester tester, String clave) async {
    final boton = find.byKey(ValueKey('camara-$clave'));
    await tester.scrollUntilVisible(boton, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(boton);
    await tester.pumpAndSettle();
    await tester.tap(boton);
    await tester.pumpAndSettle();
  }

  bool activo(WidgetTester tester, String clave) => tester.widget<FilledButton>(find.byKey(ValueKey('camara-$clave'))).onPressed != null;

  testWidgets('pide primero la factura y luego los productos, y sin ellas no manda nada', (tester) async {
    await abrir(tester, PasoPedido.apartar);
    expect(find.text('🧾 Foto de la factura'), findsOneWidget);

    await tester.tap(find.text('✓ Confirmar'));
    await tester.pump();
    expect(find.text('Falta la foto de la factura: es obligatoria.'), findsOneWidget);

    await tomar(tester, 'factura');
    await tester.tap(find.text('✓ Confirmar'));
    await tester.pumpAndSettle(); // El aviso nuevo sale cuando termina de irse el anterior.
    expect(find.text('Falta la foto de los productos: mínimo 1.'), findsOneWidget);
    expect(enviados, isEmpty);
  });

  testWidgets('cada foto va en su campo: la factura aparte de las de los productos', (tester) async {
    await abrir(tester, PasoPedido.apartar);
    await tomar(tester, 'factura');
    await tomar(tester, 'productos');
    await tomar(tester, 'productos');

    await tester.tap(find.text('✓ Confirmar'));
    for (var i = 0; i < 100 && enviados.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }

    expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/apartar'));
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect('name="foto_factura"'.allMatches(cuerpo), hasLength(1), reason: 'es una sola');
    expect(cuerpo, contains('name="foto_factura"; filename="factura.jpg"'));
    expect('name="fotos[]"'.allMatches(cuerpo), hasLength(2));
    expect(cuerpo, contains('name="fotos[]"; filename="foto2.jpg"'));
    expect(cuerpo, contains('name="confirmar"'));
  });

  testWidgets('la factura admite de 1 a 3 fotos (en foto_factura[]) y los productos, hasta 20', (tester) async {
    await abrir(tester, PasoPedido.apartar);
    expect(find.text('obligatoria · de 1 a 3'), findsOneWidget);
    expect(find.text('obligatoria · de 1 a 20'), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      expect(activo(tester, 'factura'), isTrue, reason: 'la ${i + 1}.ª de factura cabe');
      await tomar(tester, 'factura');
    }
    expect(activo(tester, 'factura'), isFalse);
    expect(find.text('Ya tienes 3'), findsOneWidget);

    for (var i = 0; i < 20; i++) {
      expect(activo(tester, 'productos'), isTrue, reason: 'la ${i + 1}.ª de productos cabe');
      await tomar(tester, 'productos');
    }
    expect(activo(tester, 'productos'), isFalse);
    expect(find.text('Ya tienes 20'), findsOneWidget);

    await tester.tap(find.text('✓ Confirmar'));
    await tester.pump();
    for (var i = 0; i < 400 && enviados.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect('name="foto_factura[]"'.allMatches(cuerpo), hasLength(3));
    expect('name="fotos[]"'.allMatches(cuerpo), hasLength(20));
  });

  testWidgets('la entrega sigue igual: sin factura y hasta 4', (tester) async {
    await abrir(tester, PasoPedido.entregar);
    expect(find.text('🧾 Foto de la factura'), findsNothing);
    final zona = find.text('obligatoria · hasta 4');
    await tester.scrollUntilVisible(zona, 200, scrollable: find.byType(Scrollable).first);
    expect(zona, findsOneWidget);
  });

  for (final (paso, etiqueta) in [(PasoPedido.verificar, 'Así lo dejó el almacén'), (PasoPedido.ruta, 'Predespacho')]) {
    testWidgets('$paso enseña la factura junto a las fotos del predespacho', (tester) async {
      final conFotos = Api(cliente: MockClient((r) async => respuestaJson(_detalle(fotos: {
            'factura': ['/uploads/f.jpg'],
            'apartado': ['/uploads/a.jpg'],
          }))));
      await abrir(tester, paso, con: conFotos);
      final titulo = find.text(etiqueta);
      await tester.scrollUntilVisible(titulo, 200, scrollable: find.byType(Scrollable).first);
      expect(titulo, findsOneWidget);
      expect(find.text('Factura'), findsOneWidget);
    });
  }
}
