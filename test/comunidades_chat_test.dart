import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/comunidad.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/caja_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  test('modelos Comunidad, GrupoDisponibleComunidad y campos de comunidad en Conversacion', () {
    final c = Comunidad.fromJson({
      'id': 7,
      'nombre': 'Tiendas Anzoátegui',
      'descripcion': 'Comunicados y grupos de tiendas',
      'icono': '🏪',
      'orden': 1,
      'avisos_conv_id': 90,
      'grupos': [10, 11],
      'mis_grupos': [10],
      'total_grupos': 2,
    });
    expect(c.id, 7);
    expect(c.icono, '🏪');
    expect(c.avisosConvId, 90);
    expect(c.todosLosIds, {90, 10, 11});
    expect(Comunidad.fromJson(c.toJson()).nombre, 'Tiendas Anzoátegui');

    final g = GrupoDisponibleComunidad.fromJson({
      'id': 12,
      'nombre': 'Marketing',
      'descripcion': '',
      'miembros': 5,
      'en_esta': false,
      'comunidad_id': 9,
      'comunidad_nombre': 'Comercial',
    });
    expect(g.enOtraComunidad, isTrue);

    final convAvisos = Conversacion.fromJson({
      ...conversacionJson(id: 90, titulo: 'Avisos · Tiendas', tipo: 'grupo'),
      'solo_admins_escriben': true,
      'puede_escribir': false,
      'comunidad_id': 7,
      'es_avisos_comunidad': true,
    });
    expect(convAvisos.soloAdminsEscriben, isTrue);
    expect(convAvisos.puedeEscribir, isFalse);
    expect(convAvisos.comunidadId, 7);
    expect(convAvisos.esAvisosComunidad, isTrue);
    expect(Conversacion.fromJson(convAvisos.toJson()).esAvisosComunidad, isTrue);

    // Compatibilidad con servidores previos que no envían campos de comunidad.
    final legacy = Conversacion.fromJson(conversacionJson(id: 2, titulo: 'Ana'));
    expect(legacy.soloAdminsEscriben, isFalse);
    expect(legacy.puedeEscribir, isTrue);
    expect(legacy.comunidadId, isNull);
    expect(legacy.esAvisosComunidad, isFalse);
  });

  test('ChatsEstado carga comunidades, actualiza por poll y crea una comunidad', () async {
    final posts = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/ajax/conversaciones')) {
        return respuestaJson({
          'ok': true,
          'conversaciones': [
            conversacionJson(id: 1, titulo: 'Ana Pérez'),
            conversacionJson(id: 10, titulo: 'Tienda PLC', tipo: 'grupo', noLeidos: 2),
          ],
        });
      }
      if (p.endsWith('/ajax/carpetas')) {
        return respuestaJson({'ok': true, 'carpetas': []});
      }
      if (p.endsWith('/ajax/comunidades') && r.method == 'GET') {
        if (r.url.queryParameters['accion'] == 'grupos_disponibles') {
          return respuestaJson({
            'ok': true,
            'grupos': [
              {'id': 10, 'nombre': 'Tienda PLC', 'descripcion': '', 'miembros': 8, 'en_esta': false, 'comunidad_id': null, 'comunidad_nombre': null},
            ],
          });
        }
        return respuestaJson({
          'ok': true,
          'puede_gestionar': true,
          'comunidades': [
            {
              'id': 3,
              'nombre': 'Tiendas Oriente',
              'descripcion': 'Operación diaria',
              'icono': '🏪',
              'orden': 0,
              'avisos_conv_id': 90,
              'grupos': [10],
              'mis_grupos': [10],
              'total_grupos': 1,
            },
          ],
        });
      }
      if (p.endsWith('/ajax/comunidades') && r.method == 'POST') {
        posts.add(Uri.splitQueryString(r.body));
        return respuestaJson({
          'ok': true,
          'puede_gestionar': true,
          'comunidad_id': 4,
          'comunidades': [
            {
              'id': 4,
              'nombre': 'Marketing',
              'descripcion': 'Campañas',
              'icono': '📢',
              'orden': 0,
              'avisos_conv_id': 95,
              'grupos': [10],
              'mis_grupos': [10],
              'total_grupos': 1,
            },
          ],
          'conversaciones': [
            conversacionJson(id: 1, titulo: 'Ana Pérez'),
            conversacionJson(id: 95, titulo: 'Avisos · Marketing', tipo: 'grupo'),
            conversacionJson(id: 10, titulo: 'Tienda PLC', tipo: 'grupo'),
          ],
        });
      }
      if (p.endsWith('/ajax/poll')) {
        return respuestaJson({
          'ok': true,
          'hash': 'h2',
          'total_no_leidos': 0,
          'conversaciones': [conversacionJson(id: 1, titulo: 'Ana Pérez')],
          'comunidades': [
            {
              'id': 5,
              'nombre': 'Logística',
              'descripcion': '',
              'icono': '🚚',
              'orden': 0,
              'avisos_conv_id': 99,
              'grupos': [],
              'mis_grupos': [],
              'total_grupos': 0,
            },
          ],
        });
      }
      return respuestaJson({'ok': true});
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await Future<void>.delayed(Duration.zero);

    expect(chats.puedeGestionarComunidades, isTrue);
    expect(chats.comunidades.length, 1);
    expect(chats.comunidades.first.nombre, 'Tiendas Oriente');

    final disp = await chats.gruposParaComunidad();
    expect(disp.single.nombre, 'Tienda PLC');

    final err = await chats.accionComunidad(
      'crear',
      nombre: 'Marketing',
      icono: '📢',
      descripcion: 'Campañas',
      grupoIds: [10],
    );
    expect(err, isNull);
    expect(posts.single['accion'], 'crear');
    expect(posts.single['nombre'], 'Marketing');
    expect(posts.single['grupo_ids[0]'], '10');
    expect(chats.comunidades.single.nombre, 'Marketing');
    expect(chats.conversaciones.any((c) => c.id == 95), isTrue);

    await chats.sondear();
    expect(chats.comunidades.single.nombre, 'Logística');

    chats.dispose();
  });

  testWidgets('ChatsPantalla agrupa comunidades, abre su vista interior con Avisos y permite crearlas si es gestor', (t) async {
    final posts = <Map<String, String>>[];
    final api = Api(cliente: MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/ajax/conversaciones')) {
        return respuestaJson({
          'ok': true,
          'conversaciones': [
            {
              ...conversacionJson(id: 90, titulo: 'Avisos · Tiendas', tipo: 'grupo', noLeidos: 1),
              'solo_admins_escriben': true,
              'puede_escribir': false,
              'comunidad_id': 3,
              'es_avisos_comunidad': true,
              'ultimo_mensaje_texto': 'Admin: Horario especial mañana',
            },
            {
              ...conversacionJson(id: 10, titulo: 'Tienda PLC', tipo: 'grupo', noLeidos: 2),
              'comunidad_id': 3,
              'ultimo_mensaje_texto': 'Ana: Llegó la mercancía',
            },
            conversacionJson(id: 20, titulo: 'Grupo Suelto', tipo: 'grupo'),
            conversacionJson(id: 2, titulo: 'Ana Pérez'),
          ],
        });
      }
      if (p.endsWith('/ajax/carpetas')) return respuestaJson({'ok': true, 'carpetas': []});
      if (p.endsWith('/ajax/comunidades') && r.method == 'GET') {
        if (r.url.queryParameters['accion'] == 'grupos_disponibles') {
          return respuestaJson({
            'ok': true,
            'grupos': [
              {'id': 20, 'nombre': 'Grupo Suelto', 'descripcion': '', 'miembros': 4, 'en_esta': false, 'comunidad_id': null, 'comunidad_nombre': null},
            ],
          });
        }
        return respuestaJson({
          'ok': true,
          'puede_gestionar': true,
          'comunidades': [
            {
              'id': 3,
              'nombre': 'Tiendas Oriente',
              'descripcion': 'Comunicados oficiales de las tiendas',
              'icono': '🏪',
              'orden': 0,
              'avisos_conv_id': 90,
              'grupos': [10],
              'mis_grupos': [10],
              'total_grupos': 1,
            },
          ],
        });
      }
      if (p.endsWith('/ajax/comunidades') && r.method == 'POST') {
        posts.add(Uri.splitQueryString(r.body));
        return respuestaJson({
          'ok': true,
          'puede_gestionar': true,
          'comunidades': [
            {
              'id': 3,
              'nombre': 'Tiendas Oriente',
              'descripcion': 'Comunicados oficiales de las tiendas',
              'icono': '🏪',
              'orden': 0,
              'avisos_conv_id': 90,
              'grupos': [10],
              'mis_grupos': [10],
              'total_grupos': 1,
            },
            {
              'id': 4,
              'nombre': 'Operaciones',
              'descripcion': '',
              'icono': '🏘️',
              'orden': 1,
              'avisos_conv_id': 96,
              'grupos': [20],
              'mis_grupos': [20],
              'total_grupos': 1,
            },
          ],
        });
      }
      if (p.endsWith('/celebraciones')) return respuestaJson({'ok': true, 'celebraciones': []});
      return respuestaJson({'ok': true});
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await chats.cargarComunidades();

    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    await t.pumpAndSettle();

    // La comunidad aparece arriba con suma de no leídos (1 + 2 = 3); sus chats NO salen sueltos.
    expect(find.byKey(const ValueKey('com_fila_3')), findsOneWidget);
    expect(find.text('Tiendas Oriente'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.text('Grupo Suelto'), findsOneWidget);
    expect(find.text('Tienda PLC'), findsNothing, reason: 'está agrupado dentro de la comunidad');

    // Al tocar la comunidad, entra a su vista interior con descripción, canal de Avisos y subgrupos.
    await t.tap(find.byKey(const ValueKey('com_fila_3')));
    await t.pumpAndSettle();
    expect(find.text('Comunicados oficiales de las tiendas'), findsOneWidget);
    expect(find.byKey(const ValueKey('com_avisos_3')), findsOneWidget);
    expect(find.text('Avisos'), findsOneWidget);
    expect(find.text('Tienda PLC'), findsOneWidget);

    // Volver y abrir «Nueva comunidad» desde el menú ⋮.
    await t.tap(find.byTooltip('Volver'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Más'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu_nueva_comunidad')));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('com_nombre')), 'Operaciones');
    await t.tap(find.byKey(const ValueKey('com_grupo_20')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('com_guardar')));
    await t.pumpAndSettle();

    expect(posts.single['accion'], 'crear');
    expect(posts.single['nombre'], 'Operaciones');
    expect(posts.single['grupo_ids[0]'], '20');
    expect(find.byKey(const ValueKey('com_fila_4')), findsOneWidget);
    expect(t.takeException(), isNull);

    chats.dispose();
  });

  testWidgets('canal de Avisos bloquea la escritura para no-admins y la permite para admins', (t) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/mensajes')) {
        return respuestaJson({'ok': true, 'mensajes': [], 'miembros': [], 'hay_mas': false});
      }
      if (r.url.path.endsWith('/ajax/menciones')) return respuestaJson({'ok': true, 'menciones': []});
      if (r.url.path.endsWith('/ajax/integraciones')) return respuestaJson({'ok': true, 'herramientas': []});
      return respuestaJson({'ok': true});
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false);
    final avisosSoloLectura = Conversacion.fromJson({
      ...conversacionJson(id: 90, titulo: 'Avisos · Tiendas', tipo: 'grupo'),
      'solo_admins_escriben': true,
      'puede_escribir': false,
      'es_avisos_comunidad': true,
    });
    chats.conversaciones = [avisosSoloLectura];

    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ConversacionPantalla(conversacion: avisosSoloLectura, chats: chats)),
    ));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat_solo_admins_banner')), findsOneWidget);
    expect(find.textContaining('Solo los administradores pueden enviar mensajes'), findsOneWidget);
    expect(find.byType(CajaMensaje), findsNothing);

    // Ahora con puede_escribir=true (admin): sí aparece CajaMensaje y NO el banner.
    final avisosAdmin = Conversacion.fromJson({
      ...avisosSoloLectura.toJson(),
      'puede_escribir': true,
    });
    chats.conversaciones = [avisosAdmin];
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ConversacionPantalla(conversacion: avisosAdmin, chats: chats)),
    ));
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat_solo_admins_banner')), findsNothing);
    expect(find.byType(CajaMensaje), findsOneWidget);
    expect(t.takeException(), isNull);

    chats.dispose();
  });
}
