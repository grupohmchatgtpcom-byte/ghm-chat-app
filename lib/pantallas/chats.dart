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
import 'nuevo_grupo.dart';
import 'nuevo_mensaje.dart';

enum _Filtro { todas, noLeidas, grupos, privados, favoritos }

/// La lista de chats, con el aspecto de la PWA (22 oct 2026): «Chat Interno» arriba, el buscador siempre a la vista,
/// las pastillas Todas / No leídas / Grupos / Privados / ★, las filas con su avatar, la hora y los «••» de su menú, y
/// el botón azul del lápiz para un mensaje nuevo. Como la web:
/// - arriba, las carpetas (sus chats ya no salen sueltos) y los archivados;
/// - mantener pulsado un chat (o tocar sus «••») abre su menú: fijar, archivar, silenciar, carpetas, quitar.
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
  String _busqueda = '';
  final _buscador = TextEditingController();

  bool get _enSubpantalla => _verArchivados || _carpetaAbierta != null;

  @override
  void dispose() {
    _buscador.dispose();
    super.dispose();
  }

  void _volver() => setState(() {
        _verArchivados = false;
        _carpetaAbierta = null;
      });

  bool _pasaFiltro(Conversacion c) => switch (_filtro) {
        _Filtro.todas => true,
        _Filtro.noLeidas => c.noLeidos > 0 || c.menciones > 0,
        _Filtro.grupos => c.esGrupo,
        _Filtro.privados => !c.esGrupo,
        _Filtro.favoritos => c.favorito,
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

  void _menuMas(ChatsEstado chats) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Text('✏️', style: TextStyle(fontSize: 20)),
              title: const Text('Nuevo mensaje'),
              onTap: () {
                Navigator.pop(hoja);
                _nuevoMensaje();
              },
            ),
            if (context.read<AppEstado>().arranque?.crearGrupo ?? false)
              ListTile(
                leading: const Text('👥', style: TextStyle(fontSize: 20)),
                title: const Text('Nuevo grupo'),
                onTap: () {
                  Navigator.pop(hoja);
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NuevoGrupoPantalla(chats: chats, alCrear: _abrir)));
                },
              ),
            ListTile(
              leading: const Text('📁', style: TextStyle(fontSize: 20)),
              title: const Text('Nueva carpeta'),
              onTap: () {
                Navigator.pop(hoja);
                editarCarpeta(context, chats: chats);
              },
            ),
          ],
        ),
      ),
    );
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
    final buscando = q.isNotEmpty && !_enSubpantalla;
    final List<Conversacion> visibles;
    if (buscando) {
      visibles = todas
          .where((c) =>
              !c.archivado && (c.titulo.toLowerCase().contains(q) || c.subtitulo.toLowerCase().contains(q) || c.ultimoMensajeTexto.toLowerCase().contains(q)))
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
    final conCarpetas = enPrincipal && !buscando && _filtro == _Filtro.todas;

    return PopScope(
      canPop: !_enSubpantalla,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _enSubpantalla) _volver();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        floatingActionButton: enPrincipal ? _BotonLapiz(alTocar: _nuevoMensaje) : null,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (enPrincipal)
                _Cabecera(alTocarMas: () => _menuMas(estado))
              else
                _CabeceraSub(
                  titulo: _verArchivados ? 'Chats archivados' : '${carpeta?.icono ?? ''} ${carpeta?.nombre ?? ''}'.trim(),
                  alVolver: _volver,
                  alOpciones: carpeta == null ? null : () => _menuCarpeta(estado, carpeta),
                ),
              if (enPrincipal)
                _Buscador(
                  controlador: _buscador,
                  alEscribir: (v) => setState(() => _busqueda = v),
                  alLimpiar: () => setState(() {
                    _buscador.clear();
                    _busqueda = '';
                  }),
                  alFiltros: () => _menuMas(estado),
                ),
              if (enPrincipal && !buscando)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: Row(
                    children: [
                      for (final f in _Filtro.values)
                        _Pastilla(
                          texto: const {
                            _Filtro.todas: 'Todas',
                            _Filtro.noLeidas: 'No leídas',
                            _Filtro.grupos: 'Grupos',
                            _Filtro.privados: 'Privados',
                            _Filtro.favoritos: '⭐',
                          }[f]!,
                          elegida: _filtro == f,
                          alTocar: () => setState(() => _filtro = f),
                        ),
                    ],
                  ),
                ),
              if (estado.error != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFDE68A))),
                  child: Text('${estado.error} · reintentando…', style: const TextStyle(color: Color(0xFF92400E), fontSize: 12.5)),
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
                          padding: const EdgeInsets.only(top: 2, bottom: 96),
                          children: [
                            if (conCarpetas)
                              for (final f in estado.carpetas)
                                _FilaCarpeta(
                                  carpeta: f,
                                  chats: todas.where((c) => f.convs.contains(c.id) && !c.archivado).toList(),
                                  alTocar: () => setState(() => _carpetaAbierta = f.id),
                                  alMantener: () => _menuCarpeta(estado, f),
                                ),
                            if (conCarpetas && archivadas.isNotEmpty)
                              _Fila(
                                avatar: const CircleAvatar(
                                  radius: 21,
                                  backgroundColor: Color(0xFFE2E8F0),
                                  child: Icon(Icons.archive_outlined, color: Color(0xFF475569), size: 20),
                                ),
                                titulo: 'Chats archivados',
                                linea: archivadas.map((c) => c.titulo).take(3).join(', '),
                                noLeidos: archivadas.fold(0, (a, c) => a + c.noLeidos),
                                alTocar: () => setState(() => _verArchivados = true),
                              ),
                            if (visibles.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(40),
                                child: Text(
                                  buscando
                                      ? 'Ningún chat coincide.'
                                      : (carpeta != null ? 'Esta carpeta está vacía. Mantén pulsado un chat y elige «Carpetas…».' : 'No hay chats aquí.'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: gris2, fontSize: 13.5),
                                ),
                              ),
                            for (final c in visibles)
                              _FilaChat(
                                conversacion: c,
                                enLinea: c.enLinea || estado.enLinea.contains(c.otroUsuarioId),
                                escribiendo: estado.textoEscribiendo(c),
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
      ),
    );
  }
}

/// «Chat Interno» y el «+» (nuevo mensaje, nueva carpeta), como la cabecera de la web.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.alTocarMas});

  final VoidCallback alTocarMas;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 10),
      child: Row(
        children: [
          const Expanded(
            child: Text('Chat Interno', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: tinta)),
          ),
          _BotonCuadrado(icono: Icons.add_rounded, etiqueta: 'Nuevo', alTocar: alTocarMas),
        ],
      ),
    );
  }
}

class _CabeceraSub extends StatelessWidget {
  const _CabeceraSub({required this.titulo, required this.alVolver, this.alOpciones});

  final String titulo;
  final VoidCallback alVolver;
  final VoidCallback? alOpciones;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
      child: Row(
        children: [
          IconButton(tooltip: 'Volver', icon: const Icon(Icons.arrow_back_rounded, color: gris), onPressed: alVolver),
          Expanded(
            child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: tinta)),
          ),
          if (alOpciones != null) IconButton(tooltip: 'Opciones de la carpeta', icon: const Icon(Icons.more_vert, color: gris), onPressed: alOpciones),
        ],
      ),
    );
  }
}

/// Un botón cuadrado de esquinas redondas, con borde: el «+» y el filtro de la web.
class _BotonCuadrado extends StatelessWidget {
  const _BotonCuadrado({required this.icono, required this.etiqueta, required this.alTocar});

  final IconData icono;
  final String etiqueta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: superficie,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: borde)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: SizedBox(width: 42, height: 42, child: Icon(icono, color: tinta2, size: 22, semanticLabel: etiqueta)),
      ),
    );
  }
}

/// El buscador de la web: «🔍 Buscar conversaciones...», siempre a la vista, y el botón de filtros a su lado.
class _Buscador extends StatelessWidget {
  const _Buscador({required this.controlador, required this.alEscribir, required this.alLimpiar, required this.alFiltros});

  final TextEditingController controlador;
  final ValueChanged<String> alEscribir;
  final VoidCallback alLimpiar;
  final VoidCallback alFiltros;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 14, 8),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 44,
              decoration: BoxDecoration(color: superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: borde)),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  const Text('🔍', style: TextStyle(fontSize: 15)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: controlador,
                      onChanged: alEscribir,
                      style: const TextStyle(fontSize: 14, color: tinta),
                      decoration: const InputDecoration(
                        hintText: 'Buscar conversaciones...',
                        hintStyle: TextStyle(color: gris2, fontSize: 14),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: controlador,
                    builder: (context, _) => controlador.text.isEmpty
                        ? const SizedBox(width: 8)
                        : IconButton(tooltip: 'Borrar', icon: const Icon(Icons.close_rounded, size: 18, color: gris), onPressed: alLimpiar),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _BotonCuadrado(icono: Icons.tune_rounded, etiqueta: 'Filtros', alTocar: alFiltros),
        ],
      ),
    );
  }
}

/// Las pastillas de filtro: la elegida en degradado azul con su sombra, las demás solo el texto.
class _Pastilla extends StatelessWidget {
  const _Pastilla({required this.texto, required this.elegida, required this.alTocar});

  final String texto;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            gradient: elegida ? const LinearGradient(colors: [pastillaInicio, pastillaFin], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
            borderRadius: BorderRadius.circular(20),
            boxShadow: elegida ? const [BoxShadow(color: Color(0x400284C7), blurRadius: 6, offset: Offset(0, 2))] : null,
          ),
          child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: elegida ? FontWeight.w600 : FontWeight.w500, color: elegida ? Colors.white : gris)),
        ),
      ),
    );
  }
}

/// El lápiz de la web: cuadrado redondeado azul, con su sombra.
class _BotonLapiz extends StatelessWidget {
  const _BotonLapiz({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        boxShadow: const [BoxShadow(color: Color(0x6B1D4ED8), blurRadius: 20, offset: Offset(0, 8))],
      ),
      child: Material(
        color: azulFuerte,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: alTocar,
          child: const SizedBox(width: 56, height: 56, child: Icon(Icons.edit_outlined, color: Colors.white, size: 25, semanticLabel: 'Nuevo mensaje')),
        ),
      ),
    );
  }
}

/// Una fila de la lista con la forma de la web: avatar de 42, el nombre y la hora arriba, la línea gris abajo y,
/// a la derecha, el número azul de no leídos.
class _Fila extends StatelessWidget {
  const _Fila({
    required this.avatar,
    required this.titulo,
    required this.linea,
    required this.alTocar,
    this.alMantener,
    this.hora,
    this.noLeidos = 0,
    this.menciones = 0,
    this.lineaColor,
    this.lineaCursiva = false,
    this.iconos = const [],
    this.alTocarPuntos,
  });

  final Widget avatar;
  final String titulo;
  final String linea;
  final VoidCallback alTocar;
  final VoidCallback? alMantener;
  final String? hora;
  final int noLeidos;
  final int menciones;
  final Color? lineaColor;
  final bool lineaCursiva;
  final List<IconData> iconos;
  final VoidCallback? alTocarPuntos;

  @override
  Widget build(BuildContext context) {
    final sinLeer = noLeidos > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: alTocar,
        onLongPress: alMantener,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(titulo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, fontWeight: sinLeer ? FontWeight.w700 : FontWeight.w600, color: tinta)),
                        ),
                        if (hora != null)
                          Text(hora!,
                              style: TextStyle(fontSize: 11.5, color: sinLeer ? azulFuerte : gris2, fontWeight: sinLeer ? FontWeight.w700 : FontWeight.w400)),
                        if (alTocarPuntos != null)
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: alTocarPuntos,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              child: Text('••', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 1, color: gris)),
                            ),
                          )
                        else
                          const SizedBox(width: 6),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(linea,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: lineaColor ?? (sinLeer ? tinta2 : gris),
                                fontStyle: lineaCursiva ? FontStyle.italic : FontStyle.normal,
                                fontWeight: sinLeer && lineaColor == null ? FontWeight.w500 : FontWeight.w400,
                              )),
                        ),
                        for (final i in iconos) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(i, size: 15, color: gris2)),
                        // La «@» naranja con cuántas menciones sin ver, delante del contador azul (la web,
                        // `insigniaMenciones`).
                        if (menciones > 0)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            height: 20,
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: naranjaMencion, borderRadius: BorderRadius.circular(999)),
                            child: Text.rich(
                              TextSpan(children: [
                                const TextSpan(text: '@', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                                TextSpan(text: menciones > 99 ? '99+' : '$menciones'),
                              ]),
                              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, height: 1.1),
                            ),
                          ),
                        if (sinLeer) Padding(padding: const EdgeInsets.only(left: 4, right: 4), child: _ContadorNoLeidos(n: noLeidos)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una carpeta en la lista: dos nombres +N, la suma azul de no leídos, la @ si hay menciones y la hora del último
/// mensaje (como la web).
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
    return _Fila(
      avatar: CircleAvatar(radius: 21, backgroundColor: const Color(0xFFE0E7FF), child: Text(carpeta.icono, style: const TextStyle(fontSize: 20))),
      titulo: carpeta.nombre,
      linea: chats.isEmpty ? 'Vacía' : '$nombres$resto',
      hora: ultima == null ? null : fechaDeLista(ultima),
      noLeidos: noLeidos,
      menciones: menciones,
      alTocar: alTocar,
      alMantener: alMantener,
      alTocarPuntos: alMantener,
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
    final escribe = escribiendo;
    return _Fila(
      avatar: Avatar(
        id: c.id,
        titulo: c.titulo,
        radio: 21,
        icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null),
        enLinea: !c.esGrupo && !c.esPropia && enLinea,
      ),
      titulo: c.titulo,
      linea: escribe ?? sinFormato(c.ultimoMensajeTexto.isNotEmpty ? c.ultimoMensajeTexto : c.subtitulo),
      lineaColor: escribe != null ? const Color(0xFF16A34A) : null,
      lineaCursiva: escribe != null,
      hora: c.fechaUltimoMensaje == null ? null : fechaDeLista(c.fechaUltimoMensaje!),
      noLeidos: c.noLeidos,
      menciones: c.menciones,
      iconos: [if (c.silenciado) Icons.volume_off_rounded, if (c.favorito) Icons.push_pin_rounded],
      alTocar: alTocar,
      alMantener: alMantener,
      alTocarPuntos: alMantener,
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
      padding: const EdgeInsets.symmetric(horizontal: 6),
      constraints: const BoxConstraints(minWidth: 21, minHeight: 21),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: azulFuerte, borderRadius: BorderRadius.circular(11)),
      child: Text(n > 999 ? '999+' : '$n', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }
}
