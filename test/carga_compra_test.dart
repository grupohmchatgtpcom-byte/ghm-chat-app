import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/carga_compra_estado.dart';
import 'package:chat_ghm/pantallas/carga_compra.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Solicitud de carga de compra» del ⊞ (app 0.9.12, 30 oct 2026), contra lo que arman `SolicitudDelChat::inicio`,
// `buscarProveedores`, `buscarProductos`, `linea` y `guardar` por las rutas del token (`CargaCompraAppTest` en el
// servidor), y lo que la web hace sin preguntar (`chat/carga_compra.blade.php`).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> inicioJson({List<Map<String, dynamic>>? ubicaciones, Map<String, String>? empaques}) => {
      'ok': true,
      'ubicaciones': ubicaciones ?? [
        {'id': 4, 'nombre': 'GALPÓN RAÚL LEONI'},
      ],
      'numero': 'SC-0042',
      // Un servidor de antes del 14 nov 2026; desde «todo es bulto», `{'caja': 'Bulto', 'unidad': 'Unidad'}`.
      'empaques': empaques ?? {'caja': 'Caja', 'bulto': 'Bulto', 'unidad': 'Unidad'},
      'limites': {
        'docs': 4,
        'fotos': 10,
        'minimos': {'documentos': 1, 'fotos': 1},
        'ext_documento': ['pdf'],
        'ext_foto': ['jpg', 'jpeg', 'png', 'webp'],
        'bytes': 5242880,
        'max_nombre': 150,
      },
    };

Map<String, dynamic> lineaJson({int id = 501, String empaque = 'caja', num uds = 12}) => {
      'variation_id': id,
      'nombre': 'Aceite 20W50 galón',
      'sku': 'AC-2050',
      'foto': null,
      'unidad': 'Und',
      'empaque': empaque,
      'cajas': 1,
      'uds': uds,
      'sugeridas': {'caja': empaque == 'caja' ? uds : null, 'bulto': null},
      'litros_u': 3.785,
      'peso_u': 0,
    };

/// El campo `datos` (el JSON de lo escrito) de un formulario multipart.
Map<String, dynamic> datosDe(http.Request envio) {
  final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
  final m = RegExp(r'name="datos"(?:\r\n[^\r\n]+)*\r\n\r\n(.*?)\r\n--', dotAll: true).firstMatch(cuerpo);
  return jsonDecode(m!.group(1)!) as Map<String, dynamic>;
}

/// El servidor de la herramienta: el inicio, los buscadores, la línea propuesta y guardar (con [alGuardar]).
MockClient servidor(List<http.Request> pedidas, {http.Response Function(http.Request r)? alGuardar, Map<String, String>? empaques}) => MockClient((r) async {
      pedidas.add(r);
      final p = r.url.path;
      if (p.endsWith('/carga-compra/inicio')) return respuestaJson(inicioJson(empaques: empaques));
      if (p.endsWith('/carga-compra/proveedores')) {
        return respuestaJson({
          'ok': true,
          'proveedores': [
            {'id': 40, 'nombre': 'ACEITES DEL ORIENTE', 'detalle': 'PRV-040'},
          ],
        });
      }
      if (p.endsWith('/carga-compra/productos')) {
        return respuestaJson({
          'ok': true,
          'productos': [
            {'variation_id': 501, 'nombre': 'Aceite 20W50 galón', 'sku': 'AC-2050', 'foto': null},
          ],
        });
      }
      if (p.endsWith('/carga-compra/linea')) return respuestaJson({'ok': true, 'linea': lineaJson(id: int.parse(r.url.queryParameters['variation_id']!))});
      if (r.method == 'POST' && p.endsWith('/carga-compra')) {
        return alGuardar?.call(r) ?? respuestaJson({'ok': true, 'msg': 'Solicitud SC-0042 enviada.', 'solicitud': {'id': 77, 'numero': 'SC-0042'}});
      }
      return respuestaJson({'ok': false, 'msg': 'ruta desconocida $p'}, 404);
    });

void main() {
  test('es nativa en el ⊞', () {
    expect(herramientasNativas, contains('carga_compra'));
  });

  group('lo que la web hace sin preguntar', () {
    test('las unidades y cambiar de empaque las conserva y recuerda lo que traía la caja', () {
      final l = <String, dynamic>{...lineaJson(), 'cajas': 3};
      expect(unidadesDe(l), 36);
      cambiarEmpaque(l, 'unidad');
      expect(l['empaque'], 'unidad');
      expect(l['cajas'], 36, reason: '3 cajas de 12 son 36 unidades');
      expect(l['uds'], 1);
      cambiarEmpaque(l, 'caja');
      expect(l['uds'], 12, reason: 'lo que traía la caja se recuerda');
      expect(l['cajas'], 3);
      cambiarEmpaque(l, 'bulto');
      expect(l['uds'], 12, reason: 'sin saber lo del bulto, se queda lo que traía');
      expect(unidadesDe(l), 36);
    });

    test('lo que falta en cada paso, con las palabras de la web', () async {
      final pedidas = <http.Request>[];
      final e = CargaCompraEstado(Api(cliente: servidor(pedidas)));
      await e.abrir();
      expect(e.ubicacion, 4, reason: 'con una sola ubicación, ya va elegida');
      expect(e.erroresDe(1), {'proveedor': 'Elige el proveedor.'});
      e.proveedor = {'id': 40, 'nombre': 'ACEITES DEL ORIENTE'};
      expect(e.siguiente(), isNull);
      expect(e.paso, 2);
      expect(e.siguiente(), 'Agrega al menos un producto.');
      await e.agregar(501);
      e.lineas[0]['uds'] = 0;
      expect(e.erroresDe(2), {'linea_0': '¿Cuántas unidades trae cada bulto?'});
      e.lineas[0]['uds'] = 12;
      expect(e.siguiente(), isNull);
      expect(e.erroresDe(3), {
        'docs': 'Falta la factura o nota de entrega: tómale una foto o adjunta el PDF.',
        'fotos': 'Falta al menos una foto de la mercancía.',
      });
      expect(e.atras(), isTrue);
      expect(e.paso, 2);
    });
  });

  group('enviar', () {
    test('va con `datos` y los archivos en `documentos[]` y `fotos[]`; un error de store() lleva a su paso', () async {
      final pedidas = <http.Request>[];
      late http.Response respuesta;
      final e = CargaCompraEstado(Api(cliente: servidor(pedidas, alGuardar: (_) => respuesta)));
      final carpeta = Directory.systemTemp.createTempSync('carga_compra');
      addTearDown(() => carpeta.deleteSync(recursive: true));
      await e.abrir();
      e.proveedor = {'id': 40, 'nombre': 'ACEITES DEL ORIENTE'};
      e.correlativo = ' F-123 ';
      await e.agregar(501);
      e.lineas[0]['cajas'] = 2;
      e.documentos.add(ArchivoCarga(File('${carpeta.path}/factura.pdf')..writeAsBytesSync([37, 80, 68, 70]), 'factura.pdf'));
      e.fotos.add(ArchivoCarga(File('${carpeta.path}/mercancia.jpg')..writeAsBytesSync([1, 2, 3]), 'mercancia.jpg'));
      e.paso = 4;

      respuesta = respuestaJson({'ok': false, 'msg': 'Agrega al menos una foto de la mercancía (máximo 10).'}, 422);
      expect(await e.enviar(), 'Agrega al menos una foto de la mercancía (máximo 10).');
      expect(e.paso, 3, reason: 'al paso de las fotos');
      expect(e.errores.keys, ['fotos']);

      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/api/chat/v1/carga-compra'));
      expect(envio.headers['content-type'], startsWith('multipart/form-data'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('name="documentos[]"; filename="factura.pdf"'));
      expect(cuerpo, contains('content-type: application/pdf'));
      expect(cuerpo, contains('name="fotos[]"; filename="mercancia.jpg"'));
      final d = datosDe(envio);
      expect(d['location_id'], 4);
      expect(d['contact_id'], 40);
      expect(d['correlativo'], 'F-123');
      expect(d['lineas'][0]['variation_id'], 501);
      expect(d['lineas'][0]['empaque'], 'caja');
      expect(d['lineas'][0]['cajas'], 2);
      expect(d['lineas'][0]['uds'], 12);
      expect(d['lineas'][0]['litros_u'], 3.785, reason: 'los litros como número, con punto');

      respuesta = respuestaJson({'ok': true, 'msg': 'Solicitud SC-0042 enviada.', 'solicitud': {'id': 77, 'numero': 'SC-0042'}});
      expect(await e.enviar(), isNull);
      expect(e.enviada, {'id': 77, 'numero': 'SC-0042'});
      expect(e.mensajeEnviada, 'Solicitud SC-0042 enviada.');
    });

    test('lo escrito y los archivos quedan en el teléfono hasta enviarla', () async {
      final carpeta = Directory.systemTemp.createTempSync('carga_borrador');
      addTearDown(() {
        Borrador.carpetaDePrueba = null;
        carpeta.deleteSync(recursive: true);
      });
      Borrador.carpetaDePrueba = Directory('${carpeta.path}/b');
      final local = AlmacenEnMemoria();
      final pedidas = <http.Request>[];
      final e = CargaCompraEstado(Api(cliente: servidor(pedidas)), local: local, miId: 3);
      await e.abrir();
      e.proveedor = {'id': 40, 'nombre': 'ACEITES DEL ORIENTE'};
      await e.agregar(501);
      final foto = await e.copiar(File('${carpeta.path}/mercancia.jpg')..writeAsBytesSync([1, 2, 3]));
      e.fotos.add(ArchivoCarga(foto, 'mercancia.jpg'));
      e.cerrar();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final otra = CargaCompraEstado(Api(cliente: servidor(pedidas)), local: local, miId: 3);
      final b = await otra.leerBorrador();
      expect(b, isNotNull);
      otra.restaurar(b!);
      expect(otra.proveedor?['id'], 40);
      expect(otra.lineas.single['variation_id'], 501);
      expect(otra.fotos.single.nombre, 'mercancia.jpg');
      expect(otra.fotos.single.archivo.existsSync(), isTrue, reason: 'la copia, fuera de la caché');
    });
  });

  testWidgets('los pasos: falta el proveedor, elegirlo, agregar un producto y su total a la vista', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    // El servidor de hoy: todo es bulto (14 nov 2026).
    final e = CargaCompraEstado(Api(cliente: servidor(pedidas, empaques: const {'caja': 'Bulto', 'unidad': 'Unidad'})));
    await tester.pumpWidget(MaterialApp(home: CargaCompraPantalla(estado: e)));
    await tester.pumpAndSettle();

    expect(find.text('¿De quién y a dónde?'), findsOneWidget);
    expect(find.text('Paso 1 de 4 · SC-0042'), findsOneWidget);
    expect(find.text('GALPÓN RAÚL LEONI'), findsOneWidget, reason: 'la única que atiende, ya elegida');

    await tester.tap(find.byKey(const ValueKey('carga_seguir')));
    await tester.pumpAndSettle();
    expect(find.text('Elige el proveedor.'), findsWidgets);
    expect(find.text('¿Qué llegó?'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('elegir_proveedor')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('buscar_hoja')), 'ace');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.queryParameters['q'], 'ace');
    await tester.tap(find.byKey(const ValueKey('resultado_0')));
    await tester.pumpAndSettle();
    expect(find.text('ACEITES DEL ORIENTE'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('carga_seguir')));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué llegó?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agregar_primero')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('buscar_hoja')), 'AC-2050');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('resultado_0')));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/carga-compra/linea'));
    expect(find.text('Unidades por bulto'), findsOneWidget, reason: 'la ficha dice cuánto trae el bulto');
    final empaque = tester.widget<SegmentedButton<String>>(find.byKey(const ValueKey('empaque')));
    expect(empaque.segments.map((x) => x.value).toList(), ['caja', 'unidad'], reason: 'Bulto o unidad, como la web: ni «Caja» ni el bulto viejo');
    expect(find.descendant(of: find.byKey(const ValueKey('empaque')), matching: find.text('Bulto')), findsOneWidget);
    expect(find.text('12 unidades'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mas')));
    await tester.pump();
    expect(find.text('24 unidades'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('linea_lista')));
    await tester.pumpAndSettle();
    expect(find.text('2 bultos × 12 = 24 unidades'), findsOneWidget);
    expect(find.text('1 producto · 24 unidades'), findsOneWidget);
  });
}
