import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:chat_ghm/pantallas/paso_pedido.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:chat_ghm/pantallas/proceso_traslado.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/reportar_problema_predespacho.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

void _telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _pedidoDetalle({
  String status = 'processed',
  bool oficina = false,
  bool puedeReportar = true,
  Map<String, dynamic>? problema,
  Map<String, dynamic>? corregido,
  Map<String, dynamic> fotos = const {},
  String? factura,
  String? facturaUrl,
  String? editarFacturaUrl,
  String? devolucionUrl,
}) =>
    {
      'success': true,
      'id': 77,
      'status': status,
      'oficina': oficina,
      'puede_reportar_problema': puedeReportar,
      'problema': problema,
      'corregido': corregido,
      'factura': factura,
      'factura_url': facturaUrl,
      'editar_factura_url': editarFacturaUrl,
      'devolucion_url': devolucionUrl,
      'resumen': {'subtotal': 100, 'descuento': 0, 'impuesto': 0, 'envio': 0, 'total': 100, 'negociacion': null, 'nota': '', 'nota_interna': '', 'costo_pop': null},
      'lineas': [
        {'id': 901, 'producto': 'Aceite 20W50', 'variante': null, 'sku': 'AC-20', 'cantidad': 2, 'unidad': 'Und', 'imagen': null, 'precio': 50, 'subtotal': 100, 'apartado': false, 'ok': false, 'nota': ''},
        {'id': 902, 'producto': 'Filtro WIX 51515', 'variante': null, 'sku': 'WX-1', 'cantidad': 1, 'unidad': 'Und', 'imagen': null, 'precio': 20, 'subtotal': 20, 'apartado': false, 'ok': false, 'nota': ''},
      ],
      'historial': [
        {'label': 'Facturado', 'quien': 'Caja 1', 'cuando': 'Hoy 09:30', 'notas': ''},
      ],
      'fotos': fotos,
      'acciones': ['apartar'],
      'choferes': [],
      'entrega': {'guardada': 'Av. Bolívar'},
    };

Map<String, dynamic> _trasladoDetalle({
  bool puedeApartar = true,
  bool puedeReportar = false,
  bool puedeReenviar = false,
  Map<String, dynamic>? rechazo,
  Map<String, dynamic> fotos = const {},
}) =>
    {
      'success': true,
      'clase': 'traslado',
      'folio': 'TR2026/0044',
      'estado': puedeReenviar ? 'solicitud' : 'facturacion',
      'estado_label': puedeReenviar ? 'Devuelta por almacén (corregir)' : 'Facturado · por preparar',
      'origen': {'id': 18, 'nombre': 'Galpón R. L.', 'como': 'Cuenta por bulto'},
      'destino': {'id': 11, 'nombre': 'Lubricantes El Mayor', 'como': 'Cuenta en unidades'},
      'solicitante': 'Ana Pérez',
      'pedido': 'Hoy 9:12 am',
      'nota': '',
      'lineas': [
        {'id': 501, 'producto': 'ACEITE 20W50 MOGULLF', 'sku': 'AC-20', 'imagen': null, 'cantidad': '2', 'unidad': 'bultos', 'tipo': 'Bultos', 'entrada': '24 unidades', 'precio': 54.0, 'subtotal': 108.0, 'hay': '10 bultos', 'alcanza': true, 'apartado': false, 'ok': false, 'nota': ''},
        {'id': 502, 'producto': 'FILTRO WIX 51515', 'sku': 'WX-51', 'imagen': null, 'cantidad': '5', 'unidad': 'sueltas', 'tipo': 'Sueltas', 'entrada': '5 unidades', 'precio': 9.0, 'subtotal': 45.0, 'hay': '8 sueltas', 'alcanza': true, 'apartado': false, 'ok': false, 'nota': ''},
      ],
      'faltan': 0,
      'total': 312.5,
      'rechazo': rechazo,
      'devuelto': null,
      'fotos': fotos,
      'historial': [],
      'puede': {
        'autorizar': false,
        'rechazar': false,
        'reenviar': puedeReenviar,
        'facturar': false,
        'apartar': puedeApartar,
        'verificar': false,
        'reportar_problema': puedeReportar,
      },
      'factura_url': '/formatos/traslado/44/pdf',
      'ver_url': '/stock-transfers/44',
      'editar_url': null,
    };

Map<String, dynamic> _pasoJson(String clave, String titulo, List<(String, String, bool)> vistas) => {
      'clave': clave,
      'titulo': titulo,
      'ico': '📦',
      'fondo': '#e0e7ff',
      'tono': '#1d4ed8',
      'ayuda': 'Ayuda $titulo',
      'vistas': [for (final (c, n, h) in vistas) {'clave': c, 'nombre': n, 'hecho': h, 'todos': false}],
    };

Map<String, dynamic> _inicioProceso({
  int porFacturar = 0,
  int devueltosFac = 1,
  int porPreparar = 0,
  int devueltosPre = 1,
  int? maxProblema,
  Map<String, String>? motivosProblema,
}) =>
    {
      'ok': true,
      'pasos': [
        _pasoJson('facturacion', 'Facturación', [('por_facturar', 'Por facturar', false), ('devueltos', 'Devueltos por almacén', false), ('facturados', 'Facturados', true)]),
        _pasoJson('predespacho', 'Predespacho', [('por_preparar', 'Por preparar', false), ('devueltos', 'Devueltos', false), ('preparados', 'Preparados', true)]),
      ],
      'conteos': {
        'facturacion': {'por_facturar': porFacturar, 'devueltos': devueltosFac},
        'predespacho': {'por_preparar': porPreparar, 'devueltos': devueltosPre},
      },
      'devoluciones': null,
      'conv_propia': 40,
      'dias_hechos': 45,
      'max_fotos': 10,
      'max_predespacho': 10,
      if (maxProblema != null) 'max_problema': maxProblema,
      if (motivosProblema != null) 'motivos_problema': motivosProblema,
      'mis_rutas': [],
      'rutas_panel': null,
      'periodos': [
        {'clave': 'todo', 'nombre': 'Todos'},
      ],
      'traslados': true,
    };

Future<void> _desplazarYTocar(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _esperarEnvio(WidgetTester tester, List<http.Request> enviados) async {
  for (var i = 0; i < 100 && enviados.isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

void main() {
  late Directory carpeta;
  late List<http.Request> enviados;

  setUp(() {
    carpeta = Directory.systemTemp.createTempSync('problema_pre');
    final foto = File('${carpeta.path}/foto.png')..writeAsBytesSync(_png);
    camaraDePrueba = (lado, calidad, frontal) async => XFile(foto.path);
    enviados = [];
  });

  tearDown(() {
    camaraDePrueba = null;
    carpeta.deleteSync(recursive: true);
  });

  Future<void> abrirPasoPedido(WidgetTester tester, PasoPedido paso, Api api, {Map<String, dynamic> pedido = const {}, int maxProblema = maxFotosProblemaDefault, Map<String, String> motivos = motivosProblemaDefault}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(
              builder: (_) => PasoPedidoPantalla(
                api: api,
                paso: paso,
                pedidoId: 77,
                folio: 'PED-0077',
                pedido: pedido,
                maxProblema: maxProblema,
                motivosProblema: motivos,
              ),
            )),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> abrirPasoTraslado(WidgetTester tester, PasoTraslado paso, Api api) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(
              builder: (_) => TrasladoPasoPantalla(api: api, paso: paso, id: 44, folio: 'TR2026/0044'),
            )),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  group('Reportar problema en pedido', () {
    testWidgets('muestra corregido y valida mínimo 5 caracteres antes de enviar con líneas marcadas', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Problema reportado. El pedido fue devuelto a Facturación.'});
        }
        return respuestaJson(_pedidoDetalle(
          corregido: {'quien': 'Ana Caja', 'cuando': 'Hoy 10:15', 'notas': 'Se ajustó la cantidad en factura'},
        ));
      }));

      await abrirPasoPedido(tester, PasoPedido.apartar, api);
      expect(find.text('✓ Corregido por Facturación · Ana Caja'), findsOneWidget);
      expect(find.text('Se ajustó la cantidad en factura'), findsOneWidget);

      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_toggle')));
      expect(find.byKey(const ValueKey('prob_enviar')), findsOneWidget);

      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_enviar')));
      expect(find.text('Describe el problema encontrado (mínimo 5 caracteres).'), findsOneWidget);
      expect(enviados, isEmpty);

      // Marca una línea, cambia motivo y agrega detalle opcional.
      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_linea_901')));
      await tester.tap(find.byKey(const ValueKey('prob_motivo_901')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sin existencia física').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('prob_nota_901')), 'Queda 1 unidad');
      await tester.enterText(find.byKey(const ValueKey('prob_notas')), 'Falta aceite en depósito');

      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_enviar')));
      await _esperarEnvio(tester, enviados);
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/reportar-problema'));
      expect(enviados.single.bodyFields['notas'], 'Falta aceite en depósito');
      expect(jsonDecode(enviados.single.bodyFields['lineas']!), {
        '901': {'problema': 1, 'motivo': 'sin_stock', 'nota': 'Queda 1 unidad'},
      });
      expect(find.text('abrir'), findsOneWidget, reason: 'cierra la pantalla al reportar');
    });

    testWidgets('envía fotos por multipart cuando se adjuntan fotos del problema', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Problema reportado. El pedido fue devuelto a Facturación.'});
        }
        return respuestaJson(_pedidoDetalle());
      }));

      await abrirPasoPedido(tester, PasoPedido.apartar, api);
      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_toggle')));
      await tester.enterText(find.byKey(const ValueKey('prob_notas')), 'Envase roto en caja');
      await _desplazarYTocar(tester, find.byKey(const ValueKey('camara-problema')));
      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_enviar')));
      await _esperarEnvio(tester, enviados);
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/reportar-problema'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect(enviados.single.headers['content-type'], startsWith('multipart/form-data'));
      expect(cuerpo, contains('name="notas"'));
      expect(cuerpo, contains('Envase roto en caja'));
      expect('name="fotos[]"'.allMatches(cuerpo), hasLength(1));
    });

    testWidgets('no pinta el bloque si puede_reportar_problema es false', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(_pedidoDetalle(puedeReportar: false))));
      await abrirPasoPedido(tester, PasoPedido.apartar, api);
      expect(find.byKey(const ValueKey('prob_toggle')), findsNothing);
    });

    testWidgets('retiro en oficina desde predespacho muestra corregido y bloque de problema', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(_pedidoDetalle(
            status: 'processed',
            oficina: true,
            corregido: {'quien': 'Facturador', 'cuando': 'Hoy', 'notas': 'Ya corregido'},
          ))));
      await abrirPasoPedido(tester, PasoPedido.entregar, api, pedido: {'oficina': true});
      expect(find.text('✓ Corregido por Facturación · Facturador'), findsOneWidget);
      expect(find.byKey(const ValueKey('prob_toggle')), findsOneWidget);
    });

    testWidgets('retiro en oficina ya en ruta no muestra bloque de problema', (tester) async {
      _telefonoAlto(tester);
      // Si ya no está en processed (ej. en ruta), no permite reportar problema de predespacho.
      final apiRuta = Api(cliente: MockClient((r) async => respuestaJson(_pedidoDetalle(status: 'ruta', oficina: true, puedeReportar: true))));
      await abrirPasoPedido(tester, PasoPedido.entregar, apiRuta, pedido: {'oficina': true});
      expect(find.byKey(const ValueKey('prob_toggle')), findsNothing);
    });
  });

  group('Reenviar al predespacho (Facturación)', () {
    testWidgets('pinta problema con lineas, fotos, acciones de facturación y envía notas opcionales', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido enviado de vuelta al predespacho.'});
        }
        return respuestaJson(_pedidoDetalle(
          factura: 'FAC-1090',
          facturaUrl: '/sells/99',
          editarFacturaUrl: '/pos/99/edit',
          devolucionUrl: '/return-requests/create?transaction_id=99',
          fotos: {
            'problema_almacen': ['/uploads/p1.jpg'],
          },
          problema: {
            'quien': 'Carlos Almacén',
            'cuando': 'Hoy 11:05',
            'notas': 'El aceite llegó vencido',
            'lineas': {
              '901': {'producto': 'Aceite 20W50', 'motivo': 'danado', 'motivo_label': 'Dañado / roto', 'nota': 'Sello abierto'},
            },
          },
        ));
      }));

      await abrirPasoPedido(tester, PasoPedido.reenviarPredespacho, api);
      expect(find.text('Problema de almacén · PED-0077'), findsOneWidget);
      expect(find.text('⚠ Problema reportado en almacén · Carlos Almacén · Hoy 11:05'), findsOneWidget);
      expect(find.text('El aceite llegó vencido'), findsOneWidget);
      expect(find.textContaining('Aceite 20W50: Dañado / roto — Sello abierto'), findsOneWidget);
      expect(find.text('Fotos del problema'), findsOneWidget);
      expect(find.text('🧾 Acciones de Facturación'), findsOneWidget);
      expect(find.text('✏️ Editar factura en POS'), findsOneWidget);
      expect(find.text('🧾 Ver factura'), findsOneWidget);
      expect(find.text('↩️ Solicitar devolución'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '¿Qué se corrigió? (lo verá almacén)'), 'Se cambió el lote en factura');
      await tester.tap(find.text('📦 Enviar al predespacho'));
      await _esperarEnvio(tester, enviados);
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/77/reenviar-predespacho'));
      expect(enviados.single.bodyFields['notas'], 'Se cambió el lote en factura');
    });

    testWidgets('cuando problema trae solo resumen en `problemas` (y lineas=[]), lo muestra', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(_pedidoDetalle(
            problema: {
              'quien': 'Carlos Almacén',
              'cuando': 'Hoy',
              'notas': 'Falta un bulto',
              'lineas': <dynamic>[],
              'problemas': 'Filtro WIX (Cantidad no cuadra)',
            },
          ))));

      await abrirPasoPedido(tester, PasoPedido.reenviarPredespacho, api);
      expect(find.text('Productos: Filtro WIX (Cantidad no cuadra)'), findsOneWidget);
    });
  });

  group('Transferencias: reportar problema y devuelta por almacén', () {
    testWidgets('apartar con reportar_problema envia a /traslado/44/reportar_problema con lineas y foto', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Problema reportado. Se revirtió el stock del origen y el traslado volvió a Solicitud → Rechazadas.'});
        }
        return respuestaJson(_trasladoDetalle(puedeReportar: true));
      }));

      await abrirPasoTraslado(tester, PasoTraslado.apartar, api);
      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_toggle')));
      expect(find.textContaining('Se devuelve el stock descontado al origen'), findsOneWidget);

      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_linea_501')));
      await tester.enterText(find.byKey(const ValueKey('prob_notas')), 'No aparece la caja en estante');
      await _desplazarYTocar(tester, find.byKey(const ValueKey('camara-problema')));
      await _desplazarYTocar(tester, find.byKey(const ValueKey('prob_enviar')));
      await _esperarEnvio(tester, enviados);
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, endsWith('/mi-panel/proceso/traslado/44/reportar_problema'));
      final cuerpo = utf8.decode(enviados.single.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('No aparece la caja en estante'));
      expect(cuerpo, contains('501'));
      expect('name="fotos[]"'.allMatches(cuerpo), hasLength(1));
    });

    testWidgets('ver y reenviar traslado con rechazo origen=almacen muestran título y fotos del problema', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson(_trasladoDetalle(
            puedeApartar: false,
            puedeReenviar: true,
            rechazo: {'origen': 'almacen', 'quien': 'Luis Almacén', 'cuando': 'Hoy 11:20', 'motivo': 'Producto golpeado'},
            fotos: {
              'problema_almacen': ['/uploads/tr_prob.jpg'],
            },
          ))));

      await abrirPasoTraslado(tester, PasoTraslado.reenviar, api);
      expect(find.text('⚠ Problema reportado en almacén · Luis Almacén · Hoy 11:20'), findsOneWidget);
      expect(find.text('Producto golpeado'), findsOneWidget);
      expect(find.text('Fotos del problema'), findsOneWidget);
    });
  });

  group('ProcesoPantalla y ProcesoPasoPantalla', () {
    testWidgets('facturacion y predespacho abren en devueltos cuando lo pendiente es 0 y devueltos > 0', (tester) async {
      _telefonoAlto(tester);
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/proceso/inicio')) {
          return respuestaJson(_inicioProceso(porFacturar: 0, devueltosFac: 2, porPreparar: 0, devueltosPre: 1));
        }
        return respuestaJson({'success': true, 'pedidos': <dynamic>[], 'desde': 0, 'hay_mas': false, 'conteos': _inicioProceso()['conteos'], 'rutas_abiertas': 0});
      }));

      await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Facturación'));
      await tester.pumpAndSettle();
      expect(pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters['vista'], 'devueltos');

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Predespacho'));
      await tester.pumpAndSettle();
      expect(pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters['vista'], 'devueltos');
    });

    testWidgets('tarjetas de pedido y traslado muestran recuadros, fotos, Lo hace facturación y botones nuevos; propaga max/motivos', (tester) async {
      _telefonoAlto(tester);
      final inicio = _inicioProceso(
        porFacturar: 1,
        devueltosFac: 1,
        porPreparar: 1,
        devueltosPre: 0,
        maxProblema: 3,
        motivosProblema: const {'averia': 'Avería especial'},
      );
      final pasos = (inicio['pasos'] as List).cast<Map<String, dynamic>>();

      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/proceso/datos')) {
          return respuestaJson({
            'success': true,
            'pedidos': [
              {
                'id': 77,
                'folio': 'PED-0077',
                'cliente': 'Ferretería Uno',
                'vendedor': 'Ana',
                'total': 100.0,
                'hace': 'Hoy',
                'estado': 'processed',
                'estado_label': 'Devuelto a Facturación',
                'acciones': ['reenviar_predespacho'],
                'problema': {'quien': 'Almacén 1', 'cuando': 'Hoy 10:00', 'notas': 'Falta mercancía', 'problemas': 'Aceite 20W50 (Sin existencia)'},
                'fotos': {
                  'problema_almacen': ['/uploads/prob_ped.jpg'],
                },
              },
              {
                'id': 78,
                'folio': 'PED-0078',
                'cliente': 'Ferretería Dos',
                'vendedor': 'Ana',
                'total': 50.0,
                'hace': 'Hoy',
                'estado': 'processed',
                'estado_label': 'Facturado',
                'acciones': <String>[],
                'problema': {'quien': 'Almacén 1', 'cuando': 'Hoy 10:05', 'notas': 'Esperando factura'},
                'corregido': {'quien': 'Caja 2', 'cuando': 'Hoy 10:15', 'notas': 'Factura corregida'},
                'fotos': <String, dynamic>{},
              },
              {
                'clase': 'traslado',
                'id': 44,
                'folio': 'TR2026/0044',
                'cliente': 'Galpón → Mayor',
                'vendedor': 'Luis',
                'total': 200.0,
                'hace': 'Hoy',
                'estado': 'solicitud',
                'estado_label': 'Devuelta por almacén (corregir)',
                'acciones': ['reenviar_traslado'],
                'fotos': {
                  'problema_almacen': ['/uploads/prob_tr.jpg'],
                },
                'traslado': {
                  'origen': 'Galpón',
                  'destino': 'Mayor',
                  'lineas': 2,
                  'rechazo': {'origen': 'almacen', 'quien': 'Almacén 2', 'cuando': 'Hoy 10:20', 'motivo': 'Caja rota'},
                  'ver_url': '/stock-transfers/44',
                },
              },
            ],
            'desde': 0,
            'hay_mas': false,
            'conteos': inicio['conteos'],
            'rutas_abiertas': 0,
          });
        }
        return respuestaJson(_pedidoDetalle(
          status: 'processed',
          puedeReportar: true,
          problema: {'quien': 'Almacén 1', 'cuando': 'Hoy 10:00', 'notas': 'Falta mercancía'},
        ));
      }));

      await tester.pumpWidget(MaterialApp(home: ProcesoPasoPantalla(api: api, paso: pasos[1], inicio: inicio)));
      await tester.pumpAndSettle();

      // Pedido 77
      expect(find.text('⚠ Problema reportado en almacén · Almacén 1 · Hoy 10:00'), findsOneWidget);
      expect(find.text('Productos: Aceite 20W50 (Sin existencia)'), findsOneWidget);
      expect(find.text('⚠️ Revisar problema y reenviar'), findsOneWidget);

      // Pedido 78 (sin acciones, con problema => Lo hace facturación + recuadro corregido)
      expect(find.text('✓ Corregido por Facturación · Caja 2 · Hoy 10:15'), findsOneWidget);
      expect(find.text('Lo hace facturación.'), findsOneWidget);

      // Traslado 44 con origen == 'almacen'
      expect(find.text('⚠ Devuelta por almacén · Almacén 2 · Hoy 10:20'), findsOneWidget);
      expect(find.text('⚠️ Ver problema y reenviar'), findsOneWidget);
      expect(find.text('FOTOS DEL PROBLEMA'), findsNWidgets(2));

      // Tocar el botón del pedido abre PasoPedido.reenviarPredespacho
      await _desplazarYTocar(tester, find.text('⚠️ Revisar problema y reenviar'));
      expect(find.text('Problema de almacén · PED-0077'), findsOneWidget);
    });

    testWidgets('lee max_problema y motivos_problema desde inicio en el widget compartido', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true})));
      final inicio = {
        'max_problema': 3,
        'motivos_problema': const {'averia': 'Avería especial'},
      };
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReportarProblemaPredespacho(
              api: api,
              ruta: '/mi-panel/proceso/77/reportar-problema',
              esTraslado: false,
              lineas: const [
                {'id': 901, 'producto': 'Aceite 20W50'},
              ],
              maxFotos: leerMaxProblema(inicio['max_problema']),
              motivos: leerMotivosProblema(inicio['motivos_problema']),
              alReportar: () {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('prob_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('opcional · hasta 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('prob_linea_901')));
      await tester.pumpAndSettle();
      expect(find.text('Avería especial'), findsOneWidget);
    });
  });

  group('Fichas del chat', () {
    testWidgets('FichaPedidoPantalla ejecuta acción reenviar_predespacho opcional por /mi-panel/proceso/', (tester) async {
      _telefonoAlto(tester);
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(r);
          return respuestaJson({'success': 1, 'msg': 'Pedido enviado de vuelta al predespacho.'});
        }
        return respuestaJson({
          'ok': true,
          'mensaje_id': 5,
          'conversacion_id': 30,
          'pedido': {
            'tipo': 'pedido',
            'pedido_id': 77,
            'folio': 'PED-0077',
            'cliente': 'Ferretería El Tornillo',
            'total': 150.5,
            'estado': 'processed',
            'estado_label': 'Facturado',
            'paso': 4,
            'denegado': false,
            'vendedor': 'Ana Pérez',
            'fecha': '21/11/2026 09:30',
            'lineas': <dynamic>[],
            'historial': <dynamic>[],
          },
          'acciones': [
            {
              'clave': 'reenviar_predespacho',
              'label': 'Enviar al predespacho',
              'icono': '📦',
              'color': '#15803d',
              'tipo': 'motivo',
              'url': 'https://sistema.grupohmvenezuela.com/chat/mi-panel/proceso/77/reenviar-predespacho',
              'titulo': 'Enviar de vuelta al predespacho',
              'texto': 'Indica brevemente qué se corrigió en el pedido PED-0077 (opcional) y volverá al almacén:',
              'obligatorio': false,
              'boton': 'Enviar al predespacho',
            },
          ],
          'puede_ver': true,
        });
      }));

      await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('📦 Enviar al predespacho'));
      await tester.pumpAndSettle();
      expect(find.text('Enviar de vuelta al predespacho'), findsOneWidget);

      // Como obligatorio=false, permite enviar incluso sin texto (o con texto opcional).
      final botonEnviar = find.widgetWithText(FilledButton, 'Enviar al predespacho');
      expect(tester.widget<FilledButton>(botonEnviar).onPressed, isNotNull);

      await tester.enterText(find.byType(TextField).last, 'Factura actualizada');
      await tester.tap(botonEnviar);
      await tester.pumpAndSettle();

      expect(enviados.single.url.path, '/api/chat/v1/mi-panel/proceso/77/reenviar-predespacho');
      expect(enviados.single.bodyFields['motivo'], 'Factura actualizada');
      expect(find.text('Pedido enviado de vuelta al predespacho.'), findsOneWidget);
    });

    testWidgets('TarjetaTraslado pinta evento problema_almacen con etiqueta propia y fotos', (tester) async {
      final f = FichaAccion(
        clave: 'traslado.problema_almacen',
        entidadTipo: 'traslado',
        entidadId: 44,
        snapshot: {
          'formato': 'traslado',
          'evento': 'problema_almacen',
          'titulo': 'Problema en predespacho',
          'emoji': '⚠️',
          'color': '#b91c1c',
          'id': 44,
          'folio': 'TR2026/0044',
          'origen': 'Galpón R. L.',
          'destino': 'Lubricantes El Mayor',
          'solicitante': 'Ana Pérez',
          'solicitado': '21/11/2026 9:12 am',
          'estado': 'solicitud',
          'estado_label': 'Devuelta por almacén (problema en predespacho)',
          'pasos': ['Solicitada', 'Autorizada', 'Preparada', 'Verificada', 'En camino', 'Entregada'],
          'paso': 0,
          'alerta': true,
          'sigue': 'Sigue: quien la pidió la corrige y la envía otra vez',
          'lineas': 2,
          'productos': [
            {'producto': 'ACEITE 20W50', 'cantidad': '2', 'unidad': 'bultos'},
          ],
          'mas': 0,
          'total': '\$ 312,50',
          'motivo': 'Faltan 2 cajas en físico',
          'chofer': '',
          'nota': '',
          'fotos': ['/uploads/tr_prob.jpg'],
          'quien': 'Carlos Almacén',
          'cuando': '21/11/2026 11:00 am',
          'proceso': '/chat/mi-panel/proceso?paso=solicitados&vista=rechazadas&clase=traslados&buscar=TR2026%2F0044',
          'factura_url': '',
        },
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 360, child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: Api()))),
          ),
        ),
      ));
      await tester.pump();

      expect(find.text('Problema en predespacho'), findsOneWidget);
      expect(find.textContaining('Problema en almacén: Faltan 2 cajas en físico'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
    });
  });
}
