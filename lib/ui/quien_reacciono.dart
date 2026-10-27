import 'package:flutter/material.dart';

import '../modelos/mensaje.dart';
import 'avatar.dart';
import 'apariencia.dart';

/// Quién puso cada reacción (mantener una reacción, como Telegram en la web): arriba «Todas» y una pastilla por emoji
/// con su número, y debajo las personas con el emoji que puso cada una. Los nombres vienen con el mensaje
/// (`reacciones[].usuario_nombre`): no hay que preguntar nada.
Future<void> mostrarQuienReacciono(BuildContext context, Mensaje m) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    isScrollControlled: true,
    builder: (hoja) => _QuienReacciono(reacciones: m.reacciones),
  );
}

class _QuienReacciono extends StatefulWidget {
  const _QuienReacciono({required this.reacciones});

  final List<Reaccion> reacciones;

  @override
  State<_QuienReacciono> createState() => _QuienReaccionoState();
}

class _QuienReaccionoState extends State<_QuienReacciono> {
  String? _filtro;

  @override
  Widget build(BuildContext context) {
    final cuentas = <String, int>{};
    for (final r in widget.reacciones) {
      cuentas[r.emoji] = (cuentas[r.emoji] ?? 0) + 1;
    }
    final lista = widget.reacciones.where((r) => _filtro == null || r.emoji == _filtro).toList()
      ..sort((a, b) => a.esMio == b.esMio ? a.usuarioNombre.toLowerCase().compareTo(b.usuarioNombre.toLowerCase()) : (a.esMio ? -1 : 1));
    Widget pastilla(String? emoji, String texto) {
      final elegida = _filtro == emoji;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(texto),
          selected: elegida,
          showCheckmark: false,
          selectedColor: const Color(0xFFDBEAFE),
          backgroundColor: pal.superficie,
          side: BorderSide(color: elegida ? pal.azulPrimario : pal.borde),
          onSelected: (_) => setState(() => _filtro = emoji),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text('Reacciones', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  pastilla(null, 'Todas ${widget.reacciones.length}'),
                  for (final c in cuentas.entries) pastilla(c.key, '${c.key} ${c.value}'),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: lista.length,
                itemBuilder: (context, i) {
                  final r = lista[i];
                  return ListTile(
                    leading: Avatar(id: r.usuarioId, titulo: r.usuarioNombre, radio: 18, usuarioId: r.usuarioId),
                    title: Text(r.esMio ? 'Tú' : r.usuarioNombre.trim(), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                    trailing: Text(r.emoji, style: const TextStyle(fontSize: 22)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
