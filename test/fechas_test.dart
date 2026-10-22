import 'package:chat_ghm/ui/fechas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ahora = DateTime(2026, 10, 17, 10, 15);

  test('la hora como se dice en Venezuela', () {
    expect(horaCorta(DateTime(2026, 10, 17, 7, 38)), '7:38 a. m.');
    expect(horaCorta(DateTime(2026, 10, 17, 15, 5)), '3:05 p. m.');
    expect(horaCorta(DateTime(2026, 10, 17, 0, 0)), '12:00 a. m.');
    expect(horaCorta(DateTime(2026, 10, 17, 12, 30)), '12:30 p. m.');
  });

  test('la hora dentro de la burbuja, como la PWA', () {
    expect(horaDeBurbuja(DateTime(2026, 10, 17, 16, 11)), '04:11 p. m.');
    expect(horaDeBurbuja(DateTime(2026, 10, 17, 0, 5)), '12:05 a. m.');
  });

  test('la hora de la lista de chats', () {
    expect(fechaDeLista(DateTime(2026, 10, 17, 7, 38), ahora: ahora), '07:38', reason: 'la PWA la pone en 24 h');
    expect(fechaDeLista(DateTime(2026, 10, 16, 23, 59), ahora: ahora), 'Ayer');
    expect(fechaDeLista(DateTime(2026, 10, 13, 9, 0), ahora: ahora), 'martes');
    expect(fechaDeLista(DateTime(2026, 9, 2, 9, 0), ahora: ahora), '02/09/26');
  });

  test('el separador de día', () {
    expect(separadorDeDia(DateTime(2026, 10, 17, 1), ahora: ahora), 'Hoy');
    expect(separadorDeDia(DateTime(2026, 10, 16, 1), ahora: ahora), 'Ayer');
    expect(separadorDeDia(DateTime(2026, 10, 2, 1), ahora: ahora), '2 de octubre');
    expect(separadorDeDia(DateTime(2025, 12, 31, 1), ahora: ahora), '31 de diciembre de 2025');
  });
}
