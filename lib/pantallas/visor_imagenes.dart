import 'package:flutter/material.dart';

import '../ui/compartir_contenido.dart';

/// Abre [imagenes] a pantalla completa, empezando por [inicial]. Con [titulos], cada una dice el suyo (el check-in
/// diario: «Pregunta: respuesta»).
Future<void> verImagenes(BuildContext context, List<ImageProvider> imagenes, {int inicial = 0, String titulo = '', List<String>? titulos}) {
  if (imagenes.isEmpty) return Future<void>.value();
  final i = inicial < 0 ? 0 : (inicial >= imagenes.length ? imagenes.length - 1 : inicial);
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => VisorImagenes(imagenes: imagenes, inicial: i, titulo: titulo, titulos: titulos)),
  );
}

/// Fotos que no son adjuntos del chat (las de una observación, un comentario, una marca de asistencia o el
/// comprobante de un cobro), a pantalla completa con zoom de dos dedos, como el visor del chat.
class VisorImagenes extends StatefulWidget {
  const VisorImagenes({super.key, required this.imagenes, this.inicial = 0, this.titulo = '', this.titulos});

  final List<ImageProvider> imagenes;
  final int inicial;
  final String titulo;

  /// El título de cada una, si cada una lleva el suyo.
  final List<String>? titulos;

  @override
  State<VisorImagenes> createState() => _VisorImagenesState();
}

class _VisorImagenesState extends State<VisorImagenes> {
  late final PageController _paginas = PageController(initialPage: widget.inicial);
  late int _actual = widget.inicial;
  final Map<int, TransformationController> _zooms = {};
  Offset? _dobleToquePos;

  TransformationController _ctrlDe(int i) => _zooms.putIfAbsent(i, TransformationController.new);

  void _alternarZoom(int i, Size tamano) {
    final ctrl = _ctrlDe(i);
    final escala = ctrl.value.getMaxScaleOnAxis();
    if (escala > 1.05) {
      ctrl.value = Matrix4.identity();
      return;
    }
    const factor = 2.5;
    final p = _dobleToquePos ?? Offset(tamano.width / 2, tamano.height / 2);
    final dx = (p.dx - p.dx * factor).clamp(-tamano.width * (factor - 1), 0.0);
    final dy = (p.dy - p.dy * factor).clamp(-tamano.height * (factor - 1), 0.0);
    ctrl.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0, 1)
      ..scaleByDouble(factor, factor, 1, 1);
  }

  @override
  void dispose() {
    for (final c in _zooms.values) {
      c.dispose();
    }
    _paginas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.imagenes.length;
    final propios = widget.titulos;
    final titulo = propios != null && _actual < propios.length && propios[_actual].isNotEmpty ? propios[_actual] : widget.titulo;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo.isEmpty ? 'Foto' : titulo,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: Colors.white)),
            if (n > 1) Text('${_actual + 1} de $n', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('visor_img_compartir'),
            tooltip: 'Compartir imagen',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => CompartirContenido.compartirImagenProvider(
              context,
              widget.imagenes[_actual],
              nombre: titulo.isEmpty ? 'imagen_${_actual + 1}.png' : '$titulo.png',
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, limites) => PageView.builder(
          controller: _paginas,
          itemCount: n,
          onPageChanged: (i) {
            final prev = _zooms[_actual];
            if (prev != null && prev.value.getMaxScaleOnAxis() > 1.05) {
              prev.value = Matrix4.identity();
            }
            setState(() => _actual = i);
          },
          itemBuilder: (context, i) => GestureDetector(
            onDoubleTapDown: (d) => _dobleToquePos = d.localPosition,
            onDoubleTap: () => _alternarZoom(i, limites.biggest),
            child: InteractiveViewer(
              transformationController: _ctrlDe(i),
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: Image(
                  image: widget.imagenes[i],
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progreso) =>
                      progreso == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
                  errorBuilder: (context, error, pila) => const Padding(
                    padding: EdgeInsets.all(30),
                    child: Text('No se pudo cargar la foto.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 15)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
