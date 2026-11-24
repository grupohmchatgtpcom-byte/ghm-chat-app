import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/egresos_estado.dart';
import 'package:chat_ghm/modelos/egresos.dart';
import 'package:chat_ghm/modelos/fichas.dart' show comentariosDe;
import 'package:chat_ghm/modelos/mensaje.dart' show FichaAccion;
import 'package:chat_ghm/pantallas/egresos.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/galeria_soportes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Egresos por aprobar» (app 0.9.45, 20 nov 2026; el servidor en bae19892, `App\Gastos\AprobacionEgresos`): la pantalla de
// Mi panel (Por aprobar | Rechazados | Aprobados, por día, la hoja con el monto y el soporte, aprobar que pasa al siguiente
// y rechazar con motivo) y la franja de las fichas de egreso del chat, con el estado de HOY. El contrato está en docs/API.md.

final hoy = DateTime(2026, 11, 20, 15);

Map<String, dynamic> aprJson(String estado, {String por = '', String cuando = '', String nota = '', String modulo = ''}) => {
      'estado': estado,
      'label': {'por_aprobar': 'Por aprobar', 'aprobado': 'Aprobado', 'rechazado': 'Rechazado'}[estado],
      'por': por,
      'cuando': cuando,
      'nota': nota,
      'modulo': modulo,
    };

String textoDe(Map<String, dynamic> a) {
  if (a['estado'] == 'por_aprobar') return 'Por aprobar';
  final donde = (a['modulo'] as String).isEmpty ? '' : ' en ${a['modulo']}';
  return '${a['label']}$donde${(a['por'] as String).isEmpty ? '' : ' por ${a['por']}'}';
}

Map<String, dynamic> egJson({
  required int id,
  String descripcion = 'Suministro de Combustible Hilux 58 Lts',
  String fechaIso = '2026-11-20',
  String hora = '9:04 am',
  double bs = 26278.60,
  double usd = 29.65,
  List<String> soportes = const ['/uploads/gastos_comprobantes/2026-11/c1.jpg'],
  String registro = 'Deimar Meneses',
  bool esMio = false,
  Map<String, dynamic>? aprobacion,
  bool puedeDecidir = true,
  String categoria = 'VEHICULOS',
}) {
  final a = aprobacion ?? aprJson('por_aprobar');
  final p = fechaIso.split('-');
  return {
    'id': id,
    'tipo': 'Egreso',
    'fecha': '${p[2]}/${p[1]}/${p[0]}',
    'fecha_iso': fechaIso,
    'hora': hora,
    'descripcion': descripcion,
    'categoria': categoria,
    'categoria_color': '#f97316',
    'cuenta': 'BDV · VES',
    'forma_pago': 'Pago móvil',
    'referencia': '7786037918',
    'beneficiario': 'Estación La Guaira',
    'observacion': '',
    'bs': bs,
    'usd': usd,
    'comision': 0,
    'tasa': 886.23,
    'registro': registro,
    'es_mio': esMio,
    'soportes': soportes,
    'aprobacion': a,
    'texto': textoDe(a),
    'puede_decidir': puedeDecidir && a['estado'] == 'por_aprobar',
  };
}

Map<String, dynamic> listaJson({
  String estado = 'por_aprobar',
  List<Map<String, dynamic>>? egresos,
  bool puedeAprobar = true,
  int? porAprobar,
  int rechazados = 2,
  int aprobadosHoy = 1,
  bool hayMas = false,
}) {
  final lista = egresos ??
      [
        egJson(id: 41, fechaIso: '2026-11-19', descripcion: 'Repuestos de frenos', bs: 0, usd: 18.5, hora: '4:40 pm'),
        egJson(id: 42, esMio: true, soportes: const ['/uploads/gastos_comprobantes/2026-11/a.jpg', '/uploads/gastos_comprobantes/2026-11/b.pdf']),
        egJson(id: 43, descripcion: 'Papelería de la oficina', bs: 9860, usd: 11.15, soportes: const []),
      ];
  return {
    'ok': true,
    'estado': estado,
    'puede_aprobar': puedeAprobar,
    'cuantos': {'por_aprobar': porAprobar ?? (estado == 'por_aprobar' ? lista.length : 3), 'rechazado': rechazados, 'aprobados_hoy': aprobadosHoy},
    'hay_mas': hayMas,
    'tope': estado == 'por_aprobar' ? 300 : 150,
    'egresos': lista,
  };
}

Map<String, String> campos(http.Request r) => Uri.splitQueryString(r.body);

/// Un teléfono alto: la lista cabe sin desplazarse.
void telefonoAlto(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(EstadosEgresos.olvidar);

  group('Lo que manda el servidor', () {
    test('un egreso se lee como viene, con su monto en Bs y dólares o solo en dólares', () {
      final d = DatosEgresos.fromJson(listaJson());
      expect(d.porAprobar, 3);
      expect(d.rechazados, 2);
      expect(d.aprobadosHoy, 1);
      expect(d.puedeAprobar, isTrue);
      expect(d.tope, 300);
      final a = d.egresos[0];
      final b = d.egresos[1];
      expect(a.monto, (uno: r'$18,50', dos: ''), reason: 'sin Bs, solo en dólares');
      expect(b.monto, (uno: 'Bs 26.278,60', dos: r'$29,65'));
      expect(b.meta, 'VEHICULOS · Pago móvil · BDV · VES');
      expect(b.esMio, isTrue);
      expect(b.soportes, hasLength(2));
      expect(b.estado, 'por_aprobar');
      expect(b.aprobacion!.porAprobar, isTrue);
      expect(b.puedeDecidir, isTrue);
    });

    test('el buscador mira el número, el texto, la referencia y quién, sin acentos', () {
      final l = DatosEgresos.fromJson(listaJson()).egresos;
      expect(filtrarEgresos(l, 'papeleria').map((e) => e.id), [43]);
      expect(filtrarEgresos(l, '#42').map((e) => e.id), [42]);
      expect(filtrarEgresos(l, 'MÓVIL').map((e) => e.id), [41, 42, 43]);
      expect(filtrarEgresos(l, 'deimar').length, 3);
      expect(filtrarEgresos(l, 'nada que ver'), isEmpty);
    });

    test('por día, en el orden en que llegan, con lo que suma cada uno en dólares', () {
      final l = DatosEgresos.fromJson(listaJson()).egresos;
      final dias = porDiaEgresos(l);
      expect(dias.map((d) => d.dia), ['2026-11-19', '2026-11-20']);
      expect(dias.last.egresos.map((e) => e.id), [42, 43]);
      expect(dias.last.usd, closeTo(40.80, 0.001));
      expect(diaLargoEgresos('2026-11-20', hoy), 'Hoy · Viernes 20 de noviembre');
      expect(diaLargoEgresos('2026-11-19', hoy), 'Ayer · Jueves 19 de noviembre');
      expect(diaLargoEgresos('2026-11-03', hoy), 'Martes 3 de noviembre');
      expect(diaLargoEgresos('2025-12-31', hoy), 'Miércoles 31 de diciembre de 2025');
      expect(diaLargoEgresos('', hoy), 'Sin fecha');
    });

    test('el siguiente después de aprobar: el próximo que se puede decidir, o el primero de los que quedan', () {
      final l = DatosEgresos.fromJson(listaJson(egresos: [
        egJson(id: 1),
        egJson(id: 2, puedeDecidir: false),
        egJson(id: 3),
      ])).egresos;
      expect(siguienteEgreso(l, 1)?.id, 3, reason: 'se salta el que no puede decidir');
      expect(siguienteEgreso(l, 3)?.id, 1, reason: 'después del último, vuelve al primero que queda');
      expect(siguienteEgreso([l[0]], 1), isNull);
    });

    test('quitar uno al decidirlo: los números de las pestañas se ponen al día', () {
      final d = DatosEgresos.fromJson(listaJson());
      final a = d.sinEl(42, quedo: 'aprobado');
      expect(a.egresos.map((e) => e.id), [41, 43]);
      expect((a.porAprobar, a.aprobadosHoy, a.rechazados), (2, 2, 2));
      final r = d.sinEl(41, quedo: 'rechazado');
      expect((r.porAprobar, r.aprobadosHoy, r.rechazados), (2, 1, 3));
    });

    test('lo que dice la franja de una ficha debajo de su estado', () {
      EstadoEgreso e(Map<String, dynamic> a, {bool decide = false}) =>
          EstadoEgreso.fromJson({'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': decide, 'es_mio': false});
      expect(detalleDeEstadoEgreso(e(aprJson('por_aprobar'), decide: true)), 'Revisa el soporte y decide.');
      expect(detalleDeEstadoEgreso(e(aprJson('por_aprobar'))), 'Lo aprueban María, Fabiola o Henry. El día no se cierra mientras espere.');
      expect(detalleDeEstadoEgreso(e(aprJson('rechazado', por: 'Fabiola Millán', cuando: '20/11/2026 3:04 pm', nota: 'El soporte no coincide'))),
          '«El soporte no coincide» · 20/11/2026 3:04 pm');
      expect(detalleDeEstadoEgreso(e(aprJson('aprobado', por: 'Iván Gil', cuando: '20/11/2026 9:00 am', modulo: 'Nómina'))), '20/11/2026 9:00 am');
      expect(detalleDeEstadoEgreso(e(aprJson('aprobado', por: 'María Figueroa', cuando: '20/11/2026 9:15 am', nota: 'Con soporte original'))),
          '«Con soporte original» · 20/11/2026 9:15 am');
      expect(textoDe(aprJson('aprobado', por: 'Iván Gil', modulo: 'Nómina')), 'Aprobado en Nómina por Iván Gil');
      expect(EstadoEgreso.fromJson({'aprobacion': {'estado': 'raro'}}).aprobacion, isNull, reason: 'un estado que no conoce no se pinta');
      expect(EstadoEgreso.fromJson({'aprobacion': null}).aprobacion, isNull);
    });
  });

  group('La pantalla de Mi panel', () {
    late List<http.Request> pedidas;

    Api apiCon({
      Map<String, Map<String, dynamic>>? listas,
      List<Map<String, dynamic>> Function(int vez)? porAprobar,
      http.Response Function(http.Request r)? post,
      int? estadoGet,
    }) {
      pedidas = [];
      var vez = 0;
      return Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return post?.call(r) ?? respuestaJson({'ok': false, 'msg': 'sin preparar'}, 500);
        if (estadoGet != null) return respuestaJson({'ok': false, 'msg': 'El servidor tuvo un problema.'}, estadoGet);
        final estado = r.url.queryParameters['estado'] ?? 'por_aprobar';
        if (estado == 'por_aprobar' && porAprobar != null) return respuestaJson(listaJson(egresos: porAprobar(vez++)));
        return respuestaJson(listas?[estado] ?? listaJson(estado: estado));
      }));
    }

    Future<EgresosEstado> abrir(WidgetTester tester, Api api) async {
      telefonoAlto(tester);
      final e = EgresosEstado(api);
      addTearDown(e.dispose);
      await tester.pumpWidget(MaterialApp(home: EgresosPantalla(api: api, estado: e, hoy: hoy)));
      await tester.pumpAndSettle();
      return e;
    }

    http.Response aprobado(http.Request r) {
      final id = int.parse(r.url.pathSegments[r.url.pathSegments.length - 2]);
      final a = aprJson('aprobado', por: 'María Figueroa', cuando: '20/11/2026 3:10 pm');
      return respuestaJson({
        'ok': true,
        'msg': 'Listo: el egreso #$id quedó aprobado.',
        'egreso': {'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': false, 'es_mio': false},
      });
    }

    testWidgets('por aprobar: cuántos esperan, lo que suman, los días con su total y cada egreso', (tester) async {
      await abrir(tester, apiCon());
      expect(pedidas.single.url.path, endsWith('/mi-panel/egresos'));
      expect(pedidas.single.url.queryParameters['estado'], 'por_aprobar');
      expect(find.byKey(const ValueKey('egr_pulso')), findsOneWidget);
      expect(find.text('egresos esperan aprobación'), findsOneWidget);
      expect(find.textContaining(r'Suman $59,30. El día no se cierra mientras quede alguno.'), findsOneWidget);
      expect(find.text('Hoy se aprobó 1.'), findsOneWidget);
      // Los días, del más viejo al de hoy, con su total.
      expect(find.text('Ayer · Jueves 19 de noviembre'), findsOneWidget);
      expect(find.text('Hoy · Viernes 20 de noviembre'), findsOneWidget);
      expect(find.text(r'2 · $40,80'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('egr_fila_41'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('egr_fila_42'))).dy),
        reason: 'por aprobar va de lo más viejo a lo más nuevo',
      );
      expect(find.text('− Bs 26.278,60   \$29,65'), findsOneWidget, reason: 'el monto debajo del título, con su equivalente en dólares');
      expect(find.text(r'− $18,50'), findsOneWidget, reason: 'sin Bs, el monto va en dólares');
      expect(find.textContaining('#42 · Deimar Meneses · 9:04 am'), findsOneWidget);
      expect(find.text('Tuyo'), findsOneWidget, reason: 'el que registró quien mira');
      expect(find.text('+1'), findsOneWidget, reason: 'el segundo soporte, en la miniatura');
      expect(find.byKey(const ValueKey('egr_buscar')), findsNothing, reason: 'con pocos, sin buscador');
      // Las pestañas, con sus números.
      expect(find.descendant(of: find.byKey(const ValueKey('egr_seg_por_aprobar')), matching: find.text('3')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('egr_seg_rechazado')), matching: find.text('2')), findsOneWidget);
    });

    testWidgets('la hoja: el monto arriba, el soporte en grande, sus datos y «Aprobar» que pasa al siguiente', (tester) async {
      final e = await abrir(tester, apiCon(post: aprobado));
      await tester.tap(find.byKey(const ValueKey('egr_fila_41')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_41')), findsOneWidget);
      expect(find.text('Por aprobar'), findsWidgets);
      expect(find.text('Egreso #41'), findsOneWidget);
      expect(find.text(r'− $18,50'), findsWidgets);
      expect(find.byType(GaleriaSoportes), findsOneWidget);
      expect(find.text('7786037918'), findsOneWidget, reason: 'la referencia, para cotejarla con el soporte');
      expect(find.text('886,23'), findsOneWidget, reason: 'la tasa');
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('egr_hoja_monto'))).dy,
        lessThan(tester.getTopLeft(find.byType(GaleriaSoportes)).dy),
        reason: 'primero cuánto, y debajo el soporte',
      );

      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      final post = pedidas.last;
      expect(post.method, 'POST');
      expect(post.url.path, endsWith('/egresos/41/aprobar'));
      expect(find.byKey(const ValueKey('egr_hoja_42')), findsOneWidget, reason: 'pasa solo al siguiente que espera');
      expect(find.text('Aprobado el #41. Este es el siguiente.'), findsOneWidget);
      expect(e.porId(41), isNull, reason: 'sale de «Por aprobar» al instante');
      expect(e.cuantos!.porAprobar, 2);
      expect(EstadosEgresos.de(41)!.aprobacion!.aprobado, isTrue, reason: 'su ficha del chat también lo sabe');

      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_43')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_43')), findsNothing, reason: 'sin otro que espere, la hoja se cierra');
      expect(find.text('Aprobado el #43.'), findsOneWidget);
      expect(find.text('Nada por aprobar'), findsOneWidget);
      expect(find.textContaining('Hoy se aprobaron 4.'), findsOneWidget);
    });

    testWidgets('rechazar pide su motivo ahí mismo: corto no sale, y bien escrito va con el egreso', (tester) async {
      final e = await abrir(
        tester,
        apiCon(post: (r) {
          final a = aprJson('rechazado', por: 'María Figueroa', cuando: '20/11/2026 3:10 pm', nota: campos(r)['motivo'] ?? '');
          return respuestaJson({
            'ok': true,
            'msg': 'Listo: el egreso #42 quedó rechazado y se le avisó a quien lo registró.',
            'egreso': {'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': false, 'es_mio': true},
          });
        }),
      );
      await tester.tap(find.byKey(const ValueKey('egr_fila_42')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('egr_hoja_rechazar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_form_rechazo')), findsOneWidget);
      expect(find.text('Rechazar el egreso #42'), findsOneWidget);
      expect(find.textContaining('Le avisamos a Deimar Meneses.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('egr_hoja_motivo')), 'no');
      await tester.tap(find.byKey(const ValueKey('egr_hoja_confirmar')));
      await tester.pumpAndSettle();
      expect(find.text('Escribe el motivo (al menos 5 letras).'), findsOneWidget);
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty, reason: 'corto, ni se manda');

      await tester.enterText(find.byKey(const ValueKey('egr_hoja_motivo')), '  El soporte no coincide con el monto  ');
      await tester.tap(find.byKey(const ValueKey('egr_hoja_confirmar')));
      await tester.pumpAndSettle();
      final post = pedidas.last;
      expect(post.url.path, endsWith('/egresos/42/rechazar'));
      expect(campos(post)['motivo'], 'El soporte no coincide con el monto');
      expect(find.byKey(const ValueKey('egr_form_rechazo')), findsNothing, reason: 'la hoja se cierra');
      expect(find.text('Rechazado el #42. Le avisamos a quien lo registró.'), findsOneWidget);
      expect(e.cuantos!.rechazados, 3);
      expect(find.descendant(of: find.byKey(const ValueKey('egr_seg_rechazado')), matching: find.text('3')), findsOneWidget);
    });

    testWidgets('«Volver» del motivo regresa al egreso sin mandar nada', (tester) async {
      await abrir(tester, apiCon());
      await tester.tap(find.byKey(const ValueKey('egr_fila_43')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_sin_soporte')), findsOneWidget, reason: 'sin soporte, lo dice');
      await tester.tap(find.byKey(const ValueKey('egr_hoja_rechazar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('egr_hoja_volver')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_43')), findsOneWidget);
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('si alguien se adelantó (409), la lista se pone al día y la hoja lo dice', (tester) async {
      await abrir(
        tester,
        apiCon(
          porAprobar: (vez) => vez == 0 ? [egJson(id: 41), egJson(id: 42)] : [egJson(id: 42)],
          post: (r) {
            final a = aprJson('aprobado', por: 'Fabiola Millán', cuando: '20/11/2026 3:09 pm');
            return respuestaJson({
              'ok': false,
              'msg': 'Alguien lo decidió justo antes.',
              'egreso': {'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': false, 'es_mio': false},
            }, 409);
          },
        ),
      );
      await tester.tap(find.byKey(const ValueKey('egr_fila_41')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      expect(pedidas.where((r) => r.method == 'GET'), hasLength(2), reason: 'se vuelve a pedir la lista');
      expect(find.byKey(const ValueKey('egr_hoja_ya_no')), findsOneWidget);
      expect(EstadosEgresos.de(41)!.texto, 'Aprobado por Fabiola Millán', reason: 'la ficha del chat deja de ofrecer los botones');
    });

    testWidgets('sin conexión al aprobar: el error en la hoja, y el egreso sigue ahí', (tester) async {
      await abrir(tester, apiCon(post: (_) => throw http.ClientException('sin red')));
      await tester.tap(find.byKey(const ValueKey('egr_fila_41')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      expect(find.text('Sin conexión: no se aprobó. Inténtalo otra vez.'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_hoja_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_hoja_aprobar')), findsOneWidget, reason: 'se puede volver a intentar');
    });

    testWidgets('rechazados y aprobados: cómo quedó cada uno, sin botones, y su decisión en la hoja', (tester) async {
      final rech = aprJson('rechazado', por: 'María Figueroa', cuando: '20/11/2026 2:15 pm', nota: 'El soporte no coincide');
      final apr = aprJson('aprobado', por: 'Iván Gil', cuando: '20/11/2026 8:00 am', modulo: 'Nómina');
      await abrir(
        tester,
        apiCon(listas: {
          'rechazado': listaJson(estado: 'rechazado', egresos: [egJson(id: 50, aprobacion: rech)]),
          'aprobado': listaJson(estado: 'aprobado', egresos: [egJson(id: 60, descripcion: 'Pago de nómina', aprobacion: apr)]),
        }),
      );
      await tester.tap(find.byKey(const ValueKey('egr_seg_rechazado')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['estado'], 'rechazado');
      expect(find.byKey(const ValueKey('egr_pulso')), findsNothing);
      expect(find.textContaining('Siguen en el flujo hasta que quien los registró los corrija'), findsOneWidget);
      expect(find.text('Rechazado por María Figueroa: «El soporte no coincide»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('egr_fila_50')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_decision')), findsOneWidget);
      expect(find.text('El soporte no coincide'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_hoja_aprobar')), findsNothing, reason: 'lo decidido ya no se decide');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('egr_seg_aprobado')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['estado'], 'aprobado');
      expect(find.text('Aprobado en Nómina por Iván Gil'), findsOneWidget);

      // Volver a «Por aprobar» enseña lo que ya tenía al instante y lo pide de nuevo.
      final antes = pedidas.length;
      await tester.tap(find.byKey(const ValueKey('egr_seg_por_aprobar')));
      await tester.pump();
      expect(find.byKey(const ValueKey('egr_fila_41')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(pedidas.length, antes + 1);
    });

    testWidgets('quien solo los ve (sin el permiso): sabe quién aprueba, y la hoja no ofrece decidir', (tester) async {
      await abrir(
        tester,
        apiCon(listas: {
          'por_aprobar': listaJson(puedeAprobar: false, egresos: [egJson(id: 41, puedeDecidir: false)]),
        }),
      );
      expect(find.text('Tú los ves; aprueban María, Fabiola o Henry.'), findsOneWidget);
      expect(find.text('egreso espera aprobación'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('egr_fila_41')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_41')), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_hoja_aprobar')), findsNothing);
      expect(find.byKey(const ValueKey('egr_hoja_rechazar')), findsNothing);
    });

    testWidgets('nada por aprobar: lo dice, con los aprobados de hoy', (tester) async {
      await abrir(tester, apiCon(listas: {'por_aprobar': listaJson(egresos: [], porAprobar: 0, aprobadosHoy: 2)}));
      expect(find.byKey(const ValueKey('egr_vacio')), findsOneWidget);
      expect(find.text('Nada por aprobar'), findsOneWidget);
      expect(find.textContaining('Hoy se aprobaron 2.'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_pulso')), findsNothing, reason: 'un 0 grande no dice nada que el vacío no diga');
    });

    testWidgets('con muchos, el buscador: filtra sin acentos y, sin nada, lo dice y se borra', (tester) async {
      final muchos = [
        for (var i = 1; i <= 7; i++) egJson(id: 100 + i, descripcion: i == 3 ? 'Papelería y tóner' : 'Gasolina #$i', soportes: const []),
      ];
      await abrir(tester, apiCon(listas: {'por_aprobar': listaJson(egresos: muchos)}));
      expect(find.byKey(const ValueKey('egr_buscar')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('egr_buscar')), 'papeleria');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_fila_103')), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_fila_101')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('egr_buscar')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_sin_resultado')), findsOneWidget);
      await tester.tap(find.text('Borrar la búsqueda'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_fila_101')), findsOneWidget);
    });

    testWidgets('si no carga: el error con «Reintentar»', (tester) async {
      await abrir(tester, apiCon(estadoGet: 500));
      expect(find.byKey(const ValueKey('egr_error')), findsOneWidget);
      expect(find.text('El servidor tuvo un problema.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });

    testWidgets('el tope: si hay más de los que llegan, lo dice', (tester) async {
      await abrir(tester, apiCon(listas: {'por_aprobar': listaJson(hayMas: true, porAprobar: 340)}));
      expect(find.text('Se ven los 300 primeros. Busca para encontrar otro.'), findsOneWidget);
    });

    testWidgets('aprobar desde la hoja con observación opcional y botón Comentar', (tester) async {
      await abrir(
        tester,
        apiCon(post: (r) {
          final a = aprJson('aprobado', por: 'María Figueroa', cuando: '20/11/2026 3:20 pm', nota: campos(r)['nota'] ?? '');
          return respuestaJson({
            'ok': true,
            'msg': 'Listo: el egreso #41 quedó aprobado.',
            'egreso': {'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': false, 'es_mio': false},
          });
        }),
      );
      await tester.tap(find.byKey(const ValueKey('egr_fila_41')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_hoja_comentar')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('egr_hoja_nota_aprobar')), 'Verificado con factura');
      await tester.tap(find.byKey(const ValueKey('egr_hoja_aprobar')));
      await tester.pumpAndSettle();
      final post = pedidas.last;
      expect(post.url.path, endsWith('/egresos/41/aprobar'));
      expect(campos(post)['nota'], 'Verificado con factura');
      expect(EstadosEgresos.de(41)!.aprobacion!.nota, 'Verificado con factura');
    });
  });

  group('La franja de las fichas del chat', () {
    late List<http.Request> pedidas;

    Api apiCon(Map<String, dynamic> Function(List<String> ids) estados, {http.Response Function(http.Request r)? post}) {
      pedidas = [];
      return Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return post!(r);
        return respuestaJson({'ok': true, 'egresos': estados((r.url.queryParameters['ids'] ?? '').split(','))});
      }));
    }

    Map<String, dynamic> est(String estado, {bool decide = false, String por = '', String cuando = '', String nota = ''}) {
      final a = aprJson(estado, por: por, cuando: cuando, nota: nota);
      return {'aprobacion': a, 'texto': textoDe(a), 'puede_decidir': decide, 'es_mio': false};
    }

    FichaAccion movimiento({int id = 102417, String tipo = 'Egreso', bool eliminado = false}) => FichaAccion.fromJson({
          'clave': 'gasto',
          'entidad_tipo': 'gasto',
          'entidad_id': id,
          'snapshot': {
            'formato': 'movimiento',
            'id': id,
            'tipo': tipo,
            'entra': tipo == 'Ingreso',
            'eliminado': eliminado,
            'evento': 'por_aprobar',
            'titulo': 'Egreso por aprobar',
            'emoji': '⏳',
            'color_cab': '#b45309',
            'fecha': '20/11/2026',
            'descripcion': 'Suministro de Combustible Hilux 58 Lts',
            'monto': r'Bs 26.278,60 ($ 29,65)',
            'registro': 'Deimar Meneses',
            'link': '/gastos/egresos-por-aprobar',
          },
        });

    Future<void> pintar(WidgetTester tester, Api api, List<FichaAccion> fichas) async {
      telefonoAlto(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [for (final f in fichas) TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api, mensajeId: 5, miId: 3))]),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    testWidgets('la del movimiento: su estado de hoy y, a quien aprueba, «✓ Aprobar», que la deja aprobada', (tester) async {
      final api = apiCon(
        (ids) => {for (final id in ids) id: est('por_aprobar', decide: true)},
        post: (r) => respuestaJson({
          'ok': true,
          'msg': 'Listo: el egreso #102417 quedó aprobado.',
          'egreso': est('aprobado', por: 'María Figueroa', cuando: '20/11/2026 3:10 pm'),
        }),
      );
      await pintar(tester, api, [movimiento()]);
      expect(pedidas.single.url.path, endsWith('/egresos/estados'));
      expect(pedidas.single.url.queryParameters['ids'], '102417');
      expect(find.text('⏳ EGRESO POR APROBAR'), findsOneWidget);
      expect(find.textContaining('Revisa el soporte y decide.'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_rechazar_102417')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('egr_aprobar_102417')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/egresos/102417/aprobar'));
      expect(find.textContaining('Aprobado por María Figueroa'), findsOneWidget);
      expect(find.textContaining('20/11/2026 3:10 pm'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_aprobar_102417')), findsNothing, reason: 'decidido, sin botones');
      expect(find.text('✅ Listo: el egreso #102417 quedó aprobado.'), findsOneWidget);
    });

    testWidgets('rechazar en la ficha: el motivo ahí mismo, corto no sale, y queda rechazado con él', (tester) async {
      final api = apiCon(
        (ids) => {for (final id in ids) id: est('por_aprobar', decide: true)},
        post: (r) => respuestaJson({
          'ok': true,
          'msg': 'Listo: el egreso #102417 quedó rechazado y se le avisó a quien lo registró.',
          'egreso': est('rechazado', por: 'María Figueroa', cuando: '20/11/2026 3:12 pm', nota: campos(r)['motivo'] ?? ''),
        }),
      );
      await pintar(tester, api, [movimiento()]);
      await tester.tap(find.byKey(const ValueKey('egr_rechazar_102417')));
      await tester.pumpAndSettle();
      expect(find.text('Por qué no se aprueba'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('egr_motivo_102417')), 'mal');
      await tester.tap(find.byKey(const ValueKey('egr_confirmar_102417')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('egr_error')), findsOneWidget);
      expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
      await tester.enterText(find.byKey(const ValueKey('egr_motivo_102417')), 'El monto no coincide');
      await tester.tap(find.byKey(const ValueKey('egr_confirmar_102417')));
      await tester.pumpAndSettle();
      expect(campos(pedidas.last)['motivo'], 'El monto no coincide');
      expect(find.textContaining('Rechazado por María Figueroa'), findsOneWidget);
      expect(find.textContaining('«El monto no coincide» · 20/11/2026 3:12 pm'), findsOneWidget);
      expect(find.text('Por qué no se aprueba'), findsNothing);
    });

    testWidgets('quien no aprueba ve el estado sin botones; lo que no puede ver no se pinta', (tester) async {
      final api = apiCon((ids) => {'102417': est('por_aprobar')});
      await pintar(tester, api, [movimiento(), movimiento(id: 9)]);
      expect(pedidas, hasLength(1), reason: 'las dos fichas, en una sola petición');
      expect(pedidas.single.url.queryParameters['ids']!.split(',').toSet(), {'102417', '9'});
      expect(find.textContaining('Lo aprueban María, Fabiola o Henry.'), findsOneWidget);
      expect(find.byKey(const ValueKey('egr_franja_9')), findsNothing, reason: 'no vino: no la ve');
      expect(find.byKey(const ValueKey('egr_aprobar_102417')), findsNothing);
    });

    testWidgets('un ingreso o un egreso eliminado no piden su aprobación', (tester) async {
      final api = apiCon((ids) => {for (final id in ids) id: est('por_aprobar', decide: true)});
      await pintar(tester, api, [movimiento(tipo: 'Ingreso'), movimiento(id: 8, eliminado: true)]);
      expect(pedidas, isEmpty);
      expect(find.textContaining('Por aprobar'), findsNothing);
    });

    testWidgets('el trámite «egreso» del chat: la aprobación de su egreso, por su número, y admite comentarios', (tester) async {
      final api = apiCon((ids) => {for (final id in ids) id: est('aprobado', por: 'Henry Maurera', cuando: '20/11/2026 11:00 am', nota: 'Aprobado OK')});
      final tramite = FichaAccion.fromJson({
        'clave': 'egreso',
        'entidad_tipo': 'egreso',
        'entidad_id': 77,
        'snapshot': {'descripcion': 'Compra de agua', 'total_bs': '1200,00', 'aprobacion': 'por_aprobar'},
      });
      final com = comentariosDe(tramite);
      expect(com, isNotNull);
      expect(com!.tipo, 'gasto');
      expect(com.id, 77);
      await pintar(tester, api, [tramite]);
      expect(pedidas.single.url.queryParameters['ids'], '77');
      expect(find.textContaining('Aprobado por Henry Maurera'), findsOneWidget);
      expect(find.textContaining('«Aprobado OK» · 20/11/2026 11:00 am'), findsOneWidget);
    });

    testWidgets('aprobar desde la franja del chat envía observación opcional y la muestra', (tester) async {
      final api = apiCon(
        (ids) => {for (final id in ids) id: est('por_aprobar', decide: true)},
        post: (r) => respuestaJson({
          'ok': true,
          'msg': 'Listo: el egreso #102417 quedó aprobado.',
          'egreso': est('aprobado', por: 'María Figueroa', cuando: '20/11/2026 3:25 pm', nota: campos(r)['nota'] ?? ''),
        }),
      );
      await pintar(tester, api, [movimiento()]);
      await tester.enterText(find.byKey(const ValueKey('egr_nota_aprobar_102417')), 'Aprobado con soporte');
      await tester.tap(find.byKey(const ValueKey('egr_aprobar_102417')));
      await tester.pumpAndSettle();
      expect(campos(pedidas.last)['nota'], 'Aprobado con soporte');
      expect(find.textContaining('«Aprobado con soporte» · 20/11/2026 3:25 pm'), findsOneWidget);
    });
  });
}
