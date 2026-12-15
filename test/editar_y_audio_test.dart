import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/estado/reproductor.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/caja_mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Lo del 27 oct 2026: editar un mensaje propio como WhatsApp (el contrato de `ajax/editar_mensaje` y del sondeo), la
/// onda de la nota de voz que avanza con lo que suena, y la descripción de la ficha del cobro legible de noche.
void main() {
  final conv = Conversacion.fromJson(conversacionJson(id: 5));

  Map<String, dynamic> mio({int id = 30, String contenido = 'Hola equipo', bool editable = true, int? hasta, String tipo = 'texto'}) =>
      mensajeJson(id: id, esMio: true, usuarioId: 3, contenido: contenido, tipo: tipo)
        ..['editable'] = editable
        ..['editable_hasta'] = hasta;

  group('Editar un mensaje', () {
    test('solo lo propio, de texto o foto, y dentro del plazo', () {
      final ahora = DateTime(2026, 10, 27, 12);
      final ms = ahora.millisecondsSinceEpoch;
      expect(Mensaje.fromJson(mio()).sePuedeEditar(ahora), isTrue, reason: 'nadie lo vio: sin límite');
      expect(Mensaje.fromJson(mio(hasta: ms + 60000)).sePuedeEditar(ahora), isTrue);
      expect(Mensaje.fromJson(mio(hasta: ms - 1)).sePuedeEditar(ahora), isFalse, reason: 'lo vieron hace más de 10 minutos');
      expect(Mensaje.fromJson(mio(editable: false)).sePuedeEditar(ahora), isFalse);
      expect(Mensaje.fromJson(mio(tipo: 'imagen', contenido: '')).sePuedeEditar(ahora), isTrue, reason: 'las fotos admiten agregar o editar su pie');
      expect(Mensaje.fromJson(mio(tipo: 'audio')).sePuedeEditar(ahora), isFalse);
      expect(Mensaje.fromJson(mio(tipo: 'video')).sePuedeEditar(ahora), isFalse);
      expect(Mensaje.fromJson(mensajeJson(id: 31)..['editable'] = true).sePuedeEditar(ahora), isFalse, reason: 'no es mío');
      final reenviado = mio(tipo: 'imagen')..['reenviado'] = true;
      expect(Mensaje.fromJson(reenviado).sePuedeEditar(ahora), isFalse);
    });

    test('guardar manda el texto nuevo y cambia la burbuja con lo que responde el servidor', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/ajax/mensajes')) {
          return respuestaJson({'ok': true, 'mensajes': [mio()], 'max_leido_id': 0, 'hay_mas': false, 'ediciones': 4});
        }
        if (r.url.path.endsWith('/ajax/editar_mensaje')) {
          return respuestaJson({
            'ok': true,
            'conversacion_id': 5,
            'mensaje': {'id': 30, 'contenido': 'Hola equipo, mañana a las 8', 'editado': true, 'editado_en': '2026-10-27 12:01:00', 'editable': true, 'editable_hasta': null},
          });
        }
        return respuestaJson({'ok': true});
      }));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      await e.cargar();
      expect(e.ediciones, 4, reason: 'el sondeo lo manda como «ed»');

      e.editar(e.mensajes.single);
      expect(e.editando?.id, 30);
      expect(await e.guardarEdicion('  Hola equipo, mañana a las 8  '), isNull);

      final p = pedidas.singleWhere((r) => r.url.path.endsWith('/ajax/editar_mensaje'));
      expect(p.bodyFields, {'mensaje_id': '30', 'contenido': 'Hola equipo, mañana a las 8'});
      expect(e.mensajes.single.contenido, 'Hola equipo, mañana a las 8');
      expect(e.mensajes.single.editado, isTrue);
      expect(e.editando, isNull);
    });

    test('si ya no se puede, el motivo del servidor llega a la pantalla y la edición sigue abierta', () async {
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/ajax/editar_mensaje')) {
          return respuestaJson({'error': 'Ya no se puede editar: lo vieron hace más de 10 minutos.'}, 422);
        }
        return respuestaJson({'ok': true, 'mensajes': [mio()], 'max_leido_id': 0, 'hay_mas': false});
      }));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      await e.cargar();
      e.editar(e.mensajes.single);
      expect(await e.guardarEdicion('Otro texto'), contains('10 minutos'));
      expect(e.editando, isNotNull);
      expect(e.mensajes.single.contenido, 'Hola equipo');
      expect(await e.guardarEdicion('   '), isNotNull, reason: 'vacío no se manda');
    });

    test('lo que otro editó llega en el sondeo y reemplaza la burbuja', () async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true, 'mensajes': [mensajeJson(id: 40, contenido: 'Precio: 10')], 'max_leido_id': 0, 'hay_mas': false})));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      await e.cargar();
      e.alSondear({
        'ediciones': 9,
        'mensajes': <Map<String, dynamic>>[],
        'editados': [
          {'id': 40, 'contenido': 'Precio: 12', 'editado': true, 'editado_en': '2026-10-27 12:05:00', 'editable': false, 'editable_hasta': null},
        ],
      });
      expect(e.ediciones, 9);
      expect(e.mensajes.single.contenido, 'Precio: 12');
      expect(e.mensajes.single.editado, isTrue);
    });

    testWidgets('la caja en modo edición: «Editar mensaje», el ✓ de guardar y sin adjuntos ni micrófono', (t) async {
      final m = Mensaje.fromJson(mio());
      var cancelado = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const Spacer(),
            CajaMensaje(
              controlador: TextEditingController(text: m.contenido),
              foco: FocusNode(),
              respondiendo: null,
              alCancelarRespuesta: () {},
              editando: m,
              alCancelarEdicion: () => cancelado = true,
              alEnviar: () {},
              panelEmojis: false,
              alCambiarPanel: (_) {},
              alAdjuntar: () {},
              alCamara: () {},
            ),
          ]),
        ),
      ));
      expect(find.text('Editar mensaje'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsNothing);
      expect(find.byTooltip('Adjuntar'), findsNothing);
      await t.tap(find.byTooltip('Cancelar'));
      expect(cancelado, isTrue);
    });

    test('editar el pie de una foto permite agregarlo y dejarlo vacío', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/ajax/mensajes')) {
          return respuestaJson({
            'ok': true,
            'mensajes': [mio(id: 35, tipo: 'imagen', contenido: '')],
            'max_leido_id': 0,
            'hay_mas': false,
            'ediciones': 0,
          });
        }
        final cuerpo = r.bodyFields['contenido'] ?? '';
        return respuestaJson({
          'ok': true,
          'conversacion_id': 5,
          'mensaje': {'id': 35, 'contenido': cuerpo, 'editado': true, 'editado_en': '2026-11-25 16:00:00', 'editable': true, 'editable_hasta': null},
        });
      }));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      await e.cargar();

      e.editar(e.mensajes.single);
      expect(await e.guardarEdicion('Soporte transferencia'), isNull);
      expect(e.mensajes.single.contenido, 'Soporte transferencia');
      expect(e.mensajes.single.editado, isTrue);

      e.editar(e.mensajes.single);
      expect(await e.guardarEdicion('   '), isNull, reason: 'en una foto sí se permite quitar el comentario');
      expect(e.mensajes.single.contenido, '');
      expect(pedidas.last.bodyFields, {'mensaje_id': '35', 'contenido': ''});
    });

    testWidgets('la caja al editar una foto dice «Editar pie de foto» y deja guardar incluso vacío', (t) async {
      final m = Mensaje.fromJson(mio(id: 36, tipo: 'imagen', contenido: ''));
      var guardado = false;
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const Spacer(),
            CajaMensaje(
              controlador: TextEditingController(text: ''),
              foco: FocusNode(),
              respondiendo: null,
              alCancelarRespuesta: () {},
              editando: m,
              alCancelarEdicion: () {},
              alEnviar: () => guardado = true,
              panelEmojis: false,
              alCambiarPanel: (_) {},
            ),
          ]),
        ),
      ));
      expect(find.text('Editar pie de foto'), findsOneWidget);
      expect(find.text('📷 Foto'), findsOneWidget);
      await t.tap(find.byIcon(Icons.check_rounded));
      expect(guardado, isTrue);
    });
  });

  group('La onda de la nota de voz', () {
    Mensaje nota({int? duracionMs = 42400}) => Mensaje.fromJson(mensajeJson(id: 50, tipo: 'audio', contenido: '', adjunto: {
          'id': 9,
          'nombre': 'voz.webm',
          'mime': 'audio/webm',
          'tamanio': 30000,
          'ext': 'webm',
          'duracion_ms': duracionMs,
        }));

    test('avanza con lo que suena aunque Android lea la duración del WebM de unos milisegundos', () {
      final r = ReproductorNotas(Archivos(Api(cliente: MockClient((_) async => respuestaJson({'ok': true})))));
      final m = nota();
      r.actual = m;
      r.duracion = const Duration(milliseconds: 20);
      r.posicion = const Duration(seconds: 3);
      expect(r.totalDe(m), const Duration(milliseconds: 42400));
      expect(r.fraccionDe(m), closeTo(3000 / 42400, 0.001), reason: 'antes salía 1: la onda llena desde el primer instante');
      r.dispose();
    });

    test('sin «duracion_ms» vale la del reproductor, pero no si es más corta de lo que ya sonó', () {
      final r = ReproductorNotas(Archivos(Api(cliente: MockClient((_) async => respuestaJson({'ok': true})))));
      final m = nota(duracionMs: null);
      r.actual = m;
      r.duracion = const Duration(seconds: 10);
      r.posicion = const Duration(seconds: 5);
      expect(r.fraccionDe(m), closeTo(0.5, 0.001));
      r.duracion = const Duration(milliseconds: 20);
      expect(r.fraccionDe(m), 0, reason: 'mejor vacía que llena: no se sabe cuánto dura');
      r.dispose();
    });

    test('velocidad independiente por nota y duracion real confiable llega al 100%', () async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
      final r = ReproductorNotas(Archivos(api));
      final m1 = nota();
      final m2 = Mensaje.fromJson(mensajeJson(id: 51, tipo: 'audio', contenido: '', adjunto: {
        'id': 10, 'nombre': 'voz2.webm', 'mime': 'audio/webm', 'tamanio': 18000, 'ext': 'webm', 'duracion_ms': 12000,
      }));
      await r.cambiarVelocidadDe(m1);
      expect(r.velocidadDe(m1), 1.5);
      expect(r.velocidadDe(m2), 1.0, reason: 'cambiar la velocidad de m1 no altera m2');
      await r.cambiarVelocidadDe(m1);
      expect(r.velocidadDe(m1), 2.0);
      await r.cambiarVelocidadDe(m1);
      expect(r.velocidadDe(m1), 1.0);

      // Si el audio real dura 10s y duracionMs decía 12s, usa 10s y llega a fraccionDe == 1.0 al terminar.
      r.actual = m2;
      r.duracion = const Duration(seconds: 10);
      r.posicion = const Duration(seconds: 10);
      expect(r.totalDe(m2), const Duration(seconds: 10));
      expect(r.fraccionDe(m2), 1.0);
      r.dispose();
    });

    testWidgets('tocar x1 en una ficha de audio cambia solo esa ficha y no las demás', (t) async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
      final r = ReproductorNotas(Archivos(api));
      final m50 = Mensaje.fromJson(mensajeJson(id: 50, tipo: 'audio', contenido: '', adjunto: {
        'id': 9, 'nombre': 'a1.webm', 'mime': 'audio/webm', 'tamanio': 1000, 'ext': 'webm', 'duracion_ms': 8000,
      }));
      final m51 = Mensaje.fromJson(mensajeJson(id: 51, tipo: 'audio', contenido: '', adjunto: {
        'id': 10, 'nombre': 'a2.webm', 'mime': 'audio/webm', 'tamanio': 1000, 'ext': 'webm', 'duracion_ms': 9000,
      }));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Burbuja(mensaje: m50, api: api, esGrupo: false, reproductor: r),
                Burbuja(mensaje: m51, api: api, esGrupo: false, reproductor: r),
              ],
            ),
          ),
        ),
      );
      expect(find.descendant(of: find.byKey(const ValueKey('vn_vel_50')), matching: find.text('1x')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('vn_vel_51')), matching: find.text('1x')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('vn_vel_50')));
      await t.pump();

      expect(find.descendant(of: find.byKey(const ValueKey('vn_vel_50')), matching: find.text('1,5x')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('vn_vel_51')), matching: find.text('1x')), findsOneWidget);
      r.dispose();
    });
  });

  group('La ficha del cobro', () {
    setUp(() => Apariencia.instancia.reiniciar());
    tearDown(() => Apariencia.instancia.reiniciar());

    test('el % del descuento se escribe como en la web', () {
      expect(porcentajeVe(15), '15 %');
      expect(porcentajeVe(12.5), '12,5 %');
      expect(porcentajeVe(100), '100 %');
      expect(listaDePorcentajes([5, 10]), '5 % y 10 %');
      expect(listaDePorcentajes([5, 0, 10, 12.5]), '5 %, 10 % y 12,5 %');
      expect(listaDePorcentajes([5, 10, 20, 8]), 'del 5 % al 20 %');
    });

    // Cada prueba con su número: la ficha guarda lo último que pidió de cada cobro, y con el mismo la segunda
    // pintaría lo de la primera.
    Map<String, dynamic> cobro(String clase, int id) => {
          'id': id,
          'existe': true,
          'clase': clase,
          'clase_label': clase == 'cobro' ? 'Cobro' : 'Descuento',
          'descuento_tipo': 'general',
          'descuento_pct': 15,
          'factura_total': 800,
          'estado': 'verificado',
          'estado_label': 'Verificado',
          'cliente': {'id': 5, 'nombre': 'Inversiones Delta'},
          'metodo_label': 'Pago móvil',
          'banco': 'Banesco',
          'monto_bs': 0,
          'tasa': 0,
          'total_usd': 120,
          'ref': '4471',
          'fecha_pago': '2026-10-26',
          'facturas': [
            {'numero': 'F-9', 'monto': 120},
          ],
          'reporto': {'id': 8, 'nombre': 'Luis Gómez'},
          'registrado_en': '2026-10-26 12:00:00',
          'verificado': {'por': 'Ana Ruiz', 'fecha': '2026-10-26 12:30:00', 'nota': ''},
          'procesado': null,
          'fotos': 0,
        };

    Future<void> pintar(WidgetTester t, Map<String, dynamic> s) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'cobros': {'${s['id']}': s}, 'puede_cxc2': false})));
      final ficha = FichaAccion.fromJson({'clave': 'cobro', 'entidad_tipo': 'cobro', 'entidad_id': s['id'], 'snapshot': s});
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3)))),
      ));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
    }

    testWidgets('de noche la descripción va en blanco', (t) async {
      Apariencia.instancia.ponerModo('nocturno');
      await pintar(t, cobro('cobro', 9056));
      final linea = t.widget<Text>(find.textContaining('Pago móvil a Banesco'));
      expect(linea.style?.color, pal.tinta2);
      expect(Paleta.contraste(linea.style!.color!, pal.tarjeta), greaterThan(10));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('el descuento dice qué % de la factura es', (t) async {
      await pintar(t, cobro('descuento', 9057));
      expect(find.textContaining('15 %', findRichText: true), findsOneWidget);
      expect(find.textContaining('de la factura (\$800,00)', findRichText: true), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('Actualización en sitio de fichas de pedido por editados', () {
    Map<String, dynamic> accionPedido({
      required int pedidoId,
      required String estado,
      required String estadoLabel,
      String factura = '',
      bool devSolicitada = false,
      String devEstadoLabel = '',
      bool inhabilitada = false,
    }) =>
        {
          'clave': 'pedido',
          'entidad_tipo': 'pedido',
          'entidad_id': pedidoId,
          'snapshot': {
            'pedido_id': pedidoId,
            'folio': 'PV-$pedidoId',
            'estado': estado,
            'estado_label': estadoLabel,
            'cliente': 'Ferretería Los Andes',
            'ubicacion': 'Caracas',
            'vendedor': 'Carlos',
            'total': 450.5,
            'items_count': 3,
            if (factura.isNotEmpty) 'factura': factura,
            'devolucion_solicitada': devSolicitada,
            if (devSolicitada) 'devolucion': {'id': 91, 'estado': 'solicitada', 'estado_label': devEstadoLabel},
            'inhabilitada': inhabilitada,
          },
        };

    test('Mensaje.conEdicion actualiza accion si viene y conserva la anterior si se omite', () {
      final original = Mensaje.fromJson(
        mensajeJson(
          id: 100,
          tipo: 'accion',
          contenido: '{"folio":"PV-50"}',
          accion: accionPedido(pedidoId: 50, estado: 'pending_auth', estadoLabel: 'Por autorizar'),
        ),
      );

      final textoSinAccion = original.conEdicion({'id': 100, 'contenido': 'Solo texto', 'editado': true});
      expect(textoSinAccion.accion?.snapshot['estado'], 'pending_auth');
      expect(textoSinAccion.editado, isTrue);

      final fichaActualizada = original.conEdicion({
        'id': 100,
        'contenido': '{"folio":"PV-50","estado":"facturado"}',
        'editado': false,
        'accion': accionPedido(
          pedidoId: 50,
          estado: 'invoiced',
          estadoLabel: 'Facturado',
          factura: 'FAC-8821',
          devSolicitada: true,
          devEstadoLabel: 'Devolución en espera',
        ),
      });
      expect(fichaActualizada.editado, isFalse);
      expect(fichaActualizada.accion?.clave, 'pedido');
      expect(fichaActualizada.accion?.entidadId, 50);
      expect(fichaActualizada.accion?.snapshot['estado_label'], 'Facturado');
      expect(fichaActualizada.accion?.snapshot['factura'], 'FAC-8821');
      expect(fichaActualizada.accion?.snapshot['devolucion_solicitada'], isTrue);
    });

    test('alSondear / aplicarEdiciones repinta en sitio, actualiza índice vigente, caché SQLite y /ajax/pedido', () async {
      final local = AlmacenEnMemoria();
      final cache = CacheOffline(local, usuarioId: () => 3);
      var versionServidorPedido = 1;
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/ajax/mensajes')) {
            return respuestaJson({
              'ok': true,
              'mensajes': [
                mensajeJson(
                  id: 210,
                  tipo: 'accion',
                  contenido: '{"folio":"PV-77"}',
                  accion: accionPedido(pedidoId: 77, estado: 'pending_auth', estadoLabel: 'Por autorizar'),
                ),
              ],
              'max_leido_id': 0,
              'hay_mas': false,
              'ediciones': 10,
            });
          }
          if (r.url.path.endsWith('/ajax/pedido')) {
            return respuestaJson({
              'ok': true,
              'puede_ver': true,
              'pedido': {
                'pedido_id': 77,
                'folio': 'PV-77',
                'estado_label': versionServidorPedido == 1 ? 'Por autorizar' : 'Facturado',
                'factura': versionServidorPedido == 1 ? '' : 'F-900',
              },
            });
          }
          return respuestaJson({'ok': true});
        }),
      )..cacheOffline = cache;

      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo', local: local, precalentarFichas: true);
      await e.cargar();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(e.ultimoMensajeDePedido(77)?.mensajeId, 210);
      expect(e.ultimoMensajeDePedido(77)?.estadoLabel, 'Por autorizar');
      final detalleAntes = await cache.leer('/ajax/pedido', {'mensaje_id': '210'});
      expect(detalleAntes?.datos['pedido']?['estado_label'], 'Por autorizar');

      // Llega actualización en sitio de la misma ficha en editados con editado: false.
      versionServidorPedido = 2;
      e.alSondear({
        'ediciones': 11,
        'mensajes': <Map<String, dynamic>>[],
        'editados': [
          {
            'id': 210,
            'contenido': '{"folio":"PV-77","estado":"invoiced"}',
            'editado': false,
            'accion': accionPedido(
              pedidoId: 77,
              estado: 'invoiced',
              estadoLabel: 'Facturado',
              factura: 'F-900',
              devSolicitada: true,
              devEstadoLabel: 'Por revisar almacén',
            ),
          },
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 120));

      expect(e.ediciones, 11);
      expect(e.mensajes.single.editado, isFalse);
      expect(e.mensajes.single.accion?.snapshot['estado_label'], 'Facturado');
      expect(e.mensajes.single.accion?.snapshot['factura'], 'F-900');
      expect(e.ultimoMensajeDePedido(77)?.estadoLabel, 'Facturado');

      // El detalle cacheado en /ajax/pedido también se refrescó en segundo plano.
      final detalleDespues = await cache.leer('/ajax/pedido', {'mensaje_id': '210'});
      expect(detalleDespues?.datos['pedido']?['estado_label'], 'Facturado');
      expect(detalleDespues?.datos['pedido']?['factura'], 'F-900');

      // Reabrir la conversación sin red lee desde caché offline la ficha ya actualizada.
      final apiOffline = Api(
        cliente: MockClient((_) async => throw const SocketException('Sin red')),
      );
      final eReabierto = ConversacionEstado(apiOffline, conv, miId: 3, miNombre: 'Yo', local: local);
      await eReabierto.cargar();
      expect(eReabierto.mensajes.single.accion?.snapshot['estado_label'], 'Facturado');
      expect(eReabierto.mensajes.single.accion?.snapshot['factura'], 'F-900');
      expect(eReabierto.mensajes.single.accion?.snapshot['devolucion_solicitada'], isTrue);
      expect(eReabierto.ultimoMensajeDePedido(77)?.estadoLabel, 'Facturado');

      e.dispose();
      eReabierto.dispose();
    });

    testWidgets('TarjetaFicha muestra pedido actualizado en sitio y conserva compatibilidad con fichas viejas inhabilitadas',
        (t) async {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
      final e = ConversacionEstado(api, conv, miId: 3, miNombre: 'Yo');
      e.mensajes.add(
        Mensaje.fromJson(
          mensajeJson(
            id: 301,
            tipo: 'accion',
            contenido: '{"folio":"PV-88"}',
            accion: accionPedido(pedidoId: 88, estado: 'pending_auth', estadoLabel: 'Por autorizar'),
          ),
        ),
      );
      e.aplicarEdiciones([
        {
          'id': 301,
          'contenido': '{"folio":"PV-88","estado":"invoiced"}',
          'editado': false,
          'accion': accionPedido(
            pedidoId: 88,
            estado: 'invoiced',
            estadoLabel: 'Facturado',
            factura: 'FAC-777',
            devSolicitada: true,
            devEstadoLabel: 'Devolución en proceso',
          ),
        },
      ]);

      final fichaActualizada = e.mensajes.single.accion!;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TarjetaFicha(
                    ficha: fichaActualizada,
                    contexto: ContextoFicha(
                      api: api,
                      mensajeId: 301,
                      miId: 3,
                      ultimoMensajeDePedido: e.ultimoMensajeDePedido,
                    ),
                  ),
                  TarjetaFicha(
                    ficha: FichaAccion.fromJson(
                      accionPedido(
                        pedidoId: 89,
                        estado: 'pending_auth',
                        estadoLabel: 'Por autorizar',
                        inhabilitada: true,
                      ),
                    ),
                    contexto: ContextoFicha(api: api, mensajeId: 299, miId: 3),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pump();

      expect(find.textContaining('ESTADO: FACTURADO'), findsOneWidget);
      expect(find.textContaining('Factura #FAC-777'), findsOneWidget);
      expect(find.textContaining('Devolución en proceso'), findsOneWidget);
      expect(find.text('🔒 FICHA INHABILITADA'), findsOneWidget, reason: 'solo la ficha vieja inhabilitada');
      e.dispose();
    });
  });
}
