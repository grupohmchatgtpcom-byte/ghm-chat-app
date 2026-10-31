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

Map<String, dynamic> descuentosJson({bool editable = true, bool conGerentes = true}) => {
      'ok': true,
      'filas': {'vendedor': 'Contado BCV', 'credito': 'Crédito BCV', 'divisa_contado': 'Contado \$', 'divisa_credito': 'Crédito \$'},
      'tasa': {'bcv': 889.26, 'usdt': 1010.0, 'editable': editable, 've_calculado': true, 'puesto': {'valor': '.80', 'pct': '20 %'}},
      'vendedores': {'vendedor': 12.0, 'credito': 10.0, 'divisa_contado': 40.0, 'divisa_credito': 35.0},
      'gerentes': conGerentes ? {'vendedor': 12.0, 'credito': 10.0, 'divisa_contado': null, 'divisa_credito': null} : null,
      'observaciones': {
        'lista': ['DESCUENTO VOLTEX CONTADO BCV 5%'],
        'max': 100,
      },
      'ultimo': {'cuando': '2026-10-31T09:44:00-04:00', 'por': 'Henry'},
    };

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
