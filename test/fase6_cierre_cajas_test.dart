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
}
