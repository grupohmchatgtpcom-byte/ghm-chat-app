import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/pantallas/inicio.dart';
import 'package:chat_ghm/pantallas/nuevo_mensaje.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apoyo.dart';

void main() {
  testWidgets('el botón flotante Nuevo mensaje queda encima de la barra inferior y es tocable', (tester) async {
    SharedPreferences.setMockInitialValues({'ultima_version_vista': '0.9.82+108'});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/conversaciones')) {
          return respuestaJson({
            'ok': true,
            'conversaciones': [conversacionJson(id: 1, titulo: 'Facturacion hm', noLeidos: 7)],
          });
        }
        return respuestaJson({'ok': true, 'carpetas': [], 'celebraciones': [], 'notificaciones': [], 'total': 0, 'contactos': []});
      }),
    );

    final app = AppEstado(api: api, almacen: AlmacenFalso('tok'));
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    await chats.cargar();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppEstado>.value(value: app),
          ChangeNotifierProvider<ChatsEstado>.value(value: chats),
        ],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 28, bottom: 16),
            ),
            child: InicioPantalla(),
          ),
        ),
      ),
    );

    // Avanza más allá de los Future.delayed(1.2s y 3s) de InicioPantalla.initState.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();

    final botonLapiz = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Nuevo mensaje');
    final pestanaPerfil = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Perfil');
    expect(botonLapiz, findsOneWidget);
    expect(pestanaPerfil, findsOneWidget);

    final rectLapiz = tester.getRect(botonLapiz);
    final rectPerfil = tester.getRect(pestanaPerfil);

    // El borde inferior del botón flotante debe quedar completamente por encima de la barra de pestañas.
    expect(rectLapiz.bottom, lessThan(rectPerfil.top - 10));

    // Al tocar el botón flotante no lo tapa la barra inferior y abre NuevoMensajePantalla.
    await tester.tap(botonLapiz);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NuevoMensajePantalla), findsWidgets);

    // Desmontar limpiamente antes de terminar la prueba (CampanaEstado y ChatsEstado tienen timers).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    chats.dispose();
  });
}
