import 'package:flutter/material.dart';

import '../modelos/conversacion.dart';
import '../ui/avatar.dart';

/// Reenviar un mensaje a varios chats a la vez, con buscador (como la web).
class ReenviarPantalla extends StatefulWidget {
  const ReenviarPantalla({super.key, required this.conversaciones, required this.alReenviar});

  final List<Conversacion> conversaciones;

  /// Devuelve null si salió bien, o el motivo.
  final Future<String?> Function(List<int> destinos) alReenviar;

  @override
  State<ReenviarPantalla> createState() => _ReenviarPantallaState();
}

class _ReenviarPantallaState extends State<ReenviarPantalla> {
  final _elegidos = <int>{};
  String _busqueda = '';
  bool _enviando = false;

  Future<void> _reenviar() async {
    setState(() => _enviando = true);
    final error = await widget.alReenviar(_elegidos.toList());
    if (!mounted) return;
    setState(() => _enviando = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(_elegidos.length == 1 ? 'Reenviado.' : 'Reenviado a ${_elegidos.length} chats.')),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final q = _busqueda.trim().toLowerCase();
    final lista = widget.conversaciones.where((c) => !c.archivado && (q.isEmpty || c.titulo.toLowerCase().contains(q))).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Reenviar a…')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar chat', isDense: true),
              onChanged: (v) => setState(() => _busqueda = v),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final c in lista)
                  CheckboxListTile(
                    value: _elegidos.contains(c.id),
                    onChanged: _enviando
                        ? null
                        : (v) => setState(() => v == true ? _elegidos.add(c.id) : _elegidos.remove(c.id)),
                    secondary: Avatar(id: c.id, titulo: c.titulo, radio: 20, icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null), foto: c.esPropia ? null : c.foto, usuarioId: c.esGrupo || c.esPropia ? null : c.otroUsuarioId),
                    title: Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(c.esGrupo ? 'Grupo' : (c.esPropia ? 'Tus notas' : 'Privado'), style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _elegidos.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _enviando ? null : _reenviar,
              icon: _enviando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send),
              label: Text('Reenviar (${_elegidos.length})'),
            ),
    );
  }
}
