import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_inventario.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// Un conteo devuelto a Operaciones, como lo arma `AvisoConteo::ficha` (29 oct 2026): los campos de la descarga más
/// los suyos (fase, faltante, sobrante, neta, líder).
Map<String, dynamic> conteoSnap(int id, {Map<String, dynamic> cambios = const {}}) => {
      'formato': 'evento',
      'evento': 'devuelto',
      'evento_label': 'Devuelto',
      'titulo': 'Devuelto a Operaciones',
      'emoji': '↩️',
      'color_cab': '#0e7490',
      'id': id,
      'numero': 'Conteo #$id',
      'tienda': 'GHMOIL',
      'contraparte_et': 'Analista',
      'contraparte': 'Ana Pérez',
      'documento_et': 'Ajuste de stock',
      'documento': '',
      'compra': '',
      'solicitante': '',
      'estado': 'Revisión de Operaciones',
      'estado_clave': 'aceptado',
      'estado_color': 'teal',
      'estado_detalle': 'DEVUELTO A OPERACIONES 28/10/2026 10:05 por Henry: faltan las cajas del fondo',
      'presidencia': '',
      'presidencia_hecho': false,
      'fase': 3,
      'fase_nombre': 'Revisión de Operaciones',
      'productos': 9,
      'unidades': '41',
      'faltante_u': 3,
      'sobrante_u': 1,
      'monto_faltante': 25,
      'monto_sobrante': 10,
      'neta': -15,
      'lider': 'Carlos Ruiz',
      'lineas': [
        {'producto': 'Aceite 20W50', 'cantidad': 'Falta 2 · \$20,00'},
        {'producto': 'Filtro de aire', 'cantidad': 'Sobra 1'},
      ],
      'mas_lineas': 3,
      'detalle': 'faltan las cajas del fondo',
      'quien': 'Henry Maurera',
      'cuando': '28/10/2026 10:05 am',
      'link': '/inventory-counts/$id',
      ...cambios,
    };

FichaAccion fichaConteo(Map<String, dynamic> snap) =>
    FichaAccion(clave: 'conteo', entidadTipo: 'conteo', entidadId: snap['id'] as int, snapshot: snap);

/// El servidor de mentira: el GET de los botones contesta [fichas] y el POST de un paso, [alHacer].
Api apiCon(List<http.Request> pedidas, {Map<String, dynamic> fichas = const {}, http.Response? alHacer}) => Api(
      cliente: MockClient((r) async {
        pedidas.add(r);
        if (r.method == 'POST') return alHacer ?? respuestaJson({'ok': true, 'msg': 'Listo.'});
        return respuestaJson({'ok': true, 'tipo': r.url.queryParameters['tipo'] ?? '', 'fichas': fichas});
      }),
    );

Future<void> pintar(WidgetTester tester, Api api, FichaAccion f, {bool enHilo = false}) => tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api, mensajeId: 9, enHilo: enHilo))),
      ),
    ));

const _analizar = {
  'clave': 'analizar',
  'etiqueta': 'Revisar y enviar a aprobación',
  'estilo': 'principal',
  'pide_texto': true,
  'obligatoria': true,
  'pregunta': 'Análisis de Operaciones',
  'ayuda': 'Pasa a la aprobación de administración.',
  'max': 5000,
  'borrador': 'Las 2 cajas de aceite estaban en el depósito de atrás.',
};

/// La ficha del conteo de inventario en el chat (29 oct 2026): `renderizarTarjetaInventario` de la web con `conteo`.
void main() {
  test('sin el sello de una devolución o de un rechazo, como la web', () {
    expect(sinSelloDelConteo('DEVUELTO A OPERACIONES 28/10/2026 10:05 por Henry: faltan cajas'), 'Henry: faltan cajas');
    expect(sinSelloDelConteo('RECHAZADO 28/10/2026 09:15 por Luis: recontar'), 'Luis: recontar');
    expect(sinSelloDelConteo('Devuelto de "analizado" a "aceptado" por Henry: otra vez'), 'Henry: otra vez');
    expect(sinSelloDelConteo('Esperando al líder de tienda'), 'Esperando al líder de tienda');
    expect(CifrasDelConteo.monto(-15), '−\$15,00', reason: 'el signo de menos de la web, no un guion');
  });

  testWidgets('un conteo tiene su tarjeta (no la de trámite): el dinero, la neta, el líder y sus productos', (tester) async {
    final f = fichaConteo(conteoSnap(701));
    expect(tipoDeFicha(f), TipoFicha.conteo, reason: 'antes caía en trámite y su «Ver Ficha Completa» daba 404');
    expect(comentariosDe(f)?.tipo, 'conteo', reason: 'su hilo de comentarios es el del conteo');
    expect(comentariosDe(f)?.titulo, 'Conteo #701 · GHMOIL');
    expect(f.titulo, 'Conteo de inventario');

    final pedidas = <http.Request>[];
    await pintar(tester, apiCon(pedidas), f);
    await tester.pumpAndSettle();

    expect(pedidas.single.url.path, endsWith('/ajax/ficha_inventario'));
    expect(pedidas.single.url.queryParameters, {'tipo': 'conteo', 'ids': '701'});
    expect(find.text('Ver Ficha Completa ↗'), findsNothing);
    expect(find.textContaining('Ver Ficha Completa'), findsNothing);

    expect(find.text('↩️ DEVUELTO A OPERACIONES'), findsOneWidget);
    expect(find.text('Conteo #701'), findsOneWidget);
    expect(find.text('GHMOIL'), findsOneWidget);
    expect(find.text('Revisión de Operaciones'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Revisión de Operaciones')).style?.color, const Color(0xFF0E7490), reason: '`teal`, el cian de la web');
    expect(find.text('Henry: faltan las cajas del fondo'), findsOneWidget, reason: 'sin el sello de la devolución');
    expect(find.text('📝 faltan las cajas del fondo'), findsNothing, reason: 'la nota ya la dice la línea del estado');
    expect(find.text('Analista'), findsOneWidget);
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.text('Líder de tienda'), findsOneWidget);
    expect(find.text('Carlos Ruiz'), findsOneWidget);
    expect(find.text('Ajuste de stock'), findsNothing, reason: 'sin ajuste todavía, esa fila no sale');

    expect(find.text('9 PRODUCTOS · 41'), findsOneWidget);
    expect(find.text('\$25,00'), findsOneWidget);
    expect(tester.widget<Text>(find.text('\$25,00')).style?.color, const Color(0xFFDC2626), reason: 'lo que falta, en rojo');
    expect(tester.widget<Text>(find.text('\$10,00')).style?.color, const Color(0xFF15803D), reason: 'lo que sobra, en verde');
    expect(find.text('DIFERENCIA NETA'), findsOneWidget);
    expect(tester.widget<Text>(find.text('−\$15,00')).style?.color, const Color(0xFFDC2626), reason: 'falta más de lo que sobra');
    expect(tester.widget<Text>(find.text('Falta 2 · \$20,00')).style?.color, const Color(0xFFDC2626));
    expect(tester.widget<Text>(find.text('Sobra 1')).style?.color, const Color(0xFF15803D));
    expect(find.text('y 3 productos más con diferencia'), findsOneWidget);
    expect(find.text('Ver el conteo ↗'), findsOneWidget);
    expect(find.text('Abrir ↗'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('una neta a favor sale en verde y la nota que no repite el estado se enseña', (tester) async {
    final pedidas = <http.Request>[];
    await pintar(
      tester,
      apiCon(pedidas),
      fichaConteo(conteoSnap(702, cambios: {
        'titulo': 'Conteo terminado',
        'estado': 'Por aceptar en la tienda',
        'estado_color': 'warning',
        'estado_detalle': '',
        'detalle': 'Conté también el depósito',
        'monto_faltante': 0,
        'monto_sobrante': 12.5,
        'neta': 12.5,
        'lider': '',
      })),
    );
    await tester.pumpAndSettle();
    expect(find.text('📝 Conté también el depósito'), findsOneWidget);
    expect(tester.widget<Text>(find.text('\$12,50').last).style?.color, const Color(0xFF15803D));
    expect(find.text('Líder de tienda'), findsNothing, reason: 'sin líder, la fila no sale');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('«Revisar y enviar a aprobación» trae escrito su borrador, admite 5000 y manda el paso del conteo', (tester) async {
    final pedidas = <http.Request>[];
    final api = apiCon(
      pedidas,
      fichas: {
        '703': {'existe': true, 'estado': 'Revisión de Operaciones', 'estado_color': 'teal', 'presidencia': '', 'presidencia_hecho': false, 'acciones': [_analizar]},
      },
      alHacer: respuestaJson({'ok': true, 'msg': 'Conteo enviado a aprobación.'}),
    );
    await pintar(tester, api, fichaConteo(conteoSnap(703)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Revisar y enviar a aprobación'));
    await tester.pumpAndSettle();
    expect(find.text('Análisis de Operaciones'), findsOneWidget);
    final campo = tester.widget<TextField>(find.byType(TextField));
    expect(campo.controller?.text, 'Las 2 cajas de aceite estaban en el depósito de atrás.', reason: 'el análisis que administración devolvió');
    expect(campo.maxLength, 5000);
    await tester.enterText(find.byType(TextField), 'Revisado: faltan 2 cajas de aceite.');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();

    expect(pedidas.singleWhere((r) => r.method == 'POST').bodyFields,
        {'tipo': 'conteo', 'id': '703', 'accion': 'analizar', 'nota': 'Revisado: faltan 2 cajas de aceite.'});
    expect(find.text('✅ Conteo enviado a aprobación.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('con un cierre de caja pendiente el paso no se hace y dice por qué (423)', (tester) async {
    final pedidas = <http.Request>[];
    final api = apiCon(
      pedidas,
      fichas: {
        '704': {
          'existe': true,
          'estado': 'Aprobado',
          'estado_color': 'success',
          'presidencia': '',
          'presidencia_hecho': false,
          'acciones': [
            {'clave': 'aplicar', 'etiqueta': 'Aplicar el ajuste', 'estilo': 'principal', 'pide_texto': false},
          ],
        },
      },
      alHacer: respuestaJson({'ok': false, 'error': 'Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.'}, 423),
    );
    await pintar(tester, api, fichaConteo(conteoSnap(704)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar el ajuste'));
    await tester.pumpAndSettle();
    final campo = find.byType(TextField);
    expect(campo, findsNothing, reason: 'este paso no pide texto');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirmar'));
    await tester.pumpAndSettle();
    expect(find.text('⚠️ Tienes cierres de caja pendientes: ciérralos para seguir usando el sistema.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
