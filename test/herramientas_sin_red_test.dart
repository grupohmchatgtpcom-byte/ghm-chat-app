import 'dart:convert';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/archivos.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/chats_estado.dart';
import 'package:chat_ghm/modelos/conversacion.dart';
import 'package:chat_ghm/pantallas/conversacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// El ⊞ del chat sin señal (30 oct 2026): las herramientas se guardan en el teléfono cada vez que el servidor las da, y sin
// internet el menú abre con esas. Antes no abría, y con él no se llegaba a «Tomar asistencia», que sí trabaja sin red.

const asistencia = {
  'clave': 'asistencia',
  'titulo': 'Tomar asistencia',
  'icono': '🕒',
  'descripcion': 'Marca la entrada y la salida con el rostro.',
  'color': '#0EA5E9',
  'puede_crear': true,
};

const cobro = {'clave': 'cobro', 'titulo': 'Registrar un cobro', 'icono': '💵', 'descripcion': 'Un cobro de CxC.', 'color': '#16A34A', 'puede_crear': true};

/// El grupo 5 abierto con [api] y [local]; devuelve los chats para cerrarlos al final.
Future<ChatsEstado> abrirGrupo(WidgetTester tester, Api api, AlmacenLocal local) async {
  final chats = ChatsEstado(api, observarCicloDeVida: false, local: local);
  final app = AppEstado(api: api, almacen: AlmacenFalso(), local: local, archivos: Archivos(api, carpeta: () => Future.error(StateError('sin disco'))));
  final grupo = Conversacion.fromJson(conversacionJson(id: 5, tipo: 'grupo', titulo: 'TIENDA CENTRO'));
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider.value(value: chats),
    ],
    child: MaterialApp(home: ConversacionPantalla(conversacion: grupo, chats: chats)),
  ));
  await tester.pumpAndSettle();
  return chats;
}

Future<void> cerrar(WidgetTester tester, ChatsEstado chats) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  chats.dispose();
}

/// Todo responde, menos las herramientas cuando [hayRed] es falso.
Api apiCon({required bool Function() hayRed, List<Map<String, dynamic>> herramientas = const [asistencia, cobro]}) {
  return Api(cliente: MockClient((r) async {
    if (r.url.path.endsWith('/ajax/integraciones')) {
      if (!hayRed()) throw http.ClientException('sin red');
      return respuestaJson({'ok': true, 'extensiones': herramientas});
    }
    if (r.url.path.endsWith('/ajax/mensajes')) return respuestaJson({'ok': true, 'mensajes': [], 'max_leido_id': 0, 'hay_mas': false, 'mensajes_fijados': []});
    return respuestaJson({'ok': true, 'conversaciones': [], 'mensajes': []});
  }));
}

void main() {
  testWidgets('con señal se guardan; sin ella el ⊞ abre con las guardadas, lo dice, y la asistencia es de la app', (tester) async {
    final local = AlmacenEnMemoria();
    var red = true;
    final chats = await abrirGrupo(tester, apiCon(hayRed: () => red), local);
    final guardadas = jsonDecode(local.datos['u0_herramientas_5'] ?? '[]') as List;
    expect(guardadas.map((h) => (h as Map)['clave']), ['asistencia', 'cobro'], reason: 'al abrir el chat con señal');
    await cerrar(tester, chats);

    red = false;
    final otra = await abrirGrupo(tester, apiCon(hayRed: () => red), local);
    await tester.tap(find.byTooltip('Herramientas'));
    await tester.pumpAndSettle();
    expect(find.text('Tomar asistencia'), findsOneWidget);
    expect(find.text('Registrar un cobro'), findsOneWidget);
    expect(find.textContaining('Sin conexión: son las que el teléfono tenía guardadas'), findsOneWidget);
    expect(find.text('Por ahora, desde el chat web.'), findsNothing, reason: '«Tomar asistencia» es nativa: no se manda a la web');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await cerrar(tester, otra);
  });

  testWidgets('con señal, el menú no habla de la conexión', (tester) async {
    final chats = await abrirGrupo(tester, apiCon(hayRed: () => true), AlmacenEnMemoria());
    await tester.tap(find.byTooltip('Herramientas'));
    await tester.pumpAndSettle();
    expect(find.text('Tomar asistencia'), findsOneWidget);
    expect(find.textContaining('Sin conexión'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await cerrar(tester, chats);
  });

  testWidgets('sin señal y sin nada guardado, dice que se guardan la primera vez que se abre con internet', (tester) async {
    final chats = await abrirGrupo(tester, apiCon(hayRed: () => false), AlmacenEnMemoria());
    await tester.tap(find.byTooltip('Herramientas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('se guardan en el teléfono la primera vez que lo abres con internet'), findsOneWidget);
    expect(find.text('Tomar asistencia'), findsNothing);
    await cerrar(tester, chats);
  });
}
