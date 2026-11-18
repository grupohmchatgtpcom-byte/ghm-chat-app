import 'dart:async';

import 'package:chat_ghm/api/medios_telefono.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:chat_ghm/ui/adjuntar.dart';
import 'package:chat_ghm/ui/adjuntar_galeria.dart';
import 'package:chat_ghm/ui/adjuntar_ubicacion.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'adjuntar_apoyo.dart';

/// 📎 como Telegram (14 nov 2026): la hoja con sus pestañas Galería · Archivo · Ubicación · Contacto · Música, y lo que
/// devuelve cada una para que la conversación lo mande por su camino de siempre.
void main() {
  late MediosFalsos medios;
  late SelectoresFalsos selectores;
  late UbicadorFalso ubicador;
  late GeoFalso geo;
  final fuenteAntes = FuenteDeMedios.instancia;
  final selectoresAntes = SelectoresDelSistema.instancia;
  final ubicadorAntes = Ubicador.instancia;
  final geoAntes = Geocodificador.instancia;

  setUp(() {
    Apariencia.instancia.reiniciar();
    medios = MediosFalsos();
    selectores = SelectoresFalsos();
    ubicador = UbicadorFalso()..ultima = const Posicion(lat: 9.7457, lng: -63.1832, precision: 12);
    geo = GeoFalso();
    FuenteDeMedios.instancia = medios;
    SelectoresDelSistema.instancia = selectores;
    Ubicador.instancia = ubicador;
    Geocodificador.instancia = geo;
  });

  tearDown(() {
    FuenteDeMedios.instancia = fuenteAntes;
    SelectoresDelSistema.instancia = selectoresAntes;
    Ubicador.instancia = ubicadorAntes;
    Geocodificador.instancia = geoAntes;
    Apariencia.instancia.reiniciar();
  });

  Adjuntado? resultado;
  var cerrada = false;
  final buscados = <String>[];

  /// Un teléfono de 360 × 780 con un botón que abre la hoja y guarda lo que devuelve.
  Future<void> abrir(WidgetTester t, {bool puedeArchivos = true, bool enVivo = false, List<Map<String, dynamic>> gente = const []}) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    resultado = null;
    cerrada = false;
    buscados.clear();
    // De cero: una hoja que quedó abierta de antes no tapa el botón.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(
      theme: Apariencia.instancia.temaMaterial,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                resultado = await mostrarHojaAdjuntar(
                  context,
                  puedeArchivos: puedeArchivos,
                  ubicacionEnVivo: enVivo,
                  buscarContactos: (q) async {
                    buscados.add(q);
                    return [for (final p in gente) if (q.isEmpty || '${p['nombre_display']}'.toLowerCase().contains(q.toLowerCase())) p];
                  },
                  destino: 'Ana Pérez',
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

  group('La hoja', () {
    testWidgets('abre a media altura en la Galería, con las cinco pestañas de Telegram, y cambia de una a otra', (t) async {
      medios.fotos = [foto('a')];
      await abrir(t);
      for (final p in ['galeria', 'archivo', 'ubicacion', 'contacto', 'musica']) {
        expect(find.byKey(ValueKey('pestana_$p')), findsOneWidget, reason: p);
      }
      expect(find.text('Artículo'), findsNothing);
      expect(find.text('Lista'), findsNothing);
      // La cámara va primero.
      expect(find.byKey(const ValueKey('galeria_foto')), findsOneWidget);
      expect(find.byKey(const ValueKey('medio_a')), findsOneWidget);
      // A media altura (el 60 % de Telegram): el chat se ve detrás. Se mide lo de arriba de la hoja (la cámara, debajo del
      // asa): la barra de pestañas va siempre al pie y la caja de la hoja mide la pantalla entera a cualquier altura.
      expect(t.getTopLeft(find.byKey(const ValueKey('galeria_foto'))).dy, closeTo(780 * 0.4 + altoAsa, 2));

      await pestana(t, 'archivo');
      expect(find.text('Almacenamiento interno'), findsOneWidget);
      expect(find.text('Explora tu sistema de archivos'), findsOneWidget);
      expect(find.text('GHM Chat'), findsOneWidget);
      expect(find.text('Lo que bajaste del chat'), findsOneWidget);
      expect(find.text('Envía imágenes sin compresión'), findsOneWidget);
      expect(find.text('Archivos recientes'), findsOneWidget);

      await pestana(t, 'ubicacion');
      expect(find.text('Enviar mi ubicación actual'), findsOneWidget);
      expect(find.text('Ubicación en tiempo real…'), findsOneWidget);

      await pestana(t, 'contacto');
      expect(find.text('Buscar contactos'), findsOneWidget);

      await pestana(t, 'musica');
      expect(find.text('Buscar música'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('un rol sin archivos ve solo Ubicación y Contacto, y abre en Ubicación', (t) async {
      await abrir(t, puedeArchivos: false);
      expect(find.byKey(const ValueKey('pestana_galeria')), findsNothing);
      expect(find.byKey(const ValueKey('pestana_archivo')), findsNothing);
      expect(find.byKey(const ValueKey('pestana_musica')), findsNothing);
      expect(find.byKey(const ValueKey('pestana_ubicacion')), findsOneWidget);
      expect(find.byKey(const ValueKey('pestana_contacto')), findsOneWidget);
      expect(find.text('Enviar mi ubicación actual'), findsOneWidget);
      expect(medios.pedidos, isEmpty, reason: 'no pide ver la galería');
    });

    testWidgets('tocar fuera la cierra sin elegir nada', (t) async {
      await abrir(t);
      await t.tapAt(const Offset(180, 60));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
      expect(resultado, isNull);
    });

    testWidgets('arrastrada por el asa hasta cerrarse, no se lleva la pantalla de debajo (el chat)', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final navegador = GlobalKey<NavigatorState>();
      await t.pumpWidget(MaterialApp(navigatorKey: navegador, home: const Scaffold(body: Text('lista de chats'))));
      navegador.currentState!.push(MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              const Text('pantalla del chat'),
              TextButton(
                onPressed: () => mostrarHojaAdjuntar(context, puedeArchivos: false, ubicacionEnVivo: false, buscarContactos: (_) async => [], destino: 'Ana'),
                child: const Text('📎'),
              ),
            ],
          ),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('📎'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pestana_ubicacion')), findsOneWidget);
      // El asa está arriba de la hoja (a media altura: 780 × 0,4 = 312).
      await t.dragFrom(const Offset(180, 318), const Offset(0, 600));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pestana_ubicacion')), findsNothing, reason: 'la hoja se cerró');
      expect(find.text('pantalla del chat'), findsOneWidget, reason: 'un segundo «pop» se llevaba el chat');
    });

    testWidgets('arrastrada hasta arriba lleva la cabecera con ← y el título', (t) async {
      medios.fotos = [for (var i = 0; i < 30; i++) foto('f$i')];
      await abrir(t);
      expect(find.byTooltip('Cerrar'), findsNothing);
      await t.drag(find.byKey(const ValueKey('medio_f3')), const Offset(0, -700));
      await t.pumpAndSettle();
      expect(find.byTooltip('Cerrar'), findsOneWidget);
      // El título de la cabecera (la pestaña «Galería» de abajo está siempre).
      expect(find.descendant(of: find.byType(TituloDeGaleria), matching: find.text('Galería')), findsOneWidget);
      expect(t.getTopLeft(find.byType(TituloDeGaleria)).dy, lessThan(80), reason: 'arriba del todo');
      await t.tap(find.byTooltip('Cerrar'));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
    });
  });

  group('Galería', () {
    testWidgets('marcar dos pone 1 y 2 en su círculo, y enviar las da en ese orden para la vista previa', (t) async {
      medios.fotos = [foto('a'), foto('b'), video('c')];
      await abrir(t);
      expect(find.text('0:18'), findsOneWidget, reason: 'el video con su duración');
      expect(find.bySemanticsLabel('Enviar 2'), findsNothing);

      await t.tap(find.byKey(const ValueKey('medio_b')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('medio_c')));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('medio_b')), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('medio_c')), matching: find.text('2')), findsOneWidget);
      expect(find.byKey(const ValueKey('adjuntar_enviar')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      final r = resultado;
      expect(r, isA<AdjuntarMedios>());
      final elegidos = (r as AdjuntarMedios).elegidos;
      expect(elegidos.map((e) => e.nombre), ['IMG_b.jpg', 'VID_c.mp4'], reason: 'en el orden en que se marcaron');
      expect(elegidos.first.ruta, '/cache/IMG_b_1600.jpg', reason: 'la foto achicada, no la original');
      expect(elegidos.first.mime, 'image/jpeg');
      expect(elegidos.last.mime, 'video/mp4', reason: 'el video, tal cual');
    });

    testWidgets('desmarcar una corre el número de las demás', (t) async {
      medios.fotos = [foto('a'), foto('b')];
      await abrir(t);
      await t.tap(find.byKey(const ValueKey('medio_a')));
      await t.tap(find.byKey(const ValueKey('medio_b')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('medio_a')));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('medio_b')), matching: find.text('1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('medio_a')), matching: find.text('1')), findsNothing);
    });

    testWidgets('la celda de la cámara: arriba la foto, abajo el video', (t) async {
      await abrir(t);
      await t.tap(find.byKey(const ValueKey('galeria_foto')));
      await t.pumpAndSettle();
      expect(resultado, isA<AdjuntarFoto>());

      await abrir(t);
      expect(t.getSize(find.byKey(const ValueKey('galeria_video'))).height, greaterThanOrEqualTo(48), reason: 'su toque, de 48 dp');
      await t.tap(find.byKey(const ValueKey('galeria_video')));
      await t.pumpAndSettle();
      expect(resultado, isA<AdjuntarVideo>());
    });

    testWidgets('sin permiso lo dice y ofrece la galería del teléfono (lo de antes)', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      selectores.devolver = [(ruta: '/cache/scaled_1.jpg', nombre: 'scaled_1.jpg', mime: 'image/jpeg')];
      await abrir(t);
      expect(find.text('La app no puede ver tus fotos'), findsOneWidget);
      expect(find.text('Dar permiso'), findsOneWidget);
      expect(find.byKey(const ValueKey('galeria_foto')), findsOneWidget, reason: 'la cámara sigue');

      await t.tap(find.text('Abrir la galería'));
      await t.pumpAndSettle();
      expect(selectores.pedidos, ['fotosYVideos']);
      expect((resultado as AdjuntarMedios).elegidos.single.ruta, '/cache/scaled_1.jpg');
    });

    testWidgets('«Dar permiso» lo pide otra vez, sin saltar a los ajustes (eso es «Abrir ajustes», si Android ya no pregunta)', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      await abrir(t);
      await t.tap(find.text('Dar permiso'));
      await t.pumpAndSettle();
      expect(medios.pedidos, ['permiso fotos', 'permiso fotos']);
    });

    testWidgets('con acceso parcial (Android 14) lo dice y deja elegir más', (t) async {
      medios.permisoFotos = PermisoMedios.parcial;
      medios.fotos = [foto('a')];
      await abrir(t);
      expect(find.text('Ves solo las fotos que elegiste'), findsOneWidget);
      expect(find.byKey(const ValueKey('medio_a')), findsOneWidget, reason: 'las que sí dejó ver');
      await t.tap(find.text('Elegir más'));
      await t.pumpAndSettle();
      expect(medios.pedidos, contains('elegirMas'));
    });

    testWidgets('sin fotos en el teléfono no queda vacía sin explicar', (t) async {
      await abrir(t);
      expect(find.text('No hay fotos ni videos'), findsOneWidget);
      expect(find.text('Abrir la galería'), findsOneWidget);
    });

    test('hasta 500 de una vez (18 nov 2026: «mínimo 200»; antes 10, como el selector de antes)', () async {
      final c = GaleriaControl(medios);
      expect(GaleriaControl.maximo, greaterThanOrEqualTo(200));
      for (var i = 0; i < GaleriaControl.maximo; i++) {
        expect(c.alternar(foto('$i')), isTrue);
      }
      expect(c.alternar(foto('otra')), isFalse);
      expect(c.elegidos.length, GaleriaControl.maximo);
      expect(c.numeroDe(foto('3')), 4);
      c.dispose();
    });

    test('se preparan varias a la vez, cuenta cuántas van y salen en el orden en que se marcaron', () async {
      medios.esperaArchivos = Completer<void>();
      final c = GaleriaControl(medios);
      final orden = [for (final i in [7, 2, 9, 0, 4, 1, 3, 5, 6, 8, 11, 10]) foto('f$i')];
      orden.forEach(c.alternar);
      AdjuntarMedios? salio;
      final envio = c.enviar((r) => salio = r as AdjuntarMedios);
      await Future<void>.delayed(Duration.zero);
      expect(c.preparando, isTrue);
      expect(c.aPreparar, 12);
      expect(c.preparadas.value, 0);
      expect(medios.pedidos.where((p) => p.startsWith('paraEnviar')).length, GaleriaControl.paralelas, reason: 'cuatro a la vez, no una tras otra');
      medios.esperaArchivos!.complete();
      expect(await envio, isNull);
      expect(c.preparadas.value, 12);
      expect(salio!.elegidos.map((e) => e.nombre), [for (final m in orden) '${m.titulo}.jpg'], reason: 'en el orden en que se marcaron');
      expect((salio!.elegidos.first.ancho, salio!.elegidos.first.alto), (1600, 1200), reason: 'con las medidas de la foto ya achicada');
      c.dispose();
    });

    testWidgets('con muchas, «Preparando N de M» junto al botón mientras se achican', (t) async {
      medios.fotos = [for (var i = 0; i < 14; i++) foto('f$i')];
      await abrir(t);
      await t.drag(find.byKey(const ValueKey('medio_f3')), const Offset(0, -700));
      await t.pumpAndSettle();
      for (var i = 0; i < 10; i++) {
        await t.tap(find.byKey(ValueKey('medio_f$i')));
        await t.pump();
      }
      medios.esperaArchivos = Completer<void>();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pump();
      expect(find.text('Preparando 0 de 10'), findsOneWidget);
      medios.esperaArchivos!.complete();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('adjuntar_preparando')), findsNothing);
      expect((resultado as AdjuntarMedios).elegidos.length, 10);
    });

    test('al volver a la app con la hoja abierta, lo nuevo sale arriba y lo marcado sigue (18 nov 2026)', () async {
      medios.fotos = [foto('a'), foto('b')];
      final c = GaleriaControl(medios);
      await c.empezar();
      expect(c.medios.map((m) => m.id), ['a', 'b']);
      c.alternar(c.medios.last);
      // Una foto tomada con la cámara del teléfono mientras tanto.
      medios.fotos = [foto('nueva'), foto('a'), foto('b')];
      await c.alVolver();
      expect(c.medios.map((m) => m.id), ['nueva', 'a', 'b']);
      expect(c.numeroDe(foto('b')), 1, reason: 'lo marcado sigue marcado');
      expect(c.albumes.first.cuantos, 3);
      c.dispose();
    });

    testWidgets('«Galería ▾» abre la lista de álbumes con su portada y cuántos; atrás vuelve a las fotos y elegir uno enseña lo suyo', (t) async {
      medios.fotos = [for (var i = 0; i < 30; i++) foto('f$i')];
      medios.listaDeAlbumes = const [
        AlbumTelefono(id: 'todo', nombre: 'Galería', cuantos: 30, esTodo: true),
        AlbumTelefono(id: 'wa', nombre: 'WhatsApp Images', cuantos: 3511),
        AlbumTelefono(id: 'cam', nombre: 'Cámara', cuantos: 2),
      ];
      medios.porAlbum['cam'] = [foto('c1'), foto('c2')];
      medios.porAlbum['wa'] = [foto('w1', fecha: DateTime(2026, 11, 18))];
      await abrir(t);
      await t.drag(find.byKey(const ValueKey('medio_f3')), const Offset(0, -700));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const ValueKey('galeria_albumes')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('lista_albumes')), findsOneWidget);
      expect(find.text('3.511'), findsOneWidget, reason: 'con el punto de los miles');
      expect(find.byType(Scrollbar), findsOneWidget, reason: 'con muchos álbumes se nota que sigue');
      final y = [for (final id in ['todo', 'cam', 'wa']) t.getTopLeft(find.byKey(ValueKey('album_$id'))).dy];
      expect(y, orderedEquals([...y]..sort()), reason: 'lo de todo, la cámara y lo demás por lo más reciente');

      // «Atrás» con la lista abierta vuelve a las fotos, sin cerrar la hoja.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('lista_albumes')), findsNothing);
      expect(find.byKey(const ValueKey('medio_f0')), findsOneWidget);
      expect(cerrada, isFalse);

      await t.tap(find.byKey(const ValueKey('galeria_albumes')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('album_cam')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('lista_albumes')), findsNothing);
      expect(find.byKey(const ValueKey('medio_c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('medio_f0')), findsNothing);
      expect(find.descendant(of: find.byType(TituloDeGaleria), matching: find.text('Cámara')), findsOneWidget);
    });
  });

  group('Álbumes', () {
    test('las carpetas de Android con su nombre en español; las de las apps, tal cual', () {
      expect(nombreDeAlbum('Camera'), 'Cámara');
      expect(nombreDeAlbum('Screenshots'), 'Capturas de pantalla');
      expect(nombreDeAlbum('Screen recordings'), 'Grabaciones de pantalla');
      expect(nombreDeAlbum('ScreenRecorder'), 'Grabaciones de pantalla');
      expect(nombreDeAlbum('Download'), 'Descargas');
      expect(nombreDeAlbum('WhatsApp Images'), 'WhatsApp Images');
      expect(nombreDeAlbum('Instagram'), 'Instagram');
      expect(nombreDeAlbum('  '), 'Sin nombre');
    });

    test('el orden: lo de todo, los videos, la cámara, las capturas y lo demás de lo más reciente a lo más viejo', () {
      AlbumTelefono a(String id, String nombre, {DateTime? fecha, int cuantos = 1, bool todo = false, bool videos = false}) => AlbumTelefono(
          id: id, nombre: nombre, cuantos: cuantos, esTodo: todo, esVideos: videos, portada: fecha == null ? null : foto(id, fecha: fecha));
      final l = ordenarAlbumes([
        a('ig', 'Instagram', fecha: DateTime(2026, 1, 3)),
        a('vid', 'Videos', videos: true, fecha: DateTime(2026, 11, 1)),
        a('wa', 'WhatsApp Images', fecha: DateTime(2026, 11, 18)),
        a('cap', 'Capturas de pantalla', fecha: DateTime(2026, 5, 2)),
        a('todo', 'Galería', todo: true, fecha: DateTime(2026, 11, 18)),
        a('cam', 'Cámara', fecha: DateTime(2026, 2, 2)),
        a('tg', 'Telegram', fecha: DateTime(2026, 9, 9)),
      ]);
      expect(l.map((x) => x.id), ['todo', 'vid', 'cam', 'cap', 'wa', 'tg', 'ig']);
      // Sin las portadas todavía: de más a menos.
      final sin = ordenarAlbumes([a('p', 'Pins', cuantos: 42), a('wa', 'WhatsApp Images', cuantos: 3511), a('todo', 'Galería', todo: true)]);
      expect(sin.map((x) => x.id), ['todo', 'wa', 'p']);
    });

    test('las cantidades con el punto de los miles', () {
      expect(cantidadLegible(0), '0');
      expect(cantidadLegible(500), '500');
      expect(cantidadLegible(6085), '6.085');
      expect(cantidadLegible(1234567), '1.234.567');
    });

    test('lo que va a la vista previa lleva las medidas ya achicadas; un GIF las suyas y un video ninguna', () {
      final f = GaleriaControl.elegidoDe(foto('a'), (ruta: '/c/a.jpg', nombre: 'a.jpg', mime: 'image/jpeg'));
      expect((f.ancho, f.alto), (1600, 1200));
      final gif = GaleriaControl.elegidoDe(
          MedioTelefono(id: 'g', tipo: TipoMedio.imagen, nombre: 'g.gif', fecha: DateTime(2026, 11, 14), ancho: 400, alto: 300, mime: 'image/gif'),
          (ruta: '/c/g.gif', nombre: 'g.gif', mime: 'image/gif'));
      expect((gif.ancho, gif.alto), (400, 300));
      final v = GaleriaControl.elegidoDe(video('v'), (ruta: '/c/v.mp4', nombre: 'v.mp4', mime: 'video/mp4'));
      expect((v.ancho, v.alto), (null, null));
    });
  });

  group('Archivo', () {
    testWidgets('lo reciente del teléfono con su peso, y sale el original como documento', (t) async {
      medios.lorecientes = [foto('x'), cancion('y', 'Nota del jefe')];
      await abrir(t);
      await pestana(t, 'archivo');
      expect(find.text('IMG_x.jpg'), findsOneWidget);
      expect(find.text('54,1 KB'), findsWidgets, reason: 'como Telegram, con coma');
      expect(find.text('Nota del jefe.mp3'), findsOneWidget);
      expect(find.text('mp3'), findsOneWidget, reason: 'sin miniatura, el cuadrito de su tipo');

      await t.tap(find.text('IMG_x.jpg'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      final lista = (resultado as AdjuntarArchivos).lista;
      expect(lista.single.ruta, '/telefono/IMG_x.jpg', reason: 'el original, sin achicar');
      expect(lista.single.comoDocumento, isTrue);
      expect(lista.single.tipo, 'documento');
    });

    testWidgets('«Envía imágenes sin compresión» y «Almacenamiento interno» mandan como documento', (t) async {
      selectores.devolver = [(ruta: '/x/DSC09442.jpg', nombre: 'DSC09442.jpg', mime: 'image/jpeg')];
      await abrir(t);
      await pestana(t, 'archivo');
      await t.tap(find.text('Envía imágenes sin compresión'));
      await t.pumpAndSettle();
      expect(selectores.pedidos, ['fotosOriginales']);
      final a = (resultado as AdjuntarArchivos).lista.single;
      expect((a.nombre, a.comoDocumento, a.tipo), ('DSC09442.jpg', true, 'documento'));

      await abrir(t);
      await pestana(t, 'archivo');
      await t.tap(find.text('Almacenamiento interno'));
      await t.pumpAndSettle();
      expect(selectores.pedidos, ['fotosOriginales', 'archivos']);
      expect((resultado as AdjuntarArchivos).lista.single.comoDocumento, isTrue);
    });

    testWidgets('«GHM Chat» enseña lo bajado del chat y «atrás» vuelve a Archivo', (t) async {
      await abrir(t);
      await pestana(t, 'archivo');
      await t.tap(find.text('GHM Chat'));
      await t.pumpAndSettle();
      expect(find.textContaining('Todavía no has bajado nada'), findsOneWidget);
      await t.tap(find.byTooltip('Volver'));
      await t.pumpAndSettle();
      expect(find.text('Almacenamiento interno'), findsOneWidget);

      // Desde dentro, tocar fuera cierra la hoja entera (el «atrás» de Android solo vuelve a Archivo).
      await t.tap(find.text('GHM Chat'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(180, 60));
      await t.pumpAndSettle();
      expect(cerrada, isTrue);
      expect(resultado, isNull);
    });

    testWidgets('sin permiso de fotos, lo reciente lo dice y ofrece permitir', (t) async {
      medios.permisoFotos = PermisoMedios.denegado;
      medios.permisoMusica = PermisoMedios.denegado;
      medios.lorecientes = [foto('x')];
      await abrir(t, puedeArchivos: true);
      await pestana(t, 'archivo');
      expect(find.text('IMG_x.jpg'), findsNothing);
      expect(find.text('Para ver lo reciente del teléfono, dale permiso a tus fotos y videos.'), findsOneWidget);
      expect(find.text('Permitir'), findsOneWidget);
    });
  });

  group('Ubicación', () {
    testWidgets('«Enviar mi ubicación actual» con la dirección del punto', (t) async {
      await abrir(t, puedeArchivos: false);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Enviar mi ubicación actual'), findsOneWidget);
      expect(find.text('Av. Bolívar, Maturín, Monagas'), findsOneWidget);
      expect(geo.pedidas.last, (9.7457, -63.1832));

      await t.tap(find.byKey(const ValueKey('ubicacion_enviar')));
      await t.pumpAndSettle();
      final u = resultado as AdjuntarUbicacion;
      expect((u.lat, u.lng, u.precision, u.direccion, u.minutos), (9.7457, -63.1832, 12.0, 'Av. Bolívar, Maturín, Monagas', null));
    });

    testWidgets('al mover el mapa pasa a «la ubicación seleccionada», con su dirección y sin precisión', (t) async {
      await abrir(t, puedeArchivos: false);
      await t.pump(const Duration(milliseconds: 400));
      geo.respuesta = 'Calle 5, Las Avenidas, Maturín';
      final control = t.widget<PestanaUbicacion>(find.byType(PestanaUbicacion)).control;
      control.alMoverCentro(9.75, -63.19, true);
      await t.pump();
      expect(find.text('Enviar la ubicación seleccionada'), findsOneWidget);
      expect(find.text('Buscando la dirección…'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Calle 5, Las Avenidas, Maturín'), findsOneWidget);
      // Un movimiento de la app (no de la persona) no cambia nada.
      control.alMoverCentro(1, 1, false);
      await t.tap(find.byKey(const ValueKey('ubicacion_enviar')));
      await t.pumpAndSettle();
      final u = resultado as AdjuntarUbicacion;
      expect((u.lat, u.lng, u.precision, u.direccion), (9.75, -63.19, null, 'Calle 5, Las Avenidas, Maturín'));
    });

    testWidgets('sin la capacidad del servidor, «tiempo real» sale apagado y lo dice', (t) async {
      await abrir(t, puedeArchivos: false);
      expect(find.text('Llega con la próxima actualización'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ubicacion_vivo')));
      await t.pumpAndSettle();
      expect(find.text('Compartir ubicación en tiempo real'), findsNothing);
      expect(cerrada, isFalse);
    });

    testWidgets('con la capacidad, «tiempo real» pregunta por cuánto (15 min, 1 h u 8 h)', (t) async {
      ubicador.ahora = const Posicion(lat: 9.7461, lng: -63.1835, precision: 8);
      await abrir(t, puedeArchivos: false, enVivo: true);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Actualizada mientras te mueves'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ubicacion_vivo')));
      await t.pumpAndSettle();
      expect(find.text('Compartir ubicación en tiempo real'), findsOneWidget);
      expect(find.text('15 minutos'), findsOneWidget);
      expect(find.text('1 hora'), findsOneWidget);
      expect(find.text('8 horas'), findsOneWidget);
      await t.tap(find.text('15 minutos'));
      await t.pump();
      await t.tap(find.text('Compartir'));
      await t.pumpAndSettle();
      final u = resultado as AdjuntarUbicacion;
      expect((u.lat, u.lng, u.minutos, u.direccion), (9.7461, -63.1835, 15, ''), reason: 'donde estoy ahora, sin dirección');
    });

    testWidgets('sin permiso: el mapa sirve para elegir el lugar y se puede dar el permiso', (t) async {
      ubicador.permisoDevuelto = PermisoUbicacion.denegado;
      await abrir(t, puedeArchivos: false);
      expect(find.text('Enviar la ubicación seleccionada'), findsOneWidget);
      expect(find.text('Mueve el mapa hasta el lugar'), findsOneWidget);
      expect(find.text('Sin permiso de ubicación: elige el lugar moviendo el mapa.'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ubicacion_enviar')));
      await t.pumpAndSettle();
      expect(cerrada, isFalse, reason: 'no manda Maturín por su cuenta');
      ubicador.permisoDevuelto = PermisoUbicacion.concedido;
      await t.tap(find.text('Dar permiso'));
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Enviar mi ubicación actual'), findsOneWidget);
    });

    testWidgets('el GPS apagado lo dice y lleva a sus ajustes', (t) async {
      ubicador.permisoDevuelto = PermisoUbicacion.gpsApagado;
      await abrir(t, puedeArchivos: false);
      expect(find.text('El GPS del teléfono está apagado.'), findsOneWidget);
      await t.tap(find.text('Encender'));
      await t.pumpAndSettle();
      expect(ubicador.pedidos, contains('ajustes del gps'));
    });
  });

  group('Contacto', () {
    final gente = [
      {'id': 7, 'nombre_display': 'Ana Pérez', 'cargo': 'VENDEDOR', 'telefono': '0414-1234567', 'correo': 'ana@x.com'},
      {'id': 9, 'nombre_display': 'Luis Gómez', 'cargo': 'CHOFER', 'telefono': ''},
    ];

    testWidgets('la lista con su teléfono; tocar uno pregunta y lo comparte', (t) async {
      await abrir(t, gente: gente);
      await pestana(t, 'contacto');
      expect(find.text('Ana Pérez'), findsOneWidget);
      expect(find.text('0414-1234567 · VENDEDOR'), findsOneWidget);
      expect(find.text('CHOFER'), findsOneWidget);
      await t.tap(find.text('Ana Pérez'));
      await t.pumpAndSettle();
      expect(find.text('¿Compartir este contacto?'), findsOneWidget);
      await t.tap(find.text('Compartir'));
      await t.pumpAndSettle();
      expect((resultado as AdjuntarContacto).persona['id'], 7);
    });

    testWidgets('buscar pregunta al servidor con lo escrito', (t) async {
      await abrir(t, gente: gente);
      await pestana(t, 'contacto');
      await t.enterText(find.byType(TextField), 'luis');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(buscados.last, 'luis');
      expect(find.text('Ana Pérez'), findsNothing);
      expect(find.text('Luis Gómez'), findsOneWidget);
    });
  });

  group('Música', () {
    testWidgets('filas grises mientras carga, y luego cada canción con ▶, su carpeta y su duración', (t) async {
      medios.esperaMusica = Completer();
      await abrir(t);
      await pestana(t, 'musica');
      expect(find.byType(FilaEsqueleto), findsWidgets);
      medios.esperaMusica!.complete([cancion('1', 'Blow Me Away'), cancion('2', 'Impossible', carpeta: 'WhatsApp Audio', segundos: 238)]);
      await t.pumpAndSettle();
      expect(find.byType(FilaEsqueleto), findsNothing);
      expect(find.text('Blow Me Away'), findsOneWidget);
      expect(find.text('Music · 03:09'), findsOneWidget);
      expect(find.text('WhatsApp Audio · 03:58'), findsOneWidget);
      expect(find.byTooltip('Escuchar'), findsNWidgets(2));
    });

    testWidgets('marcar y enviar manda el audio (no como documento)', (t) async {
      medios.canciones = [cancion('1', 'Blow Me Away')];
      await abrir(t);
      await pestana(t, 'musica');
      await t.tap(find.text('Blow Me Away'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('adjuntar_enviar')));
      await t.pumpAndSettle();
      final a = (resultado as AdjuntarArchivos).lista.single;
      expect((a.ruta, a.mime, a.comoDocumento, a.tipo), ('/telefono/Blow Me Away.mp3', 'audio/mpeg', false, 'audio'));
      expect(a.comoAudio, isTrue, reason: 'como_audio=1: el servidor lo guarda como audio aunque finfo diga video/mp4');
    });

    testWidgets('buscar filtra por título sin acentos; sin permiso ofrece elegir un audio', (t) async {
      medios.canciones = [cancion('1', 'Canción de cuna'), cancion('2', 'Impossible')];
      await abrir(t);
      await pestana(t, 'musica');
      await t.enterText(find.byType(TextField), 'cancion');
      await t.pumpAndSettle();
      expect(find.text('Canción de cuna'), findsOneWidget);
      expect(find.text('Impossible'), findsNothing);

      medios.permisoMusica = PermisoMedios.denegado;
      selectores.devolver = [(ruta: '/x/voz.m4a', nombre: 'voz.m4a', mime: 'audio/mp4')];
      await abrir(t);
      await pestana(t, 'musica');
      expect(find.text('La app no puede ver tu música'), findsOneWidget);
      await t.tap(find.text('Elegir un audio'));
      await t.pumpAndSettle();
      expect(selectores.pedidos, ['audios']);
      final a = (resultado as AdjuntarArchivos).lista.single;
      expect((a.nombre, a.comoAudio, a.tipo), ('voz.m4a', true, 'audio'));
    });
  });

  group('Se lee de día y de noche', () {
    test('la pestaña elegida y los títulos de acento llegan a 4,5:1 en todos los temas', () {
      for (final noche in [false, true]) {
        for (var i = 0; i < temasChat.length; i++) {
          Apariencia.instancia.reiniciar();
          Apariencia.instancia.ponerModo(noche ? 'nocturno' : 'diurno');
          Apariencia.instancia.ponerTema(i);
          final nombre = '${temasChat[i].nombre} ${noche ? 'de noche' : 'de día'}';
          expect(Paleta.contraste(legibleSobre(pal.tgAzulTexto, pal.seleccion), pal.seleccion), greaterThanOrEqualTo(4.5), reason: '$nombre: la pestaña');
          expect(Paleta.contraste(legibleSobre(pal.tgAzulTexto, pal.tarjeta), pal.tarjeta), greaterThanOrEqualTo(4.5), reason: '$nombre: «Archivos recientes»');
          expect(Paleta.contraste(legibleSobre(const Color(0xFF2E9E4C), pal.tarjeta), pal.tarjeta), greaterThanOrEqualTo(4.5),
              reason: '$nombre: «Ubicación en tiempo real…»');
          expect(Paleta.contraste(pal.gris, pal.tarjeta), greaterThanOrEqualTo(noche ? 4.5 : 4.4), reason: '$nombre: las líneas grises');
        }
      }
    });

    testWidgets('de noche la hoja es oscura', (t) async {
      Apariencia.instancia.ponerModo('nocturno');
      await abrir(t);
      await pestana(t, 'archivo');
      final tarjeta = t.widget<Container>(find.ancestor(of: find.text('Almacenamiento interno'), matching: find.byType(Container)).first);
      final color = (tarjeta.decoration as BoxDecoration?)?.color;
      expect(color, pal.tarjeta);
      expect(color!.computeLuminance(), lessThan(0.05));
      final hoja = t.widget<AnimatedContainer>(find.ancestor(of: find.text('Almacenamiento interno'), matching: find.byType(AnimatedContainer)).last);
      expect((hoja.decoration as BoxDecoration?)?.color, pal.fondoAgrupado, reason: 'las tarjetas, sobre el fondo más oscuro');
    });
  });
}
