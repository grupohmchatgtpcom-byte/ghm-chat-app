import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/codigos_barras.dart';
import 'package:chat_ghm/pantallas/codigos_barras_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/codigo_barras_dibujo.dart';
import 'package:chat_ghm/ui/escaner.dart';
import 'package:chat_ghm/ui/etiqueta_codigo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

Map<String, dynamic> fila(int id, String estado, {String? codigo, int fotos = 0, bool interno = false}) => {
      'id': id,
      'sku': 'SKU$id',
      'nombre': 'PRODUCTO $id',
      'marca': 'VOLTEX',
      'categoria': 'ACEITES',
      'imagen': null,
      'codigo': codigo,
      'tipo': codigo == null ? null : (interno ? 'EAN13' : 'C128'),
      'interno': interno,
      'fotos': fotos,
      'estado': estado,
    };

Map<String, dynamic> detalle(int id, {String? codigo, int fotos = 0, bool interno = false}) => {
      ...fila(id, codigo == null ? 'sin' : (fotos < 3 ? 'fotos' : 'listo'), codigo: codigo, fotos: fotos, interno: interno),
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
            'filtros': {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': ''},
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
          'filtros': {'marca': q['marca'] ?? '', 'categoria': '', 'referencia': '', 'tienda': ''},
        });
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cb_filtros')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cb_filtros')));
      await tester.pumpAndSettle();
      expect(pedidas.last.path, endsWith('/codigos-barras/filtros'));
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
      expect(avance, endsWith('con código · VOLTEX'), reason: 'el avance dice de qué es');
      expect(find.text('Sin código · 150'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el buscador lee un código con la cámara', (tester) async {
      telefono(tester);
      final pedidas = <Uri>[];
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      addTearDown(() => escanerDePrueba = null);
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url);
        return respuestaJson({'ok': true, 'filas': [], 'total': 0, 'pagina': 1, 'hay_mas': false, 'conteos': {'todos': 0, 'sin': 0, 'con': 0, 'fotos': 0}});
      }));
      await tester.pumpWidget(MaterialApp(home: CodigosBarrasPantalla(api: api)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_buscar_camara')));
      await tester.pumpAndSettle();
      expect(pedidas.last.queryParameters['q'], '7591234567890');
      expect(pedidas.last.queryParameters['estado'], 'todos');
      expect(find.text('Ningún producto con «7591234567890».'), findsOneWidget);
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

    /// Abre la ficha desde un botón, para ver con qué vuelve.
    Future<List<String?>> abrir(WidgetTester tester, Api api, int id) async {
      final vueltas = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => vueltas.add(await Navigator.of(c).push<String>(MaterialPageRoute(builder: (_) => FichaCodigoPantalla(api: api, id: id, nombre: 'PRODUCTO $id')))),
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
        'total': 1,
        'pagina': 1,
        'hay_mas': false,
      });
    }));
    await tester.pumpWidget(MaterialApp(home: CodigosBarrasPanelPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(pedidas.single.path, endsWith('/mi-panel/codigos-barras/datos'));
    expect(find.text('40 %'), findsOneWidget);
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
    expect(tester.takeException(), isNull);
  });

  // El código DIBUJADO (0.9.34), como JsBarcode en la web: las barras de cada uno son las que saca JsBarcode con esos mismos
  // códigos (`node` con public/js/jsbarcode/JsBarcode.all.min.js, 10 nov 2026). Sin los ceros del margen.
  group('el código dibujado, como JsBarcode', () {
    String bits(List<bool> m) => m.map((b) => b ? '1' : '0').join();
    String sinMargen(String s) => s.replaceAll(RegExp(r'^0+|0+$'), '');

    test('Code 128: juego C para las cifras (la impar en B) y B para lo demás', () {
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
    await tester.pumpWidget(MaterialApp(home: CodigosBarrasPanelPantalla(api: api)));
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
