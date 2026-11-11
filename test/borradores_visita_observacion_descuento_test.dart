import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/visita_estado.dart';
import 'package:chat_ghm/pantallas/descuento.dart';
import 'package:chat_ghm/pantallas/observacion_nueva.dart';
import 'package:chat_ghm/pantallas/visita_nueva.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// El borrador de la visita, la observación y «Solicitar descuento» (29 oct 2026), como el del cobro: lo llenado a
// medias se guarda en el teléfono y, al volver a abrir el formulario desde el MISMO chat, sale «Tienes … a medias».
// «Seguir» lo deja como estaba (las fotos, copiadas a la carpeta del borrador); «Empezar otro» y enviarlo bien lo
// borran. Sin red, el formulario se abre con lo que se guardó del servidor.

/// Un PNG de 1×1 de verdad: la foto se pinta sin errores.
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Copiar la foto, borrar el borrador o leer la foto al subirla es E/S de archivos de verdad, que en una prueba de
/// widgets (con su reloj de mentira) no avanza sola: se le dan vueltas de verdad hasta que se cumpla [hasta].
Future<void> darVueltas(WidgetTester tester, bool Function() hasta, {int maximo = 100}) async {
  for (var i = 0; i < maximo && !hasta(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

/// El valor de un campo de un `multipart/form-data` (con o sin las cabeceras de texto UTF-8 que pone `http`).
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

/// Toca algo que puede quedar tapado por el pie fijo.
Future<void> tocar(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Un botón «abrir» que empuja el formulario, como el ⊞ del chat.
Widget lanzador(Future<void> Function(BuildContext context) abrir) => MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => abrir(context), child: const Text('abrir'))))),
    );

/// La foto que hace la «cámara» de las pruebas: un archivo en la caché, como el de `image_picker`.
String fotoDeCamara(Directory tmp, String nombre) {
  final f = File('${tmp.path}/cache/$nombre')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png);
  return f.path;
}

/// Una imagen de la pantalla que pinta el archivo [ruta].
Finder imagenDe(String ruta) => find.byWidgetPredicate((w) => w is Image && w.image is FileImage && (w.image as FileImage).file.path == ruta);

// ── La visita ──

/// `rutas/evaluar/{cliente}/datos`, como lo da `VisitasController::chatVisita`.
Map<String, dynamic> datosVisita() => {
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
      'plantilla': [
        {
          'nombre': 'Exhibición',
          'items': [
            {'texto': 'Orden del anaquel', 'tipo': 'puntuacion', 'puntos_max': 10},
          ],
        },
      ],
      'aviso_plantilla': null,
      'url_pedido': 'https://sistema.example.com/pos/create?sale_type=sales_order&contact_id=55&visita=55',
      'url_pedido_pop': null,
      'url_cobro': null,
      'parada_id': 321,
      'parada_ruta_id': 900,
      'comprobantes': [],
      'max_fotos': 4,
      'descuento_especial': null,
      'facturas_vencidas': [],
      'moneda': '\$',
    };

Future<LecturaGps> gpsAqui({bool pedirPermiso = true}) async => const LecturaGps(estado: 'ok', lat: 9.7458, lon: -63.1833, precision: 8);

Future<LecturaGps> gpsLejos({bool pedirPermiso = true}) async => const LecturaGps(estado: 'ok', lat: 10.4806, lon: -66.9036, precision: 8);

/// La visita al cliente 55 con su servidor de mentira; la red, el chat y el GPS se cambian entre una apertura y otra.
class Visitas {
  Visitas(this.tmp);

  final Directory tmp;
  final pedidos = <http.Request>[];
  final local = AlmacenEnMemoria();
  var hayRed = true;
  var conv = 40;
  LeerGps gps = gpsAqui;
  var fotos = 0;

  late final api = Api(cliente: MockClient((r) async {
    pedidos.add(r);
    if (!hayRed) throw http.ClientException('sin red');
    if (r.url.path.endsWith('/llegada')) return respuestaJson({'success': true, 'hora': '09:10'});
    if (r.method == 'POST') return respuestaJson({'success': 1, 'msg': 'Visita registrada.', 'ficha_chat': 0});
    return respuestaJson(datosVisita());
  }));

  String get clave => claveBorradorVisita(3, 55, 40);
  Map<String, dynamic> get guardado => jsonDecode(local.datos[clave]!) as Map<String, dynamic>;

  Widget pantalla() => lanzador((c) async {
        await abrirVisita(
          c,
          api,
          cliente: 55,
          parada: 321,
          conv: conv,
          leerGps: gps,
          local: local,
          miId: 3,
          tomarFoto: (_) async => fotoDeCamara(tmp, 'IMG_${++fotos}.jpg'),
        );
      });
}

/// Una visita sin evaluación hasta el cierre, con su foto y la nota, y se sale con la ✕. Devuelve la copia de la foto.
Future<String> visitaAMedias(WidgetTester tester, Visitas m) async {
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  expect(find.text('Tienes una visita a medias'), findsNothing);
  await tester.tap(find.text('Sí, estoy aquí'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continuar ›'));
  await tester.pumpAndSettle();
  expect(m.local.datos[m.clave], isNull, reason: 'contestar dónde se está no es todavía una visita a medias');
  await tester.scrollUntilVisible(find.text('Iniciar visita sin evaluación'), 200, scrollable: find.byType(Scrollable).first);
  await tester.tap(find.text('Iniciar visita sin evaluación'));
  await tester.pumpAndSettle();
  expect(find.text('📸 Foto de la visita'), findsOneWidget);

  await tester.tap(find.text('Foto 1'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Tomar foto'));
  await darVueltas(tester, () => find.text('Foto 1').evaluate().isEmpty);
  await tester.pumpAndSettle();
  expect(find.text('Foto 1'), findsNothing, reason: 'la foto ya está en su hueco');

  await tester.tap(find.text('Siguiente ›'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Ir al cierre ›'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, 'Llevó 3 cajas');
  // Sin salir (como si Android cerrara la app): al medio segundo ya está guardado.
  await tester.pump(const Duration(milliseconds: 600));
  expect(m.guardado['nota'], 'Llevó 3 cajas');

  await tester.tap(find.byTooltip('Cerrar la visita'));
  await tester.pumpAndSettle();
  expect(find.textContaining('queda guardado en este teléfono'), findsOneWidget);
  await tester.tap(find.text('Salir'));
  await tester.pumpAndSettle();
  expect(find.text('abrir'), findsOneWidget);

  final copia = (m.guardado['fotos'] as List).first as String;
  expect(copia, startsWith(Borrador.carpetaDePrueba!.path), reason: 'una copia, fuera de la caché que Android vacía');
  expect(File(copia).existsSync(), isTrue);
  return copia;
}

// ── La observación ──

/// `observaciones/escribir`: los tipos en que la persona es autora.
Map<String, dynamic> opcionesObservacion() => {
      'success': true,
      'tipos': [
        {
          'id': 4,
          'nombre': 'Mantenimiento',
          'descripcion': 'Lo que se rompe en la tienda',
          'origenes': [
            {'id': 8, 'nombre': 'GHM Maturín'},
          ],
          'categorias': [],
        },
      ],
      'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
      'max_fotos': 4,
      'ubicaciones': [
        {'id': 8, 'nombre': 'GHM Maturín'},
        {'id': 9, 'nombre': 'GHM Oil'},
      ],
    };

class Observaciones {
  Observaciones(this.tmp);

  final Directory tmp;
  final pedidos = <http.Request>[];
  final local = AlmacenEnMemoria();
  var hayRed = true;
  var conv = 77;
  var fotos = 0;
  String? resultado;

  late final api = Api(cliente: MockClient((r) async {
    pedidos.add(r);
    if (!hayRed) throw http.ClientException('sin red');
    if (r.url.path.endsWith('/observaciones/escribir')) return respuestaJson(opcionesObservacion());
    return respuestaJson({'success': true, 'id': 31, 'ficha_en': 'el grupo «Tienda Maturín»'});
  }));

  String get clave => claveBorradorObservacion(3, 77);
  Map<String, dynamic> get guardado => jsonDecode(local.datos[clave]!) as Map<String, dynamic>;

  Widget pantalla() => lanzador((c) async {
        resultado = await abrirObservacionNueva(
          c,
          api: api,
          conv: conv,
          local: local,
          miId: 3,
          tomarFotos: (_, __) async => [fotoDeCamara(tmp, 'OBS_${++fotos}.jpg')],
        );
      });
}

/// El origen que enseña el formulario (el único desplegable que admite «ninguno» en este tipo).
int? origenElegido(WidgetTester tester) => tester.widget<DropdownButton<int?>>(find.byType(DropdownButton<int?>).first).value;

/// Una observación con su texto, la prioridad alta, el origen y una foto; y se sale con «atrás». Devuelve la copia.
Future<String> observacionAMedias(WidgetTester tester, Observaciones m) async {
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  expect(find.text('Tienes una observación a medias'), findsNothing);
  await tester.enterText(find.byType(TextField), 'La santamaría no baja');
  await tocar(tester, find.text('Alta'));
  await tocar(tester, find.byType(DropdownButton<int?>).first);
  await tester.tap(find.text('GHM Maturín').last);
  await tester.pumpAndSettle();
  await tocar(tester, find.text('Cámara'));
  await darVueltas(tester, () => find.byType(Image).evaluate().isNotEmpty);
  await tester.pumpAndSettle();
  expect(find.byType(Image), findsOneWidget);

  await tester.pageBack();
  await tester.pumpAndSettle();
  expect(find.text('abrir'), findsOneWidget);
  expect(m.guardado['descripcion'], 'La santamaría no baja');
  final copia = (m.guardado['fotos'] as List).single as String;
  expect(copia, startsWith(Borrador.carpetaDePrueba!.path), reason: 'una copia, fuera de la caché que Android vacía');
  return copia;
}

// ── «Solicitar descuento» ──

Map<String, dynamic> facturaDsc() => {
      'numero': '0001',
      'fecha': '01/10/2026',
      'total': 240,
      'saldo': 240,
      'vence': '2026-10-10',
      'dias_vencida': 17,
      'ya_reportado': 0,
      'disponible': 240,
      'ambigua': false,
      'vencida': true,
      'valery': false,
      'con_lineas': true,
      'desc_pendiente': 0,
    };

class Descuentos {
  final pedidos = <http.Request>[];
  final local = AlmacenEnMemoria();
  var hayRed = true;
  var conv = 55;
  String? resultado;

  late final api = Api(cliente: MockClient((r) async {
    pedidos.add(r);
    if (!hayRed) throw http.ClientException('sin red');
    final p = r.url.path;
    if (r.method == 'POST') {
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      return respuestaJson({'success': true, 'id': 77, 'monto': d['monto'], 'msg': 'Solicitud de descuento #77 enviada', 'ficha_en': 'el grupo «GHM OIL Ana»'});
    }
    if (p.endsWith('/descuento/clientes')) {
      return respuestaJson({
        'success': true,
        'clientes': [
          {'id': 9, 'nombre': 'Taller El Tornillo', 'empresa': 'Repuestos C.A.', 'rif': 'J-40123456-7', 'telefono': '', 'deuda': 240, 'en_revision': 0, 'vendedor': 'Ana', 'reciente': true},
        ],
      });
    }
    if (p.endsWith('/factura')) {
      return respuestaJson({
        'success': true,
        'factura': {...facturaDsc(), 'pagado': 0, 'total_original': 240, 'descuento_total': 0, 'negociacion': 'Contado · Divisa', 'sugerido_pct': 5},
        'lineas': [
          {'id': 501, 'producto': 'Aceite 20W50', 'cantidad': 2, 'precio': 50, 'subtotal': 100, 'actual': 45},
        ],
        'contenido': null,
      });
    }
    return respuestaJson({
      'success': true,
      'facturas': [facturaDsc()],
    });
  }));

  String get clave => claveBorradorDescuento(3, 55);
  Map<String, dynamic> get guardado => jsonDecode(local.datos[clave]!) as Map<String, dynamic>;

  Widget pantalla() => lanzador((c) async {
        resultado = await abrirDescuento(c, api: api, local: local, conv: conv, miId: 3);
      });
}

/// Una solicitud hasta revisar, con 30 $ y su motivo; y se sale volviendo paso a paso hasta cerrar (la única salida).
Future<void> descuentoAMedias(WidgetTester tester, Descuentos m) async {
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  expect(find.text('Tienes una solicitud de descuento a medias'), findsNothing);
  await tester.tap(find.text('Taller El Tornillo'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('0001'));
  await tester.pumpAndSettle();
  expect(find.text('¿Cuánto descuento?'), findsOneWidget);
  await tester.enterText(find.widgetWithText(TextField, '12,00'), '30');
  await tester.pump();
  await tester.tap(find.text('Continuar'));
  await tester.pumpAndSettle();
  expect(find.text('Revisa y envía'), findsOneWidget);
  await tester.enterText(find.byType(TextField), 'Pagó de contado');
  await tester.pump();
  for (var i = 0; i < 3; i++) {
    await tester.tap(find.byTooltip('Paso anterior'));
    await tester.pumpAndSettle();
  }
  expect(find.text('¿A qué cliente?'), findsOneWidget);
  await tester.tap(find.byTooltip('Cerrar'));
  await tester.pumpAndSettle();
  expect(find.text('abrir'), findsOneWidget);
  expect(aMapaDe(m.guardado['cliente'])['id'], 9);
  expect(m.guardado['monto'], '30');
  expect(m.guardado['motivo'], 'Pagó de contado');
}

Map<String, dynamic> aMapaDe(dynamic v) => v as Map<String, dynamic>;

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('borradores_formularios_');
    Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
  });

  tearDown(() {
    Borrador.carpetaDePrueba = null;
    tmp.deleteSync(recursive: true);
  });

  group('La visita', () {
    testWidgets('«Seguir» la deja donde estaba, con su foto y sin volver a marcar la llegada; guardada, el borrador se borra', (tester) async {
      pantallaGrande(tester);
      final m = Visitas(tmp);
      await tester.pumpWidget(m.pantalla());
      final copia = await visitaAMedias(tester, m);

      // Se vuelve a abrir ya en otro sitio: la ubicación que vale es la del sitio de la visita.
      m.gps = gpsLejos;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una visita a medias'), findsOneWidget);
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 6 de 6 · Cierre'), findsOneWidget, reason: 'donde se quedó');
      expect(find.text('Llevó 3 cajas'), findsOneWidget);

      // «Atrás» sigue el mismo camino de antes, y en las fotos está la suya.
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('📸 Foto de la visita'), findsOneWidget);
      expect(find.text('Foto 1'), findsNothing);
      expect(imagenDe(copia), findsOneWidget);
      await tester.tap(find.text('Siguiente ›'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ir al cierre ›'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('💾 Guardar visita'));
      await darVueltas(tester, () => find.text('abrir').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget, reason: 'guardada, la pantalla se cerró');
      expect(m.pedidos.where((r) => r.url.path.endsWith('/llegada')), hasLength(1), reason: 'la llegada ya estaba marcada: no se repite');
      final envio = m.pedidos.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/rutas/evaluar/55'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'tipo'), 'sin_evaluacion');
      expect(campo(cuerpo, 'resultado'), 'sin_evaluacion');
      expect(campo(cuerpo, 'nota_visita'), 'Llevó 3 cajas');
      expect(campo(cuerpo, 'latitud'), '9.7458', reason: 'la del sitio de la visita, no la de ahora');
      expect(campo(cuerpo, 'parada_id'), '321');
      expect(campo(cuerpo, 'chat_conv'), '40');
      expect(cuerpo, contains('filename="visita.jpg"'));
      expect(m.local.datos[m.clave], '', reason: 'guardada: fuera el borrador');
      await darVueltas(tester, () => !File(copia).existsSync());
      expect(File(copia).existsSync(), isFalse, reason: 'y la copia de su foto');
    });

    testWidgets('«Empezar otro» la deja de cero y borra lo guardado, con la copia de su foto', (tester) async {
      pantallaGrande(tester);
      final m = Visitas(tmp);
      await tester.pumpWidget(m.pantalla());
      final copia = await visitaAMedias(tester, m);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empezar otro'));
      await tester.pumpAndSettle();
      expect(find.text('📍 ¿Estás en la ubicación de este cliente?'), findsOneWidget, reason: 'de cero');
      expect(find.text('Paso 1 de 6 · Ubicación'), findsOneWidget);
      expect(m.local.datos[m.clave], '', reason: 'lo guardado se borra');
      // Windows no deja borrar un archivo abierto, y al tocar «Empezar otro» la foto todavía se está pintando: en
      // la PC de trabajo (`tools/probar.py`) la copia se queda. Android y el CI (Linux) sí la borran, y aquí se comprueba.
      if (!Platform.isWindows) {
        await darVueltas(tester, () => !File(copia).existsSync());
        expect(File(copia).existsSync(), isFalse, reason: 'y la copia de su foto');
      }

      // Salir sin haber hecho nada no deja otro borrador.
      await tester.tap(find.byTooltip('Cerrar la visita'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
      expect(m.local.datos[m.clave], '');
    });

    testWidgets('el borrador de un chat no sale al abrir la visita desde otro', (tester) async {
      pantallaGrande(tester);
      final m = Visitas(tmp);
      await tester.pumpWidget(m.pantalla());
      await visitaAMedias(tester, m);

      m.conv = 41;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una visita a medias'), findsNothing);
      expect(find.text('📍 ¿Estás en la ubicación de este cliente?'), findsOneWidget);
      expect(m.guardado['nota'], 'Llevó 3 cajas', reason: 'el del otro chat sigue guardado');
      await tester.pumpWidget(const SizedBox());
      expect(m.local.datos[claveBorradorVisita(3, 55, 41)], isNull);
    });

    testWidgets('sin red se abre con lo guardado; si no se puede guardar la visita, el borrador se queda', (tester) async {
      pantallaGrande(tester);
      final m = Visitas(tmp);
      await tester.pumpWidget(m.pantalla());
      await visitaAMedias(tester, m);

      m.hayRed = false;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('Paso 6 de 6 · Cierre'), findsOneWidget, reason: 'sin red, con lo que se guardó del servidor');
      expect(find.text('ZZ Bodega La Esquina'), findsOneWidget);
      expect(find.text('Llevó 3 cajas'), findsOneWidget);

      await tester.tap(find.text('💾 Guardar visita'));
      const sinRed = 'Sin conexión: la visita no se guardó. Inténtalo otra vez.';
      await darVueltas(tester, () => find.text(sinRed).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text(sinRed), findsOneWidget);
      expect(m.guardado['nota'], 'Llevó 3 cajas', reason: 'sin guardar, el borrador se queda');
      await tester.pumpWidget(const SizedBox());
      expect(m.guardado['nota'], 'Llevó 3 cajas');
    });
  });

  group('La observación', () {
    testWidgets('«Seguir» trae el texto, lo elegido y la foto; enviada, el borrador y la copia se borran', (tester) async {
      pantallaGrande(tester);
      final m = Observaciones(tmp);
      await tester.pumpWidget(m.pantalla());
      final copia = await observacionAMedias(tester, m);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una observación a medias'), findsOneWidget);
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('La santamaría no baja'), findsOneWidget);
      expect(origenElegido(tester), 8, reason: 'el origen sigue elegido');
      expect(imagenDe(copia), findsOneWidget);

      await tocar(tester, find.text('Enviar observación'));
      await darVueltas(tester, () => m.resultado != null);
      await tester.pumpAndSettle();
      expect(m.resultado, 'Observación enviada. Ya les llegó a quienes corresponde. Su ficha quedó en el grupo «Tienda Maturín».');
      final envio = m.pedidos.last;
      expect(envio.url.path, endsWith('/observaciones/crear'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(campo(cuerpo, 'tipo_id'), '4');
      expect(campo(cuerpo, 'descripcion'), 'La santamaría no baja');
      expect(campo(cuerpo, 'prioridad'), 'alta');
      expect(campo(cuerpo, 'location_id'), '8');
      expect(campo(cuerpo, 'conversacion_id'), '77');
      expect(cuerpo, contains('filename="observacion-1.jpg"'));
      expect(m.local.datos[m.clave], '', reason: 'enviada: fuera el borrador');
      await darVueltas(tester, () => !File(copia).existsSync());
      expect(File(copia).existsSync(), isFalse, reason: 'y la copia de su foto');
    });

    testWidgets('«Empezar otro» la deja vacía y borra lo guardado, con la copia de su foto', (tester) async {
      pantallaGrande(tester);
      final m = Observaciones(tmp);
      await tester.pumpWidget(m.pantalla());
      final copia = await observacionAMedias(tester, m);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empezar otro'));
      await tester.pumpAndSettle();
      expect(find.text('La santamaría no baja'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(origenElegido(tester), isNull, reason: 'sin origen elegido');
      expect(m.local.datos[m.clave], '', reason: 'lo guardado se borra');
      // Windows no deja borrar un archivo abierto, y al tocar «Empezar otro» la foto todavía se está pintando: en
      // la PC de trabajo (`tools/probar.py`) la copia se queda. Android y el CI (Linux) sí la borran, y aquí se comprueba.
      if (!Platform.isWindows) {
        await darVueltas(tester, () => !File(copia).existsSync());
        expect(File(copia).existsSync(), isFalse, reason: 'y la copia de su foto');
      }

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(m.local.datos[m.clave], '', reason: 'salir sin tocar nada no deja otro');
    });

    testWidgets('el borrador de un chat no sale al abrirla desde otro', (tester) async {
      pantallaGrande(tester);
      final m = Observaciones(tmp);
      await tester.pumpWidget(m.pantalla());
      await observacionAMedias(tester, m);

      m.conv = 78;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una observación a medias'), findsNothing);
      expect(find.text('La santamaría no baja'), findsNothing);
      expect(m.guardado['descripcion'], 'La santamaría no baja', reason: 'el del otro chat sigue guardado');
      await tester.pumpWidget(const SizedBox());
      expect(m.local.datos[claveBorradorObservacion(3, 78)], isNull);
    });

    testWidgets('sin red se abre con lo guardado; si no sale, el borrador se queda', (tester) async {
      pantallaGrande(tester);
      final m = Observaciones(tmp);
      await tester.pumpWidget(m.pantalla());
      final copia = await observacionAMedias(tester, m);

      m.hayRed = false;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que se rompe en la tienda'), findsOneWidget, reason: 'los tipos, de lo guardado');
      expect(find.text('La santamaría no baja'), findsOneWidget);
      expect(imagenDe(copia), findsOneWidget);

      await tocar(tester, find.text('Enviar observación'));
      const sinRed = 'Sin conexión: no se envió. Revisa tu internet y vuelve a intentarlo.';
      await darVueltas(tester, () => find.text(sinRed).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text(sinRed), findsOneWidget);
      expect(m.resultado, isNull);
      expect(m.guardado['descripcion'], 'La santamaría no baja', reason: 'sin enviar, el borrador se queda');
      expect(File(copia).existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Solicitar descuento', () {
    testWidgets('«Seguir» vuelve al descuento con lo tecleado y el motivo; enviada, el borrador se borra', (tester) async {
      pantallaGrande(tester);
      final m = Descuentos();
      await tester.pumpWidget(m.pantalla());
      await descuentoAMedias(tester, m);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una solicitud de descuento a medias'), findsOneWidget);
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuánto descuento?'), findsOneWidget, reason: 'para cerrar se volvió al paso 1, pero se sigue en el descuento');
      expect(find.text('Factura 0001 · Taller El Tornillo'), findsOneWidget);
      expect(find.widgetWithText(TextField, '30'), findsOneWidget, reason: 'lo tecleado, no el descuento del día');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Pagó de contado'), findsOneWidget);

      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      expect(find.text('Solicitud #77 enviada'), findsOneWidget);
      expect(jsonDecode(m.pedidos.lastWhere((r) => r.method == 'POST').body), {
        'contact_id': 9,
        'invoice_no': '0001',
        'tipo': 'general',
        'observacion': 'Pagó de contado',
        'conversacion_id': 55,
        'pct': 12.5,
        'monto': 30.0,
      });
      expect(m.local.datos[m.clave], '', reason: 'enviada: fuera el borrador');
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(m.resultado, '🏷️ Solicitud de descuento #77 enviada');
      expect(m.local.datos[m.clave], '', reason: 'y al cerrar no se vuelve a guardar');
    });

    testWidgets('«Empezar otro» la deja de cero y borra lo guardado', (tester) async {
      pantallaGrande(tester);
      final m = Descuentos();
      await tester.pumpWidget(m.pantalla());
      await descuentoAMedias(tester, m);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Empezar otro'));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué cliente?'), findsOneWidget);
      expect(m.local.datos[m.clave], '', reason: 'lo guardado se borra');
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(m.local.datos[m.clave], '', reason: 'salir sin elegir nada no deja otro');
    });

    testWidgets('el borrador de un chat no sale al abrirla desde otro', (tester) async {
      pantallaGrande(tester);
      final m = Descuentos();
      await tester.pumpWidget(m.pantalla());
      await descuentoAMedias(tester, m);

      m.conv = 56;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('Tienes una solicitud de descuento a medias'), findsNothing);
      expect(find.text('¿A qué cliente?'), findsOneWidget);
      expect(m.guardado['motivo'], 'Pagó de contado', reason: 'el del otro chat sigue guardado');
      await tester.pumpWidget(const SizedBox());
      expect(m.local.datos[claveBorradorDescuento(3, 56)], isNull);
    });

    testWidgets('sin red se sigue con lo guardado; si no sale, el borrador se queda', (tester) async {
      pantallaGrande(tester);
      final m = Descuentos();
      await tester.pumpWidget(m.pantalla());
      await descuentoAMedias(tester, m);

      m.hayRed = false;
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Seguir'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuánto descuento?'), findsOneWidget, reason: 'la factura, de lo guardado');
      expect(find.widgetWithText(TextField, '30'), findsOneWidget);
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('Pagó de contado'), findsOneWidget, reason: 'el motivo, de lo guardado');
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      expect(m.pedidos.where((r) => r.method == 'POST'), hasLength(1), reason: 'se intentó enviar');
      expect(find.text('Solicitud #77 enviada'), findsNothing);
      // El aviso va al final de la lista, que no construye lo que no se ve: se baja hasta él.
      const sinRed = 'Sin conexión. Revisa la señal e inténtalo otra vez.';
      await tester.scrollUntilVisible(find.text(sinRed), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text(sinRed), findsOneWidget);
      expect(m.guardado['motivo'], 'Pagó de contado', reason: 'sin enviar, el borrador se queda');
      await tester.pumpWidget(const SizedBox());
      expect(m.guardado['motivo'], 'Pagó de contado');
    });
  });
}
