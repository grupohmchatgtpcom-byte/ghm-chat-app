import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo que viaja en un campo del `multipart` de una subida.
String? campo(http.Request r, String nombre) => RegExp('name="$nombre"\\r\\n\\r\\n([^\\r]*)').firstMatch(latin1.decode(r.bodyBytes))?.group(1);

/// Sin señal (29 oct 2026): las fotos, las notas de voz y los documentos esperan en la cola del teléfono como los
/// textos y salen solos al volver, con la misma clave (`ajax_upload.php` no los duplica). Antes quedaban en rojo, solo
/// en la memoria del chat abierto, y se perdían al salir de él.
void main() {
  late Directory tmp;
  late Directory carpetaCola;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('cola_archivos_');
    carpetaCola = Directory('${tmp.path}/cola')..createSync();
    ColaEnvio.olvidarCarpeta();
    ColaEnvio.carpetaDePrueba = carpetaCola;
  });

  tearDown(() {
    ColaEnvio.carpetaDePrueba = null;
    ColaEnvio.olvidarCarpeta();
    tmp.deleteSync(recursive: true);
  });

  File archivo(String nombre) => File('${tmp.path}/$nombre')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);

  /// Sin red hasta que [conRed] diga lo contrario; lo que llega a `ajax/upload`, en [subidas].
  Api servidor(List<http.Request> pedidas, bool Function() conRed) => Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (!conRed()) throw http.ClientException('sin señal');
        if (r.url.path.endsWith('/ajax/upload')) {
          return respuestaJson({
            'ok': true,
            'mensaje': mensajeJson(id: 90, tipo: 'imagen', contenido: campo(r, 'contenido') ?? '', esMio: true, usuarioId: 3, adjunto: {
              'id': 400,
              'nombre': 'foto.jpg',
              'mime': 'image/jpeg',
              'tamanio': 8,
              'ext': 'jpg',
              'url': '/chat/archivo/400',
            }),
          });
        }
        return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'conversaciones': []});
      }));

  ConversacionEstado chat(Api api, AlmacenLocal local, ColaEnvio cola) =>
      ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo', local: local, cola: cola);

  test('una foto sin señal espera en la cola con su copia y sale sola al volver, con la MISMA clave', () async {
    final pedidas = <http.Request>[];
    var red = false;
    final api = servidor(pedidas, () => red);
    final local = AlmacenEnMemoria();
    final cola = ColaEnvio(api, local, 3);
    final e = chat(api, local, cola);
    final original = archivo('camara.jpg');

    await e.enviarArchivo(EnvioArchivo(ruta: original.path, nombre: 'foto.jpg', mime: 'image/jpeg', pie: 'La vitrina'));
    final m = e.mensajes.single;
    expect(m.estado, EstadoEnvio.enCola, reason: 'no en rojo: espera en la cola');
    expect(campo(pedidas.single, 'cliente_uuid'), m.clienteUuid, reason: 'el primer intento ya lleva la clave');
    final p = cola.pendientes.single;
    expect(p.clienteUuid, m.clienteUuid);
    expect(p.contenido, 'La vitrina');
    expect(p.tipo, 'imagen');
    expect(p.archivo!.ruta, startsWith(carpetaCola.path), reason: 'su copia, fuera de la caché');
    expect(m.envio!.ruta, p.archivo!.ruta, reason: '«Reintentar» a mano también sube la copia');
    final guardada = jsonDecode((await local.leer('u3_cola'))!) as List;
    expect(((guardada.single as Map)['archivo'] as Map)['nombre'], 'foto.jpg', reason: 'sobrevive a cerrar la app');

    original.deleteSync();
    red = true;
    Mensaje? real;
    await cola.vaciar(alEnviar: (_, r) => real = r);
    final subida = pedidas.last;
    expect(subida.url.path, endsWith('/ajax/upload'));
    expect(campo(subida, 'cliente_uuid'), m.clienteUuid, reason: 'la misma clave: el servidor no la duplica');
    expect(campo(subida, 'conversacion_id'), '5');
    expect(campo(subida, 'contenido'), 'La vitrina');
    expect(cola.pendientes, isEmpty);
    expect(real?.id, 90);
    expect(real?.adjunto?.rutaLocal, p.archivo!.ruta, reason: 'la burbuja sigue enseñando la copia, sin bajarla');

    e.confirmarPendiente(p.clienteUuid, real!);
    expect(e.mensajes.single.id, 90);
    expect(e.mensajes.single.estado, EstadoEnvio.enviado);
    e.dispose();
  });

  test('una nota de voz en la cola lleva su duración y su onda al subir', () async {
    final pedidas = <http.Request>[];
    var red = false;
    final api = servidor(pedidas, () => red);
    final local = AlmacenEnMemoria();
    final cola = ColaEnvio(api, local, 3);
    final e = chat(api, local, cola);
    await e.enviarArchivo(EnvioArchivo(
      ruta: archivo('nota.m4a').path,
      nombre: 'nota-de-voz.m4a',
      mime: 'audio/mp4',
      notaDeVoz: true,
      duracionMs: 4200,
      onda: '0f5v9a',
    ));
    expect(cola.pendientes.single.tipo, 'audio');

    red = true;
    await cola.vaciar();
    final subida = pedidas.last;
    expect(campo(subida, 'nota_voz'), '1');
    expect(campo(subida, 'duracion_ms'), '4200');
    expect(campo(subida, 'onda'), '0f5v9a');
    e.dispose();
  });

  test('al volver a abrir el chat (o la app), lo que espera sale con su reloj y se puede descartar', () async {
    final pedidas = <http.Request>[];
    final api = servidor(pedidas, () => false);
    final local = AlmacenEnMemoria();
    final antes = chat(api, local, ColaEnvio(api, local, 3));
    await antes.enviarArchivo(EnvioArchivo(ruta: archivo('doc.pdf').path, nombre: 'factura.pdf', mime: 'application/pdf'));
    antes.dispose();

    // Otra sesión: la cola se lee del teléfono, también un archivo sin pie.
    final cola = ColaEnvio(api, local, 3);
    await cola.cargar();
    expect(cola.pendientes.single.archivo?.nombre, 'factura.pdf');
    expect(cola.pendientes.single.contenido, '', reason: 'sin pie no se descarta al leerla');
    final e = chat(api, local, cola);
    await e.cargar();
    final m = e.mensajes.single;
    expect(m.estado, EstadoEnvio.enCola);
    expect(m.tipo, 'documento');
    expect(m.adjunto?.nombre, 'factura.pdf');
    expect(m.adjunto?.rutaLocal, cola.pendientes.single.archivo!.ruta);
    expect(m.envio, isNotNull, reason: 'con lo que lleva su subida, para «Reintentar»');

    e.descartar(m);
    await Future<void>.delayed(Duration.zero);
    expect(e.mensajes, isEmpty);
    expect(cola.pendientes, isEmpty, reason: 'descartada, ya no sale');
    e.dispose();
  });

  test('si el servidor la rechaza (no 5xx), sale de la cola y se avisa', () async {
    var red = false;
    final api = Api(cliente: MockClient((r) async {
      if (!red) throw http.ClientException('sin señal');
      return respuestaJson({'error': 'No tienes permiso para enviar archivos o multimedia en el Chat'}, 403);
    }));
    final local = AlmacenEnMemoria();
    final cola = ColaEnvio(api, local, 3);
    final e = chat(api, local, cola);
    await e.enviarArchivo(EnvioArchivo(ruta: archivo('x.jpg').path, nombre: 'x.jpg', mime: 'image/jpeg'));
    red = true;
    String? motivo;
    await cola.vaciar(alRechazar: (_, error) => motivo = error);
    expect(motivo, 'No tienes permiso para enviar archivos o multimedia en el Chat');
    expect(cola.pendientes, isEmpty);
    e.dispose();
  });

  test('al salir del chat a medio subir (200 fotos), las que no empezaron pasan a la cola y salen solas (18 nov 2026)', () async {
    final primera = Completer<void>();
    var subidas = 0;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/ajax/upload')) {
        subidas++;
        final n = subidas;
        if (n == 1) await primera.future;
        return respuestaJson({
          'ok': true,
          'mensaje': mensajeJson(id: 90 + n, tipo: 'imagen', contenido: '', esMio: true, usuarioId: 3, adjunto: {
            'id': 400 + n,
            'nombre': 'f.jpg',
            'mime': 'image/jpeg',
            'tamanio': 8,
            'ext': 'jpg',
            'url': '/chat/archivo/${400 + n}',
          }),
        });
      }
      return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'conversaciones': []});
    }));
    final local = AlmacenEnMemoria();
    final cola = ColaEnvio(api, local, 3);
    final e = chat(api, local, cola);
    final envio = e.enviarArchivos([
      for (var i = 0; i < 3; i++) EnvioArchivo(ruta: archivo('f$i.jpg').path, nombre: 'f$i.jpg', mime: 'image/jpeg', pie: i == 2 ? 'La última' : ''),
    ]);
    // Hasta 5 s de verdad: leer el archivo y armar la subida tarda más en una máquina lenta (la de la CI).
    for (var i = 0; i < 500 && subidas == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(subidas, 1, reason: 'la primera está subiendo');

    // Se cierra el chat (ChatsEstado.cerrar las pasa a la cola antes de que el chat se deshaga).
    expect(await e.pasarALaCola(), 2, reason: 'la que sube sigue sola; las otras dos, a la cola');
    e.dispose();
    primera.complete();
    await envio;
    expect(subidas, 1, reason: 'el chat cerrado ya no las sube: lo hace la cola');
    expect(cola.pendientes.map((p) => p.archivo!.nombre), ['f1.jpg', 'f2.jpg']);
    expect(cola.pendientes.last.contenido, 'La última', reason: 'con su pie');
    expect(cola.pendientes.every((p) => p.archivo!.ruta.startsWith(carpetaCola.path)), isTrue, reason: 'su copia, fuera de la caché');
    expect(await e.pasarALaCola(), 0, reason: 'una sola vez');

    await cola.vaciar();
    expect(subidas, 3);
    expect(cola.pendientes, isEmpty);
  });

  test('la lista dice si no llega al servidor: la cabecera del chat enseña «Esperando red…»', () async {
    var red = false;
    final api = Api(cliente: MockClient((r) async {
      if (!red) throw http.ClientException('sin señal');
      return respuestaJson({'ok': true, 'conversaciones': [], 'hash': 'h1'});
    }));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    expect(chats.sinRed, isTrue);
    red = true;
    await chats.sondear();
    expect(chats.sinRed, isFalse);
    chats.dispose();
  });
}
