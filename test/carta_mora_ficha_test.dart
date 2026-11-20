import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// La carta de exposición de motivos en el estatus del pedido (app 0.9.30, 9 nov 2026): el paso «Autorizado» de un pedido
// de cliente en mora trae `carta` (`PedidosChat`, la ruta de la web), y la app la abre en PDF con su token
// (`pedidos/{id}/carta-mora/pdf`, `Api\CartaMoraAppController`; lo fija `PedidoCartaMoraTest` en el servidor).

void main() {
  testWidgets('el paso autorizado con carta ofrece verla; los demás, no', (tester) async {
    final api = Api(cliente: MockClient((r) async => respuestaJson({
          'ok': true,
          'mensaje_id': 5,
          'conversacion_id': 30,
          'pedido': {
            'tipo': 'pedido',
            'pedido_id': 77,
            'folio': 'PED-0077',
            'cliente': 'Ferretería El Tornillo',
            'total': 150.5,
            'estado': 'pending_neg',
            'estado_label': 'Por verificar',
            'paso': 2,
            'denegado': false,
            'vendedor': 'Ana Pérez',
            'fecha': '09/11/2026 09:30',
            'lineas': [],
            'historial': [
              {'label': 'Pedido creado', 'usuario': 'Ana Pérez', 'fecha': '09/11/2026 09:30', 'notas': null, 'carta': null},
              {
                'label': 'Autorizado',
                'usuario': 'Luis Gerente',
                'fecha': '09/11/2026 10:02',
                'notas': 'Autorizado por el gerente con exposición de motivos (cliente en mora)',
                'carta': '/sales-order/77/carta-mora',
              },
            ],
          },
          'acciones': [],
          'puede_ver': true,
        })));
    await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
    await tester.pumpAndSettle();
    // El paso con la carta es el último del historial (del primero al último desde la 0.9.45): se baja hasta su botón.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ver_carta_mora')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('ver_carta_mora')), findsOneWidget, reason: 'solo el paso que trae la carta');
    expect(find.text('Ver la carta de exposición de motivos'), findsOneWidget);
  });
}
