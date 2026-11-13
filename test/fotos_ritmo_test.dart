import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/fotos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Un JPEG de mentira (solo hace falta que empiece como uno).
http.Response jpeg() => http.Response.bytes(const [0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70, 0, 1], 200, headers: {'content-type': 'image/jpeg'});

/// Deja correr lo pendiente (lecturas y escrituras de archivos incluidas).
Future<void> esperar([int veces = 30]) async {
  for (var i = 0; i < veces; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// Espera a que se cumpla [listo], con tope: escribir una foto en el disco va por el reloj de verdad, y con el equipo
/// ocupado (toda la suite a la vez) tarda más que los 60 ms de [esperar].
Future<void> hasta(bool Function() listo, {int veces = 400}) async {
  for (var i = 0; i < veces && !listo(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// Las fotos de perfil tardaban minutos en salir (29 oct 2026): el mapa vivía solo en memoria y se pedía tras el primer
/// sondeo, y las descargas que fallaban salían todas a la vez y se rendían al quinto intento.
void main() {
  late Directory dir;

  setUp(() async {
    FotosDeGente.instancia.reiniciar();
    CacheFotos.reiniciarParaPruebas();
    dir = await Directory.systemTemp.createTemp('fotos_ritmo');
    CacheFotos.carpetaDePrueba = dir;
  });

  tearDown(() async {
    CacheFotos.api = null;
    CacheFotos.carpetaDePrueba = null;
    CacheFotos.reiniciarParaPruebas();
    CacheFotos.pausas = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 15),
      Duration(seconds: 30),
      Duration(seconds: 60),
    ];
    FotosDeGente.instancia.reiniciar();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('al entrar, el mapa guardado y la foto propia salen al instante; luego manda el del servidor y se guarda', () async {
    final local = AlmacenEnMemoria();
    await local.guardar('u3_fotos_gente', jsonEncode({'fotos': {'7': '/uploads/media/1_ana.jpg'}}));
    final respuesta = Completer<http.Response>();
    final api = Api(cliente: MockClient((r) => respuesta.future));
    final f = FotosDeGente.instancia;

    final arranque = f.arrancar(api, local: local, miId: 3, propia: '/uploads/media/3_yo.jpg');
    await esperar(5);
    expect(f.de(7), '/uploads/media/1_ana.jpg', reason: 'la guardada, sin esperar al servidor');
    expect(f.de(3), '/uploads/media/3_yo.jpg', reason: 'la propia, del arranque');

    respuesta.complete(respuestaJson({'ok': true, 'firma': '9', 'fotos': {'7': '/uploads/media/2_ana_nueva.jpg', '3': '/uploads/media/3_yo.jpg'}}));
    await arranque;
    await esperar(5);
    expect(f.de(7), '/uploads/media/2_ana_nueva.jpg', reason: 'la del servidor manda');
    final guardado = jsonDecode((await local.leer('u3_fotos_gente'))!) as Map<String, dynamic>;
    expect((guardado['fotos'] as Map)['7'], '/uploads/media/2_ana_nueva.jpg', reason: 'para la próxima vez');
  });

  test('una respuesta sin mapa no borra el guardado', () async {
    final local = AlmacenEnMemoria();
    await local.guardar('u3_fotos_gente', jsonEncode({'fotos': {'7': '/uploads/media/1_ana.jpg'}}));
    final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'error': 'Sin acceso'})));
    await FotosDeGente.instancia.arrancar(api, local: local, miId: 3);
    expect(FotosDeGente.instancia.de(7), '/uploads/media/1_ana.jpg');
  });

  test('la foto que se baja LLEGA a quien la pidió (antes su futuro se esperaba a sí mismo y no acababa nunca)', () async {
    CacheFotos.api = Api(cliente: MockClient((r) async => jpeg()));
    final f = await CacheFotos.archivo('/uploads/media/llega.jpg').timeout(const Duration(seconds: 5));
    expect(f, isNotNull);
    expect(await f!.exists(), isTrue);
    expect(CacheFotos.yaBajada('/uploads/media/llega.jpg')?.path, f.path);
    // La segunda vez, al instante y sin pedirla.
    expect(await CacheFotos.archivo('/uploads/media/llega.jpg').timeout(const Duration(seconds: 1)), isNotNull);
  });

  test('se bajan de tres en tres, y lo que ya está en el teléfono sale sin esperar turno', () async {
    final pendientes = <Completer<http.Response>>[];
    CacheFotos.api = Api(cliente: MockClient((r) {
      final c = Completer<http.Response>();
      pendientes.add(c);
      return c.future;
    }));
    await File('${dir.path}/${CacheFotos.nombreDe('/uploads/media/ya.jpg')}').writeAsBytes(jpeg().bodyBytes);

    final futuros = [for (var i = 1; i <= 5; i++) CacheFotos.archivo('/uploads/media/$i.jpg')];
    await esperar();
    expect(pendientes, hasLength(3), reason: 'tres a la vez');
    expect(CacheFotos.bajandoAhora, 3);
    expect(await CacheFotos.archivo('/uploads/media/ya.jpg'), isNotNull, reason: 'la guardada no hace cola');

    pendientes[0].complete(jpeg());
    await hasta(() => pendientes.length >= 4);
    expect(pendientes, hasLength(4), reason: 'al llegar una, sale la siguiente');

    // Hasta que salgan las cinco y todas tengan respuesta: la quinta sale cuando se guarda otra.
    for (var i = 0; i < 400 && (pendientes.length < 5 || pendientes.any((c) => !c.isCompleted)); i++) {
      for (final c in pendientes.where((c) => !c.isCompleted).toList()) {
        c.complete(jpeg());
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final archivos = await Future.wait(futuros);
    expect(archivos.every((a) => a != null), isTrue);
    expect(pendientes, hasLength(5));
    expect(CacheFotos.bajandoAhora, 0);
  });

  test('tras un fallo, la siguiente espera la pausa; la que llega avisa a las demás para que lo intenten ya', () async {
    CacheFotos.pausas = const [Duration(milliseconds: 300)];
    var n = 0;
    CacheFotos.api = Api(cliente: MockClient((r) async {
      n++;
      if (n == 1) return http.Response('<!DOCTYPE html><html>Verificando</html>', 200, headers: {'content-type': 'text/html'});
      return jpeg();
    }));
    var avisos = 0;
    void oir() => avisos++;
    CacheFotos.otraVez.addListener(oir);
    addTearDown(() => CacheFotos.otraVez.removeListener(oir));

    expect(await CacheFotos.archivo('/uploads/media/a.jpg'), isNull);
    expect(CacheFotos.fallos['/uploads/media/a.jpg'], contains('verificando'), reason: 'el Perfil dice por qué');

    final reloj = Stopwatch()..start();
    expect(await CacheFotos.archivo('/uploads/media/b.jpg'), isNotNull);
    expect(reloj.elapsedMilliseconds, greaterThanOrEqualTo(250), reason: 'esperó la pausa del fallo');
    expect(avisos, 1, reason: 'llegó una tras el fallo: las que faltan lo intentan ya');

    expect(await CacheFotos.archivo('/uploads/media/a.jpg'), isNotNull);
    expect(CacheFotos.fallos, isEmpty);
  });

  test('una que ya no existe (404) no frena a las demás', () async {
    CacheFotos.pausas = const [Duration(seconds: 30)];
    CacheFotos.api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/borrada.jpg')) return http.Response('No existe', 404);
      return jpeg();
    }));
    expect(await CacheFotos.archivo('/uploads/media/borrada.jpg'), isNull);
    final reloj = Stopwatch()..start();
    expect(await CacheFotos.archivo('/uploads/media/otra.jpg'), isNotNull);
    expect(reloj.elapsed, lessThan(const Duration(seconds: 5)), reason: 'sin pausa');
  });

  test('si el servidor vuelve a contestar, las que fallaron se piden ya (una vez cada 20 s como mucho)', () async {
    CacheFotos.pausas = const [Duration(seconds: 30)];
    CacheFotos.api = Api(cliente: MockClient((r) async => http.Response('<!DOCTYPE html><html>Verificando</html>', 200, headers: {'content-type': 'text/html'})));
    var avisos = 0;
    void oir() => avisos++;
    CacheFotos.otraVez.addListener(oir);
    addTearDown(() => CacheFotos.otraVez.removeListener(oir));

    CacheFotos.redOk();
    expect(avisos, 0, reason: 'sin fallos no hay nada que reintentar');
    expect(await CacheFotos.archivo('/uploads/media/a.jpg'), isNull);
    CacheFotos.redOk();
    expect(avisos, 1);
    CacheFotos.redOk();
    expect(avisos, 1, reason: 'no más de una vez cada 20 s');
  });
}
