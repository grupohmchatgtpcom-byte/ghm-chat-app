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
/// PC: de él se prueba lo que la app espera encontrar (el canal, el manifiesto) y, por el texto, lo que arregló la revisión
/// del 14 nov 2026 (los números #1 a #12 de los nombres): el «Detener» del aviso sin red, Android 11+ sin «Permitir todo el
/// tiempo», sin permiso de ubicación, el token de los reintentos, la hora del servidor al volver y el servicio encendido al
/// mandarla.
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

    test('#7: al volver a la app se rehace con el reloj del arranque, aunque el del teléfono se haya movido con la app abierta', () async {
      var telefono = DateTime(2026, 11, 14, 10);
      var transcurrido = 1000000;
      HoraServidor.reloj = () => telefono;
      HoraServidor.arranque = () async => (transcurrido: transcurrido, arranques: 7);
      HoraServidor.anclar('2026-11-14T10:00:00-04:00');
      await Future<void>.delayed(Duration.zero);
      var avisos = 0;
      void contar() => avisos++;
      HoraServidor.cambios.addListener(contar);
      addTearDown(() => HoraServidor.cambios.removeListener(contar));
      // Pasan 5 minutos y la persona adelanta 15 el reloj del teléfono.
      transcurrido += 5 * 60 * 1000;
      telefono = DateTime(2026, 11, 14, 10, 20);
      expect(HoraServidor.ahora(), DateTime(2026, 11, 14, 10, 20), reason: 'sin rehacer, se corre todo el salto');
      await HoraServidor.rehacer();
      expect(HoraServidor.ahora(), DateTime(2026, 11, 14, 10, 5));
      expect(avisos, 1, reason: 'la burbuja y el mapa se repintan con la hora buena');
      // Otro arranque del teléfono: su reloj volvió a empezar y ya no sirve; se queda con lo de antes.
      HoraServidor.arranque = () async => (transcurrido: 5000, arranques: 8);
      telefono = DateTime(2026, 11, 14, 11);
      await HoraServidor.rehacer();
      expect(HoraServidor.ahora(), DateTime(2026, 11, 14, 10, 45));
      expect(avisos, 1);
    });

    test('#7: sin el reloj del arranque (fuera de Android) rehacer no cambia nada', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 10);
      HoraServidor.arranque = () async => throw MissingPluginException();
      HoraServidor.anclar('2026-11-14T10:03:00-04:00');
      await Future<void>.delayed(Duration.zero);
      await HoraServidor.rehacer();
      expect(HoraServidor.desfase, const Duration(minutes: 3));
    });

    test('#7: al volver a la app (resumed) se rehace la hora del servidor', () async {
      var telefono = DateTime(2026, 11, 14, 10);
      var transcurrido = 1000000;
      HoraServidor.reloj = () => telefono;
      HoraServidor.arranque = () async => (transcurrido: transcurrido, arranques: 7);
      HoraServidor.anclar('2026-11-14T10:00:00-04:00');
      await Future<void>.delayed(Duration.zero);
      transcurrido += 60 * 1000;
      telefono = DateTime(2026, 11, 14, 9, 31);
      CompartirUbicacion.instancia = CompartirUbicacion(motor: MotorFalso());
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
      final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
      chats.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await esperarA(() => HoraServidor.ahora() == DateTime(2026, 11, 14, 10, 1));
      expect(HoraServidor.ahora(), DateTime(2026, 11, 14, 10, 1), reason: 'el teléfono se atrasó media hora: no cuenta');
      chats.dispose();
    });

    test('#7: si se entró sin red, en cuanto el servidor contesta algo se vuelve a pedir el arranque (y con él, su hora)', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9);
      var hayRed = false;
      final rutas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        if (!hayRed) throw const SocketException('sin red');
        final ruta = r.url.path.split('/v1').last;
        rutas.add(ruta);
        if (ruta == '/arranque') {
          return respuestaJson({
            'usuario': {'id': 3, 'nombre': 'Yo'},
            'servidor': {'ahora': '2026-11-14T09:05:00-04:00', 'zona': 'America/Caracas'},
          });
        }
        return respuestaJson({'ok': true, 'conversaciones': []});
      }));
      final local = AlmacenEnMemoria()
        ..datos['arranque'] = jsonEncode({
          'usuario': {'id': 3, 'nombre': 'Yo'},
          'servidor': {'ahora': '2026-11-01T08:00:00-04:00'},
        });
      final app = AppEstado(api: api, almacen: AlmacenFalso('ghmc_yo'), local: local, archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
      await app.iniciar();
      expect(HoraServidor.conocida, isFalse);
      hayRed = true;
      await api.get('/ajax/conversaciones');
      await esperarA(() => HoraServidor.conocida);
      expect(rutas.where((r) => r == '/arranque'), hasLength(1));
      expect(HoraServidor.desfase, const Duration(minutes: 5));
      // Ya llegó: otra respuesta no lo vuelve a pedir.
      await api.get('/ajax/conversaciones');
      await Future<void>.delayed(Duration.zero);
      expect(rutas.where((r) => r == '/arranque'), hasLength(1));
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
      expect(await compartir.empezar(token: 'ghmc_yo', miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas Maturín', datos: d, minutos: 15), isNull);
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
      await compartir.empezar(token: 'ghmc_yo', miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas', datos: d, minutos: 15, repetido: true);
      expect(motor.iniciados.single.mensajes.single.restante, const Duration(minutes: 7), reason: 'con el reloj del teléfono serían 5');
    });

    test('vencida o detenida no enciende nada (y no es un error); sin el servicio, lo dice', () async {
      HoraServidor.reloj = () => DateTime(2026, 11, 14, 9, 50);
      HoraServidor.anclar('2026-11-14T09:50:00-04:00');
      final vencida = datosEnVivo(hasta: DateTime(2026, 11, 14, 9, 45), actualizada: DateTime(2026, 11, 14, 9, 30));
      expect(await compartir.empezar(token: 'ghmc_yo', miId: 3, conv: 5, mensajeId: 61, chat: 'Ventas', datos: vencida, minutos: 15, repetido: true), isNull);
      expect(motor.iniciados, isEmpty);
      motor.deja = false;
      final nueva = datosEnVivo(hasta: DateTime(2026, 11, 14, 10, 50), actualizada: DateTime(2026, 11, 14, 9, 50));
      expect(await compartir.empezar(token: 'ghmc_yo', miId: 3, conv: 5, mensajeId: 62, chat: 'Ventas', datos: nueva, minutos: 60),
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

    test('#1/#3: lo que el servicio ya no mueve y solo espera su `detener` no cuenta como compartida', () async {
      motor.lista
        ..add(const Compartida(mensajeId: 50, conv: 5, chat: 'Ventas', usuario: 3, restante: Duration(minutes: 40)))
        ..add(const Compartida(mensajeId: 51, conv: 6, chat: 'Ana', usuario: 3, restante: Duration(minutes: 9), porDetener: true));
      await compartir.retomar();
      expect(compartir.compartiendo(50), isTrue);
      expect(compartir.compartiendo(51), isFalse, reason: '«Detener» del aviso sin red: ya no se mueve, aunque el servidor no lo sepa');
      expect(compartir.activas.map((c) => c.mensajeId), [50]);
      expect(compartir.porDetener.map((c) => c.mensajeId), [51]);
      expect(Compartida.deNativo({'mensaje': 51, 'conv': 6, 'titulo': 'Ana', 'usuario': 3, 'restante': 1, 'detener': true}).porDetener, isTrue);
      expect(Compartida.deNativo({'mensaje': 50, 'conv': 5, 'titulo': 'Ventas', 'usuario': 3, 'restante': 1}).porDetener, isFalse);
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
      expect(motor.cambios, ['iniciar 64'], reason: 'solo se le pasa el mensaje: el servicio manda los puntos');
      e.dispose();
    });

    Map<String, dynamic> llegada(int id, {bool repetido = false}) => {
          'ok': true,
          if (repetido) 'repetido': true,
          'mensaje': mensajeJson(
            id: id,
            esMio: true,
            usuarioId: 3,
            tipo: 'ubicacion',
            contenido: enVivo(hasta: DateTime(2026, 11, 14, 11, 0), actualizada: DateTime(2026, 11, 14, 10, 0)),
          ),
        };

    test('#11: el servicio se enciende al tocar Enviar (con la app a la vista), antes de que salga el envío', () async {
      Set<String>? esperandoAlSalir;
      final api = conServidor((r) async {
        esperandoAlSalir = {...motor.esperas};
        return respuestaJson(llegada(65));
      });
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      expect(await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true), isNull);
      final clave = enviadas.single.bodyFields['cliente_uuid']!;
      expect(esperandoAlSalir, {clave}, reason: 'cuando sale el envío, el servicio ya corre esperándolo');
      expect(motor.llamadas.first, 'esperar $clave');
      expect(motor.iniciados.single.clave, clave, reason: 'al llegar, `iniciar` deja de esperarlo');
      expect(motor.llamadas.last, 'quitarEspera $clave');
      expect(motor.esperas, isEmpty);
      e.dispose();
    });

    test('#11: si no llega nunca, deja de esperarlo (el servicio no se queda encendido de más)', () async {
      final api = conServidor((r) async => throw const SocketException('sin red'));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 15, nativa: true);
      expect(motor.esperas, hasLength(1), reason: 'mientras se reintenta, el servicio la espera');
      await esperarA(() => e.mensajes.single.estado == EstadoEnvio.fallido && motor.esperas.isEmpty);
      expect(motor.esperas, isEmpty);
      expect(motor.llamadas.last, startsWith('quitarEspera '));
      e.dispose();
    });

    test('#11: si «Detener» del aviso la anuló mientras iba, al llegar se detiene en el servidor y no se mueve', () async {
      final api = conServidor(
        (r) async {
          if (enviadas.length == 1) throw TimeoutException('se agotó la espera');
          return respuestaJson(llegada(66, repetido: true));
        },
        otra: (r) => respuestaJson({
          'ok': true,
          'mensaje': {
            'id': 66,
            'tipo': 'ubicacion',
            'contenido': enVivo(hasta: DateTime(2026, 11, 14, 10, 5), actualizada: DateTime(2026, 11, 14, 10, 0), detenida: true),
            'editado': false,
          },
        }),
      );
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      // «Detener» del aviso antes de que llegue el reintento.
      final clave = enviadas.single.bodyFields['cliente_uuid']!;
      motor.esperas.remove(clave);
      motor.canceladas.add(clave);
      await esperarA(() => pedidas.any((r) => r.url.path.endsWith('/ajax/ubicacion')));
      final det = pedidas.singleWhere((r) => r.url.path.endsWith('/ajax/ubicacion'));
      expect(det.bodyFields, {'accion': 'detener', 'id': '66'});
      expect(motor.lista, isEmpty, reason: 'el servicio no la mueve');
      await esperarA(() => DatosUbicacion.deMensaje(e.mensajes.single)?.detenida ?? false);
      expect(DatosUbicacion.deMensaje(e.mensajes.single)!.detenida, isTrue);
      e.dispose();
    });

    test('#5: los reintentos salen con el token con que se mandó, aunque mientras tanto se cambie de cuenta', () async {
      var perdida = false;
      final api = conServidor((r) async {
        if (enviadas.length == 1) throw const SocketException('sin red');
        return respuestaJson(llegada(67));
      })
        ..alPerderSesion = (_) => perdida = true;
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      // El Admin entra en la cuenta de otra persona mientras se reintenta.
      api.token = 'ghmc_otra';
      await esperarA(() => motor.iniciados.isNotEmpty);
      expect(enviadas.map((r) => r.headers['Authorization']), ['Bearer ghmc_yo', 'Bearer ghmc_yo']);
      expect(motor.iniciados.single.token, 'ghmc_yo', reason: 'el servicio la mueve con el token de quien la mandó');
      expect(motor.iniciados.single.usuario, 3);
      expect(perdida, isFalse);
      e.dispose();
    });

    test('#5: un 401 del token con que se mandó no saca de la cuenta en que se está ahora', () async {
      var perdida = false;
      final api = conServidor((r) async {
        if (enviadas.length == 1) throw const SocketException('sin red');
        return respuestaJson({'ok': false, 'error': 'Falta el token del teléfono.', 'motivo': 'token'}, 401);
      })
        ..alPerderSesion = (_) => perdida = true;
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      api.token = 'ghmc_otra';
      await esperarA(() => e.mensajes.single.estado == EstadoEnvio.fallido);
      expect(e.mensajes.single.estado, EstadoEnvio.fallido);
      expect(perdida, isFalse, reason: 'el 401 es del token de antes, no de la sesión de ahora');
      expect(motor.iniciados, isEmpty);
      e.dispose();
    });

    test('#5: cerrada la sesión mientras se reintenta, ya no se reintenta (y no sale «Falta el token del teléfono.»)', () async {
      var perdida = false;
      final api = conServidor((r) async => throw const SocketException('sin red'))..alPerderSesion = (_) => perdida = true;
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      api.token = null;
      await esperarA(() => e.mensajes.single.estado == EstadoEnvio.fallido);
      expect(enviadas, hasLength(1), reason: 'sin sesión no sale ningún reintento');
      expect(perdida, isFalse);
      expect(motor.iniciados, isEmpty);
      expect(motor.esperas, isEmpty);
      e.dispose();
    });

    test('#5: si se cerró la sesión y ya entró otra persona, tampoco se reintenta (el teléfono cambió de manos)', () async {
      final api = conServidor((r) async {
        if (enviadas.length == 1) throw const SocketException('sin red');
        return respuestaJson(llegada(69));
      });
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      api
        ..token = null
        ..token = 'ghmc_otra_persona';
      await esperarA(() => e.mensajes.single.estado == EstadoEnvio.fallido);
      expect(enviadas, hasLength(1));
      expect(motor.iniciados, isEmpty, reason: 'no se comparte la ubicación de quien ya salió');
      e.dispose();
    });

    test('#5: si la respuesta llega cuando ya se cerró la sesión, no se enciende nada: se detiene con el token con que salió', () async {
      final respuesta = Completer<http.Response>();
      final api = conServidor((r) => respuesta.future);
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..compartir = CompartirUbicacion(motor: motor);
      final enviando = e.enviarUbicacion(lat: 9.7461, lng: -63.1835, minutos: 60, nativa: true);
      await esperarA(() => enviadas.isNotEmpty);
      api.token = null;
      respuesta.complete(respuestaJson(llegada(68)));
      await enviando;
      expect(motor.iniciados, isEmpty, reason: 'el servicio no arranca con una sesión que ya no está');
      final det = pedidas.singleWhere((r) => r.url.path.endsWith('/ajax/ubicacion'));
      expect(det.bodyFields, {'accion': 'detener', 'id': '68'});
      expect(det.headers['Authorization'], 'Bearer ghmc_yo');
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

    test('#1: también detiene lo que esperaba su `detener` (el «Detener» del aviso que no llegó), antes de borrar el archivo', () async {
      motor.lista.add(const Compartida(mensajeId: 72, conv: 5, chat: 'Ventas', usuario: 1, restante: Duration(minutes: 30), porDetener: true));
      final (app, _) = montar();
      await app.iniciar();
      await app.cerrarSesion();
      final det = pedidas.singleWhere((r) => rutaDe(r) == '/ajax/ubicacion');
      expect(det.bodyFields, {'accion': 'detener', 'id': '72'});
      expect(tokenDe(det), 'ghmc_admin');
      expect(motor.llamadas, containsAllInOrder(['quitar 72', 'parar']));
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

    testWidgets('#12: una que no salió dice cuánto hace con el reloj del teléfono, no «ahora mismo» para siempre (y el mapa, igual)', (t) async {
      final ubicadorAntes = Ubicador.instancia;
      Ubicador.instancia = UbicadorFalso()..permisoDevuelto = PermisoUbicacion.denegado;
      addTearDown(() => Ubicador.instancia = ubicadorAntes);
      // El teléfono va 10 min atrasado: para una que nunca llegó al servidor no cuenta (las dos horas son del teléfono).
      HoraServidor.desfase = const Duration(minutes: 10);
      final m = Mensaje(
        id: -1,
        usuarioId: 3,
        autorNombre: 'Yo',
        autorCargo: '',
        esMio: true,
        leido: false,
        fijado: false,
        reenviado: false,
        tipo: 'ubicacion',
        contenido: const DatosUbicacion(lat: 9.7461, lng: -63.1835, vivo: true, minutos: 60).aJson(),
        respondeA: null,
        respondeInfo: null,
        editado: false,
        fecha: DateTime.now().subtract(const Duration(minutes: 5, seconds: 10)),
        adjunto: null,
        accion: null,
        reacciones: const [],
        clienteUuid: 'u-1',
        estado: EstadoEnvio.fallido,
        error: 'Sin conexión',
      );
      await pintar(t, m);
      expect(find.text('actualizada hace 5 min'), findsOneWidget);
      expect(find.text('⚠️ Sin conexión · toca para reintentar'), findsOneWidget);
      expect(find.text('Detener'), findsNothing, reason: 'nunca llegó: no hay nada que detener');
      await t.pumpWidget(MaterialApp(home: UbicacionPantalla(mensaje: m, api: api)));
      await t.pump();
      expect(find.text('actualizada hace 5 min'), findsOneWidget, reason: 'el mapa dice lo mismo que la burbuja');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('#7: si la hora del servidor se pone al día, la burbuja se repinta en el acto', (t) async {
      final ahora = DateTime.now();
      await pintar(t, mia(hasta: ahora.add(const Duration(minutes: 5)), actualizada: ahora.subtract(const Duration(minutes: 1))));
      expect(find.text('Detener'), findsOneWidget);
      // Al volver a la app se supo que el teléfono iba 10 min atrasado: ya terminó.
      HoraServidor.desfase = const Duration(minutes: 10);
      HoraServidor.cambios.value++;
      await t.pump();
      expect(find.text('La ubicación en tiempo real terminó'), findsOneWidget);
      expect(find.text('Detener'), findsNothing);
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
      for (final metodo in ['"iniciar"', '"esperar"', '"quitarEspera"', '"quitar"', '"parar"', '"activas"']) {
        expect(a, contains(metodo), reason: metodo);
      }
      for (final clave in ['"url"', '"token"', '"version"', '"agente"', '"usuario"', '"mensajes"', '"mensaje"', '"arrancar"', '"clave"', '"conv"', '"titulo"']) {
        expect(a, contains(clave), reason: clave);
      }
      final k = kotlin.readAsStringSync();
      for (final clave in ['d["mensaje"]', 'd["restante"]', 'd["conv"]', 'd["titulo"]']) {
        expect(k, contains(clave), reason: clave);
      }
      for (final x in ['"mensaje" to', '"conv" to', '"titulo" to', '"usuario" to', '"restante" to', '"detener" to']) {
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
          'iniciar' || 'esperar' => true,
          'activas' => [
              {'mensaje': 61, 'conv': 5, 'titulo': 'Ventas Maturín', 'usuario': 3, 'restante': 840000},
              {'mensaje': 58, 'conv': 6, 'titulo': 'Ana', 'usuario': 3, 'restante': 60000, 'detener': true},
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
          clave: 'u-61',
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
        'clave': 'u-61',
      });
      expect(await motor.esperar(clave: 'u-62', conv: 5, titulo: 'Ventas Maturín'), isTrue);
      expect(llamadas.last.method, 'esperar');
      expect(llamadas.last.arguments, {'clave': 'u-62', 'conv': 5, 'titulo': 'Ventas Maturín'});
      await motor.quitarEspera('u-62');
      expect(llamadas.last.method, 'quitarEspera');
      expect(llamadas.last.arguments, {'clave': 'u-62'});
      final activas = await motor.activas(arrancar: true);
      expect(llamadas.last.arguments, {'arrancar': true});
      expect((activas.first.mensajeId, activas.first.chat, activas.first.usuario, activas.first.restante, activas.first.porDetener),
          (61, 'Ventas Maturín', 3, const Duration(minutes: 14), false));
      expect((activas.last.mensajeId, activas.last.porDetener), (58, true), reason: 'la que solo espera su `detener`');
      await motor.quitar(61);
      expect(llamadas.last.method, 'quitar');
      expect(llamadas.last.arguments, {'mensaje': 61});
      await motor.parar();
      expect(llamadas.last.method, 'parar');
    });

    test('sin el canal (fuera de Android) no enciende ni tiene nada, y no revienta', () async {
      const motor = MotorDelTelefono();
      expect(await motor.iniciar(url: 'u', token: 't', version: 'v', agente: 'a', usuario: 3, mensajes: const []), isFalse);
      expect(await motor.esperar(clave: 'u', conv: 5, titulo: 'Ventas'), isFalse);
      await motor.quitarEspera('u');
      expect(await motor.activas(arrancar: true), isEmpty);
      await motor.quitar(1);
      await motor.parar();
    });

    // ── Lo de la revisión del 14 nov 2026 que vive en Kotlin: se comprueba por el texto (aquí no se compila) ──

    test('#1/#4/#10: «Detener» del aviso no borra nada antes de mandar; solo una respuesta de verdad la quita, y lo demás se reintenta', () {
      final k = kotlin.readAsStringSync();
      final detener = cuerpoDe(k, 'private fun detenerTodas()');
      expect(detener, isNot(contains('.delete()')), reason: 'antes borraba el archivo y la lista antes de mandar nada');
      expect(detener, contains('marcarTodasPorDetener()'), reason: 'quedan «por detener» en el archivo');
      expect(detener, contains('repasarPendientes()'));
      final alDetener = cuerpoDe(k, 'private fun alDetener(');
      expect(RegExp(r'if \(r == Respuesta\.SIN_RESPUESTA\) \{[^}]*\}[^}]*return\s*\}').hasMatch(alDetener), isTrue,
          reason: 'sin respuesta, se queda (y el aviso lo dice)');
      expect(alDetener.indexOf('guardarSin('), greaterThan(alDetener.indexOf('Respuesta.SIN_RESPUESTA')));
      expect(cuerpoDe(k, 'private fun pedir('), contains('Respuesta.SIN_RESPUESTA'), reason: 'sin red no es una respuesta');
      final juzgar = cuerpoDe(k, 'private fun juzgar(');
      expect(juzgar, contains('contains("imunify360")) return Respuesta.SIN_RESPUESTA'), reason: 'el 403 del anti-bots no es el servidor');
      expect(juzgar, contains('if (t.startsWith("<") || codigo >= 500'), reason: 'su página en HTML, ni un 5xx');
      expect(cuerpoDe(k, 'private val vigia = object : Runnable'), contains('repasarPendientes()'), reason: 'cada repaso reintenta lo que no llegó');
      expect(k, contains('.put("detener", x.detener)'), reason: 'el archivo apunta las que esperan su `detener`');
      expect(k, contains('o.optBoolean("detener", false)'));
      expect(k, contains('"Sin conexión: se avisará al chat en cuanto vuelva."'), reason: 'el aviso no dice que ya se detuvo');
    });

    test('#2/#8: Android 11+ sin «Permitir todo el tiempo» no se enciende de fondo (queda «en pausa»); con la app a la vista, aunque ya corra', () {
      final k = kotlin.readAsStringSync();
      final deFondo = cuerpoDe(k, 'fun puedeDeFondo(');
      expect(deFondo, allOf(contains('Build.VERSION_CODES.R'), contains('ACCESS_BACKGROUND_LOCATION')));
      final receptor = k.substring(k.indexOf('class UbicacionVivoArranque'));
      expect(receptor, contains('!UbicacionVivoService.puedeDeFondo(c)'));
      expect(receptor.indexOf('UbicacionVivoService.pausar(c)'), lessThan(receptor.indexOf('UbicacionVivoService.arrancar(c)')),
          reason: 'sin «Permitir todo el tiempo», el aviso «en pausa» en vez de encenderlo');
      expect(k, contains('"Tu ubicación en tiempo real está en pausa"'));
      final inicio = cuerpoDe(k, 'override fun onStartCommand(');
      expect(inicio, contains('!puedeMover(this, intent)'), reason: 'tampoco al reiniciarlo el sistema de fondo');
      final activas = cuerpoDe(k, 'fun activas(');
      expect(activas.indexOf('arrancar(c, appALaVista)'), greaterThan(activas.indexOf('val quedan')),
          reason: 'lo enciende aunque ya corra (antes, solo si no corría)');
      final iniciar = cuerpoDe(k, 'fun iniciar(');
      expect(iniciar, contains('if (appALaVista || puedeDeFondo(c))'));
      expect(iniciar, isNot(contains('if (s != null)')));
      final a = actividad.readAsStringSync();
      expect(cuerpoDe(a, 'override fun onStart()'), contains('UbicacionVivoService.appALaVista = true'));
      expect(cuerpoDe(a, 'override fun onStop()'), contains('UbicacionVivoService.appALaVista = false'));
    });

    test('#3/#6/#9: sin permiso de ubicación (Android 14 no deja ni pasar al primer plano) se detienen en el servidor, no se apaga callado', () {
      final k = kotlin.readAsStringSync();
      expect(cuerpoDe(k, 'fun hayPermiso('), allOf(contains('ACCESS_FINE_LOCATION'), contains('ACCESS_COARSE_LOCATION')));
      final inicio = cuerpoDe(k, 'override fun onStartCommand(');
      final sinPermiso = inicio.indexOf('if (!conPermiso) marcarTodasPorDetener()');
      expect(sinPermiso, greaterThan(0));
      expect(sinPermiso, lessThan(inicio.indexOf('aLaVista()')), reason: 'antes de intentar el primer plano, que en Android 14 falla');
      expect(cuerpoDe(k, 'private fun fueraDeVista('), contains('repasarPendientes()'), reason: 'de fondo, los `detener` salen igual');
      final activas = cuerpoDe(k, 'fun activas(');
      expect(activas, contains('setAction(ACCION_REPASAR)'), reason: 'desde la app, sin pedir el primer plano');
      expect(activas, contains('"detener" to (x.detener || sinPermiso)'));
    });

    test('#11: «esperar» enciende el servicio al mandarla; «Detener» del aviso anula lo que iba camino del servidor', () {
      final k = kotlin.readAsStringSync();
      final esperar = cuerpoDe(k, 'fun esperar(');
      expect(esperar, contains('esperas[clave] = Espera('));
      expect(esperar, contains('arrancar(c, appALaVista)'));
      final iniciar = cuerpoDe(k, 'fun iniciar(');
      expect(iniciar, contains('esperas.remove(clave)'));
      expect(RegExp(r'if \(canceladas\.remove\(clave\) != null\) \{[^}]*return false').hasMatch(iniciar), isTrue);
      expect(cuerpoDe(k, 'private fun detenerTodas()'), contains('canceladas[clave] = recordar'));
      expect(cuerpoDe(k, 'private fun nadaQueHacer()'), contains('esperas.isEmpty()'), reason: 'mientras espera, sigue a la vista');
      expect(cuerpoDe(k, 'private fun quitarVencidas()'), contains('esperas.values.removeAll { it.hasta <= ahora }'),
          reason: 'si la app se cerró a mitad, no se queda esperando para siempre');
    });
  });
}

/// El cuerpo de una función de Kotlin (o de un objeto), desde [firma]: con llaves, hasta la que cierra la primera que abre;
/// de una sola expresión (`= …`), hasta la primera línea en blanco. Sirve para comprobar por el texto lo que esta PC no compila.
String cuerpoDe(String fuente, String firma) {
  final i = fuente.indexOf(firma);
  expect(i, greaterThanOrEqualTo(0), reason: 'no está «$firma»');
  // Los parámetros: lo que haya entre paréntesis no decide (un `=` de un valor por defecto, por ejemplo).
  var parentesis = '('.allMatches(firma).length - ')'.allMatches(firma).length;
  for (var j = i + firma.length; j < fuente.length; j++) {
    final c = fuente[j];
    if (c == '(') parentesis++;
    if (c == ')') parentesis--;
    if (parentesis > 0) continue;
    if (c == '=' && !'=!<>'.contains(fuente[j - 1]) && fuente[j + 1] != '=') {
      final fin = fuente.indexOf('\n\n', j);
      return fuente.substring(i, fin < 0 ? fuente.length : fin);
    }
    if (c == '{') {
      var llaves = 0;
      for (var k = j; k < fuente.length; k++) {
        if (fuente[k] == '{') llaves++;
        if (fuente[k] == '}' && --llaves == 0) return fuente.substring(i, k + 1);
      }
      break;
    }
  }
  return fuente.substring(i);
}
