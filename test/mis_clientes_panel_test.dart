import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/pantallas/mis_clientes_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

Map<String, dynamic> _inicioJson({bool puedeGestionar = false, bool puedeCrear = false}) => {
      'ok': true,
      'moneda': r'$',
      'dias_alerta': 30,
      'filtro_alerta': 'vencidos_30',
      'mostrar_vendedores': false,
      'puede_gestionar': puedeGestionar,
      'puede_crear_cliente': puedeCrear,
      'expediente_disponible': true,
      'ficha_credito_disponible': true,
      'vendedor_actual_nombre': 'Vendedor Uno',
      'ubicaciones': [
        {'id': 1, 'nombre': 'Principal'},
      ],
      'hoy': '2026-12-30',
      'filtros': {
        'todos': 'Todos',
        'con_deuda': 'Con deuda',
        'vencidos_30': 'Vencidos +30 días',
        'toca_contactar': 'Toca contactar',
        'con_ficha': 'Con ficha',
        'sin_ficha': 'Sin ficha',
        'falta_expediente': 'Falta fotos / expediente',
      },
      'sin_visita': {
        'mas_1_mes': {'meses': 1, 'etiqueta': 'Última visita hace +1 mes'},
        'nunca': {'meses': null, 'etiqueta': 'Nunca visitados'},
      },
      'ordenes': {
        'deuda': 'Mayor deuda',
        'nombre': 'Nombre',
        'visita': 'Sin visitar hace más tiempo',
      },
      'vendedores': [],
      'motivos': {'cobro': 'Cobro'},
      'motivo_analisis_nombre': 'Análisis de CxC',
      'resultados': {'contesto': 'Contestó'},
    };

Map<String, dynamic> _datosJson() => {
      'ok': true,
      'success': true,
      'total': 1,
      'pagina': 1,
      'paginas': 1,
      'por_pagina': 40,
      'resumen': {
        'clientes': 1,
        'facturas': 2,
        'facturado': 500.0,
        'abonado': 150.0,
        'falta': 350.0,
      },
      'conteos': {
        'todos': 2,
        'con_deuda': 1,
        'vencidos_30': 1,
        'toca_contactar': 1,
        'con_ficha': 1,
        'sin_ficha': 1,
        'falta_expediente': 2,
        'sin_visita': {'mas_1_mes': 0, 'nunca': 1},
      },
      'clientes': [
        {
          'id': 501,
          'nombre': 'Distribuidora Alfa',
          'empresa': 'Alfa CA',
          'rif': 'J-12345678-9',
          'telefono': '04141234567',
          'vendedor': 'Vendedor Uno',
          'deuda': 350.0,
          'dias_vencidos': 42,
          'hay_que_llamarlo': true,
          'ultima_visita': null,
          'dias_sin_visitar': null,
          'ultima_gestion': '2026-12-20',
          'total_gestiones': 2,
          'compromiso': '2026-12-30',
          'toca_contactar': true,
          'ficha_existe': true,
          'ficha_completa': true,
          'ficha_llenos': 9,
          'ficha_total': 9,
          'expediente_listos': 2,
          'expediente_total': 7,
          'expediente_completo': false,
        },
      ],
    };

Map<String, dynamic> _fichaJson({
  required bool puedeGestionar,
  bool fichaCompleta = false,
  Map<String, dynamic>? archivos,
}) {
  final arch = archivos ?? const <String, dynamic>{};
  return {
    'ok': true,
    'success': true,
    'moneda': r'$',
    'puede_gestionar': puedeGestionar,
    'cliente': {
      'id': 501,
      'nombre': 'Distribuidora Alfa',
      'empresa': 'Alfa CA',
      'rif': 'J-12345678-9',
      'telefono': '04141234567',
      'correo': 'alfa@ejemplo.com',
      'direccion': 'Av. Principal',
      'vendedor': 'Vendedor Uno',
    },
    'deuda': 350.0,
    'sin_procesar': {'cantidad': 0, 'total': 0},
    'dias_vencidos': 42,
    'dias_alerta': 30,
    'hay_que_llamarlo': true,
    'facturas': [
      {'id': 1, 'numero': 'F-100', 'fecha': '2026-11-10', 'vence': '2026-11-18', 'saldo': 350.0, 'total': 500.0, 'estado': 'vencida', 'dias_vencidos': 42},
    ],
    'facturas_pagadas': [],
    'resumen_documentos': {'pendientes': 1, 'pagadas': 0},
    'ultima_visita': null,
    'visitas': [
      {'fecha': '20/11/2026', 'origen': 'evaluacion', 'tipo': 'Evaluación', 'porcentaje': 85, 'resultado': 'Evaluación', 'observacion': 'Local en orden', 'quien': 'Gerente'},
    ],
    'gestiones': [],
    'ficha_credito': {
      'disponible': true,
      'estado': {
        'existe': fichaCompleta,
        'completa': fichaCompleta,
        'llenos': fichaCompleta ? 9 : 0,
        'total': 9,
        'faltan': fichaCompleta ? [] : ['Tipo de negocio', 'Punto de referencia'],
      },
      'datos': {
        'razon_social': 'Alfa CA',
        'direccion': 'Av. Principal',
        'rif': 'J-12345678-9',
        'telefono_1': '04141234567',
        'referencias_comerciales': [],
      },
    },
    'expediente': {
      'disponible': true,
      'estado': {
        'archivos': arch,
        'obligatorios_listos': arch.length,
        'obligatorios_total': 7,
        'opcionales_listos': 0,
        'completo': arch.length >= 7,
        'faltan': ['Cédula', 'RIF'],
      },
    },
  };
}

Future<void> _esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 80 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump();
  }
}

void main() {
  testWidgets('MiPanelPantalla muestra tarjeta Mis Clientes cuando secciones.mis_clientes es true', (tester) async {
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'favoritos': [],
          'puede_metas': false,
          'puede_solicitar': false,
          'puede_presupuestar': false,
          'conv_propia': 1,
          'pasos': {},
          'proceso_por_hacer': 0,
          'por_hacer_pasos': {},
          'estados_pedido': {},
          'periodos_pedido': {},
          'mis_clientes_resumen': {'total': 18, 'con_deuda': 6, 'vencidos_30': 2, 'deuda_total': 1250.0},
          'datos': {
            'secciones': {'mis_clientes': true},
            'pedidos': [],
            'filtros': {},
            'solicitudes': [],
            'presupuestos': [],
            'descuentos': [],
            'asistencias': null,
            'mi_aviso': null,
          },
        });
      }
      return respuestaJson({'ok': true});
    });

    final api = Api(cliente: mock)..token = 'tok';
    final estado = AppEstado(api: api, almacen: AlmacenFalso('tok'))
      ..arranque = Arranque.fromJson({
        'ok': true,
        'usuario': {'id': 1, 'username': 'vend', 'nombre': 'Vendedor Test'},
        'perfil': {'iniciales': 'VT', 'color': '#0F766E', 'rol': 'Vendedor'},
        'permisos': {'admin': false},
        'herramientas_propias': [],
        'servidor': {'ahora': '2026-12-30 10:00:00', 'zona': 'America/Caracas', 'capacidades': []},
      });

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: estado,
        child: const MaterialApp(home: MiPanelPantalla()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mis Clientes'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
    expect(find.text('2 vencidos +30 d'), findsOneWidget);
  });

  testWidgets('MisClientesPanelPantalla carga lista, chip Con ficha, pastillas, exporta PDF/Excel y oculta Llamar/WhatsApp', (tester) async {
    String? exportado;
    String? ultimoFiltroQuery;
    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/mi-panel/mis-clientes/inicio')) {
        return respuestaJson(_inicioJson(puedeGestionar: false, puedeCrear: false));
      }
      if (req.url.path.endsWith('/mi-panel/mis-clientes/datos')) {
        ultimoFiltroQuery = req.url.query;
        return respuestaJson(_datosJson());
      }
      if (req.url.path.endsWith('/mi-panel/mis-clientes/501/ficha')) {
        return respuestaJson(_fichaJson(puedeGestionar: false, fichaCompleta: true));
      }
      return respuestaJson({'ok': true});
    });

    final api = Api(cliente: mock)..token = 'tok';
    await tester.pumpWidget(
      MaterialApp(
        home: MisClientesPanelPantalla(
          api: api,
          exportarArchivo: (url, nombre, {required excel}) async {
            exportado = '$nombre:${excel ? 'xlsx' : 'pdf'}';
            return null;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Distribuidora Alfa'), findsOneWidget);
    expect(find.text('FALTA POR PAGAR'), findsOneWidget);
    expect(find.text('Ficha completa'), findsOneWidget);
    expect(find.text('Falta fotos (2/7)'), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_btn_nuevo')), findsNothing);

    // Tocar chip rápido Con ficha
    await tester.tap(find.byKey(const ValueKey('mc_chip_con_ficha')));
    await tester.pumpAndSettle();
    expect(ultimoFiltroQuery, contains('con_ficha'));

    await tester.tap(find.byKey(const ValueKey('mc_btn_pdf')));
    await tester.pumpAndSettle();
    expect(exportado, 'mis_clientes.pdf:pdf');

    await tester.tap(find.byKey(const ValueKey('mc_btn_excel')));
    await tester.pumpAndSettle();
    expect(exportado, 'mis_clientes.xlsx:xlsx');

    // Abrir ficha
    await tester.tap(find.text('Distribuidora Alfa'));
    await tester.pumpAndSettle();

    // Teléfono visible como texto plano, SIN botones de Llamar ni WhatsApp
    expect(find.text('04141234567'), findsOneWidget);
    expect(find.text('Llamar'), findsNothing);
    expect(find.text('WhatsApp'), findsNothing);

    // Ir a pestaña Gestiones / Histórico y confirmar que no muestra botones de gestión
    final tabGestiones = find.text('Gestiones / Histórico');
    await tester.ensureVisible(tabGestiones);
    await tester.tap(tabGestiones);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mc_btn_gestion')), findsNothing);
    expect(find.byKey(const ValueKey('mc_btn_analisis')), findsNothing);
  });

  testWidgets('Nuevo cliente sin ficha y con ficha envían payload esperado y suben foto', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final tmpDir = Directory.systemTemp.createTempSync('mc_panel_test_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final fakeImg = File('${tmpDir.path}/fachada.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0]);

    Map<String, dynamic>? ultimoPostCliente;
    var subioFoto = false;

    final mock = MockClient.streaming((req, bodyStream) async {
      final path = req.url.path;
      final bodyBytes = await bodyStream.toBytes();
      if (path.endsWith('/mi-panel/mis-clientes/inicio')) {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(_inicioJson(puedeCrear: true)))), 200, headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/mi-panel/mis-clientes/datos')) {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(_datosJson()))), 200, headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/mi-panel/mis-clientes/clientes')) {
        ultimoPostCliente = jsonDecode(utf8.decode(bodyBytes)) as Map<String, dynamic>;
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'ok': true, 'msg': 'Cliente creado.', 'cliente': {'id': 777, 'nombre': 'Nuevo'}}))),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/mi-panel/mis-clientes/777/expediente')) {
        subioFoto = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({'ok': true, 'msg': 'Foto guardada.'}))),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'ok': true}))), 200, headers: {'content-type': 'application/json'});
    });

    final api = Api(cliente: mock)..token = 'tok';
    await tester.pumpWidget(
      MaterialApp(
        home: MisClientesPanelPantalla(
          api: api,
          elegirArchivo: (slot, esPdf) async => (archivo: fakeImg, nombre: 'fachada.jpg'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Abrir pantalla Nuevo cliente
    await tester.tap(find.byKey(const ValueKey('mc_btn_nuevo')));
    await tester.pumpAndSettle();

    // Cambiar a modo Con ficha
    await tester.tap(find.text('Con ficha'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('nc_first_name')), 'Luis');
    await tester.enterText(find.byKey(const ValueKey('nc_last_name')), 'Mendez');
    await tester.enterText(find.byKey(const ValueKey('nc_doc_num')), '18123456');
    await tester.enterText(find.byKey(const ValueKey('nc_mobile')), '04141112233');
    await tester.enterText(find.byKey(const ValueKey('nc_direccion')), 'Av. Este 12');

    // Campos obligatorios de ficha
    await tester.enterText(find.byKey(const ValueKey('nc_tipo_negocio')), 'Abasto');
    await tester.enterText(find.byKey(const ValueKey('nc_punto_ref')), 'Frente al banco');
    await tester.enterText(find.byKey(const ValueKey('nc_c1_nombre')), 'Luis');
    await tester.enterText(find.byKey(const ValueKey('nc_c1_cargo')), 'Dueño');

    await tester.enterText(find.byKey(const ValueKey('nc_ref_marcas_0')), 'Polar');
    await tester.enterText(find.byKey(const ValueKey('nc_ref_dist_0')), 'Dist. Oeste');

    // Elegir foto opcional
    await tester.tap(find.byKey(const ValueKey('nc_pick_foto_fachada')));
    await tester.pumpAndSettle();
    expect(find.text('fachada.jpg'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nc_btn_guardar')));
    await _esperarDisco(tester, () => subioFoto);
    await tester.pumpAndSettle();

    expect(ultimoPostCliente?['modo'], 'con_ficha');
    expect(ultimoPostCliente?['tipo_negocio'], 'Abasto');
    expect(subioFoto, isTrue);
  });

  testWidgets('FichaMisClientesPantalla guarda ficha de credito, sube/elimina foto y muestra botones gestion', (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('mc_ficha_test_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final fakeImg = File('${tmpDir.path}/local.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0]);

    var guardoFicha = false;
    var subioExp = false;
    var eliminoExp = false;

    final mock = MockClient.streaming((req, bodyStream) async {
      final path = req.url.path;
      await bodyStream.toBytes();
      if (path.endsWith('/mi-panel/mis-clientes/501/ficha')) {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(_fichaJson(puedeGestionar: true)))), 200, headers: {'content-type': 'application/json'});
      }
      if (path.endsWith('/mi-panel/mis-clientes/501/ficha-credito')) {
        guardoFicha = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'ok': true,
            'msg': 'Ficha completa.',
            'estado': {'existe': true, 'completa': true, 'llenos': 9, 'total': 9, 'faltan': []},
          }))),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/mi-panel/mis-clientes/501/expediente')) {
        subioExp = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'ok': true,
            'msg': 'Foto guardada.',
            'estado': {
              'archivos': {
                'foto_fachada': {'slot': 'foto_fachada', 'nombre_original': 'local.jpg', 'tamano': '12 KB', 'url': ''},
              },
              'obligatorios_listos': 1,
              'obligatorios_total': 7,
              'opcionales_listos': 0,
              'completo': false,
              'faltan': ['Cédula'],
            },
          }))),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/mi-panel/mis-clientes/501/expediente/foto_fachada/eliminar')) {
        eliminoExp = true;
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'ok': true,
            'msg': 'Quitado.',
            'estado': {
              'archivos': {},
              'obligatorios_listos': 0,
              'obligatorios_total': 7,
              'opcionales_listos': 0,
              'completo': false,
              'faltan': ['Fachada de frente'],
            },
          }))),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode({'ok': true}))), 200, headers: {'content-type': 'application/json'});
    });

    final api = Api(cliente: mock)..token = 'tok';
    await tester.pumpWidget(
      MaterialApp(
        home: FichaMisClientesPantalla(
          api: api,
          clienteId: 501,
          nombreInicial: 'Distribuidora Alfa',
          moneda: r'$',
          motivos: const {'cobro': 'Cobro'},
          motivoAnalisisNombre: 'Análisis de CxC',
          resultados: const {'contesto': 'Contestó'},
          hoy: '2026-12-30',
          elegirArchivo: (slot, esPdf) async => (archivo: fakeImg, nombre: 'local.jpg'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Ir a Ficha crédito y guardar
    await tester.tap(find.text('Ficha crédito (0/9)'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('fc_btn_guardar')),
      300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('fc_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fc_btn_guardar')));
    await tester.pumpAndSettle();
    expect(guardoFicha, isTrue);
    expect(find.text('Ficha crédito (9/9)'), findsOneWidget);

    // Ir a Fotos / Exp, subir foto y eliminarla
    await tester.tap(find.text('Fotos / Exp (0/7)'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('mc_exp_subir_foto_fachada')),
      300,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('mc_exp_subir_foto_fachada')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mc_exp_subir_foto_fachada')));
    await _esperarDisco(tester, () => subioExp);
    await tester.pumpAndSettle();
    expect(subioExp, isTrue);
    expect(find.text('Fotos / Exp (1/7)'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('mc_exp_quitar_foto_fachada')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mc_exp_quitar_foto_fachada')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Quitar')));
    await tester.pumpAndSettle();
    expect(eliminoExp, isTrue);
    expect(find.text('Fotos / Exp (0/7)'), findsOneWidget);

    // Ir a Gestiones / Histórico y verificar botones
    final tabGestiones = find.text('Gestiones / Histórico');
    await tester.ensureVisible(tabGestiones);
    await tester.tap(tabGestiones);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mc_btn_gestion')), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_btn_analisis')), findsOneWidget);
  });
}
