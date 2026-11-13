import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/codigos_barras.dart';
import 'package:chat_ghm/pantallas/conteo_contar.dart';
import 'package:chat_ghm/pantallas/conteo_reconocer.dart';
import 'package:chat_ghm/reconocer/huellas.dart';
import 'package:chat_ghm/reconocer/motor_huellas.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/escaner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «📷 Reconocer» del conteo (app 0.9.37, 12 nov 2026) contra lo que manda `ReconocerProductoController::huellas`
// (`HuellasDeFotos::deLaTienda`) y la búsqueda del conteo (`searchProduct`), con un motor de mentira: el de verdad corre
// `huella_producto.js` en el WebView de Android (su receta se midió aparte, en un Chromium con la misma página). Y las
// huellas de las fotos de «Códigos de barras» (`codigos-barras/huellas`). `ConteoReconocerTest` en el servidor.

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Un vector con esos pesos en esos ejes, normalizado.
Float32List eje(Map<int, double> pesos) {
  final v = Float32List(dimHuellas);
  pesos.forEach((k, x) => v[k] = x);
  return normalizarHuella(v);
}

/// Una huella como la guarda el servidor (`aTexto` de la web): int8 en base64.
String aTextoDePrueba(Float32List v) {
  var m = 0.0;
  for (final x in v) {
    m = math.max(m, x.abs());
  }
  if (m == 0) m = 1;
  final b = Uint8List(v.length);
  for (var i = 0; i < v.length; i++) {
    final q = (v[i] / m * 127).round().clamp(-127, 127);
    b[i] = q < 0 ? q + 256 : q;
  }
  return base64Encode(b);
}

/// Un motor que no necesita Android: da lo que se le dice.
class MotorFalso extends MotorDeHuellas {
  MotorFalso({this.toma, this.texto = '', this.falla = false});

  List<Float32List> Function()? toma;
  String texto;
  bool falla;
  final cuadros = <CuadroDeToma>[];
  final fotos = <Uint8List>[];

  @override
  String get estado => 'listo';
  @override
  String get error => '';
  @override
  double? get avance => null;
  @override
  String get calculo => 'wasm';
  @override
  Future<void> preparar() async {}

  @override
  Future<HuellasDeToma> huellasDeToma(Uint8List jpeg, {required CuadroDeToma cuadro, List<double> escalas = escalasReconocer}) async {
    cuadros.add(cuadro);
    fotos.add(jpeg);
    if (falla) throw 'El reconocimiento se cerró.';
    return (vectores: toma!(), recorte: null);
  }

  @override
  Future<String> huellaDeFoto(Uint8List jpeg) async {
    fotos.add(jpeg);
    if (falla) throw 'no salió';
    return texto;
  }
}

/// Los productos de la tienda con sus huellas: uno por eje.
Map<String, dynamic> productoJson(int id, int variacion, String nombre, String sku, List<Float32List> huellas, {String marca = 'VOLTEX'}) => {
      'id': id,
      'variaciones': [variacion],
      'nombre': nombre,
      'sku': sku,
      'marca': marca,
      'foto': '/uploads/productos_fotos/mini/$id.jpg',
      'huellas': [for (final h in huellas) aTextoDePrueba(h)],
    };

final _voltex = productoJson(1139, 501, 'ACEITE 20W50 MINERAL VOLTEX 946ML', 'AC-20', [eje({0: 1})]);
final _quince = productoJson(1138, 502, 'ACEITE 15W40 VOLTEX 946ML', 'AC-15', [eje({1: 1})]);
final _dosT = productoJson(1153, 503, 'ACEITE 2T VOLTEX', 'AC-2T', [eje({2: 1}), eje({2: 0.6, 3: 0.8})]);
final _filtro = productoJson(2289, 504, 'FILTRO DE ACEITE', 'FI-1', [eje({3: 1})], marca: 'WIX');

Map<String, dynamic> huellasJson({List<Map<String, dynamic>>? productos, bool completo = true, List<int>? ids, String modelo = modeloHuellas}) {
  final lista = productos ?? [_voltex, _quince, _dosT, _filtro];
  return {
    'success': true,
    'modelo': modelo,
    'version': 1,
    'dim': 1024,
    'ubicacion_id': 4,
    'hasta': '2026-11-12 11:20:00',
    'completo': completo,
    'ids': ids ?? [for (final p in lista) p['id']],
    'productos': lista,
  };
}

/// La ficha de `searchProduct` de cada SKU (la de su variación en esta tienda).
Map<String, dynamic>? fichaDe(String sku) => switch (sku) {
      'AC-20' => {'success': true, 'product_id': 1139, 'variation_id': 501, 'name': 'ACEITE 20W50 MINERAL VOLTEX 946ML', 'sku': 'AC-20', 'unit': 'Und', 'marca': 'VOLTEX', 'categoria': 'ACEITES', 'qty_available': 7, 'sell_price': 10},
      'AC-15' => {'success': true, 'product_id': 1138, 'variation_id': 502, 'name': 'ACEITE 15W40 VOLTEX 946ML', 'sku': 'AC-15', 'unit': 'Und', 'marca': 'VOLTEX', 'categoria': 'ACEITES', 'qty_available': 4, 'sell_price': 11},
      'AC-2T' => {'success': true, 'product_id': 1153, 'variation_id': 503, 'name': 'ACEITE 2T VOLTEX', 'sku': 'AC-2T', 'unit': 'Und', 'marca': 'VOLTEX', 'categoria': 'ACEITES', 'qty_available': 2, 'sell_price': 6},
      _ => null,
    };

/// `mi-panel/conteos/contar/61`: un conteo abierto con el 15W40 ya contado.
Map<String, dynamic> contarJson() => {
      'success': true,
      'puede_crear': true,
      'motivo': null,
      'conteo': {
        'id': 61,
        'numero': 'Conteo #61',
        'ubicacion_id': 4,
        'tienda': 'GHMOIL',
        'cuenta_por_empaque': false,
        'notas': '',
        'supervisor': 'Ana Pérez',
        'es_mio': true,
        'lineas': [
          {
            'product_id': 1138,
            'variation_id': 502,
            'system_qty_snapshot': 4,
            'counted_qty': 3,
            'observacion': '',
            'fotos': ['inventory_count/f.jpg'],
            'nombre': 'ACEITE 15W40 VOLTEX 946ML',
            'sku': 'AC-15',
            'unidad': 'Und',
            'precio': 11,
            'miniaturas': [],
          },
        ],
      },
      'ubicaciones': [
        {'id': 4, 'nombre': 'GHMOIL (BL0004)', 'tienda': 'GHMOIL', 'cuenta_por_empaque': false},
      ],
      'titulo': 'Conteo #61',
      'bloqueo': null,
      'grupos_ficha': [],
    };

void main() {
  setUp(HuellasDeTienda.olvidar);
  tearDown(() {
    motorDeHuellasDePrueba = null;
    fotoDeReconocerDePrueba = null;
    escanerDeReconocerDePrueba = null;
  });

  group('las cuentas', () {
    test('la huella del servidor (int8) se lee normalizada, y la de la cámara (float32) tal cual', () {
      final v = eje({0: 0.8, 7: -0.6, 900: 0.05});
      final leida = huellaDeTexto(aTextoDePrueba(v))!;
      expect(leida.length, dimHuellas);
      expect(parecidoHuellas(leida, v), greaterThan(0.999), reason: 'el int8 apenas mueve la dirección');
      expect(parecidoHuellas(leida, leida), closeTo(1, 1e-6));
      expect(huellaDeTexto(base64Encode(Uint8List(10))), isNull, reason: 'de otro modelo: otro largo');
      expect(huellaDeTexto('no es base64 ***'), isNull);
      final f = huellaDeFloat32(base64Encode(v.buffer.asUint8List()))!;
      expect(f, v);
      expect(huellaDeFloat32(base64Encode(Uint8List(16))), isNull);
    });

    test('rankear: el mejor de cada producto entre sus fotos y los recortes, los 3 primeros', () {
      final lista = [for (final p in [_voltex, _quince, _dosT, _filtro]) ProductoReconocible.deJson(p)];
      expect(lista.first.huellas, hasLength(1));
      expect(lista[2].huellas, hasLength(2));
      final top = rankearHuellas([eje({0: 0.8, 1: 0.6}), eje({0: 0.7, 2: 0.71}), eje({9: 1})], lista);
      expect([for (final c in top) c.p.id], [1139, 1153, 1138], reason: 'el filtro no se parece en nada: queda fuera');
      expect(top[0].s, closeTo(0.8, 0.01));
      expect(top[1].s, closeTo(0.712, 0.002), reason: 'el 2T, por la mejor de sus dos fotos');
      expect(rankearHuellas([eje({9: 1})], lista).first.s, closeTo(0, 0.01), reason: 'nada se parece: el mejor, bajo el umbral');
      expect(rankearHuellas([eje({0: 1})], [ProductoReconocible.deJson({...productoJson(1, 1, 'X', 'X', const []), 'huellas': const []})]), isEmpty,
          reason: 'sin huellas no compite');
    });

    test('el nombre del archivo de una foto, como `archivoDe` de la web', () {
      expect(archivoDeLaFoto('https://sistema.grupohmvenezuela.com/uploads/productos_fotos/1794331913_1139_1_298be7.jpg'), '1794331913_1139_1_298be7.jpg');
      expect(archivoDeLaFoto('/uploads/productos_fotos/con%20espacio.jpg?v=2'), 'con espacio.jpg');
      expect(archivoDeLaFoto(''), '');
    });

    test('la página del motor: WebAssembly sin WebGL, lienzos de procesador y lo que le pide la app', () {
      for (final pieza in ["webgl: ''", 'willReadFrequently', 'window.__toma', 'window.__huellas', 'window.__listo', 'window.__arrancar', "wasm_dir: 'https://huella.ghm.local/wasm/'"]) {
        expect(paginaDelMotorDeHuellas, contains(pieza));
      }
      for (final hueco in ['__MODELO__', '__VERSION__', '__DIM__']) {
        expect(paginaDelMotorDeHuellas, contains(hueco), reason: 'el modelo y la receta los pone la app');
      }
    });
  });

  group('las huellas de la tienda', () {
    test('la primera vez todo; después solo lo que cambió, sin lo que ya no está; sin señal, lo guardado', () async {
      final pedidas = <http.Request>[];
      var respuesta = respuestaJson(huellasJson());
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuesta;
      }));
      final local = AlmacenEnMemoria();
      final h = HuellasDeTienda(api: api, local: local, miId: 3);
      var d = await h.cargar(conteo: 61, ubicacion: 4);
      expect(pedidas.single.url.path, endsWith('/mi-panel/conteos/reconocer'));
      expect(pedidas.single.url.queryParameters, {'conteo': '61'});
      expect(d.productos.map((p) => p.id), [1139, 1138, 1153, 2289]);
      expect(d.sinRed, isFalse);
      expect(local.datos.keys, contains('u3_huellas_${modeloHuellas}_v1_t4'));

      // Dentro de los dos minutos, de memoria.
      d = await h.cargar(conteo: 61, ubicacion: 4);
      expect(pedidas, hasLength(1));

      // Lo que cambió: el 15W40 con otra foto; el 2T y el filtro ya no están.
      respuesta = respuestaJson(huellasJson(productos: [productoJson(1138, 502, 'ACEITE 15W40 VOLTEX 946ML', 'AC-15', [eje({1: 1}), eje({4: 1})])], completo: false, ids: [1139, 1138]));
      d = await h.cargar(ubicacion: 4, forzar: true);
      expect(pedidas.last.url.queryParameters, {'ubicacion': '4', 'desde': '2026-11-12 11:20:00'});
      expect(d.productos.map((p) => p.id), [1139, 1138]);
      expect(d.productos.last.huellas, hasLength(2));

      // Sin señal: lo del teléfono.
      HuellasDeTienda.olvidar();
      final sinSenal = HuellasDeTienda(api: Api(cliente: MockClient((r) async => throw http.ClientException('sin señal'))), local: local, miId: 3);
      d = await sinSenal.cargar(ubicacion: 4);
      expect(d.sinRed, isTrue);
      expect(d.productos.map((p) => p.id), [1139, 1138]);
      expect((await sinSenal.guardadas(4)).map((p) => p.id), [1139, 1138]);
    });

    test('si el sistema reconoce con otro modelo, lo dice: hay que actualizar la app', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson(huellasJson(modelo: 'otro_modelo'))));
      await expectLater(HuellasDeTienda(api: api).cargar(ubicacion: 4), throwsA(isA<OtroModeloDeHuellas>()));
    });
  });

  group('la cámara de reconocer', () {
    late List<http.Request> pedidas;
    late Api api;
    late List<Map<String, dynamic>> productos;
    late Map<String, dynamic>? Function(String term) buscar;

    setUp(() {
      pedidas = [];
      productos = [_voltex, _quince, _dosT, _filtro];
      buscar = fichaDe;
      api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson());
        if (p.endsWith('/mi-panel/conteos/reconocer')) return respuestaJson(huellasJson(productos: productos));
        if (p.endsWith('/inventory-counts/search-product')) {
          final f = buscar(aTermino(r));
          return respuestaJson(f ?? {'success': false, 'msg': 'Producto no encontrado'});
        }
        if (p.endsWith('/inventory-counts/stock-products')) return respuestaJson({'results': []});
        return respuestaJson({'success': true, 'inventory_count_id': 61});
      }));
      fotoDeReconocerDePrueba = () async => Uint8List.fromList([0xFF, 0xD8, 0xFF]);
    });

    Future<void> abrirContar(WidgetTester tester, {AlmacenLocal? local}) async {
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api, id: 61, local: local ?? AlmacenEnMemoria(), miId: 3)));
      await tester.pumpAndSettle();
    }

    testWidgets('«Producto»: la foto, los 3 más parecidos con su foto, nombre, SKU y lo del sistema; elegido, se agrega en blanco', (tester) async {
      telefono(tester);
      final motor = MotorFalso(toma: () => [eje({0: 0.8, 1: 0.6}), eje({0: 0.7, 2: 0.71}), eje({9: 1})]);
      motorDeHuellasDePrueba = motor;
      await abrirContar(tester);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();

      expect(find.text('Reconocer'), findsOneWidget);
      expect(find.text('Producto'), findsOneWidget);
      expect(find.text('Código de barras'), findsOneWidget);
      expect(find.text('Pon el producto dentro del cuadro y toca el botón'), findsOneWidget);
      expect(pedidas.where((r) => r.url.path.endsWith('/reconocer')).single.url.queryParameters['conteo'], '61', reason: 'las de la tienda de ESTE conteo');

      await tester.tap(find.byKey(const ValueKey('cr_disparo')));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuál es?'), findsOneWidget);
      expect(find.text('Toca el que estás contando'), findsOneWidget);
      expect(find.text('Se parecen poco: mira bien la etiqueta antes de elegir.'), findsNothing, reason: 'el mejor se parece bastante');
      final y = [for (final id in [1139, 1153, 1138]) tester.getTopLeft(find.byKey(ValueKey('cr_cand_$id'))).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue, reason: 'del más parecido al menos: $y');
      expect(find.byKey(const ValueKey('cr_cand_2289')), findsNothing, reason: 'solo los 3 primeros');
      expect(find.text('SKU AC-20 · VOLTEX'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cr_cand_1139')), matching: find.text('Sistema')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cr_cand_1139')), matching: find.text('7')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cr_cand_1138')), matching: find.text('Contado')), findsOneWidget, reason: 'ya está en el conteo');
      // El recuadro de la toma: centrado, a 42 % de alto y el 74 % del ancho (sin cámara, la caja es la vista).
      final c = motor.cuadros.single;
      expect(c.cx, closeTo(0.5, 0.001));
      expect(c.cy, closeTo(0.42, 0.001));
      expect(c.lado, closeTo(0.74, 0.001));

      await tester.tap(find.byKey(const ValueKey('cr_cand_1139')));
      await tester.pumpAndSettle();
      expect(find.text('Agregar al conteo'), findsOneWidget, reason: 'no estaba: «Agregar al conteo»');
      expect(find.text('ACEITE 20W50 MINERAL VOLTEX 946ML'), findsWidgets);
      expect(find.text('Sin contar: pon cuántos hay (0 si no hay ninguno).'), findsOneWidget, reason: 'no suma 1 solo');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('elegir uno que ya está abre su línea, sin sumarle nada', (tester) async {
      telefono(tester);
      motorDeHuellasDePrueba = MotorFalso(toma: () => [eje({1: 1})]);
      await abrirContar(tester);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cr_disparo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cr_cand_1138')));
      await tester.pumpAndSettle();
      expect(find.text('Producto contado'), findsOneWidget);
      expect(find.text('Faltan 1 frente al sistema.'), findsNothing);
      expect(find.text('Falta 1 frente al sistema.'), findsOneWidget, reason: 'sigue en 3, como estaba');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('si no se parece a nada, «No lo reconozco»; entre 0,45 y 0,6, el aviso; «No es ninguno» lleva a buscar', (tester) async {
      telefono(tester);
      final motor = MotorFalso(toma: () => [eje({9: 1}), eje({10: 1}), eje({11: 1})]);
      motorDeHuellasDePrueba = motor;
      await abrirContar(tester);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cr_disparo')));
      await tester.pumpAndSettle();
      expect(find.text('No lo reconozco'), findsOneWidget);
      expect(find.text('Escanea el código o búscalo'), findsOneWidget);
      expect(find.text('Escanear el código'), findsOneWidget);
      expect(find.text('Buscarlo por el nombre'), findsOneWidget);
      await tester.tap(find.text('Otra foto'));
      await tester.pumpAndSettle();
      expect(find.text('No lo reconozco'), findsNothing);

      motor.toma = () => [eje({0: 0.5, 9: 0.866})];
      await tester.tap(find.byKey(const ValueKey('cr_disparo')));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuál es?'), findsOneWidget);
      expect(find.text('Se parecen poco: mira bien la etiqueta antes de elegir.'), findsOneWidget);

      await tester.tap(find.text('No es ninguno'));
      await tester.pumpAndSettle();
      expect(find.text('Nombre, SKU o código de barras'), findsOneWidget, reason: 'se cierra la cámara y se abre «Buscar»');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('sin fotos de reconocimiento en la tienda lo dice, y el motor que falla también', (tester) async {
      telefono(tester);
      productos = [];
      motorDeHuellasDePrueba = MotorFalso(falla: true, toma: () => const []);
      await abrirContar(tester);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      expect(find.text('Todavía no hay fotos para reconocer'), findsOneWidget);
      expect(find.textContaining('Se toman en «Códigos de barras»'), findsOneWidget);
      await tester.tap(find.text('Buscarlo'));
      await tester.pumpAndSettle();
      expect(find.text('Nombre, SKU o código de barras'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      HuellasDeTienda.olvidar();
      productos = [_voltex];
      await abrirContar(tester);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cr_disparo')));
      await tester.pumpAndSettle();
      expect(find.text('No se pudo preparar el reconocimiento'), findsOneWidget);
      expect(find.text('El reconocimiento se cerró.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('«Código de barras»: lee, busca con la misma búsqueda y abre; con varias presentaciones, se elige; y se recuerda', (tester) async {
      telefono(tester);
      motorDeHuellasDePrueba = MotorFalso(toma: () => const []);
      void Function(String)? leer;
      escanerDeReconocerDePrueba = (l) => leer = l;
      final local = AlmacenEnMemoria();
      buscar = (term) => switch (term) {
            '7591234567890' => fichaDe('AC-20'),
            '7590000000002' => {
                ...fichaDe('AC-15')!,
                'opciones': [
                  {...fichaDe('AC-15')!}..remove('success'),
                  {'product_id': 1138, 'variation_id': 599, 'name': 'ACEITE 15W40 VOLTEX TAMBOR', 'sku': 'AC-15-T', 'unit': 'Tambor', 'marca': 'VOLTEX', 'qty_available': 1, 'sell_price': 200},
                ],
              },
            _ => null,
          };
      await abrirContar(tester, local: local);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cr_modo_codigo')));
      await tester.pumpAndSettle();
      expect(find.text('Apunta al código de barras: se lee solo'), findsOneWidget);
      expect(find.byKey(const ValueKey('cr_disparo')), findsNothing, reason: 'el código se lee solo');
      expect(local.datos['u3_reconocer_modo'], 'codigo');

      leer!('0000000');
      await tester.pumpAndSettle();
      expect(find.text('No está en esta tienda'), findsOneWidget);
      expect(find.text('Ningún producto de GHMOIL tiene ese código'), findsOneWidget);
      await tester.tap(find.text('Seguir escaneando'));
      await tester.pumpAndSettle();

      leer!('7590000000002');
      await tester.pumpAndSettle();
      expect(find.text('Este código tiene 2 presentaciones'), findsOneWidget);
      expect(find.text('¿Cuál estás contando?'), findsOneWidget);
      expect(find.text('AC-15-T · Tambor · VOLTEX'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cr_opcion_599')));
      await tester.pumpAndSettle();
      expect(find.text('Agregar al conteo'), findsOneWidget, reason: 'la presentación de tambor no estaba en el conteo');
      expect(find.text('ACEITE 15W40 VOLTEX TAMBOR'), findsWidgets);
      await tester.pumpWidget(const SizedBox());

      // La próxima vez abre en «Código de barras» y lee al momento.
      leer = null;
      await abrirContar(tester, local: local);
      await tester.tap(find.byKey(const ValueKey('cc_reconocer')));
      await tester.pumpAndSettle();
      expect(leer, isNotNull, reason: 'abrió leyendo códigos');
      leer!('7591234567890');
      await tester.pumpAndSettle();
      expect(pedidas.where((r) => r.url.path.endsWith('/search-product')).map(aTermino).last, '7591234567890');
      expect(find.text('Agregar al conteo'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('escribir el código en «Buscar»', () {
    testWidgets('si el código lo llevan varias presentaciones, se elige cuál (como al leerlo con la cámara)', (tester) async {
      telefono(tester);
      final api = Api(cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/conteos/contar/61')) return respuestaJson(contarJson());
        if (p.endsWith('/inventory-counts/stock-products')) return respuestaJson({'results': []});
        if (p.endsWith('/inventory-counts/search-product')) {
          return respuestaJson({
            ...fichaDe('AC-15')!,
            'opciones': [
              {...fichaDe('AC-15')!}..remove('success'),
              {'product_id': 1138, 'variation_id': 599, 'name': 'ACEITE 15W40 VOLTEX TAMBOR', 'sku': 'AC-15-T', 'unit': 'Tambor', 'marca': 'VOLTEX', 'qty_available': 1, 'sell_price': 200},
            ],
          });
        }
        return respuestaJson({'success': true, 'inventory_count_id': 61});
      }));
      await tester.pumpWidget(MaterialApp(home: ContarConteoPantalla(api: api, id: 61, local: AlmacenEnMemoria(), miId: 3)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cc_buscar')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '7590000000002');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('El código «7590000000002» lo tienen 2 presentaciones: ¿cuál estás contando?'), findsOneWidget);
      expect(find.text('AC-15-T · Tambor · VOLTEX · Sistema 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cc_opcion_599')));
      await tester.pumpAndSettle();
      expect(find.text('Agregar al conteo'), findsOneWidget);
      expect(find.text('ACEITE 15W40 VOLTEX TAMBOR'), findsWidgets);
      expect(find.text('Sistema: 1 Tambor'), findsOneWidget, reason: 'la presentación elegida, no la primera');
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('las huellas de las fotos de «Códigos de barras»', () {
    test('se calculan con el motor y se mandan como la web; una que no sale no estorba a las demás', () async {
      final tmp = Directory.systemTemp.createTempSync('huellas_codigos_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      for (final o in [1, 2]) {
        File('${tmp.path}/f$o.jpg').writeAsBytesSync([0xFF, 0xD8, o]);
      }
      final huella = aTextoDePrueba(eje({0: 1}));
      motorDeHuellasDePrueba = MotorFalso(texto: huella);
      final envios = <Map<String, dynamic>>[];
      final api = Api(cliente: MockClient((r) async {
        envios.add(jsonDecode(r.body) as Map<String, dynamic>);
        expect(r.url.path, endsWith('/codigos-barras/huellas'));
        return respuestaJson({'success': true, 'guardadas': 2, 'rechazadas': []});
      }));
      final producto = {
        'fotos_lista': [
          for (final o in [1, 2, 3]) {'orden': o, 'url': 'https://sistema.grupohmvenezuela.com/uploads/productos_fotos/1794331913_77_${o}_ab.jpg'},
        ],
      };
      final n = await mandarHuellasDeFotos(api, 77, [(orden: 1, ruta: '${tmp.path}/f1.jpg'), (orden: 2, ruta: '${tmp.path}/f2.jpg'), (orden: 3, ruta: '${tmp.path}/no_esta.jpg')], producto);
      expect(n, 2);
      expect(envios.single, {
        'huellas': [
          {'producto': 77, 'orden': 1, 'archivo': '1794331913_77_1_ab.jpg', 'modelo': modeloHuellas, 'version': versionHuellas, 'vector': huella},
          {'producto': 77, 'orden': 2, 'archivo': '1794331913_77_2_ab.jpg', 'modelo': modeloHuellas, 'version': versionHuellas, 'vector': huella},
        ],
      });

      // El motor que falla, o el servidor que no deja: nada sube y nadie se entera.
      motorDeHuellasDePrueba = MotorFalso(falla: true);
      expect(await mandarHuellasDeFotos(api, 77, [(orden: 1, ruta: '${tmp.path}/f1.jpg')], producto), 0);
      expect(envios, hasLength(1));
      motorDeHuellasDePrueba = MotorFalso(texto: huella);
      final cerrado = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'msg': 'Tienes cierres de caja pendientes.'}, 423)));
      expect(await mandarHuellasDeFotos(cerrado, 77, [(orden: 1, ruta: '${tmp.path}/f1.jpg')], producto), 0);
    });

    testWidgets('al guardar las 3 fotos en la ficha, después se mandan sus huellas', (tester) async {
      telefono(tester);
      final tmp = Directory.systemTemp.createTempSync('codigos_huellas_');
      addTearDown(() {
        camaraDePrueba = null;
        escanerDePrueba = null;
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException {
          // Aún en uso.
        }
      });
      var n = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        n++;
        // Una imagen de verdad (la ficha la pinta): un PNG de 1 × 1.
        final f = File('${tmp.path}/foto$n.png')..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
        return XFile(f.path, mimeType: 'image/png');
      };
      escanerDePrueba = () async => (codigo: '7591234567890', formato: 'EAN_13');
      final huella = aTextoDePrueba(eje({5: 1}));
      motorDeHuellasDePrueba = MotorFalso(texto: huella);
      Map<String, dynamic>? huellas;
      Map<String, dynamic> producto(int fotos) => {
            'id': 1,
            'sku': 'SKU1',
            'nombre': 'PRODUCTO 1',
            'marca': 'VOLTEX',
            'categoria': 'ACEITES',
            'imagen': null,
            'codigo': fotos == 3 ? '7591234567890' : null,
            'tipo': null,
            'interno': false,
            'fotos': fotos,
            'estado': fotos == 3 ? 'listo' : 'sin',
            'descripcion': '',
            'precios': [],
            'fotos_lista': [
              for (var o = 1; o <= fotos; o++) {'orden': o, 'que': queFotoCodigo[o], 'url': 'https://sistema.grupohmvenezuela.com/uploads/productos_fotos/1794_1_${o}_cd.jpg'},
            ],
            'cargas': [],
            'generado': '2000000000015',
          };
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/codigos-barras/huellas')) {
          huellas = jsonDecode(r.body) as Map<String, dynamic>;
          return respuestaJson({'success': true, 'guardadas': 3, 'rechazadas': []});
        }
        if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Código guardado.', 'producto': producto(3)});
        return respuestaJson({'ok': true, 'producto': producto(0)});
      }));
      await tester.pumpWidget(MaterialApp(home: FichaCodigoPantalla(api: api, id: 1, nombre: 'PRODUCTO 1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cb_escanear')));
      await tester.pumpAndSettle();
      expect(n, 3);
      await tester.tap(find.byKey(const ValueKey('cb_guardar')));
      // Disco de verdad (leer las fotos): no avanza con el reloj de mentira.
      for (var i = 0; i < 300 && huellas == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(huellas, isNotNull, reason: 'se mandaron después de guardar');
      final lista = (huellas!['huellas'] as List).cast<Map<String, dynamic>>();
      expect([for (final h in lista) h['orden']], [1, 2, 3]);
      expect([for (final h in lista) h['archivo']], ['1794_1_1_cd.jpg', '1794_1_2_cd.jpg', '1794_1_3_cd.jpg']);
      expect(lista.every((h) => h['vector'] == huella && h['modelo'] == modeloHuellas && h['version'] == versionHuellas && h['producto'] == 1), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cb_listo')), findsOneWidget, reason: 'la huella no estorba al guardado');
    });
  });
}

/// El término que se buscó (`searchProduct` lleva JSON).
String aTermino(http.Request r) => (jsonDecode(r.body) as Map<String, dynamic>)['term'] as String;
