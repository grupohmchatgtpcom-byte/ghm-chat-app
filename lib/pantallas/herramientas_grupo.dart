import 'package:flutter/material.dart';

import '../estado/chats_estado.dart';
import '../modelos/detalle_chat.dart';
import '../ui/apariencia.dart';

/// Las herramientas de un grupo (Configurar grupo → Herramientas de la web): se marcan las que salen en su ⊞ y al
/// guardar el grupo recibe el aviso de cómo quedaron. Lo puede hacer su dueño, quien administra grupos o el Admin.
class HerramientasGrupoPantalla extends StatefulWidget {
  const HerramientasGrupoPantalla({super.key, required this.chats, required this.conv, required this.actuales});

  final ChatsEstado chats;
  final int conv;
  final List<String> actuales;

  @override
  State<HerramientasGrupoPantalla> createState() => _HerramientasGrupoPantallaState();
}

class _HerramientasGrupoPantallaState extends State<HerramientasGrupoPantalla> {
  late final Set<String> _marcadas = {...widget.actuales};
  bool _guardando = false;

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    final claves = [for (final h in herramientasDeGrupo) if (_marcadas.contains(h.$1)) h.$1];
    final error = await widget.chats.herramientasDelGrupo(widget.conv, claves);
    if (!mounted) return;
    setState(() => _guardando = false);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('Herramientas del grupo'),
        actions: [
          TextButton(onPressed: _guardando ? null : _guardar, child: _guardando ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Guardar')),
        ],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text('Salen en el ⊞ del grupo a quien tenga el permiso de cada una.', style: TextStyle(color: pal.gris, fontSize: 13)),
          ),
          Container(
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final h in herramientasDeGrupo)
                    CheckboxListTile(
                      value: _marcadas.contains(h.$1),
                      onChanged: (v) => setState(() => v == true ? _marcadas.add(h.$1) : _marcadas.remove(h.$1)),
                      secondary: Text(h.$2, style: const TextStyle(fontSize: 22)),
                      title: Text(h.$3, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                      activeColor: pal.azulPrimario,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
