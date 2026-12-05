import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/agenda_offline.dart';
import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/cache_offline.dart';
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
}
