import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/hora_servidor.dart';
import 'package:chat_ghm/api/ubicacion_en_vivo.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/cuentas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/ubicacion.dart';
import 'package:chat_ghm/pantallas/ubicacion.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/burbuja_ubicacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'adjuntar_apoyo.dart';
import 'apoyo.dart';
import 'ubicacion_vivo_apoyo.dart';

/// La ubicación en tiempo real con el servicio de Android (14 nov 2026, «metela en esta versión»): la mueve
/// `UbicacionVivoService`, que sigue con la app cerrada; la app solo le dice qué mover ([CompartirUbicacion]) y lo que le
/// queda según el servidor. Aquí, con el motor falso: lo que se le pide al canal, el reintento del envío sin red, cerrar
/// sesión, la hora del servidor en la burbuja, y que desde Flutter no salga ningún punto. El Kotlin no se compila en esta
/// PC: de él se prueba lo que la app espera encontrar (el canal, el manifiesto).
String fechaServidor(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';

String enVivo({required DateTime hasta, required DateTime actualizada, bool detenida = false}) => jsonEncode({
      'lat': 9.7461,
      'lng': -63.1835,
      'precision': 8,
      'direccion': '',
      'vivo': true,
      'hasta': fechaServidor(hasta),
      'actualizada': fechaServidor(actualizada),
      'detenida': detenida,
      'rumbo': null,
    });

DatosUbicacion datosEnVivo({required DateTime hasta, required DateTime actualizada, bool detenida = false}) =>
    DatosUbicacion.deJson(enVivo(hasta: hasta, actualizada: actualizada, detenida: detenida))!;

/// Deja correr lo de detrás hasta que se cumpla [listo] (o se canse).
Future<void> esperarA(bool Function() listo) async {
  for (var i = 0; i < 200 && !listo(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final conv = Conversacion.fromJson(conversacionJson(id: 5, titulo: 'Ventas Maturín', tipo: 'grupo'));
  final esperasAntes = ConversacionEstado.esperasEnVivo;
  final instanciaAntes = CompartirUbicacion.instancia;

  tearDown(() {
    HoraServidor.reiniciar();
    ConversacionEstado.esperasEnVivo = esperasAntes;
    CompartirUbicacion.instancia = instanciaAntes;
  });

  group('La hora del servidor', () {
    test('el desfase sale de `servidor.ahora`, con los campos de pared del servidor (sin su huso)', () {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 10);
      HoraServidor.anclar('2026-11-14T10:03:00-04:00');
      expect(HoraServidor.desfase, const Duration(minutes: 3));
      expect(HoraServidor.conocida, isTrue);
      expect(HoraServidor.ahora(), DateTime(2026, 11, 14, 10, 3), reason: 'lo mismo que da `aFecha` con las horas del chat');
      HoraServidor.anclar('');
      expect(HoraServidor.desfase, const Duration(minutes: 3), reason: 'sin una hora que leer, se queda como estaba');
      expect(HoraServidor.paredDe('2026-11-14 15:45:12'), DateTime(2026, 11, 14, 15, 45, 12));
      expect(HoraServidor.paredDe('2026-11-14T15:45:12.5Z'), DateTime(2026, 11, 14, 15, 45, 12, 500));
      expect(HoraServidor.paredDe('mañana'), isNull);
    });

    test('la ancla el arranque que llega del servidor, no el guardado (es de cuando se guardó)', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9);
      var hayRed = false;
      final api = Api(cliente: MockClient((r) async {
        if (!hayRed) throw const SocketException('sin red');
        return respuestaJson({
          'usuario': {'id': 3, 'nombre': 'Yo'},
          'servidor': {'ahora': '2026-11-14T09:05:00-04:00', 'zona': 'America/Caracas'},
        });
      }));
      final local = AlmacenEnMemoria()
        ..datos['arranque'] = jsonEncode({
          'usuario': {'id': 3, 'nombre': 'Yo'},
          'servidor': {'ahora': '2026-11-01T08:00:00-04:00'},
        });
      final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_yo'), local: local, archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
      await app.iniciar();
      expect(app.fase, Fase.lista);
      expect(HoraServidor.conocida, isFalse, reason: 'sin red, el guardado no la ancla');
      hayRed = true;
      await app.reintentar();
      expect(HoraServidor.desfase, const Duration(minutes: 5));
      expect(HoraServidor.conocida, isTrue);
    });

    test('lo que le queda a una ubicación: recién guardada, lo pedido; un reintento ya guardado, con la hora del servidor', () {
      final guardada = datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30));
      // El teléfono va 7 min adelantado: con su reloj le quedarían 8.
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 37);
      HoraServidor.anclar('2026-11-14T09:30:00-04:00');
      expect(restanteAlEmpezar(guardada, minutos: 15), const Duration(minutes: 15));
      // Un reintento a las 9:38 del servidor (el teléfono dice 9:45): le quedan 7.
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 45);
      expect(restanteAlEmpezar(guardada, minutos: 15, repetido: true), const Duration(minutes: 7));
      // Sin la hora del servidor todavía, lo de entonces: el 409 dirá cuándo terminó (mejor de más que cortarla antes).
      HoraServidor.reiniciar();
      expect(restanteAlEmpezar(guardada, minutos: 15, repetido: true), const Duration(minutes: 15));
      // Nunca más de lo pedido, y nada si ya venció o se detuvo.
      expect(restanteAlEmpezar(guardada, minutos: 60), const Duration(minutes: 15));
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 50);
      HoraServidor.anclar('2026-11-14T09:50:00-04:00');
      expect(restanteAlEmpezar(guardada, minutos: 15, repetido: true), Duration.zero);
      expect(
        restanteAlEmpezar(datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30), detenida: true), minutos: 15),
        Duration.zero,
      );
    });
  });

  group('El servicio, desde la app', () {
    late MotorFalso motor;
    late CompartirUbicacion compartir;
    late List<http.Request> pedidas;
    late http.Response Function(http.Request) responder;
    late Api api;

    setUp(() {
      motor = MotorFalso();
      compartir = CompartirUbicacion(motor: motor);
      pedidas = [];
      responder = (r) => respuestaJson({'ok': true});
      api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return responder(r);
      }))
        ..token = 'ghmc_yo';
    });

    tearDown(() => compartir.dispose());

    test('empezar le pasa al servicio el mensaje, su chat, la cuenta y lo que le queda según el servidor', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 37);
      HoraServidor.anclar('2026-11-14T09:30:00-04:00');
      final d = datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30));
      expect(await compartir.empezar(api: api, miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas Maturín', datos: d, minutos: 15), isNull);
      final i = motor.iniciados.single;
      expect(i.url, '$apiBase/ajax/ubicacion');
      expect((i.token, i.version, i.usuario), ('ghmc_yo', versionApp, 3));
      expect(i.agente, startsWith('Dart/'), reason: 'el mismo User-Agent que la app: el anti-bots no la ve distinta');
      expect(i.mensajes.single, (mensaje: 61, conv: 5, titulo: 'Ventas Maturín', restante: const Duration(minutes: 15)));
      expect(compartir.compartiendo(61), isTrue);
      expect(pedidas, isEmpty, reason: 'empezar no manda nada al servidor: los puntos los manda el servicio');
    });

    test('un reintento ya guardado (`repetido`) se cuenta con el desfase del servidor', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 40);
      HoraServidor.anclar('2026-11-14T09:38:00-04:00');
      final d = datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30));
      await compartir.empezar(api: api, miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas', datos: d, minutos: 15, repetido: true);
      expect(motor.iniciados.single.mensajes.single.restante, const Duration(minutes: 7), reason: 'con el reloj del teléfono serían 5');
    });

    test('vencida o detenida no enciende nada (y no es un error); sin el servicio, lo dice', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 50);
      HoraServidor.anclar('2026-11-14T09:50:00-04:00');
      final vencida = datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30));
      expect(await compartir.empezar(api: api, miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas', datos: vencida, minutos: 15, repetido: true), isNull);
      expect(motor.iniciados, isEmpty);
      motor.deja = false;
      final nueva = datosEnVivo(hasta: DateTime(2026, 11, 14, 10, 50), actualizada: DateTime(2026, 11, 14, 9, 50));
      expect(await compartir.empezar(api: api, miId: 3, conv: 5, mensajeId: 62, chat: 'Ventas', datos: nueva, minutos: 60),
          'Este teléfono no dejó compartir la ubicación en tiempo real.');
      expect(compartir.compartiendo(62), isFalse);
    });

    test('«Detener»: primero el servidor y luego el servicio; la burbuja propia queda terminada', () async {
      motor.lista.add(const Compartida(mensajeId: 50, conv: 5, chat: 'Ventas', usuario: 3, restante: Duration(minutes: 40)));
      final ahora = DateTime(2026, 11, 14, 9, 30);
      final detenida = enVivo(hasta: ahora, actualizada: ahora.subtract(const Duration(minutes: 1)), detenida: true);
      responder = (r) => respuestaJson({
            'ok': true,
            'cambio': true,
            'conversacion_id': 5,
            'mensaje': {'id': 50, 'tipo': 'ubicacion', 'contenido': detenida, 'editado': false},
          });
      final r = await compartir.detener(50, api: api);
      expect(r.error, isNull);
      expect(DatosUbicacion.deJson(r.contenido!)!.detenida, isTrue);
      expect(pedidas.single.bodyFields, {'accion': 'detener', 'id': '50'});
      expect(pedidas.single.headers['Authorization'], 'Bearer ghmc_yo');
      expect(motor.llamadas, ['quitar 50', 'activas']);
      expect(compartir.contenidoDe(50), detenida);
      expect(compartir.compartiendo(50), isFalse);
    });

    test('«Detener» sin red no la quita del servicio (sigue moviéndose); si ya había terminado (409), sí', () async {
      motor.lista.add(const Compartida(mensajeId: 50, conv: 5, chat: 'Ventas', usuario: 3, restante: Duration(minutes: 40)));
      final sinRed = Api(cliente: MockClient((_) async => throw const SocketException('sin red')))..token = 'ghmc_yo';
      expect((await compartir.detener(50, api: sinRed)).error, 'Sin conexión: no se pudo detener. Inténtalo de nuevo.');
      expect(motor.llamadas, isNot(contains('quitar 50')));
      responder = (_) => respuestaJson({'ok': false, 'error': 'La ubicación en tiempo real ya terminó.', 'terminada': true}, 409);
      expect((await compartir.detener(50, api: api)).error, isNull);
      expect(motor.llamadas, contains('quitar 50'));
      expect(motor.lista, isEmpty);
    });

    test('retomar lee lo que mueve el servicio y le pide encenderse si Android no lo dejó al reiniciar', () async {
      motor.lista.add(const Compartida(mensajeId: 50, conv: 5, chat: 'Ventas', usuario: 3, restante: Duration(minutes: 40)));
      var avisos = 0;
      compartir.addListener(() => avisos++);
      await compartir.retomar();
      expect(motor.llamadas, ['activas y arrancar']);
      expect(compartir.compartiendo(50), isTrue);
      expect(compartir.activas.single.chat, 'Ventas');
      expect(avisos, 1, reason: 'la burbuja y el mapa se repintan');
    });

    test('al volver a la app también se retoma (lo que Android no dejó encender de fondo)', () async {
      CompartirUbicacion.instancia = compartir;
      final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
      chats.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await esperarA(() => motor.llamadas.isNotEmpty);
      expect(motor.llamadas, ['activas y arrancar']);
      chats.dispose();
    });
  });

  group('Mandar en tiempo real', () {
    late MotorFalso motor;
    late List<http.Request> enviadas;
    late List<http.Request> pedidas;

    setUp(() {
      motor = MotorFalso();
      enviadas = [];
      pedidas = [];
      ConversacionEstado.esperasEnVivo = const [Duration.zero, Duration.zero, Duration.zero];
    });

    Api conServidor(Future<http.Response> Function(http.Request r) enviar, {http.Response Function(http.Request r)? otra}) =>
        Api(cliente: MockClient((r) async {
          pedidas.add(r);
          if (r.url.path.endsWith('/ajax/enviar')) {
            enviadas.add(r);
            return enviar(r);
          }
          return otra?.call(r) ?? respuestaJson({'ok': true});
        }))
          ..token = 'ghmc_yo';

    test('sin red (o se agotó la espera, y el servidor SÍ la guardó): el MISMO envío por detrás y, con el `repetido`, empieza', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 31);
      HoraServidor.anclar('2026-11-14T09:32:00-04:00');
      final api = conServidor((r) async {
        if (enviadas.length == 1) throw TimeoutException('se agotó la espera');
        return respuestaJson({
          'ok': true,
          'repetido': true,
          'mensaje': mensajeJson(
            id: 61,
            esMio: true,
            usuarioId: 3,
            tipo: 'ubicacion',
            fecha: '2026-11-14 09:30:00',
            contenido: enVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30)),
          ),
        });
      });
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      expect(await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, precision: 8, minutos: 15, nativa: true),
          'Sin conexión: se sigue intentando mandar la ubicación en tiempo real.');
      await esperarA(() => motor.iniciados.isNotEmpty);
      expect(enviadas, hasLength(2));
      expect(enviadas[1].bodyFields['cliente_uuid'], enviadas[0].bodyFields['cliente_uuid'], reason: 'la misma clave: el servidor no la duplica');
      expect(enviadas[1].bodyFields['contenido'], enviadas[0].bodyFields['contenido']);
      expect(e.mensajes.map((m) => m.id), [61], reason: 'el mensaje del servidor, una sola vez y sin el provisional');
      expect(motor.iniciados.single.mensajes.single, (mensaje: 61, conv: 5, titulo: 'Ventas Maturín', restante: const Duration(minutes: 13)),
          reason: 'guardada a las 9:30 por 15 min; son las 9:32 del servidor');
      e.dispose();
    });

    test('sin red todas las veces: «toca para reintentar» (nunca a la cola), y al tocarla, el mismo envío', () async {
      var hayRed = false;
      final api = conServidor((r) async {
        if (!hayRed) throw const SocketException('sin red');
        return respuestaJson({
          'ok': true,
          'mensaje': mensajeJson(
            id: 62,
            esMio: true,
            usuarioId: 3,
            tipo: 'ubicacion',
            contenido: enVivo(hasta: DateTime(2026, 11, 14, 11, 0), actualizada: DateTime(2026, 11, 14, 10, 0)),
          ),
        });
      });
      final cola = ColaEnvio(api, AlmacenEnMemoria(), 3);
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', cola: cola)..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      expect(e.mensajes.single.estado, EstadoEnvio.enviando, reason: 'mientras se reintenta, su 🕒');
      await esperarA(() => e.mensajes.single.estado == EstadoEnvio.fallido);
      expect(enviadas, hasLength(4), reason: 'el primero y los 3 de detrás');
      expect(e.mensajes.single.error, 'Sin conexión');
      expect(cola.pendientes, isEmpty, reason: 'la cola la mandaría sin nadie que la mueva');
      expect(motor.iniciados, isEmpty);
      hayRed = true;
      await e.reintentar(e.mensajes.single);
      expect(enviadas, hasLength(5));
      expect(enviadas.map((r) => r.bodyFields['cliente_uuid']).toSet(), hasLength(1), reason: 'siempre la misma clave');
      expect(e.mensajes.single.id, 62);
      expect(motor.iniciados.single.mensajes.single.restante, const Duration(minutes: 60));
      e.dispose();
    });

    test('un rechazo del servidor (no la red) se quita y dice por qué, sin reintentar', () async {
      final api = conServidor((r) async => respuestaJson({'error': 'La ubicación no es válida'}, 422));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      expect(await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 15, nativa: true), 'La ubicación no es válida');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(enviadas, hasLength(1));
      expect(e.mensajes, isEmpty);
      e.dispose();
    });

    test('si el servicio no arranca, se detiene en el servidor: no queda «en vivo» y quieta', () async {
      motor.deja = false;
      final detenida = enVivo(hasta: DateTime(2026, 11, 14, 10, 1), actualizada: DateTime(2026, 11, 14, 10, 0), detenida: true);
      final api = conServidor(
        (r) async => respuestaJson({
          'ok': true,
          'mensaje': mensajeJson(
            id: 63,
            esMio: true,
            usuarioId: 3,
            tipo: 'ubicacion',
            contenido: enVivo(hasta: DateTime(2026, 11, 14, 10, 15), actualizada: DateTime(2026, 11, 14, 10, 0)),
          ),
        }),
        otra: (r) => respuestaJson({
          'ok': true,
          'mensaje': {'id': 63, 'tipo': 'ubicacion', 'contenido': detenida, 'editado': false},
        }),
      );
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      expect(await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 15, nativa: true), 'Este teléfono no dejó compartir la ubicación en tiempo real.');
      final det = pedidas.where((r) => r.url.path.endsWith('/ajax/ubicacion')).single;
      expect(det.bodyFields, {'accion': 'detener', 'id': '63'});
      expect(DatosUbicacion.deMensaje(e.mensajes.single)!.detenida, isTrue);
      e.dispose();
    });

    test('desde Flutter no sale ningún punto: solo el envío, aunque pase el tiempo', () async {
      final api = conServidor((r) async => respuestaJson({
            'ok': true,
            'mensaje': mensajeJson(
              id: 64,
              esMio: true,
              usuarioId: 3,
              tipo: 'ubicacion',
              contenido: enVivo(hasta: DateTime(2026, 11, 14, 10, 15), actualizada: DateTime(2026, 11, 14, 10, 0)),
            ),
          }));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 15, nativa: true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(pedidas.map((r) => r.url.path.split('/v1').last), ['/ajax/enviar']);
      expect(motor.llamadas, ['iniciar 64', 'activas']);
      e.dispose();
    });
  });

  group('Cerrar sesión', () {
    late MotorFalso motor;
    late List<http.Request> pedidas;

    setUp(() {
      motor = MotorFalso();
      pedidas = [];
      CompartirUbicacion.instancia = CompartirUbicacion(motor: motor);
    });

    String tokenDe(http.Request r) => (r.headers['Authorization'] ?? '').replaceFirst('Bearer ', '');
    String rutaDe(http.Request r) => r.url.path.split('/v1').last;

    Map<String, dynamic> arranqueDe(int id, String nombre, {Map<String, dynamic>? cuenta}) => {
          'usuario': {'id': id, 'username': nombre.split(' ').first.toLowerCase(), 'nombre': nombre},
          'perfil': {},
          'permisos': {'admin': id == 1},
          'herramientas_propias': [],
          'servidor': {'zona': 'America/Caracas', 'ahora': '2026-11-14T09:30:00-04:00'},
          if (cuenta != null) 'cuenta': cuenta,
        };

    (AppEstado, Api) montar() {
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final token = tokenDe(r);
        final ruta = rutaDe(r);
        if (ruta == '/arranque') {
          return respuestaJson(token == 'ghmc_otra'
              ? arranqueDe(50, 'Ana Pérez', cuenta: {'dispositivo_id': 77, 'principal': false, 'puede_cambiar': false})
              : arranqueDe(1, 'Marcos Admin', cuenta: {'dispositivo_id': 10, 'principal': true, 'puede_cambiar': true}));
        }
        if (ruta == '/cuentas/entrar') {
          return respuestaJson({
            'ok': true,
            'token': 'ghmc_otra',
            'dispositivo_id': 77,
            'usuario': {'id': 50, 'nombre': 'Ana Pérez', 'username': 'ana', 'foto': null},
          });
        }
        if (ruta == '/ajax/ubicacion') {
          return respuestaJson({
            'ok': true,
            'mensaje': {'id': int.parse(r.bodyFields['id']!), 'tipo': 'ubicacion', 'contenido': '{"lat":9.7,"lng":-63.1,"vivo":true,"detenida":true}'},
          });
        }
        return respuestaJson({'ok': true});
      }));
      final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_admin'), local: AlmacenEnMemoria(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
      return (app, api);
    }

    test('detiene cada una con el token todavía bueno, ANTES de desvincular, y apaga el servicio', () async {
      motor.lista.add(const Compartida(mensajeId: 71, conv: 5, chat: 'Ventas', usuario: 1, restante: Duration(minutes: 30)));
      final (app, _) = montar();
      await app.iniciar();
      await app.cerrarSesion();
      final rutas = pedidas.map(rutaDe).toList();
      expect(rutas, containsAllInOrder(['/ajax/ubicacion', '/desvincular']));
      final det = pedidas.singleWhere((r) => rutaDe(r) == '/ajax/ubicacion');
      expect(det.bodyFields, {'accion': 'detener', 'id': '71'});
      expect(tokenDe(det), 'ghmc_admin');
      expect(motor.llamadas, containsAllInOrder(['quitar 71', 'parar']));
      expect(app.fase, Fase.sinSesion);
      expect(app.avisoSalida, isNull, reason: 'nada de «Falta el token del teléfono.»');
    });

    test('dentro de la cuenta de otro: la de esa persona con SU token al salir de ella, y la del Admin con el suyo', () async {
      motor.lista
        ..add(const Compartida(mensajeId: 70, conv: 6, chat: 'Ana', usuario: 50, restante: Duration(minutes: 30)))
        ..add(const Compartida(mensajeId: 71, conv: 5, chat: 'Ventas', usuario: 1, restante: Duration(minutes: 30)));
      final (app, _) = montar();
      await app.iniciar();
      expect(await app.entrarEnCuenta(const UsuarioDeCuenta(id: 50, nombre: 'Ana Pérez')), isNull);
      expect(motor.lista, hasLength(2), reason: 'entrar en otra cuenta no toca el servicio: cada una sigue con su token');
      await app.cerrarSesion();
      final detenidas = {for (final r in pedidas.where((r) => rutaDe(r) == '/ajax/ubicacion')) r.bodyFields['id']: tokenDe(r)};
      expect(detenidas, {'70': 'ghmc_otra', '71': 'ghmc_admin'});
      final rutas = pedidas.map(rutaDe).toList();
      final salir = rutas.indexOf('/cuentas/salir');
      final desvincular = rutas.indexOf('/desvincular');
      final del70 = pedidas.indexWhere((r) => rutaDe(r) == '/ajax/ubicacion' && r.bodyFields['id'] == '70');
      final del71 = pedidas.indexWhere((r) => rutaDe(r) == '/ajax/ubicacion' && r.bodyFields['id'] == '71');
      expect(del70, lessThan(salir), reason: 'la de Ana, antes de cerrar su sesión');
      expect(del71, allOf(greaterThan(salir), lessThan(desvincular)), reason: 'la del Admin, antes de desvincular el teléfono');
      expect(motor.llamadas.last, 'parar');
    });

    test('sin red, sale igual (y el servicio se apaga)', () async {
      motor.lista.add(const Compartida(mensajeId: 71, conv: 5, chat: 'Ventas', usuario: 1, restante: Duration(minutes: 30)));
      final api = Api(cliente: MockClient((r) async => throw const SocketException('sin red')));
      final local = AlmacenEnMemoria()
        ..datos['arranque'] = jsonEncode({
          'usuario': {'id': 1, 'nombre': 'Marcos Admin'},
          'servidor': {},
        });
      final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_admin'), local: local, archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
      await app.iniciar();
      await app.cerrarSesion();
      expect(app.fase, Fase.sinSesion);
      expect(motor.llamadas.last, 'parar');
      expect(motor.lista, isEmpty);
    });

    test('si el servidor saca al teléfono (401), el servicio se apaga sin mandar nada', () async {
      motor.lista.add(const Compartida(mensajeId: 71, conv: 5, chat: 'Ventas', usuario: 1, restante: Duration(minutes: 30)));
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': false, 'error': 'Este teléfono ya no está vinculado. Vuelve a iniciar sesión.', 'motivo': 'token'}, 401);
      }));
      final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_admin'), local: AlmacenEnMemoria(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
      await app.iniciar();
      await esperarA(() => motor.llamadas.contains('parar'));
      expect(motor.llamadas, contains('parar'));
      expect(pedidas.where((r) => rutaDe(r) == '/ajax/ubicacion'), isEmpty);
    });
  });

  group('La burbuja y el mapa, con la hora del servidor', () {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    setUp(() => Apariencia.instancia.reiniciar());

    Future<void> pintar(WidgetTester t, Mensaje m) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Burbuja(mensaje: m, api: api, esGrupo: false)))));
      await t.pump();
    }

    Mensaje mia({required DateTime hasta, required DateTime actualizada}) =>
        Mensaje.fromJson(mensajeJson(id: 3, esMio: true, usuarioId: 3, tipo: 'ubicacion', contenido: enVivo(hasta: hasta, actualizada: actualizada)));

    testWidgets('con el teléfono 10 min atrasado: ya terminó, sin anillo ni «Detener»', (t) async {
      HoraServidor.desfase = const Duration(minutes: 10);
      final ahora = DateTime.now();
      await pintar(t, mia(hasta: ahora.add(const Duration(minutes: 5)), actualizada: ahora.subtract(const Duration(minutes: 1))));
      expect(find.text('La ubicación en tiempo real terminó'), findsOneWidget);
      expect(find.byType(AnilloRestante), findsNothing);
      expect(find.text('Detener'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('con el teléfono 10 min adelantado: sigue, con lo que le queda y «actualizada hace…» del servidor', (t) async {
      HoraServidor.desfase = const Duration(minutes: -10);
      final ahora = DateTime.now();
      // Con el reloj del teléfono habría terminado hace 5 min y se habría movido hace 12.
      await pintar(t, mia(hasta: ahora.subtract(const Duration(minutes: 5)), actualizada: ahora.subtract(const Duration(minutes: 12))));
      expect(find.text('actualizada hace 2 min'), findsOneWidget);
      expect(find.byType(AnilloRestante), findsOneWidget);
      expect(find.text('5'), findsOneWidget, reason: 'los minutos que le quedan en el servidor');
      expect(find.text('Detener'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('la pantalla del mapa también mide con la hora del servidor', (t) async {
      final ubicadorAntes = Ubicador.instancia;
      Ubicador.instancia = UbicadorFalso()..permisoDevuelto = PermisoUbicacion.denegado;
      addTearDown(() => Ubicador.instancia = ubicadorAntes);
      HoraServidor.desfase = const Duration(minutes: 10);
      final ahora = DateTime.now();
      final m = mia(hasta: ahora.add(const Duration(minutes: 5)), actualizada: ahora.subtract(const Duration(minutes: 1)));
      await t.pumpWidget(MaterialApp(home: UbicacionPantalla(mensaje: m, api: api)));
      await t.pump();
      expect(find.text('La ubicación en tiempo real terminó'), findsOneWidget);
      expect(find.byType(AnilloRestante), findsNothing);
      HoraServidor.desfase = Duration.zero;
      await t.pump(const Duration(seconds: 15));
      expect(find.text('actualizada hace 1 min'), findsOneWidget, reason: 'con el reloj de vuelta, sigue');
      expect(find.byType(AnilloRestante), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('Ningún punto desde Flutter', () {
    test('en lib/ nadie manda `accion=mover` ni sigue el GPS con un aviso fijo; la ruta sigue con lo suyo', () {
      final archivos = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
      for (final f in archivos) {
        final s = f.readAsStringSync();
        final nombre = f.path.replaceAll(r'\', '/');
        expect(s.contains("'mover'") && s.contains('ajax/ubicacion'), isFalse, reason: '$nombre manda puntos de la ubicación en tiempo real');
        expect(s, isNot(contains('ForegroundNotificationConfig')), reason: '$nombre sigue el GPS con el aviso fijo de geolocator');
        if (!nombre.endsWith('lib/api/rastreo_ruta.dart')) {
          expect(s, isNot(contains('getPositionStream')), reason: '$nombre sigue el GPS desde Flutter');
        }
      }
    });
  });

  group('Android (lo que esta PC no compila)', () {
    final kotlin = File('android/app/src/main/kotlin/com/grupohmvenezuela/chat_ghm/UbicacionVivoService.kt');
    final actividad = File('android/app/src/main/kotlin/com/grupohmvenezuela/chat_ghm/MainActivity.kt');

    test('el manifiesto: el servicio con su tipo, sin morir con la app, y su arranque tras reiniciar o actualizar', () {
      final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final servicio = RegExp(r'<service\s+android:name="\.UbicacionVivoService"[^>]*/>').firstMatch(m)?.group(0) ?? '';
      expect(servicio, contains('android:foregroundServiceType="location"'));
      expect(servicio, contains('android:stopWithTask="false"'));
      expect(servicio, contains('android:exported="false"'));
      final receptor = RegExp(r'<receiver\s+android:name="\.UbicacionVivoArranque"[\s\S]*?</receiver>').firstMatch(m)?.group(0) ?? '';
      expect(receptor, contains('android.intent.action.BOOT_COMPLETED'));
      expect(receptor, contains('android.intent.action.MY_PACKAGE_REPLACED'));
      for (final p in ['FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_LOCATION', 'WAKE_LOCK', 'RECEIVE_BOOT_COMPLETED', 'ACCESS_FINE_LOCATION']) {
        expect(m, contains('<uses-permission android:name="android.permission.$p"/>'), reason: p);
      }
      expect(m, contains('android:name=".RutaGpsService"'), reason: 'la ruta sigue con su servicio aparte');
    });

    test('el canal: MainActivity atiende lo que pide la app y el servicio lee las claves que ella manda', () {
      final a = actividad.readAsStringSync();
      expect(a, contains('"ghm.chat/ubicacion_vivo"'));
      expect(a, contains('ubicacionEnVivo(flutterEngine)'));
      for (final metodo in ['"iniciar"', '"quitar"', '"parar"', '"activas"']) {
        expect(a, contains(metodo), reason: metodo);
      }
      for (final clave in ['"url"', '"token"', '"version"', '"agente"', '"usuario"', '"mensajes"', '"mensaje"', '"arrancar"']) {
        expect(a, contains(clave), reason: clave);
      }
      final k = kotlin.readAsStringSync();
      for (final clave in ['d["mensaje"]', 'd["restante"]', 'd["conv"]', 'd["titulo"]']) {
        expect(k, contains(clave), reason: clave);
      }
      for (final x in ['"mensaje" to', '"conv" to', '"titulo" to', '"usuario" to', '"restante" to']) {
        expect(k, contains(x), reason: 'activas devuelve $x');
      }
    });

    test('el servicio: aviso en primer plano de ubicación, pegajoso, puntos recientes, y el anti-bots no apaga nada', () {
      final k = kotlin.readAsStringSync();
      expect(k, contains('ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION'));
      expect(k, contains('START_STICKY'));
      expect(k, contains('PARTIAL_WAKE_LOCK'));
      expect(k, contains('noBackupFilesDir'));
      expect(k, contains('elapsedRealtimeNanos'), reason: 'solo puntos de ahora: nunca reenvía uno viejo');
      expect(k, contains('accion=mover&id='));
      expect(k, contains('accion=detener&id='));
      expect(k, contains('"imunify360"'));
      expect(k, contains('Locale.US'), reason: 'las coordenadas con punto, aunque el teléfono esté en español');
      expect(k, contains('"Compartiendo tu ubicación en tiempo real"'));
      expect(k, contains('"Detener"'));
      expect(k, isNot(contains('RutaGpsService.')), reason: 'no reusa el de la ruta: cada uno con su GPS y su aviso');
      expect(k, contains('private const val AVISO = 7302'), reason: 'otro aviso que el de la ruta (7301)');
    });

    test('el motor del teléfono le manda al canal lo que lee Kotlin, y lee lo que devuelve', () async {
      const canal = MethodChannel('ghm.chat/ubicacion_vivo');
      final llamadas = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canal, (c) async {
        llamadas.add(c);
        return switch (c.method) {
          'iniciar' => true,
          'activas' => [
              {'mensaje': 61, 'conv': 5, 'titulo': 'Ventas Maturín', 'usuario': 3, 'restante': 840000},
            ],
          _ => null,
        };
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
      const motor = MotorDelTelefono();
      expect(
        await motor.iniciar(
          url: '$apiBase/ajax/ubicacion',
          token: 'ghmc_yo',
          version: versionApp,
          agente: 'Dart/3.9 (dart:io)',
          usuario: 3,
          mensajes: [(mensaje: 61, conv: 5, titulo: 'Ventas Maturín', restante: const Duration(minutes: 15))],
        ),
        isTrue,
      );
      expect(llamadas.single.method, 'iniciar');
      expect(llamadas.single.arguments, {
        'url': '$apiBase/ajax/ubicacion',
        'token': 'ghmc_yo',
        'version': versionApp,
        'agente': 'Dart/3.9 (dart:io)',
        'usuario': 3,
        'mensajes': [
          {'mensaje': 61, 'conv': 5, 'titulo': 'Ventas Maturín', 'restante': 900000},
        ],
      });
      final activas = await motor.activas(arrancar: true);
      expect(llamadas.last.arguments, {'arrancar': true});
      expect((activas.single.mensajeId, activas.single.chat, activas.single.usuario, activas.single.restante), (61, 'Ventas Maturín', 3, const Duration(minutes: 14)));
      await motor.quitar(61);
      expect(llamadas.last.method, 'quitar');
      expect(llamadas.last.arguments, {'mensaje': 61});
      await motor.parar();
      expect(llamadas.last.method, 'parar');
    });

    test('sin el canal (fuera de Android) no enciende ni tiene nada, y no revienta', () async {
      const motor = MotorDelTelefono();
      expect(await motor.iniciar(url: 'u', token: 't', version: 'v', agente: 'a', usuario: 3, mensajes: const []), isFalse);
      expect(await motor.activas(arrancar: true), isEmpty);
      await motor.quitar(1);
      await motor.parar();
    });
  });
}
