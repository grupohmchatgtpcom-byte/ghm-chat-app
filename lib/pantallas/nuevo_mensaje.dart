import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/tema.dart';

/// «Nuevo mensaje»: las personas con las que se puede chatear, en línea
/// primero, y «Mis notas». Tocar a alguien abre (o crea) el chat privado.
/// Con [comoPestana] es la pestaña «Contactos» de abajo, como la PWA: sin
/// flecha de volver, y al abrir un chat la pestaña se queda donde estaba.
class NuevoMensajePantalla extends StatefulWidget {
  const NuevoMensajePantalla({
    super.key,
    required this.chats,
    required this.miId,
    required this.puedeCrearPrivado,
    required this.alAbrir,
    this.comoPestana = false,
    this.alNuevoGrupo,
  });

  final ChatsEstado chats;
  final int miId;

  /// Abre «Nuevo grupo» (el lápiz de la lista, como Telegram); null = el rol no crea grupos o es la pestaña.
  final VoidCallback? alNuevoGrupo;

  /// `chat.create_private` del rol: sin él solo quedan «Mis notas».
  final bool puedeCrearPrivado;
  final void Function(Conversacion c) alAbrir;
  final bool comoPestana;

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
    if (!widget.comoPestana) Navigator.of(context).pop();
    widget.alAbrir(c);
  }

  @override
  Widget build(BuildContext context) {
    final cuerpo = Column(
      children: [
        if (widget.comoPestana)
          Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Contactos', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: pal.tinta)),
            ),
          ),
        if (_abriendo) const LinearProgressIndicator(minHeight: 2),
        if (widget.puedeCrearPrivado)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Container(
              height: 44,
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Text('🔍', style: TextStyle(fontSize: 15)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      style: TextStyle(fontSize: 14, color: pal.tinta),
                      decoration: InputDecoration(
                        hintText: 'Buscar persona...',
                        hintStyle: TextStyle(color: pal.gris2, fontSize: 14),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      onChanged: _alEscribir,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.alNuevoGrupo != null)
          ListTile(
            leading: CircleAvatar(radius: 21, backgroundColor: pal.tgAzul, foregroundColor: Colors.white, child: const Icon(Icons.group_add_rounded, size: 21)),
            title: Text('Nuevo grupo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tgAzulTexto)),
            onTap: widget.alNuevoGrupo,
          ),
        ListTile(
          leading: const CircleAvatar(radius: 21, backgroundColor: azulGhm, foregroundColor: Colors.white, child: Icon(Icons.bookmark, size: 20)),
          title: Text('Mis notas', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tinta)),
          subtitle: Text('Un chat solo para ti', style: TextStyle(fontSize: 12.5, color: pal.gris)),
          onTap: () => _abrir(widget.miId, 'Tú · Notas personales'),
        ),
        const Divider(height: 1),
        Expanded(child: _lista()),
      ],
    );
    if (widget.comoPestana) {
      return TemaDelChat(child: Scaffold(backgroundColor: pal.fondo, body: SafeArea(bottom: false, child: cuerpo)));
    }
    return TemaDelChat(
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(title: const Text('Nuevo mensaje'), bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider())),
        body: cuerpo,
      ),
    );
  }

  Widget _lista() {
    if (!widget.puedeCrearPrivado) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Tu rol no puede iniciar chats privados.', textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(Colors.black54))),
        ),
      );
    }
    if (_cargando && _contactos.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, textAlign: TextAlign.center));
    if (_contactos.isEmpty) return Center(child: Text('Nadie con ese nombre.', style: TextStyle(color: pal.oscuro(Colors.black54))));
    return ListView.builder(
      itemCount: _contactos.length,
      itemBuilder: (context, i) {
        final p = _contactos[i];
        final id = aInt(p['id']);
        final nombre = aTexto(p['nombre_display']).trim();
        final cargo = aTexto(p['cargo']);
        final enLinea = aBool(p['en_linea']);
        return ListTile(
          leading: Avatar(id: id, titulo: nombre, radio: 21, enLinea: enLinea, usuarioId: id),
          title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tinta)),
          subtitle: Text(enLinea ? 'En línea' : cargo,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: enLinea ? pal.oscuro(Color(0xFF16A34A)) : pal.gris)),
          onTap: () => _abrir(id, nombre),
        );
      },
    );
  }
}
