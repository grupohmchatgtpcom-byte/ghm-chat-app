import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/estado/grabadora.dart';
import 'package:chat_ghm/estado/reproductor.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/caja_mensaje.dart';
import 'package:chat_ghm/ui/emoji_grande.dart';
import 'package:chat_ghm/ui/emojis.dart';
import 'package:chat_ghm/ui/tema.dart';
import 'package:chat_ghm/ui/texto_con_formato.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo que la respuesta de `ajax/upload` trae (`ajax_upload.php`).
Map<String, dynamic> subidaJson({int id = 77, String tipo = 'imagen', String nombre = 'foto.jpg', String mime = 'image/jpeg'}) => {
      'ok': true,
      'mensaje': {
        'id': id,
        'conversacion_id': 5,
        'usuario_id': 3,
        'autor_nombre': 'Yo',
        'es_mio': true,
        'tipo': tipo,
        'contenido': '',
        'fecha': '2026-10-22 18:00:00',
        'adjunto': {'id': 900 + id, 'nombre': nombre, 'mime': mime, 'tamanio': 12, 'ext': nombre.split('.').last, 'ancho': 800, 'alto': 600},
        'responde_a': null,
        'reacciones': [],
      },
    };

String textoDe(http.Request r) => utf8.decode(r.bodyBytes, allowMalformed: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('fase3_'));
  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  File archivoDePrueba(String nombre, [int bytes = 12]) {
    final f = File('${tmp.path}/$nombre');
    f.writeAsBytesSync(List.filled(bytes, 65));
    return f;
  }

  group('Emojis grandes', () {
    test('cuenta solo emojis, como la web', () {
      expect(contarSoloEmojis('👍'), 1);
      expect(contarSoloEmojis('😂😂'), 2);
      expect(contarSoloEmojis(' 😂 😂 😂 '), 3);
      expect(contarSoloEmojis('😂😂😂😂'), 0, reason: 'más de 3 ya no es grande');
      expect(contarSoloEmojis('👍🏽'), 1, reason: 'el tono de piel acompaña');
      expect(contarSoloEmojis('👨‍👩‍👧'), 1, reason: 'la familia es un solo emoji');
      expect(contarSoloEmojis('🇻🇪'), 1, reason: 'una bandera son dos letras regionales');
      expect(contarSoloEmojis('❤️'), 1);
      expect(contarSoloEmojis('1️⃣'), 1);
      expect(contarSoloEmojis('1'), 0, reason: 'un número suelto es texto');
      expect(contarSoloEmojis('hola 👍'), 0);
      expect(contarSoloEmojis(''), 0);
    });

    test('el efecto según el emoji', () {
      expect(tipoDeEfecto('❤️'), TipoDeEfecto.corazones);
      expect(tipoDeEfecto('😂'), TipoDeEfecto.risa);
      expect(tipoDeEfecto('🎉'), TipoDeEfecto.fiesta);
      expect(tipoDeEfecto('🔥'), TipoDeEfecto.fuego);
      expect(tipoDeEfecto('🐶'), TipoDeEfecto.lluvia);
      expect(claveDeEmoji('❤️'), '❤', reason: 'sin la variante, como epClave');
      expect(esCorazon('💙'), isTrue);
      expect(esCorazon('😍'), isFalse);
    });

    test('el código de Noto sale de la lista de la web', () async {
      expect(await EmojisAnimados.codigo('😂'), '1f602');
      expect(await EmojisAnimados.codigo('❤️'), '2764_fe0f');
      expect(EmojisAnimados.url('1f602'), 'https://fonts.gstatic.com/s/e/notoemoji/latest/1f602/lottie.json');
    });

    testWidgets('un mensaje de solo emojis sale en grande y sin burbuja; uno con texto, no', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            Burbuja(mensaje: Mensaje.fromJson(mensajeJson(id: 1, contenido: '😂😂')), api: Api(), esGrupo: false),
            Burbuja(mensaje: Mensaje.fromJson(mensajeJson(id: 2, contenido: 'jaja 😂')), api: Api(), esGrupo: false),
          ]),
        ),
      ));
      expect(find.byType(EmojiGrande), findsOneWidget);
      final t = tester.widget<Text>(find.text('😂😂'));
      expect(t.style?.fontSize, 54);
      expect(EmojiGrande.repetir(999, 1), isFalse, reason: 'el efecto de un mensaje que no se ve no hace nada');
    });
  });

  group('Menciones', () {
    test('se resaltan @Nombre y @todos, no un correo', () {
      final s = textoConFormato('Hola @Ana Pérez y @todos, escribe a ana@ghm.com', const TextStyle(), menciones: ['Ana Pérez', 'Luis'], yo: 'Luis');
      final partes = s.children!.cast<TextSpan>();
      final resaltadas = partes.where((p) => p.style?.color == azulFuerte).map((p) => p.text).toList();
      expect(resaltadas, ['@Ana Pérez', '@todos']);
      expect(partes.map((p) => p.text).join(), 'Hola @Ana Pérez y @todos, escribe a ana@ghm.com');
    });

    test('sin miembros (un privado) no se resalta nada', () {
      final s = textoConFormato('@todos', const TextStyle());
      expect(s.children!.cast<TextSpan>().single.style, isNull);
    });

    testWidgets('la lista del «@» sugiere y escribe el nombre que reconoce el servidor', (tester) async {
      final texto = TextEditingController();
      final foco = FocusNode();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const Spacer(),
            CajaMensaje(
              controlador: texto,
              foco: foco,
              respondiendo: null,
              alCancelarRespuesta: () {},
              alEnviar: () {},
              panelEmojis: false,
              alCambiarPanel: (_) {},
              esGrupo: true,
              miembros: [
                Miembro(id: 3, nombre: 'Yo Mismo', cargo: '', yo: true),
                Miembro(id: 4, nombre: 'Ana Pérez', cargo: 'VENDEDOR', yo: false),
                Miembro(id: 5, nombre: 'Luis Gómez', cargo: 'ALMACÉN', yo: false),
              ],
            ),
          ]),
        ),
      ));
      await tester.enterText(find.byType(TextField), 'Hola @');
      await tester.pump();
      expect(find.text('@todos'), findsOneWidget);
      expect(find.text('Avisar a todo el grupo (2)'), findsOneWidget);
      expect(find.text('Yo Mismo'), findsNothing, reason: 'uno no se menciona a sí mismo');

      await tester.enterText(find.byType(TextField), 'Hola @an');
      await tester.pump();
      expect(find.text('@todos'), findsNothing);
      expect(find.text('Luis Gómez'), findsNothing);
      await tester.tap(find.text('Ana Pérez'));
      await tester.pump();
      expect(texto.text, 'Hola @Ana Pérez ');
      expect(find.text('VENDEDOR'), findsNothing, reason: 'la lista se cierra al elegir');
    });

    test('las pendientes y las vistas', () async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        final accion = r.url.queryParameters['accion'] ?? r.bodyFields['accion'];
        if (accion == 'miembros') {
          return respuestaJson({
            'ok': true,
            'miembros': [
              {'id': 3, 'nombre': 'Yo', 'cargo': '', 'yo': true},
              {'id': 4, 'nombre': 'Ana Pérez', 'cargo': 'VENDEDOR', 'yo': false},
            ],
          });
        }
        if (accion == 'pendientes') return respuestaJson({'ok': true, 'pendientes': [12, 15]});
        return respuestaJson({'ok': true, 'marcadas': 1, 'quedan': 1});
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo')), miId: 3, miNombre: 'Yo');
      await e.cargarMenciones();
      expect(e.miembros.map((m) => m.nombre), ['Yo', 'Ana Pérez']);
      expect(e.mencionesPendientes, [12, 15]);

      await e.marcarMencionesVistas([12, 99]);
      expect(e.mencionesPendientes, [15]);
      final visto = pedidos.last;
      expect(visto.method, 'POST');
      expect(visto.bodyFields['accion'], 'visto');
      expect(visto.bodyFields['conv'], '5');
      expect(visto.bodyFields['mensajes[0]'], '12');
      expect(visto.bodyFields.containsKey('mensajes[1]'), isFalse, reason: 'el 99 no era una pendiente');
    });

    test('en un privado no se pregunta', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson({'ok': true});
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      await e.cargarMenciones();
      expect(pedidos, 0);
    });
  });

  group('Subir archivos', () {
    test('multipart con los campos de la web y la barra llega al final', () async {
      late http.Request pedido;
      final api = Api(cliente: MockClient((r) async {
        pedido = r;
        return respuestaJson(subidaJson(tipo: 'audio', nombre: 'nota-de-voz-1.m4a', mime: 'audio/mp4'));
      }))
        ..token = 'ghmc_x';
      final f = archivoDePrueba('nota-de-voz-1.m4a', 4096);
      final avances = <double>[];
      await api.subir('/ajax/upload',
          campos: {'conversacion_id': '5', 'nota_voz': '1', 'duracion_ms': '4200', 'onda': '0v'},
          archivo: f,
          nombre: 'nota-de-voz-1.m4a',
          alProgreso: avances.add);
      expect(pedido.headers['content-type'], startsWith('multipart/form-data'));
      expect(pedido.headers['Authorization'], 'Bearer ghmc_x');
      final cuerpo = textoDe(pedido);
      for (final campo in ['conversacion_id', 'nota_voz', 'duracion_ms', 'onda']) {
        expect(cuerpo, contains('name="$campo"'));
      }
      expect(cuerpo, contains('name="archivo"; filename="nota-de-voz-1.m4a"'));
      expect(avances.last, 1.0);
    });

    test('el 415 del anti-bots a una subida cuenta como sin red; el 413, como «pesa demasiado»', () async {
      final f = archivoDePrueba('a.jpg');
      var status = 415;
      final api = Api(cliente: MockClient((r) async => http.Response('', status)));
      await expectLater(
        api.subir('/ajax/upload', campos: const {}, archivo: f, nombre: 'a.jpg'),
        throwsA(isA<ApiError>().having((e) => e.sinRed, 'sinRed', isTrue)),
      );
      status = 413;
      await expectLater(
        api.subir('/ajax/upload', campos: const {}, archivo: f, nombre: 'a.jpg'),
        throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'El archivo pesa demasiado para el servidor.')),
      );
    });

    test('el 403 de Imunify360 a una subida también cuenta como sin red', () async {
      final f = archivoDePrueba('a.jpg');
      final api = Api(cliente: MockClient((r) async => http.Response('Access denied by Imunify360 bot-protection.', 403)));
      await expectLater(
        api.subir('/ajax/upload', campos: const {}, archivo: f, nombre: 'a.jpg'),
        throwsA(isA<ApiError>().having((e) => e.motivo, 'motivo', 'verificacion')),
      );
    });

    test('la foto se pinta YA y pasa a ser la real, con su archivo local y la cita', () async {
      final f = archivoDePrueba('foto.jpg');
      late http.Request pedido;
      final soltar = Completer<void>();
      final api = Api(cliente: MockClient((r) async {
        pedido = r;
        await soltar.future;
        return respuestaJson(subidaJson());
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      e.alSondear({
        'mensajes': [mensajeJson(id: 40, contenido: 'Mándame la foto')],
        'max_leido_id': 0,
      });
      e.responderA(e.mensajes.single);
      final futuro = e.enviarArchivos([EnvioArchivo(ruta: f.path, nombre: 'foto.jpg', mime: 'image/jpeg', pie: 'Así quedó')]);
      // Mientras sube (el servidor todavía no contesta), ya se ve con el archivo del teléfono.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final provisional = e.mensajes.last;
      expect(provisional.esProvisional, isTrue);
      expect(provisional.adjunto!.rutaLocal, f.path);
      expect(provisional.estado, EstadoEnvio.enviando);
      expect(e.respondiendo, isNull);

      soltar.complete();
      expect(await futuro, isEmpty);
      final real = e.mensajes.last;
      expect(real.id, 77);
      expect(real.adjunto!.rutaLocal, f.path, reason: 'se sigue enseñando el archivo del teléfono');
      expect(real.respondeInfo?.id, 40, reason: 'ajax/upload no devuelve la cita: se queda la que se veía');
      final cuerpo = textoDe(pedido);
      expect(cuerpo, contains('name="responde_a"'));
      expect(cuerpo, contains('Así quedó'));
    });

    test('si falla queda en rojo con su archivo, y «Reintentar» lo sube', () async {
      final f = archivoDePrueba('doc.pdf');
      var falla = true;
      final api = Api(cliente: MockClient((r) async {
        if (falla) return respuestaJson({'error': 'Error al mover el archivo'}, 500);
        return respuestaJson(subidaJson(id: 78, tipo: 'documento', nombre: 'doc.pdf', mime: 'application/pdf'));
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      await e.enviarArchivo(EnvioArchivo(ruta: f.path, nombre: 'doc.pdf', mime: 'application/pdf'));
      final m = e.mensajes.single;
      expect(m.estado, EstadoEnvio.fallido);
      expect(m.error, 'Error al mover el archivo');
      expect(m.envio, isNotNull);

      falla = false;
      await e.reintentar(m);
      expect(e.mensajes.single.id, 78);
      expect(e.mensajes.single.tipo, 'documento');
    });

    test('lo que pasa de 30 MB ni se intenta', () async {
      final f = File('${tmp.path}/grande.mp4');
      final raf = f.openSync(mode: FileMode.write);
      raf.truncateSync(31 * 1024 * 1024);
      raf.closeSync();
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson(subidaJson());
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      final errores = await e.enviarArchivos([EnvioArchivo(ruta: f.path, nombre: 'grande.mp4', mime: 'video/mp4')]);
      expect(errores.single, '«grande.mp4» pesa 31,0 MB: el máximo es 30 MB.');
      expect(e.mensajes, isEmpty);
      expect(pedidos, 0);
    });

    test('el tipo de lo elegido, como lo decide el servidor', () {
      expect(EnvioArchivo(ruta: '', nombre: 'a.jpg', mime: 'image/jpeg').tipo, 'imagen');
      expect(EnvioArchivo(ruta: '', nombre: 'a.mp4', mime: 'video/mp4').tipo, 'video');
      expect(EnvioArchivo(ruta: '', nombre: 'n.m4a', mime: 'video/mp4', notaDeVoz: true).tipo, 'audio');
      expect(EnvioArchivo(ruta: '', nombre: 'a.pdf', mime: 'application/pdf').tipo, 'documento');
      expect(mimeDeNombre('Informe.XLSX'), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      expect(mimeDeNombre('sin-extension'), 'application/octet-stream');
    });
  });

  group('Bajar archivos', () {
    test('se baja una vez y luego sale del teléfono', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return http.Response.bytes([1, 2, 3, 4], 200, headers: {'content-type': 'application/pdf'});
      }));
      final archivos = Archivos(api, carpeta: () async => tmp);
      await archivos.preparar();
      final a = Adjunto(id: 31, nombre: 'doc.pdf', mime: 'application/pdf', tamanio: 4, ext: 'pdf');
      expect(archivos.yaGuardado(a), isNull);
      final f = await archivos.obtener(a);
      expect(f.readAsBytesSync(), [1, 2, 3, 4]);
      await archivos.obtener(a);
      expect(pedidos, 1);
      expect(archivos.yaGuardado(a)?.path, f.path);
    });

    test('la página del anti-bots no se guarda como si fuera el archivo', () async {
      final api = Api(cliente: MockClient((r) async => http.Response('<!DOCTYPE html><html>Verificando…</html>', 200,
          headers: {'content-type': 'text/html; charset=utf-8'})));
      final archivos = Archivos(api, carpeta: () async => tmp);
      final a = Adjunto(id: 32, nombre: 'foto.jpg', mime: 'image/jpeg', tamanio: 4, ext: 'jpg');
      await expectLater(archivos.obtener(a), throwsA(isA<ApiError>().having((e) => e.motivo, 'motivo', 'verificacion')));
      expect(archivos.yaGuardado(a), isNull);
      expect(tmp.listSync(recursive: true).whereType<File>(), isEmpty, reason: 'ni el archivo ni el .parcial');
    });

    test('el 403 de Imunify360 a una descarga no se lleva lo ya bajado', () async {
      final destino = File('${tmp.path}/app.apk');
      final parcial = File('${destino.path}.parcial')..writeAsBytesSync([1, 2, 3]);
      final api = Api(cliente: MockClient((r) async => http.Response('Access denied by Imunify360 bot-protection.', 403)));
      await expectLater(
        api.descargar('https://sistema.test/app.apk', destino, continuar: true),
        throwsA(isA<ApiError>().having((e) => e.motivo, 'motivo', 'verificacion')),
      );
      expect(parcial.readAsBytesSync(), [1, 2, 3], reason: 'la actualización sigue por donde iba');
      expect(destino.existsSync(), isFalse);
    });
  });

  group('Notas de voz', () {
    test('la onda: 48 barras en base 32, la más alta en «v»', () {
      final onda = ondaDe([for (var i = 0; i < 300; i++) i % 10 / 10]);
      expect(onda.length, 48);
      expect(onda.split('').every((c) => int.tryParse(c, radix: 32) != null), isTrue);
      expect(onda.contains('v'), isTrue);
      expect(ondaDe(const []), '');
      expect(nivelDe(-160), 0);
      expect(nivelDe(0), 1);
      expect(nivelDe(-25), 0.5);
    });

    test('las barras de la burbuja: de la onda o inventadas del id, siempre las mismas', () {
      final b = barrasDeNota('0v' * 24, 1);
      expect(b.length, 48);
      expect(b.first, closeTo(0.14, 0.001));
      expect(b[1], closeTo(1, 0.001));
      expect(barrasDeNota(null, 55), barrasDeNota(null, 55));
      expect(barrasDeNota(null, 55), isNot(barrasDeNota(null, 56)));
    });

    test('la velocidad 1x → 1,5x → 2x se recuerda', () async {
      final local = AlmacenEnMemoria();
      final r = ReproductorNotas(Archivos(Api()), local: local);
      await r.cambiarVelocidad();
      expect(textoVelocidad(r.velocidad), '1,5x');
      await r.cambiarVelocidad();
      expect(textoVelocidad(r.velocidad), '2x');
      await r.cambiarVelocidad();
      expect(r.velocidad, 1);
      expect(local.datos['vn_velocidad'], '1.0');
      r.dispose();
    });

    test('escucharla apaga el punto y lo anota; la mía, no', () async {
      final anotadas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        anotadas.add(r.bodyFields['mensaje_id'] ?? '');
        return respuestaJson({'ok': true, 'nueva': true});
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      final ajena = Mensaje.fromJson(mensajeJson(id: 50, tipo: 'audio', contenido: '')..['sin_escuchar'] = true);
      final mia = Mensaje.fromJson(mensajeJson(id: 51, tipo: 'audio', contenido: '', esMio: true, usuarioId: 3)..['sin_escuchar'] = true);
      await e.marcarEscuchada(ajena);
      await e.marcarEscuchada(mia);
      expect(ajena.sinEscuchar, isFalse);
      expect(mia.sinEscuchar, isTrue, reason: 'en la mía el punto dice que nadie la ha oído');
      expect(anotadas, ['50']);
    });
  });

  group('Contacto y efecto', () {
    test('compartir un contacto va por ajax/enviar como tipo contacto', () async {
      late Map<String, String> campos;
      final api = Api(cliente: MockClient((r) async {
        campos = r.bodyFields;
        return respuestaJson({
          'ok': true,
          'mensaje': mensajeJson(id: 60, tipo: 'contacto', contenido: r.bodyFields['contenido']!, esMio: true, usuarioId: 3),
        });
      }));
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      await e.enviarContacto(id: 9, nombre: 'Luis Gómez', cargo: 'ALMACÉN');
      expect(campos['tipo'], 'contacto');
      expect(campos['cliente_uuid'], isNotEmpty);
      final d = jsonDecode(campos['contenido']!) as Map<String, dynamic>;
      expect(d['contacto_id'], 9);
      expect(d['nombre'], 'Luis Gómez');
      expect(e.mensajes.single.id, 60);
      expect(e.mensajes.single.nombreContacto, 'Luis Gómez');
    });

    test('un contacto sin red espera en la cola con su tipo', () {
      final p = Pendiente.fromJson(Pendiente(conv: 5, contenido: '{"nombre":"Luis"}', clienteUuid: 'u1', fecha: DateTime(2026), tipo: 'contacto').toJson());
      expect(p.tipo, 'contacto');
      expect(Pendiente.fromJson({'conv': 5, 'contenido': 'hola', 'cliente_uuid': 'u2'}).tipo, 'texto', reason: 'lo guardado antes de la fase 3');
    });

    test('el efecto del emoji va al otro solo en un privado', () async {
      final pedidos = <Map<String, String>>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r.bodyFields);
        return respuestaJson({'ok': true, 'viendo': false, 'nombre': 'Ana'});
      }));
      final privado = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      final m = Mensaje.fromJson(mensajeJson(id: 70, contenido: '😂'));
      final r = await privado.mandarEfecto(m, 9);
      expect(r?.viendo, isFalse);
      expect(r?.nombre, 'Ana');
      expect(pedidos.single, {'conversacion_id': '5', 'mensaje_id': '70', 'toques': '5'});

      final grupo = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 6, tipo: 'grupo')), miId: 3, miNombre: 'Yo');
      expect(await grupo.mandarEfecto(m, 1), isNull);
      expect(pedidos.length, 1);
    });

    test('el efecto que manda el otro llega a la pantalla', () async {
      final e = ConversacionEstado(Api(), Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo');
      final llegados = <int>[];
      final s = e.efectos.listen((x) => llegados.add(x.mensajeId * 10 + x.toques));
      e.alRecibirEfecto(70, 8);
      await Future<void>.delayed(Duration.zero);
      expect(llegados, [703], reason: 'como mucho 3 veces seguidas');
      await s.cancel();
    });
  });
}
