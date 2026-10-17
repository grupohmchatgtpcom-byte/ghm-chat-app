import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/mensaje.dart';
import '../ui/avatar.dart';
import '../ui/burbuja.dart';
import '../ui/fechas.dart';
import '../ui/tema.dart';

/// Una conversación: sus mensajes (los anteriores al llegar arriba), los
/// separadores de día y la caja para escribir.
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
        body: Column(
          children: [
            Expanded(
              child: Consumer<ConversacionEstado>(
                builder: (context, e, _) {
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
                      return Burbuja(mensaje: f as Mensaje, api: api, esGrupo: c.esGrupo, alReintentar: e.reintentar);
                    },
                  );
                },
              ),
            ),
            _Caja(controlador: _texto, hayTexto: _hayTexto, alEnviar: _enviar),
          ],
        ),
      ),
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
  const _Caja({required this.controlador, required this.hayTexto, required this.alEnviar});

  final TextEditingController controlador;
  final bool hayTexto;
  final VoidCallback alEnviar;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: controlador,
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
      ),
    );
  }
}
