import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/elegir_hora.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// El reloj fácil (13 nov 2026): en español el reloj de Material salía en 24 horas y sin a. m. / p. m.

void telefono(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

/// Abre el reloj desde un botón y deja en [r] lo que devuelve.
Future<void> abrir(WidgetTester t, TimeOfDay inicial, void Function(TimeOfDay?) r) async {
  await t.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (c) => Center(
          child: TextButton(onPressed: () async => r(await elegirHora(c, inicial: inicial, titulo: 'Hora límite')), child: const Text('abrir')),
        ),
      ),
    ),
  ));
  await t.tap(find.text('abrir'));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  test('la hora en 12 con a. m. y p. m.', () {
    expect(horaDoce(const TimeOfDay(hour: 17, minute: 30)), '5:30 p. m.');
    expect(horaDoce(const TimeOfDay(hour: 0, minute: 5)), '12:05 a. m.');
    expect(horaDoce(const TimeOfDay(hour: 12, minute: 0)), '12:00 p. m.');
    expect(horaDoce(const TimeOfDay(hour: 9, minute: 0)), '9:00 a. m.');
  });

  testWidgets('abre con la hora en 12 y devuelve la de 24 al tocar «Listo»', (t) async {
    telefono(t);
    TimeOfDay? r;
    await abrir(t, const TimeOfDay(hour: 17, minute: 30), (v) => r = v);
    expect(find.text('Hora límite'), findsOneWidget);
    expect(find.byKey(const ValueKey('hora_previa')), findsOneWidget);
    expect(find.text('5:30 p. m.'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('hora_am')));
    await t.tap(find.byKey(const ValueKey('hora_h_9')));
    await t.tap(find.byKey(const ValueKey('hora_m_15')));
    await t.pump();
    expect(find.text('9:15 a. m.'), findsOneWidget);
    expect(find.text('Listo · 9:15 a. m.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('hora_listo')));
    await t.pumpAndSettle();
    expect(r, const TimeOfDay(hour: 9, minute: 15));
  });

  testWidgets('las 12: a. m. es la medianoche y p. m. el mediodía', (t) async {
    telefono(t);
    TimeOfDay? r;
    await abrir(t, const TimeOfDay(hour: 8, minute: 0), (v) => r = v);
    await t.tap(find.byKey(const ValueKey('hora_h_12')));
    await t.tap(find.byKey(const ValueKey('hora_pm')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('hora_listo')));
    await t.pumpAndSettle();
    expect(r, const TimeOfDay(hour: 12, minute: 0));

    await abrir(t, const TimeOfDay(hour: 8, minute: 0), (v) => r = v);
    await t.tap(find.byKey(const ValueKey('hora_h_12')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('hora_listo')));
    await t.pumpAndSettle();
    expect(r, const TimeOfDay(hour: 0, minute: 0));
  });

  testWidgets('un minuto que no es de 5 en 5 se respeta hasta que se toque otro', (t) async {
    telefono(t);
    TimeOfDay? r;
    await abrir(t, const TimeOfDay(hour: 14, minute: 33), (v) => r = v);
    expect(find.text('2:33 p. m.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('hora_h_3')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('hora_listo')));
    await t.pumpAndSettle();
    expect(r, const TimeOfDay(hour: 15, minute: 33));
  });

  testWidgets('cerrarla sin «Listo» no cambia nada', (t) async {
    telefono(t);
    var llamado = false;
    TimeOfDay? r = const TimeOfDay(hour: 1, minute: 1);
    await abrir(t, const TimeOfDay(hour: 10, minute: 0), (v) {
      llamado = true;
      r = v;
    });
    await t.tap(find.byKey(const ValueKey('hora_h_4')));
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(llamado, isTrue);
    expect(r, isNull);
  });

  testWidgets('cabe en 360 de ancho y de noche', (t) async {
    telefono(t);
    Apariencia.instancia.ponerModo('nocturno');
    TimeOfDay? r;
    await abrir(t, const TimeOfDay(hour: 23, minute: 55), (v) => r = v);
    expect(t.takeException(), isNull);
    expect(find.text('11:55 p. m.'), findsOneWidget);
    // Los doce botones de cada rejilla se ven y se tocan.
    for (final h in [1, 6, 7, 12]) {
      expect(t.getSize(find.byKey(ValueKey('hora_h_$h'))).width, greaterThanOrEqualTo(44));
    }
    await t.tap(find.byKey(const ValueKey('hora_m_0')));
    await t.tap(find.byKey(const ValueKey('hora_listo')));
    await t.pumpAndSettle();
    expect(r, const TimeOfDay(hour: 23, minute: 0));
  });
}
