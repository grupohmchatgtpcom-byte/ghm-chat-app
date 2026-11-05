import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../pantallas/visor_imagenes.dart';
import 'camara.dart';
import 'ficha_comun.dart';

/// Tomar o elegir fotos para un paso: las que ya hay, y la cámara y la galería con su tope. [lista] es de quien la usa:
/// aquí solo se le añade y se le quita, y [alCambiar] le avisa para que repinte.
class ZonaFotos extends StatelessWidget {
  const ZonaFotos({
    super.key,
    required this.clave,
    required this.titulo,
    required this.lista,
    required this.max,
    required this.alCambiar,
    this.ocupado = false,
  });

  /// La clave del botón de la cámara: `camara-$clave`.
  final String clave;

  /// El título del visor al ampliar una foto.
  final String titulo;
  final List<File> lista;
  final int max;
  final VoidCallback alCambiar;
  final bool ocupado;

  Future<void> _tomar(BuildContext context, ImageSource origen) async {
    final libres = max - lista.length;
    if (libres <= 0) {
      avisoCorto(context, 'Son hasta $max fotos.');
      return;
    }
    try {
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
        xs = x == null ? const [] : [x];
      } else if (libres == 1) {
        // Para una sola, la galería de una: la de varias deja marcar más y el resto se perdería sin avisar.
        final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
        xs = x == null ? const [] : [x];
      } else {
        xs = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 72, limit: libres);
      }
      if (!context.mounted || xs.isEmpty) return;
      lista.addAll(xs.take(libres).map((x) => File(x.path)));
      alCambiar();
    } on PlatformException {
      if (context.mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lista.isNotEmpty)
          SizedBox(
            height: 86,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < lista.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Stack(
                      children: [
                        GestureDetector(
                          onTap: () => verImagenes(context, [for (final f in lista) FileImage(f)], inicial: i, titulo: titulo),
                          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(lista[i], width: 80, height: 80, fit: BoxFit.cover)),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: GestureDetector(
                            onTap: ocupado
                                ? null
                                : () {
                                    lista.removeAt(i);
                                    alCambiar();
                                  },
                            child: Container(
                              decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                              padding: const EdgeInsets.all(2),
                              child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: ValueKey('camara-$clave'),
                onPressed: ocupado || lista.length >= max ? null : () => _tomar(context, ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded),
                label: Text(lista.isEmpty ? 'Tomar foto' : (lista.length >= max ? 'Ya tienes $max' : 'Tomar otra')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ocupado || lista.length >= max ? null : () => _tomar(context, ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galería'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
