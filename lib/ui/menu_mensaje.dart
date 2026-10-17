import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../estado/conversacion_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/mensaje.dart';
import '../pantallas/reenviar.dart';
import 'texto_con_formato.dart';

/// La barra rápida de reacciones, la misma de la web.
const reaccionesRapidas = ['👍', '❤️', '✅', '❗', '🔥', '😂', '🙏'];

/// El menú de un mensaje (pulsación larga): reacciones arriba y, debajo,
/// responder, reenviar, copiar, fijar y —si el rol administra el chat— borrar.
Future<void> mostrarMenuMensaje(
  BuildContext context, {
  required Mensaje mensaje,
  required ConversacionEstado estado,
  required bool puedeBorrar,
  required List<Conversacion> destinos,
}) async {
  final m = mensaje;
  if (m.esProvisional || m.esSistema || m.esEliminado) return;
  final mensajero = ScaffoldMessenger.of(context);
  final navegador = Navigator.of(context);
  void avisar(String? error, [String? bien]) {
    if (error != null) {
      mensajero.showSnackBar(SnackBar(content: Text(error)));
    } else if (bien != null) {
      mensajero.showSnackBar(SnackBar(content: Text(bien), duration: const Duration(seconds: 2)));
    }
  }

  final mia = m.reacciones.where((r) => r.esMio).map((r) => r.emoji).firstOrNull;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // Con `isScrollControlled` la hoja crece lo que necesite, y con el
    // desplazamiento cabe aunque el teléfono sea pequeño o esté acostado
    // (sin eso se cortaba por abajo: lo vio la prueba en 800×600).
    isScrollControlled: true,
    builder: (hoja) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (final e in reaccionesRapidas)
                  InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () async {
                      Navigator.pop(hoja);
                      avisar(await estado.reaccionar(m, e));
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: mia == e ? const Color(0xFFDBEAFE) : null,
                        shape: BoxShape.circle,
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 26)),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.reply),
            title: const Text('Responder'),
            onTap: () {
              Navigator.pop(hoja);
              estado.responderA(m);
            },
          ),
          ListTile(
            leading: const Icon(Icons.shortcut),
            title: const Text('Reenviar'),
            onTap: () {
              Navigator.pop(hoja);
              navegador.push(MaterialPageRoute<void>(
                builder: (_) => ReenviarPantalla(
                  conversaciones: destinos,
                  alReenviar: (ids) => estado.reenviar(m, ids),
                ),
              ));
            },
          ),
          if (m.tipo != 'accion')
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copiar'),
              onTap: () async {
                Navigator.pop(hoja);
                await Clipboard.setData(ClipboardData(text: sinFormato(m.resumen)));
                avisar(null, 'Copiado');
              },
            ),
          ListTile(
            leading: Icon(m.fijado ? Icons.push_pin_outlined : Icons.push_pin),
            title: Text(m.fijado ? 'Desfijar' : 'Fijar'),
            onTap: () async {
              Navigator.pop(hoja);
              avisar(await estado.fijar(m));
            },
          ),
          if (puedeBorrar)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
              title: const Text('Eliminar para todos', style: TextStyle(color: Color(0xFFB91C1C))),
              onTap: () async {
                Navigator.pop(hoja);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('¿Eliminar este mensaje?'),
                    content: const Text('Se borra para todos los del chat.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Eliminar')),
                    ],
                  ),
                );
                if (ok == true) avisar(await estado.eliminar(m));
              },
            ),
        ],
        ),
      ),
    ),
  );
}
