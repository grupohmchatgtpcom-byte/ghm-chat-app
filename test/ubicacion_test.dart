import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/medios_telefono.dart';
import 'package:chat_ghm/api/ubicacion_en_vivo.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/estado/cola_envio.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/ubicacion.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/burbuja_ubicacion.dart';
import 'package:chat_ghm/ui/mapa_ubicacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'adjuntar_apoyo.dart';
import 'apoyo.dart';

/// La ubicación del chat (14 nov 2026, 📎 → «Ubicación», como Telegram): el mensaje `tipo: ubicacion` y su texto de
/// respaldo para un servidor de antes, la ubicación en tiempo real y su burbuja.
String fechaServidor(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:${d.second.toString().padLeft(2, '0')}';

Map<String, dynamic> enVivoJson({required DateTime hasta, required DateTime actualizada, bool detenida = false, double lat = 9.7461}) => {
      'lat': lat,
      'lng': -63.1835,
      'precision': 8,
      'direccion': '',
      'vivo': true,
      'hasta': fechaServidor(hasta),
      'actualizada': fechaServidor(actualizada),
      'detenida': detenida,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final conv = Conversacion.fromJson(conversacionJson(id: 5));

  group('El mensaje', () {
    test('el JSON de `tipo: ubicacion` y el texto de respaldo se leen igual', () {
      final m = Mensaje.fromJson(mensajeJson(id: 1, tipo: 'ubicacion', contenido: '{"lat":9.7456,"lng":-63.1834,"precision":12.5,"direccion":"Monagas, Maturín","vivo":false}'));
      final d = DatosUbicacion.deMensaje(m)!;
      expect((d.lat, d.lng, d.precision, d.direccion, d.vivo), (9.7456, -63.1834, 12.5, 'Monagas, Maturín', false));
      expect(d.coordenadas, '9.74560, -63.18340');
      expect(d.enlace, 'https://www.google.com/maps/search/?api=1&query=9.7456000,-63.1834000');
      expect(d.enlaceComoLlegar, contains('maps/dir/?api=1&destination=9.7456000,-63.1834000'));

      final texto = textoDeRespaldo(9.7456, -63.1834, 'Monagas, Maturín');
      expect(texto, '📍 Monagas, Maturín\nhttps://www.google.com/maps/search/?api=1&query=9.7456000,-63.1834000');
      final r = DatosUbicacion.deMensaje(Mensaje.fromJson(mensajeJson(id: 2, contenido: texto)))!;
      expect((r.lat, r.lng, r.direccion), (9.7456, -63.1834, 'Monagas, Maturín'));
      expect(DatosUbicacion.deTexto(textoDeRespaldo(1.5, -2.5, ''))!.direccion, '', reason: '«Ubicación» es la falta de dirección');
    });

    test('otro texto con un enlace de mapas sigue siendo un texto', () {
      for (final t in [
        'Mira https://www.google.com/maps/search/?api=1&query=9.7,-63.1',
        '📍 Aquí\nhttps://www.google.com/maps/search/?api=1&query=9.7,-63.1 y algo más',
        '📍 Lejos\nhttps://www.google.com/maps/search/?api=1&query=99.7,-63.1',
        'hola',
      ]) {
        expect(DatosUbicacion.deTexto(t), isNull, reason: t);
      }
      expect(DatosUbicacion.deJson('{"lat":"x"}'), isNull);
      expect(DatosUbicacion.deJson('no es json'), isNull);
    });

    test('lo que se manda: el JSON del contrato, y en tiempo real con sus minutos', () {
      final fijo = jsonDecode(const DatosUbicacion(lat: 9.74561234567, lng: -63.1834, precision: 12.54, direccion: 'Maturín').aJson());
      expect(fijo, {'lat': 9.7456123, 'lng': -63.1834, 'precision': 12.5, 'direccion': 'Maturín', 'vivo': false});
      final vivo = jsonDecode(const DatosUbicacion(lat: 9.7, lng: -63.1, precision: 8, vivo: true, minutos: 15).aJson());
      expect(vivo, {'lat': 9.7, 'lng': -63.1, 'precision': 8.0, 'direccion': '', 'vivo': true, 'minutos': 15});
    });

    test('el resumen (citas, fijados, «Copiar») dice «📍 Ubicación» o «📍 Ubicación en tiempo real»', () {
      final fijo = Mensaje.fromJson(mensajeJson(id: 1, tipo: 'ubicacion', contenido: '{"lat":9.7,"lng":-63.1,"vivo":false}'));
      final vivo = Mensaje.fromJson(mensajeJson(id: 2, tipo: 'ubicacion', contenido: '{"lat":9.7,"lng":-63.1,"vivo":true,"hasta":"2026-11-14 10:15:00"}'));
      final respaldo = Mensaje.fromJson(mensajeJson(id: 3, contenido: textoDeRespaldo(9.7, -63.1, 'Maturín')));
      expect(fijo.resumen, '📍 Ubicación');
      expect(vivo.resumen, '📍 Ubicación en tiempo real');
      expect(respaldo.resumen, '📍 Ubicación');
      expect(Mensaje.fromJson(mensajeJson(id: 4, contenido: 'hola')).resumen, 'hola');
      expect(MensajeFijado.fromJson({'id': 1, 'tipo': 'ubicacion', 'contenido': '{"lat":9.7,"lng":-63.1,"vivo":true}'}).texto, '📍 Ubicación en tiempo real');
      expect(DatosUbicacion.deMensaje(fijo)!.textoParaCopiar, textoDeRespaldo(9.7, -63.1, ''), reason: '«Copiar» deja el enlace, que sirve pegado');
    });

    test('la vista previa de la lista quita el enlace largo del texto de respaldo', () {
      Conversacion con(String t) => Conversacion.fromJson({...conversacionJson(id: 9), 'ultimo_mensaje_texto': t});
      expect(vistaPrevia(con('Tú: ${textoDeRespaldo(9.7, -63.1, 'Av. Bolívar, Maturín')}')).texto, '📍 Av. Bolívar, Maturín');
      expect(vistaPrevia(con('Ana: ${textoDeRespaldo(9.7, -63.1, '')}')).texto, '📍 Ubicación');
      expect(vistaPrevia(con('Ana: {"lat":9.7,"lng":-63.1,"vivo":true}')).texto, '📍 Ubicación en tiempo real');
      expect(vistaPrevia(con('Tú: hola')).texto, 'hola');
    });

    test('en tiempo real: terminada al pasar `hasta` o al detenerse, y lo que le queda', () {
      final ahora = DateTime(2026, 11, 14, 10);
      // Mandada hace 10 min por 15; se movió hace un momento (`actualizada` no cuenta para el anillo).
      final d = DatosUbicacion.deJson(jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 5)), actualizada: ahora.subtract(const Duration(seconds: 30)))))!;
      expect(d.terminadaEn(ahora), isFalse);
      expect(d.restanteEn(ahora, ahora.subtract(const Duration(minutes: 10))), closeTo(5 / 15, 0.01), reason: 'de los 15 minutos le quedan 5');
      // Una de 1 hora a la que le quedan 10 minutos: el anillo casi vacío (con `actualizada` diría 10 de 15).
      final hora = DatosUbicacion.deJson(jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 10)), actualizada: ahora)))!;
      expect(hora.restanteEn(ahora, ahora.subtract(const Duration(minutes: 50))), closeTo(10 / 60, 0.01));
      expect(d.terminadaEn(ahora.add(const Duration(minutes: 5))), isTrue);
      final detenida = DatosUbicacion.deJson(jsonEncode(enVivoJson(hasta: ahora.add(const Duration(hours: 1)), actualizada: ahora, detenida: true)))!;
      expect(detenida.terminadaEn(ahora), isTrue);
      expect(textoRestante(const Duration(minutes: 13, seconds: 20)), '14');
      expect(textoRestante(const Duration(hours: 7, minutes: 10)), '8 h');
      expect(actualizadaHace(ahora.subtract(const Duration(seconds: 20)), ahora), 'actualizada ahora mismo');
      expect(actualizadaHace(ahora.subtract(const Duration(minutes: 2)), ahora), 'actualizada hace 2 min');
    });

    test('la dirección de Android, de lo más cercano a lo más general y sin repetir', () {
      expect(armarDireccion(calle: 'Avenida Bolívar', numero: '12', sector: 'Las Avenidas', ciudad: 'Maturín', municipio: 'Municipio Maturín', estado: 'Monagas'),
          'Avenida Bolívar 12, Las Avenidas, Maturín, Monagas');
      expect(armarDireccion(calle: 'Unnamed Road', ciudad: 'Maturín', estado: 'Monagas'), 'Maturín, Monagas');
      expect(armarDireccion(), '');
    });

    test('el arranque dice si el servidor ya conoce la ubicación (`servidor.capacidades`)', () {
      final con = Arranque.fromJson({'usuario': {'id': 3}, 'servidor': {'capacidades': ['ubicacion', 'otra']}});
      final sin = Arranque.fromJson({'usuario': {'id': 3}, 'servidor': {'zona': 'America/Caracas'}});
      expect(con.puede('ubicacion'), isTrue);
      expect(sin.capacidades, isEmpty);
      expect(sin.puede('ubicacion'), isFalse);
    });

    test('la cola del teléfono conserva una ubicación (con un servidor que la conoce)', () {
      final p = Pendiente.fromJson({'conv': 5, 'contenido': '{"lat":1,"lng":2}', 'cliente_uuid': 'u', 'fecha': '2026-11-14 09:00:00', 'tipo': 'ubicacion'});
      expect(p.tipo, 'ubicacion');
      expect(Pendiente.fromJson({'conv': 5, 'contenido': 'x', 'cliente_uuid': 'u', 'fecha': '2026-11-14 09:00:00', 'tipo': 'raro'}).tipo, 'texto');
    });
  });

  group('Mandar una ubicación', () {
    late List<http.Request> pedidas;
    late Map<String, dynamic> Function(http.Request) responder;
    late Api api;

    setUp(() {
      pedidas = [];
      responder = (r) => {
            'ok': true,
            'mensaje': mensajeJson(id: 60, esMio: true, usuarioId: 3, tipo: r.bodyFields['tipo'] ?? 'texto', contenido: r.bodyFields['contenido'] ?? ''),
          };
      api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/ajax/enviar')) return respuestaJson(responder(r));
        return respuestaJson({'ok': true, 'mensajes': [], 'hay_mas': false, 'max_leido_id': 0});
      }));
    });

    test('a un servidor de antes, el texto de respaldo (nunca `tipo: ubicacion`), provisional «🕒» con su clave', () async {
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      final envio = e.enviarUbicacion(lat: 9.7456, lng: -63.1834, precision: 12, direccion: 'Monagas, Maturín', nativa: false);
      expect(e.mensajes.single.esProvisional, isTrue);
      expect(e.mensajes.single.estado, EstadoEnvio.enviando);
      expect(await envio, isNull);
      final r = pedidas.single;
      expect(r.bodyFields['tipo'], 'texto');
      expect(r.bodyFields['contenido'], textoDeRespaldo(9.7456, -63.1834, 'Monagas, Maturín'));
      expect(r.bodyFields['cliente_uuid'], isNotEmpty);
      expect(e.mensajes.single.id, 60);
      e.dispose();
    });

    test('con la capacidad, `tipo: ubicacion` con su JSON', () async {
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      await e.enviarUbicacion(lat: 9.7456, lng: -63.1834, precision: 12.5, direccion: 'Monagas, Maturín', nativa: true);
      final r = pedidas.single;
      expect(r.bodyFields['tipo'], 'ubicacion');
      expect(jsonDecode(r.bodyFields['contenido']!), {'lat': 9.7456, 'lng': -63.1834, 'precision': 12.5, 'direccion': 'Monagas, Maturín', 'vivo': false});
      expect(e.mensajes.single.tipo, 'ubicacion');
      e.dispose();
    });

    test('responde con la cita, como un texto', () async {
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      e.responderA(Mensaje.fromJson(mensajeJson(id: 40, contenido: '¿Dónde estás?')));
      await e.enviarUbicacion(lat: 1, lng: 2, nativa: true);
      expect(pedidas.single.bodyFields['responde_a'], '40');
      expect(e.respondiendo, isNull);
      e.dispose();
    });

    test('sin red, a la cola del teléfono (sale sola al volver)', () async {
      final sinRed = Api(cliente: MockClient((_) async => throw const SocketException('sin red')));
      final cola = ColaEnvio(sinRed, AlmacenEnMemoria(), 3);
      final e = ConversacionEstado(sinRed, conv, miId: 3, miNombre: 'Yo', cola: cola);
      expect(await e.enviarUbicacion(lat: 1, lng: 2, nativa: false), isNull);
      expect(e.mensajes.single.estado, EstadoEnvio.enCola);
      expect(cola.pendientes.single.tipo, 'texto');
      e.dispose();
    });

    test('desde un trozo del historial, primero vuelve a lo último (`_antesDeMandar`)', () async {
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo')..historial = true;
      await e.enviarUbicacion(lat: 1, lng: 2, nativa: false);
      await drenar();
      expect(pedidas.where((r) => r.url.path.endsWith('/ajax/mensajes') && r.url.queryParameters['limite'] == '50'), isNotEmpty);
      expect(e.historial, isFalse);
      e.dispose();
    });

    test('en tiempo real: con su JSON y sus minutos, y el teléfono empieza a mandar por dónde va', () async {
      final ubicador = UbicadorFalso();
      final compartir = CompartirUbicacion(ubicador: ubicador);
      final hasta = DateTime.now().add(const Duration(minutes: 15));
      responder = (r) => {
            'ok': true,
            'mensaje': mensajeJson(id: 61, esMio: true, usuarioId: 3, tipo: 'ubicacion', contenido: jsonEncode(enVivoJson(hasta: hasta, actualizada: DateTime.now()))),
          };
      final local = AlmacenEnMemoria();
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', local: local)..compartir = compartir;
      expect(await e.enviarUbicacion(lat: 9.7461, lng: -63.1835, precision: 8, minutos: 15, nativa: true), isNull);
      final r = pedidas.single;
      expect(r.bodyFields['tipo'], 'ubicacion');
      expect(jsonDecode(r.bodyFields['contenido']!), {'lat': 9.7461, 'lng': -63.1835, 'precision': 8.0, 'direccion': '', 'vivo': true, 'minutos': 15});
      expect(compartir.compartiendo(61), isTrue);
      expect(compartir.activas.single.hasta, DateTime.parse(fechaServidor(hasta).replaceFirst(' ', 'T')), reason: 'el `hasta` del servidor');
      expect(ubicador.avisos.single!.texto, startsWith('Compartiendo tu ubicación en Ana Pérez, hasta '));
      expect(local.datos['u3_ubicacion_en_vivo'], contains('"mensaje":61'), reason: 'se guarda para retomarla');
      compartir.dispose();
      e.dispose();
    });

    test('en tiempo real sin la capacidad o sin red: no se manda, y dice por qué', () async {
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      expect(await e.enviarUbicacion(lat: 1, lng: 2, minutos: 15, nativa: false), contains('próxima actualización'));
      expect(pedidas, isEmpty);
      final sinRed = Api(cliente: MockClient((_) async => throw const SocketException('sin red')));
      final e2 = ConversacionEstado(sinRed, conv, miId: 3, miNombre: 'Yo', cola: ColaEnvio(sinRed, AlmacenEnMemoria(), 3));
      expect(await e2.enviarUbicacion(lat: 1, lng: 2, minutos: 60, nativa: true), contains('necesita internet'));
      expect(e2.mensajes, isEmpty, reason: 'ni queda en la cola: sin red no hay qué ir moviendo');
      e.dispose();
      e2.dispose();
    });
  });

  group('La ubicación en tiempo real', () {
    late DateTime ahora;
    late UbicadorFalso ubicador;
    late List<http.Request> pedidas;
    late http.Response Function(http.Request) responder;
    late Api api;
    late AlmacenEnMemoria local;

    setUp(() {
      ahora = DateTime(2026, 11, 14, 9, 30);
      ubicador = UbicadorFalso();
      pedidas = [];
      local = AlmacenEnMemoria();
      responder = (r) => respuestaJson({
            'ok': true,
            'mensaje': {'id': int.parse(r.bodyFields['id']!), 'contenido': jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 15)), actualizada: ahora)), 'editado': false},
          });
      api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return responder(r);
      }));
    });

    List<Map<String, String>> movidas() => [for (final r in pedidas) if (r.bodyFields['accion'] == 'mover') r.bodyFields];

    test('como mucho cada 15 s si se movió 25 m o más, y cada 2 min si está quieto', () async {
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.empezar(
        api: api,
        local: local,
        miId: 3,
        conv: 5,
        mensajeId: 50,
        hasta: ahora.add(const Duration(minutes: 15)),
        chat: 'Ana Pérez',
        desde: const Posicion(lat: 9.7457, lng: -63.1832),
      );
      expect(ubicador.avisos.single!.texto, 'Compartiendo tu ubicación en Ana Pérez, hasta 9:45 a. m.');

      // 5 s después y 100 m más allá: todavía no (el punto del mensaje acaba de salir).
      ahora = ahora.add(const Duration(seconds: 5));
      ubicador.gps.add(const Posicion(lat: 9.7466, lng: -63.1832, precision: 6));
      await drenar();
      expect(movidas(), isEmpty);

      // A los 20 s, movido: sale.
      ahora = ahora.add(const Duration(seconds: 15));
      ubicador.gps.add(const Posicion(lat: 9.7466, lng: -63.1832, precision: 6, rumbo: 90));
      await drenar();
      expect(movidas().single, {'accion': 'mover', 'id': '50', 'lat': '9.7466000', 'lng': '-63.1832000', 'precision': '6.0', 'rumbo': '90'});
      expect(c.contenidoDe(50), isNotNull, reason: 'la burbuja propia se pinta con lo que contestó el servidor');

      // 20 s después, 5 m: quieto, no sale.
      ahora = ahora.add(const Duration(seconds: 20));
      ubicador.gps.add(const Posicion(lat: 9.74664, lng: -63.1832, precision: 6));
      await drenar();
      expect(movidas().length, 1);

      // Quieto 2 min: sale igual.
      ahora = ahora.add(const Duration(minutes: 2));
      ubicador.gps.add(const Posicion(lat: 9.74664, lng: -63.1832, precision: 6));
      await drenar();
      expect(movidas().length, 2);
      c.dispose();
    });

    test('cuando el servidor dice que terminó (409), deja de mandar y lo olvida', () async {
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.empezar(api: api, local: local, miId: 3, conv: 5, mensajeId: 50, hasta: ahora.add(const Duration(hours: 1)), chat: 'Ana Pérez');
      responder = (_) => respuestaJson({'ok': false, 'terminada': true, 'error': 'La ubicación en tiempo real ya terminó.'}, 409);
      ubicador.gps.add(const Posicion(lat: 9.7, lng: -63.1));
      await drenar();
      expect(c.compartiendo(50), isFalse);
      expect(ubicador.gps.hasListener, isFalse, reason: 'el GPS (y su aviso fijo) se apagan');
      expect(local.datos['u3_ubicacion_en_vivo'], '[]');
      c.dispose();
    });

    test('«Detener» avisa al servidor y devuelve el contenido ya detenido', () async {
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.empezar(api: api, local: local, miId: 3, conv: 5, mensajeId: 50, hasta: ahora.add(const Duration(hours: 1)), chat: 'Ana Pérez');
      responder = (r) => respuestaJson({
            'ok': true,
            'mensaje': {'id': 50, 'contenido': jsonEncode(enVivoJson(hasta: ahora.add(const Duration(hours: 1)), actualizada: ahora, detenida: true))},
          });
      final r = await c.detener(50);
      expect(r.error, isNull);
      expect(DatosUbicacion.deJson(r.contenido!)!.detenida, isTrue);
      expect(pedidas.last.bodyFields, {'accion': 'detener', 'id': '50'});
      expect(c.compartiendo(50), isFalse);
      c.dispose();
    });

    test('al volver a abrir la app sigue lo que no venció (y lo vencido se olvida)', () async {
      await local.guardar('u3_ubicacion_en_vivo', jsonEncode([
        Compartida(conv: 5, mensajeId: 50, hasta: ahora.add(const Duration(minutes: 40)), chat: 'Ana Pérez').toJson(),
        Compartida(conv: 6, mensajeId: 51, hasta: ahora.subtract(const Duration(minutes: 1)), chat: 'Ventas').toJson(),
      ]));
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.retomar(api, local: local, miId: 3);
      expect(c.compartiendo(50), isTrue);
      expect(c.compartiendo(51), isFalse);
      expect(ubicador.avisos.single!.texto, 'Compartiendo tu ubicación en Ana Pérez, hasta 10:10 a. m.');
      expect(jsonDecode(local.datos['u3_ubicacion_en_vivo']!), hasLength(1));
      c.dispose();
    });

    test('al entrar en otra cuenta se para (sin borrar lo guardado) y sigue al volver a la propia', () async {
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.empezar(api: api, local: local, miId: 3, conv: 5, mensajeId: 50, hasta: ahora.add(const Duration(hours: 1)), chat: 'Ana Pérez');
      await c.retomar(api, local: local, miId: 4);
      expect(c.compartiendo(50), isFalse);
      expect(ubicador.gps.hasListener, isFalse);
      expect(local.datos['u3_ubicacion_en_vivo'], contains('"mensaje":50'));
      await c.retomar(api, local: local, miId: 3);
      expect(c.compartiendo(50), isTrue);
      c.dispose();
    });

    test('sin permiso de ubicación no enciende el GPS', () async {
      ubicador.permisoDevuelto = PermisoUbicacion.denegado;
      final c = CompartirUbicacion(ubicador: ubicador, reloj: () => ahora);
      await c.empezar(api: api, local: local, miId: 3, conv: 5, mensajeId: 50, hasta: ahora.add(const Duration(hours: 1)), chat: 'Ana Pérez');
      expect(ubicador.avisos, isEmpty);
      c.dispose();
    });
  });

  group('La burbuja', () {
    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    setUp(() => Apariencia.instancia.reiniciar());

    Future<void> pintar(WidgetTester t, Mensaje m) async {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Burbuja(mensaje: m, api: api, esGrupo: false)))));
      await t.pump();
    }

    testWidgets('una ubicación: el mapa con su pin, la dirección y las coordenadas', (t) async {
      await pintar(t, Mensaje.fromJson(mensajeJson(id: 1, tipo: 'ubicacion', contenido: '{"lat":9.7457,"lng":-63.1832,"precision":12,"direccion":"Av. Bolívar, Maturín","vivo":false}')));
      expect(find.byType(BurbujaUbicacion), findsOneWidget);
      expect(find.byType(PinDeMapa), findsOneWidget);
      expect(find.byType(FondoDeMapa), findsOneWidget, reason: 'sin WebView, el mapa dibujado');
      expect(find.text('Av. Bolívar, Maturín'), findsOneWidget);
      expect(find.text('9.74570, -63.18320'), findsOneWidget);
      expect(find.text('© OpenStreetMap'), findsOneWidget);
    });

    testWidgets('el texto de respaldo se pinta como una ubicación (sin el enlace largo)', (t) async {
      await pintar(t, Mensaje.fromJson(mensajeJson(id: 2, contenido: textoDeRespaldo(9.75, -63.19, ''))));
      expect(find.byType(BurbujaUbicacion), findsOneWidget);
      expect(find.text('Ubicación'), findsOneWidget);
      expect(find.text('9.75000, -63.19000'), findsOneWidget);
      expect(find.textContaining('google.com'), findsNothing);
    });

    testWidgets('en tiempo real, mía y siguiendo: «actualizada hace 2 min», el anillo y «Detener»', (t) async {
      final ahora = DateTime.now();
      await pintar(
        t,
        Mensaje.fromJson(mensajeJson(
          id: 3,
          esMio: true,
          usuarioId: 3,
          tipo: 'ubicacion',
          contenido: jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 12)), actualizada: ahora.subtract(const Duration(minutes: 2)))),
        )),
      );
      expect(find.text('Ubicación en tiempo real'), findsOneWidget);
      expect(find.text('actualizada hace 2 min'), findsOneWidget);
      expect(find.byType(AnilloRestante), findsOneWidget);
      expect(find.text('12'), findsOneWidget, reason: 'los minutos que le quedan');
      expect(find.text('Detener'), findsOneWidget);
      await t.tap(find.text('Detener'));
      await t.pumpAndSettle();
      expect(find.text('¿Dejar de compartir tu ubicación?'), findsOneWidget);
      await t.tap(find.text('Seguir compartiendo'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('la de otro no lleva «Detener»; terminada, lo dice en gris y sin anillo', (t) async {
      final ahora = DateTime.now();
      await pintar(
        t,
        Mensaje.fromJson(mensajeJson(id: 4, tipo: 'ubicacion', contenido: jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 30)), actualizada: ahora)))),
      );
      expect(find.text('Detener'), findsNothing);
      expect(find.text('actualizada ahora mismo'), findsOneWidget);
      await pintar(
        t,
        Mensaje.fromJson(mensajeJson(
          id: 5,
          esMio: true,
          usuarioId: 3,
          tipo: 'ubicacion',
          contenido: jsonEncode(enVivoJson(hasta: ahora.subtract(const Duration(minutes: 1)), actualizada: ahora.subtract(const Duration(minutes: 16)))),
        )),
      );
      expect(find.text('La ubicación en tiempo real terminó'), findsOneWidget);
      expect(find.byType(AnilloRestante), findsNothing);
      expect(find.text('Detener'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('el movimiento que llega por el sondeo (`editados`) repinta la burbuja', (t) async {
      final ahora = DateTime.now();
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      e.alSondear({
        'mensajes': [mensajeJson(id: 7, tipo: 'ubicacion', contenido: jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 30)), actualizada: ahora.subtract(const Duration(minutes: 5)))))],
      });
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(listenable: e, builder: (context, _) => Burbuja(mensaje: e.mensajes.single, api: api, esGrupo: false)),
        ),
      ));
      expect(find.text('actualizada hace 5 min'), findsOneWidget);
      e.alSondear({
        'editados': [
          {'id': 7, 'contenido': jsonEncode(enVivoJson(hasta: ahora.add(const Duration(minutes: 30)), actualizada: ahora, lat: 9.75)), 'editado': false},
        ],
      });
      await t.pump();
      expect(find.text('actualizada ahora mismo'), findsOneWidget);
      expect(e.mensajes.single.editado, isFalse, reason: 'moverse no es «editado»');
      await t.pumpWidget(const SizedBox());
      e.dispose();
    });

    testWidgets('la cita de una ubicación dice «📍 Ubicación»', (t) async {
      await pintar(
        t,
        Mensaje.fromJson(mensajeJson(id: 8, contenido: 'Aquí estoy', respondeInfo: {'id': 1, 'autor': 'Ana Pérez', 'tipo': 'ubicacion', 'contenido': '{"lat":9.7,"lng":-63.1,"vivo":false}'})),
      );
      expect(find.text('📍 Ubicación'), findsOneWidget);
      await pintar(
        t,
        Mensaje.fromJson(mensajeJson(id: 9, contenido: 'Voy', respondeInfo: {'id': 2, 'autor': 'Ana Pérez', 'tipo': 'ubicacion', 'contenido': '{"lat":9.7,"lng":-63.1,"vivo":true'})),
      );
      expect(find.text('📍 Ubicación en tiempo real'), findsOneWidget, reason: 'aunque el servidor la cite cortada');
    });
  });

  group('El contrato con la página del mapa', () {
    test('la página trae lo que la app le pide, y carga MapLibre del servidor', () async {
      final html = await rootBundle.loadString('assets/mapa_ubicacion.html');
      for (final f in ['window.iniciar', 'window.irA', 'window.ponerYo', 'window.ponerPunto', 'window.ponerNoche', 'window.foto']) {
        expect(html, contains(f), reason: f);
      }
      expect(html, contains('window.Mapa.postMessage'), reason: 'el canal de la app se llama Mapa');
      expect(html, contains('src="vendor/maplibre/maplibre-gl.js"'), reason: 'relativo: sale del servidor (la URL base)');
      expect(html, contains('https://tiles.openfreemap.org/planet'));
      expect(html, contains('preserveDrawingBuffer: true'), reason: 'para la foto de la burbuja');
      for (final t in ["'lista'", "'cargado'", "'moviendo'", "'centro'", "'foto'"]) {
        expect(html, contains(t), reason: t);
      }
    });

    test('sin WebView (las pruebas) no hay foto del mapa: la burbuja se queda con el dibujado', () async {
      expect(await FotosDeMapa.instancia.foto(lat: 9.7, lng: -63.1, noche: false), isNull);
      expect(FotosDeMapa.clave(9.74561, -63.18342, 15, true, 240, 140), 'mapa_9_74561_m63_18342_15_0_n_240x140');
    });
  });

  group('Android', () {
    test('el manifiesto ya no quita los permisos de la galería y la música, y suma el acceso parcial de Android 14', () {
      final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      for (final p in ['READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO', 'READ_MEDIA_VISUAL_USER_SELECTED']) {
        expect(m, contains('<uses-permission android:name="android.permission.$p"/>'), reason: p);
      }
      expect(m, contains('<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>'));
      expect(m, isNot(contains('READ_MEDIA_IMAGES" tools:node="remove"')));
      expect(m, isNot(contains('MANAGE_EXTERNAL_STORAGE')), reason: 'nunca «todos los archivos»');
      expect(m, contains('FOREGROUND_SERVICE_LOCATION'), reason: 'el aviso fijo de la ubicación en tiempo real');
    });
  });

  group('Archivos', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('bajados_'));
    tearDown(() {
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('lo bajado del chat se lista con su nombre de verdad (no el de la caché), sin las miniaturas', () async {
      final api = Api(cliente: MockClient((r) async => http.Response.bytes([1, 2, 3, 4], 200, headers: {'content-type': 'application/pdf'})));
      final archivos = Archivos(api, carpeta: () async => tmp);
      await archivos.obtener(Adjunto(id: 31, nombre: 'Informe 1. Francisco Silva.pdf', mime: 'application/pdf', tamanio: 4, ext: 'pdf'));
      File('${tmp.path}/chat_adjuntos/32_mini.jpg').writeAsBytesSync([9, 9]);
      File('${tmp.path}/chat_adjuntos/40.xlsx').writeAsBytesSync([1]);
      final b = await archivos.bajados();
      expect(b.map((x) => x.nombre).toSet(), {'Informe 1. Francisco Silva.pdf', 'Archivo 40.xlsx'});
      expect(b.firstWhere((x) => x.nombre.startsWith('Informe')).mime, 'application/pdf');
      expect(b.firstWhere((x) => x.nombre.startsWith('Archivo')).mime, mimeDeNombre('x.xlsx'));
    });

    test('«como documento»: va así a `ajax/upload` y a la cola', () {
      final a = EnvioArchivo(ruta: '/x/DSC.jpg', nombre: 'DSC.jpg', mime: 'image/jpeg', comoDocumento: true);
      expect(a.tipo, 'documento');
      expect(camposDeSubida(conv: 5, envio: a, clienteUuid: 'u')['como_documento'], '1');
      expect(EnvioArchivo.fromJson(a.toJson()).comoDocumento, isTrue);
      expect(a.enRuta('/cola/u.jpg').comoDocumento, isTrue);
      final normal = EnvioArchivo(ruta: '/x/f.jpg', nombre: 'f.jpg', mime: 'image/jpeg');
      expect(normal.tipo, 'imagen');
      expect(camposDeSubida(conv: 5, envio: normal, clienteUuid: 'u').containsKey('como_documento'), isFalse);
      expect(tamanioLegible(55400), '54,1 KB');
      expect(tamanioLegible(5033165), '4,8 MB');
    });
  });

  group('De punta a punta, desde la conversación', () {
    final medios = MediosFalsos();
    final ubicadorAntes = Ubicador.instancia;
    final geoAntes = Geocodificador.instancia;
    final fuenteAntes = FuenteDeMedios.instancia;
    setUp(() {
      Ubicador.instancia = UbicadorFalso()..ultima = const Posicion(lat: 9.7457, lng: -63.1832, precision: 12);
      Geocodificador.instancia = GeoFalso();
      FuenteDeMedios.instancia = medios;
    });
    tearDown(() {
      Ubicador.instancia = ubicadorAntes;
      Geocodificador.instancia = geoAntes;
      FuenteDeMedios.instancia = fuenteAntes;
    });

    Future<List<http.Request>> mandarDesdeElChat(WidgetTester t, {required List<String> capacidades, bool archivos = true}) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final enviadas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/enviar')) {
          enviadas.add(r);
          return respuestaJson({'ok': true, 'mensaje': mensajeJson(id: 90, esMio: true, tipo: r.bodyFields['tipo']!, contenido: r.bodyFields['contenido']!)});
        }
        if (r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
        return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
      }));
      final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
      final app = AppEstado(api: api, almacen: AlmacenFalso(), archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))))
        ..arranque = Arranque.fromJson({
          'usuario': {'id': 3, 'nombre': 'Yo'},
          'permisos': {'enviar_archivos': archivos},
          'servidor': {'capacidades': capacidades},
        });
      await t.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: chats)],
        child: MaterialApp(home: ConversacionPantalla(conversacion: conv, chats: chats)),
      ));
      await t.pumpAndSettle();
      expect(find.byTooltip('Adjuntar'), findsOneWidget, reason: 'el 📎 sale aunque el rol no mande archivos');
      expect(find.byTooltip('Cámara'), archivos ? findsOneWidget : findsNothing);
      await t.tap(find.byTooltip('Adjuntar'));
      await t.pumpAndSettle();
      if (archivos) {
        await t.tap(find.byKey(const ValueKey('pestana_ubicacion')));
        await t.pumpAndSettle();
      } else {
        expect(find.byKey(const ValueKey('pestana_galeria')), findsNothing);
      }
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('ubicacion_enviar')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      chats.dispose();
      return enviadas;
    }

    testWidgets('a un servidor de hoy sale el texto de respaldo', (t) async {
      final r = await mandarDesdeElChat(t, capacidades: const []);
      expect(r.single.bodyFields['tipo'], 'texto');
      expect(r.single.bodyFields['contenido'], textoDeRespaldo(9.7457, -63.1832, 'Av. Bolívar, Maturín, Monagas'));
    });

    testWidgets('con la capacidad sale `tipo: ubicacion`; y un rol sin archivos también puede', (t) async {
      final r = await mandarDesdeElChat(t, capacidades: const ['ubicacion'], archivos: false);
      expect(r.single.bodyFields['tipo'], 'ubicacion');
      expect(jsonDecode(r.single.bodyFields['contenido']!)['direccion'], 'Av. Bolívar, Maturín, Monagas');
    });
  });
}
