import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/solicitud_ajuste_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/solicitud_ajuste.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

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
}
