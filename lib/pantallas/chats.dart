import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/carpeta.dart';
import '../modelos/conversacion.dart';
import '../ui/avatar.dart';
import '../ui/fechas.dart';
import '../ui/hojas_chats.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import 'conversacion.dart';
import 'nuevo_mensaje.dart';

enum _Filtro { todas, noLeidas, grupos, privados }

/// La lista de chats, como la web:
/// - arriba, las carpetas (sus chats ya no salen sueltos) y los archivados;
/// - pestañas Todas / No leídas / Grupos / Privados y el buscador;
/// - mantener pulsado un chat abre su menú (fijar, archivar, silenciar,
///   carpetas, quitar);
/// - el botón ✏️ abre «Nuevo mensaje».
/// Se pone al día sola con el sondeo y el timbre.
class ChatsPantalla extends StatefulWidget {
  const ChatsPantalla({super.key});

  @override
  State<ChatsPantalla> createState() => _ChatsPantallaState();
}

class _ChatsPantallaState extends State<ChatsPantalla> {
  _Filtro _filtro = _Filtro.todas;
  bool _verArchivados = false;
  int? _carpetaAbierta;
  bool _buscando = false;
  String _busqueda = '';

  bool get _enSubpantalla => _verArchivados || _carpetaAbierta != null || _buscando;

  void _volver() => setState(() {
        _verArchivados = false;
        _carpetaAbierta = null;
        _buscando = false;
        _busqueda = '';
      });

  bool _pasaFiltro(Conversacion c) => switch (_filtro) {
        _Filtro.todas => true,
        _Filtro.noLeidas => c.noLeidos > 0 || c.menciones > 0,
        _Filtro.grupos => c.esGrupo,
        _Filtro.privados => !c.esGrupo,
      };

  void _abrir(Conversacion c) {
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: chats)));
  }

  void _nuevoMensaje() {
    final app = context.read<AppEstado>();
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => NuevoMensajePantalla(
        chats: chats,
        miId: app.arranque?.usuarioId ?? 0,
        puedeCrearPrivado: app.arranque?.crearPrivado ?? false,
        alAbrir: _abrir,
      ),
    ));
  }

  Future<void> _salir() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión en este teléfono?'),
        content: const Text('Para volver a entrar tendrás que escribir tu usuario y tu contraseña.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Cerrar sesión')),
        ],
      ),
    );
    if (ok == true && mounted) {
      await context.read<AppEstado>().cerrarSesion();
    }
  }

  Future<void> _menuCarpeta(ChatsEstado chats, Carpeta f) async {
    final mensajero = ScaffoldMessenger.of(context);
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Renombrar o cambiar emoji'), onTap: () => Navigator.pop(hoja, 'editar')),
            ListTile(leading: const Icon(Icons.arrow_upward), title: const Text('Subir'), onTap: () => Navigator.pop(hoja, 'subir')),
            ListTile(leading: const Icon(Icons.arrow_downward), title: const Text('Bajar'), onTap: () => Navigator.pop(hoja, 'bajar')),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
              title: const Text('Eliminar la carpeta', style: TextStyle(color: Color(0xFFB91C1C))),
              subtitle: const Text('Sus chats vuelven a la lista; no se borra ninguno.'),
              onTap: () => Navigator.pop(hoja, 'eliminar'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || accion == null) return;
    String? error;
    switch (accion) {
      case 'editar':
        await editarCarpeta(context, chats: chats, carpeta: f);
      case 'subir':
        error = await chats.carpeta('mover', carpetaId: f.id, paso: -1);
      case 'bajar':
        error = await chats.carpeta('mover', carpetaId: f.id, paso: 1);
      case 'eliminar':
        error = await chats.carpeta('eliminar', carpetaId: f.id);
        if (error == null && _carpetaAbierta == f.id) _volver();
    }
    if (error != null) mensajero.showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<ChatsEstado>();
    final app = context.watch<AppEstado>();
    final todas = estado.conversaciones;
    final carpeta = _carpetaAbierta == null ? null : estado.carpetas.where((f) => f.id == _carpetaAbierta).firstOrNull;
    final enCarpetas = {for (final f in estado.carpetas) ...f.convs};

    // Qué filas de chat salen según dónde se está.
    final q = _busqueda.trim().toLowerCase();
    final List<Conversacion> visibles;
    if (_buscando) {
      visibles = q.isEmpty
          ? <Conversacion>[]
          : todas
              .where((c) => !c.archivado &&
                  (c.titulo.toLowerCase().contains(q) || c.subtitulo.toLowerCase().contains(q) || c.ultimoMensajeTexto.toLowerCase().contains(q)))
              .toList();
    } else if (_verArchivados) {
      visibles = todas.where((c) => c.archivado).toList();
    } else if (carpeta != null) {
      visibles = todas.where((c) => carpeta.convs.contains(c.id) && !c.archivado).toList();
    } else {
      visibles = todas.where((c) => !c.archivado && !enCarpetas.contains(c.id) && _pasaFiltro(c)).toList();
    }
    final archivadas = todas.where((c) => c.archivado).toList();
    final enPrincipal = !_enSubpantalla;

    return PopScope(
      canPop: !_enSubpantalla,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _enSubpantalla) _volver();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _enSubpantalla ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: _volver) : null,
          title: _buscando
              ? TextField(
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  cursorColor: Colors.white,
                  decoration: const InputDecoration(hintText: 'Buscar chat', hintStyle: TextStyle(color: Colors.white70), border: InputBorder.none),
                  onChanged: (v) => setState(() => _busqueda = v),
                )
              : Text(
                  _verArchivados ? 'Chats archivados' : (carpeta != null ? '${carpeta.icono} ${carpeta.nombre}' : 'GHM Chat'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
          actions: [
            if (enPrincipal) IconButton(tooltip: 'Buscar', icon: const Icon(Icons.search), onPressed: () => setState(() => _buscando = true)),
            if (carpeta != null)
              IconButton(tooltip: 'Opciones de la carpeta', icon: const Icon(Icons.more_vert), onPressed: () => _menuCarpeta(estado, carpeta)),
            if (enPrincipal)
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'carpeta') editarCarpeta(context, chats: estado);
                  if (v == 'salir') _salir();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'carpeta', child: Text('Nueva carpeta')),
                  PopupMenuItem(value: 'salir', child: Text('Cerrar sesión')),
                ],
              ),
          ],
        ),
        floatingActionButton: enPrincipal
            ? FloatingActionButton(
                tooltip: 'Nuevo mensaje',
                backgroundColor: azulGhm,
                foregroundColor: Colors.white,
                onPressed: _nuevoMensaje,
                child: const Icon(Icons.edit),
              )
            : null,
        body: Column(
          children: [
            if (estado.error != null)
              Container(
                width: double.infinity,
                color: const Color(0xFFFFFBEB),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text('${estado.error} · reintentando…', style: const TextStyle(color: Color(0xFF92400E), fontSize: 13)),
              ),
            if (enPrincipal)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                child: Row(
                  children: [
                    for (final f in _Filtro.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(const {
                            _Filtro.todas: 'Todas',
                            _Filtro.noLeidas: 'No leídas',
                            _Filtro.grupos: 'Grupos',
                            _Filtro.privados: 'Privados',
                          }[f]!),
                          selected: _filtro == f,
                          onSelected: (_) => setState(() => _filtro = f),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: estado.cargando
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: () async {
                        await estado.cargar();
                        await estado.cargarCarpetas();
                      },
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 80),
                        children: [
                          if (enPrincipal && _filtro == _Filtro.todas)
                            for (final f in estado.carpetas)
                              _FilaCarpeta(
                                carpeta: f,
                                chats: todas.where((c) => f.convs.contains(c.id) && !c.archivado).toList(),
                                alTocar: () => setState(() => _carpetaAbierta = f.id),
                                alMantener: () => _menuCarpeta(estado, f),
                              ),
                          if (enPrincipal && archivadas.isNotEmpty && _filtro == _Filtro.todas)
                            ListTile(
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFE2E8F0),
                                child: Icon(Icons.archive_outlined, color: Color(0xFF475569)),
                              ),
                              title: const Text('Chats archivados', style: TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text(archivadas.map((c) => c.titulo).take(3).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: _ContadorNoLeidos(n: archivadas.fold(0, (a, c) => a + c.noLeidos)),
                              onTap: () => setState(() => _verArchivados = true),
                            ),
                          if (visibles.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(40),
                              child: Text(
                                _buscando
                                    ? (q.isEmpty ? 'Escribe para buscar.' : 'Ningún chat coincide.')
                                    : (carpeta != null ? 'Esta carpeta está vacía. Mantén pulsado un chat y elige «Carpetas…».' : 'No hay chats aquí.'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.black45),
                              ),
                            ),
                          for (final c in visibles)
                            _FilaChat(
                              conversacion: c,
                              enLinea: c.enLinea || estado.enLinea.contains(c.otroUsuarioId),
                              escribiendo: estado.escribiendoEn(c.id),
                              alTocar: () => _abrir(c),
                              alMantener: () => mostrarMenuChat(
                                context,
                                chats: estado,
                                conversacion: c,
                                puedeAdministrar: app.arranque?.administrar ?? false,
                                carpetaAbierta: carpeta,
                              ),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una carpeta en la lista: dos nombres +N, la suma azul de no leídos, la @
/// si hay menciones y la hora del último mensaje (como la web).
class _FilaCarpeta extends StatelessWidget {
  const _FilaCarpeta({required this.carpeta, required this.chats, required this.alTocar, required this.alMantener});

  final Carpeta carpeta;
  final List<Conversacion> chats;
  final VoidCallback alTocar;
  final VoidCallback alMantener;

  @override
  Widget build(BuildContext context) {
    final noLeidos = chats.fold(0, (a, c) => a + c.noLeidos);
    final menciones = chats.fold(0, (a, c) => a + c.menciones);
    final ordenados = [...chats]..sort((a, b) => (b.fechaUltimoMensaje ?? DateTime(2000)).compareTo(a.fechaUltimoMensaje ?? DateTime(2000)));
    final nombres = ordenados.take(2).map((c) => c.titulo).join(', ');
    final resto = ordenados.length > 2 ? ' +${ordenados.length - 2}' : '';
    final ultima = ordenados.isEmpty ? null : ordenados.first.fechaUltimoMensaje;
    return ListTile(
      onTap: alTocar,
      onLongPress: alMantener,
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: const Color(0xFFE0E7FF),
        child: Text(carpeta.icono, style: const TextStyle(fontSize: 22)),
      ),
      title: Row(
        children: [
          Expanded(child: Text(carpeta.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          if (ultima != null)
            Text(fechaDeLista(ultima), style: TextStyle(fontSize: 12, color: noLeidos > 0 ? azulNoLeidos : Colors.black45)),
        ],
      ),
      subtitle: Row(
        children: [
          Expanded(
            child: Text(chats.isEmpty ? 'Vacía' : '$nombres$resto',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54)),
          ),
          if (menciones > 0)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: CircleAvatar(radius: 10, backgroundColor: azulNoLeidos, child: Text('@', style: TextStyle(color: Colors.white, fontSize: 12))),
            ),
          if (noLeidos > 0) Padding(padding: const EdgeInsets.only(left: 4), child: _ContadorNoLeidos(n: noLeidos)),
        ],
      ),
    );
  }
}

class _FilaChat extends StatelessWidget {
  const _FilaChat({required this.conversacion, required this.enLinea, required this.alTocar, required this.alMantener, this.escribiendo});

  final Conversacion conversacion;
  final bool enLinea;
  final VoidCallback alTocar;
  final VoidCallback alMantener;

  /// Quién está escribiendo ahí ahora mismo (el timbre de Ably).
  final String? escribiendo;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final sinLeer = c.noLeidos > 0;
    return ListTile(
      onTap: alTocar,
      onLongPress: alMantener,
      leading: Avatar(
        id: c.id,
        titulo: c.titulo,
        icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null),
        enLinea: !c.esGrupo && !c.esPropia && enLinea,
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(c.titulo,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: sinLeer ? FontWeight.w800 : FontWeight.w600)),
          ),
          if (c.fechaUltimoMensaje != null)
            Text(fechaDeLista(c.fechaUltimoMensaje!),
                style: TextStyle(fontSize: 12, color: sinLeer ? azulNoLeidos : Colors.black45, fontWeight: sinLeer ? FontWeight.w700 : FontWeight.w400)),
        ],
      ),
      subtitle: Row(
        children: [
          Expanded(
            child: escribiendo != null
                ? Text(c.esGrupo ? '$escribiendo está escribiendo…' : 'escribiendo…',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF16A34A), fontStyle: FontStyle.italic))
                : Text(sinFormato(c.ultimoMensajeTexto.isNotEmpty ? c.ultimoMensajeTexto : c.subtitulo),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: sinLeer ? Colors.black87 : Colors.black54)),
          ),
          if (c.silenciado) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.volume_off, size: 16, color: Colors.black38)),
          if (c.favorito) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.push_pin, size: 16, color: Colors.black38)),
          if (c.menciones > 0)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: CircleAvatar(radius: 10, backgroundColor: azulNoLeidos, child: Text('@', style: TextStyle(color: Colors.white, fontSize: 12))),
            ),
          if (sinLeer) Padding(padding: const EdgeInsets.only(left: 4), child: _ContadorNoLeidos(n: c.noLeidos)),
        ],
      ),
    );
  }
}

class _ContadorNoLeidos extends StatelessWidget {
  const _ContadorNoLeidos({required this.n});

  final int n;

  @override
  Widget build(BuildContext context) {
    if (n <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      constraints: const BoxConstraints(minWidth: 22),
      decoration: BoxDecoration(color: azulNoLeidos, borderRadius: BorderRadius.circular(12)),
      child: Text(n > 999 ? '999+' : '$n',
          textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
