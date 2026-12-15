import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/accesos_directos.dart';
import '../api/api.dart';
import '../api/bandeja_avisos.dart';
import '../api/fotos.dart';
import '../api/tonos.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../modelos/detalle_chat.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/foto_de_perfil.dart';
import '../ui/herramientas_chat.dart';
import '../ui/imagen_chat.dart';
import '../ui/tema.dart';
import 'elegir_contacto.dart';
import 'herramientas_grupo.dart';
import 'visibilidad_grupo.dart';
import 'visor_foto.dart';

/// «Info. del chat», como la de la web (tocar la cabecera de la conversación): en un grupo, su descripción, sus
/// herramientas y sus miembros (agregar y retirar a quien administra grupos); en un privado, la ficha de la otra
/// persona; y en los dos lo que se compartió —fotos, archivos y enlaces— y silenciar el chat.
class InfoChatPantalla extends StatefulWidget {
  const InfoChatPantalla({super.key, required this.conversacion, required this.chats, required this.alAbrirChat});

  final Conversacion conversacion;
  final ChatsEstado chats;

  /// Abrir el chat privado con un miembro.
  final void Function(Conversacion c) alAbrirChat;

  @override
  State<InfoChatPantalla> createState() => _InfoChatPantallaState();
}

class _InfoChatPantallaState extends State<InfoChatPantalla> {
  DetalleChat? _d;
  String? _error;
  int _pestana = 0;
  late bool _silenciado = widget.conversacion.silenciado;

  /// El sonido de los avisos de este chat en el teléfono; null = el de siempre.
  TonoDeChat? _tono;
  late String _titulo = widget.conversacion.titulo;

  /// La foto que se ve: la del detalle, o la de la lista mientras llega; null tras quitarla aquí.
  String? _foto;
  bool _subiendoFoto = false;

  @override
  void initState() {
    super.initState();
    _cargar();
    _leerTono();
  }

  Future<void> _cargar() async {
    try {
      final d = await widget.chats.detalle(widget.conversacion.id);
      if (mounted) {
        setState(() {
          _d = d;
          _error = null;
          if (d.titulo.isNotEmpty) _titulo = d.titulo;
          _foto = d.foto;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
    }
  }

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// La foto del grupo (26 oct 2026): galería o cámara con el recorte redondo, o quitarla.
  Future<void> _cambiarFotoGrupo(DetalleChat d) async {
    final r = await elegirFotoRedonda(context, puedeQuitar: (_foto ?? '').isNotEmpty);
    if (r == null || !mounted) return;
    setState(() => _subiendoFoto = true);
    try {
      final servicio = ServicioFotos(widget.chats.api);
      final archivo = r.archivo;
      final nueva = r.accion == AccionFoto.quitar || archivo == null ? await servicio.quitarDeGrupo(d.id) : await servicio.ponerDeGrupo(d.id, archivo);
      if (!mounted) return;
      setState(() => _foto = nueva ?? '');
      _aviso(nueva == null ? 'Foto del grupo quitada.' : 'Foto del grupo actualizada.');
      // La lista la trae en el siguiente sondeo (el cambio deja un mensaje en el grupo).
      unawaited(widget.chats.cargar());
    } on ApiError catch (e) {
      if (mounted) _aviso(e.mensaje);
    } finally {
      if (mounted) setState(() => _subiendoFoto = false);
    }
  }

  /// Tocar la foto: la del grupo en grande, o las de la persona (deslizar para ver las anteriores).
  void _verFoto(Conversacion c, String foto) {
    if (c.esGrupo) {
      verFotoDeGrupo(context, foto, _titulo, api: widget.chats.api);
    } else if (c.otroUsuarioId > 0) {
      verFotosDePerfil(context, widget.chats.api, c.otroUsuarioId, _titulo, fotoFallback: foto);
    }
  }

  /// Abre la foto de un miembro en grande (si tiene foto en su ficha o en [FotosDeGente]).
  void _verFotoDeMiembro(MiembroGrupo m) {
    final foto = m.foto.isNotEmpty ? m.foto : (FotosDeGente.instancia.de(m.id) ?? '');
    if (foto.isEmpty) return;
    verFotosDePerfil(context, widget.chats.api, m.id, m.nombre, fotoFallback: foto);
  }

  Future<void> _editar(DetalleChat d) async {
    final nombre = TextEditingController(text: _titulo);
    final descripcion = TextEditingController(text: d.descripcion);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dlg) => AlertDialog(
        title: const Text('Editar el grupo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nombre, maxLength: 150, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre')),
            TextField(
              controller: descripcion,
              maxLength: 2000,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dlg, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dlg, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true) return;
    if (nombre.text.trim().isEmpty) {
      _aviso('El nombre del grupo es obligatorio.');
      return;
    }
    final error = await widget.chats.editarGrupo(d.id, nombre: nombre.text, descripcion: descripcion.text);
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
      return;
    }
    setState(() => _titulo = nombre.text.trim());
    await _cargar();
  }

  Future<void> _herramientas(DetalleChat d) async {
    final cambio = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => HerramientasGrupoPantalla(chats: widget.chats, conv: d.id, actuales: d.herramientas),
    ));
    if (cambio == true) await _cargar();
  }

  Future<void> _visibilidad(DetalleChat d) async {
    final cambio = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => VisibilidadGrupoPantalla(
        chats: widget.chats,
        conv: d.id,
        vistaRestringidaInicial: d.vistaRestringida,
        miembros: d.miembros,
      ),
    ));
    if (cambio == true) await _cargar();
  }

  Future<void> _agregar(DetalleChat d) async {
    final p = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
      builder: (_) => ElegirContactoPantalla(
        chats: widget.chats,
        destino: _titulo,
        titulo: 'Agregar miembro',
        pregunta: (n) => '$n podrá leer lo que se escriba en $_titulo desde ahora.',
        boton: 'Agregar',
        quitar: {for (final m in d.miembros) m.id},
      ),
    ));
    if (p == null) return;
    final error = await widget.chats.miembroDelGrupo(d.id, aInt(p['id']), agregar: true);
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
    } else {
      _aviso('${aTexto(p['nombre_display']).trim()} ya está en el grupo.');
    }
    await _cargar();
  }

  Future<void> _tocarMiembro(DetalleChat d, MiembroGrupo m) async {
    if (m.esYo) return;
    final gestiona = context.read<AppEstado>().arranque?.gestionarGrupos ?? false;
    final que = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: GestureDetector(
                onTap: () {
                  Navigator.pop(hoja);
                  _verFotoDeMiembro(m);
                },
                child: Avatar(id: m.id, titulo: m.nombre, radio: 18, foto: m.foto, usuarioId: m.id),
              ),
              title: Text(m.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: m.cargo.isEmpty ? null : Text(m.cargo),
            ),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.person_outline_rounded), title: const Text('Ver perfil'), onTap: () => Navigator.pop(hoja, 'perfil')),
            ListTile(leading: const Icon(Icons.chat_bubble_outline_rounded), title: const Text('Enviar mensaje'), onTap: () => Navigator.pop(hoja, 'chat')),
            if (d.puedeConfigurarVista && !m.esDueno)
              ListTile(
                leading: Icon(m.soloPropios ? Icons.visibility_outlined : Icons.lock_outline_rounded),
                title: Text(m.soloPropios ? 'Permitir ver todos los mensajes' : 'Restringir vista de mensajes'),
                onTap: () => Navigator.pop(hoja, 'visibilidad'),
              ),
            if (gestiona)
              ListTile(
                leading: Icon(Icons.person_remove_outlined, color: pal.oscuro(Color(0xFFB91C1C))),
                title: Text('Retirar del grupo', style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
                onTap: () => Navigator.pop(hoja, 'retirar'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || que == null) return;
    if (que == 'perfil') {
      final (c, error) = await widget.chats.iniciarCon(m.id, m.nombre);
      if (!mounted) return;
      if (c == null) {
        _aviso(error ?? 'No se pudo abrir el perfil.');
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => InfoChatPantalla(conversacion: c, chats: widget.chats, alAbrirChat: widget.alAbrirChat),
      ));
      return;
    }
    if (que == 'chat') {
      final (c, error) = await widget.chats.iniciarCon(m.id, m.nombre);
      if (!mounted) return;
      if (c == null) {
        _aviso(error ?? 'No se pudo abrir el chat.');
        return;
      }
      widget.alAbrirChat(c);
      return;
    }
    if (que == 'visibilidad') {
      final nuevoRestringido = !m.soloPropios;
      final (_, error) = await widget.chats.cambiarVisibilidadGrupo(d.id, usuarioId: m.id, soloPropios: nuevoRestringido);
      if (!mounted) return;
      if (error != null) {
        _aviso(error);
      } else {
        _aviso(nuevoRestringido ? '${m.nombre}: vista restringida activada.' : '${m.nombre}: ahora ve todos los mensajes.');
      }
      await _cargar();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dlg) => AlertDialog(
        title: Text('¿Retirar a ${m.nombre}?'),
        content: Text('Deja de ver lo que se escriba en $_titulo desde ahora. Lo de antes lo sigue viendo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dlg, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dlg, true), child: const Text('Retirar')),
        ],
      ),
    );
    if (ok != true) return;
    final error = await widget.chats.miembroDelGrupo(d.id, m.id, agregar: false);
    if (!mounted) return;
    if (error != null) _aviso(error);
    await _cargar();
  }

  Future<void> _leerTono() async {
    final t = await TonosDeChats.instancia.de(widget.conversacion.id);
    if (mounted) setState(() => _tono = t);
  }

  /// «Sonido de notificación»: el selector de Android, con «Predeterminado» y «Ninguno».
  Future<void> _elegirTono() async {
    final e = await TonosDeChats.elegir(titulo: 'Sonido de «$_titulo»', actual: _tono);
    if (!mounted) return;
    if (e.error != null) {
      _aviso(e.error!);
      return;
    }
    if (!e.hayCambio) return;
    final viejo = await TonosDeChats.instancia.poner(widget.conversacion.id, e.tono);
    await BandejaAvisos.borrarCanal(viejo);
    if (!mounted) return;
    setState(() => _tono = e.tono);
  }

  Future<void> _crearAcceso() async {
    final mensaje = await AccesosDirectos.crear(widget.conversacion);
    if (mounted) _aviso(mensaje);
  }

  Future<void> _silenciar(bool v) async {
    setState(() => _silenciado = v);
    final error = await widget.chats.preferencia(widget.conversacion, v ? 'silenciar' : 'des-silenciar');
    if (!mounted) return;
    if (error != null) {
      setState(() => _silenciado = !v);
      _aviso(error);
    }
  }

  Future<void> _eliminarGrupo(DetalleChat d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dlg) => AlertDialog(
        title: Text('¿Eliminar $_titulo?'),
        content: const Text('El grupo desaparece para todos sus miembros. No se puede deshacer desde la app.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dlg, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(dlg, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final error = await widget.chats.preferencia(widget.conversacion, 'eliminar');
    if (!mounted) return;
    if (error != null) {
      _aviso(error);
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _copiar(String etiqueta, String valor) {
    Clipboard.setData(ClipboardData(text: valor));
    _aviso('$etiqueta copiado');
  }

  // Las pantallas del chat salen con el modo (diurno o nocturno): sus barras, menús y diálogos también.
  @override
  Widget build(BuildContext context) => TemaDelChat(child: Builder(builder: _construir));

  Widget _construir(BuildContext context) {
    final c = widget.conversacion;
    final d = _d;
    // El perfil de Telegram (24 oct 2026): fondo gris claro, el avatar grande arriba sin tarjeta y lo demás en
    // tarjetas blancas.
    return Scaffold(
      backgroundColor: _fondo,
      appBar: AppBar(
        backgroundColor: _fondo,
        title: Text(c.esGrupo ? 'Info. del grupo' : (c.esPropia ? 'Mis notas' : 'Info. del contacto'),
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: pal.tgNombre)),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Más',
            icon: Icon(Icons.more_vert_rounded, color: pal.tgIconoGris),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: (v) {
              if (v == 'acceso') _crearAcceso();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'acceso',
                child: Row(children: [Icon(Icons.add_to_home_screen_rounded, size: 22), SizedBox(width: 16), Flexible(child: Text('Crear acceso directo', overflow: TextOverflow.ellipsis))]),
              ),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
          children: [
            _cabecera(c, d),
            if (d == null && _error == null) const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator())),
            if (_error != null && d == null)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
                    TextButton(onPressed: _cargar, child: const Text('Reintentar')),
                  ],
                ),
              ),
            if (d != null) ...[
              if (d.esGrupo) ..._delGrupo(d) else ..._delPrivado(d),
              const SizedBox(height: 12),
              _compartido(d),
              const SizedBox(height: 12),
              _Tarjeta(
                child: Column(
                  children: [
                    if (!c.esPropia)
                      SwitchListTile(
                        value: _silenciado,
                        onChanged: _silenciar,
                        secondary: Icon(Icons.notifications_off_outlined, color: pal.gris),
                        title: Text('Silenciar notificaciones', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                        subtitle: Text('Las menciones te siguen sonando.', style: TextStyle(color: pal.gris, fontSize: 12.5)),
                      ),
                    if (!c.esPropia) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.music_note_outlined, color: pal.gris),
                        title: Text('Sonido de notificación', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                        subtitle: Text(
                          '${TonosDeChats.nombreDe(_tono)} · solo en este teléfono',
                          style: TextStyle(color: pal.gris, fontSize: 12.5),
                        ),
                        onTap: _elegirTono,
                      ),
                    ],
                    if (d.esGrupo && d.esAdmin) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.delete_outline_rounded, color: pal.oscuro(Color(0xFFB91C1C))),
                        title: Text('Eliminar el grupo', style: TextStyle(fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFFB91C1C)))),
                        onTap: () => _eliminarGrupo(d),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// El avatar grande: con foto se toca para verla; en un grupo, el dueño tiene la cámara sobre el borde.
  Widget _avatarGrande(Conversacion c, DetalleChat? d) {
    final grupo = d != null && d.esGrupo && d.puedeFoto ? d : null;
    return ListenableBuilder(
      listenable: FotosDeGente.instancia,
      builder: (context, _) {
        final fotoMapa = !c.esGrupo && !c.esPropia && c.otroUsuarioId > 0 ? (FotosDeGente.instancia.de(c.otroUsuarioId) ?? '') : '';
        final foto = c.esPropia ? '' : ((_foto != null && _foto!.isNotEmpty) ? _foto! : (c.foto.isNotEmpty ? c.foto : fotoMapa));
        final avatar = Avatar(
          id: c.esGrupo ? c.id : (c.otroUsuarioId > 0 ? c.otroUsuarioId : c.id),
          titulo: _titulo,
          radio: 50,
          icono: c.esPropia ? Icons.bookmark_rounded : null,
          foto: foto.isEmpty ? null : foto,
          usuarioId: c.esGrupo || c.esPropia || _foto != null ? null : c.otroUsuarioId,
        );
        return SizedBox(
          width: 108,
          height: 104,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              GestureDetector(
                key: const ValueKey('info_chat_avatar'),
                onTap: foto.isEmpty ? null : () => _verFoto(c, foto),
                child: avatar,
              ),
              if (_subiendoFoto)
                const Positioned(
                  top: 0,
                  child: SizedBox(
                    width: 100,
                    height: 100,
                    child: DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Color(0x73020617)),
                      child: Center(child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))),
                    ),
                  ),
                ),
              if (grupo != null)
                Positioned(right: 0, bottom: 0, child: BotonCamara(alTocar: _subiendoFoto ? () {} : () => _cambiarFotoGrupo(grupo))),
            ],
          ),
        );
      },
    );
  }

  Widget _cabecera(Conversacion c, DetalleChat? d) {
    String sub;
    var enLinea = false;
    if (c.esGrupo) {
      sub = d == null ? 'Grupo' : (d.miembros.length == 1 ? '1 miembro' : '${d.miembros.length} miembros');
    } else if (c.esPropia) {
      sub = 'Un chat solo para ti';
    } else {
      final p = d?.persona;
      enLinea = p != null && aBool(p['en_linea']);
      sub = enLinea ? 'en línea' : (p != null && aTexto(p['cargo']).isNotEmpty ? aTexto(p['cargo']) : '');
    }
    final telefono = aTexto(d?.persona?['telefono']).replaceAll(RegExp(r'[^0-9+]'), '');
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 0),
      child: Column(
        children: [
          _avatarGrande(c, d),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(_titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: pal.tgNombre)),
              ),
              if (d != null && d.esGrupo && d.puedeHerramientas)
                IconButton(tooltip: 'Editar el nombre y la descripción', onPressed: () => _editar(d), icon: Icon(Icons.edit_outlined, size: 20, color: pal.tgIconoGris)),
            ],
          ),
          if (sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: enLinea ? pal.tgAzulTexto : pal.tgHora)),
            ),
          const SizedBox(height: 18),
          // Los botones de Telegram bajo el nombre: volver al chat, silenciar y, en un privado con teléfono, llamar.
          Row(
            children: [
              _Accion(icono: Icons.chat_bubble_outline_rounded, texto: 'Mensaje', alTocar: () => Navigator.of(context).maybePop()),
              if (!c.esPropia) ...[
                const SizedBox(width: 8),
                _Accion(
                  icono: _silenciado ? Icons.notifications_off_outlined : Icons.notifications_none_rounded,
                  texto: _silenciado ? 'Activar' : 'Silenciar',
                  alTocar: () => _silenciar(!_silenciado),
                ),
              ],
              if (!c.esGrupo && telefono.isNotEmpty) ...[
                const SizedBox(width: 8),
                _Accion(icono: Icons.call_outlined, texto: 'Llamar', alTocar: () => abrirEnlace(context, 'tel:$telefono')),
              ],
            ],
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  List<Widget> _delGrupo(DetalleChat d) {
    final gestiona = context.read<AppEstado>().arranque?.gestionarGrupos ?? false;
    return [
      if (d.descripcion.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
        _Tarjeta(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Titulo('Descripción'),
                const SizedBox(height: 6),
                Text(d.descripcion, style: TextStyle(fontSize: 14.5, color: pal.tinta2, height: 1.4)),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
      _Tarjeta(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: _Titulo('Herramientas del grupo')),
                  if (d.puedeHerramientas) TextButton(onPressed: () => _herramientas(d), child: const Text('Cambiar')),
                ],
              ),
              const SizedBox(height: 4),
              if (d.herramientas.isEmpty)
                Text('Ninguna.', style: TextStyle(color: pal.gris))
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final h in d.herramientas)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: pal.claro(Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(999), border: Border.all(color: pal.claro(Color(0xFFBFDBFE)))),
                        child: Text(nombreDeHerramienta(h), style: TextStyle(fontSize: 12.5, color: pal.azulFuerte, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              // Solo se nombran las que aún no son nativas (la asistencia con la cara).
              if (d.herramientas.any((h) => !herramientasNativas.contains(h))) ...[
                const SizedBox(height: 6),
                Text(
                  '${[for (final h in d.herramientas) if (!herramientasNativas.contains(h)) nombreDeHerramienta(h)].join(', ')}: por ahora, desde el chat web.',
                  style: TextStyle(fontSize: 12, color: pal.gris2),
                ),
              ],
            ],
          ),
        ),
      ),
      if (d.puedeConfigurarVista || d.miVistaRestringida) ...[
        const SizedBox(height: 12),
        _Tarjeta(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Builder(
              builder: (_) {
                final cantRest = d.miembros.where((m) => !m.esDueno && m.soloPropios).length;
                final resumen = !d.puedeConfigurarVista && d.miVistaRestringida
                    ? '🔒 Tu vista en este grupo está restringida: solo ves tus propios mensajes, respuestas directas, menciones y fijados.'
                    : (cantRest == 0 ? 'Todos ven todos los mensajes' : '🔒 $cantRest miembro${cantRest == 1 ? '' : 's'} con vista restringida');
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: _Titulo('Vista de mensajes')),
                        if (d.puedeConfigurarVista)
                          TextButton(
                            key: const ValueKey('btn_configurar_vista_grupo'),
                            onPressed: () => _visibilidad(d),
                            child: const Text('Configurar'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(resumen, style: TextStyle(fontSize: 13.5, color: pal.tinta2, height: 1.35)),
                    ),
                    if (d.puedeConfigurarVista && d.vistaRestringida) ...[
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          'Los nuevos integrantes entran restringidos automáticamente.',
                          style: TextStyle(fontSize: 12, color: pal.gris2),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
      _Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: _Titulo('${d.miembros.length} miembros')),
            if (gestiona)
              ListTile(
                leading: SizedBox(width: 40, child: Icon(Icons.person_add_alt_1_rounded, color: pal.tgAzulTexto)),
                title: Text('Agregar miembro', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tgAzulTexto)),
                onTap: () => _agregar(d),
              ),
            for (final m in d.miembros)
              ListTile(
                onTap: m.esYo ? null : () => _tocarMiembro(d, m),
                leading: GestureDetector(
                  onTap: () => _verFotoDeMiembro(m),
                  child: Avatar(id: m.id, titulo: m.nombre, radio: 20, enLinea: m.enLinea, foto: m.foto, usuarioId: m.id),
                ),
                title: Text(m.esYo ? 'Tú' : m.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                subtitle: m.cargo.isEmpty ? null : Text(m.cargo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                trailing: m.esDueno
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(999)),
                        child: Text('Dueño', style: TextStyle(fontSize: 11.5, color: pal.tinta2, fontWeight: FontWeight.w600)),
                      )
                    : (d.puedeConfigurarVista && m.soloPropios
                        ? Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: pal.nocturno ? const Color(0xFF451A03) : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '🔒 Restringido',
                              style: TextStyle(fontSize: 11.5, color: pal.oscuro(const Color(0xFFB45309)), fontWeight: FontWeight.w600),
                            ),
                          )
                        : null),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _delPrivado(DetalleChat d) {
    final p = d.persona;
    if (p == null || d.esPropia) return const [];
    final filas = <(IconData, String, String)>[
      (Icons.badge_outlined, 'Cargo', aTexto(p['cargo'])),
      (Icons.credit_card_outlined, 'Cédula', aTexto(p['cedula'])),
      (Icons.mail_outline_rounded, 'Correo', aTexto(p['correo'])),
      (Icons.phone_outlined, 'Teléfono', aTexto(p['telefono'])),
    ].where((f) => f.$3.isNotEmpty && f.$3 != 'No registrado' && f.$3 != 'No registrada').toList();
    if (filas.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      _Tarjeta(
        child: Column(
          children: [
            for (final f in filas)
              ListTile(
                leading: Icon(f.$1, color: pal.gris),
                title: Text(f.$3, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                subtitle: Text(f.$2, style: TextStyle(fontSize: 12, color: pal.gris)),
                trailing: f.$2 == 'Teléfono'
                    ? IconButton(tooltip: 'Llamar', onPressed: () => abrirEnlace(context, 'tel:${f.$3.replaceAll(RegExp(r'[^0-9+]'), '')}'), icon: Icon(Icons.call_outlined, color: pal.azulPrimario))
                    : (f.$2 == 'Correo'
                        ? IconButton(tooltip: 'Escribir un correo', onPressed: () => abrirEnlace(context, 'mailto:${f.$3}'), icon: Icon(Icons.email_outlined, color: pal.azulPrimario))
                        : null),
                onLongPress: () => _copiar(f.$2, f.$3),
                onTap: () => _copiar(f.$2, f.$3),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _compartido(DetalleChat d) {
    final app = context.read<AppEstado>();
    Widget chip(int i, String texto) {
      final elegido = _pestana == i;
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: GestureDetector(
          onTap: () => setState(() => _pestana = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: tgSalida,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(color: elegido ? pal.seleccion : Colors.transparent, borderRadius: BorderRadius.circular(18)),
            child: Text(texto,
                style: TextStyle(fontSize: 14.5, fontWeight: elegido ? FontWeight.w600 : FontWeight.w500, color: elegido ? pal.tgAzulTexto : pal.tgIconoGris)),
          ),
        ),
      );
    }

    Widget cuerpo;
    if (_pestana == 0) {
      cuerpo = d.fotos.isEmpty
          ? const _Vacio('Todavía no se ha mandado ninguna foto.')
          : GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < d.fotos.length; i++)
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => VisorFoto(
                        fotos: [for (final f in d.fotos) (adjunto: f, pie: '', autor: _titulo)],
                        inicial: i,
                        api: app.api,
                        archivos: app.archivos,
                      ),
                    )),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ImagenChat(adjunto: d.fotos[i], api: app.api, archivos: app.archivos, ancho: 120),
                    ),
                  ),
              ],
            );
    } else if (_pestana == 1) {
      cuerpo = d.archivos.isEmpty
          ? const _Vacio('Todavía no se ha mandado ningún archivo.')
          : Column(
              children: [
                for (final a in d.archivos)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: pal.azulPrimario.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                      child: Icon(_iconoDe(a), color: pal.azulPrimario),
                    ),
                    title: Text(a.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tinta)),
                    subtitle: Text([a.ext.toUpperCase(), a.tamanioLegible].where((s) => s.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12, color: pal.gris)),
                    onTap: () => abrirArchivo(context, app.archivos, a),
                  ),
              ],
            );
    } else {
      cuerpo = d.enlaces.isEmpty
          ? const _Vacio('Todavía no se ha compartido ningún enlace.')
          : Column(
              children: [
                for (final e in d.enlaces)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.link_rounded, color: pal.azulPrimario),
                    title: Text(e.url, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: pal.azulFuerte)),
                    onTap: () => abrirEnlace(context, e.url),
                    onLongPress: () => _copiar('Enlace', e.url),
                  ),
              ],
            );
    }
    return _Tarjeta(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Titulo('Lo compartido'),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [chip(0, 'Fotos ${d.fotos.length}'), chip(1, 'Archivos ${d.archivos.length}'), chip(2, 'Enlaces ${d.enlaces.length}')]),
            ),
            const SizedBox(height: 10),
            cuerpo,
          ],
        ),
      ),
    );
  }

  static IconData _iconoDe(Adjunto a) {
    if (a.esVideo) return Icons.movie_outlined;
    if (a.esAudio) return Icons.headphones_rounded;
    return switch (a.ext.toLowerCase()) {
      'pdf' => Icons.picture_as_pdf_rounded,
      'xls' || 'xlsx' || 'csv' => Icons.table_chart_rounded,
      _ => Icons.description_outlined,
    };
  }
}

Color get _fondo => pal.fondoAgrupado;

/// Un botón de los de debajo del nombre: tarjeta blanca con el icono azul y el texto.
class _Accion extends StatelessWidget {
  const _Accion({required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                Icon(icono, color: pal.tgAzulTexto, size: 24),
                const SizedBox(height: 4),
                Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: pal.tgAzulTexto)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) =>
      Text(texto.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: pal.gris));
}

class _Vacio extends StatelessWidget {
  const _Vacio(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Center(child: Text(texto, style: TextStyle(color: pal.gris2))),
      );
}
