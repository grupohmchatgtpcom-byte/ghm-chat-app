import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/checkin_diario_estado.dart';
import 'package:chat_ghm/estado/descuentos_dia_estado.dart';
import 'package:chat_ghm/pantallas/checkin_diario.dart';
import 'package:chat_ghm/pantallas/descuentos_dia.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Descuentos del día» y el «Check-in diario» del vehículo, del ⊞ (app 0.9.14, 31 oct 2026), contra lo que arman
// `DescuentosDelChat::datos` y `CheckinDiario::vehiculos`/`preguntas` por las rutas del token
// (`HerramientasDiaAppTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> descuentosJson({bool editable = true, bool conGerentes = true, List<String> obs = const ['DESCUENTO VOLTEX CONTADO BCV 5%']}) => {
      'ok': true,
      'filas': {'vendedor': 'Contado BCV', 'credito': 'Crédito BCV', 'divisa_contado': 'Contado \$', 'divisa_credito': 'Crédito \$'},
      'tasa': {'bcv': 889.26, 'usdt': 1010.0, 'editable': editable, 've_calculado': true, 'puesto': {'valor': '.80', 'pct': '20 %'}},
      'vendedores': {'vendedor': 12.0, 'credito': 10.0, 'divisa_contado': 40.0, 'divisa_credito': 35.0},
      'gerentes': conGerentes ? {'vendedor': 12.0, 'credito': 10.0, 'divisa_contado': null, 'divisa_credito': null} : null,
      'observaciones': {
        'lista': obs,
        'max': 100,
      },
      'ultimo': {'cuando': '2026-10-31T09:44:00-04:00', 'por': 'Henry'},
    };

/// La herramienta con esas observaciones guardadas.
DescuentosDiaEstado estadoCon(List<String> obs, {List<http.Request>? pedidas}) => DescuentosDiaEstado(Api(cliente: MockClient((r) async {
      pedidas?.add(r);
      if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Descuentos del día guardados.'});
      return respuestaJson(descuentosJson(obs: obs));
    })));

Future<void> abrirDescuentos(WidgetTester tester, DescuentosDiaEstado e) async {
  telefono(tester);
  await tester.pumpWidget(MaterialApp(home: DescuentosDiaPantalla(estado: e)));
  await tester.pumpAndSettle();
}

/// Deja el título de las observaciones arriba: las tres tarjetas caben enteras debajo. Se llega bajando, porque lo que
/// queda por encima de la pantalla, aunque siga montado en la caché del sliver, `find.text` no lo ve.
Future<void> verObservaciones(WidgetTester tester) async {
  final titulo = find.text('Observaciones');
  await tester.scrollUntilVisible(titulo, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(titulo);
  await tester.pumpAndSettle();
}

Future<void> abrirObservaciones(WidgetTester tester, DescuentosDiaEstado e) async {
  await abrirDescuentos(tester, e);
  await verObservaciones(tester);
}

/// Lo que se lee en los cuadros de texto ya pintados, de arriba abajo.
List<String> obsEnPantalla(WidgetTester tester) {
  final cajas = find.byWidgetPredicate((w) => w is TextField && w.maxLength == 1000);
  final filas = [
    for (var i = 0; i < cajas.evaluate().length; i++) (y: tester.getTopLeft(cajas.at(i)).dy, texto: tester.widget<TextField>(cajas.at(i)).controller!.text),
  ]..sort((a, b) => a.y.compareTo(b.y));
  return filas.map((f) => f.texto).toList();
}

/// «Observación 1, 2…» de arriba abajo, una por tarjeta y ninguna de más.
void expectNumeradas(WidgetTester tester, int cuantas) {
  final alturas = [for (var i = 1; i <= cuantas; i++) tester.getTopLeft(find.text('Observación $i')).dy];
  expect(alturas, orderedEquals([...alturas]..sort()));
  expect(find.text('Observación ${cuantas + 1}'), findsNothing);
}

IconButton flechaObs(WidgetTester tester, String cual) => tester.widget<IconButton>(find.byKey(ValueKey('dd_obs_$cual')));

/// Mantener presionado y arrastrar, como un dedo: se queda quieto hasta que la tarjeta sube a la mano.
Future<void> arrastrar(WidgetTester tester, Finder desde, double dy) async {
  final dedo = await tester.startGesture(tester.getCenter(desde));
  await tester.pump(const Duration(milliseconds: 600));
  for (var i = 0; i < 10; i++) {
    await dedo.moveBy(Offset(0, dy / 10));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await dedo.up();
  await tester.pumpAndSettle();
}

Map<String, dynamic> checkinJson() => {
      'ok': true,
      'vehiculos': [
        {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD', 'detalle': 'Camioneta · Blanca', 'hoy': null},
        {'id': 4, 'nombre': 'Ford Ranger', 'placa': 'XY999', 'detalle': '', 'hoy': {'hora': '8:10 am', 'por': 'Juan Pérez', 'alertas': 0}},
      ],
      'preguntas': [
        {
          'id': 11,
          'texto': 'Nivel de aceite',
          'tipo': 'opciones',
          'opciones': [
            {'t': 'Bien', 'mal': false},
            {'t': 'Bajo', 'mal': true},
          ],
          'con_foto': false,
          'obligatoria': true,
        },
        {'id': 12, 'texto': 'Kilometraje', 'tipo': 'numero', 'opciones': [], 'con_foto': false, 'obligatoria': true},
      ],
      'conv': 80,
      'bytes': 5000000,
    };

void main() {
  test('las dos son nativas en el ⊞', () {
    expect(herramientasNativas, containsAll(['descuentos_dia', 'checkin_diario']));
  });

  group('Descuentos del día', () {
    test('lo de hoy como números; «+», «−» y vacío = sin descuento; lo cambiado y lo mal escrito', () {
      final e = DescuentosDiaEstado(Api())..leer(descuentosJson());
      expect(e.valor('v', 'vendedor'), '12');
      expect(e.valor('g', 'divisa_contado'), '', reason: 'null es «sin descuento»');
      expect(e.valor('t', 'bcv'), '889,26');
      expect(e.observaciones, ['DESCUENTO VOLTEX CONTADO BCV 5%']);

      e.paso('v', 'vendedor', 1);
      expect(e.valor('v', 'vendedor'), '13');
      expect(e.cambio('v', 'vendedor'), isTrue);
      e.paso('g', 'divisa_contado', -1);
      expect(e.valor('g', 'divisa_contado'), '', reason: '«−» sin nada se queda sin nada');
      e.poner('v', 'credito', '0');
      e.paso('v', 'credito', -1);
      expect(e.valor('v', 'credito'), '', reason: '«−» en 0 quita el descuento');

      e.poner('v', 'divisa_credito', '150');
      expect(e.errorDe('v', 'divisa_credito'), 'De 0 a 100.');
      expect(e.revisar(), 'v:divisa_credito', reason: 'no pasa a Revisar con un valor malo');
      e.poner('v', 'divisa_credito', '35,5');
      e.poner('t', 'bcv', '0');
      expect(e.revisar(), 't:bcv');
      e.poner('t', 'bcv', '1200');
      expect(e.revisar(), isNull);
      expect(e.fase, 'revisar');
      expect(e.avisosTasa.single, contains('más de 20 %'));
      final que = e.cambios.map((c) => c.que).toList();
      expect(que, containsAll(['Tasa BCV', 'Contado BCV · Vendedores', 'Crédito BCV · Vendedores', 'Crédito \$ · Vendedores']));

      final b = e.cuerpo();
      expect(b['vendedores'], {'vendedor': '13', 'credito': '', 'divisa_contado': '40', 'divisa_credito': '35.5'});
      expect(b['tasa'], {'bcv': '1200.0', 'usdt': '1010.0'});
      expect(b['observaciones'], ['DESCUENTO VOLTEX CONTADO BCV 5%']);
    });

    test('sin poder editar la tasa no la manda; sin gerentes, gerentes es null', () {
      final e = DescuentosDiaEstado(Api())..leer(descuentosJson(editable: false, conGerentes: false));
      final b = e.cuerpo();
      expect(b.containsKey('tasa'), isFalse);
      expect(b['gerentes'], isNull);
    });

    testWidgets('editar, revisar y «Enviar el aviso de hoy» sin cambios: el POST es el del modal', (tester) async {
      telefono(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Descuentos del día guardados.'});
        return respuestaJson(descuentosJson());
      }));
      await tester.pumpWidget(MaterialApp(home: DescuentosDiaPantalla(estado: DescuentosDiaEstado(api))));
      await tester.pumpAndSettle();
      expect(find.text('Tasa del día'), findsOneWidget);
      expect(find.text('Contado BCV'), findsOneWidget);
      expect(find.text('Puesto hoy'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Aplica para pronto pago.'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Aplica para pronto pago.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dd_siguiente')));
      await tester.pumpAndSettle();
      expect(find.text('Así queda hoy'), findsOneWidget);
      expect(find.text('Enviar el aviso de hoy'), findsOneWidget, reason: 'sin cambios, igual sale el aviso');

      await tester.tap(find.byKey(const ValueKey('dd_siguiente')));
      await tester.pumpAndSettle();
      final post = pedidas.singleWhere((r) => r.method == 'POST');
      expect(post.url.path, endsWith('/api/chat/v1/descuentos-dia'));
      expect((jsonDecode(post.body) as Map)['vendedores'], {'vendedor': '12', 'credito': '10', 'divisa_contado': '40', 'divisa_credito': '35'});
      expect(find.text('Descuentos del día guardados'), findsOneWidget);
    });
  });

  // El orden no es un campo: es el de la lista que se guarda y el del aviso. Lo mismo que la web (`chat/descuentos_dia`).
  group('Ordenar las observaciones', () {
    const tres = ['Primera', 'Segunda', 'Tercera'];

    test('mover cambia lo que se guarda; de vuelta en su sitio no hay nada que guardar', () {
      final e = DescuentosDiaEstado(Api())..leer(descuentosJson(obs: tres));

      e.moverObservacion(2, 0);
      expect(e.observaciones, ['Tercera', 'Primera', 'Segunda']);
      expect(e.obsCambiaron, isTrue, reason: 'solo cambió el orden, y eso también es un cambio');
      final cambio = e.cambios.single;
      expect((cambio.que, cambio.antes, cambio.ahora), ('Observaciones', '', 'Nuevo orden'), reason: 'contarlas diría «3 → 3»');
      expect(e.cuerpo()['observaciones'], ['Tercera', 'Primera', 'Segunda']);

      e.moverObservacion(0, 2);
      expect(e.observaciones, tres);
      expect(e.obsCambiaron, isFalse);
      expect(e.cambios, isEmpty);

      e.moverObservacion(0, 3);
      e.moverObservacion(-1, 0);
      e.moverObservacion(1, 1);
      expect(e.observaciones, tres, reason: 'fuera de la lista no se mueve nada');

      e.agregarObservacion();
      e.moverObservacion(3, 0);
      expect(e.obsCambiaron, isFalse, reason: 'una vacía no sale en el aviso: moverla no cambia nada');

      e.observaciones[0] = 'Cuarta';
      expect((e.cambios.single.antes, e.cambios.single.ahora), ('3', '4'), reason: 'con una nueva sí se cuentan');
    });

    testWidgets('las flechas mueven, se apagan en los extremos y renumeran', (tester) async {
      await abrirObservaciones(tester, estadoCon(tres));
      expect(flechaObs(tester, 'sube_0').onPressed, isNull);
      expect(flechaObs(tester, 'baja_0').onPressed, isNotNull);
      expect(flechaObs(tester, 'sube_2').onPressed, isNotNull);
      expect(flechaObs(tester, 'baja_2').onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('dd_obs_sube_1')));
      await tester.pumpAndSettle();
      expect(obsEnPantalla(tester), ['Segunda', 'Primera', 'Tercera']);
      expectNumeradas(tester, 3);

      await tester.tap(find.byKey(const ValueKey('dd_obs_baja_1')));
      await tester.pumpAndSettle();
      expect(obsEnPantalla(tester), ['Segunda', 'Tercera', 'Primera']);
      expect(flechaObs(tester, 'sube_0').onPressed, isNull, reason: 'el extremo es el lugar, no la tarjeta');
      expect(flechaObs(tester, 'baja_2').onPressed, isNull);
    });

    testWidgets('con una sola no hay a dónde moverla', (tester) async {
      await abrirObservaciones(tester, estadoCon(const ['Sola']));
      expect(flechaObs(tester, 'sube_0').onPressed, isNull);
      expect(flechaObs(tester, 'baja_0').onPressed, isNull);
    });

    testWidgets('lo escrito viaja con su tarjeta, y lo que se teclea luego va a su lugar nuevo', (tester) async {
      final e = estadoCon(tres);
      await abrirObservaciones(tester, e);
      final cuadro = find.byKey(const ValueKey('dd_obs_1'));
      await tester.enterText(cuadro, 'Escrita a mano');
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('dd_obs_sube_1')));
      await tester.pumpAndSettle();
      expect(obsEnPantalla(tester), ['Escrita a mano', 'Primera', 'Tercera']);
      expect(e.observaciones, ['Escrita a mano', 'Primera', 'Tercera']);
      expect(tester.widget<EditableText>(find.descendant(of: cuadro, matching: find.byType(EditableText))).focusNode.hasFocus, isTrue,
          reason: 'es el mismo cuadro: quien escribe no pierde el teclado');

      await tester.enterText(cuadro, 'Corregida');
      await tester.pump();
      expect(e.observaciones, ['Corregida', 'Primera', 'Tercera']);
    });

    testWidgets('«Quitar» se lleva la de ese lugar, ya movida o no', (tester) async {
      final e = estadoCon(tres);
      await abrirObservaciones(tester, e);
      await tester.tap(find.byKey(const ValueKey('dd_obs_baja_0')));
      await tester.pumpAndSettle();
      expect(obsEnPantalla(tester), ['Segunda', 'Primera', 'Tercera']);

      await tester.tap(find.text('Quitar').at(1));
      await tester.pumpAndSettle();
      expect(obsEnPantalla(tester), ['Segunda', 'Tercera']);
      expect(e.observaciones, ['Segunda', 'Tercera']);
      expectNumeradas(tester, 2);
    });

    testWidgets('mantener presionado el título y arrastrar mueve la tarjeta con su texto', (tester) async {
      final e = estadoCon(tres);
      await abrirObservaciones(tester, e);

      await arrastrar(tester, find.text('Observación 3'), -420);
      expect(obsEnPantalla(tester), ['Tercera', 'Primera', 'Segunda']);
      expect(e.observaciones, ['Tercera', 'Primera', 'Segunda']);
      expectNumeradas(tester, 3);

      await arrastrar(tester, find.text('Observación 1'), 420);
      expect(obsEnPantalla(tester), ['Primera', 'Segunda', 'Tercera']);
      expect(e.observaciones, tres);
      expectNumeradas(tester, 3);
    });

    testWidgets('el cuadro de texto queda libre: mantener presionado ahí no arrastra', (tester) async {
      final e = estadoCon(tres);
      await abrirObservaciones(tester, e);
      await arrastrar(tester, find.byKey(const ValueKey('dd_obs_0')), 300);
      expect(e.observaciones, tres);
      expect(obsEnPantalla(tester), tres);
    });

    testWidgets('mover el dedo enseguida sobre el título es desplazar la pantalla, no arrastrar', (tester) async {
      final e = estadoCon(tres);
      await abrirObservaciones(tester, e);
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      final antes = scroll.pixels;

      await tester.drag(find.text('Observación 2'), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(scroll.pixels, lessThan(antes));
      expect(e.observaciones, tres);
    });

    testWidgets('arrastrada hasta el borde, la pantalla avanza sola y la lista sigue a la par', (tester) async {
      final lista = [for (var i = 1; i <= 12; i++) 'Nota $i'];
      final e = estadoCon(lista);
      await abrirDescuentos(tester, e);
      await tester.scrollUntilVisible(find.text('Observación 1'), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      final pantalla = find.byType(Scrollable).first;
      final scroll = tester.state<ScrollableState>(pantalla).position;
      final antes = scroll.pixels;

      final dedo = await tester.startGesture(tester.getCenter(find.text('Observación 1')));
      await tester.pump(const Duration(milliseconds: 600));
      await dedo.moveTo(tester.getBottomLeft(pantalla) + const Offset(120, -4));
      await tester.pump();
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(scroll.pixels, greaterThan(antes + 300), reason: 'el dedo está quieto en el borde: la pantalla se mueve sola');

      await dedo.up();
      await tester.pumpAndSettle();
      expect(e.observaciones.indexOf('Nota 1'), greaterThan(2), reason: 'llegó adonde no se veía al agarrarla');
      expect([...e.observaciones]..sort(), [...lista]..sort(), reason: 'ninguna se perdió por el camino');

      final vistas = obsEnPantalla(tester);
      final desde = e.observaciones.indexOf(vistas.first);
      expect(e.observaciones.sublist(desde, desde + vistas.length), vistas, reason: 'cada tarjeta sigue con su texto');
    });

    testWidgets('si solo cambia el orden, «Revisar» lo enseña y se envía en el orden nuevo', (tester) async {
      final pedidas = <http.Request>[];
      await abrirObservaciones(tester, estadoCon(tres, pedidas: pedidas));
      await tester.tap(find.byKey(const ValueKey('dd_obs_sube_2')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('dd_siguiente')));
      await tester.pumpAndSettle();
      expect(find.text('Lo que cambia'), findsOneWidget);
      expect(find.text('Nuevo orden'), findsOneWidget);
      expect(find.text('2. Tercera'), findsOneWidget, reason: 'la lista como va a salir');
      expect(find.text('Guardar y enviar'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('dd_siguiente')));
      await tester.pumpAndSettle();
      final post = pedidas.singleWhere((r) => r.method == 'POST');
      expect((jsonDecode(post.body) as Map)['observaciones'], ['Primera', 'Tercera', 'Segunda']);
      expect(find.text('Descuentos del día guardados'), findsOneWidget);

      await tester.tap(find.text('Seguir editando'));
      await tester.pumpAndSettle();
      await verObservaciones(tester);
      expect(obsEnPantalla(tester), ['Primera', 'Tercera', 'Segunda']);

      await tester.tap(find.byKey(const ValueKey('dd_siguiente')));
      await tester.pumpAndSettle();
      expect(find.text('Enviar el aviso de hoy'), findsOneWidget, reason: 'lo guardado pasa a ser lo de antes');
    });
  });

  group('Check-in diario', () {
    test('el carro, una pregunta por paso, lo que falta y el envío con sus campos y fotos', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true, 'msg': 'Check-in guardado.', 'id': 31, 'alertas': 1});
      }));
      final carpeta = Directory.systemTemp.createTempSync('checkin_diario');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      final e = CheckinDiarioEstado(api, conv: 80)..leer(checkinJson());
      e.preguntas = [
        ...e.preguntas,
        PreguntaCheckin.fromJson({'id': 13, 'texto': 'Tablero', 'tipo': 'solo_foto', 'opciones': [], 'con_foto': true, 'obligatoria': true}),
      ];
      e.elegirVehiculo(e.vehiculos.first);
      expect(e.paso, 1);
      expect(e.siguiente(), 'Elige una opción.');
      e.responder(e.pregunta!, 'Bajo');
      expect(e.esMala(e.preguntas.first), isTrue);
      expect(e.siguiente(), isNull);
      e.responder(e.pregunta!, 'doce');
      expect(e.siguiente(), 'Es un número.');
      e.responder(e.pregunta!, '120450');
      expect(e.siguiente(), isNull);
      expect(e.siguiente(), 'Falta la foto.', reason: 'la del tablero es obligatoria');
      e.ponerFoto(e.pregunta!, File('${carpeta.path}/t.jpg')..writeAsBytesSync([1, 2, 3]));
      expect(e.siguiente(), isNull);
      expect(e.paso, e.pasoRevisar);
      expect(e.alertas, 1);
      e.observacion = ' La llanta se ve baja ';

      expect(await e.enviar(), isNull);
      final envio = pedidas.single;
      expect(envio.url.path, endsWith('/api/chat/v1/checkin-diario'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('name="fotos[13]"; filename="p13.jpg"'));
      expect(cuerpo, contains('name="vehiculo_id"\r\n\r\n3'));
      expect(cuerpo, contains('name="conv"\r\n\r\n80'));
      expect(cuerpo, contains('{"11":"Bajo","12":"120450"}'));
      expect(cuerpo, contains('La llanta se ve baja'));
      expect(e.enviado?['id'], 31);
    });

    test('si el servidor dice qué pregunta falta, se reabre esa', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Falta la foto de «Kilometraje».', 'pregunta': 12}, 422)));
      final e = CheckinDiarioEstado(api)..leer(checkinJson());
      e.elegirVehiculo(e.vehiculos.first);
      e.responder(e.preguntas[0], 'Bien');
      e.responder(e.preguntas[1], '10');
      e.irA(e.pasoRevisar);
      expect(await e.enviar(), 'Falta la foto de «Kilometraje».');
      expect(e.paso, 2);
    });

    testWidgets('elegir el carro (con «Hecho hoy»), elegir una opción avanza sola y revisar', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(checkinJson())));
      await tester.pumpWidget(MaterialApp(home: CheckinDiarioPantalla(estado: CheckinDiarioEstado(api, conv: 80))));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué vehículo revisas?'), findsOneWidget);
      expect(find.text('✅ Hecho hoy · 8:10 am · Juan Pérez'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cd_vehiculo_3')));
      await tester.pumpAndSettle();
      expect(find.text('Nivel de aceite'), findsOneWidget);
      expect(find.text('Pregunta 1 de 2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cd_opcion_Bajo')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Kilometraje'), findsOneWidget, reason: 'sin foto, elegir avanza sola');

      await tester.enterText(find.byKey(const ValueKey('cd_respuesta_12')), '120450');
      await tester.tap(find.byKey(const ValueKey('cd_seguir')));
      await tester.pumpAndSettle();
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('⚠️ Hay 1 cosa por revisar'), findsOneWidget);
      expect(find.text('⚠️ Bajo'), findsOneWidget);
      expect(find.text('Enviar el check-in'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cd_fila_0')));
      await tester.pumpAndSettle();
      expect(find.text('Pregunta 1 de 2'), findsOneWidget, reason: 'tocar una fila vuelve a esa pregunta');
    });
  });
}
