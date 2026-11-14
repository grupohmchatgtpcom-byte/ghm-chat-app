import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/medios_telefono.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/adjuntar.dart';
import 'package:chat_ghm/ui/adjuntar_musica.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:provider/provider.dart';

import 'adjuntar_apoyo.dart';
import 'apoyo.dart';

/// Lo que encontró la revisión de la hoja de 📎 (14 nov 2026, hallazgos 1 a 10; el 15 está en `adjuntar_test.dart` y
/// los del mapa, del 11 al 14, en `ubicacion_arreglos_test.dart`): cada caso, con lo que tiene que pasar.
void main() {
  late MediosFalsos medios;
  late SelectoresFalsos selectores;
  final fuenteAntes = FuenteDeMedios.instancia;
  final selectoresAntes = SelectoresDelSistema.instancia;
  final ubicadorAntes = Ubicador.instancia;
  final geoAntes = Geocodificador.instancia;

  setUp(() {
    Apariencia.instancia.reiniciar();
    medios = MediosFalsos();
    selectores = SelectoresFalsos();
    FuenteDeMedios.instancia = medios;
    SelectoresDelSistema.instancia = selectores;
    Ubicador.instancia = UbicadorFalso()..ultima = const Posicion(lat: 9.7457, lng: -63.1832, precision: 12);
    Geocodificador.instancia = GeoFalso();
  });

  tearDown(() {
    FuenteDeMedios.instancia = fuenteAntes;
    SelectoresDelSistema.instancia = selectoresAntes;
    Ubicador.instancia = ubicadorAntes;
    Geocodificador.instancia = geoAntes;
    MusicaControl.crearReproductor = null;
  });

  Adjuntado? resultado;
  var cerrada = false;

  Future<void> abrir(WidgetTester t, {List<Map<String, dynamic>> gente = const [], Archivos? archivos}) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    resultado = null;
    cerrada = false;
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                resultado = await mostrarHojaAdjuntar(
                  context,
                  puedeArchivos: true,
                  ubicacionEnVivo: false,
                  buscarContactos: (q) async => gente,
                  destino: 'Ana Pérez',
                  archivos: archivos,
                );
                cerrada = true;
              },
              child: const Text('abrir la hoja'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('abrir la hoja'));
    await t.pumpAndSettle();
  }

  Future<void> pestana(WidgetTester t, String nombre) async {
    await t.tap(find.byKey(ValueKey('pestana_$nombre')));
    await t.pumpAndSettle();
  }

  /// La app se va a los ajustes del teléfono y vuelve, como lo dice Android.
  Future<void> alFondoYDeVuelta(WidgetTester t) async {
    for (final e in [AppLifecycleState.paused, AppLifecycleState.resumed]) {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/lifecycle', const StringCodec().encodeMessage(e.toString()), (_) {});
    }
    await t.pumpAndSettle();
  }

  // ── 1 y 5: la foto que prepara la galería ───────────────────────────────────────────────────────────────────────────
  group('La foto que prepara la galería (photo_manager de verdad, con su canal de mentira)', () {
    late Directory tmp;
    final pedidas = <Map<Object?, Object?>>[];
    const canal = MethodChannel('com.fluttercandies/photo_manager');
    const rutas = MethodChannel('plugins.flutter.io/path_provider');

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('adjuntar_galeria_');
      pedidas.clear();
      final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      mensajero.setMockMethodCallHandler(canal, (llamada) async {
        if (llamada.method != 'getThumb') return null;
        final a = llamada.arguments as Map<Object?, Object?>;
        pedidas.add(a);
        return Uint8List.fromList(utf8.encode('miniatura de ${a['id']}'));
      });
      mensajero.setMockMethodCallHandler(rutas, (llamada) async => tmp.path);
    });

    tearDown(() {
      final mensajero = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      mensajero.setMockMethodCallHandler(canal, null);
      mensajero.setMockMethodCallHandler(rutas, null);
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    MedioTelefono medio(String id, String nombre, String mime) => MedioTelefono(
          id: id,
          tipo: TipoMedio.imagen,
          nombre: nombre,
          fecha: DateTime(2026, 11, 14),
          ancho: 4000,
          alto: 3000,
          mime: mime,
          dato: AssetEntity(id: id, typeInt: AssetType.image.index, width: 4000, height: 3000, title: nombre, mimeType: mime),
        );

    test('1: un PNG o un WebP (con transparencia) sale en PNG, no en JPEG con el fondo negro', () async {
      final f = MediosDelTelefono();
      for (final (id, nombre, mime) in [('12', 'descarga.png', 'image/png'), ('13', 'logo.webp', 'image/webp')]) {
        final r = await f.paraEnviar(medio(id, nombre, mime));
        final opcion = pedidas.last['option'] as Map<Object?, Object?>;
        expect(opcion['format'], ThumbnailFormat.png.index, reason: '$nombre: el JPEG no tiene canal alfa');
        expect(r!.mime, 'image/png', reason: nombre);
        expect(r.ruta, endsWith('.png'), reason: nombre);
        expect(r.nombre, endsWith('.png'), reason: nombre);
      }
      // Una foto de la cámara sigue en JPEG 80, achicada a 1600 px con su proporción.
      final jpg = await f.paraEnviar(medio('14', 'IMG_20261114.jpg', 'image/jpeg'));
      final opcion = pedidas.last['option'] as Map<Object?, Object?>;
      expect((opcion['format'], opcion['quality'], opcion['width'], opcion['height']), (ThumbnailFormat.jpeg.index, 80, 1600, 1200));
      expect((jpg!.mime, jpg.nombre), ('image/jpeg', 'IMG_20261114.jpg'));
    });

    test('5: dos fotos con el mismo nombre (de dos carpetas) no se pisan en la carpeta temporal', () async {
      final f = MediosDelTelefono();
      final a = await f.paraEnviar(medio('21', 'IMG_0001.jpg', 'image/jpeg'));
      final b = await f.paraEnviar(medio('22', 'IMG_0001.jpg', 'image/jpeg'));
      expect(a!.ruta, isNot(b!.ruta));
      expect(File(a.ruta).readAsStringSync(), 'miniatura de 21', reason: 'la segunda no pisó a la primera');
      expect(File(b.ruta).readAsStringSync(), 'miniatura de 22');
      expect((a.nombre, b.nombre), ('IMG_0001.jpg', 'IMG_0001.jpg'), reason: 'el nombre que se ve, el de siempre');
    });
  });

  // ── 2: «sin compresión» (el servidor guarda el original como documento) ─────────────────────────────────────────────
  test('2: una foto HEIF de «sin compresión» lleva su tipo (el servidor ya la acepta como documento)', () {
    expect(mimeDeNombre('IMG_20261114.heif'), 'image/heif');
    expect(mimeDeNombre('IMG_20261114.heic'), 'image/heic');
    expect(mimeDeNombre('VID_20261114.3gp'), 'video/3gpp');
  });

  // ── 3: cambiar de pestaña mientras se prepara ───────────────────────────────────────────────────────────────────────
  group('3: cambiar de pestaña mientras se prepara no deja el botón girando: lo elegido sale igual', () {
    testWidgets('Galería', (t) async {
      medios.fotos = [foto('a'), foto('b')];
      medios.esperaArchivos = Completer();
      await abrir(t);
      await t.tap(find.byKey(const ValueKey('medio_a')));
      await t.tap(find.byKey(const ValueKey('medio_b')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pump();
      await pestana(t, 'archivo');
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect((resultado as AdjuntarMedios).elegidos.map((e) => e.nombre), ['IMG_a.jpg', 'IMG_b.jpg']);
    });

    testWidgets('Archivo', (t) async {
      medios.lorecientes = [foto('x')];
      medios.esperaArchivos = Completer();
      await abrir(t);
      await pestana(t, 'archivo');
      await t.tap(find.text('IMG_x.jpg'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pump();
      await pestana(t, 'contacto');
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect((resultado as AdjuntarArchivos).lista.single.nombre, 'IMG_x.jpg');
    });

    testWidgets('Música', (t) async {
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      await t.tap(find.text('Blow Me Away'));
      await t.pump();
      medios.esperaArchivos = Completer();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pump();
      await pestana(t, 'archivo');
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect((resultado as AdjuntarArchivos).lista.single.nombre, 'Blow Me Away.mp3');
    });
  });

  // ── 4: lo que no se pudo leer, dicho en el chat ─────────────────────────────────────────────────────────────────────
  group('4: lo que no se pudo leer del teléfono se dice en el chat, no en la hoja que se cierra', () {
    final conv = Conversacion.fromJson(conversacionJson(id: 5));

    Future<ChatsEstado> abrirChat(WidgetTester t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
        return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
      }));
      final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
      final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
        ..arranque = Arranque.fromJson({'usuario': {'id': 3, 'nombre': 'Yo'}, 'permisos': {'enviar_archivos': true}});
      await t.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: chats)],
        child: MaterialApp(home: ConversacionPantalla(conversacion: conv, chats: chats)),
      ));
      await t.pumpAndSettle();
      return chats;
    }

    Future<void> cerrarChat(WidgetTester t, ChatsEstado chats) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      chats.dispose();
    }

    testWidgets('Archivo: de tres, uno ya no está en el teléfono', (t) async {
      medios.lorecientes = [foto('x'), foto('y'), foto('z')];
      medios.ilegibles.add('y');
      final chats = await abrirChat(t);
      await t.tap(find.byTooltip('Adjuntar'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pestana_archivo')));
      await t.pumpAndSettle();
      // A media altura el tercero queda detrás de las pestañas: la hoja, arriba.
      await t.drag(find.text('Archivos recientes'), const Offset(0, -500));
      await t.pumpAndSettle();
      for (final n in ['IMG_x.jpg', 'IMG_y.jpg', 'IMG_z.jpg']) {
        await t.tap(find.text(n));
        await t.pump();
      }
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pestana_archivo')), findsNothing, reason: 'la hoja se cerró');
      // En el mismo aviso que lo demás de la subida (aquí, los dos de mentira que no están en el disco).
      expect(find.textContaining('Uno no se pudo leer del teléfono.'), findsOneWidget);
      await cerrarChat(t, chats);
    });

    testWidgets('Música: la canción que no se pudo leer también se dice', (t) async {
      medios.canciones = [cancion('1', 'Blow Me Away'), cancion('2', 'Impossible')];
      medios.ilegibles.add('2');
      final chats = await abrirChat(t);
      await t.tap(find.byTooltip('Adjuntar'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pestana_musica')));
      await t.pumpAndSettle();
      await t.tap(find.text('Blow Me Away'));
      await t.tap(find.text('Impossible'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      expect(find.textContaining('Uno no se pudo leer del teléfono.'), findsOneWidget);
      await cerrarChat(t, chats);
    });

    testWidgets('Galería: la que no se pudo leer va en lo que devuelve la hoja (la vista previa la dice el chat)', (t) async {
      medios.fotos = [foto('a'), foto('b')];
      medios.ilegibles.add('b');
      await abrir(t);
      await t.tap(find.byKey(const ValueKey('medio_a')));
      await t.tap(find.byKey(const ValueKey('medio_b')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      final r = resultado as AdjuntarMedios;
      expect((r.elegidos.single.nombre, r.ilegibles), ('IMG_a.jpg', 1));
      expect(avisoDeIlegibles(r.ilegibles, fotos: true), 'Una no se pudo leer del teléfono.');
      expect(avisoDeIlegibles(3), '3 no se pudieron leer del teléfono.');
      expect(avisoDeIlegibles(0), isNull);
    });
  });

  // ── 6: lo que suena en Música ───────────────────────────────────────────────────────────────────────────────────────
  group('6: ▶ y salir mientras carga no deja la canción sonando', () {
    testWidgets('al cambiar de pestaña', (t) async {
      final jugador = ReproductorFalso();
      MusicaControl.crearReproductor = () => jugador;
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      medios.esperaArchivos = Completer();
      await t.tap(find.byTooltip('Escuchar'));
      await t.pump();
      await pestana(t, 'galeria');
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect(jugador.pedidos, isNot(contains('play')));
    });

    testWidgets('al cerrar la hoja', (t) async {
      final jugador = ReproductorFalso();
      MusicaControl.crearReproductor = () => jugador;
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      medios.esperaArchivos = Completer();
      await t.tap(find.byTooltip('Escuchar'));
      await t.pump();
      await t.tapAt(const Offset(180, 60));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect(jugador.pedidos, isNot(contains('play')), reason: 'nada suena con la hoja cerrada');
      if (jugador.pedidos.isNotEmpty) expect(jugador.pedidos.last, 'dispose', reason: 'y lo que se creó, se libera');
    });

    testWidgets('y sin salir, suena (el turno no estorba)', (t) async {
      final jugador = ReproductorFalso();
      MusicaControl.crearReproductor = () => jugador;
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      await t.tap(find.byTooltip('Escuchar'));
      await t.pumpAndSettle();
      expect(jugador.pedidos, ['stop', 'setFilePath /telefono/Blow Me Away.mp3', 'play']);
      expect(find.byTooltip('Pausar'), findsOneWidget);
    });
  });

  // ── 7: el buscador de Música al volver ──────────────────────────────────────────────────────────────────────────────
  testWidgets('7: al volver a Música, el buscador enseña lo que filtra', (t) async {
    medios.canciones = [cancion('1', 'Salsa de la buena'), cancion('2', 'Impossible')];
    await abrir(t);
    await pestana(t, 'musica');
    await t.enterText(find.byType(TextField), 'salsa');
    await t.pumpAndSettle();
    expect(find.text('Impossible'), findsNothing);
    await pestana(t, 'galeria');
    await pestana(t, 'musica');
    expect(find.widgetWithText(TextField, 'salsa'), findsOneWidget);
    expect(find.text('Impossible'), findsNothing);
  });

  // ── 8: los permisos ─────────────────────────────────────────────────────────────────────────────────────────────────
  group('8: «Dar permiso» no salta a los ajustes si Android acaba de preguntar; si ya no pregunta, «Abrir ajustes»', () {
    test('Android no preguntó si dijo que no al instante (photo_manager no lo distingue)', () {
      PermisoMedios de(PermissionState s, int ms) => MediosDelTelefono.clasificar(s, pidio: true, tardo: Duration(milliseconds: ms));
      expect(de(PermissionState.authorized, 40), PermisoMedios.todo);
      expect(de(PermissionState.limited, 2000), PermisoMedios.parcial);
      expect(de(PermissionState.denied, 60), PermisoMedios.denegadoSiempre, reason: 'sin diálogo');
      expect(de(PermissionState.denied, 2000), PermisoMedios.denegado, reason: 'enseñó el diálogo y tocaron «No permitir»');
      expect(MediosDelTelefono.clasificar(PermissionState.denied, pidio: false), PermisoMedios.denegado, reason: 'sin pedirlo no se sabe');
    });

    testWidgets('Galería: dijo que no', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      medios.respuestaAlPedir = PermisoMedios.denegado;
      await abrir(t);
      await t.tap(find.text('Dar permiso'));
      await t.pumpAndSettle();
      expect(medios.pedidos, isNot(contains('ajustes')), reason: 'Android preguntó y la persona dijo que no');
      expect(find.text('Dar permiso'), findsOneWidget);
    });

    testWidgets('Galería: Android ya no pregunta; en los ajustes da el permiso y, al volver, salen las fotos', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      await abrir(t);
      medios.respuestaAlPedir = PermisoMedios.denegadoSiempre;
      await t.tap(find.text('Dar permiso'));
      await t.pumpAndSettle();
      expect(medios.pedidos, isNot(contains('ajustes')), reason: 'pedirlo no abre los ajustes por su cuenta');
      expect(find.text('Dar permiso'), findsNothing);
      await t.tap(find.text('Abrir ajustes'));
      await t.pumpAndSettle();
      expect(medios.pedidos.last, 'ajustes');
      medios.permisoFotos = PermisoMedios.todo;
      medios.fotos = [foto('a')];
      await alFondoYDeVuelta(t);
      expect(find.byKey(const ValueKey('medio_a')), findsOneWidget);
      expect(find.text('Abrir ajustes'), findsNothing);
    });

    testWidgets('Música: dijo que no', (t) async {
      medios.permisoMusica = PermisoMedios.denegado;
      medios.respuestaAlPedir = PermisoMedios.denegado;
      await abrir(t);
      await pestana(t, 'musica');
      await t.tap(find.text('Dar permiso'));
      await t.pumpAndSettle();
      expect(medios.pedidos, isNot(contains('ajustes')));
    });

    testWidgets('Música: Android ya no pregunta; al volver de los ajustes con el permiso, las canciones', (t) async {
      medios.permisoMusica = PermisoMedios.denegado;
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      medios.respuestaAlPedir = PermisoMedios.denegadoSiempre;
      await t.tap(find.text('Dar permiso'));
      await t.pumpAndSettle();
      expect(medios.pedidos, isNot(contains('ajustes')));
      await t.tap(find.text('Abrir ajustes'));
      await t.pumpAndSettle();
      expect(medios.pedidos.last, 'ajustes');
      medios.permisoMusica = PermisoMedios.todo;
      await alFondoYDeVuelta(t);
      expect(find.text('Blow Me Away'), findsOneWidget);
    });

    testWidgets('Archivo: «Permitir» y Android ya no pregunta: lo dice y lleva a los ajustes', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      medios.permisoMusica = PermisoMedios.denegado;
      medios.lorecientes = [foto('x')];
      await abrir(t);
      await pestana(t, 'archivo');
      await t.drag(find.text('Archivos recientes'), const Offset(0, -500));
      await t.pumpAndSettle();
      medios.respuestaAlPedir = PermisoMedios.denegadoSiempre;
      await t.tap(find.text('Permitir'));
      await t.pumpAndSettle();
      expect(find.text('Permitir'), findsNothing, reason: 'antes la línea volvía igual y el botón no hacía nada');
      expect(find.textContaining('Android ya no lo pregunta'), findsOneWidget);
      await t.tap(find.text('Abrir ajustes'));
      await t.pumpAndSettle();
      expect(medios.pedidos.last, 'ajustes');
      medios.permisoFotos = PermisoMedios.todo;
      await alFondoYDeVuelta(t);
      expect(find.text('IMG_x.jpg'), findsOneWidget);
    });
  });

  // ── 9: Música va como audio ─────────────────────────────────────────────────────────────────────────────────────────
  test('9: lo de «Música» va con como_audio=1, también al reintentar desde la cola', () {
    // Un .m4a de Android: finfo dice video/mp4; con la marca, la burbuja (y el servidor) lo toman como audio.
    final m4a = EnvioArchivo(ruta: '/t/Grabación.m4a', nombre: 'Grabación.m4a', mime: 'video/mp4', comoAudio: true);
    expect(m4a.tipo, 'audio');
    final campos = camposDeSubida(conv: 5, envio: m4a, clienteUuid: 'u');
    expect(campos['como_audio'], '1');
    expect(campos.containsKey('como_documento'), isFalse);
    expect(campos.containsKey('nota_voz'), isFalse);
    final deLaCola = EnvioArchivo.fromJson(jsonDecode(jsonEncode(m4a.toJson())) as Map<String, dynamic>);
    expect(camposDeSubida(conv: 5, envio: deLaCola.enRuta('/cola/1.m4a'), clienteUuid: 'u')['como_audio'], '1');
    // Lo demás no lo lleva.
    final pdf = EnvioArchivo(ruta: '/t/a.pdf', nombre: 'a.pdf', mime: 'application/pdf');
    expect(camposDeSubida(conv: 5, envio: pdf, clienteUuid: 'u').containsKey('como_audio'), isFalse);
    expect(pdf.toJson().containsKey('como_audio'), isFalse);
    expect((mimeDeNombre('llamada.amr'), mimeDeNombre('disco.flac')), ('audio/amr', 'audio/flac'));
  });

  // ── 10: las listas largas ───────────────────────────────────────────────────────────────────────────────────────────
  group('10: las listas largas se arman a medida que se ven', () {
    testWidgets('Contacto con 500 personas', (t) async {
      final gente = [for (var i = 0; i < 500; i++) {'id': i + 1, 'nombre_display': 'Persona ${i.toString().padLeft(3, '0')}', 'cargo': 'VENDEDOR'}];
      await abrir(t, gente: gente);
      await pestana(t, 'contacto');
      expect(find.text('Persona 000'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Persona \d+$'), skipOffstage: false).evaluate().length, lessThan(60));
    });

    testWidgets('Música con 1000 canciones', (t) async {
      medios.canciones = [for (var i = 0; i < 1000; i++) cancion('$i', 'Canción ${i.toString().padLeft(4, '0')}')];
      await abrir(t);
      await pestana(t, 'musica');
      expect(find.text('Canción 0000'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Canción \d+$'), skipOffstage: false).evaluate().length, lessThan(60));
      // Y al buscar, igual.
      await t.enterText(find.byType(TextField), 'cancion 0');
      await t.pumpAndSettle();
      expect(find.textContaining(RegExp(r'^Canción \d+$'), skipOffstage: false).evaluate().length, lessThan(60));
    });

    testWidgets('«GHM Chat» con 300 archivos bajados', (t) async {
      final bajados = [
        for (var i = 0; i < 300; i++)
          ArchivoBajado(
            ruta: '/bajados/doc_$i.pdf',
            nombre: 'Documento ${i.toString().padLeft(3, '0')}.pdf',
            mime: 'application/pdf',
            tamanio: 1000,
            fecha: DateTime(2026, 11, 14, 9).subtract(Duration(minutes: i)),
          ),
      ];
      await abrir(t, archivos: ArchivosFalsos(bajados));
      await pestana(t, 'archivo');
      await t.tap(find.text('GHM Chat'));
      await t.pumpAndSettle();
      expect(find.text('Documento 000.pdf'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Documento \d+\.pdf$'), skipOffstage: false).evaluate().length, lessThan(60));
    });
  });
}

/// Lo bajado del chat, de mentira.
class ArchivosFalsos extends Archivos {
  ArchivosFalsos(this.lista) : super(Api(cliente: MockClient((_) async => respuestaJson({'ok': true}))), carpeta: () async => Directory.systemTemp);

  final List<ArchivoBajado> lista;

  @override
  Future<List<ArchivoBajado>> bajados() async => lista;
}
