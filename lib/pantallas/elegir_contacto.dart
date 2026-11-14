import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/util.dart';
import '../ui/avatar.dart';
import '../ui/apariencia.dart';

/// Elegir a una persona, como el modal de compartir de la web: las personas del chat (sin uno mismo), buscando por
/// nombre. Tocar una pregunta y la devuelve (`id`, `nombre_display`, `cargo`, `correo`, `telefono`). Sirve para «Agregar
/// miembro» de un grupo ([titulo], [pregunta], [boton], y [quitar] los que ya están). Compartir un contacto en el chat
/// es, desde el 14 nov 2026, la pestaña Contacto de la hoja de 📎 (`ui/adjuntar_contacto.dart`).
class ElegirContactoPantalla extends StatefulWidget {
  const ElegirContactoPantalla({
    super.key,
    required this.chats,
    required this.destino,
    this.titulo = 'Compartir contacto',
    this.pregunta,
    this.boton = 'Compartir',
    this.quitar = const {},
  });

  final ChatsEstado chats;

  /// Dónde se va a compartir, para la pregunta.
  final String destino;
  final String titulo;

  /// El texto de la confirmación, con el nombre elegido. Sin él, el de compartir.
  final String Function(String nombre)? pregunta;
  final String boton;

  /// Los que no salen (los que ya están en el grupo).
  final Set<int> quitar;

  @override
  State<ElegirContactoPantalla> createState() => _ElegirContactoPantallaState();
}

class _ElegirContactoPantallaState extends State<ElegirContactoPantalla> {
  List<Map<String, dynamic>> _gente = [];
  bool _cargando = true;
  String? _error;
  Timer? _espera;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _buscar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _buscar() async {
    setState(() => _cargando = true);
    try {
      final lista = (await widget.chats.contactos(_q)).where((p) => !widget.quitar.contains(aInt(p['id']))).toList();
      lista.sort((a, b) => aTexto(a['nombre_display']).toLowerCase().compareTo(aTexto(b['nombre_display']).toLowerCase()));
      if (mounted) {
        setState(() {
          _gente = lista;
          _error = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _elegir(Map<String, dynamic> p) async {
    final nombre = aTexto(p['nombre_display']).trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(widget.pregunta == null ? '¿Compartir este contacto?' : widget.titulo),
        content: Text(widget.pregunta?.call(nombre) ?? 'Se manda la ficha de $nombre a ${widget.destino}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(widget.boton)),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(title: Text(widget.titulo), bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider())),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
              child: Row(
                children: [
                  const Text('🔍', style: TextStyle(fontSize: 15)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      autofocus: false,
                      style: TextStyle(fontSize: 14, color: pal.tinta),
                      decoration: InputDecoration(hintText: 'Buscar persona...', hintStyle: TextStyle(color: pal.gris2), border: InputBorder.none, isDense: true),
                      onChanged: (v) {
                        _q = v;
                        _espera?.cancel();
                        _espera = Timer(const Duration(milliseconds: 350), _buscar);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_cargando && _gente.isNotEmpty) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _lista()),
        ],
      ),
    );
  }

  Widget _lista() {
    if (_cargando && _gente.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
            TextButton(onPressed: _buscar, child: const Text('Reintentar')),
          ],
        ),
      );
    }
    if (_gente.isEmpty) return Center(child: Text('Nadie con ese nombre.', style: TextStyle(color: pal.gris)));
    return ListView.builder(
      itemCount: _gente.length,
      itemBuilder: (context, i) {
        final p = _gente[i];
        final nombre = aTexto(p['nombre_display']).trim();
        return ListTile(
          leading: Avatar(id: aInt(p['id']), titulo: nombre, radio: 21, foto: aTexto(p['foto']), usuarioId: aInt(p['id'])),
          title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tinta)),
          subtitle: Text(aTexto(p['cargo']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          onTap: () => _elegir(p),
        );
      },
    );
  }
}
