import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Asistencias» de RRHH en la app (fase 7, 22 oct 2026): la pantalla `chat/asistencias.blade.php` contra los MISMOS
// endpoints (`AsistenciasChatController`, `/api/chat/v1/mi-panel/asistencias/*`). Todo lo decide el servidor
// (`EstadoDelDia::persona`): quién llegó tarde, quién faltó, qué botones salen y cada texto. Aquí no se calcula nada
// de eso: se pinta y se manda lo que se pulsó, con la versión que se vio (sin ella, el servidor contesta 409).

/// Lo que contestó una escritura: el recibo, el «Deshacer» y la persona como quedó; o el error con su código
/// (`validacion` 422, `conflicto` 409, `permiso` y `propio` 403, `no_encontrado` 404) y la hora que sugiere.
class ResultadoGestion {
  const ResultadoGestion({
    required this.ok,
    required this.mensaje,
    this.codigo,
    this.sugerencia,
    this.persona,
    this.deshacer,
    this.deshacerHasta,
    this.sinRed = false,
    this.versiones = const {},
  });

  factory ResultadoGestion.de(Map<String, dynamic> r) {
    final d = r['deshacer'] is Map ? aMapa(r['deshacer']) : null;
    final segundos = d == null ? 0 : aInt(d['segundos']);
    return ResultadoGestion(
      ok: true,
      mensaje: aTexto(r['mensaje']).isEmpty ? 'Listo.' : aTexto(r['mensaje']),
      persona: r['persona'] is Map ? aMapa(r['persona']) : null,
      deshacer: d == null || aTexto(d['token']).isEmpty ? null : aTexto(d['token']),
      // Como la web: lo que dice el servidor menos un margen, para no ofrecer un «Deshacer» que ya no vale.
      deshacerHasta: segundos > 0 ? DateTime.now().add(Duration(seconds: segundos - 5)) : null,
      versiones: {for (final e in aMapa(r['versiones']).entries) e.key: aInt(e.value)},
    );
  }

  factory ResultadoGestion.deError(ApiError e) {
    final c = e.cuerpo ?? const <String, dynamic>{};
    final s = c['sugerencia'] is Map ? aMapa(c['sugerencia']) : null;
    return ResultadoGestion(
      ok: false,
      mensaje: e.sinRed ? 'Sin conexión: no se guardó. Inténtalo cuando vuelva la señal.' : e.mensaje,
      codigo: aTexto(c['codigo']).isEmpty ? null : aTexto(c['codigo']),
      sugerencia: s == null || aTexto(s['hora']).isEmpty ? null : (hora: aTexto(s['hora']), texto: aTexto(s['texto'])),
      persona: c['persona'] is Map ? aMapa(c['persona']) : null,
      sinRed: e.sinRed,
    );
  }

  final bool ok;
  final String mensaje;
  final String? codigo;
  final ({String hora, String texto})? sugerencia;
  final Map<String, dynamic>? persona;
  final String? deshacer;
  final DateTime? deshacerHasta;
  final bool sinRed;

  /// Las versiones nuevas de los días decididos (`faltas`): las de la próxima decisión.
  final Map<String, int> versiones;

  bool get conflicto => codigo == 'conflicto';
  bool get puedeDeshacer => deshacer != null && deshacerHasta != null && DateTime.now().isBefore(deshacerHasta!);
}

/// El recibo que ocupa el sitio de una tarjeta resuelta («✓ Aprobada la llegada de X · Deshacer»).
class ReciboAsistencia {
  ReciboAsistencia({required this.mensaje, required this.bien, required this.grupo, this.token, this.hasta});

  final String mensaje;

  /// Verde si lo hizo uno; neutro si ya lo había resuelto otro (409).
  final bool bien;
  final String grupo;
  String? token;
  DateTime? hasta;
  final creado = DateTime.now();

  bool get puedeDeshacer => token != null && hasta != null && DateTime.now().isBefore(hasta!);
}

class AsistenciasEstado extends ChangeNotifier {
  AsistenciasEstado(this.api, {this.inicio});

  final Api api;

  /// Resumen inicial de Mi panel (`/mi-panel/inicio` -> `asistencias`), si se abrió desde allí.
  final Map<String, dynamic>? inicio;

  /// `datos` del día que se mira; `deHoy`, los de hoy («Registrar aviso» es siempre de hoy). La cola de «Por
  /// revisar» viene en cualquier `datos`: no depende del día.
  Map<String, dynamic>? datos;
  Map<String, dynamic>? deHoy;
  Map<String, dynamic> catalogo = const {};
  String? error;
  bool cargando = false;
  bool sinPermiso = false;

  /// La fecha que se pidió ('' = hoy). La que vale es la que contesta el servidor (`datos.fecha`).
  String fechaPedida = '';

  /// Los recibos de las tarjetas resueltas, por su `key`.
  final recibos = <String, ReciboAsistencia>{};

  /// El intento que el usuario eligió como entrada en cada tarjeta (si no, el del servidor).
  final elegidas = <String, int>{};

  int _generacion = 0;
  DateTime _recibido = DateTime.now();
  int _ahoraMin = -1;
  bool _cerrado = false;

  String get hoy => aTexto(datos?['hoy']);
  String get fecha => aTexto(datos?['fecha']);
  bool get esHoy => aBool(datos?['es_hoy']);
  Map<String, dynamic> get permisos => aMapa(datos?['permisos']);
  Map<String, dynamic> get cola => aMapa(datos?['cola']);
  int get porRevisar => aInt(cola['total']);

  /// Modo solo lectura (`solo_lectura: true` o `puede_gestionar: false` en `datos` o en el resumen de inicio).
  bool get soloLectura {
    final m = datos ?? inicio;
    if (m == null) return false;
    if (aBool(m['solo_lectura'])) return true;
    if (m.containsKey('puede_gestionar') && !aBool(m['puede_gestionar'])) return true;
    return false;
  }

  /// `'general'` (auditoría/supervisión) o `'equipo'` (gerente con `ver_equipo`).
  String get soloLecturaAlcance => aTexto((datos ?? inicio)?['solo_lectura_alcance']);

  /// La hora del servidor, en minutos del día (nunca la del teléfono): la de la última respuesta más lo que pasó.
  int get minutosAhora => _ahoraMin < 0 ? -1 : _ahoraMin + DateTime.now().difference(_recibido).inMinutes;

  /// «HH:MM» de la hora del servidor.
  String get horaAhora {
    final m = minutosAhora;
    if (m < 0) return '';
    final h = (m ~/ 60) % 24;
    return '${'$h'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}';
  }

  /// Pide `datos` de [fecha] ('' = hoy). [silencioso]: el sondeo, que no enseña «Cargando».
  Future<void> cargar({String? fecha, bool silencioso = false}) async {
    if (fecha != null) fechaPedida = fecha;
    final mia = ++_generacion;
    if (!silencioso) {
      cargando = true;
      _avisar();
    }
    try {
      final r = await api.get('/mi-panel/asistencias/datos', query: {if (fechaPedida.isNotEmpty) 'fecha': fechaPedida});
      if (mia != _generacion) return;
      datos = r;
      error = null;
      sinPermiso = false;
      _ahoraMin = _minutos(aTexto(r['ahora']));
      _recibido = DateTime.now();
      if (aBool(r['es_hoy'])) deHoy = r;
      if (!soloLectura && catalogo.isEmpty) unawaitedSeguro(cargarCatalogo());
    } on ApiError catch (e) {
      if (mia != _generacion) return;
      sinPermiso = e.status == 403;
      error = e.sinRed ? '${e.avisoCorto}: lo que ves es de antes.' : e.mensaje;
    }
    cargando = false;
    _limpiarRecibos();
    _avisar();
  }

  /// Los de hoy, para «Registrar aviso» (que solo vale para hoy, el del servidor), aunque se mire otro día.
  Future<Map<String, dynamic>?> datosDeHoy() async {
    if (deHoy != null && aTexto(deHoy!['hoy']) == aTexto(deHoy!['fecha'])) return deHoy;
    try {
      deHoy = await api.get('/mi-panel/asistencias/datos');
      return deHoy;
    } on ApiError {
      return deHoy;
    }
  }

  /// Los motivos, las frases y los mensajes fijos: solo vienen en `mi-panel/mi-aviso` (`datos` no los trae).
  Future<void> cargarCatalogo() async {
    try {
      final r = await api.get('/mi-panel/mi-aviso');
      catalogo = aMapa(r['catalogo']);
      _avisar();
    } on ApiError {
      // Sin catálogo, las hojas ofrecen escribir el motivo a mano.
    }
  }

  static int _minutos(String hhmm) {
    final p = hhmm.split(':');
    if (p.length < 2) return -1;
    final h = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    return h == null || m == null ? -1 : h * 60 + m;
  }

  /// Los recibos viejos se van; los que aún se pueden deshacer, se quedan.
  void _limpiarRecibos() {
    recibos.removeWhere((k, r) => !r.puedeDeshacer && DateTime.now().difference(r.creado) > const Duration(minutes: 15));
  }

  /// «Actualizar» a mano: fuera los recibos, salvo los que se pueden deshacer.
  Future<void> actualizar() async {
    recibos.removeWhere((k, r) => !r.puedeDeshacer);
    await cargar(silencioso: false);
  }

  // ── Escrituras ──

  Future<ResultadoGestion> _escribir(String ruta, Map<String, dynamic> cuerpo) async {
    // Un sondeo en vuelo traería lo de antes de esta escritura: se descarta.
    _generacion++;
    try {
      return ResultadoGestion.de(await api.postJson('/mi-panel/asistencias/$ruta', cuerpo));
    } on ApiError catch (e) {
      return ResultadoGestion.deError(e);
    }
  }

  Future<ResultadoGestion> resolver(int aviso, String decision, int version, {String? nota}) =>
      _escribir('avisos/$aviso/resolver', {'decision': decision, 'version': version, if (nota != null) 'nota': nota});

  Future<ResultadoGestion> faltas({
    required int colaborador,
    required List<String> fechas,
    required String decision,
    required Map<String, int> versiones,
    String? motivo,
    String? relato,
    String? hasta,
  }) =>
      _escribir('faltas', {
        'colaborador_id': colaborador,
        'fechas': fechas,
        'decision': decision,
        'versiones': versiones,
        if (motivo != null) 'motivo': motivo,
        if (relato != null) 'relato': relato,
        if (hasta != null) 'hasta': hasta,
      });

  Future<ResultadoGestion> entradas({
    required List<int> ids,
    required String decision,
    int? elegida,
    int? salida,
    String? motivo,
    String? horaEntrada,
    String? observacion,
  }) =>
      _escribir('entradas', {
        // Todos los de la tarjeta: los que falten volverían como «Repetida».
        'autorizacion_ids': ids,
        'decision': decision,
        if (elegida != null) 'elegida_id': elegida,
        if (salida != null) 'salida_id': salida,
        if (motivo != null) 'motivo': motivo,
        if (horaEntrada != null) 'hora_entrada': horaEntrada,
        if (observacion != null) 'observacion': observacion,
      });

  Future<ResultadoGestion> marcas({
    required int colaborador,
    required String fecha,
    required String tipo,
    required String hora,
    required String observacion,
    required bool corregir,
    String? esperado,
  }) =>
      _escribir('marcas', {
        'colaborador_id': colaborador,
        'fecha': fecha,
        'tipo': tipo,
        // «HH:MM», nunca con segundos (el servidor da 422).
        'hora': hora,
        'observacion': observacion,
        'modo': corregir ? 'corregir' : 'poner',
        if (corregir && esperado != null) 'esperado': esperado,
      });

  Future<ResultadoGestion> sinSalida({required int colaborador, required String fecha, String? nota}) =>
      _escribir('sin-salida', {'colaborador_id': colaborador, 'fecha': fecha, if (nota != null && nota.isNotEmpty) 'nota': nota});

  Future<ResultadoGestion> quitarJustificacion({required int colaborador, required String fecha}) =>
      _escribir('quitar-justificacion', {'colaborador_id': colaborador, 'fecha': fecha});

  Future<ResultadoGestion> registrarAviso({
    required int colaborador,
    required String tipo,
    required String motivo,
    required String relato,
    String? llegaAprox,
    bool soloGuardar = false,
  }) =>
      _escribir('avisos', {
        'colaborador_id': colaborador,
        'tipo': tipo,
        'motivo': motivo,
        'relato': relato,
        if (llegaAprox != null) 'llega_aprox': llegaAprox,
        if (soloGuardar) 'modo': 'solo_guardar',
      });

  Future<ResultadoGestion> deshacer(String token) => _escribir('deshacer', {'token': token});

  /// Después de escribir: el recibo en la tarjeta y los datos al día.
  void anotarRecibo(String key, String grupo, ResultadoGestion r) {
    recibos[key] = ReciboAsistencia(
      mensaje: r.mensaje,
      bien: r.ok,
      grupo: grupo,
      token: r.puedeDeshacer ? r.deshacer : null,
      hasta: r.puedeDeshacer ? r.deshacerHasta : null,
    );
    _avisar();
  }

  void cambio() => _avisar();

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}

/// Lanza un futuro sin esperarlo y sin que un error se escape (el sondeo vuelve a intentarlo).
void unawaitedSeguro(Future<void> f) {
  f.catchError((Object _) {});
}
