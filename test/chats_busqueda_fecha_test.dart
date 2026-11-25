import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:chat_ghm/ui/fechas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

String _ymd(DateTime f) {
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${f.year}-${dos(f.month)}-${dos(f.day)}';
}

Map<String, dynamic> _convConFecha({
  required int id,
  required String titulo,
  String tipo = 'grupo',
  required DateTime fecha,
  String ultimoTexto = 'Último mensaje reciente',
}) =>
    {
      ...conversacionJson(id: id, titulo: titulo, tipo: tipo),
      'ultimo_mensaje_texto': ultimoTexto,
      'ultimo_mensaje_fecha': '${_ymd(fecha)} 10:00:00',
      'fecha_ultimo_mensaje': '${_ymd(fecha)} 10:00:00',
    };

void main() {
  final hoy = DateTime.now();
  final diaElegido = hoy.day > 1 ? DateTime(hoy.year, hoy.month, hoy.day - 1) : DateTime(hoy.year, hoy.month, hoy.day);
  final fechaStr = _ymd(diaElegido);

  Future<void> elegirDiaEnCalendario(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Buscar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chats_buscador_fecha')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chats_buscador_fecha')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);

    await tester.tap(
      find.descendant(of: find.byType(DatePickerDialog), matching: find.text('${diaElegido.day}')).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();
  }

  testWidgets('calendario en busqueda de chats consulta al servidor, combina con texto y permite quitar fecha', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final llamadas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      llamadas.add(r.url);
      if (r.url.path.endsWith('/ajax/buscar_chats_fecha')) {
        return respuestaJson({
          'ok': true,
          'fecha': r.url.queryParameters['fecha'],
          'chats': [
            {
              'conversacion_id': 1,
              'primer_mensaje_id': 410,
              'total': 3,
              'ultima_fecha': '$fechaStr 15:20:00',
              'texto': 'Cierre revisado de ventas',
            },
            {
              'conversacion_id': 2,
              'primer_mensaje_id': 520,
              'total': 1,
              'ultima_fecha': '$fechaStr 11:05:00',
              'texto': 'Entrega en ruta completada',
            },
          ],
        });
      }
      if (r.url.path.endsWith('/ajax/carpetas')) {
        return respuestaJson({'ok': true, 'carpetas': []});
      }
      return respuestaJson({
        'ok': true,
        'conversaciones': [
          _convConFecha(id: 1, titulo: 'Ventas Oriente', fecha: hoy),
          _convConFecha(id: 2, titulo: 'Despacho Ruta', fecha: hoy),
          _convConFecha(id: 3, titulo: 'Soporte General', fecha: hoy),
        ],
      });
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
    final app = AppEstado(
      api: api,
      almacen: AlmacenFalso(),
      archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))),
    );
    await chats.cargar();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    await tester.pump();

    await elegirDiaEnCalendario(tester);

    final peticionFecha = llamadas.where((u) => u.path.endsWith('/ajax/buscar_chats_fecha')).toList();
    expect(peticionFecha, hasLength(1));
    expect(peticionFecha.single.queryParameters['fecha'], fechaStr);

    final etiquetaDia = separadorDeDia(diaElegido);
    expect(find.text('$etiquetaDia · 2 chats'), findsOneWidget);
    expect(find.text('Ventas Oriente'), findsOneWidget);
    expect(find.text('Despacho Ruta'), findsOneWidget);
    expect(find.text('Soporte General'), findsNothing);
    expect(find.text('Cierre revisado de ventas'), findsOneWidget);
    expect(find.text('3 msj'), findsOneWidget);
    expect(find.text('1 msj'), findsOneWidget);

    // Combinar con filtro de texto dentro de los resultados de la fecha.
    await tester.enterText(find.byType(TextField), 'ruta');
    await tester.pump();
    expect(find.text('Despacho Ruta'), findsOneWidget);
    expect(find.text('Ventas Oriente'), findsNothing);

    // Quitar la fecha mantiene el filtro de texto normal sobre todos los chats.
    await tester.tap(find.byKey(const ValueKey('chats_buscador_fecha_quitar')));
    await tester.pump();
    expect(find.byKey(const ValueKey('chats_buscador_fecha_quitar')), findsNothing);
    expect(find.text('Despacho Ruta'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });

  testWidgets('tocar un chat filtrado por fecha abre la conversacion directo en el primer mensaje del dia', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final llamadas = <Uri>[];
    final api = Api(cliente: MockClient((r) async {
      llamadas.add(r.url);
      if (r.url.path.endsWith('/ajax/buscar_chats_fecha')) {
        return respuestaJson({
          'ok': true,
          'fecha': fechaStr,
          'chats': [
            {
              'conversacion_id': 10,
              'primer_mensaje_id': 205,
              'total': 2,
              'ultima_fecha': '$fechaStr 14:10:00',
              'texto': 'Mensaje clave del dia',
            },
          ],
        });
      }
      if (r.url.path.endsWith('/ajax/mensajes')) {
        final q = r.url.queryParameters;
        final limite = int.parse(q['limite'] ?? '40');
        final cursor = int.tryParse(q['cursor'] ?? '') ?? 0;
        final despues = int.tryParse(q['despues'] ?? '') ?? 0;
        List<int> ids;
        if (despues > 0) {
          ids = [for (var i = despues + 1; i <= 500; i++) i].take(limite).toList();
        } else {
          final todos = [for (var i = 1; i <= (cursor > 0 ? cursor - 1 : 500); i++) i];
          ids = todos.length > limite ? todos.sublist(todos.length - limite) : todos;
        }
        return respuestaJson({
          'ok': true,
          'mensajes': [
            for (final i in ids)
              mensajeJson(
                id: i,
                contenido: i == 205 ? 'Primer mensaje de la fecha' : 'Mensaje $i',
                fecha: '$fechaStr 09:${(i % 60).toString().padLeft(2, '0')}:00',
              ),
          ],
          'hay_mas': ids.length >= limite,
          'max_leido_id': 500,
          'mensajes_fijados': [],
        });
      }
      if (r.url.path.endsWith('/ajax/carpetas')) {
        return respuestaJson({'ok': true, 'carpetas': []});
      }
      return respuestaJson({
        'ok': true,
        'conversaciones': [
          _convConFecha(id: 10, titulo: 'Grupo Operativo', fecha: hoy),
        ],
      });
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
    final app = AppEstado(
      api: api,
      almacen: AlmacenFalso(),
      archivos: Archivos(api, carpeta: () => Future.error(const SocketException('sin disco'))),
    );
    await chats.cargar();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    await tester.pump();

    await elegirDiaEnCalendario(tester);
    await tester.tap(find.text('Grupo Operativo'));
    await tester.pumpAndSettle();

    expect(find.byType(ConversacionPantalla), findsOneWidget);
    expect(find.textContaining('Primer mensaje de la fecha'), findsOneWidget);
    expect(
      llamadas.where((u) => u.path.endsWith('/ajax/mensajes') && u.queryParameters['despues'] == '205'),
      isNotEmpty,
    );
    expect(llamadas.where((u) => u.path.endsWith('/ajax/ir_a_fecha')), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });

  testWidgets('respaldo local si el servidor aun no tiene ajax/buscar_chats_fecha (404) y salta por ir_a_fecha', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final llamadas = <Uri>[];
    final otroDia = diaElegido.subtract(const Duration(days: 5));
    final api = Api(cliente: MockClient((r) async {
      llamadas.add(r.url);
      if (r.url.path.endsWith('/ajax/buscar_chats_fecha')) {
        return respuestaJson({'error': 'No encontrado'}, 404);
      }
      if (r.url.path.endsWith('/ajax/ir_a_fecha')) {
        return respuestaJson({'ok': true, 'id': 50, 'fecha': '$fechaStr 08:30:00'});
      }
      if (r.url.path.endsWith('/ajax/mensajes')) {
        final q = r.url.queryParameters;
        final limite = int.parse(q['limite'] ?? '40');
        final cursor = int.tryParse(q['cursor'] ?? '') ?? 0;
        final despues = int.tryParse(q['despues'] ?? '') ?? 0;
        List<int> ids;
        if (despues > 0) {
          ids = [for (var i = despues + 1; i <= 210; i++) i].take(limite).toList();
        } else {
          final todos = [for (var i = 1; i <= (cursor > 0 ? cursor - 1 : 210); i++) i];
          ids = todos.length > limite ? todos.sublist(todos.length - limite) : todos;
        }
        return respuestaJson({
          'ok': true,
          'mensajes': [
            for (final i in ids)
              mensajeJson(
                id: i,
                contenido: i == 50 ? 'Mensaje encontrado por respaldo' : 'Mensaje $i',
                fecha: '$fechaStr 08:30:00',
              ),
          ],
          'hay_mas': ids.length >= limite,
          'max_leido_id': 210,
          'mensajes_fijados': [],
        });
      }
      if (r.url.path.endsWith('/ajax/carpetas')) {
        return respuestaJson({'ok': true, 'carpetas': []});
      }
      return respuestaJson({
        'ok': true,
        'conversaciones': [
          _convConFecha(id: 1, titulo: 'Chat Del Día', fecha: diaElegido),
          _convConFecha(id: 2, titulo: 'Chat De Otro Día', fecha: otroDia),
        ],
      });
    }));

    final chats = ChatsEstado(api, observarCicloDeVida: false, local: AlmacenEnMemoria());
    final app = AppEstado(
      api: api,
      almacen: AlmacenFalso(),
      archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))),
    );
    app.arranque = Arranque(
      usuarioId: 3,
      username: 'yo',
      nombre: 'Yo',
      perfil: const {},
      admin: false,
      administrar: false,
      crearGrupo: false,
      crearPrivado: false,
      herramientasPropias: const [],
      tiempoReal: null,
      horaServidor: null,
      zona: 'America/Caracas',
      capacidades: const ['ir_a_fecha'],
    );
    await chats.cargar();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: const MaterialApp(home: ChatsPantalla()),
    ));
    await tester.pump();

    await elegirDiaEnCalendario(tester);

    expect(find.text('Chat Del Día'), findsOneWidget);
    expect(find.text('Chat De Otro Día'), findsNothing);

    await tester.tap(find.text('Chat Del Día'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Mensaje encontrado por respaldo'), findsOneWidget);
    final irFecha = llamadas.where((u) => u.path.endsWith('/ajax/ir_a_fecha')).toList();
    expect(irFecha, hasLength(1));
    expect(irFecha.single.queryParameters['fecha'], fechaStr);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    chats.dispose();
  });
}
