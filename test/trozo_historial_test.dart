import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Un chat de [total] mensajes que contesta como `ajax_mensajes`: lo último, `cursor` (los de antes) y `despues` (los de
/// después, 13 nov 2026), con su `limite` y `hay_mas` = vinieron tantos como se pidieron.
class ServidorDeMensajes {
  ServidorDeMensajes(this.total);

  int total;
  final pedidas = <Map<String, String>>[];

  /// Si está, la petición con ese `cursor` espera a que se complete.
  Completer<void>? frenoAnteriores;
  int? cursorFrenado;

  /// Si devuelve un futuro, esa petición de `ajax/mensajes` espera a que se complete (para cruzar dos peticiones).
  Future<void>? Function(Map<String, String> q)? frenar;

  /// `ajax/mensajes` falla como sin red (la petición queda contada en [pedidas]).
  bool sinRed = false;

  /// `ajax/enviar` contesta un error del servidor: el mensaje queda en rojo.
  bool fallarEnvio = false;

  Map<String, dynamic> m(int i, {bool mio = false}) =>
      mensajeJson(id: i, contenido: 'Mensaje número $i', esMio: mio, usuarioId: mio ? 3 : 7, fecha: '2026-11-0${1 + i % 9} 08:00:00');

  Future<http.Response> responder(http.Request r) async {
    if (r.url.path.endsWith('/ajax/enviar')) {
      if (fallarEnvio) return respuestaJson({'error': 'Error al guardar el mensaje'}, 500);
      total++;
      return respuestaJson({'ok': true, 'mensaje': m(total, mio: true)});
    }
    if (!r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true});
    final q = r.url.queryParameters;
    pedidas.add(q);
    if (sinRed) throw const SocketException('sin red');
    final freno = frenar?.call(q);
    if (freno != null) await freno;
    final limite = int.parse(q['limite'] ?? '40');
    final cursor = int.tryParse(q['cursor'] ?? '') ?? 0;
    final despues = int.tryParse(q['despues'] ?? '') ?? 0;
    if (cursor > 0 && cursor == cursorFrenado) await frenoAnteriores?.future;
    List<int> ids;
    if (despues > 0) {
      ids = [for (var i = despues + 1; i <= total; i++) i].take(limite).toList();
    } else {
      final hasta = cursor > 0 && cursor - 1 < total ? cursor - 1 : total;
      final todos = [for (var i = 1; i <= hasta; i++) i];
      ids = todos.length > limite ? todos.sublist(todos.length - limite) : todos;
    }
    return respuestaJson({
      'ok': true,
      'mensajes': [for (final i in ids) m(i)],
      'hay_mas': ids.length >= limite,
      'max_leido_id': 0,
      'mensajes_fijados': [],
    });
  }
}

Conversacion conv() => Conversacion.fromJson(conversacionJson(id: 5));

List<int> ids(ConversacionEstado e) => [for (final x in e.mensajes) x.id];

void main() {
  late ServidorDeMensajes s;
  late ConversacionEstado e;
  late AlmacenEnMemoria local;

  setUp(() async {
    s = ServidorDeMensajes(300);
    local = AlmacenEnMemoria();
    e = ConversacionEstado(Api(cliente: MockClient(s.responder)), conv(), miId: 3, miNombre: 'Yo', local: local);
    await e.cargar();
    s.pedidas.clear();
  });

  tearDown(() => e.dispose());

  test('saltar a un mensaje viejo trae solo su alrededor (40 y 40) y lo enseña como un trozo del historial', () async {
    expect(ids(e).first, 251, reason: 'al abrir, los últimos 50');
    expect(await e.saltarA(100), isNull);

    expect(s.pedidas, hasLength(2), reason: 'dos peticiones, no todo lo de en medio');
    expect(s.pedidas.map((q) => q['cursor'] ?? 'despues=${q['despues']}').toSet(), {'101', 'despues=100'});
    expect(ids(e).first, 61);
    expect(ids(e).last, 140);
    expect(e.historial, isTrue);
    expect(e.hayMas, isTrue);
    expect(e.ultimoIdServidor, 300, reason: 'el sondeo sigue pidiendo desde el último de verdad, no desde el trozo');
  });

  test('en el trozo, lo que llega no se pega abajo: cuenta para «ir al final» y no se guarda como lo último', () async {
    final antes = await local.leer('u3_conv_5');
    await e.saltarA(100);
    e.alSondear({
      'mensajes': [s.m(301), s.m(302, mio: true)],
    });

    expect(ids(e).last, 140, reason: 'nada después del trozo: dejaría un hueco');
    expect(e.nuevosFuera, 1, reason: 'el mío no cuenta');
    expect(e.ultimoIdServidor, 302);
    expect(await local.leer('u3_conv_5'), antes, reason: 'lo guardado sigue siendo lo último, no el trozo');
  });

  test('bajar hasta el fondo trae lo que sigue, de 50 en 50, hasta empalmar con lo último', () async {
    await e.saltarA(100);
    s.total = 305;
    e.alSondear({
      'mensajes': [for (var i = 301; i <= 305; i++) s.m(i)],
    });
    expect(e.nuevosFuera, 5);

    var vueltas = 0;
    while (e.historial && vueltas++ < 10) {
      await e.cargarPosteriores();
    }

    expect(e.historial, isFalse);
    expect(e.nuevosFuera, 0);
    expect(ids(e), [for (var i = 61; i <= 305; i++) i], reason: 'seguido, sin huecos ni repetidos');
    expect(s.pedidas.where((q) => q['despues'] != null).map((q) => q['despues']), ['100', '140', '190', '240', '290']);
  });

  test('«ir al final» vuelve a lo último y deja de ser un trozo', () async {
    await e.saltarA(100);
    s.pedidas.clear();
    final vuelta = e.volverALoReciente();
    expect(e.historial, isFalse);
    expect(e.volviendo, isTrue, reason: 'el botón enseña que está en ello');
    await vuelta;

    expect(e.volviendo, isFalse);
    expect(s.pedidas.single['cursor'], isNull);
    expect(s.pedidas.single['despues'], isNull);
    expect(ids(e).first, 251);
    expect(ids(e).last, 300);
  });

  test('mandar algo desde el trozo vuelve antes a lo último, y lo mandado queda abajo de todo', () async {
    await e.saltarA(100);
    await e.enviar('Ya llegué');
    await pumpEventQueue();

    expect(e.historial, isFalse);
    expect(e.mensajes.last.contenido, 'Mensaje número 301', reason: 'el real que contestó el servidor');
    expect(ids(e).where((i) => i < 200), isEmpty, reason: 'ya no queda nada del trozo viejo');
    expect(e.mensajes.where((m) => m.esProvisional), isEmpty);
  });

  test('saltar cerca del final no es un trozo: lo de después llega hasta lo último', () async {
    expect(await e.saltarA(100), isNull);
    expect(e.historial, isTrue);
    s.pedidas.clear();
    expect(await e.saltarA(120), isNull);
    expect(s.pedidas, isEmpty, reason: 'ya está en la lista: no pide nada');
    expect(await e.saltarA(280), isNull);
    expect(e.historial, isFalse, reason: 'lo de después (281..300) son 20 de 40: llega hasta lo último');
    expect(ids(e).first, 241);
    expect(ids(e).last, 300);
    expect(e.ultimoIdServidor, 300);
  });

  test('un mensaje que ya no existe se dice', () async {
    s.total = 50;
    expect(await e.saltarA(999), 'Ese mensaje ya no está en el chat.');
    expect(e.historial, isFalse);
  });

  test('en el trozo, refrescar pone al día los últimos 50 DEL TROZO, no los del chat', () async {
    await e.saltarA(100);
    s.pedidas.clear();
    await e.refrescarRecientes();
    expect(s.pedidas.single['cursor'], '141');
    expect(ids(e).first, 61);
    expect(ids(e).last, 140);
  });

  test('lo que llega tarde de una lista que ya se reemplazó no se pega', () async {
    s.frenoAnteriores = Completer<void>();
    s.cursorFrenado = 251;
    final anteriores = e.cargarAnteriores();
    await pumpEventQueue();
    expect(await e.saltarA(100), isNull);
    s.frenoAnteriores!.complete();
    await anteriores;

    expect(ids(e).first, 61, reason: 'los 201..250 eran de la lista de antes');
    expect(ids(e).last, 140);
    expect(jsonEncode(ids(e)), jsonEncode([for (var i = 61; i <= 140; i++) i]));
  });

  // Lo que encontró la revisión del 14 nov 2026.

  bool esLaDeLoUltimo(Map<String, String> q) => !q.containsKey('cursor') && !q.containsKey('despues');

  test('sin red en los bordes del trozo, la siguiente tanda espera: no se pide en cada repintado', () async {
    await e.saltarA(100);
    s.pedidas.clear();
    s.sinRed = true;
    await e.cargarPosteriores();
    await e.cargarPosteriores();
    await e.cargarPosteriores();
    expect(s.pedidas.where((q) => q.containsKey('despues')).length, 1, reason: 'abajo');
    await e.cargarAnteriores();
    await e.cargarAnteriores();
    expect(s.pedidas.where((q) => q.containsKey('cursor')).length, 1, reason: 'arriba');
  });

  test('refrescar el trozo no da por borrado lo que bajó una tanda mientras iba', () async {
    await e.saltarA(100);
    final freno = Completer<void>();
    s.frenar = (q) => q['cursor'] == '141' ? freno.future : null;
    final refresco = e.refrescarRecientes();
    await pumpEventQueue();
    await e.cargarPosteriores();
    expect(ids(e).last, 190, reason: 'la tanda 141..190');
    freno.complete();
    await refresco;
    expect(e.mensajes.where((m) => m.id > 140 && m.esEliminado), isEmpty);
  });

  test('mientras se vuelve a lo último no se piden tandas de arriba: irían encima de lo último', () async {
    await e.saltarA(100);
    final freno = Completer<void>();
    s.frenar = (q) => esLaDeLoUltimo(q) ? freno.future : null;
    final vuelta = e.volverALoReciente();
    await pumpEventQueue();
    expect(e.volviendo, isTrue);
    s.pedidas.clear();
    await e.cargarAnteriores();
    expect(s.pedidas, isEmpty);
    freno.complete();
    await vuelta;
    expect(jsonEncode(ids(e)), jsonEncode([for (var i = 251; i <= 300; i++) i]));
  });

  test('lo que se manda mientras se vuelve no guarda el trozo como si fuera lo último', () async {
    await e.saltarA(100);
    final antes = await local.leer('u3_conv_5');
    final freno = Completer<void>();
    s.frenar = (q) => esLaDeLoUltimo(q) ? freno.future : null;
    final envio = e.enviar('ok');
    await pumpEventQueue();
    expect(await local.leer('u3_conv_5'), antes, reason: 'mientras se vuelve, lo guardado sigue siendo lo último de antes');
    freno.complete();
    await envio;
    await pumpEventQueue();
    final guardado = [for (final x in jsonDecode((await local.leer('u3_conv_5'))!) as List) (x as Map)['id']];
    expect(guardado.first, 252);
    expect(guardado.last, 301);
  });

  test('un salto hecho mientras termina de cargar la apertura no lo pisa la carga', () async {
    final s2 = ServidorDeMensajes(300);
    final freno = Completer<void>();
    s2.frenar = (q) => esLaDeLoUltimo(q) ? freno.future : null;
    final e2 = ConversacionEstado(Api(cliente: MockClient(s2.responder)), conv(), miId: 3, miNombre: 'Yo', local: AlmacenEnMemoria());
    final carga = e2.cargar();
    await pumpEventQueue();
    expect(await e2.saltarA(100), isNull);
    freno.complete();
    await carga;
    expect(e2.historial, isTrue);
    expect(ids(e2).first, 61);
    expect(ids(e2).last, 140);
    e2.dispose();
  });

  test('«Reintentar» desde el trozo vuelve a lo último: lo confirmado queda abajo de todo', () async {
    s.fallarEnvio = true;
    await e.enviar('hola');
    final rojo = e.mensajes.last;
    expect(rojo.estado, EstadoEnvio.fallido);
    await e.saltarA(100);
    s.fallarEnvio = false;
    await e.reintentar(rojo);
    await pumpEventQueue();
    expect(e.historial, isFalse);
    expect(ids(e).last, 301);
    expect(e.mensajes.where((m) => m.esProvisional), isEmpty);
  });
}
