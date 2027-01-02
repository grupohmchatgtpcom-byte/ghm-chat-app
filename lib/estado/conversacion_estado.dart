import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/ubicacion_en_vivo.dart';
import '../modelos/auditoria_previa.dart';
import '../modelos/conversacion.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/ubicacion.dart';
import '../modelos/util.dart';
import 'cola_envio.dart';

/// Una conversación abierta: sus mensajes, los anteriores al subir, el envío,
/// los leídos y lo que se hace con un mensaje (responder, reaccionar, fijar,
/// borrar, reenviar). Los mensajes nuevos le llegan del sondeo de
/// `ChatsEstado` (`alSondear`), igual que en la web: un solo sondeo para todo.
class ConversacionEstado extends ChangeNotifier {
  ConversacionEstado(
    this.api,
    this.conversacion, {
    required this.miId,
    required this.miNombre,
    this.local,
    this.cola,
    this.precalentarFichas = false,
  });

  final Api api;
  final Conversacion conversacion;
  final int miId;
  final String miNombre;
  final bool precalentarFichas;
  bool _precalentandoFichas = false;

  /// Los últimos mensajes guardados en el teléfono: el chat abre al instante.
  final AlmacenLocal? local;

  /// Lo escrito sin red espera aquí y sale solo (la comparte toda la app).
  final ColaEnvio? cola;

  int get id => conversacion.id;

  /// En orden cronológico (el más viejo primero).
  final List<Mensaje> mensajes = [];

  /// Índice local de la ficha de pedido vigente (mayor `id` y etiqueta de estado) por `pedido_id`.
  /// Se actualiza al cargar, fusionar o aplicar ediciones en sitio para reflejar el estado en vivo y cachés.
  final Map<int, ({int mensajeId, String estadoLabel})> _fichasPedidosVigentes = {};
  final Set<int> _colaForzarFichas = {};

  /// Devuelve el último mensaje cargado para [pedidoId], si existe.
  ({int mensajeId, String estadoLabel})? ultimoMensajeDePedido(int pedidoId) =>
      pedidoId > 0 ? _fichasPedidosVigentes[pedidoId] : null;

  void _recalcularFichasVigentes() {
    _fichasPedidosVigentes.clear();
    for (final m in mensajes) {
      final f = m.accion;
      if (f == null || m.esEliminado || m.id <= 0 || tipoDeFicha(f) != TipoFicha.pedido) continue;
      final pid = f.entidadId > 0 ? f.entidadId : aInt(f.snapshot['pedido_id']);
      if (pid <= 0) continue;
      final prev = _fichasPedidosVigentes[pid];
      if (prev == null || m.id >= prev.mensajeId) {
        _fichasPedidosVigentes[pid] = (mensajeId: m.id, estadoLabel: estadoDePedido(f.snapshot).texto);
      }
    }
  }

  /// Los fijados de la conversación, el más reciente al final.
  List<MensajeFijado> fijados = [];

  /// El mensaje al que se va a responder (banner sobre la caja).
  Mensaje? respondiendo;

  /// El mensaje mío que se está editando: la caja de escribir pasa a modo edición, como WhatsApp (27 oct 2026).
  Mensaje? editando;

  /// El número de ediciones de la conversación que trajo `ajax/mensajes` (-1 = no se sabe): el sondeo lo manda como
  /// `ed` y, si cambió, trae los `editados` para reemplazarlos aquí.
  int ediciones = -1;

  bool cargando = true;

  /// Ya contestó el servidor a la carga de la apertura (bien o mal). Lo guardado en el teléfono se pinta antes, pero no
  /// trae lo que llegó desde la última vez: la pantalla espera a esto para abrir en la banda «N mensajes no leídos».
  bool recibido = false;
  bool cargandoAnteriores = false;
  bool hayMas = false;
  String? error;

  /// En un grupo con vista restringida para mí: solo veo mis mensajes, respuestas directas, menciones y fijados.
  late bool miVistaRestringida = conversacion.miVistaRestringida;

  /// Hasta dónde leyeron los demás: mis mensajes hasta aquí van con ✓✓.
  int maxLeidoId = 0;

  /// Los miembros del grupo, para la lista del «@» y para resaltar las menciones. Vacía en un privado.
  List<Miembro> miembros = const [];

  /// Los mensajes donde me mencionaron y todavía no he visto (el botón «@»), del más viejo al más nuevo.
  List<int> mencionesPendientes = [];

  /// Las menciones sin ver en los comentarios de las fichas de este chat (`ajax/menciones` → `comentarios`): a qué
  /// mensaje (la ficha) ir y qué documento abrir. Cuentan en el botón «@» después de las de los mensajes.
  List<({int mensajeId, String tipo, int entidad, int n})> mencionesComentarios = [];

  /// Lo que dice el botón «@» (la web, `mencTotal`).
  int get totalMenciones => mencionesPendientes.length + mencionesComentarios.fold(0, (a, x) => a + x.n);

  /// Para que la lista de chats baje su «@» en el acto (`ChatsEstado.ponerMenciones`).
  void Function(int quedan)? alCambiarMenciones;

  /// Los comentarios nuevos de las fichas de este chat (`ajax/menciones` → `nuevos`, 10 nov 2026), aunque no me nombren:
  /// el botón 💬 naranja. Una por ficha, de la más vieja a la más nueva.
  List<({int mensajeId, String tipo, int entidad, int n})> comentariosNuevos = [];

  /// Lo que dice el botón 💬.
  int get totalComentariosNuevos => comentariosNuevos.fold(0, (a, x) => a + x.n);

  /// La última ficha a la que llevó el 💬 (`tipo:entidad`), para que el toque siguiente pase a la otra (la web, `comentUlt`).
  String _comentUlt = '';

  /// Para que la lista de chats baje su 💬 en el acto (`ChatsEstado.ponerComentarios`).
  void Function(int quedan)? alCambiarComentarios;

  final _efectos = StreamController<({int mensajeId, int toques})>.broadcast();
  Timer? _esperaMenciones;

  int _leidoAvisado = 0;
  int _idLocal = 0;
  bool _cerrada = false;
  bool _refrescando = false;

  // ── El trozo del historial (13 nov 2026, la web: `CHAT_STATE.historial` y `saltarAMensajeLejano`) ──

  /// La lista enseña un TROZO del historial, alrededor de un mensaje viejo al que se saltó (el buscador, una mención), y
  /// no lo último: así se llega a un mensaje de hace meses sin cargar todo lo de en medio. Mientras tanto lo que llega no se
  /// pega debajo (dejaría un hueco): suma en [nuevosFuera]. Bajar hasta el fondo ([cargarPosteriores]) trae lo que sigue
  /// hasta empalmar con lo último; «ir al final» y mandar algo ([volverALoReciente]) vuelven a lo último.
  bool historial = false;

  /// Trayendo lo que sigue al trozo, o volviendo a lo último: el botón «ir al final» enseña que está en ello.
  bool cargandoPosteriores = false;
  bool volviendo = false;
  bool _hayPosteriores = false;

  /// Lo de los demás que llegó mientras se ve el trozo: el número del botón «ir al final».
  int nuevosFuera = 0;

  /// El último mensaje del servidor mientras se ve el trozo (o mientras se vuelve a lo último): el `desde` del sondeo.
  int _ultimoReal = 0;

  /// El último confirmado que hay en la lista.
  int get _ultimoEnLista => mensajes.fold(0, (a, m) => m.id > a ? m.id : a);

  /// El último mensaje que confirmó el servidor: el `desde` del sondeo. Con un trozo del historial en pantalla, el último
  /// de verdad, no el del trozo: si no, el sondeo traería otra vez todo lo de después.
  int get ultimoIdServidor => _ultimoReal > _ultimoEnLista ? _ultimoReal : _ultimoEnLista;

  Future<void> cargar() async {
    cargando = true;
    error = null;
    final vrRaw = await local?.leer('u${miId}_conv_${id}_vr');
    final vrGuardada = vrRaw == null ? null : (vrRaw == '1');
    final mismoModoVista = vrGuardada == null ? !miVistaRestringida : vrGuardada == miVistaRestringida;
    // Lo guardado y lo que espera en la cola, al instante (solo si el modo de vista restringida coincide con la caché).
    final guardados = mismoModoVista ? await _leerGuardados() : const <Mensaje>[];
    var edGuardado = -1;
    if (guardados.isNotEmpty) {
      mensajes
        ..clear()
        ..addAll(guardados);
      cargando = false;
      hayMas = guardados.length >= 50;
      final edRaw = await local?.leer('u${miId}_conv_${id}_ed');
      if (edRaw != null) edGuardado = int.tryParse(edRaw) ?? -1;
    } else if (!mismoModoVista) {
      mensajes.removeWhere((m) => !m.esProvisional);
    }
    _recalcularFichasVigentes();
    _sumarPendientes();
    _avisar();
    // Con muchos no leídos, hasta el primero de ellos (el servidor da 100 como mucho), como la web: así la banda cae
    // donde toca y se abre ahí. Si hay caché tibia con su versión de ediciones y el mismo modo de vista, pide delta (`delta_desde`).
    final pedir = conversacion.noLeidos + 10;
    final limite = pedir < 50 ? 50 : (pedir > 100 ? 100 : pedir);
    final ultimoCache = guardados.isNotEmpty ? guardados.fold<int>(0, (a, m) => m.id > a ? m.id : a) : 0;
    final pedirDelta = mismoModoVista && ultimoCache > 0 && edGuardado >= 0 && conversacion.noLeidos <= 30;
    final version = _version;
    try {
      var r = await api.get('/ajax/mensajes', query: {
        'conv': '$id',
        'limite': '$limite',
        if (pedirDelta) 'delta_desde': '$ultimoCache',
        if (pedirDelta) 'ed_cliente': '$edGuardado',
      });
      var fueDelta = pedirDelta;
      if (r.containsKey('mi_vista_restringida')) {
        final nuevaRest = aBool(r['mi_vista_restringida']);
        if (nuevaRest != miVistaRestringida) {
          miVistaRestringida = nuevaRest;
          if (pedirDelta) {
            r = await api.get('/ajax/mensajes', query: {
              'conv': '$id',
              'limite': '$limite',
            });
            fueDelta = false;
          }
        }
      }
      // Si mientras tanto se saltó a un mensaje (una «@», una cita), la lista es la del salto: no se pisa.
      if (version == _version) {
        final llegados = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
        if (fueDelta && aBool(r['delta']) && guardados.isNotEmpty) {
          if (llegados.isNotEmpty) _fusionar(llegados);
        } else {
          final provisionales = mensajes.where((m) => m.esProvisional).toList();
          mensajes
            ..clear()
            ..addAll(llegados)
            ..addAll(provisionales);
          hayMas = aBool(r['hay_mas']);
        }
        final deltaEditados = aListaDeMapas(r['editados']);
        if (deltaEditados.isNotEmpty) aplicarEdiciones(deltaEditados);
        _recalcularFichasVigentes();
      }
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      if (r.containsKey('ediciones')) ediciones = aInt(r['ediciones']);
      _ponerLeidos(aInt(r['max_leido_id']));
      _guardar();
      await marcarLeido();
      if (precalentarFichas && api.cacheOffline != null && !_cerrada) {
        unawaited(precalentarFichasRecientes());
      }
    } on ApiError catch (e) {
      // Con lo guardado en pantalla, el error no tapa nada: el sondeo lo reintenta.
      if (mensajes.where((m) => !m.esProvisional).isEmpty) error = e.mensaje;
    }
    cargando = false;
    recibido = true;
    _avisar();
  }

  /// Lo que espera en la cola para este chat, pintado como provisional «🕒». Un archivo, con su copia del teléfono.
  void _sumarPendientes() {
    for (final p in cola?.deConversacion(id) ?? const <Pendiente>[]) {
      if (mensajes.any((m) => m.clienteUuid == p.clienteUuid)) continue;
      final a = p.archivo;
      mensajes.add(Mensaje.provisional(
        idLocal: --_idLocal,
        usuarioId: miId,
        autorNombre: miNombre,
        contenido: p.contenido,
        clienteUuid: p.clienteUuid,
        respondeA: p.respondeA,
        tipo: p.tipo,
        adjunto: a == null
            ? null
            : Adjunto(
                id: 0,
                nombre: a.nombre,
                mime: a.mime,
                tamanio: 0,
                ext: a.extension,
                ancho: a.ancho,
                alto: a.alto,
                duracionMs: a.duracionMs,
                onda: a.onda,
                rutaLocal: a.ruta,
              ),
        envio: a,
      )..estado = EstadoEnvio.enCola);
    }
  }

  /// La cola mandó uno de este chat: el provisional pasa a ser el real. Con la cita que se veía (la subida de un
  /// archivo no la devuelve).
  void confirmarPendiente(String clienteUuid, Mensaje real) {
    final antes = mensajes.where((m) => m.esProvisional && m.clienteUuid == clienteUuid).firstOrNull;
    final confirmado = antes != null && real.respondeInfo == null && antes.respondeInfo != null
        ? real.copiaCon(respondeInfo: antes.respondeInfo, respondeA: antes.respondeA)
        : real;
    mensajes.removeWhere((m) => m.esProvisional && m.clienteUuid == clienteUuid);
    if (confirmado.id > 0 && !mensajes.any((x) => x.id == confirmado.id)) {
      _fusionar([confirmado]);
    }
    _guardar();
    _avisar();
  }

  /// El servidor no lo aceptó (sin acceso, chat borrado…): queda en rojo.
  void rechazarPendiente(String clienteUuid, String error) {
    for (final m in mensajes.where((m) => m.esProvisional && m.clienteUuid == clienteUuid)) {
      m
        ..estado = EstadoEnvio.fallido
        ..error = error;
    }
    _avisar();
  }

  Future<List<Mensaje>> _leerGuardados() async {
    final crudo = await local?.leer('u${miId}_conv_$id');
    if (crudo == null) return const [];
    try {
      final d = jsonDecode(crudo);
      return d is List ? d.whereType<Map<String, dynamic>>().map(Mensaje.fromJson).toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  /// Los últimos 50 confirmados, para abrir al instante la próxima vez. Un trozo del historial no: no es lo último (ni
  /// mientras se vuelve de él: la lista sigue siendo el trozo hasta que llega lo último).
  void _guardar() {
    final l = local;
    if (l == null || historial || volviendo) return;
    final confirmados = mensajes.where((m) => !m.esProvisional).toList();
    final ultimos = confirmados.length > 50 ? confirmados.sublist(confirmados.length - 50) : confirmados;
    l.guardar('u${miId}_conv_$id', jsonEncode(ultimos.map((m) => m.toJson()).toList()));
    l.guardar('u${miId}_conv_${id}_vr', miVistaRestringida ? '1' : '0');
    if (ediciones >= 0) l.guardar('u${miId}_conv_${id}_ed', '$ediciones');
  }

  /// Recarga completa sin `delta_desde` cuando el servidor cambia en vivo `mi_vista_restringida` (restringido ↔ libre).
  Future<void> _recargarPorCambioDeVista() async {
    final version = ++_version;
    historial = false;
    nuevosFuera = 0;
    try {
      final r = await api.get('/ajax/mensajes', query: {
        'conv': '$id',
        'limite': '50',
      });
      if (version != _version) return;
      if (r.containsKey('mi_vista_restringida')) {
        miVistaRestringida = aBool(r['mi_vista_restringida']);
      }
      final llegados = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
      final provisionales = mensajes.where((m) => m.esProvisional).toList();
      mensajes
        ..clear()
        ..addAll(llegados)
        ..addAll(provisionales);
      hayMas = aBool(r['hay_mas']);
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      if (r.containsKey('ediciones')) ediciones = aInt(r['ediciones']);
      _ponerLeidos(aInt(r['max_leido_id']));
      _recalcularFichasVigentes();
      _guardar();
    } on ApiError {
      // El siguiente sondeo o apertura reintenta.
    }
    _avisar();
  }

  /// Vuelve a pedir los últimos 50 y los pone al día: reacciones, fijados y
  /// borrados de los demás, que el sondeo no trae (solo trae los nuevos). Lo
  /// llama el timbre del chat abierto. Con un trozo del historial en pantalla, los últimos 50 DEL TROZO: es lo que se ve
  /// (y lo que cambia al tocar una de sus fichas).
  Future<void> refrescarRecientes() async {
    if (_refrescando || cargando || volviendo) return;
    _refrescando = true;
    final version = _version;
    // Hasta dónde llegaba la lista al pedir: lo que llegó después (una tanda del trozo, el sondeo) no venía en la respuesta
    // y no por eso está borrado.
    final tope = _ultimoEnLista;
    try {
      final r = await api.get('/ajax/mensajes', query: {
        'conv': '$id',
        'limite': '50',
        if (historial && tope > 0) 'cursor': '${tope + 1}',
      });
      final recientes = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
      // Mientras tanto se saltó a otro sitio o se volvió a lo último: esto era de la lista de antes.
      if (version != _version) throw const _OtraLista();
      if (recientes.isNotEmpty) {
        final desde = recientes.first.id;
        final ids = recientes.map((m) => m.id).toSet();
        // Lo que ya no viene en ese tramo fue borrado.
        for (var i = 0; i < mensajes.length; i++) {
          final m = mensajes[i];
          if (!m.esProvisional && m.id >= desde && m.id <= tope && !ids.contains(m.id) && !m.esEliminado) {
            mensajes[i] = m.comoEliminado();
          }
        }
        _fusionar(recientes);
      }
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      if (r.containsKey('ediciones')) ediciones = aInt(r['ediciones']);
      _ponerLeidos(aInt(r['max_leido_id']));
      _recalcularFichasVigentes();
      _guardar();
    } on ApiError {
      // El siguiente toque lo vuelve a intentar.
    } on _OtraLista {
      // El siguiente toque lo vuelve a intentar, ya sobre la lista nueva.
    }
    _refrescando = false;
    _avisar();
  }

  /// Después de una tanda que no llegó (sin red, el servidor caído), la siguiente espera: sin esto se pedía otra en cada
  /// repintado, decenas por segundo, mientras el borde siguiera a la vista.
  static const _esperaTrasFallo = Duration(seconds: 3);
  DateTime? _anterioresNoAntesDe;
  DateTime? _posterioresNoAntesDe;

  static bool _esperando(DateTime? hasta) => hasta != null && DateTime.now().isBefore(hasta);

  /// Al llegar arriba: 50 más viejos que el primero que hay. No mientras se vuelve a lo último: la lista de ahora es el
  /// trozo, y lo que trajera iría encima de lo último.
  Future<void> cargarAnteriores() async {
    if (!hayMas || cargandoAnteriores || mensajes.isEmpty || volviendo || _esperando(_anterioresNoAntesDe)) return;
    final primero = mensajes.where((m) => m.id > 0).fold<int>(0, (a, m) => a == 0 || m.id < a ? m.id : a);
    if (primero == 0) return;
    cargandoAnteriores = true;
    _avisar();
    final version = _version;
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'cursor': '$primero', 'limite': '50'});
      if (version != _version) throw const _OtraLista();
      final viejos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).where((m) => !mensajes.any((x) => x.id == m.id)).toList();
      mensajes.insertAll(0, viejos);
      hayMas = aBool(r['hay_mas']);
      _recalcularFichasVigentes();
      _anterioresNoAntesDe = null;
    } on ApiError {
      // Se reintenta al volver a llegar arriba, pasada la espera.
      _anterioresNoAntesDe = DateTime.now().add(_esperaTrasFallo);
    } on _OtraLista {
      // La lista cambió entera (un salto, la vuelta a lo último): se pide otra vez desde la nueva.
    }
    cargandoAnteriores = false;
    _avisar();
  }

  /// Sube cada vez que la lista se reemplaza entera (un salto, la vuelta a lo último): lo que llegue de una petición hecha
  /// sobre la lista de antes ya no se pega.
  int _version = 0;

  /// Sube con cada salto: si se salta otra vez antes de que llegue el primero, el primero ya no vale.
  int _saltos = 0;

  /// El salto que esté en camino ya no vale: la pantalla fue a otra parte (otra búsqueda, otro resultado, cerrar el
  /// buscador). Si llega, no reemplaza la lista.
  void cancelarSalto() => _saltos++;

  /// Lleva la lista al mensaje [msgId] con su alrededor: los 40 de antes y los 40 de después, en dos peticiones a la vez
  /// (`cursor` y `despues` de `ajax/mensajes`), como `saltarAMensajeLejano` de la web. Si lo de después ya llega hasta lo
  /// último, no es un trozo: es el chat de siempre, desde más atrás. Lo que se está mandando sigue al final. Null si quedó
  /// en la lista; si no, por qué (vacío: lo dejó atrás otro salto o «ir al final», y no hay nada que avisar).
  Future<String?> saltarA(int msgId) async {
    if (mensajes.any((m) => m.id == msgId)) return null;
    final salto = ++_saltos;
    final version = _version;
    final List<Map<String, dynamic>> rs;
    try {
      rs = await Future.wait([
        api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '40', 'cursor': '${msgId + 1}'}),
        api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '40', 'despues': '$msgId'}),
      ]);
    } on ApiError catch (e) {
      if (salto != _saltos) return '';
      return e.sinRed ? '${e.avisoCorto}: no se pudo llegar a ese mensaje.' : 'No se pudo llegar a ese mensaje.';
    }
    if (_cerrada || salto != _saltos || version != _version) return '';
    final antes = aListaDeMapas(rs[0]['mensajes']).map(Mensaje.fromJson);
    final despues = aListaDeMapas(rs[1]['mensajes']).map(Mensaje.fromJson).where((m) => m.id > msgId);
    final lista = [...antes, ...despues]..sort((a, b) => a.id.compareTo(b.id));
    if (!lista.any((m) => m.id == msgId)) return 'Ese mensaje ya no está en el chat.';
    _version++;
    volviendo = false;
    final real = ultimoIdServidor;
    final provisionales = mensajes.where((m) => m.esProvisional).toList();
    mensajes
      ..clear()
      ..addAll(lista)
      ..addAll(provisionales);
    hayMas = aBool(rs[0]['hay_mas']);
    if (aBool(rs[1]['hay_mas'])) {
      if (!historial) nuevosFuera = 0;
      historial = true;
      _hayPosteriores = true;
      _ultimoReal = real;
    } else {
      _terminarTrozo();
    }
    _recalcularFichasVigentes();
    _avisar();
    return null;
  }

  /// En el trozo, al llegar abajo: lo que sigue, de 50 en 50, hasta empalmar con lo último (y entonces deja de ser trozo).
  Future<void> cargarPosteriores() async {
    if (!historial || !_hayPosteriores || cargandoPosteriores || volviendo || _esperando(_posterioresNoAntesDe)) return;
    final ultimo = _ultimoEnLista;
    if (ultimo <= 0) return;
    cargandoPosteriores = true;
    _avisar();
    final version = _version;
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '50', 'despues': '$ultimo'});
      _posterioresNoAntesDe = null;
      if (version == _version && historial && !_cerrada) {
        final traidos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).where((m) => m.id > ultimo).toList();
        _fusionar(traidos, aunEnElTrozo: true);
        // Sigue siendo trozo si el servidor dice que hay más, o si el sondeo ya contó algo más nuevo mientras iba.
        _hayPosteriores = traidos.isNotEmpty && (aBool(r['hay_mas']) || _ultimoReal > _ultimoEnLista);
        if (!_hayPosteriores) _terminarTrozo();
      }
    } on ApiError {
      // Sin red: al volver a bajar se intenta otra vez, pasada la espera.
      _posterioresNoAntesDe = DateTime.now().add(_esperaTrasFallo);
    }
    cargandoPosteriores = false;
    _avisar();
  }

  /// El trozo llegó hasta lo último: vuelve a ser el chat de siempre, con lo que llegó mientras tanto ya en la lista.
  void _terminarTrozo() {
    historial = false;
    _hayPosteriores = false;
    nuevosFuera = 0;
    _ultimoReal = 0;
    _guardar();
    unawaited(marcarLeido());
  }

  /// Sale del trozo y vuelve a lo último, lo de siempre al abrir el chat: «ir al final», o mandar algo. Sin red, lo
  /// guardado en el teléfono (lo último que se vio), y el sondeo trae lo demás.
  Future<void> volverALoReciente() async {
    if (!historial) return;
    final version = ++_version;
    historial = false;
    _hayPosteriores = false;
    nuevosFuera = 0;
    volviendo = true;
    _avisar();
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '50'});
      if (_cerrada || version != _version) return;
      final traidos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
      final tope = traidos.fold(0, (a, m) => m.id > a ? m.id : a);
      // Lo que se está mandando, y lo que el sondeo trajo mientras tanto (más nuevo que lo que vino aquí).
      final quedan = mensajes.where((m) => m.esProvisional || m.id > tope).toList();
      mensajes
        ..clear()
        ..addAll(traidos);
      _fusionar(quedan);
      hayMas = aBool(r['hay_mas']);
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      if (r.containsKey('ediciones')) ediciones = aInt(r['ediciones']);
      _ponerLeidos(aInt(r['max_leido_id']));
    } on ApiError {
      final guardados = await _leerGuardados();
      if (_cerrada || version != _version) return;
      if (guardados.isNotEmpty) {
        final quedan = mensajes.where((m) => m.esProvisional).toList();
        mensajes
          ..clear()
          ..addAll(guardados);
        _fusionar(quedan);
        hayMas = true;
      }
    } finally {
      if (version == _version) {
        volviendo = false;
        _ultimoReal = 0;
      }
    }
    _recalcularFichasVigentes();
    _guardar();
    unawaited(marcarLeido());
    _avisar();
  }

  /// Mandar algo desde un trozo del historial lleva antes a lo último: lo mandado se ve donde va, abajo de todo.
  void _antesDeMandar() {
    if (historial) unawaited(volverALoReciente());
  }

  /// Lo que trajo el sondeo para esta conversación.
  void alSondear(Map<String, dynamic> r) {
    if (r.containsKey('mi_vista_restringida')) {
      final nuevaRest = aBool(r['mi_vista_restringida']);
      if (nuevaRest != miVistaRestringida) {
        miVistaRestringida = nuevaRest;
        unawaited(_recargarPorCambioDeVista());
        _avisar();
        return;
      }
    }
    if (r.containsKey('ediciones')) ediciones = aInt(r['ediciones']);
    final editados = aListaDeMapas(r['editados']);
    if (editados.isNotEmpty) {
      aplicarEdiciones(editados);
      final idsFichasEditadas = <int>{
        for (final e in editados)
          if (e['accion'] is Map && aInt(e['id']) > 0) aInt(e['id']),
      };
      if (idsFichasEditadas.isNotEmpty && precalentarFichas && api.cacheOffline != null && !_cerrada) {
        unawaited(precalentarFichasRecientes(forzarIds: idsFichasEditadas));
      }
    }
    final nuevos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
    if (nuevos.isNotEmpty) {
      _fusionar(nuevos);
      _guardar();
      marcarLeido();
      if (precalentarFichas && api.cacheOffline != null && nuevos.any((m) => m.accion != null) && !_cerrada) {
        unawaited(precalentarFichasRecientes());
      }
      // Una mención que llegó con el chat abierto: el servidor dice si es para mí (el botón «@»).
      if (conversacion.esGrupo && nuevos.any((m) => !m.esMio && m.contenido.contains('@'))) {
        // (las de los comentarios no traen mensaje: las pide `siLaListaTraeMas`)
        _esperaMenciones?.cancel();
        _esperaMenciones = Timer(const Duration(milliseconds: 350), cargarMencionesPendientes);
      }
    }
    _ponerLeidos(aInt(r['max_leido_id']));
    _avisar();
  }

  /// Precarga silenciosamente las fichas recientes visibles en la conversación
  /// (`/ajax/pedido`, `/ajax/cotizacion`, `/ajax/visita`, `/ajax/ficha_info`)
  /// para que puedan abrirse completas incluso sin internet.
  /// Si se pasan [forzarIds], refresca su caché local aunque ya exista entrada previa.
  Future<void> precalentarFichasRecientes({int maxFichas = 8, Set<int> forzarIds = const {}}) async {
    if (_cerrada || api.cacheOffline == null) return;
    if (_precalentandoFichas) {
      _colaForzarFichas.addAll(forzarIds);
      return;
    }
    _precalentandoFichas = true;
    final forzar = <int>{...forzarIds, ..._colaForzarFichas};
    _colaForzarFichas.clear();
    try {
      final objetivos = <({String ruta, Map<String, String> query, bool forzado})>[];
      final vistos = <String>{};

      String? rutaDeFicha(Mensaje m) {
        final f = m.accion;
        if (m.esEliminado || m.esProvisional || m.id <= 0 || f == null) return null;
        switch (tipoDeFicha(f)) {
          case TipoFicha.pedido:
            return aBool(f.snapshot['inhabilitada']) ? null : '/ajax/pedido';
          case TipoFicha.cotizacion:
            return '/ajax/cotizacion';
          case TipoFicha.visita:
            return '/ajax/visita';
          case TipoFicha.tramite:
            return '/ajax/ficha_info';
          default:
            return null;
        }
      }

      if (forzar.isNotEmpty) {
        for (final m in mensajes.reversed) {
          if (!forzar.contains(m.id)) continue;
          final ruta = rutaDeFicha(m);
          if (ruta == null) continue;
          final clave = '$ruta:${m.id}';
          if (vistos.add(clave)) {
            objetivos.add((ruta: ruta, query: {'mensaje_id': '${m.id}'}, forzado: true));
          }
        }
      }

      var recientesContadas = 0;
      for (final m in mensajes.reversed) {
        if (recientesContadas >= maxFichas) break;
        final ruta = rutaDeFicha(m);
        if (ruta == null) continue;
        final clave = '$ruta:${m.id}';
        recientesContadas++;
        if (!vistos.add(clave)) continue;
        objetivos.add((ruta: ruta, query: {'mensaje_id': '${m.id}'}, forzado: false));
      }

      for (final obj in objetivos) {
        if (_cerrada) return;
        if (!obj.forzado && await api.tieneCache(obj.ruta, query: obj.query)) continue;
        try {
          await api.get(obj.ruta, query: obj.query);
        } on ApiError catch (e) {
          if (e.sinRed) return;
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    } finally {
      _precalentandoFichas = false;
      if (_colaForzarFichas.isNotEmpty && !_cerrada) {
        unawaited(precalentarFichasRecientes());
      }
    }
  }

  /// Reemplaza en la lista los mensajes que se editaron (`{id, contenido, editado, editado_en, editable,
  /// editable_hasta, accion?}`), refresca el índice local de fichas vigentes y guarda en caché offline.
  void aplicarEdiciones(List<Map<String, dynamic>> editados) {
    var cambio = false;
    for (final e in editados) {
      final i = mensajes.indexWhere((m) => m.id == aInt(e['id']));
      if (i >= 0) {
        mensajes[i] = mensajes[i].conEdicion(e);
        cambio = true;
      }
    }
    if (cambio) {
      _recalcularFichasVigentes();
      _guardar();
    }
  }

  /// Actualiza de inmediato en memoria y en `AlmacenLocal` el `contenido` y `accion.snapshot` de la ficha
  /// de `planificacion_diaria` correspondiente a [planId] (o [mensajeId]), sin esperar al siguiente ciclo de red.
  void actualizarFichaPlanificacionEnSitio({
    int mensajeId = 0,
    required int planId,
    required Map<String, dynamic> snapshot,
  }) {
    if (planId <= 0 && mensajeId <= 0) return;
    var cambio = false;
    for (var i = 0; i < mensajes.length; i++) {
      final m = mensajes[i];
      final acc = m.accion;
      final coincideId = mensajeId > 0 && m.id == mensajeId;
      final coincidePlan = planId > 0 &&
          acc != null &&
          acc.entidadTipo == 'planificacion_diaria' &&
          (acc.entidadId == planId || aInt(acc.snapshot['plan_id']) == planId);
      if (!coincideId && !coincidePlan) continue;
      final nuevoSnap = <String, dynamic>{
        ...(acc?.snapshot ?? const <String, dynamic>{}),
        ...snapshot,
      };
      final jsonSnap = jsonEncode(nuevoSnap);
      final entidadIdFinal = planId > 0 ? planId : (acc?.entidadId ?? 0);
      mensajes[i] = m.conEdicion({
        'id': m.id,
        'contenido': jsonSnap,
        'editado': m.editado,
        'accion': {
          'clave': (acc != null && acc.clave.isNotEmpty) ? acc.clave : 'planificacion_diaria',
          'entidad_tipo': 'planificacion_diaria',
          'entidad_id': entidadIdFinal,
          'snapshot': nuevoSnap,
        },
      });
      cambio = true;
    }
    if (cambio) {
      _recalcularFichasVigentes();
      _guardar();
      _avisar();
    }
  }

  /// Consulta de inmediato el poll incremental de esta conversación (`ed` -> `editados` / `cambiosDesde`)
  /// cuando no se dispone de `ChatsEstado` encima.
  Future<void> sondearEdiciones() async {
    if (_cerrada) return;
    try {
      final r = await api.get('/ajax/poll', query: {
        'vis': '1',
        'conv': '$id',
        'desde': '$ultimoIdServidor',
        'leido': '$maxLeidoId',
        'ed': '$ediciones',
      });
      if (!_cerrada && (aInt(r['conversacion_id']) == id || r['editados'] is List)) {
        alSondear(r);
      }
    } on ApiError {
      // Si no hay red o el endpoint no responde, queda aplicado el snapshot local optimista.
    }
  }

  /// Actualiza en la caché local de mensajes (`u{miId}_conv_{convId}`) el `contenido` y `accion.snapshot`
  /// de una ficha de `planificacion_diaria` aunque esa conversación no esté abierta en pantalla.
  static Future<void> actualizarCacheLocalPlanificacion({
    required AlmacenLocal? local,
    required int miId,
    required int convId,
    int mensajeId = 0,
    required int planId,
    required Map<String, dynamic> snapshot,
  }) async {
    if (local == null || miId <= 0 || convId <= 0 || (planId <= 0 && mensajeId <= 0)) return;
    final clave = 'u${miId}_conv_$convId';
    final crudo = await local.leer(clave);
    if (crudo == null || crudo.isEmpty) return;
    try {
      final dec = jsonDecode(crudo);
      if (dec is! List) return;
      var cambio = false;
      final lista = dec.whereType<Map<String, dynamic>>().map(Mensaje.fromJson).toList();
      for (var i = 0; i < lista.length; i++) {
        final m = lista[i];
        final acc = m.accion;
        final coincideId = mensajeId > 0 && m.id == mensajeId;
        final coincidePlan = planId > 0 &&
            acc != null &&
            acc.entidadTipo == 'planificacion_diaria' &&
            (acc.entidadId == planId || aInt(acc.snapshot['plan_id']) == planId);
        if (!coincideId && !coincidePlan) continue;
        final nuevoSnap = <String, dynamic>{
          ...(acc?.snapshot ?? const <String, dynamic>{}),
          ...snapshot,
        };
        final jsonSnap = jsonEncode(nuevoSnap);
        lista[i] = m.conEdicion({
          'id': m.id,
          'contenido': jsonSnap,
          'editado': m.editado,
          'accion': {
            'clave': (acc != null && acc.clave.isNotEmpty) ? acc.clave : 'planificacion_diaria',
            'entidad_tipo': 'planificacion_diaria',
            'entidad_id': planId > 0 ? planId : (acc?.entidadId ?? 0),
            'snapshot': nuevoSnap,
          },
        });
        cambio = true;
      }
      if (cambio) {
        await local.guardar(clave, jsonEncode(lista.map((m) => m.toJson()).toList()));
      }
    } catch (_) {}
  }

  // ── Editar (como WhatsApp) ────────────────────────────────────────────

  void editar(Mensaje m) {
    if (!m.sePuedeEditar()) return;
    respondiendo = null;
    editando = m;
    _avisar();
  }

  void cancelarEdicion() {
    editando = null;
    _avisar();
  }

  /// Guarda el texto nuevo del mensaje que se edita (`ajax/editar_mensaje`). Null si salió bien; si no, el motivo
  /// (vacío, ya no es tuyo, o «ya lo vieron hace más de 10 minutos»).
  Future<String?> guardarEdicion(String texto) async {
    final m = editando;
    if (m == null) return null;
    final contenido = texto.trim();
    if (contenido.isEmpty && m.tipo != 'imagen') return 'El mensaje no puede quedar vacío.';
    if (contenido == m.contenido.trim()) {
      cancelarEdicion();
      return null;
    }
    try {
      final r = await api.post('/ajax/editar_mensaje', {'mensaje_id': '${m.id}', 'contenido': contenido});
      final dato = aMapa(r['mensaje']);
      aplicarEdiciones([
        if (dato.isNotEmpty) {...dato, 'id': m.id} else {'id': m.id, 'contenido': contenido, 'editado': true},
      ]);
      editando = null;
      _guardar();
      _avisar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  // ── Responder ─────────────────────────────────────────────────────────

  void responderA(Mensaje m) {
    if (m.esProvisional || m.esSistema || m.esEliminado) return;
    editando = null;
    respondiendo = m;
    _avisar();
  }

  void cancelarRespuesta() {
    respondiendo = null;
    _avisar();
  }

  // ── Enviar ────────────────────────────────────────────────────────────

  /// Envía un texto (respondiendo a [respondiendo], si hay). Se pinta YA como
  /// provisional; el `cliente_uuid` hace que un reintento no lo duplique.
  /// Lo último que se mandó desde aquí: el timbre de ese mensaje es nuestro propio eco y no hace falta repasar nada.
  DateTime _ultimoEnvio = DateTime(2000);
  bool get recienEnviado => DateTime.now().difference(_ultimoEnvio) < const Duration(seconds: 4);

  Future<void> enviar(String texto) async {
    final contenido = texto.trim();
    if (contenido.isEmpty) return;
    _antesDeMandar();
    _ultimoEnvio = DateTime.now();
    final cita = respondiendo;
    respondiendo = null;
    final provisional = Mensaje.provisional(
      idLocal: --_idLocal,
      usuarioId: miId,
      autorNombre: miNombre,
      contenido: contenido,
      clienteUuid: nuevoUuid(),
      respondeA: cita?.id,
      respondeInfo: cita == null ? null : RespuestaInfo(id: cita.id, autor: cita.autorNombre, tipo: cita.tipo, contenido: cita.resumen),
    );
    mensajes.add(provisional);
    _avisar();
    await _mandar(provisional);
  }

  /// Comparte la ficha de un compañero (`tipo: contacto`, su JSON en `contenido`), como «Adjuntar → Contacto» de la
  /// web. Sale por la misma puerta que un texto: con su `cliente_uuid`, y a la cola si no hay red.
  Future<void> enviarContacto({required int id, required String nombre, String cargo = '', String correo = '', String telefono = ''}) async {
    _antesDeMandar();
    final contenido = jsonEncode({
      'contacto_id': id,
      'nombre': nombre.trim().isEmpty ? 'Colaborador' : nombre.trim(),
      'cargo': cargo.trim().isEmpty ? 'Usuario' : cargo.trim(),
      'correo': correo,
      'telefono': telefono,
    });
    final provisional = Mensaje.provisional(
      idLocal: --_idLocal,
      usuarioId: miId,
      autorNombre: miNombre,
      contenido: contenido,
      clienteUuid: nuevoUuid(),
      tipo: 'contacto',
    );
    mensajes.add(provisional);
    _avisar();
    await _mandar(provisional);
  }

  /// El tope de `ajax_upload.php`.
  static const maxBytes = 30 * 1024 * 1024;

  /// Manda un archivo (foto, video, documento, audio o nota de voz). Ver [enviarArchivos].
  Future<String?> enviarArchivo(EnvioArchivo a) async {
    _ultimoEnvio = DateTime.now();
    final errores = await enviarArchivos([a]);
    return errores.isEmpty ? null : errores.first;
  }

  /// Manda varios archivos, como la vista previa de la web: se pintan TODOS ya, con lo que hay en el teléfono, y se
  /// suben de uno en uno y en orden, cada uno con su barra; el que falla queda en rojo con «Reintentar» y su archivo
  /// guardado. Solo el primero lleva la respuesta. Devuelve por qué no se pudo ni empezar alguno (pesa de más, ya no
  /// está en el teléfono).
  Future<List<String>> enviarArchivos(List<EnvioArchivo> lista) async {
    _antesDeMandar();
    final errores = <String>[];
    final aSubir = <Mensaje>[];
    for (final a in lista) {
      final int bytes;
      try {
        bytes = await File(a.ruta).length();
      } on FileSystemException {
        errores.add('No se pudo leer «${a.nombre}».');
        continue;
      }
      if (bytes > maxBytes) {
        errores.add('«${a.nombre}» pesa ${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB: el máximo es 30 MB.');
        continue;
      }
      final cita = aSubir.isEmpty ? respondiendo : null;
      if (cita != null) respondiendo = null;
      final provisional = Mensaje.provisional(
        idLocal: --_idLocal,
        usuarioId: miId,
        autorNombre: miNombre,
        contenido: a.pie.trim(),
        clienteUuid: nuevoUuid(),
        tipo: a.tipo,
        respondeA: cita?.id,
        respondeInfo: cita == null ? null : RespuestaInfo(id: cita.id, autor: cita.autorNombre, tipo: cita.tipo, contenido: cita.resumen),
        adjunto: Adjunto(
          id: 0,
          nombre: a.nombre,
          mime: a.mime,
          tamanio: bytes,
          ext: a.extension,
          ancho: a.ancho,
          alto: a.alto,
          duracionMs: a.duracionMs,
          onda: a.onda,
          rutaLocal: a.ruta,
        ),
        envio: a,
      );
      if (a.notaDeVoz) provisional.sinEscuchar = true;
      provisional.progreso = 0;
      mensajes.add(provisional);
      aSubir.add(provisional);
    }
    _avisar();
    for (final m in aSubir) {
      if (_cerrada || !mensajes.contains(m)) continue;
      await _subir(m);
    }
    return errores;
  }

  Future<void> reintentar(Mensaje m) async {
    if (m.estado != EstadoEnvio.fallido && m.estado != EstadoEnvio.enCola) return;
    // Como al mandar: desde un trozo del historial se vuelve a lo último, o el confirmado no tendría dónde pegarse.
    _antesDeMandar();
    if (m.envio != null) {
      await _subir(m);
      return;
    }
    m.estado = EstadoEnvio.enviando;
    m.error = null;
    _avisar();
    // Una ubicación en tiempo real nunca va a la cola: el mismo envío (la misma clave) y, al llegar, empieza a moverse. El
    // servicio se enciende ya, con la app a la vista ([_mandarEnVivo]).
    final minutos = _minutosEnVivo(m);
    if (minutos != null) {
      final token = api.token;
      final clave = m.clienteUuid;
      final r = token == null || clave == null
          ? (llego: false, sinRed: false, error: 'No se pudo compartir la ubicación en tiempo real: vuelve a abrir el chat.')
          : await _intentarEnVivo(m, minutos, token, clave, api.salidas);
      if (!r.llego) {
        m
          ..estado = EstadoEnvio.fallido
          ..error = r.error;
        _avisar();
      }
      return;
    }
    await _mandar(m);
  }

  /// Descarta un archivo que no se pudo subir (la «✕» de la burbuja roja), o uno que esperaba en la cola.
  void descartar(Mensaje m) {
    if (!m.esProvisional) return;
    mensajes.remove(m);
    final uuid = m.clienteUuid;
    if (uuid != null) unawaited(cola?.quitar(uuid));
    _avisar();
  }

  /// El archivo que está subiendo ahora ([_subir]): al cerrar el chat sigue solo y no pasa a la cola ([pasarALaCola]).
  Mensaje? _subiendo;

  /// Al cerrar el chat con archivos todavía por subir (18 nov 2026: con 200 fotos de una vez, salir del chat dejaba las
  /// que faltaban sin mandar y sin ningún aviso), las que no empezaron pasan a la cola del teléfono, que las sube sola
  /// con el chat cerrado ([ChatsEstado.vaciarCola]) y, al volver al chat, las enseña con su 🕒. La que está subiendo
  /// sigue sola. Devuelve cuántas pasaron.
  Future<int> pasarALaCola() async {
    final c = cola;
    if (c == null) return 0;
    final quedan = [
      for (final m in mensajes)
        if (m.esProvisional &&
            m.envio != null &&
            m.clienteUuid != null &&
            m.estado == EstadoEnvio.enviando &&
            !identical(m, _subiendo) &&
            !c.contiene(m.clienteUuid!))
          m,
    ];
    if (quedan.isEmpty) return 0;
    final nuevos = <Pendiente>[];
    for (final m in quedan) {
      final a = m.envio!;
      final uuid = m.clienteUuid!;
      try {
        final enCola = a.enRuta(await ColaEnvio.copiarArchivo(a.ruta, uuid, a.extension));
        m
          ..envio = enCola
          ..estado = EstadoEnvio.enCola;
        nuevos.add(Pendiente(conv: id, contenido: a.pie.trim(), clienteUuid: uuid, respondeA: m.respondeA, fecha: m.fecha, tipo: a.tipo, archivo: enCola));
      } catch (_) {
        // Ya no está en el teléfono: no hay nada que subir.
      }
    }
    await c.agregarVarios(nuevos);
    return nuevos.length;
  }

  /// Sube por `ajax/upload` con los mismos campos del `FormData` de la web (`camposDeSubida`) y su `cliente_uuid`.
  /// Sin señal (29 oct 2026), el archivo va a la cola del teléfono —su copia, en la carpeta de la cola— y sale solo al
  /// volver, como un texto; con la clave, el servidor no lo duplica si el primer intento sí llegó.
  Future<void> _subir(Mensaje m) async {
    final a = m.envio;
    if (a == null) return;
    _subiendo = m;
    try {
      await _subirYa(m, a);
    } finally {
      if (identical(_subiendo, m)) _subiendo = null;
    }
  }

  Future<void> _subirYa(Mensaje m, EnvioArchivo a) async {
    final uuid = m.clienteUuid ?? nuevoUuid();
    m
      ..estado = EstadoEnvio.enviando
      ..error = null
      ..progreso = 0;
    _avisar();
    var avisado = 0.0;
    try {
      final r = await api.subir(
        '/ajax/upload',
        campos: camposDeSubida(conv: id, envio: a, clienteUuid: uuid, respondeA: m.respondeA),
        archivo: File(a.ruta),
        nombre: a.nombre,
        alProgreso: (p) {
          m.progreso = p;
          // Cada 2 % basta: avisar en cada trozo repintaría el chat cientos de veces por foto.
          if (p - avisado >= 0.02 || p >= 1) {
            avisado = p;
            _avisar();
          }
        },
      );
      var real = Mensaje.fromJson(aMapa(r['mensaje']));
      // `ajax/upload` no devuelve la cita: se queda la que se veía. Y el archivo sigue en el teléfono: se enseña ese.
      real = real.copiaCon(respondeInfo: m.respondeInfo, respondeA: m.respondeA, adjunto: real.adjunto?.conRutaLocal(a.ruta));
      mensajes.remove(m);
      if (real.id > 0 && !mensajes.any((x) => x.id == real.id)) {
        _fusionar([real]);
      }
      // Si esperaba en la cola («Reintentar» a mano), ya no.
      await cola?.quitar(uuid);
      _guardar();
    } on ApiError catch (e) {
      final c = cola;
      if (e.sinRed && c != null && await _aLaCola(c, m, a, uuid)) {
        m
          ..estado = EstadoEnvio.enCola
          ..progreso = null
          ..error = null;
      } else {
        m
          ..estado = EstadoEnvio.fallido
          ..progreso = null
          ..error = e.sinRed ? '${e.avisoCorto}: no se envió' : e.mensaje;
      }
    }
    _avisar();
  }

  /// Pone el archivo en la cola del teléfono: su copia (la de la cámara o la grabadora vive en la caché, que Android
  /// vacía) y lo que lleva su subida. False si no se pudo copiar (ya no está): entonces queda en rojo, como antes.
  Future<bool> _aLaCola(ColaEnvio c, Mensaje m, EnvioArchivo a, String uuid) async {
    try {
      final copia = c.contiene(uuid) ? a.ruta : await ColaEnvio.copiarArchivo(a.ruta, uuid, a.extension);
      final enCola = a.enRuta(copia);
      // «Reintentar» a mano sube la copia: la original puede desaparecer de la caché.
      m.envio = enCola;
      await c.agregar(Pendiente(conv: id, contenido: a.pie.trim(), clienteUuid: uuid, respondeA: m.respondeA, fecha: m.fecha, tipo: a.tipo, archivo: enCola));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _mandar(Mensaje provisional) async {
    try {
      final r = await api.post('/ajax/enviar', {
        'conversacion_id': '$id',
        'tipo': provisional.tipo,
        'contenido': provisional.contenido,
        'cliente_uuid': provisional.clienteUuid ?? nuevoUuid(),
        if (provisional.respondeA != null) 'responde_a': '${provisional.respondeA}',
      });
      final real = Mensaje.fromJson(aMapa(r['mensaje']));
      mensajes.remove(provisional);
      if (real.id > 0 && !mensajes.any((x) => x.id == real.id)) {
        _fusionar([real]);
      }
      final uuid = provisional.clienteUuid;
      if (uuid != null) await cola?.quitar(uuid);
      _guardar();
    } on ApiError catch (e) {
      final c = cola;
      if (e.sinRed && c != null && provisional.clienteUuid != null) {
        // Sin red: a la cola del teléfono; sale solo al volver la señal.
        provisional.estado = EstadoEnvio.enCola;
        await c.agregar(Pendiente(
          conv: id,
          contenido: provisional.contenido,
          clienteUuid: provisional.clienteUuid!,
          respondeA: provisional.respondeA,
          fecha: provisional.fecha,
          tipo: provisional.tipo,
        ));
      } else {
        provisional
          ..estado = EstadoEnvio.fallido
          ..error = e.sinRed ? e.avisoCorto : e.mensaje;
      }
    }
    _avisar();
  }

  // ── Lo que se hace con un mensaje ─────────────────────────────────────

  /// Una reacción por persona: el mismo emoji la quita, otro la cambia. Se ve
  /// al instante y, si el servidor la rechaza, vuelve a como estaba.
  Future<String?> reaccionar(Mensaje m, String emoji) async {
    if (m.esProvisional) return null;
    final antes = m.reacciones;
    final mia = antes.where((r) => r.esMio).toList();
    final quita = mia.isNotEmpty && mia.first.emoji == emoji;
    m.reacciones = [
      ...antes.where((r) => !r.esMio),
      if (!quita) Reaccion(emoji: emoji, usuarioId: miId, usuarioNombre: miNombre, esMio: true),
    ];
    _avisar();
    try {
      await api.post('/ajax/reaccionar', {'mensaje_id': '${m.id}', 'emoji': emoji});
      return null;
    } on ApiError catch (e) {
      m.reacciones = antes;
      _avisar();
      return e.mensaje;
    }
  }

  Future<String?> fijar(Mensaje m) async {
    final fijar = !m.fijado;
    try {
      final r = await api.post('/ajax/fijar_mensaje', {'mensaje_id': '${m.id}', 'accion': fijar ? 'fijar' : 'desfijar'});
      m.fijado = r['fijado'] is bool ? r['fijado'] as bool : fijar;
      if (m.fijado) {
        fijados = [...fijados.where((f) => f.id != m.id), MensajeFijado(id: m.id, texto: m.resumen, autor: m.autorNombre)];
      } else {
        fijados = fijados.where((f) => f.id != m.id).toList();
      }
      _avisar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Actualiza en memoria el estado de Auditoría previa de un mensaje tras enviarlo desde el menú.
  void marcarAuditoriaPrevia(int mensajeId, AuditoriaPreviaMensaje estadoAuditoria) {
    final i = mensajes.indexWhere((x) => x.id == mensajeId);
    if (i < 0) return;
    mensajes[i].auditoriaPrevia = estadoAuditoria;
    _avisar();
  }

  /// Borrar para todos (solo quien administra el chat: `permisos.administrar`).
  Future<String?> eliminar(Mensaje m) async {
    try {
      await api.post('/ajax/eliminar_mensaje', {'mensaje_id': '${m.id}'});
      final i = mensajes.indexWhere((x) => x.id == m.id);
      if (i >= 0) {
        mensajes[i] = m.comoEliminado();
        _recalcularFichasVigentes();
      }
      fijados = fijados.where((f) => f.id != m.id).toList();
      _avisar();
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// Reenvía a varios chats a la vez; el servidor copia también el adjunto y
  /// la ficha. Null si salió bien; si no, el motivo.
  Future<String?> reenviar(Mensaje m, List<int> destinos) async {
    if (destinos.isEmpty) return 'Elige al menos un chat.';
    try {
      await api.post('/ajax/reenviar_mensaje', {'mensaje_id': '${m.id}', 'destinatarios': jsonEncode(destinos)});
      return null;
    } on ApiError catch (e) {
      return e.mensaje;
    }
  }

  /// «Info. del mensaje»: quién lo vio y quién no (`ajax/info_mensaje`). Lanza [ApiError] si no se pudo saber (un
  /// 403 si quien pregunta no estaba en el chat cuando se envió).
  Future<InfoMensaje> info(Mensaje m) async {
    final r = await api.get('/ajax/info_mensaje', query: {'mensaje_id': '${m.id}'});
    return InfoMensaje.fromJson(r);
  }

  // ── Menciones, notas de voz y efectos ─────────────────────────────────

  /// Los miembros (la lista del «@», solo en grupos) y las menciones sin ver (el botón «@»), como la web
  /// (`mencionesAlAbrir`): las de los comentarios de las fichas pueden estar en cualquier chat, también en «Tú».
  Future<void> cargarMenciones() async {
    Future<void> miembrosDelGrupo() async {
      try {
        final r = await api.get('/ajax/menciones', query: {'accion': 'miembros', 'conv': '$id'});
        miembros = aListaDeMapas(r['miembros']).map(Miembro.fromJson).where((m) => m.nombre.isNotEmpty).toList();
        _avisar();
      } on ApiError {
        // Sin la lista, el «@» no sugiere a nadie; la mención escrita a mano vale igual (la lee el servidor).
      }
    }

    // Las dos a la vez: no hace falta esperar la una para pedir la otra.
    await Future.wait([if (conversacion.esGrupo) miembrosDelGrupo(), cargarMencionesPendientes()]);
  }

  /// Fuera de un grupo solo hay menciones en comentarios: se piden si la lista dice que hay ([forzar]).
  Future<void> cargarMencionesPendientes({bool forzar = false}) async {
    if (!conversacion.esGrupo && conversacion.menciones <= 0 && conversacion.comentarios <= 0 && !forzar) return;
    try {
      final r = await api.get('/ajax/menciones', query: {'accion': 'pendientes', 'conv': '$id'});
      final p = r['pendientes'];
      mencionesPendientes = conversacion.esGrupo && p is List ? p.map(aInt).where((x) => x > 0).toList() : <int>[];
      mencionesComentarios = [
        for (final c in aListaDeMapas(r['comentarios']))
          if (aTexto(c['tipo']).isNotEmpty && aInt(c['entidad']) > 0)
            (mensajeId: aInt(c['mensaje_id']), tipo: aTexto(c['tipo']), entidad: aInt(c['entidad']), n: aInt(c['n']) > 0 ? aInt(c['n']) : 1),
      ];
      comentariosNuevos = [
        for (final c in aListaDeMapas(r['nuevos']))
          if (aTexto(c['tipo']).isNotEmpty && aInt(c['entidad']) > 0)
            (mensajeId: aInt(c['mensaje_id']), tipo: aTexto(c['tipo']), entidad: aInt(c['entidad']), n: aInt(c['n']) > 0 ? aInt(c['n']) : 1),
      ];
      _avisarMenciones();
    } on ApiError {
      // El botón sale la próxima vez que se abra el chat.
    }
  }

  /// El sondeo trae para este chat más menciones de las que tiene el botón (una en un comentario, que no trae
  /// mensaje): se vuelven a pedir (la web, `mencSiLaListaTraeMas`).
  void siLaListaTraeMas(int menciones, [int comentarios = 0]) {
    if (menciones > totalMenciones || comentarios > totalComentariosNuevos) cargarMencionesPendientes(forzar: true);
  }

  /// Se abrieron los comentarios de esa ficha: el servidor ya las marcó vistas al abrirlos; aquí se quitan del botón.
  void comentariosVistos(String tipo, int entidad) {
    final antes = mencionesComentarios.length + comentariosNuevos.length;
    mencionesComentarios = mencionesComentarios.where((x) => !(x.tipo == tipo && x.entidad == entidad)).toList();
    // Y sus comentarios nuevos (el 💬): abrirlos es leerlos (10 nov 2026).
    comentariosNuevos = comentariosNuevos.where((x) => !(x.tipo == tipo && x.entidad == entidad)).toList();
    if (mencionesComentarios.length + comentariosNuevos.length != antes) _avisarMenciones();
  }

  /// La siguiente ficha con comentarios sin revisar a la que lleva el 💬; tras la última, vuelve a la primera (la web,
  /// `comentIrAlSiguiente`). NO la quita del botón (18 nov 2026, el usuario: «la notificación de los comentarios que se vea
  /// hasta que se revisen todos los comentarios»): eso pasa al abrir sus comentarios ([comentariosVistos]).
  ({int mensajeId, String tipo, int entidad, int n})? siguienteComentarioNuevo() {
    final lista = comentariosNuevos;
    if (lista.isEmpty) return null;
    final i = lista.indexWhere((x) => '${x.tipo}:${x.entidad}' == _comentUlt);
    final x = lista[(i + 1) % lista.length];
    _comentUlt = '${x.tipo}:${x.entidad}';
    return x;
  }

  /// La «@» llevó a esa ficha (10 nov 2026): sus menciones quedan vistas aquí y, en el servidor (`ajax/menciones` →
  /// `ficha_vista`), en todos sus chats, SIN abrir sus comentarios. Sus comentarios nuevos (el 💬) NO: siguen hasta abrir
  /// sus comentarios (18 nov 2026; el servidor tampoco los marca).
  Future<void> fichaVista(String tipo, int entidad) async {
    final antes = mencionesComentarios.length;
    mencionesComentarios = mencionesComentarios.where((x) => !(x.tipo == tipo && x.entidad == entidad)).toList();
    if (mencionesComentarios.length != antes) _avisarMenciones();
    try {
      await api.post('/ajax/menciones', {'accion': 'ficha_vista', 'conv': '$id', 'tipo': tipo, 'entidad': '$entidad'});
    } on ApiError {
      // Un servidor de antes no la conoce: la mención vuelve a salir la próxima vez que se pidan, hasta abrir sus
      // comentarios.
    }
  }

  void _avisarMenciones() {
    alCambiarMenciones?.call(totalMenciones);
    alCambiarComentarios?.call(totalComentariosNuevos);
    _avisar();
  }

  /// Las menciones que ya se vieron en la pantalla, o a las que llevó el botón: dejan de contar.
  Future<void> marcarMencionesVistas(Iterable<int> ids) async {
    final vistas = ids.where(mencionesPendientes.contains).toSet().toList();
    if (vistas.isEmpty) return;
    mencionesPendientes = mencionesPendientes.where((x) => !vistas.contains(x)).toList();
    _avisarMenciones();
    try {
      await api.post('/ajax/menciones', {
        'accion': 'visto',
        'conv': '$id',
        for (var i = 0; i < vistas.length; i++) 'mensajes[$i]': '${vistas[i]}',
      });
    } on ApiError {
      // Se vuelve a marcar la próxima vez que se vea.
    }
  }

  /// La nota de voz de otro, la primera vez que suena: se apaga su punto y se anota (`ajax/audio_escuchado`).
  Future<void> marcarEscuchada(Mensaje m) async {
    if (m.esMio || !m.sinEscuchar || m.esProvisional) return;
    m.sinEscuchar = false;
    _guardar();
    _avisar();
    try {
      await api.post('/ajax/audio_escuchado', {'mensaje_id': '${m.id}'});
    } on ApiError {
      // El punto ya se apagó aquí; en otro teléfono seguirá hasta que se escuche allí.
    }
  }

  /// Los toques que hizo el otro en un emoji grande (el timbre `efecto`): la pantalla repite el efecto si lo ve.
  Stream<({int mensajeId, int toques})> get efectos => _efectos.stream;

  void alRecibirEfecto(int mensajeId, int toques) {
    if (!_efectos.isClosed && mensajeId > 0) _efectos.add((mensajeId: mensajeId, toques: toques.clamp(1, 3)));
  }

  /// Se movió una ubicación en tiempo real de este chat (el timbre `ubicacion`, 14 nov 2026): llega su contenido nuevo y
  /// se pinta sin sondear. Antes cada punto sumaba una edición y todos los conectados del grupo recargaban la lista. No se
  /// guarda en el teléfono en cada punto: al abrir, el servidor ya la trae al día.
  void alMoverseUbicacion(int mensajeId, String contenido) {
    if (mensajeId <= 0 || contenido.isEmpty) return;
    final i = mensajes.indexWhere((m) => m.id == mensajeId && m.tipo == 'ubicacion');
    if (i < 0 || mensajes[i].contenido == contenido) return;
    mensajes[i] = mensajes[i].conEdicion({'contenido': contenido, 'editado': false});
    _avisar();
  }

  /// Tocaron un emoji grande en un chat privado: el otro ve el mismo efecto a la vez, si tiene el chat abierto (el
  /// servidor solo suena el timbre). Devuelve si lo está viendo y su nombre, para el aviso «Si Fulano tuviera el chat
  /// abierto…»; null en un grupo, en «Tú» o sin red.
  Future<({bool viendo, String nombre})?> mandarEfecto(Mensaje m, int toques) async {
    if (conversacion.esGrupo || conversacion.esPropia || m.esProvisional) return null;
    try {
      final r = await api.post('/ajax/efecto', {'conversacion_id': '$id', 'mensaje_id': '${m.id}', 'toques': '${toques.clamp(1, 5)}'});
      return (viendo: r['viendo'] != false, nombre: aTexto(r['nombre']));
    } on ApiError {
      return null;
    }
  }

  // ── Escribiendo y leídos ──────────────────────────────────────────────

  DateTime _ultimoEscribiendo = DateTime(2000);

  /// «Estoy escribiendo», como mucho cada 3 s (como la web). En «Tú» no: no
  /// hay nadie más que lo vea.
  Future<void> avisarEscribiendo() async {
    if (conversacion.esPropia) return;
    final ahora = DateTime.now();
    if (ahora.difference(_ultimoEscribiendo) < const Duration(seconds: 3)) return;
    _ultimoEscribiendo = ahora;
    try {
      await api.post('/ajax/escribiendo', {'conversacion_id': '$id'});
    } on ApiError {
      // Es un adorno: si no sale, no pasa nada.
    }
  }

  /// Le dice al servidor hasta dónde leí (apaga los no leídos de la lista).
  Future<void> marcarLeido() async {
    // En un trozo del historial lo nuevo no se está viendo: queda sin leer hasta volver a lo último.
    if (historial || volviendo) return;
    final ultimo = ultimoIdServidor;
    if (ultimo <= _leidoAvisado) return;
    _leidoAvisado = ultimo;
    try {
      await api.post('/ajax/leidos', {'conversacion_id': '$id', 'mensaje_id': '$ultimo'});
    } on ApiError {
      _leidoAvisado = 0;
    }
  }

  /// Mete [nuevos] en la lista, en su sitio. En un trozo del historial, lo que va después del trozo no se pega (dejaría un
  /// hueco en medio): solo cuenta para «ir al final», salvo lo que trae [cargarPosteriores] ([aunEnElTrozo]).
  void _fusionar(List<Mensaje> nuevos, {bool aunEnElTrozo = false}) {
    if (historial && !aunEnElTrozo) {
      final tope = _ultimoEnLista;
      final fuera = nuevos.where((m) => !m.esProvisional && m.id > tope).toList()..sort((a, b) => a.id.compareTo(b.id));
      for (final m in fuera) {
        if (m.id <= _ultimoReal) continue;
        _ultimoReal = m.id;
        if (!m.esMio) nuevosFuera++;
      }
      if (fuera.isNotEmpty) _hayPosteriores = true;
      nuevos = nuevos.where((m) => m.esProvisional || m.id <= tope).toList();
    }
    for (final m in nuevos) {
      final i = mensajes.indexWhere((x) => x.id == m.id);
      if (i >= 0) {
        // Lo que se mandó desde este teléfono se sigue enseñando con su archivo local, aunque el sondeo lo traiga sin él.
        final antes = mensajes[i].adjunto;
        final nuevo = m.adjunto;
        final local = antes?.rutaLocal;
        mensajes[i] = (local != null && nuevo != null && nuevo.rutaLocal == null && nuevo.id == antes!.id)
            ? m.copiaCon(adjunto: nuevo.conRutaLocal(local))
            : m;
      } else {
        mensajes.add(m);
      }
    }
    // Los confirmados por id; los provisionales, al final y en su orden.
    final confirmados = mensajes.where((m) => !m.esProvisional).toList()..sort((a, b) => a.id.compareTo(b.id));
    final provisionales = mensajes.where((m) => m.esProvisional).toList();
    mensajes
      ..clear()
      ..addAll(confirmados)
      ..addAll(provisionales);
    _recalcularFichasVigentes();
  }

  void _ponerLeidos(int max) {
    if (max <= 0) return;
    maxLeidoId = max;
    for (final m in mensajes) {
      if (m.esMio && !m.esProvisional && m.id <= max) {
        m.leido = true;
      }
    }
  }

  void _avisar() {
    if (!_cerrada) notifyListeners();
  }

  @override
  void dispose() {
    _cerrada = true;
    _esperaMenciones?.cancel();
    _efectos.close();
    super.dispose();
  }

  // ── La ubicación (14 nov 2026, 📎 → «Ubicación», como Telegram) ─────

  /// Quien le dice al servicio de Android qué ubicación en tiempo real mover (las pruebas ponen el suyo).
  CompartirUbicacion compartir = CompartirUbicacion.instancia;

  /// Cuánto se espera antes de cada reintento de una ubicación en tiempo real que no llegó ([_mandarEnVivo]). Las pruebas
  /// ponen ceros.
  @visibleForTesting
  static List<Duration> esperasEnVivo = const [Duration(seconds: 5), Duration(seconds: 15), Duration(seconds: 30), Duration(minutes: 1)];

  /// Manda una ubicación. Con un servidor que la conoce ([nativa]: `servidor.capacidades` trae `ubicacion`), un mensaje
  /// `tipo: ubicacion` con su JSON; si no, el texto de respaldo (`📍 dirección` y el enlace de Google Maps), que se ve bien
  /// en la web y en las apps de hoy: a un servidor de antes nunca se le manda `tipo: ubicacion`, que guardaría como texto
  /// y se vería el JSON. Sale como un texto: provisional «🕒» con su `cliente_uuid`, y a la cola sin red.
  ///
  /// En tiempo real ([minutos]: 15, 60 o 480), solo con [nativa], y nunca a la cola (sin red no habría qué ir moviendo): al
  /// llegar el mensaje del servidor, el servicio de Android empieza a mandar por dónde va ([CompartirUbicacion]). Sin red, se
  /// reintenta por detrás ([_mandarEnVivo]). Null si salió (o quedó en la cola); si no, por qué.
  Future<String?> enviarUbicacion({
    required double lat,
    required double lng,
    double? precision,
    String direccion = '',
    int? minutos,
    required bool nativa,
  }) async {
    if (minutos != null && !nativa) return 'La ubicación en tiempo real llega con la próxima actualización del sistema.';
    _antesDeMandar();
    _ultimoEnvio = DateTime.now();
    final cita = respondiendo;
    respondiendo = null;
    final datos = DatosUbicacion(lat: lat, lng: lng, precision: precision, direccion: direccion.trim(), vivo: minutos != null, minutos: minutos);
    final provisional = Mensaje.provisional(
      idLocal: --_idLocal,
      usuarioId: miId,
      autorNombre: miNombre,
      contenido: nativa ? datos.aJson() : textoDeRespaldo(lat, lng, direccion),
      clienteUuid: nuevoUuid(),
      tipo: nativa ? 'ubicacion' : 'texto',
      respondeA: cita?.id,
      respondeInfo: cita == null ? null : RespuestaInfo(id: cita.id, autor: cita.autorNombre, tipo: cita.tipo, contenido: cita.resumen),
    );
    mensajes.add(provisional);
    _avisar();
    if (minutos == null) {
      await _mandar(provisional);
      return null;
    }
    return _mandarEnVivo(provisional, minutos);
  }

  /// Una ubicación en tiempo real: si llega, empieza a moverse; si el servidor la rechaza, se quita y se dice por qué.
  ///
  /// Sin red, o si se agotó la espera, el servidor pudo guardarla igual: quedaba en el chat «en vivo» y quieta, sin nadie que
  /// la moviera, y mandarla otra vez dejaba dos (14 nov 2026). Por eso se reintenta por detrás el MISMO envío, con la MISMA
  /// clave (`cliente_uuid`), unas veces ([esperasEnVivo]): si ya estaba, el servidor devuelve ese mismo mensaje (`repetido`)
  /// y se empieza a compartir ese. Mientras tanto la burbuja sigue con su 🕒; si no llega, queda «toca para reintentar»
  /// ([reintentar], otra vez con la misma clave).
  ///
  /// Tras la revisión del 14 nov 2026: el servicio de Android se enciende YA, con la app a la vista
  /// ([CompartirUbicacion.esperar]): si un reintento llega con la app atrás, Android no dejaría encenderlo de fondo, y la
  /// ubicación quedaba «en vivo» y quieta hasta volver a la app. Y todos los intentos salen con el token de la sesión que la
  /// mandó: si mientras tanto se cerró la sesión (aunque luego haya entrado otra persona: `Api.salidas`), no se reintenta; si
  /// se cambió de cuenta, sigue siendo de quien la mandó.
  Future<String?> _mandarEnVivo(Mensaje provisional, int minutos) async {
    final token = api.token;
    final salidas = api.salidas;
    final clave = provisional.clienteUuid!;
    if (token == null || token.isEmpty) {
      mensajes.remove(provisional);
      _avisar();
      return 'No se pudo compartir la ubicación en tiempo real: vuelve a abrir el chat.';
    }
    await compartir.esperar(clave, conv: id, chat: conversacion.titulo);
    final r = await _enviarEnVivo(provisional, minutos, token, salidas);
    if (r.llego || !r.sinRed) await compartir.soltarEspera(clave);
    if (r.llego) return r.error;
    if (!r.sinRed) {
      mensajes.remove(provisional);
      _avisar();
      return r.error;
    }
    unawaited(_reintentarEnVivo(provisional, minutos, token, clave, salidas));
    return '${r.error}: se sigue intentando mandar la ubicación en tiempo real.';
  }

  Future<void> _reintentarEnVivo(Mensaje provisional, int minutos, String token, String clave, int salidas) async {
    var aviso = 'Sin conexión';
    try {
      for (final espera in esperasEnVivo) {
        await Future<void>.delayed(espera);
        // Se cerró la sesión mientras tanto: ya no se reintenta (nadie la movería, y su token ya no vale).
        if (_salioDeLaSesion(salidas)) break;
        final r = await _enviarEnVivo(provisional, minutos, token, salidas);
        if (r.llego) return;
        if (!r.sinRed) {
          provisional
            ..estado = EstadoEnvio.fallido
            ..error = r.error;
          _avisar();
          return;
        }
        aviso = r.error ?? aviso;
      }
      provisional
        ..estado = EstadoEnvio.fallido
        ..error = aviso;
      _avisar();
    } finally {
      await compartir.soltarEspera(clave);
    }
  }

  /// «Reintentar» a mano: el servicio encendido ya, con la app a la vista, y el mismo envío con la misma clave.
  Future<({bool llego, bool sinRed, String? error})> _intentarEnVivo(Mensaje m, int minutos, String token, String clave, int salidas) async {
    await compartir.esperar(clave, conv: id, chat: conversacion.titulo);
    try {
      return await _enviarEnVivo(m, minutos, token, salidas);
    } finally {
      await compartir.soltarEspera(clave);
    }
  }

  /// Un intento de mandar una ubicación en tiempo real, con su `cliente_uuid` de siempre y el [token] de la sesión con que salió
  /// la primera vez (`postCon`: su 401 no saca de la sesión de ahora si ya es otra). Si llega ([llego]), el provisional se
  /// cambia por el mensaje del servidor y se le pasa al servicio ([CompartirUbicacion.empezar]); [sinRed] dice si vale la pena
  /// reintentar.
  Future<({bool llego, bool sinRed, String? error})> _enviarEnVivo(Mensaje provisional, int minutos, String token, int salidas) async {
    final Map<String, dynamic> r;
    try {
      r = await api.postCon(token, '/ajax/enviar', {
        'conversacion_id': '$id',
        'tipo': provisional.tipo,
        'contenido': provisional.contenido,
        'cliente_uuid': provisional.clienteUuid!,
        if (provisional.respondeA != null) 'responde_a': '${provisional.respondeA}',
      });
    } on ApiError catch (e) {
      return (llego: false, sinRed: e.sinRed, error: e.sinRed ? e.avisoCorto : e.mensaje);
    }
    final real = Mensaje.fromJson(aMapa(r['mensaje']));
    if (_salioDeLaSesion(salidas)) {
      // Se cerró la sesión mientras iba: nadie la movería, y lo de esa cuenta ya no se guarda en el teléfono. Se detiene con el
      // token con que salió, por si todavía vale.
      if (real.id > 0) await compartir.detener(real.id, api: api, token: token);
      return (llego: true, sinRed: false, error: null);
    }
    mensajes.remove(provisional);
    if (real.id > 0 && !mensajes.any((x) => x.id == real.id)) _fusionar([real]);
    _guardar();
    _avisar();
    if (real.id <= 0) return (llego: true, sinRed: false, error: 'No se pudo empezar a compartir la ubicación.');
    final error = await compartir.empezar(
      token: token,
      miId: miId,
      conv: id,
      mensajeId: real.id,
      chat: conversacion.titulo,
      datos: DatosUbicacion.deJson(real.contenido) ?? DatosUbicacion(lat: 0, lng: 0, vivo: true, minutos: minutos),
      minutos: minutos,
      repetido: aBool(r['repetido']),
      clave: provisional.clienteUuid ?? '',
    );
    if (error == null) return (llego: true, sinRed: false, error: null);
    // El servicio no la tomó (Android no lo dejó, o «Detener» del aviso la anuló mientras iba): nadie la movería. Se detiene en
    // el servidor, con el mismo token, para que no se quede «en vivo» y quieta.
    await detenerUbicacion(real, token: token);
    return (llego: true, sinRed: false, error: error);
  }

  /// ¿Se cerró la sesión desde que salió el primer intento ([salidas], las de `Api` entonces)? Aunque luego haya entrado otra
  /// persona: su token ya no es el de quien la mandó, y lo de esa cuenta no se vuelve a guardar en el teléfono.
  bool _salioDeLaSesion(int salidas) => api.token == null || api.salidas != salidas;

  /// Los minutos de una ubicación en tiempo real que todavía no llegó al servidor (los lleva su JSON); null si no lo es.
  static int? _minutosEnVivo(Mensaje m) {
    if (!m.esProvisional || m.tipo != 'ubicacion') return null;
    final d = DatosUbicacion.deJson(m.contenido);
    return d != null && d.vivo ? (d.minutos ?? 60) : null;
  }

  /// «Detener» de la burbuja: deja de compartir en tiempo real (`ajax/ubicacion` → `detener`) y la burbuja queda
  /// terminada en el acto. Con [token], con ese (el de la sesión con que se mandó). Null si salió; si no, por qué.
  Future<String?> detenerUbicacion(Mensaje m, {String? token}) async {
    final r = await compartir.detener(m.id, api: api, token: token);
    final contenido = r.contenido;
    if (contenido != null) {
      aplicarEdiciones([
        {'id': m.id, 'contenido': contenido, 'editado': false},
      ]);
      _guardar();
      _avisar();
    }
    return r.error;
  }
}

/// Lo que trajo una petición hecha sobre una lista que ya se reemplazó (un salto, la vuelta a lo último): no se pega.
class _OtraLista implements Exception {
  const _OtraLista();
}
