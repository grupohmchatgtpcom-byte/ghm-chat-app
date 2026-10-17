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

/// Una conversación: sus mensajes (los anteriores al llegar arriba), los
/// separadores de día, el fijado arriba y la caja para escribir. Mantener
/// pulsado un mensaje abre su menú; deslizarlo a la derecha lo responde.
class ConversacionPantalla extends StatefulWidget {
  const ConversacionPantalla({super.key, required this.conversacion, required this.chats});

  final Conversacion conversacion;

  /// El sondeo de la lista también trae los mensajes de este chat.
  final ChatsEstado chats;

  @override
  State<ConversacionPantalla> createState() => _ConversacionPantallaState();
}

class _ConversacionPantallaState extends State<ConversacionPantalla> {
  late final ConversacionEstado _estado;
  final _texto = TextEditingController();
  final _foco = FocusNode();
  final _scroll = ScrollController();
  bool _hayTexto = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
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

  Future<void> _menu(Mensaje m) async {
    await mostrarMenuMensaje(
      context,
      mensaje: m,
      estado: _estado,
      puedeBorrar: context.read<AppEstado>().arranque?.administrar ?? false,
      destinos: widget.chats.conversaciones,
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
              child: Text('Mensajes fijados', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            for (final f in fijados)
              ListTile(
                leading: const Icon(Icons.push_pin, color: azulGhm),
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
          title: Row(
            children: [
              Avatar(id: c.id, titulo: c.titulo, radio: 18, icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ListenableBuilder(
                      listenable: widget.chats,
                      builder: (context, _) {
                        final quien = widget.chats.escribiendoEn(c.id);
                        if (quien != null) {
                          return Text(c.esGrupo ? '$quien está escribiendo…' : 'escribiendo…',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFFBBF7D0)));
                        }
                        final enLinea = !c.esGrupo && (widget.chats.enLinea.contains(c.otroUsuarioId));
                        final sub = c.esPropia ? 'Notas personales' : (c.esGrupo ? c.subtitulo : (enLinea ? 'En línea' : c.subtitulo));
                        return Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70));
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        body: Consumer<ConversacionEstado>(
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
    );
  }

  Widget _lista(ConversacionEstado e, Api api, Conversacion c) {
    if (e.cargando) return const Center(child: CircularProgressIndicator());
    if (e.error != null && e.mensajes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(e.error!, textAlign: TextAlign.center),
            TextButton(onPressed: e.cargar, child: const Text('Reintentar')),
          ],
        ),
      );
    }
    final filas = _filas(e.mensajes);
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: filas.length + (e.cargandoAnteriores ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= filas.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final f = filas[i];
        if (f is DateTime) return _Separador(texto: separadorDeDia(f));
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

  /// Mensajes y separadores de día, del más nuevo al más viejo (la lista va al revés).
  List<Object> _filas(List<Mensaje> mensajes) {
    final filas = <Object>[];
    for (var i = mensajes.length - 1; i >= 0; i--) {
      final m = mensajes[i];
      filas.add(m);
      final anterior = i > 0 ? mensajes[i - 1] : null;
      if (anterior == null || !mismoDia(anterior.fecha, m.fecha)) {
        filas.add(m.fecha);
      }
    }
    return filas;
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
                child: const CircleAvatar(radius: 14, backgroundColor: Colors.white, child: Icon(Icons.reply, size: 18, color: azulGhm)),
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
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: azulGhm, width: 3))),
          child: Row(
            children: [
              const Icon(Icons.push_pin, size: 18, color: azulGhm),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(total > 1 ? 'Mensaje fijado · $total' : 'Mensaje fijado',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: azulGhm)),
                    Text(sinFormato(fijado.texto), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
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

class _Separador extends StatelessWidget {
  const _Separador({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Text(texto, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
      ),
    );
  }
}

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
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (r != null)
              Container(
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: const Border(left: BorderSide(color: azulGhm, width: 3)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Respondiendo a ${r.esMio ? 'ti' : r.autorNombre}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: azulGhm)),
                          Text(sinFormato(r.resumen), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    ),
                    IconButton(tooltip: 'Cancelar', icon: const Icon(Icons.close, size: 20), onPressed: alCancelarRespuesta),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: controlador,
                      focusNode: foco,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      keyboardType: TextInputType.multiline,
                      decoration: const InputDecoration(hintText: 'Escribe un mensaje', border: InputBorder.none),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                FloatingActionButton.small(
                  heroTag: null,
                  onPressed: hayTexto ? alEnviar : null,
                  backgroundColor: hayTexto ? azulGhm : const Color(0xFFCBD5E1),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  child: const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
