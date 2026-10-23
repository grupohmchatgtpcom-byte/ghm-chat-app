// Los montos como se teclean aquí y como los quiere el servidor: lo comparten «Registrar un cobro» y las
// herramientas de gastos del chat (solicitud de pago, presupuesto y egreso).

/// Redondeo a céntimos como `r2` de la web (`Math.round((n + EPSILON) * 100) / 100`).
double r2(double n) => ((n + 2.220446049250313e-16) * 100).round() / 100;

/// Lo que se teclea o se pega: «117.512,23», «117512,23», «117,512.23» o «20.000» (miles, como se escribe aquí). El
/// último separador que aparece es el decimal; con solo comas, una es decimal y varias son miles; con solo puntos,
/// varios o tres cifras detrás son miles. Copia exacta de `leerMonto` de la web: si no, «1.500» serían 1,5 $.
double leerMonto(String? txt) {
  var s = (txt ?? '').replaceAll(RegExp(r'[^\d.,]'), '');
  if (s.isEmpty) return 0;
  final coma = s.lastIndexOf(',');
  final punto = s.lastIndexOf('.');
  if (coma >= 0 && punto >= 0) {
    final dec = coma > punto ? ',' : '.';
    s = s.split(dec == ',' ? '.' : ',').join().replaceFirst(dec, '.');
  } else if (coma >= 0) {
    final p = s.split(',');
    s = p.length > 2 ? p.join() : '${p[0]}.${p[1]}';
  } else if (punto >= 0) {
    final p = s.split('.');
    if (p.length > 2 || p[1].length == 3) s = p.join();
  }
  final n = double.tryParse(s);
  return n != null && n.isFinite && n > 0 ? r2(n) : 0;
}

/// Un número para el servidor: con punto, sin miles y a lo sumo 4 decimales (`CobroDelChat::numero`). El `toString`
/// de Dart puede dar `0.30000000000000004`, que el servidor no acepta.
String numeroParaServidor(double n, [int decimales = 2]) {
  final t = n.toStringAsFixed(decimales);
  return t.contains('.') ? t.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : t;
}
