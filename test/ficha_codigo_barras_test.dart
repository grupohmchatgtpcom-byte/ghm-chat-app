import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// La ficha de «Códigos de barras» en el chat (app 0.9.33, 10 nov 2026, `AvisoCodigo` en el servidor): sale por las Reglas
// cuando alguien le pone su código a un producto. Antes caía en «trámite» y su «Ver ficha completa» daba 404.

FichaAccion ficha(Map<String, dynamic> snap, {int id = 1305}) =>
    FichaAccion(clave: 'codigo_barras', entidadTipo: 'codigo_barras', entidadId: id, snapshot: snap);

Map<String, dynamic> snapshot({String evento = 'cambiado'}) => {
      'titulo': 'Código de barras',
      'evento': evento,
      'evento_label': evento == 'cambiado' ? 'Código cambiado' : 'Código nuevo',
      'producto_id': 1305,
      'producto': 'ACEITE 20W50 MOGULLF (920ml)',
      'sku': 'AC-20',
      'marca': 'MOGULLF',
      'categoria': 'ACEITES',
      'codigo': '7591234567890',
      'tipo': 'EAN13',
      'interno': false,
      'antes': evento == 'cambiado' ? '2000000013054' : null,
      'origen': 'escaneado',
      'origen_txt': 'Escaneado con la cámara',
      'fotos': [
        {'orden': 1, 'p': 'De frente', 'foto': 'uploads/productos_fotos/a.jpg', 'nueva': true},
        {'orden': 2, 'p': 'Por detrás', 'foto': 'uploads/productos_fotos/b.jpg', 'nueva': false},
      ],
      'fotos_nuevas': 1,
      'carga_id': 88,
      'quien': 'María Figueroa',
      'fecha': '10/11/2026',
      'hora': '02:15 pm',
      'link': '/chat/mi-panel/codigos-barras',
    };

void main() {
  test('es su tipo de ficha (no un trámite) y su hilo es el del producto', () {
    expect(tipoDeFicha(ficha(snapshot())), TipoFicha.codigoBarras);
    final c = comentariosDe(ficha(snapshot()));
    expect(c?.tipo, 'codigo_barras');
    expect(c?.id, 1305, reason: 'avisos/hilos/codigo_barras/{producto}');
    expect(comentariosDe(ficha({...snapshot(), 'producto_id': 77}, id: 0))?.id, 77, reason: 'sin entidad, el del snapshot');
  });

  testWidgets('la tarjeta: el producto, el código (y el de antes), sus fotos, quién y «Ver el producto»', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: TarjetaFicha(ficha: ficha(snapshot()), contexto: ContextoFicha(api: Api()))))),
    ));
    await tester.pump();
    expect(find.text('Código cambiado'), findsOneWidget);
    expect(find.text('ACEITE 20W50 MOGULLF (920ml)'), findsOneWidget);
    expect(find.text('7591234567890'), findsOneWidget);
    expect(find.text('Antes: 2000000013054'), findsOneWidget);
    expect(find.text('Nueva'), findsOneWidget, reason: 'la foto nueva de esta carga');
    expect(find.text('María Figueroa'), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha_ver_producto_codigo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
