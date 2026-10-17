import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../ui/avatar.dart';
import '../ui/fechas.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import 'conversacion.dart';

enum _Filtro { todas, noLeidas, grupos, privados }

/// La lista de chats: pestañas, fila de archivados y cada conversación con su
/// vista previa, hora y no leídos. Se pone al día sola con el sondeo.
class ChatsPantalla extends StatefulWidget {
  const ChatsPantalla({super.key});

  @override
  State<ChatsPantalla> createState() => _ChatsPantallaState();
}

class _ChatsPantallaState extends State<ChatsPantalla> {
  _Filtro _filtro = _Filtro.todas;
  bool _verArchivados = false;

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

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<ChatsEstado>();
    final todas = estado.conversaciones;
    final archivadas = todas.where((c) => c.archivado).toList();
    final visibles = todas.where((c) => c.archivado == _verArchivados && _pasaFiltro(c)).toList();

    return PopScope(
      canPop: !_verArchivados,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _verArchivados) setState(() => _verArchivados = false);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _verArchivados
              ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _verArchivados = false))
              : null,
          title: Text(_verArchivados ? 'Chats archivados' : 'GHM Chat', style: const TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'salir') _salir();
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'salir', child: Text('Cerrar sesión'))],
            ),
          ],
        ),
        body: Column(
          children: [
            if (estado.error != null)
              Container(
                width: double.infinity,
                color: const Color(0xFFFFFBEB),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text('${estado.error} · reintentando…', style: const TextStyle(color: Color(0xFF92400E), fontSize: 13)),
              ),
            if (!_verArchivados)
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
                      onRefresh: estado.cargar,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          if (!_verArchivados && archivadas.isNotEmpty && _filtro == _Filtro.todas)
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
                            const Padding(
                              padding: EdgeInsets.all(40),
                              child: Text('No hay chats aquí.', textAlign: TextAlign.center, style: TextStyle(color: Colors.black45)),
                            ),
                          for (final c in visibles)
                            _FilaChat(
                              conversacion: c,
                              enLinea: c.enLinea || estado.enLinea.contains(c.otroUsuarioId),
                              escribiendo: estado.escribiendoEn(c.id),
                              alTocar: () => _abrir(c),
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

class _FilaChat extends StatelessWidget {
  const _FilaChat({required this.conversacion, required this.enLinea, required this.alTocar, this.escribiendo});

  final Conversacion conversacion;
  final bool enLinea;
  final VoidCallback alTocar;

  /// Quién está escribiendo ahí ahora mismo (el timbre de Ably).
  final String? escribiendo;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final sinLeer = c.noLeidos > 0;
    return ListTile(
      onTap: alTocar,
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
