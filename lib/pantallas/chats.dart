import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/campana_estado.dart';
import '../estado/celebraciones_estado.dart';
import '../estado/chats_estado.dart';
import '../modelos/carpeta.dart';
import '../modelos/comunidad.dart';
import '../modelos/conversacion.dart';
import '../modelos/ubicacion.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/buscador_chat.dart';
import '../ui/cambio_de_tema.dart';
import '../ui/cumpleanos.dart';
import '../ui/fechas.dart';
import '../ui/hojas_chats.dart';
import '../ui/hojas_comunidades.dart';
import '../ui/navidad.dart';
import '../ui/tarjeta_celebraciones.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import '../ui/transiciones.dart';
import 'conversacion.dart';
import 'notificaciones.dart';
import 'nuevo_grupo.dart';
import 'nuevo_mensaje.dart';

/// Una pestaña de arriba: un filtro de la lista.
class _Pestana {
  const _Pestana(this.clave, this.texto, {this.icono = ''});

  final String clave;
  final String texto;
  final String icono;

  /// Los chats de la pestaña: sin los archivados, y sin los que van agrupados dentro de una carpeta o comunidad
  /// (como en la web).
  bool incluye(Conversacion c, Set<int> enCarpetas, Set<int> enComunidades) {
    if (c.archivado) return false;
    if (clave == 'todos' && enCarpetas.contains(c.id)) return false;
    if ((clave == 'todos' || clave == 'grupos' || clave == 'no_leidas') && enComunidades.contains(c.id)) return false;
    return switch (clave) {
      'no_leidas' => c.noLeidos > 0 || c.menciones > 0 || c.comentarios > 0,
      'grupos' => c.esGrupo,
      'privados' => !c.esGrupo,
      'favoritos' => c.favorito,
      _ => true,
    };
  }
}

/// La lista de chats con el aspecto de Telegram para Android (24 oct 2026, solo la app):
/// - arriba el nombre y la lupa (buscar transforma la cabecera en el buscador) y el «⋮» con lo nuevo;
/// - las pestañas en pastillas —Todos los chats, No leídas, Grupos, Privados— con cuántos chats sin leer tiene cada
///   una; se cambia tocándolas o deslizando la lista, y la pastilla azul las sigue con el dedo;
/// - las CARPETAS como en la web (26 oct 2026, Marcos: «quiero volver a las carpetas que usamos en la web»): una
///   fila arriba de «Todos los chats» con la suma de lo no leído, y sus chats ya no salen sueltos, solo dentro;
/// - las filas con el avatar grande, el nombre entero (hasta dos líneas), en un grupo quién escribió en azul, la hora
///   y el contador (gris si está silenciado);
/// - el botón redondo del lápiz para un mensaje nuevo;
/// - la campana de notificaciones (0.9.7, 28 oct 2026), con su número en rojo, junto a la lupa.
/// Mantener pulsado un chat abre su menú (fijar, archivar, silenciar, carpetas, quitar); una carpeta, el suyo.
class ChatsPantalla extends StatefulWidget {
  const ChatsPantalla({super.key, this.campana});

  /// La bandeja de la campana (la lleva la pantalla de inicio). Sin ella, la cabecera no enseña la campana.
  final CampanaEstado? campana;

  @override
  State<ChatsPantalla> createState() => _ChatsPantallaState();
}

class _ChatsPantallaState extends State<ChatsPantalla> {
  /// Los chats elegidos con la pulsación larga (modo selección, como Telegram). Vacío = sin selección.
  final Set<int> _sel = {};
  final _paginas = PageController();
  int _actual = 0;
  bool _verArchivados = false;
  int? _carpetaAbierta;
  int? _comunidadAbierta;
  bool _buscando = false;
  String _busqueda = '';
  final _buscador = TextEditingController();
  DateTime? _fechaBusqueda;
  bool _buscandoFecha = false;
  Map<int, _ResumenFecha>? _chatsDeFecha;
  int _genFecha = 0;
  Timer? _esperaGlobal;
  int _genGlobal = 0;
  bool _buscandoGlobal = false;
  List<_ResultadoMsgGlobal> _msgsGlobales = const [];
  List<_ContactoGlobal> _contactosGlobales = const [];
  final Map<String, ({List<_ResultadoMsgGlobal> msgs, List<_ContactoGlobal> cts})> _cacheGlobal = {};

  /// Quién cumple años o celebra su aniversario hoy (29 oct 2026): la tarjeta de arriba de «Todos los chats».
  late final CelebracionesEstado _celebraciones;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
    _celebraciones = CelebracionesEstado(app.api, local: app.local, miId: app.arranque?.usuarioId ?? 0)..addListener(_alCambiarCelebraciones);
    unawaited(_celebraciones.cargar());
    Apariencia.instancia.addListener(_saludoDeNavidad);
    _saludoDeNavidad();
  }

  void _alCambiarCelebraciones() {
    if (!mounted) return;
    setState(() {});
    _saludoDeCumpleanos();
  }

  /// El día del cumpleaños del usuario, una vez por año (salvo `prueba: true`).
  void _saludoDeCumpleanos() {
    if (!mounted) return;
    final datos = _celebraciones.tomarSaludoCumpleanos();
    if (datos == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(mostrarSaludoCumpleanos(context, datos));
    });
  }

  /// El día que el tema de Navidad se pone solo, una vez: también si la app ya estaba abierta y vuelve a primer plano.
  void _saludoDeNavidad() {
    if (!mounted || !Apariencia.instancia.tomarSaludoNavidad()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(mostrarSaludoNavidad(context));
    });
  }

  @override
  void dispose() {
    Apariencia.instancia.removeListener(_saludoDeNavidad);
    _celebraciones
      ..removeListener(_alCambiarCelebraciones)
      ..dispose();
    _esperaGlobal?.cancel();
    _paginas.dispose();
    _buscador.dispose();
    super.dispose();
  }

  /// «Felicitar»: su chat privado (lo crea si no existe, como «Nuevo mensaje»).
  Future<void> _felicitar(Celebracion c) async {
    final chats = context.read<ChatsEstado>();
    final mensajero = ScaffoldMessenger.of(context);
    final (conv, error) = await chats.iniciarCon(c.usuarioId, c.nombre);
    if (!mounted) return;
    if (conv == null) {
      mensajero.showSnackBar(SnackBar(content: Text(error ?? 'No se pudo abrir su chat.')));
      return;
    }
    _abrir(conv);
  }

  List<_Pestana> _pestanasDe(ChatsEstado e) => [
        const _Pestana('todos', 'Todos los chats'),
        const _Pestana('no_leidas', 'No leídas'),
        const _Pestana('grupos', 'Grupos'),
        const _Pestana('privados', 'Privados'),
        if (e.conversaciones.any((c) => c.favorito && !c.archivado)) const _Pestana('favoritos', 'Favoritos', icono: '⭐'),
      ];

  void _irA(int i) {
    setState(() => _actual = i);
    if (_paginas.hasClients) {
      _paginas.animateToPage(i, duration: const Duration(milliseconds: 300), curve: tgMovimiento);
    }
  }

  void _abrir(Conversacion c, {DateTime? fechaInicial, int? mensajeInicialId}) {
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(
      RutaChat<void>(
        builder: (_) => ConversacionPantalla(
          conversacion: c,
          chats: chats,
          fechaInicial: fechaInicial,
          mensajeInicialId: mensajeInicialId,
        ),
      ),
    );
  }

  /// El lápiz: «Nuevo mensaje», con «Nuevo grupo» arriba de los contactos (como Telegram) si el rol puede crearlos.
  void _nuevoMensaje() {
    final app = context.read<AppEstado>();
    final chats = context.read<ChatsEstado>();
    final puedeGrupo = app.arranque?.crearGrupo ?? false;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (pantalla) => NuevoMensajePantalla(
        chats: chats,
        miId: app.arranque?.usuarioId ?? 0,
        puedeCrearPrivado: app.arranque?.crearPrivado ?? false,
        alAbrir: _abrir,
        alNuevoGrupo: !puedeGrupo
            ? null
            : () => Navigator.of(pantalla).pushReplacement(MaterialPageRoute<void>(builder: (_) => NuevoGrupoPantalla(chats: chats, alCrear: _abrir))),
      ),
    ));
  }

  void _alternarSel(Conversacion c) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_sel.remove(c.id)) _sel.add(c.id);
    });
  }

  /// Lo que se hace con los chats elegidos. Cada uno pasa por `ajax/preferencias` (o carpetas) como desde su menú.
  Future<void> _accionSel(ChatsEstado chats, String accion, Carpeta? carpeta, bool puedeAdministrar) async {
    final elegidos = chats.conversaciones.where((c) => _sel.contains(c.id)).toList();
    if (elegidos.isEmpty) return;
    final mensajero = ScaffoldMessenger.of(context);
    String? error;
    switch (accion) {
      case 'marcar_leidos':
        final res = await chats.marcarLeidos(convIds: [for (final c in elegidos) c.id]);
        if (!mounted) return;
        setState(_sel.clear);
        if (res.error != null) {
          mensajero.showSnackBar(SnackBar(content: Text(res.error!)));
        } else {
          final txt = res.marcadas == 0
              ? 'Esos chats ya estaban leídos.'
              : (res.marcadas == 1 ? '1 chat marcado como leído.' : '${res.marcadas} chats marcados como leídos.');
          mensajero.showSnackBar(SnackBar(content: Text(txt)));
        }
        return;
      case 'silenciar':
        final todos = elegidos.every((c) => c.silenciado);
        for (final c in elegidos.where((c) => c.silenciado == todos)) {
          error ??= await chats.preferencia(c, todos ? 'des-silenciar' : 'silenciar', recargar: false);
        }
      case 'archivar':
        final todos = elegidos.every((c) => c.archivado);
        for (final c in elegidos) {
          error ??= await chats.preferencia(c, 'archivado', valor: !todos, recargar: false);
        }
      case 'fijar':
        final todos = elegidos.every((c) => c.favorito);
        for (final c in elegidos) {
          error ??= await chats.preferencia(c, 'favorito', valor: !todos, recargar: false);
        }
      case 'carpeta':
        final f = await _elegirCarpeta(chats);
        if (f == null) return;
        error = await chats.carpeta('agregar', carpetaId: f.id, convs: [for (final c in elegidos) c.id]);
      case 'quitar_carpeta':
        if (carpeta == null) return;
        error = await chats.carpeta('quitar', carpetaId: carpeta.id, convs: [for (final c in elegidos) c.id]);
      case 'mas':
        if (!mounted) return;
        setState(_sel.clear);
        await mostrarMenuChat(context, chats: chats, conversacion: elegidos.first, puedeAdministrar: puedeAdministrar, carpetaAbierta: carpeta);
        return;
      case 'eliminar':
        // Un grupo solo lo quita para todos quien administra; los privados salen de MI lista (vuelven si escriben).
        final quitables = elegidos.where((c) => !c.esGrupo || puedeAdministrar).toList();
        if (quitables.isEmpty) {
          mensajero.showSnackBar(const SnackBar(content: Text('Los grupos solo los quita quien los administra.')));
          return;
        }
        final grupos = quitables.where((c) => c.esGrupo).length;
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text(quitables.length == 1 ? '¿Quitar «${quitables.first.titulo}»?' : '¿Quitar ${quitables.length} chats?'),
            content: Text([
              if (quitables.length > grupos) 'Los privados salen solo de TU lista; vuelven si alguien te escribe.',
              if (grupos > 0) '${grupos == 1 ? 'El grupo desaparece' : 'Los $grupos grupos desaparecen'} para todos sus miembros.',
              if (quitables.length < elegidos.length) 'Los grupos que no administras se quedan.',
            ].join(' ')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Quitar')),
            ],
          ),
        );
        if (ok != true) return;
        for (final c in quitables) {
          error ??= await chats.preferencia(c, 'eliminar', recargar: false);
        }
    }
    if (accion != 'carpeta' && accion != 'quitar_carpeta') await chats.cargar();
    if (!mounted) return;
    setState(_sel.clear);
    if (error != null) mensajero.showSnackBar(SnackBar(content: Text(error)));
  }

  Future<Carpeta?> _elegirCarpeta(ChatsEstado chats) {
    return showModalBottomSheet<Carpeta>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Añadir a la carpeta', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: pal.tinta)),
            ),
            for (final f in chats.carpetas)
              ListTile(
                leading: Text(f.icono, style: const TextStyle(fontSize: 22)),
                title: Text(f.nombre, style: TextStyle(color: pal.tinta)),
                onTap: () => Navigator.pop(hoja, f),
              ),
            if (chats.carpetas.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Todavía no tienes carpetas: créalas con «Nueva carpeta» del menú ⋮.', style: TextStyle(color: pal.gris)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _menuMas(String accion) async {
    final chats = context.read<ChatsEstado>();
    switch (accion) {
      case 'modo':
        // Después de que el menú se cierre: si no, saldría en la foto de la pantalla vieja.
        await Future<void>.delayed(const Duration(milliseconds: 220));
        await alternarModoNocturno();
      case 'grupo':
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NuevoGrupoPantalla(chats: chats, alCrear: _abrir)));
      case 'notas':
        // «Mensajes guardados» es el chat «Mis notas».
        final app = context.read<AppEstado>();
        final mensajero = ScaffoldMessenger.of(context);
        final (c, error) = await chats.iniciarCon(app.arranque?.usuarioId ?? 0, 'Tú · Notas personales');
        if (!mounted) return;
        if (c == null) {
          mensajero.showSnackBar(SnackBar(content: Text(error ?? 'No se pudo abrir tus notas.')));
        } else {
          _abrir(c);
        }
      case 'carpeta':
        editarCarpeta(context, chats: chats);
      case 'comunidad':
        editarComunidad(context, chats: chats);
      case 'leer_todos':
        final mensajero = ScaffoldMessenger.of(context);
        final res = await chats.marcarLeidos(todos: true);
        if (!mounted) return;
        if (res.error != null) {
          mensajero.showSnackBar(SnackBar(content: Text(res.error!)));
        } else {
          final txt = res.marcadas == 0
              ? 'No tenías chats pendientes por leer.'
              : (res.marcadas == 1 ? '1 chat marcado como leído.' : 'Todos los chats marcados como leídos (${res.marcadas}).');
          mensajero.showSnackBar(SnackBar(content: Text(txt)));
        }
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
              leading: Icon(Icons.delete_outline, color: pal.oscuro(Color(0xFFB91C1C))),
              title: Text('Eliminar la carpeta', style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)))),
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
        if (error == null && _carpetaAbierta == f.id) setState(() => _carpetaAbierta = null);
    }
    if (error != null) mensajero.showSnackBar(SnackBar(content: Text(error)));
  }

  Future<void> _menuComunidad(ChatsEstado chats, Comunidad cm) async {
    await mostrarMenuComunidad(
      context,
      chats: chats,
      comunidad: cm,
      alEliminar: () {
        if (mounted && _comunidadAbierta == cm.id) setState(() => _comunidadAbierta = null);
      },
    );
  }

  /// La campana: la lista de avisos, encima de los chats.
  void _abrirCampana(CampanaEstado campana) {
    final chats = context.read<ChatsEstado>();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NotificacionesPantalla(campana: campana, chats: chats)));
  }

  void _abrirBuscador() => setState(() {
        _buscando = true;
        _verArchivados = false;
        _carpetaAbierta = null;
        _comunidadAbierta = null;
      });

  void _volver() => setState(() {
        _verArchivados = false;
        _carpetaAbierta = null;
        _comunidadAbierta = null;
      });

  void _cerrarBuscador() {
    _genFecha++;
    _genGlobal++;
    _esperaGlobal?.cancel();
    setState(() {
      _buscando = false;
      _busqueda = '';
      _buscador.clear();
      _fechaBusqueda = null;
      _chatsDeFecha = null;
      _buscandoFecha = false;
      _buscandoGlobal = false;
      _msgsGlobales = const [];
      _contactosGlobales = const [];
    });
  }

  List<String> _terminos(String txt) => normalNombre(txt.trim()).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();

  bool _coincideTerminos(String pajar, List<String> terminos) {
    if (terminos.isEmpty) return true;
    final norm = normalNombre(pajar);
    return terminos.every(norm.contains);
  }

  void _alEscribirBusqueda(String v) {
    _esperaGlobal?.cancel();
    final limpio = v.trim();
    if (_fechaBusqueda == null && limpio.runes.length >= 2) {
      final enCache = _cacheGlobal[limpio.toLowerCase()];
      if (enCache != null) {
        _genGlobal++;
        setState(() {
          _busqueda = v;
          _buscandoGlobal = false;
          _msgsGlobales = enCache.msgs;
          _contactosGlobales = enCache.cts;
        });
        return;
      }
      final gen = ++_genGlobal;
      setState(() {
        _busqueda = v;
        _buscandoGlobal = true;
      });
      _esperaGlobal = Timer(const Duration(milliseconds: 300), () => _buscarGlobalEnServidor(limpio, gen));
    } else {
      _genGlobal++;
      setState(() {
        _busqueda = v;
        _buscandoGlobal = false;
        _msgsGlobales = const [];
        _contactosGlobales = const [];
      });
    }
  }

  Future<void> _buscarGlobalEnServidor(String q, int gen) async {
    try {
      final r = await context.read<AppEstado>().api.get('/ajax/buscar_global', query: {'q': q});
      if (!mounted || gen != _genGlobal || !_buscando) return;
      final msgs = aListaDeMapas(r['mensajes']).map(_ResultadoMsgGlobal.fromJson).where((x) => x.id > 0 && x.conversacionId > 0).toList();
      final cts = aListaDeMapas(r['contactos']).map(_ContactoGlobal.fromJson).where((x) => x.id > 0).toList();
      final claveCache = q.trim().toLowerCase();
      if (_cacheGlobal.length >= 20) {
        _cacheGlobal.remove(_cacheGlobal.keys.first);
      }
      _cacheGlobal[claveCache] = (msgs: msgs, cts: cts);
      setState(() {
        _buscandoGlobal = false;
        _msgsGlobales = msgs;
        _contactosGlobales = cts;
      });
    } catch (_) {
      if (!mounted || gen != _genGlobal) return;
      setState(() => _buscandoGlobal = false);
    }
  }

  Future<void> _abrirContactoGlobal(_ContactoGlobal ct) async {
    final chats = context.read<ChatsEstado>();
    final mensajero = ScaffoldMessenger.of(context);
    final (conv, error) = await chats.iniciarCon(ct.id, ct.nombre);
    if (!mounted) return;
    if (conv == null) {
      mensajero.showSnackBar(SnackBar(content: Text(error ?? 'No se pudo abrir la conversación.')));
      return;
    }
    _abrir(conv);
  }

  /// El calendario del buscador de chats: elige un día y filtra con el servidor (`ajax/buscar_chats_fecha`) o en local.
  Future<void> _elegirFechaBusqueda() async {
    final hoy = DateTime.now();
    final actual = _fechaBusqueda;
    final f = await showDatePicker(
      context: context,
      initialDate: actual != null && !actual.isAfter(hoy) ? actual : hoy,
      firstDate: DateTime(2020),
      lastDate: hoy,
      helpText: 'Buscar chats por fecha',
      cancelText: 'Cancelar',
      confirmText: 'Elegir',
    );
    if (f == null || !mounted) return;
    if (!_buscando) setState(() => _buscando = true);
    await _buscarPorFecha(DateTime(f.year, f.month, f.day));
  }

  Future<void> _buscarPorFecha(DateTime f) async {
    final gen = ++_genFecha;
    final api = context.read<AppEstado>().api;
    String dos(int n) => n.toString().padLeft(2, '0');
    setState(() {
      _fechaBusqueda = f;
      _buscandoFecha = true;
      _chatsDeFecha = null;
    });
    try {
      final r = await api.get('/ajax/buscar_chats_fecha', query: {'fecha': '${f.year}-${dos(f.month)}-${dos(f.day)}'});
      if (!mounted || gen != _genFecha || !_buscando) return;
      if (r['ok'] == true && r['chats'] is List) {
        final mapa = <int, _ResumenFecha>{};
        for (final x in aListaDeMapas(r['chats'])) {
          final cid = aInt(x['conversacion_id']);
          if (cid <= 0) continue;
          mapa[cid] = _ResumenFecha(
            primerMensajeId: aInt(x['primer_mensaje_id']),
            total: aInt(x['total']),
            ultimaFecha: aFecha(x['ultima_fecha']),
            texto: aTexto(x['texto']).trim(),
          );
        }
        setState(() {
          _chatsDeFecha = mapa;
          _buscandoFecha = false;
        });
        return;
      }
    } on ApiError {
      // Un servidor de antes o sin red: respalda filtrando con la fecha local de cada conversación.
    }
    if (!mounted || gen != _genFecha || !_buscando) return;
    setState(() {
      _chatsDeFecha = null;
      _buscandoFecha = false;
    });
  }

  void _quitarFechaBusqueda() {
    _genFecha++;
    setState(() {
      _fechaBusqueda = null;
      _chatsDeFecha = null;
      _buscandoFecha = false;
    });
  }

  Future<void> _refrescar(ChatsEstado e) async {
    unawaited(_celebraciones.cargar());
    await e.cargar();
    await e.cargarCarpetas();
    await e.cargarComunidades();
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<ChatsEstado>();
    final app = context.watch<AppEstado>();
    final todas = estado.conversaciones;
    final pestanas = _pestanasDe(estado);
    if (_actual >= pestanas.length) _actual = pestanas.length - 1;
    final abajo = MediaQuery.paddingOf(context).bottom;
    final enCarpetas = {for (final f in estado.carpetas) ...f.convs};
    final enComunidades = {for (final cm in estado.comunidades) ...cm.todosLosIds};
    final carpeta = _carpetaAbierta == null ? null : estado.carpetas.where((f) => f.id == _carpetaAbierta).firstOrNull;
    final comunidad = _comunidadAbierta == null ? null : estado.comunidades.where((cm) => cm.id == _comunidadAbierta).firstOrNull;
    final enSub = _verArchivados || carpeta != null || comunidad != null;

    Widget fila(Conversacion c, {_ResumenFecha? resumenFecha, VoidCallback? alTocar}) => _FilaChat(
          conversacion: c,
          enLinea: c.enLinea || estado.enLinea.contains(c.otroUsuarioId),
          escribiendo: estado.textoEscribiendo(c),
          elegido: _sel.contains(c.id),
          resumenFecha: resumenFecha,
          alTocar: alTocar ?? () => _sel.isEmpty ? _abrir(c) : _alternarSel(c),
          alMantener: () => _alternarSel(c),
        );

    Widget lista(List<Widget> filas, {String vacio = 'No hay chats aquí.'}) => RefreshIndicator(
          color: pal.tgAzul,
          onRefresh: () => _refrescar(estado),
          child: filas.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(top: 4, bottom: _buscando ? 16 : abajo + 96),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
                      child: Text(vacio, textAlign: TextAlign.center, style: TextStyle(color: pal.tgMensaje, fontSize: 14.5)),
                    ),
                  ],
                )
              : ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(top: 4, bottom: _buscando ? 16 : abajo + 96),
                  cacheExtent: 600,
                  itemCount: filas.length,
                  itemBuilder: (_, index) => filas[index],
                ),
        );

    final Widget cuerpo;
    if (estado.cargando) {
      cuerpo = Center(child: CircularProgressIndicator(color: pal.tgAzul));
    } else {
      final archivadas = todas.where((c) => c.archivado).toList();
      // Las pestañas se quedan montadas debajo de la búsqueda y de los archivados: al volver siguen donde estaban.
      final paginas = PageView.builder(
        controller: _paginas,
        itemCount: pestanas.length,
        onPageChanged: (i) => setState(() => _actual = i),
        itemBuilder: (context, i) {
          final p = pestanas[i];
          final chats = todas.where((c) => p.incluye(c, enCarpetas, enComunidades)).toList();
          final todos = p.clave == 'todos';
          final mostrarComunidades = (todos || p.clave == 'grupos' || p.clave == 'no_leidas') && estado.comunidades.isNotEmpty;
          final celebran = _celebraciones.visibles;
          final comunidadesVisibles = <Widget>[];
          if (mostrarComunidades) {
            for (final cm in estado.comunidades) {
              final chatsCom = todas.where((c) => cm.todosLosIds.contains(c.id) && !c.archivado).toList();
              if (p.clave == 'no_leidas' && !chatsCom.any((c) => c.noLeidos > 0 || c.menciones > 0 || c.comentarios > 0)) {
                continue;
              }
              comunidadesVisibles.add(
                _FilaComunidad(
                  key: ValueKey('com_fila_${cm.id}'),
                  comunidad: cm,
                  chats: chatsCom,
                  alTocar: () => setState(() => _comunidadAbierta = cm.id),
                  alMantener: estado.puedeGestionarComunidades ? () => _menuComunidad(estado, cm) : null,
                ),
              );
            }
          }
          return lista([
            if (todos && estado.cola.pendientes.isNotEmpty)
              Container(
                key: const ValueKey('banner_cola_offline'),
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule_send_rounded, size: 18, color: pal.oscuro(const Color(0xFF92400E))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${estado.cola.pendientes.length} ${estado.cola.pendientes.length == 1 ? 'envío esperando conexión' : 'envíos esperando conexión'}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF92400E))),
                      ),
                    ),
                    TextButton(
                      onPressed: estado.vaciarCola,
                      style: TextButton.styleFrom(
                        foregroundColor: pal.oscuro(const Color(0xFF92400E)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Reintentar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            // Quién celebra hoy, como la tarjeta de cumpleaños de Telegram (29 oct 2026).
            if (todos && _sel.isEmpty && celebran.isNotEmpty)
              TarjetaCelebraciones(
                celebraciones: celebran,
                alFelicitar: _felicitar,
                alVer: () => verCelebraciones(context, celebran, _felicitar),
                alCerrar: _celebraciones.cerrar,
              ),
            // Arriba de todo, como en la web: las comunidades (compartidas), las carpetas (personales) y los archivados.
            ...comunidadesVisibles,
            if (todos)
              for (final f in estado.carpetas)
                _FilaCarpeta(
                  carpeta: f,
                  chats: todas.where((c) => f.convs.contains(c.id) && !c.archivado).toList(),
                  alTocar: () => setState(() => _carpetaAbierta = f.id),
                  alMantener: () => _menuCarpeta(estado, f),
                ),
            if (todos && archivadas.isNotEmpty)
              _FilaArchivados(archivadas: archivadas, alTocar: () => setState(() => _verArchivados = true)),
            for (final c in chats) fila(c),
          ]);
        },
      );
      Widget? encima;
      if (_buscando) {
        final terminos = _terminos(_busqueda);
        final qVacio = terminos.isEmpty;
        final fecha = _fechaBusqueda;
        final mapaFecha = _chatsDeFecha;
        if (fecha != null) {
          if (_buscandoFecha) {
            encima = Center(child: CircularProgressIndicator(color: pal.tgAzul));
          } else {
            final halladas = todas.where((c) {
              if (mapaFecha != null) {
                final res = mapaFecha[c.id];
                if (res == null) return false;
                if (qVacio) return true;
                return _coincideTerminos('${c.titulo} ${c.subtitulo} ${c.ultimoMensajeTexto} ${res.texto}', terminos);
              }
              final f = c.fechaUltimoMensaje;
              if (f == null || !mismoDia(f, fecha)) return false;
              if (qVacio) return true;
              return _coincideTerminos('${c.titulo} ${c.subtitulo} ${c.ultimoMensajeTexto}', terminos);
            }).toList();
            if (mapaFecha != null) {
              halladas.sort((a, b) {
                final fa = mapaFecha[a.id]?.ultimaFecha ?? a.fechaUltimoMensaje ?? DateTime(2000);
                final fb = mapaFecha[b.id]?.ultimaFecha ?? b.fechaUltimoMensaje ?? DateTime(2000);
                return fb.compareTo(fa);
              });
            }
            final diaTxt = separadorDeDia(fecha).toLowerCase();
            encima = lista(
              [
                for (final c in halladas)
                  fila(
                    c,
                    resumenFecha: mapaFecha?[c.id],
                    alTocar: () => _abrir(c, fechaInicial: fecha, mensajeInicialId: mapaFecha?[c.id]?.primerMensajeId),
                  ),
              ],
              vacio: qVacio
                  ? 'No hay chats con mensajes del $diaTxt.'
                  : 'Ningún chat coincide con «${_busqueda.trim()}» el $diaTxt.',
            );
          }
        } else {
          final halladas = qVacio
              ? const <Conversacion>[]
              : todas.where((c) => _coincideTerminos('${c.titulo} ${c.subtitulo} ${c.ultimoMensajeTexto}', terminos)).toList();
          final privadosExistentes = {for (final c in todas) if (!c.esGrupo && c.otroUsuarioId > 0) c.otroUsuarioId};
          final contactosNuevos = qVacio
              ? const <_ContactoGlobal>[]
              : _contactosGlobales.where((ct) => !privadosExistentes.contains(ct.id)).toList();
          final porId = {for (final c in todas) c.id: c};
          final qTexto = _busqueda.trim();
          final filasBusqueda = <Widget>[
            if (halladas.isNotEmpty) _SeccionBusqueda('Chats (${halladas.length})'),
            for (final c in halladas) fila(c),
            if (contactosNuevos.isNotEmpty) _SeccionBusqueda('Contactos (${contactosNuevos.length})'),
            for (final ct in contactosNuevos)
              _FilaContactoGlobal(
                contacto: ct,
                q: qTexto,
                alTocar: () => _abrirContactoGlobal(ct),
              ),
            if (_buscandoGlobal)
              const _SeccionBusqueda('Mensajes · Buscando…')
            else if (_msgsGlobales.isNotEmpty) ...[
              _SeccionBusqueda('Mensajes encontrados (${_msgsGlobales.length})'),
              for (final m in _msgsGlobales)
                _FilaMensajeGlobal(
                  item: m,
                  q: qTexto,
                  alTocar: () {
                    final conv = porId[m.conversacionId];
                    if (conv != null) _abrir(conv, mensajeInicialId: m.id);
                  },
                ),
            ],
          ];
          encima = lista(
            filasBusqueda,
            vacio: qVacio ? 'Escribe el nombre de un chat, mensaje o elige una fecha.' : 'No se encontraron resultados.',
          );
        }
      } else if (comunidad != null) {
        final avisosConv = comunidad.avisosConvId == null
            ? null
            : todas.where((c) => c.id == comunidad.avisosConvId && !c.archivado).firstOrNull;
        final subgrupos = todas
            .where((c) =>
                !c.archivado &&
                c.id != comunidad.avisosConvId &&
                (comunidad.grupos.contains(c.id) || comunidad.misGrupos.contains(c.id)))
            .toList();
        encima = lista(
          [
            if (comunidad.descripcion.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFF1F5F9)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(comunidad.descripcion, style: TextStyle(fontSize: 13.5, color: pal.tgMensaje, height: 1.35)),
              ),
            if (avisosConv != null)
              _FilaAvisosComunidad(
                key: ValueKey('com_avisos_${comunidad.id}'),
                conversacion: avisosConv,
                alTocar: () => _abrir(avisosConv),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Grupos de la comunidad (${subgrupos.length})',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tgMensaje, letterSpacing: 0.2),
                    ),
                  ),
                  if (estado.puedeGestionarComunidades)
                    TextButton.icon(
                      key: ValueKey('com_gestionar_${comunidad.id}'),
                      onPressed: () => editarComunidad(context, chats: estado, comunidad: comunidad),
                      icon: Icon(Icons.edit_outlined, size: 16, color: pal.tgAzulTexto),
                      label: Text('Gestionar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tgAzulTexto)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                ],
              ),
            ),
            if (subgrupos.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: Text(
                  estado.puedeGestionarComunidades
                      ? 'Esta comunidad todavía no tiene subgrupos asignados. Toca «Gestionar» para agregar grupos.'
                      : 'Todavía no participas en subgrupos de esta comunidad.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: pal.tgMensaje, fontSize: 14),
                ),
              )
            else
              for (final c in subgrupos) fila(c),
          ],
          vacio: 'Esta comunidad aún no tiene chats visibles.',
        );
      } else if (carpeta != null) {
        encima = lista(
          [for (final c in todas.where((c) => carpeta.convs.contains(c.id) && !c.archivado)) fila(c)],
          vacio: 'Esta carpeta está vacía. Mantén pulsado un chat y elige «Carpetas…».',
        );
      } else if (_verArchivados) {
        encima = lista([for (final c in archivadas) fila(c)], vacio: 'No hay chats archivados.');
      }
      cuerpo = Stack(
        fit: StackFit.expand,
        children: [
          Offstage(offstage: encima != null, child: TickerMode(enabled: encima == null, child: paginas)),
          if (encima != null) Positioned.fill(child: ColoredBox(color: pal.fondo, child: encima)),
        ],
      );
    }

    return PopScope(
      canPop: !_buscando && !enSub && _sel.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_sel.isNotEmpty) {
          setState(_sel.clear);
        } else if (_buscando) {
          _cerrarBuscador();
        } else if (enSub) {
          _volver();
        }
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (_sel.isNotEmpty)
                    _CabeceraSeleccion(
                      elegidos: [for (final c in todas) if (_sel.contains(c.id)) c],
                      enCarpeta: carpeta,
                      puedeAdministrar: app.arranque?.administrar ?? false,
                      alCerrar: () => setState(_sel.clear),
                      alAccion: (accion) => _accionSel(estado, accion, carpeta, app.arranque?.administrar ?? false),
                    )
                  else if (_buscando) ...[
                    _CabeceraBuscador(
                      controlador: _buscador,
                      fechaActiva: _fechaBusqueda != null,
                      alElegirFecha: _elegirFechaBusqueda,
                      alEscribir: _alEscribirBusqueda,
                      alCerrar: _cerrarBuscador,
                    ),
                    if (_fechaBusqueda case final fecha?)
                      _BarraFechaBusqueda(
                        fecha: fecha,
                        cargando: _buscandoFecha,
                        resultados: _chatsDeFecha?.length,
                        alCambiar: _elegirFechaBusqueda,
                        alQuitar: _quitarFechaBusqueda,
                      ),
                  ]
                  else if (comunidad != null)
                    _CabeceraSub(
                      titulo: '${comunidad.icono} ${comunidad.nombre}'.trim(),
                      alVolver: _volver,
                      alOpciones: estado.puedeGestionarComunidades ? () => _menuComunidad(estado, comunidad) : null,
                    )
                  else if (carpeta != null)
                    _CabeceraSub(
                      titulo: '${carpeta.icono} ${carpeta.nombre}'.trim(),
                      alVolver: _volver,
                      alOpciones: () => _menuCarpeta(estado, carpeta),
                    )
                  else if (_verArchivados)
                    _CabeceraSub(titulo: 'Chats archivados', alVolver: _volver)
                  else
                    _Cabecera(
                      nombre: app.arranque?.nombre ?? '',
                      miId: app.arranque?.usuarioId ?? 0,
                      puedeCrearGrupo: app.arranque?.crearGrupo ?? false,
                      puedeGestionarComunidades: estado.puedeGestionarComunidades,
                      hayNoLeidos: estado.totalNoLeidos > 0,
                      alCumpleanos: _celebraciones.miCumpleanos == null
                          ? null
                          : () => mostrarSaludoCumpleanos(context, _celebraciones.miCumpleanos!),
                      campana: widget.campana,
                      alCampana: _abrirCampana,
                      alBuscar: _abrirBuscador,
                      alElegir: _menuMas,
                    ),
                  if (Apariencia.instancia.navidad) const LucesNavidad(),
                  if (!_buscando && !enSub)
                    _BarraPestanas(
                      pestanas: pestanas,
                      // Cuántos mensajes sin leer; incluye los que van dentro de carpetas y comunidades.
                      contadores: [
                        for (final p in pestanas)
                          todas
                              .where((c) =>
                                  p.incluye(c, enCarpetas, enComunidades) ||
                                  (p.clave == 'todos' && (enCarpetas.contains(c.id) || enComunidades.contains(c.id)) && !c.archivado) ||
                                  (p.clave == 'grupos' && enComunidades.contains(c.id) && c.esGrupo && !c.archivado) ||
                                  (p.clave == 'no_leidas' &&
                                      enComunidades.contains(c.id) &&
                                      !c.archivado &&
                                      (c.noLeidos > 0 || c.menciones > 0 || c.comentarios > 0)))
                              .fold(0, (a, c) => a + c.noLeidos),
                      ],
                      actual: _actual,
                      paginas: _paginas,
                      alElegir: _irA,
                    ),
                  if (estado.error != null)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(10)),
                      child: Text('${estado.error} · reintentando…', style: TextStyle(color: pal.oscuro(Color(0xFF92400E)), fontSize: 12.5)),
                    ),
                  Expanded(child: cuerpo),
                ],
              ),
            ),
            // De día, sobre la lista blanca, la nieve va en un azul muy claro: blanca no se vería.
            if (Apariencia.instancia.navidad) NieveCayendo(copos: 16, color: pal.nocturno ? const Color(0xFFFFFFFF) : const Color(0xFFB5D5E8)),
            if (!_buscando && !enSub)
              Positioned(
                right: 16,
                bottom: abajo + 16,
                child: _BotonLapiz(alTocar: _nuevoMensaje),
              ),
          ],
        ),
      ),
    );
  }
}

/// La cabecera de Telegram: el avatar propio, el nombre de la app en azul, la campana, la lupa y el «⋮».
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.nombre,
    required this.miId,
    required this.puedeCrearGrupo,
    this.puedeGestionarComunidades = false,
    this.hayNoLeidos = false,
    this.alCumpleanos,
    this.campana,
    required this.alCampana,
    required this.alBuscar,
    required this.alElegir,
  });

  final String nombre;
  final int miId;
  final bool puedeCrearGrupo;
  final bool puedeGestionarComunidades;
  final bool hayNoLeidos;
  final VoidCallback? alCumpleanos;
  final CampanaEstado? campana;
  final ValueChanged<CampanaEstado> alCampana;
  final VoidCallback alBuscar;
  final ValueChanged<String> alElegir;

  /// «GHM Chat», con el gorro de Navidad sobre la G mientras dure el tema.
  Widget _nombreDeLaApp() {
    final nombre = Text('GHM Chat', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: pal.tgAzulTexto, letterSpacing: -0.2));
    return Apariencia.instancia.navidad ? Align(alignment: Alignment.centerLeft, child: ConGorro(child: nombre)) : nombre;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: 14),
          if (nombre.isNotEmpty) ...[Avatar(id: miId, titulo: nombre, radio: 17, usuarioId: miId), const SizedBox(width: 12)],
          Expanded(
            child: _nombreDeLaApp(),
          ),
          if (alCumpleanos != null)
            IconButton(
              key: const ValueKey('btn_mi_cumpleanos'),
              tooltip: 'Ver mi saludo de cumpleaños',
              onPressed: alCumpleanos,
              icon: const Text('🎂', style: TextStyle(fontSize: 19)),
            ),
          if (campana case final c?) BotonCampana(campana: c, alTocar: () => alCampana(c)),
          IconButton(tooltip: 'Buscar', onPressed: alBuscar, icon: Icon(Icons.search_rounded, color: pal.tgIconoGris, size: 25)),
          PopupMenuButton<String>(
            tooltip: 'Más',
            icon: Icon(Icons.more_vert_rounded, color: pal.tgIconoGris),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: alElegir,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'modo',
                child: _OpcionMenu(pal.nocturno ? Icons.light_mode_outlined : Icons.dark_mode_outlined, pal.nocturno ? 'Modo diurno' : 'Modo nocturno'),
              ),
              if (puedeCrearGrupo) const PopupMenuItem(value: 'grupo', child: _OpcionMenu(Icons.group_add_outlined, 'Nuevo grupo')),
              if (puedeGestionarComunidades)
                const PopupMenuItem(
                  key: ValueKey('menu_nueva_comunidad'),
                  value: 'comunidad',
                  child: _OpcionMenu(Icons.groups_outlined, 'Nueva comunidad'),
                ),
              const PopupMenuItem(value: 'notas', child: _OpcionMenu(Icons.bookmark_border_rounded, 'Mensajes guardados')),
              if (hayNoLeidos)
                const PopupMenuItem(
                  key: ValueKey('menu_marcar_todos_leidos'),
                  value: 'leer_todos',
                  child: _OpcionMenu(Icons.done_all_rounded, 'Marcar todos como leídos'),
                ),
              const PopupMenuItem(value: 'carpeta', child: _OpcionMenu(Icons.create_new_folder_outlined, 'Nueva carpeta')),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _OpcionMenu extends StatelessWidget {
  const _OpcionMenu(this.icono, this.texto);

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icono, color: pal.tgIconoGris, size: 22),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            texto,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, color: pal.tgNombre),
          ),
        ),
      ],
    );
  }
}

class _CabeceraBuscador extends StatelessWidget {
  const _CabeceraBuscador({
    required this.controlador,
    required this.fechaActiva,
    required this.alElegirFecha,
    required this.alEscribir,
    required this.alCerrar,
  });

  final TextEditingController controlador;
  final bool fechaActiva;
  final VoidCallback alElegirFecha;
  final ValueChanged<String> alEscribir;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(tooltip: 'Cerrar la búsqueda', onPressed: alCerrar, icon: Icon(Icons.arrow_back_rounded, color: pal.tgIconoGris)),
          Expanded(
            child: TextField(
              controller: controlador,
              autofocus: true,
              onChanged: alEscribir,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 17, color: pal.tgNombre),
              cursorColor: pal.tgAzul,
              decoration: InputDecoration(
                hintText: fechaActiva ? 'Filtrar chats de esta fecha' : 'Buscar',
                hintStyle: TextStyle(color: pal.tgHora, fontSize: 17),
                border: InputBorder.none,
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controlador,
            builder: (context, _) => controlador.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Borrar',
                    icon: Icon(Icons.close_rounded, color: pal.tgIconoGris),
                    onPressed: () {
                      controlador.clear();
                      alEscribir('');
                    },
                  ),
          ),
          IconButton(
            key: const ValueKey('chats_buscador_fecha'),
            tooltip: 'Buscar por fecha',
            onPressed: alElegirFecha,
            icon: Icon(Icons.calendar_month_rounded, color: fechaActiva ? pal.tgAzulTexto : pal.tgIconoGris),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _BarraFechaBusqueda extends StatelessWidget {
  const _BarraFechaBusqueda({
    required this.fecha,
    required this.cargando,
    this.resultados,
    required this.alCambiar,
    required this.alQuitar,
  });

  final DateTime fecha;
  final bool cargando;
  final int? resultados;
  final VoidCallback alCambiar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final dia = separadorDeDia(fecha);
    final cuenta = !cargando && resultados != null
        ? ' · ${resultados == 1 ? '1 chat' : '$resultados chats'}'
        : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: [
          Material(
            color: pal.seleccion,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: alCambiar,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_month_rounded, size: 16, color: pal.tgAzulTexto),
                    const SizedBox(width: 6),
                    Text(
                      '$dia$cuenta',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tgAzulTexto),
                    ),
                    if (cargando) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2, color: pal.tgAzulTexto),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: const ValueKey('chats_buscador_fecha_quitar'),
            tooltip: 'Quitar fecha',
            onPressed: alQuitar,
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close_rounded, size: 19, color: pal.tgIconoGris),
          ),
        ],
      ),
    );
  }
}

/// La cabecera del modo selección, como Telegram: la X, cuántos van (el número se desliza al cambiar) y lo que se
/// hace con todos. Lo que no cabe va al ⋮; «Más opciones» (el menú de siempre) solo con uno elegido.
class _CabeceraSeleccion extends StatelessWidget {
  const _CabeceraSeleccion({
    required this.elegidos,
    required this.enCarpeta,
    required this.puedeAdministrar,
    required this.alCerrar,
    required this.alAccion,
  });

  final List<Conversacion> elegidos;
  final Carpeta? enCarpeta;
  final bool puedeAdministrar;
  final VoidCallback alCerrar;
  final ValueChanged<String> alAccion;

  @override
  Widget build(BuildContext context) {
    final n = elegidos.length;
    final silenciados = n > 0 && elegidos.every((c) => c.silenciado);
    final fijados = n > 0 && elegidos.every((c) => c.favorito);
    final archivados = n > 0 && elegidos.every((c) => c.archivado);
    final tieneNoLeidos = elegidos.any((c) => c.noLeidos > 0);
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(tooltip: 'Cancelar la selección', icon: Icon(Icons.close_rounded, color: pal.tgIconoGris), onPressed: alCerrar),
          const SizedBox(width: 6),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              switchInCurve: const Cubic(0.23, 1, 0.32, 1),
              switchOutCurve: Curves.easeOut,
              transitionBuilder: (hijo, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(a), child: hijo),
              ),
              layoutBuilder: (actual, previos) => Stack(alignment: Alignment.centerLeft, children: [...previos, if (actual != null) actual]),
              child: Text('$n', key: ValueKey(n), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.tgNombre)),
            ),
          ),
          if (tieneNoLeidos)
            IconButton(
              key: const ValueKey('btn_sel_marcar_leidos'),
              tooltip: 'Marcar como leídos',
              icon: Icon(Icons.done_all_rounded, color: pal.tgIconoGris),
              onPressed: () => alAccion('marcar_leidos'),
            ),
          IconButton(
            tooltip: fijados ? 'Desfijar' : 'Fijar arriba',
            icon: Icon(fijados ? Icons.push_pin : Icons.push_pin_outlined, color: pal.tgIconoGris),
            onPressed: () => alAccion('fijar'),
          ),
          IconButton(
            tooltip: silenciados ? 'Quitar el silencio' : 'Silenciar',
            icon: Icon(silenciados ? Icons.volume_up_outlined : Icons.volume_off_outlined, color: pal.tgIconoGris),
            onPressed: () => alAccion('silenciar'),
          ),
          IconButton(tooltip: 'Quitar', icon: Icon(Icons.delete_outline_rounded, color: pal.tgIconoGris), onPressed: () => alAccion('eliminar')),
          PopupMenuButton<String>(
            tooltip: 'Más',
            icon: Icon(Icons.more_vert_rounded, color: pal.tgIconoGris),
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: alAccion,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'archivar',
                child: _OpcionMenu(archivados ? Icons.unarchive_outlined : Icons.archive_outlined, archivados ? 'Desarchivar' : 'Archivar'),
              ),
              const PopupMenuItem(value: 'carpeta', child: _OpcionMenu(Icons.create_new_folder_outlined, 'Añadir a una carpeta')),
              if (enCarpeta != null)
                PopupMenuItem(value: 'quitar_carpeta', child: _OpcionMenu(Icons.folder_off_outlined, 'Quitar de «${enCarpeta!.nombre}»')),
              if (n == 1) const PopupMenuItem(value: 'mas', child: _OpcionMenu(Icons.tune_rounded, 'Más opciones')),
            ],
          ),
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
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(tooltip: 'Volver', icon: Icon(Icons.arrow_back_rounded, color: pal.tgIconoGris), onPressed: alVolver),
          const SizedBox(width: 6),
          Expanded(
            child: Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: pal.tgNombre)),
          ),
          if (alOpciones != null)
            IconButton(tooltip: 'Opciones de la carpeta', icon: Icon(Icons.more_vert_rounded, color: pal.tgIconoGris), onPressed: alOpciones),
        ],
      ),
    );
  }
}

/// Las pestañas en pastillas, con la pastilla azul clara que se desliza de una a otra siguiendo la página (también a
/// mitad de un deslizamiento) y la fila que se corre para que la elegida se vea siempre.
class _BarraPestanas extends StatefulWidget {
  const _BarraPestanas({
    required this.pestanas,
    required this.contadores,
    required this.actual,
    required this.paginas,
    required this.alElegir,
  });

  final List<_Pestana> pestanas;
  final List<int> contadores;
  final int actual;
  final PageController paginas;
  final ValueChanged<int> alElegir;

  @override
  State<_BarraPestanas> createState() => _BarraPestanasState();
}

class _BarraPestanasState extends State<_BarraPestanas> {
  final _desliza = ScrollController();
  final _fila = GlobalKey();
  List<GlobalKey> _llaves = [];
  List<Rect> _rectos = const [];

  @override
  void dispose() {
    _desliza.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_BarraPestanas viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.actual != widget.actual) WidgetsBinding.instance.addPostFrameCallback((_) => _mostrarElegida());
  }

  /// Dónde quedó cada pastilla dentro de la fila (para la pastilla que se desliza).
  void _medir() {
    final fila = _fila.currentContext?.findRenderObject();
    if (fila is! RenderBox || !mounted) return;
    final rectos = <Rect>[];
    for (final k in _llaves) {
      final r = k.currentContext?.findRenderObject();
      if (r is! RenderBox || !r.hasSize) return;
      rectos.add(r.localToGlobal(Offset.zero, ancestor: fila) & r.size);
    }
    if (rectos.length != _rectos.length || [for (var i = 0; i < rectos.length; i++) rectos[i] != _rectos[i]].any((x) => x)) {
      setState(() => _rectos = rectos);
    }
  }

  void _mostrarElegida() {
    if (!mounted || !_desliza.hasClients || widget.actual >= _rectos.length) return;
    final r = _rectos[widget.actual];
    final ancho = _desliza.position.viewportDimension;
    final destino = (r.center.dx + 12 - ancho / 2).clamp(0.0, _desliza.position.maxScrollExtent);
    _desliza.animateTo(destino, duration: const Duration(milliseconds: 260), curve: tgMovimiento);
  }

  @override
  Widget build(BuildContext context) {
    if (_llaves.length != widget.pestanas.length) {
      _llaves = [for (final _ in widget.pestanas) GlobalKey()];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _medir());
    return SizedBox(
      height: 46,
      child: SingleChildScrollView(
        controller: _desliza,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Stack(
          key: _fila,
          children: [
            if (_rectos.length == widget.pestanas.length)
              AnimatedBuilder(
                animation: widget.paginas,
                builder: (context, _) {
                  final pagina = widget.paginas.hasClients && widget.paginas.position.haveDimensions
                      ? (widget.paginas.page ?? widget.actual.toDouble())
                      : widget.actual.toDouble();
                  final i = pagina.floor().clamp(0, _rectos.length - 1);
                  final j = pagina.ceil().clamp(0, _rectos.length - 1);
                  final r = Rect.lerp(_rectos[i], _rectos[j], pagina - pagina.floor())!;
                  return Positioned.fromRect(
                    rect: r,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: pal.seleccion, borderRadius: BorderRadius.circular(18)),
                    ),
                  );
                },
              ),
            Row(
              children: [
                for (var i = 0; i < widget.pestanas.length; i++)
                  KeyedSubtree(
                    key: _llaves[i],
                    child: _Chip(
                      pestana: widget.pestanas[i],
                      contador: i < widget.contadores.length ? widget.contadores[i] : 0,
                      elegida: i == widget.actual,
                      alTocar: () => widget.alElegir(i),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.pestana, required this.contador, required this.elegida, required this.alTocar});

  final _Pestana pestana;
  final int contador;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final color = elegida ? pal.tgAzulTexto : pal.tgIconoGris;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pestana.icono.isNotEmpty) ...[Text(pestana.icono, style: const TextStyle(fontSize: 14)), const SizedBox(width: 5)],
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 180),
              style: TextStyle(fontFamily: 'Inter', fontSize: 14.5, fontWeight: elegida ? FontWeight.w600 : FontWeight.w500, color: pal.oscuro(color)),
              child: Text(pestana.texto),
            ),
            if (contador > 0) ...[
              const SizedBox(width: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 19,
                constraints: const BoxConstraints(minWidth: 19),
                padding: const EdgeInsets.symmetric(horizontal: 5),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: elegida ? pal.tgAzul : pal.tgContadorSilenciado, borderRadius: BorderRadius.circular(10)),
                child: Text(contador > 9999 ? '9999+' : '$contador', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white, height: 1)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// El botón redondo azul del lápiz, como el de Telegram (con su sombra y un pequeño hundimiento al tocarlo).
class _BotonLapiz extends StatefulWidget {
  const _BotonLapiz({required this.alTocar});

  final VoidCallback alTocar;

  @override
  State<_BotonLapiz> createState() => _BotonLapizState();
}

class _BotonLapizState extends State<_BotonLapiz> {
  bool _apretado = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Nuevo mensaje',
      child: GestureDetector(
        onTapDown: (_) => setState(() => _apretado = true),
        onTapCancel: () => setState(() => _apretado = false),
        onTapUp: (_) => setState(() => _apretado = false),
        onTap: widget.alTocar,
        child: AnimatedScale(
          scale: _apretado ? 0.92 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: pal.tgAzul,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Color(0x4D229AF0), blurRadius: 16, offset: Offset(0, 6))],
            ),
            child: Icon(Icons.edit_rounded, color: Colors.white, size: 25),
          ),
        ),
      ),
    );
  }
}

/// «Chats archivados» arriba de todos, como en Telegram: el avatar gris del archivo y los nombres de lo que hay dentro.
class _FilaArchivados extends StatelessWidget {
  const _FilaArchivados({required this.archivadas, required this.alTocar});

  final List<Conversacion> archivadas;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final sinLeer = archivadas.fold(0, (a, c) => a + c.noLeidos);
    return _Fila(
      alTocar: alTocar,
      avatar: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(color: Color(0xFFB8C2CC), shape: BoxShape.circle),
        child: Icon(Icons.archive_rounded, color: Colors.white, size: 26),
      ),
      titulo: 'Chats archivados',
      linea: Text(
        archivadas.map((c) => c.titulo).take(3).join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, color: pal.tgMensaje),
      ),
      derecha: sinLeer > 0 ? _Contador(n: sinLeer, silenciado: true) : null,
    );
  }
}

/// Una carpeta en la lista, como en la web: su emoji, dos nombres +N, la suma de lo no leído, la «@» si hay menciones
/// y la hora del último mensaje.
/// Una comunidad en la lista de chats (estilo WhatsApp Communities): agrupa su canal de Avisos y subgrupos.
class _FilaComunidad extends StatelessWidget {
  const _FilaComunidad({
    super.key,
    required this.comunidad,
    required this.chats,
    required this.alTocar,
    this.alMantener,
  });

  final Comunidad comunidad;
  final List<Conversacion> chats;
  final VoidCallback alTocar;
  final VoidCallback? alMantener;

  @override
  Widget build(BuildContext context) {
    final noLeidos = chats.fold(0, (a, c) => a + c.noLeidos);
    final menciones = chats.fold(0, (a, c) => a + c.menciones);
    final comentarios = chats.fold(0, (a, c) => a + c.comentarios);
    final ordenados = [...chats]
      ..sort((a, b) => (b.fechaUltimoMensaje ?? DateTime(2000)).compareTo(a.fechaUltimoMensaje ?? DateTime(2000)));
    final ultima = ordenados.isEmpty ? null : ordenados.first.fechaUltimoMensaje;
    final subgruposN = comunidad.totalGrupos > 0 ? comunidad.totalGrupos : comunidad.grupos.length;
    final resumen = ordenados.isNotEmpty && ordenados.first.ultimoMensajeTexto.isNotEmpty
        ? '${ordenados.first.titulo}: ${vistaPrevia(ordenados.first).texto}'
        : (subgruposN == 0 ? 'Comunidad · Avisos' : 'Comunidad · $subgruposN ${subgruposN == 1 ? 'grupo' : 'grupos'}');

    return _Fila(
      alTocar: alTocar,
      alMantener: alMantener,
      avatar: Container(
        width: 54,
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFCCFBF1)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: pal.claro(const Color(0xFF5EEAD4)), width: 1.2),
        ),
        child: Text(comunidad.icono, style: const TextStyle(fontSize: 25)),
      ),
      titulo: comunidad.nombre,
      hora: ultima == null ? null : fechaDeLista(ultima),
      linea: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFCCFBF1)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Comunidad',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0F766E))),
            ),
          ),
          Expanded(
            child: Text(resumen, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: pal.tgMensaje)),
          ),
        ],
      ),
      derecha: noLeidos > 0 || menciones > 0 || comentarios > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (comentarios > 0) InsigniaComentarios(n: comentarios, conMargen: menciones > 0 || noLeidos > 0),
                if (menciones > 0)
                  Container(
                    width: 22,
                    height: 22,
                    margin: EdgeInsets.only(right: noLeidos > 0 ? 5 : 0),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle),
                    child: const Text('@', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, height: 1)),
                  ),
                if (noLeidos > 0) _Contador(n: noLeidos, silenciado: false),
              ],
            )
          : null,
    );
  }
}

/// El canal destacado de «Avisos» arriba dentro de una comunidad.
class _FilaAvisosComunidad extends StatelessWidget {
  const _FilaAvisosComunidad({super.key, required this.conversacion, required this.alTocar});

  final Conversacion conversacion;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final v = vistaPrevia(c);
    final horaMostrada = c.fechaUltimoMensaje == null ? null : fechaDeLista(c.fechaUltimoMensaje!);
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF0FDFA)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFF99F6E4))),
      ),
      child: _Fila(
        alTocar: alTocar,
        avatar: Container(
          width: 50,
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: pal.oscuro(const Color(0xFF0F766E)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Text('📢', style: TextStyle(fontSize: 23)),
        ),
        titulo: 'Avisos',
        hora: horaMostrada,
        linea: Text(
          v.texto.isNotEmpty ? (v.autor != null ? '${v.autor}: ${v.texto}' : v.texto) : 'Anuncios oficiales de la comunidad',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14.5, color: pal.oscuro(const Color(0xFF115E59))),
        ),
        derecha: c.noLeidos > 0 || c.menciones > 0
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.menciones > 0)
                    Container(
                      width: 22,
                      height: 22,
                      margin: EdgeInsets.only(right: c.noLeidos > 0 ? 5 : 0),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle),
                      child: const Text('@', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, height: 1)),
                    ),
                  if (c.noLeidos > 0) _Contador(n: c.noLeidos, silenciado: c.silenciado),
                ],
              )
            : (!c.puedeEscribir
                ? Icon(Icons.lock_outline_rounded, size: 16, color: pal.oscuro(const Color(0xFF0F766E)))
                : null),
      ),
    );
  }
}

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
    final comentarios = chats.fold(0, (a, c) => a + c.comentarios);
    final ordenados = [...chats]..sort((a, b) => (b.fechaUltimoMensaje ?? DateTime(2000)).compareTo(a.fechaUltimoMensaje ?? DateTime(2000)));
    final nombres = ordenados.take(2).map((c) => c.titulo).join(', ');
    final resto = ordenados.length > 2 ? ' +${ordenados.length - 2}' : '';
    final ultima = ordenados.isEmpty ? null : ordenados.first.fechaUltimoMensaje;
    return _Fila(
      alTocar: alTocar,
      alMantener: alMantener,
      avatar: Container(
        width: 54,
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: pal.seleccion, shape: BoxShape.circle),
        child: Text(carpeta.icono.isEmpty ? '📁' : carpeta.icono, style: const TextStyle(fontSize: 25)),
      ),
      titulo: carpeta.nombre,
      hora: ultima == null ? null : fechaDeLista(ultima),
      linea: Text(chats.isEmpty ? 'Vacía' : '$nombres$resto', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: pal.tgMensaje)),
      derecha: noLeidos > 0 || menciones > 0 || comentarios > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (comentarios > 0) InsigniaComentarios(n: comentarios, conMargen: menciones > 0 || noLeidos > 0),
                if (menciones > 0)
                  Container(
                    width: 22,
                    height: 22,
                    margin: EdgeInsets.only(right: noLeidos > 0 ? 5 : 0),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle),
                    child: Text('@', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, height: 1)),
                  ),
                if (noLeidos > 0) _Contador(n: noLeidos, silenciado: false),
              ],
            )
          : null,
    );
  }
}

/// El cuerpo común de una fila: avatar de 54, nombre y hora arriba, la línea gris abajo y lo de la derecha.
class _Fila extends StatelessWidget {
  const _Fila({
    required this.avatar,
    required this.titulo,
    required this.linea,
    required this.alTocar,
    this.alMantener,
    this.hora,
    this.iconosTitulo = const [],
    this.derecha,
    this.antesDeLaHora,
    this.elegido = false,
  });

  final Widget avatar;

  /// Elegido en el modo selección: fondo azulado y la marca sobre el avatar.
  final bool elegido;
  final String titulo;
  final Widget linea;
  final VoidCallback alTocar;
  final VoidCallback? alMantener;
  final String? hora;
  final List<IconData> iconosTitulo;
  final Widget? derecha;
  final Widget? antesDeLaHora;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: elegido ? pal.tgSeleccion : Colors.transparent,
      child: InkWell(
      onTap: alTocar,
      onLongPress: alMantener,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, right: 12),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  avatar,
                  // La marca de elegido: entra con una escala corta desde 0,9 (nada aparece de la nada).
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: AnimatedOpacity(
                      opacity: elegido ? 1 : 0,
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      child: AnimatedScale(
                        scale: elegido ? 1 : 0.9,
                        duration: const Duration(milliseconds: 160),
                        curve: const Cubic(0.23, 1, 0.32, 1),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle, border: Border.all(color: pal.fondo, width: 2)),
                          child: Icon(Icons.check_rounded, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 9, 12, 9),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(text: titulo),
                              for (final i in iconosTitulo)
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Padding(padding: const EdgeInsets.only(left: 4), child: Icon(i, size: 15, color: pal.tgContadorSilenciado)),
                                ),
                            ]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: pal.tgNombre, letterSpacing: -0.1, height: 1.25),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (antesDeLaHora != null) Padding(padding: const EdgeInsets.only(top: 2), child: antesDeLaHora!),
                        if (hora != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(hora!, style: TextStyle(fontSize: 13, color: pal.tgHora))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(child: linea),
                        if (derecha != null) Padding(padding: const EdgeInsets.only(left: 8), child: derecha!),
                      ],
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

/// La vista previa de una fila: quién (en un grupo, o «Tú») y qué. El servidor la manda junta, «Ana: hola» o
/// «Tú: hola» (`chat_helpers.php`); se parte por el primer «: », que un nombre no lleva.
({String? autor, String texto, bool mio}) vistaPrevia(Conversacion c) {
  final t = c.ultimoMensajeTexto;
  // Una ubicación mandada como texto de respaldo (14 nov 2026) dice «📍 su dirección», sin el enlace largo.
  String limpio(String s) => vistaDeUbicacionEnTexto(s) ?? sinFormato(s);
  if (t.isEmpty) return (autor: null, texto: c.subtitulo, mio: false);
  if (t.startsWith('⚙️')) return (autor: null, texto: sinFormato(t.replaceFirst('⚙️', '').trim()), mio: false);
  if (t.startsWith('Tú: ')) return (autor: 'Tú', texto: limpio(t.substring(4)), mio: true);
  final i = t.indexOf(': ');
  if (i >= 0 && i <= 60 && !t.substring(0, i).contains('\n')) {
    final autor = t.substring(0, i).trim();
    final resto = limpio(t.substring(i + 2));
    // En un privado no hace falta decir quién: es la persona del chat.
    return (autor: c.esGrupo && autor.isNotEmpty ? autor : null, texto: resto, mio: false);
  }
  return (autor: null, texto: limpio(t), mio: false);
}

class _ResumenFecha {
  const _ResumenFecha({required this.primerMensajeId, required this.total, this.ultimaFecha, this.texto = ''});

  final int primerMensajeId;
  final int total;
  final DateTime? ultimaFecha;
  final String texto;
}

class _FilaChat extends StatelessWidget {
  const _FilaChat({
    required this.conversacion,
    required this.enLinea,
    required this.alTocar,
    required this.alMantener,
    this.escribiendo,
    this.elegido = false,
    this.resumenFecha,
  });

  final Conversacion conversacion;
  final bool enLinea;
  final VoidCallback alTocar;
  final VoidCallback alMantener;

  /// Quién está escribiendo ahí ahora mismo (el timbre de Ably).
  final String? escribiendo;

  /// Elegido en el modo selección.
  final bool elegido;

  /// Resumen de actividad de la fecha filtrada (cuando viene de `ajax/buscar_chats_fecha`).
  final _ResumenFecha? resumenFecha;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final res = resumenFecha;
    final escribe = escribiendo;
    final v = vistaPrevia(c);
    final Widget linea;
    if (escribe != null) {
      linea = Text(escribe, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: pal.tgAzulTexto));
    } else if (res != null && res.texto.isNotEmpty) {
      linea = Text(res.texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: pal.tgMensaje));
    } else {
      linea = Text.rich(
        TextSpan(children: [
          if (v.autor != null) TextSpan(text: '${v.autor}: ', style: TextStyle(color: pal.tgAzulTexto)),
          TextSpan(text: v.texto),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, color: pal.tgMensaje),
      );
    }
    final Widget? derecha;
    if (res != null) {
      derecha = res.total > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: pal.seleccion, borderRadius: BorderRadius.circular(11)),
              child: Text(
                '${res.total} msj',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tgAzulTexto),
              ),
            )
          : null;
    } else if (c.menciones > 0 || c.noLeidos > 0 || c.comentarios > 0) {
      derecha = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Los comentarios nuevos de sus fichas: el 💬 naranja con cuántos (10 nov 2026, como la web).
          if (c.comentarios > 0) InsigniaComentarios(n: c.comentarios, conMargen: c.menciones > 0 || c.noLeidos > 0),
          if (c.menciones > 0)
            Container(
              width: 22,
              height: 22,
              margin: EdgeInsets.only(right: c.noLeidos > 0 ? 5 : 0),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: pal.tgAzul, shape: BoxShape.circle),
              child: Text('@', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, height: 1)),
            ),
          if (c.noLeidos > 0) _Contador(n: c.noLeidos, silenciado: c.silenciado),
        ],
      );
    } else if (c.favorito) {
      derecha = Transform.rotate(angle: 0.6, child: Icon(Icons.push_pin_rounded, size: 18, color: pal.tgFijado));
    } else {
      derecha = null;
    }
    final horaMostrada = res?.ultimaFecha != null
        ? horaCorta(res!.ultimaFecha!)
        : (c.fechaUltimoMensaje == null ? null : fechaDeLista(c.fechaUltimoMensaje!));
    return _Fila(
      avatar: Avatar(
        // El color es el de la persona en un privado (el mismo de su nombre en los grupos) y el del chat en un grupo.
        id: c.esGrupo || c.otroUsuarioId == 0 ? c.id : c.otroUsuarioId,
        titulo: c.titulo,
        radio: 27,
        icono: c.esPropia ? Icons.bookmark_rounded : null,
        enLinea: !c.esGrupo && !c.esPropia && enLinea,
        foto: c.esPropia ? null : c.foto,
        usuarioId: c.esGrupo || c.esPropia ? null : c.otroUsuarioId,
      ),
      elegido: elegido,
      titulo: c.titulo,
      iconosTitulo: [if (c.silenciado) Icons.volume_off_rounded],
      antesDeLaHora: res == null && v.mio && escribe == null
          ? Padding(
              padding: EdgeInsets.only(right: 3),
              child: Icon(Icons.done_rounded, size: 16, color: pal.oscuro(tgPalomitasLista)),
            )
          : null,
      hora: horaMostrada,
      linea: linea,
      derecha: derecha,
      alTocar: alTocar,
      alMantener: alMantener,
    );
  }
}

class _Contador extends StatelessWidget {
  const _Contador({required this.n, required this.silenciado});

  final int n;
  final bool silenciado;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: silenciado ? pal.tgContadorSilenciado : pal.tgAzul, borderRadius: BorderRadius.circular(11)),
      child: Text(n > 9999 ? '9999+' : '$n', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700, height: 1)),
    );
  }
}

/// El 💬 naranja de la lista de chats (10 nov 2026, el usuario: «un símbolo de mensaje en naranja con la cantidad de
/// comentarios»): cuántos comentarios nuevos tienen las fichas de ese chat. Naranja como la «@» de la web, con su globo.
class InsigniaComentarios extends StatelessWidget {
  const InsigniaComentarios({super.key, required this.n, this.conMargen = false});

  final int n;
  final bool conMargen;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('chat_coment_nuevos'),
      height: 22,
      margin: EdgeInsets.only(right: conMargen ? 5 : 0),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: const Color(0xFFF97316), borderRadius: BorderRadius.circular(11)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mode_comment_rounded, size: 13, color: Colors.white),
          const SizedBox(width: 3),
          Text(n > 99 ? '99+' : '$n', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800, height: 1)),
        ],
      ),
    );
  }
}

class _ResultadoMsgGlobal {
  const _ResultadoMsgGlobal({
    required this.id,
    required this.conversacionId,
    required this.conversacionTitulo,
    required this.conversacionTipo,
    required this.conversacionFoto,
    required this.archivado,
    required this.autor,
    this.autorFoto,
    required this.esMio,
    required this.fecha,
    required this.texto,
  });

  factory _ResultadoMsgGlobal.fromJson(Map<String, dynamic> j) => _ResultadoMsgGlobal(
        id: aInt(j['id']),
        conversacionId: aInt(j['conversacion_id']),
        conversacionTitulo: aTexto(j['conversacion_titulo']).trim(),
        conversacionTipo: aTexto(j['conversacion_tipo']).trim(),
        conversacionFoto: aTexto(j['conversacion_foto']).trim().isEmpty ? null : aTexto(j['conversacion_foto']).trim(),
        archivado: aBool(j['archivado']),
        autor: aTexto(j['autor']).trim(),
        autorFoto: aTexto(j['autor_foto']).trim().isEmpty ? null : aTexto(j['autor_foto']).trim(),
        esMio: aBool(j['es_mio']),
        fecha: DateTime.tryParse(aTexto(j['fecha']).trim().replaceFirst(' ', 'T')),
        texto: aTexto(j['texto']).trim(),
      );

  final int id;
  final int conversacionId;
  final String conversacionTitulo;
  final String conversacionTipo;
  final String? conversacionFoto;
  final bool archivado;
  final String autor;
  final String? autorFoto;
  final bool esMio;
  final DateTime? fecha;
  final String texto;
}

class _ContactoGlobal {
  const _ContactoGlobal({
    required this.id,
    required this.nombre,
    required this.cargo,
    required this.enLinea,
  });

  factory _ContactoGlobal.fromJson(Map<String, dynamic> j) => _ContactoGlobal(
        id: aInt(j['id']),
        nombre: aTexto(j['nombre_display']).trim(),
        cargo: aTexto(j['cargo']).trim(),
        enLinea: aBool(j['en_linea']),
      );

  final int id;
  final String nombre;
  final String cargo;
  final bool enLinea;
}

class _SeccionBusqueda extends StatelessWidget {
  const _SeccionBusqueda(this.titulo);
  final String titulo;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        titulo.toUpperCase(),
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.tgMensaje),
      ),
    );
  }
}

class _FilaContactoGlobal extends StatelessWidget {
  const _FilaContactoGlobal({required this.contacto, required this.q, required this.alTocar});
  final _ContactoGlobal contacto;
  final String q;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final marca = TextStyle(color: pal.tgAzul, fontWeight: FontWeight.w700, backgroundColor: pal.tgAzul.withValues(alpha: 0.14));
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Avatar(id: contacto.id, titulo: contacto.nombre, radio: 24, enLinea: contacto.enLinea, usuarioId: contacto.id),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tgNombre),
                      children: [trozoResaltado(contacto.nombre, q, marca)],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    contacto.cargo.isNotEmpty ? contacto.cargo : 'Iniciar chat privado',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: pal.tgMensaje),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaMensajeGlobal extends StatelessWidget {
  const _FilaMensajeGlobal({required this.item, required this.q, required this.alTocar});
  final _ResultadoMsgGlobal item;
  final String q;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final marca = TextStyle(color: pal.tgAzul, fontWeight: FontWeight.w700, backgroundColor: pal.tgAzul.withValues(alpha: 0.14));
    final prefijo = item.esMio ? 'Tú: ' : (item.autor.isNotEmpty ? '${item.autor}: ' : '');
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Avatar(
              id: item.conversacionId,
              titulo: item.conversacionTitulo,
              foto: item.conversacionFoto ?? (!item.esMio && item.conversacionTipo != 'grupo' ? item.autorFoto : null),
              icono: item.conversacionTipo == 'grupo' ? Icons.group_rounded : null,
              radio: 24,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.conversacionTitulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tgNombre),
                        ),
                      ),
                      if (item.archivado)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: pal.tgMensaje.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                          child: Text('Archivado', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.tgMensaje)),
                        ),
                      const SizedBox(width: 8),
                      Text(fechaDeResultado(item.fecha), style: TextStyle(fontSize: 12, color: pal.tgHora)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  RichText(
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: TextStyle(fontSize: 13.5, color: pal.tgMensaje),
                      children: [
                        if (!item.esMio && item.conversacionTipo == 'grupo' && item.autorFoto != null)
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Avatar(id: item.id, titulo: item.autor, foto: item.autorFoto, radio: 8),
                            ),
                          ),
                        if (prefijo.isNotEmpty) TextSpan(text: prefijo, style: const TextStyle(fontWeight: FontWeight.w600)),
                        trozoResaltado(item.texto, q, marca),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
