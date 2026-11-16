import 'dart:io';

import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/navidad.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// El tema de Navidad (4 nov 2026): se pone solo el 15 de noviembre, se quita solo en enero, se puede cambiar, y es una
// sorpresa hasta ese día.

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final a = Apariencia.instancia;

  setUp(a.reiniciar);
  tearDown(a.reiniciar);

  test('es el último tema: los temas se guardan por su posición', () {
    expect(temasChat[indiceTemaNavidad].nombre, 'Navidad');
    expect(indiceTemaNavidad, temasChat.length - 1);
  });

  test('de noche el fondo sigue siendo verde pino, y oscuro', () {
    for (final c in Paleta.de(temasChat[indiceTemaNavidad], true).tgFondo) {
      expect(c.g, greaterThan(c.r * 1.5), reason: 'el verde se tiene que notar');
      expect(c.computeLuminance(), lessThan(0.08), reason: 'el texto blanco de las fechas se tiene que leer');
    }
    expect(Paleta.de(temasChat[1], true).tgFondo.first, isNot(temasChat[1].fondo.first));
  });

  test('antes del 15 de noviembre no se ofrece', () {
    expect(a.temasVisibles(DateTime(2026, 11, 14, 23, 59)), isNot(contains(indiceTemaNavidad)));
    expect(a.temasVisibles(DateTime(2026, 11, 15)), contains(indiceTemaNavidad));
    expect(a.temasVisibles(DateTime(2026, 12, 31)), contains(indiceTemaNavidad));
    expect(a.temasVisibles(DateTime(2027, 1, 1)), isNot(contains(indiceTemaNavidad)));
    expect(a.temasVisibles(DateTime(2026, 10, 20)), isNot(contains(indiceTemaNavidad)), reason: 'el día 15 de otro mes no cuenta');
  });

  test('el 15 de noviembre se pone solo y saluda una vez', () {
    a.ponerTema(3);
    a.revisarNavidad(DateTime(2026, 11, 14, 23, 59));
    expect(a.navidad, isFalse);
    expect(a.tomarSaludoNavidad(), isFalse);

    a.revisarNavidad(DateTime(2026, 11, 15));
    expect(a.navidad, isTrue);
    expect(a.tomarSaludoNavidad(), isTrue);
    expect(a.tomarSaludoNavidad(), isFalse, reason: 'el saludo sale una sola vez');
  });

  test('quien lo cambia se queda con el suyo, también al llegar diciembre', () {
    a.revisarNavidad(DateTime(2026, 11, 20));
    a.ponerTema(1);
    a.revisarNavidad(DateTime(2026, 12, 3));
    expect(a.navidad, isFalse);
    expect(a.tema, 1);

    // Y lo puede volver a poner.
    a.ponerTema(indiceTemaNavidad);
    expect(a.navidad, isTrue);
    a.revisarNavidad(DateTime(2027, 1, 1));
    expect(a.tema, 1, reason: 'vuelve al que tenía antes de ponerlo');
  });

  test('en enero se quita solo y vuelve al que tenía', () {
    a.ponerTema(2);
    a.revisarNavidad(DateTime(2026, 12, 15));
    expect(a.navidad, isTrue);
    a.revisarNavidad(DateTime(2026, 12, 31, 23, 59));
    expect(a.navidad, isTrue);
    a.revisarNavidad(DateTime(2027, 1, 1));
    expect(a.navidad, isFalse);
    expect(a.tema, 2);
  });

  test('un teléfono que no abre la app en enero se limpia cuando la abre', () {
    a.revisarNavidad(DateTime(2026, 12, 15));
    a.revisarNavidad(DateTime(2027, 3, 8));
    expect(a.navidad, isFalse);
    expect(a.tema, 0);
  });

  test('vuelve a ponerse el año siguiente', () {
    a.revisarNavidad(DateTime(2026, 11, 15));
    a.tomarSaludoNavidad();
    a.revisarNavidad(DateTime(2027, 1, 1));
    a.revisarNavidad(DateTime(2027, 11, 15));
    expect(a.navidad, isTrue);
    expect(a.tomarSaludoNavidad(), isTrue);
  });

  test('la vista previa funciona antes de tiempo y al apagarla vuelve al de siempre', () {
    a.ponerTema(5);
    a.alternarPruebaNavidad();
    expect(a.navidad, isTrue);
    expect(a.temasVisibles(DateTime(2026, 11, 4)), contains(indiceTemaNavidad));
    a.revisarNavidad(DateTime(2026, 11, 4));
    expect(a.navidad, isTrue, reason: 'mientras dure la vista previa no se quita');
    // Con la fecha de antes de la temporada: con la de hoy (desde el 15 nov) queda la Navidad de verdad.
    a.alternarPruebaNavidad(DateTime(2026, 11, 4));
    expect(a.tema, 5);
  });

  test('apagar la vista previa en temporada deja la Navidad de verdad', () {
    a.ponerTema(5);
    a.alternarPruebaNavidad();
    a.alternarPruebaNavidad(DateTime(2026, 11, 20));
    expect(a.navidad, isTrue);
  });

  test('no sale en las novedades: es una sorpresa', () {
    final t = File('assets/novedades.json').readAsStringSync().toLowerCase();
    expect(t, isNot(contains('navidad')));
    expect(t, isNot(contains('navideñ')));
  });

  testWidgets('el gorro, las luces y la nieve se pintan y se apagan sin dejar nada corriendo', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            ConGorro(child: Text('GHM Chat')),
            LucesNavidad(),
            Expanded(child: NieveCayendo()),
          ],
        ),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(GorroNavidad), findsOneWidget);
    expect(find.text('GHM Chat'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('con «quitar animaciones» se queda quieta', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: Scaffold(body: NieveCayendo())),
    ));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('el saludo se cierra con «Gracias»', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () => mostrarSaludoNavidad(context), child: const Text('abrir')))),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('¡Feliz Navidad!'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('navidad_gracias')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('¡Feliz Navidad!'), findsNothing);
  });
}
