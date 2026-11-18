import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/compartir_entrante.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/pantallas/enviar_media.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// Lo compartido desde otra app, ya en su chat (18 nov 2026): se espera a que esté preparado (con su «Preparando N de M» y
/// su ✕), y entonces las fotos van a la vista previa con el texto como pie, los archivos a «Enviar a…» y un texto solo a la
/// caja de escribir. Nada sale sin un toque más.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canal = MethodChannel('ghm.chat/compartir');
  final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final llamadas = <MethodCall>[];
  final subidas = <http.Request>[];
  late Directory tmp;
  final conv = Conversacion.fromJson(conversacionJson(id: 5));

  setUp(() {
    Apariencia.instancia.reiniciar();
    llamadas.clear();
    subidas.clear();
    tmp = Directory.systemTemp.createTempSync('compartido_');
    mensajero.setMockMethodCallHandler(canal, (l) async {
      llamadas.add(l);
      return null;
    });
    CompartirEntrante.instancia.actual.value = null;
  });

  tearDown(() {
    mensajero.setMockMethodCallHandler(canal, null);
    CompartirEntrante.instancia.actual.value = null;
    tmp.deleteSync(recursive: true);
  });

  /// Un PNG de 1 × 1 de verdad (la vista previa lo pinta).
  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

  Map<String, Object?> archivo(String nombre, String mime) {
    final f = File('${tmp.path}/$nombre')..writeAsBytesSync(png);
    return {'ruta': f.path, 'nombre': nombre, 'mime': mime, 'bytes': png.length, 'ancho': 1, 'alto': 1};
  }

  Map<String, Object?> lote(int n, {int total = 0, int hechos = 0, bool listo = true, String texto = '', List<Map<String, Object?>> archivos = const []}) =>
      {'lote': n, 'total': total, 'hechos': hechos, 'listo': listo, 'texto': texto, 'asunto': '', 'atajo': '', 'archivos': archivos, 'grandes': [], 'fallidos': 0};

  String? campo(http.Request r, String nombre) => RegExp('name="$nombre"\\r\\n\\r\\n([^\\r]*)').firstMatch(latin1.decode(r.bodyBytes))?.group(1);

  Future<ChatsEstado> abrirChat(WidgetTester t, int compartido) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    var id = 200;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/upload')) {
        subidas.add(r);
        id++;
        return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: id, tipo: 'documento', contenido: '', esMio: true, usuarioId: 3)});
      }
      if (r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
      return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
    final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
      ..arranque = Arranque.fromJson({'usuario': {'id': 3, 'nombre': 'Yo'}, 'permisos': {'enviar_archivos': true}});
    await t.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: chats)],
      child: MaterialApp(home: ConversacionPantalla(conversacion: conv, chats: chats, compartido: compartido)),
    ));
    await t.pumpAndSettle();
    return chats;
  }

  Future<void> cerrarChat(WidgetTester t, ChatsEstado chats) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    chats.dispose();
  }

  /// La subida lee el archivo del disco: eso necesita tiempo de verdad, no el del reloj de la prueba.
  Future<void> esperarSubidas(WidgetTester t, int n) async {
    // Hasta 5 s de verdad (la máquina de la CI es más lenta que el PC).
    for (var i = 0; i < 200 && subidas.length < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump();
    }
    await t.pumpAndSettle();
  }

  String caja(WidgetTester t) => t.widgetList<TextField>(find.byType(TextField)).first.controller!.text;

  testWidgets('un enlace solo va a la caja de escribir (no sale solo) y Android lo olvida', (t) async {
    CompartirEntrante.instancia.poner(lote(1, texto: 'https://grupohm.com/catalogo'));
    final chats = await abrirChat(t, 1);
    expect(caja(t), 'https://grupohm.com/catalogo');
    expect(subidas, isEmpty);
    expect(llamadas.map((l) => l.method), contains('olvidar'));
    await cerrarChat(t, chats);
  });

  testWidgets('mientras se prepara lo dice con su ✕; un PDF pide «Enviar a…» y sale como documento', (t) async {
    CompartirEntrante.instancia.poner(lote(2, total: 3, hechos: 1, listo: false));
    final chats = await abrirChat(t, 2);
    expect(find.text('Preparando 1 de 3'), findsOneWidget);
    expect(find.byKey(const ValueKey('preparando_cancelar')), findsOneWidget);

    CompartirEntrante.instancia.poner(lote(2, total: 3, hechos: 2, listo: false));
    await t.pump();
    expect(find.text('Preparando 2 de 3'), findsOneWidget);

    CompartirEntrante.instancia.poner(lote(2, total: 1, hechos: 1, archivos: [archivo('factura.pdf', 'application/pdf')]));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('adjuntar_preparando')), findsNothing);
    expect(find.text('Enviar a Ana Pérez'), findsOneWidget);
    expect(find.text('factura.pdf'), findsOneWidget);
    expect(subidas, isEmpty, reason: 'nada sale sin «Enviar»');

    await t.tap(find.byKey(const ValueKey('compartir_enviar_archivos')));
    await esperarSubidas(t, 1);
    expect(subidas.length, 1);
    expect(campo(subidas.single, 'como_documento'), '1');
    expect(campo(subidas.single, 'conversacion_id'), '5');
    await cerrarChat(t, chats);
  });

  testWidgets('«✕» mientras se prepara lo cancela: no se manda nada', (t) async {
    CompartirEntrante.instancia.poner(lote(3, total: 40, hechos: 4, listo: false));
    final chats = await abrirChat(t, 3);
    await t.tap(find.byKey(const ValueKey('preparando_cancelar')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('adjuntar_preparando')), findsNothing);
    expect(llamadas.last.method, 'cancelar');
    expect(llamadas.last.arguments, {'lote': 3});
    expect(subidas, isEmpty);
    await cerrarChat(t, chats);
  });

  testWidgets('las fotos van a la vista previa con el texto como pie de la primera, y «Enviar» las sube', (t) async {
    CompartirEntrante.instancia.poner(lote(4, total: 2, hechos: 2, texto: 'Vitrina nueva', archivos: [
      archivo('a.jpg', 'image/jpeg'),
      archivo('b.jpg', 'image/jpeg'),
    ]));
    final chats = await abrirChat(t, 4);
    expect(find.byType(EnviarMediaPantalla), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Vitrina nueva'), findsOneWidget, reason: 'el texto, de pie de la primera');
    expect(subidas, isEmpty);

    await t.tap(find.bySemanticsLabel('Enviar'));
    await esperarSubidas(t, 2);
    expect(find.byType(EnviarMediaPantalla), findsNothing);
    expect(subidas.length, 2);
    expect(campo(subidas.first, 'contenido'), 'Vitrina nueva');
    expect(campo(subidas.last, 'contenido') ?? '', '', reason: 'la segunda, sin pie');
    expect(caja(t), '', reason: 'con fotos, el texto ya fue de pie');
    await cerrarChat(t, chats);
  });
}
