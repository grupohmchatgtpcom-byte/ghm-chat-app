import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';

// «Control diario de vehículo» (app 0.9.31, 9 nov 2026), el de Mi panel de la web (`App\Vehiculos\Diario\ControlDiario`):
// cada carro activo, de lunes a sábado, con su estado del día; el aviso de «no se le pudo hacer», que aprueba quien tiene
// `sigeh.vehiculos.aprobar_aviso_diario`, y el ranking. Lo leen y lo guardan los MISMOS métodos de
// `CheckinDiarioController` que la web, con el token (`mi-panel/checkin-diario/{dia,avisos,ranking}`, `checkin-diario/aviso`).

/// El orden de la lista del día, como la web: primero lo no hecho. Dentro de cada estado, por nombre.
const ordenDeEstados = ['falta', 'pendiente', 'aviso_pendiente', 'justificado', 'hecho', 'libre', 'sin_control'];

/// Lo que se dice al querer resolver un aviso mientras otro se está guardando.
const avisoOcupado = 'Espera: todavía se está guardando el aviso anterior.';

/// Los motivos de un toque si el servidor no los manda (`ControlDiario::MOTIVOS`).
const motivosDeAviso = ['En el taller', 'Sin chofer hoy', 'Fuera de la ciudad', 'Accidentado', 'No salió hoy'];

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// El aviso de que a un carro no se le pudo hacer el chequeo ese día. Devuelve el `msg` del servidor; si falla, lanza
/// el [ApiError] con lo que dijo (motivo corto, domingo, ya hecho, ya avisado…).
Future<String> enviarAvisoNoSePudo(Api api, {required int vehiculo, required String fecha, required String motivo, int conv = 0}) async {
  final r = exigirExito(await api.post('/checkin-diario/aviso', {
    'vehiculo_id': '$vehiculo',
    'fecha': fecha,
    'motivo': motivo.trim(),
    'conv': '$conv',
  }));
  return aTexto(r['msg']).isEmpty ? 'Aviso enviado: queda por aprobar.' : aTexto(r['msg']);
}

class ControlDiarioEstado extends ChangeNotifier {
  ControlDiarioEstado(this.api);

  final Api api;

  /// El servidor sabe del control diario: manda `puede_aprobar` en el inicio del panel.
  bool hay = false;
  bool puedeAprobar = false;
  bool puedeAvisar = false;
  String desde = '2026-11-09';
  List<String> motivos = motivosDeAviso;

  /// La fecha de hoy del servidor (la de Caracas, no la del teléfono).
  String hoy = '';

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  void leerInicio(Map<String, dynamic> r) {
    hay = r.containsKey('puede_aprobar');
    puedeAprobar = aBool(r['puede_aprobar']);
    puedeAvisar = aBool(r['puede_avisar']);
    if (aTexto(r['desde_control']).isNotEmpty) desde = aTexto(r['desde_control']);
    final m = r['motivos'] is List ? [for (final x in r['motivos'] as List) aTexto(x)].where((x) => x.isNotEmpty).toList() : const <String>[];
    if (m.isNotEmpty) motivos = m;
    hoy = aTexto(r['hoy']);
  }

  DateTime get _hoy => DateTime.tryParse(hoy) ?? DateTime.now();

  // ── El día ─────────────────────────────────────────────────

  /// La fecha que se mira; vacía = hoy.
  String fecha = '';
  Map<String, dynamic>? dia;
  bool cargandoDia = false;
  String? errorDia;
  int _vezDia = 0;

  Future<void> cargarDia([String? f]) async {
    if (f != null) fecha = f;
    final mia = ++_vezDia;
    cargandoDia = true;
    errorDia = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/checkin-diario/dia', query: {if (fecha.isNotEmpty) 'fecha': fecha}));
      if (mia != _vezDia) return;
      dia = r;
      fecha = aTexto(r['fecha']);
    } on ApiError catch (e) {
      if (mia != _vezDia) return;
      errorDia = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoDia = false;
    _avisar();
  }

  bool get esHoy => aBool(dia?['hoy']);

  /// Un día antes o después; después de hoy, no.
  Future<void> moverDia(int dias) async {
    final base = DateTime.tryParse(fecha) ?? _hoy;
    final otro = base.add(Duration(days: dias));
    if (dias > 0 && (esHoy || !otro.isBefore(_hoy.add(const Duration(days: 1))))) return;
    await cargarDia(_iso(otro));
  }

  /// Los carros del día en el orden de la web: falta, pendiente, aviso por aprobar, justificado, hecho, libre, sin control.
  List<Map<String, dynamic>> get vehiculosDelDia {
    final l = aListaDeMapas(dia?['vehiculos']).toList();
    int lugar(Map<String, dynamic> v) {
      final k = ordenDeEstados.indexOf(aTexto(v['estado']));
      return k < 0 ? ordenDeEstados.length : k;
    }

    l.sort((a, b) {
      final x = lugar(a).compareTo(lugar(b));
      return x != 0 ? x : aTexto(a['nombre']).toLowerCase().compareTo(aTexto(b['nombre']).toLowerCase());
    });
    return l;
  }

  /// «⚠ Poner aviso»: solo en lo que está pendiente o no se hizo, y a quien puede avisar.
  bool sePuedeAvisar(Map<String, dynamic> v) => puedeAvisar && const ['pendiente', 'falta'].contains(aTexto(v['estado']));

  // ── Los avisos ─────────────────────────────────────────────

  bool verResueltos = false;
  List<Map<String, dynamic>> avisos = const [];
  bool cargandoAvisos = false;
  String? errorAvisos;
  bool resolviendo = false;
  int _vezAvisos = 0;

  Future<void> cargarAvisos({bool? resueltos}) async {
    if (resueltos != null) verResueltos = resueltos;
    final mia = ++_vezAvisos;
    cargandoAvisos = true;
    errorAvisos = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/checkin-diario/avisos', query: {if (verResueltos) 'ver': 'resueltos'}));
      if (mia != _vezAvisos) return;
      avisos = aListaDeMapas(r['avisos']);
    } on ApiError catch (e) {
      if (mia != _vezAvisos) return;
      errorAvisos = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoAvisos = false;
    _avisar();
  }

  /// Los avisos que esperan, del día que se mira (`avisos_pendientes`) o, si no, de la lista.
  int get porAprobar => dia != null ? aInt(dia!['avisos_pendientes']) : (verResueltos ? 0 : avisos.length);

  /// Aprobar o rechazar (con [nota], obligatoria al rechazar). Devuelve el error, o null; si se hizo, pone al día la lista y el día.
  /// Con otro aviso guardándose devuelve [avisoOcupado], nunca null: la bitácora lo tomaba por un éxito y decía «Aviso
  /// aprobado» de uno que ni se había mandado (18 nov 2026).
  Future<String?> resolver(int id, {required bool aprobar, String nota = ''}) async {
    if (resolviendo) return avisoOcupado;
    if (!aprobar && nota.trim().isEmpty) return 'Escribe por qué se rechaza.';
    resolviendo = true;
    _avisar();
    try {
      exigirExito(await api.post('/mi-panel/checkin-diario/avisos/$id/resolver', {'aprobar': aprobar ? '1' : '0', 'nota': nota.trim()}));
      resolviendo = false;
      await cargarAvisos();
      if (dia != null) await cargarDia();
      return null;
    } on ApiError catch (e) {
      resolviendo = false;
      _avisar();
      return e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje;
    }
  }

  // ── El ranking ─────────────────────────────────────────────

  static const rangos = [
    ('semana', 'Esta semana'),
    ('semana_pasada', 'Semana pasada'),
    ('mes', 'Este mes'),
    ('mes_pasado', 'Mes pasado'),
    ('anio', 'Este año'),
    ('elegir', 'Elegir'),
  ];

  String rango = 'mes';
  String desdeRanking = '';
  String hastaRanking = '';
  Map<String, dynamic>? ranking;
  bool cargandoRanking = false;
  String? errorRanking;
  int _vezRanking = 0;

  /// Desde y hasta de un rango, contados desde el hoy del servidor. «Este mes» y «Este año» van enteros: el servidor
  /// corta en hoy. La semana, de lunes a domingo.
  (String, String) fechasDe(String clave) {
    final h = _hoy;
    final lunes = DateTime(h.year, h.month, h.day).subtract(Duration(days: h.weekday - 1));
    switch (clave) {
      case 'semana':
        return (_iso(lunes), _iso(lunes.add(const Duration(days: 6))));
      case 'semana_pasada':
        final l = lunes.subtract(const Duration(days: 7));
        return (_iso(l), _iso(l.add(const Duration(days: 6))));
      case 'mes_pasado':
        return (_iso(DateTime(h.year, h.month - 1, 1)), _iso(DateTime(h.year, h.month, 0)));
      case 'anio':
        return (_iso(DateTime(h.year, 1, 1)), _iso(DateTime(h.year, 12, 31)));
      case 'elegir':
        return (desdeRanking, hastaRanking);
    }
    return (_iso(DateTime(h.year, h.month, 1)), _iso(DateTime(h.year, h.month + 1, 0)));
  }

  Future<void> cargarRanking({String? clave, String? desde, String? hasta}) async {
    if (clave != null) rango = clave;
    if (desde != null) desdeRanking = desde;
    if (hasta != null) hastaRanking = hasta;
    final (d, h) = fechasDe(rango);
    final mia = ++_vezRanking;
    cargandoRanking = true;
    errorRanking = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/checkin-diario/ranking', query: {if (d.isNotEmpty) 'desde': d, if (h.isNotEmpty) 'hasta': h}));
      if (mia != _vezRanking) return;
      ranking = r;
    } on ApiError catch (e) {
      if (mia != _vezRanking) return;
      errorRanking = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoRanking = false;
    _avisar();
  }

  void cerrar() => _cerrado = true;
}
