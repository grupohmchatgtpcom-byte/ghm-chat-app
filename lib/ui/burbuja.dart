import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../estado/reproductor.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/video.dart';
import '../pantallas/visor_foto.dart';
import 'avatar.dart';
import 'abrir_archivo.dart';
import 'emoji_grande.dart';
import 'emojis.dart';
import 'ficha_tarjetas.dart';
import 'fechas.dart';
import 'imagen_chat.dart';
import 'tema.dart';
import 'texto_con_formato.dart';

/// Un mensaje de la conversación, según su tipo, con el aspecto de la PWA (22 oct 2026): la burbuja ajena blanca con
/// borde gris y la mía azul claro, esquinas de 11 con la punta de 2 hacia quien habla, el nombre de quien escribe
/// ENCIMA de la burbuja (en cada mensaje ajeno, también en un privado, con su color de Telegram) y la hora
/// «04:11 p. m.» con las palomitas abajo a la derecha. Es lo que la web hace en `crearElementoBurbuja()`.
///
/// Desde la fase 3: las fotos salen del teléfono si ya están (o se bajan una vez), los videos y documentos se abren,
/// las notas de voz suenan ([reproductor]), los mensajes de solo 1 a 3 emojis salen en grande y sin burbuja, las
/// menciones del grupo se resaltan ([menciones]) y lo que se está subiendo lleva su barra.
class Burbuja extends StatelessWidget {
  const Burbuja({
    super.key,
    required this.mensaje,
    required this.api,
    required this.esGrupo,
    this.archivos,
    this.reproductor,
    this.menciones = const [],
    this.yo = '',
    this.resaltada = false,
    this.alReintentar,
    this.alDescartar,
    this.alMantener,
    this.alTocarReaccion,
    this.alVerReacciones,
    this.alTocarEmoji,
    this.alVerFoto,
    this.fichas,
  });

  final Mensaje mensaje;
  final Api api;

  /// De dónde son las fichas de esta conversación (fase 5): con él, cada ficha sale con su tarjeta y sus botones;
  /// sin él (las pruebas viejas), con su cabecera y un resumen.
  final ContextoFicha? fichas;

  /// Ya no decide si sale el nombre: la web lo pone en todo mensaje ajeno.
  final bool esGrupo;

  /// Los adjuntos bajados al teléfono. Sin él (las pruebas), las fotos se piden a la red y los archivos no se abren.
  final Archivos? archivos;

  /// El reproductor de las notas de voz del chat abierto. Sin él, la nota se ve pero no suena.
  final ReproductorNotas? reproductor;

  /// Los nombres de los miembros del grupo, para resaltar las menciones; vacía en un privado.
  final List<String> menciones;

  /// Mi nombre tal como me mencionan: esa mención (y @todos) va más fuerte.
  final String yo;

  /// El buscador llegó a este mensaje: se ilumina un momento.
  final bool resaltada;

  final void Function(Mensaje)? alReintentar;

  /// Quitar un archivo que no se pudo subir.
  final void Function(Mensaje)? alDescartar;

  /// Pulsación larga: el menú del mensaje, anclado a la burbuja (su rectángulo en la pantalla).
  final void Function(Mensaje, Rect)? alMantener;

  /// Tocar una reacción la pone o la quita (la mía).
  final void Function(Mensaje, String emoji)? alTocarReaccion;

  /// Mantener una reacción: quién la puso.
  final void Function(Mensaje)? alVerReacciones;

  /// Tocaron el emoji grande (para mandar el efecto al otro).
  final void Function(Mensaje)? alTocarEmoji;

  /// Tocaron una foto: el visor con todas las del chat. Sin él, solo esa.
  final void Function(Mensaje)? alVerFoto;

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
    final ancho = MediaQuery.sizeOf(context).width;
    final ficha = m.tipo == 'accion';
    // Una ficha sin autor la publica el sistema: la web la firma «🤖 Sistema ERP».
    final delSistema = ficha && m.usuarioId == 0;
    final nombre = m.esMio ? '' : (delSistema ? '🤖 Sistema ERP' : m.autorNombre);
    final emojis = m.tipo == 'texto' ? contarSoloEmojis(m.contenido) : 0;

    final Widget burbuja;
    if (emojis > 0) {
      // Solo emojis: en grande, sin fondo, con la hora en una pastilla oscura (`.chat-bubble.es-emoji` de la web).
      burbuja = Column(
        crossAxisAlignment: m.esMio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.respondeInfo != null)
            Container(
              constraints: BoxConstraints(maxWidth: ancho * 0.7),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: sombraSuave),
              child: _Cita(info: m.respondeInfo!),
            ),
          EmojiGrande(
            texto: m.contenido.trim(),
            cuantos: emojis,
            mensajeId: m.id,
            animar: !m.esProvisional,
            alTocar: alTocarEmoji == null || m.esProvisional ? null : () => alTocarEmoji!(m),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(color: const Color(0x6B0F172A), borderRadius: BorderRadius.circular(10)),
            child: _Pie(mensaje: m, claro: true),
          ),
        ],
      );
    } else {
      final esFoto = m.tipo == 'imagen' && m.adjunto != null;
      burbuja = AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        constraints: BoxConstraints(maxWidth: ancho * (ficha ? 0.86 : 0.78)),
        padding: esFoto ? const EdgeInsets.all(3) : const EdgeInsets.fromLTRB(10, 8, 10, 6),
        decoration: BoxDecoration(
          color: resaltada ? const Color(0xFFFEF3C7) : (m.esMio ? burbujaMia : burbujaOtro),
          border: Border.all(color: resaltada ? const Color(0xFFF59E0B) : (m.esMio ? bordeBurbujaMia : borde)),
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
              Padding(
                padding: EdgeInsets.fromLTRB(esFoto ? 6 : 0, esFoto ? 4 : 0, 0, 3),
                child: const Text('↪️ Reenviado', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: gris)),
              ),
            if (m.respondeInfo != null)
              Padding(padding: EdgeInsets.all(esFoto ? 4 : 0), child: _Cita(info: m.respondeInfo!)),
            _Contenido(
              mensaje: m,
              api: api,
              archivos: archivos,
              reproductor: reproductor,
              menciones: menciones,
              yo: yo,
              alVerFoto: alVerFoto,
              fichas: fichas,
            ),
            Padding(padding: EdgeInsets.fromLTRB(esFoto ? 6 : 0, 0, esFoto ? 6 : 0, esFoto ? 3 : 0), child: _Pie(mensaje: m)),
          ],
        ),
      );
    }

    final puedeReintentar = (m.estado == EstadoEnvio.fallido || m.estado == EstadoEnvio.enCola) && alReintentar != null;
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
              // Una foto o un archivo fallido se reintenta con su botón; lo demás, tocando la burbuja.
              onTap: puedeReintentar && m.envio == null ? () => alReintentar!(m) : null,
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
          _Reacciones(
            reacciones: m.reacciones,
            alTocar: alTocarReaccion == null ? null : (e) => alTocarReaccion!(m, e),
            alMantener: alVerReacciones == null ? null : () => alVerReacciones!(m),
          ),
        if (m.estado == EstadoEnvio.enCola)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Text('🕒 Sin conexión · se enviará solo', style: TextStyle(fontSize: 11.5, color: Color(0xFFB45309))),
          ),
        if (m.estado == EstadoEnvio.fallido && m.envio == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            child: Text('⚠️ ${m.error ?? 'No se envió'} · toca para reintentar', style: const TextStyle(fontSize: 11.5, color: Color(0xFFB91C1C))),
          ),
        if (m.estado == EstadoEnvio.fallido && m.envio != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 10, 2),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Text('⚠️ ${m.error ?? 'No se envió'}', style: const TextStyle(fontSize: 11.5, color: Color(0xFFB91C1C))),
                if (alReintentar != null)
                  TextButton(
                    onPressed: () => alReintentar!(m),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)),
                    child: const Text('Reintentar'),
                  ),
                if (alDescartar != null)
                  TextButton(
                    onPressed: () => alDescartar!(m),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      foregroundColor: gris,
                    ),
                    child: const Text('Descartar'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Contenido extends StatelessWidget {
  const _Contenido({
    required this.mensaje,
    required this.api,
    required this.archivos,
    required this.reproductor,
    required this.menciones,
    required this.yo,
    required this.alVerFoto,
    required this.fichas,
  });

  final Mensaje mensaje;
  final Api api;
  final Archivos? archivos;
  final ReproductorNotas? reproductor;
  final List<String> menciones;
  final String yo;
  final void Function(Mensaje)? alVerFoto;
  final ContextoFicha? fichas;

  /// La tarjeta de la ficha, con lo de este mensaje: su número, su fecha y su texto.
  Widget _ficha(Mensaje m) {
    final f = m.accion;
    final b = fichas;
    if (f == null || b == null) return _Ficha(mensaje: m);
    return TarjetaFicha(
      ficha: f,
      contexto: ContextoFicha(
        api: b.api,
        mensajeId: m.id,
        conv: b.conv,
        fecha: m.fecha,
        contenido: m.contenido,
        comentarios: b.comentarios,
        alCambiar: b.alCambiar,
        miId: b.miId,
        chats: b.chats,
        gestionaAsistencia: b.gestionaAsistencia,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    final base = TextStyle(fontSize: 14, color: m.esMio ? tinta : tinta2, height: 1.35);
    final adj = m.adjunto;
    if (m.esAudio && adj != null) {
      return _NotaDeVoz(mensaje: m, reproductor: reproductor, pie: m.contenido);
    }
    switch (m.tipo) {
      case 'imagen':
        if (adj == null) break;
        return _Foto(mensaje: m, adjunto: adj, api: api, archivos: archivos, pie: m.contenido, alVer: alVerFoto);
      case 'video':
        if (adj == null) break;
        return _Video(mensaje: m, adjunto: adj, archivos: archivos, pie: m.contenido);
      case 'documento':
        if (adj == null) break;
        return _Archivo(mensaje: m, adjunto: adj, archivos: archivos, pie: m.contenido);
      case 'contacto':
        return _Contacto(contenido: m.contenido);
      case 'accion':
        return _ficha(m);
    }
    return _TextoMensaje(texto: m.contenido, base: base, menciones: menciones, yo: yo);
  }
}

/// El texto de un mensaje, con sus enlaces tocables (se abren en el navegador, como en la web). Es un widget con
/// estado para liberar los reconocedores de toque de cada enlace al repintarlo.
class _TextoMensaje extends StatefulWidget {
  const _TextoMensaje({required this.texto, required this.base, required this.menciones, required this.yo});

  final String texto;
  final TextStyle base;
  final List<String> menciones;
  final String yo;

  @override
  State<_TextoMensaje> createState() => _TextoMensajeState();
}

class _TextoMensajeState extends State<_TextoMensaje> {
  final List<GestureRecognizer> _reconocedores = [];

  void _soltar() {
    for (final r in _reconocedores) {
      r.dispose();
    }
    _reconocedores.clear();
  }

  @override
  void dispose() {
    _soltar();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _soltar();
    return Text.rich(textoConFormato(
      widget.texto,
      widget.base,
      menciones: widget.menciones,
      yo: widget.yo,
      alTocarEnlace: (url) => abrirEnlace(context, url),
      reconocedores: _reconocedores,
    ));
  }
}

/// La barra fina de lo que se está subiendo, con el porcentaje.
class _Subiendo extends StatelessWidget {
  const _Subiendo({required this.mensaje});

  final Mensaje mensaje;

  @override
  Widget build(BuildContext context) {
    final p = mensaje.progreso;
    if (mensaje.estado != EstadoEnvio.enviando || p == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 120,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(value: p > 0 ? p : null, minHeight: 3, backgroundColor: const Color(0x220F172A), color: azulPrimario),
            ),
          ),
          const SizedBox(width: 6),
          Text(p >= 1 ? 'Guardando…' : 'Subiendo ${(p * 100).round()} %', style: const TextStyle(fontSize: 11, color: gris)),
        ],
      ),
    );
  }
}

class _Foto extends StatelessWidget {
  const _Foto({required this.mensaje, required this.adjunto, required this.api, required this.archivos, required this.pie, this.alVer});

  final Mensaje mensaje;
  final Adjunto adjunto;
  final Api api;
  final Archivos? archivos;
  final String pie;
  final void Function(Mensaje)? alVer;

  void _abrir(BuildContext context) {
    if (adjunto.id <= 0) return;
    final ver = alVer;
    if (ver != null) {
      ver(mensaje);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VisorFoto(fotos: [(adjunto: adjunto, pie: pie, autor: mensaje.autorNombre)], api: api, archivos: archivos),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final proporcion = (adjunto.ancho != null && adjunto.alto != null && adjunto.alto! > 0)
        ? (adjunto.ancho! / adjunto.alto!).clamp(0.5, 2.0)
        : 4 / 3;
    final p = mensaje.progreso;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => _abrir(context),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 240,
              child: AspectRatio(
                aspectRatio: proporcion.toDouble(),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ImagenChat(adjunto: adjunto, api: api, archivos: archivos, ancho: 240),
                    if (mensaje.estado == EstadoEnvio.enviando && p != null)
                      Container(
                        color: const Color(0x55000000),
                        alignment: Alignment.center,
                        child: SizedBox(
                          width: 46,
                          height: 46,
                          child: CircularProgressIndicator(value: p > 0 && p < 1 ? p : null, color: Colors.white, strokeWidth: 3),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
            child: Text.rich(textoConFormato(pie, const TextStyle(fontSize: 14, color: tinta2, height: 1.35))),
          ),
      ],
    );
  }
}

class _Video extends StatelessWidget {
  const _Video({required this.mensaje, required this.adjunto, required this.archivos, required this.pie});

  final Mensaje mensaje;
  final Adjunto adjunto;
  final Archivos? archivos;
  final String pie;

  @override
  Widget build(BuildContext context) {
    final a = archivos;
    final listo = adjunto.id > 0 || adjunto.rutaLocal != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: a == null || !listo
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => VideoPantalla(adjunto: adjunto, archivos: a, titulo: mensaje.autorNombre),
                  )),
          child: Container(
            width: 240,
            height: 150,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              gradient: const LinearGradient(colors: [Color(0xFF1E293B), Color(0xFF0F172A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            child: Stack(
              children: [
                Center(
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(color: Color(0x33FFFFFF), shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                  ),
                ),
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 8,
                  child: Row(
                    children: [
                      const Text('🎬', style: TextStyle(fontSize: 13)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(adjunto.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                      Text(adjunto.tamanioLegible, style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        _Subiendo(mensaje: mensaje),
        if (pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(textoConFormato(pie, const TextStyle(fontSize: 14, color: tinta2, height: 1.35))),
          ),
      ],
    );
  }
}

/// Una nota de voz, como la de la web (`vnHtml`): el botón, la onda que se llena al sonar (tocarla adelanta), el tiempo,
/// el punto azul si está sin escuchar (en la mía: que nadie la ha oído) y la velocidad. Un audio adjuntado (no grabado
/// en el chat) lleva además su nombre arriba.
class _NotaDeVoz extends StatelessWidget {
  const _NotaDeVoz({required this.mensaje, required this.reproductor, required this.pie});

  final Mensaje mensaje;
  final ReproductorNotas? reproductor;
  final String pie;

  @override
  Widget build(BuildContext context) {
    final r = reproductor;
    if (r == null) return _cuerpo(context, null);
    return ListenableBuilder(listenable: r, builder: (context, _) => _cuerpo(context, r));
  }

  Widget _cuerpo(BuildContext context, ReproductorNotas? r) {
    final m = mensaje;
    final adj = m.adjunto!;
    final actual = r != null && r.esLaActual(m);
    final sonando = r != null && r.esLaActual(m) && r.sonando;
    final bajando = r != null && r.bajando == m.id;
    final progresoBajada = r?.progresoBajada ?? 0;
    final fraccion = r?.fraccionDe(m) ?? 0;
    final barras = barrasDeNota(adj.onda, m.id);
    final colorVacia = m.esMio ? const Color(0xFF93C5FD) : const Color(0xFFCBD5E1);
    const colorLlena = azulPrimario;
    final String tiempo;
    if (r != null && actual && (r.posicion > Duration.zero || sonando)) {
      tiempo = _hora(r.posicion);
    } else if (adj.duracionMs != null && adj.duracionMs! > 0) {
      tiempo = adj.duracionLegible;
    } else if (r != null && actual && r.duracion != null) {
      tiempo = _hora(r.duracion!);
    } else {
      tiempo = '0:00';
    }

    void tocar({double? desde}) {
      if (m.id <= 0) return;
      if (r == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo preparar el reproductor.')));
        return;
      }
      r.tocar(m, desde: desde).then((_) {
        final e = r.error;
        if (e != null && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e)));
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!adj.esNotaDeVoz && adj.nombre.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('🎵 ${adj.nombre}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: tinta2)),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: sonando ? 'Pausar la nota de voz' : 'Reproducir la nota de voz',
              child: GestureDetector(
                onTap: tocar,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(color: azulPrimario, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: bajando
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: Colors.white,
                            value: progresoBajada > 0 && progresoBajada < 1 ? progresoBajada : null,
                          ),
                        )
                      : Icon(sonando ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 26),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => tocar(desde: (d.localPosition.dx / 150).clamp(0.0, 1.0)),
                  child: SizedBox(
                    width: 150,
                    height: 28,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        for (var i = 0; i < barras.length; i++)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 0.6),
                              height: 28 * barras[i],
                              decoration: BoxDecoration(
                                color: i < (fraccion * barras.length).round() ? colorLlena : colorVacia,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tiempo, style: const TextStyle(fontSize: 11.5, color: gris, fontFeatures: [FontFeature.tabularFigures()])),
                    if (m.sinEscuchar) ...[
                      const SizedBox(width: 5),
                      Tooltip(
                        message: m.esMio ? 'Nadie la ha escuchado todavía' : 'Sin escuchar',
                        child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: azulPrimario, shape: BoxShape.circle)),
                      ),
                    ],
                    const SizedBox(width: 8),
                    if (r != null)
                      GestureDetector(
                        onTap: r.cambiarVelocidad,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: const Color(0x140F172A), borderRadius: BorderRadius.circular(8)),
                          child: Text(textoVelocidad(r.velocidad), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tinta2)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
        _Subiendo(mensaje: m),
        if (pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(textoConFormato(pie, const TextStyle(fontSize: 14, color: tinta2, height: 1.35))),
          ),
      ],
    );
  }

  static String _hora(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

/// Las alturas (0,14 a 1) de las 48 barras: de la onda guardada o, si el audio no la trae, inventadas a partir del id
/// para que cada audio tenga la suya (`vnBarras` de la web).
List<double> barrasDeNota(String? onda, int semilla) {
  const n = 48;
  final out = <double>[];
  final t = onda ?? '';
  if (t.isNotEmpty) {
    for (var i = 0; i < n; i++) {
      final v = int.tryParse(t[(i * t.length / n).floor()], radix: 32) ?? 0;
      out.add(0.14 + v / 31 * 0.86);
    }
    return out;
  }
  var x = (semilla.abs() % 2147483647) + 1;
  for (var i = 0; i < n; i++) {
    x = (x * 48271) % 2147483647;
    out.add(0.20 + (x % 1000) / 1000 * 0.55);
  }
  return out;
}

/// Un documento: el icono de su tipo, el nombre y el tamaño. Tocarlo lo baja (una vez) y lo abre con la app del
/// teléfono que lo sepa leer.
class _Archivo extends StatefulWidget {
  const _Archivo({required this.mensaje, required this.adjunto, required this.archivos, required this.pie});

  final Mensaje mensaje;
  final Adjunto adjunto;
  final Archivos? archivos;
  final String pie;

  @override
  State<_Archivo> createState() => _ArchivoState();
}

class _ArchivoState extends State<_Archivo> {
  double? _bajando;

  static (IconData, Color) _iconoDe(String ext) => switch (ext) {
        'pdf' => (Icons.picture_as_pdf_rounded, const Color(0xFFDC2626)),
        'xls' || 'xlsx' || 'csv' => (Icons.table_chart_rounded, const Color(0xFF16A34A)),
        'doc' || 'docx' || 'txt' => (Icons.description_rounded, const Color(0xFF2563EB)),
        'ppt' || 'pptx' => (Icons.slideshow_rounded, const Color(0xFFEA580C)),
        'zip' || 'rar' => (Icons.folder_zip_rounded, const Color(0xFF7C3AED)),
        _ => (Icons.insert_drive_file_rounded, azulPrimario),
      };

  Future<void> _abrir() async {
    final a = widget.archivos;
    final mensajero = ScaffoldMessenger.of(context);
    if (a == null) {
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el archivo.')));
      return;
    }
    if (_bajando != null || (widget.adjunto.id <= 0 && widget.adjunto.rutaLocal == null)) return;
    setState(() => _bajando = 0);
    try {
      final f = await a.obtener(widget.adjunto, alProgreso: (p) {
        if (mounted) setState(() => _bajando = p);
      });
      if (mounted) setState(() => _bajando = null);
      final r = await OpenFilex.open(f.path, type: widget.adjunto.mime.isEmpty ? null : widget.adjunto.mime);
      if (r.type == ResultType.noAppToOpen) {
        mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra este tipo de archivo.')));
      } else if (r.type != ResultType.done) {
        mensajero.showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message)));
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _bajando = null);
      mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el archivo no se pudo bajar.' : e.mensaje)));
    } catch (_) {
      if (mounted) setState(() => _bajando = null);
      mensajero.showSnackBar(const SnackBar(content: Text('No se pudo abrir el archivo.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final adj = widget.adjunto;
    final (icono, color) = _iconoDe(adj.ext.toLowerCase());
    final bajando = _bajando;
    final yaEsta = widget.archivos?.yaGuardado(adj) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _abrir,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: bajando != null
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.4, color: color, value: bajando > 0 && bajando < 1 ? bajando : null),
                      )
                    : Icon(icono, color: color, size: 25),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(adj.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: tinta)),
                    Text(
                      [
                        adj.ext.toUpperCase(),
                        adj.tamanioLegible,
                        if (bajando != null) 'Bajando…' else if (!yaEsta && adj.id > 0) 'Toca para abrir',
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 12, color: gris),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _Subiendo(mensaje: widget.mensaje),
        if (widget.pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(textoConFormato(widget.pie, const TextStyle(fontSize: 14, color: tinta2, height: 1.35))),
          ),
      ],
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
      'video' => '🎬 Video',
      'documento' => '📄 Documento',
      'audio' => '🎤 Nota de voz',
      'contacto' => '👤 Contacto',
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

/// La hora y, en lo mío, cómo va: el reloj mientras sale, ✓ enviado y ✓✓ azul cuando ya lo leyeron. [claro]: en
/// blanco, sobre la pastilla oscura del emoji grande.
class _Pie extends StatelessWidget {
  const _Pie({required this.mensaje, this.claro = false});

  final Mensaje mensaje;
  final bool claro;

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    final colorHora = claro ? Colors.white : gris;
    Widget? marca;
    if (m.esMio) {
      marca = switch (m.estado) {
        EstadoEnvio.enviando => Icon(Icons.schedule, size: 12, color: claro ? Colors.white : gris2),
        EstadoEnvio.enCola => const Icon(Icons.schedule, size: 12, color: Color(0xFFB45309)),
        EstadoEnvio.fallido => const Icon(Icons.error_outline, size: 13, color: Color(0xFFB91C1C)),
        EstadoEnvio.enviado => Text(m.leido ? '✓✓' : '✓',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -2,
              height: 1,
              color: claro ? Colors.white : (m.leido ? checkLeido : gris2),
            )),
      };
    }
    return Align(
      alignment: Alignment.centerRight,
      widthFactor: 1,
      child: Padding(
        padding: EdgeInsets.only(top: claro ? 0 : 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m.editado) Text('editado · ', style: TextStyle(fontSize: 10, color: colorHora)),
            Text(horaDeBurbuja(m.fecha), style: TextStyle(fontSize: 10, color: colorHora)),
            if (marca != null) ...[const SizedBox(width: 4), marca],
          ],
        ),
      ),
    );
  }
}

class _Reacciones extends StatelessWidget {
  const _Reacciones({required this.reacciones, this.alTocar, this.alMantener});

  final List<Reaccion> reacciones;
  final void Function(String emoji)? alTocar;
  final VoidCallback? alMantener;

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
              onLongPress: alMantener,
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
