import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/pantallas/chats.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

void main() {
  testWidgets('el buscador en ChatsPantalla no sufre doble recorte cuando abre el teclado', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = Api(
      cliente: MockClient((r) async {
        if (r.url.path.endsWith('/conversaciones')) {
          return respuestaJson({
            'ok': true,
            'conversaciones': [
              {
                'id': 1,
                'tipo': 'grupo',
                'es_propia': false,
                'titulo': 'Grupo Figueroa',
                'subtitulo': 'Operaciones',
                'otro_usuario_id': 0,
                'en_linea': false,
                'favorito': false,
                'archivado': false,
                'silenciado': false,
                'no_leidos': 0,
                'menciones': 0,
                'comentarios': 0,
                'ultimo_leido_id': 1,
                'ultimo_mensaje_id': 1,
                'ultimo_mensaje_texto': 'Hola',
                'fecha_ultimo_mensaje': '2026-12-08 10:00:00',
              },
            ],
          });
        }
        return respuestaJson({'ok': true, 'carpetas': [], 'celebraciones': [], 'mensajes': [], 'contactos': []});
      }),
    );

    final almacen = AlmacenFalso();
    final app = AppEstado(api: api, almacen: almacen);
    final chats = ChatsEstado(api, observarCicloDeVida: false);
    addTearDown(chats.dispose);
    await chats.cargar();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppEstado>.value(value: app),
          ChangeNotifierProvider<ChatsEstado>.value(value: chats),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
            child: Scaffold(
              body: ChatsPantalla(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Buscar'));
    await tester.pumpAndSettle();

    final listBox = tester.renderObject<RenderBox>(find.byType(ListView).last);
    // Con 800px totales - 300px de teclado - ~56px de cabecera = ~444px disponibles.
    // Si hubiera doble recorte seria ~144px.
    expect(listBox.size.height, greaterThan(350));
  });
}
