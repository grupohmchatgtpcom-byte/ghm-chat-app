import 'package:flutter/material.dart';

import 'apariencia.dart';

/// Qué se quiere mandar desde 📎.
enum QueAdjuntar { galeria, camara, video, documento, audio, contacto }

/// La hoja de 📎, como el menú de adjuntar de la web: Fotos y videos, Cámara, Grabar video, Documento, Audio y Contacto,
/// cada uno con su color.
Future<QueAdjuntar?> elegirQueAdjuntar(BuildContext context) {
  return showModalBottomSheet<QueAdjuntar>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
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

/// Los colores de Telegram para adjuntar (`key_chat_attach*Background`): galería azul, audio rojo, contacto amarillo.
const _opciones = <(IconData, String, Color, QueAdjuntar)>[
  (Icons.photo_library_rounded, 'Galería', Color(0xFF459DF5), QueAdjuntar.galeria),
  (Icons.photo_camera_rounded, 'Cámara', Color(0xFF3FA9EF), QueAdjuntar.camara),
  (Icons.videocam_rounded, 'Video', Color(0xFFE8743B), QueAdjuntar.video),
  (Icons.insert_drive_file_rounded, 'Archivo', Color(0xFF5AA8EF), QueAdjuntar.documento),
  (Icons.headphones_rounded, 'Música', Color(0xFFEB6060), QueAdjuntar.audio),
  (Icons.person_rounded, 'Contacto', Color(0xFFF2C04B), QueAdjuntar.contacto),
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
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(icono, color: Colors.white, size: 27),
              ),
              const SizedBox(height: 7),
              Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: pal.tgMensaje)),
            ],
          ),
        ),
      ),
    );
  }
}
