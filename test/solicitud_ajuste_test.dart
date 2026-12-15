import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/solicitud_ajuste_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/solicitud_ajuste.dart';
import 'package:chat_ghm/ui/ficha_inventario.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:chat_ghm/ui/zona_fotos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

void main() {
  test('solicitud_ajuste está registrada como herramienta nativa y de grupo', () {
    expect(herramientasNativas, contains('solicitud_ajuste'));
    expect(herramientasDeGrupo.any((h) => h.$1 == 'solicitud_ajuste'), isTrue);
    expect(nombreDeHerramienta('solicitud_ajuste'), '🔧 Solicitud de ajuste');
  });

  testWidgets('flujo completo de 3 pasos: sede, conteo aplicado, motivo, producto, restar/sacar y envío', (tester) async {
    Map<String, dynamic>? payloadEnviado;

    final api = Api(
      cliente: MockClient((r) async {
        final path = r.url.path;
        if (path.endsWith('/solicitud-ajuste/inicio')) {
          return respuestaJson({
            'ok': true,
            'ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL GTO', 'cuenta_por_empaque': false},
              {'id': 2, 'nombre': 'GHM OIL R.L.', 'cuenta_por_empaque': false},
            ],
            'todas_ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL GTO', 'cuenta_por_empaque': false},
              {'id': 2, 'nombre': 'GHM OIL R.L.', 'cuenta_por_empaque': false},
            ],
            'acciones': [
              {'clave': 'sacar_sistema', 'etiqueta': 'Sacar de sistema (Faltante)', 'corta': 'Sacar de sistema'},
              {'clave': 'agregar_sistema', 'etiqueta': 'Añadir a sistema (Sobrante)', 'corta': 'Añadir a sistema'},
              {'clave': 'restar', 'etiqueta': 'Restar (enviar a otra sede)', 'corta': 'Restar → otra sede'},
              {'clave': 'sumar', 'etiqueta': 'Sumar (traer de otra sede)', 'corta': 'Sumar ← otra sede'},
            ],
            'motivos': [
              {'texto': 'Corrección de conteo', 'ayuda': 'Ajustar diferencias sin modificar el conteo.'},
              {'texto': 'Producto dañado o avería', 'ayuda': 'Mercancía rota o derramada.'},
            ],
            'conteos_habilitados': true,
          });
        }
        if (path.endsWith('/solicitud-ajuste/conteos')) {
          return respuestaJson({
            'ok': true,
            'conteos': [
              {'id': 42, 'label': 'Conteo #42 · Aplicado (5 ítems · 11/12/2026)'},
            ],
          });
        }
        if (path.endsWith('/solicitud-ajuste/productos')) {
          return respuestaJson({
            'ok': true,
            'productos': [
              {
                'variation_id': 901,
                'product_id': 301,
                'nombre': 'PAILA 20W50 VENEMAX',
                'sku': '4825',
                'stock': 30,
                'unidad': 'uds',
                'stock_texto': '30 uds',
                'foto': '',
              },
            ],
          });
        }
        if (path.endsWith('/solicitud-ajuste/stock-contraparte')) {
          return respuestaJson({'ok': true, 'stock': 12, 'stock_texto': '12 uds'});
        }
        if (r.method == 'POST' && path.endsWith('/solicitud-ajuste')) {
          payloadEnviado = jsonDecode(r.bodyFields['datos'] ?? '{}') as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'msg': 'Solicitud de ajuste #88 enviada. Quedó pendiente de aprobación.',
            'solicitud': {'id': 88, 'numero': 'Ajuste #88'},
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    final estado = SolicitudAjusteEstado(api);
    String? resultadoPop;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              resultadoPop = await Navigator.of(ctx).push<String>(
                MaterialPageRoute<String>(builder: (_) => SolicitudAjustePantalla(estado: estado)),
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    // Paso 1: elegir ubicación y motivo
    await tester.tap(find.byKey(const ValueKey('aj_loc_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corrección de conteo'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    // Paso 2: buscar y agregar producto
    await tester.enterText(find.byKey(const ValueKey('aj_inp_buscar')), 'PAILA');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('PAILA 20W50 VENEMAX'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('aj_res_901')));
    await tester.pumpAndSettle();

    // Cambiar a Restar y verificar validación si no hay sede B
    await tester.tap(find.byKey(const ValueKey('aj_acc_0_restar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();
    expect(find.textContaining('selecciona la otra ubicación'), findsOneWidget);

    // Volver a Sacar de sistema y pasar a Revisar
    await tester.tap(find.byKey(const ValueKey('aj_acc_0_sacar_sistema')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    // Paso 3: confirmar envío
    expect(find.text('Resumen de la solicitud'), findsOneWidget);
    expect(find.text('Enviar solicitud'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    expect(payloadEnviado, isNotNull);
    expect(payloadEnviado!['location_id'], 1);
    expect(payloadEnviado!['motivo'], 'Corrección de conteo');
    expect((payloadEnviado!['lineas'] as List).length, 1);
    expect(((payloadEnviado!['lineas'] as List).first as Map)['accion'], 'sacar_sistema');
    expect(resultadoPop, contains('#88'));
  });

  testWidgets('permite adjuntar de 1 a 5 fotos de soporte por ítem y enviarlas como multipart en fotos_lineas[0][]', (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('aj_foto_test_');
    final pngMinimo = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');
    final img1 = File('${tmpDir.path}${Platform.pathSeparator}soporte_1.png')..writeAsBytesSync(pngMinimo, flush: true);
    final img2 = File('${tmpDir.path}${Platform.pathSeparator}soporte_2.png')..writeAsBytesSync(pngMinimo, flush: true);
    final img3 = File('${tmpDir.path}${Platform.pathSeparator}soporte_3.png')..writeAsBytesSync(pngMinimo, flush: true);

    addTearDown(() {
      galeriaDePrueba = null;
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });
    galeriaDePrueba = (_) async => [XFile(img1.path), XFile(img2.path), XFile(img3.path)];

    String? contentTypeEnviado;
    String? cuerpoMultipart;

    final api = Api(
      cliente: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/solicitud-ajuste/inicio')) {
          return respuestaJson({
            'ok': true,
            'ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL GTO', 'cuenta_por_empaque': false},
            ],
            'todas_ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL GTO', 'cuenta_por_empaque': false},
            ],
            'acciones': [
              {'clave': 'sacar_sistema', 'etiqueta': 'Sacar de sistema (Faltante)', 'corta': 'Sacar de sistema'},
            ],
            'motivos': [
              {'texto': 'Producto dañado o avería', 'ayuda': ''},
            ],
            'conteos_habilitados': false,
            'max': {'fotos_por_item': 5},
          });
        }
        if (path.endsWith('/solicitud-ajuste/productos')) {
          return respuestaJson({
            'ok': true,
            'productos': [
              {
                'variation_id': 901,
                'product_id': 301,
                'nombre': 'PAILA 20W50 VENEMAX',
                'sku': '4825',
                'stock': 30,
                'unidad': 'uds',
                'stock_texto': '30 uds',
                'foto': '',
              },
            ],
          });
        }
        if (req.method == 'POST' && path.endsWith('/solicitud-ajuste')) {
          contentTypeEnviado = req.headers['content-type'];
          cuerpoMultipart = utf8.decode(req.bodyBytes, allowMalformed: true);
          return respuestaJson({
            'ok': true,
            'msg': 'Solicitud de ajuste #99 enviada.',
            'solicitud': {'id': 99, 'numero': 'Ajuste #99'},
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    final estado = SolicitudAjusteEstado(api);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).push<String>(
                MaterialPageRoute<String>(builder: (_) => SolicitudAjustePantalla(estado: estado)),
              );
            },
            child: const Text('Abrir'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    // Paso 1
    await tester.tap(find.byKey(const ValueKey('aj_loc_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Producto dañado o avería'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    // Paso 2: agregar producto y 3 fotos de soporte
    await tester.enterText(find.byKey(const ValueKey('aj_inp_buscar')), 'PAILA');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('aj_res_901')));
    await tester.pumpAndSettle();

    final btnGaleria = find.byKey(const ValueKey('galeria-aj_soporte_0'));
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.ensureVisible(btnGaleria);
    await tester.pumpAndSettle();
    await tester.tap(btnGaleria);
    for (var i = 0; i < 100 && estado.lineas.first.fotosSoportePaths.length < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(estado.lineas.first.fotosSoportePaths.length, 3);

    // Paso 3: confirmar resumen y enviar
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();
    expect(find.text('📷 3 fotos soporte'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    for (var i = 0; i < 100 && cuerpoMultipart == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(contentTypeEnviado, contains('multipart/form-data'));
    expect(cuerpoMultipart, contains('name="datos"'));
    expect(RegExp(r'name="fotos_lineas\[0\]\[\]"').allMatches(cuerpoMultipart!).length, 3);
  });

  testWidgets('permite seleccionar varias ubicaciones A y agregar productos de distintas sedes en una sola solicitud', (tester) async {
    Map<String, dynamic>? payloadEnviado;

    final api = Api(
      cliente: MockClient((r) async {
        final path = r.url.path;
        if (path.endsWith('/solicitud-ajuste/inicio')) {
          return respuestaJson({
            'ok': true,
            'ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL', 'cuenta_por_empaque': false},
              {'id': 2, 'nombre': 'ABANICO', 'cuenta_por_empaque': false},
            ],
            'todas_ubicaciones': [
              {'id': 1, 'nombre': 'GHM OIL', 'cuenta_por_empaque': false},
              {'id': 2, 'nombre': 'ABANICO', 'cuenta_por_empaque': false},
            ],
            'acciones': [
              {'clave': 'sacar_sistema', 'etiqueta': 'Sacar de sistema (Faltante)', 'corta': 'Sacar de sistema'},
              {'clave': 'agregar_sistema', 'etiqueta': 'Añadir a sistema (Sobrante)', 'corta': 'Añadir a sistema'},
            ],
            'motivos': [
              {'texto': 'Diferencia de inventario', 'ayuda': ''},
            ],
            'conteos_habilitados': false,
          });
        }
        if (path.endsWith('/solicitud-ajuste/productos')) {
          final loc = r.url.queryParameters['location_id'];
          return respuestaJson({
            'ok': true,
            'productos': [
              {
                'variation_id': loc == '1' ? 901 : 902,
                'product_id': loc == '1' ? 301 : 302,
                'nombre': loc == '1' ? 'ACEITE GHM 1' : 'FILTRO ABANICO 2',
                'sku': loc == '1' ? 'SKU1' : 'SKU2',
                'stock': 10,
                'unidad': 'uds',
                'stock_texto': '10 uds',
                'foto': '',
              },
            ],
          });
        }
        if (r.method == 'POST' && path.endsWith('/solicitud-ajuste')) {
          payloadEnviado = jsonDecode(r.bodyFields['datos'] ?? '{}') as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'msg': 'Solicitud de ajuste #105 enviada.',
            'solicitud': {'id': 105, 'numero': 'Ajuste #105'},
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    final estado = SolicitudAjusteEstado(api);
    await tester.pumpWidget(MaterialApp(home: SolicitudAjustePantalla(estado: estado)));
    await tester.pumpAndSettle();

    // Paso 1: marcar ambas ubicaciones A y motivo
    await tester.tap(find.byKey(const ValueKey('aj_loc_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('aj_loc_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diferencia de inventario'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    // Paso 2: cambiar a sede 1, agregar producto de sede 1; luego cambiar a sede 2 y agregar producto de sede 2
    await tester.tap(find.byKey(const ValueKey('aj_activa_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('aj_inp_buscar')), 'ACEITE');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('aj_res_901')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('aj_activa_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('aj_inp_buscar')), 'FILTRO');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('aj_res_902')));
    await tester.pumpAndSettle();

    // Paso 3: revisar y enviar
    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();
    expect(find.text('GHM OIL, ABANICO'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('btn_ajuste_siguiente')));
    await tester.pumpAndSettle();

    expect(payloadEnviado, isNotNull);
    final lineas = payloadEnviado!['lineas'] as List;
    expect(lineas.length, 2);
    expect((lineas[0] as Map)['location_id'], 1);
    expect((lineas[1] as Map)['location_id'], 2);
  });

  testWidgets('pedirPasoConOpciones muestra checks de afecta deuda, recalcula en vivo y devuelve mapa seleccionado', (tester) async {
    ({String nota, Map<String, int>? afectaDeuda})? resultado;

    final accion = <String, dynamic>{
      'clave': 'procesar',
      'etiqueta': '✅ Procesar ajuste al stock',
      'estilo': 'principal',
      'pide_texto': true,
      'pregunta': 'Observación del procesamiento (opcional)',
      'obligatoria': false,
      'ayuda': 'Se aplicarán los movimientos de stock/traslados sobre el inventario.',
      'items_deuda': [
        {
          'id': 101,
          'sku': 'SKU-F',
          'producto': 'ACEITE FALTANTE',
          'accion': 'sacar_sistema',
          'cantidad': 2,
          'location_id': 1,
          'location_nombre': 'GHM OIL',
          'monto_usd': 20.0,
          'afecta_deuda': true,
        },
        {
          'id': 102,
          'sku': 'SKU-S',
          'producto': 'FILTRO SOBRANTE',
          'accion': 'agregar_sistema',
          'cantidad': 1,
          'location_id': 1,
          'location_nombre': 'GHM OIL',
          'monto_usd': 5.0,
          'afecta_deuda': true,
        },
      ],
    };

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              resultado = await pedirPasoConOpciones(ctx, accion);
            },
            child: const Text('Abrir diálogo'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Abrir diálogo'));
    await tester.pumpAndSettle();

    expect(find.textContaining(r'$15.00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('inv_deuda_101')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No se cargará deuda al líder'), findsOneWidget);

    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(resultado, isNotNull);
    expect(resultado!.afectaDeuda, {'101': 0, '102': 1});
  });
}
