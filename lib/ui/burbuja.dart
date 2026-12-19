import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../estado/reproductor.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../modelos/util.dart';
import '../pantallas/video.dart';
import '../pantallas/visor_foto.dart';
import 'apariencia.dart';
import 'auditoria_previa_ui.dart';
import 'avatar.dart';
import 'abrir_archivo.dart';
import 'burbuja_ubicacion.dart';
import 'compartir_contenido.dart';
import 'emoji_grande.dart';
import 'emojis.dart';
import 'ficha_tarjetas.dart';
import 'fechas.dart';
import 'imagen_chat.dart';
import 'tema.dart';
import 'texto_con_formato.dart';

/// Un mensaje de la conversación, según su tipo, como en Telegram para Android (24 oct 2026, solo la app): la burbuja
/// mía verde clara y la ajena blanca, con esquinas grandes, más pequeñas del lado de quien habla cuando sus mensajes
/// van seguidos, y la cola curva en el último de la tanda ([primero], [ultimo]). En un grupo, el nombre de quien
/// escribe va DENTRO de la burbuja y solo en la primera de su tanda, con su color de Telegram, y su avatar a la
/// izquierda de la última ([conAvatar]). La hora y las palomitas van dentro, al final de la última línea si caben.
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
    this.primero = true,
    this.ultimo = true,
    this.conAvatar = false,
    this.idDeAutor,
    this.alTocarCita,
    this.alTocarPedido,
    this.alTocarAvatar,
  });

  final Mensaje mensaje;
  final Api api;

  /// De dónde son las fichas de esta conversación (fase 5): con él, cada ficha sale con su tarjeta y sus botones;
  /// sin él (las pruebas viejas), con su cabecera y un resumen.
  final ContextoFicha? fichas;

  /// En un grupo, lo ajeno lleva el nombre de quien lo escribió (en un privado no hace falta, como en Telegram).
  final bool esGrupo;

  /// Los adjuntos bajados al teléfono. Sin él (las pruebas), las fotos se piden a la red y los archivos no se abren.
  final Archivos? archivos;

  /// El reproductor de las notas de voz del chat abierto. Sin él, la nota se ve pero no suena.
  final ReproductorNotas? reproductor;

  /// Los nombres de los miembros del grupo, para resaltar las menciones; vacía en un privado.
  final List<String> menciones;

  /// Mi nombre tal como me mencionan: esa mención (y @todos) va más fuerte.
  final String yo;

  /// El buscador llegó a este mensaje: su fila se ilumina un momento.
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

  /// El primero de una tanda seguida de la misma persona (lleva el nombre en un grupo) y el último (la cola y el
  /// avatar). Sin la conversación alrededor (las pruebas), cada mensaje va solo: los dos.
  final bool primero;
  final bool ultimo;

  /// En un grupo, lo ajeno deja a la izquierda el sitio del avatar (que solo sale en el último de la tanda).
  final bool conAvatar;

  /// El id de una persona por su nombre (de los mensajes cargados), para pintar la cita de su color.
  final int Function(String autor)? idDeAutor;

  /// Tocar la cita de lo respondido lleva a ese mensaje (como en la web).
  final void Function(int mensajeId)? alTocarCita;

  /// Tocar el número de un pedido en un aviso («autorizó el pedido `X`») lleva a su ficha.
  final void Function(String folio)? alTocarPedido;

  /// Tocar el avatar de un colaborador en un grupo abre su perfil.
  final void Function(int usuarioId, String nombre)? alTocarAvatar;

  static const _tiposConArchivo = ['imagen', 'video', 'documento'];

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    if (m.esSistema) {
      return _AvisoSistema(texto: m.contenido);
    }
    final ancho = MediaQuery.sizeOf(context).width;
    final ficha = m.tipo == 'accion';
    // Una ficha sin autor la publica el sistema: la web la firma «🤖 Sistema ERP».
    final delSistema = ficha && m.usuarioId == 0;
    final nombre = m.esMio || !primero || m.esEliminado ? '' : (delSistema ? '🤖 Sistema ERP' : (esGrupo ? m.autorNombre : ''));
    final colorNombre = delSistema ? pal.tgAzulTexto : colorDeNombre(m.usuarioId, m.autorNombre);
    final emojis = m.tipo == 'texto' && !m.esEliminado ? contarSoloEmojis(m.contenido) : 0;
    final avatar = conAvatar && !m.esMio;
    final maximo = ancho * (ficha ? 0.88 : 0.8) - (avatar ? 44 : 0);

    final Widget burbuja;
    if (emojis > 0) {
      // Solo emojis: en grande, sin fondo, con la hora en una pastilla oscura (como Telegram).
      burbuja = Column(
        crossAxisAlignment: m.esMio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (m.respondeInfo != null)
            Container(
              constraints: BoxConstraints(maxWidth: ancho * 0.7),
              padding: const EdgeInsets.fromLTRB(6, 5, 6, 1),
              decoration: BoxDecoration(color: m.esMio ? pal.tgBurbujaMia : pal.tgBurbujaOtro, borderRadius: BorderRadius.circular(12)),
              child: _Cita(info: m.respondeInfo!, mia: m.esMio, idDeAutor: idDeAutor, alTocar: alTocarCita),
            ),
          EmojiGrande(
            texto: m.contenido.trim(),
            cuantos: emojis,
            mensajeId: m.id,
            animar: !m.esProvisional,
            alTocar: alTocarEmoji == null || m.esProvisional ? null : () => alTocarEmoji!(m),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(color: pal.tgServicio, borderRadius: BorderRadius.circular(10)),
            child: _Pie(mensaje: m, claro: true),
          ),
        ],
      );
    } else {
      final esFoto = m.tipo == 'imagen' && m.adjunto != null && !m.esEliminado;
      // La ubicación (14 nov 2026), también el texto de respaldo: su mapa va con el marco fino de una foto.
      final esMapa = !m.esEliminado && DatosUbicacion.deMensaje(m) != null;
      final conMarco = esFoto || esMapa;
      final esTexto = m.esEliminado ||
          (!m.esAudio && !(_tiposConArchivo.contains(m.tipo) && m.adjunto != null) && m.tipo != 'contacto' && m.tipo != 'accion' && !esMapa);
      final conReacciones = m.reacciones.isNotEmpty;
      final anchoPie = _Pie.ancho(context, m);
      // La hora va encima de la foto (en una pastilla) si no tiene pie de foto; en un texto, al final de su última
      // línea; en lo demás, en su propia línea abajo a la derecha.
      final horaSobreFoto = esFoto && m.contenido.trim().isEmpty && !conReacciones;
      final horaEnLinea = esTexto && !conReacciones;
      final Widget contenido = m.esEliminado
          ? Text.rich(
              TextSpan(children: [
                const TextSpan(text: '🚫 Este mensaje fue eliminado'),
                WidgetSpan(child: SizedBox(width: anchoPie + 10, height: 10)),
              ]),
              style: TextStyle(fontStyle: FontStyle.italic, color: pal.tgMensaje, fontSize: 15),
            )
          : _Contenido(
              mensaje: m,
              api: api,
              archivos: archivos,
              reproductor: reproductor,
              menciones: menciones,
              yo: yo,
              alVerFoto: alVerFoto,
              fichas: fichas,
              espacioHora: horaEnLinea ? anchoPie + 10 : 0,
              alTocarPedido: alTocarPedido,
            );
      final columna = ConstrainedBox(
        constraints: BoxConstraints(minWidth: anchoPie + (esFoto ? 12 : 0)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (nombre.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(conMarco ? 7 : 0, conMarco ? 3 : 0, conMarco ? 7 : 0, 2),
                child: Text(nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(colorNombre), height: 1.25)),
              ),
            if (m.reenviado)
              Padding(
                padding: EdgeInsets.fromLTRB(conMarco ? 7 : 0, conMarco ? 3 : 0, 0, 3),
                child: Text('Reenviado',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: m.esMio ? pal.tgCitaMia : pal.tgReenviado)),
              ),
            if (m.respondeInfo != null)
              Padding(padding: EdgeInsets.all(conMarco ? 4 : 0), child: _Cita(info: m.respondeInfo!, mia: m.esMio, idDeAutor: idDeAutor, alTocar: alTocarCita)),
            contenido,
            if (conReacciones)
              Padding(
                padding: EdgeInsets.fromLTRB(conMarco ? 5 : 0, 6, anchoPie + 10, conMarco ? 4 : 1),
                child: _Reacciones(
                  reacciones: m.reacciones,
                  mia: m.esMio,
                  alTocar: alTocarReaccion == null ? null : (e) => alTocarReaccion!(m, e),
                  alMantener: alVerReacciones == null ? null : () => alVerReacciones!(m),
                ),
              )
            else if (!horaEnLinea && !horaSobreFoto)
              const SizedBox(height: 17),
          ],
        ),
      );
      burbuja = Container(
        constraints: BoxConstraints(maxWidth: maximo),
        padding: conMarco ? const EdgeInsets.all(3) : const EdgeInsets.fromLTRB(10, 6, 10, 6),
        decoration: ShapeDecoration(
          color: m.esMio ? pal.tgBurbujaMia : pal.tgBurbujaOtro,
          shape: FormaBurbuja(mia: m.esMio, cola: ultimo, juntoArriba: !primero, juntoAbajo: !ultimo, esquinas: Apariencia.instancia.esquinas),
          shadows: [BoxShadow(color: Color(0x1F000000), offset: Offset(0, 1))],
        ),
        child: Stack(
          children: [
            columna,
            Positioned(
              right: horaSobreFoto ? 7 : (conMarco ? 6 : 0),
              bottom: horaSobreFoto ? 7 : (conMarco ? 3 : 0),
              child: horaSobreFoto
                  ? Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                      decoration: BoxDecoration(color: const Color(0x73000000), borderRadius: BorderRadius.circular(9)),
                      child: _Pie(mensaje: m, claro: true),
                    )
                  : _Pie(mensaje: m),
            ),
          ],
        ),
      );
    }

    final puedeReintentar = (m.estado == EstadoEnvio.fallido || m.estado == EstadoEnvio.enCola) && alReintentar != null;
    Widget fila = Builder(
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
    );
    if (avatar) {
      fila = Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: 36,
            child: ultimo
                ? (delSistema || m.usuarioId <= 0 || alTocarAvatar == null
                    ? Avatar(id: delSistema ? 0 : m.usuarioId, titulo: delSistema ? 'Sistema ERP' : m.autorNombre, radio: 18, usuarioId: delSistema ? null : m.usuarioId)
                    : Semantics(
                        button: true,
                        label: 'Ver perfil de ${m.autorNombre}',
                        child: GestureDetector(
                          key: ValueKey('avatar_msg_${m.id}'),
                          onTap: () => alTocarAvatar!(m.usuarioId, m.autorNombre),
                          child: Avatar(id: m.usuarioId, titulo: m.autorNombre, radio: 18, usuarioId: m.usuarioId),
                        ),
                      ))
                : null,
          ),
          const SizedBox(width: 8),
          Flexible(child: fila),
        ],
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: double.infinity,
      color: resaltada ? pal.tgSeleccion : const Color(0x00000000),
      padding: EdgeInsets.fromLTRB(m.esMio ? 48 : (avatar ? 8 : 15), primero ? 5 : 1.5, m.esMio ? 15 : 48, ultimo ? 3 : 1.5),
      child: Column(
        crossAxisAlignment: m.esMio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          fila,
          if (m.estado == EstadoEnvio.enCola)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text('🕒 Sin conexión · se enviará solo', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF7C5A12)))),
                  // Un archivo en la cola (29 oct 2026) se puede quitar antes de que salga.
                  if (m.envio != null && alDescartar != null)
                    TextButton(
                      onPressed: () => alDescartar!(m),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: pal.gris,
                      ),
                      child: const Text('Descartar'),
                    ),
                ],
              ),
            ),
          if (m.estado == EstadoEnvio.fallido && m.envio == null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('⚠️ ${m.error ?? 'No se envió'} · toca para reintentar', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFFB91C1C)))),
            ),
          if (m.estado == EstadoEnvio.fallido && m.envio != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: [
                  Text('⚠️ ${m.error ?? 'No se envió'}', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFFB91C1C)))),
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
                        foregroundColor: pal.gris,
                      ),
                      child: const Text('Descartar'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// La forma de la burbuja de Telegram: esquinas de 17, de 6 del lado de quien habla donde un mensaje se junta con el
/// siguiente o el anterior de la misma persona, y la cola curva abajo en el último de la tanda (a la izquierda en lo
/// ajeno, a la derecha en lo mío). La cola se sale 7 puntos de la caja: por eso las filas dejan ese margen.
class FormaBurbuja extends ShapeBorder {
  const FormaBurbuja({required this.mia, this.cola = true, this.juntoArriba = false, this.juntoAbajo = false, this.esquinas});

  final bool mia;
  final bool cola;
  final bool juntoArriba;
  final bool juntoAbajo;

  /// «Esquinas de los mensajes» de los ajustes (26 oct 2026); sin ella, las de Telegram.
  final double? esquinas;

  static const grande = 17.0;
  static const chica = 6.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final w = rect.width;
    final h = rect.height;
    final tope = h / 2;
    double radio(double r) => r > tope ? tope : r;
    // Del lado de quien habla: arriba y abajo; del otro lado, siempre grandes.
    final g = esquinas ?? grande;
    final c = g < chica ? g : chica;
    final arriba = radio(juntoArriba ? c : g);
    final abajo = radio(juntoAbajo ? c : g);
    final otro = radio(g);
    // Se dibuja como si fuera ajena (quien habla a la izquierda) y, si es mía, se refleja: el sentido de los arcos
    // también se da la vuelta.
    Offset punto(double x, double y) => Offset(rect.left + (mia ? w - x : x), rect.top + y);
    final horario = !mia;
    final inicio = punto(arriba, 0);
    final camino = Path()..moveTo(inicio.dx, inicio.dy);
    void linea(double x, double y) {
      final o = punto(x, y);
      camino.lineTo(o.dx, o.dy);
    }

    void arco(double x, double y, double r) {
      final o = punto(x, y);
      camino.arcToPoint(o, radius: Radius.circular(r), clockwise: horario);
    }

    void curva(double cx, double cy, double x, double y) {
      final c = punto(cx, cy);
      final o = punto(x, y);
      camino.quadraticBezierTo(c.dx, c.dy, o.dx, o.dy);
    }

    linea(w - otro, 0);
    arco(w, otro, otro);
    linea(w, h - otro);
    arco(w - otro, h, otro);
    if (cola) {
      final alto = (h - arriba).clamp(4.0, 15.0);
      linea(-4, h);
      curva(-7.5, h, -6, h - 2.2);
      curva(-0.5, h - 6.5, 0, h - alto);
    } else {
      linea(abajo, h);
      arco(0, h - abajo, abajo);
    }
    linea(0, arriba);
    arco(arriba, 0, arriba);
    camino.close();
    return camino;
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) =>
      other is FormaBurbuja && other.mia == mia && other.cola == cola && other.juntoArriba == juntoArriba && other.juntoAbajo == juntoAbajo;

  @override
  int get hashCode => Object.hash(mia, cola, juntoArriba, juntoAbajo);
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
    this.espacioHora = 0,
    this.alTocarPedido,
  });

  final Mensaje mensaje;
  final Api api;
  final Archivos? archivos;
  final ReproductorNotas? reproductor;
  final List<String> menciones;
  final String yo;
  final void Function(Mensaje)? alVerFoto;
  final ContextoFicha? fichas;

  /// El hueco al final del texto donde va la hora (la burbuja la pinta encima): si no cabe en la última línea, el
  /// hueco salta a una línea nueva y la hora con él.
  final double espacioHora;
  final void Function(String folio)? alTocarPedido;

  /// La tarjeta de la ficha, con lo de este mensaje: su número, su fecha y su texto.
  Widget _ficha(Mensaje m) {
    final f = m.accion;
    final b = fichas;
    final Widget tarjeta = (f == null || b == null)
        ? _Ficha(mensaje: m)
        : TarjetaFicha(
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
              local: b.local,
            ),
          );
    return _FichaCompartible(mensaje: m, child: tarjeta);
  }

  Widget _construirContenido(BuildContext context, Mensaje m) {
    // El tamaño y el color los manda la apariencia («Tamaño del texto del mensaje», modo nocturno).
    final base = TextStyle(fontSize: Apariencia.instancia.tamanoTexto - 0.5, color: pal.texto, height: 1.3);
    final adj = m.adjunto;
    if (m.esAudio && adj != null) {
      return _NotaDeVoz(mensaje: m, reproductor: reproductor, pie: m.contenido);
    }
    // La ubicación (14 nov 2026): `tipo: ubicacion` o el texto de respaldo de un servidor de antes.
    final ubicacion = DatosUbicacion.deMensaje(m);
    if (ubicacion != null) return BurbujaUbicacion(mensaje: m, datos: ubicacion, api: api);
    switch (m.tipo) {
      case 'imagen':
        if (adj == null) break;
        return _Foto(mensaje: m, adjunto: adj, api: api, archivos: archivos, pie: m.contenido, menciones: menciones, yo: yo, alVer: alVerFoto);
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
    return _TextoMensaje(texto: m.contenido, base: base, menciones: menciones, yo: yo, espacioHora: espacioHora, alTocarPedido: alTocarPedido);
  }

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    final cuerpo = _construirContenido(context, m);
    final aud = m.auditoriaPrevia;
    if (aud == null) return cuerpo;
    final esFichaBloqueada = m.tipo == 'accion' && aud.enAuditoria;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        BannerAuditoriaPreviaBurbuja(auditoria: aud),
        if (esFichaBloqueada)
          AbsorbPointer(
            child: Opacity(opacity: 0.72, child: cuerpo),
          )
        else
          cuerpo,
      ],
    );
  }
}

/// El texto de un mensaje, con sus enlaces tocables (se abren en el navegador, como en la web). Es un widget con
/// estado para liberar los reconocedores de toque de cada enlace al repintarlo.
class _TextoMensaje extends StatefulWidget {
  const _TextoMensaje({required this.texto, required this.base, required this.menciones, required this.yo, this.espacioHora = 0, this.alTocarPedido});

  final String texto;
  final TextStyle base;
  final List<String> menciones;
  final String yo;
  final double espacioHora;
  final void Function(String folio)? alTocarPedido;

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
    final texto = textoConFormato(
      widget.texto,
      widget.base,
      menciones: widget.menciones,
      yo: widget.yo,
      alTocarEnlace: (url) => abrirEnlace(context, url),
      reconocedores: _reconocedores,
      alTocarPedido: widget.alTocarPedido,
    );
    if (widget.espacioHora <= 0) return Text.rich(texto);
    return Text.rich(TextSpan(children: [texto, WidgetSpan(child: SizedBox(width: widget.espacioHora, height: 12))]));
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
              child: LinearProgressIndicator(value: p > 0 ? p : null, minHeight: 3, backgroundColor: const Color(0x220F172A), color: pal.azulPrimario),
            ),
          ),
          const SizedBox(width: 6),
          Text(p >= 1 ? 'Guardando…' : 'Subiendo ${(p * 100).round()} %', style: TextStyle(fontSize: 11, color: pal.gris)),
        ],
      ),
    );
  }
}

class _Foto extends StatelessWidget {
  const _Foto({
    required this.mensaje,
    required this.adjunto,
    required this.api,
    required this.archivos,
    required this.pie,
    this.menciones = const [],
    this.yo = '',
    this.alVer,
  });

  final Mensaje mensaje;
  final Adjunto adjunto;
  final Api api;
  final Archivos? archivos;
  final String pie;
  final List<String> menciones;
  final String yo;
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
            padding: const EdgeInsets.fromLTRB(7, 5, 7, 0),
            child: _TextoMensaje(
              texto: pie,
              base: TextStyle(fontSize: Apariencia.instancia.tamanoTexto - 0.5, color: pal.texto, height: 1.3),
              menciones: menciones,
              yo: yo,
            ),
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
                    decoration: BoxDecoration(color: pal.claro(Color(0x33FFFFFF)), shape: BoxShape.circle),
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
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
                        child: Text(adjunto.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: 12)),
                      ),
                      Text(adjunto.tamanioLegible, style: TextStyle(color: Colors.white70, fontSize: 11.5)),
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
            child: Text.rich(textoConFormato(pie, TextStyle(fontSize: 14, color: pal.tinta2, height: 1.35))),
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
    final colorVacia = m.esMio ? const Color(0xFFB7E2A6) : const Color(0xFFCADDEE);
    final colorLlena = m.esMio ? const Color(0xFF78C272) : pal.tgAzul;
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
            child: Text('🎵 ${adj.nombre}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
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
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: m.esMio ? const Color(0xFF78C272) : pal.tgAzul, shape: BoxShape.circle),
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
                  onHorizontalDragUpdate: (d) => tocar(desde: (d.localPosition.dx / 150).clamp(0.0, 1.0)),
                  child: SizedBox(
                    width: 150,
                    height: 28,
                    child: CustomPaint(
                      size: const Size(150, 28),
                      painter: _OndaAudioPainter(
                        barras: barras,
                        fraccion: fraccion,
                        activa: actual,
                        colorLlena: colorLlena,
                        colorVacia: colorVacia,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tiempo, style: TextStyle(fontSize: 12, color: m.esMio ? pal.tgHoraMia : pal.tgHoraOtro, fontFeatures: const [FontFeature.tabularFigures()])),
                    if (m.sinEscuchar) ...[
                      const SizedBox(width: 5),
                      Tooltip(
                        message: m.esMio ? 'Nadie la ha escuchado todavía' : 'Sin escuchar',
                        child: Container(width: 7, height: 7, decoration: BoxDecoration(color: m.esMio ? const Color(0xFF78C272) : pal.tgAzul, shape: BoxShape.circle)),
                      ),
                    ],
                    const SizedBox(width: 8),
                    if (r != null)
                      GestureDetector(
                        key: ValueKey('vn_vel_${m.id}'),
                        onTap: () => r.cambiarVelocidadDe(m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: const Color(0x140F172A), borderRadius: BorderRadius.circular(8)),
                          child: Text(textoVelocidad(r.velocidadDe(m)), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.tinta2)),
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
            child: Text.rich(textoConFormato(pie, TextStyle(fontSize: 14, color: pal.tinta2, height: 1.35))),
          ),
      ],
    );
  }

  static String _hora(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}

/// Dibuja las 48 barras de la onda y las llena sub-píxel mediante recorte horizontal según [fraccion].
class _OndaAudioPainter extends CustomPainter {
  const _OndaAudioPainter({
    required this.barras,
    required this.fraccion,
    required this.activa,
    required this.colorLlena,
    required this.colorVacia,
  });

  final List<double> barras;
  final double fraccion;
  final bool activa;
  final Color colorLlena;
  final Color colorVacia;

  void _dibujarBarras(Canvas canvas, Size size, Paint paint) {
    final n = barras.length;
    if (n == 0) return;
    final paso = size.width / n;
    final ancho = (paso - 1.2).clamp(1.2, paso);
    for (var i = 0; i < n; i++) {
      final h = (size.height * barras[i]).clamp(3.0, size.height);
      final x = i * paso + (paso - ancho) / 2;
      final y = (size.height - h) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, ancho, h), const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final pVacia = Paint()..color = colorVacia;
    final pLlena = Paint()..color = colorLlena;
    _dibujarBarras(canvas, size, pVacia);
    final f = fraccion.clamp(0.0, 1.0);
    if (f > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width * f, size.height));
      _dibujarBarras(canvas, size, pLlena);
      canvas.restore();
    }
    if (activa) {
      final cx = (size.width * f).clamp(4.5, size.width - 4.5);
      canvas.drawCircle(Offset(cx, size.height / 2), 4.5, pLlena);
    }
  }

  @override
  bool shouldRepaint(covariant _OndaAudioPainter old) =>
      old.fraccion != fraccion ||
      old.activa != activa ||
      old.colorLlena != colorLlena ||
      old.colorVacia != colorVacia ||
      old.barras != barras;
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
        _ => (Icons.insert_drive_file_rounded, pal.azulPrimario),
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
                    : Icon(icono, color: pal.oscuro(color), size: 25),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(adj.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: pal.tinta)),
                    Text(
                      [
                        adj.ext.toUpperCase(),
                        adj.tamanioLegible,
                        if (bajando != null) 'Bajando…' else if (!yaEsta && adj.id > 0) 'Toca para abrir',
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('doc_compartir_${widget.mensaje.id}'),
                tooltip: 'Compartir archivo',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: const EdgeInsets.all(4),
                icon: Icon(Icons.share_rounded, size: 19, color: pal.gris),
                onPressed: () => CompartirContenido.compartirAdjunto(context, widget.archivos, adj, texto: widget.pie),
              ),
            ],
          ),
        ),
        _Subiendo(mensaje: widget.mensaje),
        if (widget.pie.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text.rich(textoConFormato(widget.pie, TextStyle(fontSize: 14, color: pal.tinta2, height: 1.35))),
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
        Avatar(id: id, titulo: nombre, radio: 20, usuarioId: id),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: pal.tinta)),
              if (cargo.isNotEmpty) Text(cargo, style: TextStyle(fontSize: 12, color: pal.gris)),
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
class _FichaCompartible extends StatefulWidget {
  const _FichaCompartible({required this.mensaje, required this.child});

  final Mensaje mensaje;
  final Widget child;

  @override
  State<_FichaCompartible> createState() => _FichaCompartibleState();
}

class _FichaCompartibleState extends State<_FichaCompartible> {
  final _clave = GlobalKey();

  @override
  void initState() {
    super.initState();
    CompartirContenido.registrarFicha(widget.mensaje.id, _clave);
  }

  @override
  void didUpdateWidget(covariant _FichaCompartible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mensaje.id != widget.mensaje.id) {
      CompartirContenido.olvidarFicha(oldWidget.mensaje.id, _clave);
      CompartirContenido.registrarFicha(widget.mensaje.id, _clave);
    }
  }

  @override
  void dispose() {
    CompartirContenido.olvidarFicha(widget.mensaje.id, _clave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(key: _clave, child: widget.child),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: InkWell(
            key: ValueKey('ficha_compartir_${widget.mensaje.id}'),
            borderRadius: BorderRadius.circular(999),
            onTap: () => CompartirContenido.compartirFicha(context, boundaryKey: _clave, mensaje: widget.mensaje),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.share_rounded, size: 14, color: pal.gris),
                  const SizedBox(width: 4),
                  Text('Compartir', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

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
          decoration: BoxDecoration(color: pal.azulPrimario.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(6)),
          child: Text('📋 ${f?.titulo ?? 'Ficha'}${(f?.entidadId ?? 0) > 0 ? ' #${f!.entidadId}' : ''}',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: pal.oscuro(azulGhm))),
        ),
        if (!esJson && crudo.isNotEmpty)
          Text.rich(
            textoConFormato(crudo, TextStyle(fontSize: 14, color: pal.tinta2, height: 1.35)),
            maxLines: 14,
            overflow: TextOverflow.ellipsis,
          )
        else ...[
          if (principal.isNotEmpty)
            Text(principal, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.3)),
          if (detalle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(detalle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ),
          if (principal.isEmpty && detalle.isEmpty)
            Text('Ábrela en el chat web para ver el detalle.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
        ],
      ],
    );
  }
}

class _Cita extends StatelessWidget {
  const _Cita({required this.info, required this.mia, this.idDeAutor, this.alTocar});

  final RespuestaInfo info;
  final bool mia;
  final int Function(String autor)? idDeAutor;
  final void Function(int mensajeId)? alTocar;

  @override
  Widget build(BuildContext context) {
    final texto = switch (info.tipo) {
      'imagen' => '📷 Foto',
      'video' => '🎬 Video',
      'documento' => '📄 Documento',
      'audio' => '🎤 Nota de voz',
      'contacto' => '👤 Contacto',
      'ubicacion' => resumenDeUbicacion(vivo: esUbicacionEnVivo(info.contenido)),
      // Una ficha: su título, no su JSON.
      'accion' => citaDeFicha(info.contenido),
      // El texto de respaldo de una ubicación (o su JSON, de un servidor que la cita así), como una ubicación.
      _ => vistaDeUbicacionEnTexto(info.contenido) != null ? resumenDeUbicacion(vivo: esUbicacionEnVivo(info.contenido)) : sinFormato(info.contenido),
    };
    // Como Telegram: en lo mío, verde; en lo ajeno, del color de quien escribió lo citado.
    final color = mia ? pal.tgCitaMia : colorDeNombre(idDeAutor?.call(info.autor) ?? 0, info.autor);
    final tocar = alTocar;
    final cita = Container(
      margin: const EdgeInsets.only(bottom: 5),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6)),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 8, 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(info.autor.isEmpty ? 'Mensaje' : info.autor,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: pal.oscuro(color))),
                Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: pal.texto)),
              ],
            ),
          ),
          Positioned(left: 0, top: 0, bottom: 0, width: 3, child: ColoredBox(color: color)),
        ],
      ),
    );
    if (tocar == null || info.id <= 0) return cita;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => tocar(info.id), child: cita);
  }
}

/// La hora y, en lo mío, cómo va: el reloj mientras sale, ✓ enviado y ✓✓ cuando ya lo leyeron (verdes, como
/// Telegram). [claro]: en blanco, sobre una foto o el emoji grande.
class _Pie extends StatelessWidget {
  const _Pie({required this.mensaje, this.claro = false});

  final Mensaje mensaje;
  final bool claro;

  static const _estilo = TextStyle(fontFamily: 'Inter', fontSize: 12, height: 1.1);

  static String _texto(Mensaje m) => '${m.editado ? 'editado ' : ''}${horaDeBurbuja(m.fecha)}';

  /// Lo que ocupa (para dejarle su hueco al final del texto).
  static double ancho(BuildContext context, Mensaje m) {
    final tp = TextPainter(
      text: TextSpan(text: _texto(m), style: _estilo),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w + (m.esMio ? 20 : 0);
  }

  @override
  Widget build(BuildContext context) {
    final m = mensaje;
    final colorHora = claro ? Colors.white : (m.esMio ? pal.tgHoraMia : pal.tgHoraOtro);
    final colorMarca = claro ? Colors.white : pal.tgPalomitas;
    Widget? marca;
    if (m.esMio) {
      marca = switch (m.estado) {
        EstadoEnvio.enviando => Icon(Icons.schedule_rounded, size: 13, color: pal.oscuro(colorHora)),
        EstadoEnvio.enCola => Icon(Icons.schedule_rounded, size: 13, color: pal.oscuro(Color(0xFFB45309))),
        EstadoEnvio.fallido => Icon(Icons.error_outline_rounded, size: 14, color: pal.oscuro(Color(0xFFB91C1C))),
        EstadoEnvio.enviado => Icon(m.leido ? Icons.done_all_rounded : Icons.done_rounded, size: 16, color: pal.oscuro(colorMarca)),
      };
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_texto(m), style: _estilo.copyWith(color: colorHora)),
        if (marca != null) ...[const SizedBox(width: 3), marca],
      ],
    );
  }
}

/// Las reacciones DENTRO de la burbuja, como Telegram: cada emoji en su pastilla con, si son pocos, las caras de
/// quienes la pusieron (si no, cuántos). La que puse yo va rellena.
class _Reacciones extends StatelessWidget {
  const _Reacciones({required this.reacciones, required this.mia, this.alTocar, this.alMantener});

  final List<Reaccion> reacciones;
  final bool mia;
  final void Function(String emoji)? alTocar;
  final VoidCallback? alMantener;

  @override
  Widget build(BuildContext context) {
    final grupos = <String, List<Reaccion>>{};
    for (final r in reacciones) {
      (grupos[r.emoji] ??= []).add(r);
    }
    final fondo = mia ? const Color(0xFFD5F2C6) : const Color(0xFFE6F1FC);
    final fondoMio = mia ? const Color(0xFF6DBE5B) : pal.tgAzul;
    final colorTexto = mia ? pal.tgCitaMia : pal.tgAzulTexto;
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        for (final e in grupos.entries)
          Builder(builder: (context) {
            final mio = e.value.any((r) => r.esMio);
            final caras = e.value.length <= 3;
            return GestureDetector(
              onTap: alTocar == null ? null : () => alTocar!(e.key),
              onLongPress: alMantener,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 28,
                padding: const EdgeInsets.only(left: 7, right: 6),
                decoration: BoxDecoration(color: mio ? fondoMio : fondo, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(e.key, style: const TextStyle(fontSize: 15, height: 1.1)),
                    const SizedBox(width: 4),
                    if (caras)
                      SizedBox(
                        width: 20.0 + (e.value.length - 1) * 13,
                        height: 20,
                        child: Stack(
                          children: [
                            for (var i = 0; i < e.value.length; i++)
                              Positioned(
                                left: i * 13.0,
                                child: Container(
                                  padding: const EdgeInsets.all(1),
                                  decoration: BoxDecoration(color: mio ? fondoMio : fondo, shape: BoxShape.circle),
                                  child: Avatar(id: e.value[i].usuarioId, titulo: e.value[i].usuarioNombre, radio: 9, usuarioId: e.value[i].usuarioId),
                                ),
                              ),
                          ],
                        ),
                      )
                    else
                      Text('${e.value.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.oscuro(mio ? Colors.white : colorTexto))),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

/// Los avisos del sistema («Ana creó el grupo»): la pastilla de servicio de Telegram, verde oscuro transparente sobre
/// el fondo y la letra blanca.
class _AvisoSistema extends StatelessWidget {
  const _AvisoSistema({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32, vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: pal.tgServicio, borderRadius: BorderRadius.circular(13)),
        child: Text(sinFormato(texto), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w500, height: 1.3)),
      ),
    );
  }
}
