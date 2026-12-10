import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';
import '../ui/compartir_contenido.dart';
import '../ui/imagen_chat.dart';

/// Las fotos del chat a pantalla completa, con zoom de dos dedos. Se pasa de una a otra deslizando, empezando por la
/// tocada, como en la web (el visor recorre las fotos de la conversación).
class VisorFoto extends StatefulWidget {
  const VisorFoto({super.key, required this.fotos, this.inicial = 0, required this.api, this.archivos});

  /// Las fotos y su pie (el comentario que llevaba cada una).
  final List<({Adjunto adjunto, String pie, String autor})> fotos;
  final int inicial;
  final Api api;
  final Archivos? archivos;

  @override
  State<VisorFoto> createState() => _VisorFotoState();
}

class _VisorFotoState extends State<VisorFoto> {
  late final PageController _paginas = PageController(initialPage: widget.inicial);
  late int _actual = widget.inicial;

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fotos[_actual];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(f.autor.isEmpty ? f.adjunto.nombre : f.autor,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: Colors.white)),
            if (widget.fotos.length > 1)
              Text('${_actual + 1} de ${widget.fotos.length}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('visor_foto_compartir'),
            tooltip: 'Compartir imagen',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => CompartirContenido.compartirAdjunto(context, widget.archivos, f.adjunto, texto: f.pie),
          ),
        ],
      ),
      body: Stack(
        children: [
          PageView.builder(
            controller: _paginas,
            itemCount: widget.fotos.length,
            onPageChanged: (i) => setState(() => _actual = i),
            itemBuilder: (context, i) => InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: ImagenChat(adjunto: widget.fotos[i].adjunto, api: widget.api, archivos: widget.archivos, fit: BoxFit.contain),
              ),
            ),
          ),
          if (f.pie.trim().isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
                color: const Color(0x99000000),
                child: Text(f.pie, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.35)),
              ),
            ),
        ],
      ),
    );
  }
}
