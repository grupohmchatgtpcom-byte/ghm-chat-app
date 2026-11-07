import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/asistencias_estado.dart';
import 'package:chat_ghm/pantallas/asistencias.dart';
import 'package:chat_ghm/pantallas/asistencias_hojas.dart';
import 'package:chat_ghm/pantallas/asistencias_ranking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> personaJson({int id = 7, String nombre = 'Lionel Urrieta', String entrada = '07:42', bool conAviso = true}) => {
      'key': 'c$id',
      'colaborador_id': id,
      'fecha': '2026-10-22',
      'nombre': nombre,
      'iniciales': 'LU',
      'cargo': 'Vendedor',
      'empresa': 'GHM',
      'cedula': '12.345.678',
      'telefono': '+584141234567',
      'activo': true,
      'propio': false,
      'clave': 'tarde_por_aprobar',
      'llegada': 'tarde_por_aprobar',
      'tarde': true,
      'grupo': 'presentes',
      'sellos': [
        {'texto': 'Llegó tarde · por aprobar', 'tono': 'morado'},
      ],
      'frase': 'Llegó a las 7:42 am y había avisado que llegaba tarde.',
      'nomina': 'Para nómina: cuenta como trabajado.',
      'entrada': entrada,
      'salida': null,
      'entrada_txt': '7:42 am',
      'salida_txt': '—',
      'salida_dia': null,
      'salida_dia_txt': '—',
      'entrada_manual': false,
      'marcas': [
        {'tipo': 'entrada', 'etiqueta': 'Entrada', 'hora': entrada, 'hora_txt': '7:42 am', 'foto': null, 'foto_mini': null, 'con_foto': true, 'manual': false, 'auto': false, 'por': 'terminal'},
      ],
      'foto_fila': null,
      'aviso': conAviso
          ? {
              'id': 55,
              'version': 3,
              'tipo': 'retraso',
              'tipo_txt': 'llega tarde',
              'motivo': 'transporte',
              'motivo_txt': 'Transporte',
              'relato': 'No pasó la camioneta',
              'llega_txt': '≈ 7:45',
              'origen_txt': 'Avisó desde su chat',
              'estado': 'pendiente',
              'estado_txt': 'Pendiente',
            }
          : null,
      'acciones': ['llamar', 'aprobar_retraso', 'no_justificar_retraso'],
      'chips': ['todos', 'presentes', 'tarde', 'con_aviso'],
      'busqueda': 'lionel urrieta 12345678 vendedor ghm',
    };

Map<String, dynamic> datosJson() => {
      'ok': true,
      'hoy': '2026-10-22',
      'ahora': '08:05',
      'ahora_ts': 1792692300,
      'fecha': '2026-10-22',
      'es_hoy': true,
      'dia_largo': 'jueves 22 de octubre',
      'dia_corto': 'jue 22 oct',
      'domingo': false,
      'feriado': {'calendario': false, 'marcado': false},
      'permisos': {'autorizar': true, 'ausencias': true, 'registrar_manual': true, 'corregir': true, 'fotos': true},
      'cola': {
        'total': 1,
        'grupos': {
          'llegadas': [
            {
              'key': 'llegadas:retraso:7:2026-10-22',
              'grupo': 'llegadas',
              'colaborador_id': 7,
              'fecha': '2026-10-22',
              'nombre': 'Lionel Urrieta',
              'sub': 'Vendedor · GHM',
              'esquina': '7:42 am',
              'hecho': 'Llegó 7:42 am · avisó 6:51 am',
              'sello': {'texto': 'Llegó tarde', 'tono': 'morado'},
              'cita': 'Transporte · «No pasó la camioneta»',
              'cita_origen': 'Avisó desde su chat',
              'botones': [
                {'accion': 'no_justificar_retraso', 'texto': 'No justificar…', 'principal': false},
                {'accion': 'aprobar_retraso', 'texto': 'Aprobar', 'principal': true},
              ],
              'propio': false,
              'puede': true,
              'persona': personaJson(),
              'caso': 'retraso',
            },
          ],
          'no_vienen': [],
          'faltaron': [],
          'sin_salida': [],
          'en_camino': [],
        },
        'titulos': {'llegadas': 'Llegadas por aprobar', 'no_vienen': 'Avisaron que no vienen', 'faltaron': 'Faltaron', 'sin_salida': 'Sin salida', 'en_camino': 'En camino'},
        'faltaron_desde': null,
      },
      'personas': [
        personaJson(),
        personaJson(id: 8, nombre: 'Ana Pérez', entrada: '07:01', conAviso: false)
          ..['clave'] = 'presente'
          ..['sellos'] = []
          ..['entrada_txt'] = '7:01 am'
          ..['acciones'] = ['llamar', 'poner_salida']
          ..['chips'] = ['todos', 'presentes']
          ..['busqueda'] = 'ana perez',
      ],
      'grupos': {'por_aprobar': 'Por aprobar', 'sin_marcar': 'Sin marcar', 'presentes': 'Presentes', 'ausentes': 'Ausentes', 'otros': 'Otros'},
      'chips': [
        {'clave': 'todos', 'texto': 'Todos', 'n': 2},
        {'clave': '|'},
        {'clave': 'presentes', 'texto': 'Presentes', 'n': 2},
        {'clave': 'tarde', 'texto': 'Tarde', 'n': 1},
      ],
      'resumen': {'texto': '2 de 2 marcaron · 1 avisó · 0 sin marcar'},
      'pie': {'texto_automaticos': null, 'texto_avisar': 'Todos pueden avisar desde su chat.'},
      'frecuentes': ['GALPON NUEVO'],
    };

void main() {
  group('Los textos de Asistencias', () {
    test('las horas como las dice la web', () {
      expect(horaTxt('07:05'), '7:05 am');
      expect(horaTxt('17:30'), '5:30 pm');
      expect(horaTxt('12:00'), '12:00 pm');
      expect(horaTxt('00:15'), '12:15 am');
    });

    test('los días relativos a la fecha del servidor', () {
      expect(diaCorto('2026-10-22', hoy: '2026-10-22'), 'hoy');
      expect(diaCorto('2026-10-21', hoy: '2026-10-22'), 'ayer');
      expect(diaCorto('2026-10-19'), 'lun 19');
      expect(diaConMes('2026-10-19'), 'lun 19 oct');
    });

    test('la búsqueda sin tildes ni puntos entre cifras', () {
      expect(textoBusqueda('Pérez 12.345'), ['perez', '12345']);
    });
  });

  group('Lo que contesta una escritura', () {
    test('el «Deshacer» vale lo que dice el servidor', () {
      final r = ResultadoGestion.de({
        'ok': true,
        'mensaje': 'Aprobada la llegada de Lionel Urrieta',
        'deshacer': {'token': 'abc', 'hasta': '08:15', 'segundos': 600},
        'persona': {'colaborador_id': 7},
      });
      expect(r.ok, isTrue);
      expect(r.puedeDeshacer, isTrue);
      expect(r.persona?['colaborador_id'], 7);
    });

    test('un error trae su código, la hora sugerida y la persona al día', () async {
      late http.Request pedido;
      final api = Api(cliente: MockClient((r) async {
        pedido = r;
        return respuestaJson({
          'ok': false,
          'codigo': 'validacion',
          'mensaje': 'La salida (5:30 am) no puede ser antes que la entrada (7:12 am). ¿Querías decir 5:30 pm?',
          'sugerencia': {'hora': '17:30', 'texto': 'Usar 5:30 pm'},
          'persona': {'colaborador_id': 7},
        }, 422);
      }));
      final e = AsistenciasEstado(api);
      final r = await e.marcas(colaborador: 7, fecha: '2026-10-22', tipo: 'salida', hora: '05:30', observacion: 'Se fue', corregir: false);
      expect(r.ok, isFalse);
      expect(r.codigo, 'validacion');
      expect(r.sugerencia?.hora, '17:30');
      expect(r.mensaje, contains('¿Querías decir 5:30 pm?'));
      expect(pedido.headers['content-type'], startsWith('application/json'));
      final cuerpo = jsonDecode(pedido.body) as Map<String, dynamic>;
      expect(cuerpo['hora'], '05:30', reason: 'sin segundos: con ellos el servidor da 422');
      expect(cuerpo['modo'], 'poner');
      expect(cuerpo.containsKey('esperado'), isFalse);
      e.dispose();
    });

    test('las faltas mandan las fechas en lista y sus versiones', () async {
      late http.Request pedido;
      final api = Api(cliente: MockClient((r) async {
        pedido = r;
        return respuestaJson({'ok': true, 'mensaje': '2 faltas injustificadas de X', 'fechas': ['2026-10-19', '2026-10-20'], 'versiones': {'2026-10-19': 1, '2026-10-20': 1}});
      }));
      final e = AsistenciasEstado(api);
      final r = await e.faltas(colaborador: 7, fechas: ['2026-10-19', '2026-10-20'], decision: 'falta', versiones: {'2026-10-19': 0, '2026-10-20': 0});
      expect(r.versiones['2026-10-20'], 1);
      final cuerpo = jsonDecode(pedido.body) as Map<String, dynamic>;
      expect(cuerpo['fechas'], ['2026-10-19', '2026-10-20']);
      expect(cuerpo['versiones'], {'2026-10-19': 0, '2026-10-20': 0});
      e.dispose();
    });
  });

  group('La pantalla', () {
    testWidgets('«Por revisar»: la tarjeta se aprueba de un toque y queda su recibo con «Deshacer»', (tester) async {
      final pedidos = <http.Request>[];
      var resuelto = false;
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/mi-panel/mi-aviso')) return respuestaJson({'ok': true, 'catalogo': {'relato_min': 6}});
        if (r.url.path.endsWith('/resolver')) {
          resuelto = true;
          return respuestaJson({
            'ok': true,
            'mensaje': 'Aprobada la llegada de Lionel Urrieta',
            'deshacer': {'token': 'tok', 'hasta': '08:15', 'segundos': 600},
            'persona': personaJson(),
          });
        }
        final d = datosJson();
        if (resuelto) (d['cola'] as Map<String, dynamic>)['grupos'] = {'llegadas': [], 'no_vienen': [], 'faltaron': [], 'sin_salida': [], 'en_camino': []};
        return respuestaJson(d);
      }));
      await tester.pumpWidget(MaterialApp(home: AsistenciasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Llegadas por aprobar'), findsOneWidget, reason: 'el título del grupo con su número');
      expect(find.text('Lionel Urrieta'), findsOneWidget);
      expect(find.text('Llegó tarde'), findsOneWidget);
      expect(find.text('1'), findsWidgets, reason: 'el número de la pestaña');

      await tester.tap(find.text('Aprobar'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final resolver = pedidos.firstWhere((r) => r.url.path.endsWith('/mi-panel/asistencias/avisos/55/resolver'));
      final cuerpo = jsonDecode(resolver.body) as Map<String, dynamic>;
      expect(cuerpo['decision'], 'aprobar');
      expect(cuerpo['version'], 3, reason: 'la versión que se vio: sin ella, 409');
      expect(find.text('Aprobada la llegada de Lionel Urrieta'), findsOneWidget, reason: 'el recibo en el sitio de la tarjeta');
      expect(find.text('Deshacer'), findsOneWidget);
    });

    testWidgets('«El día»: las personas por grupo, con su hora y su filtro', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/mi-aviso')) return respuestaJson({'ok': true, 'catalogo': {}});
        final d = datosJson();
        (d['cola'] as Map<String, dynamic>)['total'] = 0;
        return respuestaJson(d);
      }));
      await tester.pumpWidget(MaterialApp(home: AsistenciasPantalla(api: api)));
      await tester.pumpAndSettle();
      expect(find.text('Hoy · jue 22 oct'), findsOneWidget, reason: 'sin nada por revisar abre «El día»');
      expect(find.text('2 de 2 marcaron · 1 avisó · 0 sin marcar'), findsOneWidget);
      // El PDF del día que se mira (30 oct 2026), con su fecha.
      final pdf = find.ancestor(of: find.text('PDF del día'), matching: find.byWidgetPredicate((w) => w is OutlinedButton));
      expect(tester.widget<OutlinedButton>(pdf).onPressed, isNotNull);
      expect(urlPdfAsistencias('2026-10-22'), endsWith('/api/chat/v1/mi-panel/asistencias/pdf?fecha=2026-10-22'));
      expect(find.text('Ana Pérez'), findsOneWidget);
      expect(find.text('7:01 am'), findsOneWidget);

      await tester.tap(find.text('Tarde 1'));
      await tester.pumpAndSettle();
      expect(find.text('Ana Pérez'), findsNothing);
      expect(find.text('Lionel Urrieta'), findsOneWidget);
    });

    testWidgets('el ranking: el promedio, la leyenda y cada persona con su nivel', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        return respuestaJson({
          'ok': true,
          'periodo': 'mes',
          'fecha': '2026-10-01',
          'desde': '2026-10-01',
          'hasta': '2026-10-31',
          'titulo': 'Octubre 2026',
          'anterior': '2026-09-01',
          'siguiente': null,
          'hoy': '2026-10-22',
          'filas': [
            {'colaborador_id': 8, 'nombre': 'Ana Pérez', 'iniciales': 'AP', 'cargo': 'Vendedora', 'empresa': 'GHM', 'busqueda': 'ana perez', 'pct': 92, 'nivel': 'Excelente', 'tono': 'verde', 'trabajados': 16, 'faltas': 0, 'tardes': 1, 'posicion': 1},
            {'colaborador_id': 7, 'nombre': 'Lionel Urrieta', 'iniciales': 'LU', 'cargo': 'Vendedor', 'empresa': 'GHM', 'busqueda': 'lionel urrieta', 'pct': 48, 'nivel': 'Deficiente', 'tono': 'rojo', 'trabajados': 12, 'faltas': 3, 'tardes': 5, 'posicion': 2},
          ],
          'sin_contar': [],
          'resumen': {'personas': 2, 'promedio': 70, 'excelentes': 1, 'regulares': 0, 'deficientes': 1, 'faltas': 3, 'tardes': 6},
        });
      }));
      final e = AsistenciasEstado(api);
      await tester.pumpWidget(MaterialApp(home: RankingPantalla(e: e)));
      await tester.pumpAndSettle();
      expect(find.text('Octubre 2026'), findsOneWidget);
      expect(find.text('hasta hoy'), findsOneWidget, reason: 'el mes sigue abierto');
      expect(find.text('70 %'), findsOneWidget);
      expect(find.text('Promedio · Regular'), findsOneWidget);
      expect(find.text('1 excelentes'), findsOneWidget);
      expect(find.text('Ana Pérez'), findsOneWidget);
      expect(find.text('92 %'), findsOneWidget);
      expect(find.text('Deficiente'), findsOneWidget);
      // El PDF del ranking que se mira (7 nov 2026): el período, su comienzo y la vista, con el nombre del servidor.
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('rk_pdf'))).onPressed, isNotNull);
      expect(urlPdfRanking('mes', '2026-10-01', 'extras'), endsWith('/api/chat/v1/mi-panel/asistencias/ranking/pdf?periodo=mes&fecha=2026-10-01&orden=extras'));
      expect(archivoPdfRanking('mes', '2026-10-01', 'asistencia'), 'Ranking-asistencia-mes-2026-10-01.pdf');
      expect(archivoPdfRanking('semana', '2026-10-19', 'extras'), 'Horas-extras-semana-2026-10-19.pdf');
      e.dispose();
    });
  });
}
