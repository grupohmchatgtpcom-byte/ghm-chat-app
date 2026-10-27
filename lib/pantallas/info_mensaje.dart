import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/conversacion_estado.dart';
import '../modelos/mensaje.dart';
import '../ui/avatar.dart';
import '../ui/fechas.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import '../ui/apariencia.dart';

/// «Info. del mensaje» (20 oct 2026 en la web): arriba el mensaje —autor, fecha y su adjunto con el tamaño— y debajo
/// quién lo vio y quién no (`ajax/info_mensaje`). No hay hora de lectura: «visto» es haber leído hasta ahí. A quien
/// ya salió del grupo se le marca. Un mensaje que aún se está enviando no se pregunta.
Future<void> mostrarInfoMensaje(BuildContext context, {required Mensaje mensaje, required ConversacionEstado estado}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (hoja) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, scroll) => _InfoMensaje(mensaje: mensaje, estado: estado, scroll: scroll),
    ),
  );
}

class _InfoMensaje extends StatefulWidget {
  const _InfoMensaje({required this.mensaje, required this.estado, required this.scroll});

  final Mensaje mensaje;
  final ConversacionEstado estado;
  final ScrollController scroll;

  @override
  State<_InfoMensaje> createState() => _InfoMensajeState();
}

class _InfoMensajeState extends State<_InfoMensaje> {
  InfoMensaje? _info;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.mensaje.esProvisional) _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final i = await widget.estado.info(widget.mensaje);
      if (mounted) setState(() => _info = i);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.mensaje;
    final adj = m.adjunto;
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('Info. del mensaje', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.esMio ? 'Tú' : (m.autorCargo.isEmpty ? m.autorNombre : '${m.autorNombre} · ${m.autorCargo}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta2),
                    ),
                  ),
                  Text('${separadorDeDia(m.fecha)} · ${horaDeBurbuja(m.fecha)}', style: TextStyle(fontSize: 12, color: pal.gris)),
                ],
              ),
              const SizedBox(height: 6),
              Text(sinFormato(m.resumen), maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: pal.tinta2, height: 1.35)),
              if (adj != null && adj.nombre.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text([adj.nombre, adj.tamanioLegible].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12, color: pal.gris)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (m.esProvisional)
          Text('Todavía se está enviando.', style: TextStyle(color: pal.gris))
        else if (_error != null) ...[
          Text(_error!, style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
          Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _cargar, child: const Text('Reintentar'))),
        ] else if (_info == null)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
        else ...[
          _Lista(titulo: 'Visto por', icono: '✓✓', personas: _info!.vistos, vacia: 'Nadie lo ha visto todavía.'),
          const SizedBox(height: 16),
          _Lista(titulo: 'Sin ver', icono: '✓', personas: _info!.sinVer, vacia: 'Ya lo vieron todos.'),
        ],
      ],
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista({required this.titulo, required this.icono, required this.personas, required this.vacia});

  final String titulo;
  final String icono;
  final List<PersonaVista> personas;
  final String vacia;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$icono  $titulo ${personas.length}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.2, color: pal.oscuro(icono == '✓✓' ? checkLeido : pal.gris))),
        const SizedBox(height: 6),
        if (personas.isEmpty) Text(vacia, style: TextStyle(fontSize: 13, color: pal.gris2)),
        for (final p in personas)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Avatar(id: p.id, titulo: p.nombre, radio: 16, usuarioId: p.id),
                const SizedBox(width: 10),
                Expanded(child: Text(p.nombre, style: TextStyle(fontSize: 14, color: pal.tinta))),
                if (p.retirado)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: pal.claro(Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(999)),
                    child: Text('ya no está en el grupo', style: TextStyle(fontSize: 11, color: pal.gris)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
