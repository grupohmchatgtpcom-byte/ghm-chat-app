import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/util.dart';

/// Lo que se escribe en el formulario del aviso.
class AvisoEscrito {
  AvisoEscrito({required this.tipo, required this.motivo, required this.relato, this.llegaAprox = '', this.confirmoIdentidad = false});

  /// `retraso` o `ausencia`.
  final String tipo;
  final String motivo;
  final String relato;

  /// «08:30», «despues_9» o vacío (no dijo).
  final String llegaAprox;
  final bool confirmoIdentidad;

  bool igualA(AvisoEscrito o) => o.tipo == tipo && o.motivo == motivo && o.relato == relato && o.llegaAprox == llegaAprox;
}

/// Lo que respondió el servidor al mandar o anular.
class RespuestaAviso {
  RespuestaAviso({required this.ok, required this.mensaje, this.detalle = '', this.deshacer, this.sinSenal = false, this.sugerencia});

  final bool ok;
  final String mensaje;
  final String detalle;

  /// El token para «Deshacer» (10 minutos) al anular.
  final String? deshacer;

  /// No había señal: quedó guardado en el teléfono y sale solo.
  final bool sinSenal;

  /// «¿Querías decir 5:30 pm?».
  final String? sugerencia;
}

/// El aviso del trabajador («Voy tarde», «Hoy no voy»), como en Mi panel de la web (20-22 oct 2026). La tarjeta de hoy
/// la arma el servidor (`MiAviso::hoy`): aquí no se calcula si llega tarde ni qué se puede hacer, solo se enseña y se
/// manda.
///
/// **Sin señal** se guarda en el teléfono con la hora en que se tocó «Enviar» (`escrito_en`: las 6 pm y la hora a la
/// que dijo que llega se miden contra esa) y sale solo al volver a abrir; caduca al cambiar el día. Un rechazo del
/// servidor (que no sea de sesión) lo saca de la cola con su motivo. Es la cola de la web (`ghm-mi-aviso`), por
/// `clave_cliente`: reintentar no duplica.
class MiAvisoEstado extends ChangeNotifier {
  MiAvisoEstado(this.api, {this.local, required this.miId});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  static final ValueNotifier<int> cambiosCola = ValueNotifier<int>(0);
  static final Map<int, Map<String, dynamic>?> _pendientesMem = {};

  static String claveColaDe(int uid) => 'u${uid}_mi_aviso_cola';

  static int cantidadEnMemoria(int uid) => (uid > 0 && _pendientesMem[uid] != null) ? 1 : 0;

  static Map<String, dynamic>? pendienteEnMemoria(int uid) => uid > 0 ? _pendientesMem[uid] : null;

  /// Lee el aviso de asistencia pendiente de [uid] desde `AlmacenLocal` (descartando si ya cambió el día).
  static Future<Map<String, dynamic>?> leerColaDe(AlmacenLocal? local, int uid) async {
    if (local == null || uid <= 0) return _pendientesMem[uid];
    final crudo = await local.leer(claveColaDe(uid));
    if (crudo == null || crudo.isEmpty || crudo == 'null') {
      final habia = _pendientesMem[uid] != null;
      _pendientesMem[uid] = null;
      if (habia) cambiosCola.value++;
      return null;
    }
    Map<String, dynamic>? p;
    try {
      final d = jsonDecode(crudo);
      p = d is Map<String, dynamic> ? d : null;
    } catch (_) {
      p = null;
    }
    final hoy = _ahoraTelefono().substring(0, 10);
    if (p != null && aTexto(p['fecha']) != hoy) {
      await local.guardar(claveColaDe(uid), 'null');
      p = null;
    }
    final cambio = (_pendientesMem[uid] == null) != (p == null);
    _pendientesMem[uid] = p;
    if (cambio) cambiosCola.value++;
    return p;
  }

  static Future<void> descartarColaDe(AlmacenLocal? local, int uid) async {
    if (uid <= 0) return;
    _pendientesMem[uid] = null;
    if (local != null) await local.guardar(claveColaDe(uid), 'null');
    cambiosCola.value++;
  }

  /// Envía en segundo plano el aviso de llegada tarde/ausencia pendiente sin requerir que `MiAvisoPantalla` esté abierta.
  static Future<int> sincronizarSinPantalla(Api api, AlmacenLocal? local, int uid) async {
    if (local == null || uid <= 0) return 0;
    final p = await leerColaDe(local, uid);
    if (p == null) return 0;
    final camposRaw = p['campos'];
    if (camposRaw is! Map) {
      await descartarColaDe(local, uid);
      return 0;
    }
    final campos = Map<String, String>.from(camposRaw.map((k, v) => MapEntry('$k', '$v')))
      ..['escrito_en'] = aTexto(p['escrito_en']);
    try {
      await api.post('/mi-panel/mi-aviso', campos);
      await descartarColaDe(local, uid);
      return 1;
    } on ApiError catch (e) {
      if (e.sinRed || e.status == 401 || e.status == 419 || e.status >= 500) return 0;
      if (e.status == 422 && (campos['llega_aprox'] ?? '').isNotEmpty) {
        campos['llega_aprox'] = '';
        p['campos'] = Map<String, String>.from(campos)..remove('escrito_en');
        _pendientesMem[uid] = p;
        await local.guardar(claveColaDe(uid), jsonEncode(p));
        return sincronizarSinPantalla(api, local, uid);
      }
      await descartarColaDe(local, uid);
      return 0;
    } catch (_) {
      return 0;
    }
  }

  @visibleForTesting
  static void reiniciarMemoriaParaPruebas() {
    _pendientesMem.clear();
  }

  Map<String, dynamic>? tarjeta;
  String? porQueNo;
  bool cargando = true;
  String? error;

  /// Lo que espera sin señal (uno como mucho: el último que se escribió).
  Map<String, dynamic>? pendiente;

  /// Una nota de por qué no salió lo que estaba en la cola (el servidor lo rechazó).
  String? notaDeLaCola;

  String? _ultimaClave;
  AvisoEscrito? _ultimo;
  bool _cerrado = false;

  String get _claveCola => 'u${miId}_mi_aviso_cola';

  Future<void> cargar() async {
    cargando = true;
    error = null;
    _avisar();
    await _leerCola();
    await _vaciarCola();
    try {
      final r = await api.get('/mi-panel/mi-aviso');
      tarjeta = r['tarjeta'] is Map<String, dynamic> ? r['tarjeta'] as Map<String, dynamic> : null;
      porQueNo = aTexto(r['por_que_no']).isEmpty ? null : aTexto(r['por_que_no']);
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Lo que escribas se guarda y sale solo al volver la señal.' : e.mensaje;
    }
    cargando = false;
    _avisar();
  }

  static String _dosCifras(int n) => n.toString().padLeft(2, '0');

  static String _ahoraTelefono() {
    final d = DateTime.now();
    return '${d.year}-${_dosCifras(d.month)}-${_dosCifras(d.day)} ${_dosCifras(d.hour)}:${_dosCifras(d.minute)}:${_dosCifras(d.second)}';
  }

  /// Manda el aviso. Si no hay señal, queda en la cola del teléfono.
  Future<RespuestaAviso> enviar(AvisoEscrito a) async {
    // Volver a mandar lo mismo (una respuesta que no llegó) reusa la clave: el servidor lo reconoce y RRHH no recibe
    // otra ficha «cambió su aviso».
    final clave = (_ultimo != null && _ultimo!.igualA(a) && _ultimaClave != null) ? _ultimaClave! : nuevoUuid();
    _ultimo = a;
    _ultimaClave = clave;
    final campos = <String, String>{
      'tipo': a.tipo,
      'motivo': a.motivo,
      'relato': a.relato.trim(),
      'llega_aprox': a.llegaAprox,
      'clave_cliente': clave,
      if (a.confirmoIdentidad) 'confirmo_identidad': '1',
    };
    final escrito = _ahoraTelefono();
    try {
      final r = await api.post('/mi-panel/mi-aviso', campos);
      _alResponder(r);
      return RespuestaAviso(ok: true, mensaje: aTexto(r['mensaje']), detalle: aTexto(r['detalle']));
    } on ApiError catch (e) {
      if (e.sinRed) {
        pendiente = {'campos': campos, 'escrito_en': escrito, 'fecha': escrito.substring(0, 10)};
        await _guardarCola();
        _avisar();
        return RespuestaAviso(ok: false, sinSenal: true, mensaje: 'Sin señal: tu aviso quedó guardado y sale solo cuando vuelva.');
      }
      return RespuestaAviso(ok: false, mensaje: e.mensaje);
    }
  }

  /// «Ya no voy tarde» / «Al final sí voy»: anula el aviso pendiente. Trae «Deshacer» por 10 minutos.
  Future<RespuestaAviso> anular() async {
    final av = tarjeta?['aviso'];
    final version = av is Map ? aInt(av['version']) : 0;
    try {
      final r = await api.post('/mi-panel/mi-aviso/anular', {'version': '$version'});
      _alResponder(r);
      return RespuestaAviso(ok: true, mensaje: aTexto(r['mensaje']), deshacer: aTexto(r['deshacer']).isEmpty ? null : aTexto(r['deshacer']));
    } on ApiError catch (e) {
      return RespuestaAviso(ok: false, mensaje: e.sinRed ? '${e.avisoCorto}. Inténtalo cuando vuelva la señal.' : e.mensaje);
    }
  }

  Future<RespuestaAviso> deshacer(String token) async {
    try {
      final r = await api.post('/mi-panel/mi-aviso/deshacer', {'token': token});
      _alResponder(r);
      return RespuestaAviso(ok: true, mensaje: aTexto(r['mensaje']));
    } on ApiError catch (e) {
      return RespuestaAviso(ok: false, mensaje: e.mensaje);
    }
  }

  void _alResponder(Map<String, dynamic> r) {
    final av = r['aviso'];
    if (av is Map<String, dynamic>) {
      tarjeta = av;
      porQueNo = null;
    }
    _avisar();
  }

  // ── La cola sin señal ───────────────────────────────────────────────────

  Future<void> _leerCola() async {
    final crudo = await local?.leer(_claveCola);
    if (crudo == null) return;
    try {
      final d = jsonDecode(crudo);
      pendiente = d is Map<String, dynamic> ? d : null;
    } catch (_) {
      pendiente = null;
    }
    // De otro día ya no vale (el servidor lo rechazaría): se avisa y se quita.
    final hoy = _ahoraTelefono().substring(0, 10);
    if (pendiente != null && aTexto(pendiente!['fecha']) != hoy) {
      notaDeLaCola = 'El aviso que quedó sin señal era de otro día y ya no se puede enviar. Habla directamente con RRHH.';
      pendiente = null;
      await _guardarCola();
    }
    if (miId > 0) _pendientesMem[miId] = pendiente;
  }

  Future<void> _guardarCola() async {
    if (miId > 0) _pendientesMem[miId] = pendiente;
    cambiosCola.value++;
    final l = local;
    if (l == null) return;
    await l.guardar(_claveCola, pendiente == null ? 'null' : jsonEncode(pendiente));
  }

  /// Lo guardado sin señal sale solo: al abrir la pantalla o con «Enviar ahora».
  Future<void> vaciarCola() async {
    await _vaciarCola();
    _avisar();
  }

  Future<void> _vaciarCola() async {
    final p = pendiente;
    if (p == null) return;
    final campos = Map<String, String>.from((p['campos'] as Map).map((k, v) => MapEntry('$k', '$v')))
      ..['escrito_en'] = aTexto(p['escrito_en']);
    try {
      final r = await api.post('/mi-panel/mi-aviso', campos);
      pendiente = null;
      notaDeLaCola = null;
      await _guardarCola();
      final av = r['aviso'];
      if (av is Map<String, dynamic>) tarjeta = av;
    } on ApiError catch (e) {
      if (e.sinRed || e.status == 401 || e.status == 419 || e.status >= 500) return;
      // La hora que dio ya pasó: se manda sin ella, como la web.
      if (e.status == 422 && (campos['llega_aprox'] ?? '').isNotEmpty) {
        campos['llega_aprox'] = '';
        p['campos'] = Map<String, String>.from(campos)..remove('escrito_en');
        await _guardarCola();
        return _vaciarCola();
      }
      pendiente = null;
      notaDeLaCola = 'El aviso que quedó sin señal no se pudo enviar: ${e.mensaje}';
      await _guardarCola();
    }
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}
