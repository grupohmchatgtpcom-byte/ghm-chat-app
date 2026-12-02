import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';

void main() {
  test('ordenarHerramientas prioriza favoritas y luego uso frecuente respetando en_chat', () {
    final lista = [
      {'clave': 'solicitud_pago', 'titulo': 'Solicitud de pago', 'usos': 0, 'favorita': false},
      {'clave': 'egreso', 'titulo': 'Nuevo egreso', 'usos': 1, 'favorita': false},
      {'clave': 'ingreso', 'titulo': 'Nuevo ingreso', 'usos': 4, 'favorita': false},
      {'clave': 'catalogo', 'titulo': 'Catálogo', 'usos': 0, 'favorita': true},
      {'clave': 'pos', 'titulo': 'POS', 'usos': 10, 'favorita': true, 'en_chat': false},
    ];

    final ordenada = ordenarHerramientas(lista);
    expect(ordenada.map((e) => e['clave']).toList(), ['catalogo', 'ingreso', 'egreso', 'solicitud_pago', 'pos']);
  });

  testWidgets('elegirHerramienta filtra por texto sin tildes, filtra favoritas y alterna estrella', (tester) async {
    final lista = [
      {'clave': 'ingreso', 'titulo': 'Nuevo ingreso', 'subtitulo': 'Caja', 'descripcion': 'Entrada de dinero', 'icono': '💰', 'color': '#16A34A', 'usos': 3, 'favorita': false},
      {'clave': 'catalogo', 'titulo': 'Catálogo de productos', 'subtitulo': 'Catálogo', 'descripcion': 'Buscar artículos', 'icono': '🏷️', 'color': '#0891B2', 'usos': 0, 'favorita': false},
    ];

    String? toggledClave;
    bool? toggledValor;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                elegirHerramienta(
                  context,
                  lista,
                  onToggleFavorita: (clave, fav) async {
                    toggledClave = clave;
                    toggledValor = fav;
                    return true;
                  },
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    // Muestra el contador de usos frecuentes
    expect(find.text('3 usos'), findsOneWidget);

    // Filtrar por texto sin tilde: "catalogo" encuentra "Catálogo de productos"
    await tester.enterText(find.byKey(const ValueKey('herramientas_busqueda')), 'catalogo');
    await tester.pumpAndSettle();
    expect(find.text('Catálogo de productos'), findsOneWidget);
    expect(find.text('Nuevo ingreso'), findsNothing);

    // Limpiar búsqueda
    await tester.tap(find.byKey(const ValueKey('herramientas_busqueda_limpiar')));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo ingreso'), findsOneWidget);

    // Marcar Catálogo como favorita
    await tester.tap(find.byKey(const ValueKey('herramienta_fav_catalogo')));
    await tester.pumpAndSettle();
    expect(toggledClave, 'catalogo');
    expect(toggledValor, true);
    expect(find.text('⭐ Favoritas (1)'), findsOneWidget);

    // Filtrar por Favoritas
    await tester.tap(find.byKey(const ValueKey('herramientas_chip_favoritas')));
    await tester.pumpAndSettle();
    expect(find.text('Catálogo de productos'), findsOneWidget);
    expect(find.text('Nuevo ingreso'), findsNothing);
  });
}
