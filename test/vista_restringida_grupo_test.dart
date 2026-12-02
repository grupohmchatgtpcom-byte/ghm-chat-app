import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/visibilidad_grupo.dart';
import 'package:chat_ghm/ui/menu_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

class _MemoriaLocal implements AlmacenLocal {
  final Map<String, String> datos = {};

  @override
  Future<String?> leer(String clave) async => datos[clave];

  @override
  Future<void> guardar(String clave, String valor) async => datos[clave] = valor;

  @override
  Future<void> borrarTodo() async => datos.clear();
}

void main() {
  test('modelos Conversacion, MiembroGrupo y DetalleChat leen y persisten vista restringida', () {
    final c = Conversacion.fromJson({...conversacionJson(id: 9, tipo: 'grupo'), 'mi_vista_restringida': true});
    expect(c.miVistaRestringida, isTrue);
    expect(c.toJson()['mi_vista_restringida'], isTrue);

    final d = DetalleChat.fromJson({
      'id': 9,
      'tipo': 'grupo',
      'titulo': 'Ventas',
      'vista_restringida': 1,
      'mi_vista_restringida': 0,
      'puede_configurar_vista': true,
      'creado_por': 12,
      'miembros': [
        {'usuario_id': 12, 'nombre_display': 'Jefe', 'rol_grupo': 'miembro', 'es_dueno': true, 'solo_propios': false},
        {'usuario_id': 20, 'nombre_display': 'Vendedor', 'rol_grupo': 'miembro', 'es_dueno': false, 'solo_propios': true},
      ],
    });
    expect(d.vistaRestringida, isTrue);
    expect(d.miVistaRestringida, isFalse);
    expect(d.puedeConfigurarVista, isTrue);
    expect(d.creadoPor, 12);
    expect(d.miembros.first.esDueno, isTrue);
    expect(d.miembros.last.esDueno, isFalse);
    expect(d.miembros.last.soloPropios, isTrue);
  });

  test('ConversacionEstado descarta cache no restringida, evita delta_desde y recarga al cambiar en sondeo', () async {
    final mem = _MemoriaLocal();
    await mem.guardar('u3_conv_9', jsonEncode([mensajeJson(id: 10, usuarioId: 99, contenido: 'Secreto ajeno')]));
    await mem.guardar('u3_conv_9_ed', '2');
    await mem.guardar('u3_conv_9_vr', '0');

    final pedidas = <http.Request>[];
    var restringidoServidor = true;
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({
          'ok': true,
          'mi_vista_restringida': restringidoServidor,
          'ediciones': 3,
          'mensajes': restringidoServidor
              ? [mensajeJson(id: 15, esMio: true, usuarioId: 3, contenido: 'Mío')]
              : [
                  mensajeJson(id: 10, usuarioId: 99, contenido: 'Secreto ajeno'),
                  mensajeJson(id: 15, esMio: true, usuarioId: 3, contenido: 'Mío'),
                ],
          'max_leido_id': 15,
          'hay_mas': false,
        });
      }
      return respuestaJson({'ok': true});
    }));

    final conv = Conversacion.fromJson({...conversacionJson(id: 9, tipo: 'grupo'), 'mi_vista_restringida': true});
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', local: mem);

    await e.cargar();

    final primera = pedidas.firstWhere((r) => r.url.path.endsWith('/ajax/mensajes'));
    expect(primera.url.queryParameters.containsKey('delta_desde'), isFalse, reason: 'no debe pedir delta si cambió el modo de vista');
    expect(e.mensajes.map((m) => m.id), [15]);
    expect(await mem.leer('u3_conv_9_vr'), '1');

    // Ahora el administrador libera la vista en vivo durante el sondeo.
    restringidoServidor = false;
    e.alSondear({'mi_vista_restringida': false, 'ediciones': 3, 'mensajes': <dynamic>[]});
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(e.miVistaRestringida, isFalse);
    expect(e.mensajes.map((m) => m.id), [10, 15]);
    expect(await mem.leer('u3_conv_9_vr'), '0');
  });

  test('ConversacionEstado repite carga completa si pidio delta_desde y el servidor informa cambio en mi_vista_restringida', () async {
    final mem = _MemoriaLocal();
    await mem.guardar('u3_conv_9', jsonEncode([mensajeJson(id: 10, usuarioId: 99, contenido: 'Ajeno viejo')]));
    await mem.guardar('u3_conv_9_ed', '1');
    await mem.guardar('u3_conv_9_vr', '0');

    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/ajax/mensajes')) {
        final esDelta = r.url.queryParameters.containsKey('delta_desde');
        return respuestaJson({
          'ok': true,
          'delta': esDelta,
          'mi_vista_restringida': true,
          'ediciones': 2,
          'mensajes': esDelta ? <dynamic>[] : [mensajeJson(id: 12, esMio: true, usuarioId: 3, contenido: 'Solo mío')],
          'max_leido_id': 12,
          'hay_mas': false,
        });
      }
      return respuestaJson({'ok': true});
    }));

    final conv = Conversacion.fromJson({...conversacionJson(id: 9, tipo: 'grupo'), 'mi_vista_restringida': false});
    final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', local: mem);

    await e.cargar();

    final llamadasMensajes = pedidas.where((r) => r.url.path.endsWith('/ajax/mensajes')).toList();
    expect(llamadasMensajes.length, 2);
    expect(llamadasMensajes.first.url.queryParameters.containsKey('delta_desde'), isTrue);
    expect(llamadasMensajes.last.url.queryParameters.containsKey('delta_desde'), isFalse);
    expect(e.miVistaRestringida, isTrue);
    expect(e.mensajes.map((m) => m.id), [12]);
  });

  testWidgets('menu de mensaje oculta Fijar cuando miVistaRestringida es true', (tester) async {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    final conv = Conversacion.fromJson({...conversacionJson(id: 9, tipo: 'grupo'), 'mi_vista_restringida': true});
    final estado = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
    estado.alSondear({'mi_vista_restringida': true, 'mensajes': [mensajeJson(id: 40, esMio: true, usuarioId: 3, contenido: 'Hola')], 'max_leido_id': 0});

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => mostrarMenuMensaje(context, mensaje: estado.mensajes.single, estado: estado, puedeBorrar: false, destinos: const []),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Responder'), findsOneWidget);
    expect(find.text('Fijar'), findsNothing);
    expect(find.text('Desfijar'), findsNothing);
  });

  testWidgets('VisibilidadGrupoPantalla muestra dueno fijo, filtra miembros y envia cambios individuales y masivos', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);

    final posts = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/grupos')) {
        posts.add(r.bodyFields);
        if (r.bodyFields['aplicar_a_todos'] == 'restringir') {
          return respuestaJson({'ok': true, 'conversacion_id': 9, 'vista_restringida': true, 'restringidos': [20, 21]});
        }
        if (r.bodyFields['usuario_id'] == '20') {
          final rest = r.bodyFields['solo_propios'] == '1';
          return respuestaJson({'ok': true, 'conversacion_id': 9, 'vista_restringida': false, 'restringidos': rest ? [20] : <int>[]});
        }
        return respuestaJson({'ok': true, 'conversacion_id': 9, 'vista_restringida': r.bodyFields['vista_restringida'] == '1', 'restringidos': <int>[]});
      }
      return respuestaJson({'ok': true});
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false, miId: 1);
    addTearDown(chats.dispose);

    final miembros = [
      MiembroGrupo(id: 1, nombre: 'Admin Dueño', cargo: 'Gerente', correo: '', rolGrupo: 'propietario', esYo: true, enLinea: true, esDuenoServidor: true),
      MiembroGrupo(id: 20, nombre: 'Carlos Pérez', cargo: 'Vendedor', correo: '', rolGrupo: 'miembro', esYo: false, enLinea: false, soloPropios: false),
      MiembroGrupo(id: 21, nombre: 'Lucía Gómez', cargo: 'Caja', correo: '', rolGrupo: 'miembro', esYo: false, enLinea: true, soloPropios: false),
    ];

    await tester.pumpWidget(MaterialApp(
      home: VisibilidadGrupoPantalla(
        chats: chats,
        conv: 9,
        vistaRestringidaInicial: false,
        miembros: miembros,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Dueño · Ve todo'), findsOneWidget);
    expect(find.textContaining('👁️ Ve todos los mensajes'), findsNWidgets(2));

    // Cambio individual sobre Carlos Pérez (sin tilde en el buscador).
    await tester.enterText(find.byKey(const ValueKey('buscar_miembros_visibilidad')), 'perez');
    await tester.pumpAndSettle();
    expect(find.text('Carlos Pérez'), findsOneWidget);
    expect(find.text('Lucía Gómez'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('miembro_visibilidad_20')));
    await tester.pumpAndSettle();
    expect(posts.last['accion'], 'visibilidad');
    expect(posts.last['usuario_id'], '20');
    expect(posts.last['solo_propios'], '1');
    expect(find.textContaining('🔒 Solo suyos, respuestas y @'), findsOneWidget);

    // Acción rápida masiva.
    await tester.tap(find.byKey(const ValueKey('btn_restringir_todos')));
    await tester.pumpAndSettle();
    expect(posts.last['aplicar_a_todos'], 'restringir');
    expect(posts.last['vista_restringida'], '1');
  });
}
