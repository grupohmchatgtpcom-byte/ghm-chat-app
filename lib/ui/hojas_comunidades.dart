import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/comunidad.dart';
import 'apariencia.dart';

/// Hoja inferior para crear (si [comunidad] es null) o editar una comunidad y sus subgrupos.
Future<void> editarComunidad(
  BuildContext context, {
  required ChatsEstado chats,
  Comunidad? comunidad,
}) async {
  final mensajero = ScaffoldMessenger.of(context);
  final ok = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: pal.tarjeta,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.9),
        child: _HojaEditarComunidad(chats: chats, comunidad: comunidad),
      ),
    ),
  );
  if (ok != null && ok.isNotEmpty) {
    mensajero.showSnackBar(SnackBar(content: Text(ok)));
  }
}

/// Menú contextual de una comunidad (solo para gestores: editar grupos/datos o eliminar).
Future<void> mostrarMenuComunidad(
  BuildContext context, {
  required ChatsEstado chats,
  required Comunidad comunidad,
  VoidCallback? alEliminar,
}) async {
  final mensajero = ScaffoldMessenger.of(context);
  final accion = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: pal.tarjeta,
    showDragHandle: true,
    builder: (hoja) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Text(comunidad.icono, style: const TextStyle(fontSize: 22)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    comunidad.nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.tinta),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Material(
            color: Colors.transparent,
            child: ListTile(
              key: const ValueKey('com_menu_editar'),
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Editar comunidad y grupos'),
              onTap: () => Navigator.pop(hoja, 'editar'),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: ListTile(
              key: const ValueKey('com_menu_eliminar'),
              leading: Icon(Icons.delete_outline_rounded, color: pal.oscuro(const Color(0xFFB91C1C))),
              title: Text('Eliminar comunidad', style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)))),
              subtitle: const Text('Sus subgrupos no se borran; vuelven a salir en la lista.'),
              onTap: () => Navigator.pop(hoja, 'eliminar'),
            ),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || accion == null) return;
  if (accion == 'editar') {
    await editarComunidad(context, chats: chats, comunidad: comunidad);
    return;
  }
  if (accion == 'eliminar') {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('¿Eliminar «${comunidad.nombre}»?'),
        content: const Text(
          'Se desactivará la comunidad y su canal de Avisos. Los subgrupos NO se eliminan y volverán a aparecer en la lista de chats.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(
            key: const ValueKey('com_confirmar_eliminar'),
            style: FilledButton.styleFrom(backgroundColor: pal.oscuro(const Color(0xFFB91C1C))),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmar != true || !context.mounted) return;
    final err = await chats.accionComunidad('eliminar', comunidadId: comunidad.id);
    if (err != null) {
      mensajero.showSnackBar(SnackBar(content: Text(err)));
    } else {
      alEliminar?.call();
      mensajero.showSnackBar(SnackBar(content: Text('Comunidad «${comunidad.nombre}» eliminada.')));
    }
  }
}

class _HojaEditarComunidad extends StatefulWidget {
  const _HojaEditarComunidad({required this.chats, this.comunidad});

  final ChatsEstado chats;
  final Comunidad? comunidad;

  @override
  State<_HojaEditarComunidad> createState() => _HojaEditarComunidadState();
}

class _HojaEditarComunidadState extends State<_HojaEditarComunidad> {
  late final TextEditingController _nombre;
  late final TextEditingController _descripcion;
  final _filtro = TextEditingController();
  late String _icono;
  final Set<int> _seleccionados = {};

  List<GrupoDisponibleComunidad> _grupos = const [];
  bool _cargandoGrupos = true;
  String? _errorGrupos;
  bool _guardando = false;
  String? _error;

  bool get _editando => widget.comunidad != null;

  @override
  void initState() {
    super.initState();
    final c = widget.comunidad;
    _nombre = TextEditingController(text: c?.nombre ?? '');
    _descripcion = TextEditingController(text: c?.descripcion ?? '');
    _icono = c?.icono ?? emojisDeComunidad.first;
    if (c != null) _seleccionados.addAll(c.grupos);
    _cargarGrupos();
  }

  @override
  void dispose() {
    _nombre.dispose();
    _descripcion.dispose();
    _filtro.dispose();
    super.dispose();
  }

  Future<void> _cargarGrupos() async {
    setState(() {
      _cargandoGrupos = true;
      _errorGrupos = null;
    });
    try {
      final lista = await widget.chats.gruposParaComunidad(comunidadId: widget.comunidad?.id);
      if (!mounted) return;
      setState(() {
        _grupos = lista;
        if (_editando) {
          _seleccionados
            ..clear()
            ..addAll(lista.where((g) => g.enEsta).map((g) => g.id));
        }
        _cargandoGrupos = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoGrupos = false;
        _errorGrupos = e.sinRed ? e.avisoCorto : e.mensaje;
      });
    }
  }

  Future<void> _guardar() async {
    final nom = _nombre.text.trim();
    if (nom.isEmpty) {
      setState(() => _error = 'La comunidad necesita un nombre.');
      return;
    }
    if (_guardando) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    final c = widget.comunidad;
    final err = await widget.chats.accionComunidad(
      c == null ? 'crear' : 'editar',
      comunidadId: c?.id ?? 0,
      nombre: nom,
      icono: _icono,
      descripcion: _descripcion.text.trim(),
      grupoIds: _seleccionados.toList()..sort(),
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _guardando = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop(c == null ? 'Comunidad «$nom» creada.' : 'Comunidad «$nom» actualizada.');
  }

  @override
  Widget build(BuildContext context) {
    final q = _filtro.text.trim().toLowerCase();
    final visibles = q.isEmpty ? _grupos : _grupos.where((g) => g.nombre.toLowerCase().contains(q) || g.descripcion.toLowerCase().contains(q)).toList();

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Semantics(
              header: true,
              child: Text(
                _editando ? 'Editar comunidad' : 'Nueva comunidad',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 44,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: emojisDeComunidad.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final em = emojisDeComunidad[i];
                        final activo = em == _icono;
                        return Material(
                          color: activo ? pal.seleccion : pal.claro(const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _guardando ? null : () => setState(() => _icono = em),
                            child: Container(
                              width: 44,
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: activo ? pal.tgAzul : Colors.transparent, width: 1.8),
                              ),
                              child: Text(em, style: const TextStyle(fontSize: 22)),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('com_nombre'),
                    controller: _nombre,
                    enabled: !_guardando,
                    maxLength: 80,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: InputDecoration(
                      labelText: 'Nombre de la comunidad',
                      hintText: 'Ej. Tiendas Anzoátegui, Marketing…',
                      counterText: '',
                      filled: true,
                      fillColor: pal.claro(const Color(0xFFF8FAFC)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('com_descripcion'),
                    controller: _descripcion,
                    enabled: !_guardando,
                    maxLength: 400,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Descripción (opcional)',
                      hintText: 'Para qué sirve esta comunidad…',
                      counterText: '',
                      filled: true,
                      fillColor: pal.claro(const Color(0xFFF8FAFC)),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (!_editando) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: pal.claro(const Color(0xFFF0FDFA)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: pal.claro(const Color(0xFF99F6E4))),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('📢', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Se crea automáticamente un canal de Avisos donde solo administradores escriben y todos los miembros de estos grupos reciben los mensajes.',
                              style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF0F766E)), height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Subgrupos (${_seleccionados.length})',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                        ),
                      ),
                      if (_grupos.length > 5)
                        SizedBox(
                          width: 170,
                          child: TextField(
                            controller: _filtro,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 13.5),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Filtrar grupos…',
                              prefixIcon: const Icon(Icons.search_rounded, size: 18),
                              contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_cargandoGrupos)
                    const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                  else if (_errorGrupos != null)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(_errorGrupos!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)), fontSize: 13)),
                          TextButton(onPressed: _cargarGrupos, child: const Text('Reintentar')),
                        ],
                      ),
                    )
                  else if (visibles.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        _grupos.isEmpty ? 'No hay grupos corporativos disponibles todavía.' : 'Ningún grupo coincide con el filtro.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: pal.gris, fontSize: 13.5),
                      ),
                    )
                  else
                    for (final g in visibles)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Material(
                          color: _seleccionados.contains(g.id) ? pal.seleccion.withValues(alpha: 0.45) : pal.claro(const Color(0xFFF8FAFC)),
                          borderRadius: BorderRadius.circular(12),
                          child: CheckboxListTile(
                            key: ValueKey('com_grupo_${g.id}'),
                            dense: true,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            value: _seleccionados.contains(g.id),
                            onChanged: _guardando
                                ? null
                                : (v) => setState(() {
                                      if (v == true) {
                                        _seleccionados.add(g.id);
                                      } else {
                                        _seleccionados.remove(g.id);
                                      }
                                    }),
                            title: Text(g.nombre, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                            subtitle: Text(
                              '${g.miembros} ${g.miembros == 1 ? 'miembro' : 'miembros'}'
                              '${g.enOtraComunidad ? ' · En «${g.comunidadNombre}» (se moverá aquí)' : ''}',
                              style: TextStyle(
                                fontSize: 12,
                                color: g.enOtraComunidad ? pal.oscuro(const Color(0xFFB45309)) : pal.gris,
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_error!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C)))),
                  ),
                FilledButton(
                  key: const ValueKey('com_guardar'),
                  onPressed: _guardando ? null : _guardar,
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.tgAzul,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    _guardando ? 'Guardando…' : (_editando ? 'Guardar cambios' : 'Crear comunidad'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
