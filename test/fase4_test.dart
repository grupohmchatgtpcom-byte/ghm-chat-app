import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/avisos_push.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/info_chat.dart';
import 'package:chat_ghm/pantallas/nuevo_grupo.dart';
import 'package:chat_ghm/ui/tema.dart';
import 'package:chat_ghm/ui/texto_con_formato.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// `ajax/conv_detalle` de un grupo, como lo arma `ajax_conv_detalle.php`.
Map<String, dynamic> detalleGrupoJson() => {
      'ok': true,
      'tipo': 'grupo',
      'id': 30,
      'herramientas': ['pedido', 'cobro'],
      'puede_herramientas': true,
      'titulo': 'Ventas Oriente',
      'descripcion': 'El grupo de los vendedores de oriente',
      'foto_url': null,
      'es_admin': false,
      'total_miembros': 2,
      'miembros': [
        {'usuario_id': 3, 'rol_grupo': 'propietario', 'nombre_display': 'Yo Mismo', 'correo': '', 'rol': 'ADMIN', 'cargo': 'ADMIN', 'es_yo': 1, 'en_linea': true},
        {'usuario_id': 4, 'rol_grupo': 'miembro', 'nombre_display': 'Ana Pérez', 'correo': 'ana@ghm.com', 'rol': 'VENDEDOR', 'cargo': 'VENDEDOR', 'es_yo': 0, 'en_linea': false},
      ],
      'multimedia': [
        {'id': 501, 'mensaje_id': 9, 'nombre_original': 'foto.jpg', 'ruta_relativa': 'uploads/chat/a.jpg', 'mime_type': 'image/jpeg', 'tamanio_bytes': 2048, 'fecha_creacion': '2026-10-22 10:00:00'},
      ],
      'archivos': [
        {'id': 502, 'mensaje_id': 10, 'nombre_original': 'Lista de precios.pdf', 'ruta_relativa': 'uploads/chat/b.pdf', 'extension': 'pdf', 'mime_type': 'application/pdf', 'tamanio_bytes': 400000, 'fecha_creacion': '2026-10-22 10:00:00'},
      ],
      'enlaces': [
        {'url': 'https://ghm.com/catalogo', 'fecha': '2026-10-22 10:00:00'},
      ],
    };

/// Sin disco: en una prueba de pantalla, la caja de un archivo de verdad no termina nunca (el reloj es de mentira).
Archivos sinDisco(Api api) => Archivos(api, carpeta: () => Future.error(StateError('sin disco en la prueba')));

Arranque arranqueCon(Map<String, dynamic> permisos) => Arranque.fromJson({
      'usuario': {'id': 3, 'username': 'yo', 'nombre': 'Yo Mismo'},
      'perfil': {},
      'permisos': permisos,
      'herramientas_propias': [],
      'servidor': {'zona': 'America/Caracas'},
    });

void main() {
  group('La información de un chat', () {
    test('un grupo: miembros, herramientas y lo compartido', () {
      final d = DetalleChat.fromJson(detalleGrupoJson());
      expect(d.esGrupo, isTrue);
      expect(d.puedeHerramientas, isTrue);
      expect(d.herramientas, ['pedido', 'cobro']);
      expect(d.miembros.first.esDueno, isTrue);
      expect(d.miembros.first.esYo, isTrue);
      expect(d.miembros.last.nombre, 'Ana Pérez');
      expect(d.fotos.single.id, 501, reason: 'el id del adjunto, para bajarlo por archivo/{id}');
      expect(d.fotos.single.ext, 'jpg');
      expect(d.archivos.single.nombre, 'Lista de precios.pdf');
      expect(d.archivos.single.tamanioLegible, '391 KB');
      expect(d.enlaces.single.url, 'https://ghm.com/catalogo');
      expect(nombreDeHerramienta('cobro'), '💵 Registrar un cobro');
    });

    test('un privado: la ficha de la otra persona', () {
      final d = DetalleChat.fromJson({
        'ok': true,
        'tipo': 'privada',
        'id': 31,
        'titulo': 'Ana Pérez',
        'es_propia': false,
        'usuario': {'id': 4, 'nombre': 'Ana Pérez', 'cedula': 'V-12345678', 'cargo': 'VENDEDOR', 'correo': 'ana@ghm.com', 'telefono': '0414-1234567', 'en_linea': true},
        'multimedia': [],
        'archivos': [],
        'enlaces': [],
      });
      expect(d.esGrupo, isFalse);
      expect(d.persona?['cedula'], 'V-12345678');
      expect(d.miembros, isEmpty);
    });

    testWidgets('la pantalla enseña los miembros y deja agregar a quien administra grupos', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleGrupoJson())));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: sinDisco(api))..arranque = arranqueCon({'gestionar_grupos': true});
      final c = Conversacion.fromJson(conversacionJson(id: 30, tipo: 'grupo', titulo: 'Ventas Oriente'));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(home: InfoChatPantalla(conversacion: c, chats: chats, alAbrirChat: (_) {})),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Info. del grupo'), findsOneWidget);
      expect(find.text('2 miembros'), findsOneWidget);
      expect(find.text('Tú'), findsOneWidget);
      expect(find.text('Dueño'), findsOneWidget);
      expect(find.text('Agregar miembro'), findsOneWidget);
      expect(find.text('🛒 Nuevo pedido'), findsOneWidget);
      expect(find.text('Cambiar'), findsOneWidget, reason: 'puede_herramientas');
      chats.dispose();
    });

    testWidgets('sin el permiso de grupos no sale «Agregar miembro»', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleGrupoJson()..['puede_herramientas'] = false)));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: sinDisco(api))..arranque = arranqueCon({});
      final c = Conversacion.fromJson(conversacionJson(id: 30, tipo: 'grupo', titulo: 'Ventas Oriente'));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(home: InfoChatPantalla(conversacion: c, chats: chats, alAbrirChat: (_) {})),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Agregar miembro'), findsNothing);
      expect(find.text('Cambiar'), findsNothing);
      chats.dispose();
    });
  });

  group('Grupos', () {
    test('crear manda los miembros y las herramientas como en la web', () async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/ajax/grupos')) return respuestaJson({'ok': true, 'conversacion_id': 77, 'nombre': 'Cobranza'});
        return respuestaJson({'ok': true, 'conversaciones': [conversacionJson(id: 77, tipo: 'grupo', titulo: 'Cobranza')]});
      }));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      final (c, error) = await chats.crearGrupo(nombre: ' Cobranza ', miembros: [4, 5], herramientas: ['cobro']);
      expect(error, isNull);
      expect(c?.id, 77);
      final f = pedidos.first.bodyFields;
      expect(f['accion'], 'crear');
      expect(f['nombre'], 'Cobranza');
      expect(f['miembros[0]'], '4');
      expect(f['miembros[1]'], '5');
      expect(f['extensiones[0]'], 'cobro');
      chats.dispose();
    });

    test('editar, herramientas y miembros van a sus endpoints', () async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        return respuestaJson({'ok': true, 'conversaciones': []});
      }));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      expect(await chats.herramientasDelGrupo(30, ['pedido', 'mi_aviso']), isNull);
      expect(await chats.miembroDelGrupo(30, 9, agregar: false), isNull);
      expect(await chats.editarGrupo(30, nombre: 'Nuevo nombre'), isNull);
      final campos = pedidos.where((r) => r.method == 'POST').map((r) => r.bodyFields).toList();
      expect(campos[0], {'accion': 'herramientas', 'conversacion_id': '30', 'extensiones[0]': 'pedido', 'extensiones[1]': 'mi_aviso'});
      expect(campos[1], {'conversacion_id': '30', 'usuario_id': '9', 'accion': 'retirar'});
      expect(campos[2]['accion'], 'editar');
      expect(campos[2]['nombre'], 'Nuevo nombre');
      chats.dispose();
    });

    testWidgets('«Nuevo grupo» en dos pasos: a quién y cómo se llama', (tester) async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/ajax/buscar_contactos')) {
          return respuestaJson({
            'contactos': [
              {'id': 4, 'nombre_display': 'Ana Pérez', 'cargo': 'VENDEDOR'},
              {'id': 5, 'nombre_display': 'Luis Gómez', 'cargo': 'ALMACÉN'},
            ],
          });
        }
        if (r.url.path.endsWith('/ajax/grupos')) return respuestaJson({'ok': true, 'conversacion_id': 88});
        return respuestaJson({'ok': true, 'conversaciones': [conversacionJson(id: 88, tipo: 'grupo', titulo: 'Almacén')]});
      }));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      Conversacion? creado;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NuevoGrupoPantalla(chats: chats, alCrear: (c) => creado = c))),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Agregar miembros'), findsOneWidget);
      await tester.tap(find.text('Luis Gómez'));
      await tester.pump();
      expect(find.text('1 elegidos'), findsOneWidget);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo grupo'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Nombre del grupo'), 'Almacén');
      await tester.tap(find.text('⏰ Avisar a RRHH'));
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(creado?.id, 88);
      final crear = pedidos.firstWhere((r) => r.url.path.endsWith('/ajax/grupos')).bodyFields;
      expect(crear['miembros[0]'], '5');
      expect(crear['extensiones[0]'], 'mi_aviso');
      chats.dispose();
    });
  });

  group('Enlaces y avisos', () {
    test('el enlace sale tocable y sin el punto de la frase', () {
      final reconocedores = <GestureRecognizer>[];
      final tocados = <String>[];
      final s = textoConFormato('Mira www.ghm.com/precios. Y https://ghm.com/a?b=1', const TextStyle(),
          alTocarEnlace: tocados.add, reconocedores: reconocedores);
      final partes = s.children!.cast<TextSpan>();
      final enlaces = partes.where((p) => p.recognizer != null).map((p) => p.text).toList();
      expect(enlaces, ['www.ghm.com/precios', 'https://ghm.com/a?b=1']);
      expect(partes.map((p) => p.text).join(), 'Mira www.ghm.com/precios. Y https://ghm.com/a?b=1');
      expect(partes.firstWhere((p) => p.recognizer != null).style?.color, azulFuerte);
      (reconocedores.first as TapGestureRecognizer).onTap!();
      expect(tocados, ['www.ghm.com/precios']);
      for (final r in reconocedores) {
        r.dispose();
      }
    });

    test('sin quien lo abra, el enlace es texto', () {
      final s = textoConFormato('https://ghm.com', const TextStyle());
      expect(s.children!.cast<TextSpan>().single.recognizer, isNull);
    });

    test('sin el proyecto de Firebase, los avisos quedan apagados y no estorban', () async {
      expect(AvisosPush.configurado, isFalse);
      await AvisosPush.instancia.iniciar(Api());
      await AvisosPush.instancia.quitarAvisoDe(5);
      expect(AvisosPush.instancia.conversacionPedida.value, isNull);
    });

    test('el arranque trae los permisos nuevos', () {
      final a = arranqueCon({'enviar_archivos': false, 'gestionar_grupos': true, 'gestiona_asistencia': true});
      expect(a.enviarArchivos, isFalse);
      expect(a.gestionarGrupos, isTrue);
      expect(a.gestionaAsistencia, isTrue);
      expect(arranqueCon({}).enviarArchivos, isTrue, reason: 'un servidor de antes no lo manda: se ofrece');
    });
  });
}
