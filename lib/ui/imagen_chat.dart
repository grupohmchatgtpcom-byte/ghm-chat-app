import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';
import 'apariencia.dart';

/// Una foto del chat. Si ya está en el teléfono (la recién mandada, o una que ya se vio) se pinta al instante; si no, se
/// baja una vez con el token y se guarda ([Archivos]): no gasta datos cada vez que se abre el chat y se ve sin señal.
/// Se decodifica al tamaño en que se pinta, no al de la foto: un chat con cien fotos no se come la memoria.
///
/// Pintada pequeña (una burbuja, la cuadrícula de la info del chat) se baja la MINIATURA (24 oct 2026); el visor, a
/// pantalla completa, la original. Si una descarga falla se reintenta sola una vez antes de enseñar «Toca para
/// reintentar».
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
  bool _reintentada = false;
  Timer? _reintento;

  /// Pintada pequeña: basta la miniatura.
  bool get _mini => (widget.ancho ?? 9999) <= 320 && widget.adjunto.id > 0;

  @override
  void dispose() {
    _reintento?.cancel();
    super.dispose();
  }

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
    final ya = _mini ? a.yaGuardadaMini(widget.adjunto) : a.yaGuardado(widget.adjunto);
    if (ya != null) {
      _archivo = ya;
      return;
    }
    if (widget.adjunto.id <= 0) return;
    (_mini ? a.obtenerMini(widget.adjunto) : a.obtener(widget.adjunto)).then((f) {
      if (mounted) setState(() => _archivo = f);
    }, onError: (Object _) {
      if (!mounted) return;
      // Una vez sola, a los 2 s: casi siempre es un corte de un momento.
      if (!_reintentada) {
        _reintentada = true;
        _reintento = Timer(const Duration(seconds: 2), () {
          if (mounted) _cargar();
        });
        return;
      }
      setState(() => _fallo = true);
    });
  }

  Widget _caja({Widget? hijo}) => Container(color: pal.claro(Color(0xFFE2E8F0)), alignment: Alignment.center, child: hijo);

  Widget get _rota => GestureDetector(
        onTap: () {
          setState(() => _fallo = false);
          _cargar();
        },
        child: _caja(hijo: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, color: pal.gris2),
            SizedBox(height: 4),
            Text('Toca para reintentar', style: TextStyle(fontSize: 11.5, color: pal.gris)),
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
        errorBuilder: (context, error, pila) => _caja(hijo: Icon(Icons.broken_image_outlined, color: pal.gris2)),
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
    return _caja(hijo: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: pal.gris2)));
  }
}
