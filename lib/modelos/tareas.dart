import 'util.dart';

// «Tareas asignadas» de Mi panel (app 0.9.38, 13 nov 2026), como la página del teléfono de la web (`chat/tareas.blade.php` y
// `tareas/_comun_js.blade.php`): lo que llega de `GET mi-panel/tareas` (`App\Tareas\Vista::paraLaPantalla`) y las cuentas
// que la web hace en el navegador, sin widgets para poder probarlas. La urgencia la decide la MISMA regla de
// `App\Tareas\Plazo`: el servidor manda `por_vencer_desde` ya calculado y aquí solo se compara con la hora del servidor
// (el reloj del teléfono corregido con `ahora`), así un teléfono con la hora mal no adelanta ni atrasa nada.

/// Las urgencias de `App\Tareas\Plazo`.
const urgATiempo = 'a_tiempo';
const urgPorVencer = 'por_vencer';
const urgVencida = 'vencida';
const urgHecha = 'hecha';
const urgHechaTarde = 'hecha_tarde';
const urgCancelada = 'cancelada';

/// Cómo se dice cada urgencia (`T.NOMBRES` de la web).
const nombresDeUrgencia = {
  urgATiempo: 'A tiempo',
  urgPorVencer: 'Por vencer',
  urgVencida: 'Vencida',
  urgHecha: 'Hecha',
  urgHechaTarde: 'Hecha tarde',
  urgCancelada: 'Cancelada',
};

/// Una persona como la pinta el servidor (`App\Tareas\Equipo::personas`): `foto` es la ruta pública del chat
/// («/uploads/media/…»), la misma de [FotosDeGente].
class PersonaTarea {
  const PersonaTarea({required this.id, required this.nombre, this.iniciales = '?', this.foto, this.color = '#475569'});

  factory PersonaTarea.fromJson(Map<String, dynamic> j) {
    final id = aInt(j['id']);
    final nombre = aTexto(j['nombre']).trim();
    final foto = aTexto(j['foto']).trim();
    return PersonaTarea(
      id: id,
      nombre: nombre.isEmpty ? 'Usuario #$id' : nombre,
      iniciales: aTexto(j['iniciales']).trim().isEmpty ? '?' : aTexto(j['iniciales']).trim(),
      foto: foto.isEmpty ? null : foto,
      color: aTexto(j['color']).trim().isEmpty ? '#475569' : aTexto(j['color']).trim(),
    );
  }

  /// La que no llegó en ninguna lista (`per()` de la web).
  factory PersonaTarea.desconocida(int id) => PersonaTarea(id: id, nombre: 'Usuario #$id');

  final int id;
  final String nombre;
  final String iniciales;
  final String? foto;

  /// `#2563eb`: el mismo color de la persona en el chat (`MiPerfil::COLORES`).
  final String color;

  /// «Ana» de «Ana Pérez» (`T.primerNombre`).
  String get primerNombre {
    final p = nombre.trim().split(RegExp(r'\s+')).first;
    return p.isEmpty ? 'Alguien' : p;
  }
}

/// Una prórroga (`Vista::prorroga`): la que espera respuesta va en [TareaAsignada.prorroga]; las resueltas, en
/// [TareaAsignada.prorrogas].
class ProrrogaTarea {
  const ProrrogaTarea({
    required this.id,
    required this.estado,
    required this.motivo,
    required this.pedidaTexto,
    required this.venceAntesTexto,
    required this.vencePedido,
    required this.vencePedidoTexto,
    required this.respuesta,
    required this.resueltaPor,
    required this.resueltaTexto,
  });

  factory ProrrogaTarea.fromJson(Map<String, dynamic> j) => ProrrogaTarea(
        id: aInt(j['id']),
        estado: aTexto(j['estado']),
        motivo: aTexto(j['motivo']).trim(),
        pedidaTexto: aTexto(j['pedida_texto']),
        venceAntesTexto: aTexto(j['vence_antes_texto']),
        vencePedido: _instante(j['vence_pedido']),
        vencePedidoTexto: aTexto(j['vence_pedido_texto']),
        respuesta: aTexto(j['respuesta']).trim(),
        resueltaPor: aTexto(j['resuelta_por']).trim(),
        resueltaTexto: aTexto(j['resuelta_texto']),
      );

  final int id;

  /// `pendiente`, `aceptada`, `rechazada` o `retirada` (la tarea se hizo o se canceló antes de responderla).
  final String estado;
  final String motivo;
  final String pedidaTexto;
  final String venceAntesTexto;
  final DateTime? vencePedido;
  final String vencePedidoTexto;
  final String respuesta;
  final String resueltaPor;
  final String resueltaTexto;

  /// Lo que dice el historial: «Se dio, hasta …», «No se dio» o «Quedó sin efecto».
  String get queFue => switch (estado) {
        'aceptada' => 'Se dio, hasta $vencePedidoTexto',
        'rechazada' => 'No se dio',
        _ => 'Quedó sin efecto',
      };
}

/// Lo que quien mira puede hacer con una tarea (`Vista::tarea` › `puede`).
class PuedeTarea {
  const PuedeTarea({this.hecha = false, this.prorroga = false, this.editar = false, this.cancelar = false, this.resolver = false});

  factory PuedeTarea.fromJson(Map<String, dynamic> j) => PuedeTarea(
        hecha: aBool(j['hecha']),
        prorroga: aBool(j['prorroga']),
        editar: aBool(j['editar']),
        cancelar: aBool(j['cancelar']),
        resolver: aBool(j['resolver']),
      );

  final bool hecha;
  final bool prorroga;
  final bool editar;
  final bool cancelar;
  final bool resolver;
}

/// Una tarea asignada (`Vista::tarea`). Las horas, como instantes (las ISO del servidor traen su desfase).
class TareaAsignada {
  const TareaAsignada({
    required this.id,
    required this.titulo,
    this.detalle = '',
    required this.para,
    required this.de,
    this.asignadaEn,
    this.venceEn,
    this.porVencerDesde,
    this.venceTexto = '',
    this.estado = 'pendiente',
    this.urgenciaServidor = urgATiempo,
    this.hechaEn,
    this.hechaTexto = '',
    this.hechaNota = '',
    this.fotos = const [],
    this.canceladaTexto = '',
    this.motivoCancelacion = '',
    this.prorroga,
    this.prorrogas = const [],
    this.puede = const PuedeTarea(),
  });

  factory TareaAsignada.fromJson(Map<String, dynamic> j) {
    final pend = aMapa(j['prorroga']);
    return TareaAsignada(
      id: aInt(j['id']),
      titulo: aTexto(j['titulo']).trim(),
      detalle: aTexto(j['detalle']).trim(),
      para: PersonaTarea.fromJson(aMapa(j['para'])),
      de: PersonaTarea.fromJson(aMapa(j['de'])),
      asignadaEn: _instante(j['asignada_en']),
      venceEn: _instante(j['vence_en']),
      porVencerDesde: _instante(j['por_vencer_desde']),
      venceTexto: aTexto(j['vence_texto']),
      estado: aTexto(j['estado']).isEmpty ? 'pendiente' : aTexto(j['estado']),
      urgenciaServidor: aTexto(j['urgencia']),
      hechaEn: _instante(j['hecha_en']),
      hechaTexto: aTexto(j['hecha_texto']),
      hechaNota: aTexto(j['hecha_nota']).trim(),
      fotos: [
        for (final f in (j['fotos'] is List ? j['fotos'] as List : const []))
          if (aTexto(f).trim().isNotEmpty) aTexto(f).trim(),
      ],
      canceladaTexto: aTexto(j['cancelada_texto']),
      motivoCancelacion: aTexto(j['motivo_cancelacion']).trim(),
      prorroga: pend.isEmpty ? null : ProrrogaTarea.fromJson(pend),
      prorrogas: aListaDeMapas(j['prorrogas']).map(ProrrogaTarea.fromJson).toList(),
      puede: PuedeTarea.fromJson(aMapa(j['puede'])),
    );
  }

  final int id;
  final String titulo;
  final String detalle;
  final PersonaTarea para;
  final PersonaTarea de;
  final DateTime? asignadaEn;
  final DateTime? venceEn;
  final DateTime? porVencerDesde;

  /// «hoy 5:00 pm», como lo dijo el servidor al pedirla.
  final String venceTexto;

  /// `pendiente`, `hecha` o `cancelada`.
  final String estado;

  /// La urgencia que calculó el servidor: de ella solo se lee si lo hecho fue tarde.
  final String urgenciaServidor;
  final DateTime? hechaEn;
  final String hechaTexto;
  final String hechaNota;

  /// Las fotos de la prueba (direcciones del sitio).
  final List<String> fotos;
  final String canceladaTexto;
  final String motivoCancelacion;

  /// La prórroga que espera respuesta, o null.
  final ProrrogaTarea? prorroga;

  /// Las ya resueltas.
  final List<ProrrogaTarea> prorrogas;
  final PuedeTarea puede;

  bool get pendiente => estado == 'pendiente';
}

/// Un equipo de Planificación (`App\Tareas\Equipos::lista`): su coordinador y su gente, en `users.id`.
class EquipoTareas {
  const EquipoTareas({required this.coordinador, this.miembros = const [], this.ocultos = 0});

  factory EquipoTareas.fromJson(Map<String, dynamic> j) => EquipoTareas(
        coordinador: aInt(j['coordinador']),
        miembros: [
          for (final m in (j['miembros'] is List ? j['miembros'] as List : const []))
            if (aInt(m) > 0) aInt(m),
        ],
        ocultos: aInt(j['ocultos']),
      );

  final int coordinador;
  final List<int> miembros;

  /// Los que no tienen cuenta activa en el sistema (las tiendas de SIGEH): se cuentan, no se enseñan ni se tocan.
  final int ocultos;
}

/// Los topes de `App\Tareas\Tareas`.
class LimitesTareas {
  const LimitesTareas({this.maxFotos = 3, this.maxMb = 10, this.minutosMinimos = 10, this.diasMaximos = 180});

  factory LimitesTareas.fromJson(Map<String, dynamic> j) => LimitesTareas(
        maxFotos: aInt(j['max_fotos']) > 0 ? aInt(j['max_fotos']) : 3,
        maxMb: aInt(j['max_mb']) > 0 ? aInt(j['max_mb']) : 10,
        minutosMinimos: aInt(j['minutos_minimos']) > 0 ? aInt(j['minutos_minimos']) : 10,
        diasMaximos: aInt(j['dias_maximos']) > 0 ? aInt(j['dias_maximos']) : 180,
      );

  final int maxFotos;
  final int maxMb;
  final int minutosMinimos;
  final int diasMaximos;
}

/// Todo lo de la pantalla (`GET mi-panel/tareas`, o el `datos` de una escritura, que es lo mismo).
class DatosTareas {
  DatosTareas({
    required this.ahora,
    required this.yo,
    required this.esAdmin,
    required this.puedeAsignar,
    required this.equipo,
    required this.mias,
    required this.delEquipo,
    required this.prorrogas,
    required this.gestionaEquipos,
    required this.equipos,
    required this.todos,
    required this.limites,
  }) {
    // Como `PER` de la web: toda persona que llegó, por id.
    for (final p in [...todos, ...equipo, if (yo != null) yo!]) {
      _gente[p.id] = p;
    }
    for (final t in [...mias, ...delEquipo]) {
      _gente.putIfAbsent(t.para.id, () => t.para);
      _gente.putIfAbsent(t.de.id, () => t.de);
    }
  }

  factory DatosTareas.fromJson(Map<String, dynamic> j) {
    List<PersonaTarea> personas(dynamic v) => [
          // `equipo` puede traer nulos (alguien sin cuenta pintable): se saltan, como `filter(Boolean)` de la web.
          for (final m in aListaDeMapas(v))
            if (aInt(m['id']) > 0) PersonaTarea.fromJson(m),
        ];
    List<TareaAsignada> tareas(dynamic v) => [
          for (final m in aListaDeMapas(v))
            if (aInt(m['id']) > 0) TareaAsignada.fromJson(m),
        ];
    final yo = aMapa(j['yo']);
    return DatosTareas(
      ahora: _instante(j['ahora']),
      yo: aInt(yo['id']) > 0 ? PersonaTarea.fromJson(yo) : null,
      esAdmin: aBool(j['es_admin']),
      puedeAsignar: aBool(j['puede_asignar']),
      equipo: personas(j['equipo']),
      mias: tareas(j['mias']),
      delEquipo: tareas(j['del_equipo']),
      prorrogas: tareas(j['prorrogas']),
      gestionaEquipos: aBool(j['gestiona_equipos']),
      equipos: aListaDeMapas(j['equipos']).map(EquipoTareas.fromJson).where((e) => e.coordinador > 0).toList(),
      todos: personas(j['todos']),
      limites: LimitesTareas.fromJson(aMapa(j['limites'])),
    );
  }

  /// La hora del servidor al contestar.
  final DateTime? ahora;
  final PersonaTarea? yo;
  final bool esAdmin;

  /// Coordina a alguien (o es Admin): puede asignar.
  final bool puedeAsignar;

  /// A quién puede asignar.
  final List<PersonaTarea> equipo;

  /// Las que le asignaron.
  final List<TareaAsignada> mias;

  /// Las que asignó él (todas, el Admin).
  final List<TareaAsignada> delEquipo;

  /// Las TAREAS del equipo con una prórroga que espera su respuesta (cada una con su `prorroga`).
  final List<TareaAsignada> prorrogas;

  /// Crea y ve equipos (el Admin, o quien edita Coordinadores de Planificación).
  final bool gestionaEquipos;
  final List<EquipoTareas> equipos;

  /// Toda la gente activa (solo con [gestionaEquipos]).
  final List<PersonaTarea> todos;
  final LimitesTareas limites;

  final Map<int, PersonaTarea> _gente = {};

  /// La persona de ese id, o una que dice «Usuario #id».
  PersonaTarea persona(int id) => _gente[id] ?? PersonaTarea.desconocida(id);

  /// Sale la pestaña «Mi equipo»: si coordina, si asignó algo o si crea equipos.
  bool get veEquipo => puedeAsignar || delEquipo.isNotEmpty || gestionaEquipos;

  TareaAsignada? porId(int id) {
    for (final t in mias) {
      if (t.id == id) return t;
    }
    for (final t in delEquipo) {
      if (t.id == id) return t;
    }
    return null;
  }

  EquipoTareas? equipoDe(int coordinador) {
    if (coordinador <= 0) return null;
    for (final e in equipos) {
      if (e.coordinador == coordinador) return e;
    }
    return null;
  }

  bool esMia(TareaAsignada t) => yo != null && t.para.id == yo!.id;
}

DateTime? _instante(dynamic v) {
  final s = aTexto(v).trim();
  return s.isEmpty ? null : DateTime.tryParse(s);
}

// ── El tiempo ──

/// El desfase horario de una hora ISO del servidor («-04:00» → −4 h; «Z» → 0). Null si no lo trae.
Duration? desfaseDeIso(String iso) {
  final s = iso.trim();
  if (s.endsWith('Z') || s.endsWith('z')) return Duration.zero;
  final m = RegExp(r'([+-])(\d{2}):?(\d{2})$').firstMatch(s);
  if (m == null || !s.contains('T')) return null;
  final d = Duration(hours: int.parse(m.group(2)!), minutes: int.parse(m.group(3)!));
  return m.group(1) == '-' ? -d : d;
}

/// La hora del sistema (Caracas): la que se teclea y la que se manda, `Y-m-d\TH:i` (`Tareas::leerHora`). Se toma del
/// desfase que trae `ahora`, así lo que se elige en el teléfono es la misma hora que lee el servidor aunque el teléfono
/// esté en otro huso. Una hora «de pared» se guarda como un [DateTime] en UTC cuyos campos son los de Caracas: sumarle
/// días no cruza ningún cambio de horario.
class HoraDelSistema {
  const HoraDelSistema([this.desfase = const Duration(hours: -4)]);

  final Duration desfase;

  /// Los campos de Caracas de un instante.
  DateTime pared(DateTime instante) {
    final p = instante.toUtc().add(desfase);
    return DateTime.utc(p.year, p.month, p.day, p.hour, p.minute, p.second);
  }

  /// El instante de una hora de Caracas.
  DateTime instante(DateTime pared) => DateTime.utc(pared.year, pared.month, pared.day, pared.hour, pared.minute, pared.second).subtract(desfase);

  /// `2026-11-14T17:00`, como lo lee el servidor.
  static String texto(DateTime pared) => '${pared.year.toString().padLeft(4, '0')}-${_dos(pared.month)}-${_dos(pared.day)}T${_dos(pared.hour)}:${_dos(pared.minute)}';

  /// «hoy 5:00 pm», «mañana 9:00 am», «ayer 3:10 pm», «jue 14 nov, 5:00 pm» (y el año si no es este): la frase de
  /// `Plazo::cuando`.
  String cuando(DateTime instante, DateTime ahora) {
    final f = pared(instante);
    final h = pared(ahora);
    final hora = '${f.hour % 12 == 0 ? 12 : f.hour % 12}:${_dos(f.minute)} ${f.hour < 12 ? 'am' : 'pm'}';
    bool mismo(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
    if (mismo(f, h)) return 'hoy $hora';
    if (mismo(f, DateTime.utc(h.year, h.month, h.day + 1))) return 'mañana $hora';
    if (mismo(f, DateTime.utc(h.year, h.month, h.day - 1))) return 'ayer $hora';
    const dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
    const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    return '${dias[f.weekday - 1]} ${f.day} ${meses[f.month - 1]}${f.year != h.year ? ' ${f.year}' : ''}, $hora';
  }
}

String _dos(int n) => n.toString().padLeft(2, '0');

/// La urgencia de ahora (`T.urgencia`): lo hecho o cancelado se queda como está; lo pendiente se compara con su hora
/// límite y con `por_vencer_desde`.
String urgenciaDe(TareaAsignada t, DateTime ahora) {
  if (t.estado == 'hecha') return t.urgenciaServidor == urgHechaTarde ? urgHechaTarde : urgHecha;
  if (t.estado == 'cancelada') return urgCancelada;
  final vence = t.venceEn;
  if (vence == null) return nombresDeUrgencia.containsKey(t.urgenciaServidor) ? t.urgenciaServidor : urgATiempo;
  if (!ahora.isBefore(vence)) return urgVencida;
  final desde = t.porVencerDesde;
  return desde != null && !ahora.isBefore(desde) ? urgPorVencer : urgATiempo;
}

/// Lo que le queda (negativo si ya venció).
Duration quedaDe(TareaAsignada t, DateTime ahora) => t.venceEn == null ? Duration.zero : t.venceEn!.difference(ahora);

/// «2 h 15 min», «3 días 4 h», «25 min», «menos de 1 min» (`T.dur`): el largo sin signo.
String duracionTexto(Duration d) {
  final s = (d.inMilliseconds.abs() / 1000).round();
  final dias = s ~/ 86400, horas = (s % 86400) ~/ 3600, min = (s % 3600) ~/ 60;
  if (dias > 0) return '$dias ${dias == 1 ? 'día' : 'días'}${horas > 0 ? ' $horas h' : ''}';
  if (horas > 0) return '$horas h${min > 0 ? ' $min min' : ''}';
  return min < 1 ? 'menos de 1 min' : '$min min';
}

/// Lo que queda de la barra: 1 recién asignada, 0 vencida (`T.fraccion`).
double fraccionDe(TareaAsignada t, DateTime ahora) {
  final fin = t.venceEn;
  if (fin == null) return 0;
  final ini = t.asignadaEn ?? fin;
  final total = fin.difference(ini).inMilliseconds < 60000 ? 60000 : fin.difference(ini).inMilliseconds;
  return (fin.difference(ahora).inMilliseconds / total).clamp(0.0, 1.0).toDouble();
}

/// La frase corta del tiempo de la pastilla (`T.tiempoCorto`): «2 h 15 min», «hace 20 min», «Hecha», «Cancelada».
String tiempoCorto(TareaAsignada t, DateTime ahora) {
  final u = urgenciaDe(t, ahora);
  if (u == urgHecha || u == urgHechaTarde) return 'Hecha';
  if (u == urgCancelada) return 'Cancelada';
  if (u == urgVencida) return 'hace ${duracionTexto(quedaDe(t, ahora))}';
  return duracionTexto(quedaDe(t, ahora));
}

/// Un atajo de la hora límite: su nombre y la hora de Caracas que pone.
typedef AtajoDeHora = ({String texto, DateTime pared});

/// Los atajos de la hora límite (`T.atajos`), sobre la hora de Caracas de [ahora]. Con [base] (la hora que ya tiene la
/// tarea, para pedir más tiempo): +1 hora, +3 horas, Mañana 9:00 am y +1 día, desde esa hora o desde ahora si ya pasó.
/// Sin ella: En 2 horas, Hoy 5:00 pm (si falta más de media hora), Mañana 9:00 am, Mañana 5:00 pm y En 3 días.
List<AtajoDeHora> atajosDeHora(DateTime ahora, HoraDelSistema zona, {DateTime? base}) {
  final a = zona.pared(ahora);
  // Los segundos fuera y los minutos al siguiente múltiplo de 5.
  DateTime redondear(DateTime d) {
    final r = d.minute % 5;
    return DateTime.utc(d.year, d.month, d.day, d.hour, d.minute + (r == 0 ? 0 : 5 - r));
  }

  if (base != null) {
    final bp = zona.pared(base);
    final b = bp.isAfter(a) ? bp : a;
    return [
      (texto: '+1 hora', pared: redondear(b.add(const Duration(hours: 1)))),
      (texto: '+3 horas', pared: redondear(b.add(const Duration(hours: 3)))),
      (texto: 'Mañana 9:00 am', pared: DateTime.utc(b.year, b.month, b.day + 1, 9)),
      (texto: '+1 día', pared: redondear(b.add(const Duration(days: 1)))),
    ];
  }
  final hoy5 = DateTime.utc(a.year, a.month, a.day, 17);
  return [
    (texto: 'En 2 horas', pared: redondear(a.add(const Duration(hours: 2)))),
    if (hoy5.difference(a) > const Duration(minutes: 30)) (texto: 'Hoy 5:00 pm', pared: hoy5),
    (texto: 'Mañana 9:00 am', pared: DateTime.utc(a.year, a.month, a.day + 1, 9)),
    (texto: 'Mañana 5:00 pm', pared: DateTime.utc(a.year, a.month, a.day + 1, 17)),
    (texto: 'En 3 días', pared: DateTime.utc(a.year, a.month, a.day + 3, 17)),
  ];
}

// ── «Mis tareas» ──

/// «Mis tareas» en sus partes: la que vence antes en grande y el resto por urgencia; lo hecho y cancelado al final.
class GruposDeTareas {
  const GruposDeTareas({this.proxima, this.vencidas = const [], this.porVencer = const [], this.aTiempo = const [], this.cerradas = const []});

  final TareaAsignada? proxima;
  final List<TareaAsignada> vencidas;
  final List<TareaAsignada> porVencer;
  final List<TareaAsignada> aTiempo;

  /// Lo hecho y cancelado, lo más reciente primero.
  final List<TareaAsignada> cerradas;
}

int porVence(TareaAsignada a, TareaAsignada b) {
  final x = a.venceEn, y = b.venceEn;
  if (x == null || y == null) return x == null ? (y == null ? 0 : 1) : -1;
  return x.compareTo(y);
}

/// Lo cerrado, lo último primero (por cuándo se hizo, o por su hora límite).
List<TareaAsignada> cerradasDe(Iterable<TareaAsignada> tareas) {
  final l = [for (final t in tareas) if (!t.pendiente) t];
  DateTime cuando(TareaAsignada t) => t.hechaEn ?? t.venceEn ?? DateTime.fromMillisecondsSinceEpoch(0);
  l.sort((a, b) => cuando(b).compareTo(cuando(a)));
  return l;
}

/// Las pendientes de [tareas] por urgencia, cada grupo por su hora límite.
({List<TareaAsignada> vencidas, List<TareaAsignada> porVencer, List<TareaAsignada> aTiempo}) porUrgencia(Iterable<TareaAsignada> tareas, DateTime ahora) {
  final pend = [for (final t in tareas) if (t.pendiente) t]..sort(porVence);
  return (
    vencidas: [for (final t in pend) if (urgenciaDe(t, ahora) == urgVencida) t],
    porVencer: [for (final t in pend) if (urgenciaDe(t, ahora) == urgPorVencer) t],
    aTiempo: [for (final t in pend) if (urgenciaDe(t, ahora) == urgATiempo) t],
  );
}

/// «Mis tareas» (`htmlMias`): la pendiente que vence antes va arriba, sola; las demás, en su grupo.
GruposDeTareas gruposDeMias(List<TareaAsignada> mias, DateTime ahora) {
  final pend = [for (final t in mias) if (t.pendiente) t]..sort(porVence);
  final cerradas = cerradasDe(mias);
  if (pend.isEmpty) return GruposDeTareas(cerradas: cerradas);
  final g = porUrgencia(pend.skip(1), ahora);
  return GruposDeTareas(proxima: pend.first, vencidas: g.vencidas, porVencer: g.porVencer, aTiempo: g.aTiempo, cerradas: cerradas);
}

// ── «Mi equipo» ──

/// Cómo va una persona (`resumenDe` de la web): sus pendientes, cuántas vencidas y por vencer, sus hechas y si pide más
/// tiempo, y su peor urgencia.
class ResumenPersona {
  const ResumenPersona({this.pendientes = 0, this.vencidas = 0, this.porVencer = 0, this.hechas = 0, this.prorrogas = 0});

  factory ResumenPersona.de(Iterable<TareaAsignada> tareas, DateTime ahora) {
    var pend = 0, venc = 0, porv = 0, hechas = 0, prorr = 0;
    for (final t in tareas) {
      if (t.pendiente) {
        pend++;
        final u = urgenciaDe(t, ahora);
        if (u == urgVencida) {
          venc++;
        } else if (u == urgPorVencer) {
          porv++;
        }
        if (t.prorroga != null) prorr++;
      } else if (t.estado == 'hecha') {
        hechas++;
      }
    }
    return ResumenPersona(pendientes: pend, vencidas: venc, porVencer: porv, hechas: hechas, prorrogas: prorr);
  }

  final int pendientes;
  final int vencidas;
  final int porVencer;
  final int hechas;
  final int prorrogas;

  /// La peor: vencida, por vencer, a tiempo, o «hecha» si no tiene nada por hacer.
  String get urgencia => vencidas > 0
      ? urgVencida
      : porVencer > 0
          ? urgPorVencer
          : pendientes > 0
              ? urgATiempo
              : urgHecha;

  /// La línea de la fila, en partes: el texto y su tono (`r` rojo, `a` ámbar, null gris). «2 por hacer · 1 vencida ·
  /// 1 por vencer · pide más tiempo», o «Al día · 3 hechas».
  List<(String, String?)> get partes {
    if (pendientes == 0) return [(hechas > 0 ? 'Al día · $hechas ${hechas == 1 ? 'hecha' : 'hechas'}' : 'Al día', null)];
    return [
      ('$pendientes por hacer', null),
      if (vencidas > 0) ('$vencidas ${vencidas == 1 ? 'vencida' : 'vencidas'}', 'r'),
      if (porVencer > 0) ('$porVencer por vencer', 'a'),
      if (prorrogas > 0) ('pide más tiempo', 'a'),
    ];
  }

  String get texto => partes.map((p) => p.$1).join(' · ');
}

/// Comparar nombres como `localeCompare` de la web: sin mayúsculas ni acentos («Ángel» va con la A).
int compararNombres(String a, String b) {
  final x = sinAcentos(a), y = sinAcentos(b);
  final c = x.compareTo(y);
  return c != 0 ? c : a.compareTo(b);
}

/// En minúsculas y sin acentos, para ordenar y buscar.
String sinAcentos(String s) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const a = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = de.indexOf(ch);
    b.write(i < 0 ? ch : a[i]);
  }
  return b.toString();
}

/// ¿[nombre] tiene lo buscado? Sin mayúsculas ni acentos.
bool nombreCoincide(String nombre, String buscado) {
  final q = sinAcentos(buscado.trim());
  return q.isEmpty || sinAcentos(nombre).contains(q);
}

/// Las tareas que se ven en «Mi equipo» (`tareasDelEquipo`): las que asignó (las de todos, el Admin) o, con un equipo
/// elegido, las de su gente y las que asignó su coordinador.
List<TareaAsignada> tareasDelEquipo(DatosTareas d, int coord) {
  final sel = d.equipoDe(coord);
  return [
    for (final t in d.delEquipo)
      if (sel == null || sel.miembros.contains(t.para.id) || t.de.id == coord) t,
  ];
}

/// Las prórrogas por responder de la vista (las del equipo elegido, si hay uno).
List<TareaAsignada> prorrogasDelEquipo(DatosTareas d, int coord) {
  final sel = d.equipoDe(coord);
  return [
    for (final t in d.prorrogas)
      if (t.prorroga != null && (sel == null || sel.miembros.contains(t.para.id) || t.de.id == coord)) t,
  ];
}

/// Una fila de «Mi equipo»: la persona y cómo va.
typedef FilaDelEquipo = ({PersonaTarea persona, ResumenPersona resumen});

/// La gente con tareas, en el orden de la web: más vencidas, más prórrogas, más pendientes, y por nombre.
List<FilaDelEquipo> filasDelEquipo(DatosTareas d, int coord, DateTime ahora) {
  final por = <int, List<TareaAsignada>>{};
  for (final t in tareasDelEquipo(d, coord)) {
    (por[t.para.id] ??= []).add(t);
  }
  final filas = [for (final e in por.entries) (persona: d.persona(e.key), resumen: ResumenPersona.de(e.value, ahora))];
  filas.sort((a, b) {
    final x = a.resumen, y = b.resumen;
    if (x.vencidas != y.vencidas) return y.vencidas - x.vencidas;
    if (x.prorrogas != y.prorrogas) return y.prorrogas - x.prorrogas;
    if (x.pendientes != y.pendientes) return y.pendientes - x.pendientes;
    return compararNombres(a.persona.nombre, b.persona.nombre);
  });
  return filas;
}

/// «Agregar» (`restoDelEquipo`): la gente del equipo (o del equipo elegido) que no tiene tareas, sin uno mismo, por
/// nombre.
List<int> restoDelEquipo(DatosTareas d, int coord) {
  final con = {for (final t in tareasDelEquipo(d, coord)) t.para.id};
  final sel = d.equipoDe(coord);
  final universo = sel != null ? sel.miembros : [for (final p in d.equipo) p.id];
  final yo = d.yo?.id;
  final resto = [
    for (final id in universo.toSet())
      if (!con.contains(id) && id != yo) id,
  ];
  resto.sort((a, b) => compararNombres(d.persona(a).nombre, d.persona(b).nombre));
  return resto;
}

/// Lo que dice la fila «Agregar» debajo.
String textoDeAgregar(DatosTareas d, int coord, int cuantos) {
  if (cuantos == 0) return 'Todos ya tienen tareas';
  final sel = d.equipoDe(coord);
  if (sel != null) return '$cuantos más en el equipo de ${d.persona(sel.coordinador).primerNombre}, sin tareas';
  return d.esAdmin ? '$cuantos personas más, sin tareas' : '$cuantos más de tu equipo, sin tareas';
}

/// Los equipos por el nombre de su coordinador.
List<EquipoTareas> equiposOrdenados(DatosTareas d) =>
    [...d.equipos]..sort((a, b) => compararNombres(d.persona(a.coordinador).nombre, d.persona(b.coordinador).nombre));

/// «1 persona», «3 personas».
String nPersonas(int n) => '$n ${n == 1 ? 'persona' : 'personas'}';

// ── La portada de Mi panel ──

/// Lo que dice el cuadro «Tareas» de Mi panel (`tareas_resumen`).
typedef ResumenTareas = ({int pendientes, int vencidas, int prorrogas, int equipoVencidas});

ResumenTareas? resumenTareasDe(dynamic v) {
  if (v is! Map<String, dynamic>) return null;
  return (pendientes: aInt(v['pendientes']), vencidas: aInt(v['vencidas']), prorrogas: aInt(v['prorrogas']), equipoVencidas: aInt(v['equipo_vencidas']));
}

/// La píldora roja del cuadro: la primera que aplique, como la web.
String? pildoraDeTareas(ResumenTareas? r) {
  if (r == null) return null;
  if (r.vencidas > 0) return '${r.vencidas} ${r.vencidas == 1 ? 'vencida' : 'vencidas'}';
  if (r.prorrogas > 0) return '${r.prorrogas} piden tiempo';
  if (r.equipoVencidas > 0) return '${r.equipoVencidas} del equipo vencidas';
  return null;
}
