import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import '../ui/avatar.dart';
import '../ui/tema.dart';

/// «Nuevo mensaje»: las personas con las que se puede chatear, en línea
/// primero, y «Mis notas». Tocar a alguien abre (o crea) el chat privado.
class NuevoMensajePantalla extends StatefulWidget {
  const NuevoMensajePantalla({super.key, required this.chats, required this.miId, required this.puedeCrearPrivado, required this.alAbrir});

  final ChatsEstado chats;
  final int miId;

  /// `chat.create_private` del rol: sin él solo quedan «Mis notas».
  final bool puedeCrearPrivado;
  final void Function(Conversacion c) alAbrir;

  @override
  State<NuevoMensajePantalla> createState() => _NuevoMensajePantallaState();
}

class _NuevoMensajePantallaState extends State<NuevoMensajePantalla> {
  List<Map<String, dynamic>> _contactos = [];
  bool _cargando = true;
  bool _abriendo = false;
  String? _error;
  String _busqueda = '';
  Timer? _espera;

  @override
  void initState() {
    super.initState();
    if (widget.puedeCrearPrivado) {
      _buscar();
    } else {
      _cargando = false;
    }
  }

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _buscar() async {
    setState(() => _cargando = true);
    try {
      final lista = await widget.chats.contactos(_busqueda);
      lista.sort((a, b) {
        final enLinea = (aBool(b['en_linea']) ? 1 : 0) - (aBool(a['en_linea']) ? 1 : 0);
        if (enLinea != 0) return enLinea;
        return aTexto(a['nombre_display']).toLowerCase().compareTo(aTexto(b['nombre_display']).toLowerCase());
      });
      if (!mounted) return;
      setState(() {
        _contactos = lista;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _error = e.mensaje);
    }
    if (mounted) setState(() => _cargando = false);
  }

  void _alEscribir(String v) {
    _busqueda = v;
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _buscar);
  }

  Future<void> _abrir(int usuarioId, String nombre) async {
    if (_abriendo) return;
    setState(() => _abriendo = true);
    final (c, error) = await widget.chats.iniciarCon(usuarioId, nombre);
    if (!mounted) return;
    setState(() => _abriendo = false);
    if (c == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? 'No se pudo abrir el chat.')));
      return;
    }
    Navigator.of(context).pop();
    widget.alAbrir(c);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo mensaje')),
      body: Column(
        children: [
          if (_abriendo) const LinearProgressIndicator(minHeight: 2),
          if (widget.puedeCrearPrivado)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar persona', isDense: true),
                onChanged: _alEscribir,
              ),
            ),
          ListTile(
            leading: const CircleAvatar(backgroundColor: azulGhm, foregroundColor: Colors.white, child: Icon(Icons.bookmark)),
            title: const Text('Mis notas', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Un chat solo para ti'),
            onTap: () => _abrir(widget.miId, 'Tú · Notas personales'),
          ),
          const Divider(height: 1),
          Expanded(child: _lista()),
        ],
      ),
    );
  }

  Widget _lista() {
    if (!widget.puedeCrearPrivado) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Tu rol no puede iniciar chats privados.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black54)),
        ),
      );
    }
    if (_cargando && _contactos.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, textAlign: TextAlign.center));
    if (_contactos.isEmpty) return const Center(child: Text('Nadie con ese nombre.', style: TextStyle(color: Colors.black54)));
    return ListView.builder(
      itemCount: _contactos.length,
      itemBuilder: (context, i) {
        final p = _contactos[i];
        final id = aInt(p['id']);
        final nombre = aTexto(p['nombre_display']).trim();
        final cargo = aTexto(p['cargo']);
        final enLinea = aBool(p['en_linea']);
        return ListTile(
          leading: Avatar(id: id, titulo: nombre, radio: 22, enLinea: enLinea),
          title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(enLinea ? 'En línea' : cargo, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: enLinea ? const Color(0xFF16A34A) : Colors.black54)),
          onTap: () => _abrir(id, nombre),
        );
      },
    );
  }
}
