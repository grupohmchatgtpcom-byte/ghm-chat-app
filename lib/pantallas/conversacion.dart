import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../api/accesos_directos.dart';
import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/compartir_entrante.dart';
import '../config.dart';
import '../estado/app_estado.dart';
import '../estado/busqueda_chat.dart';
import '../estado/chats_estado.dart';
import '../estado/comentarios_estado.dart';
import '../estado/conversacion_estado.dart';
import '../estado/grabadora.dart';
import '../estado/reproductor.dart';
import '../modelos/conversacion.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/adjuntar.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/burbuja.dart';
import '../ui/burbuja_ubicacion.dart';
import '../ui/buscador_chat.dart';
import '../ui/caja_mensaje.dart';
import '../ui/camara.dart';
import '../ui/emoji_grande.dart';
import '../ui/escribiendo.dart';
import '../ui/fechas.dart';
import '../ui/fondo_telegram.dart';
import '../ui/ficha_tarjetas.dart';
import '../ui/herramientas_chat.dart';
import '../ui/menu_mensaje.dart';
import '../ui/quien_reacciono.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import '../ui/transiciones.dart';
import 'cambio_negociacion.dart';
import 'cambio_retiro_entrega.dart';
import 'carga_compra.dart';
import 'solicitud_ajuste.dart';
import 'solicitud_traslado.dart';
import 'checkin_diario.dart';
import 'checkin_equipos.dart';
import 'checkin_llaves.dart';
import 'checkin_supervisor_tienda.dart';
import 'checkin_vehiculos.dart';
import 'lavado_vehiculo.dart';
import 'salida_vehiculo.dart';
import 'carga_combustible.dart';
import 'descarga_combustible.dart';
import 'revision_gratis.dart';
import 'conteo_herramienta.dart';
import 'codigos_barras.dart';
import 'catalogo_chat.dart';
import 'tecno_catalogo.dart';
import 'cierre_cajas.dart';
import 'mi_cierre_caja.dart';
import 'devolucion_factura.dart';
import 'cobro.dart';
import 'descuentos_dia.dart';
import 'deudas_colaboradores_form.dart';
import 'solicitudes_deuda_form.dart';
import 'entregas_ghm_hacer.dart';
import 'comentarios.dart';
import 'compartir_con.dart';
import 'descuento.dart';
import 'enviar_media.dart';
import 'ficha_pedido.dart';
import 'info_chat.dart';
import 'mi_aviso.dart';
import 'mis_clientes.dart';
import 'observacion_nueva.dart';
import 'olvido_marca.dart';
import 'planificacion.dart';
import 'planificacion_diaria.dart';
import 'planificar_rutas.dart';
import 'pos_solicitud.dart';
import 'terminal_asistencia.dart';
import 'tramite_nuevo.dart';
import 'visor_foto.dart';

/// Una conversación, como en Telegram para Android (24 oct 2026, solo la app; la web sigue como estaba): su fondo de
/// verdes con el dibujo encima; la cabecera en pastillas flotantes (volver, el chat con su avatar y «N miembros» o
/// «en línea», y el «⋮»), por debajo de las cuales pasan los mensajes; la barra del mensaje fijado; los mensajes de
/// una misma persona juntos, con su nombre de color en la primera burbuja y su avatar en la última (en un grupo); los
/// días y los avisos en pastillas de servicio; y la caja de escribir con el botón redondo. Lo que llega mientras se
/// mira entra con una animación. Mantener pulsado un mensaje abre su menú; deslizarlo a la IZQUIERDA lo responde, y
/// deslizar la pantalla a la derecha vuelve a la lista (`RutaChat`).
///
/// Fase 3: fotos, videos, documentos, contactos y notas de voz; el panel de emojis; las menciones; el buscador del
/// chat; y los botones flotantes de la web, «ir al final» (con lo nuevo que hay debajo) y «@» (a donde me mencionaron).
class ConversacionPantalla extends StatefulWidget {
  const ConversacionPantalla({
    super.key,
    required this.conversacion,
    required this.chats,
    this.compartido,
    this.fechaInicial,
    this.mensajeInicialId,
  });

  final Conversacion conversacion;

  /// El sondeo de la lista también trae los mensajes de este chat.
  final ChatsEstado chats;

  /// Lo que otra app compartió con GHM Chat para este chat (el lote de [CompartirEntrante], 18 nov 2026): al abrir, en
  /// cuanto esté preparado, va a la vista previa o a su confirmación ([_ConversacionPantallaState._recibirCompartido]).
  final int? compartido;

  /// Fecha elegida desde el calendario de la lista de chats para abrir directo allí (25 nov 2026).
  final DateTime? fechaInicial;

  /// Mensaje exacto al abrir desde una búsqueda por fecha (evita una petición extra a `ajax/ir_a_fecha`).
  final int? mensajeInicialId;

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

  /// El mensaje que se edita y lo que había escrito antes de empezar: al guardar o cancelar, vuelve a la caja.
  int? _editandoId;
  String _borrador = '';
  final _foco = FocusNode();
  final _items = ItemScrollController();
  final _posiciones = ItemPositionsListener.create();
  final _picker = ImagePicker();
  StreamSubscription<({int mensajeId, int toques})>? _efectos;

  /// Se abrieron los comentarios de una ficha (desde donde sea): se quita de los botones «@» y 💬.
  StreamSubscription<({String tipo, int id})>? _comentAbiertos;

  /// Las filas que se pintaron la última vez (mensajes, días y la banda), de la más nueva a la más vieja.
  List<Object> _filas = const [];

  /// Hasta dónde había leído al abrir (-1 si no había nada sin leer): lo de después lleva la banda «N mensajes no
  /// leídos». Se fija al abrir y no se mueve mientras se lee, como la web.
  late final int _leidoAlAbrir;
  bool _colocadoAlAbrir = false;

  bool _panelEmojis = false;

  // El buscador del chat, como Telegram (14 nov 2026): lo cargado responde al instante y el servidor busca en TODO el chat
  // a los 350 ms ([BusquedaChat]); abajo, «2 de 15» y «Mostrar como lista». [_coincidencias] van del más viejo al más nuevo.
  bool _buscando = false;
  String _filtroBusqueda = '';
  final _busqueda = TextEditingController();
  late final BusquedaChat _enElServidor;
  Timer? _esperaServidor;
  List<int> _coincidencias = const [];
  int _indice = -1;
  bool _verLista = false;
  int? _resaltado;
  Timer? _apagarResaltado;

  /// Sube con cada ida a un mensaje (y al buscar otra cosa o cerrar el buscador): la que siga esperando sus tandas o su
  /// salto ya no mueve nada. Manda la última.
  int _nav = 0;

  /// El último mensaje al que se llegó: al volver de la lista, solo se mueve el chat si el contador dice otro.
  int? _mostrado;

  /// La ida ([_nav]) que está saltando a un trozo del historial, hasta su `jumpTo` (0: ninguna).
  int _saltandoEn = 0;

  // «Ir al final»: se ve al subir, con lo nuevo que llegó debajo desde entonces.
  bool _lejosDelFinal = false;
  int _vistoHasta = 0;

  /// Las tandas de mensajes seguidos de una misma persona (de `_filasDe`): quién va primero y quién último.
  Map<int, ({bool primero, bool ultimo})> _tandas = const {};

  /// El id de cada persona por su nombre, para pintar las citas de su color.
  Map<String, int> _idsPorNombre = const {};

  /// Hasta qué mensaje había al abrir: lo que llegue después entra animado (una vez: [_animados]).
  int _maxIdAlCargar = -1;
  final _nuevos = <int>{};
  final _animados = <int>{};

  /// Qué mensaje fijado enseña la barra (0 = el más reciente); tocarla va a él y pasa al anterior, como Telegram.
  int _fijadoVisto = 0;

  /// La banda «N mensajes no leídos» se va como en la web: al escribir, al enviar, al bajar uno mismo hasta el final
  /// y, si lo nuevo ya se ve abajo, a los pocos segundos (26 oct 2026: se quedaba para siempre).
  bool _bandaFuera = false;
  Timer? _quitarBanda;

  /// La fecha de lo que se ve, flotando arriba mientras se desliza («Hoy», «Ayer», «2 de octubre»), como la web.
  String _fechaFlotante = '';
  bool _verFecha = false;
  Timer? _ocultarFecha;

  void _sacarBandaEn(Duration espera) {
    _quitarBanda?.cancel();
    _quitarBanda = Timer(espera, _sacarBanda);
  }

  void _sacarBanda() {
    _quitarBanda?.cancel();
    if (_bandaFuera || !mounted) return;
    setState(() => _bandaFuera = true);
  }

  /// Lo que ocupa de verdad lo que flota arriba (la cabecera crece si el nombre va en dos líneas): la lista empieza
  /// debajo.
  final _llaveArriba = GlobalKey();
  double? _altoArriba;

  void _medirArriba() {
    final h = _llaveArriba.currentContext?.size?.height;
    if (h != null && mounted && (h - (_altoArriba ?? -1)).abs() > 0.5) setState(() => _altoArriba = h);
  }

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
    // -1: no había nada sin leer. 0 es «nunca lo abrió»: todo lo de los demás va debajo de la banda, como en la web.
    _leidoAlAbrir = widget.conversacion.noLeidos > 0 ? widget.conversacion.ultimoLeidoId : -1;
    _estado = ConversacionEstado(
      app.api,
      widget.conversacion,
      miId: app.arranque?.usuarioId ?? widget.chats.miId,
      miNombre: app.arranque?.nombre ?? '',
      local: widget.chats.local,
      cola: widget.chats.cola,
      precalentarFichas: true,
    );
    _reproductor = ReproductorNotas(app.archivos, local: widget.chats.local)
      ..alEscuchar = _estado.marcarEscuchada
      ..siguienteSinEscuchar = _siguienteNotaSinEscuchar;
    if (app.arranque?.enviarArchivos ?? true) _grabadora = Grabadora();
    _comentarios = ComentariosEstado(app.api);
    _enElServidor = BusquedaChat(app.api, widget.conversacion.id)..addListener(_alCambiarBusqueda);
    _fichas = ContextoFicha(
      api: app.api,
      conv: widget.conversacion.id,
      comentarios: _comentarios,
      alCambiar: _estado.refrescarRecientes,
      miId: app.arranque?.usuarioId ?? widget.chats.miId,
      chats: widget.chats,
      gestionaAsistencia: app.arranque?.gestionaAsistencia ?? false,
      // «Cargar como compra» desde la ficha guarda ahí lo escrito a medias (28 oct 2026).
      local: app.local,
      irAMensaje: (id) => unawaited(_irAMensaje(id)),
      ultimoMensajeDePedido: _estado.ultimoMensajeDePedido,
    );
    widget.chats.abrir(_estado);
    // La «@» de la lista baja en cuanto aquí se ven las menciones.
    _estado.alCambiarMenciones = (n) => widget.chats.ponerMenciones(widget.conversacion.id, n);
    // Y el 💬 de los comentarios nuevos de sus fichas (10 nov 2026).
    _estado.alCambiarComentarios = (n) => widget.chats.ponerComentarios(widget.conversacion.id, n);
    _comentAbiertos = comentariosAbiertos.stream.listen((x) => _estado.comentariosVistos(x.tipo, x.id));
    _estado.cargar().then((_) {
      _vistoHasta = _estado.ultimoIdServidor;
    });
    _estado.cargarMenciones();
    // Las herramientas se traen ya: así el ⊞ abre su menú al instante (al admin, también en un chat 1 a 1).
    if (chatConHerramientas(widget.conversacion, admin: app.arranque?.admin ?? false)) unawaited(_precargarHerramientas());
    _estado.addListener(_alCambiarEstado);
    _posiciones.itemPositions.addListener(_alMoverLista);
    _efectos = _estado.efectos.listen((e) => EmojiGrande.repetir(e.mensajeId, e.toques));
    _texto.addListener(() {
      // El otro ve «escribiendo…» (el timbre de Ably), como en la web; y la banda de no leídos ya sobra.
      if (_texto.text.trim().isNotEmpty) {
        _estado.avisarEscribiendo();
        _sacarBanda();
      }
    });
    final lote = widget.compartido;
    if (lote != null) WidgetsBinding.instance.addPostFrameCallback((_) => _recibirCompartido(lote));
  }

  @override
  void dispose() {
    _estado.removeListener(_alCambiarEstado);
    _posiciones.itemPositions.removeListener(_alMoverLista);
    _efectos?.cancel();
    _comentAbiertos?.cancel();
    for (final t in _toques.values) {
      t.t.cancel();
    }
    _apagarResaltado?.cancel();
    _esperaServidor?.cancel();
    _enElServidor
      ..removeListener(_alCambiarBusqueda)
      ..dispose();
    _esperaMencionesVistas?.cancel();
    _quitarBanda?.cancel();
    _ocultarFecha?.cancel();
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
    // Abrir donde empieza lo no leído, una vez, cuando ya están los mensajes DEL SERVIDOR (como `colocarAlAbrir` de la
    // web). No con lo guardado en el teléfono, que se pinta antes: lo no leído llegó después de la última vez y no está
    // ahí, así que no había banda, se quedaba abajo y ya no lo volvía a intentar (29 oct 2026).
    if (!_colocadoAlAbrir && _estado.recibido && _estado.mensajes.isNotEmpty) {
      _colocadoAlAbrir = true;
      final msgId = widget.mensajeInicialId;
      final fecha = widget.fechaInicial;
      if (msgId != null && msgId > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_irAMensaje(msgId));
        });
      } else if (fecha != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_saltarAFecha(fecha));
        });
      } else {
        // Después de que la lista diga qué se ve de las filas nuevas: sus posiciones se ponen al día en otro callback
        // del mismo cuadro, y la microtarea corre cuando ese cuadro terminó.
        WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(_irALaBanda));
      }
    }
    // Lo que llega desde que se abrió (de otros, o lo que acabo de mandar) entra con su animación; lo que trae la
    // carga de la apertura (lo no leído), no.
    if (_maxIdAlCargar < 0) {
      if (_estado.recibido) _maxIdAlCargar = _estado.ultimoIdServidor;
    } else {
      for (final m in _estado.mensajes) {
        if (m.esProvisional || (!m.esMio && m.id > _maxIdAlCargar)) _nuevos.add(m.id);
      }
    }
    if (!_lejosDelFinal) _vistoHasta = _estado.ultimoIdServidor;
    _alCambiarEdicion();
  }

  /// «Editar» del menú: la caja se llena con el texto del mensaje (y guarda lo que había); al terminar, lo devuelve.
  void _alCambiarEdicion() {
    final m = _estado.editando;
    if (m?.id == _editandoId) return;
    if (m != null) {
      if (_editandoId == null) _borrador = _texto.text;
      _editandoId = m.id;
      _texto.value = TextEditingValue(text: m.contenido, selection: TextSelection.collapsed(offset: m.contenido.length));
      _foco.requestFocus();
    } else {
      _editandoId = null;
      _texto.value = TextEditingValue(text: _borrador, selection: TextSelection.collapsed(offset: _borrador.length));
      _borrador = '';
    }
  }

  /// Sube hasta la banda «N mensajes no leídos» y la deja arriba, con un poco de lo anterior a la vista, como la web.
  /// Si ya se ve entera en la primera pantalla, no se mueve (con poco debajo, el salto dejaría un hueco al final). No
  /// se cuenta por filas: unas pocas fichas ya llenan la pantalla.
  void _irALaBanda() {
    if (!mounted || !_items.isAttached) return;
    final i = _filas.indexWhere((f) => f is _NoLeidos);
    if (i < 0) return;
    final p = _posiciones.itemPositions.value.where((x) => x.index == i).firstOrNull;
    if (p != null && p.itemLeadingEdge >= 0 && p.itemTrailingEdge <= 1) return;
    _items.jumpTo(index: i, alignment: 0.72);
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
    // Saltando a un trozo, la lista ya es la nueva pero la vista sigue en su sitio de antes: no son sus bordes.
    if (_saltandoEn == 0) {
      if (maximo >= _filas.length - 4) _estado.cargarAnteriores();
      // En un trozo del historial (se saltó a un mensaje viejo), llegar abajo trae lo que sigue.
      if (_estado.historial && minimo <= 1) unawaited(_cargarPosteriores());
    }
    final lejos = minimo > 2;
    if (lejos != _lejosDelFinal) {
      // Bajó él mismo hasta el final: lo nuevo ya se vio.
      if (!lejos && _lejosDelFinal) _sacarBandaEn(const Duration(milliseconds: 800));
      setState(() => _lejosDelFinal = lejos);
    }
    if (!lejos) {
      _vistoHasta = _estado.ultimoIdServidor;
      // Solo después de colocarse al abrir: antes, el chat está abajo porque aún no llegó lo no leído, y con la red
      // lenta la banda se iba antes de llegar.
      if (_colocadoAlAbrir && !_bandaFuera && !(_quitarBanda?.isActive ?? false)) _sacarBandaEn(const Duration(seconds: 4));
    } else {
      _quitarBanda?.cancel();
    }
    // La fecha de lo más viejo que se ve, para la pastilla que flota arriba al deslizar.
    if (maximo < _filas.length) {
      DateTime? f;
      for (var i = maximo; i >= 0 && f == null; i--) {
        final x = _filas[i];
        if (x is Mensaje) {
          f = x.fecha;
        } else if (x is DateTime) {
          f = x;
        }
      }
      if (f != null) {
        final t = separadorDeDia(f);
        if (t != _fechaFlotante) setState(() => _fechaFlotante = t);
      }
    }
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

  /// Lo que sigue a un trozo del historial, al llegar a su fondo. La tanda entra en los índices de abajo (la lista va al
  /// revés) y la lista se ancla por índice: sin volver a anclarla, la vista saltaba unos 50 mensajes. Se guarda qué mensaje
  /// se veía abajo y a qué altura, y en el mismo cuadro en que entra la tanda se vuelve a poner ahí (el `jumpTo` corre antes
  /// de que se pinte: la tanda solo marcó la lista para repintar).
  Future<void> _cargarPosteriores() async {
    if (_estado.cargandoPosteriores) return;
    ItemPosition? abajo;
    for (final p in _posiciones.itemPositions.value) {
      if (p.itemTrailingEdge <= 0 || p.itemLeadingEdge >= 1 || p.index >= _filas.length || _filas[p.index] is! Mensaje) continue;
      if (abajo == null || p.index < abajo.index) abajo = p;
    }
    final ancla = abajo == null ? null : (_filas[abajo.index] as Mensaje).id;
    final nav = _nav;
    await _estado.cargarPosteriores();
    if (!mounted || abajo == null || ancla == null || nav != _nav || _saltandoEn != 0 || !_items.isAttached) return;
    final app = context.read<AppEstado>();
    final filas = _filasDe(_estado.mensajes, miId: app.arranque?.usuarioId ?? 0, miNombre: app.arranque?.nombre ?? '');
    final i = filas.indexWhere((f) => f is Mensaje && f.id == ancla);
    if (i >= 0 && i != abajo.index) _items.jumpTo(index: i, alignment: abajo.itemLeadingEdge);
  }

  void _aviso(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(texto), duration: const Duration(seconds: 3)));
  }

  void _alFinal() {
    // Viendo un trozo viejo del historial, «ir al final» vuelve antes a lo último (la lista se reemplaza entera).
    if (_estado.historial) {
      unawaited(_estado.volverALoReciente().then((_) {
        if (mounted && _items.isAttached) _items.jumpTo(index: 0);
      }));
      return;
    }
    if (_items.isAttached) {
      _items.scrollTo(index: 0, duration: const Duration(milliseconds: 260), curve: Curves.easeOut);
    }
  }

  Future<void> _guardarEdicion() async {
    final error = await _estado.guardarEdicion(_texto.text);
    if (error != null && mounted) _aviso(error);
  }

  void _enviar() {
    if (_estado.editando != null) {
      unawaited(_guardarEdicion());
      return;
    }
    final t = _texto.text;
    if (t.trim().isEmpty) return;
    _texto.clear();
    _estado.enviar(t);
    _sacarBanda();
    _alFinal();
  }

  bool get _soloLecturaAvisos {
    final c = widget.chats.conversaciones.where((x) => x.id == widget.conversacion.id).firstOrNull ?? widget.conversacion;
    return c.soloAdminsEscriben && !c.puedeEscribir;
  }

  void _responder(Mensaje m) {
    if (_soloLecturaAvisos) return;
    _estado.responderA(m);
    _foco.requestFocus();
  }

  Future<void> _menu(Mensaje m, Rect ancla) async {
    HapticFeedback.mediumImpact();
    final app = context.read<AppEstado>();
    await mostrarMenuMensaje(
      context,
      mensaje: m,
      estado: _estado,
      puedeBorrar: app.arranque?.administrar ?? false,
      destinos: widget.chats.conversaciones,
      archivos: app.archivos,
      ancla: ancla,
      api: app.api,
      puedeAuditoriaPrevia: app.arranque?.puedeAuditoriaPrevia ?? false,
      puedeVerAuditoriaPrevia: app.arranque?.puedeVerAuditoriaPrevia ?? false,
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
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Mensajes fijados', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: pal.tinta)),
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

  void _tocarFijado() {
    final fijados = _estado.fijados;
    if (fijados.isEmpty) return;
    final k = _fijadoVisto % fijados.length;
    _irAMensaje(fijados[fijados.length - 1 - k].id);
    setState(() => _fijadoVisto = (k + 1) % fijados.length);
  }

  /// «Crear acceso directo» (⋮): el chat en la pantalla de inicio del teléfono, con su foto.
  Future<void> _crearAcceso() async {
    final mensaje = await AccesosDirectos.crear(widget.conversacion);
    if (mounted) _aviso(mensaje);
  }

  /// «Info. del chat» (tocar la cabecera). Escribirle a un miembro deja este chat y abre el suyo.
  void _abrirInfo() {
    final nav = Navigator.of(context);
    nav.push(RutaChat<void>(
      builder: (_) => InfoChatPantalla(
        conversacion: widget.conversacion,
        chats: widget.chats,
        alAbrirChat: (c) {
          nav.popUntil((r) => r.isFirst);
          nav.push(RutaChat<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: widget.chats)));
        },
      ),
    ));
  }

  /// Abre el perfil (`InfoChatPantalla` privada) al tocar la foto de un colaborador en un grupo.
  Future<void> _abrirPerfilDeUsuario(int usuarioId, String nombre) async {
    if (usuarioId <= 0) return;
    Conversacion? conv;
    for (final x in widget.chats.conversaciones) {
      if (!x.esGrupo && !x.esPropia && x.otroUsuarioId == usuarioId) {
        conv = x;
        break;
      }
    }
    if (conv == null) {
      final (creada, err) = await widget.chats.iniciarCon(usuarioId, nombre);
      if (!mounted) return;
      if (creada == null) {
        _aviso(err ?? 'No se pudo abrir el perfil.');
        return;
      }
      conv = creada;
    }
    if (!mounted) return;
    final nav = Navigator.of(context);
    final destino = conv;
    nav.push(RutaChat<void>(
      builder: (_) => InfoChatPantalla(
        conversacion: destino,
        chats: widget.chats,
        alAbrirChat: (c) {
          nav.popUntil((r) => r.isFirst);
          nav.push(RutaChat<void>(builder: (_) => ConversacionPantalla(conversacion: c, chats: widget.chats)));
        },
      ),
    ));
  }

  // ── Ir a un mensaje (buscador, menciones, fijados) ─────────────────────

  /// Lleva al mensaje [id] y lo ilumina. Si está poco más arriba de lo cargado (2 tandas), trae lo de en medio; si está más
  /// lejos, o después de un trozo del historial, salta a su alrededor sin cargar todo lo de en medio (13 nov 2026, la web:
  /// `saltarAMensajeLejano`). Antes eran hasta 30 tandas: un mensaje de hace meses no llegaba.
  Future<bool> _irAMensaje(int id) async {
    // Manda la última: una ida de antes que siga en sus tandas o en su salto ya no mueve nada, y su salto tampoco
    // reemplaza la lista (`cancelarSalto`).
    final nav = ++_nav;
    _estado.cancelarSalto();
    bool vigente() => mounted && nav == _nav;
    final primero = _estado.mensajes.where((m) => m.id > 0).fold<int>(0, (a, m) => a == 0 || m.id < a ? m.id : a);
    if (primero > 0 && id < primero) {
      for (var i = 0; i < 2 && !_estado.mensajes.any((m) => m.id == id) && _estado.hayMas; i++) {
        await _estado.cargarAnteriores();
        if (!vigente()) return false;
      }
    }
    final salto = !_estado.mensajes.any((m) => m.id == id);
    // Mientras salta, la lista ya trae el trozo pero sigue en su sitio de antes hasta el `jumpTo`: en ese cuadro, la vista
    // de abajo no es «llegó al fondo del trozo» y no se piden tandas ([_alMoverLista]).
    if (salto) _saltandoEn = nav;
    try {
      if (salto) {
        final error = await _estado.saltarA(id);
        if (!vigente()) return false;
        if (error != null) {
          if (error.isNotEmpty) _aviso(error);
          return false;
        }
      }
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      if (!vigente() || !_items.isAttached) return false;
      final i = _filas.indexWhere((f) => f is Mensaje && f.id == id);
      if (i < 0) return false;
      if (salto) {
        // La lista cambió entera: se pone ahí, sin deslizar por mensajes que ya no están.
        _items.jumpTo(index: i, alignment: 0.4);
      } else {
        await _items.scrollTo(index: i, alignment: 0.4, duration: const Duration(milliseconds: 320), curve: Curves.easeInOut);
        if (!vigente()) return false;
      }
    } finally {
      if (_saltandoEn == nav) _saltandoEn = 0;
    }
    _mostrado = id;
    _apagarResaltado?.cancel();
    setState(() => _resaltado = id);
    _apagarResaltado = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _resaltado = null);
    });
    return true;
  }

  /// «autorizó el pedido `2026/0271`»: el número lleva a la ficha del pedido, como en la web (`irAFichaPedido`). El
  /// servidor dice dónde está (`ajax/ficha_pedido`): si es en este chat, se va a ella; si está en otro, se abre la
  /// ficha completa del pedido.
  Future<void> _irAFichaPedido(String folio) async {
    try {
      final r = await _estado.api.get('/ajax/ficha_pedido', query: {'conv': '${widget.conversacion.id}', 'folio': folio});
      if (r['ok'] != true) {
        _aviso(aTexto(r['msg']).isEmpty ? 'El pedido $folio no tiene ficha en tus chats.' : aTexto(r['msg']));
        return;
      }
      final conv = aInt(r['conv']);
      final mensaje = aInt(r['mensaje_id']);
      if (conv == widget.conversacion.id && mensaje > 0 && await _irAMensaje(mensaje)) return;
      if (!mounted) return;
      await abrirFichaPedido(context, _estado.api, mensajeId: mensaje, pedidoId: aInt(r['pedido_id']), conv: conv);
    } on ApiError catch (e) {
      _aviso(e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
    }
  }

  /// Primero las menciones de los mensajes y después las de los comentarios de las fichas: lleva a la ficha y se queda
  /// ahí, SIN abrir sus comentarios (10 nov 2026, el usuario: «solo te tiene que mostrar la ficha donde está el
  /// comentario, no lo debe abrir»; la web, `mencIrAFichaComentada`). La ficha queda vista en la «@», que pasa a la
  /// siguiente; en el 💬 sigue hasta abrir sus comentarios (18 nov 2026).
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
    await _estado.fichaVista(f.tipo, f.entidad);
  }

  /// A la siguiente ficha comentada sin revisar (el botón 💬; la web, `comentIrAlSiguiente`), sin abrir sus comentarios
  /// y SIN darla por vista (18 nov 2026, el usuario: «la notificación de los comentarios que se vea hasta que se revisen
  /// todos los comentarios»). El 💬 sigue con su número hasta que se abran los comentarios de cada ficha; cada toque pasa
  /// a la siguiente y, tras la última, vuelve a la primera.
  Future<void> _irAlComentarioNuevo() async {
    final f = _estado.siguienteComentarioNuevo();
    if (f == null) return;
    if (f.mensajeId > 0) {
      // Si su mensaje ya no está, lo dice `_irAMensaje` («Ese mensaje ya no está en el chat»).
      await _irAMensaje(f.mensajeId);
    } else {
      _aviso('Esa ficha ya no está en el chat.');
    }
  }

  // ── El buscador ────────────────────────────────────────────────────────

  void _alCambiarBusqueda() {
    if (mounted) setState(() {});
  }

  void _abrirBuscador() {
    _esperaServidor?.cancel();
    _enElServidor.limpiar();
    setState(() {
      _buscando = true;
      _filtroBusqueda = '';
      _panelEmojis = false;
      _verLista = false;
      _busqueda.clear();
      _coincidencias = const [];
      _indice = -1;
    });
  }

  /// Cerrarlo deja el chat donde quedó: si se saltó a un mensaje viejo, «ir al final» vuelve a lo último.
  void _cerrarBuscador() {
    _esperaServidor?.cancel();
    _enElServidor.limpiar();
    // Un salto a un resultado que siga en camino ya no mueve el chat.
    _nav++;
    _estado.cancelarSalto();
    setState(() {
      _buscando = false;
      _filtroBusqueda = '';
      _verLista = false;
      _coincidencias = const [];
      _indice = -1;
      _resaltado = null;
    });
  }

  bool _coincideFiltroLocal(Mensaje m) {
    return switch (_filtroBusqueda) {
      'fichas' => m.tipo == 'accion',
      'fotos' => m.tipo == 'imagen',
      'archivos' => m.tipo == 'archivo' || m.tipo == 'video' || m.tipo == 'audio',
      _ => true,
    };
  }

  void _elegirFiltroBusqueda(String filtro) {
    if (_filtroBusqueda == filtro) return;
    setState(() => _filtroBusqueda = filtro);
    _buscar(_busqueda.text);
  }

  /// Lo que se escribió: primero en lo cargado (responde al instante) y, a los 350 ms, en todo el chat.
  void _buscar(String v) {
    final texto = v.trim();
    _esperaServidor?.cancel();
    _enElServidor.limpiar();
    // Lo que se buscaba antes ya no manda: su salto, si sigue en camino, no mueve el chat.
    _nav++;
    _estado.cancelarSalto();
    final q = normalNombre(texto);
    final terminos = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (terminos.isEmpty && _filtroBusqueda.isEmpty) {
      setState(() {
        _coincidencias = const [];
        _indice = -1;
        _verLista = false;
      });
      return;
    }
    final ids = <int>[
      for (final m in _estado.mensajes)
        if (!m.esEliminado &&
            !m.esProvisional &&
            _coincideFiltroLocal(m) &&
            (terminos.isEmpty ||
                (() {
                  final pajar = normalNombre('${_textoBuscable(m)} ${m.adjunto?.nombre ?? ''} ${m.autorNombre}');
                  return terminos.every(pajar.contains);
                })()))
          m.id,
    ];
    setState(() {
      _coincidencias = ids;
      // La más reciente primero, como Telegram.
      _indice = ids.isEmpty ? -1 : ids.length - 1;
    });
    if (ids.isNotEmpty && !_verLista) _irAMensaje(ids.last);
    // El servidor pide 2 letras como mínimo (o un filtro de tipo activo).
    if (texto.runes.length >= 2 || _filtroBusqueda.isNotEmpty) {
      _esperaServidor = Timer(const Duration(milliseconds: 300), () => _buscarEnTodoElChat(texto));
    }
  }

  /// Lo que se busca en un mensaje cargado: lo que se ve. Sin las marcas de formato y, de una ubicación, su nombre y su
  /// dirección (no su JSON), como el servidor (`UbicacionChat::resumen`).
  String _textoBuscable(Mensaje m) {
    if (m.tipo == 'ubicacion') {
      final u = DatosUbicacion.deJson(m.contenido);
      final dir = u == null || u.vivo ? '' : u.direccion.trim();
      return dir.isEmpty ? m.resumen : '${m.resumen} · $dir';
    }
    return sinFormato(m.contenido);
  }

  /// La respuesta del servidor más lo de lo cargado que no trajo (un aviso con negritas o `código`, o un servidor de
  /// antes): las flechas no pierden lo que ya se encontró. Lo que se mira en ESE momento (pudo moverse con ▲▼ mientras el
  /// servidor buscaba) sigue elegido.
  Future<void> _buscarEnTodoElChat(String texto) async {
    if (!await _enElServidor.buscar(texto, filtro: _filtroBusqueda) || !mounted || !_buscando) return;
    final mirando = _indice >= 0 && _indice < _coincidencias.length ? _coincidencias[_indice] : null;
    final error = _enElServidor.error;
    if (error != null) {
      // Queda lo encontrado en lo cargado (también en la lista); si no había nada, se dice por qué.
      if (_coincidencias.isEmpty) _aviso(error);
      return;
    }
    final ids = {..._enElServidor.ids, ..._coincidencias}.toList()..sort();
    final donde = mirando == null ? -1 : ids.indexOf(mirando);
    setState(() {
      _coincidencias = ids;
      _indice = ids.isEmpty ? -1 : (donde >= 0 ? donde : ids.length - 1);
    });
    if (ids.isNotEmpty && donde < 0 && !_verLista) _irAMensaje(ids.last);
  }

  /// Lo encontrado en lo cargado como filas de la lista, del más nuevo al más viejo: lo que enseña la lista sin el servidor.
  List<ResultadoBusqueda> _resultadosLocales() {
    final porId = {for (final m in _estado.mensajes) m.id: m};
    return [
      for (final id in _coincidencias.reversed)
        if (porId[id] case final m?)
          ResultadoBusqueda(
            id: m.id,
            autor: m.autorNombre,
            fecha: m.fecha,
            texto: _textoBuscable(m).trim().isEmpty
                ? (m.adjunto?.nombre ?? '').isEmpty ? '' : '📎 ${m.adjunto!.nombre}'
                : trozoAlrededor(_textoBuscable(m), _busqueda.text),
            usuarioId: m.usuarioId,
            esMio: m.esMio,
          ),
    ];
  }

  /// ▲ (más viejo) y ▼ (más nuevo), sin dar la vuelta, como Telegram.
  void _navegar(int delta) {
    final i = _indice + delta;
    if (i < 0 || i >= _coincidencias.length) return;
    setState(() {
      _indice = i;
      _verLista = false;
    });
    _irAMensaje(_coincidencias[i]);
  }

  /// Un resultado de la lista: vuelve al chat, en ese mensaje. Uno más viejo que los 500 de las flechas se suma a ellas,
  /// en su orden (las flechas siguen yendo del más viejo al más nuevo).
  void _irAResultado(ResultadoBusqueda r) {
    final lista = List<int>.of(_coincidencias);
    if (!lista.contains(r.id)) {
      lista
        ..add(r.id)
        ..sort();
    }
    setState(() {
      _coincidencias = lista;
      _indice = lista.indexOf(r.id);
      _verLista = false;
    });
    _irAMensaje(r.id);
  }

  void _cambiarVista() {
    if (_verLista) {
      _salirDeLaLista();
      return;
    }
    // En lista, el teclado tapaba la mitad de los resultados.
    FocusScope.of(context).unfocus();
    setState(() => _verLista = true);
  }

  /// De la lista al chat (con su botón o con atrás): al resultado que dice el contador, que pudo cambiar si se buscó otra
  /// cosa con la lista abierta.
  void _salirDeLaLista() {
    setState(() => _verLista = false);
    final id = _indice >= 0 && _indice < _coincidencias.length ? _coincidencias[_indice] : null;
    if (id != null && id != _mostrado) _irAMensaje(id);
  }

  /// La lista tiene algo que enseñar: lo del servidor o, si no contestó, lo encontrado en lo cargado.
  bool get _hayLista => _enElServidor.items.isNotEmpty || (_enElServidor.error != null && _coincidencias.isNotEmpty);

  /// «1 de 15» en el chat (el más reciente es el 1, como Telegram: ▲ sube a «2 de 15»), «15 resultados» en la lista;
  /// «Buscando…» mientras el servidor no contesta.
  String get _contadorBusqueda {
    if (_busqueda.text.trim().isEmpty) return '';
    final esperando = _enElServidor.buscando || (_esperaServidor?.isActive ?? false);
    final mas = _enElServidor.tope ? '+' : '';
    final n = _coincidencias.length;
    if (_verLista) {
      // La lista espera al servidor (sus filas grises): todavía no hay cuántos.
      if (esperando) return 'Buscando…';
      if (n == 0) return 'Sin resultados';
      return n == 1 ? '1 resultado' : '$n$mas resultados';
    }
    if (n == 0) return esperando ? 'Buscando…' : 'Sin resultados';
    return '${n - _indice} de $n$mas';
  }

  /// El calendario de la barra (como Telegram): al primer mensaje de ese día, o al último de antes si ese día no hubo.
  Future<void> _irAFecha() async {
    final hoy = DateTime.now();
    final f = await showDatePicker(
      context: context,
      initialDate: hoy,
      firstDate: DateTime(2020),
      lastDate: hoy,
      helpText: 'Ir a la fecha',
      cancelText: 'Cancelar',
      confirmText: 'Ir',
    );
    if (f == null || !mounted) return;
    await _saltarAFecha(f);
  }

  /// Pide a `ajax/ir_a_fecha` el primer mensaje de [f] (o el último anterior) y salta hasta él.
  Future<void> _saltarAFecha(DateTime f) async {
    String dos(int n) => n.toString().padLeft(2, '0');
    try {
      final r = await _estado.api.get('/ajax/ir_a_fecha', query: {'conv': '${widget.conversacion.id}', 'fecha': '${f.year}-${dos(f.month)}-${dos(f.day)}'});
      final id = aInt(r['id']);
      if (!mounted) return;
      if (id <= 0) {
        _aviso('No hay mensajes de esa fecha.');
        return;
      }
      setState(() => _verLista = false);
      await _irAMensaje(id);
    } on ApiError catch (e) {
      _aviso(e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
    }
  }

  // ── Fotos, videos, documentos, contactos, ubicación y notas de voz ──────

  /// 📎 como Telegram (14 nov 2026, `lib/ui/adjuntar.dart`): la hoja elige y aquí se manda por el camino de siempre. Sin
  /// `chat.send_media`, la hoja trae solo Ubicación y Contacto.
  Future<void> _adjuntar() async {
    setState(() => _panelEmojis = false);
    final app = context.read<AppEstado>();
    final r = await mostrarHojaAdjuntar(
      context,
      puedeArchivos: app.arranque?.enviarArchivos ?? true,
      ubicacionEnVivo: app.arranque?.puede('ubicacion') ?? false,
      buscarContactos: widget.chats.contactos,
      destino: widget.conversacion.titulo,
      archivos: app.archivos,
    );
    if (!mounted || r == null) return;
    switch (r) {
      case AdjuntarMedios(:final elegidos, :final ilegibles):
        // Lo que no se pudo leer del teléfono lo dice el chat: la hoja ya se cerró y se habría llevado el aviso.
        final aviso = avisoDeIlegibles(ilegibles, fotos: true);
        if (aviso != null) _aviso(aviso);
        await _previsualizar(elegidos);
      case AdjuntarFoto():
        await _camara();
      case AdjuntarVideo():
        await _grabarVideo();
      case AdjuntarArchivos(:final lista, :final ilegibles):
        _alFinal();
        // Lo que no se pudo leer, enseguida: lo demás se sabe al terminar de subir, y eso puede tardar.
        final aviso = avisoDeIlegibles(ilegibles);
        if (aviso != null) _aviso(aviso);
        final errores = await _estado.enviarArchivos(lista);
        if (errores.isNotEmpty) _aviso([if (aviso != null) aviso, ...errores].join('\n'));
      case AdjuntarContacto(:final persona):
        _alFinal();
        await _estado.enviarContacto(
          id: aInt(persona['id']),
          nombre: aTexto(persona['nombre_display']),
          cargo: aTexto(persona['cargo']).isNotEmpty ? aTexto(persona['cargo']) : aTexto(persona['rol']),
          correo: aTexto(persona['correo']),
          telefono: aTexto(persona['telefono']),
        );
      case final AdjuntarUbicacion u:
        _alFinal();
        final error = await _estado.enviarUbicacion(
          lat: u.lat,
          lng: u.lng,
          precision: u.precision,
          direccion: u.direccion,
          minutos: u.minutos,
          // Un servidor sin `ubicacion` en sus capacidades recibe el texto de respaldo.
          nativa: app.arranque?.puede('ubicacion') ?? false,
        );
        if (error != null) {
          _aviso(error);
        } else if (u.minutos != null) {
          // La primera en tiempo real de la sesión: lo que le falte a Android para que siga con la app cerrada.
          if (!mounted) return;
          await pedirQueSigaConLaAppCerrada(context);
        }
    }
  }

  /// Lo compartido desde otra app que se está preparando para este chat (la pastilla «Preparando 37 de 200»).
  int? _esperandoCompartido;

  /// Lo que otra app compartió con este chat (18 nov 2026), en cuanto esté preparado: las fotos y los videos a la vista
  /// previa de siempre (con el texto como pie de la primera), los demás archivos a «Enviar a…», y un texto solo a la caja
  /// de escribir. Nada sale sin un toque más.
  Future<void> _recibirCompartido(int lote) async {
    final fuente = CompartirEntrante.instancia;
    var c = fuente.actual.value;
    if (!mounted || c == null || c.lote != lote) return;
    if (!c.listo) {
      setState(() => _esperandoCompartido = lote);
      c = await fuente.cuandoEsteListo(lote);
      if (!mounted) return;
      setState(() => _esperandoCompartido = null);
      if (c == null) return;
    }
    unawaited(fuente.olvidar(lote));
    final listo = c;
    final avisos = <String>[
      for (final g in listo.grandes) '«${g.nombre}» pesa ${(g.bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB: el máximo es 30 MB.',
      if (avisoDeIlegibles(listo.fallidos) case final ilegibles?) ilegibles,
    ];
    if (avisos.isNotEmpty) _aviso(avisos.join('\n'));
    final texto = listo.textoCompleto;
    final medios = listo.fotosYVideos;
    final otros = listo.otros;
    if (medios.isNotEmpty) {
      final elegidos = [
        for (final a in medios)
          Elegido(ruta: a.ruta, nombre: a.nombre, mime: a.mime)
            ..ancho = a.ancho
            ..alto = a.alto,
      ];
      if (texto.isNotEmpty) elegidos.first.pie = texto;
      await _previsualizar(elegidos);
    }
    if (!mounted) return;
    if (otros.isNotEmpty) {
      final ok = await confirmarArchivosCompartidos(context, archivos: otros, destino: widget.conversacion.titulo);
      if (!mounted) return;
      if (ok) {
        _alFinal();
        final errores = await _estado.enviarArchivos([
          for (final a in otros)
            EnvioArchivo(
              ruta: a.ruta,
              nombre: a.nombre,
              mime: a.mime,
              // Una canción va como audio aunque Android diga «video/mp4» (un .m4a); lo demás, como documento.
              comoAudio: a.mime.startsWith('audio/'),
              comoDocumento: !a.mime.startsWith('audio/'),
            ),
        ]);
        if (errores.isNotEmpty) _aviso(errores.join('\n'));
      }
    }
    // Un texto sin fotos (un enlace, lo copiado de otra app) va a la caja: se revisa antes de mandarlo.
    if (medios.isEmpty && texto.isNotEmpty && mounted) _ponerEnLaCaja(texto);
  }

  void _cancelarCompartido() {
    final lote = _esperandoCompartido;
    if (lote == null) return;
    unawaited(CompartirEntrante.instancia.cancelar(lote));
    setState(() => _esperandoCompartido = null);
  }

  /// Escribe [t] en la caja (después de lo que hubiera) y deja el teclado listo.
  void _ponerEnLaCaja(String t) {
    final antes = _texto.text.trimRight();
    final nuevo = antes.isEmpty ? t : '$antes\n$t';
    _texto.value = TextEditingValue(text: nuevo, selection: TextSelection.collapsed(offset: nuevo.length));
    _foco.requestFocus();
  }

  Elegido _elegidoDe(XFile x) {
    final mime = (x.mimeType ?? '').isNotEmpty ? x.mimeType! : mimeDeNombre(x.name);
    return Elegido(ruta: x.path, nombre: x.name, mime: mime);
  }

  Future<void> _camara() async {
    try {
      final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 80);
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

  /// El ⊞: las herramientas del grupo (o las de «Tú»), las que el servidor dice (`ajax/integraciones`). Al admin le llegan
  /// todas, también en un chat 1 a 1 (11 nov 2026): las que no están en este chat, con su aviso (`HerramientasDelChat`).
  /// Las herramientas de este chat, traídas al abrirlo: el menú sale al instante y se pone al día por detrás.
  HerramientasDelChat? _herramientasDelChat;
  bool _abriendoHerramientas = false;

  /// Si la última vez que se pidieron no había señal: el menú lo dice, porque enseña las guardadas en el teléfono.
  bool _herramientasSinRed = false;

  /// Las últimas que dio el servidor, guardadas en el teléfono (30 oct 2026): sin señal el ⊞ no abría, y con él no se
  /// llegaba a «Tomar asistencia», que sí trabaja sin internet (guarda la marca y la sube sola). Al admin, con
  /// `admin_todas` y `aviso_fuera`, para que sin señal también salgan la línea y los avisos.
  String get _claveHerramientas => 'u${_estado.miId}_herramientas_${widget.conversacion.id}';

  Future<HerramientasDelChat> _pedirHerramientas() async {
    final r = await _estado.api.get('/ajax/integraciones', query: {'conv': '${widget.conversacion.id}'});
    final h = HerramientasDelChat.fromJson(r);
    _herramientasSinRed = false;
    unawaited(_estado.local?.guardar(_claveHerramientas, jsonEncode(h.paraGuardar())));
    unawaited(_asegurarHerramientasBase(h));
    return _herramientasDelChat = h;
  }

  Future<void> _asegurarHerramientasBase(HerramientasDelChat h) async {
    final local = _estado.local;
    if (local == null) return;
    final claveBase = 'u${_estado.miId}_herramientas_base';
    if (!widget.conversacion.esPropia) {
      final actual = await local.leer(claveBase);
      if (actual != null && actual.isNotEmpty) return;
    }
    final limpias = <Map<String, dynamic>>[
      for (final item in h.lista) Map<String, dynamic>.from(item)..remove('en_chat'),
    ];
    final base = HerramientasDelChat(lista: limpias, adminTodas: false);
    await local.guardar(claveBase, jsonEncode(base.paraGuardar()));
  }

  Future<HerramientasDelChat?> _herramientasGuardadas() async {
    final local = _estado.local;
    if (local == null) return null;
    final crudo = await local.leer(_claveHerramientas);
    if (crudo != null && crudo.isNotEmpty) {
      try {
        return HerramientasDelChat.fromJson(jsonDecode(crudo));
      } catch (_) {}
    }
    final baseCruda = await local.leer('u${_estado.miId}_herramientas_base');
    if (baseCruda == null || baseCruda.isEmpty) return null;
    try {
      _herramientasSinRed = true;
      return HerramientasDelChat.fromJson(jsonDecode(baseCruda));
    } catch (_) {
      return null;
    }
  }

  /// Primero las del teléfono (el menú abre al instante, con o sin señal), y luego las del servidor encima.
  Future<void> _precargarHerramientas() async {
    _herramientasDelChat ??= await _herramientasGuardadas();
    try {
      await _pedirHerramientas();
    } on ApiError catch (e) {
      if (e.sinRed) _herramientasSinRed = true;
    } catch (_) {
      // Se vuelven a pedir al tocar el ⊞.
    }
  }

  /// El ⊞. Un toque mientras se abre no abre otro menú encima (26 oct 2026: con la red lenta, cada toque esperaba al
  /// servidor y al final salían varios menús, uno sobre otro).
  Future<void> _herramientas() async {
    if (_abriendoHerramientas) return;
    _abriendoHerramientas = true;
    try {
      await _abrirHerramientas();
    } finally {
      _abriendoHerramientas = false;
    }
  }

  Future<bool> _toggleFavoritaHerramienta(String clave, bool favorita) async {
    try {
      final r = await _estado.api.post('/ajax/herramienta_pref', {
        'accion': 'favorita',
        'clave': clave,
        'favorita': favorita ? '1' : '0',
      });
      if (r['ok'] != true) return false;
      final actual = _herramientasDelChat;
      if (actual != null) {
        final nuevaLista = ordenarHerramientas(
          actual.lista.map((e) => aTexto(e['clave']) == clave ? {...e, 'favorita': favorita} : e).toList(),
        );
        final h = HerramientasDelChat(lista: nuevaLista, adminTodas: actual.adminTodas, avisoFuera: actual.avisoFuera);
        _herramientasDelChat = h;
        unawaited(_estado.local?.guardar(_claveHerramientas, jsonEncode(h.paraGuardar())));
      }
      return true;
    } catch (_) {
      if (mounted) _aviso('No se pudo actualizar favorita.');
      return false;
    }
  }

  void _registrarUsoHerramienta(String clave) {
    final actual = _herramientasDelChat;
    if (actual != null) {
      final nuevaLista = ordenarHerramientas(
        actual.lista.map((e) => aTexto(e['clave']) == clave ? {...e, 'usos': herramientaUsos(e) + 1} : e).toList(),
      );
      final h = HerramientasDelChat(lista: nuevaLista, adminTodas: actual.adminTodas, avisoFuera: actual.avisoFuera);
      _herramientasDelChat = h;
      unawaited(_estado.local?.guardar(_claveHerramientas, jsonEncode(h.paraGuardar())));
    }
    unawaited(
      _estado.api.post('/ajax/herramienta_pref', {'accion': 'uso', 'clave': clave}).catchError((_) => <String, dynamic>{}),
    );
  }

  Future<void> _abrirHerramientas() async {
    setState(() => _panelEmojis = false);
    final guardada = _herramientasDelChat ?? await _herramientasGuardadas();
    final HerramientasDelChat herramientas;
    if (guardada != null) {
      herramientas = _herramientasDelChat = guardada;
      unawaited(_precargarHerramientas());
    } else {
      _aviso('Cargando las herramientas…');
      try {
        herramientas = await _pedirHerramientas();
      } on ApiError catch (e) {
        _aviso(e.sinRed ? '${e.avisoCorto}. Las herramientas de este chat se guardan en el teléfono la primera vez que lo abres con internet.' : e.mensaje);
        return;
      }
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
    if (!mounted) return;
    final lista = herramientas.lista;
    final elegida = await elegirHerramienta(
      context,
      lista,
      sinRed: _herramientasSinRed,
      adminTodas: herramientas.adminTodas,
      avisoFuera: herramientas.avisoFuera,
      onToggleFavorita: _toggleFavoritaHerramienta,
    );
    if (elegida == null || !mounted) return;
    if (elegida.startsWith('!')) {
      _aviso('Tu rol no puede usar esta herramienta.');
      return;
    }
    _registrarUsoHerramienta(elegida);
    switch (elegida) {
      case 'mi_aviso':
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MiAvisoPantalla()));
        unawaited(_estado.refrescarRecientes());
      case 'olvido_marca':
        final repMarca = await abrirOlvidoMarca(
          context,
          api: _estado.api,
          conversacionId: widget.conversacion.id,
        );
        if (repMarca != null) _alGuardarHerramienta(repMarca);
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
      case 'descuento':
        // «Solicitar descuento» (27 oct 2026): su ficha queda en este grupo si tiene la herramienta, y si no en «Tú»
        // (lo decide el servidor, `DescuentoDelChat::publicarFicha`, con el id de este chat, como la web).
        final pedidoDescuento = await abrirDescuento(
          context,
          api: _estado.api,
          local: context.read<AppEstado>().local ?? AlmacenEnMemoria(),
          conv: widget.conversacion.id,
        );
        if (pedidoDescuento != null) _alGuardarHerramienta(pedidoDescuento);
      case 'solicitud_pago' || 'presupuesto' || 'egreso' || 'ingreso':
        final herramienta = lista.where((x) => aTexto(x['clave']) == elegida).firstOrNull;
        final tramite = await abrirTramiteNuevo(
          context,
          api: _estado.api,
          clave: elegida,
          conv: widget.conversacion.id,
          titulo: aTexto(herramienta?['titulo']),
          icono: aTexto(herramienta?['icono']),
        );
        // El egreso y el ingreso no hacen sonar el timbre: sin esto, su ficha no saldría hasta el siguiente sondeo.
        if (tramite != null) _alGuardarHerramienta(tramite);
      case 'observacion':
        final observacion = await abrirObservacionNueva(context, api: _estado.api, conv: widget.conversacion.id);
        if (observacion != null) _alGuardarHerramienta(observacion);
      case 'catalogo':
        final app = context.read<AppEstado>();
        final publicado = await abrirCatalogoChat(
          context,
          api: _estado.api,
          conv: widget.conversacion.id,
          local: _estado.local ?? app.local,
          miId: _estado.miId > 0 ? _estado.miId : (app.arranque?.usuarioId ?? 0),
        );
        if (publicado != null) _alGuardarHerramienta(publicado);
      case 'catalogo_tecno':
        final publicadoTecno = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => TecnoCatalogoPantalla(
              api: _estado.api,
              conversacionId: widget.conversacion.id,
            ),
          ),
        );
        if (publicadoTecno == true && mounted) {
          unawaited(_estado.refrescarRecientes());
        }
      case 'cierre_cajas':
        // La ficha de lo recibido o devuelto queda en este chat si tiene la herramienta, y en el «Tú» del cajero.
        final revisado = await abrirCierreCajas(context, api: _estado.api, conv: widget.conversacion.id);
        if (revisado != null) _alGuardarHerramienta(revisado);
      case 'cierre_tienda':
        // Cierre diario y cuadre de devoluciones para tiendas.
        final hecho = await abrirMiCierreCaja(context, api: _estado.api, conv: widget.conversacion.id);
        if (hecho != null) _alGuardarHerramienta(hecho);
      case 'devolucion_factura':
        // Devolución de factura para tiendas: recientes, fotos de mercancía y Face ID.
        final dev = await abrirDevolucionFactura(context, api: _estado.api);
        if (dev != null) _alGuardarHerramienta(dev);
      case 'mi_planificacion' || 'panel_equipo':
        // Lo que se asigna o se cumple llega a los chats «Tú» por el servidor: aquí no hay ficha que traer.
        await abrirPlanificacion(context, _estado.api, equipo: elegida == 'panel_equipo');
      case 'planificacion_diaria':
        // «Planificación diaria» (0.9.86): actividades del día, compañeros frecuentes y enlace con Mi agenda.
        final plan = await abrirPlanificacionDiaria(context, api: _estado.api, conv: widget.conversacion.id);
        if (plan != null) _alGuardarHerramienta(plan);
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
      case 'descuentos_dia':
        // «Descuentos del día» (0.9.14): guarda por los métodos del modal de la cabecera; el aviso del día sale a los
        // grupos de las reglas, no a este chat.
        final guardados = await abrirDescuentosDia(context, api: _estado.api);
        if (guardados != null) _alGuardarHerramienta(guardados);
      case 'checkin_diario':
        // «Check-in diario» del vehículo (0.9.14): su ficha sale en este chat si tiene la herramienta.
        final checkinHecho = await abrirCheckinDiario(context, api: _estado.api, conv: widget.conversacion.id);
        if (checkinHecho != null) _alGuardarHerramienta(checkinHecho);
      case 'lavado_vehiculo':
        // «Lavado de carro» (0.9.43): la ficha sale al TERMINAR un lavado, en este chat si tiene la herramienta. Empezarlo no
        // deja nada en el chat: el lavado en curso vive en el servidor.
        final lavado = await abrirLavadoVehiculo(context, api: _estado.api, conv: widget.conversacion.id);
        if (lavado != null) _alGuardarHerramienta(lavado);
      case 'salida_vehiculo':
        // «Marcar salida» (0.9.43): su ficha sale en este chat si tiene la herramienta.
        final salida = await abrirSalidaVehiculo(context, api: _estado.api, conv: widget.conversacion.id);
        if (salida != null) _alGuardarHerramienta(salida);
      case 'carga_combustible':
        final carga = await abrirCargaCombustible(context, api: _estado.api, conv: widget.conversacion.id);
        if (carga != null) _alGuardarHerramienta(carga);
      case 'descarga_combustible':
        final descarga = await abrirDescargaCombustible(context, api: _estado.api, conv: widget.conversacion.id);
        if (descarga != null) _alGuardarHerramienta(descarga);
      case 'checkin_equipos':
        // «Checkin de equipos» (0.9.18): su ficha sale en este chat si tiene la herramienta.
        final auditada = await abrirCheckinEquipos(context, api: _estado.api, conv: widget.conversacion.id);
        if (auditada != null) _alGuardarHerramienta(auditada);
      case 'checkin_llaves':
        // «Checkin de llaves» (0.9.35): las fichas del checkin y del juego salen en este chat si tiene la herramienta.
        final llaves = await abrirCheckinLlaves(context, api: _estado.api, conv: widget.conversacion.id);
        if (llaves != null) _alGuardarHerramienta(llaves);
      case 'checkin_supervisor_tienda':
        // «Checkin de Supervisor de Tienda» (Supervisión Master, 0.9.74): resumen publicado en el chat si viene de uno.
        final sup = await abrirCheckinSupervisorTienda(context, api: _estado.api, conv: widget.conversacion.id);
        if (sup != null) _alGuardarHerramienta(sup);
      case 'deuda_colaborador':
        // «Deuda de colaborador» (CxP de colaboradores, 0.9.91): al guardar publica ficha en el grupo CxP de colaboradores.
        final movDeuda = await abrirNuevoMovimientoDeuda(context, api: _estado.api);
        if (movDeuda != null) _alGuardarHerramienta(movDeuda);
      case 'solicitud_deuda':
        // «Solicitud de carga de deuda» (1.0.3): solicita cargar una deuda a un colaborador con soporte opcional de hasta 5 fotos.
        final solDeuda = await abrirNuevaSolicitudDeuda(
          context,
          api: _estado.api,
          conversacionId: widget.conversacion.id,
        );
        if (solDeuda != null) _alGuardarHerramienta(solDeuda);
      case 'hacer_entrega':
        // «Hacer entrega» (Entregas GHM, 0.9.94): registra entrega con foto(s) y publica la ficha en el grupo Entregas GHM.
        final entGhm = await abrirHacerEntrega(context, api: _estado.api, conv: widget.conversacion.id);
        if (entGhm != null) _alGuardarHerramienta(entGhm);
      case 'checkin_vehiculos':
        // «Checkin de vehículos» (0.9.18): su ficha sale en este chat si tiene la herramienta.
        final inspeccion = await abrirCheckinVehiculos(context, api: _estado.api, conv: widget.conversacion.id);
        if (inspeccion != null) _alGuardarHerramienta(inspeccion);
      case 'revision_gratis':
        // «Revisión gratis» (0.9.22): no deja ficha en el chat, como en la web.
        await abrirRevisionGratis(context, api: _estado.api);
      case 'conteo_inventario':
        // «Conteo de inventario» (0.9.32): seguir el conteo o empezar otro. La ficha sale por las Reglas al terminar, en su
        // grupo, no en este chat.
        final app = context.read<AppEstado>();
        await abrirConteoInventario(context, api: _estado.api, local: app.local, miId: app.arranque?.usuarioId ?? 0);
      case 'codigos_barras':
        // «Códigos de barras» (0.9.32): el código y las 3 fotos de cada producto; tampoco deja ficha en el chat.
        await abrirCodigosBarras(context, api: _estado.api);
      case 'cambio_negociacion':
        // «Cambio de negociación» (0.9.17): la ficha queda en este chat si tiene la herramienta; si no, en «Tú», y le llega
        // al gerente que la aprueba (o a Dirección) por el servidor (`App\Negociacion\AvisoCambio`).
        final pedida = await abrirCambioNegociacion(context, api: _estado.api, conv: widget.conversacion.id);
        if (pedida != null) _alGuardarHerramienta(pedida);
      case 'cambio_retiro_entrega':
        // «Cambio de retiro y entrega» (23 nov 2026): pasa un pedido entre retiro en oficina y contra camión, incluso en ruta.
        final pedidaRet = await abrirCambioRetiroEntrega(context, api: _estado.api, conv: widget.conversacion.id);
        if (pedidaRet != null) _alGuardarHerramienta(pedidaRet);
      case 'carga_compra':
        // «Solicitud de carga de compra» (0.9.12): la guarda el `store()` de la web, y su ficha llega al grupo «Cargas de
        // compra» por las Reglas (no a este chat): aquí solo el aviso.
        final cargada = await abrirCargaCompra(context, api: _estado.api);
        if (cargada != null) _alGuardarHerramienta(cargada);
      case 'solicitud_ajuste':
        // «Solicitud de ajuste» (0.9.85): ajustes de inventario y traslados rápidos con conteo aplicado opcional.
        final ajMsg = await abrirSolicitudAjuste(context, api: _estado.api);
        if (ajMsg != null) _alGuardarHerramienta(ajMsg);
      case 'solicitud_traslado':
        final trfMsg = await abrirSolicitudTraslado(context, api: _estado.api, convId: widget.conversacion.id);
        if (trfMsg != null) _alGuardarHerramienta(trfMsg);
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
      backgroundColor: pal.fondo,
      builder: (h) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('«$titulo» se usa por ahora desde el chat web', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 8),
              Text('Llega a la app en las próximas versiones. Mientras tanto, abre este mismo chat en el navegador y búscala en el ⊞.',
                  style: TextStyle(fontSize: 14, color: pal.gris, height: 1.4)),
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

  // Las pantallas del chat salen con el modo (diurno o nocturno): sus barras, menús y diálogos también.
  @override
  Widget build(BuildContext context) => TemaDelChat(child: Builder(builder: _construir));

  Widget _construir(BuildContext context) {
    final c = widget.conversacion;
    final app = context.read<AppEstado>();
    final api = app.api;
    final arriba = MediaQuery.paddingOf(context).top;
    return ChangeNotifierProvider.value(
      value: _estado,
      child: PopScope(
        canPop: !_panelEmojis && !_buscando,
        onPopInvokedWithResult: (hecho, _) {
          if (hecho) return;
          if (_panelEmojis) {
            setState(() => _panelEmojis = false);
          } else if (_buscando && _verLista) {
            // De la lista, atrás vuelve al chat con la búsqueda (en el resultado del contador); otra vez atrás la cierra.
            _salirDeLaLista();
          } else if (_buscando) {
            _cerrarBuscador();
          }
        },
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: pal.tgFondo[1],
            systemNavigationBarIconBrightness: Brightness.light,
          ),
          child: Scaffold(
            backgroundColor: pal.tgFondo[3],
            body: Consumer<ConversacionEstado>(
              builder: (context, e, _) {
                final miembros = e.miembros;
                final yo = miembros.where((m) => m.yo).map((m) => m.nombre).firstOrNull ?? '';
                final nombres = [for (final m in miembros) m.nombre];
                final hayFijado = e.fijados.isNotEmpty && !_buscando;
                final hayRestringida = e.miVistaRestringida && !_buscando;
                // Lo que tapan arriba la cabecera flotante, el fijado y la franja de vista restringida: la lista empieza debajo.
                final altoArriba = arriba + (_altoArriba ?? (60 + (hayFijado ? 58 : 0) + (hayRestringida ? 42 : 0)));
                WidgetsBinding.instance.addPostFrameCallback((_) => _medirArriba());
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    const RepaintBoundary(child: FondoTelegram()),
                    Column(
                      children: [
                        Expanded(
                          child: Stack(
                            children: [
                              // La burbuja de «escribiendo» va abajo a la izquierda, fuera de la lista (no le corre las
                              // filas a «ir a la mención» ni al buscador), y la lista sube lo justo para dejarle sitio.
                              Positioned.fill(
                                child: ListenableBuilder(
                                  listenable: widget.chats,
                                  builder: (context, _) => _lista(e, api, app, c, nombres, yo,
                                      arriba: altoArriba, abajo: widget.chats.quienesEscriben(c.id).isEmpty ? 6 : (c.esGrupo ? 64 : 48)),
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
                                right: 12,
                                bottom: 10,
                                child: _buscando
                                    // Buscando, solo ▲ y ▼ (como Telegram); en la lista, nada.
                                    ? (_verLista
                                        ? const SizedBox.shrink()
                                        : Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _flechaDeBusqueda(
                                                clave: 'buscador_anterior',
                                                etiqueta: 'Resultado anterior, más viejo',
                                                icono: Icons.keyboard_arrow_up_rounded,
                                                activa: _indice > 0,
                                                alTocar: () => _navegar(-1),
                                              ),
                                              const SizedBox(height: 10),
                                              _flechaDeBusqueda(
                                                clave: 'buscador_siguiente',
                                                etiqueta: 'Resultado siguiente, más nuevo',
                                                icono: Icons.keyboard_arrow_down_rounded,
                                                activa: _indice >= 0 && _indice < _coincidencias.length - 1,
                                                alTocar: () => _navegar(1),
                                              ),
                                            ],
                                          ))
                                    : Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          // Los comentarios nuevos de las fichas de este chat: el 💬 naranja (10 nov 2026).
                                          _apareciendo(
                                            e.totalComentariosNuevos > 0,
                                            _BotonFlotante(
                                              key: const ValueKey('chat_boton_coment'),
                                              etiqueta: 'Ir a la siguiente ficha con comentarios sin revisar',
                                              numero: e.totalComentariosNuevos,
                                              alTocar: _irAlComentarioNuevo,
                                              fondo: const Color(0xFFF97316),
                                              fondoNumero: const Color(0xFFC2410C),
                                              child: const Icon(Icons.mode_comment_rounded, size: 22, color: Colors.white),
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          _apareciendo(
                                            e.totalMenciones > 0,
                                            _BotonFlotante(
                                              etiqueta: 'Ir a donde te mencionaron',
                                              numero: e.totalMenciones,
                                              alTocar: _irALaMencion,
                                              child: Text('@', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: pal.tgIconoGris, height: 1)),
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          // En un trozo viejo del historial sale siempre: es el camino de vuelta a lo último, con
                                          // lo que llegó mientras tanto.
                                          _apareciendo(
                                            _lejosDelFinal || e.historial || e.volviendo,
                                            _BotonFlotante(
                                              key: const ValueKey('chat_ir_al_final'),
                                              etiqueta: 'Ir al final',
                                              numero: e.historial ? e.nuevosFuera : e.mensajes.where((m) => m.id > _vistoHasta && !m.esMio && !m.esProvisional).length,
                                              alTocar: _alFinal,
                                              child: e.volviendo
                                                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: pal.tgIconoGris))
                                                  : Icon(Icons.keyboard_arrow_down_rounded, color: pal.tgIconoGris, size: 32),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              // Lo que otra app compartió con este chat, mientras se prepara (18 nov 2026).
                              if (_esperandoCompartido != null)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 12,
                                  child: Center(
                                    child: ValueListenableBuilder<Compartido?>(
                                      valueListenable: CompartirEntrante.instancia.actual,
                                      builder: (context, v, _) {
                                        final listo = v != null && v.lote == _esperandoCompartido ? v : null;
                                        return AvisoPreparando(hechas: listo?.hechos ?? 0, total: listo?.total ?? 0, alCancelar: _cancelarCompartido);
                                      },
                                    ),
                                  ),
                                ),
                              // La lista de resultados tapa el chat entero (la cabecera de cristal flota encima).
                              if (_buscando)
                                Positioned.fill(
                                  child: AnimatedSwitcher(
                                    duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180),
                                    child: _verLista
                                        ? ListaResultados(
                                            key: const ValueKey('buscador_lista'),
                                            busqueda: _enElServidor,
                                            alElegir: _irAResultado,
                                            idDeAutor: _idDeAutor,
                                            miNombre: app.arranque?.nombre ?? '',
                                            actual: _indice >= 0 && _indice < _coincidencias.length ? _coincidencias[_indice] : null,
                                            arriba: altoArriba,
                                            esperando: _esperaServidor?.isActive ?? false,
                                            // Sin el servidor (sin red, un servidor de antes), lo encontrado en lo cargado.
                                            respaldo: _enElServidor.error != null ? _resultadosLocales() : const [],
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (!_buscando && _soloLecturaAvisos)
                          SafeArea(
                            top: false,
                            child: Container(
                              key: const ValueKey('chat_solo_admins_banner'),
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                color: pal.tarjeta.withValues(alpha: 0.94),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: pal.borde),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text('📢', style: TextStyle(fontSize: 16)),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'Solo los administradores pueden enviar mensajes en los avisos de esta comunidad.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris, height: 1.3),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (!_buscando)
                          CajaMensaje(
                            controlador: _texto,
                            foco: _foco,
                            respondiendo: e.respondiendo,
                            alCancelarRespuesta: e.cancelarRespuesta,
                            editando: e.editando,
                            alCancelarEdicion: e.cancelarEdicion,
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
                            // Al admin, el ⊞ también en los chats 1 a 1 (11 nov 2026, `HerramientasDelAdmin`).
                            alHerramientas: chatConHerramientas(c, admin: app.arranque?.admin ?? false) ? _herramientas : null,
                          ),
                        if (_buscando)
                          BarraBuscador(
                            contador: _contadorBusqueda,
                            enLista: _verLista,
                            hayLista: _hayLista,
                            alCambiarVista: _cambiarVista,
                            // Solo con un servidor que ya atiende `ajax/ir_a_fecha` (`servidor.capacidades`, 14 nov 2026).
                            alIrAFecha: (app.arranque?.puede('ir_a_fecha') ?? false) ? _irAFecha : null,
                          ),
                      ],
                    ),
                    // La fecha de lo que se ve, mientras se desliza.
                    Positioned(
                      top: altoArriba + 6,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: AnimatedOpacity(
                            opacity: _verFecha && _fechaFlotante.isNotEmpty ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            child: _Servicio(
                              child: Text(_fechaFlotante,
                                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Colors.white, height: 1.25)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // La cabecera y el fijado flotan sobre los mensajes, que pasan por debajo.
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Padding(
                        padding: EdgeInsets.only(top: arriba),
                        child: Column(
                          key: _llaveArriba,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              child: _buscando
                                  ? KeyedSubtree(key: const ValueKey('buscador'), child: _cabeceraBuscador())
                                  : KeyedSubtree(key: const ValueKey('cabecera'), child: _cabecera(c, e)),
                            ),
                            if (hayFijado)
                              _BarraFijado(
                                fijado: e.fijados[e.fijados.length - 1 - _fijadoVisto % e.fijados.length],
                                numero: e.fijados.length - _fijadoVisto % e.fijados.length,
                                total: e.fijados.length,
                                alTocar: _tocarFijado,
                                alVerTodos: _verFijados,
                              ),
                            if (hayRestringida) const _BarraVistaRestringida(),
                          ],
                        ),
                      ),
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

  /// La cabecera de Telegram en pastillas: volver, el chat (tocarlo abre su información) y el «⋮».
  Widget _cabecera(Conversacion c, ConversacionEstado e) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            _Circulo(
              etiqueta: 'Volver',
              alTocar: () => Navigator.of(context).maybePop(),
              child: Icon(Icons.arrow_back_rounded, color: pal.tgNombre, size: 24),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _Cristal(
                alTocar: _abrirInfo,
                child: Row(
                  children: [
                    const SizedBox(width: 5),
                    Avatar(
                      id: c.esGrupo || c.otroUsuarioId == 0 ? c.id : c.otroUsuarioId,
                      titulo: c.titulo,
                      radio: 19,
                      icono: c.esPropia ? Icons.bookmark_rounded : null,
                      foto: c.esPropia ? null : c.foto,
                      usuarioId: c.esGrupo || c.esPropia ? null : c.otroUsuarioId,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // El nombre entero: si no cabe en una línea, en dos (antes se cortaba).
                          Text(c.titulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: pal.tgNombre, height: 1.2)),
                          ListenableBuilder(
                            listenable: widget.chats,
                            builder: (context, _) => _Subtitulo(conversacion: c, chats: widget.chats, miembros: e.miembros.length),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 48,
              height: 48,
              decoration: _Cristal.decoracion(redondo: true),
              child: PopupMenuButton<String>(
                tooltip: 'Más',
                padding: EdgeInsets.zero,
                icon: Icon(Icons.more_vert_rounded, color: pal.tgNombre),
                position: PopupMenuPosition.under,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                onSelected: (v) {
                  if (v == 'fijados') _verFijados();
                  if (v == 'buscar') _abrirBuscador();
                  if (v == 'info') _abrirInfo();
                  if (v == 'acceso') _crearAcceso();
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'info', child: Text(c.esGrupo ? 'ℹ️  Info. del grupo' : 'ℹ️  Info. del contacto')),
                  const PopupMenuItem(value: 'buscar', child: Text('🔍  Buscar en el chat')),
                  PopupMenuItem(value: 'fijados', enabled: e.fijados.isNotEmpty, child: Text('📌  Mensajes fijados (${e.fijados.length})')),
                  if (!c.esPropia) const PopupMenuItem(value: 'acceso', child: Text('📲  Crear acceso directo')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Un botón flotante que aparece y se va como los de Telegram: crece desde 0,6 y se funde.
  Widget _apareciendo(bool ver, Widget child) => AnimatedScale(
        scale: ver ? 1 : 0.6,
        duration: const Duration(milliseconds: 200),
        curve: tgSalida,
        child: AnimatedOpacity(
          opacity: ver ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(ignoring: !ver, child: child),
        ),
      );

  /// ▲ o ▼ del buscador: apagada (y sin tocarse) en el primer o el último resultado.
  Widget _flechaDeBusqueda({required String clave, required String etiqueta, required IconData icono, required bool activa, required VoidCallback alTocar}) {
    return AnimatedOpacity(
      opacity: activa ? 1 : 0.45,
      duration: const Duration(milliseconds: 150),
      child: IgnorePointer(
        ignoring: !activa,
        child: _BotonFlotante(
          key: ValueKey(clave),
          etiqueta: etiqueta,
          numero: 0,
          alTocar: alTocar,
          activo: activa,
          child: Icon(icono, color: pal.tgIconoGris, size: 32),
        ),
      ),
    );
  }

  /// La cabecera mientras se busca, como Telegram: ← y la caja «Buscar», con ✕ para borrar o la ruedita mientras el
  /// servidor busca. El contador y las flechas van abajo ([BarraBuscador]) y a la derecha.
  Widget _cabeceraBuscador() {
    final hay = _busqueda.text.isNotEmpty;
    const filtros = [
      ('', 'Todos'),
      ('fichas', '📋 Fichas'),
      ('fotos', '📷 Fotos'),
      ('archivos', '📎 Archivos'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                _Circulo(etiqueta: 'Cerrar el buscador', alTocar: _cerrarBuscador, child: Icon(Icons.arrow_back_rounded, color: pal.tgNombre)),
                const SizedBox(width: 6),
                Expanded(
                  child: _Cristal(
                    child: Row(
                      children: [
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextField(
                            controller: _busqueda,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            cursorColor: pal.tgAzul,
                            style: TextStyle(fontSize: 16, color: pal.tgNombre),
                            decoration: InputDecoration(
                              hintText: 'Buscar',
                              hintStyle: TextStyle(color: pal.tgHora),
                              border: InputBorder.none,
                              isDense: true,
                            ),
                            onChanged: _buscar,
                            onSubmitted: (_) {},
                          ),
                        ),
                        if (hay)
                          IconButton(
                            key: const ValueKey('buscador_borrar'),
                            tooltip: 'Borrar',
                            onPressed: () {
                              _busqueda.clear();
                              _buscar('');
                            },
                            icon: _enElServidor.buscando
                                ? SizedBox(
                                    width: 26,
                                    height: 26,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        CircularProgressIndicator(key: const ValueKey('buscador_buscando'), strokeWidth: 2, color: pal.tgIconoGris),
                                        Icon(Icons.close_rounded, size: 16, color: pal.tgIconoGris),
                                      ],
                                    ),
                                  )
                                : Icon(Icons.close_rounded, color: pal.tgIconoGris),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filtros.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final (k, lbl) = filtros[i];
                final activo = _filtroBusqueda == k;
                return GestureDetector(
                  key: ValueKey('buscador_filtro_${k.isEmpty ? 'todos' : k}'),
                  onTap: () => _elegirFiltroBusqueda(k),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: activo ? pal.tgAzul : pal.tarjeta.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: activo ? pal.tgAzul : pal.borde),
                    ),
                    child: Text(
                      lbl,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: activo ? Colors.white : pal.tgNombre),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  int _idDeAutor(String autor) => _idsPorNombre[autor] ?? 0;

  Widget _lista(ConversacionEstado e, Api api, AppEstado app, Conversacion c, List<String> nombres, String yo, {double arriba = 8, double abajo = 6}) {
    if (e.cargando) return const Center(child: CircularProgressIndicator(color: Colors.white));
    if (e.error != null && e.mensajes.isEmpty) {
      return Center(
        child: _Servicio(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e.error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
              TextButton(onPressed: e.cargar, style: TextButton.styleFrom(foregroundColor: Colors.white), child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }
    if (e.mensajes.isEmpty) {
      final vacioTxt = e.miVistaRestringida
          ? '🔒 Aún no tienes mensajes visibles aquí. Escribe un mensaje o espera a que te respondan o etiqueten.'
          : 'No hay mensajes aún.\n¡Escribe el primero!';
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _Servicio(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Text(vacioTxt, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14.5, height: 1.4)),
            ),
          ),
        ),
      );
    }
    final filas = _filasDe(e.mensajes, miId: app.arranque?.usuarioId ?? 0, miNombre: app.arranque?.nombre ?? '');
    _filas = filas;
    return NotificationListener<UserScrollNotification>(
      onNotification: (n) {
        _ocultarFecha?.cancel();
        if (n.direction == ScrollDirection.idle) {
          _ocultarFecha = Timer(const Duration(milliseconds: 1400), () {
            if (mounted) setState(() => _verFecha = false);
          });
        } else if (!_verFecha) {
          setState(() => _verFecha = true);
        }
        return false;
      },
      child: ScrollablePositionedList.builder(
      itemScrollController: _items,
      itemPositionsListener: _posiciones,
      reverse: true,
      padding: EdgeInsets.only(top: arriba, bottom: abajo),
      itemCount: filas.length + (e.cargandoAnteriores ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= filas.length) {
          return const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)));
        }
        final f = filas[i];
        if (f is DateTime) return _Separador(texto: separadorDeDia(f));
        if (f is _NoLeidos) return _BandaNoLeidos(cuantos: f.cuantos);
        final m = f as Mensaje;
        final t = _tandas[m.id];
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
          primero: t?.primero ?? true,
          ultimo: t?.ultimo ?? true,
          conAvatar: c.esGrupo,
          idDeAutor: _idDeAutor,
          alTocarCita: (id) => _irAMensaje(id),
          alTocarPedido: _irAFichaPedido,
          alTocarAvatar: _abrirPerfilDeUsuario,
        );
        Widget hijo = m.esProvisional || m.esSistema || m.esEliminado
            ? burbuja
            : _DeslizarParaResponder(alResponder: () => _responder(m), child: burbuja);
        if (_nuevos.contains(m.id)) hijo = _Entrada(id: m.id, hechos: _animados, mia: m.esMio, child: hijo);
        return KeyedSubtree(key: ValueKey(m.esProvisional ? 'p${m.id}' : 'm${m.id}'), child: hijo);
      },
      ),
    );
  }

  /// Mensajes, separadores de día y la banda de no leídos, del más nuevo al más viejo (la lista va al revés). De paso,
  /// las tandas: mensajes seguidos de la misma persona, el mismo día y con menos de 10 minutos entre uno y otro, que
  /// Telegram junta (nombre en el primero, cola y avatar en el último).
  List<Object> _filasDe(List<Mensaje> mensajes, {required int miId, required String miNombre}) {
    final filas = <Object>[];
    // Lo que no había leído al abrir, de los demás (`ponerSeparadorNoLeidos` de la web): la banda va encima del
    // primero. Si lo cargado ya empieza dentro de lo no leído, hay más arriba, y el total lo dice la lista.
    final sinLeer = _leidoAlAbrir >= 0 && !_bandaFuera
        ? mensajes.where((m) => m.id > _leidoAlAbrir && !m.esMio && !m.esProvisional).toList()
        : const <Mensaje>[];
    final primeraSinLeer = sinLeer.isEmpty ? 0 : sinLeer.first.id;
    final nuevos = sinLeer.isEmpty ? 0 : (sinLeer.length > widget.conversacion.noLeidos ? sinLeer.length : widget.conversacion.noLeidos);
    bool bandaEntre(Mensaje a, Mensaje b) => primeraSinLeer > 0 && b.id == primeraSinLeer;
    bool seJuntan(Mensaje a, Mensaje b) =>
        !a.esSistema &&
        !b.esSistema &&
        a.esMio == b.esMio &&
        a.usuarioId == b.usuarioId &&
        mismoDia(a.fecha, b.fecha) &&
        b.fecha.difference(a.fecha).inMinutes.abs() < 10 &&
        !bandaEntre(a, b);
    final tandas = <int, ({bool primero, bool ultimo})>{};
    final ids = <String, int>{if (miNombre.isNotEmpty && miId > 0) miNombre: miId};
    for (var i = 0; i < mensajes.length; i++) {
      final m = mensajes[i];
      final antes = i > 0 ? mensajes[i - 1] : null;
      final despues = i + 1 < mensajes.length ? mensajes[i + 1] : null;
      tandas[m.id] = (primero: antes == null || !seJuntan(antes, m), ultimo: despues == null || !seJuntan(m, despues));
      if (m.usuarioId > 0 && m.autorNombre.isNotEmpty) ids[m.autorNombre] = m.usuarioId;
    }
    _tandas = tandas;
    _idsPorNombre = ids;

    var bandaPuesta = false;
    for (var i = mensajes.length - 1; i >= 0; i--) {
      final m = mensajes[i];
      filas.add(m);
      final anterior = i > 0 ? mensajes[i - 1] : null;
      // La banda va justo encima del primer mensaje de otro que no había leído.
      if (!bandaPuesta && primeraSinLeer > 0 && m.id == primeraSinLeer) {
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

/// Lo flotante de la cabecera: blanco casi opaco, redondo y con una sombra corta, como las pastillas de Telegram.
class _Cristal extends StatelessWidget {
  const _Cristal({required this.child, this.alTocar});

  final Widget child;
  final VoidCallback? alTocar;

  static BoxDecoration decoracion({bool redondo = false}) => BoxDecoration(
        color: pal.vidrio,
        borderRadius: redondo ? null : BorderRadius.circular(24),
        shape: redondo ? BoxShape.circle : BoxShape.rectangle,
        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 12, offset: Offset(0, 2))],
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: decoracion(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _Circulo extends StatelessWidget {
  const _Circulo({required this.etiqueta, required this.alTocar, required this.child});

  final String etiqueta;
  final VoidCallback alTocar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiqueta,
      child: Container(
        width: 48,
        height: 48,
        decoration: _Cristal.decoracion(redondo: true),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: alTocar, child: Center(child: child)),
        ),
      ),
    );
  }
}

/// La pastilla de servicio de Telegram (los días, los avisos, «no hay mensajes»): verde oscuro transparente.
class _Servicio extends StatelessWidget {
  const _Servicio({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: pal.tgServicio, borderRadius: BorderRadius.circular(14)),
      child: child,
    );
  }
}

/// Un mensaje que llega mientras se mira: sube desde abajo, crece un poco y aparece (una sola vez: si se va de la
/// pantalla y vuelve, ya no). Con «menos movimiento» en el teléfono, aparece sin más.
class _Entrada extends StatefulWidget {
  const _Entrada({required this.id, required this.hechos, required this.mia, required this.child});

  final int id;
  final Set<int> hechos;
  final bool mia;
  final Widget child;

  @override
  State<_Entrada> createState() => _EntradaState();
}

class _EntradaState extends State<_Entrada> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  late final Animation<double> _curva = CurvedAnimation(parent: _c, curve: tgSalida);

  @override
  void initState() {
    super.initState();
    if (widget.hechos.add(widget.id)) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _curva,
      child: widget.child,
      builder: (context, hijo) {
        final v = _curva.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 22),
            child: Transform.scale(
              scale: 0.92 + 0.08 * v,
              alignment: widget.mia ? Alignment.bottomRight : Alignment.bottomLeft,
              child: hijo,
            ),
          ),
        );
      },
    );
  }
}

/// Los botones redondos sobre la lista, a la derecha: «@» e «ir al final», blancos con su contador azul (Telegram).
class _BotonFlotante extends StatelessWidget {
  const _BotonFlotante({
    super.key,
    required this.etiqueta,
    required this.numero,
    required this.alTocar,
    required this.child,
    this.fondo,
    this.fondoNumero,
    this.activo = true,
  });

  final String etiqueta;
  final int numero;
  final VoidCallback alTocar;
  final Widget child;

  /// El 💬 de los comentarios va en naranja; los demás, en el vidrio de siempre.
  final Color? fondo;
  final Color? fondoNumero;

  /// Apagado (▲ en el más viejo, ▼ en el más nuevo): el lector de pantalla lo dice desactivado.
  final bool activo;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: activo,
      label: etiqueta,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: fondo ?? pal.vidrio,
              shape: BoxShape.circle,
              boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 8, offset: Offset(0, 2))],
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: alTocar, child: Center(child: child)),
            ),
          ),
          if (numero > 0)
            Positioned(
              top: -7,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fondoNumero ?? pal.tgAzul,
                    borderRadius: BorderRadius.circular(11),
                    border: fondoNumero == null ? null : Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(numero > 999 ? '999+' : '$numero', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, height: 1)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// «N miembros» (o «Ana escribe…») en un grupo; en un privado, «en línea» en azul o su cargo; «Notas personales» en
/// «Tú». Sin conexión con el servidor, «Esperando red…», como Telegram (29 oct 2026): sin eso, el chat guardado se
/// veía igual que con conexión y no se sabía por qué lo escrito se quedaba con el reloj.
class _Subtitulo extends StatelessWidget {
  const _Subtitulo({required this.conversacion, required this.chats, required this.miembros});

  final Conversacion conversacion;
  final ChatsEstado chats;
  final int miembros;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final estilo = TextStyle(fontSize: 13.5, color: pal.tgHora, height: 1.2);
    if (chats.sinRed) return Text('Esperando red…', maxLines: 1, style: estilo);
    final escribe = chats.textoEscribiendo(c);
    if (escribe != null) {
      return Text(escribe, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo.copyWith(color: pal.tgAzulTexto));
    }
    if (c.esPropia) return Text('Notas personales', style: estilo);
    if (c.esGrupo) {
      final texto = miembros > 0 ? (miembros == 1 ? '1 miembro' : '$miembros miembros') : (c.subtitulo.isEmpty ? 'Grupo' : c.subtitulo);
      return Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
    }
    final enLinea = c.enLinea || chats.enLinea.contains(c.otroUsuarioId);
    if (enLinea) return Text('en línea', style: estilo.copyWith(color: pal.tgAzulTexto));
    return Text(c.subtitulo.isNotEmpty ? c.subtitulo : 'desconectado', maxLines: 1, overflow: TextOverflow.ellipsis, style: estilo);
  }
}

/// Deslizar un mensaje hacia la IZQUIERDA lo responde, como en Telegram (hacia la derecha se vuelve atrás). Asoma la
/// flecha en un círculo a la derecha y, al pasar el punto, un toque en la mano.
class _DeslizarParaResponder extends StatefulWidget {
  const _DeslizarParaResponder({required this.alResponder, required this.child});

  final VoidCallback alResponder;
  final Widget child;

  @override
  State<_DeslizarParaResponder> createState() => _DeslizarParaResponderState();
}

class _DeslizarParaResponderState extends State<_DeslizarParaResponder> {
  static const _umbral = 64.0;
  double _dx = 0;
  bool _avisado = false;

  void _soltar() {
    if (-_dx >= _umbral) widget.alResponder();
    setState(() {
      _dx = 0;
      _avisado = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final avance = (-_dx / _umbral).clamp(0.0, 1.0);
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        ArrastreHacia: GestureRecognizerFactoryWithHandlers<ArrastreHacia>(
          () => ArrastreHacia(-1, debugOwner: this),
          (r) => r
            ..onUpdate = (d) {
              setState(() => _dx = (_dx + d.delta.dx).clamp(-_umbral * 1.4, 0.0));
              if (-_dx >= _umbral && !_avisado) {
                _avisado = true;
                HapticFeedback.lightImpact();
              }
            }
            ..onEnd = (_) {
              _soltar();
            }
            ..onCancel = () => setState(() {
                  _dx = 0;
                  _avisado = false;
                }),
        ),
      },
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          if (_dx < -6)
            Padding(
              padding: const EdgeInsets.only(right: 18),
              child: Opacity(
                opacity: avance,
                child: Transform.scale(
                  scale: 0.6 + 0.4 * avance,
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: pal.tgServicio, shape: BoxShape.circle),
                    child: const Icon(Icons.reply_rounded, size: 20, color: Colors.white),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: Duration(milliseconds: _dx == 0 ? 240 : 0),
            curve: tgSalida,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// La barra del mensaje fijado de Telegram, flotando bajo la cabecera: la raya azul partida en tantos trozos como
/// fijados (hasta 4), «Mensaje fijado #N» y su texto. Tocarla va a ese mensaje y enseña el anterior; el icono de la
/// derecha abre la lista de todos.
class _BarraVistaRestringida extends StatelessWidget {
  const _BarraVistaRestringida();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Container(
        key: const ValueKey('barra_vista_restringida'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: _Cristal.decoracion().copyWith(borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '🔒 Vista restringida: solo ves tus mensajes, respuestas, menciones y fijados',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta2, height: 1.25),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarraFijado extends StatelessWidget {
  const _BarraFijado({required this.fijado, required this.numero, required this.total, required this.alTocar, required this.alVerTodos});

  final MensajeFijado fijado;
  final int numero;
  final int total;
  final VoidCallback alTocar;
  final VoidCallback alVerTodos;

  @override
  Widget build(BuildContext context) {
    final trozos = total.clamp(1, 4);
    // Cuál de los trozos se ilumina: el que toca, contando desde el más viejo, dentro de la ventana de 4.
    final elegido = trozos == 1 ? 0 : ((numero - 1) % trozos);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: Container(
        height: 52,
        decoration: _Cristal.decoracion().copyWith(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: alTocar,
            child: Row(
              children: [
                const SizedBox(width: 12),
                SizedBox(
                  width: 2.5,
                  height: 36,
                  child: Column(
                    children: [
                      for (var i = 0; i < trozos; i++)
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: EdgeInsets.only(top: i == 0 ? 0 : 1.5),
                            decoration: BoxDecoration(
                              color: i == elegido ? pal.tgAzul : pal.tgAzul.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (hijo, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a), child: hijo),
                    ),
                    child: Column(
                      key: ValueKey(fijado.id),
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(total > 1 ? 'Mensaje fijado #$numero' : 'Mensaje fijado',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.tgAzulTexto, height: 1.2)),
                        Text(sinFormato(fijado.texto),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: pal.tgNombre, height: 1.25)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Todos los mensajes fijados',
                  onPressed: alVerTodos,
                  icon: Icon(Icons.format_list_bulleted_rounded, color: pal.tgIconoGris, size: 22),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «Hoy», «Ayer», «2 de octubre»: la pastilla de servicio de Telegram.
class _Separador extends StatelessWidget {
  const _Separador({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _Servicio(
          child: Text(texto, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: Colors.white, height: 1.25)),
        ),
      ),
    );
  }
}

/// La banda de Telegram donde empieza lo no leído: blanca, de lado a lado, con «Mensajes no leídos» en azul.
class _BandaNoLeidos extends StatelessWidget {
  const _BandaNoLeidos({required this.cuantos});

  final int cuantos;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 6),
      color: pal.vidrio,
      alignment: Alignment.center,
      child: Text(cuantos == 1 ? '1 mensaje no leído' : '$cuantos mensajes no leídos',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: pal.tgTextoBandaNoLeidos)),
    );
  }
}
