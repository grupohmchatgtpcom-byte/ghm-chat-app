import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// El borrador de los formularios (29 oct 2026): lo escrito a medias se guarda y se ofrece seguir con él.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('borradores_');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    Borrador.carpetaDePrueba = null;
    tmp.deleteSync(recursive: true);
  });

  test('guarda y lee lo escrito; uno caducado o roto se descarta solo', () async {
    final local = AlmacenEnMemoria();
    final b = Borrador(local, clave: 'u3_borrador_visita');
    expect(await b.leer(), isNull);
    await b.guardar({'nota': 'Llevó 3 cajas', 'cliente': 77});
    expect(await b.leer(), {'nota': 'Llevó 3 cajas', 'cliente': 77});

    await local.guardar('u3_borrador_visita', jsonEncode({'nota': 'vieja', '_guardado': DateTime.now().subtract(const Duration(hours: 13)).toIso8601String()}));
    expect(await b.leer(), isNull, reason: 'más de 12 h: caducado');
    expect(await local.leer('u3_borrador_visita'), '', reason: 'y se borra');

    await local.guardar('u3_borrador_visita', '{roto');
    expect(await b.leer(), isNull);
  });

  test('las fotos se copian a su carpeta, y al descartar se borran con lo guardado', () async {
    final local = AlmacenEnMemoria();
    final b = Borrador(local, clave: 'u3_borrador_visita');
    final camara = File('${tmp.path}/IMG_001.jpg')..writeAsBytesSync([1, 2, 3]);
    final copia = await b.copiar(camara.path);
    expect(copia, startsWith((await b.carpeta()).path), reason: 'fuera de la caché que Android vacía');
    expect(File(copia).readAsBytesSync(), [1, 2, 3]);
    expect(await b.copiar(copia), copia, reason: 'una que ya es copia no se vuelve a copiar');
    camara.deleteSync();
    expect(Borrador.queExisten([copia, camara.path, '']), [copia]);

    await b.guardar({'fotos': [copia]});
    await b.descartar();
    expect(await b.leer(), isNull);
    expect(File(copia).existsSync(), isFalse);
  });

  test('los cambios seguidos se juntan en un solo guardado', () async {
    final local = AlmacenEnMemoria();
    final b = Borrador(local, clave: 'u3_borrador_pedido');
    for (var i = 1; i <= 5; i++) {
      b.guardarPronto(() => {'cantidad': i});
    }
    expect(await local.leer('u3_borrador_pedido'), isNull, reason: 'todavía no');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(await b.leer(), {'cantidad': 5}, reason: 'el último');

    b.cerrar();
    b.guardarPronto(() => {'cantidad': 9});
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(await b.leer(), {'cantidad': 5}, reason: 'cerrado (ya enviado): no se guarda nada más');
  });

  test('las escrituras van en orden: el descarte de un envío llega después de un guardado lento, y gana', () async {
    final lento = _AlmacenLento();
    final b = Borrador(lento, clave: 'u3_borrador_pedido');
    final guardado = b.guardar({'cantidad': 5});
    final descartado = b.descartar();
    await Future.wait([guardado, descartado]);
    expect(lento.escrituras, hasLength(2));
    expect(lento.escrituras.first, contains('"cantidad":5'));
    expect(lento.escrituras.last, '', reason: 'sin orden, el guardado lento llegaría al final y lo enviado volvería a ofrecerse');
    expect(await b.leer(), isNull);

    // Dos guardados seguidos: el último manda.
    final c = Borrador(_AlmacenLento(), clave: 'u3_borrador_cotizacion');
    await Future.wait([c.guardar({'n': 1}), c.guardar({'n': 2})]);
    expect(await c.leer(), {'n': 2});
  });

  testWidgets('la pregunta de siempre: seguir o empezar otro', (tester) async {
    bool? respuesta;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () async => respuesta = await preguntarSiSeguirBorrador(context, titulo: 'una visita'), child: const Text('abrir')),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Tienes una visita a medias'), findsOneWidget);
    expect(find.text('Lo dejaste sin enviar. ¿Lo sigues o empiezas otro?'), findsOneWidget);
    await tester.tap(find.text('Seguir'));
    await tester.pumpAndSettle();
    expect(respuesta, isTrue);

    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Empezar otro'));
    await tester.pumpAndSettle();
    expect(respuesta, isFalse);

    // El «atrás» del teléfono no borra el borrador: cuenta como seguir.
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Tienes una visita a medias'), findsOneWidget);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Tienes una visita a medias'), findsNothing);
    expect(respuesta, isTrue, reason: 'cerrar con «atrás» no es «Empezar otro»');
  });
}

/// Un disco que tarda en la PRIMERA escritura: sin orden, la segunda llegaría antes.
class _AlmacenLento implements AlmacenLocal {
  final datos = <String, String>{};
  final escrituras = <String>[];
  int _n = 0;

  @override
  Future<String?> leer(String clave) async => datos[clave];

  @override
  Future<void> guardar(String clave, String valor) async {
    if (_n++ == 0) await Future<void>.delayed(const Duration(milliseconds: 60));
    datos[clave] = valor;
    escrituras.add(valor);
  }

  @override
  Future<void> borrarTodo() async => datos.clear();
}
