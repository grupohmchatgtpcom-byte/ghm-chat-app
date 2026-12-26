import 'dart:convert';

import 'auditoria_previa.dart';
import 'ubicacion.dart';
import 'util.dart';

/// Cómo va un mensaje mío que todavía no confirma el servidor.
/// `enCola`: sin red; está guardado en el teléfono y sale solo al volver la
/// señal (`ColaEnvio`).
enum EstadoEnvio { enviado, enviando, fallido, enCola }

/// Lo que dice la cita de una ficha (la respuesta a un pedido, un cobro, un cierre…). Su `contenido` es el JSON de la
/// ficha y no se enseña tal cual (14 nov 2026: salía `{"formato":"cierre_flujo",…`): su título o, si no lo trae, el nombre
/// de su tipo.
String citaDeFicha(String contenido) {
  try {
    final j = jsonDecode(contenido);
    if (j is Map) {
      final titulo = aTexto(j['titulo']).trim();
      final desc = aTexto(j['descripcion']).trim();
      final push = aTexto(j['push']).trim();
      final respaldo = desc.isNotEmpty ? desc : push;
      final etiqueta = titulo.isNotEmpty
          ? titulo
          : (respaldo.isNotEmpty ? respaldo : FichaAccion.tituloDe(aTexto(j['formato'] ?? j['tipo'])));
      return '📋 $etiqueta';
    }
  } catch (_) {
    // Un JSON cortado (una cita vieja del servidor): solo «Ficha».
  }
  return '📋 Ficha';
}

/// El archivo de un mensaje de imagen, video o documento.
class Adjunto {
  Adjunto({
    required this.id,
    required this.nombre,
    required this.mime,
    required this.tamanio,
    required this.ext,
    this.ancho,
    this.alto,
    this.duracionMs,
    this.onda,
    this.rutaLocal,
  });

  factory Adjunto.fromJson(Map<String, dynamic> j) => Adjunto(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre']),
        mime: aTexto(j['mime']),
        tamanio: aInt(j['tamanio']),
        ext: aTexto(j['ext']),
        ancho: j['ancho'] == null ? null : aInt(j['ancho']),
        alto: j['alto'] == null ? null : aInt(j['alto']),
        duracionMs: j['duracion_ms'] == null ? null : aInt(j['duracion_ms']),
        onda: aTexto(j['onda']).isEmpty ? null : aTexto(j['onda']),
        rutaLocal: aTexto(j['ruta_local']).isEmpty ? null : aTexto(j['ruta_local']),
      );

  /// El que se acaba de mandar desde este teléfono: su archivo sigue aquí y se enseña ese, sin bajarlo otra vez.
  Adjunto conRutaLocal(String? ruta) => Adjunto(
        id: id,
        nombre: nombre,
        mime: mime,
        tamanio: tamanio,
        ext: ext,
        ancho: ancho,
        alto: alto,
        duracionMs: duracionMs,
        onda: onda,
        rutaLocal: ruta,
      );

  final int id;
  final String nombre;
  final String mime;
  final int tamanio;
  final String ext;

  /// Las medidas de la foto, para reservar su hueco antes de que cargue.
  final int? ancho;
  final int? alto;

  /// Las notas de voz (17 oct 2026): cuánto duran y su onda, 48 barras de 0 a 31 en base 32 (`App\Chat\NotaDeVoz`).
  final int? duracionMs;
  final String? onda;

  /// El archivo en este teléfono (lo que se está subiendo, o lo recién mandado). Puede haber desaparecido: quien lo
  /// use mira que exista y, si no, lo baja.
  final String? rutaLocal;

  bool get esImagen => mime.startsWith('image/');
  bool get esAudio => mime.startsWith('audio/');

  /// Una nota grabada en el chat (`nota-de-voz-….m4a`), no un audio adjuntado: la web solo le pone el nombre a lo
  /// segundo.
  bool get esNotaDeVoz => nombre.startsWith('nota-de-voz');
  bool get esVideo => mime.startsWith('video/');

  /// Las barras de la onda, de 0 a 1. Vacía si el servidor no la tiene.
  List<double> get barras {
    final o = onda;
    if (o == null) return const [];
    return [for (final c in o.split('')) (int.tryParse(c, radix: 32) ?? 0) / 31];
  }

  /// «0:42».
  String get duracionLegible {
    final s = ((duracionMs ?? 0) / 1000).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'mime': mime,
        'tamanio': tamanio,
        'ext': ext,
        'ancho': ancho,
        'alto': alto,
        'duracion_ms': duracionMs,
        'onda': onda,
        'ruta_local': rutaLocal,
      };

  /// «1,2 MB», «340 KB».
  String get tamanioLegible {
    if (tamanio <= 0) return '';
    if (tamanio < 1024 * 1024) return '${(tamanio / 1024).ceil()} KB';
    return '${(tamanio / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
}

/// El mensaje al que este responde.
class RespuestaInfo {
  RespuestaInfo({required this.id, required this.autor, required this.tipo, required this.contenido});

  factory RespuestaInfo.fromJson(Map<String, dynamic> j) => RespuestaInfo(
        id: aInt(j['id']),
        autor: aTexto(j['autor']).trim(),
        tipo: aTexto(j['tipo']),
        contenido: aTexto(j['contenido']),
      );

  final int id;
  final String autor;
  final String tipo;
  final String contenido;

  Map<String, dynamic> toJson() => {'id': id, 'autor': autor, 'tipo': tipo, 'contenido': contenido};
}

class Reaccion {
  Reaccion({required this.emoji, required this.usuarioId, required this.usuarioNombre, required this.esMio});

  factory Reaccion.fromJson(Map<String, dynamic> j) => Reaccion(
        emoji: aTexto(j['emoji']),
        usuarioId: aInt(j['usuario_id']),
        usuarioNombre: aTexto(j['usuario_nombre']),
        esMio: aBool(j['es_mio']),
      );

  final String emoji;
  final int usuarioId;
  final String usuarioNombre;
  final bool esMio;

  Map<String, dynamic> toJson() => {'emoji': emoji, 'usuario_id': usuarioId, 'usuario_nombre': usuarioNombre, 'es_mio': esMio};
}

/// La ficha de un mensaje de tipo `accion` (pedido, solicitud de pago,
/// observación, cierre de caja…). En la fase 5 cada tipo tendrá su tarjeta;
/// mientras, se enseña el texto que el servidor manda en `contenido`.
class FichaAccion {
  FichaAccion({required this.clave, required this.entidadTipo, required this.entidadId, required this.snapshot});

  factory FichaAccion.fromJson(Map<String, dynamic> j) => FichaAccion(
        clave: aTexto(j['clave']),
        entidadTipo: aTexto(j['entidad_tipo']),
        entidadId: aInt(j['entidad_id']),
        snapshot: aMapa(j['snapshot']),
      );

  final String clave;
  final String entidadTipo;
  final int entidadId;
  final Map<String, dynamic> snapshot;

  Map<String, dynamic> toJson() => {'clave': clave, 'entidad_tipo': entidadTipo, 'entidad_id': entidadId, 'snapshot': snapshot};

  /// El nombre del tipo de ficha, para la cabecera de la tarjeta. Un registro de CxC2 dice el suyo —cobro, descuento o
  /// nota— en `clase_label` (26 oct 2026).
  String get titulo => entidadTipo == 'cobro' && aTexto(snapshot['clase_label']).isNotEmpty ? aTexto(snapshot['clase_label']) : tituloDe(entidadTipo);

  /// El nombre de un tipo de ficha («Pedido», «Cierre del flujo de caja»…); «Ficha» si no se conoce.
  static String tituloDe(String entidadTipo) =>
      const {
        'pedido': 'Pedido',
        'solicitud_pago': 'Solicitud de pago',
        'presupuesto': 'Presupuesto',
        'egreso': 'Egreso',
        'egreso_tarjeta': 'Egreso',
        'observacion': 'Observación',
        'asistencia': 'Asistencia',
        'asistencia_autorizacion': 'Asistencia',
        'asistencia_foto': 'Asistencia',
        'asistencia_aviso': 'Aviso de asistencia',
        'olvido_marca': 'Reporte de marca',
        'cierre_caja': 'Cierre de caja',
        'cierre_flujo': 'Cierre del flujo de caja',
        'visita': 'Visita',
        'ruta': 'Ruta',
        'marketing': 'Material de marketing',
        'catalogo': 'Catálogo',
        'cobro': 'Cobro',
        'cotizacion': 'Cotización',
        'solicitud_carga': 'Solicitud de carga',
        'descarga': 'Solicitud de descarga',
        'conteo': 'Conteo de inventario',
        'ajuste_solicitud': 'Solicitud de ajuste',
        'revision_sugerencia': 'Sugerencia de un cliente',
        'revision_pedido': 'Pedido de cliente',
        'despacho_ruta': 'Ruta de despacho',
        'deuda_colaborador': 'Deuda de colaborador',
        'solicitud_deuda': 'Solicitud de carga de deuda',
        'verificacion_pago_tienda': 'Verificación de pago',
      }[entidadTipo] ??
      'Ficha';

  /// De quién o de qué es, en una línea, mientras la ficha no tenga su tarjeta (fase 5). Sale del snapshot: el
  /// `contenido` de las fichas nuevas (cobro, cotización, aviso de asistencia) es su JSON y no se enseña tal cual.
  String get lineaPrincipal {
    for (final k in const ['linea', 'cliente', 'cliente_nombre', 'tienda_nombre', 'colaborador', 'colaborador_nombre', 'descripcion', 'titulo', 'tipo_etiqueta']) {
      final v = _textoDe(snapshot[k]);
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  /// El folio, el total y el estado, separados por «·».
  String get lineaDetalle {
    final partes = <String>[];
    final folio = _textoDe(snapshot['folio']).isNotEmpty ? _textoDe(snapshot['folio']) : _textoDe(snapshot['numero']);
    if (folio.isNotEmpty) partes.add(folio);
    final total = snapshot['total_usd'] ?? snapshot['monto_usd'] ?? snapshot['total'];
    if (total is num && total > 0) partes.add('\$${formatoMonto(total)}');
    final estado = _textoDe(snapshot['estado_label']).isNotEmpty ? _textoDe(snapshot['estado_label']) : _textoDe(snapshot['resultado_label']);
    if (estado.isNotEmpty) partes.add(estado);
    final titulo = _textoDe(snapshot['titulo']);
    if (titulo.isNotEmpty && titulo != lineaPrincipal) partes.add(titulo);
    return partes.join(' · ');
  }

  static String _textoDe(dynamic v) {
    if (v is Map) return aTexto(v['nombre'] ?? v['name'] ?? v['titulo']).trim();
    if (v is List) return '';
    return aTexto(v).trim();
  }
}

/// «1.234,56»: los montos como se escriben en Venezuela.
String formatoMonto(num n) {
  final partes = n.abs().toStringAsFixed(2).split('.');
  final entero = partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${n < 0 ? '-' : ''}$entero,${partes[1]}';
}

/// Quién vio un mensaje (`ajax/info_mensaje`, 20 oct 2026).
class PersonaVista {
  PersonaVista({required this.id, required this.nombre, required this.retirado});

  factory PersonaVista.fromJson(Map<String, dynamic> j) =>
      PersonaVista(id: aInt(j['id']), nombre: aTexto(j['nombre']).trim(), retirado: aBool(j['retirado']));

  final int id;
  final String nombre;

  /// Ya no está en el grupo (solo en grupos).
  final bool retirado;
}

/// «Info. del mensaje»: quién lo vio y quién no. No hay hora de lectura: «visto» es haber leído hasta ahí.
class InfoMensaje {
  InfoMensaje({required this.esGrupo, required this.vistos, required this.sinVer});

  factory InfoMensaje.fromJson(Map<String, dynamic> j) => InfoMensaje(
        esGrupo: aBool(j['es_grupo']),
        vistos: aListaDeMapas(j['vistos']).map(PersonaVista.fromJson).toList(),
        sinVer: aListaDeMapas(j['sin_ver']).map(PersonaVista.fromJson).toList(),
      );

  final bool esGrupo;
  final List<PersonaVista> vistos;
  final List<PersonaVista> sinVer;
}

/// Un mensaje de `ajax/mensajes`, `ajax/poll` o `ajax/enviar`.
class Mensaje {
  Mensaje({
    required this.id,
    required this.usuarioId,
    required this.autorNombre,
    required this.autorCargo,
    required this.esMio,
    required this.leido,
    required this.fijado,
    required this.reenviado,
    required this.tipo,
    required this.contenido,
    required this.respondeA,
    required this.respondeInfo,
    required this.editado,
    required this.fecha,
    required this.adjunto,
    required this.accion,
    required this.reacciones,
    this.clienteUuid,
    this.estado = EstadoEnvio.enviado,
    this.error,
    this.sinEscuchar = false,
    this.envio,
    this.editadoEn = '',
    this.editable = false,
    this.editableHasta,
    this.auditoriaPrevia,
  });

  factory Mensaje.fromJson(Map<String, dynamic> j) {
    final adj = j['adjunto'];
    final acc = j['accion'];
    final resp = j['responde_info'];
    final aud = j['auditoria_previa'];
    return Mensaje(
      id: aInt(j['id']),
      usuarioId: aInt(j['usuario_id']),
      autorNombre: aTexto(j['autor_nombre']).trim(),
      autorCargo: aTexto(j['autor_cargo']),
      esMio: aBool(j['es_mio']),
      leido: aBool(j['leido']),
      fijado: aBool(j['fijado']),
      reenviado: aBool(j['reenviado']),
      tipo: aTexto(j['tipo']).isEmpty ? 'texto' : aTexto(j['tipo']),
      contenido: aTexto(j['contenido']),
      respondeA: j['responde_a'] == null ? null : aInt(j['responde_a']),
      respondeInfo: resp is Map<String, dynamic> ? RespuestaInfo.fromJson(resp) : null,
      editado: aBool(j['editado']),
      fecha: aFecha(j['fecha']) ?? DateTime.now(),
      adjunto: adj is Map<String, dynamic> ? Adjunto.fromJson(adj) : null,
      accion: acc is Map<String, dynamic> ? FichaAccion.fromJson(acc) : null,
      reacciones: aListaDeMapas(j['reacciones']).map(Reaccion.fromJson).toList(),
      sinEscuchar: aBool(j['sin_escuchar']),
      editadoEn: aTexto(j['editado_en']),
      editable: aBool(j['editable']),
      editableHasta: j['editable_hasta'] == null ? null : aInt(j['editable_hasta']),
      auditoriaPrevia: aud is Map<String, dynamic> ? AuditoriaPreviaMensaje.fromJson(aud) : null,
    );
  }

  /// Un mensaje mío que se pinta YA, antes de que el servidor lo confirme.
  /// Su id es negativo hasta entonces.
  factory Mensaje.provisional({
    required int idLocal,
    required int usuarioId,
    required String autorNombre,
    required String contenido,
    required String clienteUuid,
    int? respondeA,
    RespuestaInfo? respondeInfo,
    String tipo = 'texto',
    Adjunto? adjunto,
    EnvioArchivo? envio,
  }) {
    return Mensaje(
      id: idLocal,
      usuarioId: usuarioId,
      autorNombre: autorNombre,
      autorCargo: '',
      esMio: true,
      leido: false,
      fijado: false,
      reenviado: false,
      tipo: tipo,
      contenido: contenido,
      respondeA: respondeA,
      respondeInfo: respondeInfo,
      editado: false,
      fecha: DateTime.now(),
      adjunto: adjunto,
      accion: null,
      reacciones: const [],
      clienteUuid: clienteUuid,
      estado: EstadoEnvio.enviando,
      envio: envio,
    );
  }

  final int id;
  final int usuarioId;
  final String autorNombre;
  final String autorCargo;
  final bool esMio;

  /// Mío y ya leído por otro (✓✓).
  bool leido;
  bool fijado;
  final bool reenviado;

  /// texto, imagen, video, documento, contacto, ubicacion, sistema o accion (ficha).
  final String tipo;
  final String contenido;
  final int? respondeA;
  final RespuestaInfo? respondeInfo;
  final bool editado;
  final DateTime fecha;
  final Adjunto? adjunto;
  final FichaAccion? accion;

  /// Se cambia al reaccionar, antes de que confirme el servidor.
  List<Reaccion> reacciones;

  final String? clienteUuid;
  EstadoEnvio estado;
  String? error;

  /// Estado de Auditoría previa del mensaje/ficha (si fue enviado a revisión de Presidencia).
  AuditoriaPreviaMensaje? auditoriaPrevia;

  bool get enAuditoriaPrevia => auditoriaPrevia?.enAuditoria ?? false;

  /// Una nota de voz: si es de otro, que no la he escuchado; si es mía, que nadie la ha escuchado todavía (el punto
  /// azul, como la web).
  bool sinEscuchar;

  /// Lo que se está subiendo (foto, video, documento, nota de voz): se guarda para reintentar sin volver a elegirlo.
  /// Cambia a la copia de la cola si sale sin señal (29 oct 2026).
  EnvioArchivo? envio;

  /// Cuánto lleva subido, de 0 a 1 (null si no se está subiendo).
  double? progreso;

  /// Editar un mensaje propio, como WhatsApp (27 oct 2026, `App\Chat\EditarMensaje`): cuándo se editó, si el
  /// servidor deja editarlo y hasta cuándo (ms desde 1970; null = nadie lo ha visto todavía, sin límite).
  final String editadoEn;
  final bool editable;
  final int? editableHasta;

  /// «Editar» en el menú: un texto o foto mío, no reenviado ni borrado, y dentro de los 10 minutos desde que otro lo vio.
  bool sePuedeEditar([DateTime? ahora]) {
    if (!esMio || !editable || esProvisional || (tipo != 'texto' && tipo != 'imagen') || reenviado || esEliminado) return false;
    final hasta = editableHasta;
    return hasta == null || (ahora ?? DateTime.now()).millisecondsSinceEpoch < hasta;
  }

  /// El mismo mensaje con lo que trae una edición (`ajax/editar_mensaje` o los `editados` del sondeo).
  /// Si viene `accion`, reemplaza también la ficha en sitio sin marcar `(editado)` cuando `editado: false`.
  Mensaje conEdicion(Map<String, dynamic> e) {
    final acc = e['accion'];
    return Mensaje(
      id: id,
      usuarioId: usuarioId,
      autorNombre: autorNombre,
      autorCargo: autorCargo,
      esMio: esMio,
      leido: leido,
      fijado: fijado,
      reenviado: reenviado,
      tipo: tipo,
      contenido: e.containsKey('contenido') ? aTexto(e['contenido']) : contenido,
      respondeA: respondeA,
      respondeInfo: respondeInfo,
      editado: e.containsKey('editado') ? aBool(e['editado']) : true,
      fecha: fecha,
      adjunto: adjunto,
      accion: acc is Map ? FichaAccion.fromJson(aMapa(acc)) : accion,
      reacciones: reacciones,
      clienteUuid: clienteUuid,
      estado: estado,
      error: error,
      sinEscuchar: sinEscuchar,
      editadoEn: e.containsKey('editado_en') ? aTexto(e['editado_en']) : editadoEn,
      editable: e.containsKey('editable') ? aBool(e['editable']) : editable,
      editableHasta: e.containsKey('editable') ? (e['editable_hasta'] == null ? null : aInt(e['editable_hasta'])) : editableHasta,
    );
  }

  bool get esProvisional => id < 0;

  /// Una nota de voz (`tipo: 'audio'`, 17 oct 2026).
  bool get esAudio => tipo == 'audio' || (adjunto?.mime.startsWith('audio/') ?? false);

  /// Para guardarlo en el teléfono: las mismas claves que manda el servidor.
  Map<String, dynamic> toJson() => {
        'id': id,
        'usuario_id': usuarioId,
        'autor_nombre': autorNombre,
        'autor_cargo': autorCargo,
        'es_mio': esMio,
        'leido': leido,
        'fijado': fijado,
        'reenviado': reenviado,
        'tipo': tipo,
        'contenido': contenido,
        'responde_a': respondeA,
        'responde_info': respondeInfo?.toJson(),
        'editado': editado,
        'fecha': fecha.toIso8601String(),
        'adjunto': adjunto?.toJson(),
        'accion': accion?.toJson(),
        'reacciones': reacciones.map((r) => r.toJson()).toList(),
        'sin_escuchar': sinEscuchar,
        'editado_en': editadoEn,
        'editable': editable,
        'editable_hasta': editableHasta,
        if (auditoriaPrevia != null) 'auditoria_previa': auditoriaPrevia!.toJson(),
      };
  bool get esSistema => tipo == 'sistema' || (usuarioId == 0 && tipo != 'accion');
  bool get esEliminado => tipo == 'eliminado';

  /// Lo que se copia, se cita al responder o se enseña en un fijado.
  String get resumen => switch (tipo) {
        'imagen' => contenido.trim().isNotEmpty ? '📷 ${contenido.trim()}' : '📷 Foto',
        // Grabada en el chat (su nombre, o la duración que mide el grabador); un audio adjuntado va con su nombre.
        'audio' => (adjunto?.esNotaDeVoz ?? true) || adjunto?.duracionMs != null || (adjunto?.nombre ?? '').isEmpty
            ? '🎤 Nota de voz${adjunto?.duracionMs != null ? ' (${adjunto!.duracionLegible})' : ''}'
            : '🎵 ${adjunto!.nombre}',
        'video' => '🎬 Video',
        'documento' => '📄 ${adjunto?.nombre ?? 'Documento'}',
        'contacto' => '👤 $nombreContacto',
        'accion' => '📋 ${accion?.titulo ?? 'Ficha'}',
        // La ubicación (14 nov 2026), también la que llegó como texto de respaldo a un servidor de antes.
        'ubicacion' => resumenDeUbicacion(vivo: esUbicacionEnVivo(contenido)),
        'texto' when DatosUbicacion.deTexto(contenido) != null => resumenDeUbicacion(vivo: false),
        _ => contenido,
      };

  /// El mismo mensaje con otra cita o con su archivo de este teléfono: la respuesta de `ajax/upload` no trae la cita,
  /// y lo recién mandado se sigue enseñando con el archivo local.
  Mensaje copiaCon({RespuestaInfo? respondeInfo, int? respondeA, Adjunto? adjunto}) => Mensaje(
        id: id,
        usuarioId: usuarioId,
        autorNombre: autorNombre,
        autorCargo: autorCargo,
        esMio: esMio,
        leido: leido,
        fijado: fijado,
        reenviado: reenviado,
        tipo: tipo,
        contenido: contenido,
        respondeA: respondeA ?? this.respondeA,
        respondeInfo: respondeInfo ?? this.respondeInfo,
        editado: editado,
        fecha: fecha,
        adjunto: adjunto ?? this.adjunto,
        accion: accion,
        reacciones: reacciones,
        clienteUuid: clienteUuid,
        estado: estado,
        error: error,
        sinEscuchar: sinEscuchar,
        editadoEn: editadoEn,
        editable: editable,
        editableHasta: editableHasta,
        auditoriaPrevia: auditoriaPrevia,
      );

  /// El mismo mensaje, ya borrado: en la pantalla queda el aviso.
  Mensaje comoEliminado() => Mensaje(
        id: id,
        usuarioId: usuarioId,
        autorNombre: autorNombre,
        autorCargo: autorCargo,
        esMio: esMio,
        leido: leido,
        fijado: false,
        reenviado: false,
        tipo: 'eliminado',
        contenido: '',
        respondeA: null,
        respondeInfo: null,
        editado: false,
        fecha: fecha,
        adjunto: null,
        accion: null,
        reacciones: const [],
      );

  /// El nombre de un contacto compartido (`contenido` es un JSON).
  String get nombreContacto {
    try {
      final d = jsonDecode(contenido);
      if (d is Map) {
        return aTexto(d['nombre'] ?? d['nombre_display'] ?? d['name']).trim();
      }
    } catch (_) {}
    return contenido;
  }
}

/// Un archivo elegido para mandar al chat (`ajax/upload`): una foto, un video, un documento, un audio o una nota de
/// voz grabada. Se queda en el mensaje provisional para poder reintentar sin volver a elegirlo.
class EnvioArchivo {
  EnvioArchivo({
    required this.ruta,
    required this.nombre,
    required this.mime,
    this.pie = '',
    this.notaDeVoz = false,
    this.duracionMs,
    this.onda,
    this.ancho,
    this.alto,
    this.comoDocumento = false,
    this.comoAudio = false,
  });

  final String ruta;
  final String nombre;
  final String mime;

  /// El comentario que va con la foto o el video (el `contenido` del mensaje).
  final String pie;

  /// El archivo TAL CUAL, como documento, aunque sea una foto o un video (14 nov 2026, 📎 → «Archivo»: «Envía imágenes
  /// sin compresión» y «Archivos recientes», como Telegram). Va a `ajax/upload` como `como_documento=1`; un servidor que
  /// no lo conoce lo guarda como siempre (la foto, achicada).
  final bool comoDocumento;

  /// Elegido en 📎 → «Música» (14 nov 2026): va como `como_audio=1` para que el servidor lo guarde como audio aunque
  /// `finfo` diga `video/mp4` (los .m4a que graban las apps de Android y los que bajan de YouTube) y acepte FLAC, AMR y
  /// 3GP de audio. Sin él, esos .m4a llegaban como una burbuja de video negra.
  final bool comoAudio;

  /// Grabada con el micrófono del chat: el servidor la toma como audio aunque `finfo` diga video (`nota_voz=1`).
  final bool notaDeVoz;
  final int? duracionMs;

  /// 48 barras de 0 a 31 en base 32 (`App\Chat\NotaDeVoz`).
  final String? onda;
  final int? ancho;
  final int? alto;

  /// El tipo de mensaje que va a ser, el mismo que decide `ajax_upload.php`.
  String get tipo {
    if (notaDeVoz) return 'audio';
    if (comoDocumento) return 'documento';
    if (comoAudio) return 'audio';
    if (mime.startsWith('audio/')) return 'audio';
    if (mime.startsWith('image/')) return 'imagen';
    if (mime.startsWith('video/')) return 'video';
    return 'documento';
  }

  String get extension {
    final i = nombre.lastIndexOf('.');
    return i >= 0 && i < nombre.length - 1 ? nombre.substring(i + 1).toLowerCase() : '';
  }

  /// El mismo envío con el archivo en otra ruta (su copia en la cola, 29 oct 2026).
  EnvioArchivo enRuta(String otra) => EnvioArchivo(
        ruta: otra,
        nombre: nombre,
        mime: mime,
        pie: pie,
        notaDeVoz: notaDeVoz,
        duracionMs: duracionMs,
        onda: onda,
        ancho: ancho,
        alto: alto,
        comoDocumento: comoDocumento,
        comoAudio: comoAudio,
      );

  /// Para guardarlo en la cola del teléfono, con lo escrito sin red.
  Map<String, dynamic> toJson() => {
        'ruta': ruta,
        'nombre': nombre,
        'mime': mime,
        'pie': pie,
        'nota_voz': notaDeVoz,
        'duracion_ms': duracionMs,
        'onda': onda,
        'ancho': ancho,
        'alto': alto,
        if (comoDocumento) 'como_documento': true,
        if (comoAudio) 'como_audio': true,
      };

  factory EnvioArchivo.fromJson(Map<String, dynamic> j) => EnvioArchivo(
        ruta: aTexto(j['ruta']),
        nombre: aTexto(j['nombre']),
        mime: aTexto(j['mime']),
        pie: aTexto(j['pie']),
        notaDeVoz: aBool(j['nota_voz']),
        duracionMs: j['duracion_ms'] == null ? null : aInt(j['duracion_ms']),
        onda: j['onda'] == null ? null : aTexto(j['onda']),
        ancho: j['ancho'] == null ? null : aInt(j['ancho']),
        alto: j['alto'] == null ? null : aInt(j['alto']),
        comoDocumento: aBool(j['como_documento']),
        comoAudio: aBool(j['como_audio']),
      );
}

/// El tipo de un archivo por su extensión: para la vista previa mientras sube (el que vale lo decide el servidor
/// mirando el contenido).
String mimeDeNombre(String nombre) {
  final i = nombre.lastIndexOf('.');
  final ext = i >= 0 ? nombre.substring(i + 1).toLowerCase() : '';
  return const {
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'webp': 'image/webp',
        'gif': 'image/gif',
        'heic': 'image/heic',
        'heif': 'image/heif',
        'mp4': 'video/mp4',
        'mov': 'video/quicktime',
        'webm': 'video/webm',
        '3gp': 'video/3gpp',
        'mkv': 'video/x-matroska',
        'm4a': 'audio/mp4',
        'aac': 'audio/aac',
        'mp3': 'audio/mpeg',
        'ogg': 'audio/ogg',
        'opus': 'audio/opus',
        'wav': 'audio/wav',
        'flac': 'audio/flac',
        'amr': 'audio/amr',
        'pdf': 'application/pdf',
        'doc': 'application/msword',
        'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xls': 'application/vnd.ms-excel',
        'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'ppt': 'application/vnd.ms-powerpoint',
        'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'zip': 'application/zip',
        'rar': 'application/x-rar-compressed',
        'txt': 'text/plain',
        'csv': 'text/csv',
      }[ext] ??
      'application/octet-stream';
}

/// Un miembro de un grupo, para la lista del «@» (`ajax/menciones?accion=miembros`). El nombre es el que el
/// servidor reconoce al leer la mención (`App\Chat\Menciones::nombre`): se escribe tal cual.
class Miembro {
  Miembro({required this.id, required this.nombre, required this.cargo, required this.yo});

  factory Miembro.fromJson(Map<String, dynamic> j) =>
      Miembro(id: aInt(j['id']), nombre: aTexto(j['nombre']).trim(), cargo: aTexto(j['cargo']), yo: aBool(j['yo']));

  final int id;
  final String nombre;
  final String cargo;
  final bool yo;
}

/// Un mensaje fijado de la conversación (`mensajes_fijados`).
class MensajeFijado {
  MensajeFijado({required this.id, required this.texto, required this.autor});

  factory MensajeFijado.fromJson(Map<String, dynamic> j) {
    final tipo = aTexto(j['tipo']);
    final contenido = aTexto(j['contenido']);
    final adjunto = aTexto(j['adjunto_nombre']);
    return MensajeFijado(
      id: aInt(j['id']),
      texto: tipo == 'imagen'
          ? '📷 Foto'
          : tipo == 'ubicacion'
              ? resumenDeUbicacion(vivo: esUbicacionEnVivo(contenido))
              : (adjunto.isNotEmpty && contenido.trim().isEmpty ? '📄 $adjunto' : (vistaDeUbicacionEnTexto(contenido) ?? contenido)),
      autor: aTexto(j['autor_nombre']).trim(),
    );
  }

  final int id;
  final String texto;
  final String autor;
}
