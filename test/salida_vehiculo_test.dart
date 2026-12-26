import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/salida_vehiculo_estado.dart';
import 'package:chat_ghm/pantallas/salida_vehiculo.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Marcar salida», del ⊞ (app 0.9.43, 18 nov 2026), contra lo que arman `HerramientasDiaAppController::salidaInicio` y
// `SalidaVehiculoController::guardar` (`App\Vehiculos\Diario\Salida`) por las rutas del token (`VehiculosControlAppTest` en
// el servidor). Solo la salida: ni regreso ni kilometraje.

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// El valor de un campo de un `multipart/form-data`.
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

/// Disco de verdad (leer las fotos para mandarlas), que no avanza con el reloj de mentira.
Future<void> esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 300 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

String textoDe(WidgetTester tester, Finder f) => tester.widgetList<Text>(find.descendant(of: f, matching: find.byType(Text))).map((t) => t.data ?? '').join();

File foto(Directory carpeta, String nombre) => File('${carpeta.path}/$nombre.jpg')..writeAsBytesSync(List<int>.filled(64, 7));

Map<String, dynamic> salidaJson() => {
      'ok': true,
      'usuario': 35,
      'vehiculos': [
        {
          'id': 1,
          'nombre': 'Toyota Hilux',
          'placa': 'AB123CD',
          'detalle': 'Camioneta · Blanca',
          'hoy': 2,
          'ultima': {'hora': '8:15 am', 'destino': 'Galpón de Maturín', 'por': 'Juan Pérez'},
        },
        {'id': 2, 'nombre': 'Ford Ranger', 'placa': 'XY999', 'detalle': '', 'hoy': 0, 'ultima': null},
      ],
      'destinos': ['Galpón de Maturín', 'Tienda Centro', 'Cliente Ferremax'],
      'angulos': {'frente': 'Frente', 'chofer': 'Lado del chofer', 'atras': 'Atrás', 'copiloto': 'Lado del copiloto'},
      'hoy': '2031-03-05',
      'conv': 80,
      'bytes': 5000000,
    };

Api apiDeSalida({required List<http.Request> enviadas, http.Response Function(http.Request r)? responder}) => Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviadas.add(r);
        return responder?.call(r) ?? respuestaJson({'ok': true, 'msg': 'Salida de Ford Ranger marcada.', 'id': 501, 'hora': '10:05 am'});
      }
      return respuestaJson(salidaJson());
    }));

void main() {
  group('el estado', () {
    late Directory carpeta;
    setUp(() => carpeta = Directory.systemTemp.createTempSync('salida_'));
    tearDown(() => carpeta.deleteSync(recursive: true));

    test('lee el inicio: los carros en el orden del servidor, las salidas de hoy y los destinos de un toque', () {
      final e = SalidaVehiculoEstado(Api())..leer(salidaJson());
      expect(e.lista().map((v) => v.id), [1, 2]);
      expect(e.salidasDeHoy, 2);
      expect(e.destinos, ['Galpón de Maturín', 'Tienda Centro', 'Cliente Ferremax']);
      final hilux = e.vehiculos.first;
      expect((hilux.hoy, hilux.ultima?.hora, hilux.ultima?.destino, hilux.ultima?.por), (2, '8:15 am', 'Galpón de Maturín', 'Juan Pérez'));
      expect(e.vehiculos.last.ultima, isNull);
      expect(e.lista('ránger').map((v) => v.id), [2]);
    });

    test('marcar: primero las 4 fotos, luego a dónde va; manda el carro, el destino limpio, la observación y las 4', () async {
      final enviadas = <http.Request>[];
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas), conv: 80)..leer(salidaJson());
      final ranger = e.vehiculos.last;
      expect(e.elegir(ranger), isFalse);
      expect(e.fase, FaseSalida.salida);
      expect(await e.marcar(), 'Falta la foto: frente.');
      expect(e.falta, 'frente');
      for (final a in e.angulos) {
        expect(e.ponerFoto(a.clave, foto(carpeta, a.clave)), isNull);
      }
      expect(await e.marcar(), 'Escribe a dónde va.');
      expect(e.falta, 'destino');
      expect(enviadas, isEmpty, reason: 'sin destino no se manda nada');

      e.ponerDestino('  Hospital   Central  ');
      expect(e.falta, '', reason: 'escribirlo quita el rojo');
      e.observacion = ' Lleva 20 cajas ';
      expect(await e.marcar(), isNull);
      final envio = enviadas.single;
      expect(envio.url.path, endsWith('/api/chat/v1/salida-vehiculo'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'vehiculo_id'), '2');
      expect(campo(cuerpo, 'destino'), 'Hospital Central', reason: 'sin espacios de más, como lo guarda el servidor');
      expect(campo(cuerpo, 'observacion'), 'Lleva 20 cajas');
      expect(campo(cuerpo, 'conv'), '80');
      for (final k in ['frente', 'chofer', 'atras', 'copiloto']) {
        expect(cuerpo, contains('name="fotos[$k]"; filename="$k.jpg"'));
      }
      final campos = RegExp(r'; name="([^"\[]+)').allMatches(cuerpo).map((m) => m.group(1)).toSet();
      expect(campos, {'vehiculo_id', 'destino', 'observacion', 'conv', 'cliente_uuid', 'fotos'}, reason: 'solo la salida: ni regreso ni kilometraje');

      expect(e.fase, FaseSalida.listo);
      expect((e.hecho?.nombre, e.hecho?.hora, e.hecho?.destino), ('Ford Ranger', '10:05 am', 'Hospital Central'));
      expect((ranger.hoy, ranger.ultima?.destino), (1, 'Hospital Central'), reason: 'la lista, como la dejaría el servidor');
      expect(e.destinos.first, 'Hospital Central', reason: 'el destino nuevo, de primero entre los de un toque');
      expect(e.avisoParaElChat, 'Salida de Ford Ranger marcada.');
      e.otra();
      expect(e.elegir(ranger), isFalse, reason: 'lo enviado ya no se guarda');
    });

    test('el 422 dice qué falta: la vista se vuelve a tomar, o el destino en rojo', () async {
      final enviadas = <http.Request>[];
      var respuesta = respuestaJson({'ok': false, 'msg': 'La foto de la salida (lado del chofer) no se pudo leer: tómala otra vez.', 'angulo': 'chofer'}, 422);
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas, responder: (r) => respuesta))..leer(salidaJson());
      e.elegir(e.vehiculos.last);
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      e.ponerDestino('Tienda Centro');
      expect(await e.marcar(), 'La foto de la salida (lado del chofer) no se pudo leer: tómala otra vez.');
      expect(e.falta, 'chofer');
      expect(e.fotos.containsKey('chofer'), isFalse);
      expect(e.siguienteVista, 'chofer');

      e.ponerFoto('chofer', foto(carpeta, 'chofer2'));
      respuesta = respuestaJson({'ok': false, 'msg': 'El destino es demasiado largo (hasta 200 letras).', 'campo': 'destino'}, 422);
      expect(await e.marcar(), 'El destino es demasiado largo (hasta 200 letras).');
      expect(e.falta, 'destino');
      expect(e.fase, FaseSalida.salida);
    });

    // La clave del envío, como la web (`ClaveDeEnvio` del servidor): la misma en los reintentos; se olvida al marcar bien y
    // al elegir un carro.
    test('marcar manda su cliente_uuid: la misma en el reintento, otra al volver a elegir el carro y otra en la salida siguiente', () async {
      final enviadas = <http.Request>[];
      final respuestas = [
        respuestaJson({'ok': false, 'msg': 'Escribe a dónde va.', 'campo': 'destino'}, 422),
        respuestaJson({'ok': false, 'msg': 'Escribe a dónde va.', 'campo': 'destino'}, 422),
        respuestaJson({'ok': true, 'msg': 'Salida de Ford Ranger marcada.', 'id': 501, 'hora': '10:05 am'}),
        // Un reintento que el servidor reconoce: lo mismo que la primera vez, con `repetido`. Es un envío bueno.
        respuestaJson({'ok': true, 'msg': 'Salida de Ford Ranger marcada.', 'id': 502, 'hora': '3:40 pm', 'repetido': true}),
      ];
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas, responder: (r) => respuestas.removeAt(0)))..leer(salidaJson());
      Future<String?> marcar(String destino) async {
        for (final a in e.angulos) {
          e.ponerFoto(a.clave, foto(carpeta, '${destino.length}_${a.clave}'));
        }
        e.ponerDestino(destino);
        return e.marcar();
      }

      final ranger = e.vehiculos.last;
      e.elegir(ranger);
      expect(await marcar('Tienda Centro'), 'Escribe a dónde va.');
      expect(await e.marcar(), 'Escribe a dónde va.', reason: 'el reintento');
      e.atras();
      expect(e.elegir(ranger), isTrue, reason: 'lo escrito sigue, pero es otro envío');
      expect(await e.marcar(), isNull);
      e.otra();
      e.elegir(ranger);
      expect(await marcar('Galpón de Maturín'), isNull, reason: 'otra salida del mismo carro');
      expect(e.fase, FaseSalida.listo);
      final claves = [for (final r in enviadas) campo(utf8.decode(r.bodyBytes, allowMalformed: true), 'cliente_uuid')];
      expect(claves, hasLength(4));
      // La del servidor: de 8 a 64 de [A-Za-z0-9_-] (`ClaveDeEnvio::limpia`).
      for (final c in claves) {
        expect(c, matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
      }
      expect(claves[1], claves[0], reason: 'el reintento del mismo envío: el servidor no duplica la salida');
      expect(claves[2], isNot(claves[0]), reason: 'elegir el carro otra vez se la olvida, como la web');
      expect(claves[3], isNot(claves[2]), reason: 'marcó bien: la salida siguiente lleva otra');
    });

    test('una foto que Android borró antes de marcar: esa vista en rojo para repetirla, y no se manda nada', () async {
      final enviadas = <http.Request>[];
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas))..leer(salidaJson());
      e.elegir(e.vehiculos.last);
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      e.ponerDestino('Tienda Centro');
      e.fotos['copiloto']!.deleteSync();
      expect(await e.marcar(), 'La foto de «Lado del copiloto» ya no está en el teléfono: tómala otra vez.');
      expect(e.falta, 'copiloto');
      expect(e.fotos.containsKey('copiloto'), isFalse);
      expect(enviadas, isEmpty);
      expect(e.haySinEnviar, isTrue, reason: 'lo demás sigue ahí');
    });

    test('sin la tabla en el servidor (404) lo dice con su texto', () async {
      final e = SalidaVehiculoEstado(Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Marcar salida todavía no está instalado.'}, 404))));
      await e.abrir();
      expect((e.error, e.errorFijo), ('Marcar salida todavía no está instalado.', true));
    });
  });

  group('la pantalla', () {
    late Directory carpeta;
    late int camaras;

    setUp(() {
      carpeta = Directory.systemTemp.createTempSync('salida_pantalla_');
      camaras = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        expect((lado, calidad), (1600, 82));
        camaras++;
        return XFile(foto(carpeta, 'tomada$camaras').path);
      };
    });
    tearDown(() {
      camaraDePrueba = null;
      try {
        carpeta.deleteSync(recursive: true);
      } on FileSystemException {
        // Aún en uso: es la carpeta temporal del sistema.
      }
    });

    Future<List<String?>> abrir(WidgetTester tester, SalidaVehiculoEstado e) async {
      telefono(tester);
      final vueltas = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => vueltas.add(await Navigator.of(c).push<String>(MaterialPageRoute(builder: (_) => SalidaVehiculoPantalla(estado: e)))),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return vueltas;
    }

    testWidgets('el carro, un destino a un toque, las 4 seguidas y «Marcar salida»: el «Listo» dice a dónde va', (tester) async {
      final enviadas = <http.Request>[];
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas), conv: 80);
      final vueltas = await abrir(tester, e);
      expect(find.text('¿Qué carro va a salir?'), findsOneWidget);
      expect(find.text('2 salidas marcadas hoy'), findsOneWidget);
      expect(find.text('Miércoles 5 de marzo'), findsOneWidget, reason: 'el día del servidor');
      expect(textoDe(tester, find.byKey(const ValueKey('sv_chip_1'))), 'Salió 8:15 am a Galpón de Maturín · 2 salidas hoy');
      expect(textoDe(tester, find.byKey(const ValueKey('sv_chip_2'))), 'Sin salidas hoy');
      expect(find.text('Camioneta · Blanca · Juan'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      expect(find.text('¿A dónde va?'), findsOneWidget);
      expect(find.text('Ford Ranger · XY999'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sv_destino_Tienda Centro')));
      await tester.pump();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('sv_destino'))).controller!.text, 'Tienda Centro');
      expect(e.destino, 'Tienda Centro');

      await tester.tap(find.byKey(const ValueKey('sv_seguir')));
      await tester.pumpAndSettle();
      expect(camaras, 4, reason: 'las 4 seguidas, rodeando el carro');
      expect(find.text('Marcar salida'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('sv_seguir')));
      await esperarDisco(tester, () => e.fase == FaseSalida.listo);
      await tester.pumpAndSettle();
      final cuerpo = utf8.decode(enviadas.single.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'destino'), 'Tienda Centro');
      expect(cuerpo, contains('name="fotos[atras]"'));
      expect(find.text('Salió el Ford Ranger'), findsOneWidget);
      expect(find.text('10:05 am · la salida quedó en el chat con sus 4 fotos.'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('sv_rumbo'))).data, 'Tienda Centro');

      await tester.tap(find.byKey(const ValueKey('sv_otra')));
      await tester.pumpAndSettle();
      expect(find.text('3 salidas marcadas hoy'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('sv_chip_2'))), 'Salió 10:05 am a Tienda Centro');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(vueltas, ['Salida de Ford Ranger marcada.'], reason: 'el aviso para el chat');
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin a dónde va no se marca: lo dice en rojo y no manda nada', (tester) async {
      final enviadas = <http.Request>[];
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: enviadas));
      await abrir(tester, e);
      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sv_seguir')));
      await tester.pumpAndSettle();
      expect(find.text('Listas las 4: falta a dónde va.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sv_seguir')));
      await tester.pumpAndSettle();
      expect(find.text('Escribe a dónde va: la ciudad, el cliente o la tienda.'), findsOneWidget);
      expect(enviadas, isEmpty);
      expect(e.falta, 'destino');

      await tester.enterText(find.byKey(const ValueKey('sv_destino')), 'Cliente Ferremax');
      await tester.pump();
      expect(find.text('Escribe a dónde va: la ciudad, el cliente o la tienda.'), findsNothing);
    });

    testWidgets('«atrás» vuelve a los carros y lo escrito se queda para seguir', (tester) async {
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: []));
      await abrir(tester, e);
      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('sv_destino')), 'Hospital Central');
      await tester.pump();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(e.fase, FaseSalida.carros);

      await tester.tap(find.byKey(const ValueKey('sv_carro_1')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('sv_destino'))).controller!.text, '', reason: 'otro carro, otra salida');
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byKey(const ValueKey('sv_destino'))).controller!.text, 'Hospital Central');
      expect(find.text('Seguimos donde ibas: lo que habías puesto sigue aquí.'), findsOneWidget);
    });

    testWidgets('con una salida a medias, salir pregunta antes; «Salir» cierra', (tester) async {
      final e = SalidaVehiculoEstado(apiDeSalida(enviadas: []));
      final vueltas = await abrir(tester, e);
      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('sv_destino')), 'Hospital Central');
      await tester.pump();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin marcar?'), findsOneWidget);
      await tester.tap(find.text('Seguir aquí'));
      await tester.pumpAndSettle();
      expect(vueltas, isEmpty);

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sv_confirmar')));
      await tester.pumpAndSettle();
      expect(vueltas, [null]);
    });

    // El `builder` de la ruta crea el estado y vuelve a correr cuando Apariencia reconstruye la app (el modo noche
    // automático al atardecer): la pantalla tiene que seguir con el suyo, no con uno nuevo sin abrir.
    testWidgets('cambiar la apariencia con la herramienta abierta no la vacía: sigue con su carro y lo escrito', (tester) async {
      telefono(tester);
      addTearDown(Apariencia.instancia.reiniciar);
      var inicios = 0;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/salida-vehiculo/inicio')) inicios++;
        return respuestaJson(salidaJson());
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => abrirSalidaVehiculo(c, api: api, conv: 80), child: const Text('abrir')))),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('sv_destino')), 'Hospital Central');
      await tester.pump();

      Apariencia.instancia.ponerModo('nocturno');
      await tester.pumpAndSettle();
      expect(find.text('¿A dónde va?'), findsOneWidget, reason: 'sigue en la salida');
      expect(tester.widget<TextField>(find.byKey(const ValueKey('sv_destino'))).controller!.text, 'Hospital Central');
      expect(inicios, 1, reason: 'no volvió a abrir');

      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('No hay vehículos activos'), findsNothing);
      expect(find.byKey(const ValueKey('sv_carro_2')), findsOneWidget, reason: 'la lista que ya tenía');
    });

    testWidgets('revision_diaria_hoy: false muestra badge ámbar y bloquea entrar a las 4 fotos; true o ausente permite pasar', (tester) async {
      final datos = salidaJson();
      final lista = (datos['vehiculos'] as List).cast<Map<String, dynamic>>();
      lista[0] = {...lista[0], 'revision_diaria_hoy': false};
      lista[1] = {...lista[1], 'revision_diaria_hoy': true};

      final api = Api(cliente: MockClient((r) async => respuestaJson(datos)));
      final e = SalidaVehiculoEstado(api, conv: 80);
      await abrir(tester, e);

      // Vehículo 1 tiene revision_diaria_hoy == false -> muestra badge ámbar
      expect(find.byKey(const ValueKey('sv_falta_revision_1')), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('sv_falta_revision_1'))), '⚠ Falta revisión diaria hoy');
      // Vehículo 2 tiene revision_diaria_hoy == true -> no muestra badge
      expect(find.byKey(const ValueKey('sv_falta_revision_2')), findsNothing);

      // Al tocar vehículo 1, bloquea el paso con el aviso exacto y no pasa a FaseSalida.salida
      await tester.tap(find.byKey(const ValueKey('sv_carro_1')));
      await tester.pumpAndSettle();
      expect(e.fase, FaseSalida.carros);
      expect(find.text('¿A dónde va?'), findsNothing);
      expect(find.text('Debes hacer la revisión diaria de Toyota Hilux antes de marcar su salida.'), findsOneWidget);

      // Al tocar vehículo 2, permite continuar normal a tomar las 4 fotos
      await tester.tap(find.byKey(const ValueKey('sv_carro_2')));
      await tester.pumpAndSettle();
      expect(e.fase, FaseSalida.salida);
      expect(find.text('¿A dónde va?'), findsOneWidget);
    });
  });
}
