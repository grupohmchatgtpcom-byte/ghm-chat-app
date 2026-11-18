import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'bitacora_estado.dart' show isoDe, moverIso;

// «Lavado» y «Salidas» del control diario de vehículo (app 0.9.43, 18 nov 2026), como la web
// (`chat/checkin_diario_panel.blade.php`): el estado del lavado de cada carro (`App\Vehiculos\Diario\Lavado::vehiculos`,
// cada 10 días) y sus lavados de 7, 30 o 90 días; y las salidas de un día, de todos los carros o de uno
// (`Salida::dia`). Los leen los MISMOS `LavadoVehiculoController` y `SalidaVehiculoController` de la web, con el token
// (`mi-panel/checkin-diario/{lavados,salidas}*`). El estado de un carro no se calcula aquí: sale de `Lavado::estado()`.

/// El orden de los carros en «Cada carro», como `LV_ORDEN` de la web: lo que hay que lavar ya, primero.
const ordenDeLavado = ['vencido', 'toca', 'en_curso', 'pronto', 'al_dia'];

/// El detalle de un lavado terminado: sus 4 vistas con el antes y el después, quién, cuánto tardó y el próximo.
Future<Map<String, dynamic>> detalleDeLavado(Api api, int id) async =>
    aMapa(exigirExito(await api.get('/mi-panel/checkin-diario/lavados/$id'))['lavado']);

/// El detalle de una salida: el destino, sus 4 fotos, quién la marcó y la observación.
Future<Map<String, dynamic>> detalleDeSalida(Api api, int id) async =>
    aMapa(exigirExito(await api.get('/mi-panel/checkin-diario/salidas/$id'))['salida']);

String _mensaje(ApiError e) => e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;

class LavadosPanelEstado extends ChangeNotifier {
  LavadosPanelEstado(this.api, {this.hoy = '', this.cada = 10});

  final Api api;

  /// La fecha de hoy del servidor: el historial cuenta sus días desde ahí, no desde el teléfono.
  String hoy;
  int cada;

  /// Las vistas de la web: cada carro con su estado, o los lavados de los últimos 7, 30 o 90 días.
  static const vistas = [('carros', 'Cada carro'), ('7', 'Lavados · 7 días'), ('30', '30 días'), ('90', '90 días')];

  String ver = 'carros';

  /// El carro del historial (0 = todos). «Cada carro» los enseña todos siempre.
  int vehiculo = 0;

  /// {hoy, cada, resumen, vehiculos} de «Cada carro».
  Map<String, dynamic>? carros;

  /// {desde, hasta, lavados} del historial que se mira; null mientras llega.
  Map<String, dynamic>? historial;
  bool cargando = false;
  String? error;
  int _vez = 0;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  bool get enHistorial => ver != 'carros';

  /// Desde y hasta del historial: los últimos N días, con hoy.
  (String, String) rango() {
    final h = hoy.isEmpty ? isoDe(DateTime.now()) : hoy;
    return (moverIso(h, 1 - (int.tryParse(ver) ?? 30)), h);
  }

  /// Pide la vista que se mira. «Cada carro» trae el hoy del servidor, y el historial cuenta sus días desde ahí: con
  /// [conHoy] (pasada la medianoche) se piden los dos, para que el historial cuente desde el día nuevo.
  Future<void> cargar({bool conHoy = false}) async {
    final mia = ++_vez;
    final vista = ver;
    cargando = true;
    error = null;
    _avisar();
    try {
      if (vista == 'carros' || conHoy) {
        final r = exigirExito(await api.get('/mi-panel/checkin-diario/lavados'));
        if (mia != _vez) return;
        carros = r;
        if (aTexto(r['hoy']).isNotEmpty) hoy = aTexto(r['hoy']);
        if (aInt(r['cada']) > 0) cada = aInt(r['cada']);
      }
      if (vista != 'carros') {
        final (desde, hasta) = rango();
        final r = exigirExito(await api.get('/mi-panel/checkin-diario/lavados/historial', query: {'desde': desde, 'hasta': hasta, 'vehiculo': '$vehiculo'}));
        if (mia != _vez) return;
        historial = r;
      }
    } on ApiError catch (e) {
      if (mia != _vez) return;
      error = _mensaje(e);
    }
    cargando = false;
    _avisar();
  }

  String _diaPedido = '';

  /// Cada minuto con la pantalla a la vista (como la bitácora): si el reloj del teléfono ya pasó de día, se vuelve a pedir
  /// con el hoy del servidor, una vez por cada día del teléfono: el estado de cada carro cambia con el día («le toca hoy»
  /// pasa a vencido) y el historial cuenta desde hoy. Devuelve si pidió.
  bool revisarDia(DateTime ahora) {
    final local = isoDe(ahora);
    if (local.compareTo(hoy) <= 0 || local == _diaPedido) return false;
    _diaPedido = local;
    cargar(conHoy: true);
    return true;
  }

  void elegirVer(String v) {
    if (v == ver) return;
    ver = v;
    historial = null;
    cargar();
  }

  void elegirVehiculo(int v) {
    if (v == vehiculo) return;
    vehiculo = v;
    historial = null;
    if (enHistorial) cargar();
  }

  /// «Sus N lavados» de un carro: sus últimos 90 días, como la web.
  void lavadosDe(int vehiculoId) {
    vehiculo = vehiculoId;
    ver = '90';
    historial = null;
    cargar();
  }

  Map<String, dynamic> get resumen => aMapa(carros?['resumen']);

  /// Los carros en el orden de la web: el estado (`ordenDeLavado`), los días que faltan y el nombre.
  List<Map<String, dynamic>> get carrosOrdenados {
    final l = aListaDeMapas(carros?['vehiculos']).toList();
    int lugar(Map<String, dynamic> v) {
      final k = ordenDeLavado.indexOf(aTexto(v['estado']));
      return k < 0 ? ordenDeLavado.length : k;
    }

    l.sort((a, b) {
      final x = lugar(a).compareTo(lugar(b));
      if (x != 0) return x;
      final d = aInt(a['dias']).compareTo(aInt(b['dias']));
      return d != 0 ? d : aTexto(a['nombre']).toLowerCase().compareTo(aTexto(b['nombre']).toLowerCase());
    });
    return l;
  }

  List<Map<String, dynamic>> get lavados => aListaDeMapas(historial?['lavados']);

  void cerrar() => _cerrado = true;
}

class SalidasPanelEstado extends ChangeNotifier {
  SalidasPanelEstado(this.api, {this.hoy = ''}) : fecha = hoy;

  final Api api;

  /// La fecha de hoy del servidor y el día que se mira.
  String hoy;
  String fecha;

  /// El carro (0 = todos).
  int vehiculo = 0;

  /// {fecha, hoy, resumen {salidas, carros}, salidas} del día que se mira.
  Map<String, dynamic>? datos;
  bool cargando = false;
  String? error;
  int _vez = 0;
  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> cargar([String? f]) async {
    if (f != null && f != fecha) {
      fecha = f;
      datos = null;
    }
    final mia = ++_vez;
    cargando = true;
    error = null;
    _avisar();
    try {
      var r = await _pedir(fecha);
      if (mia != _vez) return;
      if (hoy.isNotEmpty && aTexto(r['fecha']) == hoy && r.containsKey('hoy') && !aBool(r['hoy'])) {
        // Pasada la medianoche (como la bitácora con `hoy_es`): el «hoy» de la pantalla ya no lo es. Las salidas sin fecha
        // son las del día nuevo: quien volvía a mirar el hoy de antes pasa a él; quien fue a ese día con ‹ › o el
        // calendario lo sigue viendo, ya como «Ayer».
        final nuevo = await _pedir('');
        if (mia != _vez) return;
        if (aBool(nuevo['hoy']) && aTexto(nuevo['fecha']).compareTo(hoy) > 0) hoy = aTexto(nuevo['fecha']);
        if (f == null) r = nuevo;
      }
      datos = r;
      if (aTexto(r['fecha']).isNotEmpty) fecha = aTexto(r['fecha']);
      if (aBool(r['hoy'])) hoy = fecha;
    } on ApiError catch (e) {
      if (mia != _vez) return;
      error = _mensaje(e);
    }
    cargando = false;
    _avisar();
  }

  Future<Map<String, dynamic>> _pedir(String f) async =>
      exigirExito(await api.get('/mi-panel/checkin-diario/salidas', query: {if (f.isNotEmpty) 'fecha': f, 'vehiculo': '$vehiculo'}));

  String _diaPedido = '';

  /// Cada minuto con la pantalla a la vista: si se mira hoy y el reloj del teléfono ya pasó de día, se vuelve a pedir, una
  /// vez por cada día del teléfono (como la bitácora). Un día pasado no cambia a medianoche. Devuelve si pidió.
  bool revisarDia(DateTime ahora) {
    final local = isoDe(ahora);
    if (!esHoy || local.compareTo(hoy) <= 0 || local == _diaPedido) return false;
    _diaPedido = local;
    cargar();
    return true;
  }

  bool get esHoy => fecha.isEmpty || fecha == hoy;

  /// «›» solo hasta hoy: nunca un día que no ha llegado.
  bool get puedeAvanzar => hoy.isNotEmpty && fecha.isNotEmpty && fecha.compareTo(hoy) < 0;

  Future<void> moverDia(int dias) async {
    if (dias > 0 && !puedeAvanzar) return;
    var otro = moverIso(fecha.isEmpty ? hoy : fecha, dias);
    if (hoy.isNotEmpty && otro.compareTo(hoy) > 0) otro = hoy;
    if (otro == fecha) return;
    await cargar(otro);
  }

  Future<void> irA(DateTime d) {
    final f = isoDe(d);
    return cargar(hoy.isNotEmpty && f.compareTo(hoy) > 0 ? hoy : f);
  }

  void elegirVehiculo(int v) {
    if (v == vehiculo) return;
    vehiculo = v;
    datos = null;
    cargar();
  }

  List<Map<String, dynamic>> get salidas => aListaDeMapas(datos?['salidas']);
  Map<String, dynamic> get resumen => aMapa(datos?['resumen']);

  void cerrar() => _cerrado = true;
}
