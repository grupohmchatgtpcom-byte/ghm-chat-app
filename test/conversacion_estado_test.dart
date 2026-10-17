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
}
