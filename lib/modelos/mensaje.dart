import 'dart:convert';

import 'util.dart';

/// Cómo va un mensaje mío que todavía no confirma el servidor.
/// `enCola`: sin red; está guardado en el teléfono y sale solo al volver la
/// señal (`ColaEnvio`).
enum EstadoEnvio { enviado, enviando, fallido, enCola }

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

  bool get esImagen => mime.startsWith('image/');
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

  /// El nombre del tipo de ficha, para la cabecera de la tarjeta.
  String get titulo => const {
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
        'cierre_caja': 'Cierre de caja',
        'visita': 'Visita',
        'ruta': 'Ruta',
        'catalogo': 'Catálogo',
        'cobro': 'Cobro',
        'cotizacion': 'Cotización',
      }[entidadTipo] ??
      'Ficha';

  /// De quién o de qué es, en una línea, mientras la ficha no tenga su tarjeta (fase 5). Sale del snapshot: el
  /// `contenido` de las fichas nuevas (cobro, cotización, aviso de asistencia) es su JSON y no se enseña tal cual.
  String get lineaPrincipal {
    for (final k in const ['linea', 'cliente', 'colaborador', 'descripcion', 'titulo']) {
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
    final total = snapshot['total_usd'] ?? snapshot['total'];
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
  });

  factory Mensaje.fromJson(Map<String, dynamic> j) {
    final adj = j['adjunto'];
    final acc = j['accion'];
    final resp = j['responde_info'];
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
      tipo: 'texto',
      contenido: contenido,
      respondeA: respondeA,
      respondeInfo: respondeInfo,
      editado: false,
      fecha: DateTime.now(),
      adjunto: null,
      accion: null,
      reacciones: const [],
      clienteUuid: clienteUuid,
      estado: EstadoEnvio.enviando,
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

  /// texto, imagen, video, documento, contacto, sistema o accion (ficha).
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

  /// Una nota de voz de otro que todavía no he escuchado (el punto azul).
  bool sinEscuchar;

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
      };
  bool get esSistema => tipo == 'sistema' || (usuarioId == 0 && tipo != 'accion');
  bool get esEliminado => tipo == 'eliminado';

  /// Lo que se copia, se cita al responder o se enseña en un fijado.
  String get resumen => switch (tipo) {
        'imagen' => contenido.trim().isNotEmpty ? '📷 ${contenido.trim()}' : '📷 Foto',
        'audio' => '🎤 Nota de voz${adjunto?.duracionMs != null ? ' (${adjunto!.duracionLegible})' : ''}',
        'video' => '🎬 Video',
        'documento' => '📄 ${adjunto?.nombre ?? 'Documento'}',
        'contacto' => '👤 $nombreContacto',
        'accion' => '📋 ${accion?.titulo ?? 'Ficha'}',
        _ => contenido,
      };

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

/// Un mensaje fijado de la conversación (`mensajes_fijados`).
class MensajeFijado {
  MensajeFijado({required this.id, required this.texto, required this.autor});

  factory MensajeFijado.fromJson(Map<String, dynamic> j) {
    final tipo = aTexto(j['tipo']);
    final contenido = aTexto(j['contenido']);
    final adjunto = aTexto(j['adjunto_nombre']);
    return MensajeFijado(
      id: aInt(j['id']),
      texto: tipo == 'imagen' ? '📷 Foto' : (adjunto.isNotEmpty && contenido.trim().isEmpty ? '📄 $adjunto' : contenido),
      autor: aTexto(j['autor_nombre']).trim(),
    );
  }

  final int id;
  final String texto;
  final String autor;
}
