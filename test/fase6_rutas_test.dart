import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/visita_estado.dart';
import 'package:chat_ghm/pantallas/mis_clientes.dart';
import 'package:chat_ghm/pantallas/planificar_rutas.dart';
import 'package:chat_ghm/pantallas/visita_nueva.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Future<LecturaGps> gpsBien({bool pedirPermiso = true}) async => const LecturaGps(estado: 'ok', lat: 9.7458, lon: -63.1833, precision: 8);

Future<LecturaGps> gpsSinPermiso({bool pedirPermiso = true}) async => const LecturaGps.sin('pedir');

/// `rutas/evaluar/{cliente}/datos` (`VisitasController::chatVisita`).
Map<String, dynamic> datosVisitaJson({List<Map<String, dynamic>>? plantilla, List<Map<String, dynamic>> vencidas = const []}) => {
      'success': 1,
      'cliente': {
        'id': 55,
        'nombre': 'ZZ Bodega La Esquina',
        'ci': 'J-123',
        'codigo': 'GHM-55',
        'zona': 'Norte',
        'vendedor': 'Ana Pérez',
        'mobile': '04141234567',
        'direccion': 'Av. Bolívar',
        'position': '9.7457,-63.1832',
        'tiene_ubicacion': true,
        'tiene_entrega': true,
        'pendiente_entrega': false,
      },
      'radio_metros': 500,
      'ultima': null,
      'plantilla': plantilla ??
          [
            {
              'nombre': 'Exhibición',
              'items': [
                {'texto': 'Orden del anaquel', 'tipo': 'puntuacion', 'puntos_max': 10},
                {'texto': 'Productos visibles', 'tipo': 'checklist', 'opciones': ['Aceite', 'Grasa']},
              ],
            },
          ],
      'aviso_plantilla': null,
      'url_pedido': 'https://sistema.example.com/pos/create?sale_type=sales_order&contact_id=55&visita=55',
      'url_pedido_pop': null,
      'url_cobro': 'https://sistema.example.com/cxc2?embedded=1&contact_id=55',
      'parada_id': 321,
      'parada_ruta_id': 900,
      'comprobantes': [],
      'max_fotos': 4,
      'descuento_especial': null,
      'facturas_vencidas': vencidas,
      'moneda': '\$',
    };

void main() {
  test('whatsappDe: solo los móviles venezolanos, con el 58 delante', () {
    expect(whatsappDe('0414-123.45.67'), '584141234567');
    expect(whatsappDe('4241234567'), '584241234567');
    expect(whatsappDe('+58 416 1234567'), '584161234567');
    expect(whatsappDe('0291-6411234'), isNull, reason: 'un fijo de Maturín no tiene WhatsApp');
    expect(whatsappDe(''), isNull);
  });

  test('la visita arma el checklist_json como la web: ramas, checklist y facturas vencidas con su observación', () async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/observacion')) {
        return respuestaJson({
          'success': 1,
          'msg': 'Observación guardada.',
          'nueva': 77,
          'observaciones': [
            {'id': 77, 'texto': 'Promete pagar el viernes', 'usuario': 'Ana Pérez', 'fecha': '22/10/2026 09:10 am'},
          ],
        });
      }
      return respuestaJson(datosVisitaJson(plantilla: [
        {
          'nombre': 'Cobranza',
          'items': [
            {'texto': '¿El cliente tiene factura vencida?', 'tipo': 'si_no', 'campos': [{'label': 'Observación', 'tipo': 'text'}]},
            {'texto': '¿Tiene exhibidor?', 'tipo': 'si_no', 'desplegar_cuando': 'si', 'campos': [{'label': 'Marca', 'tipo': 'text'}]},
            {'texto': 'Trato del encargado', 'tipo': 'puntuacion', 'puntos_max': 5},
            {'texto': 'Qué compra', 'tipo': 'checklist', 'opciones': [{'nombre': 'Aceite'}, 'Grasa']},
          ],
        },
      ], vencidas: [
        {'id': 9001, 'tipo': 'Factura', 'numero': 'F-100', 'fecha': '2026-09-10', 'vence': '2026-09-17', 'dias_vencidos': 35, 'total': 1000, 'pagado': 200, 'saldo': 800, 'observaciones': []},
      ]));
    }));
    final v = VisitaEstado(api: api, clienteId: 55, parada: 321, rutaId: 900, conv: 40, leerGps: gpsBien);
    await v.cargar();
    await Future<void>.delayed(Duration.zero);
    expect(v.hayGps, isTrue);
    expect(v.pasos, ['ubicacion', 'llegada', 'cat0', 'fotos', 'acciones', 'cierre']);

    final items = v.cats.first.items;
    final factura = items[0];
    expect(factura.esFacturaVencida, isTrue);
    expect(factura.respuesta, 'si', reason: 'nace en «Sí» cuando el sistema ya sabe que tiene vencidas');
    expect(factura.campos, isEmpty, reason: 'sus campos sueltos sobran: debajo van las facturas');
    expect(v.revisarCategoria(0), contains('Falta la observación de la factura F-100'));

    items[1].respuesta = 'si';
    items[1].valores['Marca'] = ' GHM ';
    items[2]
      ..puntos = 4
      ..observacion = 'Atento';
    items[3].opciones.first.seleccionada = true;
    expect(await v.guardarObsFactura(v.facturasVencidas.first, ' Promete pagar el viernes '), isNull);
    expect(v.revisar(), isEmpty);

    final json = v.recoger();
    expect(json.single['categoria'], 'Cobranza');
    final salida = (json.single['items'] as List).cast<Map<String, dynamic>>();
    expect(salida[0]['valores'], [
      {'label': 'Factura F-100 · 35 días vencida', 'valor': 'Total \$ 1.000,00 · abonado \$ 200,00 · debe \$ 800,00 · Observación: Promete pagar el viernes'},
    ]);
    expect(salida[0]['desplegar_cuando'], 'ambos');
    expect((salida[0]['facturas_vencidas'] as List).single['observaciones'], ['Promete pagar el viernes']);
    expect(salida[1]['valores'], [
      {'label': 'Marca', 'valor': 'GHM'},
    ]);
    expect(salida[1]['campos'], [
      {'label': 'Marca', 'tipo': 'text'},
    ]);
    expect(salida[1]['campos_no'], isEmpty);
    expect(salida[2], {'texto': 'Trato del encargado', 'tipo': 'puntuacion', 'puntos': 4, 'puntos_max': 5, 'observacion': 'Atento'});
    expect(salida[3]['opciones'], [
      {'nombre': 'Aceite', 'seleccionada': true},
      {'nombre': 'Grasa', 'seleccionada': false},
    ]);
    expect(v.puntuar(), (puntos: 4, maximo: 5, pct: 80));

    v
      ..resultado = 'cobro'
      ..confirmo = true;
    final campos = v.camposDelEnvio();
    expect(campos['tipo'], 'evaluacion');
    expect(campos['latitud'], '9.7458');
    expect(campos['obs_factura[0]'], '77', reason: 'ata la observación a la visita');
    expect(campos['confirmo_ubicacion'], '1');
    expect(campos['parada_id'], '321');
    expect(campos['chat_conv'], '40');
    expect(jsonDecode(campos['checklist_json']!), isA<List<dynamic>>());
    expect(v.faltaParaGuardar(), ['Hace falta al menos una foto de la visita.']);
  });

  testWidgets('sin permiso de ubicación la visita no empieza y ofrece activarla', (tester) async {
    final api = Api(cliente: MockClient((r) async => respuestaJson(datosVisitaJson())));
    await tester.pumpWidget(MaterialApp(home: VisitaPantalla(api: api, cliente: 55, leerGps: gpsSinPermiso)));
    await tester.pumpAndSettle();
    expect(find.text('📍 Activa la ubicación para empezar la visita'), findsOneWidget);
    expect(find.text('📍 Activar ubicación'), findsOneWidget);
    expect(find.text('Activa la ubicación para continuar'), findsOneWidget);
    expect(find.text('Continuar ›'), findsNothing);
  });

  testWidgets('la visita: ubicación, llegada a la parada y una categoría que no deja pasar a medias', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/llegada')) return respuestaJson({'success': true, 'hora': '09:10'});
      return respuestaJson(datosVisitaJson());
    }));
    // Sin `ruta`: la de la parada la dice el servidor (`parada_ruta_id`), como al abrirla desde «Asignada».
    await tester.pumpWidget(MaterialApp(home: VisitaPantalla(api: api, cliente: 55, parada: 321, conv: 40, leerGps: gpsBien)));
    await tester.pumpAndSettle();
    expect(find.text('📍 ¿Estás en la ubicación de este cliente?'), findsOneWidget);
    expect(find.text('Contesta para continuar'), findsOneWidget);

    await tester.tap(find.text('Sí, estoy aquí'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Estás en la dirección del cliente'), findsOneWidget);
    await tester.tap(find.text('Continuar ›'));
    await tester.pumpAndSettle();

    expect(find.text('📍 Llegaste a ZZ Bodega La Esquina'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Iniciar visita con evaluación'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Iniciar visita con evaluación'));
    await tester.pumpAndSettle();
    expect(pedidos.where((r) => r.method == 'POST').single.url.path, endsWith('/rutas/planificadas/900/clientes/321/llegada'));

    expect(find.text('Exhibición'), findsOneWidget);
    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('Completa esta parte para seguir:'), findsOneWidget);
    expect(find.text('Falta la observación en: Orden del anaquel'), findsOneWidget);
    expect(find.text('Elige al menos una opción en: Productos visibles'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Todo ordenado');
    await tester.tap(find.text('Aceite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('📸 Fotos de la visita'), findsOneWidget);

    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('Toma al menos una foto de la visita para seguir.'), findsOneWidget, reason: 'toda visita lleva al menos una foto');

    // «Atrás» vuelve a la categoría con lo que se contestó.
    await tester.tap(find.byTooltip('Atrás'));
    await tester.pumpAndSettle();
    expect(find.text('Todo ordenado'), findsOneWidget);
  });

  testWidgets('Mis clientes: la ruta de hoy, la cartera con su deuda y armarse la ruta', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      final p = r.url.path;
      if (p.endsWith('/rutas/chat/inicio')) {
        return respuestaJson({
          'success': true,
          'yo': {'id': 7, 'nombre': 'Ana Pérez'},
          'puede_mi_ruta': true,
          'puede_planificar': false,
          'puede_armar': true,
          'puede_evaluar': true,
          'max_fotos': 4,
          'dias_alerta': 15,
          'hoy': '2026-10-22',
        });
      }
      if (p.endsWith('/rutas/chat/mi-ruta')) {
        return respuestaJson({
          'success': true,
          'fecha': '2026-10-22',
          'hoy': '2026-10-22',
          'vendedor_id': 7,
          'elige_vendedor': false,
          'vendedores': [
            {'id': 7, 'nombre': 'Ana Pérez'},
          ],
          'puede_evaluar': true,
          'puede_planificar': false,
          'ruta': {
            'id': 900,
            'nombre': 'Ruta Maturín norte',
            'fecha': '2026-10-22',
            'estado': 'en_progreso',
            'notas': '',
            'vendedor': 'Ana Pérez',
            'total': 2,
            'visitados': 1,
            'paradas': [
              {'id': 321, 'orden': 1, 'contact_id': 55, 'nombre': 'ZZ Bodega La Esquina', 'mobile': '04141234567', 'direccion': 'Av. Bolívar', 'destino': 'Av. Bolívar, Maturín', 'estado': 'pendiente', 'resultado': '', 'nota': '', 'hora_llegada': null, 'hora_visita': null},
              {'id': 322, 'orden': 2, 'contact_id': 56, 'nombre': 'ZZ Ferretería', 'mobile': '', 'direccion': '', 'destino': '', 'estado': 'visitado', 'resultado': 'cobro', 'nota': 'Pagó', 'hora_llegada': '08:10', 'hora_visita': '08:30'},
            ],
          },
        });
      }
      if (p.endsWith('/rutas/chat/mis-clientes')) {
        return respuestaJson({
          'success': true,
          'vendedor_id': 7,
          'filtro': 'todos',
          'total': 1,
          'deuda_total': 150.5,
          'pagina': 1,
          'por_pagina': 40,
          'hay_mas': false,
          'clientes': [
            {
              'id': 55,
              'nombre': 'ZZ Bodega La Esquina',
              'mobile': '04141234567',
              'direccion': 'Av. Bolívar',
              'ciudad': 'Maturín',
              'position': '',
              'ultima_visita': null,
              'con_deuda': true,
              'deuda': 150.5,
              'pendiente': false,
              'asignado': true,
              'dias_sin_visitar': null,
              'dias_vencidos': 20,
              'factura_vencida': 'F-100',
              'pendiente_entrega': false,
            },
          ],
          'conteos': {
            'todos': 1,
            'asignados': 1,
            'con_deuda': 1,
            'sin_deuda': 0,
            'visitados': 0,
            'pendientes': 0,
            'por_vencer': 0,
            'vencidos_1': 1,
            'sin_visita': {'mas_1_mes': 0, 'mas_3_meses': 0, 'mas_6_meses': 0, 'nunca': 1},
          },
        });
      }
      return respuestaJson({'success': true, 'ruta_id': 900, 'fecha': '2026-10-22', 'agregados': 1, 'repetidos': 0, 'msg': 'Se agregó 1 cliente a tu ruta de hoy.'});
    }));
    await tester.pumpWidget(MaterialApp(home: MisClientesPantalla(api: api, conv: 40)));
    await tester.pumpAndSettle();
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('🛣️ Ruta Maturín norte'), findsOneWidget);
    expect(find.text('🚀 Iniciar visita'), findsOneWidget);
    expect(find.text('🔁 Visitar de nuevo'), findsOneWidget);
    expect(find.text('💵 Cobró'), findsOneWidget);
    expect(pedidos.firstWhere((r) => r.url.path.endsWith('/mi-ruta')).url.queryParameters['fecha'], '2026-10-22');

    await tester.tap(find.text('👥 Clientes'));
    await tester.pumpAndSettle();
    expect(find.text('💰 Debe \$150,50 · ver'), findsOneWidget);
    expect(find.text('🔴 20 días vencidos · F-100'), findsOneWidget);
    expect(find.text('🔴 Nunca visitado'), findsOneWidget);
    expect(find.text('Todos (1)'), findsOneWidget, reason: 'el desplegable lleva el conteo de cada filtro');

    await tester.tap(find.text('📌 Armar ruta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZZ Bodega La Esquina'));
    await tester.pumpAndSettle();
    expect(find.text('1 elegido'), findsOneWidget);
    await tester.tap(find.text('Armar'));
    await tester.pumpAndSettle();
    final armar = pedidos.lastWhere((r) => r.method == 'POST');
    expect(armar.url.path, endsWith('/rutas/mi-ruta/armar'));
    expect(Uri.splitQueryString(armar.body), {'contactos[0]': '55'});
    expect(find.text('Se agregó 1 cliente a tu ruta de hoy.'), findsOneWidget);
  });

  // 7 nov 2026 (Marcos): la factura en PDF de la hoja del documento, como la web (`chatDocumentoPdf`).
  testWidgets('la hoja de la factura ofrece bajarla en PDF', (tester) async {
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson({
        'success': true,
        'moneda': r'$',
        'cliente': {'id': 55, 'nombre': 'ZZ Bodega La Esquina'},
        'documento': {'tipo': 'Factura', 'numero': '122454', 'sede': 'GHMOIL', 'fecha': '2026-11-06 10:00:00', 'total': 120, 'abonado': 20, 'saldo': 100, 'es_pedido': false},
        'lineas': [
          {'producto': 'Aceite 20W50', 'cantidad': 2, 'unidad': 'und', 'precio': 60, 'subtotal': 120, 'imagen': null},
        ],
        'pagos': [],
        'pasos': [],
      });
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => verDocumento(context, api, 122454), child: const Text('abrir')))),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/rutas/chat/documento/122454'));
    final boton = find.byKey(const ValueKey('mc_doc_pdf'));
    expect(boton, findsOneWidget);
    expect(find.text('Descargar factura en PDF'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(boton).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('la hoja de la factura muestra el descuento perdido y el historial completo de movimientos', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = Api(cliente: MockClient((r) async {
      return respuestaJson({
        'success': true,
        'moneda': r'$',
        'cliente': {'id': 55, 'nombre': 'LUIS MIGUEL FUENTES CHIGUITA'},
        'documento': {'id': 127160, 'tipo': 'Factura', 'numero': '127160', 'sede': 'GHM OIL GTO', 'fecha': '2026-11-11 10:00:00', 'estado': 'Pendiente', 'total': 177.24, 'abonado': 0, 'saldo': 177.24, 'es_pedido': false},
        'descuento': {
          'titulo': 'Se le perdió el descuento',
          'tenia': 17.72,
          'pct': 10,
          'con_descuento': 159.52,
          'sin_descuento': 177.24,
          'estado': 'perdido',
          'etiqueta': '',
          'tono': 'rojo',
          'resumen': r'El total pasó de $159,52 a $177,24 (+$17,72) porque no se pagó antes del 14 de noviembre de 2026.',
          'historial': [
            {'dia': '11 nov 2026', 'hora': '10:00 a. m.', 'titulo': 'Se facturó con descuento', 'detalle': r'$159,52 en vez de $177,24.', 'tono': 'verde', 'futuro': false},
            {'dia': '15 nov 2026', 'hora': '2:40 a. m.', 'titulo': 'Se le perdió el descuento', 'detalle': r'El total pasó de $159,52 a $177,24 (+$17,72).', 'tono': 'rojo', 'futuro': false},
          ],
        },
        'historia': {
          'saldo': 177.24,
          'items': [
            {
              'clase': 'factura',
              'dia': '2026-11-11',
              'dia_titulo': '11 de noviembre de 2026',
              'hora': '10:00 a. m.',
              'titulo': 'Se emitió la factura',
              'detalle': r'3 productos · con descuento de $17,72 (10 %)',
              'monto': 159.52,
              'signo': 1,
              'saldo': 159.52,
            },
            {
              'clase': 'descuento_perdido',
              'dia': '2026-11-15',
              'dia_titulo': '15 de noviembre de 2026',
              'hora': '2:40 a. m.',
              'titulo': 'Se le perdió el descuento',
              'detalle': 'No se pagó completa antes de que terminara el 14 de noviembre de 2026.',
              'monto': 17.72,
              'signo': 1,
              'saldo': 177.24,
            },
          ],
        },
        'lineas': [
          {'producto': '15W40 SEMI SINTETICO VOLTEX 946ML', 'cantidad': 6, 'unidad': 'Pc(s)', 'precio': 10.36, 'subtotal': 62.16, 'descuento': 0},
        ],
        'pagos': [],
        'pasos': [],
      });
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => verDocumento(context, api, 127160), child: const Text('abrir')))),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mc_dto_127160')), findsOneWidget);
    expect(find.text('Se le perdió el descuento'), findsWidgets);
    // Con estado == 'perdido', el historial del descuento se abre solo para enseñar cuándo y por qué lo perdió.
    expect(find.text('Se facturó con descuento'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('Movimientos e historial'), findsOneWidget);
    expect(find.text('Se emitió la factura'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Expediente del cliente: etiquetas de faltantes, pestaña Expediente, subir PDF y eliminar', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final tmpPdf = File('${Directory.systemTemp.path}/cedula_test_${DateTime.now().microsecondsSinceEpoch}.pdf')
      ..writeAsBytesSync(const [0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x34]);
    addTearDown(() {
      if (tmpPdf.existsSync()) tmpPdf.deleteSync();
    });

    var subido = false;
    var eliminado = false;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/clientes/55/expediente') && r.method == 'POST') {
        subido = true;
        return respuestaJson({
          'success': 1,
          'msg': 'Cédula guardada.',
          'estado': {
            'archivos': {
              'cedula': {
                'slot': 'cedula',
                'archivo': 'c55_cedula.pdf',
                'url': 'https://sistema.grupohmvenezuela.com/uploads/clientes_expediente/c55_cedula.pdf',
                'nombre_original': 'cedula.pdf',
                'tamano': '1 KB',
                'cuando': '21/11/2026 17:20',
                'quien': 'Ana Pérez',
              },
            },
            'obligatorios_total': 7,
            'obligatorios_listos': 1,
            'opcionales_listos': 0,
            'completo': false,
            'faltan': ['RIF', 'Fachada de frente'],
          },
        });
      }
      if (r.url.path.endsWith('/clientes/55/expediente/cedula/eliminar') && r.method == 'POST') {
        eliminado = true;
        return respuestaJson({
          'success': 1,
          'msg': 'Archivo eliminado.',
          'estado': {
            'archivos': {},
            'obligatorios_total': 7,
            'obligatorios_listos': 0,
            'opcionales_listos': 0,
            'completo': false,
            'faltan': ['Cédula', 'RIF'],
          },
        });
      }
      return respuestaJson({
        'success': true,
        'moneda': r'$',
        'cliente': {'id': 55, 'nombre': 'ZZ Bodega La Esquina', 'rif': '', 'telefono': '', 'direccion': ''},
        'deuda': 0,
        'documentos': [],
        'pop': [],
        'expediente_disponible': true,
        'expediente_puede_subir': true,
        'expediente': {
          'archivos': {},
          'obligatorios_total': 7,
          'obligatorios_listos': 0,
          'opcionales_listos': 0,
          'completo': false,
          'faltan': ['Cédula', 'RIF', 'Fachada de frente'],
        },
        'expediente_slots': {
          'documentos': {
            'cedula': {'titulo': 'Cédula', 'ayuda': 'Documento PDF de identidad', 'obligatorio': true, 'icono': 'pdf'},
            'rif': {'titulo': 'RIF', 'ayuda': 'PDF del RIF vigente', 'obligatorio': true, 'icono': 'pdf'},
          },
          'fotos': {
            'foto_fachada': {'titulo': 'Fachada de frente', 'ayuda': 'Frente del local', 'obligatorio': true, 'icono': 'foto'},
          },
        },
      });
    }));

    await tester.pumpWidget(MaterialApp(
      home: FichaClientePantalla(
        api: api,
        cliente: 55,
        elegirArchivo: (slot, esPdf) async => (archivo: tmpPdf, nombre: 'cedula.pdf'),
      ),
    ));
    await tester.pumpAndSettle();

    // En Resumen se muestran las alertas de información faltante y el botón de subir docs/fotos.
    expect(find.text('⚠️ Falta cargar RIF / Cédula'), findsOneWidget);
    expect(find.text('⚠️ Falta teléfono'), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_ir_expediente')), findsOneWidget);

    // Tocar el botón lleva a la pestaña Expediente.
    await tester.tap(find.byKey(const ValueKey('mc_ir_expediente')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mc_exp_barra')), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_exp_subir_cedula')), findsOneWidget);

    // Subir PDF de Cédula actualiza el contador a 1/7 y muestra el botón de eliminar.
    await tester.tap(find.byKey(const ValueKey('mc_exp_subir_cedula')));
    for (var i = 0; i < 100 && !subido; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(subido, isTrue);
    expect(find.text('📄 Expediente (1/7)'), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_exp_del_cedula')), findsOneWidget);

    // Eliminar archivo tras confirmar vuelve a 0/7.
    await tester.tap(find.byKey(const ValueKey('mc_exp_del_cedula')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(eliminado, isTrue);
    expect(find.text('📄 Expediente (0/7)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Planificar rutas: el asistente arma la ruta del vendedor con sus clientes', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/rutas/search-contacto')) {
        return respuestaJson({
          'results': [
            {'id': 501, 'text': 'ZZ Ferretería — 04141234567', 'name': 'ZZ Ferretería'},
          ],
          'total': 1,
          'mas': 0,
        });
      }
      if (r.method == 'POST') return respuestaJson({'success': true, 'id': 77, 'msg': "Ruta 'Ruta 22 oct 2026' creada."});
      return respuestaJson({
        'success': true,
        'desde': '2000-01-01',
        'hasta': '',
        'hoy': '2026-10-22',
        'gerentes': [
          {'id': 12, 'nombre': 'Carlos Gerente'},
        ],
        'gerentes_asignables': [],
        'mapa': {
          '12': [
            {'id': 31, 'nombre': 'Pedro Vendedor'},
          ],
        },
        'planifica_todo': false,
        'puede_ruta_gerente': false,
        'rutas': [],
        'ruta': null,
      });
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => EditorRutaPantalla(api: api))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Paso 1 de 4 · Equipo'), findsOneWidget);
    expect(find.text('🧑‍💼 Carlos Gerente'), findsOneWidget, reason: 'con un solo gerente se enseña como dato');

    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('Elige gerente y vendedor.'), findsOneWidget);

    await tester.tap(find.text('— Elegir —'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pedro Vendedor').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('Ruta 22 oct 2026'), findsOneWidget, reason: 'el nombre nace con la fecha de hoy');

    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(pedidos.lastWhere((r) => r.url.path.endsWith('/rutas/search-contacto')).url.queryParameters['gerente_id'], '12');
    await tester.tap(find.text('ZZ Ferretería — 04141234567'));
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay clientes en la ruta.'), findsNothing);

    await tester.tap(find.text('Siguiente ›'));
    await tester.pumpAndSettle();
    expect(find.text('✅ Confirmar'), findsOneWidget);
    await tester.tap(find.text('💾 Crear ruta'));
    await tester.pumpAndSettle();

    final envio = pedidos.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/rutas/planificadas'));
    final campos = Uri.splitQueryString(envio.body);
    expect(campos['contactos[0]'], '501');
    expect(campos['vendedor_id'], '31');
    expect(campos['gerente_id'], '12');
    expect(campos['intervalo_dias'], '30');
    expect(campos['fecha'], '2026-10-22');
    expect(campos.containsKey('_method'), isFalse);
    expect(find.text('abrir'), findsOneWidget, reason: 'al guardar se cierra el asistente');
  });

  testWidgets('el calendario de visitas abre en el último día con algo y cuenta la semana entera', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          'success': true,
          'vendedor_id': 7,
          'desde': '2026-10-01',
          'hasta': '2026-10-31',
          'hoy': '2026-10-22',
          'dias': {
            '2026-10-20': [
              {'contact_id': 55, 'nombre': 'ZZ Bodega La Esquina', 'direccion': '', 'mobile': '', 'hora': '09:15', 'resultado': 'cobro', 'nota': ''},
            ],
          },
          'pendientes': {
            '2026-10-21': [
              {'contact_id': 56, 'nombre': 'ZZ Ferretería', 'direccion': '', 'mobile': '', 'estado': 'pendiente'},
            ],
          },
        })));
    await tester.pumpWidget(MaterialApp(home: CalendarioVisitasPantalla(api: api, vendedorId: 7)));
    await tester.pumpAndSettle();
    expect(find.text('⏳ ZZ Ferretería'), findsOneWidget, reason: 'hoy no tiene nada: abre en el día con algo más reciente');
    expect(find.text('✅ ZZ Bodega La Esquina'), findsNothing);

    await tester.tap(find.text('Semana'));
    await tester.pumpAndSettle();
    expect(find.textContaining('✅ 1 visitada · ⏳ 1 sin visitar'), findsOneWidget);
    expect(find.text('✅ ZZ Bodega La Esquina'), findsOneWidget);
    expect(find.text('📅 20 oct 2026 · 🕒 09:15 · 💵 Cobró'), findsOneWidget);
  });
}
