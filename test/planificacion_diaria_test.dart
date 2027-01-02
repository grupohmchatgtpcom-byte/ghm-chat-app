import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/agenda_offline.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/conversacion_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/agenda.dart';
import 'package:chat_ghm/pantallas/planificacion_diaria.dart';
import 'package:chat_ghm/pantallas/planificacion_diaria_panel.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apoyo.dart';

Map<String, dynamic> _datosDashboard({bool tareaHecha = false, bool carlosAsignado = false}) => {
      'ok': true,
      'hoy': '2026-12-11',
      'fecha': '2026-12-11',
      'es_hoy': true,
      'fecha_etiqueta': 'Vie 11 dic',
      'puede_gestionar': true,
      'grupo': {'conversacion_id': 99, 'nombre': 'Planificación Diaria'},
      'resumen': {
        'asignados': carlosAsignado ? 2 : 1,
        'planificaron': 1,
        'cumplieron_todo': tareaHecha ? 1 : 0,
        'en_progreso': tareaHecha ? 0 : 1,
        'sin_planificar': carlosAsignado ? 1 : 0,
        'varios_dias_sin_hacer': 0,
        'tareas_cumplidas': tareaHecha ? 1 : 0,
        'tareas_total': 1,
        'porcentaje_tareas': tareaHecha ? 100 : 0,
      },
      'tira_dias': [
        {'fecha': '2026-12-10', 'dia_sem': 'Jue', 'dia_num': 10, 'es_hoy': false, 'activo': false, 'planificaron': 1, 'asignados': 1},
        {'fecha': '2026-12-11', 'dia_sem': 'Vie', 'dia_num': 11, 'es_hoy': true, 'activo': true, 'planificaron': 1, 'asignados': carlosAsignado ? 2 : 1},
      ],
      'ubicaciones': [
        {'id': 5, 'nombre': 'GHM OIL GTO'},
      ],
      'tarjetas': [
        {
          'colaborador_id': 10,
          'asignado': true,
          'nombre_completo': 'Ana Gómez',
          'iniciales': 'AG',
          'cargo': 'Supervisora',
          'location_id': 5,
          'ubicacion_nombre': 'GHM OIL GTO',
          'foto_url': null,
          'estado_dia': tareaHecha ? 'cumplida' : 'en_progreso',
          'hizo_planificacion': true,
          'dias_sin_planificar': 0,
          'registro': {
            'id': 501,
            'fecha': '2026-12-11',
            'fecha_etiqueta': 'Vie 11 dic',
            'hora_creado': '8:15 am',
            'hora_actualizado': '8:20 am',
            'colaborador_id': 10,
            'colaborador_nombre': 'Ana Gómez',
            'ubicacion_nombre': 'GHM OIL GTO',
            'acompanantes': [
              {'id': 11, 'nombre': 'Carlos Pérez'},
            ],
            'tareas': [
              {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': tareaHecha, 'hora': tareaHecha ? '09:00' : null},
            ],
            'total_tareas': 1,
            'tareas_cumplidas': tareaHecha ? 1 : 0,
            'porcentaje': tareaHecha ? 100 : 0,
            'observacion': 'Todo en orden',
            'en_agenda': false,
          },
        },
      ],
      'directorio': [
        {
          'id': 10,
          'nombre_completo': 'Ana Gómez',
          'iniciales': 'AG',
          'cargo': 'Supervisora',
          'location_id': 5,
          'ubicacion_nombre': 'GHM OIL GTO',
          'foto_url': null,
          'asignado': true,
          'usuarios_chat': [
            {'id': 100, 'nombre': 'Ana Gómez'},
          ],
        },
        {
          'id': 11,
          'nombre_completo': 'Carlos Pérez',
          'iniciales': 'CP',
          'cargo': 'Vendedor',
          'location_id': 5,
          'ubicacion_nombre': 'GHM OIL GTO',
          'foto_url': null,
          'asignado': carlosAsignado,
          'usuarios_chat': [],
        },
      ],
    };

void main() {
  testWidgets('BotonPlanificacionDiariaPanel muestra resumen en Mi panel', (tester) async {
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/mi-panel/planificacion-diaria/resumen')) {
          return respuestaJson({
            'ok': true,
            'asignados': 6,
            'planificaron_hoy': 4,
            'faltan_hoy': 2,
            'tareas_cumplidas': 12,
            'tareas_total': 18,
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    var toco = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 190,
          child: BotonPlanificacionDiariaPanel(api: api, alTocar: () => toco = true),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Planificación diaria'), findsOneWidget);
    expect(find.text('4/6'), findsOneWidget);
    expect(find.text('2 sin planificar hoy'), findsOneWidget);

    await tester.tap(find.text('Planificación diaria'));
    expect(toco, isTrue);
  });

  testWidgets('PlanificacionDiariaPanelPantalla muestra KPI, marca tarea en detalle y asigna colaborador', (tester) async {
    var hecha = false;
    var carlosAsig = false;
    String? tareaMarcada;
    int? asignadoId;

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/mi-panel/planificacion-diaria/datos')) {
          return respuestaJson(_datosDashboard(tareaHecha: hecha, carlosAsignado: carlosAsig));
        }
        if (p.endsWith('/planificacion-diaria/registro/501/tarea')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          tareaMarcada = body['tarea_id']?.toString();
          hecha = true;
          final d = _datosDashboard(tareaHecha: true, carlosAsignado: carlosAsig);
          return respuestaJson({'ok': true, 'registro': (d['tarjetas'] as List).first['registro']});
        }
        if (p.endsWith('/mi-panel/planificacion-diaria/asignar')) {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          asignadoId = body['colaborador_id'] as int?;
          carlosAsig = true;
          return respuestaJson({
            'ok': true,
            'msg': 'Agregado al equipo.',
            'dashboard': _datosDashboard(tareaHecha: hecha, carlosAsignado: true),
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PlanificacionDiariaPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Planificación diaria'), findsOneWidget);
    expect(find.text('Ana Gómez'), findsOneWidget);
    expect(find.text('0/1 · 0%'), findsOneWidget);

    // Abrir hoja de detalle y marcar tarea
    await tester.tap(find.text('Ana Gómez'));
    await tester.pumpAndSettle();
    expect(find.text('Toca para tachar o desmarcar'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pdi_det_tarea_t1')));
    await tester.pumpAndSettle();
    expect(tareaMarcada, 't1');
    expect(find.text('1 de 1 · 100%'), findsOneWidget);

    // Cerrar hoja y pasar a pestaña Asignados
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pdi_tab_asignados')));
    await tester.pumpAndSettle();
    expect(find.text('Carlos Pérez'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pdi_asig_btn_11')));
    await tester.pumpAndSettle();
    expect(asignadoId, 11);
    expect(find.text('Quitar'), findsNWidgets(2));
  });

  testWidgets('PlanificacionDiariaPantalla carga plantilla y publica planificación', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Map<String, dynamic>? payloadGuardado;

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/planificacion-diaria/inicio')) {
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-11',
            'hoy_etiqueta': 'Vie 11 dic',
            'conv_id': 99,
            'usuario_id': 7,
            'puede_ver_panel': true,
            'colaborador_vinculado': {
              'id': 10,
              'nombre_completo': 'Ana Gómez',
              'iniciales': 'AG',
              'cargo': 'Supervisora',
              'location_id': 5,
              'ubicacion_nombre': 'GHM OIL GTO',
              'foto_url': null,
            },
            'plan_hoy': null,
            'pendientes_anteriores': ['Revisar pedidos pendientes'],
            'tareas_sugeridas': ['Limpieza en tienda', 'Llenar estantería'],
            'ubicaciones': [
              {'id': 5, 'nombre': 'GHM OIL GTO'},
            ],
            'colaboradores': [
              {'id': 10, 'nombre_corto': 'Ana', 'nombre_completo': 'Ana Gómez', 'iniciales': 'AG', 'location_id': 5, 'ubicacion_nombre': 'GHM OIL GTO', 'frecuencia_comp': 0, 'frecuencia_resp': 2},
              {'id': 11, 'nombre_corto': 'Carlos', 'nombre_completo': 'Carlos Pérez', 'iniciales': 'CP', 'location_id': 5, 'ubicacion_nombre': 'GHM OIL GTO', 'frecuencia_comp': 5, 'frecuencia_resp': 0},
            ],
          });
        }
        if (p.endsWith('/planificacion-diaria/guardar')) {
          payloadGuardado = jsonDecode(req.body) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'msg': 'Planificación diaria publicada (0 de 2 cumplidas).',
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PlanificacionDiariaPantalla(api: api, conv: 99)));
    await tester.pumpAndSettle();

    expect(find.text('Ana Gómez'), findsOneWidget);
    expect(find.text('Carlos'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pdi_btn_plantilla')));
    await tester.pumpAndSettle();
    expect(find.text('Limpieza en tienda'), findsOneWidget);
    expect(find.text('Llenar estantería'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pdi_btn_guardar')));
    await tester.pumpAndSettle();

    expect(payloadGuardado, isNotNull);
    expect(payloadGuardado!['colaborador_id'], 10);
    expect((payloadGuardado!['tareas'] as List).length, 2);
  });

  testWidgets('TarjetaPlanificacionDiaria se clasifica y pinta la ficha del chat', (tester) async {
    final ficha = FichaAccion(
      clave: 'planificacion_diaria',
      entidadTipo: 'planificacion_diaria',
      entidadId: 501,
      snapshot: {
        'plan_id': 501,
        'colaborador_nombre': 'Ana Gómez',
        'colaborador_cargo': 'Supervisora',
        'ubicacion': 'GHM OIL GTO',
        'fecha': '2026-12-11',
        'fecha_humana': 'Vie 11 dic',
        'hora': '8:15 am',
        'acompanantes': [
          {'id': 11, 'nombre': 'Carlos Pérez'},
        ],
        'tareas': [
          {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': true, 'hora': '09:00'},
          {'id': 't2', 'texto': 'Realizar pedidos', 'hecho': false, 'hora': null},
        ],
        'total_tareas': 2,
        'tareas_cumplidas': 1,
        'porcentaje': 50,
        'observacion': 'Turno completo',
      },
    );

    expect(tipoDeFicha(ficha), TipoFicha.planificacionDiaria);

    final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TarjetaFicha(
            ficha: ficha,
            contexto: ContextoFicha(api: api, mensajeId: 1, conv: 99),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Planificación diaria'), findsOneWidget);
    expect(find.text('1/2 · 50%'), findsOneWidget);
    expect(find.text('Ana Gómez'), findsOneWidget);
    expect(find.text('Carlos Pérez'), findsOneWidget);
    expect(find.text('Limpieza en tienda'), findsOneWidget);
    expect(find.text('Marcar avance'), findsOneWidget);
  });

  testWidgets('PlanificacionDiariaPantalla prioriza plantillas por sede, pega multilínea, reordena y guarda plantilla', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});

    Map<String, dynamic>? payloadPlantilla;
    final plantillasSrv = <Map<String, dynamic>>[
      {
        'id': 1,
        'nombre': 'Formato tienda',
        'descripcion': 'General',
        'location_id': null,
        'ubicacion_nombre': null,
        'tareas': ['Abrir caja', 'Revisar vitrina'],
        'total_tareas': 2,
        'es_compartida': true,
        'es_base': true,
        'es_propia': false,
        'puede_editar': true,
        'orden': 1,
      },
      {
        'id': 2,
        'nombre': 'Cierre GTO',
        'descripcion': 'Exclusiva GTO',
        'location_id': 5,
        'ubicacion_nombre': 'GHM OIL GTO',
        'tareas': ['Cuadrar aceite GTO', 'Verificar despacho GTO', 'Cerrar portón'],
        'total_tareas': 3,
        'es_compartida': true,
        'es_base': false,
        'es_propia': false,
        'puede_editar': true,
        'orden': 2,
      },
      {
        'id': 3,
        'nombre': 'Solo Maturín',
        'descripcion': 'Otra sede',
        'location_id': 9,
        'ubicacion_nombre': 'MATURIN',
        'tareas': ['Tarea Maturín'],
        'total_tareas': 1,
        'es_compartida': true,
        'es_base': false,
        'es_propia': false,
        'puede_editar': true,
        'orden': 3,
      },
    ];

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/planificacion-diaria/inicio')) {
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-30',
            'hoy_etiqueta': 'Mié 30 dic',
            'conv_id': 99,
            'usuario_id': 7,
            'puede_ver_panel': true,
            'puede_gestionar': true,
            'colaborador_vinculado': {
              'id': 10,
              'nombre_completo': 'Ana Gómez',
              'iniciales': 'AG',
              'cargo': 'Supervisora',
              'location_id': 5,
              'ubicacion_nombre': 'GHM OIL GTO',
            },
            'plan_hoy': null,
            'pendientes_anteriores': const [],
            'tareas_sugeridas': ['Abrir caja'],
            'plantillas': plantillasSrv,
            'ubicaciones': [
              {'id': 5, 'nombre': 'GHM OIL GTO'},
            ],
            'todas_ubicaciones': [
              {'id': 5, 'nombre': 'GHM OIL GTO'},
              {'id': 9, 'nombre': 'MATURIN'},
            ],
            'colaboradores': [
              {'id': 10, 'nombre_corto': 'Ana', 'nombre_completo': 'Ana Gómez', 'iniciales': 'AG', 'location_id': 5, 'ubicacion_nombre': 'GHM OIL GTO'},
            ],
          });
        }
        if (p.endsWith('/planificacion-diaria/plantillas') && req.method == 'POST') {
          payloadPlantilla = jsonDecode(req.body) as Map<String, dynamic>;
          final nueva = {
            'id': 88,
            'nombre': payloadPlantilla!['nombre'],
            'descripcion': payloadPlantilla!['descripcion'] ?? '',
            'location_id': payloadPlantilla!['location_id'],
            'ubicacion_nombre': null,
            'tareas': payloadPlantilla!['tareas'],
            'total_tareas': (payloadPlantilla!['tareas'] as List).length,
            'es_compartida': payloadPlantilla!['es_compartida'] == true,
            'es_base': false,
            'es_propia': true,
            'puede_editar': true,
            'orden': 10,
          };
          final todas = [...plantillasSrv, nueva];
          return respuestaJson({
            'ok': true,
            'msg': 'Plantilla creada.',
            'plantilla': nueva,
            'plantillas': todas,
            'plantillas_dashboard': todas,
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PlanificacionDiariaPantalla(api: api, conv: 99)));
    await tester.pumpAndSettle();

    // Muestra Cierre GTO (sede 5) y Formato tienda (general), pero NO Solo Maturín (sede 9) en la barra rápida.
    expect(find.text('+ Cierre GTO'), findsOneWidget);
    expect(find.text('+ Formato tienda'), findsOneWidget);
    expect(find.text('+ Solo Maturín'), findsNothing);
    expect(find.text('Sugerencias · Cierre GTO'), findsOneWidget);

    // Cargar actividades de Formato tienda -> añade 2 actividades y habilita "+ Guardar lista como plantilla"
    await tester.ensureVisible(find.text('+ Formato tienda'));
    await tester.tap(find.text('+ Formato tienda'));
    await tester.pumpAndSettle();
    expect(find.text('Abrir caja'), findsOneWidget);
    expect(find.text('Revisar vitrina'), findsOneWidget);
    expect(find.byKey(const Key('pdi_btn_guardar_como_plantilla')), findsOneWidget);

    // Abrir hoja de Plantillas y crear una nueva pegando varias líneas y reordenando
    await tester.ensureVisible(find.byKey(const Key('pdi_btn_abrir_plantillas')));
    await tester.tap(find.byKey(const Key('pdi_btn_abrir_plantillas')));
    await tester.pumpAndSettle();

    expect(find.text('Guardar lista actual como plantilla'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pdi_sheet_nueva_plantilla')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('pdi_tpl_inp_nombre')), 'Rutina Express');
    await tester.enterText(find.byKey(const Key('pdi_tpl_inp_actividad')), '- Contar baterías\n- Revisar aceites');
    await tester.tap(find.byKey(const Key('pdi_tpl_btn_anadir_act')));
    await tester.pumpAndSettle();

    expect(find.text('Contar baterías'), findsOneWidget);
    expect(find.text('Revisar aceites'), findsOneWidget);

    // Subir la segunda actividad al primer lugar
    await tester.tap(find.byKey(const Key('pdi_tpl_up_1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pdi_tpl_editor_guardar')));
    await tester.pumpAndSettle();

    expect(payloadPlantilla, isNotNull);
    expect(payloadPlantilla!['nombre'], 'Rutina Express');
    expect(payloadPlantilla!['tareas'], ['Revisar aceites', 'Contar baterías']);
  });

  testWidgets('PlanificacionDiariaPanelPantalla muestra pestaña Plantillas · N, filtra y elimina en 2 toques', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var eliminada = false;
    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/mi-panel/planificacion-diaria/datos')) {
          return respuestaJson({
            ..._datosDashboard(),
            'plantillas': [
              {
                'id': 1,
                'nombre': 'Formato tienda',
                'descripcion': 'Operación diaria',
                'location_id': null,
                'ubicacion_nombre': null,
                'tareas': ['Abrir caja', 'Barrer pasillo'],
                'total_tareas': 2,
                'es_compartida': true,
                'es_base': true,
                'puede_editar': true,
              },
              if (!eliminada)
                {
                  'id': 7,
                  'nombre': 'Inventario semanal GTO',
                  'descripcion': 'Conteo rápido',
                  'location_id': 5,
                  'ubicacion_nombre': 'GHM OIL GTO',
                  'tareas': ['Contar filtros'],
                  'total_tareas': 1,
                  'es_compartida': true,
                  'es_base': false,
                  'puede_editar': true,
                },
            ],
          });
        }
        if (p.endsWith('/planificacion-diaria/plantillas/7/eliminar')) {
          eliminada = true;
          return respuestaJson({
            'ok': true,
            'msg': 'Plantilla eliminada.',
            'plantillas': [
              {
                'id': 1,
                'nombre': 'Formato tienda',
                'descripcion': 'Operación diaria',
                'location_id': null,
                'ubicacion_nombre': null,
                'tareas': ['Abrir caja', 'Barrer pasillo'],
                'total_tareas': 2,
                'es_compartida': true,
                'es_base': true,
                'puede_editar': true,
              },
            ],
            'plantillas_dashboard': [
              {
                'id': 1,
                'nombre': 'Formato tienda',
                'descripcion': 'Operación diaria',
                'location_id': null,
                'ubicacion_nombre': null,
                'tareas': ['Abrir caja', 'Barrer pasillo'],
                'total_tareas': 2,
                'es_compartida': true,
                'es_base': true,
                'puede_editar': true,
              },
            ],
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    await tester.pumpWidget(MaterialApp(home: PlanificacionDiariaPanelPantalla(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Plantillas · 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pdi_tab_plantillas')));
    await tester.pumpAndSettle();

    expect(find.text('Plantillas reutilizables'), findsOneWidget);
    expect(find.text('Formato tienda'), findsOneWidget);
    expect(find.text('Inventario semanal GTO'), findsOneWidget);

    // Eliminar en 2 toques
    await tester.scrollUntilVisible(
      find.byKey(const Key('pdi_panel_del_7')),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pdi_panel_del_7')));
    await tester.pumpAndSettle();
    expect(find.text('¿Eliminar esta plantilla?'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('pdi_panel_confirm_del_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pdi_panel_confirm_del_7')));
    await tester.pumpAndSettle();

    expect(eliminada, isTrue);
    expect(find.text('Inventario semanal GTO'), findsNothing);
    expect(find.text('Plantillas · 1'), findsOneWidget);
  });

  testWidgets(
      'Ficha del chat muestra Marcar avance y ✏️ Editar lado a lado, edita actividad en línea conservando id/hecho/hora, auto-confirma textos pendientes y sincroniza ficha + caché + poll',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Map<String, String>? queryInicio;
    Map<String, dynamic>? payloadGuardado;
    var pollsDisparados = 0;

    final snapInicial = <String, dynamic>{
      'titulo': 'Planificación diaria',
      'plan_id': 501,
      'fecha': '2026-12-10',
      'fecha_humana': 'Jue 10 dic',
      'hora': '8:15 am',
      'colaborador_id': 10,
      'colaborador_nombre': 'Ana Gómez',
      'colaborador_cargo': 'Supervisora',
      'ubicacion': 'GHM OIL GTO',
      'acompanantes': [
        {'id': 11, 'nombre': 'Carlos Pérez'},
      ],
      'tareas': [
        {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': true, 'hora': '08:45'},
      ],
      'total_tareas': 1,
      'tareas_cumplidas': 1,
      'porcentaje': 100,
      'observacion': 'Apertura puntual',
    };

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/ajax/mensajes')) {
          return respuestaJson({
            'ok': true,
            'ediciones': 2,
            'hay_mas': false,
            'max_leido_id': 700,
            'mensajes': [
              {
                'id': 700,
                'usuario_id': 51,
                'autor_nombre': 'Ana Gómez',
                'es_mio': true,
                'tipo': 'accion',
                'contenido': jsonEncode(snapInicial),
                'fecha': '2026-12-10T08:15:00-04:00',
                'accion': {
                  'clave': 'planificacion_diaria',
                  'entidad_tipo': 'planificacion_diaria',
                  'entidad_id': 501,
                  'snapshot': snapInicial,
                },
              },
            ],
          });
        }
        if (p.endsWith('/planificacion-diaria/inicio')) {
          queryInicio = req.url.queryParameters;
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-11',
            'hoy_etiqueta': 'Vie 11 dic',
            'conv_id': 99,
            'usuario_id': 51,
            'puede_gestionar': true,
            'colaborador_vinculado': {
              'id': 10,
              'nombre_completo': 'Ana Gómez',
              'cargo': 'Supervisora',
              'location_id': 5,
              'ubicacion_nombre': 'GHM OIL GTO',
            },
            'registro_editar': {
              'id': 501,
              'fecha': '2026-12-10',
              'fecha_etiqueta': 'Jue 10 dic',
              'colaborador_id': 10,
              'colaborador_nombre': 'Ana Gómez',
              'colaborador_cargo': 'Supervisora',
              'location_id': 5,
              'ubicacion_nombre': 'GHM OIL GTO',
              'acompanantes': [
                {'id': 11, 'nombre': 'Carlos Pérez'},
              ],
              'tareas': [
                {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': true, 'hora': '08:45'},
              ],
              'observacion': 'Apertura puntual',
              'en_agenda': true,
              'puede_editar': true,
            },
            'ubicaciones': [
              {'id': 5, 'nombre': 'GHM OIL GTO'},
            ],
            'colaboradores': [
              {
                'id': 10,
                'nombre_completo': 'Ana Gómez',
                'iniciales': 'AG',
                'cargo': 'Supervisora',
                'location_id': 5,
                'ubicacion_nombre': 'GHM OIL GTO',
              },
              {
                'id': 11,
                'nombre_completo': 'Carlos Pérez',
                'iniciales': 'CP',
                'cargo': 'Vendedor',
                'location_id': 5,
                'ubicacion_nombre': 'GHM OIL GTO',
              },
            ],
          });
        }
        if (p.endsWith('/planificacion-diaria/guardar')) {
          payloadGuardado = jsonDecode(req.body) as Map<String, dynamic>;
          final tareasEnv = payloadGuardado!['tareas'] as List;
          return respuestaJson({
            'ok': true,
            'actualizado': true,
            'msg': 'Planificación diaria actualizada (1 de 2 cumplidas).',
            'registro': {
              'id': 501,
              'fecha': '2026-12-10',
              'fecha_etiqueta': 'Jue 10 dic',
              'hora_actualizado': '9:10 am',
              'colaborador_id': 10,
              'colaborador_nombre': 'Ana Gómez',
              'colaborador_cargo': 'Supervisora',
              'location_id': 5,
              'ubicacion_nombre': 'GHM OIL GTO',
              'acompanantes': [
                {'id': 11, 'nombre': 'Carlos Pérez'},
              ],
              'tareas': tareasEnv,
              'total_tareas': tareasEnv.length,
              'tareas_cumplidas': 1,
              'porcentaje': 50,
              'observacion': payloadGuardado!['observacion'],
              'en_agenda': true,
              'puede_editar': true,
            },
          });
        }
        if (p.endsWith('/ajax/poll')) {
          pollsDisparados++;
          return respuestaJson({
            'ok': true,
            'conversacion_id': 99,
            'ediciones': 3,
            'editados': const [],
            'mensajes': const [],
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    final local = AlmacenEnMemoria();
    final conv = Conversacion.fromJson({'id': 99, 'tipo': 'grupo', 'titulo': 'Planificación Diaria'});
    final convEst = ConversacionEstado(api, conv, miId: 51, miNombre: 'Ana Gómez', local: local);
    await convEst.cargar();
    addTearDown(convEst.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<ConversacionEstado>.value(
        value: convEst,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer<ConversacionEstado>(
              builder: (ctx, est, _) {
                final m = est.mensajes.first;
                return SingleChildScrollView(
                  child: TarjetaFicha(
                    ficha: m.accion!,
                    contexto: ContextoFicha(
                      api: api,
                      mensajeId: m.id,
                      conv: 99,
                      miId: 51,
                      local: local,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Dos botones lado a lado: Marcar avance y ✏️ Editar
    expect(find.byKey(const Key('pdi_ficha_btn_avance_501')), findsOneWidget);
    expect(find.byKey(const Key('pdi_ficha_btn_editar_501')), findsOneWidget);
    expect(find.text('1/1 · 100%'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pdi_ficha_btn_editar_501')));
    await tester.pumpAndSettle();

    expect(queryInicio?['conv'], '99');
    expect(queryInicio?['editar'], '501');
    expect(find.text('Editar planificación'), findsOneWidget);
    expect(find.text('Jue 10 dic'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsOneWidget);

    // Tocar ✎ para editar texto en línea (dejándolo sin pulsar Listo) y escribir otra actividad sin pulsar Añadir
    await tester.ensureVisible(find.byKey(const Key('pdi_btn_editar_tarea_0')));
    await tester.tap(find.byKey(const Key('pdi_btn_editar_tarea_0')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('pdi_inp_editar_tarea_0')), 'Limpieza profunda en tienda');
    await tester.enterText(find.byKey(const Key('pdi_inp_tarea')), 'Revisar extintores');

    // Al pulsar Guardar cambios auto-confirma ambos campos y envía registro_id + fecha
    await tester.tap(find.byKey(const Key('pdi_btn_guardar')));
    await tester.pumpAndSettle();

    expect(payloadGuardado, isNotNull);
    expect(payloadGuardado!['registro_id'], 501);
    expect(payloadGuardado!['fecha'], '2026-12-10');
    final tareasEnviadas = payloadGuardado!['tareas'] as List;
    expect(tareasEnviadas.length, 2);
    expect(tareasEnviadas[0], {
      'id': 't1',
      'texto': 'Limpieza profunda en tienda',
      'hecho': true,
      'hora': '08:45',
    });
    expect((tareasEnviadas[1] as Map)['texto'], 'Revisar extintores');

    // La ficha del grupo, la memoria de ConversacionEstado y el AlmacenLocal se actualizaron al instante + poll incremental
    expect(find.text('1/2 · 50%'), findsOneWidget);
    expect(find.text('Limpieza profunda en tienda'), findsOneWidget);
    expect(find.text('Revisar extintores'), findsOneWidget);
    expect(convEst.mensajes.first.accion!.snapshot['total_tareas'], 2);
    expect(pollsDisparados, greaterThanOrEqualTo(1));

    final guardadoCache = await local.leer('u51_conv_99');
    expect(guardadoCache, isNotNull);
    expect(guardadoCache, contains('Limpieza profunda en tienda'));
    expect(guardadoCache, contains('Revisar extintores'));
  });

  testWidgets('Hoja de detalle respeta puede_editar para mostrar u ocultar ✏️ Editar planificación', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var puedeEditarSrv = true;
    final api = Api(
      cliente: MockClient((req) async {
        if (req.url.path.endsWith('/planificacion-diaria/registro/501')) {
          return respuestaJson({
            'ok': true,
            'registro': {
              'id': 501,
              'fecha': '2026-12-11',
              'fecha_etiqueta': 'Vie 11 dic',
              'colaborador_id': 10,
              'colaborador_nombre': 'Ana Gómez',
              'ubicacion_nombre': 'GHM OIL GTO',
              'tareas': [
                {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': false, 'hora': null},
              ],
              'total_tareas': 1,
              'tareas_cumplidas': 0,
              'porcentaje': 0,
              'en_agenda': false,
              'puede_editar': puedeEditarSrv,
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    );

    late BuildContext hostCtx;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (ctx) {
          hostCtx = ctx;
          return const SizedBox.shrink();
        }),
      ),
    ));

    // Con puede_editar: true -> muestra botón ✏️ Editar planificación encima de + Llevar a Mi agenda
    abrirDetallePlanificacionDesdeFicha(hostCtx, api: api, planId: 501);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pdi_det_btn_editar')), findsOneWidget);
    expect(find.text('+ Llevar a Mi agenda'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('pdi_det_btn_editar'))).dy,
      lessThan(tester.getTopLeft(find.text('+ Llevar a Mi agenda')).dy),
    );
    Navigator.of(hostCtx).pop();
    await tester.pumpAndSettle();

    // Con puede_editar: false -> oculta el botón
    puedeEditarSrv = false;
    abrirDetallePlanificacionDesdeFicha(hostCtx, api: api, planId: 501);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pdi_det_btn_editar')), findsNothing);
  });

  testWidgets('Mi agenda preserva cliente_uuid plan_diaria_* y etiqueta Planificación al editar y dispara refresco de chat',
      (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final dirTmp = Directory.systemTemp.createTempSync('ghm_plan_ag_test_');
    AgendaOffline.reiniciarParaPruebas();
    AgendaOffline.carpetaDePrueba = Directory('${dirTmp.path}/agenda');
    AlarmasAgenda.desactivarEnPruebas = true;
    addTearDown(() {
      AgendaOffline.reiniciarParaPruebas();
      try {
        if (dirTmp.existsSync()) dirTmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    var refrescosChat = 0;
    AgendaOffline.alSincronizarPlanificacion = () => refrescosChat++;

    final hoy = AgendaOffline.hoyIso();
    Map<String, dynamic>? payloadAgendaGuardado;

    final api = Api(
      cliente: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/mi-panel/agenda/datos')) {
          return respuestaJson({
            'ok': true,
            'hoy': hoy,
            'anio': DateTime.now().year,
            'preferencias': {'tema': 'arena', 'vista_inicial': 'inicio', 'alerta_defecto_min': 15},
            'entradas': [
              {
                'id': 880,
                'cliente_uuid': 'plan_diaria_501',
                'tipo': 'tarea',
                'titulo': 'Planificación diaria · Ana Gómez',
                'descripcion': 'Turno mañana',
                'ubicacion': 'GHM OIL GTO',
                'fecha': hoy,
                'todo_el_dia': true,
                'color': 'salvia',
                'completada': false,
                'fijada': false,
                'repeticion': 'ninguna',
                'alertas': const [],
                'etiquetas': ['Planificación'],
                'subtareas': [
                  {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': false},
                ],
                'es_mia': true,
              },
            ],
            'companeros': const [],
            'conteo_dias_anio': {hoy: 1},
          });
        }
        if (p.endsWith('/mi-panel/agenda/guardar')) {
          payloadAgendaGuardado = jsonDecode(utf8.decode(req.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'entrada': {
              ...payloadAgendaGuardado!,
              'id': 880,
              'es_mia': true,
            },
          });
        }
        if (p.endsWith('/mi-panel/agenda/880/completar')) {
          return respuestaJson({
            'ok': true,
            'entrada': {
              'id': 880,
              'cliente_uuid': 'plan_diaria_501',
              'tipo': 'tarea',
              'titulo': 'Planificación diaria · Ana Gómez',
              'fecha': hoy,
              'color': 'salvia',
              'completada': true,
              'etiquetas': ['Planificación'],
              'subtareas': [
                {'id': 't1', 'texto': 'Limpieza en tienda', 'hecho': true},
              ],
              'es_mia': true,
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )..token = 'tok-51';

    final app = AppEstado(api: api, almacen: AlmacenFalso('tok-51'), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 51, 'nombre': 'Ana Gómez', 'usuario': 'ana', 'negocio': 1, 'admin': false},
        'permisos': {'crear_grupo': false, 'gestiona_asistencia': false},
        'herramientas_propias': const [],
        'conversaciones': const [],
      });

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: const MaterialApp(home: AgendaPantalla()),
      ),
    );
    for (var i = 0; i < 20 && find.text('Planificación diaria · Ana Gómez').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    // Se muestra la etiqueta visual de Planificación y al abrir detalle -> editar -> guardar conserva cliente_uuid y etiquetas
    expect(find.text('📋 Planificación'), findsOneWidget);
    await tester.ensureVisible(find.text('Planificación diaria · Ana Gómez'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Planificación diaria · Ana Gómez'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('agenda_det_editar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_det_editar')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const ValueKey('agenda_campo_titulo')), 'Planificación diaria · Ana Gómez (Editada)');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();

    expect(payloadAgendaGuardado, isNotNull);
    expect(payloadAgendaGuardado!['cliente_uuid'], 'plan_diaria_501');
    expect(payloadAgendaGuardado!['etiquetas'], ['Planificación']);
    expect(refrescosChat, greaterThanOrEqualTo(1));

    // Y al marcar subtarea/completada en Mi agenda también dispara el refresco de chat
    final antesCompletar = refrescosChat;
    await tester.runAsync(() async {
      await AgendaOffline.instancia.alternarCompletada(api, 51, 880, subtareaId: 't1');
    });
    expect(refrescosChat, greaterThan(antesCompletar));
  });
}
