import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/comentarios_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/ui/escribiendo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Las menciones como la web (24 oct 2026): las de los comentarios de las fichas también cuentan en el botón «@», y
/// la burbuja de los tres puntos de «escribiendo».
void main() {
  test('las menciones de los comentarios cuentan en el botón «@» y se quitan al abrir la ficha', () async {
    final api = Api(cliente: MockClient((r) async {
      final accion = r.url.queryParameters['accion'] ?? r.bodyFields['accion'];
      if (accion == 'miembros') return respuestaJson({'ok': true, 'miembros': []});
      if (accion == 'pendientes') {
        return respuestaJson({
          'ok': true,
          'pendientes': [12],
          'comentarios': [
            {'mensaje_id': 40, 'tipo': 'pedido', 'entidad': 7, 'n': 2},
          ],
        });
      }
      return respuestaJson({'ok': true, 'marcadas': 1, 'quedan': 2});
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo')), miId: 3, miNombre: 'Yo');
    final avisos = <int>[];
    e.alCambiarMenciones = avisos.add;
    await e.cargarMenciones();

    expect(e.totalMenciones, 3, reason: 'una en un mensaje y dos en los comentarios del pedido');
    expect(e.mencionesComentarios.single.mensajeId, 40);
    expect(avisos.last, 3, reason: 'la lista se pone al día');

    await e.marcarMencionesVistas([12]);
    expect(e.totalMenciones, 2);
    e.comentariosVistos('pedido', 7);
    expect(e.totalMenciones, 0);
    expect(avisos.last, 0);
  });

  test('en un privado solo se piden si la lista dice que hay (las de los comentarios), y se repiden si trae más', () async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      return respuestaJson({
        'ok': true,
        'pendientes': [99],
        'comentarios': [
          {'mensaje_id': 0, 'tipo': 'cobro', 'entidad': 4, 'n': 1},
        ],
      });
    }));
    final e = ConversacionEstado(api, Conversacion.fromJson({...conversacionJson(id: 8), 'menciones': 1}), miId: 3, miNombre: 'Yo');
    await e.cargarMenciones();
    expect(pedidos.map((r) => r.url.queryParameters['accion']), ['pendientes'], reason: 'sin la lista de miembros fuera de un grupo');
    expect(e.mencionesPendientes, isEmpty, reason: 'en un privado no hay menciones en mensajes');
    expect(e.totalMenciones, 1);

    e.siLaListaTraeMas(1);
    await Future<void>.delayed(Duration.zero);
    expect(pedidos, hasLength(1), reason: 'la lista dice las mismas: no se pide');
    e.siLaListaTraeMas(2);
    await Future<void>.delayed(Duration.zero);
    expect(pedidos, hasLength(2), reason: 'una mención nueva en un comentario no trae mensaje');
  });

  test('los comentarios de una ficha piden una vez a quién se puede mencionar', () async {
    final consultas = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      consultas.add(r.url.queryParameters);
      return respuestaJson({
        'success': true,
        'yo': 3,
        'documento': {'tipo': 'pedido', 'id': 77, 'ficha': null},
        'hilos': [],
        if (r.url.queryParameters['personas'] == '1')
          'personas': [
            {'id': 3, 'nombre': 'Yo Mismo', 'cargo': ''},
            {'id': 9, 'nombre': 'Ana Pérez', 'cargo': 'Almacén'},
          ],
      });
    }));
    final h = HiloEstado(api: api, tipo: 'pedido', entidad: 77);
    await h.cargar();
    expect(h.nombres, ['Yo Mismo', 'Ana Pérez']);
    expect(h.personas.where((p) => p.yo).single.id, 3);
    await h.cargar(callado: true);
    expect(consultas.map((q) => q['personas']), ['1', null], reason: 'la lista se pide una vez');
    expect(h.nombres, hasLength(2), reason: 'y se conserva');
    h.dispose();
  });

  testWidgets('la burbuja de «escribiendo»: tres puntos y, en un grupo, quién', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: BurbujaEscribiendo(quien: 'Ana')))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ana'), findsOneWidget);
    expect(find.bySemanticsLabel('Ana está escribiendo'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: BurbujaEscribiendo()))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ana'), findsNothing, reason: 'en un privado, solo los puntos');
    // La animación va en bucle: se quita antes de terminar para que no quede un reloj vivo.
    await tester.pumpWidget(const SizedBox());
  });
}
