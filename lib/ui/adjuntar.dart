import 'package:flutter/material.dart';

import 'tema.dart';

/// Qué se quiere mandar desde 📎.
enum QueAdjuntar { galeria, camara, video, documento, audio, contacto }

/// La hoja de 📎, como el menú de adjuntar de la web: Fotos y videos, Cámara, Grabar video, Documento, Audio y Contacto,
/// cada uno con su color.
Future<QueAdjuntar?> elegirQueAdjuntar(BuildContext context) {
  return showModalBottomSheet<QueAdjuntar>(
    context: context,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (hoja) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          runSpacing: 18,
          children: [
            for (final o in _opciones)
              _Opcion(icono: o.$1, texto: o.$2, color: o.$3, alTocar: () => Navigator.of(hoja).pop(o.$4)),
          ],
        ),
      ),
    ),
  );
}

const _opciones = <(IconData, String, Color, QueAdjuntar)>[
  (Icons.photo_library_rounded, 'Fotos y videos', Color(0xFF0EA5E9), QueAdjuntar.galeria),
  (Icons.photo_camera_rounded, 'Cámara', Color(0xFFEC4899), QueAdjuntar.camara),
  (Icons.videocam_rounded, 'Grabar video', Color(0xFFEF4444), QueAdjuntar.video),
  (Icons.description_rounded, 'Documento', Color(0xFFA855F7), QueAdjuntar.documento),
  (Icons.headphones_rounded, 'Audio', Color(0xFFF97316), QueAdjuntar.audio),
  (Icons.person_rounded, 'Contacto', Color(0xFF06B6D4), QueAdjuntar.contacto),
];

class _Opcion extends StatelessWidget {
  const _Opcion({required this.icono, required this.texto, required this.color, required this.alTocar});

  final IconData icono;
  final String texto;
  final Color color;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(icono, color: color, size: 27),
              ),
              const SizedBox(height: 7),
              Text(texto, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tinta2)),
            ],
          ),
        ),
      ),
    );
  }
}
