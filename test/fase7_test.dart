import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/fichas.dart' show pasosPedido;
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/metas.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:chat_ghm/pantallas/proceso.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

/// `mi-panel/datos`, como lo arma `MiPanelAppController::datos`.
Map<String, dynamic> panelJson({bool equipo = false}) => {
      'ok': true,
      'datos': {
        'secciones': {'metas': true, 'pedidos': true, 'solicitudes': true, 'presupuestos': false, 'descuentos': true, 'asistencias': false, 'proceso': true},
        'pedidos': [
          {
            'id': 77,
            'folio': 'PED-0077',
            'cliente': 'Ferretería El Tornillo',
            'vendedor': 'Ana Pérez',
            'total': 150.5,
            'fecha': '2026-10-22',
            'hace': 'Hoy',
            'estado': 'pending_auth',
            'estado_label': 'Solicitado',
            'paso': 1,
            'denegado': false,
          },
        ],
        'filtros': equipo
            ? {
                'equipo': true,
                'bandeja': false,
                'admin': false,
                'alcance': 'equipo',
                'estado': 'por_autorizar',
                'periodo': '30d',
                'vendedor': 0,
                'vendedores': {'5': 'Ana Pérez', '9': 'Luis Gómez'},
                'por_autorizar': 2,
                'pasos': [],
                'paso': 'todos',
                'por_paso': [],
                'por_hacer': 0,
                'conteos': {'por_autorizar': 2, 'en_proceso': 5, 'todos': 9},
              }
            : {'equipo': false, 'bandeja': false, 'pasos': [], 'alcance': 'mios', 'estado': 'todos', 'periodo': 'todo', 'vendedor': 0, 'paso': 'todos', 'por_autorizar': 0, 'por_hacer': 0},
        'solicitudes': [
          {'id': 14, 'titulo': 'Repuestos del camión', 'proveedor': 'Repuestos Oriente', 'total': 120, 'estado': 'solicitado', 'estado_label': 'Solicitado', 'fecha': '2026-10-21'},
        ],
        'presupuestos': [],
        'descuentos': [
          {'id': 3, 'aprobador': 'Marcos', 'descuento_1': 5, 'descuento_2': 7.5, 'cuando': '2026-10-21 10:00', 'factura': 'F-100', 'estado': 'usada'},
        ],
        'asistencias': null,
        'mi_aviso': null,
      },
      'conv_propia': 40,
      'tope': 25,
      'pasos': {
        '1': {'label': 'Solicitado'},
        '2': {'label': 'Autorizado'},
        '3': {'label': 'Facturado'},
        '4': {'label': 'Apartado'},
        '5': {'label': 'Verificado'},
        '6': {'label': 'En ruta'},
        '7': {'label': 'Entregado'},
      },
      'puede_solicitar': true,
      'puede_presupuestar': false,
      'puede_metas': true,
      'proceso_por_hacer': 4,
      'por_hacer_pasos': {'pending_auth': 'Por autorizar', 'ordered': 'Por facturar'},
      'estados_pedido': {
        'por_autorizar': {'label': 'Por autorizar'},
        'en_proceso': {'label': 'En proceso'},
        'todos': {'label': 'Todos'},
      },
      'periodos_pedido': {'30d': 'Últimos 30 días', '3m': 'Últimos 3 meses', 'todo': 'Todo'},
    };

AppEstado appCon(Api api) => AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
  ..arranque = Arranque.fromJson({
    'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
    'permisos': {},
    'herramientas_propias': [],
  });

void main() {
  test('Mi panel se lee como lo manda el servidor', () {
    final p = MiPanel.fromJson(panelJson(equipo: true));
    expect(p.ve('pedidos'), isTrue);
    expect(p.ve('presupuestos'), isFalse);
    expect(p.pedidos.single.folio, 'PED-0077');
    expect(p.pasos[3], 'Facturado');
    expect(p.alcance, 'equipo');
    expect(p.porAutorizar, 2);
    expect(p.vendedores, {5: 'Ana Pérez', 9: 'Luis Gómez'});
    expect(p.conteos['en_proceso'], 5);
    expect(p.estados['por_autorizar'], 'Por autorizar');
    expect(p.periodos.keys.first, '30d');
    expect(p.convPropia, 40);
    expect(p.descuentos.single.descuento2, 7.5);
    expect(p.solicitudes.single.estado, 'solicitado');
  });

  testWidgets('el inicio: un botón por cada cosa que su rol deja ver, con su número', (tester) async {
    final api = Api(cliente: MockClient((r) async => respuestaJson(panelJson())));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: appCon(api), child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget, reason: '«Hola, Ana»');
    expect(find.text('Metas y logros'), findsOneWidget);
    expect(find.text('Mis pedidos'), findsOneWidget);
    expect(find.text('Solicitudes de pago'), findsOneWidget);
    expect(find.text('Presupuestos'), findsNothing, reason: 'su rol no lo deja ver');
    expect(find.text('Solicitudes de descuento'), findsOneWidget);
    expect(find.text('Proceso de facturación'), findsOneWidget);
    expect(find.text('4'), findsOneWidget, reason: 'lo que espera sus pasos en el proceso');
  });

  testWidgets('«Observaciones» en el inicio: sus pendientes y, en rojo, las de prioridad alta (0.9.45)', (tester) async {
    final j = panelJson();
    final datos = j['datos'] as Map<String, dynamic>;
    datos['secciones'] = {...(datos['secciones'] as Map<String, dynamic>), 'observaciones': true};
    j['observaciones_resumen'] = {'pendientes': 12, 'alta': 2};
    final api = Api(cliente: MockClient((r) async => respuestaJson(j)));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: appCon(api), child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Observaciones'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('2 altas'), findsOneWidget);
  });

  testWidgets('«Material de marketing» en el inicio: lo que toca publicar hoy (0.9.45)', (tester) async {
    final j = panelJson();
    final datos = j['datos'] as Map<String, dynamic>;
    datos['secciones'] = {...(datos['secciones'] as Map<String, dynamic>), 'marketing': true};
    j['marketing_hoy'] = 3;
    final api = Api(cliente: MockClient((r) async => respuestaJson(j)));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: appCon(api), child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Material de marketing'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('para hoy'), findsOneWidget);
  });

  testWidgets('«Egresos por aprobar» en el inicio: los que esperan y la píldora ámbar, solo a quien aprueba (0.9.45)', (tester) async {
    final j = panelJson();
    final datos = j['datos'] as Map<String, dynamic>;
    datos['secciones'] = {...(datos['secciones'] as Map<String, dynamic>), 'egresos': true};
    j['egresos_por_aprobar'] = 6;
    final api = Api(cliente: MockClient((r) async => respuestaJson(j)));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: appCon(api), child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Egresos por aprobar'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    final pastilla = tester.widget<Text>(find.text('por aprobar'));
    expect(pastilla.style?.color, const Color(0xFFB45309), reason: 'en ámbar, como la web: espera la decisión de quien mira');
    expect(find.text('💸'), findsOneWidget);
  });

  testWidgets('«Egresos por aprobar» no sale sin su sección (quien no aprueba, o un servidor sin la aprobación)', (tester) async {
    final j = panelJson();
    j['egresos_por_aprobar'] = 6;
    final api = Api(cliente: MockClient((r) async => respuestaJson(j)));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: appCon(api), child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Egresos por aprobar'), findsNothing);
  });

  testWidgets('los pedidos del equipo: los filtros piden la lista de nuevo conservando lo demás', (tester) async {
    final pedidas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r.url);
      return respuestaJson(panelJson(equipo: true));
    }));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: appCon(api),
      child: MaterialApp(home: PedidosDelPanelPantalla(api: api, inicial: MiPanel.fromJson(panelJson(equipo: true)))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Míos'), findsOneWidget);
    expect(find.text('Mi equipo'), findsOneWidget);
    expect(find.text('Por autorizar  2'), findsOneWidget);
    expect(find.text('PED-0077'), findsOneWidget);
    // En «Mi equipo» se dice de quién es: el nombre en su pastilla, con el icono de persona (3 nov 2026, «que se
    // resalte más»). Se busca DENTRO de la pastilla: el desplegable de vendedores también lleva «Ana Pérez».
    final pastilla = find.ancestor(of: find.byIcon(Icons.person_outline_rounded), matching: find.byType(Row));
    expect(pastilla, findsWidgets, reason: 'en «Mi equipo» se dice de quién es');
    expect(find.descendant(of: pastilla.first, matching: find.text('Ana Pérez')), findsOneWidget);

    await tester.tap(find.text('En proceso  5'));
    await tester.pumpAndSettle();
    final ultima = pedidas.lastWhere((u) => u.path.endsWith('/mi-panel/datos'));
    expect(ultima.queryParameters['estado'], 'en_proceso');
    expect(ultima.queryParameters['alcance'], 'equipo');
    expect(ultima.queryParameters['periodo'], '30d');
  });

  testWidgets('un pedido finalizado sale con todos sus pasos en verde; a medias, en azul', (tester) async {
    bool verde(Widget w) => w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == verdePedido;

    // Ocho pasos desde el 7 nov 2026 (la verificación de negociación es el tercero).
    // Cada círculo con su número, también los hechos (20 nov 2026): lo hecho lo dice el color.
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LineaDePasos(paso: 8, denegado: false))));
    for (var n = 1; n <= 8; n++) {
      expect(find.text('$n'), findsOneWidget, reason: 'el paso $n, con su número aunque ya esté hecho');
    }
    expect(find.text('✓'), findsNothing);
    expect(find.byWidgetPredicate(verde), findsNWidgets(8));

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LineaDePasos(paso: 7, denegado: false))));
    expect(find.text('1'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('✓'), findsNothing);
    expect(find.byWidgetPredicate(verde), findsNothing);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LineaDePasos(paso: 8, denegado: true))));
    expect(find.byWidgetPredicate(verde), findsNothing, reason: 'denegado no es finalizado');
  });

  testWidgets('los nombres de los pasos no se pegan: uno arriba y otro abajo, a 360 dp', (tester) async {
    // El ancho de la ficha del pedido en un teléfono de 360 dp (18 de margen a cada lado).
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 324, child: LineaDePasos(paso: 8, denegado: false)))),
    ));
    expect(tester.takeException(), isNull);
    final cajas = [for (var n = 1; n <= 8; n++) tester.getRect(find.byKey(ValueKey('paso_nombre_$n')))];
    for (var i = 0; i < 8; i++) {
      for (var j = i + 1; j < 8; j++) {
        expect(cajas[i].overlaps(cajas[j]), isFalse, reason: '«${pasosPedido[i]}» y «${pasosPedido[j]}» se tocan');
      }
    }
    expect(cajas[1].top, greaterThan(cajas[0].bottom - 1), reason: 'los pares van en el segundo renglón');
    for (var i = 0; i < 8; i++) {
      final circulo = tester.getCenter(find.text('${i + 1}'));
      expect((cajas[i].center.dx - circulo.dx).abs(), lessThan(1), reason: 'cada nombre, centrado bajo su círculo');
    }
  });

  testWidgets('el número de comentarios sale en la esquina de la ficha', (tester) async {
    var conteo = 12;
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/avisos/mios/pedido')) {
        return respuestaJson({
          'ok': true,
          'ids': [77],
          'conteos': {'77': conteo},
          'sin_leer': {'77': 1},
          'autores': {},
        });
      }
      return respuestaJson(panelJson(equipo: true));
    }));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: appCon(api),
      child: MaterialApp(home: PedidosDelPanelPantalla(api: api, inicial: MiPanel.fromJson(panelJson(equipo: true)))),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('12'), findsOneWidget);
    expect(find.text('💬 1 nuevo'), findsOneWidget, reason: 'el botón sigue diciendo lo nuevo');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('las solicitudes de pago con su sello y el enlace al sistema', (tester) async {
    final p = MiPanel.fromJson(panelJson());
    await tester.pumpWidget(MaterialApp(
      home: DocumentosDelPanelPantalla(titulo: 'Solicitudes de pago', documentos: p.solicitudes, vacio: 'Nada', enlace: ('💰 Ir a Solicitudes de pago', '/gastos/solicitudes-pago')),
    ));
    expect(find.text('Repuestos del camión'), findsOneWidget);
    expect(find.text('\$120,00'), findsOneWidget);
    expect(find.text('Solicitado'), findsOneWidget);
    expect(find.text('💰 Ir a Solicitudes de pago'), findsOneWidget);
  });

  testWidgets('metas y logros: el anillo, las ventas y el ranking', (tester) async {
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/metas/inicio')) {
        return respuestaJson({
          'ok': true,
          'periodos': [
            {'clave': '2026-11-20', 'nombre': '21 oct – 20 nov 2026'},
          ],
          'opciones': [
            {'id': 3, 'nombre': 'Ana Pérez'},
          ],
          'inicial': 3,
          'yo': 3,
        });
      }
      if (r.url.queryParameters['seccion'] == 'comisiones') {
        return respuestaJson({'success': true, 'tiene': false, 'periodo': {'en_curso': true, 'hasta': '2026-11-20'}});
      }
      return respuestaJson({
        'success': true,
        'yo': 3,
        'de_todos': false,
        'vendedor': {'id': 3, 'nombre': 'Ana Pérez'},
        'periodo': {'clave': '2026-11-20', 'nombre': '21 oct – 20 nov 2026', 'en_curso': true, 'dias': 2, 'dias_periodo': 31, 'ritmo_pct': 6.5, 'anterior': '21 sep – 20 oct 2026'},
        'kpis': {
          'ventas_usd': 1234.5,
          'ventas_antes_usd': 900,
          'variacion_pct': 37.2,
          'facturas': 12,
          'ticket_usd': 102.9,
          'clientes': 8,
          'clientes_nuevos': 1,
          'foco_usd': 600,
          'participacion_pct': 48.6,
          'cobertura': {'vendidos': 3, 'total': 5, 'pct': 60, 'de_metas': true},
        },
        'metas': {'meta': 100, 'cumplido': 45, 'vendido': 50, 'pct': 45, 'productos': []},
        'ranking': [
          {'id': 3, 'nombre': 'Ana Pérez', 'usd': 1234.5, 'facturas': 12, 'meta': 100, 'cumplido': 45, 'vendido': 50, 'pct': 45, 'posicion': 1},
        ],
        'top': [],
        'top_equipo': [],
        'clientes_nuevos': [
          {'nombre': 'Inversiones Delta', 'fecha': '21/10', 'usd': 300},
        ],
      });
    }));
    await tester.pumpWidget(MaterialApp(home: MetasPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('\$1.235'), findsWidgets, reason: 'desde mil, sin decimales');
    expect(find.text('▲ +37,2 % vs período anterior'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Inversiones Delta'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Inversiones Delta'), findsOneWidget);
  });

  testWidgets('el proceso: los cinco pasos y, dentro, el botón del paso de cada pedido', (tester) async {
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/proceso/inicio')) {
        return respuestaJson({
          'ok': true,
          'pasos': [
            {'clave': 'solicitados', 'titulo': 'Solicitados', 'ico': '📝', 'fondo': '#ede9fe', 'tono': '#6d28d9', 'ayuda': 'Pedidos que esperan aprobación', 'vistas': [{'clave': 'por_aprobar', 'nombre': 'Por aprobar', 'hecho': false}]},
            {'clave': 'facturacion', 'titulo': 'Facturación', 'ico': '🧾', 'fondo': '#dcfce7', 'tono': '#15803d', 'ayuda': 'Aprobados, listos para facturar', 'vistas': [{'clave': 'por_facturar', 'nombre': 'Por facturar', 'hecho': false}]},
            {
              'clave': 'predespacho',
              'titulo': 'Predespacho',
              'ico': '📦',
              'fondo': '#fef3c7',
              'tono': '#b45309',
              'ayuda': 'El almacén aparta y fotografía',
              'vistas': [
                {'clave': 'por_preparar', 'nombre': 'Por preparar', 'hecho': false},
                {'clave': 'devueltos', 'nombre': 'Devueltos', 'hecho': false},
                {'clave': 'listos', 'nombre': 'Listos', 'hecho': true},
              ],
            },
            {'clave': 'verificacion', 'titulo': 'Verificación', 'ico': '🔍', 'fondo': '#dbeafe', 'tono': '#1d4ed8', 'ayuda': 'Logística revisa', 'vistas': [{'clave': 'por_verificar', 'nombre': 'Por verificar', 'hecho': false}]},
            {'clave': 'ruta', 'titulo': 'Ruta de entrega', 'ico': '🚚', 'fondo': '#ffe4e6', 'tono': '#be123c', 'ayuda': 'Chofer y entrega', 'vistas': [{'clave': 'por_asignar', 'nombre': 'Por asignar', 'hecho': false}]},
          ],
          'conteos': {
            'solicitados': {'por_aprobar': 0},
            'facturacion': {'por_facturar': 0},
            'predespacho': {'por_preparar': 7, 'devueltos': 1},
            'verificacion': {'por_verificar': 0},
            'ruta': {'por_asignar': 0},
          },
          'conv_propia': 40,
          'dias_hechos': 45,
          'max_fotos': 4,
          'periodos': [
            {'clave': 'todo', 'nombre': 'Todos'},
            {'clave': 'hoy', 'nombre': 'Hoy'},
          ],
        });
      }
      return respuestaJson({
        'success': true,
        'pedidos': [
          {
            'id': 77,
            'folio': 'PED-0077',
            'cliente': 'Ferretería El Tornillo',
            'vendedor': 'Ana Pérez',
            'total': 150.5,
            'fecha': '2026-10-22',
            'hace': 'Hoy',
            'estado': 'processed',
            'estado_label': 'Facturado',
            'paso': 3,
            'denegado': false,
            'tipo': null,
            'mora': false,
            'devuelto': null,
            'factura': 'F-0100',
            'fotos': {},
            'acciones': ['apartar'],
          },
        ],
        'desde': 0,
        'hay_mas': false,
        'conteos': {
          'predespacho': {'por_preparar': 7, 'devueltos': 1},
        },
        'conteos_vista': null,
      });
    }));
    await tester.pumpWidget(MaterialApp(home: ProcesoPantalla(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Predespacho'), findsOneWidget);
    expect(find.text('7'), findsOneWidget, reason: 'los que esperan en su primera vista');
    expect(find.text('↩ 1 devuelto'), findsOneWidget);

    await tester.tap(find.text('Predespacho'));
    await tester.pumpAndSettle();
    final datos = pedidas.lastWhere((r) => r.url.path.endsWith('/proceso/datos')).url.queryParameters;
    expect(datos['paso'], 'predespacho');
    expect(datos['vista'], 'por_preparar');
    expect(datos['periodo'], 'todo');
    expect(find.text('Por preparar · 7'), findsOneWidget);
    expect(find.text('Listos'), findsOneWidget, reason: 'lo ya hecho no lleva número');
    expect(find.text('PED-0077'), findsOneWidget);
    expect(find.text('📦 Preparar predespacho'), findsOneWidget);
    expect(find.text('🧾 F-0100'), findsOneWidget);
  });
}
