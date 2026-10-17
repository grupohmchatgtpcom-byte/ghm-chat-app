import 'dart:convert';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/visor_foto.dart';
import 'avatar.dart';
import 'fechas.dart';
import 'tema.dart';
import 'texto_con_formato.dart';

/// Un mensaje de la conversación, según su tipo. Lo que la web hace en
/// `renderizarMensaje()`: texto, foto, video, documento, contacto, aviso del
/// sistema y ficha.
class Burbuja extends StatelessWidget {
  const Burbuja({
    super.key,
    required this.mensaje,
    required this.api,
    required this.esGrupo,
    this.alReintentar,
    this.alMantener,
    this.alTocarReaccion,
  });

  final Mensaje mensaje;
  final Api api;
  final bool esGrupo;
  final void Function(Mensaje)? alReintentar;

  /// Pulsación larga: el menú del mensaje.
  final void Function(Mensaje)? alMantener;

  /// Tocar una reacción la pone o la quita (la mía).
  final void Function(Mensaje, String emoji)? alTocarReaccion;

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    if (m.esSistema) {
      return _AvisoSistema(texto: m.contenido);
    }
    if (m.esEliminado) {
      return Align(
        alignment: m.esMio ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(14)),
          child: const Text('🚫 Este mensaje fue eliminado',
              style: TextStyle(fontStyle: FontStyle.italic, color: Colors.black45, fontSize: 14)),
        ),
      );
    }
    final ancho = MediaQuery.of(context).size.width;
    final burbuja = Container(
      constraints: BoxConstraints(maxWidth: ancho * (m.tipo == 'accion' ? 0.86 : 0.78)),
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
      decoration: BoxDecoration(
        color: m.esMio ? burbujaMia : burbujaOtro,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
          bottomLeft: Radius.circular(m.esMio ? 14 : 4),
          bottomRight: Radius.circular(m.esMio ? 4 : 14),
        ),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (esGrupo && !m.esMio)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(m.autorNombre,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: colorDeAvatar(m.usuarioId, m.autorNombre))),
            ),
          if (m.reenviado)
            const Padding(
              padding: EdgeInsets.only(bottom: 3),
              child: Text('↗️ Reenviado', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: Colors.black54)),
            ),
          if (m.respondeInfo != null) _Cita(info: m.respondeInfo!),
          _Contenido(mensaje: m, api: api),
          _Pie(mensaje: m),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: m.esMio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: (m.estado == EstadoEnvio.fallido || m.estado == EstadoEnvio.enCola) && alReintentar != null ? () => alReintentar!(m) : null,
          onLongPress: alMantener == null ? null : () => alMantener!(m),
          child: burbuja,
        ),
        if (m.reacciones.isNotEmpty)
          _Reacciones(reacciones: m.reacciones, alTocar: alTocarReaccion == null ? null : (e) => alTocarReaccion!(m, e)),
        if (m.estado == EstadoEnvio.enCola)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Text('🕒 Sin conexión · se enviará solo', style: TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
          ),
        if (m.estado == EstadoEnvio.fallido)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Text('⚠️ ${m.error ?? 'No se envió'} · toca para reintentar',
                style: const TextStyle(fontSize: 11.5, color: Color(0xFFB91C1C))),
          ),
      ],
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({required this.mensaje, required this.api});

  final Mensaje mensaje;
  final Api api;

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    const base = TextStyle(fontSize: 15, color: Color(0xFF0F172A), height: 1.3);
    final adj = m.adjunto;
    switch (m.tipo) {
      case 'imagen':
        if (adj == null) break;
        return _Foto(adjunto: adj, api: api, pie: m.contenido);
      case 'video':
      case 'documento':
        if (adj == null) break;
        return _Archivo(adjunto: adj, pie: m.contenido);
      case 'contacto':
        return _Contacto(contenido: m.contenido);
      case 'accion':
        return _Ficha(mensaje: m);
    }
    return Text.rich(textoConFormato(m.contenido, base));
  }
}

class _Foto extends StatelessWidget {
  const _Foto({required this.adjunto, required this.api, required this.pie});

  final Adjunto adjunto;
  final Api api;
  final String pie;

  @override
  Widget build(BuildContext context) {
    final url = api.urlArchivo(adjunto.id);
    final proporcion = (adjunto.ancho != null && adjunto.alto != null && adjunto.alto! > 0)
        ? (adjunto.ancho! / adjunto.alto!).clamp(0.5, 2.0)
        : 4 / 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => VisorFoto(url: url, cabeceras: api.cabeceras, titulo: adjunto.nombre),
          )),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 240,
              child: AspectRatio(
                aspectRatio: proporcion.toDouble(),
                child: Image.network(
                  url,
                  headers: api.cabeceras,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progreso) =>
                      progreso == null ? child : Container(color: const Color(0xFFE2E8F0)),
                  errorBuilder: (context, error, stack) => Container(
                    color: const Color(0xFFE2E8F0),
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image_outlined, color: Colors.black38),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(textoConFormato(pie, const TextStyle(fontSize: 15, color: Color(0xFF0F172A)))),
          ),
      ],
    );
  }
}

class _Archivo extends StatelessWidget {
  const _Archivo({required this.adjunto, required this.pie});

  final Adjunto adjunto;
  final String pie;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Abrir archivos desde la app llega en la próxima versión. Por ahora, desde el chat web.')),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(adjunto.esVideo ? Icons.movie_outlined : Icons.description_outlined, color: azulGhm, size: 34),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(adjunto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                Text([adjunto.ext.toUpperCase(), adjunto.tamanioLegible].where((s) => s.isNotEmpty).join(' · '),
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Contacto extends StatelessWidget {
  const _Contacto({required this.contenido});

  final String contenido;

  @override
  Widget build(BuildContext context) {
    var nombre = contenido;
    var cargo = '';
    var id = 0;
    try {
      final d = jsonDecode(contenido);
      if (d is Map) {
        nombre = aTexto(d['nombre']).isNotEmpty ? aTexto(d['nombre']) : 'Colaborador';
        cargo = aTexto(d['cargo']).isNotEmpty ? aTexto(d['cargo']) : aTexto(d['rol']);
        id = aInt(d['contacto_id'] ?? d['usuario_id']);
      }
    } catch (_) {}
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Avatar(id: id, titulo: nombre, radio: 20),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              if (cargo.isNotEmpty) Text(cargo, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Las fichas (pedido, solicitud de pago, observación…). En la fase 5 cada
/// tipo tendrá su tarjeta con sus botones; mientras, el texto que manda el
/// servidor.
class _Ficha extends StatelessWidget {
  const _Ficha({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final f = mensaje.accion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(color: azulGhm.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
          child: Text('📋 ${f?.titulo ?? 'Ficha'}${(f?.entidadId ?? 0) > 0 ? ' #${f!.entidadId}' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: azulGhm)),
        ),
        Text.rich(
          textoConFormato(mensaje.contenido.trim(), const TextStyle(fontSize: 14, color: Color(0xFF0F172A), height: 1.3)),
          maxLines: 14,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _Cita extends StatelessWidget {
  const _Cita({required this.info});

  final RespuestaInfo info;

  @override
  Widget build(BuildContext context) {
    final texto = info.tipo == 'imagen' ? '📷 Foto' : (info.tipo == 'documento' ? '📄 Documento' : sinFormato(info.contenido));
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(6),
        border: const Border(left: BorderSide(color: azulGhm, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(info.autor.isEmpty ? 'Mensaje' : info.autor,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: azulGhm)),
          Text(texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: Colors.black87)),
        ],
      ),
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    Widget? marca;
    if (m.esMio) {
      marca = switch (m.estado) {
        EstadoEnvio.enviando => const Icon(Icons.schedule, size: 14, color: Colors.black45),
        EstadoEnvio.enCola => const Icon(Icons.schedule, size: 14, color: Color(0xFFB45309)),
        EstadoEnvio.fallido => const Icon(Icons.error_outline, size: 14, color: Color(0xFFB91C1C)),
        EstadoEnvio.enviado => Icon(m.leido ? Icons.done_all : Icons.done, size: 15, color: m.leido ? azulNoLeidos : Colors.black45),
      };
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.editado) const Text('editado · ', style: TextStyle(fontSize: 11, color: Colors.black45)),
          Text(horaCorta(m.fecha), style: const TextStyle(fontSize: 11, color: Colors.black45)),
          if (marca != null) ...[const SizedBox(width: 3), marca],
        ],
      ),
    );
  }
}

class _Reacciones extends StatelessWidget {
  const _Reacciones({required this.reacciones, this.alTocar});

  final List<Reaccion> reacciones;
  final void Function(String emoji)? alTocar;

  @override
  Widget build(BuildContext context) {
    final cuentas = <String, int>{};
    final mias = <String>{};
    for (final r in reacciones) {
      cuentas[r.emoji] = (cuentas[r.emoji] ?? 0) + 1;
      if (r.esMio) mias.add(r.emoji);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Wrap(
        spacing: 4,
        children: [
          for (final e in cuentas.entries)
            GestureDetector(
              onTap: alTocar == null ? null : () => alTocar!(e.key),
              child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: mias.contains(e.key) ? azulNoLeidos.withValues(alpha: 0.12) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: mias.contains(e.key) ? azulNoLeidos : const Color(0xFFE2E8F0)),
              ),
              child: Text(e.value > 1 ? '${e.key} ${e.value}' : e.key, style: const TextStyle(fontSize: 13)),
              ),
            ),
        ],
      ),
    );
  }
}

class _AvisoSistema extends StatelessWidget {
  const _AvisoSistema({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(10)),
        child: Text(sinFormato(texto), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569))),
      ),
    );
  }
}
