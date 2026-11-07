import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/estado/comentarios_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// La ficha de un pedido, como la arma `PedidosChat::snapshot`.
Map<String, dynamic> pedidoSnap({String estado = 'processed', int paso = 3, bool denegado = false}) => {
      'tipo': 'pedido',
      'pedido_id': 77,
      'folio': 'PED-0077',
      'cliente': 'Ferretería El Tornillo',
      'ubicacion': 'GHM OIL',
      'total': 150.5,
      'subtotal': 150.5,
      'items_count': 3,
      'primer_item': 'Aceite 20W50',
      'estado': estado,
      'estado_label': 'Facturado',
      'paso': paso,
      'denegado': denegado,
      'vendedor': 'Ana Pérez',
      'fecha': '22/10/2026 09:30',
      'ultimo': {'label': 'Facturado', 'usuario': 'Caja 1', 'fecha': '22/10 09:40', 'notas': ''},
      'lineas': [
        {'producto': 'Aceite 20W50', 'cantidad': 2, 'unidad': 'Und', 'precio': 50, 'subtotal': 100, 'imagen': null},
      ],
      'historial': [
        {'label': 'Pedido solicitado', 'usuario': 'Ana Pérez', 'fecha': '22/10 09:30', 'notas': ''},
      ],
    };

FichaAccion ficha(String tipo, Map<String, dynamic> snap, {int id = 0, String clave = ''}) =>
    FichaAccion(clave: clave.isEmpty ? tipo : clave, entidadTipo: tipo, entidadId: id, snapshot: snap);

Widget enPantalla(Widget hijo) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: hijo))));

void main() {
  group('El tipo de cada ficha, como la web', () {
    test('el aviso de asistencia va antes que el resto de asistencia y lo demás es un trámite', () {
      expect(tipoDeFicha(ficha('asistencia_aviso', {}, clave: 'aviso_asistencia')), TipoFicha.avisoAsistencia);
      expect(tipoDeFicha(ficha('asistencia', {}, clave: 'aviso_asistencia')), TipoFicha.asistencia);
      expect(tipoDeFicha(ficha('asistencia_autorizacion', {})), TipoFicha.asistencia);
      expect(tipoDeFicha(ficha('cotizacion', {})), TipoFicha.cotizacion);
      expect(tipoDeFicha(ficha('', {}, clave: 'egreso_tarjeta')), TipoFicha.tramite);
      expect(tipoDeFicha(ficha('solicitud_pago', {})), TipoFicha.tramite);
      expect(tipoDeFicha(ficha('', {}, clave: 'pedido')), TipoFicha.pedido);
    });

    test('solo las de las Reglas de notificación tienen conversación de comentarios', () {
      final cobro = comentariosDe(ficha('cobro', {'id': 31, 'cliente': {'nombre': 'Inversiones Delta'}}));
      expect(cobro, isNotNull);
      expect(cobro!.tipo, 'cobro');
      expect(cobro.id, 31);
      expect(cobro.titulo, 'Cobro #31 · Inversiones Delta');
      expect(comentariosDe(ficha('pedido', pedidoSnap(), id: 77))?.titulo, 'Pedido PED-0077');
      expect(comentariosDe(ficha('asistencia_autorizacion', {'id': 4, 'colaborador': 'Lionel', 'fecha': '22/10'}))?.tipo, 'asistencia_autorizacion');
      expect(comentariosDe(ficha('presupuesto', {'titulo': 'X'}, id: 9)), isNull);
      expect(comentariosDe(ficha('visita', {}, id: 9)), isNull);
    });

    test('el estado del pedido: denegado manda sobre el estado', () {
      expect(estadoDePedido({'estado': 'ordered', 'estado_label': 'Autorizado'}).icono, '✅');
      final d = estadoDePedido({'estado': 'draft', 'denegado': true, 'estado_label': 'Denegado'});
      expect(d.icono, '⛔');
      expect(d.texto, 'Denegado');
      expect(estadoDeTramite('EJECUTADO').texto, '✓ PROCESADO');
    });

    test('los formatos de la web', () {
      expect(fechaErp('2026-10-22 16:05:00'), '22/10/2026 • 4:05 p. m.');
      expect(fechaErp('2026-10-22 00:30:00'), '22/10/2026 • 12:30 a. m.');
      expect(fechaErp('2026-10-22'), '22/10/2026');
      expect(fechaErp('ayer'), 'ayer');
      expect(formatoEntero(1234567), '1.234.567');
      expect(formatoEntero(-1500), '-1.500');
      expect(cantidad(2.5), '2,5');
      expect(cantidad(4), '4');
      expect(usd('150.5'), '\$150,50');
      expect(urlDelSitio('/uploads/img/a.jpg'), '$servidor/uploads/img/a.jpg');
      expect(urlDelSitio('uploads/sigeh/v.jpg'), '$servidor/uploads/sigeh/v.jpg');
      expect(urlDelSitio('https://x.com/a'), 'https://x.com/a');
      expect(folioDeTramite(ficha('solicitud_pago', {}, id: 14), ''), '#SOL-0014');
      expect(folioDeTramite(ficha('egreso', {}, id: 3), 'registrando el egreso `#EGR-0099`'), '#EGR-0099');
      expect(urlFotoRrhh('/uploads/sigeh/asistencia/2026/a.jpg'), '$apiBase/rrhh/uploads/sigeh/asistencia/2026/a.jpg');
    });
  });

  group('La API para las fichas', () {
    test('los controladores del sistema dicen que no con un 200 y su msg', () {
      expect(() => exigirExito({'success': 0, 'msg': 'Faltan 2 producto(s)'}), throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'Faltan 2 producto(s)')));
      expect(() => exigirExito({'ok': false, 'error': 'No'}), throwsA(isA<ApiError>()));
      expect(exigirExito({'success': true, 'id': 3})['id'], 3);
      expect(exigirExito({'datos': 1})['datos'], 1);
    });

    test('cada petición lleva X-Requested-With (los pasos del pedido no entran sin ella)', () {
      expect(Api().cabeceras['X-Requested-With'], 'XMLHttpRequest');
    });

    test('un 4xx con msg da ese texto', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'msg': 'Ese hilo no es tuyo.'}, 403)));
      expect(() => api.post('/avisos/hilo/9/comentar', {'texto': 'x'}), throwsA(isA<ApiError>().having((e) => e.mensaje, 'mensaje', 'Ese hilo no es tuyo.')));
    });

    test('las fotos van como fotos[] repetido, como el FormData de la web', () async {
      late http.Request pedido;
      final api = Api(cliente: MockClient((r) async {
        pedido = r;
        return respuestaJson({'success': 1, 'msg': 'Pedido apartado.'});
      }));
      final carpeta = Directory.systemTemp.createTempSync('fase5');
      final a = File('${carpeta.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
      final b = File('${carpeta.path}/b.jpg')..writeAsBytesSync([4, 5]);
      final r = await api.enviarConFotos('/mi-panel/proceso/77/apartar', campos: {'confirmar': '1'}, fotos: [a, b]);
      expect(r['msg'], 'Pedido apartado.');
      final cuerpo = latin1.decode(pedido.bodyBytes);
      expect(pedido.headers['content-type'], startsWith('multipart/form-data'));
      expect('name="fotos[]"'.allMatches(cuerpo).length, 2);
      expect(cuerpo, contains('name="confirmar"'));
      carpeta.deleteSync(recursive: true);
    });
  });

  group('Los comentarios', () {
    test('se pregunta por lotes qué fichas tienen conversación', () async {
      final pedidos = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        return respuestaJson({
          'success': true,
          'ids': [77],
          'conteos': {'77': 3},
          'sin_leer': {'77': 1},
          'autores': {
            '77': [
              {'id': 5, 'nombre': 'Luis Gómez'},
            ],
          },
        });
      }));
      final c = ComentariosEstado(api);
      c.ver([(tipo: 'pedido', id: 77), (tipo: 'pedido', id: 78)]);
      await c.repasar();
      expect(pedidos.single.url.path, endsWith('/avisos/mios/pedido'));
      expect(pedidos.single.bodyFields, {'ids[0]': '77', 'ids[1]': '78'});
      expect(c.de('pedido', 77)?.conteo, 3);
      expect(c.de('pedido', 77)?.sinLeer, 1);
      expect(c.de('pedido', 77)?.autores.single.nombre, 'Luis Gómez');
      expect(c.de('pedido', 78), isNull, reason: 'sin conversación no hay botón');
      c.dispose();
    });

    test('el primer comentario de un pedido abre su conversación (hilo 0 + pedido_id)', () async {
      var conHilo = false;
      final enviados = <Map<String, String>>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST' && r.url.path.endsWith('/comentar')) {
          enviados.add(r.bodyFields);
          conHilo = true;
          return respuestaJson({'success': true, 'id': 1, 'avisados': 0});
        }
        if (r.method == 'POST' && r.url.path.endsWith('/reaccionar')) {
          return respuestaJson({'success': true, 'emoji': '👍'});
        }
        return respuestaJson({
          'success': true,
          'yo': 3,
          'documento': {'tipo': 'pedido', 'id': 77, 'ficha': pedidoSnap(), 'link': '', 'titulo': 'Pedido PED-0077', 'conv': 40},
          'hilos': conHilo
              ? [
                  {
                    'id': 6,
                    'regla_id': 0,
                    'regla': '',
                    'comentarios': [
                      {'id': 1, 'user_id': 3, 'autor': 'Yo Mismo', 'texto': '¿Cuándo sale?', 'fecha': '2026-10-22 10:00:00', 'fotos': [], 'responde_a': 0, 'cita': null, 'reacciones': [], 'quienes': [], 'mias': null},
                    ],
                    'hay_mas': false,
                  },
                ]
              : [],
        });
      }));
      final h = HiloEstado(api: api, tipo: 'pedido', entidad: 77);
      await h.cargar();
      expect(h.hilo, 0);
      expect(h.ficha?['folio'], 'PED-0077');
      expect(h.convPropia, 40);
      final error = await h.comentar('¿Cuándo sale?', miNombre: 'Yo Mismo');
      expect(error, isNull);
      expect(enviados.single['pedido_id'], '77');
      expect(enviados.single['texto'], '¿Cuándo sale?');
      expect(h.hilo, 6);
      expect(h.comentarios.single.texto, '¿Cuándo sale?');
      expect(await h.reaccionar(h.comentarios.single, '👍'), isNull);
      expect(h.comentarios.single.mia, '👍');
      expect(h.comentarios.single.reacciones['👍'], 1);
      h.dispose();
    });

    test('sin conversación, fuera de un pedido no se puede comentar', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': true, 'yo': 3, 'documento': {'tipo': 'observacion', 'id': 2, 'ficha': null}, 'hilos': []})));
      final h = HiloEstado(api: api, tipo: 'observacion', entidad: 2);
      await h.cargar();
      expect(await h.comentar('Hola', miNombre: 'Yo'), 'Ya no formas parte de ninguna conversación sobre este documento.');
      h.dispose();
    });
  });

  group('Las tarjetas del chat', () {
    testWidgets('el pedido: folio, el paso en el que va, el cliente y el total', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(ficha: ficha('pedido', pedidoSnap(), id: 77), contexto: ContextoFicha(api: Api(), mensajeId: 5))));
      expect(find.text('PED-0077'), findsOneWidget);
      expect(find.text('Paso 4 de 8 · Facturado'), findsOneWidget, reason: 'sin `paso_v2`, el de siete se corre uno desde Facturado');
      expect(find.text('🏢 Ferretería El Tornillo'), findsOneWidget);
      expect(find.text('\$150,50'), findsOneWidget);
      expect(find.text('3 ítems'), findsOneWidget);
      expect(find.text('📦 Ver pedido y gestionar ↗'), findsOneWidget);
      expect(find.textContaining('Comentar'), findsNothing, reason: 'sin saber si hay conversación, no hay botón');
    });

    testWidgets('el botón de comentarios sale cuando hay conversación, con los nuevos en naranja', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({
            'success': true,
            'ids': [77],
            'conteos': {'77': 3},
            'sin_leer': {'77': 1},
            'autores': [],
          })));
      final com = ComentariosEstado(api);
      await tester.pumpWidget(enPantalla(TarjetaFicha(ficha: ficha('pedido', pedidoSnap(), id: 77), contexto: ContextoFicha(api: api, mensajeId: 5, comentarios: com))));
      com.ver([(tipo: 'pedido', id: 77)]);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('3 comentarios'), findsOneWidget);
      expect(find.text('1 nuevo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      com.dispose();
    });

    testWidgets('denegado: el primer paso en rojo y «Denegado»', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(ficha: ficha('pedido', pedidoSnap(estado: 'draft', paso: 0, denegado: true), id: 77), contexto: ContextoFicha(api: Api()))));
      expect(find.text('⛔ Denegado'), findsOneWidget);
    });

    testWidgets('la observación: la prioridad arriba, el tipo y el texto', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(
        ficha: ficha('observacion', {
          'id': 12,
          'tipo': 'Mantenimiento',
          'categoria': 'Electricidad',
          'prioridad': 'alta',
          'prioridad_label': 'Alta',
          'descripcion': 'Se fue la luz en el depósito',
          'autor': 'Pedro',
          'origen': 'Tienda Centro',
          'fecha': '2026-10-22 08:10',
          'fotos': [],
        }),
        contexto: ContextoFicha(api: Api()),
      )));
      expect(find.text('🔴 ALTA'), findsOneWidget);
      expect(find.text('Mantenimiento · Electricidad'), findsOneWidget);
      expect(find.text('Se fue la luz en el depósito'), findsOneWidget);
    });

    testWidgets('el aviso de asistencia: el nombre delante y lo que pasa', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(
        ficha: ficha('asistencia_aviso', {
          'id': 9,
          'titulo': 'Aviso: llega tarde',
          'colaborador': 'Lionel Urrieta',
          'linea': 'Lionel Urrieta llega tarde (≈ 8:30) · caso transporte',
          'aviso_tipo': 'retraso',
          'estado_clave': 'pendiente',
          'sub': 'Vendedor · jueves 22',
          'origen': 'Lo avisó él mismo desde el chat',
          'para_trabajador': false,
          'relato': 'esto no debe salir',
        }, clave: 'aviso_asistencia'),
        contexto: ContextoFicha(api: Api()),
      )));
      expect(find.text('🕒 Aviso: llega tarde'), findsOneWidget);
      expect(find.text('Lionel Urrieta — llega tarde (≈ 8:30) · caso transporte'), findsOneWidget);
      expect(find.textContaining('esto no debe salir'), findsNothing, reason: 'el relato solo lo ve el propio trabajador');
      expect(find.text('Ver mi aviso  ›'), findsNothing);
    });

    testWidgets('el cierre de caja: las tres cifras y la caja', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(
        ficha: ficha('cierre_caja', {
          'formato': 'evento',
          'id': 55,
          'titulo': 'Caja guardada',
          'emoji': '💾',
          'color_cab': '#1d4ed8',
          'tiendas': 'Tienda Centro',
          'cajero': 'Caja 1',
          'dia': 'jueves',
          'fecha': '22/10/2026',
          'operaciones': '1.200,00',
          'total': '1.180,00',
          'diferencia': '-20,00',
          'color': 'mal',
          'estado': 'Abierto',
          'cajas': [
            {'tienda': 'Tienda Centro', 'numero': 1, 'guardada': true, 'cobrado': '1.180,00', 'esta': true},
          ],
          'quien': 'Ana',
          'cuando': '22/10 18:00',
        }),
        contexto: ContextoFicha(api: Api()),
      )));
      expect(find.text('💾 CAJA GUARDADA'), findsOneWidget);
      expect(find.text('\$ 1.200,00'), findsOneWidget);
      expect(find.text('\$ -20,00'), findsOneWidget);
      expect(find.text('Abierto'), findsOneWidget);
    });

    testWidgets('la solicitud de pago aceptada: el folio, el banner y el monto', (tester) async {
      await tester.pumpWidget(enPantalla(TarjetaFicha(
        ficha: ficha('solicitud_pago', {
          'titulo': 'Repuestos del camión',
          'proveedor': 'Repuestos Oriente',
          'total_usd': 120,
          'total_bs': 4800,
          'estado': 'EN_ESPERA',
          'usuario_accion': 'Marcos',
          'primer_item': 'Filtro de aceite',
          'items_count': 2,
          'forma_pago': 'pago_movil',
        }, id: 14),
        contexto: ContextoFicha(api: Api(), mensajeId: 5),
      )));
      expect(find.text('Solicitud de Pago'), findsOneWidget);
      expect(find.text('EN ESPERA DE PAGO'), findsOneWidget);
      expect(find.text('#SOL-0014'), findsOneWidget);
      expect(find.text('👍 SOLICITUD ACEPTADA (EN ESPERA DE PAGO)'), findsOneWidget);
      expect(find.text('Por: Marcos'), findsOneWidget);
      expect(find.text('Bs 4.800,00'), findsOneWidget);
      expect(find.text('(\$120,00 USD)'), findsOneWidget);
      expect(find.text('💳 PAGO MOVIL'), findsOneWidget);
    });

    testWidgets('el cobro se pone al día solo y dice cada paso', (tester) async {
      final cobro = {
        'id': 31,
        'existe': true,
        'estado': 'verificado',
        'estado_label': 'Verificado',
        'cliente': {'id': 5, 'nombre': 'Inversiones Delta'},
        'metodo_label': 'Pago móvil',
        'banco': 'Banesco',
        'monto_bs': 4000,
        'tasa': 40,
        'tasa_tipo': 'bcv',
        'total_usd': 100,
        'ref': '123456789012',
        'fecha_pago': '2026-10-21',
        'facturas': [
          {'numero': 'F-1', 'monto': 60},
          {'numero': 'F-2', 'monto': 40},
        ],
        'reporto': {'id': 8, 'nombre': 'Luis Gómez'},
        'registrado_en': '2026-10-21 17:00:00',
        'verificado': {'por': 'Ana Ruiz', 'fecha': '2026-10-22 09:00:00', 'nota': ''},
        'procesado': null,
        'fotos': 0,
      };
      final pedidos = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r.url);
        if (r.url.queryParameters['accion'] == 'factura_del_cobro') {
          final n = r.url.queryParameters['numero'];
          return respuestaJson({
            'ok': true,
            'cobro': 31,
            'factura': {'numero': n, 'cliente': 'Inversiones Delta', 'fecha': '2026-10-01 10:00:00', 'total': 60, 'pagado': 0, 'saldo': 60, 'notas': ''},
            'lineas': [],
            'movimientos': [
              {'fecha': '2026-10-01 10:00:00', 'tipo': 'factura', 'titulo': 'Factura emitida', 'detalle': 'N° $n', 'monto': 60, 'signo': 0},
              {'fecha': '2026-10-21 17:00:00', 'tipo': 'cxc2_cobro', 'titulo': 'CxC2: Cobro', 'detalle': 'Banesco · Ref 123456789012 · Verificado', 'monto': 100, 'signo': 0},
            ],
          });
        }
        return respuestaJson({
          'ok': true,
          'cobros': {'31': cobro},
          'puede_cxc2': false,
        });
      }));
      await tester.pumpWidget(enPantalla(TarjetaFicha(ficha: ficha('cobro', cobro, id: 31), contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3))));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(pedidos.single.queryParameters, {'accion': 'estado', 'ids': '31'});
      expect(find.text('Cobro #31'), findsOneWidget);
      expect(find.text('Inversiones Delta'), findsOneWidget);
      expect(find.text('\$100,00'), findsOneWidget);
      expect(find.text('Bs 4.000,00'), findsOneWidget);
      expect(find.text('Pago móvil a Banesco · BCV 40,00'), findsOneWidget);
      expect(find.text('Ref 123456789012 · pagó el 21/10'), findsOneWidget);
      expect(find.text('F-1 \$60,00 · F-2 \$40,00'), findsOneWidget);
      expect(find.text('Escribirle'), findsOneWidget, reason: 'quien mira no es quien lo reportó');
      expect(find.text('Abrir en CxC2'), findsNothing);
      // El comprobante de ESE cobro en PDF (7 nov 2026), para quien ve la ficha.
      expect(find.byKey(const ValueKey('cobro_comprobante_pdf')), findsOneWidget);
      expect(find.text('Comprobante PDF'), findsOneWidget);

      // «Ver la factura» (30 oct 2026): la factura del cobro y todo lo que le ha pasado, abierta en los movimientos.
      await tester.ensureVisible(find.text('Ver las facturas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ver las facturas'));
      await tester.pumpAndSettle();
      expect(pedidos.last.queryParameters, {'accion': 'factura_del_cobro', 'id': '31', 'numero': 'F-1'});
      expect(find.text('Factura F-1'), findsOneWidget);
      expect(find.text('CxC2: Cobro'), findsOneWidget, reason: 'abre en los movimientos: los procesos de pago y cobro');
      await tester.tap(find.widgetWithText(ChoiceChip, 'F-2'));
      await tester.pumpAndSettle();
      expect(pedidos.last.queryParameters['numero'], 'F-2', reason: 'con varias, se elige cuál');
      expect(find.text('Factura F-2'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('La ficha y los pasos del pedido', () {
    Map<String, dynamic> detalle({List<String> acciones = const ['apartar'], Map<String, dynamic>? carta, Map<String, dynamic>? mora, String status = 'processed'}) => {
          'success': true,
          'id': 77,
          'status': status,
          'resumen': {'subtotal': 150.5, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 150.5, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': null},
          'lineas': [
            {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 50, 'subtotal': 100, 'apartado': false, 'ok': false, 'nota': ''},
            {'id': 902, 'producto': 'Filtro', 'variante': null, 'sku': 'FI-1', 'cantidad': 1, 'unidad': 'Und', 'imagen': null, 'precio': 50.5, 'subtotal': 50.5, 'apartado': true, 'ok': false, 'nota': ''},
          ],
          'historial': [],
          'fotos': {},
          'acciones': acciones,
          if (carta != null) 'carta': carta,
          if (mora != null) 'mora': mora,
        };

    testWidgets('la ficha dice lo que te toca y deja fuera «Ver estatus», que es ella misma', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({
            'ok': true,
            'mensaje_id': 5,
            'conversacion_id': 30,
            'pedido': pedidoSnap(),
            'acciones': [
              {'clave': 'apartar', 'label': 'Apartar en almacén', 'icono': '📦', 'color': '#c2410c', 'tipo': 'modal'},
              {'clave': 'estatus', 'label': 'Ver estatus', 'icono': '🗺️', 'color': '#1f2937', 'tipo': 'modal'},
            ],
            'puede_ver': true,
          })));
      await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
      await tester.pumpAndSettle();
      expect(find.text('⚡ TE TOCA A TI'), findsOneWidget);
      expect(find.text('📦 Apartar en almacén'), findsOneWidget);
      expect(find.textContaining('Ver estatus'), findsNothing);
      await tester.scrollUntilVisible(find.text('Aceite 20W50'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Aceite 20W50'), findsOneWidget);
    });

    testWidgets('apartar: hay que marcar todo y tomar la foto; «Guardar avance» no la pide', (tester) async {
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Avance guardado: faltan 0 producto(s) por apartar.'});
        }
        return respuestaJson(detalle());
      }));
      await tester.pumpWidget(MaterialApp(home: PasoPedidoPantalla(api: api, paso: PasoPedido.apartar, pedidoId: 77, folio: 'PED-0077')));
      await tester.pumpAndSettle();
      expect(find.text('1 de 2'), findsOneWidget, reason: 'lo que el almacén ya había marcado');

      await tester.tap(find.text('✓ Confirmar'));
      await tester.pump();
      expect(find.text('Faltan 1 producto(s) por marcar como apartados.'), findsOneWidget);

      await tester.tap(find.text('Marcar todo'));
      await tester.pump();
      expect(find.text('2 de 2'), findsOneWidget);
      await tester.tap(find.text('✓ Confirmar'));
      await tester.pump();
      expect(find.text('Falta la foto de la factura: es obligatoria.'), findsOneWidget);
      expect(enviados, isEmpty);

      await tester.tap(find.text('Guardar avance'));
      await tester.pumpAndSettle();
      expect(enviados.single.url.path, endsWith('/sales-order/77/apartar'));
      expect(enviados.single.bodyFields['confirmar'], '0');
      expect(jsonDecode(enviados.single.bodyFields['lineas']!), {
        '901': {'apartado': 1},
        '902': {'apartado': 1},
      });
      expect(find.text('Avance guardado: faltan 0 producto(s) por apartar.'), findsOneWidget);
    });

    testWidgets('autorizar a un cliente en mora con carta: el motivo va en la carta y sin firma no sale', (tester) async {
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido autorizado.'});
        }
        return respuestaJson(detalle(
          status: 'pending_auth_mora',
          acciones: ['autorizar_con_carta'],
          mora: {'dias': 45, 'facturas': 2, 'saldo': 300, 'umbral': 30, 'requiere': true},
          carta: {
            'datos': {'fecha': '22/10/2026'},
            'texto': {
              'intro': 'EL CLIENTE “FERRETERÍA”, CON CÓDIGO 12, SE LE AUTORIZÓ UN CRÉDITO',
              'puntos': [
                {'texto': 'DE 30 DÍAS POR UN MONTO DE \$300,00.', 'motivo': false},
                {'texto': '', 'motivo': true},
              ],
              'cierre': null,
            },
            'motivo_min': 10,
            'motivo_max': 600,
          },
        ));
      }));
      await tester.pumpWidget(MaterialApp(home: PasoPedidoPantalla(api: api, paso: PasoPedido.autorizar, pedidoId: 77, folio: 'PED-0077')));
      await tester.pumpAndSettle();
      expect(find.text('⚠️ Cliente con deuda vencida'), findsOneWidget);
      expect(find.text('✓ Autorizar con carta'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('(aquí va el motivo que escribas abajo)'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('(aquí va el motivo que escribas abajo)'), findsOneWidget);

      await tester.tap(find.text('✓ Autorizar con carta'));
      await tester.pump();
      expect(find.text('Escribe el motivo por el que autorizas este pedido: va en la carta.'), findsOneWidget);

      await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Motivo por el que lo autorizas *'), 300, scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.widgetWithText(TextField, 'Motivo por el que lo autorizas *'), 'Cliente de muchos años');
      await tester.pump();
      expect(find.text('CLIENTE DE MUCHOS AÑOS'), findsOneWidget);
      await tester.tap(find.text('✓ Autorizar con carta'));
      await tester.pump();
      expect(find.text('Falta tu firma en el recuadro de la carta.'), findsOneWidget);
      expect(enviados, isEmpty);
    });

    testWidgets('denegar pide confirmar y manda el motivo', (tester) async {
      final enviados = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido denegado.'});
        }
        return respuestaJson(detalle(status: 'pending_auth', acciones: ['autorizar']));
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                  builder: (_) => PasoPedidoPantalla(api: api, paso: PasoPedido.autorizar, pedidoId: 77, folio: 'PED-0077'),
                )),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('✓ Aprobar pedido'), findsOneWidget);
      await tester.tap(find.text('Denegar'));
      await tester.pump();
      expect(find.text('Confirmar denegar'), findsOneWidget);
      await tester.scrollUntilVisible(find.widgetWithText(TextField, 'Motivo para denegar (opcional)'), 300, scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.widgetWithText(TextField, 'Motivo para denegar (opcional)'), 'Sin cupo');
      await tester.tap(find.text('Confirmar denegar'));
      await tester.pumpAndSettle();
      expect(enviados.single.url.path, endsWith('/sales-order/77/deny'));
      expect(enviados.single.bodyFields['motivo'], 'Sin cupo');
      expect(find.byType(PasoPedidoPantalla), findsNothing, reason: 'hecho el paso, vuelve a la ficha');
    });
  });
}
