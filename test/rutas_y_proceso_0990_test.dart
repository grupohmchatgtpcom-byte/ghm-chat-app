import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/rutas_entrega_offline.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/asistencias.dart';
import 'package:chat_ghm/pantallas/mi_ruta.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_traslado.dart';
import 'package:chat_ghm/pantallas/rostro_autoriza.dart';
import 'package:chat_ghm/pantallas/traslados_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/rutas_comun.dart';
import 'package:chat_ghm/ui/soportes_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

Map<String, dynamic> _parada(int id, String cliente, {Map<String, dynamic> mas = const {}}) => {
      'id': id,
      'pedido': id + 500,
      'estado': 'pendiente',
      'cargada': true,
      'folio': '2026/0$id',
      'cliente': cliente,
      'telefono': '0414-1234567',
      'direccion': 'Av. Juncal, Maturín',
      'mapa': 'https://www.google.com/maps/dir/?api=1&destination=9.7,-63.1',
      'km': 1.8,
      'tipo': '',
      'total': 150.0,
      'devolucion': null,
      'factura': 'FAC-$id',
      'fotos': {
        'factura': ['https://x.test/fac.jpg'],
        'carga': ['https://x.test/carga.jpg'],
      },
      'lineas': [
        {'id': id * 10 + 1, 'producto': 'Aceite 15W40', 'cantidad': 12, 'unidad': 'Und', 'imagen': null},
      ],
      'motivo': null,
      'quien_cargo': {
        'colaborador_id': 7,
        'nombre': 'José Almacén',
        'cargo': 'Despachador',
        'foto': 'https://x.test/jose.jpg',
      },
      ...mas,
    };

void main() {
  late Directory carpeta;

  setUp(() {
    carpeta = Directory.systemTemp.createTempSync('rutas_0990');
    final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
  });

  tearDown(() {
    camaraDePrueba = null;
    motorDeRostrosDePrueba = null;
    carpeta.deleteSync(recursive: true);
  });

  Future<void> montar(WidgetTester tester, Widget hijo) async {
    tester.view.physicalSize = const Size(800, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: w!),
      home: hijo,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, String clave) async {
    final b = find.byKey(ValueKey(clave));
    await tester.ensureVisible(b);
    await tester.pumpAndSettle();
    await tester.tap(b);
    await tester.pumpAndSettle();
  }

  test('rutas_comun incluye estado cargada, avance y pastilla de pospuestas', () {
    expect(ordenDeRutas, ['cerrada', 'aceptada', 'cargada', 'en_curso', 'abierta']);
    expect(tocaDe('cargada').icono, '⏳');
    expect(tocaDe('cargada').nombre, 'Cargado · próx. salida');
    expect(avanceDeRuta({'estado': 'cargada', 'paradas': 1}), ('1', 'cargado'));
    expect(avanceDeRuta({'estado': 'cargada', 'paradas': 3}), ('3', 'cargados'));
  });

  testWidgets('TarjetaDeRuta muestra pastilla ámbar de pospuestas y SoportesDelPedido incluye cliente_ausente', (tester) async {
    await montar(
      tester,
      Scaffold(
        body: ListView(
          children: [
            TarjetaDeRuta(
              ruta: const {
                'id': 88,
                'estado': 'cargada',
                'clientes': ['Repuestos Oriente'],
                'facturas': ['12900'],
                'paradas': 2,
                'pospuestas': 2,
              },
              alAbrir: () {},
            ),
            const SoportesDelPedido(
              fotos: {
                'cliente_ausente': ['/uploads/ausente1.jpg'],
              },
            ),
          ],
        ),
      ),
    );

    expect(find.text('🔒 2 próx. salida'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('cargados'), findsOneWidget);
    expect(find.textContaining('Cerrado/Ausente'), findsWidgets);
  });

  testWidgets('si vence el token facial al cargar, limpia el rostro sin perder checks ni fotos', (tester) async {
    var intentos = 0;
    final enviados = <http.Request>[];
    final ruta = {
      'id': 55,
      'estado': 'aceptada',
      'mia': true,
      'chofer': 'Luis Gómez',
      'paradas': 1,
      'hechas': 0,
      'salida': {'nombre': 'GHM OIL'},
      'lista': [
        _parada(31, 'Repuestos Centro', mas: {'cargada': false, 'quien_cargo': null}),
      ],
    };

    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/cargada')) {
        enviados.add(r);
        intentos++;
        if (intentos == 1) {
          return respuestaJson({
            'success': 0,
            'msg': 'La identificación del rostro venció (30 minutos). Vuelve a tomarla.',
          });
        }
        (ruta['lista'] as List).first['cargada'] = true;
        ruta['estado'] = 'en_curso';
        return respuestaJson({'success': 1, 'msg': '¡Buen camino!', 'salio': true});
      }
      return respuestaJson({'success': 1, 'ruta': ruta});
    }));

    var scan = 0;
    await montar(
      tester,
      MiRutaPantalla(
        api: api,
        rutaId: 55,
        identificarCargador: (_, __) async {
          scan++;
          return QuienAutoriza(
            token: 'tok-$scan',
            nombre: 'Pedro Bodega $scan',
            cargo: 'Almacén',
            foto: _png,
          );
        },
      ),
    );

    await tocar(tester, 'mr_recibir');
    await tocar(tester, 'mr_rostro_carga');
    expect(find.text('Pedro Bodega 1'), findsOneWidget);

    await tocar(tester, 'mr_todo');
    await tocar(tester, 'camara-carga');
    await tester.tap(find.byKey(const ValueKey('mr_recibido')));
    for (var i = 0; i < 40 && enviados.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    // Limpió el token vencido para re-escanear, conservando los checks y la foto tomada.
    expect(find.byKey(const ValueKey('mr_rostro_carga')), findsOneWidget);
    expect(find.text('Desmarcar todo'), findsOneWidget);
    expect(find.text('Tomar otra'), findsOneWidget);

    await tocar(tester, 'mr_rostro_carga');
    expect(find.text('Pedro Bodega 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mr_recibido')));
    for (var i = 0; i < 40 && enviados.length < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    final cuerpo2 = utf8.decode(enviados.last.bodyBytes, allowMalformed: true);
    expect(cuerpo2, contains('tok-2'));
    expect(find.text('Tu ruta'), findsOneWidget);
  });

  testWidgets('ParadaPantalla muestra quién cargó, 3 botones, atajo desde Otro problema y envía posponer', (tester) async {
    final enviados = <http.Request>[];
    final ruta = {
      'id': 60,
      'estado': 'en_curso',
      'mia': true,
      'chofer': 'Luis Gómez',
      'paradas': 2,
      'hechas': 0,
      'salida': {'nombre': 'GHM OIL'},
      'lista': [
        _parada(41, 'Auto Partes Sur'),
        _parada(42, 'Lubricantes Norte', mas: {
          'estado': 'pospuesta',
          'hecho': '02:15 PM',
          'motivo': 'Lugar cerrado: Santamaría abajo',
          'fotos': {
            'carga': ['https://x.test/carga.jpg'],
            'cliente_ausente': ['https://x.test/cerrado1.jpg'],
          },
        }),
      ],
    };

    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/posponer')) {
        enviados.add(r);
        (ruta['lista'] as List).first['estado'] = 'pospuesta';
        ruta['estado'] = 'terminada';
        return respuestaJson({
          'success': 1,
          'msg': 'Quedó cargado para tu próxima salida y se envió el soporte al grupo del vendedor.',
          'ruta_cargada_id': 91,
          'grupos_avisados': 1,
        });
      }
      return respuestaJson({'success': 1, 'ruta': ruta});
    }));

    await montar(tester, MiRutaPantalla(api: api, rutaId: 60));

    // La parada ya pospuesta muestra su sello ámbar en el hilo.
    expect(find.textContaining('🔒 Pendiente próx. salida'), findsOneWidget);

    // Abrir la parada pendiente.
    await tocar(tester, 'mr_ir');
    expect(find.text('👤 Quién cargó la mercancía'), findsOneWidget);
    expect(find.text('José Almacén'), findsOneWidget);
    expect(find.text('Despachador'), findsOneWidget);
    expect(find.byKey(const ValueKey('mr_llegue')), findsOneWidget);
    expect(find.byKey(const ValueKey('mr_posponer')), findsOneWidget);
    expect(find.byKey(const ValueKey('mr_no')), findsOneWidget);

    // Entrar a «Otro problema»: ya no incluye «Estaba cerrado» ni «No estaba quien recibe» y ofrece atajo a Posponer.
    await tocar(tester, 'mr_no');
    expect(find.text('Estaba cerrado'), findsNothing);
    expect(find.text('No estaba quien recibe'), findsNothing);
    expect(find.text('Producto no coincide con factura'), findsOneWidget);

    await tocar(tester, 'mr_atajo_posponer');
    expect(find.text('Cerrado / No contesta'), findsOneWidget);
    expect(find.textContaining('Queda cargado contigo para una próxima salida'), findsOneWidget);

    await tocar(tester, 'mr_posponer_no_contesta');
    await tocar(tester, 'mr_posponer_enviar');
    expect(find.text('Falta la foto de soporte: mínimo 1.'), findsOneWidget);

    await tocar(tester, 'camara-posponer');
    await tocar(tester, 'camara-posponer');
    await tester.enterText(find.byKey(const ValueKey('mr_nota_posponer')), 'Llamé 3 veces');
    await tester.tap(find.byKey(const ValueKey('mr_posponer_enviar')));
    for (var i = 0; i < 40 && enviados.isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(enviados.single.url.path, endsWith('/rutas/paradas/41/posponer'));
    final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
    expect(cuerpo, contains('no_contesta'));
    expect(cuerpo, contains('Llamé 3 veces'));
    expect('name="fotos[]"'.allMatches(cuerpo).length, 2);
    expect(find.text('¡Terminaste la ruta!'), findsOneWidget);
    expect(find.text('2 próx. salida'), findsOneWidget);
  });

  testWidgets('MiRutaPantalla en estado cargada selecciona paradas y pone en ruta pasando directo a en_curso', (tester) async {
    final enviados = <http.Request>[];
    final ruta = {
      'id': 77,
      'estado': 'cargada',
      'mia': true,
      'chofer': 'Luis Gómez',
      'paradas': 3,
      'hechas': 0,
      'salida': {'nombre': 'GHM OIL', 'punto': [9.7, -63.1]},
      'lista': [
        _parada(51, 'Cliente Uno', mas: {'punto': [9.75, -63.15]}),
        _parada(52, 'Cliente Dos', mas: {'punto': [9.76, -63.16]}),
        _parada(53, 'Cliente Devolución', mas: {
          'devolucion': {'solicitud': 12, 'motivo': 'Pedido cancelado'},
        }),
      ],
    };

    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/poner-en-ruta')) {
        enviados.add(r);
        ruta['estado'] = 'en_curso';
        ruta['lista'] = [
          _parada(51, 'Cliente Uno', mas: {'punto': [9.75, -63.15]}),
        ];
        return respuestaJson({'success': 1, 'msg': '¡En ruta! Ya puedes ir a entregar.', 'ruta_id': 77});
      }
      return respuestaJson({'success': 1, 'ruta': ruta});
    }));

    await montar(tester, MiRutaPantalla(api: api, rutaId: 77));

    expect(find.text('Cargado · próxima salida'), findsOneWidget);
    expect(find.text('⏳ Pendiente para próxima salida'), findsOneWidget);
    expect(find.text('🚚 Poner en ruta ahora (2)'), findsOneWidget);
    expect(find.text('↩ Devolución pedida: regrésalo a GHM OIL'), findsOneWidget);

    // Desmarcar Cliente Dos deja 1 seleccionado.
    await tocar(tester, 'mr_chk_salida_52');
    expect(find.text('🚚 Poner en ruta ahora (1)'), findsOneWidget);

    await tocar(tester, 'mr_poner_en_ruta');
    expect(enviados.single.url.path, endsWith('/rutas/77/poner-en-ruta'));
    expect(enviados.single.bodyFields['paradas'], jsonEncode([51]));
    expect(find.text('Tu ruta'), findsOneWidget);
    expect(find.text('Ir a Cliente Uno'), findsOneWidget);
  });

  testWidgets('Devolver a predespacho funciona en Proceso (pedidos y traslados) y en TrasladosPanel', (tester) async {
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        return respuestaJson({'success': 1, 'ok': true, 'msg': 'Devuelto a almacén.'});
      }
      if (r.url.path.endsWith('/proceso/datos')) {
        return respuestaJson({
          'success': true,
          'pedidos': [
            {
              'id': 901,
              'folio': 'SO-901',
              'cliente': 'Ferretería Sol',
              'estado': 'verificado',
              'estado_label': 'Verificado',
              'total': 80,
              'acciones': ['armar_ruta', 'devolver_predespacho'],
              'no_entregado': {'quien': 'Luis', 'cuando': 'Hoy', 'notas': 'Dirección errada'},
            },
            {
              'id': 902,
              'clase': 'traslado',
              'folio': 'TR-902',
              'estado': 'logistica',
              'estado_label': 'Verificado · por asignar ruta',
              'total': 50,
              'acciones': ['armar_ruta', 'devolver_traslado'],
              'traslado': {'origen': 'GHM OIL', 'destino': 'DALE MOTORS', 'lineas': 1},
              'no_entregado': {'quien': 'Luis', 'cuando': 'Hoy', 'notas': 'Local en remodelación'},
            },
          ],
          'hay_mas': false,
          'conteos': {},
          'rutas_abiertas': 0,
        });
      }
      if (r.url.path.endsWith('/proceso/901')) {
        return respuestaJson({
          'success': true,
          'status': 'verificado',
          'no_entregado': {'quien': 'Luis', 'cuando': 'Hoy', 'notas': 'Dirección errada'},
          'lineas': [
            {'id': 11, 'producto': 'Filtro', 'cantidad': 2, 'unidad': 'Und', 'ok': true, 'nota': ''},
          ],
          'fotos': {},
          'historial': [],
        });
      }
      if (r.url.path.endsWith('/proceso/902')) {
        return respuestaJson({
          'success': true,
          'folio': 'TR-902',
          'estado': 'logistica',
          'origen': {'id': 1, 'nombre': 'GHM OIL', 'como': 'Unidades'},
          'destino': {'id': 2, 'nombre': 'DALE MOTORS', 'como': 'Unidades'},
          'no_entregado': {'quien': 'Luis', 'cuando': 'Hoy', 'notas': 'Local en remodelación'},
          'puede': {'verificar': true, 'devolver_predespacho': true},
          'lineas': [
            {'id': 21, 'producto': 'Bujía', 'cantidad': '4', 'unidad': 'Und', 'ok': true, 'nota': ''},
          ],
          'fotos': {},
          'historial': [],
        });
      }
      if (r.url.path.endsWith('/traslados/902')) {
        return respuestaJson({
          'ok': true,
          'id': 902,
          'folio': 'TR-902',
          'estado': 'logistica',
          'estado_label': 'Por asignar ruta',
          'paso': 4,
          'total': 50,
          'origen': {'nombre': 'GHM OIL'},
          'destino': {'nombre': 'DALE MOTORS'},
          'no_entregado': {'quien': 'Luis', 'notas': 'Local en remodelación'},
          'puede': {'verificar': true, 'devolver_predespacho': true},
          'lineas': [
            {'id': 21, 'producto': 'Bujía', 'cantidad': '4', 'unidad': 'Und', 'ok': true, 'alcanza': true, 'hay': '10', 'subtotal': 50},
          ],
          'fotos': {},
          'historial': [],
        });
      }
      return respuestaJson({'success': true});
    }));

    await montar(
      tester,
      ProcesoPasoPantalla(
        api: api,
        paso: const {
          'clave': 'verificacion',
          'titulo': 'Verificación',
          'ico': '🔍',
          'vistas': [
            {'clave': 'por_asignar', 'nombre': 'Por asignar'},
          ],
        },
        inicio: const {'traslados': true, 'periodos': [], 'conteos': {}},
      ),
    );

    expect(find.textContaining('⚠ Devuelto por el chofer'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('devolver-predespacho-901')), findsOneWidget);
    expect(find.byKey(const ValueKey('devolver-traslado-902')), findsOneWidget);

    // Devolver pedido 901 a predespacho.
    await tocar(tester, 'devolver-predespacho-901');
    expect(find.text('Devolver a predespacho · SO-901'), findsOneWidget);
    expect(find.byType(PasoPedidoPantalla), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Revisar empaque devuelto');
    await tester.tap(find.text('↩ Devolver al almacén (predespacho)'));
    await tester.pumpAndSettle();

    expect(enviados.last.url.path, endsWith('/sales-order/901/verificar'));
    expect(enviados.last.bodyFields['decision'], 'rechazar');
    expect(enviados.last.bodyFields['notas'], 'Revisar empaque devuelto');

    // Devolver traslado 902 a predespacho desde Proceso.
    await tocar(tester, 'devolver-traslado-902');
    expect(find.text('Devolver a predespacho · TR-902'), findsOneWidget);
    expect(find.byType(TrasladoPasoPantalla), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Reempacar cajas');
    await tester.tap(find.text('↩ Devolver al almacén (predespacho)'));
    await tester.pumpAndSettle();

    expect(enviados.last.url.path, endsWith('/mi-panel/proceso/traslado/902/verificar'));
    expect(enviados.last.bodyFields['decision'], 'rechazar');
    expect(enviados.last.bodyFields['notas'], 'Reempacar cajas');

    // Y desde TrasladoDetallePanelPantalla.
    await montar(tester, TrasladoDetallePanelPantalla(api: api, id: 902));
    expect(find.textContaining('Devuelto por el chofer'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp_devolver_predespacho')), findsOneWidget);
    expect(find.text('Aprobar salida'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Regresar a estante');
    await tocar(tester, 'tp_devolver_predespacho');
    expect(enviados.last.url.path, endsWith('/mi-panel/traslados/902/verificar'));
    expect(jsonDecode(enviados.last.body)['decision'], 'rechazar');
  });

  for (final variante in const [
    ('solo_lectura: true', {'solo_lectura': true, 'solo_lectura_alcance': 'general'}),
    ('puede_gestionar: false', {'puede_gestionar': false, 'solo_lectura_alcance': 'equipo'}),
  ]) {
    testWidgets('Asistencias en modo solo lectura (${variante.$1}) muestra chip Solo lectura y oculta acciones de escritura', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        return respuestaJson({
          'ok': true,
          'hoy': '2026-12-14',
          'fecha': '2026-12-14',
          'es_hoy': true,
          'ahora': '09:30',
          'dia_largo': 'lunes 14 de diciembre',
          'dia_corto': 'lun 14 dic',
          'domingo': false,
          'feriado': {'calendario': false, 'marcado': false},
          ...variante.$2,
          'permisos': {
            'autorizar': true,
            'ausencias': true,
            'registrar_manual': true,
            'corregir': true,
            'fotos': true,
          },
          'resumen': {'texto': '2 de 3 marcaron'},
          'grupos': {'presentes': 'Presentes', 'sin_marcar': 'Sin marcar'},
          'chips': [
            {'clave': 'todos', 'texto': 'Todos', 'n': 2},
          ],
          'pie': {'texto_avisar': 'Vista de solo lectura.'},
          'cola': {
            'total': 1,
            'titulos': {'faltaron': 'Faltaron'},
            'grupos': {
              'faltaron': [
                {
                  'key': 'f:10:2026-12-13',
                  'grupo': 'faltaron',
                  'nombre': 'Ana Rojas',
                  'esquina': 'ayer',
                  'hecho': 'No marcó entrada',
                  'persona': {
                    'colaborador_id': 10,
                    'nombre': 'Ana Rojas',
                    'fecha': '2026-12-14',
                    'telefono': '04141112233',
                    'acciones': ['es_falta', 'justificar_falta', 'poner_entrada', 'corregir_entrada', 'llamar'],
                  },
                  'botones': [
                    {'accion': 'es_falta', 'texto': 'Es falta', 'principal': false},
                    {'accion': 'justificar_falta', 'texto': 'Justificar…', 'principal': true},
                    {'accion': 'llamar', 'texto': 'Llamar', 'principal': false},
                  ],
                },
              ],
            },
          },
          'personas': [
            {
              'colaborador_id': 10,
              'nombre': 'Ana Rojas',
              'iniciales': 'AR',
              'cargo': 'Vendedora',
              'empresa': 'GHM',
              'fecha': '2026-12-14',
              'grupo': 'sin_marcar',
              'chips': ['todos'],
              'busqueda': 'ana rojas',
              'entrada': '',
              'entrada_txt': '',
              'salida_dia_txt': '',
              'telefono': '04141112233',
              'como_ayer': {'tipo': 'entrada', 'hora': '07:05', 'hora_txt': '7:05 am'},
              'sellos': [
                {'texto': 'Sin marcar', 'tono': 'gris'},
              ],
              'marcas': [],
              'acciones': ['poner_entrada', 'corregir_entrada', 'justificar_falta', 'es_falta', 'registrar_aviso', 'llamar'],
            },
          ],
        });
      }));

      await montar(tester, AsistenciasPantalla(api: api));

      // Muestra el chip «Solo lectura» en el AppBar y la banda informativa.
      expect(find.byKey(const ValueKey('asist_chip_solo_lectura')), findsOneWidget);
      expect(find.text('Solo lectura'), findsWidgets);
      expect(
        find.text(variante.$2['solo_lectura_alcance'] == 'equipo' ? 'Mi equipo · vista de solo lectura.' : 'Vista de solo lectura.'),
        findsWidgets,
      );

      // Oculta «Registrar aviso» y el atajo «Como ayer» en «El día».
      expect(find.text('Registrar aviso'), findsNothing);
      expect(find.textContaining('Como ayer'), findsNothing);

      // Abrir la hoja de la persona: muestra chip «Solo lectura» y oculta botones de marcar/justificar/editar.
      await tester.tap(find.text('Ana Rojas'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('asist_hoja_solo_lectura')), findsOneWidget);
      expect(find.text('Poner entrada…'), findsNothing);
      expect(find.text('Corregir la entrada…'), findsNothing);
      expect(find.text('Justificar…'), findsNothing);
      expect(find.text('Es falta'), findsNothing);
      expect(find.byTooltip('Llamar'), findsOneWidget);
      expect(find.text('Ver su asistencia del mes, con gráficas'), findsOneWidget);

      // Cerrar la hoja y revisar pestaña «Por revisar»: solo permite Llamar, sin botones de decisión.
      Navigator.of(tester.element(find.byKey(const ValueKey('asist_hoja_solo_lectura')))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Por revisar'));
      await tester.pumpAndSettle();

      expect(find.text('Justificar…'), findsNothing);
      expect(find.text('Es falta'), findsNothing);
      expect(find.text('Llamar'), findsOneWidget);
    });
  }

  test('tipoDeFicha mapea entidad_tipo y clave despacho_ruta a TipoFicha.despachoRuta', () {
    final porEntidad = FichaAccion.fromJson(const {
      'entidad_tipo': 'despacho_ruta',
      'entidad_id': 919,
      'clave': '',
      'snapshot': {},
    });
    final porClave = FichaAccion.fromJson(const {
      'entidad_tipo': '',
      'entidad_id': 919,
      'clave': 'despacho_ruta',
      'snapshot': {},
    });
    expect(tipoDeFicha(porEntidad), TipoFicha.despachoRuta);
    expect(tipoDeFicha(porClave), TipoFicha.despachoRuta);
  });

  testWidgets('TarjetaDespachoRuta en_ruta: fotos grandes, rostro, colapso de productos y abrir ficha con mensaje_id', (tester) async {
    String? ultimoMensajeConsultado;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/ajax/pedido')) {
          ultimoMensajeConsultado = req.url.queryParameters['mensaje_id'];
          return respuestaJson({
            'ok': true,
            'mensaje_id': 7711,
            'conversacion_id': 306,
            'inhabilitada': false,
            'acciones': [],
            'puede_ver': true,
            'pedido': {
              'pedido_id': 919,
              'folio': '2026/0919',
              'cliente': 'Autopartes El Tigre C.A.',
              'ubicacion': 'GHM OIL GTO',
              'vendedor': 'María Pérez',
              'chofer': 'Carlos Chofer',
              'direccion': 'Av. Bolívar, El Tigre',
              'factura': '132901',
              'total': 480.0,
              'estado': 'ruta',
              'paso_v2': 7,
              'lineas': [
                {'producto': 'Aceite 15W40 Tambor', 'cantidad': 2, 'unidad': 'Tmb', 'precio': 240, 'subtotal': 480},
              ],
              'historial': [],
            },
          });
        }
        if (req.url.path.contains('/uploads/') || req.url.path.contains('/colaboradores/')) {
          return http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'});
        }
        return respuestaJson({'ok': true});
      }),
    );

    final ficha = FichaAccion.fromJson({
      'entidad_tipo': 'despacho_ruta',
      'entidad_id': 919,
      'clave_integracion': 'despacho_ruta',
      'snapshot': {
        'evento': 'en_ruta',
        'subtipo': 'proxima_salida',
        'proxima_salida': true,
        'es_traslado': false,
        'entregado': false,
        'pedido_id': 919,
        'ruta_id': 45,
        'parada_id': 112,
        'orden_parada': 2,
        'total_paradas': 5,
        'folio_numero': '2026/0919',
        'factura': '132901',
        'origen_nombre': 'GHM OIL GTO',
        'vendedor_nombre': 'María Pérez',
        'destino': {
          'nombre': 'Autopartes El Tigre C.A.',
          'tipo': 'Cliente',
          'direccion': 'Av. Bolívar, El Tigre',
          'telefono': '0414-9998877',
          'mapa': 'https://www.google.com/maps/search/?api=1&query=8.88,-64.25',
        },
        'chofer': {
          'id': 21,
          'nombre': 'Carlos Chofer',
          'vehiculo': 'NPR Blanco',
          'placa': 'A12BC3D',
        },
        'quien_cargo': {
          'nombre': 'José Almacén',
          'cargo': 'Despachador',
          'foto': '/colaboradores/7/avatar',
        },
        'fotos_etiqueta': 'Mercancía cargada por el chofer',
        'fotos': [
          {'url': '/uploads/pedidos/carga_alta_1.jpg', 'mini': '/uploads/pedidos_mini/carga_alta_1.jpg', 'etiqueta': 'Mercancía cargada #1'},
          {'url': '/uploads/pedidos/carga_alta_2.jpg', 'mini': '/uploads/pedidos_mini/carga_alta_2.jpg', 'etiqueta': 'Mercancía cargada #2'},
          {'url': '/uploads/pedidos/carga_alta_3.jpg', 'mini': '/uploads/pedidos_mini/carga_alta_3.jpg', 'etiqueta': 'Mercancía cargada #3'},
        ],
        'lineas': [
          for (var i = 1; i <= 6; i++)
            {
              'id': i,
              'producto': 'Producto lubricante sintético #$i de prueba con descripción larga',
              'sku': 'SKU-00$i',
              'marca': 'MOGULLF',
              'cantidad': i * 2,
              'unidad': 'Und',
              'imagen': '/uploads/img/prod_$i.jpg',
            },
        ],
      },
    });

    // Probar en pantalla angosta de burbuja móvil (320 px) sin desbordamiento.
    tester.view.physicalSize = const Size(320, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          child: TarjetaFicha(
            ficha: ficha,
            contexto: ContextoFicha(api: api, mensajeId: 7711, conv: 306),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('🔄 PEDIDO EN RUTA · PRÓXIMA SALIDA'), findsOneWidget);
    expect(find.text('Pedido 2026/0919'), findsOneWidget);
    expect(find.text('Fac. 132901'), findsOneWidget);
    expect(find.text('Parada #2/5'), findsOneWidget);
    expect(find.text('Autopartes El Tigre C.A.'), findsOneWidget);
    expect(find.text('🗺️ Ver ubicación en Maps'), findsOneWidget);
    expect(find.text('📞 0414-9998877'), findsOneWidget);
    expect(find.text('🏭 Sale de: GHM OIL GTO'), findsOneWidget);
    expect(find.text('Cargó: José Almacén'), findsOneWidget);
    expect(find.text('✓ Rostro'), findsOneWidget);

    // Colapsa a 4 productos y permite expandir los 2 restantes.
    expect(find.textContaining('#4'), findsOneWidget);
    expect(find.textContaining('#5'), findsNothing);
    expect(find.text('▼ Ver 2 más'), findsOneWidget);

    await tocar(tester, 'drt_btn_mas_productos');
    expect(find.textContaining('#6'), findsOneWidget);
    expect(find.text('▲ Mostrar menos productos'), findsOneWidget);

    // Abrir la ficha del pedido envía mensaje_id=7711 a /ajax/pedido.
    await tocar(tester, 'drt_btn_ver_ficha');
    expect(ultimoMensajeConsultado, '7711');
    expect(find.text('2026/0919'), findsOneWidget);
  });

  testWidgets('TarjetaDespachoRuta devuelto (lugar_cerrado) y luego entregado == true muestra REPORTE PREVIO y Evidencia', (tester) async {
    final api = Api(
      cliente: MockClient((req) async => http.Response.bytes(_png, 200, headers: {'content-type': 'image/png'})),
    );

    final fichaCerrado = FichaAccion.fromJson(const {
      'entidad_tipo': 'despacho_ruta',
      'entidad_id': 3477,
      'clave_integracion': 'despacho_ruta',
      'snapshot': {
        'evento': 'devuelto',
        'subtipo': 'lugar_cerrado',
        'es_traslado': true,
        'entregado': false,
        'pedido_id': 3477,
        'ruta_id': 50,
        'folio_numero': 'ST2026/3477',
        'origen_nombre': 'GALPÓN CENTRAL',
        'destino': {
          'nombre': 'ABANICO MOTORS',
          'tipo': 'Tienda destino',
          'direccion': 'El Abanico, Maturín',
        },
        'chofer': {'id': 9, 'nombre': 'Luis Ruta', 'vehiculo': 'Furgón', 'placa': 'X99Z'},
        'motivo': 'Santamaría abajo a las 5:45 pm',
        'estado_operativo': 'Queda cargado con el chofer para una próxima salida.',
        'fotos': [
          {'url': '/uploads/pedidos/cerrado.jpg', 'mini': '/uploads/pedidos_mini/cerrado.jpg', 'etiqueta': 'Lugar cerrado #1'},
        ],
        'lineas': [],
      },
    });

    await montar(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: TarjetaFicha(
            ficha: fichaCerrado,
            contexto: ContextoFicha(api: api, mensajeId: 8801, conv: 306),
          ),
        ),
      ),
    );

    expect(find.text('🔒 NO ENTREGADO · LUGAR CERRADO'), findsOneWidget);
    expect(find.text('Traslado ST2026/3477'), findsOneWidget);
    expect(find.text('⚠️ MOTIVO DEL REPORTE'), findsOneWidget);
    expect(find.text('Santamaría abajo a las 5:45 pm'), findsOneWidget);
    expect(find.text('📌 Queda cargado con el chofer para una próxima salida.'), findsOneWidget);
    expect(find.text('📦 Ver ficha del pedido / traslado ↗'), findsOneWidget);

    // Ahora el traslado se entrega en salida posterior: prioridad máxima al modo entregado.
    final fichaEntregadaPosterior = FichaAccion.fromJson({
      'entidad_tipo': 'despacho_ruta',
      'entidad_id': 3477,
      'clave_integracion': 'despacho_ruta',
      'snapshot': {
        ...fichaCerrado.snapshot,
        'entregado': true,
        'entregado_en': '14/12/2026 03:39 PM',
        'entregado_posterior': true,
        'fotos_entrega': const [
          {'url': '/uploads/pedidos/ent1.jpg', 'mini': '/uploads/pedidos_mini/ent1.jpg', 'etiqueta': 'Entrega #1'},
          {'url': '/uploads/pedidos/firm1.jpg', 'mini': '/uploads/pedidos_mini/firm1.jpg', 'etiqueta': 'Firmada #1'},
        ],
      },
    });

    await montar(
      tester,
      Scaffold(
        body: SingleChildScrollView(
          child: TarjetaFicha(
            ficha: fichaEntregadaPosterior,
            contexto: ContextoFicha(api: api, mensajeId: 8801, conv: 306),
          ),
        ),
      ),
    );

    expect(find.text('✅ TRANSFERENCIA ENTREGADA · (REPORTE PREVIO)'), findsOneWidget);
    expect(find.text('✓ Entregado'), findsOneWidget);
    expect(find.text('✅ Ya fue entregada en salida posterior'), findsOneWidget);
    expect(find.text('Fecha de entrega: 14/12/2026 03:39 PM'), findsOneWidget);
    expect(find.text('📸 Evidencia (2)'), findsOneWidget);
    expect(find.text('📋 REPORTE PREVIO (RESUELTO Y ENTREGADO)'), findsOneWidget);
  });

  testWidgets('chofer devuelve parada a Verificación sin foto en ruta aceptada y cargada, y con foto obligatoria en en_curso', (tester) async {
    final enviados = <http.Request>[];
    var estadoRuta = 'aceptada';
    Map<String, dynamic> paradaActual({bool cargada = false, bool traslado = true}) => _parada(
          71,
          'Tienda El Mayor',
          mas: {
            'cargada': cargada,
            'traslado': traslado,
            'folio': 'TR2026/0071',
          },
        );
    var lista = [paradaActual(cargada: false)];

    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        lista.first['estado'] = 'no_entregada';
        estadoRuta = 'terminada';
        return respuestaJson({'success': 1, 'msg': 'Transferencia devuelta a Verificación.'});
      }
      return respuestaJson({
        'success': 1,
        'ruta': {
          'id': 95,
          'estado': estadoRuta,
          'mia': true,
          'arma': false,
          'chofer': 'Luis Gómez',
          'paradas': 1,
          'hechas': 0,
          'salida': {'nombre': 'GHM OIL'},
          'lista': lista,
        },
      });
    }));

    // 1) Ruta aceptada (Por cargar): botón mr_devolver_carga -> foto opcional -> envía POST sin multipart
    await montar(tester, MiRutaPantalla(key: const ValueKey('r_aceptada'), api: api, rutaId: 95));
    await tocar(tester, 'mr_recibir');
    expect(find.byKey(const ValueKey('mr_devolver_carga')), findsOneWidget);

    await tocar(tester, 'mr_devolver_carga');
    expect(find.byKey(const ValueKey('mr_atajo_posponer')), findsNothing);
    expect(find.byKey(const ValueKey('mr_aviso_devolver_almacen')), findsOneWidget);
    expect(find.text('Devolver a verificación'), findsOneWidget);
    expect(find.text('opcional'), findsOneWidget);
    expect(find.text('↩ Devolver transferencia a verificación'), findsOneWidget);

    await tocar(tester, 'mr_motivo_Mercancía incompleta o dañada');
    await tocar(tester, 'mr_no_enviar');
    expect(enviados, hasLength(1));
    expect(enviados.last.url.path, endsWith('/mi-panel/rutas/paradas/71/no-entregada'));
    expect(enviados.last.bodyFields['motivo'], 'Mercancía incompleta o dañada');

    // 2) Ruta cargada (próxima salida): ParadaPantalla muestra mr_no (↩ Devolver a verificación) sin exigir foto
    estadoRuta = 'cargada';
    lista = [paradaActual(cargada: true)];
    await montar(tester, MiRutaPantalla(key: const ValueKey('r_cargada'), api: api, rutaId: 95));
    await tocar(tester, 'mr_parada_71');
    expect(find.byKey(const ValueKey('mr_no')), findsOneWidget);
    expect(find.text('↩ Devolver a verificación'), findsOneWidget);

    await tocar(tester, 'mr_no');
    await tocar(tester, 'mr_motivo_Solicitado por Verificación / Almacén');
    await tocar(tester, 'mr_no_enviar');
    expect(enviados, hasLength(2));
    expect(enviados.last.bodyFields['motivo'], 'Solicitado por Verificación / Almacén');

    // 3) Ruta en_curso (en calle): traslado muestra ↩ Devolver a verificación en mr_no y exige foto
    estadoRuta = 'en_curso';
    lista = [paradaActual(cargada: true)];
    await montar(tester, MiRutaPantalla(key: const ValueKey('r_encurso'), api: api, rutaId: 95));
    await tocar(tester, 'mr_ir');
    expect(find.text('↩ Devolver a verificación'), findsOneWidget);
    await tocar(tester, 'mr_no');
    expect(find.text('obligatoria'), findsOneWidget);
    await tocar(tester, 'mr_motivo_Solicitado por Verificación');
    await tocar(tester, 'mr_no_enviar');
    expect(find.text('Falta la foto de lo que pasó: es obligatoria.'), findsOneWidget);
    expect(enviados, hasLength(2));
  });

  testWidgets('coordinación saca parada de ruta activa en ParadaPantalla, Proceso y TrasladoDetallePanel, y cola offline sincroniza sin foto', (tester) async {
    final enviados = <http.Request>[];
    var enRutaTraslado = true;

    final api = Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviados.add(r);
        if (r.url.path.endsWith('/paradas/81/quitar')) {
          enRutaTraslado = false;
        }
        return respuestaJson({'success': 1, 'ok': true, 'msg': 'Devuelto a Verificación › Por asignar.'});
      }
      if (r.url.path.endsWith('/mi-panel/rutas/99')) {
        return respuestaJson({
          'success': 1,
          'ruta': {
            'id': 99,
            'estado': 'en_curso',
            'mia': false,
            'arma': true,
            'chofer': 'Pedro Chofer',
            'nombre': 'Ruta Norte',
            'paradas': 1,
            'hechas': 0,
            'salida': {'nombre': 'GHM OIL'},
            'lista': [
              _parada(81, 'Lubricantes Sur', mas: {'traslado': true, 'folio': 'TR2026/0081'}),
            ],
          },
        });
      }
      if (r.url.path.endsWith('/proceso/datos')) {
        return respuestaJson({
          'success': true,
          'pedidos': [
            {
              'id': 801,
              'clase': 'traslado',
              'folio': 'TR-801',
              'estado': 'ruta',
              'estado_label': 'En ruta',
              'chofer': 'Pedro Chofer',
              'total': 120,
              'acciones': <String>[],
              'traslado': {'origen': 'GHM OIL', 'destino': 'Lubricantes Sur', 'lineas': 2},
              'ruta': {'id': 99, 'parada': 81, 'nombre': 'Por entregar', 'chofer': 'Pedro Chofer', 'tocar': false, 'devolver_verif': true},
            },
          ],
          'hay_mas': false,
          'conteos': {},
          'rutas_abiertas': 0,
        });
      }
      if (r.url.path.endsWith('/mi-panel/traslados/801')) {
        return respuestaJson({
          'ok': true,
          'id': 801,
          'folio': 'TR-801',
          'estado': enRutaTraslado ? 'ruta' : 'logistica',
          'estado_label': enRutaTraslado ? 'En camino' : 'Por asignar ruta',
          'paso': enRutaTraslado ? 5 : 4,
          'chofer': enRutaTraslado ? 'Pedro Chofer' : '',
          'total': 120,
          'origen': {'nombre': 'GHM OIL'},
          'destino': {'nombre': 'Lubricantes Sur'},
          'ruta_activa': enRutaTraslado
              ? {'id': 99, 'parada': 81, 'estado': 'en_curso', 'nombre': 'Por entregar', 'chofer': 'Pedro Chofer'}
              : null,
          'puede': enRutaTraslado
              ? {'sacar_de_ruta': true, 'verificar': false}
              : {'sacar_de_ruta': false, 'verificar': true, 'devolver_predespacho': true},
          'lineas': [
            {'id': 21, 'producto': 'Aceite', 'cantidad': '2', 'unidad': 'Bultos', 'ok': true, 'alcanza': true, 'hay': '8', 'subtotal': 120},
          ],
          'fotos': {},
          'historial': [],
        });
      }
      return respuestaJson({'success': true});
    }));

    // A) Coordinación desde ParadaPantalla (mr_sacar_verif)
    await montar(tester, MiRutaPantalla(api: api, rutaId: 99));
    await tocar(tester, 'mr_parada_81');
    expect(find.byKey(const ValueKey('mr_sacar_verif')), findsOneWidget);
    await tocar(tester, 'mr_sacar_verif');
    await tocar(tester, 'motivo_sacar_Cambio de ruta o chofer');
    await tocar(tester, 'confirmar_sacar_verif');
    expect(enviados.last.url.path, endsWith('/mi-panel/rutas/paradas/81/quitar'));
    expect(enviados.last.bodyFields['motivo'], 'Cambio de ruta o chofer');

    // B) Desde Proceso de facturación (devolver-verif-801)
    await montar(
      tester,
      ProcesoPasoPantalla(
        api: api,
        paso: const {
          'clave': 'verificacion',
          'titulo': 'Verificación',
          'ico': '🔍',
          'vistas': [
            {'clave': 'verificados', 'nombre': 'Verificados', 'hecho': true},
          ],
        },
        inicio: const {'traslados': true, 'periodos': [], 'conteos': {}},
      ),
    );
    expect(find.byKey(const ValueKey('devolver-verif-801')), findsOneWidget);
    await tocar(tester, 'devolver-verif-801');
    await tocar(tester, 'motivo_sacar_Otro motivo');
    await tester.enterText(find.byKey(const ValueKey('motivo_sacar_otro')), 'Faltó incluir caja adicional');
    await tocar(tester, 'confirmar_sacar_verif');
    expect(enviados.last.url.path, endsWith('/mi-panel/rutas/paradas/81/quitar'));
    expect(enviados.last.bodyFields['motivo'], 'Faltó incluir caja adicional');

    // C) Desde TrasladoDetallePanelPantalla: saca de ruta y enseguida habilita devolver a predespacho
    enRutaTraslado = true;
    await montar(tester, TrasladoDetallePanelPantalla(api: api, id: 801));
    expect(find.byKey(const ValueKey('tp_bloque_sacar_ruta')), findsOneWidget);
    expect(find.textContaining('En ruta (Por entregar) con Pedro Chofer'), findsOneWidget);
    expect(find.byKey(const ValueKey('tp_devolver_predespacho')), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('tp_motivo_sacar_ruta')), 'Revisión de bultos');
    await tocar(tester, 'tp_sacar_de_ruta');
    expect(enviados.last.url.path, endsWith('/mi-panel/rutas/paradas/81/quitar'));
    expect(enviados.last.bodyFields['motivo'], 'Revisión de bultos');
    expect(find.byKey(const ValueKey('tp_devolver_predespacho')), findsOneWidget);
  });

  test('ColaEntregasRutaOffline sincroniza acción no_entregada sin fotos usando POST normal', () async {
    final enviados = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      enviados.add(r);
      return respuestaJson({'success': 1, 'msg': 'Devuelto a verificación.'});
    }));
    ColaEntregasRutaOffline.reiniciarParaPruebas();
    ColaEntregasRutaOffline.carpetaDePrueba = Directory('${carpeta.path}/cola_off');
    addTearDown(ColaEntregasRutaOffline.reiniciarParaPruebas);
    await ColaEntregasRutaOffline.instancia.encolar(
      EntregaRutaPendiente(
        usuarioId: 1,
        rutaId: 95,
        paradaId: 71,
        pedidoId: 571,
        esTraslado: true,
        cliente: 'Tienda El Mayor',
        accion: 'no_entregada',
        motivo: 'Caja húmeda en almacén',
        fotos: const [],
        creadoEnIso: '2026-12-29T10:00:00Z',
        timestampMs: 1798538400000,
      ),
    );
    final subidos = await ColaEntregasRutaOffline.instancia.sincronizar(api, 1);
    expect(subidos, 1);
    expect(enviados.single.url.path, endsWith('/mi-panel/rutas/paradas/71/no-entregada'));
    expect(enviados.single.bodyFields['motivo'], 'Caja húmeda en almacén');
  });
}
