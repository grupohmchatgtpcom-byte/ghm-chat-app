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

/// Un mensaje de la conversación, según su tipo, con el aspecto de la PWA (22 oct 2026): la burbuja ajena blanca con
/// borde gris y la mía azul claro, esquinas de 11 con la punta de 2 hacia quien habla, el nombre de quien escribe
/// ENCIMA de la burbuja (en cada mensaje ajeno, también en un privado, con su color de Telegram) y la hora
/// «04:11 p. m.» con las palomitas abajo a la derecha. Es lo que la web hace en `crearElementoBurbuja()`.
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

  /// Ya no decide si sale el nombre: la web lo pone en todo mensaje ajeno.
  final bool esGrupo;
  final void Function(Mensaje)? alReintentar;

  /// Pulsación larga: el menú del mensaje, anclado a la burbuja (su rectángulo en la pantalla).
  final void Function(Mensaje, Rect)? alMantener;

  /// Tocar una reacción la pone o la quita (la mía).
  final void Function(Mensaje, String emoji)? alTocarReaccion;

  static const _radio = Radius.circular(11);
  static const _punta = Radius.circular(2);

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
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: const BorderRadius.all(_radio),
            border: Border.all(color: borde),
          ),
          child: const Text('🚫 Este mensaje fue eliminado', style: TextStyle(fontStyle: FontStyle.italic, color: gris, fontSize: 13.5)),
        ),
      );
    }
    final ancho = MediaQuery.of(context).size.width;
    final ficha = m.tipo == 'accion';
    // Una ficha sin autor la publica el sistema: la web la firma «🤖 Sistema ERP».
    final delSistema = ficha && m.usuarioId == 0;
    final nombre = m.esMio ? '' : (delSistema ? '🤖 Sistema ERP' : m.autorNombre);
    final burbuja = Container(
      constraints: BoxConstraints(maxWidth: ancho * (ficha ? 0.86 : 0.78)),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(
        color: m.esMio ? burbujaMia : burbujaOtro,
        border: Border.all(color: m.esMio ? bordeBurbujaMia : borde),
        borderRadius: BorderRadius.only(
          topLeft: _radio,
          topRight: _radio,
          bottomLeft: m.esMio ? _radio : _punta,
          bottomRight: m.esMio ? _punta : _radio,
        ),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.reenviado)
            const Padding(
              padding: EdgeInsets.only(bottom: 3),
              child: Text('↪️ Reenviado', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: gris)),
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
        if (nombre.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 6, 12, 2),
            child: Text(
              nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: delSistema ? FontWeight.w800 : FontWeight.w600,
                color: delSistema ? const Color(0xFF38BDF8) : colorDeNombre(m.usuarioId, m.autorNombre),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Builder(
            builder: (ctx) => GestureDetector(
              onTap: (m.estado == EstadoEnvio.fallido || m.estado == EstadoEnvio.enCola) && alReintentar != null ? () => alReintentar!(m) : null,
              onLongPress: alMantener == null
                  ? null
                  : () {
                      final caja = ctx.findRenderObject();
                      final rect = caja is RenderBox && caja.hasSize ? caja.localToGlobal(Offset.zero) & caja.size : Rect.zero;
                      alMantener!(m, rect);
                    },
              child: burbuja,
            ),
          ),
        ),
        if (m.reacciones.isNotEmpty)
          _Reacciones(reacciones: m.reacciones, alTocar: alTocarReaccion == null ? null : (e) => alTocarReaccion!(m, e)),
        if (m.estado == EstadoEnvio.enCola)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Text('🕒 Sin conexión · se enviará solo', style: TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
          ),
        if (m.estado == EstadoEnvio.fallido)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Text('⚠️ ${m.error ?? 'No se envió'} · toca para reintentar', style: const TextStyle(fontSize: 11.5, color: Color(0xFFB91C1C))),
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
    final base = TextStyle(fontSize: 14, color: m.esMio ? tinta : tinta2, height: 1.35);
    final adj = m.adjunto;
    if (m.esAudio) {
      return _NotaDeVoz(mensaje: m);
    }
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
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 240,
              child: AspectRatio(
                aspectRatio: proporcion.toDouble(),
                child: Image.network(
                  url,
                  headers: api.cabeceras,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progreso) => progreso == null ? child : Container(color: const Color(0xFFE2E8F0)),
                  errorBuilder: (context, error, stack) => Container(
                    color: const Color(0xFFE2E8F0),
                    alignment: Alignment.center,
                    child: const Icon(Icons.broken_image_outlined, color: gris2),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(textoConFormato(pie, const TextStyle(fontSize: 14, color: tinta2, height: 1.35))),
          ),
      ],
    );
  }
}

/// Una nota de voz: el botón de reproducir, su onda y cuánto dura, con el punto azul si no la he escuchado.
/// Reproducirla llega en la fase 3 (`docs/CAMBIOS_WEB.md`); hasta entonces se ve como en la web y lo dice al tocarla.
class _NotaDeVoz extends StatelessWidget {
  const _NotaDeVoz({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final adj = mensaje.adjunto;
    final barras = adj?.barras ?? const <double>[];
    final colorBarra = mensaje.esMio ? const Color(0xFF60A5FA) : gris2;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escuchar las notas de voz llega en la próxima versión de la app. Por ahora, desde el chat web.')),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(color: azulPrimario, shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 150,
              height: 28,
              child: barras.isEmpty
                  ? Center(child: Container(height: 3, decoration: BoxDecoration(color: colorBarra, borderRadius: BorderRadius.circular(2))))
                  : Row(
                      children: [
                        for (final b in barras)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 0.6),
                              height: 4 + 22 * b,
                              decoration: BoxDecoration(color: colorBarra, borderRadius: BorderRadius.circular(2)),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(adj?.duracionLegible ?? '0:00', style: const TextStyle(fontSize: 12, color: gris, fontFeatures: [FontFeature.tabularFigures()])),
                if (mensaje.sinEscuchar && !mensaje.esMio)
                  Container(
                    margin: const EdgeInsets.only(top: 3),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: azulPrimario, shape: BoxShape.circle),
                  ),
              ],
            ),
          ],
        ),
      ),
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
      borderRadius: BorderRadius.circular(8),
      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Abrir archivos desde la app llega en la próxima versión. Por ahora, desde el chat web.')),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: azulPrimario.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
            child: Icon(adjunto.esVideo ? Icons.movie_outlined : Icons.description_outlined, color: azulPrimario, size: 24),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(adjunto.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: tinta)),
                Text([adjunto.ext.toUpperCase(), adjunto.tamanioLegible].where((s) => s.isNotEmpty).join(' · '),
                    style: const TextStyle(fontSize: 12, color: gris)),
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
              Text(nombre, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: tinta)),
              if (cargo.isNotEmpty) Text(cargo, style: const TextStyle(fontSize: 12, color: gris)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Las fichas (pedido, cobro, cotización, aviso de asistencia, observación…). En la fase 5 cada tipo tendrá su
/// tarjeta con sus botones; mientras, su cabecera y lo que dice: el texto del servidor o, si su `contenido` es el
/// JSON del snapshot (las fichas nuevas), un resumen de una o dos líneas.
class _Ficha extends StatelessWidget {
  const _Ficha({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final f = mensaje.accion;
    final crudo = mensaje.contenido.trim();
    final esJson = crudo.startsWith('{') || crudo.startsWith('[');
    final principal = f?.lineaPrincipal ?? '';
    final detalle = f?.lineaDetalle ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(color: azulPrimario.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
          child: Text('📋 ${f?.titulo ?? 'Ficha'}${(f?.entidadId ?? 0) > 0 ? ' #${f!.entidadId}' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: azulGhm)),
        ),
        if (!esJson && crudo.isNotEmpty)
          Text.rich(
            textoConFormato(crudo, const TextStyle(fontSize: 14, color: tinta2, height: 1.35)),
            maxLines: 14,
            overflow: TextOverflow.ellipsis,
          )
        else ...[
          if (principal.isNotEmpty)
            Text(principal, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: tinta2, height: 1.3)),
          if (detalle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(detalle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: gris)),
            ),
          if (principal.isEmpty && detalle.isEmpty)
            const Text('Ábrela en el chat web para ver el detalle.', style: TextStyle(fontSize: 12.5, color: gris)),
        ],
      ],
    );
  }
}

class _Cita extends StatelessWidget {
  const _Cita({required this.info});

  final RespuestaInfo info;

  @override
  Widget build(BuildContext context) {
    final texto = switch (info.tipo) {
      'imagen' => '📷 Foto',
      'documento' => '📄 Documento',
      'audio' => '🎤 Nota de voz',
      _ => sinFormato(info.contenido),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      decoration: BoxDecoration(
        color: const Color(0x0D0F172A),
        borderRadius: BorderRadius.circular(6),
        border: const Border(left: BorderSide(color: azulPrimario, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(info.autor.isEmpty ? 'Mensaje' : info.autor, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: azulPrimario)),
          Text(texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: tinta2)),
        ],
      ),
    );
  }
}

/// La hora y, en lo mío, cómo va: el reloj mientras sale, ✓ enviado y ✓✓ azul cuando ya lo leyeron.
class _Pie extends StatelessWidget {
  const _Pie({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    Widget? marca;
    if (m.esMio) {
      marca = switch (m.estado) {
        EstadoEnvio.enviando => const Icon(Icons.schedule, size: 12, color: gris2),
        EstadoEnvio.enCola => const Icon(Icons.schedule, size: 12, color: Color(0xFFB45309)),
        EstadoEnvio.fallido => const Icon(Icons.error_outline, size: 13, color: Color(0xFFB91C1C)),
        EstadoEnvio.enviado => Text(m.leido ? '✓✓' : '✓',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: -2, height: 1, color: m.leido ? checkLeido : gris2)),
      };
    }
    return Align(
      alignment: Alignment.centerRight,
      widthFactor: 1,
      child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.editado) const Text('editado · ', style: TextStyle(fontSize: 10, color: gris)),
            Text(horaDeBurbuja(m.fecha), style: const TextStyle(fontSize: 10, color: gris)),
            if (marca != null) ...[const SizedBox(width: 4), marca],
          ],
        ),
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
      padding: const EdgeInsets.fromLTRB(14, 1, 14, 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final e in cuentas.entries)
            GestureDetector(
              onTap: alTocar == null ? null : () => alTocar!(e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: mias.contains(e.key) ? const Color(0xFFEFF6FF) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: mias.contains(e.key) ? azulPrimario : borde),
                  boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
                ),
                child: Text(e.value > 1 ? '${e.key} ${e.value}' : e.key, style: const TextStyle(fontSize: 13)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Los avisos del sistema («Ana creó el grupo»): la misma pastilla gris de la web.
class _AvisoSistema extends StatelessWidget {
  const _AvisoSistema({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borde),
        ),
        child: Text(sinFormato(texto), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
      ),
    );
  }
}
