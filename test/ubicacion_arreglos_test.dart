import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/ubicador.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/ubicacion.dart';
import 'package:chat_ghm/pantallas/ubicacion.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/mapa_ubicacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'adjuntar_apoyo.dart';
import 'apoyo.dart';

/// Lo que encontró la revisión del mapa de la ubicación (14 nov 2026, hallazgos 11 a 14): cada caso, con lo que tiene
/// que pasar.
void main() {
  final ubicadorAntes = Ubicador.instancia;
  final geoAntes = Geocodificador.instancia;
  final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
  const punto = '{"lat":9.7457,"lng":-63.1832,"direccion":"Av. Bolívar","vivo":false}';

  setUp(() {
    Apariencia.instancia.reiniciar();
    Ubicador.instancia = UbicadorFalso()..ultima = const Posicion(lat: 9.7457, lng: -63.1832, precision: 12);
    Geocodificador.instancia = GeoFalso();
  });

  tearDown(() {
    Ubicador.instancia = ubicadorAntes;
    Geocodificador.instancia = geoAntes;
  });

  // ── 11: las fotos del mapa ──────────────────────────────────────────────────────────────────────────────────────────
  group('11: un fallo al cargar maplibre-gl.js no apaga las fotos del mapa', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fotos_mapa_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('«sinmapa» es pasajero: tras dos seguidas descansa dos minutos y vuelve a intentarlo', () async {
      var ahora = DateTime(2026, 11, 14, 10);
      var conMapa = false;
      final paginas = <PaginaFalsa>[];
      final fotos = FotosDeMapa.deMentira(
        carpeta: dir,
        reloj: () => ahora,
        crearPagina: (alMensaje) {
          final p = PaginaFalsa(alMensaje, conMapa: conMapa);
          paginas.add(p);
          return p;
        },
      );
      Future<File?> pedir() => fotos.foto(lat: 9.7457, lng: -63.1832, noche: false);
      expect(await pedir(), isNull, reason: 'el anti-bots no dejó bajar maplibre-gl.js');
      expect(await pedir(), isNull);
      expect(paginas.length, 2, reason: 'lo volvió a intentar: no quedó apagado por toda la sesión');
      expect(await pedir(), isNull);
      expect(paginas.length, 2, reason: 'dos seguidas: descansa dos minutos');
      ahora = ahora.add(const Duration(minutes: 3));
      conMapa = true;
      final f = await pedir();
      expect(f, isNotNull, reason: 'pasada la pausa, con red, la foto sale');
      expect(f!.readAsBytesSync(), PaginaFalsa.png);
      expect(paginas.length, 3);
    });

    test('sin WebView (el teléfono no lo tiene) ya no se intenta en la sesión', () async {
      var intentos = 0;
      final fotos = FotosDeMapa.deMentira(
        carpeta: dir,
        crearPagina: (_) {
          intentos++;
          throw StateError('sin WebView');
        },
      );
      expect(await fotos.foto(lat: 9.7, lng: -63.1, noche: false), isNull);
      expect(await fotos.foto(lat: 9.8, lng: -63.2, noche: true), isNull);
      expect(intentos, 1);
    });

    testWidgets('si la foto no salió, la burbuja la vuelve a pedir después (no se rinde)', (t) async {
      final fotos = FotosQueNoSalen();
      final antes = FotosDeMapa.instancia;
      FotosDeMapa.instancia = fotos;
      addTearDown(() => FotosDeMapa.instancia = antes);
      final m = Mensaje.fromJson(mensajeJson(id: 9, tipo: 'ubicacion', contenido: punto));
      final otroDibujo = ValueNotifier(0);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: otroDibujo,
            builder: (context, n, _) => Burbuja(mensaje: m, api: api, esGrupo: false),
          ),
        ),
      ));
      await t.pump();
      expect(fotos.pedidas, 1);
      // Llega otro mensaje, se desliza la lista: la burbuja se vuelve a dibujar y la pide otra vez.
      otroDibujo.value++;
      await t.pump();
      expect(fotos.pedidas, 2);
    });
  });

  // ── 12: el crédito de OpenStreetMap ─────────────────────────────────────────────────────────────────────────────────
  group('12: el crédito de OpenStreetMap se ve siempre', () {
    test('la página lo pone desplegado y, en la pantalla del mapa, arriba a la derecha y bajo la barra', () {
      final html = File('assets/mapa_ubicacion.html').readAsStringSync();
      expect(html, contains('AttributionControl({ compact: false })'));
      expect(html, isNot(contains('compact: true')), reason: 'plegado no se ve hasta tocar la «i»');
      expect(html, contains("arriba ? 'top-right' : 'bottom-left'"));
      expect(html, contains('o.margenArriba'));
      const ver = MapaUbicacion(lat: 9.7, lng: -63.1, modo: ModoMapa.ver, margenArriba: 32);
      expect(opcionesDelMapa(ver, noche: false, quieto: false)['margenArriba'], 32);
      expect(opcionesDelMapa(const MapaUbicacion(lat: 9.7, lng: -63.1), noche: false, quieto: false).containsKey('margenArriba'), isFalse);
    });

    testWidgets('la pantalla del mapa le da el margen de la barra del teléfono', (t) async {
      final m = Mensaje.fromJson(mensajeJson(id: 9, tipo: 'ubicacion', contenido: punto));
      await t.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(padding: const EdgeInsets.only(top: 24, bottom: 16)),
            child: UbicacionPantalla(mensaje: m),
          ),
        ),
      ));
      await t.pump();
      expect(t.widget<MapaUbicacion>(find.byType(MapaUbicacion)).margenArriba, 32, reason: 'la barra (24) y 8 más, a la altura de «Volver»');
    });
  });

  // ── 13 y 14: la burbuja ─────────────────────────────────────────────────────────────────────────────────────────────
  group('La burbuja de una ubicación', () {
    testWidgets('13: la cita de lo que se acaba de mandar dice «en tiempo real»', (t) async {
      final m = Mensaje.fromJson(mensajeJson(
        id: 8,
        contenido: 'Voy',
        respondeInfo: {'id': 2, 'autor': 'Ana Pérez', 'tipo': 'ubicacion', 'contenido': resumenDeUbicacion(vivo: true)},
      ));
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Burbuja(mensaje: m, api: api, esGrupo: false))));
      expect(find.text('📍 Ubicación en tiempo real'), findsOneWidget);
      expect(esUbicacionEnVivo(resumenDeUbicacion(vivo: false)), isFalse, reason: 'la de un punto sigue siendo «Ubicación»');
    });

    testWidgets('14: tocar el mapa de una que no salió la reintenta (no abre el mapa)', (t) async {
      for (final estado in [EstadoEnvio.fallido, EstadoEnvio.enCola]) {
        final m = Mensaje.provisional(
          idLocal: -1,
          usuarioId: 3,
          autorNombre: 'Yo',
          contenido: punto,
          clienteUuid: 'u',
          tipo: 'ubicacion',
        )..estado = estado;
        var reintentos = 0;
        await t.pumpWidget(MaterialApp(
          home: Scaffold(body: Burbuja(mensaje: m, api: api, esGrupo: false, alReintentar: (_) => reintentos++)),
        ));
        // En el mapa, fuera del pin del centro.
        await t.tapAt(t.getTopLeft(find.byType(FondoDeMapa)) + const Offset(24, 24));
        await t.pumpAndSettle();
        expect(reintentos, 1, reason: '$estado');
        expect(find.byType(UbicacionPantalla), findsNothing, reason: '$estado');
      }
    });
  });
}

/// La página del mapa de mentira: al cargar dice «lista» o, sin `maplibre-gl.js`, «sinmapa»; a cada `foto(…)` contesta
/// con un PNG.
class PaginaFalsa implements PaginaDeFotos {
  PaginaFalsa(this.alMensaje, {required this.conMapa});

  static const png = [137, 80, 78, 71, 13, 10, 26, 10];

  final void Function(String mensaje) alMensaje;
  final bool conMapa;

  @override
  WebViewController? get web => null;

  @override
  Future<void> preparar() async {}

  @override
  Future<void> cargar() async {
    scheduleMicrotask(() => alMensaje(jsonEncode({'tipo': conMapa ? 'lista' : 'sinmapa'})));
  }

  @override
  Future<void> correr(String js) async {
    final m = RegExp(r'^foto\((.*)\)$').firstMatch(js);
    if (m == null) return;
    final id = (jsonDecode(m.group(1)!) as Map)['id'];
    scheduleMicrotask(() => alMensaje(jsonEncode({'tipo': 'foto', 'id': id, 'datos': 'data:image/png;base64,${base64Encode(png)}'})));
  }
}

/// Unas fotos del mapa que nunca salen (sin red): cuentan cuántas veces se pidieron.
class FotosQueNoSalen extends FotosDeMapa {
  FotosQueNoSalen() : super.deMentira(crearPagina: (_) => throw StateError('sin WebView'), carpeta: Directory.systemTemp);

  var pedidas = 0;

  @override
  File? yaHecha({required double lat, required double lng, double zoom = 15, required bool noche, int ancho = 240, int alto = 140}) => null;

  @override
  Future<File?> foto({required double lat, required double lng, double zoom = 15, required bool noche, int ancho = 240, int alto = 140}) async {
    pedidas++;
    return null;
  }
}
