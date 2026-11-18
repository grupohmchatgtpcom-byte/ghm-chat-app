import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/checkin_diario_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/checkin_diario.dart';
import 'package:chat_ghm/pantallas/checkin_panel.dart';
import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/averias_del_chequeo.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'apoyo.dart';

// Las averías del chequeo diario en la app (0.9.43, 18 nov 2026), contra lo que manda y recibe el servidor
// (`HerramientasDiaAppController::checkinInicio`, `CheckinDiarioController::guardar` → `CheckinDiario::registrar` y
// `Averia::revisar`, la ficha de `CheckinDiario::publicar` y el detalle de `CheckinDiario::detalle`; en el servidor,
// `AveriaVehiculoTest` y `VehiculosControlAppTest`).

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

const _urgencias = [
  {'clave': 'leve', 'nombre': 'Puede esperar'},
  {'clave': 'urgente', 'nombre': 'Urgente'},
  {'clave': 'parado', 'nombre': 'El carro no debe salir'},
];

/// El inicio de la herramienta. Con [averias], las cinco claves nuevas al final, como el servidor del 18 nov 2026.
Map<String, dynamic> inicio({bool averias = true, int maxArchivos = 20}) => {
      'ok': true,
      'vehiculos': [
        {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD', 'detalle': 'Camioneta · Blanca', 'hoy': null},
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
          'con_foto': true,
          'obligatoria': true,
        },
        {
          'id': 12,
          'texto': 'Liga de freno',
          'tipo': 'opciones',
          'opciones': [
            {'t': 'Bien', 'mal': false},
            {'t': 'Baja', 'mal': true},
          ],
          'con_foto': false,
          'obligatoria': true,
        },
      ],
      'conv': 80,
      'bytes': 5000000,
      'motivos': ['Taller'],
      'hoy': '2026-11-18',
      if (averias) ...{
        'averias': true,
        'urgencias': _urgencias,
        'max_averias': 3,
        'max_fotos_averia': 4,
        'max_archivos': maxArchivos,
      },
    };

void telefono(WidgetTester tester, {double alto = 2340}) {
  tester.view.physicalSize = Size(1080, alto);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Un campo de texto del envío. El de las averías lleva tildes y por eso su propia cabecera (`content-type`).
String? campoTexto(http.Request r, String nombre) =>
    RegExp('name="${RegExp.escape(nombre)}"\\r\\n(?:[^\\r\\n]+\\r\\n)*\\r\\n([^\\r]*)').firstMatch(utf8.decode(r.bodyBytes, allowMalformed: true))?.group(1);

/// Los archivos del envío, en orden: (campo, nombre del archivo).
List<(String, String)> archivosDe(http.Request r) =>
    [for (final m in RegExp(r'name="([^"]+)"; filename="([^"]+)"').allMatches(latin1.decode(r.bodyBytes))) (m[1]!, m[2]!)];

/// Deja correr el disco (el tamaño de una foto, el envío) hasta que pase algo.
Future<void> darVueltas(WidgetTester tester, bool Function() hasta, {int maximo = 300}) async {
  for (var i = 0; i < maximo && !hasta(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

/// Deja que se vaya el aviso de abajo: flotando, tapa el botón del pie.
Future<void> sinAviso(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

/// Toca algo por su clave, trayéndolo a la vista si hace falta (también lo que la lista tiene construido fuera de ella).
Future<void> tocar(WidgetTester tester, String clave) async {
  final construido = find.byKey(ValueKey(clave), skipOffstage: false);
  if (construido.evaluate().isEmpty) {
    await tester.scrollUntilVisible(find.byKey(ValueKey(clave)), 200, scrollable: find.byType(Scrollable).first);
  } else {
    await tester.ensureVisible(construido.first);
  }
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(clave)));
  await tester.pumpAndSettle();
}

void main() {
  late Directory tmp;
  var n = 0;
  setUp(() => tmp = Directory.systemTemp.createTempSync('averias_chequeo_'));
  tearDown(() {
    camaraDePrueba = null;
    galeriaDePrueba = null;
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
  File foto([String nombre = '']) => File('${tmp.path}/${nombre.isEmpty ? 'f${++n}' : nombre}.png')..writeAsBytesSync(_png);

  /// El chequeo hecho y en «Revisa y envía»: el aceite y el freno salieron mal, y el aceite lleva su foto.
  CheckinDiarioEstado enRevisar(Api api, {Map<String, dynamic>? json}) {
    final e = CheckinDiarioEstado(api, conv: 80)..leer(json ?? inicio());
    e.elegirVehiculo(e.vehiculos.first);
    e.responder(e.preguntas[0], 'Bajo');
    e.ponerFoto(e.preguntas[0], foto('aceite'));
    e.responder(e.preguntas[1], 'Baja');
    e.irA(e.pasoRevisar);
    return e;
  }

  group('el estado', () {
    test('sin la clave `averias` en el inicio, nada cambia: ni se preguntan ni viajan los campos nuevos', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true, 'msg': 'Check-in guardado.', 'id': 31, 'alertas': 2});
      }));
      final e = enRevisar(api, json: inicio(averias: false));
      expect(e.conAverias, isFalse);
      expect(e.urgencias, isEmpty);
      expect(await e.enviar(), isNull);
      final cuerpo = utf8.decode(pedidas.single.bodyBytes, allowMalformed: true);
      expect(cuerpo, isNot(contains('name="averias"')));
      expect(cuerpo, isNot(contains('averia_fotos')));
      expect(archivosDe(pedidas.single), [('fotos[11]', 'p11.jpg')]);
      expect(e.averiasReportadas, 0);
    });

    test('con el servidor nuevo y ninguna avería, el envío tampoco las lleva', () async {
      final pedidas = <http.Request>[];
      final e = enRevisar(Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true, 'msg': 'Check-in guardado.', 'id': 31, 'alertas': 2, 'averias': 0});
      })));
      expect(e.conAverias, isTrue);
      expect(await e.enviar(), isNull);
      expect(utf8.decode(pedidas.single.bodyBytes, allowMalformed: true), isNot(contains('averia')));
    });

    test('lee las claves nuevas del inicio; sin urgencias, las de la web', () {
      final e = CheckinDiarioEstado(Api())..leer(inicio(maxArchivos: 18));
      expect((e.conAverias, e.maxAverias, e.maxFotosAveria, e.maxArchivos), (true, 3, 4, 18));
      expect(e.urgencias.map((u) => u.clave), ['leve', 'urgente', 'parado']);
      expect(e.nombreDeUrgencia('parado'), 'El carro no debe salir');

      final sinLista = CheckinDiarioEstado(Api())..leer({...inicio(), 'urgencias': []});
      expect(sinLista.urgencias, urgenciasDeLaApp);
      final viejo = CheckinDiarioEstado(Api())..leer(inicio(averias: false));
      expect((viejo.maxAverias, viejo.maxFotosAveria, viejo.maxArchivos), (3, 4, 20), reason: 'los de la web, por si acaso');
    });

    test('agregar, cambiar y quitar; lo que falta es lo que mira `Averia::revisar`', () {
      final e = enRevisar(Api());
      final a = e.nuevaAveria();
      expect(e.guardarAveria(a), 'Escribe qué tiene.');
      a.descripcion = '  ok  ';
      expect(e.guardarAveria(a), 'Escribe qué tiene.', reason: 'menos de 4 letras, sin contar los espacios');
      a.descripcion = '  Fuga de   aceite\n debajo ';
      expect(e.guardarAveria(a), 'Di qué tan urgente es.');
      a.urgencia = 'ya';
      expect(e.guardarAveria(a), 'Di qué tan urgente es.', reason: 'una clave que no es de las urgencias');
      a.urgencia = 'urgente';
      expect(e.guardarAveria(a), 'Falta la foto de la avería.');
      a.fotos.add(foto());
      expect(e.guardarAveria(a), isNull);
      expect(e.averias.single.descripcion, 'Fuga de aceite debajo', reason: 'como la guarda el servidor');
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'x' * 501, urgencia: 'leve', fotos: [foto()])), 'Es demasiado larga: hasta 500 letras.');

      // Cambiarla: sobre una copia, que reemplaza a la de la lista al guardarla.
      final c = e.averias[0].copia()..urgencia = 'parado';
      expect(e.averias[0].urgencia, 'urgente', reason: 'la copia no toca la de la lista');
      expect(e.guardarAveria(c, en: 0), isNull);
      expect(e.averias.single.urgencia, 'parado');

      final quitada = e.quitarAveria(0)!;
      expect(e.averias, isEmpty);
      expect(e.devolverAveria(0, quitada), isTrue);
      expect(e.averias.single, same(quitada));
    });

    test('hasta 3 por chequeo; la cuarta ni se ofrece', () {
      final e = enRevisar(Api());
      for (var i = 0; i < 3; i++) {
        expect(e.guardarAveria(AveriaChequeo(descripcion: 'Avería $i', urgencia: 'leve', fotos: [foto()])), isNull);
      }
      expect(e.topeDeAverias, 'Son hasta 3 averías por chequeo.');
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'La cuarta', urgencia: 'leve', fotos: [foto()])), 'Son hasta 3 averías por chequeo.');
      final quitada = e.quitarAveria(1)!;
      expect(e.topeDeAverias, isNull);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Otra', urgencia: 'leve', fotos: [foto()])), isNull);
      expect(e.devolverAveria(1, quitada), isFalse, reason: 'mientras tanto se agregó otra: ya no cabe');
    });

    test('de 1 a 4 fotos cada una', () {
      final e = enRevisar(Api());
      final a = AveriaChequeo(descripcion: 'Golpe en la puerta', urgencia: 'leve');
      expect(e.fotosLibres(a), 4);
      a.fotos.addAll([foto(), foto(), foto()]);
      expect(e.fotosLibres(a), 1);
      expect(e.topeDeFotos(a), isNull);
      a.fotos.add(foto());
      expect(e.fotosLibres(a), 0);
      expect(e.topeDeFotos(a), 'Ya tiene 4 fotos: es lo más que lleva una avería.');
      a.fotos.add(foto());
      expect(e.guardarAveria(a), 'Cada avería lleva hasta 4 fotos.');
    });

    test('la sugerencia de una respuesta mala: su texto y su foto ya puestos, y deja de ofrecerse', () {
      final e = enRevisar(Api());
      expect(e.sugerencias.map((p) => p.texto), ['Nivel de aceite', 'Liga de freno']);
      final a = e.nuevaAveria(e.preguntas[0]);
      expect(a.descripcion, 'Nivel de aceite: Bajo');
      expect(a.fotos.single.path, e.fotos[11]!.path);
      expect(e.fotoDeLaPregunta(a), 'Nivel de aceite');
      final b = e.nuevaAveria(e.preguntas[1]);
      expect(b.descripcion, 'Liga de freno: Baja');
      expect(b.fotos, isEmpty, reason: 'el freno no lleva foto');
      expect(e.fotoDeLaPregunta(b), '');

      a.urgencia = 'parado';
      expect(e.guardarAveria(a), isNull);
      expect(e.sugerencias.map((p) => p.texto), ['Liga de freno']);
      expect(e.fotosEnElEnvio(), 2, reason: 'la foto del aceite viaja dos veces: con su respuesta y con la avería');
      e.responder(e.preguntas[1], 'Bien');
      expect(e.sugerencias, isEmpty, reason: 'lo que ya salió bien no se ofrece');
    });

    test('el tope del envío (`max_archivos`): no deja pasar de ahí y lo dice con palabras', () {
      final e = enRevisar(Api(), json: inicio(maxArchivos: 4));
      expect(e.fotosDeLaPlantilla, 1);
      final a = AveriaChequeo(descripcion: 'Retrovisor flojo', urgencia: 'leve', fotos: [foto(), foto()]);
      expect(e.fotosLibres(a), 1, reason: '1 de la plantilla y 2 de esta: queda 1 en el envío');
      a.fotos.add(foto());
      expect(e.fotosLibres(a), 0);
      expect(e.topeDeFotos(a), 'Ya van 4 fotos: es lo que cabe en un envío.');
      expect(e.guardarAveria(a), isNull);
      expect(e.topeDeAverias, 'Ya van 4 fotos: es lo que cabe en un envío.', reason: 'otra avería no tendría ni su foto');
      expect(e.nuevaAveria(e.preguntas[0]).fotos, isEmpty, reason: 'la foto de la respuesta tampoco cabe');

      // Al cambiarla, sus fotos de antes no cuentan dos veces.
      final c = e.averias[0].copia();
      expect(e.fotosLibres(c, editando: 0), 0);
      c.fotos.removeLast();
      expect(e.fotosLibres(c, editando: 0), 1);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Sobra', urgencia: 'leve', fotos: [foto()])), 'Ya van 4 fotos: es lo que cabe en un envío.');
    });

    test('el envío lleva `averias` en JSON y `averia_fotos[i][]`, y la respuesta dice cuántas quedaron', () async {
      final pedidas = <http.Request>[];
      final e = enRevisar(Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true, 'msg': 'Check-in de Toyota Hilux guardado. Las averías quedaron reportadas.', 'id': 31, 'alertas': 2, 'averias': 2});
      })));
      final a = e.nuevaAveria(e.preguntas[0])
        ..urgencia = 'parado'
        ..fotos.add(foto('cerca'));
      expect(e.guardarAveria(a), isNull);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Retrovisor   flojo', urgencia: 'leve', fotos: [foto('retrovisor')])), isNull);

      expect(await e.enviar(), isNull);
      final envio = pedidas.single;
      expect(envio.url.path, endsWith('/api/chat/v1/checkin-diario'));
      expect(jsonDecode(campoTexto(envio, 'averias')!), [
        {'descripcion': 'Nivel de aceite: Bajo', 'urgencia': 'parado'},
        {'descripcion': 'Retrovisor flojo', 'urgencia': 'leve'},
      ]);
      expect(archivosDe(envio), [
        ('fotos[11]', 'p11.jpg'),
        ('averia_fotos[0][]', 'averia0_0.jpg'),
        ('averia_fotos[0][]', 'averia0_1.jpg'),
        ('averia_fotos[1][]', 'averia1_0.jpg'),
      ]);
      expect(campoTexto(envio, 'respuestas'), '{"11":"Bajo","12":"Baja"}', reason: 'lo de siempre sigue igual');
      expect(e.averiasReportadas, 2);
    });

    test('un 422 con `averia` la deja para reabrir; con `pregunta`, la pregunta', () async {
      final e = enRevisar(Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Una foto de la avería 2 no se pudo leer: tómala otra vez.', 'averia': 1}, 422))));
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Fuga de aceite', urgencia: 'urgente', fotos: [foto()])), isNull);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Golpe atrás', urgencia: 'leve', fotos: [foto()])), isNull);
      expect(await e.enviar(), 'Una foto de la avería 2 no se pudo leer: tómala otra vez.');
      expect(e.paso, e.pasoRevisar);
      expect(e.tomarAveriaPorReabrir(), 1);
      expect(e.tomarAveriaPorReabrir(), isNull, reason: 'una sola vez');

      final p = enRevisar(Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Falta la foto de «Nivel de aceite».', 'pregunta': 11}, 422))));
      expect(p.guardarAveria(AveriaChequeo(descripcion: 'Fuga de aceite', urgencia: 'urgente', fotos: [foto()])), isNull);
      await p.enviar();
      expect(p.paso, 1);
      expect(p.tomarAveriaPorReabrir(), isNull);
    });

    test('nunca manda más fotos de las que caben: antes que perderlas, no sale', () async {
      final pedidas = <http.Request>[];
      final e = enRevisar(Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true});
      })), json: inicio(maxArchivos: 3));
      e.averias.add(AveriaChequeo(descripcion: 'Puesta a mano', urgencia: 'leve', fotos: [foto(), foto(), foto()]));
      expect(await e.enviar(), 'Son 4 fotos y en un envío caben 3: quita alguna de las averías.');
      expect(pedidas, isEmpty);
    });
  });

  group('la pantalla', () {
    // Una pantalla alta: «Revisa y envía» y el editor caben enteros, y lo que se mira no queda fuera de la lista.
    Future<CheckinDiarioEstado> abrir(WidgetTester tester, {Map<String, dynamic>? json, List<http.Request>? pedidas, List<http.Response>? respuestas}) async {
      telefono(tester, alto: 4200);
      final cola = [...?respuestas];
      final api = Api(cliente: MockClient((r) async {
        pedidas?.add(r);
        if (r.method == 'GET') return respuestaJson(json ?? inicio());
        return cola.isEmpty ? respuestaJson({'ok': true, 'msg': 'Check-in guardado.', 'id': 31, 'alertas': 2}) : cola.removeAt(0);
      }));
      final e = enRevisar(api, json: json);
      await tester.pumpWidget(MaterialApp(home: CheckinDiarioPantalla(estado: e)));
      await tester.pumpAndSettle();
      expect(find.text('Revisa y envía'), findsOneWidget);
      return e;
    }

    testWidgets('sin `averias` en el inicio, «Revisa y envía» queda como antes', (tester) async {
      await abrir(tester, json: inicio(averias: false));
      expect(find.text('¿Viste alguna avería?'), findsNothing);
      expect(find.byKey(const ValueKey('cd_averia_nueva')), findsNothing);
      expect(find.textContaining('Reportar «'), findsNothing);
      expect(find.text('Observación'), findsOneWidget);
    });

    testWidgets('la sugerencia a un toque: su texto y su foto, la urgencia, otra foto con la cámara y agregarla', (tester) async {
      final e = await abrir(tester);
      expect(find.text('¿Viste alguna avería?'), findsOneWidget);
      expect(find.text('Reportar «Nivel de aceite: Bajo»'), findsOneWidget);
      expect(find.text('Reportar «Liga de freno: Baja»'), findsOneWidget);
      expect(find.text('Reportar una avería'), findsOneWidget);

      await tocar(tester, 'cd_sugerencia_11');
      expect(find.text('Reportar avería'), findsOneWidget);
      expect(find.text('Toyota Hilux · AB123CD'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const ValueKey('cd_av_texto'))).controller!.text, 'Nivel de aceite: Bajo');
      expect(find.text('1 de 4'), findsOneWidget, reason: 'la foto de la respuesta ya va puesta');
      expect(find.text('La primera es la foto de «Nivel de aceite». Agrega otras de cerca si ayudan a verla.'), findsOneWidget);

      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Di qué tan urgente es.'), findsOneWidget, reason: 'la urgencia se elige, no viene puesta');
      await sinAviso(tester);
      await tocar(tester, 'cd_av_urgencia_parado');
      double marca(String clave) =>
          tester.widget<AnimatedOpacity>(find.descendant(of: find.byKey(ValueKey('cd_av_urgencia_$clave')), matching: find.byType(AnimatedOpacity))).opacity;
      expect((marca('leve'), marca('urgente'), marca('parado')), (0, 0, 1), reason: 'solo la elegida lleva su marca');

      camaraDePrueba = (lado, calidad, frontal) async {
        expect((lado, calidad), (1600, 82));
        return XFile(foto().path);
      };
      await tocar(tester, 'cd_av_camara');
      await darVueltas(tester, () => find.text('2 de 4').evaluate().isNotEmpty);
      expect(find.text('2 de 4'), findsOneWidget);
      await tester.pumpAndSettle();

      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('Avería agregada: se reporta al enviar el check-in.'), findsOneWidget);
      expect(find.text('Nivel de aceite: Bajo'), findsOneWidget);
      expect(find.text('El carro no debe salir'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget, reason: 'la primera foto y «+1»');
      expect(find.text('1 de 3'), findsOneWidget);
      expect(find.text('Reportar «Nivel de aceite: Bajo»'), findsNothing, reason: 'ya es una avería');
      expect(find.text('Reportar «Liga de freno: Baja»'), findsOneWidget);
      expect(find.text('Reportar otra avería'), findsOneWidget);
      expect(e.averias.single.fotos, hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('una en blanco: lo que falta, varias de la galería hasta las 4, cambiarla y quitarla con «Deshacer»', (tester) async {
      final e = await abrir(tester);
      await tocar(tester, 'cd_averia_nueva');
      expect(find.text('Reportar avería'), findsOneWidget);
      expect(find.text('0 de 4'), findsOneWidget);
      expect(find.text('Tomar la foto'), findsOneWidget);
      expect(find.text('Elegir de la galería (varias a la vez)'), findsOneWidget);

      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Escribe qué tiene.'), findsOneWidget);
      await sinAviso(tester);
      await tester.enterText(find.byKey(const ValueKey('cd_av_texto')), 'Golpe en la puerta trasera');
      await tocar(tester, 'cd_av_urgencia_leve');
      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Falta la foto de la avería.'), findsOneWidget);
      await sinAviso(tester);

      var pedidas = 0;
      galeriaDePrueba = (libres) async {
        pedidas = libres;
        return [for (var i = 0; i < 5; i++) XFile(foto().path)];
      };
      await tocar(tester, 'cd_av_galeria');
      await darVueltas(tester, () => find.text('4 de 4').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(pedidas, 4, reason: 'se piden solo las que caben');
      expect(find.text('Entraron 4 de 5. Ya tiene 4 fotos: es lo más que lleva una avería.'), findsOneWidget);
      expect(find.byKey(const ValueKey('cd_av_camara')), findsNothing, reason: 'ningún botón que no hace nada');
      expect(find.byKey(const ValueKey('cd_av_galeria')), findsNothing);
      expect(find.text('Ya tiene 4 fotos: es lo más que lleva una avería.'), findsOneWidget);
      expect(find.text('Para poner otra, quita una de estas.'), findsOneWidget);
      await sinAviso(tester);

      await tocar(tester, 'cd_av_quitar_foto_0');
      expect(find.text('3 de 4'), findsOneWidget);
      expect(find.text('Otra foto'), findsOneWidget);
      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Golpe en la puerta trasera'), findsOneWidget);
      expect(find.text('Puede esperar'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      await sinAviso(tester);

      // Cambiarla: la abre con lo suyo, y «Guardar los cambios».
      await tocar(tester, 'cd_averia_0');
      expect(find.text('Cambiar la avería'), findsOneWidget);
      expect(find.text('3 de 4'), findsOneWidget);
      await tocar(tester, 'cd_av_urgencia_urgente');
      await tocar(tester, 'cd_av_guardar');
      expect(find.text('Urgente'), findsOneWidget);
      expect(find.text('Puede esperar'), findsNothing);
      expect(e.averias.single.urgencia, 'urgente');

      // Salir del editor con algo cambiado pregunta antes.
      await tocar(tester, 'cd_averia_0');
      await tester.enterText(find.byKey(const ValueKey('cd_av_texto')), 'Otra cosa');
      await tester.pump();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin guardar los cambios de la avería?'), findsOneWidget);
      await tocar(tester, 'cd_av_salir');
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(e.averias.single.descripcion, 'Golpe en la puerta trasera', reason: 'salir sin guardar no la toca');

      // Quitarla no pregunta: «Deshacer» la devuelve.
      await tocar(tester, 'cd_averia_quitar_0');
      expect(e.averias, isEmpty);
      expect(find.text('Golpe en la puerta trasera'), findsNothing);
      expect(find.text('Avería quitada.'), findsOneWidget);
      await tester.tap(find.text('Deshacer'));
      await tester.pumpAndSettle();
      expect(find.text('Golpe en la puerta trasera'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el tope del envío: no deja tomar más fotos y lo dice', (tester) async {
      final e = await abrir(tester, json: inicio(maxArchivos: 3));
      await tocar(tester, 'cd_averia_nueva');
      camaraDePrueba = (lado, calidad, frontal) async => XFile(foto().path);
      await tocar(tester, 'cd_av_camara');
      await darVueltas(tester, () => find.text('1 de 4').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Cabe 1 más'), findsOneWidget, reason: 'la del aceite y esta: en el envío cabe una más');
      expect(find.text('Elegir de la galería'), findsOneWidget, reason: 'para una sola, sin «varias a la vez»');
      await tocar(tester, 'cd_av_camara');
      await darVueltas(tester, () => find.text('2 de 4').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cd_av_camara')), findsNothing);
      expect(find.byKey(const ValueKey('cd_av_galeria')), findsNothing);
      expect(find.text('Ya van 3 fotos: es lo que cabe en un envío.'), findsOneWidget);
      expect(find.text('Para poner otra, quita una de aquí o de otra avería.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('cd_av_texto')), 'Llanta delantera gastada');
      await tocar(tester, 'cd_av_urgencia_urgente');
      await tocar(tester, 'cd_av_guardar');
      expect(e.averias, hasLength(1));
      expect(find.byKey(const ValueKey('cd_averia_nueva')), findsNothing, reason: 'otra no tendría ni su foto');
      expect(find.textContaining('Reportar «'), findsNothing);
      expect(find.text('Ya van 3 fotos: es lo que cabe en un envío.'), findsOneWidget);
      expect(find.text('Cada avería lleva al menos una foto: para reportar otra, quita alguna de las que ya van.'), findsOneWidget);
    });

    testWidgets('una foto que pasa del tope `bytes` del inicio no entra, y lo dice', (tester) async {
      await abrir(tester, json: {...inicio(), 'bytes': 1000000});
      File pesada() => File('${tmp.path}/pesada${++n}.jpg')..writeAsBytesSync(List.filled(1200000, 0));
      await tocar(tester, 'cd_averia_nueva');
      camaraDePrueba = (lado, calidad, frontal) async => XFile(pesada().path);
      await tocar(tester, 'cd_av_camara');
      await darVueltas(tester, () => find.text('La foto pasa de 1 MB: tómala otra vez.').evaluate().isNotEmpty);
      expect(find.text('La foto pasa de 1 MB: tómala otra vez.'), findsOneWidget);
      expect(find.text('0 de 4'), findsOneWidget);
      await sinAviso(tester);

      galeriaDePrueba = (libres) async => [XFile(pesada().path), XFile(foto().path), XFile(foto().path)];
      await tocar(tester, 'cd_av_galeria');
      await darVueltas(tester, () => find.text('2 de 4').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('2 de 4'), findsOneWidget);
      expect(find.text('Una pasa de 1 MB y no entró.'), findsOneWidget);
    });

    testWidgets('enviar: un 422 con `averia` reabre esa con lo que dijo el servidor; luego «Listo» con la cifra', (tester) async {
      final pedidas = <http.Request>[];
      final e = await abrir(tester, pedidas: pedidas, respuestas: [
        respuestaJson({'ok': false, 'msg': 'Una foto de la avería 2 no se pudo leer: tómala otra vez.', 'averia': 1}, 422),
        respuestaJson({'ok': true, 'msg': 'Check-in de Toyota Hilux guardado. Las averías quedaron reportadas.', 'id': 31, 'alertas': 2, 'averias': 2}),
      ]);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Pastillas de freno gastadas', urgencia: 'parado', fotos: [foto(), foto()])), isNull);
      expect(e.guardarAveria(AveriaChequeo(descripcion: 'Retrovisor flojo', urgencia: 'leve', fotos: [foto()])), isNull);
      await tester.pumpAndSettle();
      expect(find.text('2 de 3'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cd_seguir')));
      await darVueltas(tester, () => find.text('Cambiar la avería').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Una foto de la avería 2 no se pudo leer: tómala otra vez.'), findsOneWidget, reason: 'arriba, en el editor');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('cd_av_texto'))).controller!.text, 'Retrovisor flojo', reason: 'la segunda');

      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('Revisa y envía'), findsOneWidget, reason: 'sin cambios, sale sin preguntar');

      await tester.tap(find.byKey(const ValueKey('cd_seguir')));
      await darVueltas(tester, () => find.byKey(const ValueKey('cd_listo')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Check-in de Toyota Hilux guardado. Las averías quedaron reportadas.'), findsOneWidget);
      expect(find.text('2 averías reportadas'), findsOneWidget);
      expect(find.text('Las siguen en Control de vehículos hasta que queden reparadas.'), findsOneWidget);

      final envios = pedidas.where((r) => r.method == 'POST').toList();
      expect(envios, hasLength(2));
      expect(jsonDecode(campoTexto(envios.last, 'averias')!), [
        {'descripcion': 'Pastillas de freno gastadas', 'urgencia': 'parado'},
        {'descripcion': 'Retrovisor flojo', 'urgencia': 'leve'},
      ]);
      expect(archivosDe(envios.last).where((a) => a.$1.startsWith('averia_fotos')).map((a) => a.$1), ['averia_fotos[0][]', 'averia_fotos[0][]', 'averia_fotos[1][]']);
      expect(tester.takeException(), isNull);
    });
  });

  group('la ficha del chat', () {
    FichaAccion ficha({List<Map<String, dynamic>>? averias}) => FichaAccion.fromJson({
          'clave': 'checkin_diario',
          'entidad_tipo': 'checkin_diario',
          'entidad_id': 32,
          'snapshot': {
            'titulo': 'Check-in diario',
            'push': '🚐 Check-in de Toyota Hilux · ⚠️ 1 cosa por revisar · 🔧 2 averías',
            'diario_id': 32,
            'vehiculo': 'Toyota Hilux',
            'placa': 'AB123CD',
            'fecha': '2026-11-18',
            'hora': '8:05 am',
            'por': 'JESUS RUIZ',
            'alertas': 1,
            'observacion': '',
            'respuestas': [
              {'p': 'Liga de freno', 'r': 'Baja', 'mal': true, 'foto': 'uploads/checkin_diario/2026/11/freno.jpg'},
              {'p': 'Luces', 'r': 'Bien', 'mal': false, 'foto': null},
            ],
            if (averias != null) 'averias': averias,
          },
        });

    Future<void> pintar(WidgetTester tester, FichaAccion f) async {
      telefono(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: Api())))),
      ));
      await tester.pump();
    }

    testWidgets('sus averías: qué tiene, la urgencia de su color, «+N» y sus fotos en el visor, después de las otras', (tester) async {
      await pintar(tester, ficha(averias: [
        {
          'd': 'Pastillas de freno gastadas',
          'u': 'parado',
          'ul': 'El carro no debe salir',
          'foto': 'uploads/averias/2026/11/a0_0.jpg',
          'fotos': ['uploads/averias/2026/11/a0_0.jpg', 'uploads/averias/2026/11/a0_1.jpg'],
        },
        // Una ficha que solo trae la primera foto (`foto`), como las de antes de las 4.
        {'d': 'Retrovisor flojo', 'u': 'leve', 'ul': 'Puede esperar', 'foto': 'uploads/averias/2026/11/a1_0.jpg'},
      ]));
      expect(find.text('🔧 2 averías reportadas'), findsOneWidget);
      expect(find.text('Pastillas de freno gastadas'), findsOneWidget);
      expect(find.text('El carro no debe salir'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('2 fotos'), findsOneWidget);
      expect(find.text('Retrovisor flojo'), findsOneWidget);
      expect(find.text('Puede esperar'), findsOneWidget);
      expect(find.text('1 foto · toca una para verla en grande'), findsOneWidget, reason: 'la descripción sigue contando las de las respuestas');

      await tester.tap(find.byKey(const ValueKey('checkin_averia_0')));
      await tester.pumpAndSettle();
      expect(find.byType(VisorImagenes), findsOneWidget);
      expect(find.text('Avería: Pastillas de freno gastadas (1 de 2)'), findsOneWidget);
      expect(find.text('2 de 4'), findsOneWidget, reason: 'la del freno va primero');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('checkin_averia_1')));
      await tester.pumpAndSettle();
      expect(find.text('Avería: Retrovisor flojo'), findsOneWidget);
      expect(find.text('4 de 4'), findsOneWidget);
    });

    testWidgets('una sola: «Avería reportada»; sin la clave, la ficha de siempre', (tester) async {
      await pintar(tester, ficha(averias: [
        {'d': 'Fuga de aceite', 'u': 'urgente', 'ul': 'Urgente', 'foto': 'uploads/averias/2026/11/a.jpg', 'fotos': ['uploads/averias/2026/11/a.jpg']},
      ]));
      expect(find.text('🔧 Avería reportada'), findsOneWidget);
      expect(find.text('Urgente'), findsOneWidget);
      expect(find.text('+1'), findsNothing);

      await pintar(tester, ficha());
      expect(find.byKey(const ValueKey('checkin_averias')), findsNothing);
      expect(find.textContaining('Avería'), findsNothing);
    });
  });

  testWidgets('el detalle del chequeo en el panel trae sus averías, con su estado y su urgencia', (tester) async {
    telefono(tester);
    final fila = {
      'id': 77,
      'fecha': '2026-11-18',
      'hora': '8:10 am',
      'vehiculo': {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
      'por': 'Juan Pérez',
      'alertas': 1,
      'observacion': '',
      'resumen': [
        {'p': 'Liga de freno', 'r': 'Baja', 'mal': true},
      ],
      'fotos': 0,
    };
    final pedidas = <String>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/inicio')) {
        return respuestaJson({
          'ok': true,
          'puede_editar': false,
          'preguntas': [],
          'tipos': [],
          'topes': {'preguntas': 20, 'fotos': 15, 'opciones': 12},
          'vehiculos': [
            {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
          ],
          'hoy': '2026-11-18',
        });
      }
      if (r.url.path.endsWith('/datos')) {
        return respuestaJson({'ok': true, 'desde': '2026-11-18', 'hasta': '2026-11-18', 'filas': [fila], 'faltan_hoy': []});
      }
      if (r.url.path.endsWith('/averias/5')) {
        pedidas.add(r.url.path);
        return respuestaJson({
          'ok': true,
          'averia': {
            'id': 5,
            'vehiculo': {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
            'descripcion': 'Fuga de aceite debajo del motor',
            'urgencia': 'urgente',
            'urgencia_label': 'Urgente',
            'estado': 'en_revision',
            'estado_label': 'En revisión',
            'foto': 'https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/a.jpg',
            'fotos': ['https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/a.jpg', 'https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/b.jpg'],
            'fecha': '2026-11-18',
            'hora': '8:10 am',
            'dias': 0,
            'reportada_por': 'Juan Pérez',
            'diario_id': 77,
            'cerrada_en': null,
            'pasos': [
              {'estado': 'reportada', 'estado_label': 'Reportada', 'nota': '', 'por': 'Juan Pérez', 'fecha': '2026-11-18', 'hora': '8:10 am'},
              {'estado': 'en_revision', 'estado_label': 'En revisión', 'nota': 'La ve el mecánico', 'por': 'Ana Gil', 'fecha': '2026-11-18', 'hora': '9:00 am'},
            ],
            'sigue': ['reparada', 'descartada'],
          },
        });
      }
      if (r.url.path.endsWith('/77')) {
        return respuestaJson({
          'ok': true,
          'checkin': {
            ...fila,
            'respuestas': [
              {'pregunta': 'Liga de freno', 'tipo': 'opciones', 'respuesta': 'Baja', 'mal': true, 'foto': null},
            ],
            'averias': [
              {
                'id': 5,
                'vehiculo': {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
                'descripcion': 'Fuga de aceite debajo del motor',
                'urgencia': 'urgente',
                'urgencia_label': 'Urgente',
                'estado': 'en_revision',
                'estado_label': 'En revisión',
                'foto': 'https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/a.jpg',
                'fotos': ['https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/a.jpg', 'https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/b.jpg'],
                'fecha': '2026-11-18',
                'hora': '8:10 am',
                'dias': 0,
                'reportada_por': 'Juan Pérez',
                'diario_id': 77,
                'cerrada_en': null,
              },
              {
                'id': 6,
                'vehiculo': {'id': 3, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'},
                'descripcion': 'Luz trasera quemada',
                'urgencia': 'leve',
                'urgencia_label': 'Puede esperar',
                'estado': 'reparada',
                'estado_label': 'Reparada',
                'foto': 'https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/c.jpg',
                'fotos': ['https://sistema.grupohmvenezuela.com/uploads/averias/2026/11/c.jpg'],
                'fecha': '2026-11-18',
                'hora': '8:10 am',
                'dias': 0,
                'reportada_por': '',
                'diario_id': 77,
                'cerrada_en': '2026-11-18',
              },
            ],
          },
        });
      }
      return respuestaJson({'ok': false}, 404);
    }));
    await tester.pumpWidget(MaterialApp(home: CheckinPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cp_checkin_77')));
    await tester.pumpAndSettle();

    final titulo = find.text('2 averías reportadas');
    await tester.scrollUntilVisible(titulo, 200, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(titulo, findsOneWidget);
    expect(find.text('Fuga de aceite debajo del motor'), findsOneWidget);
    expect(find.text('Reportada por Juan Pérez'), findsOneWidget);
    expect(find.text('En revisión'), findsOneWidget);
    expect(find.text('Urgente'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('Luz trasera quemada'), findsOneWidget);
    expect(find.text('Reparada'), findsOneWidget);
    expect(find.text('Puede esperar'), findsNothing, reason: 'cerrada, la urgencia ya no se enseña');

    // Tocarla abre su hoja, como la web (`tarjetaAveria` → `verAveria`): sus fotos, su historial y el paso siguiente.
    await tester.tap(find.byKey(const ValueKey('cp_averia_0')));
    await tester.pumpAndSettle();
    expect(pedidas, contains(endsWith('/mi-panel/checkin-diario/averias/5')));
    expect(find.text('La ve el mecánico'), findsOneWidget);
    expect(find.byKey(const ValueKey('av_paso_reparada')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('av_foto_0')));
    await tester.pumpAndSettle();
    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
