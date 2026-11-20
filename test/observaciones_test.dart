import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/observaciones_estado.dart';
import 'package:chat_ghm/modelos/observaciones.dart';
import 'package:chat_ghm/pantallas/observaciones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Observaciones» de Mi panel (app 0.9.45, 20 nov 2026; la web en 65cdf3b1, `App\Observaciones\Panel`): Pendientes |
// Resueltas, el pulso con la barra por prioridad y sus chips que filtran, el buscador, los tipos, las filas por prioridad y
// la hoja de cada una (resolver con su nota, reabrir con confirmación). El contrato está en docs/API.md.

Map<String, dynamic> obsJson({
  required int id,
  String prioridad = 'media',
  String descripcion = 'Se va la luz en el pasillo',
  int tipoId = 4,
  String tipo = 'Mantenimiento',
  String categoria = '',
  String origen = 'GHM Maturín',
  int autor = 5,
  String creada = '2026-11-20T08:30:00-04:00',
  List<String> fotos = const [],
  int comentarios = 0,
  bool conversacion = true,
  Map<String, dynamic>? resuelta,
}) =>
    {
      'id': id,
      'tipo_id': tipoId,
      'tipo': tipo,
      'categoria': categoria,
      'origen': origen,
      'prioridad': prioridad,
      'descripcion': descripcion,
      'autor': autor,
      'creada_en': creada,
      'fotos': fotos,
      'comentarios': comentarios,
      'conversacion': conversacion,
      'estado': resuelta == null ? 'pendiente' : 'resuelta',
      'resuelta': resuelta,
    };

Map<String, dynamic> datosJson({
  List<Map<String, dynamic>>? observaciones,
  bool puedeResolver = true,
  String alcance = 'todas',
  int? pendientes,
  int resueltas30 = 4,
}) {
  final obs = observaciones ??
      [
        obsJson(id: 7, prioridad: 'alta', descripcion: 'La santamaría no baja', fotos: ['https://sistema.grupohmvenezuela.com/uploads/observaciones/a.jpg'], comentarios: 2),
        obsJson(id: 8, prioridad: 'media', descripcion: 'Falta papel en el baño', tipoId: 6, tipo: 'Limpieza', origen: ''),
        obsJson(id: 9, prioridad: 'baja', descripcion: 'Pintar la fachada', categoria: 'Pintura', autor: 6),
        obsJson(
          id: 3,
          prioridad: 'alta',
          descripcion: 'Bombillo quemado',
          resuelta: {'en': '2026-11-20T10:05:00-04:00', 'por': 6, 'nota': 'Se cambió la bombilla y quedó probada'},
        ),
      ];
  final pend = obs.where((o) => o['estado'] == 'pendiente').toList();
  return {
    'ok': true,
    'ahora': '2026-11-20T11:30:00-04:00',
    'alcance': alcance,
    'puede_resolver': puedeResolver,
    'yo': 5,
    'limites': {'nota_min': 3, 'nota_max': 500, 'max_pendientes': 300, 'max_resueltas': 120},
    'totales': {
      'pendientes': pendientes ?? pend.length,
      'alta': pend.where((o) => o['prioridad'] == 'alta').length,
      'resueltas': obs.length - pend.length,
      'resueltas_30': resueltas30,
    },
    'personas': {
      '5': {'id': 5, 'nombre': 'Ana Pérez', 'iniciales': 'AP', 'foto': null, 'color': '#2563eb'},
      '6': {'id': 6, 'nombre': 'Luis Gómez', 'iniciales': 'LG', 'foto': null, 'color': '#16a34a'},
    },
    'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
    'observaciones': obs,
  };
}

Map<String, dynamic> escribirJson({bool conTipos = true}) => {
      'ok': true,
      'tipos': conTipos
          ? [
              {'id': 4, 'nombre': 'Mantenimiento', 'descripcion': '', 'origenes': [], 'categorias': []},
            ]
          : [],
      'prioridades': {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'},
      'max_fotos': 4,
      'ubicaciones': [],
    };

/// Un teléfono alto: la pantalla cabe sin desplazarse.
void telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

Map<String, String> campos(http.Request r) => Uri.splitQueryString(r.body);

void main() {
  group('Lo que manda el servidor', () {
    final d = DatosObservaciones.fromJson(datosJson());

    test('se lee como viene', () {
      expect(d.alcance, 'todas');
      expect(d.puedeResolver, isTrue);
      expect(d.pendientes, 3);
      expect(d.alta, 1);
      expect(d.resueltas, 1);
      expect(d.resueltas30, 4);
      expect(d.notaMin, 3);
      expect(d.notaMax, 500);
      expect(d.persona(6).nombre, 'Luis Gómez');
      expect(d.persona(99).nombre, 'Usuario retirado');
      expect(d.deLaVista('pendientes').map((o) => o.id), [7, 8, 9]);
      final r = d.deLaVista('resueltas').single;
      expect(r.resuelta!.nota, 'Se cambió la bombilla y quedó probada');
      expect(r.resuelta!.por, 6);
      expect(d.observaciones.first.meta, 'Mantenimiento · GHM Maturín');
    });

    test('los filtros: prioridad, tipo y cada palabra, sin acentos, en el texto, el tipo, el origen o quién', () {
      final todas = d.deLaVista('pendientes');
      expect(filtrarObservaciones(d, todas, prioridad: 'alta').map((o) => o.id), [7]);
      expect(filtrarObservaciones(d, todas, tipo: 6).map((o) => o.id), [8]);
      expect(filtrarObservaciones(d, todas, q: 'SANTAMARIA').map((o) => o.id), [7]);
      expect(filtrarObservaciones(d, todas, q: 'maturín').map((o) => o.id), [7, 9]);
      expect(filtrarObservaciones(d, todas, q: 'luis pintar').map((o) => o.id), [9], reason: 'quién la escribió también cuenta');
      expect(filtrarObservaciones(d, todas, prioridad: 'alta', q: 'luis', sinPrioridad: true).map((o) => o.id), [9]);
      expect(filtrarObservaciones(d, d.deLaVista('resueltas'), q: 'bombilla probada').length, 1, reason: 'y la nota de la resolución');
      expect(porPrioridad(todas), {'alta': 1, 'media': 1, 'baja': 1});
      expect(tiposDe(todas).map((t) => '${t.nombre} ${t.n}'), ['Limpieza 1', 'Mantenimiento 2']);
    });

    test('el cuándo, como la web', () {
      final ahora = DateTime.parse('2026-11-20T11:30:00-04:00');
      expect(cuandoObs(DateTime.parse('2026-11-20T11:29:30-04:00'), ahora), 'hace un momento');
      expect(cuandoObs(DateTime.parse('2026-11-20T11:05:00-04:00'), ahora), 'hace 25 min');
      expect(cuandoObs(DateTime.parse('2026-11-20T08:30:00-04:00'), ahora), 'hace 3 h');
      expect(cuandoObs(null, ahora), '');
    });

    test('el cuadro de Mi panel: las pendientes y la píldora de las altas', () {
      expect(resumenObservacionesDe({'pendientes': 5, 'alta': 2}), (pendientes: 5, alta: 2));
      expect(resumenObservacionesDe(null), isNull);
      expect(pildoraDeObservaciones((pendientes: 5, alta: 2)), '2 altas');
      expect(pildoraDeObservaciones((pendientes: 5, alta: 1)), '1 alta');
      expect(pildoraDeObservaciones((pendientes: 5, alta: 0)), isNull);
    });
  });

  group('La pantalla', () {
    late List<http.Request> pedidos;

    Api apiCon({Map<String, dynamic>? datos, bool conTipos = true, http.Response Function(http.Request r)? post}) {
      pedidos = [];
      return Api(cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/observaciones/escribir')) return respuestaJson(escribirJson(conTipos: conTipos));
        if (r.method == 'POST') return post?.call(r) ?? respuestaJson({'ok': true, 'msg': 'Listo'});
        return respuestaJson(datos ?? datosJson());
      }));
    }

    Future<ObservacionesEstado> abrir(WidgetTester tester, Api api) async {
      telefonoAlto(tester);
      final e = ObservacionesEstado(api, reloj: () => DateTime.parse('2026-11-20T11:30:00-04:00'));
      addTearDown(e.dispose);
      await tester.pumpWidget(MaterialApp(home: ObservacionesPantalla(api: api, estado: e)));
      await tester.pumpAndSettle();
      return e;
    }

    testWidgets('pendientes: el pulso con la barra y los chips, el buscador, los tipos y las filas por prioridad', (tester) async {
      await abrir(tester, apiCon());
      expect(pedidos.any((r) => r.url.path.endsWith('/mi-panel/observaciones')), isTrue);
      expect(find.byKey(const ValueKey('obs_pulso')), findsOneWidget);
      expect(find.text('pendientes'), findsOneWidget);
      expect(find.textContaining('1 de prioridad alta', findRichText: true), findsOneWidget);
      expect(find.textContaining('4 resueltas en 30 días', findRichText: true), findsOneWidget);
      for (final p in ['alta', 'media', 'baja']) {
        expect(find.byKey(ValueKey('obs_pila_$p')), findsOneWidget);
        expect(find.byKey(ValueKey('obs_grupo_$p')), findsOneWidget);
      }
      expect(find.text('Prioridad alta'), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_tipo_6')), findsOneWidget, reason: 'dos tipos: salen sus chips');
      expect(find.text('La santamaría no baja'), findsOneWidget);
      expect(find.text('Bombillo quemado'), findsNothing, reason: 'resuelta: en la otra vista');
      expect(find.text('Ana Pérez · hace 3 h'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('obs_nueva')), findsOneWidget, reason: 'es autora de un tipo');
      expect(find.text('Las que escribiste'), findsNothing);
    });

    testWidgets('los chips de prioridad y el buscador filtran; «Quitar filtros» los suelta', (tester) async {
      await abrir(tester, apiCon());
      await tester.tap(find.byKey(const ValueKey('obs_prio_alta')));
      await tester.pumpAndSettle();
      expect(find.text('La santamaría no baja'), findsOneWidget);
      expect(find.text('Falta papel en el baño'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('obs_prio_alta')));
      await tester.pumpAndSettle();
      expect(find.text('Falta papel en el baño'), findsOneWidget, reason: 'tocarlo otra vez lo suelta');

      await tester.enterText(find.byKey(const ValueKey('obs_buscar')), 'nada de esto');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_sin_resultado')), findsOneWidget);
      await tester.tap(find.text('Quitar filtros'));
      await tester.pumpAndSettle();
      expect(find.text('Pintar la fachada'), findsOneWidget);
    });

    testWidgets('resueltas: quién la resolvió, cuándo y su nota, en verde', (tester) async {
      await abrir(tester, apiCon());
      await tester.tap(find.byKey(const ValueKey('obs_seg_resueltas')));
      await tester.pumpAndSettle();
      expect(find.text('Bombillo quemado'), findsOneWidget);
      expect(find.text('Luis · hace 1 h · Se cambió la bombilla y quedó probada'), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_pulso')), findsNothing);
    });

    testWidgets('marcar resuelta pide la nota y la manda; la hoja se cierra con el aviso', (tester) async {
      await abrir(tester, apiCon(post: (_) => respuestaJson({'ok': true, 'msg': 'Marcada como resuelta. Le llegó a Ana Pérez.'})));
      await tester.tap(find.byKey(const ValueKey('obs_fila_7')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_hoja_7')), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('Comentarios (2)'), findsOneWidget);
      expect(find.text('GHM Maturín'), findsOneWidget, reason: 'el origen');

      await tester.tap(find.byKey(const ValueKey('obs_marcar_resuelta')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_form_resolver')), findsOneWidget);
      expect(find.text('Le llega a Ana Pérez como comentario en la conversación de la observación.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('obs_resolver_ok')));
      await tester.pumpAndSettle();
      expect(find.text('Escribe en pocas palabras cómo se resolvió.'), findsOneWidget);
      expect(pedidos.where((r) => r.method == 'POST'), isEmpty);

      await tester.enterText(find.byKey(const ValueKey('obs_nota')), '  Se bajó con la palanca nueva  ');
      await tester.tap(find.byKey(const ValueKey('obs_resolver_ok')));
      await tester.pumpAndSettle();
      final post = pedidos.singleWhere((r) => r.method == 'POST');
      expect(post.url.path, endsWith('/mi-panel/observaciones/7/resolver'));
      expect(campos(post)['nota'], 'Se bajó con la palanca nueva');
      expect(find.byKey(const ValueKey('obs_hoja_7')), findsNothing, reason: 'la hoja se cerró');
      expect(find.text('Marcada como resuelta. Le llegó a Ana Pérez.'), findsOneWidget);
    });

    testWidgets('el error del servidor al resolver se queda en la hoja', (tester) async {
      await abrir(tester, apiCon(post: (_) => respuestaJson({'ok': false, 'msg': 'Ya estaba resuelta.'}, 409)));
      await tester.tap(find.byKey(const ValueKey('obs_fila_8')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('obs_marcar_resuelta')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('obs_nota')), 'Se repuso el papel');
      await tester.tap(find.byKey(const ValueKey('obs_resolver_ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_form_resolver')), findsOneWidget);
      expect(find.byKey(const ValueKey('t_error')), findsOneWidget);
    });

    testWidgets('reabrir pregunta antes y manda a su puerta', (tester) async {
      final e = await abrir(tester, apiCon());
      e.verVista('resueltas');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('obs_fila_3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_resuelta')), findsOneWidget);
      expect(find.text('Resuelta por Luis Gómez'), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_marcar_resuelta')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('obs_reabrir')));
      await tester.pumpAndSettle();
      expect(find.text('¿Vuelve a pendientes? Se dirá en su conversación.'), findsOneWidget);
      expect(pedidos.where((r) => r.method == 'POST'), isEmpty, reason: 'el primer toque solo pregunta');
      await tester.tap(find.byKey(const ValueKey('obs_reabrir_si')));
      await tester.pumpAndSettle();
      expect(pedidos.singleWhere((r) => r.method == 'POST').url.path, endsWith('/mi-panel/observaciones/3/reabrir'));
      expect(e.vista, 'pendientes', reason: 'vuelve a las pendientes, donde está ahora');
    });

    testWidgets('sin permiso de resolver ni conversación: solo se ve', (tester) async {
      await abrir(tester, apiCon(datos: datosJson(puedeResolver: false, observaciones: [obsJson(id: 7, conversacion: false)])));
      await tester.tap(find.byKey(const ValueKey('obs_fila_7')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('obs_marcar_resuelta')), findsNothing);
      expect(find.byKey(const ValueKey('obs_comentarios')), findsNothing);
    });

    testWidgets('las que escribió: su subtítulo y su vacío; sin tipos, sin «Nueva observación»', (tester) async {
      await abrir(tester, apiCon(datos: datosJson(alcance: 'propias', observaciones: [], resueltas30: 0), conTipos: false));
      expect(find.text('Las que escribiste'), findsOneWidget);
      expect(find.text('Nada pendiente'), findsOneWidget);
      expect(find.text('Cuando escribas una observación, aquí ves si ya la resolvieron.'), findsOneWidget);
      expect(find.byKey(const ValueKey('obs_nueva')), findsNothing);
    });

    testWidgets('si llegan menos de las que hay, lo dice', (tester) async {
      await abrir(tester, apiCon(datos: datosJson(pendientes: 340)));
      expect(find.text('Se ven las 3 más recientes de 340.'), findsOneWidget);
    });

    testWidgets('«Nueva observación» abre el formulario de siempre, sin dejar su ficha en el chat', (tester) async {
      await abrir(tester, apiCon(post: (_) => respuestaJson({'success': true, 'id': 40, 'ficha_en': ''})));
      await tester.tap(find.byKey(const ValueKey('obs_nueva')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'El aire acondicionado gotea');
      await tester.tap(find.text('Enviar observación'));
      await tester.pumpAndSettle();
      final crear = pedidos.singleWhere((r) => r.url.path.endsWith('/observaciones/crear'));
      final cuerpo = utf8.decode(crear.bodyBytes, allowMalformed: true);
      expect(cuerpo, contains('El aire acondicionado gotea'));
      expect(cuerpo, isNot(contains('desde_chat')), reason: 'desde Mi panel solo les llega a los del tipo, como en la web');
      expect(cuerpo, isNot(contains('conversacion_id')));
      expect(find.text('Observación enviada. Ya les llegó a quienes corresponde.'), findsOneWidget);
    });
  });
}
