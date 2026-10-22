import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/mensaje.dart';
import '../ui/avatar.dart';
import '../ui/burbuja.dart';
import '../ui/fechas.dart';
import '../ui/menu_mensaje.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';

/// Una conversación, con el aspecto de la PWA (22 oct 2026): la cabecera blanca con el avatar, el nombre y «cargo ·
/// ● En línea»; el fondo beige con el dibujo de repuestos y marcas; los separadores de día en pastilla; la banda
/// «N mensajes no leídos» donde empieza lo nuevo; y la caja de escribir flotante, redonda, con el botón azul de
/// enviar. Mantener pulsado un mensaje abre su menú anclado a él; deslizarlo a la derecha lo responde.
class ConversacionPantalla extends StatefulWidget {
  const ConversacionPantalla({super.key, required this.conversacion, required this.chats});

  final Conversacion conversacion;

  /// El sondeo de la lista también trae los mensajes de este chat.
  final ChatsEstado chats;

  @override
  State<ConversacionPantalla> createState() => _ConversacionPantallaState();
}

/// Dónde empieza lo no leído (el marcador de la lista).
class _NoLeidos {
  const _NoLeidos(this.cuantos);

  final int cuantos;
}

class _ConversacionPantallaState extends State<ConversacionPantalla> {
  late final ConversacionEstado _estado;
  final _texto = TextEditingController();
  final _foco = FocusNode();
  final _scroll = ScrollController();
  bool _hayTexto = false;

  /// Hasta dónde había leído al abrir: lo de después lleva la banda «N mensajes no leídos». Se fija al abrir y no
  /// se mueve mientras se lee, como la web.
  late final int _leidoAlAbrir;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
    _leidoAlAbrir = widget.conversacion.noLeidos > 0 ? widget.conversacion.ultimoLeidoId : 0;
    _estado = ConversacionEstado(
      app.api,
      widget.conversacion,
      miId: app.arranque?.usuarioId ?? 0,
      miNombre: app.arranque?.nombre ?? '',
      local: widget.chats.local,
      cola: widget.chats.cola,
    );
    widget.chats.abrir(_estado);
    _estado.cargar();
    _scroll.addListener(_alDesplazar);
    _texto.addListener(() {
      final hay = _texto.text.trim().isNotEmpty;
      if (hay != _hayTexto) setState(() => _hayTexto = hay);
      // El otro ve «escribiendo…» (el timbre de Ably), como en la web.
      if (hay) _estado.avisarEscribiendo();
    });
  }

  @override
  void dispose() {
    widget.chats.cerrar(_estado);
    _estado.dispose();
    _texto.dispose();
    _foco.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// La lista va al revés (lo último abajo): llegar «arriba» es el final del scroll.
  void _alDesplazar() {
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
      _estado.cargarAnteriores();
    }
  }

  void _enviar() {
    final t = _texto.text;
    if (t.trim().isEmpty) return;
    _texto.clear();
    _estado.enviar(t);
    if (_scroll.hasClients) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _responder(Mensaje m) {
    _estado.responderA(m);
    _foco.requestFocus();
  }

  Future<void> _menu(Mensaje m, Rect ancla) async {
    HapticFeedback.mediumImpact();
    await mostrarMenuMensaje(
      context,
      mensaje: m,
      estado: _estado,
      puedeBorrar: context.read<AppEstado>().arranque?.administrar ?? false,
      destinos: widget.chats.conversaciones,
      ancla: ancla,
    );
    if (_estado.respondiendo != null && mounted) {
      _foco.requestFocus();
    }
  }

  Future<void> _reaccionar(Mensaje m, String emoji) async {
    final error = await _estado.reaccionar(m, emoji);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  void _verFijados() {
    final fijados = _estado.fijados.reversed.toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Mensajes fijados', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: tinta)),
            ),
            for (final f in fijados)
              ListTile(
                leading: const Text('📌', style: TextStyle(fontSize: 20)),
                title: Text(sinFormato(f.texto), maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: f.autor.isEmpty ? null : Text(f.autor),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conversacion;
    final api = context.read<AppEstado>().api;
    return ChangeNotifierProvider.value(
      value: _estado,
      child: Scaffold(
        backgroundColor: fondoChat,
        appBar: AppBar(
          titleSpacing: 0,
          leading: IconButton(
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back_rounded, color: gris),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Row(
            children: [
              Avatar(id: c.id, titulo: c.titulo, radio: 20, icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null)),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: tinta)),
                    ListenableBuilder(
                      listenable: widget.chats,
                      builder: (context, _) => _Subtitulo(conversacion: c, chats: widget.chats),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            Consumer<ConversacionEstado>(
              builder: (context, e, _) => PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: gris),
                onSelected: (v) {
                  if (v == 'fijados') _verFijados();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'fijados', enabled: e.fijados.isNotEmpty, child: Text('📌  Mensajes fijados (${e.fijados.length})')),
                ],
              ),
            ),
          ],
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
        ),
        body: DecoratedBox(
          decoration: decoracionFondoChat,
          child: Consumer<ConversacionEstado>(
            builder: (context, e, _) {
              return Column(
                children: [
                  if (e.fijados.isNotEmpty) _BarraFijado(fijado: e.fijados.last, total: e.fijados.length, alTocar: _verFijados),
                  Expanded(child: _lista(e, api, c)),
                  _Caja(
                    controlador: _texto,
                    foco: _foco,
                    hayTexto: _hayTexto,
                    respondiendo: e.respondiendo,
                    alCancelarRespuesta: e.cancelarRespuesta,
                    alEnviar: _enviar,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _lista(ConversacionEstado e, Api api, Conversacion c) {
    if (e.cargando) return const Center(child: CircularProgressIndicator());
    if (e.error != null && e.mensajes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(e.error!, textAlign: TextAlign.center, style: const TextStyle(color: gris)),
            TextButton(onPressed: e.cargar, child: const Text('Reintentar')),
          ],
        ),
      );
    }
    if (e.mensajes.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No hay mensajes aún. ¡Escribe el primero!', textAlign: TextAlign.center, style: TextStyle(color: gris, fontSize: 14)),
        ),
      );
    }
    final filas = _filas(e.mensajes);
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      itemCount: filas.length + (e.cargandoAnteriores ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= filas.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final f = filas[i];
        if (f is DateTime) return _Separador(texto: separadorDeDia(f));
        if (f is _NoLeidos) return _BandaNoLeidos(cuantos: f.cuantos);
        final m = f as Mensaje;
        final burbuja = Burbuja(
          mensaje: m,
          api: api,
          esGrupo: c.esGrupo,
          alReintentar: e.reintentar,
          alMantener: _menu,
          alTocarReaccion: _reaccionar,
        );
        if (m.esProvisional || m.esSistema || m.esEliminado) return burbuja;
        return _DeslizarParaResponder(key: ValueKey('m${m.id}'), alResponder: () => _responder(m), child: burbuja);
      },
    );
  }

  /// Mensajes, separadores de día y la banda de no leídos, del más nuevo al más viejo (la lista va al revés).
  List<Object> _filas(List<Mensaje> mensajes) {
    final filas = <Object>[];
    final nuevos = _leidoAlAbrir > 0 ? mensajes.where((m) => m.id > _leidoAlAbrir && !m.esMio && !m.esProvisional).length : 0;
    var bandaPuesta = false;
    for (var i = mensajes.length - 1; i >= 0; i--) {
      final m = mensajes[i];
      filas.add(m);
      final anterior = i > 0 ? mensajes[i - 1] : null;
      // La banda va justo encima del primer mensaje que no había leído.
      if (!bandaPuesta && nuevos > 0 && m.id > _leidoAlAbrir && !m.esProvisional && (anterior == null || anterior.id <= _leidoAlAbrir)) {
        filas.add(_NoLeidos(nuevos));
        bandaPuesta = true;
      }
      if (anterior == null || !mismoDia(anterior.fecha, m.fecha)) {
        filas.add(m.fecha);
      }
    }
    return filas;
  }
}

/// «RRHH · ● En línea», «escribiendo…» en verde, «Notas personales» en «Tú» o el subtítulo del grupo.
class _Subtitulo extends StatelessWidget {
  const _Subtitulo({required this.conversacion, required this.chats});

  final Conversacion conversacion;
  final ChatsEstado chats;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    const estilo = TextStyle(fontSize: 12, color: gris2);
    final quien = chats.escribiendoEn(c.id);
    if (quien != null) {
      return Text(c.esGrupo ? '$quien está escribiendo…' : 'escribiendo…',
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFF16A34A), fontWeight: FontWeight.w600));
    }
    if (c.esPropia) return const Text('Notas personales', style: estilo);
    if (c.esGrupo) return Text(c.subtitulo.isEmpty ? 'Grupo corporativo' : c.subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
    final enLinea = c.enLinea || chats.enLinea.contains(c.otroUsuarioId);
    return Row(
      children: [
        if (c.subtitulo.isNotEmpty) Flexible(child: Text('${c.subtitulo} · ', maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo)),
        Container(width: 7, height: 7, decoration: BoxDecoration(color: enLinea ? verdeEnLinea : gris2, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(enLinea ? 'En línea' : 'Desconectado', style: estilo.copyWith(color: enLinea ? const Color(0xFF16A34A) : gris2)),
      ],
    );
  }
}

/// Deslizar un mensaje hacia la derecha lo responde, como en WhatsApp y Telegram.
class _DeslizarParaResponder extends StatefulWidget {
  const _DeslizarParaResponder({super.key, required this.alResponder, required this.child});

  final VoidCallback alResponder;
  final Widget child;

  @override
  State<_DeslizarParaResponder> createState() => _DeslizarParaResponderState();
}

class _DeslizarParaResponderState extends State<_DeslizarParaResponder> {
  static const _umbral = 64.0;
  double _dx = 0;
  bool _avisado = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _umbral * 1.4));
        if (_dx >= _umbral && !_avisado) {
          // Un toque en la mano al pasar el punto: ya responde.
          _avisado = true;
          HapticFeedback.lightImpact();
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= _umbral) widget.alResponder();
        setState(() {
          _dx = 0;
          _avisado = false;
        });
      },
      onHorizontalDragCancel: () => setState(() => _dx = 0),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 8)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Opacity(
                opacity: (_dx / _umbral).clamp(0.0, 1.0),
                // El indicador azul de la web (`chat-swipe-indicator-left`).
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: pastillaInicio,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: const Icon(Icons.reply_rounded, size: 18, color: Colors.white),
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _BarraFijado extends StatelessWidget {
  const _BarraFijado({required this.fijado, required this.total, required this.alTocar});

  final MensajeFijado fijado;
  final int total;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: azulPrimario, width: 3), bottom: BorderSide(color: borde)),
          ),
          child: Row(
            children: [
              const Text('📌', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(total > 1 ? 'Mensaje fijado · $total' : 'Mensaje fijado',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: azulPrimario)),
                    Text(sinFormato(fijado.texto), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: tinta2)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «Hoy», «Ayer», «2 de octubre»: la pastilla gris de la web.
class _Separador extends StatelessWidget {
  const _Separador({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borde),
        ),
        child: Text(texto, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: tinta2)),
      ),
    );
  }
}

/// La banda de la web donde empieza lo no leído: una franja gris con «N mensajes no leídos» en blanco.
class _BandaNoLeidos extends StatelessWidget {
  const _BandaNoLeidos({required this.cuantos});

  final int cuantos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: const Color(0x3394A3B8), borderRadius: BorderRadius.circular(4)),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(cuantos == 1 ? '1 mensaje no leído' : '$cuantos mensajes no leídos',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tinta2)),
      ),
    );
  }
}

/// La caja de escribir: una pastilla blanca flotante con la caja de texto y el botón azul de enviar, como la web.
class _Caja extends StatelessWidget {
  const _Caja({
    required this.controlador,
    required this.foco,
    required this.hayTexto,
    required this.respondiendo,
    required this.alCancelarRespuesta,
    required this.alEnviar,
  });

  final TextEditingController controlador;
  final FocusNode foco;
  final bool hayTexto;
  final Mensaje? respondiendo;
  final VoidCallback alCancelarRespuesta;
  final VoidCallback alEnviar;

  @override
  Widget build(BuildContext context) {
    final r = respondiendo;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: borde),
            boxShadow: sombraSuave,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (r != null)
                Container(
                  margin: const EdgeInsets.fromLTRB(10, 8, 6, 0),
                  padding: const EdgeInsets.fromLTRB(10, 6, 2, 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: const Border(left: BorderSide(color: azulPrimario, width: 3)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Respondiendo a ${r.esMio ? 'ti' : r.autorNombre}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: azulPrimario)),
                            Text(sinFormato(r.resumen), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: tinta2)),
                          ],
                        ),
                      ),
                      IconButton(tooltip: 'Cancelar', icon: const Icon(Icons.close_rounded, size: 20, color: gris), onPressed: alCancelarRespuesta),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 6, 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controlador,
                        focusNode: foco,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        style: const TextStyle(fontSize: 15, color: tinta),
                        decoration: const InputDecoration(
                          hintText: 'Escribe un mensaje...',
                          hintStyle: TextStyle(color: gris2, fontSize: 15),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Material(
                        color: hayTexto ? azulPrimario : const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: hayTexto ? alEnviar : null,
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(Icons.send_rounded, color: Colors.white, size: 20, semanticLabel: 'Enviar'),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
