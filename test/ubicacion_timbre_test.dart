import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// La ubicación en tiempo real se mueve con su propio timbre (`ubicacion` {conv, m, contenido}, 14 nov 2026): antes cada
// punto sumaba una edición de la conversación y todos los conectados del grupo recargaban la lista entera.

void main() {
  test('el timbre «ubicacion» pone al día la ubicación del chat abierto, sin pedir nada al servidor', () async {
    final pedidas = <String>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url.path);
      return respuestaJson({
        'ok': true,
        'mensajes': [
          mensajeJson(id: 9, tipo: 'ubicacion', contenido: '{"lat":9.7,"lng":-63.1,"vivo":true}'),
          mensajeJson(id: 10),
        ],
        'hay_mas': false,
        'max_leido_id': 0,
        'mensajes_fijados': [],
      });
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo', local: AlmacenEnMemoria());
    await e.cargar();
    pedidas.clear();
    var avisos = 0;
    e.addListener(() => avisos++);

    e.alMoverseUbicacion(9, '{"lat":9.8,"lng":-63.2,"vivo":true}');
    final movida = e.mensajes.firstWhere((m) => m.id == 9);
    expect(movida.contenido, contains('9.8'));
    expect(movida.editado, isFalse, reason: 'moverse no es editar');
    expect(avisos, 1);

    e.alMoverseUbicacion(10, '{"lat":1,"lng":1}');
    expect(e.mensajes.firstWhere((m) => m.id == 10).contenido, 'Hola', reason: 'solo una ubicación');
    e.alMoverseUbicacion(9, '{"lat":9.8,"lng":-63.2,"vivo":true}');
    expect(avisos, 1, reason: 'el mismo punto no repinta');
    expect(pedidas, isEmpty, reason: 'sin sondear ni recargar');
    e.dispose();
  });
}
