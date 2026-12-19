import '../config.dart';
import 'util.dart';

/// Estado resumido de Auditoría previa que viene adjunto en cada mensaje del chat (`mensaje.auditoria_previa`).
class AuditoriaPreviaMensaje {
  const AuditoriaPreviaMensaje({
    required this.id,
    required this.estado,
    required this.motivo,
    this.prioridad = 'alta',
    this.enviadoPorNombre = '',
    this.enviadoAt,
    this.aprobadaPorNombre,
    this.aprobadaAt,
    this.notaAprobacion,
  });

  factory AuditoriaPreviaMensaje.fromJson(Map<String, dynamic> j) => AuditoriaPreviaMensaje(
        id: aInt(j['id']),
        estado: aTexto(j['estado']),
        motivo: aTexto(j['motivo']),
        prioridad: aTexto(j['prioridad']).isEmpty ? 'alta' : aTexto(j['prioridad']),
        enviadoPorNombre: aTexto(j['enviado_por_nombre']),
        enviadoAt: aTexto(j['enviado_at']).isEmpty ? null : aTexto(j['enviado_at']),
        aprobadaPorNombre: aTexto(j['aprobada_por_nombre']).isEmpty ? null : aTexto(j['aprobada_por_nombre']),
        aprobadaAt: aTexto(j['aprobada_at']).isEmpty ? null : aTexto(j['aprobada_at']),
        notaAprobacion: aTexto(j['nota_aprobacion']).isEmpty ? null : aTexto(j['nota_aprobacion']),
      );

  final int id;
  final String estado;
  final String motivo;
  final String prioridad;
  final String enviadoPorNombre;
  final String? enviadoAt;
  final String? aprobadaPorNombre;
  final String? aprobadaAt;
  final String? notaAprobacion;

  bool get enAuditoria => estado == 'en_auditoria';
  bool get aprobada => estado == 'aprobada';

  Map<String, dynamic> toJson() => {
        'id': id,
        'estado': estado,
        'motivo': motivo,
        'prioridad': prioridad,
        'enviado_por_nombre': enviadoPorNombre,
        'enviado_at': enviadoAt,
        'aprobada_por_nombre': aprobadaPorNombre,
        'aprobada_at': aprobadaAt,
        'nota_aprobacion': notaAprobacion,
      };
}

class DestinoPersonaAuditoria {
  const DestinoPersonaAuditoria({required this.id, required this.nombre});

  factory DestinoPersonaAuditoria.fromJson(Map<String, dynamic> j) => DestinoPersonaAuditoria(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']),
      );

  final int id;
  final String nombre;
}

class DestinoSeccionAuditoria {
  const DestinoSeccionAuditoria({
    required this.id,
    required this.nombre,
    this.color = '#2563eb',
    this.responsablesCount = 0,
  });

  factory DestinoSeccionAuditoria.fromJson(Map<String, dynamic> j) => DestinoSeccionAuditoria(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']),
        color: aTexto(j['color']).isEmpty ? '#2563eb' : aTexto(j['color']),
        responsablesCount: aInt(j['responsables_count']),
      );

  final int id;
  final String nombre;
  final String color;
  final int responsablesCount;
}

class DestinosAuditoriaPrevia {
  const DestinosAuditoriaPrevia({
    this.usuarios = const [],
    this.secciones = const [],
  });

  factory DestinosAuditoriaPrevia.fromJson(Map<String, dynamic> j) => DestinosAuditoriaPrevia(
        usuarios: aListaDeMapas(j['usuarios']).map(DestinoPersonaAuditoria.fromJson).toList(),
        secciones: aListaDeMapas(j['secciones']).map(DestinoSeccionAuditoria.fromJson).toList(),
      );

  final List<DestinoPersonaAuditoria> usuarios;
  final List<DestinoSeccionAuditoria> secciones;
}

class AuditoriaPreviaEvento {
  const AuditoriaPreviaEvento({
    required this.id,
    required this.userId,
    required this.accion,
    required this.nota,
    this.en,
  });

  factory AuditoriaPreviaEvento.fromJson(Map<String, dynamic> j) => AuditoriaPreviaEvento(
        id: aInt(j['id']),
        userId: aInt(j['user_id']),
        accion: aTexto(j['accion']),
        nota: aTexto(j['nota']),
        en: aFecha(j['en']),
      );

  final int id;
  final int userId;
  final String accion;
  final String nota;
  final DateTime? en;
}

class AuditoriaPreviaAdjunto {
  const AuditoriaPreviaAdjunto({
    required this.id,
    required this.auditoriaId,
    required this.nombre,
    required this.mime,
    required this.ext,
    required this.tamanio,
    required this.esImagen,
    required this.esVideo,
    required this.esAudio,
    required this.esPdf,
  });

  factory AuditoriaPreviaAdjunto.fromJson(Map<String, dynamic> j, int auditoriaId) => AuditoriaPreviaAdjunto(
        id: aInt(j['id']),
        auditoriaId: auditoriaId,
        nombre: aTexto(j['nombre']),
        mime: aTexto(j['mime']),
        ext: aTexto(j['ext']),
        tamanio: aInt(j['tamanio']),
        esImagen: aBool(j['es_imagen']),
        esVideo: aBool(j['es_video']),
        esAudio: aBool(j['es_audio']),
        esPdf: aBool(j['es_pdf']),
      );

  final int id;
  final int auditoriaId;
  final String nombre;
  final String mime;
  final String ext;
  final int tamanio;
  final bool esImagen;
  final bool esVideo;
  final bool esAudio;
  final bool esPdf;

  /// Ruta autenticada por token Bearer de la API del chat (`GET /api/chat/v1/mi-panel/auditoria-previa/{id}/adjunto`).
  String get urlApi => '$apiBase/mi-panel/auditoria-previa/$auditoriaId/adjunto';
  String get miniUrlApi => '$urlApi?mini=1';
}

class AuditoriaPreviaItem {
  const AuditoriaPreviaItem({
    required this.id,
    required this.estado,
    required this.origenCategoria,
    required this.mensajeTipo,
    this.entidadTipo,
    this.entidadId,
    required this.tipoClave,
    required this.tipoLabel,
    required this.conversacionId,
    required this.conversacionNombre,
    required this.mensajeId,
    this.autorMensajeId,
    required this.titulo,
    required this.motivo,
    required this.prioridad,
    required this.enviadoPor,
    this.enviadoAt,
    this.asignadoUserId,
    this.asignadoSeccionId,
    this.asignadoSeccionNombre = '',
    this.asignadoSeccionColor = '#2563eb',
    this.asignadoPor,
    this.asignadoAt,
    this.esParaMi = false,
    this.puedeAsignar = false,
    this.puedeReportarSolucion = false,
    this.solucionNota = '',
    this.solucionadoPor,
    this.solucionadoAt,
    this.aprobadaPor,
    this.aprobadaAt,
    this.notaAprobacion = '',
    this.contenido = '',
    this.fechaMensaje = '',
    this.fichaCampos = const [],
    this.adjunto,
    this.eventos = const [],
  });

  factory AuditoriaPreviaItem.fromJson(Map<String, dynamic> j) {
    final id = aInt(j['id']);
    final adj = j['adjunto'];
    final camposRaw = j['ficha_campos'];
    final campos = <MapEntry<String, String>>[];
    if (camposRaw is List) {
      for (final c in camposRaw) {
        if (c is Map) {
          final et = aTexto(c['etiqueta'] ?? c['label']).trim();
          final val = aTexto(c['valor'] ?? c['value']).trim();
          if (et.isNotEmpty || val.isNotEmpty) {
            campos.add(MapEntry(et, val));
          }
        }
      }
    }
    return AuditoriaPreviaItem(
      id: id,
      estado: aTexto(j['estado']),
      origenCategoria: aTexto(j['origen_categoria']),
      mensajeTipo: aTexto(j['mensaje_tipo']),
      entidadTipo: aTexto(j['entidad_tipo']).isEmpty ? null : aTexto(j['entidad_tipo']),
      entidadId: j['entidad_id'] == null ? null : aInt(j['entidad_id']),
      tipoClave: aTexto(j['tipo_clave']),
      tipoLabel: aTexto(j['tipo_label']),
      conversacionId: aInt(j['conversacion_id']),
      conversacionNombre: aTexto(j['conversacion_nombre']),
      mensajeId: aInt(j['mensaje_id']),
      autorMensajeId: j['autor_mensaje_id'] == null ? null : aInt(j['autor_mensaje_id']),
      titulo: aTexto(j['titulo']),
      motivo: aTexto(j['motivo']),
      prioridad: aTexto(j['prioridad']).isEmpty ? 'alta' : aTexto(j['prioridad']),
      enviadoPor: aInt(j['enviado_por']),
      enviadoAt: aFecha(j['enviado_at']),
      asignadoUserId: j['asignado_user_id'] == null ? null : aInt(j['asignado_user_id']),
      asignadoSeccionId: j['asignado_seccion_id'] == null ? null : aInt(j['asignado_seccion_id']),
      asignadoSeccionNombre: aTexto(j['asignado_seccion_nombre']),
      asignadoSeccionColor: aTexto(j['asignado_seccion_color']).isEmpty ? '#2563eb' : aTexto(j['asignado_seccion_color']),
      asignadoPor: j['asignado_por'] == null ? null : aInt(j['asignado_por']),
      asignadoAt: aFecha(j['asignado_at']),
      esParaMi: aBool(j['es_para_mi']),
      puedeAsignar: aBool(j['puede_asignar']),
      puedeReportarSolucion: aBool(j['puede_reportar_solucion']),
      solucionNota: aTexto(j['solucion_nota']),
      solucionadoPor: j['solucionado_por'] == null ? null : aInt(j['solucionado_por']),
      solucionadoAt: aFecha(j['solucionado_at']),
      aprobadaPor: j['aprobada_por'] == null ? null : aInt(j['aprobada_por']),
      aprobadaAt: aFecha(j['aprobada_at']),
      notaAprobacion: aTexto(j['nota_aprobacion']),
      contenido: aTexto(j['contenido']),
      fechaMensaje: aTexto(j['fecha_mensaje']),
      fichaCampos: campos,
      adjunto: adj is Map<String, dynamic> ? AuditoriaPreviaAdjunto.fromJson(adj, id) : null,
      eventos: aListaDeMapas(j['eventos']).map(AuditoriaPreviaEvento.fromJson).toList(),
    );
  }

  final int id;
  final String estado;
  final String origenCategoria;
  final String mensajeTipo;
  final String? entidadTipo;
  final int? entidadId;
  final String tipoClave;
  final String tipoLabel;
  final int conversacionId;
  final String conversacionNombre;
  final int mensajeId;
  final int? autorMensajeId;
  final String titulo;
  final String motivo;
  final String prioridad;
  final int enviadoPor;
  final DateTime? enviadoAt;
  final int? asignadoUserId;
  final int? asignadoSeccionId;
  final String asignadoSeccionNombre;
  final String asignadoSeccionColor;
  final int? asignadoPor;
  final DateTime? asignadoAt;
  final bool esParaMi;
  final bool puedeAsignar;
  final bool puedeReportarSolucion;
  final String solucionNota;
  final int? solucionadoPor;
  final DateTime? solucionadoAt;
  final int? aprobadaPor;
  final DateTime? aprobadaAt;
  final String notaAprobacion;
  final String contenido;
  final String fechaMensaje;
  final List<MapEntry<String, String>> fichaCampos;
  final AuditoriaPreviaAdjunto? adjunto;
  final List<AuditoriaPreviaEvento> eventos;

  bool get enAuditoria => estado == 'en_auditoria';
  bool get aprobada => estado == 'aprobada';
  bool get tieneSolucion => solucionadoAt != null || solucionNota.trim().isNotEmpty;
}

class AuditoriaPreviaResumen {
  const AuditoriaPreviaResumen({
    this.pendientes = 0,
    this.aprobadas = 0,
    this.fichas = 0,
    this.soportes = 0,
    this.conSolucion = 0,
    this.paraMi = 0,
    this.total = 0,
  });

  factory AuditoriaPreviaResumen.fromJson(Map<String, dynamic> j) => AuditoriaPreviaResumen(
        pendientes: aInt(j['pendientes']),
        aprobadas: aInt(j['aprobadas']),
        fichas: aInt(j['fichas']),
        soportes: aInt(j['soportes']),
        conSolucion: aInt(j['con_solucion']),
        paraMi: aInt(j['para_mi']),
        total: aInt(j['total']),
      );

  final int pendientes;
  final int aprobadas;
  final int fichas;
  final int soportes;
  final int conSolucion;
  final int paraMi;
  final int total;
}

class AuditoriaPreviaDatos {
  const AuditoriaPreviaDatos({
    this.esPresidenciaAdmin = false,
    this.puedeAprobar = false,
    this.puedeEnviar = false,
    this.yo = 0,
    this.resumen = const AuditoriaPreviaResumen(),
    this.destinos = const DestinosAuditoriaPrevia(),
    this.personas = const {},
    this.items = const [],
  });

  factory AuditoriaPreviaDatos.fromJson(Map<String, dynamic> j) {
    final personasRaw = aMapa(j['personas']);
    final personas = <int, String>{};
    for (final e in personasRaw.entries) {
      final k = int.tryParse(e.key);
      if (k != null && k > 0) {
        personas[k] = aTexto(e.value);
      }
    }
    return AuditoriaPreviaDatos(
      esPresidenciaAdmin: aBool(j['es_presidencia_admin']),
      puedeAprobar: aBool(j['puede_aprobar']),
      puedeEnviar: aBool(j['puede_enviar']),
      yo: aInt(j['yo']),
      resumen: AuditoriaPreviaResumen.fromJson(aMapa(j['resumen'])),
      destinos: DestinosAuditoriaPrevia.fromJson(aMapa(j['destinos'])),
      personas: personas,
      items: aListaDeMapas(j['items']).map(AuditoriaPreviaItem.fromJson).toList(),
    );
  }

  final bool esPresidenciaAdmin;
  final bool puedeAprobar;
  final bool puedeEnviar;
  final int yo;
  final AuditoriaPreviaResumen resumen;
  final DestinosAuditoriaPrevia destinos;
  final Map<int, String> personas;
  final List<AuditoriaPreviaItem> items;

  String nombreDe(int? uid) {
    if (uid == null || uid <= 0) return '';
    return personas[uid] ?? 'Usuario #$uid';
  }
}
