import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/almacen_local.dart' show AlmacenEnMemoria;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart' show AppEstado;
import 'package:chat_ghm/modelos/arranque.dart' show Arranque;
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/codigos_barras.dart';
import 'package:chat_ghm/pantallas/codigos_barras_panel.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart' show MiPanelPantalla;
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/codigo_barras_dibujo.dart';
import 'package:chat_ghm/ui/escaner.dart';
import 'package:chat_ghm/ui/etiqueta_codigo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «Códigos de barras» (app 0.9.32, 10 nov 2026) contra lo que devuelven `CodigosBarrasController::productos`, `producto`,
// `guardar` y `tablero` (`CodigosDeBarrasTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// El valor de un campo de un `multipart/form-data`.
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

/// Disco de verdad (leer las fotos para mandarlas), que no avanza con el reloj de mentira.
Future<void> esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 200 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');

/// Una fila de `productos`. Sin [existencia], como la de un servidor de antes del 14 nov (no trae la clave).
Map<String, dynamic> fila(int id, String estado, {String? codigo, int fotos = 0, bool interno = false, String? nombre, List<Map<String, dynamic>>? existencia}) => {
      'id': id,
      'sku': 'SKU$id',
      'nombre': nombre ?? 'PRODUCTO $id',
      'marca': 'VOLTEX',
      'categoria': 'ACEITES',
      'imagen': null,
      'codigo': codigo,
      'tipo': codigo == null ? null : (interno ? 'EAN13' : 'C128'),
      'interno': interno,
      'fotos': fotos,
      'estado': estado,
      if (existencia != null) 'existencia': existencia,
    };

/// Lo que hay en una tienda, como lo manda `CodigosDeBarras::existenciaDe`.
Map<String, dynamic> tienda(int id, String nombre, num cantidad, {bool cajas = false}) => {'id': id, 'tienda': nombre, 'cantidad': cantidad, 'cajas': cajas};

/// Las cinco tiendas de un producto que hay en todas partes, de la que más tiene a la que menos.
final cincoTiendas = [
  tienda(4, 'GHMOIL', 50),
  tienda(7, 'KIN-KIN', 20),
  tienda(9, 'GALPÓN', 12),
  tienda(11, 'EL MAYOR', 6),
  tienda(15, 'FACT TECNO', 2.5),
];

/// Los conteos de producción del 14 nov 2026 por existencia: 3.316 productos, 2.611 con existencia y 1.891 de ellos sin código.
const conteosProduccion = {
  'con': {'todos': 2611, 'sin': 1891, 'con': 720, 'fotos': 120},
  'sin': {'todos': 705, 'sin': 649, 'con': 56, 'fotos': 10},
  'todas': {'todos': 3316, 'sin': 2540, 'con': 776, 'fotos': 130},
};

/// Un servidor del 14 nov: `productos` y `filtros` según `existencia` (lo que no entiende es `con`), y lo que usó en
/// `filtros.existencia`. Las filas las da [filas] para esa existencia y esa petición.
MockClient servidorConExistencia(
  List<Uri> pedidas,
  List<Map<String, dynamic>> Function(String existencia, Map<String, String> q) filas, {
  Map<String, Map<String, int>> conteos = conteosProduccion,
}) =>
    MockClient((r) async {
      pedidas.add(r.url);
      final q = r.url.queryParameters;
      final e = conteos.containsKey(q['existencia']) ? q['existencia']! : 'con';
      final usados = {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': e};
      if (r.url.path.endsWith('/codigos-barras/filtros')) {
        return respuestaJson({
          'ok': true,
          'marcas': [
            {'id': '4', 'nombre': 'VOLTEX', 'n': 153, 'sin': 150},
          ],
          'categorias': const [],
          'referencias': const [],
          'tiendas': const [],
          'filtros': usados,
        });
      }
      final l = filas(e, q);
      return respuestaJson({'ok': true, 'filas': l, 'total': l.length, 'pagina': 1, 'hay_mas': false, 'conteos': conteos[e], 'filtros': usados});
    });

/// Lo que dice una línea hecha de varios `Text`, todo junto: «GHMOIL 50 · y 4 más».
String textoDe(WidgetTester tester, Finder f) => tester.widgetList<Text>(find.descendant(of: f, matching: find.byType(Text))).map((t) => t.data ?? '').join();

/// La opción del segmento, por su semántica: botón, y elegida o no.
void segmentoEn(WidgetTester tester, String existencia) {
  for (final e in ['con', 'sin', 'todas']) {
    expect(tester.getSemantics(find.byKey(ValueKey('cb_existencia_$e'))), containsSemantics(isButton: true, isSelected: e == existencia),
        reason: e == existencia ? '«$e» es la elegida' : '«$e» no es la elegida');
  }
}

Map<String, dynamic> detalle(int id, {String? codigo, int fotos = 0, bool interno = false, List<Map<String, dynamic>>? existencia}) => {
      ...fila(id, codigo == null ? 'sin' : (fotos < 3 ? 'fotos' : 'listo'), codigo: codigo, fotos: fotos, interno: interno, existencia: existencia),
      'descripcion': 'Aceite de motor 20W50.',
      'precios': [
        {'codigo': 'PD1', 'valor': 12.5, 'clase': 'detal'},
        {'codigo': 'PM1', 'valor': 10, 'clase': 'mayor'},
      ],
      'fotos_lista': [
        for (var o = 1; o <= fotos; o++) {'orden': o, 'que': queFotoCodigo[o], 'url': 'https://ejemplo.test/f$o.jpg'},
      ],
      'cargas': const [],
      'generado': '2000000000015',
    };

void main() {
  group('la etiqueta del código generado', () {
    test('reconoce un EAN-13 por su dígito de control', () {
      expect(esEan13('4006381333931'), isTrue);
      expect(esEan13('2000000000015'), isTrue, reason: '«20» + el id 1 en 10 cifras + su dígito');
      expect(esEan13('4006381333932'), isFalse);
      expect(esEan13('400638133393'), isFalse);
      expect(esEan13('ABCDEFGHIJKLM'), isFalse);
    });

    test('dibuja los 95 módulos: las guardas, la primera cifra por su paridad y la del medio', () {
      final m = modulosEan13('4006381333931')!;
      expect(m.length, 95);
      expect(m.sublist(0, 3), [true, false, true]);
      expect(m.sublist(45, 50), [false, true, false, true, false]);
      expect(m.sublist(92), [true, false, true]);
      // La 2.ª cifra (0) va con la tabla L cuando la primera es 4 (LGLLGG): 0001101.
      expect(m.sublist(3, 10), [false, false, false, true, true, false, true]);
      // La 3.ª (0) con la G: 0100111.
      expect(m.sublist(10, 17), [false, true, false, false, true, true, true]);
      expect(modulosEan13('4006381333932'), isNull);
    });
  });

  test('el código: de 4 a 48 y sin caracteres raros, como el servidor', () {
    expect(errorDelCodigo(''), 'Escanea el código o escríbelo.');
    expect(errorDelCodigo('123'), isNotNull);
    expect(errorDelCodigo('7591234567890'), isNull);
    expect(errorDelCodigo('AB-12/3.4'), isNull);
    expect(errorDelCodigo('12;34'), isNotNull);
    expect(errorDelCodigo('1' * 49), isNotNull);
  });

  test('Mi panel enciende «Códigos de barras» con lo que falta por código', () {
    final p = MiPanel.fromJson({'datos': {'secciones': {'codigos_barras': true}}, 'codigos_barras_sin': 2412});
    expect(p.ve('codigos_barras'), isTrue);
    expect(p.codigosBarrasSin, 2412);
    expect(MiPanel.fromJson({'datos': {'secciones': {}}}).ve('codigos_barras'), isFalse);
  });

  testWidgets('el cuadro de Mi panel dice «sin código con existencia»', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'datos': {
            'secciones': {'metas': false, 'pedidos': false, 'codigos_barras': true},
            'pedidos': [],
            'filtros': {},
            'solicitudes': [],
            'presupuestos': [],
            'descuentos': [],
            'asistencias': null,
            'mi_aviso': null,
          },
          'conv_propia': 40,
          'pasos': {},
          'codigos_barras_sin': 1891,
        });
      }
      return respuestaJson({'ok': true});
    }));
    final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
        'permisos': {},
        'herramientas_propias': [],
      });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Códigos de barras'), findsOneWidget);
    expect(find.text('1891'), findsOneWidget, reason: 'como los demás cuadros de Mi panel');
    expect(find.text('sin código con existencia'), findsOneWidget,
        reason: 'el número son los que tienen existencia: el panel que abre llama «sin código» a los de todo el catálogo');
  });

  testWidgets('la cámara en serie toma una por título y se queda con las que haya', (tester) async {
    var n = 0;
    camaraDePrueba = (lado, calidad, frontal) async => ++n <= 2 ? XFile('/tmp/f$n.jpg') : null;
    addTearDown(() => camaraDePrueba = null);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final hechas = await tomarFotosEnSerie(ctx, ['De frente', 'Por detrás', 'La etiqueta de cerca']);
    expect(hechas?.map((x) => x.path).toList(), ['/tmp/f1.jpg', '/tmp/f2.jpg'], reason: 'cerró en la tercera');
  });

  group('la lista', () {
    testWidgets('arranca en «sin», con el avance y los chips; un chip y la búsqueda cambian lo pedido', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        final estado = r.url.queryParameters['estado'];
        return respuestaJson({
          'ok': true,
          'filas': estado == 'con' ? [fila(7, 'listo', codigo: '7591234567890', fotos: 3)] : [fila(1, 'sin'), fila(2, 'sin')],
          'total': estado == 'con' ? 1 : 2,
          'pagina': 1,
          'hay_mas': false,
          'conteos': {'todos': 300, 'sin': 180, 'con': 120, 'fotos': 20},
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(pedidas.single.path, endsWith('/codigos-barras/productos'));
      expect(pedidas.single.queryParameters['estado'], 'sin');
      expect(pedidas.single.queryParameters['existencia'], 'con', reason: 'la existencia va siempre, y arranca en «con»');
      expect(find.byKey(const ValueKey('cb_filtros')), findsNothing, reason: 'un servidor sin filtros: el chip no sale');
      expect(find.text('Sin código · 180'), findsOneWidget);
      expect(find.text('Faltan fotos · 20'), findsOneWidget);
      expect(find.textContaining('100 listos'), findsOneWidget, reason: 'con código (120) menos los que no tienen sus fotos (20)');
      expect(find.text('PRODUCTO 1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_chip_con')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['estado'], 'con');
      expect(find.text('7591234567890'), findsOneWidget);
      expect(find.text('📷 3/3'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_chip_sin')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), 'voltex');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['q'], 'voltex');
      expect(pedidas.last.queryParameters['estado'], 'todos', reason: 'al buscar pasa a «todos», como la web');
      expect(tester.takeException(), isNull);
    });

    testWidgets('los filtros: el chip, la hoja, elegir una marca recarga y el avance dice de qué es', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        final q = r.url.queryParameters;
        if (r.url.path.endsWith('/codigos-barras/filtros')) {
          return respuestaJson({
            'ok': true,
            'marcas': [
              {'id': '4', 'nombre': 'VOLTEX', 'n': 153, 'sin': 150},
              {'id': '9', 'nombre': 'LUBRIPLUS', 'n': 20, 'sin': 0},
              {'id': 'sin', 'nombre': 'Sin marca', 'n': 3, 'sin': 3},
            ],
            'categorias': [
              {'id': '2', 'nombre': 'ACEITES', 'n': 100, 'sin': 90},
            ],
            'referencias': [
              {'id': '30', 'nombre': 'ML-13', 'n': 10, 'sin': 9, 'categoria': 'ACEITES'},
            ],
            'tiendas': [
              {'id': '3', 'nombre': 'KIN-KIN', 'n': 80, 'sin': 70},
            ],
            'filtros': {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': q['existencia'] ?? 'con'},
          });
        }
        final conMarca = q['marca'] == '4';
        return respuestaJson({
          'ok': true,
          'filas': [fila(1, 'sin')],
          'total': 1,
          'pagina': 1,
          'hay_mas': false,
          'conteos': conMarca ? {'todos': 153, 'sin': 150, 'con': 3, 'fotos': 1} : {'todos': 300, 'sin': 180, 'con': 120, 'fotos': 20},
          'filtros': {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': q['existencia'] ?? 'con'},
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cb_filtros')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/filtros'));
      expect(pedidas.last.queryParameters['existencia'], 'con', reason: 'las opciones cuentan con la existencia del segmento');
      expect(find.text('Ver 180 sin código'), findsOneWidget);
      expect(find.byKey(const ValueKey('cbf_quitar')), findsNothing, reason: 'sin filtros puestos no hay qué quitar');

      await tester.tap(find.byKey(const ValueKey('cbf_fila_marca')));
      await tester.pumpAndSettle();
      expect(find.text('Todas las marcas'), findsOneWidget);
      expect(find.text('153 productos · 150 sin código'), findsOneWidget);
      expect(find.text('20 productos · todos con código'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cbf_op_marca_4')));
      await tester.pumpAndSettle();
      final lista = pedidas.lastWhere((u) => u.path.endsWith('/codigos-barras/productos'));
      expect(lista.queryParameters['marca'], '4', reason: 'elegir aplica ya');
      expect(find.text('Ver 150 sin código'), findsOneWidget, reason: 'vuelve al resumen con lo ya filtrado');
      expect(find.byKey(const ValueKey('cbf_quitar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cbf_ver')));
      await tester.pumpAndSettle();
      final avance = tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText();
      expect(avance, '150 sin código de 153 con existencia · VOLTEX', reason: 'el avance dice de qué es');
      expect(find.text('Sin código · 150'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el buscador lee un código con la cámara; si no está con existencia, «Buscar en todos» lo busca en todos', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      addTearDown(() => escanerDePrueba = null);
      final api = Api(
        cliente: servidorConExistencia(
          pedidas,
          (e, q) => e == 'todas' ? [fila(8, 'listo', codigo: '7591234567890', fotos: 3, existencia: const [])] : [],
          conteos: {
            'con': {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0},
            'sin': {'todos': 1, 'sin': 0, 'con': 1, 'fotos': 0},
            'todas': {'todos': 1, 'sin': 0, 'con': 1, 'fotos': 0},
          },
        ),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_buscar_camara')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['q'], '7591234567890');
      expect(pedidas.last.queryParameters['estado'], 'todos');
      expect(pedidas.last.queryParameters['existencia'], 'con', reason: 'buscar no cambia el segmento');
      expect(find.text('Nada con «7591234567890» con existencia'), findsOneWidget);
      expect(find.text('Prueba con otra palabra o con el SKU.'), findsOneWidget);
      segmentoEn(tester, 'con');

      await tester.tap(find.byKey(const ValueKey('cb_buscar_en_todos')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'todas');
      expect(pedidas.last.queryParameters['q'], '7591234567890', reason: 'con la misma búsqueda');
      segmentoEn(tester, 'todas');
      expect(find.byKey(const ValueKey('cb_fila_8')), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_8'))), 'Sin existencia', reason: 'en «Todos», el que no tiene lo dice');
      expect(find.byKey(const ValueKey('cb_buscar_en_todos')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // La existencia (0.9.39, 14 nov 2026), contra `test_la_lista_va_por_omision_con_los_que_tienen_existencia` del servidor.
  group('la existencia', () {
    setUp(() => Apariencia.instancia.reiniciar());
    tearDown(() => Apariencia.instancia.reiniciar());

    test('lo que hay en una tienda: el número a secas, o en cajas donde se cuenta por empaque', () {
      expect(cantidadEnTienda(tienda(4, 'GHMOIL', 50)), '50');
      expect(cantidadEnTienda(tienda(4, 'GHMOIL', 2.5)), '2,5');
      expect(cantidadEnTienda(tienda(4, 'GHMOIL', 1234)), '1.234');
      expect(cantidadEnTienda(tienda(4, 'GHMOIL', 105, cajas: true)), '105 cajas');
      expect(cantidadEnTienda(tienda(4, 'GHMOIL', 1, cajas: true)), '1 caja');
      expect(cantidadEnTienda(const {'cantidad': '11.0', 'cajas': 1}), '11 cajas', reason: 'el PHP a veces lo manda como texto o 0/1');
    });

    testWidgets('el segmento arranca en «Con existencia», la cabecera dice cuántos le faltan y cambiarlo recarga la lista y las opciones',
        (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: servidorConExistencia(pedidas, (e, q) => [fila(1, 'sin', existencia: e == 'sin' ? const [] : cincoTiendas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(pedidas.single.queryParameters['existencia'], 'con');
      segmentoEn(tester, 'con');
      String cabecera() => tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText();
      String pct() => tester.widget<Text>(find.byKey(const ValueKey('cb_avance_pct'))).data!;
      expect(cabecera(), '1.891 sin código de 2.611 con existencia');
      expect(pct(), '27,6 %', reason: 'lo que ya tiene código: 720 de 2.611');
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(720 / 2611, 1e-9));
      expect(find.text('600 listos · 120 sin sus fotos'), findsOneWidget, reason: 'los sin código ya los dice la cifra grande');
      expect(find.text('Sin código · 1.891'), findsOneWidget, reason: 'el semáforo cuenta con la existencia, con sus miles');

      await tester.tap(find.byKey(const ValueKey('cb_existencia_todas')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/productos'));
      expect(pedidas.last.queryParameters['existencia'], 'todas');
      expect(pedidas.last.queryParameters['estado'], 'sin', reason: 'el semáforo se queda');
      segmentoEn(tester, 'todas');
      expect(cabecera(), '2.540 sin código de 3.316 productos');
      expect(pct(), '23,4 %');

      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'sin');
      expect(cabecera(), '649 sin código de 705 sin existencia');
      expect(pct(), '7,9 %');

      final antes = pedidas.length;
      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      expect(pedidas.length, antes, reason: 'tocar la que ya está no pide nada');

      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/filtros'));
      expect(pedidas.last.queryParameters['existencia'], 'sin', reason: 'las opciones, con el segmento de ahora');
      expect(tester.takeException(), isNull);
    });

    testWidgets('la cabecera: si no falta ninguno lo dice, y con una búsqueda sin nada, «0 productos con existencia · en lo buscado»',
        (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: MockClient((r) async {
          pedidas.add(r.url);
          final buscado = (r.url.queryParameters['q'] ?? '').isNotEmpty;
          return respuestaJson({
            'ok': true,
            'filas': buscado ? const [] : [fila(1, 'listo', codigo: '7591234567890', fotos: 3, existencia: [tienda(4, 'GHMOIL', 3)])],
            'total': buscado ? 0 : 1,
            'pagina': 1,
            'hay_mas': false,
            'conteos': buscado ? {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0} : {'todos': 12, 'sin': 0, 'con': 12, 'fotos': 0},
            'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': 'con'},
          });
        }),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      String cabecera() => tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText();
      expect(cabecera(), '12 con existencia, todos con código');
      expect(find.text('100 %'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), 'zzz');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(cabecera(), '0 productos con existencia · en lo buscado');
      expect(find.text('0 %'), findsOneWidget);
      expect(find.text('Nada con «zzz» con existencia'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cada fila dice dónde hay: una tienda en el teléfono, en cajas donde se cuenta por empaque, y «y N más»', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: servidorConExistencia(
          pedidas,
          (e, q) => [
            if (e != 'sin') ...[
              fila(1, 'sin', existencia: cincoTiendas),
              fila(2, 'sin', nombre: '0W16 SINTETICO VOLTEX 946ML', existencia: [tienda(4, 'GHMOIL', 11, cajas: true)]),
              fila(3, 'sin', existencia: [tienda(9, 'GALPÓN', 1, cajas: true), tienda(4, 'GHMOIL', 1)]),
              fila(4, 'listo', codigo: '7591234567890', fotos: 3, existencia: [tienda(15, 'FACT TECNO', 1234)]),
            ],
            if (e != 'con') fila(5, 'sin', existencia: const []),
          ],
        ),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      String linea(int id) => textoDe(tester, find.byKey(ValueKey('cb_donde_$id')));
      expect(linea(1), 'GHMOIL 50 · y 4 más', reason: 'la que más tiene y cuántas más');
      expect(linea(2), 'GHMOIL 11 cajas', reason: 'la tienda cuenta por empaque y el producto tiene caja');
      expect(linea(3), 'GALPÓN 1 caja · y 1 más');
      expect(linea(4), 'FACT TECNO 1.234');
      expect(find.descendant(of: find.byKey(const ValueKey('cb_donde_1')), matching: find.byIcon(Icons.place_outlined)), findsOneWidget);
      expect(tester.getSemantics(find.byKey(const ValueKey('cb_donde_1'))).label, contains('Hay en GHMOIL 50, KIN-KIN 20, GALPÓN 12, EL MAYOR 6, FACT TECNO 2,5'),
          reason: 'quien no ve la pantalla oye todas, dentro de su fila');
      // La línea va bajo la del SKU.
      expect(tester.getTopLeft(find.byKey(const ValueKey('cb_donde_1'))).dy, greaterThan(tester.getTopLeft(find.text('SKU1 · VOLTEX')).dy));
      // Cabe: solo el nombre se encoge (la línea no se achica), y lo que hay y «y 4 más» quedan dentro de la línea.
      final uno = find.byKey(const ValueKey('cb_donde_1'));
      expect(find.descendant(of: uno, matching: find.byType(FittedBox)), findsNothing);
      for (final fijo in [' 50', ' · y 4 más']) {
        expect(tester.getRect(find.descendant(of: uno, matching: find.text(fijo))).right, lessThanOrEqualTo(tester.getRect(uno).right + 0.01), reason: fijo);
      }

      await tester.tap(find.byKey(const ValueKey('cb_existencia_todas')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_fila_5')), 200, scrollable: find.byType(Scrollable).first);
      expect(linea(5), 'Sin existencia', reason: 'en «Todos», el que no tiene lo dice');
      final gris = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('cb_donde_5')), matching: find.text('Sin existencia')));
      expect(gris.style!.color, pal.gris);
      expect(find.descendant(of: find.byKey(const ValueKey('cb_donde_5')), matching: find.byIcon(Icons.place_outlined)), findsNothing);

      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cb_fila_5')), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_donde_5')), findsNothing, reason: 'en «Sin existencia» todas dirían lo mismo');
      expect(tester.takeException(), isNull);
    });

    testWidgets('desde 600 dp, cada fila dice dos tiendas', (tester) async {
      tester.view.physicalSize = const Size(1800, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      const larga = 'LA TIENDA MÁS GRANDE DEL ORIENTE';
      const otraLarga = 'EL DEPÓSITO MÁS LEJANO DEL OCCIDENTE';
      final api = Api(
        cliente: servidorConExistencia(<Uri>[], (e, q) => [
              fila(1, 'sin', existencia: cincoTiendas),
              fila(2, 'sin', existencia: [tienda(4, 'GHMOIL', 11, cajas: true)]),
              fila(3, 'sin', existencia: [tienda(21, larga, 9), tienda(7, 'KIN', 3)]),
              fila(4, 'sin', existencia: [tienda(21, larga, 9), tienda(22, otraLarga, 3)]),
            ]),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_1'))), 'GHMOIL 50 · KIN-KIN 20 · y 3 más');
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_2'))), 'GHMOIL 11 cajas', reason: 'con una sola, una');
      bool cortado(int fila, String t) =>
          tester.renderObject<RenderParagraph>(find.descendant(of: find.byKey(ValueKey('cb_donde_$fila')), matching: find.text(t))).didExceedMaxLines;
      expect(cortado(1, 'GHMOIL'), isFalse, reason: 'si caben, van enteras');
      expect(cortado(1, 'KIN-KIN'), isFalse);
      expect(cortado(3, larga), isTrue, reason: 'si no caben, se corta la larga');
      expect(cortado(3, 'KIN'), isFalse, reason: 'y la corta va entera');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_donde_4')), 200, scrollable: find.byType(Scrollable).first);
      expect(cortado(4, larga), isTrue, reason: 'con dos largas, se cortan las dos');
      expect(cortado(4, otraLarga), isTrue);
      final dos = [larga, otraLarga].map((t) => tester.getSize(find.descendant(of: find.byKey(const ValueKey('cb_donde_4')), matching: find.text(t))).width);
      expect(dos.first, closeTo(dos.last, 1), reason: 'a la misma medida');
      expect(tester.takeException(), isNull, reason: 'y nada se desborda');
    });

    // La letra de las pruebas mide 1 em por letra, mucho más ancha que la Inter: aquí ni a 130 % caben las tres opciones con
    // la letra del sistema, así que se ven el relleno estrecho y el factor. En un teléfono de verdad pasa con más letra.
    testWidgets('a 360 dp con la letra al 130 %, de día y de noche: el segmento cabe con sus 48 dp, las tres con la misma letra, y en la fila se corta solo el nombre',
        (tester) async {
      telefono(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      const larga = 'DEPÓSITO CENTRAL DE VALENCIA NORTE';
      final muchas = [tienda(21, larga, 1234, cajas: true), for (var i = 0; i < 11; i++) tienda(30 + i, 'TIENDA $i', 3)];
      for (final noche in [false, true]) {
        Apariencia.instancia.ponerModo(noche ? 'nocturno' : 'diurno');
        final api = Api(
          cliente: servidorConExistencia(<Uri>[], (e, q) => [
                fila(1, 'sin', nombre: 'ACEITE 20W50 MINERAL VOLTEX', existencia: [tienda(21, larga, 5)]),
                fila(2, 'sin', nombre: 'REFRIGERANTE VERDE', existencia: muchas),
              ]),
        );
        await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(key: ValueKey(noche), api: api)));
        await tester.pumpAndSettle();
        final de = noche ? 'de noche' : 'de día';
        expect(tester.takeException(), isNull, reason: '$de nada se desborda');

        Finder opcion(String e, String texto) => find.descendant(of: find.byKey(ValueKey('cb_existencia_$e')), matching: find.text(texto));
        final carril = tester.widget<Material>(find.byKey(const ValueKey('cb_existencia'))).color!;
        final altos = <double>[];
        for (final (e, texto) in [('con', 'Con existencia'), ('sin', 'Sin existencia'), ('todas', 'Todos')]) {
          final t = tester.getSize(find.byKey(ValueKey('cb_existencia_$e')));
          expect(t.height, greaterThanOrEqualTo(48), reason: '$de, «$e» tiene sus 48 dp de alto');
          expect(t.width, greaterThanOrEqualTo(48), reason: '$de, «$e» tiene sus 48 dp de ancho');
          // Lo que se ve, con lo que la achique su `FittedBox`.
          final r = tester.getRect(opcion(e, texto));
          altos.add(r.height);
          expect(r.left, greaterThanOrEqualTo(tester.getRect(find.byKey(ValueKey('cb_existencia_$e'))).left), reason: '$de, «$texto» cabe en su hueco');
          expect(r.right, lessThanOrEqualTo(tester.getRect(find.byKey(ValueKey('cb_existencia_$e'))).right), reason: '$de, «$texto» cabe en su hueco');
          final color = tester.widget<Text>(opcion(e, texto)).style!.color!;
          expect(Paleta.contraste(color, e == 'con' ? pal.tarjeta : carril), greaterThanOrEqualTo(4.5), reason: '$de, «$texto» se lee sobre su fondo');
        }
        expect(altos[1], closeTo(altos[0], 0.5), reason: '$de, «Sin existencia» con la misma letra que «Con existencia»');
        expect(altos[2], closeTo(altos[0], 0.5), reason: '$de, «Todos» con la misma letra que las otras dos');
        // Sin espacio, primero se estrecha el relleno del papel (6 a cada lado, en vez de 10).
        final papel = tester.getRect(find.descendant(of: find.byKey(const ValueKey('cb_existencia_con')), matching: find.byType(AnimatedContainer)));
        expect(papel.width - tester.getRect(opcion('con', 'Con existencia')).width, closeTo(12, 1), reason: '$de, el relleno estrecho');

        // La fila 1 cabe con el nombre cortado: va por la rama que corta solo el nombre, no la que achica la línea.
        final donde = find.byKey(const ValueKey('cb_donde_1'));
        expect(textoDe(tester, donde), '$larga 5');
        expect(find.descendant(of: donde, matching: find.byType(FittedBox)), findsNothing, reason: '$de, la línea va a su tamaño');
        expect(tester.renderObject<RenderParagraph>(find.descendant(of: donde, matching: find.text(larga))).didExceedMaxLines, isTrue,
            reason: '$de, el nombre de la tienda se corta');
        expect(tester.getRect(find.descendant(of: donde, matching: find.text(' 5'))).right, lessThanOrEqualTo(tester.getRect(donde).right + 0.01),
            reason: '$de, lo que hay se ve entero, dentro de la línea');
        final mas = tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('cb_donde_2')), matching: find.text(' · y 11 más'))).style!.color!;
        expect(Paleta.contraste(mas, pal.tarjeta), greaterThanOrEqualTo(4.5), reason: '$de, «y N más» se lee');
      }
    });

    testWidgets('con la letra al 200 %, la línea entera se achica antes que cortar lo que hay o «y N más»', (tester) async {
      telefono(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final muchas = [tienda(4, 'GHMOIL', 1234, cajas: true), for (var i = 0; i < 11; i++) tienda(30 + i, 'TIENDA $i', 3)];
      final api = Api(cliente: servidorConExistencia(<Uri>[], (e, q) => [fila(1, 'sin', existencia: muchas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      final donde = find.byKey(const ValueKey('cb_donde_1'));
      // Con tanta letra, la fila queda más abajo de lo que se ve.
      await tester.scrollUntilVisible(donde, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'nada se desborda');
      expect(textoDe(tester, donde), 'GHMOIL 1.234 cajas · y 11 más');
      expect(find.descendant(of: donde, matching: find.byType(FittedBox)), findsOneWidget, reason: 'ni lo que hay cabe a su tamaño: la línea se achica');
      for (final fijo in [' 1.234 cajas', ' · y 11 más']) {
        final f = find.descendant(of: donde, matching: find.text(fijo));
        expect(tester.getRect(f).right, lessThanOrEqualTo(tester.getRect(donde).right + 0.01), reason: '«$fijo» se ve entero, dentro de la línea');
        expect(tester.getRect(f).height, lessThan(tester.getSize(f).height), reason: '«$fijo», más chico que la letra del sistema');
      }
      expect(tester.renderObject<RenderParagraph>(find.descendant(of: donde, matching: find.text('GHMOIL'))).didExceedMaxLines, isTrue,
          reason: 'el nombre, en sus dos letras');
    });

    testWidgets('TalkBack oye un solo % en la cabecera, y que es lo que ya tiene código', (tester) async {
      telefono(tester);
      final api = Api(cliente: servidorConExistencia(<Uri>[], (e, q) => [fila(1, 'sin', existencia: cincoTiendas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      final nodo = tester.getSemantics(find.byKey(const ValueKey('cb_avance')));
      expect(nodo.label, contains('1.891 sin código de 2.611 con existencia'));
      expect(nodo.label, contains('27,6 % con código'), reason: 'el % dice de qué es');
      expect(nodo.value, isEmpty, reason: 'la barra no dice su «28%»');
    });

    testWidgets('buscar no cambia el segmento, y la búsqueda no cuenta como filtro', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: servidorConExistencia(pedidas, (e, q) => [fila(1, 'sin', existencia: cincoTiendas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), 'voltex');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['q'], 'voltex');
      expect(pedidas.last.queryParameters['existencia'], 'sin', reason: 'buscar no cambia el segmento');
      segmentoEn(tester, 'sin');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText(), '649 sin código de 705 sin existencia · en lo buscado');
      expect(tester.widget<Badge>(find.ancestor(of: find.byKey(const ValueKey('cb_filtros')), matching: find.byType(Badge))).isLabelVisible, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el pie de la lista lleva sus miles, como la cabecera y el semáforo', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson({
            'ok': true,
            'filas': [fila(1, 'sin', existencia: cincoTiendas), fila(2, 'sin', existencia: cincoTiendas)],
            'total': 1891,
            'pagina': 1,
            'hay_mas': true,
            'conteos': conteosProduccion['con'],
            'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': 'con'},
          })));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_van')), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cb_van'))).data, 'Van 2 de 1.891');
      expect(find.text('Sin código · 1.891'), findsOneWidget);
    });

    testWidgets('al buscar pasa a «Todos» desde cualquier color del semáforo, como la web', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: servidorConExistencia(pedidas, (e, q) => [fila(1, 'sin', existencia: cincoTiendas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_chip_fotos')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['estado'], 'fotos');
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), '20W50');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['q'], '20W50');
      expect(pedidas.last.queryParameters['estado'], 'todos', reason: 'desde «Faltan fotos» también: lo buscado puede no tener código');
      expect(pedidas.last.queryParameters['existencia'], 'con', reason: 'el segmento no cambia');
      expect(tester.takeException(), isNull);
    });

    testWidgets('si lo buscado está en otro color del semáforo, el vacío lo dice y «Ver en Todos» lo enseña', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: servidorConExistencia(
          pedidas,
          (e, q) => q['estado'] == 'con' ? [] : [fila(1, 'sin', existencia: cincoTiendas)],
          conteos: {
            'con': {'todos': 1, 'sin': 1, 'con': 0, 'fotos': 0},
            'sin': {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0},
            'todas': {'todos': 1, 'sin': 1, 'con': 0, 'fotos': 0},
          },
        ),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), '20W50');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      // Después de buscar, se toca «Con código»: lo buscado no tiene código.
      await tester.tap(find.byKey(const ValueKey('cb_chip_con')));
      await tester.pumpAndSettle();
      expect(find.text('Nada con «20W50» en «Con código»'), findsOneWidget, reason: 'no es la existencia: es el color');
      expect(find.text('Está en otro color del semáforo.'), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_buscar_en_todos')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('cb_ver_en_todos')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['estado'], 'todos');
      expect(pedidas.last.queryParameters['existencia'], 'con', reason: 'el segmento se queda');
      expect(find.byKey(const ValueKey('cb_fila_1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Buscar en todos» busca en todos los productos y en todos los colores', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: servidorConExistencia(
          pedidas,
          (e, q) => e == 'todas' && q['estado'] == 'todos' ? [fila(1, 'sin', existencia: const [])] : [],
          conteos: {
            'con': {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0},
            'sin': {'todos': 1, 'sin': 1, 'con': 0, 'fotos': 0},
            'todas': {'todos': 1, 'sin': 1, 'con': 0, 'fotos': 0},
          },
        ),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), '20W50');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_chip_con')));
      await tester.pumpAndSettle();
      expect(find.text('Nada con «20W50» con existencia'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_buscar_en_todos')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'todas');
      expect(pedidas.last.queryParameters['estado'], 'todos', reason: 'también en todos los colores: «Con código» lo escondía');
      segmentoEn(tester, 'todas');
      expect(find.byKey(const ValueKey('cb_fila_1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('los enlaces del vacío se leen a 4,5:1 con todos los temas, de día y de noche', (tester) async {
      telefono(tester);
      const ceros = {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0};
      for (final noche in [false, true]) {
        for (var i = 0; i < temasChat.length; i++) {
          Apariencia.instancia.reiniciar();
          Apariencia.instancia.ponerModo(noche ? 'nocturno' : 'diurno');
          Apariencia.instancia.ponerTema(i);
          final api = Api(cliente: servidorConExistencia(<Uri>[], (e, q) => const [], conteos: {'con': ceros, 'sin': ceros, 'todas': ceros}));
          await tester.pumpWidget(MaterialApp(theme: Apariencia.instancia.temaMaterial, home: CodigosBarrasPantalla(key: UniqueKey(), api: api)));
          await tester.pumpAndSettle();
          await tester.enterText(find.byKey(const ValueKey('cb_buscar')), '20W50');
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          final letra = tester.renderObject<RenderParagraph>(find.text('Buscar en todos')).text.style!.color!;
          expect(Paleta.contraste(letra, pal.pantalla(pal.superficie)), greaterThanOrEqualTo(4.5),
              reason: '«Buscar en todos» con ${temasChat[i].nombre} ${noche ? 'de noche' : 'de día'}');
        }
      }
    });

    testWidgets('el segmento no es un filtro: no suma en «Filtros» y «Quitar» no lo toca', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: servidorConExistencia(pedidas, (e, q) => [fila(1, 'sin', existencia: cincoTiendas)]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      Badge insignia() => tester.widget<Badge>(find.ancestor(of: find.byKey(const ValueKey('cb_filtros')), matching: find.byType(Badge)));
      Uri ultimaLista() => pedidas.lastWhere((u) => u.path.endsWith('/codigos-barras/productos'));

      await tester.tap(find.byKey(const ValueKey('cb_existencia_todas')));
      await tester.pumpAndSettle();
      expect(insignia().isLabelVisible, isFalse, reason: 'el segmento no cuenta como filtro');

      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cbf_quitar')), findsNothing, reason: 'con solo el segmento no hay qué quitar');
      await tester.tap(find.byKey(const ValueKey('cbf_fila_marca')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_op_marca_4')));
      await tester.pumpAndSettle();
      expect(ultimaLista().queryParameters['marca'], '4');
      expect(ultimaLista().queryParameters['existencia'], 'todas');

      await tester.tap(find.byKey(const ValueKey('cbf_quitar')));
      await tester.pumpAndSettle();
      expect(ultimaLista().queryParameters.containsKey('marca'), isFalse, reason: '«Quitar» quita la marca');
      expect(ultimaLista().queryParameters['existencia'], 'todas', reason: 'y deja el segmento');
      expect(pedidas.last.path, endsWith('/codigos-barras/filtros'));
      expect(pedidas.last.queryParameters['existencia'], 'todas');
      await tester.tap(find.byKey(const ValueKey('cbf_ver')));
      await tester.pumpAndSettle();
      segmentoEn(tester, 'todas');
      expect(insignia().isLabelVisible, isFalse);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText(), '2.540 sin código de 3.316 productos');
      expect(tester.takeException(), isNull);
    });

    testWidgets('si no llega el otro segmento: la lista se queda con el suyo, avisa con «Reintentar» y «Ver más» sigue esa lista',
        (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      var sinRed = true;
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        final q = r.url.queryParameters;
        final e = q['existencia'] ?? 'con';
        if (e == 'sin' && sinRed) throw const SocketException('sin red');
        final pagina = int.parse(q['pagina'] ?? '1');
        return respuestaJson({
          'ok': true,
          'filas': [fila(pagina * 10 + (e == 'sin' ? 5 : 1), 'sin', existencia: e == 'sin' ? const [] : cincoTiendas)],
          'total': conteosProduccion[e]!['sin'],
          'pagina': pagina,
          'hay_mas': true,
          'conteos': conteosProduccion[e],
          'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': e},
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      String cabecera() => tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText();

      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'sin');
      expect(find.text('Sin conexión. Inténtalo de nuevo.'), findsOneWidget, reason: 'con la lista a la vista, se avisa');
      expect(find.widgetWithText(SnackBarAction, 'Reintentar'), findsOneWidget);
      segmentoEn(tester, 'con');
      expect(cabecera(), '1.891 sin código de 2.611 con existencia', reason: 'la lista que se ve sigue siendo la de «Con existencia»');
      expect(find.byKey(const ValueKey('cb_fila_11')), findsOneWidget);

      // El aviso tapa el final de la lista: se quita para tocar «Ver más».
      ScaffoldMessenger.of(tester.element(find.byType(CodigosBarrasPantalla))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_mas')), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('cb_mas')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'con', reason: '«Ver más» trae la página 2 de la lista que se ve');
      expect(pedidas.last.queryParameters['estado'], 'sin');
      expect(pedidas.last.queryParameters['pagina'], '2');
      expect(find.byKey(const ValueKey('cb_fila_21')), findsOneWidget);
      expect(cabecera(), '1.891 sin código de 2.611 con existencia');

      // Otra vez sin red, y esta vez «Reintentar» con la red de vuelta.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_existencia_sin')));
      await tester.pumpAndSettle();
      segmentoEn(tester, 'con');
      sinRed = false;
      await tester.tap(find.widgetWithText(SnackBarAction, 'Reintentar'));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['existencia'], 'sin', reason: '«Reintentar» vuelve a pedir el segmento que no llegó');
      expect(pedidas.last.queryParameters['pagina'], '1');
      segmentoEn(tester, 'sin');
      expect(cabecera(), '649 sin código de 705 sin existencia');
      expect(find.byKey(const ValueKey('cb_fila_15')), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_fila_11')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('si no llegan los filtros, la cabecera y «Ver más» siguen la lista que se ve, no los filtros puestos', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        final q = r.url.queryParameters;
        if (r.url.path.endsWith('/codigos-barras/filtros')) {
          return respuestaJson({
            'ok': true,
            'marcas': [
              {'id': '4', 'nombre': 'VOLTEX', 'n': 153, 'sin': 150},
            ],
            'categorias': const [],
            'referencias': const [],
            'tiendas': const [],
            'filtros': {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': 'con'},
          });
        }
        if (q['marca'] != null) throw const SocketException('sin red');
        final pagina = int.parse(q['pagina'] ?? '1');
        return respuestaJson({
          'ok': true,
          'filas': [fila(pagina * 10 + 1, 'sin', existencia: cincoTiendas)],
          'total': 1891,
          'pagina': pagina,
          'hay_mas': true,
          'conteos': conteosProduccion['con'],
          'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': 'con'},
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_fila_marca')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_op_marca_4')));
      await tester.pumpAndSettle();
      expect(pedidas.lastWhere((u) => u.path.endsWith('/productos')).queryParameters['marca'], '4', reason: 'la marca se pidió y no llegó');
      await tester.tap(find.byKey(const ValueKey('cbf_ver')));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(CodigosBarrasPantalla))).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText(), '1.891 sin código de 2.611 con existencia',
          reason: 'no dice «· VOLTEX»: lo que se ve no es de esa marca');

      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_mas')), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('cb_mas')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['pagina'], '2');
      expect(pedidas.last.queryParameters.containsKey('marca'), isFalse, reason: 'la página 2 de la lista que se ve, sin la marca que no llegó');
      expect(find.byKey(const ValueKey('cb_fila_21')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('un servidor de antes (sin `existencia`) no la rompe: el segmento queda en «Con existencia» y nada dice que no hay',
        (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final api = Api(
        cliente: MockClient((r) async {
          pedidas.add(r.url);
          return respuestaJson({
            'ok': true,
            'filas': [fila(1, 'sin'), fila(2, 'listo', codigo: '7591234567890', fotos: 3)],
            'total': 2,
            'pagina': 1,
            'hay_mas': false,
            'conteos': {'todos': 300, 'sin': 180, 'con': 120, 'fotos': 20},
            'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': ''},
          });
        }),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(pedidas.single.queryParameters['existencia'], 'con');
      segmentoEn(tester, 'con');
      expect(find.byKey(const ValueKey('cb_fila_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_donde_1')), findsNothing, reason: 'sin `existencia`, la fila no dice nada');
      expect(find.text('Sin existencia'), findsOneWidget, reason: 'solo la del segmento: ninguna fila dice que no hay');
      expect(tester.widget<Text>(find.byKey(const ValueKey('cb_avance'))).textSpan!.toPlainText(), '180 sin código de 300 productos',
          reason: 'no filtró por existencia: no dice «con existencia»');

      await tester.tap(find.byKey(const ValueKey('cb_existencia_todas')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Sin existencia'), findsOneWidget);
    });
  });

  group('la ficha', () {
    late Directory tmp;
    late int camaras;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('codigos_barras_');
      camaras = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        camaras++;
        final f = File('${tmp.path}/foto$camaras.png')..writeAsBytesSync(_png);
        return XFile(f.path, mimeType: 'image/png');
      };
    });
    tearDown(() {
      camaraDePrueba = null;
      escanerDePrueba = null;
      try {
        tmp.deleteSync(recursive: true);
      } on FileSystemException {
        // Aún en uso: es la carpeta temporal del sistema.
      }
    });

    /// Abre la ficha desde un botón, para ver con qué vuelve. Por omisión, como la abre la lista (con «Siguiente»).
    Future<List<String?>> abrir(WidgetTester tester, Api api, int id, {bool conSiguiente = true}) async {
      final vueltas = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => vueltas.add(await Navigator.of(c).push<String>(
                  MaterialPageRoute(builder: (_) => FichaCodigoPantalla(api: api, id: id, nombre: 'PRODUCTO $id', conSiguiente: conSiguiente)),
                )),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return vueltas;
    }

    /// Escanea, toma las 3 fotos y guarda la ficha que está abierta; espera el «¡Listo!».
    Future<void> guardarListo(WidgetTester tester, bool Function() mandado) async {
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      await tester.tap(find.byKey(const ValueKey('cb_escanear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      await esperarDisco(tester, mandado);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cb_listo')), findsOneWidget);
    }

    testWidgets('sin código: escanear abre las 3 fotos seguidas y «Guardar» manda todo junto', (tester) async {
      telefono(tester);
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      http.Request? envio;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          envio = r;
          return respuestaJson({'ok': true, 'msg': 'Código guardado.', 'producto': detalle(1, codigo: '7591234567890', fotos: 3)});
        }
        return respuestaJson({'ok': true, 'producto': detalle(1)});
      }));
      final vueltas = await abrir(tester, api, 1);
      expect(find.text('Sin código'), findsWidgets);
      // Los precios van abajo: lo que no está a la vista no lo encuentra la prueba.
      await tester.scrollUntilVisible(find.text('PD1 \$12,50'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('PD1 \$12,50'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('cb_escanear')), -300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('cb_escanear')));
      await tester.pumpAndSettle();
      expect(camaras, 3, reason: 'tras escanear, la cámara abre sola en las fotos que faltan');
      expect(find.text('7591234567890'), findsOneWidget);
      expect(find.text('Nueva'), findsNWidgets(3));

      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      await esperarDisco(tester, () => envio != null);
      await tester.pumpAndSettle();
      final cuerpo = utf8.decode(envio!.bodyBytes, allowMalformed: true);
      expect(envio!.url.path, endsWith('/codigos-barras/producto/1'));
      expect(campo(cuerpo, 'codigo'), '7591234567890');
      expect(campo(cuerpo, 'formato'), 'EAN_13');
      expect(campo(cuerpo, 'origen'), 'escaneado');
      expect(campo(cuerpo, 'reemplazar'), isNull, reason: 'no tenía código');
      for (final o in [1, 2, 3]) {
        expect(cuerpo, contains('name="fotos[$o]"'));
      }

      expect(find.byKey(const ValueKey('cb_listo')), findsOneWidget, reason: 'quedó listo');
      await tester.tap(find.byKey(const ValueKey('cb_siguiente')));
      await tester.pumpAndSettle();
      expect(vueltas, ['siguiente']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Generar uno» manda generar=1 sin código, y ofrece su etiqueta', (tester) async {
      telefono(tester);
      http.Request? envio;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          envio = r;
          return respuestaJson({'ok': true, 'msg': 'Código guardado.', 'producto': detalle(1, codigo: '2000000000015', fotos: 3, interno: true)});
        }
        return respuestaJson({'ok': true, 'producto': detalle(1)});
      }));
      await abrir(tester, api, 1);
      await tester.tap(find.byKey(const ValueKey('cb_generar')));
      await tester.pumpAndSettle();
      expect(find.text('2000000000015'), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_etiqueta')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_etiqueta')));
      await tester.pumpAndSettle();
      expect(find.byType(EtiquetaCodigo), findsOneWidget);
      expect(find.text('2  000000  000015'), findsOneWidget);
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      await esperarDisco(tester, () => envio != null);
      await tester.pumpAndSettle();
      final cuerpo = utf8.decode(envio!.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'generar'), '1');
      expect(campo(cuerpo, 'codigo'), isNull, reason: 'el generado lo pone el servidor');
      expect(tester.takeException(), isNull);
    });

    testWidgets('cambiar el que ya tenía va con reemplazar=1; si es de otro producto lo dice y vuelve a lo que hay', (tester) async {
      telefono(tester);
      var envios = 0;
      String? cuerpo;
      var detalles = 0;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          envios++;
          cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
          return respuestaJson({'ok': false, 'msg': 'Ese código ya es de «PAILA 20W50» (SKU 1240). Un código va en un solo producto.'}, 409);
        }
        detalles++;
        return respuestaJson({'ok': true, 'producto': detalle(5, codigo: '2000000000053', fotos: 3, interno: true)});
      }));
      await abrir(tester, api, 5);
      expect(find.text('2000000000053'), findsOneWidget);
      expect(find.byKey(const ValueKey('cb_etiqueta')), findsOneWidget, reason: 'el interno tiene su etiqueta');

      await tester.tap(find.byKey(const ValueKey('cb_cambiar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Escribirlo a mano'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_escribir')), '12;4');
      await tester.tap(find.byKey(const ValueKey('cb_escribir_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Ese código lleva caracteres que un código de barras no tiene.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('cb_escribir')), '7591234567890');
      await tester.tap(find.byKey(const ValueKey('cb_escribir_ok')));
      await tester.pumpAndSettle();
      expect(camaras, 0, reason: 'ya tiene sus 3 fotos');

      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      await esperarDisco(tester, () => envios > 0);
      await tester.pumpAndSettle();
      expect(campo(cuerpo!, 'reemplazar'), '1');
      expect(campo(cuerpo!, 'origen'), 'escrito');
      expect(find.textContaining('Ese código ya es de «PAILA 20W50»'), findsOneWidget);
      await tester.tap(find.text('Entendido'));
      await tester.pumpAndSettle();
      expect(detalles, 2, reason: 'vuelve a pedir la ficha');
      expect(find.text('2000000000053'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin las 3 fotos no deja guardar y dice cuáles faltan', (tester) async {
      telefono(tester);
      camaraDePrueba = (lado, calidad, frontal) async => null;
      var envios = 0;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') envios++;
        return respuestaJson({'ok': true, 'producto': detalle(3)});
      }));
      await abrir(tester, api, 3);
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      await tester.tap(find.byKey(const ValueKey('cb_escanear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      await tester.pumpAndSettle();
      expect(find.text('Faltan fotos: de frente, por detrás, la etiqueta de cerca.'), findsOneWidget);
      expect(envios, 0);
    });

    testWidgets('dice dónde hay: la línea bajo el SKU y «Dónde hay» con todas sus tiendas; sin existencia, que no tiene', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async {
        final id = int.parse(r.url.pathSegments.last);
        return respuestaJson({
          'ok': true,
          'producto': switch (id) {
            1 => detalle(1, existencia: [tienda(4, 'GHMOIL', 11, cajas: true), tienda(7, 'KIN-KIN', 7)]),
            2 => detalle(2, existencia: const []),
            _ => detalle(id),
          },
        });
      }));
      Future<void> ficha(int id) async {
        await tester.pumpWidget(MaterialApp(home: FichaCodigoPantalla(key: ValueKey(id), api: api, id: id, nombre: 'PRODUCTO $id')));
        await tester.pumpAndSettle();
      }

      await ficha(1);
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_ficha'))), 'GHMOIL 11 cajas · y 1 más');
      expect(tester.getTopLeft(find.byKey(const ValueKey('cb_donde_ficha'))).dy, greaterThan(tester.getTopLeft(find.text('SKU SKU1 · VOLTEX · ACEITES')).dy),
          reason: 'bajo el SKU');
      final panel = find.byKey(const ValueKey('cb_donde_hay'));
      await tester.scrollUntilVisible(panel, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      for (final t in ['Dónde hay', 'en 2 tiendas', 'GHMOIL', '11 cajas', 'KIN-KIN', '7']) {
        expect(find.descendant(of: panel, matching: find.text(t)), findsOneWidget, reason: t);
      }
      // Cada tienda a la izquierda y lo que hay a la derecha, en 800 y con cifras tabulares.
      final cifra = find.descendant(of: panel, matching: find.text('11 cajas'));
      expect(tester.widget<Text>(cifra).style!.fontWeight, FontWeight.w800);
      expect(tester.widget<Text>(cifra).style!.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(tester.getTopRight(cifra).dx, closeTo(tester.getTopRight(panel).dx - 16, 0.5), reason: 'pegada a la derecha');
      expect(tester.getTopLeft(find.descendant(of: panel, matching: find.text('GHMOIL'))).dx, closeTo(tester.getTopLeft(panel).dx + 16, 0.5));
      expect(tester.getTopLeft(find.descendant(of: panel, matching: find.text('KIN-KIN'))).dy,
          greaterThan(tester.getTopLeft(find.descendant(of: panel, matching: find.text('GHMOIL'))).dy),
          reason: 'de la que más tiene a la que menos, como llegan');

      await ficha(2);
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_ficha'))), 'Sin existencia');
      await tester.scrollUntilVisible(panel, 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.descendant(of: panel, matching: find.text('No tiene existencia en ninguna tienda.')), findsOneWidget);
      expect(find.textContaining('tiendas'), findsNothing, reason: '«en N tiendas» solo con más de una');

      await ficha(3);
      expect(find.byKey(const ValueKey('cb_donde_ficha')), findsNothing, reason: 'un servidor de antes no la manda: no se dice nada');
      expect(find.byKey(const ValueKey('cb_donde_hay')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Escanear su código» y «Guardar» van en la Inter del tema', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'producto': detalle(1)})));
      await tester.pumpWidget(MaterialApp(theme: Apariencia.instancia.temaMaterial, home: FichaCodigoPantalla(api: api, id: 1, nombre: 'PRODUCTO 1')));
      await tester.pumpAndSettle();
      for (final t in ['Escanear su código', 'Nada por guardar']) {
        expect(tester.renderObject<RenderParagraph>(find.text(t)).text.style?.fontFamily, 'Inter', reason: t);
      }
    });

    testWidgets('con una tienda elegida en «Filtros», la ficha la pone delante, como su fila', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final kinKin = tienda(7, 'KIN-KIN', 20);
      final ghmoil = tienda(4, 'GHMOIL', 50);
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        final q = r.url.queryParameters;
        final usados = {'marca': '', 'categoria': '', 'referencia': '', 'tienda': q['tienda'] ?? '', 'existencia': q['existencia'] ?? 'con'};
        if (r.url.path.endsWith('/codigos-barras/filtros')) {
          return respuestaJson({
            'ok': true,
            'marcas': const [],
            'categorias': const [],
            'referencias': const [],
            'tiendas': [
              {'id': '7', 'nombre': 'KIN-KIN', 'n': 80, 'sin': 70},
            ],
            'filtros': usados,
          });
        }
        // `producto/{id}` no sabe la tienda elegida: de la que más tiene a la que menos.
        if (r.url.path.endsWith('/codigos-barras/producto/1')) return respuestaJson({'ok': true, 'producto': detalle(1, existencia: [ghmoil, kinKin])});
        return respuestaJson({
          'ok': true,
          'filas': [fila(1, 'sin', existencia: q['tienda'] == '7' ? [kinKin, ghmoil] : [ghmoil, kinKin])],
          'total': 1,
          'pagina': 1,
          'hay_mas': false,
          'conteos': conteosProduccion['con'],
          'filtros': usados,
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_fila_tienda')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_op_tienda_7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cbf_ver')));
      await tester.pumpAndSettle();
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_1'))), 'KIN-KIN 20 · y 1 más', reason: 'la fila, con la elegida delante');

      await tester.tap(find.byKey(const ValueKey('cb_fila_1')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/producto/1'));
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_ficha'))), 'KIN-KIN 20 · y 1 más', reason: 'la ficha dice lo mismo que su fila');
      final panel = find.byKey(const ValueKey('cb_donde_hay'));
      await tester.scrollUntilVisible(panel, 300, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.descendant(of: panel, matching: find.text('KIN-KIN'))).dy,
          lessThan(tester.getTopLeft(find.descendant(of: panel, matching: find.text('GHMOIL'))).dy),
          reason: '«Dónde hay» empieza por la elegida, y siguen las demás');
      expect(tester.takeException(), isNull);
    });

    /// Un servidor para «Siguiente sin código»: la lista son [filas] (la de antes de guardar, tal cual, como si la recarga no
    /// hubiera llegado), `estado=sin` fuera de lo cargado da [masAlla], la ficha de cada uno sin código y guardar la deja
    /// lista. Cuenta lo que se guardó.
    MockClient servidorDeSiguiente(List<Uri> pedidas, List<int> guardados, List<Map<String, dynamic>> filas, {List<Map<String, dynamic>> masAlla = const []}) =>
        MockClient((r) async {
          pedidas.add(r.url);
          final id = int.tryParse(r.url.pathSegments.last) ?? 0;
          if (r.method == 'POST') {
            guardados.add(id);
            return respuestaJson({'ok': true, 'msg': 'Código guardado.', 'producto': detalle(id, codigo: '7591234567890', fotos: 3, existencia: const [])});
          }
          if (r.url.path.contains('/codigos-barras/producto/')) return respuestaJson({'ok': true, 'producto': detalle(id, existencia: const [])});
          final q = r.url.queryParameters;
          final e = q['existencia'] ?? 'con';
          // «Siguiente» pide lo que no está cargado: la lista con `estado=sin` y la búsqueda de la que se ve.
          final mas = q['estado'] == 'sin' && (q['q'] ?? '').isNotEmpty;
          return respuestaJson({
            'ok': true,
            'filas': mas ? [...filas.where((f) => f['estado'] == 'sin'), ...masAlla] : filas,
            'total': filas.length,
            'pagina': 1,
            'hay_mas': false,
            'conteos': conteosProduccion[e],
            'filtros': {'marca': '', 'categoria': '', 'referencia': '', 'tienda': '', 'existencia': e},
          });
        });

    testWidgets('«Siguiente sin código» va al que sigue en la lista, como la web, y al acabarse vuelve a los de antes', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final guardados = <int>[];
      // A no está en esta tienda: se lo salta y abre B.
      final api = Api(cliente: servidorDeSiguiente(pedidas, guardados, [fila(1, 'sin', nombre: 'A'), fila(2, 'sin', nombre: 'B'), fila(3, 'sin', nombre: 'C')]));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_fila_2')));
      await tester.pumpAndSettle();

      await guardarListo(tester, () => guardados.length == 1);
      await tester.tap(find.byKey(const ValueKey('cb_siguiente')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/producto/3'), reason: 'el que sigue a B, no el primero de la lista');

      await guardarListo(tester, () => guardados.length == 2);
      await tester.tap(find.byKey(const ValueKey('cb_siguiente')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/producto/1'), reason: 'después de C se acaba la lista: vuelve a los de antes');

      // La lista de antes de recargar aún dice «sin código» de B y C: ya se guardaron, no se vuelven a abrir.
      final antes = pedidas.length;
      await guardarListo(tester, () => guardados.length == 3);
      await tester.tap(find.byKey(const ValueKey('cb_siguiente')));
      await tester.pumpAndSettle();
      expect(pedidas.skip(antes).where((u) => u.path.contains('/codigos-barras/producto/') && !u.path.endsWith('/producto/1')), isEmpty,
          reason: 'no abre otra ficha');
      expect(find.text('No queda ninguno sin código en esta lista.'), findsOneWidget);
      expect(find.byType(FichaCodigoPantalla), findsNothing, reason: 'vuelve a la lista');
      expect(tester.takeException(), isNull);
    });

    testWidgets('«Siguiente sin código» sin ninguno más en lo cargado: el primero de la misma lista que no se ha cargado', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final guardados = <int>[];
      final api = Api(
        cliente: servidorDeSiguiente(pedidas, guardados, [fila(1, 'sin'), fila(2, 'listo', codigo: '7591234567890', fotos: 3)],
            masAlla: [fila(9, 'sin', nombre: 'MÁS ALLÁ')]),
      );
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_existencia_todas')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cb_buscar')), 'voltex');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_fila_1')));
      await tester.pumpAndSettle();
      expect(textoDe(tester, find.byKey(const ValueKey('cb_donde_ficha'))), 'Sin existencia', reason: 'abierta desde «Todos», como su fila');

      await guardarListo(tester, () => guardados.length == 1);
      await tester.tap(find.byKey(const ValueKey('cb_siguiente')));
      await tester.pumpAndSettle();
      final siguiente = pedidas.lastWhere((u) => u.path.endsWith('/codigos-barras/productos') && u.queryParameters['estado'] == 'sin');
      expect(siguiente.queryParameters['existencia'], 'todas', reason: 'con el segmento de la lista');
      expect(siguiente.queryParameters['q'], 'voltex', reason: 'y con su búsqueda');
      expect(siguiente.queryParameters['pagina'], '1');
      expect(pedidas.last.path, endsWith('/codigos-barras/producto/9'), reason: 'ni el que se acaba de guardar (aún «sin código» ahí) ni uno con código');
      expect(tester.takeException(), isNull);
    });

    testWidgets('abierta desde la ficha del chat (sin lista detrás), «¡Listo!» no ofrece «Siguiente»: solo «Volver»', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      final guardados = <int>[];
      final vueltas = await abrir(tester, Api(cliente: servidorDeSiguiente(pedidas, guardados, const [])), 4, conSiguiente: false);
      await guardarListo(tester, () => guardados.length == 1);
      expect(find.byKey(const ValueKey('cb_siguiente')), findsNothing);
      expect(find.text('Volver a la lista'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cb_volver')));
      await tester.pumpAndSettle();
      expect(vueltas, ['guardado'], reason: 'vuelve a donde estaba');
      expect(find.byType(FichaCodigoPantalla), findsNothing);
    });
  });

  testWidgets('el panel: cuánto va, la semana, por marca (filtra) y los que tienen código con sus precios', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson({
        'ok': true,
        if (r.url.queryParameters['pagina'] == '1')
          'resumen': {
            'total': 300,
            'con': 120,
            'sin': 180,
            'faltan_fotos': 20,
            'listos': 100,
            'generados': 30,
            'de_fabrica': 90,
            'con_existencia': 250,
            'sin_con_existencia': 150,
            'hoy': 4,
            'semana': [
              for (var d = 4; d <= 10; d++) {'fecha': '2026-11-${d.toString().padLeft(2, '0')}', 'n': d == 10 ? 4 : d},
            ],
            'quienes': [
              {'nombre': 'María Figueroa', 'n': 25},
            ],
            'marcas': [
              {'marca': 'VOLTEX', 'total': 120, 'con': 60},
              {'marca': 'Sin marca', 'total': 40, 'con': 0},
            ],
          },
        'filas': [
          {
            ...fila(7, 'listo', codigo: '7591234567890', fotos: 3),
            'descripcion': 'Aceite de motor.',
            'precios': [
              {'codigo': 'PD1', 'valor': 12.5, 'clase': 'detal'},
            ],
            'fotos_lista': [
              {'orden': 1, 'url': 'https://ejemplo.test/1.jpg'},
            ],
            'cargado_por': 'María Figueroa',
            'cargado_en': '2026-11-10 09:12',
            'origen': 'escaneado',
          },
        ],
        'total': 1200,
        'pagina': 1,
        'hay_mas': false,
      });
    }));
    await tester.pumpWidget(MaterialApp(home: CodigosBarrasPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/mi-panel/codigos-barras/datos'));
    expect(find.text('40 %'), findsOneWidget);
    expect(find.text('180'), findsOneWidget, reason: 'el resumen sigue con todo el catálogo');
    expect(find.text('150'), findsOneWidget, reason: 'y dice cuántos de ellos tienen existencia: el número del botón de Mi panel');
    expect(find.text('sin código con existencia'), findsOneWidget);
    // «sin código con existencia» se parte en varias líneas: los números de su fila siguen a la misma altura.
    expect(tester.getTopLeft(find.text('90')).dy, tester.getTopLeft(find.text('150')).dy, reason: '«de fábrica» no baja');
    expect(tester.getTopLeft(find.text('30')).dy, tester.getTopLeft(find.text('150')).dy, reason: '«generados aquí» tampoco');
    expect(find.text('Hoy 4 · 7 días 43'), findsOneWidget, reason: '4+5+6+7+8+9 y los 4 de hoy');
    final lista = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cbp_marca_VOLTEX')), 200, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.text('María Figueroa'), findsOneWidget);
    expect(find.text('60/120'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cbp_marca_VOLTEX')));
    await tester.pumpAndSettle();
    expect(pedidas.last.queryParameters['marca'], 'VOLTEX');
    await tester.scrollUntilVisible(find.text('Con código · VOLTEX'), 200, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.text('Con código · VOLTEX'), findsOneWidget);

    await tester.scrollUntilVisible(find.byKey(const ValueKey('cbp_fila_7')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('PD1 \$12,50'), findsOneWidget);
    expect(find.text('María Figueroa · 2026-11-10 09:12 · escaneado'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Van 1 de 1.200'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Van 1 de 1.200'), findsOneWidget, reason: 'el pie, con sus miles');
    expect(tester.takeException(), isNull);
  });

  // El código DIBUJADO (0.9.34), como JsBarcode en la web: las barras de cada uno son las que saca JsBarcode con esos mismos
  // códigos (`node` con public/js/jsbarcode/JsBarcode.all.min.js, 10 nov 2026). Sin los ceros del margen.
  group('el código dibujado, como JsBarcode', () {
    String bits(List<bool> m) => m.map((b) => b ? '1' : '0').join();
    String sinMargen(String s) => s.replaceAll(RegExp(r'^0+|0+$'), '');

    test('Code 128: juego C para las cifras (la impar en A) y B para lo demás', () {
      expect(modulosCode128('1234'), '110100111001011001110010001011000100100111101100011101011');
      expect(modulosCode128('12345'), '1101001110010110011100100010110001110101111011011100100111011010001100011101011');
      expect(modulosCode128('ABC-123'),
          '1101001000010100011000100010110001000100011010011011100100111001101100111001011001011100101100001001100011101011');
      expect(modulosCode128('AC-20'), '110100100001010001100010001000110100110111001100111001010011101100110110111101100011101011');
      expect(modulosCode128('7591234567890'),
          '110100111001100001001011110110110111011011101011101100010000101100110110111101110101111010011101100110100011101100011101011');
      expect(modulosCode128('AÑO'), isNull, reason: 'la ñ no está en el juego B');
    });

    test('EAN-13, EAN-8 y UPC-A por su tipo; un EAN-13 malo, en Code 128 como la web', () {
      final ean13 = barrasDe('7599659000729', 'EAN13')!;
      expect(ean13.formato, 'EAN13');
      expect(bits(ean13.modulos),
          sinMargen('00000000000010101100010010111000101100001010110001001011101010111001011100101110010100010011011001110100101'));
      final ean8 = barrasDe('96385074', 'EAN8')!;
      expect(ean8.formato, 'EAN8');
      expect(bits(ean8.modulos), '1010001011010111101111010110111010101001110111001010001001011100101');
      final upc = barrasDe('036000291452', 'UPCA')!;
      expect(upc.formato, 'UPCA');
      expect(bits(upc.modulos),
          sinMargen('000000001010001101011110101011110001101000110100011010101011011001110100110011010111001001110110110010100000000'));
      expect(barrasDe('7599659000728', 'EAN13')!.formato, 'C128', reason: 'el dígito de control no cuadra');
      expect(barrasDe('AC-20', 'C128')!.formato, 'C128');
    });

    test('el tipo de lo leído o escrito, y su nombre', () {
      expect(tipoDeFormato('EAN_13', '7599659000729'), 'EAN13');
      expect(tipoDeFormato('', '7599659000729'), 'EAN13');
      expect(tipoDeFormato('', '96385074'), 'EAN8');
      expect(tipoDeFormato('', '036000291452'), 'UPCA');
      expect(tipoDeFormato('CODE_128', 'AC-20'), 'C128');
      expect(nombreDelTipo('C128'), 'Code 128');
      expect(nombreDelTipo('EAN13'), 'EAN-13');
    });

    testWidgets('se dibuja en el ancho que haya, sin desbordar', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: SizedBox(width: 120, child: CodigoBarras(valor: '7591234567890', tipo: 'C128', alto: 46, modulo: 1.5)))),
      ));
      expect(tester.getSize(find.byType(CodigoBarras)).width, lessThanOrEqualTo(120));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('el panel: tocar un producto abre su hoja, como la web (código grande, fotos, precios y quién)', (tester) async {
    telefono(tester);
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      if (r.url.path.endsWith('/codigos-barras/producto/7')) {
        return respuestaJson({
          'ok': true,
          'producto': {
            ...detalle(7, codigo: '7599659000729', fotos: 2),
            'tipo': 'EAN13',
            'cargas': [
              {'codigo': '7599659000729', 'antes': null, 'origen': 'escaneado', 'quien': 'ANGEL VELASQUEZ', 'cuando': '2026-11-10 14:02'},
            ],
          },
        });
      }
      return respuestaJson({
        'ok': true,
        'resumen': {
          'total': 1, 'con': 1, 'sin': 0, 'faltan_fotos': 0, 'listos': 1, 'generados': 0, 'de_fabrica': 1, 'hoy': 1,
          'semana': [
            for (var d = 4; d <= 10; d++) {'fecha': '2026-11-${d.toString().padLeft(2, '0')}', 'n': d == 10 ? 1 : 0},
          ],
          'quienes': const [], 'marcas': const [],
        },
        'filas': [
          {
            ...fila(7, 'listo', codigo: '7599659000729', fotos: 2),
            'tipo': 'EAN13',
            'precios': [
              {'codigo': 'PD1', 'valor': 11.77, 'clase': 'detal'},
              {'codigo': 'PM5', 'valor': 7018, 'clase': 'mayor'},
            ],
            'fotos_lista': [
              {'orden': 1, 'url': 'https://ejemplo.test/1.jpg'},
              {'orden': 2, 'url': 'https://ejemplo.test/2.jpg'},
            ],
            'cargado_por': 'ANGEL VELASQUEZ',
            'cargado_en': '2026-11-10 14:02',
            'origen': 'escaneado',
          },
        ],
        'total': 1,
        'pagina': 1,
        'hay_mas': false,
      });
    }));
    // Con el tema de la app, que pone la Inter.
    await tester.pumpWidget(MaterialApp(theme: Apariencia.instancia.temaMaterial, home: CodigosBarrasPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    final lista = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('cbp_codigo_7')), 300, scrollable: lista);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('cbp_codigo_7')), matching: find.byType(CodigoBarras)), findsOneWidget,
        reason: 'la fila lleva el código dibujado');

    await tester.tap(find.byKey(const ValueKey('cbp_fila_7')));
    await tester.pumpAndSettle();
    expect(pedidas.last.path, endsWith('/codigos-barras/producto/7'));
    expect(find.byKey(const ValueKey('cb_hoja_titulo')), findsOneWidget);
    expect(find.text('SKU SKU7 · VOLTEX · ACEITES'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('cb_hoja_codigo')), matching: find.byType(CodigoBarras)), findsOneWidget);
    expect(find.text('EAN-13 · de fábrica'), findsOneWidget);
    expect(find.byKey(const ValueKey('cb_hoja_etiqueta')), findsOneWidget);
    final etiqueta = tester.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const ValueKey('cb_hoja_etiqueta')), matching: find.text('Etiqueta')));
    expect(etiqueta.text.style?.fontFamily, 'Inter', reason: 'un `textStyle` en `styleFrom` la perdía');
    for (final t in ['Sus fotos', 'Frente', 'Detrás', 'Etiqueta', 'Sus precios', 'PD1 \$11,77', 'PM5 \$7.018,00', 'Quién le puso el código']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('ANGEL VELASQUEZ lo escaneó el 10/11/2026'), findsOneWidget, reason: 'las cargas del producto');

    await tester.tap(find.byKey(const ValueKey('cb_hoja_etiqueta')));
    await tester.pumpAndSettle();
    expect(find.byType(EtiquetaCodigo), findsOneWidget);
    expect(find.text('7  599659  000729'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
