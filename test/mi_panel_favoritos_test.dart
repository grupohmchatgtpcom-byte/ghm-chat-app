import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

class _ObservadorRutas extends NavigatorObserver {
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushes++;
    super.didPush(route, previousRoute);
  }
}

Map<String, dynamic> _arranqueAdminJson({int uid = 77}) => {
      'ok': true,
      'usuario': {'id': uid, 'username': 'jesus', 'nombre': 'Jesús Ruiz'},
      'perfil': {'iniciales': 'JR', 'color': '#1D4ED8', 'rol': 'Admin'},
      'permisos': {
        'admin': true,
        'administrar': true,
        'crear_grupo': true,
        'crear_privado': true,
        'enviar_archivos': true,
        'gestionar_grupos': true,
        'gestiona_asistencia': true,
      },
      'herramientas_propias': [],
      'tiempo_real': null,
      'servidor': {'ahora': '2026-12-19 16:00:00', 'zona': 'America/Caracas', 'capacidades': []},
      'cuenta': {'puede_cambiar': true},
      'tecno': {
        'es_vendedor': false,
        'puede_panel': true,
        'ocultar_sistema': false,
        'secciones': {'ventas': true, 'comisiones': true, 'catalogo': true, 'estadisticas': true},
      },
    };

Map<String, dynamic> _panelDatosJson({List<String> favoritos = const []}) => {
      'ok': true,
      'favoritos': favoritos,
      'puede_metas': true,
      'puede_solicitar': true,
      'puede_presupuestar': true,
      'meta_tienda_franja': false,
      'tecno_solo': false,
      'tecno_resumen': {
        'kpis': {'ventas_netas': 1800.0, 'comision_ganada': 95.0, 'facturas_total': 6},
      },
      'conv_propia': 12,
      'pasos': {},
      'proceso_por_hacer': 3,
      'por_hacer_pasos': {},
      'estados_pedido': {},
      'periodos_pedido': {},
      'datos': {
        'secciones': {
          'asistencias': true,
          'observaciones': true,
          'verificacion_pagos_tienda': true,
          'conteo': true,
          'pedidos': true,
        },
        'pedidos': [],
        'filtros': {},
        'solicitudes': [],
        'presupuestos': [],
        'descuentos': [],
        'asistencias': {'por_revisar': 2, 'llegadas_txt': '14 hoy', 'linea': 'Todo al día'},
        'mi_aviso': null,
      },
      'verificacion_pagos_tienda_resumen': {
        'pendientes': 1,
        'pendientes_usd': 420.0,
        'pendientes_txt': '\$420,00',
        'verificados': 0,
        'procesados': 2,
        'total': 3,
      },
      'inventario_por_hacer': {'conteo': 1},
    };

void main() {
  test('normalizarFavoritosMiPanel conserva orden, deduplica y homologa alias web', () {
    final res = normalizarFavoritosMiPanel([
      '  TECNO_ADMIN ',
      'asis',
      'revision',
      'asistencias',
      'flujo_caja',
      'invalido con espacios',
      '',
    ]);
    expect(res, ['tecno_admin', 'asistencias', 'revision_gratis', 'flujo_caja']);

    final p = MiPanel.fromJson(_panelDatosJson(favoritos: ['metas', 'tecno_admin', 'asis']));
    expect(p.favoritos, ['metas', 'tecno_admin', 'asistencias']);
  });

  test('normalizarBusquedaMiPanel ignora mayúsculas, tildes y espacios múltiples', () {
    expect(normalizarBusquedaMiPanel('  CÁMARAS   Verificación   Ñandú '), 'camaras verificacion nandu');
  });

  testWidgets('MiPanelPantalla fija FAVORITOS arriba sin duplicar, filtra por sinónimos y sincroniza estrella sin navegar',
      (tester) async {
    List<String> favoritosRemotos = ['verificacion_pagos_tienda', 'tecno_admin'];
    List<String>? ultimoPostFavoritos;

    final mock = MockClient((req) async {
      if (req.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson(_panelDatosJson(favoritos: favoritosRemotos));
      }
      if (req.url.path.endsWith('/mi-panel/favoritos') && req.method == 'POST') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        ultimoPostFavoritos = (body['favoritos'] as List).cast<String>();
        favoritosRemotos = List<String>.from(ultimoPostFavoritos!);
        return respuestaJson({'ok': true, 'success': true, 'favoritos': favoritosRemotos});
      }
      return respuestaJson({'ok': true});
    });

    final local = AlmacenEnMemoria();
    final api = Api(cliente: mock)..token = 'tok-fav';
    final estado = AppEstado(api: api, almacen: AlmacenFalso('tok-fav'), local: local)
      ..arranque = Arranque.fromJson(_arranqueAdminJson(uid: 77))
      ..fase = Fase.lista;
    final observador = _ObservadorRutas();

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: estado,
        child: MaterialApp(
          navigatorObservers: [observador],
          home: const MiPanelPantalla(vez: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 7 tarjetas totales: metas, tecno_admin, asistencias, observaciones, verificacion_pagos_tienda, pedidos, conteo.
    expect(find.text('Todas (7)'), findsOneWidget);
    expect(find.text('★ Favoritos (2)'), findsOneWidget);
    expect(find.text('★ FAVORITOS'), findsOneWidget);
    expect(find.text('Fijados arriba'), findsOneWidget);
    expect(find.text('TODAS LAS OPCIONES'), findsOneWidget);

    // No se duplican las tarjetas fijadas en Favoritos dentro de Todas las opciones.
    expect(find.byKey(const ValueKey('mipanel_card_verificacion_pagos_tienda')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_tecno_admin')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_asistencias')), findsOneWidget);

    // El orden respeta ['verificacion_pagos_tienda', 'tecno_admin']: verificacion_pagos_tienda aparece a la izquierda/arriba.
    final posVpt = tester.getTopLeft(find.byKey(const ValueKey('mipanel_card_verificacion_pagos_tienda')));
    final posTecno = tester.getTopLeft(find.byKey(const ValueKey('mipanel_card_tecno_admin')));
    final posAsis = tester.getTopLeft(find.byKey(const ValueKey('mipanel_card_asistencias')));
    expect(posVpt.dx, lessThan(posTecno.dx));
    expect(posVpt.dy, lessThan(posAsis.dy));

    // Tocar la estrella de Asistencias SOLO alterna favorito (no abre la pantalla de Asistencias).
    final starAsis = find.byKey(const ValueKey('fav_star_asistencias'));
    await tester.ensureVisible(starAsis);
    await tester.pumpAndSettle();
    await tester.tap(starAsis);
    await tester.pumpAndSettle();

    expect(observador.pushes, 0);
    expect(ultimoPostFavoritos, ['verificacion_pagos_tienda', 'tecno_admin', 'asistencias']);
    expect(find.text('★ Favoritos (3)'), findsOneWidget);
    expect(
      jsonDecode((await local.leer('u77_mipanel_favoritos'))!),
      ['verificacion_pagos_tienda', 'tecno_admin', 'asistencias'],
    );

    // Filtrado instantáneo por sinónimos sin importar acentos/mayúsculas.
    final input = find.byKey(const ValueKey('mipanel_buscador_input'));
    await tester.enterText(input, 'CÁMARAS ezviz');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_tecno_admin')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_asistencias')), findsNothing);

    await tester.enterText(input, 'banesco cxc');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_verificacion_pagos_tienda')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_tecno_admin')), findsNothing);

    await tester.enterText(input, 'sugerencias');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_observaciones')), findsOneWidget);

    await tester.enterText(input, 'rrhh');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_asistencias')), findsOneWidget);

    await tester.enterText(input, 'inventario');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_conteo')), findsOneWidget);

    // Botón ✕ limpia la búsqueda.
    await tester.tap(find.byKey(const ValueKey('mipanel_buscador_limpiar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_observaciones')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_tecno_admin')), findsOneWidget);

    // Chip ★ Favoritos (3) muestra únicamente las fijadas.
    await tester.tap(find.byKey(const ValueKey('mipanel_chip_favoritos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mipanel_card_asistencias')), findsOneWidget);
    expect(find.byKey(const ValueKey('mipanel_card_observaciones')), findsNothing);
  });
}
