import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/observaciones_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/observaciones.dart';
import 'package:chat_ghm/pantallas/observacion_nueva.dart';
import 'package:chat_ghm/pantallas/observaciones.dart';
import 'package:chat_ghm/pantallas/observaciones_jira.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> tareaJiraJson({
  required int id,
  String titulo = 'Mejorar reporte POS',
  String descripcion = 'Detalle completo de la solicitud',
  String tipo = 'Sugerencia',
  String categoria = '',
  String prioridad = 'alta',
  String flujoEstado = 'pendiente_aprobacion',
  bool esDirecta = false,
  int autor = 5,
  int? asignadoA,
  int durSeg = 0,
  List<String> fotos = const [],
  List<String> fotosRev = const [],
  String motivoRechazo = '',
}) =>
    {
      'id': id,
      'tipo_id': 4,
      'tipo': tipo,
      'categoria': categoria,
      'origen': 'Tienda Centro',
      'prioridad': prioridad,
      'titulo': titulo,
      'descripcion': descripcion,
      'autor': autor,
      'creada_en': '2026-11-26T09:00:00-04:00',
      'fotos': fotos,
      'fotos_revision': fotosRev,
      'comentarios': 0,
      'conversacion': false,
      'estado': flujoEstado == 'finalizado' ? 'resuelta' : 'pendiente',
      'resuelta': flujoEstado == 'finalizado' ? {'en': '2026-11-26T12:00:00-04:00', 'por': 8, 'nota': 'Aprobada'} : null,
      'flujo_estado': flujoEstado,
      'flujo_label': etiquetasFaseObs[flujoEstado] ?? flujoEstado,
      'es_directa': esDirecta,
      'asignado_a': asignadoA,
      'motivo_rechazo': motivoRechazo,
      'fases': {
        'creada_en': '2026-11-26T09:00:00-04:00',
        'to_do_en': flujoEstado != 'pendiente_aprobacion' && flujoEstado != 'rechazada' ? '2026-11-26T09:15:00-04:00' : null,
        'en_proceso_en': flujoEstado == 'en_proceso' || flujoEstado == 'en_revision' || flujoEstado == 'finalizado' ? '2026-11-26T09:30:00-04:00' : null,
        'en_proceso_desde_en': flujoEstado == 'en_proceso' ? '2026-11-26T10:30:00-04:00' : null,
        'en_revision_en': flujoEstado == 'en_revision' || flujoEstado == 'finalizado' ? '2026-11-26T11:00:00-04:00' : null,
        'finalizada_en': flujoEstado == 'finalizado' ? '2026-11-26T12:00:00-04:00' : null,
      },
      'duracion_proceso_seg': durSeg,
      'duracion_proceso_texto': formatearDuracionObs(durSeg),
      'historial': [
        {
          'id': 1,
          'user_id': autor,
          'fase_anterior': null,
          'fase_nueva': 'pendiente_aprobacion',
          'fase_nueva_label': 'Por aprobar',
          'nota': 'Sugerencia creada.',
          'en': '2026-11-26T09:00:00-04:00',
        },
      ],
    };

Map<String, dynamic> datosJiraJson({
  required String alcance,
  required bool puedeAprobar,
  bool puedeCrearDirecta = false,
  required bool puedeVerTablero,
  required List<Map<String, dynamic>> obs,
}) =>
    {
      'ok': true,
      'ahora': '2026-11-26T11:30:00-04:00',
      'alcance': alcance,
      'puede_resolver': puedeAprobar,
      'flujo_jira': true,
      'puede_aprobar': puedeAprobar,
      'puede_crear_directa': puedeCrearDirecta,
      'puede_ver_tablero': puedeVerTablero,
      'yo': 5,
      'limites': {'nota_min': 3, 'nota_max': 500},
      'totales': {'pendientes': obs.length, 'alta': 1, 'resueltas': 0, 'resueltas_30': 0},
      'conteos_flujo': {
        'pendiente_aprobacion': obs.where((x) => x['flujo_estado'] == 'pendiente_aprobacion').length,
        'por_hacer': obs.where((x) => x['flujo_estado'] == 'por_hacer').length,
        'en_proceso': obs.where((x) => x['flujo_estado'] == 'en_proceso').length,
        'en_revision': obs.where((x) => x['flujo_estado'] == 'en_revision').length,
        'finalizado': obs.where((x) => x['flujo_estado'] == 'finalizado').length,
        'rechazada': obs.where((x) => x['flujo_estado'] == 'rechazada').length,
      },
      'desarrolladores': [
        {'id': 10, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'foto': null, 'color': '#2563eb'},
      ],
      'personas': {
        '5': {'id': 5, 'nombre': 'María Tienda', 'iniciales': 'MT', 'foto': null, 'color': '#16a34a'},
        '8': {'id': 8, 'nombre': 'Henry Dirección', 'iniciales': 'HD', 'foto': null, 'color': '#0f766e'},
        '10': {'id': 10, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'foto': null, 'color': '#2563eb'},
      },
      'observaciones': obs,
    };

Map<String, dynamic> historialJiraJson(String periodo) => {
      'ok': true,
      'periodo': periodo,
      'fecha': '2026-11-26',
      'etiqueta': periodo == 'diario' ? 'Jue 26 Nov 2026' : (periodo == 'mensual' ? 'Noviembre 2026' : '23 nov – 29 nov 2026'),
      'inicio': '2026-11-23',
      'fin': '2026-11-29',
      'anterior': '2026-11-16',
      'siguiente': '2026-11-30',
      'kpis': {
        'total_actividad': 2,
        'creadas': 2,
        'directas': 1,
        'aprobadas': 2,
        'iniciadas': 2,
        'en_revision': 1,
        'finalizadas': 1,
        'rechazadas': 0,
        'duracion_proceso_total_texto': '1h 30m',
        'duracion_proceso_promedio_texto': '1h 30m',
      },
      'por_desarrollador': [
        {
          'user_id': 10,
          'persona': {'id': 10, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'foto': null, 'color': '#2563eb'},
          'por_hacer': 0,
          'en_proceso': 1,
          'en_revision': 0,
          'finalizadas': 1,
          'tiempo_proceso_texto': '1h 30m',
          'tiempo_promedio_texto': '1h 30m',
        },
      ],
      'personas': {
        '10': {'id': 10, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'foto': null, 'color': '#2563eb'},
      },
      'tareas': [
        tareaJiraJson(id: 99, titulo: 'Reporte mensual ventas', flujoEstado: 'finalizado', asignadoA: 10, durSeg: 5400),
      ],
    };

void pantallaMovil(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  group('Modelos Jira y progreso', () {
    test('progresoFaseObs calcula 5 pasos para sugerencia, 4 para directa y sin To Do', () {
      expect(etiquetasFaseObs['por_hacer'], 'Hacer');
      expect(progresoFaseObs('pendiente_aprobacion'), (paso: 1, rechazada: false, etiquetas: pasosSugerenciaObs));
      expect(progresoFaseObs('por_hacer'), (paso: 2, rechazada: false, etiquetas: pasosSugerenciaObs));
      expect(progresoFaseObs('en_revision', esDirecta: true), (paso: 3, rechazada: false, etiquetas: pasosDirectaObs));
      expect(progresoFaseObs('finalizado'), (paso: 5, rechazada: false, etiquetas: pasosSugerenciaObs));
      expect(progresoFaseObs('rechazada').rechazada, isTrue);
    });

    test('cronómetro en vivo suma los segundos activos cuando está en_proceso', () {
      final o = Observacion.fromJson(tareaJiraJson(id: 1, flujoEstado: 'en_proceso', durSeg: 600));
      final ahora = DateTime.parse('2026-11-26T11:00:00-04:00'); // +30 min desde 10:30
      expect(o.duracionEnVivoSeg(ahora), 2400);
      expect(formatearDuracionObs(2400), '40m');
    });
  });

  group('Visibilidad por perfil y flujo en pantalla', () {
    testWidgets('Desarrollador (sin permiso aprobar) ve Tablero pero NO ve Aprobación ni botón Directa', (tester) async {
      pantallaMovil(tester);
      final llamadas = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add(r);
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'puede_sugerir_general': true, 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Hecho'});
          return respuestaJson(datosJiraJson(
            alcance: 'desarrollo',
            puedeAprobar: false,
            puedeVerTablero: true,
            obs: [
              tareaJiraJson(id: 11, titulo: 'Arreglar impresión térmica', flujoEstado: 'por_hacer', asignadoA: 10),
              tareaJiraJson(id: 12, titulo: 'Ajustar tasa BCV', flujoEstado: 'en_proceso', asignadoA: 10, durSeg: 1800),
            ],
          ));
        }),
      );
      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-11-26T11:30:00-04:00'));
      addTearDown(e.dispose);

      // Crear archivo PNG 1x1 válido para adjuntar evidencia en revisión
      final tmpDir = Directory.systemTemp.createTempSync('obs_jira_rev_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final imgFile = File('${tmpDir.path}/captura.png')
        ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));

      await tester.pumpWidget(MaterialApp(
        home: ObservacionesPantalla(
          api: api,
          estado: e,
          tomarFotos: (_, __) async => [imgFile.path],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('jr_tab_aprobacion')), findsNothing);
      expect(find.byKey(const ValueKey('jr_btn_directa')), findsNothing);
      expect(find.byKey(const ValueKey('jr_btn_nueva')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_tab_tablero')), findsOneWidget);
      expect(find.text('Hacer (1)'), findsOneWidget);
      expect(find.textContaining('To Do'), findsNothing);

      // Iniciar tarea #11 directo desde Kanban
      await tester.tap(find.byKey(const ValueKey('jr_acc_iniciar_11')));
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/11/iniciar')), isTrue);

      // Cambiar a columna En proceso y enviar tarea #12 a revisión con foto de evidencia
      await tester.ensureVisible(find.byKey(const ValueKey('jr_col_en_proceso')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_col_en_proceso')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_acc_revision_12')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('jr_subform_revision')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('jr_subform_nota')), 'Probado con capturas');
      await tester.tap(find.byKey(const ValueKey('jr_rev_galeria')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1/4'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_subform_ok')));
      for (var i = 0; i < 100 && !llamadas.any((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/12/revision')); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      final reqRev = llamadas.singleWhere((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/12/revision'));
      final cuerpoRev = utf8.decode(reqRev.bodyBytes, allowMalformed: true);
      expect(cuerpoRev, contains('Probado con capturas'));
      expect(cuerpoRev, contains('name="fotos[]"'));
      expect(cuerpoRev, contains('filename="evidencia-1.png"'));
    });

    testWidgets('Dirección ve Aprobación, botón Directa, aprueba sugerencia y consulta Historial Diario/Mensual', (tester) async {
      pantallaMovil(tester);
      final llamadas = <http.Request>[];
      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add(r);
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'puede_sugerir_general': true, 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          if (r.url.path.endsWith('/mi-panel/observaciones/historial')) {
            return respuestaJson(historialJiraJson(r.url.queryParameters['periodo'] ?? 'semanal'));
          }
          if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Sugerencia aprobada.'});
          return respuestaJson(datosJiraJson(
            alcance: 'todas',
            puedeAprobar: true,
            puedeVerTablero: true,
            obs: [
              tareaJiraJson(id: 21, titulo: 'Sonido al verificar pago móvil', flujoEstado: 'pendiente_aprobacion'),
            ],
          ));
        }),
      );
      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-11-26T11:30:00-04:00'));
      addTearDown(e.dispose);

      final exportados = <({Uri url, String nombre, bool excel})>[];
      await tester.pumpWidget(MaterialApp(
        home: ObservacionesPantalla(
          api: api,
          estado: e,
          exportarArchivo: (url, nombre, {required excel}) async {
            exportados.add((url: url, nombre: nombre, excel: excel));
            return null;
          },
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('jr_tab_aprobacion')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_btn_directa')), findsNothing);
      expect(find.byKey(const ValueKey('jr_btn_nueva')), findsOneWidget);
      expect(find.text('Sonido al verificar pago móvil'), findsOneWidget);

      // Aprobar sugerencia #21
      await tester.tap(find.byKey(const ValueKey('jr_acc_aprobar_21')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/21/aprobar')), isTrue);

      // Ir a Historial y cambiar de Semanal a Mensual
      await tester.ensureVisible(find.byKey(const ValueKey('jr_tab_historial')));
      await tester.tap(find.byKey(const ValueKey('jr_tab_historial')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reporte mensual ventas'), findsOneWidget);
      expect(find.text('Carlos Dev'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('jr_h_mensual')));
      await tester.pumpAndSettle();
      expect(find.text('Noviembre 2026'), findsOneWidget);

      // Botón PDF en rojo típico (#DC2626) y botón Excel en verde (#15803D)
      final btnPdf = tester.widget<FilledButton>(find.byKey(const ValueKey('jr_h_pdf')));
      expect(btnPdf.style?.backgroundColor?.resolve(const <WidgetState>{}), const Color(0xFFDC2626));
      final btnExcel = tester.widget<FilledButton>(find.byKey(const ValueKey('jr_h_excel')));
      expect(btnExcel.style?.backgroundColor?.resolve(const <WidgetState>{}), const Color(0xFF15803D));

      await tester.tap(find.byKey(const ValueKey('jr_h_excel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_h_pdf')));
      await tester.pumpAndSettle();

      expect(exportados, hasLength(2));
      expect(exportados[0].excel, isTrue);
      expect(exportados[0].url.path, endsWith('/mi-panel/observaciones/historial/excel'));
      expect(exportados[0].url.queryParameters['periodo'], 'mensual');
      expect(exportados[0].nombre, endsWith('.xlsx'));
      expect(exportados[1].excel, isFalse);
      expect(exportados[1].url.path, endsWith('/mi-panel/observaciones/historial/pdf'));
      expect(exportados[1].url.queryParameters['periodo'], 'mensual');
      expect(exportados[1].nombre, endsWith('.pdf'));
    });

    testWidgets('Usuario normal solo ve Mis sugerencias e Historial', (tester) async {
      pantallaMovil(tester);
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'puede_sugerir_general': true, 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          return respuestaJson(datosJiraJson(
            alcance: 'propias',
            puedeAprobar: false,
            puedeVerTablero: false,
            obs: [tareaJiraJson(id: 31, titulo: 'Mi sugerencia de tienda', flujoEstado: 'en_proceso', asignadoA: 10)],
          ));
        }),
      );
      final e = ObservacionesEstado(api);
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('jr_tab_aprobacion')), findsNothing);
      expect(find.byKey(const ValueKey('jr_tab_tablero')), findsNothing);
      expect(find.byKey(const ValueKey('jr_tab_usuarios')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_tab_historial')), findsOneWidget);
      expect(find.text('Mi sugerencia de tienda'), findsOneWidget);
    });
  });

  group('Ficha de observación en el chat con circulitos', () {
    Widget pintarFicha(Map<String, dynamic> snap) {
      final api = Api(cliente: MockClient((_) async => respuestaJson({'ok': true})));
      final ficha = FichaAccion(
        clave: 'observacion',
        entidadTipo: 'observacion',
        entidadId: snap['id'] as int? ?? 1,
        snapshot: snap,
      );
      return MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: api)),
          ),
        ),
      );
    }

    testWidgets('pinta circulitos para En proceso, Finalizado, Rechazada y Directa (4 pasos) sin botón de seguimiento', (tester) async {
      await tester.pumpWidget(pintarFicha({
        'id': 50,
        'prioridad': 'alta',
        'prioridad_label': 'Alta',
        'tipo': 'Sugerencia',
        'titulo': 'Optimizar POS',
        'descripcion': 'Reducir latencia al escanear.',
        'autor': 'María Tienda',
        'fecha': '2026-11-26 09:00',
        'flujo_estado': 'en_proceso',
        'es_directa': false,
        'asignado_a_nombre': 'Carlos Dev',
        'duracion_proceso_texto': '45m',
      }));
      expect(find.byKey(const ValueKey('obs_ficha_pasos')), findsOneWidget);
      expect(find.text('Paso 3 de 5 · En proceso'), findsOneWidget);
      expect(find.text('👤 Carlos Dev'), findsOneWidget);
      expect(find.text('⏱ 45m'), findsOneWidget);
      expect(find.textContaining('Ver seguimiento'), findsNothing);

      // Finalizado
      await tester.pumpWidget(pintarFicha({
        'id': 51,
        'prioridad': 'media',
        'prioridad_label': 'Media',
        'tipo': 'Sugerencia',
        'descripcion': 'Columna vendedor',
        'autor': 'María',
        'fecha': '2026-11-26 09:00',
        'flujo_estado': 'finalizado',
        'resolucion': 'Desplegado en producción.',
      }));
      expect(find.text('✓ Finalizado'), findsOneWidget);
      expect(find.text('Resolución: Desplegado en producción.'), findsOneWidget);

      // Rechazada
      await tester.pumpWidget(pintarFicha({
        'id': 52,
        'prioridad': 'baja',
        'prioridad_label': 'Baja',
        'tipo': 'Sugerencia',
        'descripcion': 'Borrar facturas sin permiso',
        'autor': 'María',
        'fecha': '2026-11-26 09:00',
        'flujo_estado': 'rechazada',
        'motivo_rechazo': 'Requiere auditoría.',
      }));
      expect(find.text('⛔ Rechazada por Dirección'), findsOneWidget);
      expect(find.text('Motivo: Requiere auditoría.'), findsOneWidget);

      // Directa (4 pasos)
      await tester.pumpWidget(pintarFicha({
        'id': 53,
        'prioridad': 'alta',
        'prioridad_label': 'Alta',
        'tipo': 'Tarea directa',
        'descripcion': 'Ajustar redondeo',
        'autor': 'Henry',
        'fecha': '2026-11-26 09:00',
        'flujo_estado': 'en_revision',
        'es_directa': true,
      }));
      expect(find.text('Paso 3 de 4 · En revisión'), findsOneWidget);
      expect(find.text('📌 Directa'), findsOneWidget);
    });

    testWidgets('selector de desarrollador en hoja de detalle nunca se aplasta verticalmente con nombres largos', (tester) async {
      // Pantalla estrecha de teléfono (360dp de ancho)
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      final datos = datosJiraJson(
        alcance: 'desarrollo',
        puedeAprobar: false,
        puedeVerTablero: true,
        obs: [
          tareaJiraJson(
            id: 77,
            titulo: 'Grupo para colaboradores',
            descripcion: 'Grupo para todos los colaboradores notificar su llegada tarde.',
            flujoEstado: 'por_hacer',
            asignadoA: null,
          ),
        ],
      );
      datos['desarrolladores'] = [
        {'id': 10, 'nombre': 'Alejandro Maximiliano Rodríguez Hernández del Valle', 'iniciales': 'AR', 'foto': null, 'color': '#2563eb'},
        {'id': 11, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'foto': null, 'color': '#16a34a'},
      ];

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'puede_sugerir_general': true, 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Asignado', 'datos': datos});
          return respuestaJson(datos);
        }),
      );
      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-11-26T11:30:00-04:00'));
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // Abrir hoja de detalle de la tarea #77
      await tester.tap(find.textContaining('Grupo para todos los colaboradores').first);
      await tester.pumpAndSettle();

      final lblFinder = find.text('Responsable asignado');
      final dropFinder = find.byKey(const ValueKey('jr_reasig_sel'));
      expect(lblFinder, findsOneWidget);
      expect(dropFinder, findsOneWidget);

      final lblRect = tester.getRect(lblFinder);
      final dropRect = tester.getRect(dropFinder);
      // La etiqueta debe verse en una sola línea horizontal (nunca apilada verticalmente)
      expect(lblRect.height, lessThan(26), reason: 'La etiqueta no debe partirse en líneas verticales');
      expect(lblRect.width, greaterThan(120), reason: 'La etiqueta debe ocupar ancho horizontal legible');
      // El selector debe quedar debajo de la etiqueta y ocupar ancho completo limpio
      expect(dropRect.top, greaterThanOrEqualTo(lblRect.bottom));
      expect(dropRect.width, greaterThan(220));
    });

    testWidgets('botón único por permiso directa, sin título separado, sin origen y fotos en tarjeta', (tester) async {
      pantallaMovil(tester);
      final llamadas = <http.Request>[];
      final datos = datosJiraJson(
        alcance: 'todas',
        puedeAprobar: false,
        puedeCrearDirecta: true,
        puedeVerTablero: true,
        obs: [
          tareaJiraJson(
            id: 88,
            titulo: '',
            descripcion: 'Bombillo dañado en pasillo principal',
            flujoEstado: 'por_hacer',
            fotos: ['uploads/observaciones/demo.jpg'],
          ),
        ],
      );
      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add(r);
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({
              'ok': true,
              'tipos': const [],
              'categorias': [
                {'id': 1, 'nombre': 'Sistemas'},
                {'id': 2, 'nombre': 'Mantenimiento tienda'},
              ],
              'puede_sugerir_general': true,
              'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
              'max_fotos': 4,
            });
          }
          if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Creada directa', 'datos': datos});
          return respuestaJson(datos);
        }),
      );
      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-11-26T11:30:00-04:00'));
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // 1) La tarjeta de resumen muestra la tira de miniaturas cuando trae fotos
      expect(find.byKey(const ValueKey('jr_card_fotos_88')), findsOneWidget);

      // 2) Un único botón «Nueva observación» que por permiso `puede_crear_directa` abre en modo directo sin campo título
      await tester.tap(find.byKey(const ValueKey('jr_btn_nueva')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_titulo')), findsNothing);
      expect(find.byKey(const ValueKey('obs_desc')), findsOneWidget);
      expect(find.text('Crear observación → Hacer'), findsOneWidget);

      // 3) Nunca aparece selector de Origen aunque se cambie de categoría
      expect(find.byKey(const ValueKey('obs_ori_sel')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('obs_cat_sel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mantenimiento tienda').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_ori_sel')), findsNothing);

      // Observación obligatoria: enviar vacío muestra error
      await tester.tap(find.text('Crear observación → Hacer'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe la observación antes de enviarla.'), findsOneWidget);

      // Con observación -> envía directo a /mi-panel/observaciones/directa sin pedir origen
      await tester.enterText(find.byKey(const ValueKey('obs_desc')), 'Revisar aire acondicionado');
      await tester.tap(find.text('Crear observación → Hacer'));
      for (var i = 0; i < 50 && !llamadas.any((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/directa')); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.method == 'POST' && r.url.path.endsWith('/mi-panel/observaciones/directa')), isTrue);
    });

    testWidgets('Desarrollador puede pasar a Discutir, Pausar por Almuerzo (congelando reloj) y Reanudar', (tester) async {
      pantallaMovil(tester);
      final llamadas = <http.Request>[];
      var faseActual = 'por_hacer';
      var enPausa = false;
      var motivoPausa = '';

      Map<String, dynamic> tareaDinamica() => {
            ...tareaJiraJson(id: 31, titulo: 'Validar descuento en caja', flujoEstado: faseActual),
            'en_pausa': enPausa,
            'motivo_pausa': motivoPausa,
            'duracion_proceso_seg': 600,
            'fases': {
              'creada_en': '2026-12-01T08:00:00-04:00',
              'to_do_en': '2026-12-01T08:05:00-04:00',
              'en_proceso_desde_en': (!enPausa && faseActual == 'en_proceso') ? '2026-12-01T09:00:00-04:00' : null,
            },
          };

      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add(r);
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          if (r.url.path.endsWith('/discutir')) {
            faseActual = 'en_discusion';
            return respuestaJson({'ok': true, 'msg': 'Tarea movida a Discutir.', 'datos': datosJiraJson(alcance: 'desarrollo', puedeAprobar: false, puedeVerTablero: true, obs: [tareaDinamica()])});
          }
          if (r.url.path.endsWith('/iniciar')) {
            faseActual = 'en_proceso';
            enPausa = false;
            return respuestaJson({'ok': true, 'msg': 'En proceso.', 'datos': datosJiraJson(alcance: 'desarrollo', puedeAprobar: false, puedeVerTablero: true, obs: [tareaDinamica()])});
          }
          if (r.url.path.endsWith('/pausar')) {
            enPausa = true;
            motivoPausa = 'Almuerzo';
            return respuestaJson({'ok': true, 'msg': 'Proceso pausado.', 'datos': datosJiraJson(alcance: 'desarrollo', puedeAprobar: false, puedeVerTablero: true, obs: [tareaDinamica()])});
          }
          if (r.url.path.endsWith('/reanudar')) {
            enPausa = false;
            motivoPausa = '';
            return respuestaJson({'ok': true, 'msg': 'Proceso reanudado.', 'datos': datosJiraJson(alcance: 'desarrollo', puedeAprobar: false, puedeVerTablero: true, obs: [tareaDinamica()])});
          }
          return respuestaJson(datosJiraJson(alcance: 'desarrollo', puedeAprobar: false, puedeVerTablero: true, obs: [tareaDinamica()]));
        }),
      );

      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-12-01T09:15:00-04:00'));
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // 1) Pasar a Discutir desde Hacer
      await tester.tap(find.byKey(const ValueKey('jr_acc_discutir_31')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('jr_subform_nota')), 'Falta confirmar regla de caja');
      await tester.ensureVisible(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.url.path.endsWith('/mi-panel/observaciones/31/discutir')), isTrue);
      expect(e.porId(31)?.flujoEstado, 'en_discusion');

      // 2) Retomar en proceso y pausar por Almuerzo
      await tester.ensureVisible(find.byKey(const ValueKey('jr_col_en_discusion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_col_en_discusion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_acc_iniciar_31')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('jr_col_en_proceso')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_col_en_proceso')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('jr_acc_pausar_31')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Almuerzo'));
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.url.path.endsWith('/mi-panel/observaciones/31/pausar')), isTrue);
      final enPausaObs = e.porId(31)!;
      expect(enPausaObs.enPausa, isTrue);
      expect(enPausaObs.duracionEnVivoSeg(DateTime.parse('2026-12-01T10:30:00-04:00')), 600);

      // 3) Reanudar directo con 1 toque
      await tester.tap(find.byKey(const ValueKey('jr_acc_reanudar_31')));
      await tester.pumpAndSettle();
      expect(llamadas.any((r) => r.url.path.endsWith('/mi-panel/observaciones/31/reanudar')), isTrue);
      expect(e.porId(31)?.enPausa, isFalse);
    });

    testWidgets('Seccionamiento: barra de secciones filtra tarjetas, historial y permite crear en sección elegida', (tester) async {
      pantallaMovil(tester);
      final llamadas = <http.Request>[];
      final seccionesJson = [
        {
          'id': 1,
          'nombre': 'Desarrollo de Software',
          'color': '#2563eb',
          'requiere_aprobacion': true,
          'es_predeterminada': true,
          'puede_aprobar': true,
          'puede_crear_directa': true,
          'puede_asignar_al_crear': true,
          'puede_trabajar': true,
          'responsables': [
            {'id': 2, 'nombre': 'Carlos Dev', 'iniciales': 'CD', 'color': '#4338ca'},
          ],
        },
        {
          'id': 2,
          'nombre': 'Albañilería',
          'color': '#d97706',
          'requiere_aprobacion': false,
          'es_predeterminada': false,
          'puede_aprobar': true,
          'puede_crear_directa': true,
          'puede_asignar_al_crear': true,
          'puede_trabajar': true,
          'responsables': [
            {'id': 9, 'nombre': 'Pedro Obra', 'iniciales': 'PO', 'color': '#d97706'},
          ],
        },
      ];
      final datos = {
        ...datosJiraJson(
          alcance: 'todas',
          puedeAprobar: true,
          puedeVerTablero: true,
          obs: [
            {...tareaJiraJson(id: 50, titulo: 'Corregir factura POS', flujoEstado: 'por_hacer'), 'seccion_id': 1, 'seccion': 'Desarrollo de Software', 'seccion_color': '#2563eb'},
            {...tareaJiraJson(id: 51, titulo: 'Reparar techo depósito', flujoEstado: 'por_hacer'), 'seccion_id': 2, 'seccion': 'Albañilería', 'seccion_color': '#d97706'},
          ],
        ),
        'secciones_listo': true,
        've_todas_secciones': true,
        'secciones': seccionesJson,
        'secciones_crear': seccionesJson,
      };

      final api = Api(
        cliente: MockClient((r) async {
          llamadas.add(r);
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          if (r.url.path.endsWith('/mi-panel/observaciones/historial')) {
            return respuestaJson({
              'ok': true,
              'periodo': 'semanal',
              'fecha': '2026-12-02',
              'etiqueta': 'Semana actual',
              'inicio': '2026-11-30',
              'fin': '2026-12-06',
              'anterior': '2026-11-23',
              'siguiente': '2026-12-07',
              'kpis': {'total_actividad': 1, 'creadas': 1},
              'por_responsable': const [],
              'personas': const {},
              'tareas': const [],
            });
          }
          return respuestaJson(datos);
        }),
      );

      final e = ObservacionesEstado(api);
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // En «Todas» aparecen ambas tarjetas y las píldoras de sección
      expect(find.byKey(const ValueKey('jr_sec_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_sec_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_sec_2')), findsOneWidget);
      expect(find.text('Corregir factura POS'), findsOneWidget);
      expect(find.text('Reparar techo depósito'), findsOneWidget);

      // Al tocar Albañilería solo queda la tarea de Albañilería
      await tester.ensureVisible(find.byKey(const ValueKey('jr_sec_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_sec_2')));
      await tester.pumpAndSettle();
      expect(find.text('Reparar techo depósito'), findsOneWidget);
      expect(find.text('Corregir factura POS'), findsNothing);

      // Al cambiar a Historial, la petición incluye seccion_id=2
      await tester.ensureVisible(find.byKey(const ValueKey('jr_tab_historial')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('jr_tab_historial')));
      await tester.pumpAndSettle();
      expect(
        llamadas.any((r) => r.url.path.endsWith('/mi-panel/observaciones/historial') && r.url.queryParameters['seccion_id'] == '2'),
        isTrue,
      );
    });

    testWidgets('Crear desde el chat carga secciones_crear del servidor y envía seccion_id + desde_chat', (tester) async {
      pantallaMovil(tester);
      String? cuerpoEnviado;
      String? rutaEnviada;
      final api = Api(
        cliente: MockClient.streaming((req, bodyStream) async {
          final bytes = await bodyStream.toBytes();
          final bodyText = utf8.decode(bytes, allowMalformed: true);
          if (req.url.path.endsWith('/observaciones/escribir')) {
            final res = jsonEncode({
              'success': true,
              'tipos': [
                {'id': 7, 'nombre': 'General', 'descripcion': '', 'origenes': const [], 'categorias': const []},
              ],
              'secciones_crear': [
                {
                  'id': 1,
                  'nombre': 'Desarrollo de Software',
                  'color': '#2563eb',
                  'requiere_aprobacion': true,
                  'puede_crear_directa': true,
                  'puede_asignar_al_crear': true,
                },
                {
                  'id': 3,
                  'nombre': 'Mantenimiento',
                  'color': '#7c3aed',
                  'requiere_aprobacion': false,
                  'puede_crear_directa': true,
                  'puede_asignar_al_crear': true,
                },
              ],
              'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
              'max_fotos': 4,
              'ubicaciones': const [],
            });
            return http.StreamedResponse(Stream.value(utf8.encode(res)), 200, headers: {'content-type': 'application/json'});
          }
          rutaEnviada = req.url.path;
          cuerpoEnviado = bodyText;
          final ok = jsonEncode({'success': true, 'id': 99, 'ficha_en': 'Grupo Mantenimiento'});
          return http.StreamedResponse(Stream.value(utf8.encode(ok)), 200, headers: {'content-type': 'application/json'});
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ObservacionNuevaPantalla(api: api, conv: 42, desdeChat: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('obs_sec_sel')), findsOneWidget);

      // Elegir sección Mantenimiento (sin aprobación previa)
      await tester.ensureVisible(find.byKey(const ValueKey('obs_sec_sel')));
      await tester.tap(find.byKey(const ValueKey('obs_sec_sel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mantenimiento (directo)').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Directo a Hacer: el departamento Mantenimiento no requiere aprobación previa.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('obs_desc')), 'Cambiar bombillo almacén');
      await tester.tap(find.text('Crear observación → Hacer'));
      await tester.pumpAndSettle();

      expect(rutaEnviada, endsWith('/observaciones/crear'));
      expect(cuerpoEnviado, contains('name="seccion_id"'));
      expect(cuerpoEnviado, contains('3'));
      expect(cuerpoEnviado, contains('name="desde_chat"'));
      expect(cuerpoEnviado, contains('name="conversacion_id"'));
      expect(cuerpoEnviado, contains('42'));
    });

    testWidgets('Crear desde el chat con permiso directa entra directo a Hacer aunque la sección requiera aprobación', (tester) async {
      pantallaMovil(tester);
      String? cuerpoEnviado;
      String? rutaEnviada;
      final api = Api(
        cliente: MockClient.streaming((req, bodyStream) async {
          final bytes = await bodyStream.toBytes();
          final bodyText = utf8.decode(bytes, allowMalformed: true);
          if (req.url.path.endsWith('/observaciones/escribir')) {
            final res = jsonEncode({
              'success': true,
              'tipos': [
                {'id': 7, 'nombre': 'General', 'descripcion': '', 'origenes': const [], 'categorias': const []},
              ],
              'secciones_crear': [
                {
                  'id': 2,
                  'nombre': 'Desarrollo de Software',
                  'color': '#2563eb',
                  'requiere_aprobacion': true,
                  'puede_crear_directa': true,
                  'puede_asignar_al_crear': true,
                },
              ],
              'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
              'max_fotos': 4,
              'ubicaciones': const [],
            });
            return http.StreamedResponse(Stream.value(utf8.encode(res)), 200, headers: {'content-type': 'application/json'});
          }
          rutaEnviada = req.url.path;
          cuerpoEnviado = bodyText;
          final ok = jsonEncode({'success': true, 'id': 120, 'ficha_en': 'Grupo Sistema', 'es_directa': true});
          return http.StreamedResponse(Stream.value(utf8.encode(ok)), 200, headers: {'content-type': 'application/json'});
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ObservacionNuevaPantalla(api: api, conv: 42, desdeChat: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Directo al tablero: por tus permisos, esta observación pasa de inmediato a Hacer sin aprobación previa.'),
        findsOneWidget,
      );

      await tester.enterText(find.byKey(const ValueKey('obs_desc')), 'Directa de Henry desde chat');
      await tester.tap(find.text('Crear observación → Hacer'));
      await tester.pumpAndSettle();

      expect(rutaEnviada, endsWith('/observaciones/crear'));
      expect(cuerpoEnviado, contains('name="desde_chat"'));
      expect(cuerpoEnviado, contains('name="conversacion_id"'));
      expect(cuerpoEnviado, contains('42'));
    });

    testWidgets('Devolver desde Finalizado permite elegir fase destino y la envía al servidor', (tester) async {
      pantallaMovil(tester);
      final devueltas = <Map<String, String>>[];
      final datos = datosJiraJson(
        alcance: 'todas',
        puedeAprobar: true,
        puedeVerTablero: true,
        obs: [
          tareaJiraJson(id: 88, titulo: 'Ajustar reporte fiscal', flujoEstado: 'finalizado', asignadoA: 2),
        ],
      );

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/mi-panel/observaciones/88/devolver')) {
            devueltas.add(Uri.splitQueryString(r.body));
            return respuestaJson({'ok': true, 'msg': 'Devuelta a Hacer.', 'datos': datos});
          }
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'prioridades': const {}, 'max_fotos': 4, 'ubicaciones': const []});
          }
          return respuestaJson(datos);
        }),
      );

      final e = ObservacionesEstado(api);
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // Ir a la columna Finalizado en el tablero
      await tester.ensureVisible(find.byKey(const ValueKey('jr_tab_tablero')));
      await tester.tap(find.byKey(const ValueKey('jr_tab_tablero')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('jr_col_finalizado')));
      await tester.tap(find.byKey(const ValueKey('jr_col_finalizado')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('jr_acc_devolver_88')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('jr_acc_devolver_88')));
      await tester.pumpAndSettle();

      // Elegir destino «Hacer» (por_hacer)
      expect(find.byKey(const ValueKey('jr_devolver_destino')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('jr_devolver_destino')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hacer').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('jr_subform_nota')), 'Faltó incluir total en bolívares');
      await tester.tap(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();

      expect(devueltas, hasLength(1));
      expect(devueltas.first['destino'], 'por_hacer');
      expect(devueltas.first['nota'], 'Faltó incluir total en bolívares');
    });

    testWidgets('La tarjeta y el detalle del tablero Jira muestran el tipo y la categoría', (tester) async {
      pantallaMovil(tester);
      final datos = datosJiraJson(
        alcance: 'todas',
        puedeAprobar: true,
        puedeVerTablero: true,
        obs: [
          tareaJiraJson(
            id: 303,
            tipo: 'OBSERVACIONES AUTOMATIZACIONES',
            categoria: 'error del sistema',
            titulo: 'No está funcionando el tipo ni la categoría',
            flujoEstado: 'por_hacer',
          ),
        ],
      );

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'prioridades': const {}, 'max_fotos': 4});
          }
          return respuestaJson(datos);
        }),
      );

      final e = ObservacionesEstado(api);
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('jr_tab_tablero')));
      await tester.tap(find.byKey(const ValueKey('jr_tab_tablero')));
      await tester.pumpAndSettle();

      expect(find.textContaining('#303 · OBSERVACIONES AUTOMATIZACIONES · error del sistema'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('jr_card_303')));
      await tester.pumpAndSettle();

      expect(find.text('📁 OBSERVACIONES AUTOMATIZACIONES'), findsOneWidget);
      expect(find.text('🏷 error del sistema'), findsOneWidget);
    });

    testWidgets('Flujo unificado exige Tipo obligatorio ligado al Departamento seleccionado', (tester) async {
      pantallaMovil(tester);
      String? cuerpoEnviado;
      String? rutaEnviada;
      int envios = 0;

      final api = Api(
        cliente: MockClient.streaming((req, bodyStream) async {
          final bytes = await bodyStream.toBytes();
          final bodyText = utf8.decode(bytes, allowMalformed: true);
          if (req.url.path.endsWith('/observaciones/escribir')) {
            final res = jsonEncode({
              'success': true,
              'tipo_obligatorio': true,
              'puede_sugerir_general': true,
              'tipos': const [],
              'secciones_crear': [
                {
                  'id': 1,
                  'nombre': 'Desarrollo de Software',
                  'color': '#2563eb',
                  'requiere_aprobacion': true,
                  'puede_crear_directa': false,
                  'puede_asignar_al_crear': false,
                  'tipos': [
                    {'id': 11, 'nombre': 'Error de sistema', 'descripcion': 'Falla en sistema'},
                    {'id': 12, 'nombre': 'Idea de desarrollo', 'descripcion': 'Nueva función'},
                  ],
                },
                {
                  'id': 2,
                  'nombre': 'Mantenimiento',
                  'color': '#d97706',
                  'requiere_aprobacion': false,
                  'puede_crear_directa': true,
                  'puede_asignar_al_crear': false,
                  'tipos': [
                    {'id': 21, 'nombre': 'Iluminación', 'descripcion': 'Luminarias y tomas'},
                  ],
                },
              ],
              'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
              'max_fotos': 4,
              'ubicaciones': const [],
            });
            return http.StreamedResponse(Stream.value(utf8.encode(res)), 200, headers: {'content-type': 'application/json'});
          }
          envios++;
          rutaEnviada = req.url.path;
          cuerpoEnviado = bodyText;
          final ok = jsonEncode({'success': true, 'id': 501, 'es_directa': true, 'msg': 'Creada.'});
          return http.StreamedResponse(Stream.value(utf8.encode(ok)), 200, headers: {'content-type': 'application/json'});
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ObservacionNuevaPantalla(api: api, conv: 0, desdeChat: false),
        ),
      );
      await tester.pumpAndSettle();

      // Aparece selector de Departamento y selector de Tipo * con opciones de Desarrollo
      expect(find.byKey(const ValueKey('obs_sec_sel')), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_cat_sel')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('obs_desc')), 'Bombillo dañado en oficina');

      // Intentar enviar sin elegir tipo -> bloquea y no llama al servidor
      await tester.tap(find.text('Enviar solicitud'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Selecciona el tipo de observación: es obligatorio.'), findsOneWidget);
      expect(envios, 0);

      // Cambiar departamento a Mantenimiento -> muestra Iluminación y limpia error tras elegir
      await tester.tap(find.byKey(const ValueKey('obs_sec_sel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mantenimiento (directo)').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('obs_cat_sel')));
      await tester.pumpAndSettle();
      expect(find.text('Iluminación'), findsWidgets);
      await tester.tap(find.text('Iluminación').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crear observación → Hacer'));
      await tester.pumpAndSettle();

      expect(envios, 1);
      expect(rutaEnviada, endsWith('/mi-panel/observaciones/sugerencia'));
      expect(cuerpoEnviado, contains('name="seccion_id"'));
      expect(cuerpoEnviado, contains('\r\n2\r\n'));
      expect(cuerpoEnviado, contains('name="categoria_id"'));
      expect(cuerpoEnviado, contains('\r\n21\r\n'));
      expect(cuerpoEnviado, isNot(contains('name="tipo_id"')));
    });

    testWidgets('Crear Observación directa a un colaborador o a un departamento (con tipo opcional)', (tester) async {
      pantallaMovil(tester);
      String? cuerpoEnviado;
      String? rutaEnviada;
      int envios = 0;

      final api = Api(
        cliente: MockClient.streaming((req, bodyStream) async {
          final bytes = await bodyStream.toBytes();
          final bodyText = utf8.decode(bytes, allowMalformed: true);
          if (req.url.path.endsWith('/observaciones/escribir')) {
            final res = jsonEncode({
              'success': true,
              'tipo_obligatorio': true,
              'puede_sugerir_general': true,
              'tipos': const [],
              'usuarios_destino': [
                {'id': 44, 'nombre': 'Ana Cajera'},
                {'id': 55, 'nombre': 'Luis Técnico'},
              ],
              'secciones_crear': [
                {
                  'id': 1,
                  'nombre': 'Desarrollo de Software',
                  'color': '#2563eb',
                  'requiere_aprobacion': true,
                  'puede_crear_directa': false,
                  'puede_asignar_al_crear': false,
                  'tipos': [
                    {'id': 11, 'nombre': 'Idea de desarrollo'},
                  ],
                },
              ],
              'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
              'max_fotos': 4,
              'ubicaciones': const [],
            });
            return http.StreamedResponse(Stream.value(utf8.encode(res)), 200, headers: {'content-type': 'application/json'});
          }
          envios++;
          rutaEnviada = req.url.path;
          cuerpoEnviado = bodyText;
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({'success': true, 'id': 701, 'clase': 'observacion', 'msg': 'Observación enviada.'}))),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ObservacionNuevaPantalla(api: api, conv: 0, desdeChat: false),
        ),
      );
      await tester.pumpAndSettle();

      // Cambiar de Solicitud a Observación
      await tester.tap(find.byKey(const ValueKey('obs_clase_observacion')));
      await tester.pumpAndSettle();

      // En modo Colaborador aparece el selector de usuarios y se ocultan Departamento/Tipo
      expect(find.byKey(const ValueKey('obs_dest_user_sel')), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_sec_sel')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('obs_desc')), 'Revisar exhibición de pasillo');

      // Sin elegir colaborador -> bloquea envío
      await tester.tap(find.text('Enviar observación'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Selecciona el colaborador'), findsOneWidget);
      expect(envios, 0);

      // Elegir colaborador y enviar
      await tester.tap(find.byKey(const ValueKey('obs_dest_user_sel')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana Cajera').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Enviar observación'));
      await tester.pumpAndSettle();

      expect(envios, 1);
      expect(rutaEnviada, endsWith('/mi-panel/observaciones/observacion'));
      expect(cuerpoEnviado, contains('name="clase"'));
      expect(cuerpoEnviado, contains('\r\nobservacion\r\n'));
      expect(cuerpoEnviado, contains('name="destino_tipo"'));
      expect(cuerpoEnviado, contains('\r\nusuario\r\n'));
      expect(cuerpoEnviado, contains('name="destinatario_user_id"'));
      expect(cuerpoEnviado, contains('\r\n44\r\n'));
    });

    testWidgets('Pestaña Observaciones muestra bandeja separada del Tablero y permite marcar vista, atendida y convertir en Solicitud', (tester) async {
      pantallaMovil(tester);
      final llamadas = <({String path, Map<String, String> body})>[];

      Map<String, dynamic> datosMix({String estadoObs = 'obs_pendiente', String claseObs = 'observacion'}) => {
            ...datosJiraJson(
              alcance: 'todas',
              puedeAprobar: true,
              puedeCrearDirecta: true,
              puedeVerTablero: true,
              obs: [
                {
                  ...tareaJiraJson(id: 901, titulo: 'Detalle mostrador', descripcion: 'Detalle mostrador', flujoEstado: estadoObs),
                  'clase': claseObs,
                  'destinatario_user_id': claseObs == 'observacion' ? 5 : null,
                  'puede_gestionar_obs': claseObs == 'observacion',
                  if (claseObs == 'solicitud') 'seccion_id': 1,
                },
                {
                  ...tareaJiraJson(id: 902, titulo: 'Solicitud Kanban real', descripcion: 'Solicitud Kanban real', flujoEstado: 'por_hacer'),
                  'clase': 'solicitud',
                  'seccion_id': 1,
                },
              ],
            ),
            've_todas_secciones': true,
            'secciones': [
              {
                'id': 1,
                'nombre': 'Desarrollo de Software',
                'color': '#2563eb',
                'requiere_aprobacion': false,
                'puede_crear_directa': true,
                'puede_asignar_al_crear': true,
                'tipos': [
                  {'id': 11, 'nombre': 'Error de sistema'},
                ],
              },
            ],
            'secciones_crear': [
              {
                'id': 1,
                'nombre': 'Desarrollo de Software',
                'color': '#2563eb',
                'requiere_aprobacion': false,
                'puede_crear_directa': true,
                'puede_asignar_al_crear': true,
                'tipos': [
                  {'id': 11, 'nombre': 'Error de sistema'},
                ],
              },
            ],
          };

      var estadoActual = 'obs_pendiente';
      var claseActual = 'observacion';

      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/observaciones/escribir')) {
            return respuestaJson({'ok': true, 'tipos': const [], 'prioridades': const {}, 'max_fotos': 4});
          }
          if (r.method == 'POST') {
            final bodyMap = Uri.splitQueryString(r.body);
            llamadas.add((path: r.url.path, body: bodyMap));
            if (r.url.path.endsWith('/vista')) estadoActual = 'obs_vista';
            if (r.url.path.endsWith('/atender')) estadoActual = 'obs_atendida';
            if (r.url.path.endsWith('/convertir')) {
              claseActual = 'solicitud';
              estadoActual = 'por_hacer';
            }
            return respuestaJson({'ok': true, 'msg': 'Hecho.', 'datos': datosMix(estadoObs: estadoActual, claseObs: claseActual)});
          }
          return respuestaJson(datosMix(estadoObs: estadoActual, claseObs: claseActual));
        }),
      );

      final e = ObservacionesEstado(api);
      addTearDown(e.dispose);

      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();

      // Pestaña Tablero solo muestra #902 (Solicitud) y NO #901 (Observación)
      expect(find.byKey(const ValueKey('jr_tab_observaciones')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_card_902')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_card_901')), findsNothing);

      // Cambiar a pestaña Observaciones -> muestra #901 y NO #902
      await tester.tap(find.byKey(const ValueKey('jr_tab_observaciones')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('jr_card_901')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_card_902')), findsNothing);

      // Marcar vista directo desde tarjeta
      await tester.tap(find.byKey(const ValueKey('jr_acc_obs_vista_901')));
      await tester.pumpAndSettle();
      expect(llamadas.any((l) => l.path.endsWith('/mi-panel/observaciones/901/vista')), isTrue);

      // Abrir conversión a Solicitud
      await tester.tap(find.byKey(const ValueKey('jr_acc_obs_convertir_901')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('jr_conv_sec')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_conv_cat')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('jr_conv_cat')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Error de sistema').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('jr_subform_ok')));
      await tester.pumpAndSettle();

      final reqConv = llamadas.singleWhere((l) => l.path.endsWith('/mi-panel/observaciones/901/convertir'));
      expect(reqConv.body['seccion_id'], '1');
      expect(reqConv.body['categoria_id'], '11');
    });

    testWidgets('SelectorBuscable y filtro por tipo filtran sin acentos en el tablero', (tester) async {
      pantallaMovil(tester);
      final api = Api(
        cliente: MockClient((r) async {
          if (r.url.path.endsWith('/mi-panel/observaciones')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'ahora': '2026-12-15T15:00:00-04:00',
                'yo': 1,
                'alcance': 'todas',
                'puede_ver_tablero': true,
                'puede_aprobar': true,
                'puede_crear_directa': true,
                'flujo_jira': true,
                'jira_listo': true,
                'secciones_listo': true,
                've_todas_secciones': true,
                'tipo_obligatorio': true,
                'secciones': [
                  {
                    'id': 1,
                    'nombre': 'Desarrollo de Software',
                    'color': '#2563eb',
                    'requiere_aprobacion': true,
                    'puede_aprobar': true,
                    'puede_trabajar': true,
                    'responsables': [
                      {'id': 20, 'nombre': 'Ángel Méndez'},
                    ],
                    'tipos': [
                      {'id': 11, 'nombre': 'Error de sistema', 'descripcion': 'Falla'},
                      {'id': 12, 'nombre': 'Implementación rápida', 'descripcion': 'Mejora'},
                    ],
                  },
                ],
                'secciones_crear': [
                  {
                    'id': 1,
                    'nombre': 'Desarrollo de Software',
                    'color': '#2563eb',
                    'requiere_aprobacion': true,
                    'puede_crear_directa': true,
                    'puede_asignar_al_crear': true,
                    'responsables': [
                      {'id': 20, 'nombre': 'Ángel Méndez'},
                    ],
                    'tipos': [
                      {'id': 11, 'nombre': 'Error de sistema', 'descripcion': 'Falla'},
                      {'id': 12, 'nombre': 'Implementación rápida', 'descripcion': 'Mejora'},
                    ],
                  },
                ],
                'usuarios_destino': [
                  {'id': 20, 'nombre': 'Ángel Méndez'},
                  {'id': 21, 'nombre': 'María Pérez'},
                ],
                'personas': {
                  '1': {'id': 1, 'nombre': 'Ana Directora'},
                  '20': {'id': 20, 'nombre': 'Ángel Méndez'},
                },
                'observaciones': [
                  {
                    'id': 911,
                    'clase': 'solicitud',
                    'seccion_id': 1,
                    'seccion': 'Desarrollo de Software',
                    'tipo_id': 1,
                    'categoria_id': 11,
                    'tipo': 'Error de sistema',
                    'categoria': 'Error de sistema',
                    'prioridad': 'alta',
                    'titulo': 'Caída al imprimir factura',
                    'descripcion': 'Caída al imprimir factura',
                    'autor': 1,
                    'flujo_estado': 'por_hacer',
                    'flujo_label': 'Hacer',
                  },
                  {
                    'id': 912,
                    'clase': 'solicitud',
                    'seccion_id': 1,
                    'seccion': 'Desarrollo de Software',
                    'tipo_id': 1,
                    'categoria_id': 12,
                    'tipo': 'Implementación rápida',
                    'categoria': 'Implementación rápida',
                    'prioridad': 'media',
                    'titulo': 'Botón nuevo en menú',
                    'descripcion': 'Botón nuevo en menú',
                    'autor': 1,
                    'flujo_estado': 'por_hacer',
                    'flujo_label': 'Hacer',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"ok":true}', 200);
        }),
      );

      final estado = ObservacionesEstado(api);
      await estado.cargar();
      await tester.pumpWidget(MaterialApp(home: ObservacionesJiraVista(api: api, estado: estado)));
      await tester.pumpAndSettle();

      // Abre filtro buscable de Tipo, busca sin tilde ("implementacion") y filtra la lista
      final filtroTipo = find.byKey(const ValueKey('jr_filtro_tipo'));
      expect(filtroTipo, findsOneWidget);
      await tester.ensureVisible(filtroTipo);
      await tester.pumpAndSettle();
      await tester.tap(filtroTipo);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('selector_buscable_q')), 'implementacion');
      await tester.pumpAndSettle();
      expect(find.text('Error de sistema'), findsNothing);
      await tester.tap(find.text('Implementación rápida').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('jr_card_912')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_card_911')), findsNothing);

      // Limpia tipo y prueba búsqueda por texto con debounce (120 ms)
      await tester.ensureVisible(filtroTipo);
      await tester.pumpAndSettle();
      await tester.tap(filtroTipo);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todos los tipos').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('jr_buscar')), 'caida');
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('jr_card_911')), findsOneWidget);
      expect(find.byKey(const ValueKey('jr_card_912')), findsNothing);
    });
  });
}
