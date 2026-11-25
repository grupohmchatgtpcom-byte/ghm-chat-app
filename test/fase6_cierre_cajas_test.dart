import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/cierre_cajas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

Map<String, dynamic> listaJson() => {
      'success': true,
      'pendientes': [
        {'id': 812, 'fecha': '22/10/2026', 'dia': 'jue', 'cajero': 'María Gil', 'tiendas': 'GHM Maturín', 'n_cajas': 1, 'total': '1.234,50', 'diferencia': '0,00', 'color': 'ok', 'campos': 2, 'soportes': 1, 'corregido': false, 'devuelto_por': '', 'devuelto_en': '', 'por_corregir': 0},
      ],
      'devueltos': [],
    };

Map<String, dynamic> cierreJson() => {
      'success': true,
      'cierre': {
        'id': 812,
        'fecha': '22/10/2026',
        'dia': 'jue',
        'cajero': 'María Gil',
        'tiendas': 'GHM Maturín',
        'total': '1.234,50',
        'diferencia': '0,00',
        'color': 'ok',
        'estado': 'pendiente',
        'por_recibir': true,
        'completo': true,
        'corregido': false,
        'devolucion': null,
        'recibido': null,
        'revision': null,
        'cajas': [
          {
            'id': 5531,
            'tienda': 'GHM Maturín',
            'numero': '1',
            'total': '1.234,50',
            'observacion': '',
            'campos': [
              {'clave': 'dolares', 'etiqueta': 'Dólares en efectivo', 'valor': '\$ 100,00', 'grupo': 'dolares', 'soportes': []},
              {'clave': 'transferencia', 'etiqueta': 'Transferencias', 'valor': 'Bs 15.000,00', 'grupo': 'bolivares', 'soportes': ['transferencia:0']},
            ],
            'soportes': [
              {'clave': 'transferencia:0', 'etiqueta': 'Transferencia 1', 'tipo': 'transferencia', 'url': 'https://example.com/x.pdf', 'pdf': true},
            ],
            'antes': {'campos': [], 'soportes': [], 'corregida': false},
          },
        ],
      },
    };

void main() {
  testWidgets('recibir: todo marcado y nada rechazado manda «recibir» con las claves de cada monto', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.url.path.endsWith('/caja-tienda/chat/lista')) return respuestaJson(listaJson());
      if (r.method == 'GET') return respuestaJson(cierreJson());
      return respuestaJson({'success': true, 'fichas': 1, 'msg': 'Cierre recibido. La ficha quedó en el chat.'});
    }));
    await tester.pumpWidget(MaterialApp(home: CierreCajasPantalla(api: api, conv: 40)));
    await tester.pumpAndSettle();
    expect(find.text('Por recibir · 1'), findsOneWidget);
    expect(find.text('GHM Maturín'), findsOneWidget);
    expect(find.text('\$ 1.234,50'), findsOneWidget, reason: 'el monto tal como lo escribe el servidor');

    await tester.tap(find.text('María Gil · 1 caja'));
    await tester.pumpAndSettle();
    expect(find.text('Revisado 0 de 2'), findsOneWidget);
    expect(find.text('↩ Devolver para corrección'), findsOneWidget, reason: 'con algo sin marcar se devuelve');

    await tester.tap(find.byTooltip('Monto correcto').first);
    await tester.pump();
    await tester.tap(find.byTooltip('Monto correcto').first);
    await tester.pumpAndSettle();
    expect(find.text('Todo revisado y correcto'), findsOneWidget);
    await tester.tap(find.text('✓ Marcar recibido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcar recibido'));
    await tester.pumpAndSettle();

    final envio = pedidos.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/caja-tienda/chat/cierres/812'));
    final cuerpo = jsonDecode(envio.body) as Map<String, dynamic>;
    expect(cuerpo['accion'], 'recibir');
    expect((cuerpo['ok'] as List).toSet(), {'5531|dolares', '5531|transferencia'});
    expect(cuerpo['rechazados'], isEmpty);
    expect(cuerpo['conv'], 40);
    expect(find.text('Cierre recibido. La ficha quedó en el chat.'), findsOneWidget);
  });

  testWidgets('devolver pide la observación de al menos 10 caracteres', (tester) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.method == 'GET') return respuestaJson(cierreJson());
      return respuestaJson({'success': true, 'fichas': 1, 'msg': 'Cierre devuelto: al cajero le llegó la ficha con lo que tiene que corregir.'});
    }));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => CierrePantalla(api: api, id: 812, conv: 40))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Monto correcto').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('↩ Devolver para corrección'));
    await tester.pumpAndSettle();
    expect(find.text('Faltan 10 caracteres'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Falta el soporte de la transferencia');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '↩ Devolver para corrección').last);
    await tester.pumpAndSettle();

    final cuerpo = jsonDecode(pedidos.lastWhere((r) => r.method == 'POST').body) as Map<String, dynamic>;
    expect(cuerpo['accion'], 'devolver');
    expect(cuerpo['ok'], ['5531|dolares']);
    expect(cuerpo['observacion'], 'Falta el soporte de la transferencia');
  });

  // «Recibir con faltante» (0.9.34, 10 nov 2026, `Revision::recibir` con `recibir_faltante`): con faltante, algo sin marcar y
  // ningún soporte rechazado se recibe igual; lo asume la tienda.
  Future<List<http.Request>> abrirCierre(WidgetTester tester, Map<String, dynamic> cierre) async {
    final pedidos = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidos.add(r);
      if (r.method == 'GET') return respuestaJson(cierre);
      return respuestaJson({'success': true, 'fichas': 1, 'msg': 'Cierre recibido con faltante de \$ 12,50: lo asume la tienda.'});
    }));
    await tester.pumpWidget(MaterialApp(
      key: UniqueKey(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<String>(builder: (_) => CierrePantalla(api: api, id: 812, conv: 40))),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    return pedidos;
  }

  Map<String, dynamic> conFaltante(double falta, {Map<String, dynamic>? extra}) {
    final j = cierreJson();
    (j['cierre'] as Map<String, dynamic>)
      ..['faltante'] = falta
      ..['diferencia'] = '-12,50'
      ..['color'] = 'mal'
      ..addAll(extra ?? const {});
    return j;
  }

  testWidgets('con faltante y algo sin marcar sale «Recibir con faltante» y manda «recibir_faltante»', (tester) async {
    final pedidos = await abrirCierre(tester, conFaltante(12.5));
    await tester.tap(find.byTooltip('Monto correcto').first);
    await tester.pumpAndSettle();

    expect(find.text('⚠ Recibir con faltante de \$ 12,50'), findsOneWidget);
    expect(find.text('↩ Devolver para corrección'), findsOneWidget, reason: 'devolver sigue estando');
    await tester.tap(find.byKey(const ValueKey('cierre_recibir_faltante')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Falta \$ 12,50. Se recibe así y el faltante lo asume la tienda.'), findsOneWidget);
    expect(find.textContaining('1 monto queda sin marcar.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Recibir con faltante'));
    await tester.pumpAndSettle();

    final cuerpo = jsonDecode(pedidos.lastWhere((r) => r.method == 'POST').body) as Map<String, dynamic>;
    expect(cuerpo['accion'], 'recibir_faltante');
    expect(cuerpo['ok'], ['5531|dolares']);
    expect(cuerpo['rechazados'], isEmpty);
  });

  testWidgets('sin faltante, o con un soporte rechazado, no se ofrece; recibido, lo dice en rojo', (tester) async {
    await abrirCierre(tester, cierreJson());
    expect(find.byKey(const ValueKey('cierre_recibir_faltante')), findsNothing, reason: 'cuadra: no hay faltante');

    await abrirCierre(tester, conFaltante(12.5, extra: {
      'por_recibir': false,
      'estado': 'recibido',
      'recibido': {'por': 'Marcos', 'en': '10/11/2026 6:10 pm', 'observacion': ''},
    }));
    expect(find.text('⚠️ Recibido con faltante de \$ 12,50 · Lo asume la tienda'), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_recibir_faltante')), findsNothing, reason: 'ya recibido: sin pie');
  });

  testWidgets('pestaña Verificar: auto-selecciona si solo verifica, muestra Historial con verificado y permite verificar cierre', (tester) async {
    final pedidos = <http.Request>[];
    var verificado = false;
    final api = Api(
      cliente: MockClient((r) async {
        pedidos.add(r);
        if (r.url.path.endsWith('/caja-tienda/chat/lista')) {
          if (r.url.queryParameters['ver'] == 'recibidos') {
            return respuestaJson({
              'success': true,
              'total': '2.400,00',
              'recibidos': [
                {'id': 900, 'fecha': '24/11/2026', 'dia': 'mar', 'cajero': 'Luis', 'tiendas': 'ABANICO MOTORS', 'n_cajas': 1, 'total': '1.200,00', 'diferencia': '0,00', 'color': 'ok', 'campos': 3, 'soportes': 1, 'recibido_por': 'Rita', 'recibido_en': '24/11 6:00 pm', 'verificado_por': 'Carlos', 'verificado_en': '25/11 8:00 am'},
                {'id': 901, 'fecha': '25/11/2026', 'dia': 'mié', 'cajero': 'Ana', 'tiendas': 'GHM Centro', 'n_cajas': 1, 'total': '1.200,00', 'diferencia': '0,00', 'color': 'ok', 'campos': 2, 'soportes': 1, 'recibido_por': 'Rita', 'recibido_en': '25/11 9:00 am'},
              ],
            });
          }
          return respuestaJson({
            'success': true,
            'permisos': {'recibir': false, 'verificar': true},
            'pendientes': const [],
            'por_verificar': verificado
                ? const []
                : [
                    {'id': 901, 'fecha': '25/11/2026', 'dia': 'mié', 'cajero': 'Ana', 'tiendas': 'GHM Centro', 'n_cajas': 1, 'total': '1.200,00', 'diferencia': '0,00', 'color': 'ok', 'campos': 2, 'soportes': 1, 'recibido_por': 'Rita', 'recibido_en': '25/11 9:00 am'},
                  ],
            'devueltos': const [],
          });
        }
        if (r.method == 'POST' && r.url.path.endsWith('/caja-tienda/chat/cierres/901/verificar')) {
          verificado = true;
          return respuestaJson({'success': true, 'verificado': true, 'msg': 'Cierre #901 verificado y procesado en el flujo de caja.'});
        }
        return respuestaJson({
          'success': true,
          'permisos': {'recibir': false, 'verificar': true},
          'cierre': {
            'id': 901,
            'fecha': '25/11/2026',
            'dia': 'mié',
            'cajero': 'Ana',
            'tiendas': 'GHM Centro',
            'operaciones': '1.200,00',
            'total': '1.200,00',
            'diferencia': '0,00',
            'color': 'ok',
            'estado': verificado ? 'verificado' : 'recibido',
            'estado_clave': verificado ? 'verificado' : 'recibido',
            'estado_label': verificado ? 'Verificado' : 'Recibido · por verificar',
            'por_recibir': false,
            'puede_recibir_ahora': false,
            'puede_verificar_ahora': !verificado,
            'dia_firmado': !verificado,
            'pasos': [
              {'clave': 'cerrada', 'etiqueta': 'Cerrada', 'estado': 'ok'},
              {'clave': 'recibida', 'etiqueta': 'Recibida', 'estado': 'ok'},
              {'clave': 'verificada', 'etiqueta': 'Verificada', 'estado': verificado ? 'ok' : 'actual'},
            ],
            'recibido': {'por': 'Rita', 'en': '25/11 9:00 am', 'observacion': ''},
            'verificado': verificado ? {'por': 'Carlos', 'en': '25/11 10:00 am', 'observacion': 'Todo cuadrado'} : null,
            'historial': [
              {'evento': 'recibido', 'etiqueta': 'Recibido', 'quien': 'Rita', 'cuando': '25/11 9:00 am', 'observacion': '', 'tono': 'ok'},
              if (verificado) {'evento': 'verificado', 'etiqueta': 'Verificado y procesado (Flujo de caja)', 'quien': 'Carlos', 'cuando': '25/11 10:00 am', 'observacion': 'Todo cuadrado', 'tono': 'ok'},
            ],
            'cajas': const [],
          },
        });
      }),
    );

    await tester.pumpWidget(MaterialApp(home: CierreCajasPantalla(api: api, conv: 40)));
    await tester.pumpAndSettle();

    expect(find.text('Verifica y procesa los cierres recibidos al flujo de caja'), findsOneWidget);
    expect(find.text('Verificar · 1'), findsOneWidget);
    // Auto-seleccionó Verificar y ya muestra la tarjeta de #901 sin cambiar de pestaña manualmente.
    expect(find.text('GHM Centro'), findsOneWidget);
    expect(find.text('⏳ Por verificar'), findsOneWidget);

    // Probar Historial primero.
    await tester.tap(find.text('Historial'));
    await tester.pumpAndSettle();
    expect(find.text('✓ Verificado · Carlos · 25/11 8:00 am'), findsOneWidget);
    expect(find.text('⏳ Por verificar'), findsOneWidget);

    // Volver a Verificar y abrir el cierre #901.
    await tester.tap(find.text('Verificar · 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GHM Centro'));
    await tester.pumpAndSettle();

    expect(find.text('Recibido · por verificar'), findsOneWidget);
    expect(find.text('Cerrada'), findsOneWidget);
    expect(find.text('Recibida'), findsOneWidget);
    expect(find.text('Verificada'), findsOneWidget);
    expect(find.textContaining('El día ya está firmado en Flujo de Caja'), findsOneWidget);
    expect(find.text('HISTORIAL DEL CIERRE'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Todo cuadrado');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('cierre_verificar_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verificar y procesar'));
    await tester.pumpAndSettle();

    final envio = pedidos.lastWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/caja-tienda/chat/cierres/901/verificar'));
    expect(jsonDecode(envio.body), {'observacion': 'Todo cuadrado'});
    expect(find.text('Cierre #901 verificado y procesado en el flujo de caja.'), findsOneWidget);
    expect(find.text('Verificado'), findsOneWidget);
    expect(find.byKey(const ValueKey('cierre_verificar_btn')), findsNothing);
  });
}
