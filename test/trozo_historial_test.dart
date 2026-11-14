import 'dart:async';
import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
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

  Map<String, dynamic> m(int i, {bool mio = false}) =>
      mensajeJson(id: i, contenido: 'Mensaje número $i', esMio: mio, usuarioId: mio ? 3 : 7, fecha: '2026-11-0${1 + i % 9} 08:00:00');

  Future<http.Response> responder(http.Request r) async {
    if (r.url.path.endsWith('/ajax/enviar')) {
      total++;
      return respuestaJson({'ok': true, 'mensaje': m(total, mio: true)});
    }
    if (!r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true});
    final q = r.url.queryParameters;
    pedidas.add(q);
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
}
