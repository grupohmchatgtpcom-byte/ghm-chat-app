import 'package:chat_ghm/api/almacen_local.dart' show AlmacenEnMemoria;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart' show AppEstado;
import 'package:chat_ghm/estado/bitacora_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart' show Arranque;
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/bitacora_vehiculos.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart' show MiPanelPantalla;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';
import 'bitacora_apoyo.dart';

// «Control diario de vehículo» como la bitácora del día (app 0.9.43, 18 nov 2026), contra lo que devuelven
// `HerramientasDiaAppController::checkinPanelInicio` y `CheckinDiarioController::bitacora` con el token
// (`VehiculosControlAppTest::test_averias_y_bitacora_con_el_token`, `BitacoraVehiculosTest`), y los números del botón de
// Mi panel (`MiPanelAppController`: `lavado_hoy`, `averias_abiertas`, `salidas_hoy`).

Future<void> _abrir(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

BitacoraEstado _estadoCon(Map<String, dynamic> bitacora, {Map<String, dynamic>? inicio}) =>
    BitacoraEstado(Api(), inicio ?? inicioDelPanel())..datos = bitacora;

void main() {
  group('el estado', () {
    test('la bitácora es de un servidor que trae `lavado` en el inicio, aunque sea false', () {
      expect(BitacoraEstado.esBitacora(inicioDelPanel()), isTrue);
      expect(BitacoraEstado.esBitacora(inicioDelPanel(lavado: false)), isTrue, reason: 'el servidor es nuevo; falta solo la tabla del lavado');
      expect(BitacoraEstado.esBitacora(inicioDelPanel(nuevo: false)), isFalse);
    });

    test('lo que falta HOY no va en rojo; un día pasado sí, y el lavado vencido y la avería que para el carro', () {
      final hoy = _estadoCon(bitacoraJson());
      final p = {for (final x in hoy.pendientes) x.clave: x};
      expect(p.keys, ['chequeo', 'lavado', 'averias', 'avisos']);
      expect((p['chequeo']!.numero, p['chequeo']!.titulo, p['chequeo']!.tono), ('2', 'carros sin chequeo', TonoControl.azul));
      expect(p['chequeo']!.detalle, '1 de 3 hechos');
      expect((p['lavado']!.numero, p['lavado']!.tono, p['lavado']!.detalle), ('2', TonoControl.rojo, '1 vencido · 1 lavándose'));
      expect((p['averias']!.numero, p['averias']!.tono, p['averias']!.detalle), ('2', TonoControl.rojo, '1 no debe salir'));
      expect((p['avisos']!.numero, p['avisos']!.tono, p['avisos']!.detalle), ('1', TonoControl.ambar, 'Toca para revisarlos'));

      final ayer = _estadoCon(bitacoraJson(fecha: '2026-11-17', sin: 1));
      final c = ayer.pendientes.first;
      expect((c.numero, c.titulo, c.tono, c.icono), ('1', 'no se hizo', TonoControl.rojo, 'alerta'));

      final calma = _estadoCon(bitacoraJson(
        sin: 0,
        hechos: 3,
        avisos: 0,
        lavado: {'total': 3, 'vencidos': 0, 'toca': 1, 'en_curso': 0, 'pronto': 0, 'al_dia': 2, 'por_lavar': 1},
        averias: {'total': 1, 'parado': 0, 'urgente': 0, 'leve': 1},
      ));
      final q = {for (final x in calma.pendientes) x.clave: x};
      expect((q['chequeo']!.numero, q['chequeo']!.titulo, q['chequeo']!.tono), ('', 'Todos con chequeo', TonoControl.verde));
      expect((q['lavado']!.tono, q['lavado']!.detalle), (TonoControl.ambar, 'le toca hoy'), reason: 'sin vencidos, ámbar');
      expect((q['averias']!.tono, q['averias']!.detalle), (TonoControl.azul, 'Pueden esperar'));
      expect((q['avisos']!.numero, q['avisos']!.tono), ('0', TonoControl.gris));
      expect(calma.pendientes.where((x) => x.tono == TonoControl.rojo), isEmpty);

      final domingo = _estadoCon(bitacoraJson(fecha: '2026-11-15', habil: false));
      expect((domingo.pendientes.first.titulo, domingo.pendientes.first.tono), ('Domingo', TonoControl.gris));
    });

    test('sin la tabla del lavado o de las averías, su botón no sale', () {
      final e = _estadoCon(bitacoraJson(), inicio: inicioDelPanel(lavado: false, averias: false));
      expect(e.pendientes.map((x) => x.clave), ['chequeo', 'avisos']);
    });

    test('el filtro por tipo: el lavado empezado es un lavado; con un solo tipo no hay chips', () {
      final e = _estadoCon(bitacoraJson());
      expect(e.chips.map((c) => c.clave), ['todo', 'chequeo', 'salida', 'lavado', 'averia', 'aviso']);
      expect(e.chips.firstWhere((c) => c.clave == 'lavado').n, 2);
      e.elegirFiltro('lavado');
      expect(e.eventosFiltrados.map((x) => x['tipo']), ['lavado', 'lavando']);
      e.elegirFiltro('salida');
      expect(e.eventosFiltrados.map((x) => x['id']), [21]);

      final solo = _estadoCon(bitacoraJson(eventos: [
        {...salidaJson(21), 'tipo': 'salida'},
      ]));
      expect(solo.chips, isEmpty);
    });

    test('‹ › nunca pasa de hoy', () async {
      final pedidas = <http.Request>[];
      final e = BitacoraEstado(apiDelPanel(pedidas), inicioDelPanel());
      await e.cargar();
      expect(e.puedeAvanzar, isFalse);
      await e.moverDia(1);
      expect(pedidasA(pedidas, 'bitacora'), hasLength(1), reason: 'mañana no se pide');
      await e.moverDia(-1);
      expect(pedidas.last.url.queryParameters['fecha'], '2026-11-17');
      expect(e.puedeAvanzar, isTrue);
      await e.irA(DateTime(2026, 12, 25));
      expect(pedidas.last.url.queryParameters['fecha'], hoyDePrueba, reason: 'un día que no ha llegado se queda en hoy');
    });
  });

  group('la entrada', () {
    testWidgets('con el servidor de antes abre las pestañas de siempre, sin pedir el inicio dos veces', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, ControlDiarioEntrada(api: apiDelPanel(pedidas, inicio: inicioDelPanel(nuevo: false))));
      expect(find.byKey(const ValueKey('cp_tab_dia')), findsOneWidget);
      expect(find.byKey(const ValueKey('cp_tab_checkins')), findsOneWidget);
      expect(pedidasA(pedidas, 'inicio'), hasLength(1));
      expect(pedidasA(pedidas, 'bitacora'), isEmpty);
      expect(pedidasA(pedidas, 'dia'), hasLength(1), reason: 'las pestañas abren en «El día», como antes');
      expect(tester.takeException(), isNull);
    });

    testWidgets('con el servidor nuevo abre la bitácora', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, ControlDiarioEntrada(api: apiDelPanel(pedidas)));
      expect(find.text('Lo que falta y lo que pasó en la flota'), findsOneWidget);
      expect(find.byKey(const ValueKey('cp_tab_dia')), findsNothing);
      expect(pedidasA(pedidas, 'inicio'), hasLength(1));
      expect(pedidasA(pedidas, 'bitacora').single.url.queryParameters['fecha'], hoyDePrueba);
      expect(pedidasA(pedidas, 'datos'), isEmpty, reason: 'el historial se pide al abrirlo');
      expect(tester.takeException(), isNull);
    });

    testWidgets('si el inicio falla, se reintenta', (tester) async {
      pantallaAlta(tester);
      var veces = 0;
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/inicio') && ++veces == 1) return respuestaJson({'ok': false, 'msg': 'No tienes permiso.'}, 403);
        return respuestaDelPanel(r);
      }));
      await _abrir(tester, ControlDiarioEntrada(api: api));
      expect(find.text('No tienes permiso.'), findsOneWidget);
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que falta y lo que pasó en la flota'), findsOneWidget);
    });
  });

  group('la portada', () {
    testWidgets('lo que falta, la línea del día con cada tipo, el filtro y el día con ‹ ›', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel(pedidas), inicio: inicioDelPanel()));

      expect(find.text('Falta hoy'), findsOneWidget);
      for (final k in ['chequeo', 'lavado', 'averias', 'avisos']) {
        expect(find.byKey(ValueKey('bt_falta_$k')), findsOneWidget);
      }
      expect(find.text('carros sin chequeo'), findsOneWidget);
      expect(find.text('averías abiertas'), findsOneWidget);
      expect(find.text('1 no debe salir'), findsOneWidget);
      expect(find.text('aviso por aprobar'), findsOneWidget);

      // Una entrada de cada tipo, con lo suyo.
      for (final k in ['bt_ev_lavado_31', 'bt_ev_lavando_32', 'bt_ev_salida_21', 'bt_ev_averia_501', 'bt_ev_aviso_9', 'bt_ev_chequeo_77']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Galpón de Maturín'), findsOneWidget, reason: 'la salida dice a dónde va');
      expect(find.text('Empezó a lavarse'), findsOneWidget);
      expect(find.text('Avería · El carro no debe salir'), findsOneWidget);
      expect(find.text('Aviso por aprobar'), findsOneWidget);
      expect(find.textContaining('1 cosa por revisar'), findsOneWidget);
      expect(find.textContaining('Tardó 45 min'), findsOneWidget);
      expect(find.text('10:45'), findsOneWidget, reason: 'la hora grande, y el am debajo');

      // El filtro por tipo.
      await tester.tap(find.byKey(const ValueKey('bt_filtro_salida')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bt_ev_salida_21')), findsOneWidget);
      expect(find.byKey(const ValueKey('bt_ev_chequeo_77')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('bt_filtro_todo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bt_ev_chequeo_77')), findsOneWidget);

      // ‹ › sin pasar de hoy.
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('bt_dia_despues'))).onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('bt_dia_antes')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['fecha'], '2026-11-17');
      expect(find.text('Ayer'), findsOneWidget);
      expect(find.text('Ese día'), findsOneWidget);
      expect(find.text('no se hicieron'), findsOneWidget, reason: 'un día pasado, «no se hicieron», en rojo');
      await tester.tap(find.byKey(const ValueKey('bt_dia_despues')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.queryParameters['fecha'], hoyDePrueba);
      expect(tester.widget<IconButton>(find.byKey(const ValueKey('bt_dia_despues'))).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('un día vacío lo dice, y sin la tabla del lavado no hay botón ni pantalla de lavado', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(
        tester,
        BitacoraVehiculosPantalla(
          api: apiDelPanel(pedidas, bitacora: (f) => bitacoraJson(fecha: f, eventos: const [], conLavado: false)),
          inicio: inicioDelPanel(lavado: false, salidas: false),
        ),
      );
      expect(find.text('Todavía no pasa nada hoy'), findsOneWidget);
      expect(find.byKey(const ValueKey('bt_falta_lavado')), findsNothing);
      expect(find.byKey(const ValueKey('bt_mas_salidas')), findsNothing, reason: 'sin la tabla de salidas no se ofrece');
      expect(find.byKey(const ValueKey('bt_mas_ranking')), findsOneWidget);
    });

    testWidgets('cada entrada abre lo suyo: el chequeo, la salida, el lavado y la avería', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel(pedidas), inicio: inicioDelPanel()));

      await tester.tap(find.byKey(const ValueKey('bt_ev_chequeo_77')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/77'));
      expect(find.text('⚠ 1 por revisar'), findsOneWidget);
      expect(find.text('Revisar el aceite mañana'), findsOneWidget);
      await cerrarArriba(tester);

      await tester.tap(find.byKey(const ValueKey('bt_ev_salida_21')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/salidas/21'));
      expect(find.text('A dónde va'), findsOneWidget);
      expect(find.byKey(const ValueKey('sv_det_foto_3')), findsOneWidget, reason: 'las 4 fotos de la salida');
      expect(find.text('Lleva repuestos'), findsWidgets);
      await cerrarArriba(tester);

      await tester.tap(find.byKey(const ValueKey('bt_ev_lavado_31')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/lavados/31'));
      expect(find.text('Antes y después'), findsOneWidget);
      expect(find.byKey(const ValueKey('lv_det_foto_7')), findsOneWidget, reason: 'las 8 fotos: antes y después de las 4 vistas');
      expect(find.text('Ana Gil lo empezó · Luis Mora lo terminó'), findsOneWidget);
      expect(find.text('10:45 am · tardó 45 min'), findsOneWidget);
      await cerrarArriba(tester);

      final antes = pedidasA(pedidas, 'bitacora').length;
      await tester.tap(find.byKey(const ValueKey('bt_ev_averia_501')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/averias/41'));
      expect(find.text('El seguimiento'), findsOneWidget);
      await cerrarArriba(tester);
      expect(pedidasA(pedidas, 'bitacora'), hasLength(antes), reason: 'sin cambios, no se vuelve a pedir');

      // El lavado empezado lleva a la pantalla de lavado.
      await tester.tap(find.byKey(const ValueKey('bt_ev_lavando_32')));
      await tester.pumpAndSettle();
      expect(find.text('Cada carro, cada 10 días'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('el aviso se aprueba desde su hoja y la bitácora se pone al día', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel(pedidas), inicio: inicioDelPanel()));
      final antes = pedidasA(pedidas, 'bitacora').length;

      await tester.tap(find.byKey(const ValueKey('bt_ev_aviso_9')));
      await tester.pumpAndSettle();
      expect(find.text('«En el taller»'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('bt_aviso_aprobar')));
      await tester.pumpAndSettle();
      final envio = pedidas.lastWhere((r) => r.method == 'POST');
      expect(envio.url.path, endsWith('/mi-panel/checkin-diario/avisos/9/resolver'));
      expect(envio.bodyFields['aprobar'], '1');
      expect(pedidasA(pedidas, 'bitacora').length, greaterThan(antes));
      expect(find.text('Aviso aprobado: ese día queda justificado.'), findsOneWidget);
    });

    testWidgets('sin el permiso de aprobar, la hoja del aviso no tiene botones', (tester) async {
      pantallaAlta(tester);
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel([]), inicio: inicioDelPanel(aprobar: false)));
      expect(find.text('Los aprueba Control de vehículos'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bt_ev_aviso_9')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bt_aviso_aprobar')), findsNothing);
    });

    testWidgets('los botones abren su pantalla: los avisos, el lavado y las averías; «Más», el historial y la plantilla', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel(pedidas), inicio: inicioDelPanel()));

      await tester.tap(find.byKey(const ValueKey('bt_falta_avisos')));
      await tester.pumpAndSettle();
      expect(find.text('De que no se pudo hacer el chequeo'), findsOneWidget, reason: 'la vista de avisos, sola');
      expect(find.byKey(const ValueKey('cp_tab_dia')), findsNothing, reason: 'sin la barra de pestañas');
      expect(find.byKey(const ValueKey('cd_aprobar_9')), findsOneWidget);
      final bitacoras = pedidasA(pedidas, 'bitacora').length;
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      expect(pedidasA(pedidas, 'bitacora').length, bitacoras + 1, reason: 'al volver, la bitácora se pone al día');

      await tester.tap(find.byKey(const ValueKey('bt_falta_lavado')));
      await tester.pumpAndSettle();
      expect(pedidasA(pedidas, 'lavados'), hasLength(1));
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('bt_falta_averias')));
      await tester.pumpAndSettle();
      expect(pedidasA(pedidas, 'averias').single.url.queryParameters['ver'], 'abiertas');
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      await tocarAbajo(tester, find.byKey(const ValueKey('bt_mas_historial')));
      expect(find.text('Historial de chequeos'), findsOneWidget);
      expect(pedidasA(pedidas, 'datos'), hasLength(1), reason: 'el historial se pide al abrirlo');
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();

      // El estado del panel sigue vivo al volver de una vista sola: la plantilla abre con sus preguntas.
      await tocarAbajo(tester, find.byKey(const ValueKey('bt_mas_plantilla')));
      expect(find.text('Plantilla del chequeo'), findsOneWidget);
      expect(find.text('Nivel de aceite'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('el chequeo del día', () {
    testWidgets('una fila por carro, lo que falta primero; cada carro se toca para actuar', (tester) async {
      pantallaAlta(tester);
      final pedidas = <http.Request>[];
      await _abrir(tester, BitacoraVehiculosPantalla(api: apiDelPanel(pedidas), inicio: inicioDelPanel()));
      await tester.tap(find.byKey(const ValueKey('bt_falta_chequeo')));
      await tester.pumpAndSettle();

      expect(find.text('Chequeo del día'), findsOneWidget);
      expect(pedidasA(pedidas, 'dia').single.url.queryParameters['fecha'], hoyDePrueba);
      expect(find.text('1 de 3  con su chequeo'), findsOneWidget);
      expect(find.text('1 por hacer'), findsOneWidget, reason: 'lo que falta hoy, en gris: el día no ha terminado');
      final y = {for (final id in [1, 2, 3]) id: tester.getTopLeft(find.byKey(ValueKey('cdd_carro_$id'))).dy};
      expect(y[3]! < y[2]! && y[2]! < y[1]!, isTrue, reason: 'el aviso por aprobar, el que falta y luego el hecho');

      // Sin chequeo ni aviso: «Poner aviso», con el carro ya puesto.
      await tester.tap(find.byKey(const ValueKey('cdd_carro_2')));
      await tester.pumpAndSettle();
      expect(find.text('Todavía no tiene su chequeo de hoy.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cdd_poner_aviso')));
      await tester.pumpAndSettle();
      expect(find.text('¿Por qué no se le pudo hacer hoy?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cd_motivo_Sin chofer hoy')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cd_enviar_aviso')));
      await tester.pumpAndSettle();
      final aviso = pedidas.lastWhere((r) => r.method == 'POST');
      expect(aviso.url.path, endsWith('/checkin-diario/aviso'));
      expect(aviso.bodyFields['vehiculo_id'], '2');
      expect(aviso.bodyFields['fecha'], hoyDePrueba);
      expect(pedidasA(pedidas, 'dia').length, greaterThanOrEqualTo(2), reason: 'el día se pone al día');

      // Con su aviso por aprobar: «Aprobar / Rechazar»; rechazar pide la nota.
      await tester.tap(find.byKey(const ValueKey('cdd_carro_3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cdd_poner_aviso')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cdd_rechazar')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('cd_nota_rechazo')), 'El taller cerró temprano');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('cd_confirmar_rechazo')));
      await tester.pumpAndSettle();
      final rechazo = pedidas.lastWhere((r) => r.method == 'POST');
      expect(rechazo.url.path, endsWith('/avisos/9/resolver'));
      expect((rechazo.bodyFields['aprobar'], rechazo.bodyFields['nota']), ('0', 'El taller cerró temprano'));

      // Con chequeo: el chequeo.
      await tester.tap(find.byKey(const ValueKey('cdd_carro_1')));
      await tester.pumpAndSettle();
      expect(pedidas.last.url.path, endsWith('/mi-panel/checkin-diario/77'));
      expect(find.text('⚠ Bajo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Mi panel', () {
    Map<String, dynamic> panel([Map<String, dynamic> extra = const {}]) => {
          'ok': true,
          'datos': {
            'secciones': {'checkin_diario': true},
            'pedidos': [],
            'filtros': {},
            'solicitudes': [],
            'presupuestos': [],
            'descuentos': [],
            'asistencias': null,
            'mi_aviso': null,
          },
          'conv_propia': 40,
          'pasos': {},
          'control_diario': {'hechos': 1, 'total': 3, 'avisos': 1},
          ...extra,
        };

    test('lee el lavado de hoy, las averías abiertas y las salidas de hoy, y sin sus claves quedan en null', () {
      final p = MiPanel.fromJson(panel({
        'lavado_hoy': {'por_lavar': 2, 'vencidos': 1, 'en_curso': 0, 'total': 3},
        'averias_abiertas': 1,
        'salidas_hoy': 3,
      }));
      expect((p.lavadoHoy?['por_lavar'], p.averiasAbiertas, p.salidasHoy), (2, 1, 3));
      final viejo = MiPanel.fromJson(panel());
      expect((viejo.lavadoHoy, viejo.averiasAbiertas, viejo.salidasHoy), (null, null, null));
    });

    Future<void> pintarPanel(WidgetTester tester, Map<String, dynamic> datos, List<http.Request> pedidas) async {
      pantallaAlta(tester);
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.url.path.endsWith('/mi-panel/datos')) return respuestaJson(datos);
        return respuestaDelPanel(r);
      }));
      final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
        ..arranque = Arranque.fromJson({
          'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
          'permisos': {},
          'herramientas_propias': [],
        });
      await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
      await tester.pumpAndSettle();
    }

    testWidgets('el botón dice lo que toca lavar, las averías y las salidas, como la web, y abre la bitácora', (tester) async {
      final pedidas = <http.Request>[];
      await pintarPanel(
        tester,
        panel({
          'lavado_hoy': {'por_lavar': 2, 'vencidos': 1, 'en_curso': 0, 'total': 3},
          'averias_abiertas': 1,
          'salidas_hoy': 3,
        }),
        pedidas,
      );
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('1 aviso por aprobar'), findsOneWidget);
      expect(find.text('🧽 2 por lavar'), findsOneWidget);
      expect(find.text('🔧 1 avería abierta'), findsOneWidget);
      expect(find.text('🚗 3 salidas hoy'), findsOneWidget);

      await tester.tap(find.text('Control diario de vehículo'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que falta y lo que pasó en la flota'), findsOneWidget);
      expect(pedidasA(pedidas, 'bitacora'), hasLength(1));
    });

    testWidgets('sin sus claves, o en cero, las líneas no salen', (tester) async {
      await pintarPanel(tester, panel({'lavado_hoy': {'por_lavar': 0, 'vencidos': 0, 'en_curso': 0, 'total': 3}, 'averias_abiertas': 0, 'salidas_hoy': 0}), []);
      expect(find.textContaining('por lavar'), findsNothing);
      expect(find.textContaining('avería'), findsNothing);
      expect(find.textContaining('salida'), findsNothing);
      await pintarPanel(tester, panel(), []);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.textContaining('🧽'), findsNothing);
    });
  });
}
