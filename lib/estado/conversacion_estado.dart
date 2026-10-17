import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/conversacion.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import 'cola_envio.dart';

/// Una conversación abierta: sus mensajes, los anteriores al subir, el envío,
/// los leídos y lo que se hace con un mensaje (responder, reaccionar, fijar,
/// borrar, reenviar). Los mensajes nuevos le llegan del sondeo de
/// `ChatsEstado` (`alSondear`), igual que en la web: un solo sondeo para todo.
class ConversacionEstado extends ChangeNotifier {
  ConversacionEstado(this.api, this.conversacion, {required this.miId, required this.miNombre, this.local, this.cola});

  final Api api;
  final Conversacion conversacion;
  final int miId;
  final String miNombre;

  /// Los últimos mensajes guardados en el teléfono: el chat abre al instante.
  final AlmacenLocal? local;

  /// Lo escrito sin red espera aquí y sale solo (la comparte toda la app).
  final ColaEnvio? cola;

  int get id => conversacion.id;

  /// En orden cronológico (el más viejo primero).
  final List<Mensaje> mensajes = [];

  /// Los fijados de la conversación, el más reciente al final.
  List<MensajeFijado> fijados = [];

  /// El mensaje al que se va a responder (banner sobre la caja).
  Mensaje? respondiendo;

  bool cargando = true;
  bool cargandoAnteriores = false;
  bool hayMas = false;
  String? error;

  /// Hasta dónde leyeron los demás: mis mensajes hasta aquí van con ✓✓.
  int maxLeidoId = 0;

  int _leidoAvisado = 0;
  int _idLocal = 0;
  bool _cerrada = false;
  bool _refrescando = false;

  /// El último mensaje que confirmó el servidor: el `desde` del sondeo.
  int get ultimoIdServidor => mensajes.fold(0, (a, m) => m.id > a ? m.id : a);

  Future<void> cargar() async {
    cargando = true;
    error = null;
    // Lo guardado y lo que espera en la cola, al instante.
    final guardados = await _leerGuardados();
    if (guardados.isNotEmpty) {
      mensajes
        ..clear()
        ..addAll(guardados);
      cargando = false;
    }
    _sumarPendientes();
    _avisar();
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '50'});
      final provisionales = mensajes.where((m) => m.esProvisional).toList();
      mensajes
        ..clear()
        ..addAll(aListaDeMapas(r['mensajes']).map(Mensaje.fromJson))
        ..addAll(provisionales);
      hayMas = aBool(r['hay_mas']);
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      _ponerLeidos(aInt(r['max_leido_id']));
      _guardar();
      await marcarLeido();
    } on ApiError catch (e) {
      // Con lo guardado en pantalla, el error no tapa nada: el sondeo lo reintenta.
      if (mensajes.where((m) => !m.esProvisional).isEmpty) error = e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  /// Lo que espera en la cola para este chat, pintado como provisional «🕒».
  void _sumarPendientes() {
    for (final p in cola?.deConversacion(id) ?? const <Pendiente>[]) {
      if (mensajes.any((m) => m.clienteUuid == p.clienteUuid)) continue;
      mensajes.add(Mensaje.provisional(
        idLocal: --_idLocal,
        usuarioId: miId,
        autorNombre: miNombre,
        contenido: p.contenido,
        clienteUuid: p.clienteUuid,
        respondeA: p.respondeA,
      )..estado = EstadoEnvio.enCola);
    }
  }

  /// La cola mandó uno de este chat: el provisional pasa a ser el real.
  void confirmarPendiente(String clienteUuid, Mensaje real) {
    mensajes.removeWhere((m) => m.esProvisional && m.clienteUuid == clienteUuid);
    if (real.id > 0 && !mensajes.any((x) => x.id == real.id)) {
      _fusionar([real]);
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

  /// Los últimos 50 confirmados, para abrir al instante la próxima vez.
  void _guardar() {
    final l = local;
    if (l == null) return;
    final confirmados = mensajes.where((m) => !m.esProvisional).toList();
    final ultimos = confirmados.length > 50 ? confirmados.sublist(confirmados.length - 50) : confirmados;
    l.guardar('u${miId}_conv_$id', jsonEncode(ultimos.map((m) => m.toJson()).toList()));
  }

  /// Vuelve a pedir los últimos 50 y los pone al día: reacciones, fijados y
  /// borrados de los demás, que el sondeo no trae (solo trae los nuevos). Lo
  /// llama el timbre del chat abierto.
  Future<void> refrescarRecientes() async {
    if (_refrescando || cargando) return;
    _refrescando = true;
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'limite': '50'});
      final recientes = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
      if (recientes.isNotEmpty) {
        final desde = recientes.first.id;
        final ids = recientes.map((m) => m.id).toSet();
        // Lo que ya no viene en ese tramo fue borrado.
        for (var i = 0; i < mensajes.length; i++) {
          final m = mensajes[i];
          if (!m.esProvisional && m.id >= desde && !ids.contains(m.id) && !m.esEliminado) {
            mensajes[i] = m.comoEliminado();
          }
        }
        _fusionar(recientes);
      }
      fijados = aListaDeMapas(r['mensajes_fijados']).map(MensajeFijado.fromJson).toList();
      _ponerLeidos(aInt(r['max_leido_id']));
      _guardar();
    } on ApiError {
      // El siguiente toque lo vuelve a intentar.
    }
    _refrescando = false;
    _avisar();
  }

  /// Al llegar arriba: 50 más viejos que el primero que hay.
  Future<void> cargarAnteriores() async {
    if (!hayMas || cargandoAnteriores || mensajes.isEmpty) return;
    final primero = mensajes.where((m) => m.id > 0).fold<int>(0, (a, m) => a == 0 || m.id < a ? m.id : a);
    if (primero == 0) return;
    cargandoAnteriores = true;
    _avisar();
    try {
      final r = await api.get('/ajax/mensajes', query: {'conv': '$id', 'cursor': '$primero', 'limite': '50'});
      final viejos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).where((m) => !mensajes.any((x) => x.id == m.id)).toList();
      mensajes.insertAll(0, viejos);
      hayMas = aBool(r['hay_mas']);
    } on ApiError {
      // Se reintenta al volver a llegar arriba.
    }
    cargandoAnteriores = false;
    _avisar();
  }

  /// Lo que trajo el sondeo para esta conversación.
  void alSondear(Map<String, dynamic> r) {
    final nuevos = aListaDeMapas(r['mensajes']).map(Mensaje.fromJson).toList();
    if (nuevos.isNotEmpty) {
      _fusionar(nuevos);
      _guardar();
      marcarLeido();
    }
    _ponerLeidos(aInt(r['max_leido_id']));
    _avisar();
  }

  // ── Responder ─────────────────────────────────────────────────────────

  void responderA(Mensaje m) {
    if (m.esProvisional || m.esSistema || m.esEliminado) return;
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
  Future<void> enviar(String texto) async {
    final contenido = texto.trim();
    if (contenido.isEmpty) return;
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

  Future<void> reintentar(Mensaje m) async {
    if (m.estado != EstadoEnvio.fallido && m.estado != EstadoEnvio.enCola) return;
    m.estado = EstadoEnvio.enviando;
    m.error = null;
    _avisar();
    await _mandar(m);
  }

  Future<void> _mandar(Mensaje provisional) async {
    try {
      final r = await api.post('/ajax/enviar', {
        'conversacion_id': '$id',
        'tipo': 'texto',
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
        ));
      } else {
        provisional
          ..estado = EstadoEnvio.fallido
          ..error = e.sinRed ? 'Sin conexión' : e.mensaje;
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

  /// Borrar para todos (solo quien administra el chat: `permisos.administrar`).
  Future<String?> eliminar(Mensaje m) async {
    try {
      await api.post('/ajax/eliminar_mensaje', {'mensaje_id': '${m.id}'});
      final i = mensajes.indexWhere((x) => x.id == m.id);
      if (i >= 0) mensajes[i] = m.comoEliminado();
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
    final ultimo = ultimoIdServidor;
    if (ultimo <= _leidoAvisado) return;
    _leidoAvisado = ultimo;
    try {
      await api.post('/ajax/leidos', {'conversacion_id': '$id', 'mensaje_id': '$ultimo'});
    } on ApiError {
      _leidoAvisado = 0;
    }
  }

  void _fusionar(List<Mensaje> nuevos) {
    for (final m in nuevos) {
      final i = mensajes.indexWhere((x) => x.id == m.id);
      if (i >= 0) {
        mensajes[i] = m;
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
    super.dispose();
  }
}
