import 'dart:io';

import 'package:chat_ghm/api/accesos_directos.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/avisos_push.dart';
import 'package:chat_ghm/api/tonos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/info_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// Accesos directos de un chat en la pantalla de inicio y el sonido de los avisos de cada chat (26 oct 2026).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const accesos = MethodChannel('ghm.chat/accesos');
  const tonos = MethodChannel('ghm.chat/tonos');

  tearDown(() {
    mensajero.setMockMethodCallHandler(accesos, null);
    mensajero.setMockMethodCallHandler(tonos, null);
    AvisosPush.instancia.conversacionPedida.value = null;
    TonosDeChats.instancia.reiniciar();
  });

  group('Accesos directos', () {
    testWidgets('el icono es un PNG de 432 × 432 (108 dp a 4x), con o sin foto', (t) async {
      final png = await t.runAsync(() => AccesosDirectos.iconoDe(id: 30, titulo: 'Ventas Oriente'));
      expect(png, isNotNull);
      expect(png!.sublist(1, 4), 'PNG'.codeUnits);
      int u32(int i) => (png[i] << 24) | (png[i + 1] << 16) | (png[i + 2] << 8) | png[i + 3];
      expect(u32(16), AccesosDirectos.lado, reason: 'ancho en el IHDR');
      expect(u32(20), AccesosDirectos.lado, reason: 'alto en el IHDR');
    });

    testWidgets('crear manda el chat, su nombre y el icono a Android, y dice lo que pasó', (t) async {
      MethodCall? pedida;
      mensajero.setMockMethodCallHandler(accesos, (llamada) async {
        pedida = llamada;
        return 'ok';
      });
      final c = Conversacion.fromJson(conversacionJson(id: 30, tipo: 'grupo', titulo: 'Ventas Oriente'));
      final mensaje = await t.runAsync(() => AccesosDirectos.crear(c));
      expect(pedida?.method, 'crear');
      final args = Map<String, dynamic>.from(pedida!.arguments as Map);
      expect(args['conv'], 30);
      expect(args['titulo'], 'Ventas Oriente');
      expect((args['icono'] as List).length, greaterThan(100));
      expect(mensaje, AccesosDirectos.mensajeDe('ok'));
    });

    test('lo que contesta Android, dicho para la persona', () {
      expect(AccesosDirectos.mensajeDe('ok'), contains('pantalla de inicio'));
      expect(AccesosDirectos.mensajeDe('ya'), contains('ya tenía'));
      expect(AccesosDirectos.mensajeDe('no_soportado'), contains('no deja'));
      expect(AccesosDirectos.mensajeDe(null), contains('no deja'), reason: 'sin Android, lo mismo');
    });

    test('el acceso que abrió la app y el que se toca con ella abierta piden su chat', () async {
      mensajero.setMockMethodCallHandler(accesos, (llamada) async => llamada.method == 'inicial' ? 7 : null);
      await AccesosDirectos.escuchar();
      expect(AvisosPush.instancia.conversacionPedida.value, 7);

      await mensajero.handlePlatformMessage(
        'ghm.chat/accesos',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('abrir', 9)),
        (_) {},
      );
      expect(AvisosPush.instancia.conversacionPedida.value, 9);
    });
  });

  group('El sonido de cada chat', () {
    test('el canal: ninguno con el de siempre, «mudo» sin sonido y otro por cada tono', () {
      expect(TonosDeChats.canalDe(5, null), isNull);
      expect(TonosDeChats.canalDe(5, const TonoDeChat(uri: '', nombre: 'Ninguno')), 'conv_5_mudo');
      final a = TonosDeChats.canalDe(5, const TonoDeChat(uri: 'content://media/internal/audio/media/12', nombre: 'Aurora'));
      final b = TonosDeChats.canalDe(5, const TonoDeChat(uri: 'content://media/internal/audio/media/13', nombre: 'Brisa'));
      expect(a, startsWith('conv_5_'));
      expect(a, isNot(b), reason: 'el sonido de un canal no cambia: otro tono, otro canal');
      expect(TonosDeChats.huella('x'), TonosDeChats.huella('x'), reason: 'estable entre ejecuciones');
    });

    test('lo que contesta el selector de Android', () {
      expect(TonosDeChats.eleccionDe(null).hayCambio, isFalse);
      expect(TonosDeChats.eleccionDe({'cancelado': true}).hayCambio, isFalse);
      expect(TonosDeChats.eleccionDe({'predeterminado': true}).predeterminado, isTrue);
      final ninguno = TonosDeChats.eleccionDe({'uri': '', 'nombre': 'Ninguno'});
      expect(ninguno.tono!.mudo, isTrue);
      final aurora = TonosDeChats.eleccionDe({'uri': 'content://x/12', 'nombre': 'Aurora'});
      expect(aurora.tono!.uri, 'content://x/12');
      expect(aurora.tono!.nombre, 'Aurora');
      expect(TonosDeChats.eleccionDe({'error': 'sin selector'}).error, 'sin selector');
      expect(TonosDeChats.nombreDe(null), 'Predeterminado');
      expect(TonosDeChats.nombreDe(ninguno.tono), 'Ninguno');
    });

    test('se guarda en el teléfono, se lee otra vez y dice qué canal dejó de usarse', () async {
      final dir = Directory.systemTemp.createTempSync('tonos');
      TonosDeChats.archivo = () async => File('${dir.path}/tonos_chats.json');
      final t = TonosDeChats.instancia;
      const aurora = TonoDeChat(uri: 'content://x/12', nombre: 'Aurora');
      expect(await t.poner(30, aurora), isNull, reason: 'antes iba por el canal de siempre');
      t.reiniciar();
      expect((await t.de(30))?.nombre, 'Aurora', reason: 'leído del archivo');
      expect(await t.poner(30, null), TonosDeChats.canalDe(30, aurora), reason: 'el canal del tono viejo se borra');
      expect(await t.de(30, fresco: true), isNull);
      dir.deleteSync(recursive: true);
    });

    testWidgets('en la información del chat: «Sonido de notificación» abre el selector y queda el elegido', (t) async {
      TonosDeChats.archivo = () => Future.error(StateError('sin disco en la prueba'));
      final pedidas = <MethodCall>[];
      mensajero.setMockMethodCallHandler(tonos, (llamada) async {
        pedidas.add(llamada);
        return {'uri': 'content://media/internal/audio/media/12', 'nombre': 'Aurora'};
      });
      final api = Api(cliente: MockClient((r) async => respuestaJson({
            'ok': true,
            'tipo': 'grupo',
            'id': 30,
            'herramientas': [],
            'puede_herramientas': false,
            'titulo': 'Ventas Oriente',
            'descripcion': '',
            'foto_url': null,
            'es_admin': false,
            'total_miembros': 1,
            'miembros': [
              {'usuario_id': 3, 'rol_grupo': 'propietario', 'nombre_display': 'Yo Mismo', 'correo': '', 'rol': 'ADMIN', 'cargo': 'ADMIN', 'es_yo': 1, 'en_linea': true},
            ],
            'multimedia': [],
            'archivos': [],
            'enlaces': [],
          })));
      final chats = ChatsEstado(api, observarCicloDeVida: false);
      final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
        ..arranque = Arranque.fromJson({
          'usuario': {'id': 3, 'username': 'yo', 'nombre': 'Yo Mismo'},
          'perfil': {},
          'permisos': {},
          'herramientas_propias': [],
          'servidor': {'zona': 'America/Caracas'},
        });
      final c = Conversacion.fromJson(conversacionJson(id: 30, tipo: 'grupo', titulo: 'Ventas Oriente'));
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(home: InfoChatPantalla(conversacion: c, chats: chats, alAbrirChat: (_) {})),
      ));
      await t.pumpAndSettle();

      final fila = find.text('Sonido de notificación');
      await t.scrollUntilVisible(fila, 200, scrollable: find.byType(Scrollable).first);
      // Que quede entera en pantalla, no rozando el borde (el toque caería fuera).
      await t.ensureVisible(fila);
      await t.pumpAndSettle();
      expect(find.text('Predeterminado · solo en este teléfono'), findsOneWidget);
      await t.tap(fila);
      await t.pumpAndSettle();

      expect(pedidas.single.method, 'elegir');
      expect((pedidas.single.arguments as Map)['actual'], isNull, reason: 'marcado el de siempre');
      expect(find.text('Aurora · solo en este teléfono'), findsOneWidget);
      expect(TonosDeChats.instancia.deYa(30)?.uri, 'content://media/internal/audio/media/12');

      // El ⋮ de la información ofrece el acceso directo.
      await t.tap(find.byTooltip('Más'));
      await t.pumpAndSettle();
      expect(find.text('Crear acceso directo'), findsOneWidget);
      chats.dispose();
    });
  });
}
