import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/ficha_pedido.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// Los historiales van de arriba hacia abajo, del primer paso al último (Jesús, 20 nov 2026, app 0.9.45): el servidor
// los manda en ese orden (por id) y la app ya no les da la vuelta. Aquí, la ficha del pedido (la de su captura, que
// ponía «Entregado» arriba); el historial del paso del Proceso, el de la transferencia y el de la devolución lo fijan
// `verificacion_negociacion_test`, `proceso_traslados_test` y `proceso_devoluciones_test`. El de cargas y descargas
// (`inventario_panel`) sigue con lo último arriba: no se pidió.

void main() {
  testWidgets('la ficha del pedido pone arriba el primer paso y abajo el último', (tester) async {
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
            'estado': 'completed',
            'estado_label': 'Entregado',
            'paso': 7,
            'paso_v2': 8,
            'denegado': false,
            'vendedor': 'Ana Pérez',
            'fecha': '09/11/2026 09:30',
            'lineas': [],
            'historial': [
              {'label': 'Pedido solicitado', 'usuario': 'Ana Pérez', 'fecha': '09/11/2026 09:30', 'notas': null, 'carta': null},
              {'label': 'Autorizado', 'usuario': 'Luis Gerente', 'fecha': '09/11/2026 10:02', 'notas': null, 'carta': null},
              {'label': 'Entregado', 'usuario': 'Pedro Chofer', 'fecha': '10/11/2026 15:40', 'notas': null, 'carta': null},
            ],
          },
          'acciones': [],
          'puede_ver': true,
        })));
    await tester.pumpWidget(MaterialApp(home: FichaPedidoPantalla(api: api, mensajeId: 5)));
    await tester.pumpAndSettle();
    final ultimo = find.text('Entregado · Pedro Chofer');
    await tester.scrollUntilVisible(ultimo, 200, scrollable: find.byType(Scrollable).first);
    final primero = tester.getTopLeft(find.text('Pedido solicitado · Ana Pérez')).dy;
    final medio = tester.getTopLeft(find.text('Autorizado · Luis Gerente')).dy;
    expect(primero, lessThan(medio), reason: 'lo primero que pasó va arriba');
    expect(medio, lessThan(tester.getTopLeft(ultimo).dy), reason: 'y lo último, abajo');
  });
}
