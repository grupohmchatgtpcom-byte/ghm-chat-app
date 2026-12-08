import 'package:flutter/material.dart';

import '../estado/chats_estado.dart';
import '../modelos/carpeta.dart';
import '../modelos/conversacion.dart';
import 'apariencia.dart';

void _avisar(ScaffoldMessengerState m, String? error) {
  if (error != null) m.showSnackBar(SnackBar(content: Text(error)));
}

/// El menú de un chat de la lista (pulsación larga), como el «••» de la web:
/// fijar, archivar, silenciar, carpetas y quitar.
Future<void> mostrarMenuChat(
  BuildContext context, {
  required ChatsEstado chats,
  required Conversacion conversacion,
  required bool puedeAdministrar,
  Carpeta? carpetaAbierta,
}) async {
  final c = conversacion;
  final mensajero = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (hoja) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            if (c.noLeidos > 0)
              ListTile(
                key: const ValueKey('menu_chat_marcar_leido'),
                leading: const Icon(Icons.done_all_rounded),
                title: const Text('Marcar como leído'),
                onTap: () async {
                  Navigator.pop(hoja);
                  final res = await chats.marcarLeidos(convIds: [c.id]);
                  _avisar(mensajero, res.error);
                },
              ),
            ListTile(
              leading: Icon(c.favorito ? Icons.push_pin_outlined : Icons.push_pin),
              title: Text(c.favorito ? 'Desfijar' : 'Fijar arriba'),
              onTap: () async {
                Navigator.pop(hoja);
                _avisar(mensajero, await chats.preferencia(c, 'favorito', valor: !c.favorito));
              },
            ),
            ListTile(
              leading: Icon(c.archivado ? Icons.unarchive_outlined : Icons.archive_outlined),
              title: Text(c.archivado ? 'Desarchivar' : 'Archivar'),
              onTap: () async {
                Navigator.pop(hoja);
                _avisar(mensajero, await chats.preferencia(c, 'archivado', valor: !c.archivado));
              },
            ),
            ListTile(
              leading: Icon(c.silenciado ? Icons.volume_up_outlined : Icons.volume_off_outlined),
              title: Text(c.silenciado ? 'Quitar el silencio' : 'Silenciar'),
              subtitle: c.silenciado ? null : const Text('Sin avisos de este chat (las menciones sí avisan)'),
              onTap: () async {
                Navigator.pop(hoja);
                _avisar(mensajero, await chats.preferencia(c, c.silenciado ? 'des-silenciar' : 'silenciar'));
              },
            ),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Carpetas…'),
              onTap: () {
                Navigator.pop(hoja);
                mostrarHojaCarpetas(context, chats: chats, conversacion: c);
              },
            ),
            if (carpetaAbierta != null)
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text('Quitar de «${carpetaAbierta.nombre}»'),
                onTap: () async {
                  Navigator.pop(hoja);
                  _avisar(mensajero, await chats.carpeta('quitar', carpetaId: carpetaAbierta.id, convs: [c.id]));
                },
              ),
            if (!c.esGrupo || puedeAdministrar)
              ListTile(
                leading: Icon(Icons.delete_outline, color: pal.oscuro(Color(0xFFB91C1C))),
                title: Text(c.esGrupo ? 'Eliminar el grupo para todos' : 'Quitar de mi lista',
                    style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
                onTap: () async {
                  Navigator.pop(hoja);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text(c.esGrupo ? '¿Eliminar «${c.titulo}» para todos?' : '¿Quitar «${c.titulo}» de tu lista?'),
                      content: Text(c.esGrupo
                          ? 'El grupo desaparece para todos sus miembros.'
                          : 'Solo sale de TU lista; vuelve si alguien te escribe.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                        FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(c.esGrupo ? 'Eliminar' : 'Quitar')),
                      ],
                    ),
                  );
                  if (ok == true) _avisar(mensajero, await chats.preferencia(c, 'eliminar'));
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// «Añadir a carpeta»: cada carpeta con su ✓ si el chat ya está, y «Nueva
/// carpeta» con el chat dentro.
Future<void> mostrarHojaCarpetas(BuildContext context, {required ChatsEstado chats, required Conversacion conversacion}) async {
  final mensajero = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (hoja) => ListenableBuilder(
      listenable: chats,
      builder: (_, __) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Carpetas', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              for (final f in chats.carpetas)
                CheckboxListTile(
                  value: f.convs.contains(conversacion.id),
                  secondary: Text(f.icono, style: const TextStyle(fontSize: 22)),
                  title: Text(f.nombre),
                  onChanged: (v) async {
                    _avisar(mensajero, await chats.carpeta(v == true ? 'agregar' : 'quitar', carpetaId: f.id, convs: [conversacion.id]));
                  },
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Nueva carpeta'),
                onTap: () {
                  Navigator.pop(hoja);
                  editarCarpeta(context, chats: chats, convs: [conversacion.id]);
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Crear (sin [carpeta]) o editar una carpeta: nombre y emoji.
Future<void> editarCarpeta(BuildContext context, {required ChatsEstado chats, Carpeta? carpeta, List<int> convs = const []}) async {
  final mensajero = ScaffoldMessenger.of(context);
  final nombre = TextEditingController(text: carpeta?.nombre ?? '');
  var icono = carpeta?.icono ?? emojisDeCarpeta.first;
  final guardar = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (context, setDialogo) => AlertDialog(
        title: Text(carpeta == null ? 'Nueva carpeta' : 'Editar carpeta'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombre,
              autofocus: true,
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final e in emojisDeCarpeta)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setDialogo(() => icono = e),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: icono == e ? pal.claro(Color(0xFFDBEAFE)) : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 22)),
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Guardar')),
        ],
      ),
    ),
  );
  final texto = nombre.text.trim();
  nombre.dispose();
  if (guardar != true) return;
  if (texto.isEmpty) {
    mensajero.showSnackBar(const SnackBar(content: Text('La carpeta necesita un nombre.')));
    return;
  }
  _avisar(
    mensajero,
    carpeta == null
        ? await chats.carpeta('crear', nombre: texto, icono: icono, convs: convs)
        : await chats.carpeta('editar', carpetaId: carpeta.id, nombre: texto, icono: icono),
  );
}
