import 'tareas.dart' show PersonaTarea;
import 'util.dart';

// «Observaciones / Sugerencias (flujo Jira)» de Mi panel (app 0.9.45 + flujo Jira 27 nov 2026,
// `App\Observaciones\Panel` + `App\Observaciones\FlujoJira`):
// - Retrocompatible con servidores anteriores que no mandan `flujo_jira: true` (vista clásica Pendientes | Resueltas).
// - Con `flujo_jira: true`: apartado de usuarios, aprobación de Dirección/Henry, tablero Kanban
//   (Hacer → En proceso → En revisión → Finalizado), evidencias de revisión (hasta 4 fotos) e historial Diario/Semanal/Mensual.

/// Las tres prioridades, de la más urgente a la menos.
const prioridadesObs = ['alta', 'media', 'baja'];

const nombrePrioridadObs = {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'};

/// Las cinco fases del tablero Kanban de desarrollo (en orden).
const fasesTableroObs = ['por_hacer', 'en_discusion', 'en_proceso', 'en_revision', 'finalizado'];

const etiquetasFaseObs = {
  'pendiente_aprobacion': 'Por aprobar',
  'rechazada': 'Rechazada',
  'por_hacer': 'Hacer',
  'en_discusion': 'Discutir',
  'en_proceso': 'En proceso',
  'en_revision': 'En revisión',
  'finalizado': 'Finalizado',
  'obs_pendiente': 'Pendiente',
  'obs_vista': 'Vista',
  'obs_atendida': 'Atendida',
};

/// Etiquetas de la línea de circulitos (5 para sugerencia, 4 para directa, 3 para observación ligera).
const pasosSugerenciaObs = ['Aprobar', 'Hacer', 'En proceso', 'En revisión', 'Finalizado'];
const pasosDirectaObs = ['Hacer', 'En proceso', 'En revisión', 'Finalizado'];
const pasosObservacionObs = ['Pendiente', 'Vista', 'Atendida'];

/// Paso (1..N) para pintar `LineaDePasos` con circulitos en fichas del chat y en el tablero.
({int paso, bool rechazada, List<String> etiquetas}) progresoFaseObs(String fase, {bool esDirecta = false, bool esObservacion = false}) {
  if (esObservacion || fase.startsWith('obs_')) {
    const ordenObs = ['obs_pendiente', 'obs_vista', 'obs_atendida'];
    final idx = ordenObs.indexOf(fase);
    return (paso: idx >= 0 ? idx + 1 : 1, rechazada: false, etiquetas: pasosObservacionObs);
  }
  final etiquetas = esDirecta ? pasosDirectaObs : pasosSugerenciaObs;
  if (fase == 'rechazada') return (paso: 1, rechazada: true, etiquetas: etiquetas);
  final orden = esDirecta ? const ['por_hacer', 'en_proceso', 'en_revision', 'finalizado'] : const ['pendiente_aprobacion', 'por_hacer', 'en_proceso', 'en_revision', 'finalizado'];
  final idx = orden.indexOf(fase);
  return (paso: idx >= 0 ? idx + 1 : 1, rechazada: false, etiquetas: etiquetas);
}

/// Formatea segundos en texto humano limpio: «0m», «45s», «12m», «2h 15m», «1d 4h».
String formatearDuracionObs(int seg) {
  final s = seg < 0 ? 0 : seg;
  if (s < 60) return s == 0 ? '0m' : '${s}s';
  final min = s ~/ 60;
  if (min < 60) return '${min}m';
  final h = min ~/ 60;
  final rm = min % 60;
  if (h < 24) return rm > 0 ? '${h}h ${rm}m' : '${h}h';
  final d = h ~/ 24;
  final rh = h % 24;
  return rh > 0 ? '${d}d ${rh}h' : '${d}d';
}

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

class FasesObs {
  const FasesObs({
    this.creadaEn,
    this.aprobadaEn,
    this.toDoEn,
    this.enDiscusionEn,
    this.enProcesoEn,
    this.enProcesoDesdeEn,
    this.enRevisionEn,
    this.finalizadaEn,
    this.rechazadaEn,
  });

  factory FasesObs.fromJson(Map<String, dynamic> j, {DateTime? fallbackCreada}) => FasesObs(
        creadaEn: DateTime.tryParse(aTexto(j['creada_en'])) ?? fallbackCreada,
        aprobadaEn: DateTime.tryParse(aTexto(j['aprobada_en'])),
        toDoEn: DateTime.tryParse(aTexto(j['to_do_en'])),
        enDiscusionEn: DateTime.tryParse(aTexto(j['en_discusion_en'])),
        enProcesoEn: DateTime.tryParse(aTexto(j['en_proceso_en'])),
        enProcesoDesdeEn: DateTime.tryParse(aTexto(j['en_proceso_desde_en'])),
        enRevisionEn: DateTime.tryParse(aTexto(j['en_revision_en'])),
        finalizadaEn: DateTime.tryParse(aTexto(j['finalizada_en'])),
        rechazadaEn: DateTime.tryParse(aTexto(j['rechazada_en'])),
      );

  final DateTime? creadaEn;
  final DateTime? aprobadaEn;
  final DateTime? toDoEn;
  final DateTime? enDiscusionEn;
  final DateTime? enProcesoEn;
  final DateTime? enProcesoDesdeEn;
  final DateTime? enRevisionEn;
  final DateTime? finalizadaEn;
  final DateTime? rechazadaEn;
}

class EventoFlujoObs {
  const EventoFlujoObs({
    required this.id,
    this.userId,
    this.faseAnterior,
    this.faseAnteriorLabel,
    required this.faseNueva,
    required this.faseNuevaLabel,
    this.asignadoA,
    this.nota = '',
    this.fotos = const [],
    this.duracionAnteriorTexto,
    this.en,
  });

  factory EventoFlujoObs.fromJson(Map<String, dynamic> j) => EventoFlujoObs(
        id: aInt(j['id']),
        userId: aInt(j['user_id']) > 0 ? aInt(j['user_id']) : null,
        faseAnterior: aTexto(j['fase_anterior']).isEmpty ? null : aTexto(j['fase_anterior']),
        faseAnteriorLabel: aTexto(j['fase_anterior_label']).isEmpty ? null : aTexto(j['fase_anterior_label']),
        faseNueva: aTexto(j['fase_nueva']),
        faseNuevaLabel: aTexto(j['fase_nueva_label']).isEmpty
            ? (etiquetasFaseObs[aTexto(j['fase_nueva'])] ?? aTexto(j['fase_nueva']))
            : aTexto(j['fase_nueva_label']),
        asignadoA: aInt(j['asignado_a']) > 0 ? aInt(j['asignado_a']) : null,
        nota: aTexto(j['nota']).trim(),
        fotos: [for (final f in (j['fotos'] is List ? j['fotos'] as List : const [])) if (aTexto(f).isNotEmpty) aTexto(f)],
        duracionAnteriorTexto: aTexto(j['duracion_anterior_texto']).isEmpty ? null : aTexto(j['duracion_anterior_texto']),
        en: DateTime.tryParse(aTexto(j['en'])),
      );

  final int id;
  final int? userId;
  final String? faseAnterior;
  final String? faseAnteriorLabel;
  final String faseNueva;
  final String faseNuevaLabel;
  final int? asignadoA;
  final String nota;
  final List<String> fotos;
  final String? duracionAnteriorTexto;
  final DateTime? en;
}

class TipoObs {
  const TipoObs({
    required this.id,
    required this.nombre,
    this.descripcion = '',
    this.seccionId,
  });

  factory TipoObs.fromJson(Map<String, dynamic> j) => TipoObs(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']).trim(),
        descripcion: aTexto(j['descripcion']).trim(),
        seccionId: aInt(j['seccion_id']) > 0 ? aInt(j['seccion_id']) : null,
      );

  final int id;
  final String nombre;
  final String descripcion;
  final int? seccionId;
}

class SeccionObs {
  const SeccionObs({
    required this.id,
    required this.nombre,
    this.descripcion = '',
    this.color = '#2563eb',
    this.requiereAprobacion = true,
    this.esPredeterminada = false,
    this.puedeAprobar = false,
    this.puedeCrearDirecta = false,
    this.puedeAsignarAlCrear = false,
    this.puedeTrabajar = false,
    this.responsables = const [],
    this.tipos = const [],
  });

  factory SeccionObs.fromJson(Map<String, dynamic> j) => SeccionObs(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']).trim(),
        descripcion: aTexto(j['descripcion']).trim(),
        color: aTexto(j['color']).trim().isEmpty ? '#2563eb' : aTexto(j['color']).trim(),
        requiereAprobacion: j.containsKey('requiere_aprobacion') ? aBool(j['requiere_aprobacion']) : true,
        esPredeterminada: aBool(j['es_predeterminada']),
        puedeAprobar: aBool(j['puede_aprobar']),
        puedeCrearDirecta: aBool(j['puede_crear_directa']),
        puedeAsignarAlCrear: aBool(j['puede_asignar_al_crear']),
        puedeTrabajar: aBool(j['puede_trabajar']),
        responsables: aListaDeMapas(j['responsables']).map(PersonaTarea.fromJson).where((p) => p.id > 0).toList(),
        tipos: aListaDeMapas(j['tipos']).map(TipoObs.fromJson).where((t) => t.id > 0).toList(),
      );

  final int id;
  final String nombre;
  final String descripcion;
  final String color;
  final bool requiereAprobacion;
  final bool esPredeterminada;
  final bool puedeAprobar;
  final bool puedeCrearDirecta;
  final bool puedeAsignarAlCrear;
  final bool puedeTrabajar;
  final List<PersonaTarea> responsables;
  final List<TipoObs> tipos;
}

class Observacion {
  const Observacion({
    required this.id,
    this.clase = 'solicitud',
    required this.tipoId,
    required this.tipo,
    this.categoriaId,
    this.seccionId,
    this.seccion = '',
    this.seccionColor = '#2563eb',
    this.destinatarioUserId,
    this.vistaPor,
    this.vistaEn,
    this.convertidaPor,
    this.convertidaEn,
    this.puedeGestionarObs = false,
    this.puedeAprobar,
    this.puedeTrabajar,
    this.categoria = '',
    required this.prioridad,
    this.titulo = '',
    required this.descripcion,
    required this.autor,
    this.creadaEn,
    this.fotos = const [],
    this.fotosRevision = const [],
    this.comentarios = 0,
    this.conversacion = false,
    this.resuelta,
    this.flujoEstado = 'pendiente_aprobacion',
    this.flujoLabel = 'Por aprobar',
    this.esDirecta = false,
    this.asignadoA,
    this.aprobadaPor,
    this.motivoRechazo = '',
    this.fases = const FasesObs(),
    this.enPausa = false,
    this.pausadaEn,
    this.motivoPausa = '',
    this.duracionProcesoSeg = 0,
    this.duracionProcesoTexto = '0m',
    this.duracionTotalTexto,
    this.historial = const [],
  });

  factory Observacion.fromJson(Map<String, dynamic> j) {
    final p = aTexto(j['prioridad']);
    final r = j['resuelta'];
    final creada = DateTime.tryParse(aTexto(j['creada_en'])) ?? DateTime.tryParse(aTexto(aMapa(j['fases'])['creada_en']));
    final resueltaObj = r is Map<String, dynamic> && aTexto(j['estado']) != 'pendiente'
        ? Resolucion(en: DateTime.tryParse(aTexto(r['en'])), por: aInt(r['por']), nota: aTexto(r['nota']).trim())
        : null;
    final flujoRaw = aTexto(j['flujo_estado']);
    final flujo = flujoRaw.isNotEmpty ? flujoRaw : (resueltaObj != null ? 'finalizado' : 'pendiente_aprobacion');
    final desc = aTexto(j['descripcion']).trim();
    final titRaw = aTexto(j['titulo']).trim();
    final evsRaw = j['historial'] is List ? j['historial'] : (j['eventos'] is List ? j['eventos'] : const []);
    final durSeg = aInt(j['duracion_proceso_seg']);
    final secIdRaw = aInt(j['seccion_id']);
    final catIdRaw = aInt(j['categoria_id']);
    final destUserRaw = aInt(j['destinatario_user_id']);
    final claseRaw = aTexto(j['clase']).trim();
    return Observacion(
      id: aInt(j['id']),
      clase: claseRaw == 'observacion' ? 'observacion' : 'solicitud',
      tipoId: aInt(j['tipo_id']),
      tipo: aTexto(j['tipo']).trim().isEmpty ? 'Observación' : aTexto(j['tipo']).trim(),
      categoriaId: catIdRaw > 0 ? catIdRaw : null,
      seccionId: secIdRaw > 0 ? secIdRaw : null,
      seccion: aTexto(j['seccion']).trim(),
      seccionColor: aTexto(j['seccion_color']).trim().isEmpty ? '#2563eb' : aTexto(j['seccion_color']).trim(),
      destinatarioUserId: destUserRaw > 0 ? destUserRaw : null,
      vistaPor: aInt(j['vista_por']) > 0 ? aInt(j['vista_por']) : null,
      vistaEn: DateTime.tryParse(aTexto(j['vista_en'])),
      convertidaPor: aInt(j['convertida_por']) > 0 ? aInt(j['convertida_por']) : null,
      convertidaEn: DateTime.tryParse(aTexto(j['convertida_en'])),
      puedeGestionarObs: aBool(j['puede_gestionar_obs']),
      puedeAprobar: j.containsKey('puede_aprobar') ? aBool(j['puede_aprobar']) : null,
      puedeTrabajar: j.containsKey('puede_trabajar') ? aBool(j['puede_trabajar']) : null,
      categoria: aTexto(j['categoria']).trim(),
      prioridad: prioridadesObs.contains(p) ? p : 'media',
      titulo: titRaw.isNotEmpty ? titRaw : desc,
      descripcion: desc,
      autor: aInt(j['autor']),
      creadaEn: creada,
      fotos: [for (final f in (j['fotos'] is List ? j['fotos'] as List : const [])) if (aTexto(f).isNotEmpty) aTexto(f)],
      fotosRevision: [for (final f in (j['fotos_revision'] is List ? j['fotos_revision'] as List : const [])) if (aTexto(f).isNotEmpty) aTexto(f)],
      comentarios: aInt(j['comentarios']),
      conversacion: aBool(j['conversacion']),
      resuelta: resueltaObj,
      flujoEstado: flujo,
      flujoLabel: aTexto(j['flujo_label']).trim().isNotEmpty ? aTexto(j['flujo_label']).trim() : (etiquetasFaseObs[flujo] ?? flujo),
      esDirecta: aBool(j['es_directa']),
      asignadoA: aInt(j['asignado_a']) > 0 ? aInt(j['asignado_a']) : null,
      aprobadaPor: aInt(j['aprobada_por']) > 0 ? aInt(j['aprobada_por']) : null,
      motivoRechazo: aTexto(j['motivo_rechazo']).trim(),
      fases: FasesObs.fromJson(aMapa(j['fases']), fallbackCreada: creada),
      enPausa: aBool(j['en_pausa']),
      pausadaEn: DateTime.tryParse(aTexto(j['pausada_en'])),
      motivoPausa: aTexto(j['motivo_pausa']).trim(),
      duracionProcesoSeg: durSeg,
      duracionProcesoTexto: aTexto(j['duracion_proceso_texto']).trim().isNotEmpty
          ? aTexto(j['duracion_proceso_texto']).trim()
          : formatearDuracionObs(durSeg),
      duracionTotalTexto: aTexto(j['duracion_total_texto']).trim().isEmpty ? null : aTexto(j['duracion_total_texto']).trim(),
      historial: aListaDeMapas(evsRaw).map(EventoFlujoObs.fromJson).toList(),
    );
  }

  final int id;
  final String clase;
  final int tipoId;
  final String tipo;
  final int? categoriaId;
  final int? seccionId;
  final String seccion;
  final String seccionColor;
  final int? destinatarioUserId;
  final int? vistaPor;
  final DateTime? vistaEn;
  final int? convertidaPor;
  final DateTime? convertidaEn;
  final bool puedeGestionarObs;
  final bool? puedeAprobar;
  final bool? puedeTrabajar;
  final String categoria;
  final String prioridad;
  final String titulo;
  final String descripcion;
  final int autor;
  final DateTime? creadaEn;
  final List<String> fotos;
  final List<String> fotosRevision;
  final int comentarios;

  /// Si quien mira tiene su conversación: quien ve todas no siempre la recibió, y entonces no puede abrirla.
  final bool conversacion;
  final Resolucion? resuelta;

  // Campos del flujo Jira
  final String flujoEstado;
  final String flujoLabel;
  final bool esDirecta;
  final int? asignadoA;
  final int? aprobadaPor;
  final String motivoRechazo;
  final FasesObs fases;
  final bool enPausa;
  final DateTime? pausadaEn;
  final String motivoPausa;
  final int duracionProcesoSeg;
  final String duracionProcesoTexto;
  final String? duracionTotalTexto;
  final List<EventoFlujoObs> historial;

  bool get esObservacion => clase == 'observacion';
  bool get pendiente => resuelta == null && flujoEstado != 'finalizado' && flujoEstado != 'obs_atendida';
  bool get activa => flujoEstado != 'finalizado' && flujoEstado != 'rechazada' && flujoEstado != 'obs_atendida';

  /// Segundos reales en proceso (sumando el tramo vivo si actualmente está `en_proceso` y sin pausa).
  int duracionEnVivoSeg(DateTime ahora) {
    if (flujoEstado == 'en_proceso' && !enPausa && fases.enProcesoDesdeEn != null) {
      final delta = ahora.difference(fases.enProcesoDesdeEn!).inSeconds;
      return duracionProcesoSeg + (delta > 0 ? delta : 0);
    }
    return duracionProcesoSeg;
  }

  /// «Mantenimiento · Electricidad»: el tipo y la categoría que tenga.
  String get meta => [tipo, categoria].where((s) => s.isNotEmpty).join(' · ');

  /// Lo que se busca: el ID, título, texto, sección, tipo, categoría, solicitante, destinatario, responsable y nota.
  String busqueda(String autorNombre, {String devNombre = '', String destNombre = ''}) =>
      ['#$id', titulo, descripcion, seccion, tipo, categoria, autorNombre, devNombre, destNombre, resuelta?.nota ?? '', motivoRechazo].join(' ');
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
    this.flujoJira = false,
    this.puedeAprobar = false,
    this.puedeCrearDirecta = false,
    this.puedeVerTablero = false,
    this.conteosFlujo = const {},
    this.conteosObservaciones = const {},
    this.desarrolladores = const [],
    this.usuariosDestino = const [],
    this.secciones = const [],
    this.seccionesCrear = const [],
    this.veTodasSecciones = false,
    this.puedeVerAuditoriaPrevia = false,
    this.auditoriaPreviaPendientes = 0,
  });

  factory DatosObservaciones.fromJson(Map<String, dynamic> j) {
    final l = aMapa(j['limites']);
    final t = aMapa(j['totales']);
    final cf = aMapa(j['conteos_flujo']);
    final co = aMapa(j['conteos_observaciones']);
    final aud = aMapa(j['auditoria_previa']);
    final alcanceRaw = aTexto(j['alcance']);
    final alcance = alcanceRaw == 'propias' || alcanceRaw == 'desarrollo' ? alcanceRaw : 'todas';
    final respsRaw = j['responsables'] is List ? j['responsables'] : j['desarrolladores'];
    return DatosObservaciones(
      ahora: DateTime.tryParse(aTexto(j['ahora'])),
      alcance: alcance,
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
      flujoJira: aBool(j['flujo_jira']),
      puedeAprobar: aBool(j['puede_aprobar']),
      puedeCrearDirecta: aBool(j['puede_crear_directa']),
      puedeVerTablero: aBool(j['puede_ver_tablero']),
      conteosFlujo: {for (final e in cf.entries) e.key: aInt(e.value)},
      conteosObservaciones: {for (final e in co.entries) e.key: aInt(e.value)},
      desarrolladores: aListaDeMapas(respsRaw).map(PersonaTarea.fromJson).where((p) => p.id > 0).toList(),
      usuariosDestino: aListaDeMapas(j['usuarios_destino']).map(PersonaTarea.fromJson).where((p) => p.id > 0).toList(),
      secciones: aListaDeMapas(j['secciones']).map(SeccionObs.fromJson).where((s) => s.id > 0).toList(),
      seccionesCrear: aListaDeMapas(j['secciones_crear']).map(SeccionObs.fromJson).where((s) => s.id > 0).toList(),
      veTodasSecciones: aBool(j['ve_todas_secciones']),
      puedeVerAuditoriaPrevia: aBool(aud['puede_ver']),
      auditoriaPreviaPendientes: aInt(aud['pendientes']),
    );
  }

  /// La hora del servidor al responder: los «hace 5 min» se cuentan con ella, no con el reloj del teléfono.
  final DateTime? ahora;

  /// 'todas', 'desarrollo' o 'propias'.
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

  // Campos del flujo Jira y Secciones
  final bool flujoJira;
  final bool puedeAprobar;
  final bool puedeCrearDirecta;
  final bool puedeVerTablero;
  final Map<String, int> conteosFlujo;
  final Map<String, int> conteosObservaciones;
  final List<PersonaTarea> desarrolladores;
  final List<PersonaTarea> usuariosDestino;
  final List<SeccionObs> secciones;
  final List<SeccionObs> seccionesCrear;
  final bool veTodasSecciones;
  final bool puedeVerAuditoriaPrevia;
  final int auditoriaPreviaPendientes;

  bool get propias => alcance == 'propias';
  bool get soloDesarrollo => alcance == 'desarrollo';
  bool get creaDirecto => puedeCrearDirecta || puedeAprobar;

  SeccionObs? seccionPorId(int? id) {
    if (id == null || id <= 0) return null;
    for (final s in secciones) {
      if (s.id == id) return s;
    }
    for (final s in seccionesCrear) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<PersonaTarea> responsablesDeSeccion(int? secId) {
    final s = seccionPorId(secId);
    if (s != null) return s.responsables;
    return desarrolladores;
  }

  int conteoFase(String fase, {int seccionId = 0}) {
    if (seccionId > 0) {
      return observaciones.where((o) => !o.esObservacion && o.seccionId == seccionId && o.flujoEstado == fase).length;
    }
    return conteosFlujo[fase] ?? observaciones.where((o) => !o.esObservacion && o.flujoEstado == fase).length;
  }

  PersonaTarea persona(int id) => personas[id] ?? PersonaTarea(id: id, nombre: 'Usuario retirado');

  /// Las de una vista clásica: 'pendientes' o 'resueltas'.
  List<Observacion> deLaVista(String vista) => [for (final o in observaciones) if (vista == 'resueltas' ? !o.pendiente : o.pendiente) o];
}

// ── Modelos del Historial Diario / Semanal / Mensual ──

class KpisHistorialObs {
  const KpisHistorialObs({
    this.totalActividad = 0,
    this.creadas = 0,
    this.directas = 0,
    this.aprobadas = 0,
    this.iniciadas = 0,
    this.enRevision = 0,
    this.finalizadas = 0,
    this.rechazadas = 0,
    this.duracionTotalTexto = '0m',
    this.duracionPromedioTexto = '0m',
  });

  factory KpisHistorialObs.fromJson(Map<String, dynamic> j) => KpisHistorialObs(
        totalActividad: aInt(j['total_actividad']),
        creadas: aInt(j['creadas']),
        directas: aInt(j['directas']),
        aprobadas: aInt(j['aprobadas']),
        iniciadas: aInt(j['iniciadas']),
        enRevision: aInt(j['en_revision']),
        finalizadas: aInt(j['finalizadas']),
        rechazadas: aInt(j['rechazadas']),
        duracionTotalTexto: aTexto(j['duracion_proceso_total_texto']).isEmpty ? '0m' : aTexto(j['duracion_proceso_total_texto']),
        duracionPromedioTexto: aTexto(j['duracion_proceso_promedio_texto']).isEmpty ? '0m' : aTexto(j['duracion_proceso_promedio_texto']),
      );

  final int totalActividad;
  final int creadas;
  final int directas;
  final int aprobadas;
  final int iniciadas;
  final int enRevision;
  final int finalizadas;
  final int rechazadas;
  final String duracionTotalTexto;
  final String duracionPromedioTexto;
}

class ResumenDevObs {
  const ResumenDevObs({
    required this.userId,
    required this.persona,
    this.porHacer = 0,
    this.enProceso = 0,
    this.enRevision = 0,
    this.finalizadas = 0,
    this.tiempoProcesoTexto = '0m',
    this.tiempoPromedioTexto = '0m',
  });

  factory ResumenDevObs.fromJson(Map<String, dynamic> j) {
    final uid = aInt(j['user_id']);
    final p = aMapa(j['persona']);
    return ResumenDevObs(
      userId: uid,
      persona: p.isNotEmpty ? PersonaTarea.fromJson(p) : PersonaTarea(id: uid, nombre: 'Usuario #$uid'),
      porHacer: aInt(j['por_hacer']),
      enProceso: aInt(j['en_proceso']),
      enRevision: aInt(j['en_revision']),
      finalizadas: aInt(j['finalizadas']),
      tiempoProcesoTexto: aTexto(j['tiempo_proceso_texto']).isEmpty ? '0m' : aTexto(j['tiempo_proceso_texto']),
      tiempoPromedioTexto: aTexto(j['tiempo_promedio_texto']).isEmpty ? '0m' : aTexto(j['tiempo_promedio_texto']),
    );
  }

  final int userId;
  final PersonaTarea persona;
  final int porHacer;
  final int enProceso;
  final int enRevision;
  final int finalizadas;
  final String tiempoProcesoTexto;
  final String tiempoPromedioTexto;
}

class HistorialObservaciones {
  const HistorialObservaciones({
    required this.periodo,
    required this.fecha,
    required this.etiqueta,
    required this.inicio,
    required this.fin,
    required this.anterior,
    required this.siguiente,
    required this.kpis,
    required this.porDesarrollador,
    required this.personas,
    required this.tareas,
  });

  factory HistorialObservaciones.fromJson(Map<String, dynamic> j) => HistorialObservaciones(
        periodo: aTexto(j['periodo']).isEmpty ? 'semanal' : aTexto(j['periodo']),
        fecha: aTexto(j['fecha']),
        etiqueta: aTexto(j['etiqueta']),
        inicio: aTexto(j['inicio']),
        fin: aTexto(j['fin']),
        anterior: aTexto(j['anterior']),
        siguiente: aTexto(j['siguiente']),
        kpis: KpisHistorialObs.fromJson(aMapa(j['kpis'])),
        porDesarrollador: aListaDeMapas(j['por_responsable'] is List ? j['por_responsable'] : j['por_desarrollador']).map(ResumenDevObs.fromJson).toList(),
        personas: {for (final p in aMapa(j['personas']).values) if (p is Map<String, dynamic>) aInt(p['id']): PersonaTarea.fromJson(p)},
        tareas: aListaDeMapas(j['tareas']).map(Observacion.fromJson).where((o) => o.id > 0).toList(),
      );

  final String periodo;
  final String fecha;
  final String etiqueta;
  final String inicio;
  final String fin;
  final String anterior;
  final String siguiente;
  final KpisHistorialObs kpis;
  final List<ResumenDevObs> porDesarrollador;
  final Map<int, PersonaTarea> personas;
  final List<Observacion> tareas;

  PersonaTarea persona(int id) => personas[id] ?? PersonaTarea(id: id, nombre: 'Usuario #$id');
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

final Expando<String> _cacheBusqBaseObs = Expando<String>('busqBaseObs');
final Expando<Map<int, String>> _cacheNombresNorm = Expando<Map<int, String>>('nombresNormObs');

String _busqBaseNorm(Observacion o) =>
    _cacheBusqBaseObs[o] ??= normalObs('#${o.id} ${o.titulo} ${o.descripcion} ${o.seccion} ${o.tipo} ${o.categoria} ${o.resuelta?.nota ?? ''} ${o.motivoRechazo}');

String _nombrePersonaNorm(DatosObservaciones d, int? id) {
  if (id == null || id <= 0) return '';
  final mapa = _cacheNombresNorm[d] ??= {
    for (final e in d.personas.entries) e.key: normalObs(e.value.nombre),
  };
  return mapa[id] ?? '';
}

/// Las de [lista] que pasan los filtros: sección, prioridad, tipo/categoría, responsable y búsqueda sin acentos.
List<Observacion> filtrarObservaciones(
  DatosObservaciones d,
  List<Observacion> lista, {
  int seccionId = 0,
  String prioridad = '',
  int tipo = 0,
  int categoriaId = 0,
  String dev = '',
  String q = '',
  bool sinPrioridad = false,
}) {
  final palabras = normalObs(q).split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  bool pasaDev(Observacion o) {
    if (dev.isEmpty) return true;
    if (dev == 'sin') return o.asignadoA == null;
    if (dev == 'mias') return o.asignadoA == d.yo;
    return o.asignadoA?.toString() == dev;
  }

  return [
    for (final o in lista)
      if ((seccionId <= 0 || o.seccionId == seccionId) &&
          (sinPrioridad || prioridad.isEmpty || o.prioridad == prioridad) &&
          (tipo == 0 || o.tipoId == tipo) &&
          (categoriaId == 0 || o.categoriaId == categoriaId) &&
          pasaDev(o) &&
          (palabras.isEmpty ||
              palabras.every((pal) =>
                  _busqBaseNorm(o).contains(pal) ||
                  _nombrePersonaNorm(d, o.autor).contains(pal) ||
                  _nombrePersonaNorm(d, o.asignadoA).contains(pal) ||
                  _nombrePersonaNorm(d, o.destinatarioUserId).contains(pal))))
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

/// «hace un momento», «hace 5 min», «hace 3 h», «ayer, 4:10 p. m.», «12 nov, 9:05 a. m.», como la web.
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

/// «26 nov, 9:05 a. m.»: fecha corta para fases e historial.
String fechaCortaObs(DateTime? t) {
  if (t == null) return '—';
  final l = t.toLocal();
  return '${l.day} ${_mesesObs[l.month - 1]}, ${_horaObs(l)}';
}

/// El primer nombre de una persona («Ana»), como dice quién resolvió en la fila.
String primerNombreObs(PersonaTarea p) {
  final n = p.nombre.trim().split(RegExp(r'\s+')).first;
  return n.isEmpty ? 'Alguien' : n;
}
