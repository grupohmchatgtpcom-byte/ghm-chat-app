import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/checkin_supervisor_tienda.dart';
import 'package:chat_ghm/pantallas/checkin_supervisor_tienda_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

import 'apoyo.dart';

Map<String, dynamic> _inicioHerramienta() => {
      'ok': true,
      'conv': 55,
      'puede_editar_plantilla': true,
      'tiendas': [
        {
          'id': 19,
          'nombre': 'GHM OIL GTO',
          'visitas_mes': 2,
          'ultima_fecha': '07/12/2026 09:30 am',
          'ultimo_pct': 92.5,
          'ultimo_resultado': 'aprobado',
        },
        {
          'id': 3,
          'nombre': 'KIN-KIN MOTORS',
          'visitas_mes': 0,
          'ultima_fecha': null,
          'ultimo_pct': null,
          'ultimo_resultado': null,
        },
      ],
      'preguntas': [
        {'id': 1, 'clave': 'sm_01', 'titulo': 'Verificación de limpieza de tienda', 'tipo': 'evaluacion', 'orden': 1, 'activo': true},
        {'id': 2, 'clave': 'sm_02', 'titulo': 'Limpieza de fosa y área de la fosa', 'tipo': 'evaluacion', 'orden': 2, 'activo': true},
        {'id': 3, 'clave': 'sm_18', 'titulo': 'Reportar requerimientos adicionales', 'tipo': 'observacion', 'orden': 3, 'activo': true},
      ],
    };

void main() {
  test('checkin_supervisor_tienda está registrada en herramientas nativas, de grupo y MiPanel', () {
    expect(herramientasNativas.contains('checkin_supervisor_tienda'), true);
    expect(herramientasDeGrupo.any((h) => h.$1 == 'checkin_supervisor_tienda'), true);

    final panel = MiPanel.fromJson({
      'ok': true,
      'datos': {
        'secciones': {'checkin_supervisor_tienda': true},
      },
      'checkin_supervisor_resumen': {
        'visitas_mes': 7,
        'promedio_mes': 88.4,
        'criticos_mes': 1,
        'tiendas_pendientes': 3,
      },
    });
    expect(panel.ve('checkin_supervisor_tienda'), true);
    expect(panel.checkinSupervisorResumen?['visitas_mes'], 7);
    expect(panel.checkinSupervisorResumen?['tiendas_pendientes'], 3);
  });

  testWidgets('Herramienta Checkin Supervisor: selecciona tienda, valida No cumple, sube foto por lote y guarda', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final tmpDir = Directory.systemTemp.createTempSync('sup_foto_test_');
    final png1x1 = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    final fotoTmp = File('${tmpDir.path}/evidencia.png')..writeAsBytesSync(png1x1);
    addTearDown(() {
      camaraDePrueba = null;
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    });
    camaraDePrueba = (_, __, ___) async => XFile(fotoTmp.path);

    var subioLote = false;
    String? loteSubido;
    Map<String, String>? payloadFinal;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/checkin-supervisor-tienda/inicio')) {
          return respuestaJson(_inicioHerramienta());
        }
        if (p.endsWith('/checkin-supervisor-tienda') && r.method == 'POST') {
          final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
          if (cuerpo.contains('name="solo_fotos_lote"')) {
            expect(cuerpo.contains('name="foto[sm_01]"'), true);
            final m = RegExp(r'name="fotos_lote"(?:\r\n[^\r\n]+)*\r\n\r\n(.*?)\r\n--', dotAll: true).firstMatch(cuerpo);
            loteSubido = m?.group(1);
            subioLote = true;
            return respuestaJson({'ok': true, 'fotos': 1});
          }
          payloadFinal = r.bodyFields;
          return respuestaJson({
            'ok': true,
            'id': 42,
            'codigo': 'SM-00042',
            'porcentaje': 50.0,
            'resultado': 'critico',
            'resultado_texto': 'Crítico',
            'location_nombre': 'KIN-KIN MOTORS',
            'msg': 'Check-in SM-00042 guardado correctamente.',
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: CheckinSupervisorTiendaPantalla(api: api, conv: 55)));
    await tester.pumpAndSettle();

    // Paso 1: filtro segmentado Pendientes este mes muestra solo KIN-KIN MOTORS
    expect(find.text('GHM OIL GTO'), findsOneWidget);
    expect(find.text('KIN-KIN MOTORS'), findsOneWidget);
    await tester.tap(find.text('Pendientes este mes (1)'));
    await tester.pumpAndSettle();
    expect(find.text('GHM OIL GTO'), findsNothing);
    expect(find.text('KIN-KIN MOTORS'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sup_tienda_3')));
    await tester.pumpAndSettle();

    // Paso 2, punto 1: elegir Cumple + tomar foto
    expect(find.text('Verificación de limpieza de tienda'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sup_opt_sm_01_cumple')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sup_btn_foto')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomar foto con la cámara'));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar foto'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sup_dock_next')));
    await tester.pumpAndSettle();

    // Punto 2: No cumple exige observación obligatoria
    expect(find.text('Limpieza de fosa y área de la fosa'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sup_opt_sm_02_no_cumple')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sup_dock_next')));
    await tester.pumpAndSettle();
    expect(find.textContaining('breve observación'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('sup_obs_sm_02')), 'Fosa con aceite derramado');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sup_dock_next')));
    await tester.pumpAndSettle();

    // Punto 3 (observación libre)
    expect(find.text('Reportar requerimientos adicionales'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('sup_obs_sm_18')), 'Reponer escobas');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sup_dock_next')));
    await tester.pumpAndSettle();

    // Paso 3: resumen (1 cumple + 1 no cumple => 50,0%)
    expect(find.text('50,0%'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('sup_obs_general')), 'Revisar mañana');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sup_dock_guardar')));
    for (var k = 0; k < 25 && find.byKey(const ValueKey('sup_btn_ver_dashboard')).evaluate().isEmpty; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(subioLote, true);
    expect(loteSubido, isNotNull);
    expect(payloadFinal, isNotNull);
    expect(payloadFinal!['location_id'], '3');
    expect(payloadFinal!['conv'], '55');
    expect(payloadFinal!['fotos_lote'], loteSubido);
    expect(payloadFinal!['observaciones_generales'], 'Revisar mañana');
    final respMap = jsonDecode(payloadFinal!['respuestas']!) as Map<String, dynamic>;
    expect(respMap['sm_01']['estado'], 'cumple');
    expect(respMap['sm_02']['estado'], 'no_cumple');
    expect(respMap['sm_02']['observacion'], 'Fosa con aceite derramado');
    expect(respMap['sm_18']['estado'], 'texto');

    // Confirmación con botón Ver en Dashboard
    expect(find.text('SM-00042'), findsOneWidget);
    expect(find.byKey(const ValueKey('sup_btn_ver_dashboard')), findsOneWidget);
  });

  testWidgets('Dashboard Supervisión Master: Resumen, Historial/Detalle/Eliminar y Editor de Preguntas', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var eliminadoId = 0;
    List<dynamic>? preguntasGuardadas;
    var restauro = false;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/inicio')) {
          return respuestaJson({
            'ok': true,
            'puede_crear': true,
            'puede_editar_plantilla': true,
            'puede_eliminar': true,
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/resumen')) {
          return respuestaJson({
            'ok': true,
            'datos': {
              'periodo': r.url.queryParameters['periodo'] ?? 'mes',
              'location_id': 0,
              'tiendas': [
                {'id': 19, 'nombre': 'GHM OIL GTO'},
                {'id': 3, 'nombre': 'KIN-KIN MOTORS'},
              ],
              'kpis': {
                'visitas': 4,
                'promedio': 87.5,
                'tiendas_visitadas': 1,
                'tiendas_total': 2,
                'aprobados': 3,
                'atencion': 1,
                'criticos': 0,
                'no_cumple': 2,
                'regular': 3,
              },
              'por_tienda': [
                {
                  'location_id': 19,
                  'nombre': 'GHM OIL GTO',
                  'visitas': 4,
                  'promedio': 87.5,
                  'resultado': 'aprobado',
                  'no_cumple': 2,
                  'ultima_fecha': '08/12/2026 10:00 am',
                  'ultima_id': 42,
                },
              ],
              'faltantes': [
                {'id': 3, 'nombre': 'KIN-KIN MOTORS'},
              ],
              'incidencias': [
                {'clave': 'sm_02', 'titulo': 'Limpieza de fosa', 'no_cumple': 2, 'regular': 1},
              ],
            },
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/historial')) {
          return respuestaJson({
            'ok': true,
            'datos': {
              'total': 1,
              'pagina': 1,
              'hay_mas': false,
              'filas': [
                {
                  'id': 42,
                  'codigo': 'SM-00042',
                  'location_id': 19,
                  'location_nombre': 'GHM OIL GTO',
                  'supervisor_nombre': 'Carlos Master',
                  'porcentaje': 87.5,
                  'resultado': 'aprobado',
                  'resultado_texto': 'Aprobado',
                  'cumple': 15,
                  'regular': 1,
                  'no_cumple': 1,
                  'na': 0,
                  'tiene_requerimientos': true,
                  'fecha': '08/12/2026 10:00 am',
                },
              ],
            },
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/visita/42') && r.method == 'GET') {
          return respuestaJson({
            'ok': true,
            'visita': {
              'id': 42,
              'codigo': 'SM-00042',
              'location_id': 19,
              'location_nombre': 'GHM OIL GTO',
              'supervisor_nombre': 'Carlos Master',
              'porcentaje': 87.5,
              'resultado': 'aprobado',
              'resultado_texto': 'Aprobado',
              'cumple': 15,
              'regular': 1,
              'no_cumple': 1,
              'na': 0,
              'observaciones_generales': 'Buena gestión general',
              'requerimientos': 'Cambiar bombillo de fosa',
              'fecha': '08/12/2026 10:00 am',
              'puede_eliminar': true,
              'respuestas': [
                {
                  'id': 1,
                  'clave': 'sm_01',
                  'titulo': 'Limpieza de tienda',
                  'tipo': 'evaluacion',
                  'estado': 'cumple',
                  'estado_texto': 'Cumple',
                  'observacion': null,
                  'foto': null,
                  'orden': 1,
                },
              ],
            },
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/visita/42') && r.method == 'DELETE') {
          eliminadoId = 42;
          return respuestaJson({'ok': true, 'msg': 'Check-in eliminado.'});
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/plantilla') && r.method == 'GET') {
          return respuestaJson({
            'ok': true,
            'puede_editar': true,
            'preguntas': [
              {'id': 1, 'clave': 'sm_01', 'titulo': 'Limpieza de tienda', 'tipo': 'evaluacion', 'orden': 1, 'activo': true},
              {'id': 2, 'clave': 'sm_18', 'titulo': 'Requerimientos', 'tipo': 'observacion', 'orden': 2, 'activo': true},
            ],
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/plantilla') && r.method == 'POST') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          preguntasGuardadas = body['preguntas'] as List<dynamic>;
          return respuestaJson({
            'ok': true,
            'preguntas': [
              for (var i = 0; i < preguntasGuardadas!.length; i++)
                {
                  'id': i + 1,
                  'clave': (preguntasGuardadas![i] as Map)['clave'] ?? 'sm_new_$i',
                  'titulo': (preguntasGuardadas![i] as Map)['titulo'],
                  'tipo': (preguntasGuardadas![i] as Map)['tipo'],
                  'orden': i + 1,
                  'activo': true,
                },
            ],
            'msg': 'Preguntas actualizadas (${preguntasGuardadas!.length} activas).',
          });
        }
        if (p.endsWith('/mi-panel/checkin-supervisor-tienda/plantilla/restaurar') && r.method == 'POST') {
          restauro = true;
          return respuestaJson({
            'ok': true,
            'preguntas': [
              {'id': 1, 'clave': 'sm_01', 'titulo': 'Verificación de limpieza de tienda', 'tipo': 'evaluacion', 'orden': 1, 'activo': true},
            ],
            'msg': 'Se restauraron las 18 preguntas base de Supervisión Master.',
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: CheckinSupervisorTiendaPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    // Pestaña Resumen
    expect(find.text('Supervisión Master'), findsWidgets);
    expect(find.text('88%'), findsOneWidget);
    expect(find.text('KIN-KIN MOTORS'), findsOneWidget);
    expect(find.text('Limpieza de fosa'), findsOneWidget);

    // Pestaña Historial + Detalle + Eliminar
    await tester.tap(find.byKey(const ValueKey('sup_tab_historial')));
    await tester.pumpAndSettle();
    expect(find.text('GHM OIL GTO'), findsOneWidget);
    expect(find.text('Con requerimientos'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sup_visita_42')));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar bombillo de fosa'), findsOneWidget);
    expect(find.text('Buena gestión general'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sup_btn_eliminar_visita')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(eliminadoId, 42);

    // Pestaña Preguntas: agregar, guardar y restaurar
    await tester.tap(find.byKey(const ValueKey('sup_tab_preguntas')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sup_preg_txt_0')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sup_preg_agregar')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('sup_preg_txt_2')), 'Verificar iluminación exterior');
    await tester.pumpAndSettle();

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -350));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sup_preg_guardar')));
    await tester.pumpAndSettle();
    expect(preguntasGuardadas, isNotNull);
    expect(preguntasGuardadas!.length, 3);
    expect((preguntasGuardadas![2] as Map)['titulo'], 'Verificar iluminación exterior');
    expect(find.textContaining('Preguntas actualizadas'), findsOneWidget);

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sup_preg_restaurar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();
    expect(restauro, true);
    expect(find.textContaining('Se restauraron las 18 preguntas base'), findsOneWidget);
  });
}
