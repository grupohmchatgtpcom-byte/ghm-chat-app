import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';

/// Un video del chat a pantalla completa. Se baja una vez con el token (con su barra) y suena desde el teléfono: así se
/// puede adelantar sin esperar a la red y la segunda vez abre al instante. Tocar la pantalla pausa y sigue.
class VideoPantalla extends StatefulWidget {
  const VideoPantalla({super.key, required this.adjunto, required this.archivos, this.titulo = ''});

  final Adjunto adjunto;
  final Archivos archivos;
  final String titulo;

  @override
  State<VideoPantalla> createState() => _VideoPantallaState();
}

class _VideoPantallaState extends State<VideoPantalla> {
  VideoPlayerController? _video;
  double _bajado = 0;
  String? _error;
  bool _controles = true;
  Timer? _ocultar;

  @override
  void initState() {
    super.initState();
    _abrir();
  }

  Future<void> _abrir() async {
    setState(() {
      _error = null;
      _bajado = 0;
    });
    try {
      final File f = await widget.archivos.obtener(widget.adjunto, alProgreso: (p) {
        if (mounted) setState(() => _bajado = p);
      });
      if (!mounted) return;
      final v = VideoPlayerController.file(f);
      await v.initialize();
      if (!mounted) {
        await v.dispose();
        return;
      }
      v.addListener(_alCambiar);
      setState(() => _video = v);
      await v.play();
      _programarOcultar();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}: el video no se pudo bajar.' : e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = 'Este video no se puede reproducir en el teléfono.');
    }
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _programarOcultar() {
    _ocultar?.cancel();
    _ocultar = Timer(const Duration(seconds: 3), () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _controles = false);
    });
  }

  void _tocar() {
    final v = _video;
    if (v == null) return;
    if (!_controles) {
      setState(() => _controles = true);
      _programarOcultar();
      return;
    }
    if (v.value.isPlaying) {
      v.pause();
    } else {
      if (v.value.position >= v.value.duration) v.seekTo(Duration.zero);
      v.play();
      _programarOcultar();
    }
  }

  @override
  void dispose() {
    _ocultar?.cancel();
    _video?.removeListener(_alCambiar);
    _video?.dispose();
    super.dispose();
  }

  String _hora(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final v = _video;
    Widget cuerpo;
    if (_error != null) {
      cuerpo = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          TextButton(onPressed: _abrir, child: const Text('Reintentar')),
        ],
      );
    } else if (v == null || !v.value.isInitialized) {
      cuerpo = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 54,
            height: 54,
            child: CircularProgressIndicator(value: _bajado > 0 && _bajado < 1 ? _bajado : null, color: Colors.white, strokeWidth: 3),
          ),
          const SizedBox(height: 12),
          Text(_bajado > 0 && _bajado < 1 ? 'Bajando el video… ${(_bajado * 100).round()} %' : 'Abriendo el video…',
              style: const TextStyle(color: Colors.white70)),
        ],
      );
    } else {
      cuerpo = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tocar,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(child: AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v))),
            AnimatedOpacity(
              opacity: _controles || !v.value.isPlaying ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Container(
                width: 66,
                height: 66,
                decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
                child: Icon(v.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 40),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedOpacity(
                opacity: _controles || !v.value.isPlaying ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Container(
                  color: const Color(0x66000000),
                  padding: EdgeInsets.fromLTRB(14, 8, 14, 10 + MediaQuery.paddingOf(context).bottom),
                  child: Row(
                    children: [
                      Text(_hora(v.value.position), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
                      const SizedBox(width: 10),
                      Expanded(
                        child: VideoProgressIndicator(
                          v,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white38, backgroundColor: Colors.white24),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(_hora(v.value.duration), style: const TextStyle(color: Colors.white, fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()])),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(widget.titulo.isEmpty ? widget.adjunto.nombre : widget.titulo,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: Colors.white)),
      ),
      body: Center(child: cuerpo),
    );
  }
}
