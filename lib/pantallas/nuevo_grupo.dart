import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/detalle_chat.dart';
import '../modelos/util.dart';
import '../api/fotos.dart';
import '../ui/apariencia.dart';
import '../ui/foto_de_perfil.dart';
import '../ui/avatar.dart';

/// «Nuevo grupo», en dos pasos como Telegram y la web (16 oct 2026): primero a quién se agrega (buscando, con las
/// elegidas arriba), después el nombre, la descripción y sus herramientas. Quien lo crea queda de dueño. Al crearlo
/// se abre el grupo.
class NuevoGrupoPantalla extends StatefulWidget {
  const NuevoGrupoPantalla({super.key, required this.chats, required this.alCrear});

  final ChatsEstado chats;
  final void Function(Conversacion c) alCrear;

  @override
  State<NuevoGrupoPantalla> createState() => _NuevoGrupoPantallaState();
}

class _NuevoGrupoPantallaState extends State<NuevoGrupoPantalla> {
  int _paso = 0;
  List<Map<String, dynamic>> _gente = [];
  final Map<int, Map<String, dynamic>> _elegidos = {};
  bool _cargando = true;
  String? _error;
  Timer? _espera;
  String _q = '';
  final _nombre = TextEditingController();
  final _descripcion = TextEditingController();
  final Set<String> _herramientas = {};
  bool _vistaRestringida = false;
  bool _creando = false;

  /// La foto elegida para el grupo (ya recortada); se sube en cuanto el grupo existe.
  File? _foto;

  @override
  void initState() {
    super.initState();
    _buscar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _nombre.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    setState(() => _cargando = true);
    try {
      final lista = await widget.chats.contactos(_q);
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

  void _alternar(Map<String, dynamic> p) {
    final id = aInt(p['id']);
    setState(() => _elegidos.containsKey(id) ? _elegidos.remove(id) : _elegidos[id] = p);
  }

  Future<void> _crear() async {
    if (_nombre.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ponle un nombre al grupo.')));
      return;
    }
    setState(() => _creando = true);
    final (c, error) = await widget.chats.crearGrupo(
      nombre: _nombre.text,
      descripcion: _descripcion.text,
      miembros: _elegidos.keys.toList(),
      herramientas: [for (final h in herramientasDeGrupo) if (_herramientas.contains(h.$1)) h.$1],
      vistaRestringida: _vistaRestringida,
    );
    if (!mounted) return;
    setState(() => _creando = false);
    if (c == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error ?? 'No se pudo crear el grupo.')));
      return;
    }
    final foto = _foto;
    if (foto != null) {
      // El grupo ya está creado: si la foto no sube, se puede poner después desde su información.
      final mensajero = ScaffoldMessenger.of(context);
      ServicioFotos(widget.chats.api).ponerDeGrupo(c.id, foto).then((_) => widget.chats.cargar()).catchError((Object _) {
        mensajero.showSnackBar(const SnackBar(content: Text('El grupo se creó, pero su foto no se pudo subir. Ponla desde su información.')));
      });
    }
    Navigator.of(context).pop();
    widget.alCrear(c);
  }

  // Las pantallas del chat salen con el modo (diurno o nocturno): sus barras, menús y diálogos también.
  @override
  Widget build(BuildContext context) => TemaDelChat(child: Builder(builder: _construir));

  Widget _construir(BuildContext context) {
    return PopScope(
      canPop: _paso == 0,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) setState(() => _paso = 0);
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_paso == 0 ? 'Agregar miembros' : 'Nuevo grupo'),
              Text(_paso == 0 ? '${_elegidos.length} elegidos' : '${_elegidos.length + 1} miembros contigo',
                  style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w500)),
            ],
          ),
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: pal.azulPrimario,
          foregroundColor: Colors.white,
          onPressed: _creando
              ? null
              : (_paso == 0
                  ? (_elegidos.isEmpty ? null : () => setState(() => _paso = 1))
                  : _crear),
          tooltip: _paso == 0 ? 'Siguiente' : 'Crear el grupo',
          child: _creando
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Icon(_paso == 0 ? Icons.arrow_forward_rounded : Icons.check_rounded),
        ),
        body: _paso == 0 ? _miembros() : _datos(),
      ),
    );
  }

  Widget _miembros() {
    return Column(
      children: [
        if (_elegidos.isNotEmpty)
          SizedBox(
            height: 82,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              children: [
                for (final p in _elegidos.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () => _alternar(p),
                      child: SizedBox(
                        width: 58,
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Avatar(id: aInt(p['id']), titulo: aTexto(p['nombre_display']), radio: 22, foto: aTexto(p['foto']), usuarioId: aInt(p['id'])),
                                Positioned(
                                  right: -3,
                                  bottom: -3,
                                  child: CircleAvatar(radius: 9, backgroundColor: pal.gris2, child: Icon(Icons.close_rounded, size: 12, color: Colors.white)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(aTexto(p['nombre_display']).split(' ').first,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: pal.tinta2)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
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
      padding: const EdgeInsets.only(bottom: 90),
      itemCount: _gente.length,
      itemBuilder: (context, i) {
        final p = _gente[i];
        final id = aInt(p['id']);
        final nombre = aTexto(p['nombre_display']).trim();
        final elegido = _elegidos.containsKey(id);
        return ListTile(
          onTap: () => _alternar(p),
          leading: Avatar(id: id, titulo: nombre, radio: 21, enLinea: aBool(p['en_linea']), foto: aTexto(p['foto']), usuarioId: id),
          title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tinta)),
          subtitle: Text(aTexto(p['cargo']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          trailing: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: elegido ? pal.azulPrimario : Colors.transparent,
              border: Border.all(color: elegido ? pal.azulPrimario : pal.gris2, width: 2),
            ),
            child: elegido ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
          ),
        );
      },
    );
  }

  Future<void> _elegirFoto() async {
    final r = await elegirFotoRedonda(context, puedeQuitar: _foto != null);
    if (r == null || !mounted) return;
    setState(() => _foto = r.accion == AccionFoto.quitar ? null : r.archivo);
  }

  Widget _datos() {
    final foto = _foto;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // La foto del grupo: la cámara en un círculo del color del tema; elegida, la foto recortada.
            Semantics(
              button: true,
              label: foto == null ? 'Poner foto al grupo' : 'Cambiar la foto del grupo',
              child: GestureDetector(
                onTap: _elegirFoto,
                child: Container(
                  width: 64,
                  height: 64,
                  margin: const EdgeInsets.only(right: 14, top: 2),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: pal.tgAzul),
                  clipBehavior: Clip.antiAlias,
                  child: foto == null
                      ? const Icon(Icons.add_a_photo_rounded, color: Colors.white, size: 26)
                      : Image.file(foto, fit: BoxFit.cover, width: 64, height: 64),
                ),
              ),
            ),
            Expanded(
              child: TextField(
                controller: _nombre,
                autofocus: true,
                maxLength: 150,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nombre del grupo', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _descripcion,
          minLines: 2,
          maxLines: 4,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Descripción (opcional)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
          clipBehavior: Clip.antiAlias,
          child: SwitchListTile(
            key: const ValueKey('nuevo_grupo_vista_restringida'),
            value: _vistaRestringida,
            onChanged: (v) => setState(() => _vistaRestringida = v),
            activeThumbColor: pal.azulPrimario,
            title: Text('🔒 Vista restringida de mensajes', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta, fontSize: 14)),
            subtitle: Text(
              'Los miembros solo verán sus propios mensajes, respuestas directas, menciones y fijados.',
              style: TextStyle(fontSize: 12, color: pal.gris),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text('HERRAMIENTAS DEL GRUPO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: pal.gris)),
        const SizedBox(height: 4),
        Text('Las que salen en su ⊞. Se pueden cambiar después.', style: TextStyle(fontSize: 12.5, color: pal.gris2)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final h in herramientasDeGrupo)
              FilterChip(
                label: Text('${h.$2} ${h.$3}'),
                selected: _herramientas.contains(h.$1),
                showCheckmark: false,
                selectedColor: const Color(0xFFDBEAFE),
                backgroundColor: pal.tarjeta,
                side: BorderSide(color: _herramientas.contains(h.$1) ? pal.azulPrimario : pal.borde),
                onSelected: (v) => setState(() => v ? _herramientas.add(h.$1) : _herramientas.remove(h.$1)),
              ),
          ],
        ),
      ],
    );
  }
}
