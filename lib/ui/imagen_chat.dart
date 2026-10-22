import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';
import 'tema.dart';

/// Una foto del chat. Si ya está en el teléfono (la recién mandada, o una que ya se vio) se pinta al instante; si no, se
/// baja una vez con el token y se guarda ([Archivos]): no gasta datos cada vez que se abre el chat y se ve sin señal.
/// Se decodifica al tamaño en que se pinta, no al de la foto: un chat con cien fotos no se come la memoria.
class ImagenChat extends StatefulWidget {
  const ImagenChat({super.key, required this.adjunto, required this.api, this.archivos, this.ancho, this.fit = BoxFit.cover});

  final Adjunto adjunto;
  final Api api;

  /// Sin él (las pruebas), la foto se pide a la red como antes.
  final Archivos? archivos;

  /// El ancho en que se pinta, para decodificarla a esa medida. Null = a su tamaño (el visor).
  final double? ancho;
  final BoxFit fit;

  @override
  State<ImagenChat> createState() => _ImagenChatState();
}

class _ImagenChatState extends State<ImagenChat> {
  File? _archivo;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(ImagenChat viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.adjunto.id != widget.adjunto.id || viejo.adjunto.rutaLocal != widget.adjunto.rutaLocal) {
      _archivo = null;
      _fallo = false;
      _cargar();
    }
  }

  void _cargar() {
    final a = widget.archivos;
    if (a == null) return;
    final ya = a.yaGuardado(widget.adjunto);
    if (ya != null) {
      _archivo = ya;
      return;
    }
    if (widget.adjunto.id <= 0) return;
    a.obtener(widget.adjunto).then((f) {
      if (mounted) setState(() => _archivo = f);
    }, onError: (Object _) {
      if (mounted) setState(() => _fallo = true);
    });
  }

  Widget _caja({Widget? hijo}) => Container(color: const Color(0xFFE2E8F0), alignment: Alignment.center, child: hijo);

  Widget get _rota => GestureDetector(
        onTap: () {
          setState(() => _fallo = false);
          _cargar();
        },
        child: _caja(hijo: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, color: gris2),
            SizedBox(height: 4),
            Text('Toca para reintentar', style: TextStyle(fontSize: 11.5, color: gris)),
          ],
        )),
      );

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final ancho = widget.ancho;
    final decodificar = ancho == null ? null : (ancho * dpr).round();
    if (widget.archivos == null) {
      return Image.network(
        widget.api.urlArchivo(widget.adjunto.id),
        headers: widget.api.cabeceras,
        fit: widget.fit,
        cacheWidth: decodificar,
        loadingBuilder: (context, hijo, progreso) => progreso == null ? hijo : _caja(),
        errorBuilder: (context, error, pila) => _caja(hijo: const Icon(Icons.broken_image_outlined, color: gris2)),
      );
    }
    final f = _archivo;
    if (f != null) {
      return Image.file(
        f,
        fit: widget.fit,
        cacheWidth: decodificar,
        gaplessPlayback: true,
        errorBuilder: (context, error, pila) => _rota,
      );
    }
    if (_fallo) return _rota;
    return _caja(hijo: const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: gris2)));
  }
}
