import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../api/fotos.dart';
import '../modelos/fichas.dart';
import '../pantallas/editor_foto.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'camara.dart';

/// Lo que se eligió en la hoja de la foto: una foto nueva (ya recortada) o quitar la que hay.
enum AccionFoto { nueva, quitar }

/// La hoja de «Establecer foto» (26 oct 2026), para la de perfil y la de un grupo: galería o cámara, y el recorte
/// redondo como Telegram. Con [puedeQuitar], también «Quitar foto». null si se cerró sin elegir nada.
Future<({AccionFoto accion, File? archivo})?> elegirFotoRedonda(BuildContext context, {bool puedeQuitar = false}) async {
  final opcion = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (hoja) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Elegir de la galería'), onTap: () => Navigator.pop(hoja, 'galeria')),
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar una foto'), onTap: () => Navigator.pop(hoja, 'camara')),
          if (puedeQuitar)
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: pal.oscuro(Color(0xFFB91C1C))),
              title: Text('Quitar foto', style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
              onTap: () => Navigator.pop(hoja, 'quitar'),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (opcion == null || !context.mounted) return null;
  if (opcion == 'quitar') return (accion: AccionFoto.quitar, archivo: null);
  final XFile? x;
  try {
    x = await pedirFoto(context, opcion == 'camara' ? ImageSource.camera : ImageSource.gallery, frontal: true, lado: 2000, calidad: 92);
  } catch (_) {
    if (context.mounted) avisoDeFoto(context, 'No se pudo abrir la ${opcion == 'camara' ? 'cámara' : 'galería'}.');
    return null;
  }
  if (x == null || !context.mounted) return null;
  final recortada = await recortarFotoDePerfil(context, x.path);
  if (recortada == null) return null;
  return (accion: AccionFoto.nueva, archivo: File(recortada));
}

/// Las fotos de perfil de alguien, de la más nueva a la más vieja, en el visor (deslizar para ver las anteriores,
/// como Telegram). Si el usuario no tiene historial en `media`/`usuario_fotos_perfil` (p. ej. usa foto biométrica de
/// colaborador), abre [fotoFallback] o la del mapa [FotosDeGente].
Future<void> verFotosDePerfil(BuildContext context, Api api, int usuarioId, String nombre, {String? fotoFallback}) async {
  List<FotoDePerfil> fotos = const [];
  ApiError? error;
  try {
    fotos = await ServicioFotos(api).historial(usuarioId);
  } on ApiError catch (e) {
    error = e;
  }
  if (!context.mounted) return;
  if (fotos.isEmpty) {
    final fb = (fotoFallback != null && fotoFallback.isNotEmpty) ? fotoFallback : (FotosDeGente.instancia.de(usuarioId) ?? '');
    if (fb.isNotEmpty) {
      await verImagenes(context, [_imagenDe(fb, api: api)], titulo: nombre);
    } else if (error != null) {
      avisoDeFoto(context, error.mensaje);
    }
    return;
  }
  await verImagenes(
    context,
    [for (final f in fotos) _imagenDe(f.foto, api: api)],
    titulo: nombre,
  );
}

/// Una foto de perfil o de grupo para el visor: la del teléfono si ya se bajó, si no de la red (con cabeceras si requiere token).
ImageProvider _imagenDe(String ruta, {Api? api}) {
  final f = CacheFotos.yaBajada(ruta);
  return f != null ? FileImage(f) : NetworkImage(urlDelSitio(ruta), headers: api?.cabeceras);
}

/// La foto de un grupo, en grande.
Future<void> verFotoDeGrupo(BuildContext context, String ruta, String titulo, {Api? api}) =>
    verImagenes(context, [_imagenDe(ruta, api: api)], titulo: titulo);

void avisoDeFoto(BuildContext context, String texto) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto)));
}

/// El botón redondo de cámara que va sobre el borde de un avatar grande (Telegram), con su aro del color del fondo.
class BotonCamara extends StatelessWidget {
  const BotonCamara({super.key, required this.alTocar, this.lado = 34, this.aro = Colors.white});

  final VoidCallback alTocar;
  final double lado;
  final Color aro;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Cambiar la foto',
      child: Material(
        color: pal.azulPrimario,
        shape: CircleBorder(side: BorderSide(color: aro, width: 3)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alTocar,
          child: SizedBox(width: lado, height: lado, child: Icon(Icons.photo_camera_rounded, size: lado * 0.5, color: Colors.white)),
        ),
      ),
    );
  }
}
