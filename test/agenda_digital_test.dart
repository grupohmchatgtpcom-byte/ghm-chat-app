import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/agenda_offline.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/cache_offline.dart';
import 'package:chat_ghm/api/notebook_offline.dart';
import 'package:chat_ghm/api/red_telefono.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/agenda.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  late Directory dirTmp;

  setUp(() {
    dirTmp = Directory.systemTemp.createTempSync('ghm_agenda_test_');
    AgendaOffline.reiniciarParaPruebas();
    AgendaOffline.carpetaDePrueba = Directory('${dirTmp.path}/agenda');
    AlarmasAgenda.desactivarEnPruebas = true;
    RedTelefono.instancia
      ..wifiDePrueba = false
      ..conectadoDePrueba = true;
  });

  tearDown(() {
    RedTelefono.instancia
      ..wifiDePrueba = null
      ..conectadoDePrueba = null;
    AgendaOffline.reiniciarParaPruebas();
    try {
      if (dirTmp.existsSync()) dirTmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Arranque arranqueUsuario() => Arranque.fromJson({
        'usuario': {
          'id': 51,
          'nombre': 'Jesús Administrador',
          'usuario': 'jesus',
          'correo': 'jesus@ghm.com',
          'negocio': 1,
          'admin': true,
        },
        'permisos': {'crear_grupo': true, 'gestiona_asistencia': false},
        'herramientas_propias': ['mi_aviso'],
        'conversaciones': [],
        'servidor': {'ahora': '2026-12-04T09:00:00-04:00'},
      });

  testWidgets(
      'MiPanelPantalla muestra icono de Agenda con insignia arriba a la derecha, cambia tema y funciona 100 % offline con alarma y sync al reconectar',
      (tester) async {
    final hoy = AgendaOffline.hoyIso();
    final local = AlmacenEnMemoria();
    final cache = CacheOffline(local, usuarioId: () => 51);
    Map<String, dynamic>? ultimoGuardadoServidor;
    Map<String, dynamic>? ultimasPrefsServidor;

    final apiOnline = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/datos')) {
          return respuestaJson({
            'ok': true,
            'conv_propia': 10,
            'agenda_resumen': {'hoy': hoy, 'pendientes_hoy': 1, 'tema': 'arena'},
            'datos': {
              'secciones': {'pedidos': false},
              'pedidos': [],
              'filtros': {},
              'solicitudes': [],
              'presupuestos': [],
              'descuentos': [],
            },
            'pasos_v2': {'1': {'label': 'Solicitado'}},
            'por_hacer_pasos': {},
            'estados_pedido': {},
            'periodos_pedido': {},
            'puede_solicitar': false,
            'puede_presupuestar': false,
            'puede_metas': false,
          });
        }
        if (p.endsWith('/mi-panel/agenda/datos')) {
          return respuestaJson({
            'ok': true,
            'hoy': hoy,
            'anio': DateTime.now().year,
            'preferencias': {'tema': 'arena', 'vista_inicial': 'hoy', 'alerta_defecto_min': 15},
            'entradas': [
              {
                'id': 101,
                'tipo': 'evento',
                'titulo': 'Comité de ventas matutino',
                'descripcion': 'Revisar metas de diciembre',
                'ubicacion': 'Sala Norte',
                'fecha': hoy,
                'hora_inicio': '23:55',
                'color': 'terracota',
                'completada': false,
                'fijada': false,
                'repeticion': 'ninguna',
                'alertas': [15],
                'subtareas': [
                  {'id': 's1', 'texto': 'Preparar indicadores', 'hecho': false},
                ],
                'es_mia': true,
                'compartida': true,
                'participantes': [
                  {'id': 62, 'nombre': 'María Gómez', 'iniciales': 'MG', 'estado': 'aceptado'},
                ],
              },
            ],
            'companeros': [
              {'id': 62, 'nombre': 'María Gómez', 'iniciales': 'MG'},
            ],
            'conteo_dias_anio': {hoy: 1},
          });
        }
        if (p.endsWith('/mi-panel/agenda/preferencias') && r.method == 'POST') {
          ultimasPrefsServidor = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({'ok': true, 'preferencias': ultimasPrefsServidor});
        }
        if (p.endsWith('/mi-panel/agenda/guardar') && r.method == 'POST') {
          ultimoGuardadoServidor = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'entrada': {
              ...ultimoGuardadoServidor!,
              'id': 202,
              'es_mia': true,
              'compartida': false,
              'participantes': [],
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final app = AppEstado(api: apiOnline, almacen: AlmacenFalso('tok-51'), local: local)
      ..arranque = arranqueUsuario();

    // 1. En Mi panel aparece el botón «Agenda» en la esquina superior derecha con insignia `1`.
    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: const MaterialApp(home: MiPanelPantalla()),
      ),
    );
    for (var i = 0; i < 15 && find.text('1').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mi_panel_btn_agenda')), findsOneWidget);
    expect(find.text('Agenda'), findsOneWidget);
    // La insignia circular flotante nunca se estira verticalmente en el AppBar (altura exacta 20 px).
    final cajaBadge = tester.getSize(
      find.ancestor(of: find.text('1'), matching: find.byType(Container)).first,
    );
    expect(cajaBadge.height, 20.0);

    // 2. Tocamos el botón y entramos a la Portada Bento «Inicio» (Pendientes, Realizadas y Crear nueva).
    await tester.tap(find.byKey(const ValueKey('mi_panel_btn_agenda')));
    for (var i = 0; i < 20 && find.text('Comité de ventas matutino').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.byType(AgendaPantalla), findsOneWidget);
    expect(find.text('Tu resumen'), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_bento_pendientes')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_bento_realizadas')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_btn_crear_hero')), findsOneWidget);
    expect(find.text('Comité de ventas matutino'), findsOneWidget);
    expect(find.text('MG'), findsOneWidget);

    // 3. Al tocar una actividad abre primero la Ficha de lectura limpia (y no el formulario directo).
    await tester.ensureVisible(find.text('Comité de ventas matutino'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comité de ventas matutino'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('agenda_det_completar')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_det_editar')), findsOneWidget);
    expect(find.text('LISTA DE CONTROL'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    // 4. Navegamos con la barra inferior tipo cápsula (Agenda -> Semana -> Año -> Día -> Notas -> Inicio) y cambiamos tema.
    await tester.tap(find.byKey(const ValueKey('agenda_dock_calendario')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_modo_semana')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_modo_anio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_modo_hoy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_modo_notas')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_dock_inicio')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('agenda_btn_tema')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('agenda_tema_lavanda')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_tema_lavanda')));
    for (var i = 0; i < 25 && ultimasPrefsServidor?['tema'] != 'lavanda'; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(ultimasPrefsServidor?['tema'], 'lavanda');

    // 4. Cortamos internet por completo y creamos una entrada con alarma futura 100 % sin conexión.
    RedTelefono.instancia.conectadoDePrueba = false;
    final apiSinRed = Api(
      cliente: MockClient((_) async => throw const SocketException('Sin internet')),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;
    final manana = DateTime.now().add(const Duration(days: 1));
    final mananaYmd = '${manana.year}-${'${manana.month}'.padLeft(2, '0')}-${'${manana.day}'.padLeft(2, '0')}';

    await tester.runAsync(() async {
      final creadaOffline = await AgendaOffline.instancia.guardarEntrada(
        apiSinRed,
        51,
        {
          'tipo': 'recordatorio',
          'titulo': 'Llamar a distribuidor offline',
          'fecha': mananaYmd,
          'hora_inicio': '10:30',
          'color': 'salvia',
          'alertas': [0, 15],
        },
        local: local,
      );
      expect(creadaOffline.pendienteSync, isTrue);
      // Programó las alarmas locales en el teléfono aun estando sin internet.
      expect(AlarmasAgenda.ultimaCantidadProgramada, greaterThanOrEqualTo(2));
    });

    // 5. Reconectamos y verificamos que la cola offline sube el recordatorio con su `cliente_uuid`.
    RedTelefono.instancia.conectadoDePrueba = true;
    await tester.runAsync(() async {
      final subidas = await AgendaOffline.instancia.sincronizarColaPendiente(apiOnline, 51, local: local);
      expect(subidas, 1);
    });
    expect(ultimoGuardadoServidor?['titulo'], 'Llamar a distribuidor offline');
    expect((ultimoGuardadoServidor?['cliente_uuid'] as String?)?.isNotEmpty, isTrue);
  });

  testWidgets(
      'Notebook Digital en Mi agenda permite crear cuaderno offline, cambiar color y pauta de la hoja, agregar pestañas y sincronizar al reconectar',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final local = AlmacenEnMemoria();
    final cache = CacheOffline(local, usuarioId: () => 51);
    Map<String, dynamic>? cuadernoSubido;
    final paginasSubidas = <Map<String, dynamic>>[];

    RedTelefono.instancia.conectadoDePrueba = false;
    final apiSinRed = Api(
      cliente: MockClient((_) async => throw const SocketException('Sin internet')),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final appOffline = AppEstado(api: apiSinRed, almacen: AlmacenFalso('tok-51'), local: local)
      ..arranque = arranqueUsuario();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: appOffline,
        child: const MaterialApp(home: AgendaPantalla()),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Abrimos «Notebook» desde la cápsula inferior de Mi agenda.
    expect(find.byKey(const ValueKey('agenda_dock_notebook')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_dock_notebook')));
    await tester.pumpAndSettle();
    expect(find.text('Notebook Digital'), findsOneWidget);

    // 2. Creamos un cuaderno nuevo estando 100 % sin conexión.
    await tester.tap(find.byKey(const ValueKey('nb_btn_nuevo_cuaderno')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('nb_input_titulo_cuaderno')), 'Apuntes de Estrategia');
    await tester.ensureVisible(find.byKey(const ValueKey('nb_btn_guardar_cuaderno')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_btn_guardar_cuaderno')));
    await tester.pumpAndSettle();

    // Se abre el estudio v7 en modo exploración (sin dock inferior, sin cinta 01 encima, ancho completo y 1 / 1).
    expect(find.byKey(const ValueKey('agenda_dock_notebook')), findsNothing);
    expect(find.byKey(const ValueKey('nb_pag_badge_open')), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_nav_dibujar')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tool_pluma')), findsNothing);
    expect(find.byKey(const ValueKey('nb_canvas_#fbf8f1_rayado')), findsOneWidget);

    // Hoja fija al 100%: tocar «−» no baja de 100%, deslizar no raya; zoom + «✕ Quitar zoom» funciona.
    await tester.tap(find.byKey(const ValueKey('nb_btn_zoom_menos')));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('nb_canvas_#fbf8f1_rayado')), const Offset(40, 25));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);

    expect(find.byKey(const ValueKey('nb_btn_video')), findsOneWidget);

    // Zoom + chip explícito «✕ Quitar zoom» que aparece cuando el zoom > 100% y restaura al 100%.
    await tester.tap(find.byKey(const ValueKey('nb_btn_zoom_mas')));
    await tester.pumpAndSettle();
    expect(find.text('125%'), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_chip_quitar_zoom')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nb_chip_quitar_zoom')));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_chip_quitar_zoom')), findsNothing);

    // Activamos «Dibujar», verificamos la sub-barra de herramientas, trazamos una raya y salimos con ✓ Listo.
    await tester.tap(find.byKey(const ValueKey('nb_nav_dibujar')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_tool_pluma')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tool_magico')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tool_linea')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nb_tool_linea')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_line_horiz')), findsOneWidget);
    // Por defecto viene activo (`Horizontal = true`); probamos alternarlo a libre y volverlo a fijar.
    await tester.tap(find.byKey(const ValueKey('nb_line_horiz')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_line_horiz')));
    await tester.pumpAndSettle();
    await tester.timedDrag(
      find.byKey(const ValueKey('nb_canvas_#fbf8f1_rayado')),
      const Offset(90, 24),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_tool_pluma')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_tool_resaltador')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tool_borrador')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tool_forma')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_draw_done')), findsOneWidget);

    await tester.drag(find.byKey(const ValueKey('nb_canvas_#fbf8f1_rayado')), const Offset(60, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_draw_done')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_tool_pluma')), findsNothing);

    // 3. Tocamos la hoja para abrir escritura directa por teclado y cambiamos la tipografía a Caligrafía.
    await tester.tap(find.byKey(const ValueKey('nb_canvas_#fbf8f1_rayado')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_kbd_done')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('nb_th_font_caligrafia')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_th_font_caligrafia')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('nb_editor_teclado_hoja')), 'Apunte directo con teclado');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    // 3B. Insertamos una palabra movible («Título libre»), la movemos, la agrandamos con A+ y verificamos su asa de rotación.
    await tester.ensureVisible(find.byKey(const ValueKey('nb_btn_palabra_movible')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_btn_palabra_movible')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('nb_inp_texto_movible')), 'Título libre');
    await tester.ensureVisible(find.byKey(const ValueKey('nb_btn_colocar_texto_hoja')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_btn_colocar_texto_hoja')));
    await tester.pumpAndSettle();

    expect(find.text('Título libre'), findsOneWidget);
    await tester.drag(find.text('Título libre'), const Offset(40, 30));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('nb_sel_txt_agrandar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_sel_txt_agrandar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_sel_txt_agrandar')));
    await tester.pumpAndSettle();
    expect(find.text('24'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) {
        final k = w.key;
        return k is ValueKey<String> && k.value.startsWith('nb_rot_txt_');
      }),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('nb_sel_done')));
    await tester.pumpAndSettle();
    if (find.byKey(const ValueKey('nb_kbd_done')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('nb_kbd_done')));
      await tester.pumpAndSettle();
    }

    // 3C. Doble tap sobre «Título libre» abre edición inline en la misma hoja (NO el modal nb_inp_texto_movible).
    await tester.tap(find.text('Título libre'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.text('Título libre'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_inp_texto_movible')), findsNothing);
    final inlineTxt = find.byWidgetPredicate((w) {
      final k = w.key;
      return k is ValueKey<String> && k.value.startsWith('nb_inline_txt_');
    });
    expect(inlineTxt, findsOneWidget);
    await tester.enterText(inlineTxt, 'Título editado inline');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(60, 560));
    await tester.pumpAndSettle();
    expect(find.text('Título editado inline'), findsOneWidget);
    if (find.byKey(const ValueKey('nb_sel_done')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('nb_sel_done')));
      await tester.pumpAndSettle();
    }

    // 3D. Pegatinas y Mis Stickers SÍ se colocan sobre la hoja activa (regresión pag desactualizada tras _cargarLocal).
    final pngTest = File('${dirTmp.path}/stk_local.png')
      ..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC'));
    await tester.runAsync(() async {
      await NotebookOffline.instancia.guardarSticker(
        apiSinRed,
        51,
        rutaLocalExistente: pngTest.path,
        titulo: 'Sticker Prueba',
        local: local,
      );
    });
    await tester.tap(find.byKey(const ValueKey('nb_nav_pegatina')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Estudio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('★ Importante'));
    await tester.pumpAndSettle();
    expect(find.text('★ Importante'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nb_sel_done')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nb_nav_pegatina')));
    await tester.pumpAndSettle();
    final stkSavedItem = find.byWidgetPredicate((w) {
      final k = w.key;
      return k is ValueKey<String> && k.value.startsWith('nb_stk_item_');
    });
    expect(stkSavedItem, findsOneWidget);
    await tester.tap(stkSavedItem);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_sel_done')));
    await tester.pumpAndSettle();

    // 4. Tocamos «Plantillas» y cambiamos la pauta a Cuadrícula y el color de la hoja a Pizarra oscura (#18191e).
    await tester.tap(find.byKey(const ValueKey('nb_btn_hoja')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_plantilla_cuadricula')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('nb_color_hoja_#18191e')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nb_color_hoja_#18191e')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('nb_canvas_#18191e_cuadricula')), findsOneWidget);

    // 5. Agregamos una segunda página con «+» (2 / 2) y probamos el modal «Páginas» + «Buscar» multipágina.
    await tester.tap(find.byKey(const ValueKey('nb_btn_nueva_pag')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nb_nav_paginas')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_tab_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('nb_tab_2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nb_tab_2')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('nb_btn_buscar')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('nb_inp_buscar')), 'Apunte');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nb_search_hit_0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nb_search_hit_0')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);

    // 5. Vuelve el internet y sincronizamos la cola pendiente contra el servidor.
    RedTelefono.instancia.conectadoDePrueba = true;
    final apiReconexion = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/agenda/notebook/cuaderno') && r.method == 'POST') {
          cuadernoSubido = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'cuaderno': {
              'id': 701,
              'cliente_uuid': cuadernoSubido!['cliente_uuid'],
              'titulo': cuadernoSubido!['titulo'],
              'color_portada': cuadernoSubido!['color_portada'],
              'icono': cuadernoSubido!['icono'],
              'fijado': false,
              'paginas': [
                {
                  'id': 801,
                  'cuaderno_id': 701,
                  'cliente_uuid': cuadernoSubido!['pagina_inicial_uuid'],
                  'numero': 1,
                  'titulo': 'Página 1',
                  'color_pestana': '#ec4899',
                  'plantilla': cuadernoSubido!['plantilla_inicial'] ?? 'rayado',
                  'color_hoja': cuadernoSubido!['color_hoja_inicial'] ?? '#fbf8f1',
                  'lienzo': {'trazos': [], 'formas': [], 'textos': [], 'imagenes': []},
                },
              ],
            },
          });
        }
        if (p.endsWith('/mi-panel/agenda/notebook/pagina') && r.method == 'POST') {
          final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          paginasSubidas.add(body);
          return respuestaJson({
            'ok': true,
            'pagina': {
              ...body,
              'id': 800 + paginasSubidas.length,
              'cuaderno_id': 701,
            },
          });
        }
        if (p.endsWith('/mi-panel/agenda/notebook/reconocer-trazo') && r.method == 'POST') {
          return respuestaJson({
            'ok': true,
            'texto': 'hola',
            'candidatos': ['hola', 'Hola', 'holas'],
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    await tester.runAsync(() async {
      final n = await AgendaOffline.instancia.sincronizarColaPendiente(apiReconexion, 51, local: local);
      expect(n, greaterThanOrEqualTo(2));
      final rec = await NotebookOffline.instancia.reconocerTrazoManoAlzada(apiReconexion, [
        TrazoNotebook(
          id: 'tr_hola',
          tipo: 'pluma',
          color: '#ffffff',
          grosor: 3.2,
          puntos: const [Offset(0.1, 0.2), Offset(0.12, 0.28), Offset(0.18, 0.25)],
        ),
      ]);
      expect(rec?.texto, 'hola');
      expect(rec?.candidatos, contains('Hola'));
    });

    expect(cuadernoSubido?['titulo'], 'Apuntes de Estrategia');
    expect(paginasSubidas, isNotEmpty);
    final pg1Sub = paginasSubidas.firstWhere(
      (pg) => (pg['numero'] ?? 1) == 1,
      orElse: () => paginasSubidas.first,
    );
    final lzSub = pg1Sub['lienzo'] as Map?;
    final textosSub = (lzSub?['textos'] as List?) ?? const [];
    expect(pg1Sub['color_hoja'], '#18191e');
    expect(pg1Sub['plantilla'], 'cuadricula');
    expect((lzSub?['formas'] as List?)?.length ?? 0, 1);
    final formaSub = (lzSub?['formas'] as List).first as Map;
    expect(formaSub['y1'], formaSub['y2']);
    expect((lzSub?['trazos'] as List?)?.length ?? 0, 1);
    expect((lzSub?['imagenes'] as List?)?.length ?? 0, 1);
    expect(lzSub?['texto_hoja']?['contenido'], 'Apunte directo con teclado');
    expect(lzSub?['texto_hoja']?['fuente'], 'caligrafia');
    expect(textosSub.any((t) => (t as Map)['texto'] == '★ Importante'), isTrue);
    expect(
      textosSub.any((t) => (t as Map)['texto'] == 'Título editado inline' && ((t)['tamano'] as num) >= 24),
      isTrue,
    );
    expect(paginasSubidas.any((pg) => pg['numero'] == 2), isTrue);
  });

  test('Borrador por partes divide la raya en dos fragmentos sin borrarla entera', () {
    final lienzo = LienzoNotebook(
      trazos: [
        TrazoNotebook(
          id: 'tr_linea',
          tipo: 'pluma',
          color: '#18181b',
          grosor: 3.0,
          puntos: [
            for (var i = 0; i <= 20; i++) Offset(0.10 + (0.80 * i / 20), 0.35),
          ],
        ),
      ],
    );

    final borro = NotebookOffline.borrarPorPartes(
      lienzo,
      const Offset(0.50, 0.35),
      radio: 0.03,
      modoTrazoEntero: false,
    );
    expect(borro, isTrue);
    expect(lienzo.trazos.length, 2);
    expect(lienzo.trazos.first.puntos.last.dx, lessThan(0.50));
    expect(lienzo.trazos.last.puntos.first.dx, greaterThan(0.50));

    // Alineación matemática al renglón k = 8
    final y8 = GeometriaNotebook.calcularYEnRenglon(
      lineaK: 8,
      fuente: 'manuscrita',
      tamanoBase: 18.0,
    );
    expect(y8, greaterThan(0.20));
    expect(y8, lessThan(8 / 28));
  });

  test('Mis Stickers guarda sin red y sincroniza al reconectar; barra flotante cabe en 360px', () async {
    final local = AlmacenEnMemoria();
    final cache = CacheOffline(local, usuarioId: () => 51);
    RedTelefono.instancia.conectadoDePrueba = false;

    final apiOffline = Api(cliente: MockClient((_) async => throw Exception('sin red')))
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final stkLocal = await NotebookOffline.instancia.guardarSticker(
      apiOffline,
      51,
      archivoServidor: 'nb_20261205_stk1.png',
      urlServidor: 'https://sistema.grupohmvenezuela.com/chat/mi-panel/agenda/notebook/archivo/51/nb_20261205_stk1.png',
      titulo: 'Sticker Favorito',
      stickerBorde: true,
      aspecto: 1.0,
      recortePoligono: const [Offset(0.1, 0.1), Offset(0.9, 0.1), Offset(0.5, 0.9)],
      local: local,
    );
    expect(stkLocal.id, lessThan(0));
    expect((await NotebookOffline.instancia.listarStickers(51)).length, 1);

    Map<String, dynamic>? payloadStickerSubido;
    RedTelefono.instancia.conectadoDePrueba = true;
    final apiOnline = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/agenda/notebook/sticker') && r.method == 'POST') {
          payloadStickerSubido = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'sticker': {
              ...payloadStickerSubido!,
              'id': 915,
              'url': 'https://sistema.grupohmvenezuela.com/stk_915.png',
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final syncCount = await AgendaOffline.instancia.sincronizarColaPendiente(apiOnline, 51, local: local);
    expect(syncCount, 1);
    expect(payloadStickerSubido?['titulo'], 'Sticker Favorito');
    final listaTrasSync = await NotebookOffline.instancia.listarStickers(51);
    expect(listaTrasSync.first.id, 915);
    expect(listaTrasSync.first.aImagenEnHoja().recortePoligono?.length, 3);
  });

  test('LienzoNotebook serializa capas, linea_ondulada, subrayado y video_url con compatibilidad', () {
    final lz = LienzoNotebook(
      capas: [
        CapaNotebook(id: 'capa_1', nombre: 'Apuntes', visible: true),
        CapaNotebook(id: 'capa_2', nombre: 'Oculta', visible: false),
      ],
      trazos: [
        TrazoNotebook(
          id: 't1',
          capaId: 'capa_2',
          tipo: 'pluma',
          color: '#111827',
          grosor: 2.5,
          puntos: const [Offset(0.1, 0.2), Offset(0.3, 0.4)],
        ),
      ],
      formas: [
        FormaNotebook(
          id: 'f1',
          capaId: 'capa_1',
          tipo: 'linea_ondulada',
          color: '#2563eb',
          grosor: 2.8,
          x1: 0.1,
          y1: 0.2,
          x2: 0.6,
          y2: 0.2,
        ),
      ],
      textos: [
        TextoNotebook(
          id: 'tx1',
          capaId: 'capa_1',
          estilo: 'texto',
          texto: 'Nota subrayada',
          x: 0.2,
          y: 0.3,
          w: 0.35,
          colorTexto: '#111827',
          colorFondo: 'transparent',
          tamano: 16,
          rotacion: 0,
          subrayado: true,
        ),
      ],
      videoUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    );

    final json = lz.toJson();
    final restaurado = LienzoNotebook.fromJson(json);

    expect(restaurado.capas.length, 2);
    expect(restaurado.capaVisible('capa_1'), isTrue);
    expect(restaurado.capaVisible('capa_2'), isFalse);
    expect(restaurado.trazos.first.capaId, 'capa_2');
    expect(restaurado.formas.first.tipo, 'linea_ondulada');
    expect(restaurado.textos.first.subrayado, isTrue);
    expect(restaurado.videoUrl, 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
  });

  testWidgets('Agenda muestra hora 12h y selector AM / PM en formulario aunque el teléfono sea 24h', (tester) async {
    final local = AlmacenEnMemoria();
    final cache = CacheOffline(local, usuarioId: () => 51);
    Map<String, dynamic>? guardado;
    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/agenda/datos')) {
          return respuestaJson({
            'ok': true,
            'hoy': '2026-12-05',
            'yo': {'id': 51, 'nombre': 'Jesús Administrador'},
            'entradas': const [],
            'companeros': const [],
            'cuadernos': const [],
            'stickers': const [],
            'preferencias': {'tema': 'arena', 'vista_inicial': 'hoy', 'alerta_defecto_min': 15},
          });
        }
        if (p.endsWith('/mi-panel/agenda/guardar') && r.method == 'POST') {
          guardado = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          return respuestaJson({
            'ok': true,
            'entrada': {
              'id': 9001,
              ...guardado!,
              'es_mia': true,
              'subtareas': const [],
              'participantes': const [],
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final app = AppEstado(api: api, almacen: AlmacenFalso('tok-51'), local: local)
      ..arranque = arranqueUsuario();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: const MaterialApp(home: AgendaPantalla()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('agenda_btn_crear_hero')));
    await tester.pumpAndSettle();

    final sugerida = sugerirHoraInicialAgenda(fecha: AgendaOffline.hoyIso());
    expect(find.text(formatearHora12hAgenda(sugerida)), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_btn_am')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_btn_pm')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('agenda_btn_am')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_btn_pm')));
    await tester.pumpAndSettle();

    final partesSug = sugerida.split(':');
    final h12 = (int.parse(partesSug[0]) % 12) + 12;
    final esperadaPm24 = '${h12.toString().padLeft(2, '0')}:${partesSug[1]}';
    expect(find.text(formatearHora12hAgenda(esperadaPm24)), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Reunión nocturna');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    if (find.byKey(const ValueKey('agenda_dlg_guardar_hoy')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('agenda_dlg_guardar_hoy')));
      await tester.pumpAndSettle();
    }

    expect(guardado?['hora_inicio'], esperadaPm24);
  });

  test('sugerirHoraInicialAgenda sugiere próximo bloque de 15 min para hoy y 09:00 para otros días', () {
    final ref = DateTime(2026, 12, 21, 14, 8);
    expect(sugerirHoraInicialAgenda(fecha: '2026-12-21', ahora: ref), '14:15');
    expect(sugerirHoraInicialAgenda(fecha: '2026-12-21', ahora: DateTime(2026, 12, 21, 14, 15)), '14:30');
    expect(sugerirHoraInicialAgenda(fecha: '2026-12-21', ahora: DateTime(2026, 12, 21, 23, 50)), '23:59');
    expect(sugerirHoraInicialAgenda(fecha: '2026-12-22', ahora: ref), '09:00');

    expect(
      horaAgendaYaPasoHoy(
        fecha: '2026-12-21',
        horaInicio: '14:00',
        repeticion: 'ninguna',
        alertas: const [0],
        ahora: ref,
      ),
      isTrue,
    );
    expect(
      horaAgendaYaPasoHoy(
        fecha: '2026-12-21',
        horaInicio: '14:00',
        repeticion: 'diaria',
        alertas: const [0],
        ahora: ref,
      ),
      isFalse,
    );
    expect(
      horaAgendaYaPasoHoy(
        fecha: '2026-12-22',
        horaInicio: '08:00',
        repeticion: 'ninguna',
        alertas: const [0],
        ahora: ref,
      ),
      isFalse,
    );
  });

  testWidgets(
      'Nueva actividad preselecciona [0] en tipo Alerta, permite probar alarma y ofrece Pasar a mañana si la hora ya pasó hoy',
      (tester) async {
    final hoy = AgendaOffline.hoyIso();
    final mananaDt = DateTime.now().add(const Duration(days: 1));
    final manana =
        '${mananaDt.year}-${'${mananaDt.month}'.padLeft(2, '0')}-${'${mananaDt.day}'.padLeft(2, '0')}';
    final local = AlmacenEnMemoria();
    final cache = CacheOffline(local, usuarioId: () => 51);
    final guardados = <Map<String, dynamic>>[];

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/mi-panel/agenda/datos')) {
          return respuestaJson({
            'ok': true,
            'hoy': hoy,
            'entradas': [
              {
                'id': 77,
                'tipo': 'recordatorio',
                'titulo': 'Corte vencido de madrugada',
                'descripcion': '',
                'ubicacion': '',
                'fecha': hoy,
                'hora_inicio': '00:00',
                'color': 'terracota',
                'completada': false,
                'fijada': false,
                'repeticion': 'ninguna',
                'alertas': [0],
                'subtareas': const [],
                'es_mia': true,
                'compartida': false,
                'participantes': const [],
              },
            ],
            'companeros': const [],
            'cuadernos': const [],
            'stickers': const [],
            'preferencias': {'tema': 'arena', 'vista_inicial': 'inicio', 'alerta_defecto_min': 15},
          });
        }
        if (p.endsWith('/mi-panel/agenda/guardar') && r.method == 'POST') {
          final body = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
          guardados.add(body);
          return respuestaJson({
            'ok': true,
            'entrada': {
              'id': body['id'] ?? (9050 + guardados.length),
              ...body,
              'es_mia': true,
              'subtareas': const [],
              'participantes': const [],
            },
          });
        }
        return respuestaJson({'ok': true});
      }),
    )
      ..token = 'tok-51'
      ..cacheOffline = cache;

    final app = AppEstado(api: api, almacen: AlmacenFalso('tok-51'), local: local)
      ..arranque = arranqueUsuario();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppEstado>.value(
        value: app,
        child: const MaterialApp(home: AgendaPantalla()),
      ),
    );
    for (var i = 0; i < 20 && find.text('Corte vencido de madrugada').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    // 1. Abrimos formulario nuevo y elegimos «🔔 Alerta» (`recordatorio`): preselecciona `[0]` (`A la hora`) y prueba timbre.
    await tester.tap(find.byKey(const ValueKey('agenda_btn_crear_hero')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_tipo_recordatorio')));
    await tester.pumpAndSettle();

    final chipHoraExacta = tester.widget<FilterChip>(find.byKey(const ValueKey('agenda_alerta_chip_0')));
    expect(chipHoraExacta.selected, isTrue);

    await tester.ensureVisible(find.byKey(const ValueKey('agenda_btn_probar_alarma')));
    await tester.pumpAndSettle();
    expect(find.text('🔊 Probar alarma'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_btn_probar_alarma')));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(AlarmasAgenda.pruebasDisparadas, 1);

    await tester.enterText(find.byKey(const ValueKey('agenda_campo_titulo')), 'Alerta puntual nueva');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    if (find.byKey(const ValueKey('agenda_dlg_guardar_hoy')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('agenda_dlg_guardar_hoy')));
      await tester.pumpAndSettle();
    }
    expect(guardados.first['alertas'], [0]);
    expect(AlarmasAgenda.permisosSolicitados, greaterThanOrEqualTo(1));

    // 2. Editamos la actividad de hoy cuya hora (`00:00`) ya pasó: muestra el banner «Pasar a mañana» y confirma al guardar.
    await tester.ensureVisible(find.text('Corte vencido de madrugada'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corte vencido de madrugada'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_det_editar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('agenda_aviso_hora_pasada')), findsOneWidget);
    expect(find.byKey(const ValueKey('agenda_btn_pasar_manana')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agenda_btn_guardar')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('agenda_dlg_pasar_manana')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agenda_dlg_pasar_manana')));
    await tester.pumpAndSettle();

    expect(guardados.last['id'], 77);
    expect(guardados.last['fecha'], manana);
  });
}
