import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/util.dart';
import 'package:flutter_test/flutter_test.dart';

import 'apoyo.dart';

void main() {
  group('Conversacion', () {
    test('lee la fila de la lista tal como la manda el servidor', () {
      final c = Conversacion.fromJson(conversacionJson(id: 5, noLeidos: 3));
      expect(c.id, 5);
      expect(c.esGrupo, isFalse);
      expect(c.noLeidos, 3);
      expect(c.otroUsuarioId, 7);
      expect(c.fechaUltimoMensaje, DateTime(2026, 10, 17, 7, 38, 13));
    });

    test('un número que llega como texto no la rompe', () {
      final j = conversacionJson(id: 5)..['no_leidos'] = '4'..['archivado'] = 1;
      final c = Conversacion.fromJson(j);
      expect(c.noLeidos, 4);
      expect(c.archivado, isTrue);
    });
  });

  group('Mensaje', () {
    test('texto con su respuesta y sus reacciones', () {
      final m = Mensaje.fromJson(mensajeJson(
        id: 12,
        respondeInfo: {'id': 9, 'autor': 'Luis ', 'tipo': 'texto', 'contenido': '¿Llegó?'},
        reacciones: [
          {'emoji': '👍', 'usuario_id': 3, 'usuario_nombre': 'Luis', 'es_mio': true},
        ],
      ));
      expect(m.tipo, 'texto');
      expect(m.respondeInfo!.autor, 'Luis');
      expect(m.respondeA, 9);
      expect(m.reacciones.single.esMio, isTrue);
      expect(m.esSistema, isFalse);
    });

    test('foto con sus medidas', () {
      final m = Mensaje.fromJson(mensajeJson(id: 13, tipo: 'imagen', contenido: '', adjunto: {
        'id': 77, 'nombre': 'caja.jpg', 'mime': 'image/jpeg', 'tamanio': 1258291, 'ext': 'jpg', 'url': '/chat/archivo/77', 'ancho': 1200, 'alto': 1600,
      }));
      expect(m.adjunto!.esImagen, isTrue);
      expect(m.adjunto!.ancho, 1200);
      expect(m.adjunto!.tamanioLegible, '1,2 MB');
    });

    test('la ficha de un pedido trae su tipo y su número', () {
      final m = Mensaje.fromJson(mensajeJson(id: 14, tipo: 'accion', contenido: '**Pedido** 2026/0002', accion: {
        'clave': 'pedido', 'entidad_tipo': 'pedido', 'entidad_id': 3301, 'snapshot': {'folio': '2026/0002'},
      }));
      expect(m.accion!.titulo, 'Pedido');
      expect(m.accion!.entidadId, 3301);
      expect(m.esSistema, isFalse);
    });

    test('un aviso del sistema', () {
      final m = Mensaje.fromJson(mensajeJson(id: 15, tipo: 'sistema', usuarioId: 0, contenido: 'Ana creó el grupo'));
      expect(m.esSistema, isTrue);
    });

    test('el provisional tiene id negativo y va «enviando»', () {
      final m = Mensaje.provisional(idLocal: -1, usuarioId: 3, autorNombre: 'Yo', contenido: 'hola', clienteUuid: nuevoUuid());
      expect(m.esProvisional, isTrue);
      expect(m.estado, EstadoEnvio.enviando);
      expect(m.esMio, isTrue);
    });
  });

  test('Arranque: permisos, iniciales y color del perfil', () {
    final a = Arranque.fromJson({
      'ok': true,
      'usuario': {'id': 35, 'username': 'jperez', 'nombre': 'Juan Pérez'},
      'perfil': {'id': 35, 'nombre': 'Juan Pérez', 'iniciales': 'JP', 'color': '#2563eb', 'rol': 'VENDEDOR', 'cargo': null},
      'permisos': {'admin': false, 'administrar': false, 'crear_grupo': true, 'crear_privado': true},
      'herramientas_propias': ['mi_planificacion'],
      'tiempo_real': null,
      'servidor': {'ahora': '2026-10-17T10:15:00-04:00', 'zona': 'America/Caracas'},
    });
    expect(a.usuarioId, 35);
    expect(a.crearGrupo, isTrue);
    expect(a.administrar, isFalse);
    expect(a.iniciales, 'JP');
    expect(a.color, isNotNull);
    expect(a.cargo, 'VENDEDOR');
    expect(a.herramientasPropias, ['mi_planificacion']);
    expect(a.tiempoReal, isNull);
  });

  test('nuevoUuid tiene forma de UUID v4 y no se repite', () {
    final a = nuevoUuid();
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(a), isTrue);
    expect(nuevoUuid(), isNot(a));
  });

  test('inicialesDe', () {
    expect(inicialesDe('Juan Pérez'), 'JP');
    expect(inicialesDe('ana'), 'A');
    expect(inicialesDe('  '), '?');
  });
}
