import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../estado/comentarios_estado.dart';
import '../estado/conversacion_estado.dart';
import '../estado/grabadora.dart';
import '../estado/reproductor.dart';
import '../modelos/conversacion.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/adjuntar.dart';
import '../ui/avatar.dart';
import '../ui/burbuja.dart';
import '../ui/caja_mensaje.dart';
import '../ui/emoji_grande.dart';
import '../ui/escribiendo.dart';
import '../ui/fechas.dart';
import '../ui/ficha_tarjetas.dart';
import '../ui/herramientas_chat.dart';
import '../ui/menu_mensaje.dart';
import '../ui/quien_reacciono.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import 'catalogo_chat.dart';
import 'cierre_cajas.dart';
import 'cobro.dart';
import 'comentarios.dart';
import 'elegir_contacto.dart';
import 'enviar_media.dart';
import 'info_chat.dart';
import 'mi_aviso.dart';
import 'mis_clientes.dart';
import 'observacion_nueva.dart';
import 'planificacion.dart';
import 'planificar_rutas.dart';
import 'pos_solicitud.dart';
import 'terminal_asistencia.dart';
import 'tramite_nuevo.dart';
import 'visor_foto.dart';

/// Una conversación, con el aspecto de la PWA (22 oct 2026): la cabecera blanca con el avatar, el nombre y «cargo ·
/// ● En línea»; el fondo beige con el dibujo de repuestos y marcas; los separadores de día en pastilla; la banda
/// «N mensajes no leídos» donde empieza lo nuevo; y la caja de escribir flotante. Mantener pulsado un mensaje abre su
/// menú anclado a él; deslizarlo a la derecha lo responde.
///
/// Fase 3: fotos, videos, documentos, contactos y notas de voz; el panel de emojis; las menciones; el buscador del
/// chat; y los botones flotantes de la web, «ir al final» (con lo nuevo que hay debajo) y «@» (a donde me mencionaron).
class ConversacionPantalla extends StatefulWidget {
  const ConversacionPantalla({super.key, required this.conversacion, required this.chats});

  final Conversacion conversacion;

  /// El sondeo de la lista también trae los mensajes de este chat.
  final ChatsEstado chats;

  @override
  State<ConversacionPantalla> createState() => _ConversacionPantallaState();
}

/// Dónde empieza lo no leído (el marcador de la lista).
class _NoLeidos {
  const _NoLeidos(this.cuantos);

  final int cuantos;
}

class _ConversacionPantallaState extends State<ConversacionPantalla> {
  late final ConversacionEstado _estado;
  late final ReproductorNotas _reproductor;
  Grabadora? _grabadora;
  final _texto = TextEditingController();
  final _foco = FocusNode();
  final _items = ItemScrollController();
  final _posiciones = ItemPositionsListener.create();
  final _picker = ImagePicker();
  StreamSubscription<({int mensajeId, int toques})>? _efectos;

  /// Las filas que se pintaron la última vez (mensajes, días y la banda), de la más nueva a la más vieja.
  List<Object> _filas = const [];

  /// Hasta dónde había leído al abrir: lo de después lleva la banda «N mensajes no leídos». Se fija al abrir y no
  /// se mueve mientras se lee, como la web.
  late final int _leidoAlAbrir;
  bool _colocadoAlAbrir = false;

  bool _panelEmojis = false;

  // El buscador del chat (como el de la web: sobre lo cargado, por texto, archivo o autor).
  bool _buscando = false;
  final _busqueda = TextEditingController();
  List<int> _coincidencias = const [];
  int _indice = -1;
  int? _resaltado;
  Timer? _apagarResaltado;

  // «Ir al final»: se ve al subir, con lo nuevo que llegó debajo desde entonces.
  bool _lejosDelFinal = false;
  int _vistoHasta = 0;

  // Los toques a un emoji grande se juntan un segundo antes de mandarlos, como Telegram.
  final Map<int, ({int n, Timer t})> _toques = {};
  bool _avisadoEfecto = false;
  Timer? _esperaMencionesVistas;

  /// Qué fichas de este chat tienen conversación de comentarios para mí (el botón «💬» de cada una).
  late final ComentariosEstado _comentarios;
  late final ContextoFicha _fichas;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppEstado>();
    _leidoAlAbrir = widget.conversacion.noLeidos > 0 ? widget.conversacion.ultimoLeidoId : 0;
    _estado = ConversacionEstado(
      app.api,
      widget.conversacion,
      miId: app.arranque?.usuarioId ?? 0,
      miNombre: app.arranque?.nombre ?? '',
      local: widget.chats.local,
      cola: widget.chats.cola,
    );
    _reproductor = ReproductorNotas(app.archivos, local: widget.chats.local)
      ..alEscuchar = _estado.marcarEscuchada
      ..siguienteSinEscuchar = _siguienteNotaSinEscuchar;
    if (app.arranque?.enviarArchivos ?? true) _grabadora = Grabadora();
    _comentarios = ComentariosEstado(app.api);
    _fichas = ContextoFicha(
      api: app.api,
      conv: widget.conversacion.id,
      comentarios: _comentarios,
      alCambiar: _estado.refrescarRecientes,
      miId: app.arranque?.usuarioId ?? 0,
      chats: widget.chats,
      gestionaAsistencia: app.arranque?.gestionaAsistencia ?? false,
    );
    widget.chats.abrir(_estado);
    // La «@» de la lista baja en cuanto aquí se ven las menciones.
    _estado.alCambiarMenciones = (n) => widget.chats.ponerMenciones(widget.conversacion.id, n);
    _estado.cargar().then((_) {
      _vistoHasta = _estado.ultimoIdServidor;
    });
    _estado.cargarMenciones();
    _estado.addListener(_alCambiarEstado);
    _posiciones.itemPositions.addListener(_alMoverLista);
    _efectos = _estado.efectos.listen((e) => EmojiGrande.repetir(e.mensajeId, e.toques));
    _texto.addListener(() {
      // El otro ve «escribiendo…» (el timbre de Ably), como en la web.
      if (_texto.text.trim().isNotEmpty) _estado.avisarEscribiendo();
    });
  }

  @override
  void dispose() {
    _estado.removeListener(_alCambiarEstado);
    _posiciones.itemPositions.removeListener(_alMoverLista);
    _efectos?.cancel();
    for (final t in _toques.values) {
      t.t.cancel();
    }
    _apagarResaltado?.cancel();
    _esperaMencionesVistas?.cancel();
    widget.chats.cerrar(_estado);
    _reproductor.dispose();
    _grabadora?.dispose();
    _estado.dispose();
    _comentarios.dispose();
    _texto.dispose();
    _foco.dispose();
    _busqueda.dispose();
    super.dispose();
  }

  void _alCambiarEstado() {
    // Las fichas que llegaron: ¿de cuáles tengo conversación de comentarios? (por lotes, una vez por ficha nueva).
    _comentarios.ver([
      for (final m in _estado.mensajes)
        if (m.accion != null)
          if (comentariosDe(m.accion!) case final c?) (tipo: c.tipo, id: c.id),
    ]);
    // Abrir donde empieza lo no leído, una vez, cuando ya están los mensajes (como `colocarAlAbrir` de la web).
    if (!_colocadoAlAbrir && !_estado.cargando && _estado.mensajes.isNotEmpty) {
      _colocadoAlAbrir = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _irALaBanda());
    }
    if (!_lejosDelFinal) _vistoHasta = _estado.ultimoIdServidor;
  }

  void _irALaBanda() {
    if (!mounted || !_items.isAttached) return;
    final i = _filas.indexWhere((f) => f is _NoLeidos);
    // Si la banda ya cabe en la primera pantalla, no hace falta moverse.
    if (i > 6) _items.jumpTo(index: i, alignment: 0.72);
  }

  /// La lista va al revés (lo último abajo, índice 0): el índice más alto a la vista es lo más viejo que se ve.
  void _alMoverLista() {
    final vistas = _posiciones.itemPositions.value.where((p) => p.itemTrailingEdge > 0 && p.itemLeadingEdge < 1).toList();
    if (vistas.isEmpty) return;
    var minimo = vistas.first.index;
    var maximo = vistas.first.index;
    for (final p in vistas) {
      if (p.index < minimo) minimo = p.index;
      if (p.index > maximo) maximo = p.index;
    }
    if (maximo >= _filas.length - 4) _estado.cargarAnteriores();
    final lejos = minimo > 2;
    if (lejos != _lejosDelFinal) {
      setState(() => _lejosDelFinal = lejos);
    }
    if (!lejos) _vistoHasta = _estado.ultimoIdServidor;
    // Las menciones que ya están en pantalla quedan vistas.
    final pendientes = _estado.mencionesPendientes;
    if (pendientes.isNotEmpty) {
      final ids = <int>[
        for (final p in vistas)
          if (p.index < _filas.length && _filas[p.index] is Mensaje && pendientes.contains((_filas[p.index] as Mensaje).id))
            (_filas[p.index] as Mensaje).id,
      ];
      if (ids.isNotEmpty) {
        _esperaMencionesVistas?.cancel();
        _esperaMencionesVistas = Timer(const Duration(milliseconds: 400), () => _estado.marcarMencionesVistas(ids));
      }
    }
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto), duration: const Duration(seconds: 3)));
  }

  void _alFinal() {
    if (_items.isAttached) {
      _items.scrollTo(index: 0, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    }
  }

  void _enviar() {
    final t = _texto.text;
    if (t.trim().isEmpty) return;
    _texto.clear();
    _estado.enviar(t);
    _alFinal();
  }

  void _responder(Mensaje m) {
    _estado.responderA(m);
    _foco.requestFocus();
  }

  Future<void> _menu(Mensaje m, Rect ancla) async {
    HapticFeedback.mediumImpact();
    await mostrarMenuMensaje(
      context,
      mensaje: m,
      estado: _estado,
      puedeBorrar: context.read<AppEstado>().arranque?.administrar ?? false,
      destinos: widget.chats.conversaciones,
      ancla: ancla,
    );
    if (_estado.respondiendo != null && mounted) {
      _foco.requestFocus();
    }
  }

  Future<void> _reaccionar(Mensaje m, String emoji) async {
    final error = await _estado.reaccionar(m, emoji);
    if (error != null) _aviso(error);
  }

  void _verFijados() {
    final fijados = _estado.fijados.reversed.toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Mensajes fijados', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: tinta)),
            ),
            for (final f in fijados)
              ListTile(
                leading: const Text('📌', style: TextStyle(fontSize: 20)),
                title: Text(sinFormato(f.texto), maxLines: 3, overflow: TextOverflow.ellipsis),
                subtitle: f.autor.isEmpty ? null : Text(f.autor),
                onTap: () {
                  Navigator.of(hoja).pop();
                  _irAMensaje(f.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// «Info. del chat» (tocar la cabecera). Escribirle a un miembro deja este chat y abre el suyo.
  void _abrirInfo() {
    final nav = Navigator.of(context);
    nav.push(MaterialPageRoute<void>(
      builder: (_) => InfoChatPantalla(
        conversacion: widget.conversacion,
        chats: widget.chats,
        alAbrirChat: (c) {
          nav.popUntil((r) => r.isFirst);
          nav.push(MaterialPageRoute<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: widget.chats)));
        },
      ),
    ));
  }

  // ── Ir a un mensaje (buscador, menciones, fijados) ─────────────────────

  /// Lleva al mensaje [id] y lo ilumina; si está más arriba de lo cargado, trae los anteriores (como
  /// `mencIrALaSiguiente` de la web, hasta 30 tandas).
  Future<bool> _irAMensaje(int id) async {
    for (var i = 0; i < 30 && !_estado.mensajes.any((m) => m.id == id) && _estado.hayMas; i++) {
      await _estado.cargarAnteriores();
      if (!mounted) return false;
    }
    if (!_estado.mensajes.any((m) => m.id == id)) {
      _aviso('Ese mensaje ya no está en el chat.');
      return false;
    }
    setState(() {});
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !_items.isAttached) return false;
    final i = _filas.indexWhere((f) => f is Mensaje && f.id == id);
    if (i < 0) return false;
    await _items.scrollTo(index: i, alignment: 0.4, duration: const Duration(milliseconds: 320), curve: Curves.easeInOut);
    _apagarResaltado?.cancel();
    setState(() => _resaltado = id);
    _apagarResaltado = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _resaltado = null);
    });
    return true;
  }

  /// Primero las menciones de los mensajes y después las de los comentarios de las fichas: va a la ficha y abre sus
  /// comentarios (la web, `mencIrALaSiguiente` y `mencIrAFichaComentada`).
  Future<void> _irALaMencion() async {
    final pend = _estado.mencionesPendientes;
    if (pend.isNotEmpty) {
      final id = pend.first;
      await _irAMensaje(id);
      await _estado.marcarMencionesVistas([id]);
      return;
    }
    final f = _estado.mencionesComentarios.firstOrNull;
    if (f == null) return;
    if (f.mensajeId > 0) await _irAMensaje(f.mensajeId);
    _estado.comentariosVistos(f.tipo, f.entidad);
    if (!mounted) return;
    await abrirComentarios(context, _estado.api, tipo: f.tipo, id: f.entidad, titulo: '${_nombreDeFicha(f.tipo)} #${f.entidad}');
  }

  static String _nombreDeFicha(String tipo) => const {
        'pedido': 'Pedido',
        'cobro': 'Cobro',
        'observacion': 'Observación',
        'cierre_caja': 'Cierre de caja',
        'gasto': 'Movimiento de caja',
        'presupuesto': 'Presupuesto',
        'asistencia': 'Asistencia',
        'asistencia_aviso': 'Aviso de asistencia',
        'precios_dia': 'Precios del día',
      }[tipo] ??
      'Documento';

  // ── El buscador ────────────────────────────────────────────────────────

  void _abrirBuscador() {
    setState(() {
      _buscando = true;
      _panelEmojis = false;
      _busqueda.clear();
      _coincidencias = const [];
      _indice = -1;
    });
  }

  void _cerrarBuscador() {
    setState(() {
      _buscando = false;
      _coincidencias = const [];
      _indice = -1;
      _resaltado = null;
    });
  }

  void _buscar(String v) {
    final q = normalNombre(v);
    if (q.isEmpty) {
      setState(() {
        _coincidencias = const [];
        _indice = -1;
      });
      return;
    }
    final ids = <int>[
      for (final m in _estado.mensajes)
        if (!m.esEliminado &&
            !m.esProvisional &&
            (normalNombre(sinFormato(m.contenido)).contains(q) ||
                normalNombre(m.adjunto?.nombre ?? '').contains(q) ||
                normalNombre(m.autorNombre).contains(q)))
          m.id,
    ];
    setState(() {
      _coincidencias = ids;
      // La más reciente primero, como la web.
      _indice = ids.isEmpty ? -1 : ids.length - 1;
    });
    if (ids.isNotEmpty) _irAMensaje(ids.last);
  }

  void _navegar(int delta) {
    final n = _coincidencias.length;
    if (n == 0) return;
    setState(() => _indice = (_indice + delta + n) % n);
    _irAMensaje(_coincidencias[_indice]);
  }

  // ── Fotos, videos, documentos, contactos y notas de voz ─────────────────

  Future<void> _adjuntar() async {
    setState(() => _panelEmojis = false);
    final que = await elegirQueAdjuntar(context);
    if (!mounted || que == null) return;
    switch (que) {
      case QueAdjuntar.galeria:
        await _galeria();
      case QueAdjuntar.camara:
        await _camara();
      case QueAdjuntar.video:
        await _grabarVideo();
      case QueAdjuntar.documento:
        await _documentos(FileType.any);
      case QueAdjuntar.audio:
        await _documentos(FileType.audio);
      case QueAdjuntar.contacto:
        await _contacto();
    }
  }

  Elegido _elegidoDe(XFile x) {
    final mime = (x.mimeType ?? '').isNotEmpty ? x.mimeType! : mimeDeNombre(x.name);
    return Elegido(ruta: x.path, nombre: x.name, mime: mime);
  }

  /// Achicadas por Android a 1600 px, como hace la web antes de subir (`comprimirImagenEnCliente`).
  Future<void> _galeria() async {
    try {
      final xs = await _picker.pickMultipleMedia(maxWidth: 1600, maxHeight: 1600, imageQuality: 80, limit: 10);
      if (xs.isEmpty) return;
      await _previsualizar(xs.map(_elegidoDe).toList());
    } on PlatformException {
      _aviso('No se pudo abrir la galería.');
    }
  }

  Future<void> _camara() async {
    try {
      final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
      if (x == null) return;
      await _previsualizar([_elegidoDe(x)]);
    } on PlatformException {
      _aviso('No se pudo abrir la cámara.');
    }
  }

  Future<void> _grabarVideo() async {
    try {
      final x = await _picker.pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 3));
      if (x == null) return;
      await _previsualizar([_elegidoDe(x)]);
    } on PlatformException {
      _aviso('No se pudo abrir la cámara.');
    }
  }

  Future<void> _previsualizar(List<Elegido> elegidos) async {
    if (!mounted) return;
    final lista = await Navigator.of(context).push<List<EnvioArchivo>>(MaterialPageRoute(
      builder: (_) => EnviarMediaPantalla(elegidos: elegidos, destino: widget.conversacion.titulo),
    ));
    if (lista == null || lista.isEmpty) return;
    _alFinal();
    final errores = await _estado.enviarArchivos(lista);
    if (errores.isNotEmpty) _aviso(errores.join('\n'));
  }

  Future<void> _documentos(FileType tipo) async {
    try {
      final r = await FilePicker.pickFiles(type: tipo, allowMultiple: tipo != FileType.audio);
      if (r == null) return;
      final lista = [
        for (final f in r.files)
          if (f.path != null) EnvioArchivo(ruta: f.path!, nombre: f.name, mime: mimeDeNombre(f.name)),
      ];
      if (lista.isEmpty) return;
      _alFinal();
      final errores = await _estado.enviarArchivos(lista);
      if (errores.isNotEmpty) _aviso(errores.join('\n'));
    } on PlatformException {
      _aviso('No se pudo abrir el selector de archivos.');
    }
  }

  Future<void> _contacto() async {
    final p = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
      builder: (_) => ElegirContactoPantalla(chats: widget.chats, destino: widget.conversacion.titulo),
    ));
    if (p == null) return;
    _alFinal();
    await _estado.enviarContacto(
      id: aInt(p['id']),
      nombre: aTexto(p['nombre_display']),
      cargo: aTexto(p['cargo']).isNotEmpty ? aTexto(p['cargo']) : aTexto(p['rol']),
      correo: aTexto(p['correo']),
      telefono: aTexto(p['telefono']),
    );
  }

  Future<void> _alNotaDeVoz(NotaGrabada n) async {
    _alFinal();
    final error = await _estado.enviarArchivo(EnvioArchivo(
      ruta: n.ruta,
      nombre: n.nombre,
      mime: 'audio/mp4',
      notaDeVoz: true,
      duracionMs: n.duracionMs,
      onda: n.onda,
    ));
    if (error != null) _aviso(error);
  }

  /// El ⊞: las herramientas del grupo (o las de «Tú»), las que el servidor dice (`ajax/integraciones`).
  Future<void> _herramientas() async {
    setState(() => _panelEmojis = false);
    final List<Map<String, dynamic>> lista;
    try {
      final r = await _estado.api.get('/ajax/integraciones', query: {'conv': '${widget.conversacion.id}'});
      lista = aListaDeMapas(r['extensiones']);
    } on ApiError catch (e) {
      _aviso(e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
      return;
    }
    if (!mounted) return;
    final elegida = await elegirHerramienta(context, lista);
    if (elegida == null || !mounted) return;
    if (elegida.startsWith('!')) {
      _aviso('Tu rol no puede usar esta herramienta.');
      return;
    }
    switch (elegida) {
      case 'mi_aviso':
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MiAvisoPantalla()));
      case 'cobro':
        final app = context.read<AppEstado>();
        final c = widget.conversacion;
        await abrirCobro(
          context,
          api: _estado.api,
          local: app.local ?? AlmacenEnMemoria(),
          miId: app.arranque?.usuarioId ?? 0,
          // La ficha queda en el grupo desde el que se abrió; desde «Tú», en «Tú».
          conv: c.esGrupo ? c.id : 0,
          chats: widget.chats,
        );
        // La ficha nueva (en este grupo o en «Tú») llega con el sondeo; se adelanta.
        unawaited(_estado.refrescarRecientes());
      case 'solicitud_pago' || 'presupuesto' || 'egreso':
        final herramienta = lista.where((x) => aTexto(x['clave']) == elegida).firstOrNull;
        final tramite = await abrirTramiteNuevo(
          context,
          api: _estado.api,
          clave: elegida,
          conv: widget.conversacion.id,
          titulo: aTexto(herramienta?['titulo']),
          icono: aTexto(herramienta?['icono']),
        );
        // El egreso no hace sonar el timbre: sin esto, su ficha no saldría hasta el siguiente sondeo.
        if (tramite != null) _alGuardarHerramienta(tramite);
      case 'observacion':
        final observacion = await abrirObservacionNueva(context, api: _estado.api, conv: widget.conversacion.id);
        if (observacion != null) _alGuardarHerramienta(observacion);
      case 'catalogo':
        final publicado = await abrirCatalogoChat(context, api: _estado.api, conv: widget.conversacion.id);
        if (publicado != null) _alGuardarHerramienta(publicado);
      case 'cierre_cajas':
        // La ficha de lo recibido o devuelto queda en este chat si tiene la herramienta, y en el «Tú» del cajero.
        final revisado = await abrirCierreCajas(context, api: _estado.api, conv: widget.conversacion.id);
        if (revisado != null) _alGuardarHerramienta(revisado);
      case 'mi_planificacion' || 'panel_equipo':
        // Lo que se asigna o se cumple llega a los chats «Tú» por el servidor: aquí no hay ficha que traer.
        await abrirPlanificacion(context, _estado.api, equipo: elegida == 'panel_equipo');
      case 'mi_ruta':
        // La ficha de cada visita queda en este chat (`chat_conv`), o en «Tú» si aquí no cabe.
        await abrirMisClientes(context, _estado.api, conv: widget.conversacion.id);
        unawaited(_estado.refrescarRecientes());
      case 'pedido':
        // El carrito lo calcula el servidor (`pos/carrito`) y lo guarda el `store()` del POS, que pone mora,
        // autorización y la ficha en este chat.
        final agendado = await abrirPedidoPos(context, api: _estado.api, conv: widget.conversacion.id);
        if (agendado != null) _alGuardarHerramienta(agendado);
      case 'cotizacion':
        // Su ficha, con el enlace público para mandársela al cliente, queda en este grupo (`CotizacionesChat`).
        final cotizada = await abrirCotizacionPos(context, api: _estado.api, conv: widget.conversacion.id);
        if (cotizada != null) _alGuardarHerramienta(cotizada);
      case 'pos':
        // Una venta no deja ficha en el grupo (como en la web): solo el aviso con su factura.
        final vendida = await abrirVentaPos(context, api: _estado.api);
        if (vendida != null) _alGuardarHerramienta(vendida);
      case 'pedido_pop' || 'pedido_comodato':
        // La guarda el `store()` del POS, que deja su ficha en este chat (`PedidosChat::desdePos`).
        final enviada = await abrirSolicitudMaterial(
          context,
          api: _estado.api,
          tipo: elegida == 'pedido_comodato' ? 'comodato' : 'pop',
          conv: widget.conversacion.id,
        );
        if (enviada != null) _alGuardarHerramienta(enviada);
      case 'planificar_rutas':
        // La ruta nueva le llega al vendedor como mensaje en su chat (`RutasChat::publicar`), desde el servidor.
        await abrirPlanificarRutas(context, _estado.api);
      case 'asistencia':
        // Cada marca sale en este grupo con su foto (`AsistenciaTerminalController::publicarEnChat`); la tomada sin
        // señal, cuando sube.
        final marcada = await abrirTerminalAsistencia(context, api: _estado.api, conv: widget.conversacion.id);
        if (marcada != null) _alGuardarHerramienta(marcada);
      default:
        final h = lista.where((x) => aTexto(x['clave']) == elegida).firstOrNull;
        await _herramientaEnLaWeb(aTexto(h?['titulo']));
    }
  }

  /// Las que aún no son nativas (una herramienta nueva de la web que la app no conoce): se ofrece este mismo chat en la web
  /// (`/chat?conv=`), donde están en el ⊞. La web pide su sesión.
  Future<void> _herramientaEnLaWeb(String titulo) async {
    final abrir = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (h) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('«$titulo» se usa por ahora desde el chat web', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: tinta)),
              const SizedBox(height: 8),
              const Text('Llega a la app en las próximas versiones. Mientras tanto, abre este mismo chat en el navegador y búscala en el ⊞.',
                  style: TextStyle(fontSize: 14, color: gris, height: 1.4)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(h).pop(true),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm),
                icon: const Icon(Icons.open_in_browser_rounded),
                label: const Text('Abrir el chat web'),
              ),
              TextButton(onPressed: () => Navigator.of(h).pop(false), child: const Text('Ahora no')),
            ],
          ),
        ),
      ),
    );
    if (abrir == true && mounted) await abrirEnlace(context, '$servidor/chat?conv=${widget.conversacion.id}');
  }

  /// Una herramienta guardó algo y dejó su ficha en el chat: se dice y se trae ya.
  void _alGuardarHerramienta(String texto) {
    if (!mounted) return;
    _aviso(texto);
    unawaited(_estado.refrescarRecientes());
  }

  /// La nota de otro sin escuchar que viene debajo de [m], para seguir sola (como Telegram).
  Mensaje? _siguienteNotaSinEscuchar(Mensaje m) {
    final i = _estado.mensajes.indexWhere((x) => x.id == m.id);
    if (i < 0) return null;
    for (final x in _estado.mensajes.skip(i + 1)) {
      if (x.esAudio && !x.esMio && x.sinEscuchar && !x.esProvisional) return x;
    }
    return null;
  }

  void _verFoto(Mensaje m) {
    final fotos = [
      for (final x in _estado.mensajes)
        if (x.tipo == 'imagen' && x.adjunto != null && x.adjunto!.id > 0) x,
    ];
    final inicial = fotos.indexWhere((x) => x.id == m.id);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VisorFoto(
        fotos: [for (final x in fotos) (adjunto: x.adjunto!, pie: x.contenido, autor: x.esMio ? 'Tú' : x.autorNombre)],
        inicial: inicial < 0 ? 0 : inicial,
        api: _estado.api,
        archivos: context.read<AppEstado>().archivos,
      ),
    ));
  }

  /// Tocaron un emoji grande: en un privado, los toques se juntan un segundo y van al otro (`ajax/efecto`).
  void _tocoEmoji(Mensaje m) {
    final c = widget.conversacion;
    if (c.esGrupo || c.esPropia) return;
    final enLinea = c.enLinea || widget.chats.enLinea.contains(c.otroUsuarioId);
    if (!enLinea) _avisarEfecto(c.titulo);
    final ya = _toques[m.id];
    ya?.t.cancel();
    final n = (ya?.n ?? 0) + 1;
    _toques[m.id] = (
      n: n,
      t: Timer(const Duration(seconds: 1), () async {
        _toques.remove(m.id);
        final r = await _estado.mandarEfecto(m, n);
        if (r != null && !r.viendo) _avisarEfecto(r.nombre.isNotEmpty ? r.nombre : c.titulo);
      }),
    );
  }

  /// Una vez por conversación, como Telegram.
  void _avisarEfecto(String nombre) {
    if (_avisadoEfecto) return;
    _avisadoEfecto = true;
    final primero = nombre.trim().split(RegExp(r'\s+')).first;
    _aviso('Si ${primero.isEmpty ? 'la otra persona' : primero} tuviera el chat abierto, también vería esta animación.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.conversacion;
    final app = context.read<AppEstado>();
    final api = app.api;
    return ChangeNotifierProvider.value(
      value: _estado,
      child: PopScope(
        canPop: !_panelEmojis && !_buscando,
        onPopInvokedWithResult: (hecho, _) {
          if (hecho) return;
          if (_panelEmojis) {
            setState(() => _panelEmojis = false);
          } else if (_buscando) {
            _cerrarBuscador();
          }
        },
        child: Scaffold(
          backgroundColor: fondoChat,
          appBar: _buscando ? _barraBuscador() : _barra(c),
          body: DecoratedBox(
            decoration: decoracionFondoChat,
            child: Consumer<ConversacionEstado>(
              builder: (context, e, _) {
                final miembros = e.miembros;
                final yo = miembros.where((m) => m.yo).map((m) => m.nombre).firstOrNull ?? '';
                final nombres = [for (final m in miembros) m.nombre];
                return Column(
                  children: [
                    if (e.fijados.isNotEmpty && !_buscando) _BarraFijado(fijado: e.fijados.last, total: e.fijados.length, alTocar: _verFijados),
                    Expanded(
                      child: Stack(
                        children: [
                          // La burbuja de «escribiendo» va abajo a la izquierda, fuera de la lista (no le corre las
                          // filas a «ir a la mención» ni al buscador), y la lista sube lo justo para dejarle sitio.
                          Positioned.fill(
                            child: ListenableBuilder(
                              listenable: widget.chats,
                              builder: (context, _) => _lista(e, api, app, c, nombres, yo,
                                  abajo: widget.chats.quienesEscriben(c.id).isEmpty ? 6 : (c.esGrupo ? 64 : 48)),
                            ),
                          ),
                          Positioned(
                            left: 10,
                            bottom: 6,
                            child: ListenableBuilder(
                              listenable: widget.chats,
                              builder: (context, _) {
                                final quien = widget.chats.quienEscribeCorto(c.id);
                                return AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 160),
                                  child: quien == null
                                      ? const SizedBox.shrink()
                                      : BurbujaEscribiendo(key: const ValueKey('escribiendo'), quien: c.esGrupo ? quien : null),
                                );
                              },
                            ),
                          ),
                          Positioned(
                            right: 14,
                            bottom: 10,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (e.totalMenciones > 0)
                                  _BotonFlotante(
                                    etiqueta: 'Ir a donde te mencionaron',
                                    numero: e.totalMenciones,
                                    fondo: naranjaMencion,
                                    borde: naranjaMencionBorde,
                                    colorNumero: naranjaMencionNumero,
                                    alTocar: _irALaMencion,
                                    child: const Text('@', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white)),
                                  ),
                                if (_lejosDelFinal) ...[
                                  const SizedBox(height: 10),
                                  _BotonFlotante(
                                    etiqueta: 'Ir al final',
                                    numero: e.mensajes.where((m) => m.id > _vistoHasta && !m.esMio && !m.esProvisional).length,
                                    alTocar: _alFinal,
                                    child: const Icon(Icons.keyboard_arrow_down_rounded, color: gris, size: 30),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!_buscando)
                      CajaMensaje(
                        controlador: _texto,
                        foco: _foco,
                        respondiendo: e.respondiendo,
                        alCancelarRespuesta: e.cancelarRespuesta,
                        alEnviar: _enviar,
                        panelEmojis: _panelEmojis,
                        alCambiarPanel: (v) => setState(() => _panelEmojis = v),
                        puedeAdjuntar: app.arranque?.enviarArchivos ?? true,
                        alAdjuntar: _adjuntar,
                        alCamara: _camara,
                        grabadora: _grabadora,
                        alNotaDeVoz: _alNotaDeVoz,
                        miembros: miembros,
                        esGrupo: c.esGrupo,
                        alAviso: _aviso,
                        alHerramientas: c.esGrupo || c.esPropia ? _herramientas : null,
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _barra(Conversacion c) {
    return AppBar(
      titleSpacing: 0,
      leading: IconButton(
        tooltip: 'Volver',
        icon: const Icon(Icons.arrow_back_rounded, color: gris),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      title: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _abrirInfo,
        child: Row(
          children: [
            Avatar(id: c.id, titulo: c.titulo, radio: 20, icono: c.esPropia ? Icons.bookmark : (c.esGrupo ? Icons.groups : null)),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: tinta)),
                  ListenableBuilder(
                    listenable: widget.chats,
                    builder: (context, _) => _Subtitulo(conversacion: c, chats: widget.chats),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        IconButton(tooltip: 'Buscar en el chat', icon: const Icon(Icons.search_rounded, color: gris), onPressed: _abrirBuscador),
        Consumer<ConversacionEstado>(
          builder: (context, e, _) => PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: gris),
            onSelected: (v) {
              if (v == 'fijados') _verFijados();
              if (v == 'buscar') _abrirBuscador();
              if (v == 'info') _abrirInfo();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'info', child: Text(c.esGrupo ? 'ℹ️  Info. del grupo' : 'ℹ️  Info. del contacto')),
              const PopupMenuItem(value: 'buscar', child: Text('🔍  Buscar en el chat')),
              PopupMenuItem(value: 'fijados', enabled: e.fijados.isNotEmpty, child: Text('📌  Mensajes fijados (${e.fijados.length})')),
            ],
          ),
        ),
      ],
      bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
    );
  }

  PreferredSizeWidget _barraBuscador() {
    final n = _coincidencias.length;
    final hay = _busqueda.text.trim().isNotEmpty;
    return AppBar(
      titleSpacing: 0,
      leading: IconButton(tooltip: 'Cerrar el buscador', icon: const Icon(Icons.arrow_back_rounded, color: gris), onPressed: _cerrarBuscador),
      title: TextField(
        controller: _busqueda,
        autofocus: true,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 15.5, color: tinta),
        decoration: const InputDecoration(hintText: 'Buscar en este chat...', hintStyle: TextStyle(color: gris2), border: InputBorder.none),
        onChanged: _buscar,
        onSubmitted: (_) => _navegar(-1),
      ),
      actions: [
        if (hay)
          Center(
            child: Text(n == 0 ? 'Sin resultados' : '${_indice + 1} de $n', style: const TextStyle(fontSize: 12.5, color: gris)),
          ),
        IconButton(tooltip: 'Anterior', onPressed: n > 1 ? () => _navegar(-1) : null, icon: const Icon(Icons.keyboard_arrow_up_rounded)),
        IconButton(tooltip: 'Siguiente', onPressed: n > 1 ? () => _navegar(1) : null, icon: const Icon(Icons.keyboard_arrow_down_rounded)),
      ],
      bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
    );
  }

  Widget _lista(ConversacionEstado e, Api api, AppEstado app, Conversacion c, List<String> nombres, String yo, {double abajo = 6}) {
    if (e.cargando) return const Center(child: CircularProgressIndicator());
    if (e.error != null && e.mensajes.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(e.error!, textAlign: TextAlign.center, style: const TextStyle(color: gris)),
            TextButton(onPressed: e.cargar, child: const Text('Reintentar')),
          ],
        ),
      );
    }
    if (e.mensajes.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No hay mensajes aún. ¡Escribe el primero!', textAlign: TextAlign.center, style: TextStyle(color: gris, fontSize: 14)),
        ),
      );
    }
    final filas = _filasDe(e.mensajes);
    _filas = filas;
    return ScrollablePositionedList.builder(
      itemScrollController: _items,
      itemPositionsListener: _posiciones,
      reverse: true,
      padding: EdgeInsets.only(top: 8, bottom: abajo),
      itemCount: filas.length + (e.cargandoAnteriores ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= filas.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        final f = filas[i];
        if (f is DateTime) return _Separador(texto: separadorDeDia(f));
        if (f is _NoLeidos) return _BandaNoLeidos(cuantos: f.cuantos);
        final m = f as Mensaje;
        final burbuja = Burbuja(
          mensaje: m,
          api: api,
          esGrupo: c.esGrupo,
          archivos: app.archivos,
          reproductor: _reproductor,
          menciones: c.esGrupo ? nombres : const [],
          yo: yo,
          resaltada: _resaltado == m.id,
          alReintentar: e.reintentar,
          alDescartar: e.descartar,
          alMantener: _menu,
          alTocarReaccion: _reaccionar,
          alVerReacciones: (x) => mostrarQuienReacciono(context, x),
          alTocarEmoji: _tocoEmoji,
          alVerFoto: _verFoto,
          fichas: _fichas,
        );
        if (m.esProvisional || m.esSistema || m.esEliminado) return KeyedSubtree(key: ValueKey('p${m.id}'), child: burbuja);
        return _DeslizarParaResponder(key: ValueKey('m${m.id}'), alResponder: () => _responder(m), child: burbuja);
      },
    );
  }

  /// Mensajes, separadores de día y la banda de no leídos, del más nuevo al más viejo (la lista va al revés).
  List<Object> _filasDe(List<Mensaje> mensajes) {
    final filas = <Object>[];
    final nuevos = _leidoAlAbrir > 0 ? mensajes.where((m) => m.id > _leidoAlAbrir && !m.esMio && !m.esProvisional).length : 0;
    var bandaPuesta = false;
    for (var i = mensajes.length - 1; i >= 0; i--) {
      final m = mensajes[i];
      filas.add(m);
      final anterior = i > 0 ? mensajes[i - 1] : null;
      // La banda va justo encima del primer mensaje que no había leído.
      if (!bandaPuesta && nuevos > 0 && m.id > _leidoAlAbrir && !m.esProvisional && (anterior == null || anterior.id <= _leidoAlAbrir)) {
        filas.add(_NoLeidos(nuevos));
        bandaPuesta = true;
      }
      if (anterior == null || !mismoDia(anterior.fecha, m.fecha)) {
        filas.add(m.fecha);
      }
    }
    return filas;
  }
}

/// Los botones redondos sobre la lista, a la derecha: «@» (naranja, como la web) e «ir al final», con su número.
class _BotonFlotante extends StatelessWidget {
  const _BotonFlotante({
    required this.etiqueta,
    required this.numero,
    required this.alTocar,
    required this.child,
    this.fondo = Colors.white,
    this.borde,
    this.colorNumero = azulNoLeidos,
  });

  final String etiqueta;
  final int numero;
  final VoidCallback alTocar;
  final Widget child;
  final Color fondo;
  final Color? borde;
  final Color colorNumero;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiqueta,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: fondo,
            shape: CircleBorder(side: borde == null ? BorderSide.none : BorderSide(color: borde!)),
            elevation: 3,
            shadowColor: const Color(0x33000000),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: alTocar,
              child: SizedBox(width: 44, height: 44, child: Center(child: child)),
            ),
          ),
          if (numero > 0)
            Positioned(
              top: -6,
              right: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: colorNumero, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: borde == null ? 1.5 : 2)),
                child: Text(numero > 99 ? '99+' : '$numero', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }
}

/// «RRHH · ● En línea», «escribiendo…» en verde, «Notas personales» en «Tú» o el subtítulo del grupo.
class _Subtitulo extends StatelessWidget {
  const _Subtitulo({required this.conversacion, required this.chats});

  final Conversacion conversacion;
  final ChatsEstado chats;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    const estilo = TextStyle(fontSize: 12, color: gris2);
    final escribe = chats.textoEscribiendo(c);
    if (escribe != null) {
      return Text(escribe,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: Color(0xFF16A34A), fontWeight: FontWeight.w600, fontStyle: FontStyle.italic));
    }
    if (c.esPropia) return const Text('Notas personales', style: estilo);
    if (c.esGrupo) return Text(c.subtitulo.isEmpty ? 'Grupo corporativo' : c.subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
    final enLinea = c.enLinea || chats.enLinea.contains(c.otroUsuarioId);
    return Row(
      children: [
        if (c.subtitulo.isNotEmpty) Flexible(child: Text('${c.subtitulo} · ', maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo)),
        Container(width: 7, height: 7, decoration: BoxDecoration(color: enLinea ? verdeEnLinea : gris2, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(enLinea ? 'En línea' : 'Desconectado', style: estilo.copyWith(color: enLinea ? const Color(0xFF16A34A) : gris2)),
      ],
    );
  }
}

/// Deslizar un mensaje hacia la derecha lo responde, como en WhatsApp y Telegram.
class _DeslizarParaResponder extends StatefulWidget {
  const _DeslizarParaResponder({super.key, required this.alResponder, required this.child});

  final VoidCallback alResponder;
  final Widget child;

  @override
  State<_DeslizarParaResponder> createState() => _DeslizarParaResponderState();
}

class _DeslizarParaResponderState extends State<_DeslizarParaResponder> {
  static const _umbral = 64.0;
  double _dx = 0;
  bool _avisado = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        setState(() => _dx = (_dx + d.delta.dx).clamp(0.0, _umbral * 1.4));
        if (_dx >= _umbral && !_avisado) {
          // Un toque en la mano al pasar el punto: ya responde.
          _avisado = true;
          HapticFeedback.lightImpact();
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= _umbral) widget.alResponder();
        setState(() {
          _dx = 0;
          _avisado = false;
        });
      },
      onHorizontalDragCancel: () => setState(() => _dx = 0),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 8)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Opacity(
                opacity: (_dx / _umbral).clamp(0.0, 1.0),
                // El indicador azul de la web (`chat-swipe-indicator-left`).
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    color: pastillaInicio,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: const Icon(Icons.reply_rounded, size: 18, color: Colors.white),
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 180 : 0),
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _BarraFijado extends StatelessWidget {
  const _BarraFijado({required this.fijado, required this.total, required this.alTocar});

  final MensajeFijado fijado;
  final int total;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: azulPrimario, width: 3), bottom: BorderSide(color: borde)),
          ),
          child: Row(
            children: [
              const Text('📌', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(total > 1 ? 'Mensaje fijado · $total' : 'Mensaje fijado',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: azulPrimario)),
                    Text(sinFormato(fijado.texto), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: tinta2)),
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

/// «Hoy», «Ayer», «2 de octubre»: la pastilla gris de la web.
class _Separador extends StatelessWidget {
  const _Separador({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borde),
        ),
        child: Text(texto, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: tinta2)),
      ),
    );
  }
}

/// La banda de la web donde empieza lo no leído: una franja gris con «N mensajes no leídos» en blanco.
class _BandaNoLeidos extends StatelessWidget {
  const _BandaNoLeidos({required this.cuantos});

  final int cuantos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: const Color(0x3394A3B8), borderRadius: BorderRadius.circular(4)),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(cuantos == 1 ? '1 mensaje no leído' : '$cuantos mensajes no leídos',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tinta2)),
      ),
    );
  }
}
