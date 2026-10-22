/// Las fechas del chat en español, sin paquetes: «7:38 a. m.», «Ayer»,
/// «17 de octubre». Todas reciben `ahora` para poder probarlas.
const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
const _dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

DateTime _dia(DateTime d) => DateTime(d.year, d.month, d.day);

int _diasEntre(DateTime a, DateTime b) => _dia(b).difference(_dia(a)).inDays;

/// «7:38 a. m.», «3:05 p. m.»: como se dice la hora en Venezuela.
String horaCorta(DateTime f) {
  final h = f.hour % 12 == 0 ? 12 : f.hour % 12;
  final m = f.minute.toString().padLeft(2, '0');
  return '$h:$m ${f.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// La hora dentro de una burbuja, como la PWA: «04:11 p. m.».
String horaDeBurbuja(DateTime f) {
  final h = (f.hour % 12 == 0 ? 12 : f.hour % 12).toString().padLeft(2, '0');
  final m = f.minute.toString().padLeft(2, '0');
  return '$h:$m ${f.hour < 12 ? 'a. m.' : 'p. m.'}';
}

/// La hora de una fila de la lista de chats, como la PWA: hoy la hora en 24 h («17:16»), ayer «Ayer», esta semana
/// el día, y antes la fecha corta.
String fechaDeLista(DateTime f, {DateTime? ahora}) {
  final hoy = ahora ?? DateTime.now();
  final dias = _diasEntre(f, hoy);
  if (dias <= 0) return '${f.hour.toString().padLeft(2, '0')}:${f.minute.toString().padLeft(2, '0')}';
  if (dias == 1) return 'Ayer';
  if (dias < 7) return _dias[f.weekday - 1];
  final yy = (f.year % 100).toString().padLeft(2, '0');
  return '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}/$yy';
}

/// El separador entre días de una conversación: «Hoy», «Ayer», «17 de
/// octubre», y con el año si no es el actual.
String separadorDeDia(DateTime f, {DateTime? ahora}) {
  final hoy = ahora ?? DateTime.now();
  final dias = _diasEntre(f, hoy);
  if (dias == 0) return 'Hoy';
  if (dias == 1) return 'Ayer';
  final base = '${f.day} de ${_meses[f.month - 1]}';
  return f.year == hoy.year ? base : '$base de ${f.year}';
}

bool mismoDia(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
