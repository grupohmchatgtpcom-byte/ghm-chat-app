import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/campana_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/notificacion.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:chat_ghm/pantallas/notificaciones.dart';
import 'package:chat_ghm/ui/fechas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// La campana de notificaciones (0.9.7, 28 oct 2026), contra lo que contesta `NotificacionController::paraElChat` (la
// campana del chat web) con el token: `notificaciones`, `notificaciones/{id}/leer` y `notificaciones/leer-todas`.

/// Un aviso con la forma de `paraElChat`: lo que no viene llega como `null`.
Map<String, dynamic> avisoJson({
  required String id,
  String msg = 'Pedido por autorizar: 2026/0271 de GHMOIL',
  bool leida = false,
  String link = '#',
  int? conv,
  int? mensaje,
  String? entidadTipo,
  int? entidadId,
  String icono = '🔔',
  String fecha = '17/10/2025 14:05',
}) =>
    {
      'id': id,
      'msg': msg,
      'icono': icono,
      'link': link,
      'leida': leida,
      'fecha': fecha,
      'conv': conv,
      'mensaje': mensaje,
      'entidad_tipo': entidadTipo,
      'entidad_id': entidadId,
    };

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  test('el aviso se parte en título y detalle como la web (partirAviso)', () {
    expect(partirAviso('Pedido por autorizar: 2026/0271 de GHMOIL'), (titulo: 'Pedido por autorizar', detalle: '2026/0271 de GHMOIL'));
    expect(partirAviso('Se aprobó tu pedido. Ya puede salir.'), (titulo: 'Se aprobó tu pedido.', detalle: 'Ya puede salir.'));
    expect(partirAviso('Conteo pendiente'), (titulo: 'Conteo pendiente', detalle: ''), reason: 'uno corto no se parte');
    expect(partirAviso('  '), (titulo: 'Notificación', detalle: ''));
    final largo = 'a' * 100;
    expect(partirAviso(largo), (titulo: '${'a' * 70}…', detalle: largo), reason: 'sin dos puntos ni frase: los 70 primeros y el detalle entero');
    expect(partirAviso('${'a' * 69}😀${'b' * 30}').titulo, '${'a' * 69}…', reason: 'no parte un emoji por la mitad');
  });

  test('la fecha del aviso (d/m/Y H:i) y hace cuánto llegó', () {
    expect(fechaDeAviso('17/10/2026 14:05'), DateTime(2026, 10, 17, 14, 5));
    expect(fechaDeAviso('ayer'), isNull);
    final ahora = DateTime(2026, 10, 28, 15, 0); // miércoles
    expect(haceCuanto(DateTime(2026, 10, 28, 14, 59, 40), ahora: ahora), 'Ahora');
    expect(haceCuanto(DateTime(2026, 10, 28, 14, 55), ahora: ahora), 'Hace 5 min');
    expect(haceCuanto(DateTime(2026, 10, 28, 12, 0), ahora: ahora), 'Hace 3 h');
    expect(haceCuanto(DateTime(2026, 10, 27, 15, 5), ahora: ahora), 'Ayer, 3:05 p. m.');
    expect(haceCuanto(DateTime(2026, 10, 24, 9, 30), ahora: ahora), 'sábado, 9:30 a. m.');
    expect(haceCuanto(DateTime(2026, 10, 17, 14, 5), ahora: ahora), '17 de octubre');
    expect(haceCuanto(DateTime(2025, 12, 30, 8, 0), ahora: ahora), '30 de diciembre de 2025');
    expect(haceCuanto(DateTime(2026, 10, 28, 23, 50), ahora: DateTime(2026, 10, 29, 0, 20)), 'Hace 30 min', reason: 'pasada la medianoche, todavía en minutos');
  });

  test('lo que no viene no rompe nada: sin chat, sin documento y sin icono', () {
    final n = Notificacion.fromJson(avisoJson(id: 'x', icono: '', fecha: '17/10/2026 14:05'));
    expect(n.conv, 0);
    expect(n.mensaje, 0);
    expect(n.entidadTipo, '');
    expect(n.icono, '🔔');
    expect(n.tieneEnlace, isFalse, reason: '«#» no lleva a ninguna parte');
    expect(n.fecha, DateTime(2026, 10, 17, 14, 5));
  });

  test('a dónde lleva tocar un aviso: comentarios, la ficha del pedido (solo en un grupo mío) o su página', () {
    bool mios(int conv) => conv == 9;
    final regla = Notificacion.fromJson(avisoJson(id: '1', entidadTipo: 'pedido', entidadId: 33, link: 'https://x/sales-order?order_id=33'));
    expect(destinoDeAviso(regla, tengoElChat: mios), (abre: AbreAviso.comentarios, tipo: 'pedido', id: 33));

    // Las observaciones mandan a su conversación en el chat web: aquí, la de la app.
    final obs = Notificacion.fromJson(avisoJson(id: '2', link: 'https://sistema.grupohmvenezuela.com/chat?hilo_tipo=observacion&hilo_id=12'));
    expect(destinoDeAviso(obs, tengoElChat: mios), (abre: AbreAviso.comentarios, tipo: 'observacion', id: 12));
    expect(hiloDelEnlace('https://sistema.grupohmvenezuela.com/rutas/chat?hilo_tipo=pedido&hilo_id=3'), isNull, reason: '/rutas/chat es otra pantalla');
    expect(hiloDelEnlace('/chat?hilo_tipo=pedido'), isNull);
    expect(hiloDelEnlace('/chat?hilo_tipo=<b>&hilo_id=3'), isNull);

    final enMiGrupo = Notificacion.fromJson(avisoJson(id: '3', conv: 9, mensaje: 501, link: 'https://x/sales-order?order_id=5'));
    expect(destinoDeAviso(enMiGrupo, tengoElChat: mios), (abre: AbreAviso.fichaPedido, tipo: 'pedido', id: 501));
    final ajeno = Notificacion.fromJson(avisoJson(id: '4', conv: 7, mensaje: 502, link: 'https://x/sales-order?order_id=6'));
    expect(destinoDeAviso(ajeno, tengoElChat: mios).abre, AbreAviso.enlace, reason: 'en un grupo ajeno el servidor no da la ficha');

    expect(destinoDeAviso(Notificacion.fromJson(avisoJson(id: '5', link: 'https://x/sells/8')), tengoElChat: mios).abre, AbreAviso.enlace);
    expect(destinoDeAviso(Notificacion.fromJson(avisoJson(id: '6')), tengoElChat: mios).abre, AbreAviso.nada);

    // Devoluciones y reembolsos abren directo su pantalla nativa en la app.
    final dev = Notificacion.fromJson(avisoJson(id: '7', link: 'https://sistema.grupohmvenezuela.com/return-requests/113'));
    expect(destinoDeAviso(dev, tengoElChat: mios), (abre: AbreAviso.devolucion, tipo: 'devolucion', id: 113));
    final solDev = Notificacion.fromJson(avisoJson(id: '8', link: 'https://sistema.grupohmvenezuela.com/return-requests/create?transaction_id=45'));
    expect(destinoDeAviso(solDev, tengoElChat: mios), (abre: AbreAviso.solicitarDevolucion, tipo: 'devolucion', id: 45));
    expect(devolucionDelEnlace('/return-requests'), (abre: AbreAviso.solicitarDevolucion, id: 0));
  });

  test('la bandeja: marcar una se ve al instante; «todas» solo cuando el servidor dice que sí', () async {
    final pedidas = <http.Request>[];
    var falla = true;
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/notificaciones/leer-todas')) {
        return respuestaJson(falla ? {'success': false, 'msg': 'No se pudo.'} : {'success': true});
      }
      if (r.url.path.endsWith('/leer')) return respuestaJson({'success': true});
      return respuestaJson({'success': true, 'no_leidas': 2, 'items': [avisoJson(id: 'a1'), avisoJson(id: 'a2')]});
    }));
    final c = CampanaEstado(api, observarCicloDeVida: false);
    await c.cargar();
    expect(c.noLeidas, 2);
    expect(c.items.map((n) => n.id), ['a1', 'a2']);
    expect(pedidas.single.url.path, endsWith('/api/chat/v1/notificaciones'));

    await c.marcarLeida(c.items.first);
    expect(c.noLeidas, 1);
    expect(c.items.first.leida, isTrue);
    expect(pedidas.last.method, 'POST');
    expect(pedidas.last.url.path, endsWith('/notificaciones/a1/leer'));
    await c.marcarLeida(c.items.first);
    expect(pedidas.where((r) => r.method == 'POST').length, 1, reason: 'una leída no se vuelve a marcar');

    expect(await c.marcarTodas(), 'No se pudo.');
    expect(c.noLeidas, 1, reason: 'si el servidor no las marcó, siguen sin leer');
    falla = false;
    expect(await c.marcarTodas(), isNull);
    expect(c.noLeidas, 0);
    expect(c.items.every((n) => n.leida), isTrue);
    c.dispose();
  });

  testWidgets('la campana de Chats: el número en rojo, la lista, tocar marca leída y «marcar todas»', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    var todasLeidas = false;
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      final ruta = r.url.path;
      if (ruta.endsWith('/notificaciones/leer-todas')) {
        todasLeidas = true;
        return respuestaJson({'success': true, 'msg': 'Todas las notificaciones quedaron como leídas.'});
      }
      if (ruta.endsWith('/leer')) return respuestaJson({'success': true, 'msg': 'Marcada como leída.'});
      if (ruta.endsWith('/notificaciones')) {
        return respuestaJson({
          'success': true,
          'no_leidas': todasLeidas ? 0 : 2,
          'items': [
            avisoJson(id: 'a1', leida: todasLeidas),
            avisoJson(id: 'a2', msg: 'Carga por verificar: SC-0012 de Maturín', leida: todasLeidas, icono: '📦'),
            avisoJson(id: 'a3', msg: 'Tu pedido quedó autorizado', leida: true, icono: '✅'),
          ],
        });
      }
      return respuestaJson({'ok': true, 'conversaciones': [conversacionJson(id: 1, titulo: 'Ventas Oriente', tipo: 'grupo')]});
    }));
    final campana = CampanaEstado(api, observarCicloDeVida: false);
    await campana.cargar();
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AppEstado(api: api, almacen: AlmacenFalso())),
        ChangeNotifierProvider.value(value: chats),
      ],
      child: MaterialApp(home: ChatsPantalla(campana: campana)),
    ));

    final boton = find.byTooltip('Notificaciones');
    expect(boton, findsOneWidget);
    expect(find.descendant(of: boton, matching: find.text('2')), findsOneWidget, reason: 'las sin leer, en la insignia');

    await tester.tap(boton);
    await tester.pumpAndSettle();
    expect(find.text('Notificaciones'), findsOneWidget);
    expect(find.text('2 sin leer'), findsOneWidget);
    expect(find.text('Pedido por autorizar'), findsOneWidget);
    expect(find.text('2026/0271 de GHMOIL'), findsOneWidget);
    expect(find.text('Carga por verificar'), findsOneWidget);
    expect(find.text('Tu pedido quedó autorizado'), findsOneWidget);
    expect(find.text('17 de octubre de 2025'), findsNWidgets(3), reason: 'hace cuánto llegó');
    expect(find.text('Ver todas en el sistema'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'GET' && r.url.path.endsWith('/notificaciones')).length, 2, reason: 'al abrir la lista se pide otra vez');

    await tester.tap(find.text('Pedido por autorizar'));
    await tester.pumpAndSettle();
    expect(pedidas.last.method, 'POST');
    expect(pedidas.last.url.path, endsWith('/notificaciones/a1/leer'));
    expect(find.text('1 sin leer'), findsOneWidget, reason: 'tocarla la deja leída al instante');
    expect(find.text('Notificaciones'), findsOneWidget, reason: 'sin enlace ni ficha: se queda en la lista');

    await tester.tap(find.byTooltip('Marcar todas como leídas'));
    await tester.pumpAndSettle();
    expect(pedidas.last.url.path, endsWith('/notificaciones/leer-todas'));
    expect(find.text('Todo leído'), findsOneWidget);
    expect(find.text('Todas quedaron como leídas.'), findsOneWidget);
    final marcar = find.widgetWithIcon(IconButton, Icons.done_all_rounded);
    expect(tester.widget<IconButton>(marcar).onPressed, isNull, reason: 'no queda nada por marcar');

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Ventas Oriente'), findsOneWidget);
    expect(find.descendant(of: find.byTooltip('Notificaciones'), matching: find.byType(Text)), findsNothing, reason: 'sin sin leer, sin insignia');

    chats.dispose();
    campana.dispose();
  });

  testWidgets('sin red la primera vez: el aviso con «Reintentar»; vacía, lo dice', (tester) async {
    telefono(tester);
    var hayRed = false;
    final api = Api(cliente: MockClient((r) async {
      if (!hayRed) throw http.ClientException('sin red');
      return respuestaJson({'success': true, 'no_leidas': 0, 'items': []});
    }));
    final campana = CampanaEstado(api, observarCicloDeVida: false);
    await tester.pumpWidget(MaterialApp(home: NotificacionesPantalla(campana: campana)));
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión.'), findsOneWidget);

    hayRed = true;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('No tienes notificaciones.'), findsOneWidget);
    expect(find.text('Todo leído'), findsOneWidget);
    campana.dispose();
  });

  testWidgets('tocar un aviso de devolución abre ProcesoDevolucionPantalla nativo sin salir a la web', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/notificaciones')) {
        return respuestaJson({
          'success': true,
          'no_leidas': 1,
          'items': [
            avisoJson(
              id: 'd113',
              msg: 'La solicitud de devolución #113 (factura 136107) está "Pendiente" y espera el paso: Verificada por Almacén.',
              link: 'https://sistema.grupohmvenezuela.com/return-requests/113',
              icono: '↩️',
            ),
          ],
        });
      }
      if (r.url.path.endsWith('/leer')) return respuestaJson({'success': true});
      if (r.url.path.endsWith('/mi-panel/proceso/devoluciones/113')) {
        return respuestaJson({
          'success': true,
          'id': 113,
          'folio': 'Devolución #113',
          'factura': '136107',
          'cliente': 'GABRIEL ALEJANDRO RUIZ ROJAS',
          'tipo': 'contado',
          'tipo_label': 'Contado',
          'monto': 61.75,
          'tienda': 'GHM OIL GTO',
          'solicitante': 'DAVID CONTRERAS',
          'hace': 'Hoy',
          'estado': 'pendiente',
          'estado_label': 'Pendiente',
          'motivo': 'Cambio de aceite',
          'acciones': ['verificar', 'rechazar'],
          'lineas': [],
          'factura_info': {'numero': '136107', 'fecha': '30/12/2026', 'total': 61.75},
          'historial': [],
          'admite_fotos': true,
          'pide_rostro': true,
          'url': 'https://sistema.grupohmvenezuela.com/return-requests/113',
        });
      }
      return respuestaJson({'ok': true});
    }));
    final campana = CampanaEstado(api, observarCicloDeVida: false);
    await tester.pumpWidget(MaterialApp(home: NotificacionesPantalla(campana: campana)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Toca para ver la devolución'), findsOneWidget);
    await tester.tap(find.textContaining('solicitud de devolución #113').first);
    await tester.pumpAndSettle();

    expect(find.text('Verificar la mercancía · #113'), findsOneWidget);
    expect(find.text('GABRIEL ALEJANDRO RUIZ ROJAS'), findsOneWidget);
    expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/proceso/devoluciones/113')), isTrue);
    campana.dispose();
  });
}
