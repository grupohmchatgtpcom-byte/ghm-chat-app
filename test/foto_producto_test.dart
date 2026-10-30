import 'package:chat_ghm/pantallas/visor_imagenes.dart';
import 'package:chat_ghm/ui/foto_producto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// La foto del producto junto a su nombre en el conteo (30 oct 2026).
void main() {
  testWidgets('sin foto, el hueco y nada que tocar; con foto, se abre grande', (tester) async {
    final semantica = tester.ensureSemantics();
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            FotoProducto('', nombre: 'Sin foto'),
            FotoProducto('/uploads/img/aceite.jpg', nombre: 'Aceite 20W50'),
          ],
        ),
      ),
    ));
    await tester.pump();
    expect(find.byIcon(Icons.inventory_2_outlined), findsWidgets, reason: 'el hueco del que no tiene (y del que aún no carga)');
    expect(find.bySemanticsLabel('Ver la foto de Sin foto'), findsNothing);
    expect(find.bySemanticsLabel('Ver la foto de Aceite 20W50'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Ver la foto de Aceite 20W50'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(VisorImagenes), findsOneWidget);
    expect(find.text('Aceite 20W50'), findsWidgets, reason: 'el visor lleva el nombre');
    semantica.dispose();
  });
}
