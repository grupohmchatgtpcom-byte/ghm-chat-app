import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/egresos.dart';
import '../modelos/util.dart';

/// Lo que se respondió al decidir (`aprobar`/`rechazar`): el aviso y el egreso como quedó.
typedef DecisionEgreso = ({String msg, EstadoEgreso? egreso});

/// Aprueba el egreso [id], opcionalmente con una [nota] u observación. Lanza [ApiError] con el texto del servidor (403
/// sin permiso, 404 si ya no existe, 409 si ya se decidió o alguien se adelantó); lo que se sepa de cómo quedó va a
/// [EstadosEgresos] igual, para que las fichas lo vean.
Future<DecisionEgreso> aprobarEgreso(Api api, int id, {String nota = ''}) {
  final n = nota.trim();
  return _decidir(api, id, 'aprobar', n.isEmpty ? null : {'nota': n});
}

/// Rechaza el egreso [id] con su [motivo] (de 5 a 500 letras; más corto, 422).
Future<DecisionEgreso> rechazarEgreso(Api api, int id, String motivo) => _decidir(api, id, 'rechazar', {'motivo': motivo.trim()});

Future<DecisionEgreso> _decidir(Api api, int id, String accion, Map<String, String>? campos) async {
  try {
    final r = await api.post('/egresos/$id/$accion', campos);
    final e = r['egreso'] is Map<String, dynamic> ? EstadoEgreso.fromJson(r['egreso'] as Map<String, dynamic>) : null;
    if (e != null) EstadosEgresos.poner(id, e);
    exigirExito(r);
    final msg = aTexto(r['msg']).trim();
    return (msg: msg.isEmpty ? (accion == 'aprobar' ? 'Listo: quedó aprobado.' : 'Listo: quedó rechazado.') : msg, egreso: e);
  } on ApiError catch (err) {
    // Un 409 trae cómo quedó: lo decidió otra persona, y la ficha tiene que dejar de ofrecer los botones.
    final c = err.cuerpo;
    if (c != null && c['egreso'] is Map<String, dynamic>) EstadosEgresos.poner(id, EstadoEgreso.fromJson(c['egreso'] as Map<String, dynamic>));
    rethrow;
  }
}

/// El estado de HOY de las fichas de egreso del chat (`egresos/estados?ids=`): una petición para todas las que se ven, y
/// lo de hace menos de 45 segundos no se vuelve a pedir (`VIGENCIA` de `chat-egresos.js`). Lo que se decide en Mi panel o
/// en otra ficha se pone aquí y se ve en todas.
class EstadosEgresos {
  EstadosEgresos._();

  static final _frescos = <int, ({DateTime cuando, EstadoEgreso? e})>{};
  static final _pedidos = <int>{};
  static final _avisar = StreamController<void>.broadcast();
  static Timer? _espera;
  static Api? _api;
  static int _vivas = 0;

  static Stream<void> get cambios => _avisar.stream;

  /// Una ficha que pinta su estado empieza ([unir]) o se va ([soltar]). Sin ninguna a la vista, lo que esperaba pedirse se
  /// olvida: no queda una petición pendiente para nadie (ni un reloj vivo al cerrar el chat).
  static void unir() => _vivas++;

  static void soltar() {
    if (_vivas > 0) _vivas--;
    if (_vivas == 0) {
      _espera?.cancel();
      _pedidos.clear();
    }
  }

  /// Lo último que se sabe del egreso [id]; null si no se sabe todavía o si quien mira no lo puede ver.
  static EstadoEgreso? de(int id) => _frescos[id]?.e;

  static void poner(int id, EstadoEgreso e) {
    _frescos[id] = (cuando: DateTime.now(), e: e);
    _avisar.add(null);
  }

  static void pedir(Api api, int id, {bool forzar = false}) {
    if (id <= 0) return;
    final f = _frescos[id];
    if (!forzar && f != null && DateTime.now().difference(f.cuando) < const Duration(seconds: 45)) return;
    _api = api;
    _pedidos.add(id);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), _refrescar);
  }

  static Future<void> _refrescar() async {
    final api = _api;
    if (api == null || _pedidos.isEmpty) return;
    final ids = _pedidos.take(60).toList();
    _pedidos.removeAll(ids);
    if (_pedidos.isNotEmpty) _espera = Timer(const Duration(milliseconds: 300), _refrescar);
    try {
      final r = exigirExito(await api.get('/egresos/estados', query: {'ids': ids.join(',')}));
      final estados = aMapa(r['egresos']);
      final ahora = DateTime.now();
      // Los que no vienen no se pueden ver (o ya no existen): se recuerda que no, y no se pintan.
      for (final id in ids) {
        final e = estados['$id'];
        _frescos[id] = (cuando: ahora, e: e is Map<String, dynamic> ? EstadoEgreso.fromJson(e) : null);
      }
      _avisar.add(null);
    } on ApiError {
      // La ficha se queda como estaba; la próxima vez lo intenta otra vez.
    }
  }

  /// Para las pruebas: cada una empieza sin nada guardado.
  @visibleForTesting
  static void olvidar() {
    _frescos.clear();
    _pedidos.clear();
    _espera?.cancel();
    _vivas = 0;
  }
}

/// El estado de «Egresos por aprobar» de Mi panel: la vista (Por aprobar | Rechazados | Aprobados), lo que mandó el
/// servidor de cada una (para cambiar de pestaña sin esperar) y el buscador.
class EgresosEstado extends ChangeNotifier {
  EgresosEstado(this.api);

  final Api api;

  String vista = 'por_aprobar';
  String q = '';
  bool cargando = false;
  String? error;

  final _porVista = <String, DatosEgresos>{};
  bool _vivo = true;

  /// Lo de la vista elegida; null mientras no ha llegado nunca.
  DatosEgresos? get datos => _porVista[vista];

  /// Los números de las pestañas, de la última respuesta que llegó (todas los traen).
  ({int porAprobar, int rechazados})? cuantos;

  @override
  void dispose() {
    _vivo = false;
    super.dispose();
  }

  void _avisar() {
    if (_vivo) notifyListeners();
  }

  Future<void> cargar({bool silencio = false}) async {
    final v = vista;
    if (!silencio) {
      cargando = true;
      _avisar();
    }
    try {
      final d = DatosEgresos.fromJson(exigirExito(await api.get('/mi-panel/egresos', query: {'estado': v})));
      _porVista[v] = d;
      cuantos = (porAprobar: d.porAprobar, rechazados: d.rechazados);
      if (v == vista) error = null;
      // Lo que dice la lista también es lo que tienen que decir sus fichas en el chat.
      for (final e in d.egresos) {
        EstadosEgresos.poner(e.id, EstadoEgreso(aprobacion: e.aprobacion, texto: e.texto, puedeDecidir: e.puedeDecidir, esMio: e.esMio));
      }
    } on ApiError catch (e) {
      if (v == vista) error = e.sinRed ? '${e.avisoCorto}. Desliza hacia abajo para intentarlo otra vez.' : e.mensaje;
    } finally {
      if (v == vista) cargando = false;
      _avisar();
    }
  }

  /// Cambia de pestaña: lo que ya se tenía se ve al instante y se pide de nuevo en silencio.
  void verVista(String v) {
    if (vista == v || !vistasEgresos.contains(v)) return;
    vista = v;
    q = '';
    error = null;
    _avisar();
    cargar(silencio: _porVista.containsKey(v));
  }

  void buscar(String texto) {
    q = texto;
    _avisar();
  }

  Egreso? porId(int id) => datos?.egresos.where((e) => e.id == id).firstOrNull;

  /// Los de la vista que deja el buscador, en su orden.
  List<Egreso> get filtrados => filtrarEgresos(datos?.egresos ?? const [], q);

  /// Aprueba [id]: sale de «Por aprobar» al instante, y lo aprobado y lo rechazado se vuelven a pedir al abrirlos. Devuelve
  /// el aviso y el que sigue para decidir (con el buscador puesto), o lanza [ApiError].
  Future<({String msg, Egreso? siguiente})> aprobar(int id, {String nota = ''}) async {
    final sig = vista == 'por_aprobar' ? siguienteEgreso(filtrados, id) : null;
    try {
      await aprobarEgreso(api, id, nota: nota);
      _quitar(id, 'aprobado');
      return (msg: 'Aprobado el #$id${sig != null ? '. Va el siguiente.' : '.'}', siguiente: sig);
    } on ApiError catch (e) {
      // Ya no estaba por aprobar (409) o ya no existe (404): la lista se pone al día.
      if (e.status == 409 || e.status == 404) await cargar(silencio: true);
      rethrow;
    }
  }

  Future<String> rechazar(int id, String motivo) async {
    try {
      await rechazarEgreso(api, id, motivo);
      _quitar(id, 'rechazado');
      return 'Rechazado el #$id. Le avisamos a quien lo registró.';
    } on ApiError catch (e) {
      if (e.status == 409 || e.status == 404) await cargar(silencio: true);
      rethrow;
    }
  }

  void _quitar(int id, String quedo) {
    final d = _porVista['por_aprobar'];
    if (d != null) {
      final n = d.sinEl(id, quedo: quedo);
      _porVista['por_aprobar'] = n;
      cuantos = (porAprobar: n.porAprobar, rechazados: n.rechazados);
    }
    _porVista.remove('aprobado');
    _porVista.remove('rechazado');
    _avisar();
  }
}
