import 'package:flutter/material.dart';

/// Una foto del chat a pantalla completa, con zoom de dos dedos.
class VisorFoto extends StatelessWidget {
  const VisorFoto({super.key, required this.url, required this.cabeceras, required this.titulo});

  final String url;
  final Map<String, String> cabeceras;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
      ),
      body: Center(
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.network(
            url,
            headers: cabeceras,
            loadingBuilder: (context, child, progreso) =>
                progreso == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
            errorBuilder: (context, error, stack) =>
                const Text('No se pudo cargar la foto.', style: TextStyle(color: Colors.white70)),
          ),
        ),
      ),
    );
  }
}
