import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/tema.dart';

enum _FiltroPresencia { todos, enLinea, inactivos }

/// «Nuevo mensaje»: las personas con las que se puede chatear, en línea
/// primero, con resumen interactivo de cuántos hay en línea e inactivos, y «Mis notas».
/// Tocar a alguien abre (o crea) el chat privado.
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
    this.vez = 0,
  });

  final ChatsEstado chats;
  final int miId;

  /// Abre «Nuevo grupo» (el lápiz de la lista, como Telegram); null = el rol no crea grupos o es la pestaña.
  final VoidCallback? alNuevoGrupo;

  /// `chat.create_private` del rol: sin él solo quedan «Mis notas».
  final bool puedeCrearPrivado;
  final void Function(Conversacion c) alAbrir;
  final bool comoPestana;

  /// Contador que sube al volver a la pestaña «Contactos» para refrescar quién está en línea.
  final int vez;

  @override
  State<NuevoMensajePantalla> createState() => _NuevoMensajePantallaState();
}

class _NuevoMensajePantallaState extends State<NuevoMensajePantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  List<Map<String, dynamic>> _contactos = [];
  bool _cargando = true;
  bool _refrescando = false;
  bool _abriendo = false;
  String? _error;
  String _busqueda = '';
  _FiltroPresencia _filtro = _FiltroPresencia.todos;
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
  void didUpdateWidget(covariant NuevoMensajePantalla oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.puedeCrearPrivado && widget.vez != oldWidget.vez) {
      _buscar(silencioso: true);
    }
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _buscar({bool silencioso = false}) async {
    if (!widget.puedeCrearPrivado) return;
    if (mounted) {
      setState(() {
        if (silencioso && _contactos.isNotEmpty) {
          _refrescando = true;
        } else {
          _cargando = true;
        }
      });
    }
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
      if (!silencioso || _contactos.isEmpty) {
        setState(() => _error = e.mensaje);
      }
    }
    if (mounted) {
      setState(() {
        _cargando = false;
        _refrescando = false;
      });
    }
  }

  void _alEscribir(String v) {
    setState(() => _busqueda = v);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _buscar);
  }

  void _limpiarBusqueda() {
    _buscarCtrl.clear();
    _espera?.cancel();
    setState(() => _busqueda = '');
    _buscar();
  }

  void _elegirFiltro(_FiltroPresencia nuevo) {
    setState(() {
      _filtro = (_filtro == nuevo && nuevo != _FiltroPresencia.todos) ? _FiltroPresencia.todos : nuevo;
    });
  }

  int get _totalEnLinea => _contactos.where((p) => aBool(p['en_linea'])).length;
  int get _totalInactivos => _contactos.length - _totalEnLinea;

  List<Map<String, dynamic>> get _contactosVisibles => switch (_filtro) {
        _FiltroPresencia.todos => _contactos,
        _FiltroPresencia.enLinea => _contactos.where((p) => aBool(p['en_linea'])).toList(),
        _FiltroPresencia.inactivos => _contactos.where((p) => !aBool(p['en_linea'])).toList(),
      };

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
    final mostrarResumen = widget.puedeCrearPrivado && _error == null && (!_cargando || _contactos.isNotEmpty);

    final cuerpo = Column(
      children: [
        if (widget.comoPestana)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Contactos',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: pal.tinta),
                  ),
                ),
                if (widget.puedeCrearPrivado)
                  IconButton(
                    key: const ValueKey('contactos_btn_refrescar'),
                    tooltip: 'Actualizar estado en línea',
                    onPressed: (_cargando || _refrescando) ? null : () => _buscar(silencioso: _contactos.isNotEmpty),
                    icon: (_refrescando)
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: pal.tgAzul),
                          )
                        : Icon(Icons.refresh_rounded, size: 21, color: pal.gris),
                  ),
              ],
            ),
          ),
        if (_abriendo) const LinearProgressIndicator(minHeight: 2),
        if (widget.puedeCrearPrivado)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.borde),
              ),
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(
                children: [
                  const Text('🔍', style: TextStyle(fontSize: 15)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _buscarCtrl,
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
                  if (_busqueda.isNotEmpty)
                    IconButton(
                      tooltip: 'Limpiar búsqueda',
                      icon: Icon(Icons.cancel_rounded, size: 18, color: pal.gris2),
                      onPressed: _limpiarBusqueda,
                    ),
                ],
              ),
            ),
          ),
        if (mostrarResumen) _resumenPresencia(),
        if (widget.alNuevoGrupo != null)
          ListTile(
            leading: CircleAvatar(
              radius: 21,
              backgroundColor: pal.tgAzul,
              foregroundColor: Colors.white,
              child: const Icon(Icons.group_add_rounded, size: 21),
            ),
            title: Text('Nuevo grupo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tgAzulTexto)),
            onTap: widget.alNuevoGrupo,
          ),
        ListTile(
          leading: const CircleAvatar(
            radius: 21,
            backgroundColor: azulGhm,
            foregroundColor: Colors.white,
            child: Icon(Icons.bookmark, size: 20),
          ),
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
        appBar: AppBar(
          title: const Text('Nuevo mensaje'),
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
        ),
        body: cuerpo,
      ),
    );
  }

  /// Resumen Apple HIG de contactos totales, en línea e inactivos (tocable para filtrar en 1 toque).
  Widget _resumenPresencia() {
    final total = _contactos.length;
    final enLinea = _totalEnLinea;
    final inactivos = _totalInactivos;

    final verdeVivo = pal.nocturno ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final verdePunto = pal.nocturno ? const Color(0xFF22C55E) : const Color(0xFF16A34A);
    final verdeSuave = pal.nocturno ? const Color(0x2E22C55E) : const Color(0xFFDCFCE7);

    final grisTexto = pal.nocturno ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    final grisPunto = pal.nocturno ? const Color(0xFF94A3B8) : const Color(0xFF94A3B8);
    final grisSuave = pal.nocturno ? const Color(0x3364748B) : const Color(0xFFF1F5F9);

    final azulTexto = pal.nocturno ? const Color(0xFF60A5FA) : azulGhm;
    final azulSuave = pal.nocturno ? const Color(0x333B82F6) : const Color(0xFFEFF6FF);

    return Padding(
      key: const ValueKey('contactos_resumen'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: _TarjetaResumenEstado(
              key: const ValueKey('contactos_filtro_todos'),
              etiqueta: 'Todos',
              cantidad: total,
              activo: _filtro == _FiltroPresencia.todos,
              colorTexto: azulTexto,
              colorFondoActivo: azulSuave,
              colorBordeActivo: azulTexto,
              alTocar: () => _elegirFiltro(_FiltroPresencia.todos),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _TarjetaResumenEstado(
              key: const ValueKey('contactos_filtro_en_linea'),
              etiqueta: 'En línea',
              cantidad: enLinea,
              colorPunto: verdePunto,
              activo: _filtro == _FiltroPresencia.enLinea,
              colorTexto: verdeVivo,
              colorFondoActivo: verdeSuave,
              colorBordeActivo: verdePunto,
              alTocar: () => _elegirFiltro(_FiltroPresencia.enLinea),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _TarjetaResumenEstado(
              key: const ValueKey('contactos_filtro_inactivos'),
              etiqueta: 'Inactivos',
              cantidad: inactivos,
              colorPunto: grisPunto,
              activo: _filtro == _FiltroPresencia.inactivos,
              colorTexto: grisTexto,
              colorFondoActivo: grisSuave,
              colorBordeActivo: grisPunto,
              alTocar: () => _elegirFiltro(_FiltroPresencia.inactivos),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lista() {
    if (!widget.puedeCrearPrivado) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Tu rol no puede iniciar chats privados.',
            textAlign: TextAlign.center,
            style: TextStyle(color: pal.oscuro(Colors.black54)),
          ),
        ),
      );
    }
    if (_cargando && _contactos.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.tinta)),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _buscar, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }
    final visibles = _contactosVisibles;
    if (visibles.isEmpty) {
      final mensaje = _contactos.isEmpty
          ? 'Nadie con ese nombre.'
          : (_filtro == _FiltroPresencia.enLinea
              ? 'No hay contactos en línea en este momento.'
              : 'No hay contactos inactivos.');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            mensaje,
            textAlign: TextAlign.center,
            style: TextStyle(color: pal.oscuro(Colors.black54)),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _buscar(silencioso: false),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: visibles.length,
        itemBuilder: (context, i) {
          final p = visibles[i];
          final id = aInt(p['id']);
          final nombre = aTexto(p['nombre_display']).trim();
          final cargo = aTexto(p['cargo']).trim();
          final enLinea = aBool(p['en_linea']);
          final colorVerde = pal.oscuro(const Color(0xFF16A34A));
          return ListTile(
            leading: Avatar(id: id, titulo: nombre, radio: 21, enLinea: enLinea, usuarioId: id),
            title: Text(
              nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5, color: pal.tinta),
            ),
            subtitle: enLinea
                ? Row(
                    children: [
                      Text('En línea', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colorVerde)),
                      if (cargo.isNotEmpty)
                        Expanded(
                          child: Text(
                            ' · $cargo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: pal.gris),
                          ),
                        ),
                    ],
                  )
                : Text(
                    cargo.isEmpty ? 'Inactivo' : cargo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
            onTap: () => _abrir(id, nombre),
          );
        },
      ),
    );
  }
}

class _TarjetaResumenEstado extends StatelessWidget {
  const _TarjetaResumenEstado({
    super.key,
    required this.etiqueta,
    required this.cantidad,
    required this.activo,
    required this.colorTexto,
    required this.colorFondoActivo,
    required this.colorBordeActivo,
    required this.alTocar,
    this.colorPunto,
  });

  final String etiqueta;
  final int cantidad;
  final bool activo;
  final Color colorTexto;
  final Color colorFondoActivo;
  final Color colorBordeActivo;
  final VoidCallback alTocar;
  final Color? colorPunto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: activo,
      label: '$etiqueta: $cantidad',
      child: Material(
        color: activo ? colorFondoActivo : pal.superficie,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 54),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: activo ? colorBordeActivo.withValues(alpha: 0.65) : pal.borde,
                width: activo ? 1.2 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (colorPunto != null) ...[
                        Container(
                          width: 8.5,
                          height: 8.5,
                          decoration: BoxDecoration(
                            color: colorPunto,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        '$cantidad',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                          color: activo ? colorTexto : (colorPunto != null ? colorTexto : pal.tinta),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    etiqueta,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                      color: activo ? colorTexto : pal.gris,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
