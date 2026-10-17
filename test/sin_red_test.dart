import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Un servidor que se puede «apagar»: sin red, cada petición falla como en la calle.
class _Red {
  bool hay = true;
  final enviados = <Map<String, String>>[];
  int siguienteId = 100;

  MockClient cliente({Map<String, dynamic>? conversaciones}) => MockClient((r) async {
        if (!hay) throw http.ClientException('sin red');
        if (r.url.path.endsWith('/ajax/enviar')) {
          enviados.add(r.bodyFields);
          return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: siguienteId++, esMio: true, usuarioId: 3, contenido: r.bodyFields['contenido']!)});
        }
        if (r.url.path.endsWith('/ajax/conversaciones') || r.url.path.endsWith('/ajax/poll')) {
          return respuestaJson(conversaciones ?? {'ok': true, 'conversaciones': [conversacionJson(id: 5)]});
        }
        if (r.url.path.endsWith('/ajax/mensajes')) {
          return respuestaJson({'ok': true, 'mensajes': [mensajeJson(id: 10)], 'mensajes_fijados': [], 'max_leido_id': 0, 'hay_mas': false});
        }
        return respuestaJson({'ok': true, 'carpetas': []});
      });
}

void main() {
  final conv = Conversacion.fromJson(conversacionJson(id: 5));

  test('sin red, lo escrito queda en la cola del teléfono y sale solo al volver la señal, sin duplicarse', () async {
    final red = _Red();
    final api = Api(cliente: red.cliente());
    final local = AlmacenEnMemoria();
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: local, miId: 3);
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', local: local, cola: chats.cola);
    chats.abrir(e);

    red.hay = false;
    await e.enviar('Voy saliendo del cliente');

    expect(e.mensajes.last.estado, EstadoEnvio.enCola);
    expect(chats.cola.pendientes.single.contenido, 'Voy saliendo del cliente');
    expect(local.datos['u3_cola'], contains('Voy saliendo del cliente'), reason: 'si se cierra la app, la cola tiene que seguir ahí');
    final uuid = chats.cola.pendientes.single.clienteUuid;

    red.hay = true;
    await chats.vaciarCola();

    expect(chats.cola.pendientes, isEmpty);
    expect(red.enviados.single['cliente_uuid'], uuid, reason: 'el reintento lleva el mismo identificador: no se duplica');
    expect(e.mensajes.where((m) => m.esProvisional), isEmpty, reason: 'el provisional se cambia por el real');
    expect(e.mensajes.last.contenido, 'Voy saliendo del cliente');
    chats.dispose();
  });

  test('la cola guardada sobrevive a cerrar la app y se vuelve a mandar con el MISMO cliente_uuid', () async {
    final red = _Red();
    final local = AlmacenEnMemoria()
      ..datos['u3_cola'] = jsonEncode([
        {'conv': 5, 'contenido': 'Pendiente de ayer', 'cliente_uuid': 'uuid-fijo-1', 'responde_a': null, 'fecha': '2026-10-16T18:00:00'},
      ]);
    final chats = ChatsEstado(Api(cliente: red.cliente()), observarCicloDeVida: false, local: local, miId: 3);

    await chats.cargar();
    for (var i = 0; i < 100 && chats.cola.pendientes.isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(red.enviados.single['cliente_uuid'], 'uuid-fijo-1');
    expect(chats.cola.pendientes, isEmpty);
    chats.dispose();
  });

  test('un rechazo del servidor sale de la cola y queda en rojo', () async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/enviar')) return respuestaJson({'error': 'No perteneces a esta conversación'}, 403);
      return respuestaJson({'ok': true});
    }));
    final cola = ColaEnvio(api, AlmacenEnMemoria(), 3);
    await cola.agregar(Pendiente(conv: 5, contenido: 'hola', clienteUuid: 'u-1', fecha: DateTime.now()));
    String? rechazo;

    await cola.vaciar(alRechazar: (p, error) => rechazo = error);

    expect(cola.pendientes, isEmpty);
    expect(rechazo, 'No perteneces a esta conversación');
  });

  test('sin red, el chat abre con lo guardado y sin error a la vista', () async {
    final red = _Red()..hay = false;
    final local = AlmacenEnMemoria()
      ..datos['u3_conv_5'] = jsonEncode([mensajeJson(id: 7, contenido: 'Lo de ayer')]);
    final e = ConversacionEstado(Api(cliente: red.cliente()), conv, miId: 3, miNombre: 'Yo', local: local);

    await e.cargar();

    expect(e.mensajes.single.contenido, 'Lo de ayer');
    expect(e.error, isNull);
  });

  test('sin red, la lista sale con lo guardado', () async {
    final red = _Red()..hay = false;
    final local = AlmacenEnMemoria()
      ..datos['u3_lista'] = jsonEncode([conversacionJson(id: 5, titulo: 'Guardado'), conversacionJson(id: 6)]);
    final chats = ChatsEstado(Api(cliente: red.cliente()), observarCicloDeVida: false, local: local, miId: 3);

    await chats.cargar();

    expect(chats.conversaciones.map((c) => c.titulo), contains('Guardado'));
    expect(chats.error, 'Sin conexión');
    chats.dispose();
  });

  test('con sesión guardada la app entra YA, aunque no haya red; al salir se borra todo', () async {
    final red = _Red()..hay = false;
    final local = AlmacenEnMemoria()
      ..datos['arranque'] = jsonEncode({
        'ok': true,
        'usuario': {'id': 3, 'username': 'yo', 'nombre': 'Yo'},
        'perfil': {},
        'permisos': {},
        'herramientas_propias': [],
        'tiempo_real': null,
        'servidor': {},
      })
      ..datos['u3_lista'] = '[]';
    final estado = AppEstado(api: Api(cliente: red.cliente()), almacen: AlmacenFalso('ghmc_x'), local: local);

    await estado.iniciar();
    expect(estado.fase, Fase.lista);
    expect(estado.arranque!.usuarioId, 3);

    await estado.cerrarSesion();
    expect(local.datos, isEmpty, reason: 'un teléfono que cambia de manos no enseña los chats del anterior');
    expect(estado.fase, Fase.sinSesion);
  });
}
