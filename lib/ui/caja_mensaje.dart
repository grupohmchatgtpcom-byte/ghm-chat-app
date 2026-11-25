import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../estado/grabadora.dart';
import '../modelos/mensaje.dart';
import 'apariencia.dart';
import 'avatar.dart';
import 'panel_emojis.dart';
import 'tema.dart';
import 'texto_con_formato.dart';

/// La caja de escribir, como la de la PWA (22 oct 2026) con lo de la fase 3: una pastilla blanca flotante con 😊
/// (el panel de emojis en el sitio del teclado), la caja de texto, 📎 (adjuntar), 📷 (la cámara) y el botón azul,
/// que con la caja vacía es el micrófono de las notas de voz, como Telegram (17 oct 2026 en la web): mantener graba,
/// soltar envía, deslizar a la izquierda cancela y hacia arriba pone el candado (graba sola y el botón pasa a
/// «enviar»). En un grupo, «@» abre la lista de sus miembros y @todos.
class CajaMensaje extends StatefulWidget {
  const CajaMensaje({
    super.key,
    required this.controlador,
    required this.foco,
    required this.respondiendo,
    required this.alCancelarRespuesta,
    required this.alEnviar,
    required this.panelEmojis,
    required this.alCambiarPanel,
    this.puedeAdjuntar = true,
    this.alAdjuntar,
    this.alCamara,
    this.grabadora,
    this.alNotaDeVoz,
    this.miembros = const [],
    this.esGrupo = false,
    this.alAviso,
    this.alHerramientas,
    this.editando,
    this.alCancelarEdicion,
  });

  final TextEditingController controlador;
  final FocusNode foco;
  final Mensaje? respondiendo;
  final VoidCallback alCancelarRespuesta;
  final VoidCallback alEnviar;

  /// El panel de emojis abierto (lo lleva la pantalla: el «atrás» lo cierra antes de salir).
  final bool panelEmojis;
  final ValueChanged<bool> alCambiarPanel;

  /// `chat.send_media` del rol: sin él no salen 📷 ni el micrófono. El 📎 sí (14 nov 2026): su hoja trae entonces solo
  /// Ubicación y Contacto.
  final bool puedeAdjuntar;
  final VoidCallback? alAdjuntar;
  final VoidCallback? alCamara;

  /// Sin ella no hay micrófono (y el botón es siempre «enviar»).
  final Grabadora? grabadora;
  final Future<void> Function(NotaGrabada nota)? alNotaDeVoz;
  final List<Miembro> miembros;
  final bool esGrupo;

  /// Los avisos cortos («Mantén pulsado para grabar»…): la pantalla los enseña abajo.
  final void Function(String texto)? alAviso;

  /// El ⊞ de las herramientas (en los grupos y en «Tú», como la web). Sin él no sale.
  final VoidCallback? alHerramientas;

  /// El mensaje mío que se edita (27 oct 2026): la banda «Editar mensaje» en lugar de la de responder, el botón es el
  /// ✓ de guardar y no salen ni el micrófono ni los adjuntos, como en WhatsApp.
  final Mensaje? editando;
  final VoidCallback? alCancelarEdicion;

  @override
  State<CajaMensaje> createState() => _CajaMensajeState();
}

enum _Voz { nada, pidiendo, grabando, bloqueado }

/// Lo que se está escribiendo tras un «@»: dónde empieza y qué miembros encajan.
class _Mencion {
  _Mencion(this.inicio, this.fin, this.items);

  final int inicio;
  final int fin;

  /// null = @todos.
  final List<Miembro?> items;
}

class _CajaMensajeState extends State<CajaMensaje> with SingleTickerProviderStateMixin {
  bool _hayTexto = false;
  _Voz _voz = _Voz.nada;
  bool _pulsado = false;
  Offset _origen = Offset.zero;
  double _dx = 0;
  double _dy = 0;
  _Mencion? _mencion;
  double _altoTeclado = 280;

  /// El punto rojo que late mientras se graba. Se crea al montar: creado al vuelo en `dispose`, el ticker pediría
  /// su `TickerMode` a un elemento que ya se está desmontando.
  late final AnimationController _punto;

  @override
  void initState() {
    super.initState();
    _punto = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _hayTexto = widget.controlador.text.trim().isNotEmpty;
    widget.controlador.addListener(_alCambiarTexto);
    widget.grabadora?.alLlegarAlTope = _alLlegarAlTope;
  }

  @override
  void didUpdateWidget(CajaMensaje viejo) {
    super.didUpdateWidget(viejo);
    if (!identical(viejo.controlador, widget.controlador)) {
      viejo.controlador.removeListener(_alCambiarTexto);
      widget.controlador.addListener(_alCambiarTexto);
    }
    widget.grabadora?.alLlegarAlTope = _alLlegarAlTope;
  }

  @override
  void dispose() {
    widget.controlador.removeListener(_alCambiarTexto);
    _punto.dispose();
    super.dispose();
  }

  void _alCambiarTexto() {
    final hay = widget.controlador.text.trim().isNotEmpty;
    final mencion = _buscarMencion();
    if (hay != _hayTexto || mencion != null || _mencion != null) {
      setState(() {
        _hayTexto = hay;
        _mencion = mencion;
      });
    }
  }

  // ── Las menciones ──────────────────────────────────────────────────────

  static final _antesDelCursor = RegExp(r'''(^|[\s(¿¡"'])@([^\s@]{0,40})$''');

  _Mencion? _buscarMencion() {
    if (!widget.esGrupo || widget.miembros.isEmpty) return null;
    final t = widget.controlador.text;
    final sel = widget.controlador.selection;
    if (!sel.isValid || !sel.isCollapsed || sel.baseOffset > t.length) return null;
    final pos = sel.baseOffset;
    final m = _antesDelCursor.firstMatch(t.substring(0, pos));
    if (m == null) return null;
    final escrito = m.group(2) ?? '';
    final q = normalNombre(escrito);
    final otros = widget.miembros.where((x) => !x.yo).toList();
    bool encaja(Miembro x) {
      if (q.isEmpty) return true;
      final n = normalNombre(x.nombre);
      return n.startsWith(q) || n.split(' ').any((p) => p.startsWith(q));
    }

    final items = <Miembro?>[
      if (q.isEmpty || 'todos'.startsWith(q) || 'all'.startsWith(q)) null,
      ...otros.where(encaja).take(40),
    ];
    if (items.isEmpty) return null;
    return _Mencion(pos - escrito.length - 1, pos, items);
  }

  void _elegirMencion(Miembro? x) {
    final m = _mencion;
    if (m == null) return;
    final t = widget.controlador.text;
    final texto = '@${x == null ? 'todos' : x.nombre} ';
    final fin = m.fin > t.length ? t.length : m.fin;
    final nuevo = t.replaceRange(m.inicio, fin < m.inicio ? m.inicio : fin, texto);
    final cursor = m.inicio + texto.length;
    widget.controlador.value = TextEditingValue(text: nuevo, selection: TextSelection.collapsed(offset: cursor));
    setState(() => _mencion = null);
    widget.foco.requestFocus();
  }

  // ── El panel de emojis ─────────────────────────────────────────────────

  void _alternarPanel() {
    if (widget.panelEmojis) {
      widget.alCambiarPanel(false);
      widget.foco.requestFocus();
    } else {
      widget.foco.unfocus();
      widget.alCambiarPanel(true);
    }
  }

  // ── La nota de voz ─────────────────────────────────────────────────────

  void _aviso(String t) => widget.alAviso?.call(t);

  Future<void> _alApoyar(PointerDownEvent e) async {
    final g = widget.grabadora;
    if (g == null) return;
    if (_voz == _Voz.bloqueado) {
      await _terminar(enviar: true);
      return;
    }
    if (_voz != _Voz.nada) return;
    _pulsado = true;
    _origen = e.position;
    _dx = 0;
    _dy = 0;
    setState(() => _voz = _Voz.pidiendo);
    final p = await g.permiso();
    if (!mounted) return;
    if (!p.puede) {
      setState(() => _voz = _Voz.nada);
      _aviso('🎤 Sin permiso del micrófono: actívalo en los ajustes del teléfono para mandar notas de voz.');
      return;
    }
    if (p.recienPedido || !_pulsado) {
      // Soltó mientras Android pedía el permiso: la próxima vez ya graba.
      setState(() => _voz = _Voz.nada);
      _aviso('🎤 Listo: mantén pulsado el micrófono para grabar.');
      return;
    }
    final ok = await g.empezar();
    if (!mounted) return;
    if (!ok) {
      setState(() => _voz = _Voz.nada);
      _aviso('🎤 No se pudo usar el micrófono.');
      return;
    }
    HapticFeedback.mediumImpact();
    _punto.repeat(reverse: true);
    setState(() => _voz = _Voz.grabando);
    // Soltó justo mientras arrancaba.
    if (!_pulsado) await _alSoltarGrabando();
  }

  void _alMover(PointerMoveEvent e) {
    if (_voz != _Voz.grabando) return;
    final dx = _origen.dx - e.position.dx;
    final dy = _origen.dy - e.position.dy;
    setState(() {
      _dx = dx.clamp(0.0, 140.0);
      _dy = dy.clamp(0.0, 80.0);
    });
    if (dx > 120) {
      HapticFeedback.heavyImpact();
      _terminar(enviar: false);
    } else if (dy > 70) {
      HapticFeedback.mediumImpact();
      setState(() {
        _voz = _Voz.bloqueado;
        _dx = 0;
        _dy = 0;
      });
    }
  }

  Future<void> _alSoltar(PointerUpEvent e) async {
    _pulsado = false;
    if (_voz == _Voz.grabando) await _alSoltarGrabando();
  }

  Future<void> _alSoltarGrabando() async {
    final g = widget.grabadora;
    if (g == null) return;
    final corta = g.transcurrido.inMilliseconds < minNotaMs;
    await _terminar(enviar: !corta);
    if (corta) _aviso('🎤 Mantén pulsado para grabar; suelta para enviar.');
  }

  void _alCancelarPuntero(PointerCancelEvent e) {
    _pulsado = false;
    if (_voz == _Voz.grabando) _terminar(enviar: false);
  }

  void _alLlegarAlTope() {
    if (_voz == _Voz.grabando || _voz == _Voz.bloqueado) {
      _terminar(enviar: true);
      _aviso('🎤 Llegaste a 5 minutos: la nota se envió.');
    }
  }

  Future<void> _terminar({required bool enviar}) async {
    final g = widget.grabadora;
    if (g == null) return;
    _punto.stop();
    setState(() {
      _voz = _Voz.nada;
      _dx = 0;
      _dy = 0;
    });
    final nota = await g.terminar(enviar: enviar);
    if (nota != null) await widget.alNotaDeVoz?.call(nota);
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    if (teclado > 150) _altoTeclado = teclado.clamp(240.0, 380.0);
    final r = widget.respondiendo;
    final grabando = _voz == _Voz.grabando || _voz == _Voz.bloqueado;
    final ed = widget.editando;
    final conMicro = ed == null && widget.grabadora != null && widget.puedeAdjuntar && (!_hayTexto || grabando);
    final mencion = _mencion;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (mencion != null && !grabando) ListaMenciones(items: mencion.items, total: widget.miembros.where((x) => !x.yo).length, alElegir: _elegirMencion),
        SafeArea(
          top: false,
          bottom: !widget.panelEmojis,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Como Telegram (24 oct 2026): la pastilla blanca para escribir y, aparte, el botón redondo azul.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        decoration: BoxDecoration(
                          color: pal.tarjeta,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: grabando ? pal.claro(Color(0xFFFCA5A5)) : Colors.transparent),
                          boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 10, offset: Offset(0, 2))],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ed != null && !grabando)
                              _BandaRespuesta(mensaje: ed, alCancelar: widget.alCancelarEdicion ?? () {}, editando: true)
                            else if (r != null && !grabando)
                              _BandaRespuesta(mensaje: r, alCancelar: widget.alCancelarRespuesta),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 1, 4, 1),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (grabando)
                                    Expanded(
                                      child: _Grabando(
                                        grabadora: widget.grabadora!,
                                        punto: _punto,
                                        bloqueado: _voz == _Voz.bloqueado,
                                        dx: _dx,
                                        alBorrar: () => _terminar(enviar: false),
                                      ),
                                    )
                                  else ...[
                                    if (ed == null && widget.alHerramientas != null)
                                      _BotonHerramienta(icono: Icons.grid_view_rounded, etiqueta: 'Herramientas', alTocar: widget.alHerramientas!),
                                    _BotonHerramienta(
                                      icono: widget.panelEmojis ? Icons.keyboard_alt_outlined : Icons.sentiment_satisfied_alt_outlined,
                                      etiqueta: widget.panelEmojis ? 'Teclado' : 'Emojis',
                                      alTocar: _alternarPanel,
                                    ),
                                    Expanded(
                                      child: TextField(
                                        controller: widget.controlador,
                                        focusNode: widget.foco,
                                        minLines: 1,
                                        maxLines: 6,
                                        textCapitalization: TextCapitalization.sentences,
                                        keyboardType: TextInputType.multiline,
                                        cursorColor: pal.tgAzul,
                                        style: TextStyle(fontSize: 16.5, color: pal.tgNombre, height: 1.3),
                                        onTap: () {
                                          if (widget.panelEmojis) widget.alCambiarPanel(false);
                                        },
                                        decoration: InputDecoration(
                                          hintText: ed?.tipo == 'imagen' ? 'Añadir comentario…' : 'Mensaje',
                                          hintStyle: TextStyle(color: pal.gris2, fontSize: 16.5),
                                          border: InputBorder.none,
                                          isDense: true,
                                          contentPadding: EdgeInsets.symmetric(vertical: 13, horizontal: 4),
                                        ),
                                      ),
                                    ),
                                    if (ed == null && widget.alAdjuntar != null)
                                      _BotonHerramienta(icono: Icons.attach_file_rounded, etiqueta: 'Adjuntar', alTocar: widget.alAdjuntar!, girado: true),
                                    if (ed == null && widget.puedeAdjuntar && widget.alCamara != null && !_hayTexto)
                                      _BotonHerramienta(icono: Icons.photo_camera_outlined, etiqueta: 'Cámara', alTocar: widget.alCamara!),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    // El micrófono se cambia por «enviar» en cuanto hay texto: crece uno mientras el otro se encoge.
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 170),
                      switchInCurve: Curves.easeOutBack,
                      switchOutCurve: Curves.easeIn,
                      transitionBuilder: (hijo, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: hijo)),
                      child: conMicro ? KeyedSubtree(key: const ValueKey('micro'), child: _botonMicro()) : KeyedSubtree(key: const ValueKey('enviar'), child: _botonEnviar()),
                    ),
                  ],
                ),
                // El candado, encima del micrófono mientras se graba sin soltar: subir el dedo hasta él lo deja grabando.
                if (_voz == _Voz.grabando)
                  Positioned(
                    right: 5,
                    bottom: 66 + _dy * 0.6,
                    child: _Candado(cerca: _dy / 70),
                  ),
              ],
            ),
          ),
        ),
        if (widget.panelEmojis && !grabando) PanelEmojis(controlador: widget.controlador, alto: _altoTeclado),
      ],
    );
  }

  Widget _botonEnviar() {
    final editando = widget.editando != null;
    final puedeEnviar = _hayTexto || (editando && widget.editando!.tipo == 'imagen');
    return Semantics(
      button: true,
      label: editando ? 'Guardar el cambio' : 'Enviar',
      child: GestureDetector(
        onTap: puedeEnviar ? widget.alEnviar : null,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: pal.tgAzul,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: Color(0x33229AF0), blurRadius: 10, offset: Offset(0, 3))],
          ),
          child: editando
              ? const Icon(Icons.check_rounded, color: Colors.white, size: 26)
              : const Padding(
                  padding: EdgeInsets.only(left: 3),
                  child: Icon(Icons.send_rounded, color: Colors.white, size: 23),
                ),
        ),
      ),
    );
  }

  Widget _botonMicro() {
    final grabando = _voz == _Voz.grabando;
    final bloqueado = _voz == _Voz.bloqueado;
    return Semantics(
      button: true,
      label: bloqueado ? 'Enviar la nota de voz' : 'Mantén pulsado para grabar una nota de voz',
      child: Listener(
        onPointerDown: _alApoyar,
        onPointerMove: _alMover,
        onPointerUp: _alSoltar,
        onPointerCancel: _alCancelarPuntero,
        child: AnimatedScale(
          scale: grabando ? 1.45 : 1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: pal.tgAzul,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Color(0x33229AF0), blurRadius: 10, offset: Offset(0, 3))],
            ),
            child: Icon(bloqueado ? Icons.send_rounded : Icons.mic_rounded, color: Colors.white, size: bloqueado ? 23 : 25),
          ),
        ),
      ),
    );
  }
}

class _BotonHerramienta extends StatelessWidget {
  const _BotonHerramienta({required this.icono, required this.etiqueta, required this.alTocar, this.girado = false});

  final IconData icono;
  final String etiqueta;
  final VoidCallback alTocar;
  final bool girado;

  @override
  Widget build(BuildContext context) {
    final i = Icon(icono, color: pal.tgIconosCaja, size: 25);
    return IconButton(
      tooltip: etiqueta,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 38, minHeight: 44),
      onPressed: alTocar,
      icon: girado ? Transform.rotate(angle: 0.7, child: i) : i,
    );
  }
}

class _BandaRespuesta extends StatelessWidget {
  const _BandaRespuesta({required this.mensaje, required this.alCancelar, this.editando = false});

  final Mensaje mensaje;
  final VoidCallback alCancelar;

  /// La misma banda, con el lápiz y «Editar mensaje»: debajo, el texto tal como está ahora.
  final bool editando;

  @override
  Widget build(BuildContext context) {
    final r = mensaje;
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 8, 6, 0),
      padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: pal.tgAzul, width: 3)),
      ),
      child: Row(
        children: [
          if (editando) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.edit_rounded, size: 18, color: pal.tgAzulTexto)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(editando ? (r.tipo == 'imagen' ? 'Editar pie de foto' : 'Editar mensaje') : 'Respondiendo a ${r.esMio ? 'ti' : r.autorNombre}',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.tgAzulTexto)),
                Text(sinFormato(r.resumen), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.tinta2)),
              ],
            ),
          ),
          IconButton(tooltip: 'Cancelar', icon: Icon(Icons.close_rounded, size: 20, color: pal.gris), onPressed: alCancelar),
        ],
      ),
    );
  }
}

/// Lo que ocupa la caja mientras se graba: el punto rojo, el tiempo, la onda en vivo y «‹ Desliza para cancelar» (o la
/// papelera, con el candado puesto).
class _Grabando extends StatelessWidget {
  const _Grabando({required this.grabadora, required this.punto, required this.bloqueado, required this.dx, required this.alBorrar});

  final Grabadora grabadora;
  final Animation<double> punto;
  final bool bloqueado;
  final double dx;
  final VoidCallback alBorrar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: grabadora,
      builder: (context, _) {
        final t = grabadora.transcurrido;
        final tiempo = '${t.inMinutes}:${(t.inSeconds % 60).toString().padLeft(2, '0')}';
        final niveles = grabadora.niveles.length > 32 ? grabadora.niveles.sublist(grabadora.niveles.length - 32) : grabadora.niveles;
        return SizedBox(
          height: 44,
          child: Row(
            children: [
              if (bloqueado)
                IconButton(
                  tooltip: 'Descartar la nota',
                  onPressed: alBorrar,
                  icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                )
              else
                const SizedBox(width: 12),
              FadeTransition(
                opacity: Tween(begin: 0.25, end: 1.0).animate(punto),
                child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFEF4444), shape: BoxShape.circle)),
              ),
              const SizedBox(width: 8),
              Text(tiempo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
              const SizedBox(width: 10),
              Expanded(
                child: bloqueado
                    ? Row(
                        children: [
                          for (final v in niveles)
                            Expanded(
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 0.7),
                                height: 4 + 24 * v,
                                decoration: BoxDecoration(color: const Color(0xFFF87171), borderRadius: BorderRadius.circular(2)),
                              ),
                            ),
                        ],
                      )
                    : ClipRect(
                        child: Transform.translate(
                          offset: Offset(-dx, 0),
                          child: Opacity(
                            opacity: (1 - dx / 130).clamp(0.15, 1.0),
                            child: Text('‹ Desliza para cancelar', maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: TextStyle(fontSize: 14, color: pal.gris)),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Candado extends StatelessWidget {
  const _Candado({required this.cerca});

  /// 0 = el dedo abajo, 1 = ya llega.
  final double cerca;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(19), boxShadow: sombraSuave, border: Border.all(color: pal.borde)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(cerca > 0.6 ? Icons.lock_rounded : Icons.lock_open_rounded, size: 19, color: cerca > 0.6 ? pal.azulPrimario : pal.gris),
          const SizedBox(height: 2),
          Icon(Icons.keyboard_arrow_up_rounded, size: 18, color: pal.gris2),
        ],
      ),
    );
  }
}

/// La lista del «@», encima de la caja: @todos primero (un `null`) y luego los miembros que encajan con lo escrito.
/// También la de los comentarios de las fichas, que no tiene @todos.
class ListaMenciones extends StatelessWidget {
  const ListaMenciones({super.key, required this.items, required this.total, required this.alElegir});

  final List<Miembro?> items;
  final int total;
  final void Function(Miembro? m) alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      constraints: const BoxConstraints(maxHeight: 220),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: sombraSuave, border: Border.all(color: pal.borde)),
      child: Material(
        type: MaterialType.transparency,
        child: ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 4),
          shrinkWrap: true,
          itemCount: items.length,
          itemBuilder: (context, i) {
            final m = items[i];
            return InkWell(
              onTap: () => alElegir(m),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(
                  children: [
                    if (m == null)
                      CircleAvatar(radius: 16, backgroundColor: pal.azulPrimario, foregroundColor: Colors.white, child: Text('@', style: TextStyle(fontWeight: FontWeight.w800)))
                    else
                      Avatar(id: m.id, titulo: m.nombre, radio: 16, usuarioId: m.id),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m == null ? '@todos' : m.nombre,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: pal.tinta)),
                          Text(m == null ? 'Avisar a todo el grupo ($total)' : m.cargo,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
