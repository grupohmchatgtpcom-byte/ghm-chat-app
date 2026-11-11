import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «El admin ve y usa todas las herramientas del chat» (11 nov 2026, servidor 635cb73d, `App\Chat\HerramientasDelAdmin`):
// al admin, `ajax/integraciones` le da TODAS, primero las del chat y después las demás con `en_chat = false` y su aviso, y
// también en los chats 1 a 1. Quien no es admin ve lo de siempre.

Map<String, dynamic> herramienta(String clave, String titulo, {bool? enChat, String? aviso}) => {
      'clave': clave,
      'icono': '🧰',
      'titulo': titulo,
      'subtitulo': '',
      'descripcion': 'Lo que hace $titulo.',
      'color': '#0EA5E9',
      'badge': '',
      'habilitada': true,
      'puede_crear': true,
      if (enChat != null) 'en_chat': enChat,
      if (enChat != null) 'aviso': aviso,
    };

/// Al admin en un grupo: las dos del grupo y después las demás, cada una con su aviso.
Map<String, dynamic> respuestaAdminGrupo() => {
      'ok': true,
      'conversacion_id': 5,
      'propia': false,
      'admin_todas': true,
      'aviso_fuera': 'No está en este grupo',
      'extensiones': [
        herramienta('pedido', 'Nuevo pedido', enChat: true),
        herramienta('cobro', 'Registrar un cobro', enChat: true),
        herramienta('asistencia', 'Tomar asistencia', enChat: false, aviso: 'No está en este grupo'),
        herramienta('catalogo', 'Publicar del catálogo', enChat: false, aviso: 'No está en este grupo'),
      ],
    };

/// Al admin en un chat 1 a 1: ninguna es del chat.
Map<String, dynamic> respuestaAdmin1a1() => {
      'ok': true,
      'conversacion_id': 6,
      'propia': false,
      'admin_todas': true,
      'aviso_fuera': 'No está en este chat',
      'extensiones': [
        herramienta('pedido', 'Nuevo pedido', enChat: false, aviso: 'No está en este chat'),
        herramienta('cobro', 'Registrar un cobro', enChat: false, aviso: 'No está en este chat'),
      ],
    };

/// A quien no es admin: lo de siempre, sin las claves nuevas.
Map<String, dynamic> respuestaVendedor() => {
      'ok': true,
      'conversacion_id': 5,
      'propia': false,
      'extensiones': [herramienta('pedido', 'Nuevo pedido'), herramienta('cobro', 'Registrar un cobro')],
    };

const lineaFuera = ValueKey('herramientas_linea_fuera');

/// El menú del ⊞ con esas herramientas; devuelve lo que se elija.
Future<Future<String?>> abrirMenu(WidgetTester tester, HerramientasDelChat h) async {
  late Future<String?> elegida;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => elegida = elegirHerramienta(context, h.lista, adminTodas: h.adminTodas, avisoFuera: h.avisoFuera),
            child: const Text('Abrir'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
  return elegida;
}

/// [integraciones]: lo que contesta `ajax/integraciones` cada vez (null: sin red).
Api apiCon({required Map<String, dynamic>? Function() integraciones, List<http.Request>? pedidos}) {
  return Api(cliente: MockClient((r) async {
    pedidos?.add(r);
    if (r.url.path.endsWith('/ajax/integraciones')) {
      final j = integraciones();
      if (j == null) throw http.ClientException('sin red');
      // Como el servidor: a quien no es admin, un chat 1 a 1 le contesta 400.
      return respuestaJson(j, j['ok'] == true ? 200 : 400);
    }
    if (r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
    return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
  }));
}

/// El chat [c] abierto por el usuario 3, admin o no (`permisos.admin` del arranque).
Future<ChatsEstado> abrirChat(WidgetTester tester, Api api, AlmacenLocal local, Conversacion c, {required bool admin}) async {
  final chats = ChatsEstado(api, observarCicloDeVida: false, local: local);
  final app = AppEstado(api: api, almacen: AlmacenFalso(), local: local, archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
    ..arranque = Arranque.fromJson({
      'usuario': {'id': 3, 'nombre': 'Marcos'},
      'permisos': {'admin': admin},
    });
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: chats),
    ],
    child: MaterialApp(home: ConversacionPantalla(conversacion: c, chats: chats)),
  ));
  await tester.pumpAndSettle();
  return chats;
}

Future<void> cerrar(WidgetTester tester, ChatsEstado chats) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  chats.dispose();
}

Future<void> cerrarMenu(WidgetTester tester) async {
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

void main() {
  group('La lista del ⊞', () {
    test('al admin vienen todas, con `admin_todas` y `aviso_fuera`, y lo guardado en el teléfono las conserva', () {
      final h = HerramientasDelChat.fromJson(respuestaAdminGrupo());
      expect(h.adminTodas, isTrue);
      expect(h.avisoFuera, 'No está en este grupo');
      expect(h.lista.map((x) => x['clave']), ['pedido', 'cobro', 'asistencia', 'catalogo']);
      expect(h.lista.where(herramientaDeFuera).map((x) => x['clave']), ['asistencia', 'catalogo']);

      final guardada = jsonDecode(jsonEncode(h.paraGuardar()));
      expect(guardada, isA<Map<String, dynamic>>());
      final otra = HerramientasDelChat.fromJson(guardada);
      expect(otra.adminTodas, isTrue);
      expect(otra.avisoFuera, 'No está en este grupo');
      expect(otra.lista.map((x) => '${x['clave']}:${x['en_chat']}:${x['aviso']}'), [
        'pedido:true:null',
        'cobro:true:null',
        'asistencia:false:No está en este grupo',
        'catalogo:false:No está en este grupo',
      ]);
    });

    test('a quien no es admin, sin cambios: se guarda la lista suelta de siempre, y la de antes se sigue leyendo', () {
      final h = HerramientasDelChat.fromJson(respuestaVendedor());
      expect(h.adminTodas, isFalse);
      expect(h.avisoFuera, '');
      expect(h.lista.where(herramientaDeFuera), isEmpty);
      expect(h.paraGuardar(), isA<List<Map<String, dynamic>>>(), reason: 'el mismo formato que guardaba la 0.9.35');
      final vieja = HerramientasDelChat.fromJson(jsonDecode(jsonEncode([herramienta('pedido', 'Nuevo pedido')])));
      expect(vieja.lista.single['clave'], 'pedido');
      expect(vieja.adminTodas, isFalse);
    });

    test('el ⊞: en los grupos y en «Tú» para todos; en un chat 1 a 1, solo para el admin', () {
      final grupo = Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo', titulo: 'TIENDA CENTRO'));
      final privada = Conversacion.fromJson(conversacionJson(id: 6));
      final tu = Conversacion.fromJson({...conversacionJson(id: 7), 'es_propia': true});
      for (final admin in [true, false]) {
        expect(chatConHerramientas(grupo, admin: admin), isTrue);
        expect(chatConHerramientas(tu, admin: admin), isTrue);
      }
      expect(chatConHerramientas(privada, admin: true), isTrue);
      expect(chatConHerramientas(privada, admin: false), isFalse);
    });
  });

  group('El menú del admin', () {
    testWidgets('en un grupo: las del grupo arriba, la línea «… · solo admin» y la pastilla ámbar en las de fuera, que se usan igual', (tester) async {
      final elegida = await abrirMenu(tester, HerramientasDelChat.fromJson(respuestaAdminGrupo()));
      expect(find.text('Como admin ves todas las herramientas. Primero las de este chat; las demás las puedes usar igual:'), findsOneWidget);
      expect(find.text('NO ESTÁ EN ESTE GRUPO · SOLO ADMIN'), findsOneWidget);
      expect(find.text('⚠ No está en este grupo'), findsNWidgets(2), reason: 'una en cada una de fuera, y ninguna en las del grupo');

      final yLinea = tester.getTopLeft(find.byKey(lineaFuera)).dy;
      expect(yLinea, greaterThan(tester.getTopLeft(find.text('Registrar un cobro')).dy), reason: 'debajo de las del grupo');
      expect(yLinea, lessThan(tester.getTopLeft(find.text('Tomar asistencia')).dy), reason: 'encima de las de fuera');

      // En la esquina de arriba a la derecha de su tarjeta, con los colores de la web.
      final tarjeta = find.ancestor(of: find.text('Tomar asistencia'), matching: find.byType(Material)).first;
      final pastilla = find.descendant(of: find.ancestor(of: tarjeta, matching: find.byType(Stack)).first, matching: find.text('⚠ No está en este grupo'));
      expect(pastilla, findsOneWidget);
      expect(tester.getTopLeft(pastilla).dx, greaterThan(tester.getCenter(tarjeta).dx), reason: 'a la derecha');
      expect(tester.getTopLeft(pastilla).dy, lessThan(tester.getTopLeft(tarjeta).dy), reason: 'montada sobre el borde de arriba');
      final caja = tester.widget<Container>(find.ancestor(of: pastilla, matching: find.byType(Container)).first);
      final deco = caja.decoration! as BoxDecoration;
      expect(deco.color, const Color(0xFFFFFBEB));
      expect((deco.border! as Border).top.color, const Color(0xFFFCD34D));
      expect(tester.widget<Text>(pastilla).style?.color, const Color(0xFF92400E));

      await tester.tap(find.text('Tomar asistencia'));
      await tester.pumpAndSettle();
      expect(await elegida, 'asistencia', reason: 'se toca y se abre como cualquier otra');
    });

    testWidgets('en un chat 1 a 1: ninguna es del chat; todas con «No está en este chat» y sin la línea', (tester) async {
      final elegida = await abrirMenu(tester, HerramientasDelChat.fromJson(respuestaAdmin1a1()));
      expect(find.text('Como admin puedes usar cualquier herramienta aquí, aunque este chat no la tenga:'), findsOneWidget);
      expect(find.byKey(lineaFuera), findsNothing, reason: 'no hay del chat que separar');
      expect(find.text('⚠ No está en este chat'), findsNWidgets(2));
      await tester.tap(find.text('Nuevo pedido'));
      await tester.pumpAndSettle();
      expect(await elegida, 'pedido');
    });

    testWidgets('quien no es admin ve lo de siempre: sin el texto del admin, sin línea ni pastillas', (tester) async {
      final elegida = await abrirMenu(tester, HerramientasDelChat.fromJson(respuestaVendedor()));
      expect(find.text('Nuevo pedido'), findsOneWidget);
      expect(find.text('Registrar un cobro'), findsOneWidget);
      expect(find.textContaining('Como admin'), findsNothing);
      expect(find.byKey(lineaFuera), findsNothing);
      expect(find.byType(PastillaDeFuera), findsNothing);
      await tester.tap(find.text('Registrar un cobro'));
      await tester.pumpAndSettle();
      expect(await elegida, 'cobro');
    });
  });

  group('El ⊞ en el chat', () {
    testWidgets('en un chat 1 a 1: al vendedor no le sale ni se pide; al admin sí, con todas, y sin señal con lo guardado', (tester) async {
      final privada = Conversacion.fromJson(conversacionJson(id: 6, titulo: 'Ana Pérez'));
      final local = AlmacenEnMemoria();
      final pedidos = <http.Request>[];
      final vendedor = await abrirChat(
        tester,
        apiCon(integraciones: () => {'ok': false, 'error': 'Las extensiones solo aplican a grupos corporativos'}, pedidos: pedidos),
        local,
        privada,
        admin: false,
      );
      expect(find.byTooltip('Herramientas'), findsNothing);
      expect(pedidos.where((r) => r.url.path.endsWith('/ajax/integraciones')), isEmpty, reason: 'a quien no es admin, un 1 a 1 no tiene herramientas');
      await cerrar(tester, vendedor);

      var red = true;
      Map<String, dynamic>? integraciones() => red ? respuestaAdmin1a1() : null;
      final admin = await abrirChat(tester, apiCon(integraciones: integraciones), local, privada, admin: true);
      expect(find.byTooltip('Herramientas'), findsOneWidget, reason: 'al admin, el ⊞ también en un chat 1 a 1');
      final guardada = jsonDecode(local.datos['u3_herramientas_6']!) as Map<String, dynamic>;
      expect(guardada['admin_todas'], isTrue, reason: 'las claves nuevas se guardan con la lista');
      expect(guardada['aviso_fuera'], 'No está en este chat');
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('⚠ No está en este chat'), findsNWidgets(2));
      await cerrarMenu(tester);
      await cerrar(tester, admin);

      red = false;
      final sinRed = await abrirChat(tester, apiCon(integraciones: integraciones), local, privada, admin: true);
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin conexión'), findsOneWidget);
      expect(find.text('Como admin puedes usar cualquier herramienta aquí, aunque este chat no la tenga:'), findsOneWidget);
      expect(find.text('⚠ No está en este chat'), findsNWidgets(2), reason: 'lo guardado conserva `en_chat` y `aviso`');
      await cerrarMenu(tester);
      await cerrar(tester, sinRed);
    });

    testWidgets('en un grupo: el admin con la línea y los avisos; el vendedor, lo de siempre', (tester) async {
      final grupo = Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo', titulo: 'TIENDA CENTRO'));
      final admin = await abrirChat(tester, apiCon(integraciones: respuestaAdminGrupo), AlmacenEnMemoria(), grupo, admin: true);
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('NO ESTÁ EN ESTE GRUPO · SOLO ADMIN'), findsOneWidget);
      expect(find.text('⚠ No está en este grupo'), findsNWidgets(2));
      await cerrarMenu(tester);
      await cerrar(tester, admin);

      final local = AlmacenEnMemoria();
      final vendedor = await abrirChat(tester, apiCon(integraciones: respuestaVendedor), local, grupo, admin: false);
      expect(jsonDecode(local.datos['u3_herramientas_5']!), isA<List<dynamic>>(), reason: 'a quien no es admin se le guarda como siempre');
      await tester.tap(find.byTooltip('Herramientas'));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo pedido'), findsOneWidget);
      expect(find.byKey(lineaFuera), findsNothing);
      expect(find.byType(PastillaDeFuera), findsNothing);
      await cerrarMenu(tester);
      await cerrar(tester, vendedor);
    });
  });
}
