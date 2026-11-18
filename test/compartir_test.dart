import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/compartir_entrante.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/compartir_con.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// «Compartir» de Android → GHM Chat (18 nov 2026): lo que cuenta `MainActivity` (`Compartidos.kt`), los diez chats del
/// envío rápido (los atajos del «Compartir» y la fila de arriba) y la pantalla «Compartir con…».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canal = MethodChannel('ghm.chat/compartir');
  final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final llamadas = <MethodCall>[];

  setUp(() {
    Apariencia.instancia.reiniciar();
    llamadas.clear();
    mensajero.setMockMethodCallHandler(canal, (l) async {
      llamadas.add(l);
      return l.method == 'recientes' ? true : null;
    });
    CompartirEntrante.instancia.actual.value = null;
  });

  tearDown(() {
    mensajero.setMockMethodCallHandler(canal, null);
    CompartirEntrante.instancia.actual.value = null;
  });

  Map<String, Object?> archivo(String nombre, String mime, {int bytes = 1000, int? ancho, int? alto}) =>
      {'ruta': '/cache/compartido/$nombre', 'nombre': nombre, 'mime': mime, 'bytes': bytes, if (ancho != null) 'ancho': ancho, if (alto != null) 'alto': alto};

  Map<String, Object?> lote(int n, {int total = 0, int hechos = 0, bool listo = true, String texto = '', String asunto = '', String atajo = '', List<Map<String, Object?>> archivos = const [], List<Map<String, Object?>> grandes = const [], int fallidos = 0}) => {
        'lote': n,
        'total': total,
        'hechos': hechos,
        'listo': listo,
        'texto': texto,
        'asunto': asunto,
        'atajo': atajo,
        'tipo': '*/*',
        'archivos': archivos,
        'grandes': grandes,
        'fallidos': fallidos,
      };

  Conversacion conv(int id, String titulo, String fecha, {String tipo = 'privada', bool archivado = false}) =>
      Conversacion.fromJson({...conversacionJson(id: id, titulo: titulo, tipo: tipo, archivado: archivado), 'fecha_ultimo_mensaje': fecha});

  group('Lo que cuenta Android', () {
    test('lo copiado, con su resumen; las fotos y los videos aparte de lo demás', () {
      final c = Compartido.fromMap(lote(3, total: 5, hechos: 5, archivos: [
        archivo('IMG_1.jpg', 'image/jpeg', ancho: 1600, alto: 1200),
        archivo('IMG_2.jpg', 'image/jpeg'),
        archivo('VID_3.mp4', 'video/mp4'),
        archivo('factura.pdf', 'application/pdf'),
      ], fallidos: 1));
      expect(c.lote, 3);
      expect(c.listo, isTrue);
      expect(c.resumen, '2 fotos, 1 video y 1 documento');
      expect(c.fotosYVideos.map((a) => a.nombre), ['IMG_1.jpg', 'IMG_2.jpg', 'VID_3.mp4']);
      expect(c.otros.single.nombre, 'factura.pdf');
      expect((c.archivos.first.ancho, c.archivos.first.alto), (1600, 1200));
      expect(c.fallidos, 1);
      expect(c.convDelAtajo, 0);
    });

    test('el chat del atajo del «Compartir», el texto con su asunto y lo que no trae nada', () {
      expect(Compartido.fromMap(lote(1, atajo: 'conv_57')).convDelAtajo, 57);
      expect(Compartido.fromMap(lote(1, atajo: 'otro_57')).convDelAtajo, 0);
      final enlace = Compartido.fromMap(lote(1, texto: 'https://grupohm.com/x', asunto: 'Mira esto'));
      expect(enlace.textoCompleto, 'Mira esto\nhttps://grupohm.com/x');
      expect(enlace.resumen, 'Un texto');
      expect(enlace.vacio, isFalse);
      expect(Compartido.fromMap(lote(1, texto: 'Mira esto: ya', asunto: 'Mira esto')).textoCompleto, 'Mira esto: ya', reason: 'no lo repite');
      expect(Compartido.fromMap(lote(1)).vacio, isTrue);
      final preparando = Compartido.fromMap(lote(2, total: 200, hechos: 37, listo: false));
      expect(preparando.resumen, '200 archivos');
    });

    test('un aviso atrasado de un envío anterior no tapa al nuevo; esperar a que esté listo', () async {
      final e = CompartirEntrante.instancia;
      e.poner(lote(5, total: 2, hechos: 1, listo: false));
      e.poner(lote(4, total: 9, hechos: 9));
      expect(e.actual.value!.lote, 5);
      final listo = e.cuandoEsteListo(5);
      e.poner(lote(5, total: 2, hechos: 2, archivos: [archivo('a.jpg', 'image/jpeg'), archivo('b.jpg', 'image/jpeg')]));
      expect((await listo)!.archivos.length, 2);

      final otro = e.cuandoEsteListo(6);
      expect(await otro, isNull, reason: 'no es el que hay');
      e.poner(lote(7, total: 3, listo: false));
      final cancelado = e.cuandoEsteListo(7);
      await e.cancelar(7);
      expect(await cancelado, isNull);
      expect(llamadas.last.method, 'cancelar');
      expect(llamadas.last.arguments, {'lote': 7});
    });
  });

  group('Envío rápido', () {
    test('los diez chats con lo último más reciente, sin los archivados', () {
      final lista = [
        for (var i = 1; i <= 14; i++) conv(i, 'Chat $i', '2026-11-${(i + 1).toString().padLeft(2, '0')} 09:00:00'),
        conv(99, 'Archivado', '2026-11-30 09:00:00', archivado: true),
      ];
      final r = recientesParaCompartir(lista);
      expect(r.length, 10);
      expect(r.first.id, 14);
      expect(r.map((c) => c.id), [14, 13, 12, 11, 10, 9, 8, 7, 6, 5]);
      expect(r.any((c) => c.archivado), isFalse);
    });

    testWidgets('se publican en Android al cambiar, con su icono, y no otra vez si no cambió nada', (t) async {
      final publicados = <List<Map<String, Object?>>>[];
      var acepta = false;
      final atajos = AtajosDeCompartir(publicar: (d) async {
        publicados.add(d);
        return acepta;
      });
      final lista = [for (var i = 1; i <= 3; i++) conv(i, 'Chat $i', '2026-11-1$i 09:00:00')];
      await t.runAsync(() => atajos.publicarYa(lista));
      expect(publicados.single.map((d) => d['conv']), [3, 2, 1]);
      expect(publicados.single.first['titulo'], 'Chat 3');
      expect(publicados.single.first['icono'], isA<Uint8List>(), reason: 'su icono en PNG, como el acceso directo');
      // Android no los tomó (la app de fondo): se reintenta.
      acepta = true;
      await t.runAsync(() => atajos.publicarYa(lista));
      expect(publicados.length, 2);
      await t.runAsync(() => atajos.publicarYa(lista));
      expect(publicados.length, 2, reason: 'sin cambios no se vuelve a publicar');
      await t.runAsync(() => atajos.publicarYa([...lista, conv(4, 'Nuevo', '2026-11-18 10:00:00')]));
      expect(publicados.last.first['conv'], 4);
      atajos.cerrar();
    });
  });

  group('«Compartir con…»', () {
    late ChatsEstado chats;
    Conversacion? elegida;
    var cerrada = false;

    setUp(() {
      chats = ChatsEstado(Api(cliente: MockClient((_) async => http.Response('{}', 200))), observarCicloDeVida: false)
        ..cargando = false
        ..conversaciones = [
          for (var i = 1; i <= 12; i++) conv(i, i == 3 ? 'José Gómez' : 'Chat $i', '2026-11-${(i + 1).toString().padLeft(2, '0')} 09:00:00'),
          conv(40, 'Ventas Oriente', '2026-10-01 09:00:00', tipo: 'grupo'),
          conv(41, 'Viejo archivado', '2026-11-30 09:00:00', archivado: true),
        ];
    });

    tearDown(() => chats.dispose());

    Future<void> abrir(WidgetTester t, int n) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      elegida = null;
      cerrada = false;
      await t.pumpWidget(MaterialApp(
        theme: Apariencia.instancia.temaMaterial,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                elegida = await Navigator.of(context).push<Conversacion>(MaterialPageRoute(builder: (_) => CompartirConPantalla(chats: chats, lote: n)));
                cerrada = true;
              },
              child: const Text('compartir'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('compartir'));
      await t.pumpAndSettle();
    }

    testWidgets('lo que se manda arriba (con lo que falta por preparar), el envío rápido con diez y tocar uno lo elige', (t) async {
      CompartirEntrante.instancia.poner(lote(8, total: 200, hechos: 37, listo: false));
      await abrir(t, 8);
      expect(find.text('Compartir con…'), findsOneWidget);
      expect(find.text('200 archivos'), findsOneWidget);
      expect(find.text('Preparando 37 de 200'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Envío rápido'), findsOneWidget);

      // Avanza la copia: la cabecera lo dice sola.
      CompartirEntrante.instancia.poner(lote(8, total: 2, hechos: 2, archivos: [archivo('IMG_1.jpg', 'image/jpeg'), archivo('VID_2.mp4', 'video/mp4')]));
      await t.pump();
      expect(find.text('1 foto y 1 video'), findsOneWidget);
      expect(find.text('Elige el chat al que va.'), findsOneWidget);
      expect(find.text('Preparando 37 de 200'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      // La fila de los diez, del más reciente al más viejo: el archivado no sale.
      expect(find.byKey(const ValueKey('compartir_rapido_12')), findsOneWidget);
      expect(find.byKey(const ValueKey('compartir_rapido_41')), findsNothing);
      await t.dragUntilVisible(find.byKey(const ValueKey('compartir_rapido_3')), find.byKey(const ValueKey('compartir_rapido')), const Offset(-200, 0));
      await t.ensureVisible(find.byKey(const ValueKey('compartir_rapido_3')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('compartir_rapido_2'), skipOffstage: false), findsNothing, reason: 'son diez: del 12 al 3');

      await t.tap(find.byKey(const ValueKey('compartir_rapido_3')));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
      expect(elegida?.id, 3);
    });

    testWidgets('buscar sin acentos filtra todos los chats (también los grupos) y sin nada lo dice', (t) async {
      CompartirEntrante.instancia.poner(lote(9, texto: 'https://grupohm.com/x'));
      await abrir(t, 9);
      expect(find.text('Un texto'), findsOneWidget);
      expect(find.text('https://grupohm.com/x'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'jose');
      await t.pumpAndSettle();
      expect(find.text('Envío rápido'), findsNothing, reason: 'buscando, solo la lista');
      expect(find.text('Resultados'), findsOneWidget);
      expect(find.byKey(const ValueKey('compartir_chat_3')), findsOneWidget);
      expect(find.byKey(const ValueKey('compartir_chat_4')), findsNothing);

      await t.enterText(find.byType(TextField), 'oriente');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('compartir_chat_40')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('compartir_chat_40')));
      await t.pumpAndSettle();
      expect(elegida?.id, 40);

      await abrir(t, 9);
      await t.enterText(find.byType(TextField), 'nadie así');
      await t.pumpAndSettle();
      expect(find.text('Ningún chat con «nadie así».'), findsOneWidget);
    });

    testWidgets('cerrar con la ✕ no elige nada', (t) async {
      await abrir(t, 10);
      await t.tap(find.byTooltip('Cancelar'));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
      expect(elegida, isNull);
    });

    testWidgets('los archivos (no fotos) piden «Enviar a…» con cada uno y su peso', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      bool? ok;
      final archivos = [
        for (var i = 1; i <= 7; i++) ArchivoCompartido(ruta: '/c/doc$i.pdf', nombre: 'doc$i.pdf', mime: 'application/pdf', bytes: 54400),
      ];
      await t.pumpWidget(MaterialApp(
        theme: Apariencia.instancia.temaMaterial,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => ok = await confirmarArchivosCompartidos(context, archivos: archivos, destino: 'Ana Pérez'),
              child: const Text('confirmar'),
            ),
          ),
        ),
      ));
      await t.tap(find.text('confirmar'));
      await t.pumpAndSettle();
      expect(find.text('Enviar a Ana Pérez'), findsOneWidget);
      expect(find.text('7 archivos'), findsOneWidget);
      expect(find.text('doc1.pdf'), findsOneWidget);
      expect(find.text('53,1 KB'), findsNWidgets(5));
      expect(find.text('y 2 más'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('compartir_enviar_archivos')));
      await t.pumpAndSettle();
      expect(ok, isTrue);
    });
  });

  test('buscar sin mayúsculas ni acentos', () {
    expect(buscable('  José Ñúñez '), 'jose nunez');
    expect(buscable('VENTAS Oriente'), 'ventas oriente');
  });
}
