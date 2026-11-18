import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../modelos/mensaje.dart';
import 'editor_foto.dart';
import '../ui/apariencia.dart';

/// Lo elegido para mandar: una foto o un video del teléfono.
class Elegido {
  Elegido({required this.ruta, required this.nombre, required this.mime});

  String ruta;
  final String nombre;
  final String mime;
  String pie = '';
  int? ancho;
  int? alto;

  bool get esVideo => mime.startsWith('video/');
}

/// Antes de mandar fotos y videos, como la vista previa de la web (`enviarMediaPreview`): se ven a pantalla completa,
/// cada una con su comentario, la foto se puede editar (✏️) y se quita la que sobre. «Enviar» devuelve lo que hay que
/// subir, en orden; cerrar no manda nada.
class EnviarMediaPantalla extends StatefulWidget {
  const EnviarMediaPantalla({super.key, required this.elegidos, required this.destino});

  final List<Elegido> elegidos;

  /// A quién va («Ana Pérez», el nombre del grupo).
  final String destino;

  @override
  State<EnviarMediaPantalla> createState() => _EnviarMediaPantallaState();
}

class _EnviarMediaPantallaState extends State<EnviarMediaPantalla> {
  late final List<Elegido> _items = List.of(widget.elegidos);
  final _paginas = PageController();
  final _pie = TextEditingController();
  int _actual = 0;
  bool _editando = false;

  @override
  void initState() {
    super.initState();
    // El pie que ya trae la primera (el texto que vino con lo compartido desde otra app, 18 nov 2026).
    if (_items.isNotEmpty) _pie.text = _items.first.pie;
    _medir();
  }

  /// Las medidas de cada foto, para que su burbuja reserve el hueco justo mientras sube. Las de la galería ya las traen
  /// (18 nov 2026: con 200 fotos, abrir cada archivo otra vez tardaba).
  Future<void> _medir() async {
    for (final e in List.of(_items).where((x) => !x.esVideo && (x.ancho == null || x.alto == null))) {
      if (!mounted) return;
      await _medirUna(e);
    }
  }

  static Future<void> _medirUna(Elegido e) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(e.ruta);
      final d = await ui.ImageDescriptor.encoded(buffer);
      e
        ..ancho = d.width
        ..alto = d.height;
      d.dispose();
      buffer.dispose();
    } catch (_) {
      // Sin medidas, la burbuja usa 4:3 hasta que el servidor mande las suyas.
    }
  }

  @override
  void dispose() {
    _paginas.dispose();
    _pie.dispose();
    super.dispose();
  }

  void _guardarPie() {
    if (_actual < _items.length) _items[_actual].pie = _pie.text.trim();
  }

  void _irA(int i) {
    _guardarPie();
    setState(() => _actual = i);
    _pie.text = _items[i].pie;
  }

  Future<void> _editar() async {
    final e = _items[_actual];
    if (e.esVideo || _editando) return;
    setState(() => _editando = true);
    final ruta = await editarFoto(context, e.ruta);
    if (ruta != null) {
      e.ruta = ruta;
      await _medirUna(e);
      // La foto cambió: que se vuelva a leer del disco y no de la memoria.
      imageCache.evict(FileImage(File(ruta)));
    }
    if (mounted) setState(() => _editando = false);
  }

  void _quitar() {
    if (_items.length <= 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _items.removeAt(_actual);
      if (_actual >= _items.length) _actual = _items.length - 1;
      _pie.text = _items[_actual].pie;
    });
  }

  void _enviar() {
    _guardarPie();
    Navigator.of(context).pop([
      for (final e in _items)
        EnvioArchivo(ruta: e.ruta, nombre: e.nombre, mime: e.mime, pie: e.pie, ancho: e.ancho, alto: e.alto),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final e = _items[_actual];
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(_items.length > 1 ? '${_actual + 1} de ${_items.length}' : (e.esVideo ? 'Video' : 'Foto'),
            style: const TextStyle(fontSize: 16, color: Colors.white)),
        actions: [
          if (!e.esVideo)
            IconButton(
              tooltip: 'Editar',
              onPressed: _editando ? null : _editar,
              icon: _editando
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.edit_rounded),
            ),
          IconButton(tooltip: _items.length > 1 ? 'Quitar esta' : 'Descartar', onPressed: _quitar, icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _paginas,
              itemCount: _items.length,
              onPageChanged: _irA,
              itemBuilder: (context, i) {
                final x = _items[i];
                if (x.esVideo) return _VistaVideo(key: ValueKey(x.ruta), ruta: x.ruta, activo: i == _actual);
                return InteractiveViewer(
                  maxScale: 4,
                  child: Center(child: Image.file(File(x.ruta), key: ValueKey(x.ruta), fit: BoxFit.contain)),
                );
              },
            ),
          ),
          if (_items.length > 1)
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                itemCount: _items.length,
                separatorBuilder: (context, i) => const SizedBox(width: 6),
                itemBuilder: (context, i) {
                  final x = _items[i];
                  return GestureDetector(
                    onTap: () => _paginas.animateToPage(i, duration: const Duration(milliseconds: 220), curve: Curves.easeOut),
                    child: Container(
                      width: 52,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: i == _actual ? pal.azulPrimario : Colors.white24, width: 2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: x.esVideo
                          ? const ColoredBox(color: Color(0xFF1E293B), child: Icon(Icons.videocam_rounded, color: Colors.white70))
                          : Image.file(File(x.ruta), fit: BoxFit.cover, cacheWidth: 120),
                    ),
                  );
                },
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(color: const Color(0xFF1E293B), borderRadius: BorderRadius.circular(24)),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: TextField(
                        controller: _pie,
                        minLines: 1,
                        maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(color: Colors.white, fontSize: 15),
                        decoration: const InputDecoration(
                          hintText: 'Añade un comentario...',
                          hintStyle: TextStyle(color: Colors.white54),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.destino, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
                      const SizedBox(height: 4),
                      Material(
                        color: pal.azulPrimario,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _enviar,
                          child: const SizedBox(width: 50, height: 50, child: Icon(Icons.send_rounded, color: Colors.white, semanticLabel: 'Enviar')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un video elegido: su primer cuadro y el botón para verlo antes de mandarlo.
class _VistaVideo extends StatefulWidget {
  const _VistaVideo({super.key, required this.ruta, required this.activo});

  final String ruta;
  final bool activo;

  @override
  State<_VistaVideo> createState() => _VistaVideoState();
}

class _VistaVideoState extends State<_VistaVideo> {
  late final VideoPlayerController _v = VideoPlayerController.file(File(widget.ruta));
  bool _listo = false;

  @override
  void initState() {
    super.initState();
    _v.initialize().then((_) {
      if (mounted) setState(() => _listo = true);
    }, onError: (Object _) {});
    _v.addListener(_alCambiar);
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(_VistaVideo viejo) {
    super.didUpdateWidget(viejo);
    if (!widget.activo && _v.value.isPlaying) _v.pause();
  }

  @override
  void dispose() {
    _v.removeListener(_alCambiar);
    _v.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_listo) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return GestureDetector(
      onTap: () => _v.value.isPlaying ? _v.pause() : _v.play(),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(child: AspectRatio(aspectRatio: _v.value.aspectRatio, child: VideoPlayer(_v))),
          if (!_v.value.isPlaying)
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
            ),
        ],
      ),
    );
  }
}
