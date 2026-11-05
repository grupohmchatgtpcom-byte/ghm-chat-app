import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/estado/planificacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/menu_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La página del anti-bots del hosting (Imunify360 WebShield): un 200 con HTML en vez de los datos.
/// Con su `charset`: sin él, `http.Response` codifica en latin1 y la «…» no cabe.
http.Response paginaAntiBots() => http.Response('<!DOCTYPE html><html><body>Verificando tu navegador…</body></html>', 200,
    headers: {'content-type': 'text/html; charset=utf-8'});

/// Lo que el mismo anti-bots le da a una llamada sin su cookie (5 nov 2026): un 403 de 107 bytes. Su cuerpo exacto no se
/// ha visto: que llegara su texto al aviso dice que es JSON, y por eso las pruebas cubren también texto suelto y HTML.
const textoImunify = 'Access denied by Imunify360 bot-protection. IPs used for automation should be whitelisted';
http.Response bloqueoImunify() => http.Response(jsonEncode({'message': textoImunify}), 403);

/// Lo que ya le pasaba a la 0.2.1 (`docs/CAMBIOS_WEB.md`, primera sección) y el aspecto de la PWA.
void main() {
  group('El anti-bots del hosting se trata como sin red', () {
    test('un 200 con HTML es «verificacion», no un error definitivo', () async {
      final api = Api(cliente: MockClient((_) async => paginaAntiBots()));
      await expectLater(
        api.get('/ajax/poll'),
        throwsA(isA<ApiError>()
            .having((e) => e.motivo, 'motivo', 'verificacion')
            .having((e) => e.sinRed, 'sinRed', isTrue)
            .having((e) => e.avisoCorto, 'avisoCorto', 'El servidor está verificando la conexión')),
      );
    });

    test('aunque traiga espacios o la marca BOM delante', () async {
      final api = Api(cliente: MockClient((_) async => http.Response.bytes([0xEF, 0xBB, 0xBF, ...utf8.encode('\n  <html>')], 200)));
      await expectLater(api.get('/ajax/poll'), throwsA(isA<ApiError>().having((e) => e.motivo, 'motivo', 'verificacion')));
    });

    test('la cola NO saca el mensaje: se queda hasta que el servidor deje pasar', () async {
      var bloqueado = true;
      final enviados = <String>[];
      final api = Api(cliente: MockClient((r) async {
        if (bloqueado) return paginaAntiBots();
        enviados.add(r.bodyFields['cliente_uuid']!);
        return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 99, esMio: true, usuarioId: 3)});
      }));
      final cola = ColaEnvio(api, AlmacenEnMemoria(), 3);
      await cola.agregar(Pendiente(conv: 5, contenido: 'Voy llegando', clienteUuid: 'u-anti', fecha: DateTime.now()));
      String? rechazo;

      await cola.vaciar(alRechazar: (p, e) => rechazo = e);
      expect(cola.pendientes.single.clienteUuid, 'u-anti', reason: 'la 0.2.1 lo sacaba de la cola y lo dejaba en rojo sin haberlo enviado');
      expect(rechazo, isNull);

      bloqueado = false;
      await cola.vaciar();
      expect(cola.pendientes, isEmpty);
      expect(enviados.single, 'u-anti', reason: 'sale con el mismo cliente_uuid: no se duplica');
    });

    test('enviar con la página delante deja el mensaje en la cola, no en rojo', () async {
      final api = Api(cliente: MockClient((_) async => paginaAntiBots()));
      final cola = ColaEnvio(api, AlmacenEnMemoria(), 3);
      final e = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5)), miId: 3, miNombre: 'Yo', cola: cola);

      await e.enviar('Hola');

      expect(e.mensajes.last.estado, EstadoEnvio.enCola);
      expect(cola.pendientes.single.contenido, 'Hola');
    });

    test('al arrancar sin nada guardado no manda a vincular ni borra el token', () async {
      final almacen = AlmacenFalso('ghmc_x');
      final estado = AppEstado(api: Api(cliente: MockClient((_) async => paginaAntiBots())), almacen: almacen, local: AlmacenEnMemoria());

      await estado.iniciar();

      expect(estado.fase, Fase.sinRed);
      expect(almacen.token, 'ghmc_x');
    });
  });

  group('El 403 de Imunify360 es verificación, no «sin permiso»', () {
    for (final (forma, cuerpo) in [
      ('JSON', jsonEncode({'message': textoImunify})),
      ('texto suelto', textoImunify),
      ('una página', '<html><body>$textoImunify</body></html>'),
    ]) {
      test('venga en $forma: en español, sin red y sin el 403', () async {
        final api = Api(cliente: MockClient((_) async => http.Response(cuerpo, 403)));
        await expectLater(
          api.get('/conversaciones'),
          throwsA(isA<ApiError>()
              .having((e) => e.motivo, 'motivo', 'verificacion')
              .having((e) => e.sinRed, 'sinRed', isTrue)
              .having((e) => e.mensaje, 'mensaje', 'El servidor está verificando la conexión. Se reintenta solo.')
              .having((e) => e.avisoCorto, 'avisoCorto', 'El servidor está verificando la conexión')
              .having((e) => e.status, 'status', 0)),
        );
      });
    }

    test('un 403 del sistema sigue siendo «sin permiso»', () async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': false, 'error': 'No tienes acceso a esta conversación.'}, 403)));
      await expectLater(
        api.get('/conversaciones'),
        throwsA(isA<ApiError>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.sinRed, 'sinRed', isFalse)
            .having((e) => e.mensaje, 'mensaje', 'No tienes acceso a esta conversación.')),
      );
    });

    test('nombrarlo no basta: un mensaje que hable de Imunify360 llega como siempre', () async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true, 'texto': textoImunify})));
      expect((await api.get('/conversaciones'))['texto'], textoImunify);
    });

    test('la cola NO saca el mensaje y sale cuando el anti-bots deja pasar', () async {
      var bloqueado = true;
      final enviados = <String>[];
      final api = Api(cliente: MockClient((r) async {
        if (bloqueado) return bloqueoImunify();
        enviados.add(r.bodyFields['cliente_uuid']!);
        return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 99, esMio: true, usuarioId: 3)});
      }));
      final cola = ColaEnvio(api, AlmacenEnMemoria(), 3);
      await cola.agregar(Pendiente(conv: 5, contenido: 'Voy llegando', clienteUuid: 'u-403', fecha: DateTime.now()));
      String? rechazo;

      await cola.vaciar(alRechazar: (p, e) => rechazo = e);
      expect(cola.pendientes.single.clienteUuid, 'u-403', reason: 'la 0.9.18 lo sacaba de la cola y lo daba por rechazado');
      expect(rechazo, isNull);

      bloqueado = false;
      await cola.vaciar();
      expect(cola.pendientes, isEmpty);
      expect(enviados.single, 'u-403');
    });

    test('al arrancar sin nada guardado no saca de la sesión ni enseña el inglés', () async {
      final almacen = AlmacenFalso('ghmc_x');
      final estado = AppEstado(api: Api(cliente: MockClient((_) async => bloqueoImunify())), almacen: almacen, local: AlmacenEnMemoria());

      await estado.iniciar();

      expect(estado.fase, Fase.sinRed);
      expect(estado.avisoSalida, isNull);
      expect(almacen.token, 'ghmc_x');
    });

    test('al vincular no promete reintentar solo, porque ahí nadie reintenta', () async {
      final estado = AppEstado(api: Api(cliente: MockClient((_) async => bloqueoImunify())), almacen: AlmacenFalso(), local: AlmacenEnMemoria());

      final r = await estado.vincular('henry', 'clave', modelo: 'SM-S948B');

      expect(r.ok, isFalse);
      expect(r.error, 'El servidor está verificando la conexión. Inténtalo de nuevo.');
    });

    test('una pantalla no le dice «tu rol no puede» a quien solo está bloqueado por su IP', () async {
      final e = PlanificacionEstado(Api(cliente: MockClient((_) async => bloqueoImunify())));

      await e.iniciar();

      expect(e.error, 'El servidor está verificando la conexión. Inténtalo de nuevo.');
    });
  });

  group('Notas de voz', () {
    final j = mensajeJson(id: 50, tipo: 'audio', contenido: '', adjunto: {
      'id': 9,
      'nombre': 'voz.m4a',
      'mime': 'audio/mp4',
      'tamanio': 30000,
      'ext': 'm4a',
      'duracion_ms': 42400,
      'onda': '0v' * 24,
    })
      ..['sin_escuchar'] = true;

    test('se leen su duración, su onda y si está sin escuchar', () {
      final m = Mensaje.fromJson(j);
      expect(m.esAudio, isTrue);
      expect(m.sinEscuchar, isTrue);
      expect(m.adjunto!.duracionLegible, '0:42');
      expect(m.adjunto!.barras.length, 48);
      expect(m.adjunto!.barras.first, 0);
      expect(m.adjunto!.barras[1], 1, reason: '«v» en base 32 es 31, la barra más alta');
      expect(m.resumen, '🎤 Nota de voz (0:42)');
      expect(Mensaje.fromJson(m.toJson()).adjunto!.duracionMs, 42400, reason: 'se guarda en el teléfono con todo');
    });

    testWidgets('la burbuja enseña la onda y la duración, no el nombre del archivo como texto', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Burbuja(mensaje: Mensaje.fromJson(j), api: Api(), esGrupo: false))));
      expect(find.text('0:42'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });
  });

  group('Fichas nuevas', () {
    final cobro = {
      'entidad_tipo': 'cobro',
      'entidad_id': 81,
      'snapshot': {
        'cliente': {'id': 4, 'nombre': 'Lubricantes El Sol'},
        'numero': 'COB-81',
        'total_usd': 1234.5,
        'estado_label': 'Por verificar',
      },
    };

    test('el título y las dos líneas salen del snapshot', () {
      final f = FichaAccion.fromJson(cobro);
      expect(f.titulo, 'Cobro');
      expect(f.lineaPrincipal, 'Lubricantes El Sol');
      expect(f.lineaDetalle, r'COB-81 · $1.234,50 · Por verificar');
      expect(FichaAccion.fromJson({'entidad_tipo': 'cotizacion'}).titulo, 'Cotización');
      expect(FichaAccion.fromJson({'entidad_tipo': 'asistencia_aviso'}).titulo, 'Aviso de asistencia');
    });

    test('los montos como en Venezuela', () {
      expect(formatoMonto(1234567.891), '1.234.567,89');
      expect(formatoMonto(5), '5,00');
      expect(formatoMonto(-12.5), '-12,50');
    });

    testWidgets('una ficha cuyo contenido es el JSON enseña el resumen, nunca el JSON', (tester) async {
      final m = Mensaje.fromJson(mensajeJson(id: 60, tipo: 'accion', contenido: jsonEncode(cobro['snapshot']), accion: cobro));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Burbuja(mensaje: m, api: Api(), esGrupo: true))));
      expect(find.text('📋 Cobro #81'), findsOneWidget);
      expect(find.text('Lubricantes El Sol'), findsOneWidget);
      expect(find.textContaining('{'), findsNothing, reason: 'la 0.2.1 pintaba el JSON tal cual');
    });
  });

  group('Info. del mensaje', () {
    test('quién lo vio y quién no', () {
      final i = InfoMensaje.fromJson({
        'ok': true,
        'es_grupo': true,
        'vistos': [
          {'id': 3, 'nombre': 'Ana', 'retirado': false},
        ],
        'sin_ver': [
          {'id': 4, 'nombre': 'Luis', 'retirado': true},
        ],
      });
      expect(i.esGrupo, isTrue);
      expect(i.vistos.single.nombre, 'Ana');
      expect(i.sinVer.single.retirado, isTrue);
    });

    testWidgets('el menú la ofrece y la abre con las dos listas', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/info_mensaje')) {
          expect(r.url.queryParameters['mensaje_id'], '40');
          return respuestaJson({
            'ok': true,
            'es_grupo': true,
            'vistos': [
              {'id': 3, 'nombre': 'Ana Pérez', 'retirado': false},
            ],
            'sin_ver': [
              {'id': 4, 'nombre': 'Luis Gómez', 'retirado': true},
            ],
          });
        }
        return respuestaJson({'ok': true});
      }));
      final estado = ConversacionEstado(api, Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo')), miId: 3, miNombre: 'Yo');
      estado.alSondear({
        'mensajes': [mensajeJson(id: 40, contenido: 'Hola', esMio: true, usuarioId: 3)],
        'max_leido_id': 0,
      });
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => mostrarMenuMensaje(context, mensaje: estado.mensajes.single, estado: estado, puedeBorrar: false, destinos: const []),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Info. del mensaje'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Visto por 1'), findsOneWidget);
      expect(find.text('Ana Pérez'), findsOneWidget);
      expect(find.text('Luis Gómez'), findsOneWidget);
      expect(find.text('ya no está en el grupo'), findsOneWidget);
    });
  });
}
