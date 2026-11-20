import 'tareas.dart' show PersonaTarea;
import 'util.dart';

// «Observaciones» de Mi panel (app 0.9.45, 20 nov 2026, `App\Observaciones\Panel`): ver las observaciones (todas, o solo las
// que uno escribió), marcarlas resueltas con una nota y reabrirlas. Es la página del teléfono de la web
// (`chat/observaciones.blade.php`) en nativo; aquí va lo que se lee del servidor y las cuentas de la pantalla, sin Flutter.

/// Las tres prioridades, de la más urgente a la menos.
const prioridadesObs = ['alta', 'media', 'baja'];

const nombrePrioridadObs = {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'};

/// Lo que dice el cuadro de Mi panel (`observaciones_resumen`): las pendientes y cuántas son de prioridad alta.
typedef ResumenObservaciones = ({int pendientes, int alta});

ResumenObservaciones? resumenObservacionesDe(dynamic v) {
  if (v is! Map<String, dynamic>) return null;
  return (pendientes: aInt(v['pendientes']), alta: aInt(v['alta']));
}

/// La píldora roja del cuadro: «1 alta», «3 altas».
String? pildoraDeObservaciones(ResumenObservaciones? r) => r == null || r.alta <= 0 ? null : '${r.alta} ${r.alta == 1 ? 'alta' : 'altas'}';

class Resolucion {
  const Resolucion({required this.en, required this.por, required this.nota});

  final DateTime? en;
  final int por;
  final String nota;
}

class Observacion {
  const Observacion({
    required this.id,
    required this.tipoId,
    required this.tipo,
    this.categoria = '',
    this.origen = '',
    required this.prioridad,
    required this.descripcion,
    required this.autor,
    this.creadaEn,
    this.fotos = const [],
    this.comentarios = 0,
    this.conversacion = false,
    this.resuelta,
  });

  factory Observacion.fromJson(Map<String, dynamic> j) {
    final p = aTexto(j['prioridad']);
    final r = j['resuelta'];
    return Observacion(
      id: aInt(j['id']),
      tipoId: aInt(j['tipo_id']),
      tipo: aTexto(j['tipo']).trim().isEmpty ? 'Observación' : aTexto(j['tipo']).trim(),
      categoria: aTexto(j['categoria']).trim(),
      origen: aTexto(j['origen']).trim(),
      prioridad: prioridadesObs.contains(p) ? p : 'media',
      descripcion: aTexto(j['descripcion']).trim(),
      autor: aInt(j['autor']),
      creadaEn: DateTime.tryParse(aTexto(j['creada_en'])),
      fotos: [for (final f in (j['fotos'] is List ? j['fotos'] as List : const [])) if (aTexto(f).isNotEmpty) aTexto(f)],
      comentarios: aInt(j['comentarios']),
      conversacion: aBool(j['conversacion']),
      // `estado` y `resuelta` dicen lo mismo; manda `resuelta`, que trae quién, cuándo y la nota.
      resuelta: r is Map<String, dynamic> && aTexto(j['estado']) != 'pendiente'
          ? Resolucion(en: DateTime.tryParse(aTexto(r['en'])), por: aInt(r['por']), nota: aTexto(r['nota']).trim())
          : null,
    );
  }

  final int id;
  final int tipoId;
  final String tipo;
  final String categoria;
  final String origen;
  final String prioridad;
  final String descripcion;
  final int autor;
  final DateTime? creadaEn;
  final List<String> fotos;
  final int comentarios;

  /// Si quien mira tiene su conversación: quien ve todas no siempre la recibió, y entonces no puede abrirla.
  final bool conversacion;
  final Resolucion? resuelta;

  bool get pendiente => resuelta == null;

  /// «Mantenimiento · Electricidad · Tienda Centro»: el tipo, la categoría y el origen que tenga.
  String get meta => [tipo, categoria, origen].where((s) => s.isNotEmpty).join(' · ');

  /// Lo que se busca: el texto, el tipo, la categoría, el origen, quién la escribió y la nota de la resolución.
  String busqueda(String autorNombre) => [descripcion, tipo, categoria, origen, autorNombre, resuelta?.nota ?? ''].join(' ');
}

class DatosObservaciones {
  const DatosObservaciones({
    required this.ahora,
    required this.alcance,
    required this.puedeResolver,
    required this.yo,
    required this.notaMin,
    required this.notaMax,
    required this.pendientes,
    required this.alta,
    required this.resueltas,
    required this.resueltas30,
    required this.personas,
    required this.observaciones,
  });

  factory DatosObservaciones.fromJson(Map<String, dynamic> j) {
    final l = aMapa(j['limites']);
    final t = aMapa(j['totales']);
    return DatosObservaciones(
      ahora: DateTime.tryParse(aTexto(j['ahora'])),
      alcance: aTexto(j['alcance']) == 'propias' ? 'propias' : 'todas',
      puedeResolver: aBool(j['puede_resolver']),
      yo: aInt(j['yo']),
      notaMin: aInt(l['nota_min']) > 0 ? aInt(l['nota_min']) : 3,
      notaMax: aInt(l['nota_max']) > 0 ? aInt(l['nota_max']) : 500,
      pendientes: aInt(t['pendientes']),
      alta: aInt(t['alta']),
      resueltas: aInt(t['resueltas']),
      resueltas30: aInt(t['resueltas_30']),
      personas: {for (final p in aMapa(j['personas']).values) if (p is Map<String, dynamic>) aInt(p['id']): PersonaTarea.fromJson(p)},
      observaciones: aListaDeMapas(j['observaciones']).map(Observacion.fromJson).where((o) => o.id > 0).toList(),
    );
  }

  /// La hora del servidor al responder: los «hace 5 min» se cuentan con ella, no con el reloj del teléfono.
  final DateTime? ahora;

  /// 'todas', o 'propias' si solo ve las que escribió.
  final String alcance;
  final bool puedeResolver;
  final int yo;
  final int notaMin;
  final int notaMax;

  // Los totales del servidor: pueden ser más de las que llegan (hasta 300 pendientes y 120 resueltas).
  final int pendientes;
  final int alta;
  final int resueltas;
  final int resueltas30;
  final Map<int, PersonaTarea> personas;
  final List<Observacion> observaciones;

  bool get propias => alcance == 'propias';

  PersonaTarea persona(int id) => personas[id] ?? PersonaTarea(id: id, nombre: 'Usuario retirado');

  /// Las de una vista: 'pendientes' o 'resueltas'.
  List<Observacion> deLaVista(String vista) => [for (final o in observaciones) if (vista == 'resueltas' ? !o.pendiente : o.pendiente) o];
}

/// Para buscar: minúsculas y sin acentos.
String normalObs(String t) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç';
  const a = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final r in t.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString();
}

/// Las de [lista] que pasan los filtros: la prioridad (salvo con [sinPrioridad], que es para contar los chips), el tipo y
/// cada palabra de [q] en el texto, el tipo, la categoría, el origen, quién la escribió o la nota.
List<Observacion> filtrarObservaciones(DatosObservaciones d, List<Observacion> lista, {String prioridad = '', int tipo = 0, String q = '', bool sinPrioridad = false}) {
  final palabras = normalObs(q).split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  return [
    for (final o in lista)
      if ((sinPrioridad || prioridad.isEmpty || o.prioridad == prioridad) &&
          (tipo == 0 || o.tipoId == tipo) &&
          (palabras.isEmpty || palabras.every(normalObs(o.busqueda(d.persona(o.autor).nombre)).contains)))
        o,
  ];
}

/// Cuántas hay de cada prioridad en [lista].
Map<String, int> porPrioridad(List<Observacion> lista) {
  final n = {for (final p in prioridadesObs) p: 0};
  for (final o in lista) {
    n[o.prioridad] = (n[o.prioridad] ?? 0) + 1;
  }
  return n;
}

/// Los tipos que hay en [lista], por nombre, con cuántas de cada uno: los chips de tipo (solo si hay dos o más).
List<({int id, String nombre, int n})> tiposDe(List<Observacion> lista) {
  final por = <int, ({int id, String nombre, int n})>{};
  for (final o in lista) {
    final t = por[o.tipoId];
    por[o.tipoId] = (id: o.tipoId, nombre: o.tipo, n: (t?.n ?? 0) + 1);
  }
  return por.values.toList()..sort((a, b) => normalObs(a.nombre).compareTo(normalObs(b.nombre)));
}

const _mesesObs = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

String _horaObs(DateTime d) => '${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'a. m.' : 'p. m.'}';

/// «hace un momento», «hace 5 min», «hace 3 h», «ayer, 4:10 p. m.», «12 nov, 9:05 a. m.», como la web. Las horas van en
/// la del teléfono (Venezuela); [ahora] es la hora del servidor.
String cuandoObs(DateTime? t, DateTime ahora) {
  if (t == null) return '';
  final l = t.toLocal();
  final a = ahora.toLocal();
  final seg = a.difference(l).inSeconds;
  if (seg < 60) return 'hace un momento';
  if (seg < 3600) return 'hace ${seg ~/ 60} min';
  bool mismo(DateTime x, DateTime y) => x.year == y.year && x.month == y.month && x.day == y.day;
  if (mismo(l, a)) return 'hace ${seg ~/ 3600} h';
  if (mismo(l, a.subtract(const Duration(days: 1)))) return 'ayer, ${_horaObs(l)}';
  return '${l.day} ${_mesesObs[l.month - 1]}${l.year != a.year ? ' ${l.year}' : ''}, ${_horaObs(l)}';
}

/// «20 nov 2026, 9:05 a. m.»: la fecha entera, en la hoja.
String fechaLargaObs(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  return '${l.day} ${_mesesObs[l.month - 1]} ${l.year}, ${_horaObs(l)}';
}

/// El primer nombre de una persona («Ana»), como dice quién resolvió en la fila.
String primerNombreObs(PersonaTarea p) {
  final n = p.nombre.trim().split(RegExp(r'\s+')).first;
  return n.isEmpty ? 'Alguien' : n;
}
