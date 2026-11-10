import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// La ficha de un cierre de caja recibido con faltante (0.9.34, 10 nov 2026, `Revision::ficha` y `AvisoCierreCaja`): un bloque
// rojo bajo las cifras («lo asume la tienda») y, en la de la revisión, sin repetir la instrucción, como la web.

FichaAccion ficha(Map<String, dynamic> snap) => FichaAccion(clave: 'cierre_caja', entidadTipo: 'cierre_caja', entidadId: 812, snapshot: snap);

Map<String, dynamic> revision({bool conFaltante = true}) => {
      'titulo': conFaltante ? 'Cierre de caja recibido con faltante' : 'Cierre de caja recibido',
      'evento': 'recibido',
      'id': '812',
      'cajero': 'María Gil',
      'dia': 'lun',
      'fecha': '10/11/2026',
      'tiendas': 'GHM Maturín',
      'operaciones': '1.247,00',
      'total': '1.234,50',
      'diferencia': '-12,50',
      'color': 'mal',
      'n_ok': 1,
      'n_campos': 2,
      'n_soportes': 0,
      'n_rech': 0,
      'cajas': [],
      'con_faltante': conFaltante,
      'faltante': conFaltante ? '12,50' : '',
      'instruccion': conFaltante ? 'Recibido con faltante de \$ 12,50: lo asume la tienda.' : '',
      'quien': 'Marcos',
      'cuando': '10/11/2026 6:10 pm',
    };

Future<void> pintar(WidgetTester tester, Map<String, dynamic> snap) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: TarjetaFicha(ficha: ficha(snap), contexto: ContextoFicha(api: Api()))))),
  ));
  await tester.pump();
}

void main() {
  testWidgets('recibido con faltante: el bloque rojo y sin repetir la instrucción', (tester) async {
    await pintar(tester, revision());
    expect(find.byKey(const ValueKey('cierre_con_faltante')), findsOneWidget);
    expect(find.text('⚠️ Recibido con faltante de \$ 12,50 · Lo asume la tienda'), findsOneWidget);
    expect(find.text('Recibido con faltante de \$ 12,50: lo asume la tienda.'), findsNothing, reason: 'la instrucción no se repite');
    expect(tester.takeException(), isNull);
  });

  testWidgets('la de los eventos (formato «evento») también lo enseña', (tester) async {
    await pintar(tester, {...revision(), 'formato': 'evento', 'evento': 'recibido', 'instruccion': '', 'estado': 'Recibido'});
    expect(find.byKey(const ValueKey('cierre_con_faltante')), findsOneWidget);
  });

  testWidgets('sin faltante, nada en rojo', (tester) async {
    await pintar(tester, revision(conFaltante: false));
    expect(find.byKey(const ValueKey('cierre_con_faltante')), findsNothing);
  });
}
