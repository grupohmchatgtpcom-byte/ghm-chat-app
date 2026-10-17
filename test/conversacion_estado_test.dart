import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  final conv = Conversacion.fromJson(conversacionJson(id: 5));

  test('carga los mensajes, marca leído y pone ✓✓ a los míos ya leídos', () async {
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({
          'ok': true,
          'mensajes': [mensajeJson(id: 10, esMio: true, usuarioId: 3), mensajeJson(id: 11)],
          'max_leido_id': 10,
          'hay_mas': true,
        });
      }
      return respuestaJson({'ok': true});
    }));
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');

    await e.cargar();

    expect(e.mensajes.map((m) => m.id), [10, 11]);
    expect(e.mensajes.first.leido, isTrue);
    expect(e.hayMas, isTrue);
    final leidos = pedidas.where((r) => r.url.path.endsWith('/ajax/leidos')).single;
    expect(leidos.bodyFields, {'conversacion_id': '5', 'mensaje_id': '11'});
  });

  test('enviar pinta YA el mensaje y lo cambia por el del servidor', () async {
    String? uuid;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/enviar')) {
        uuid = r.bodyFields['cliente_uuid'];
        return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 20, esMio: true, usuarioId: 3, contenido: r.bodyFields['contenido']!)});
      }
      return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false});
    }));
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');

    final envio = e.enviar('  hola  ');
    expect(e.mensajes.single.esProvisional, isTrue);
    expect(e.mensajes.single.contenido, 'hola');
    await envio;

    expect(e.mensajes.single.id, 20);
    expect(e.mensajes.single.estado, EstadoEnvio.enviado);
    expect(uuid, isNotNull);
  });

  test('sin red queda «fallido» y al reintentar manda el MISMO cliente_uuid', () async {
    final uuids = <String>[];
    var hayRed = false;
    final api = Api(cliente: MockClient((r) async {
      uuids.add(r.bodyFields['cliente_uuid']!);
      if (!hayRed) throw http.ClientException('sin red');
      return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 21, esMio: true, usuarioId: 3)});
    }));
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');

    await e.enviar('hola');
    expect(e.mensajes.single.estado, EstadoEnvio.fallido);

    hayRed = true;
    await e.reintentar(e.mensajes.single);
    expect(e.mensajes.single.id, 21);
    expect(uuids.toSet().length, 1, reason: 'el reintento duplicaría el mensaje en el servidor');
  });

  test('lo que trae el sondeo se suma sin duplicar y en orden', () async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');

    e.alSondear({'mensajes': [mensajeJson(id: 31), mensajeJson(id: 30)], 'max_leido_id': 0});
    e.alSondear({'mensajes': [mensajeJson(id: 31, contenido: 'editado')], 'max_leido_id': 0});

    expect(e.mensajes.map((m) => m.id), [30, 31]);
    expect(e.mensajes.last.contenido, 'editado');
    expect(e.ultimoIdServidor, 31);
  });

  group('lo que se hace con un mensaje', () {
    ConversacionEstado conMensajes(MockClient cliente, List<Map<String, dynamic>> ms) {
      final e = ConversacionEstado(Api(cliente: cliente), conv, miId: 3, miNombre: 'Yo');
      e.alSondear({'mensajes': ms, 'max_leido_id': 0});
      return e;
    }

    test('responder manda responde_a y cita al instante', () async {
      Map<String, String>? enviado;
      final e = conMensajes(MockClient((r) async {
        if (r.url.path.endsWith('/ajax/enviar')) {
          enviado = r.bodyFields;
          return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 50, esMio: true, usuarioId: 3)});
        }
        return respuestaJson({'ok': true});
      }), [mensajeJson(id: 40, contenido: '¿Llegó el pedido?')]);

      e.responderA(e.mensajes.single);
      final envio = e.enviar('Sí, ya llegó');
      expect(e.respondiendo, isNull, reason: 'el banner se quita al enviar');
      expect(e.mensajes.last.respondeInfo!.contenido, '¿Llegó el pedido?');
      await envio;

      expect(enviado!['responde_a'], '40');
    });

    test('reaccionar se ve al instante y el mismo emoji la quita', () async {
      final pedidas = <Map<String, String>>[];
      final e = conMensajes(MockClient((r) async {
        if (r.url.path.endsWith('/ajax/reaccionar')) pedidas.add(r.bodyFields);
        return respuestaJson({'ok': true});
      }), [mensajeJson(id: 40)]);
      final m = e.mensajes.single;

      await e.reaccionar(m, '👍');
      expect(m.reacciones.single.emoji, '👍');
      await e.reaccionar(m, '🔥');
      expect(m.reacciones.single.emoji, '🔥', reason: 'una reacción por persona: la cambia');
      await e.reaccionar(m, '🔥');
      expect(m.reacciones, isEmpty);
      expect(pedidas.map((p) => p['emoji']), ['👍', '🔥', '🔥']);
    });

    test('si el servidor rechaza la reacción, vuelve a como estaba', () async {
      final e = conMensajes(MockClient((_) async => respuestaJson({'error': 'Reacción no válida'}, 400)), [mensajeJson(id: 40)]);
      final m = e.mensajes.single;

      final error = await e.reaccionar(m, '👍');

      expect(error, 'Reacción no válida');
      expect(m.reacciones, isEmpty);
    });

    test('fijar y desfijar ponen y quitan la barra del fijado', () async {
      final e = conMensajes(MockClient((r) async => respuestaJson({'ok': true, 'fijado': r.bodyFields['accion'] == 'fijar'})), [mensajeJson(id: 40, contenido: 'Importante')]);
      final m = e.mensajes.single;

      await e.fijar(m);
      expect(m.fijado, isTrue);
      expect(e.fijados.single.texto, 'Importante');
      await e.fijar(m);
      expect(e.fijados, isEmpty);
    });

    test('eliminar deja el aviso de borrado', () async {
      final e = conMensajes(MockClient((_) async => respuestaJson({'ok': true})), [mensajeJson(id: 40)]);
      await e.eliminar(e.mensajes.single);
      expect(e.mensajes.single.esEliminado, isTrue);
    });

    test('reenviar manda los destinos como JSON', () async {
      Map<String, String>? enviado;
      final e = conMensajes(MockClient((r) async {
        if (r.url.path.endsWith('/ajax/reenviar_mensaje')) enviado = r.bodyFields;
        return respuestaJson({'ok': true});
      }), [mensajeJson(id: 40)]);

      expect(await e.reenviar(e.mensajes.single, [7, 9]), isNull);
      expect(enviado!['destinatarios'], '[7,9]');
      expect(await e.reenviar(e.mensajes.single, []), isNotNull);
    });

    test('al sonar el timbre se ven las reacciones y los borrados de los demás', () async {
      final e = conMensajes(MockClient((_) async => respuestaJson({
            'ok': true,
            'mensajes': [
              mensajeJson(id: 41, reacciones: [{'emoji': '❤️', 'usuario_id': 7, 'usuario_nombre': 'Ana', 'es_mio': false}]),
            ],
            'mensajes_fijados': [],
            'max_leido_id': 0,
          })), [mensajeJson(id: 40), mensajeJson(id: 41), mensajeJson(id: 42)]);
      e.cargando = false;

      await e.refrescarRecientes();

      expect(e.mensajes.firstWhere((m) => m.id == 41).reacciones.single.emoji, '❤️');
      expect(e.mensajes.firstWhere((m) => m.id == 42).esEliminado, isTrue, reason: 'el 42 ya no viene: lo borraron');
      expect(e.mensajes.firstWhere((m) => m.id == 40).esEliminado, isFalse, reason: 'el 40 es más viejo que el tramo pedido');
    });
  });
}
