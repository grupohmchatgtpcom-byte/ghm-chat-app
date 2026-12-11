import 'util.dart';

/// Una fila de la lista de chats (`ajax/conversaciones` y `ajax/poll`).
class Conversacion {
  Conversacion({
    required this.id,
    required this.tipo,
    required this.esPropia,
    required this.titulo,
    required this.subtitulo,
    required this.otroUsuarioId,
    required this.enLinea,
    required this.favorito,
    required this.archivado,
    required this.silenciado,
    required this.noLeidos,
    required this.menciones,
    this.comentarios = 0,
    required this.ultimoLeidoId,
    required this.ultimoMensajeId,
    required this.ultimoMensajeTexto,
    required this.fechaUltimoMensaje,
    this.foto = '',
    this.miVistaRestringida = false,
    this.soloAdminsEscriben = false,
    this.puedeEscribir = true,
    this.comunidadId,
    this.esAvisosComunidad = false,
  });

  factory Conversacion.fromJson(Map<String, dynamic> j) {
    final soloAdmins = aBool(j['solo_admins_escriben']);
    final comId = aInt(j['comunidad_id']);
    return Conversacion(
      id: aInt(j['id']),
      tipo: aTexto(j['tipo']),
      esPropia: aBool(j['es_propia']),
      titulo: aTexto(j['titulo']),
      subtitulo: aTexto(j['subtitulo']),
      otroUsuarioId: aInt(j['otro_usuario_id']),
      enLinea: aBool(j['en_linea']),
      favorito: aBool(j['favorito']),
      archivado: aBool(j['archivado']),
      silenciado: aBool(j['silenciado']),
      noLeidos: aInt(j['no_leidos']),
      menciones: aInt(j['menciones']),
      comentarios: aInt(j['comentarios']),
      ultimoLeidoId: aInt(j['ultimo_leido_id']),
      ultimoMensajeId: aInt(j['ultimo_mensaje_id']),
      ultimoMensajeTexto: aTexto(j['ultimo_mensaje_texto']),
      fechaUltimoMensaje: aFecha(j['fecha_ultimo_mensaje'] ?? j['ultimo_mensaje_fecha']),
      foto: aTexto(j['foto']),
      miVistaRestringida: aBool(j['mi_vista_restringida']),
      soloAdminsEscriben: soloAdmins,
      puedeEscribir: j.containsKey('puede_escribir') ? aBool(j['puede_escribir']) : !soloAdmins,
      comunidadId: comId > 0 ? comId : null,
      esAvisosComunidad: aBool(j['es_avisos_comunidad']),
    );
  }

  final int id;

  /// `privada` o `grupo`.
  final String tipo;

  /// «Tú · Notas personales».
  final bool esPropia;
  final String titulo;
  final String subtitulo;

  /// En una privada, el otro; 0 en un grupo.
  final int otroUsuarioId;
  final bool enLinea;
  final bool favorito;
  final bool archivado;
  final bool silenciado;
  final int noLeidos;
  final int menciones;

  /// Los comentarios nuevos de las fichas de este chat que no he visto (10 nov 2026, `ComentariosNuevos`): el 💬 naranja.
  final int comentarios;
  final int ultimoLeidoId;
  final int ultimoMensajeId;
  final String ultimoMensajeTexto;
  final DateTime? fechaUltimoMensaje;

  /// La foto (ruta pública): la de la otra persona en un privado, la del grupo en un grupo; vacía si no tiene.
  final String foto;

  /// En un grupo, si quien consulta solo puede ver sus propios mensajes, respuestas, menciones y fijados.
  final bool miVistaRestringida;

  /// En un canal de Avisos de comunidad, si solo los administradores pueden escribir.
  final bool soloAdminsEscriben;

  /// Si quien consulta puede enviar mensajes/archivos en esta conversación.
  final bool puedeEscribir;

  /// ID de la comunidad a la que pertenece este grupo o canal de Avisos, o null.
  final int? comunidadId;

  /// Si esta conversación es el canal de Avisos de una comunidad.
  final bool esAvisosComunidad;

  bool get esGrupo => tipo == 'grupo';

  /// Para guardarla en el teléfono: las mismas claves que manda el servidor.
  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo,
        'es_propia': esPropia,
        'titulo': titulo,
        'subtitulo': subtitulo,
        'otro_usuario_id': otroUsuarioId,
        'en_linea': enLinea,
        'favorito': favorito,
        'archivado': archivado,
        'silenciado': silenciado,
        'no_leidos': noLeidos,
        'menciones': menciones,
        'comentarios': comentarios,
        'ultimo_leido_id': ultimoLeidoId,
        'ultimo_mensaje_id': ultimoMensajeId,
        'ultimo_mensaje_texto': ultimoMensajeTexto,
        'fecha_ultimo_mensaje': fechaUltimoMensaje?.toIso8601String(),
        'foto': foto,
        'mi_vista_restringida': miVistaRestringida,
        'solo_admins_escriben': soloAdminsEscriben,
        'puede_escribir': puedeEscribir,
        'comunidad_id': comunidadId,
        'es_avisos_comunidad': esAvisosComunidad,
      };
}
