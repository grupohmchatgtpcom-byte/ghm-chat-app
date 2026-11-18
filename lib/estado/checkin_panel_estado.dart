import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'control_diario_estado.dart';

// «Check-in de vehículos» de Mi panel (app 0.9.15, 31 oct 2026), como la página del chat web
// (`chat/checkin_diario_panel.blade.php`). Dos pestañas:
//  - «Check-ins»: por período (Hoy, Ayer, 7 y 30 días) y por carro, con los que faltan hoy, y el detalle con sus fotos;
//  - «Plantilla»: las preguntas, su tipo, sus opciones (y cuáles son un problema), si piden foto y si son obligatorias.
// Lo lee y lo guarda el MISMO `CheckinDiarioController` de la web, con el token (`mi-panel/checkin-diario/*`).
// Desde la 0.9.31 (9 nov 2026) es el «Control diario de vehículo»: con un servidor que lo tiene, [control] trae además
// «El día», «Avisos» y «Ranking» (`control_diario_estado.dart`).

/// Una pregunta de la plantilla mientras se edita (la web la guarda igual: `{id, texto, tipo, opciones, con_foto, obligatoria}`).
class PreguntaPlantilla {
  PreguntaPlantilla({this.id = 0, this.texto = '', this.tipo = 'opciones', List<({String t, bool mal})>? opciones, this.conFoto = true, this.obligatoria = true})
      : opciones = opciones ?? [(t: 'Bien', mal: false), (t: 'Mal', mal: true)];

  factory PreguntaPlantilla.fromJson(Map<String, dynamic> j) => PreguntaPlantilla(
        id: aInt(j['id']),
        texto: aTexto(j['texto']),
        tipo: aTexto(j['tipo']).isEmpty ? 'opciones' : aTexto(j['tipo']),
        opciones: [for (final o in aListaDeMapas(j['opciones'])) (t: aTexto(o['t']), mal: aBool(o['mal']))],
        conFoto: aBool(j['con_foto']),
        obligatoria: aBool(j['obligatoria']),
      );

  int id;
  String texto;
  String tipo;
  List<({String t, bool mal})> opciones;
  bool conFoto;
  bool obligatoria;

  PreguntaPlantilla copia() => PreguntaPlantilla(id: id, texto: texto, tipo: tipo, opciones: [...opciones], conFoto: conFoto, obligatoria: obligatoria);

  Map<String, dynamic> toJson() => {
        'id': id,
        'texto': texto.trim(),
        'tipo': tipo,
        'opciones': [for (final o in opciones) {'t': o.t, 'mal': o.mal}],
        'con_foto': conFoto || tipo == 'solo_foto',
        'obligatoria': tipo == 'solo_foto' ? true : obligatoria,
      };
}

class CheckinPanelEstado extends ChangeNotifier {
  CheckinPanelEstado(this.api);

  final Api api;

  /// El «Control diario de vehículo» (0.9.31): el día, los avisos y el ranking.
  late final ControlDiarioEstado control = ControlDiarioEstado(api);

  static const periodos = [('hoy', 'Hoy'), ('ayer', 'Ayer'), ('7', '7 días'), ('30', '30 días')];

  bool cargando = true;
  String? error;
  bool puedeEditar = false;
  List<({String clave, String nombre})> tipos = const [];
  int topePreguntas = 20;
  int topeOpciones = 12;
  List<Map<String, dynamic>> vehiculos = const [];
  String hoy = '';

  /// La plantilla como la guardó el servidor, y la que se está editando.
  List<PreguntaPlantilla> guardada = const [];
  List<PreguntaPlantilla> plantilla = [];
  bool sucia = false;
  bool guardando = false;

  String periodo = 'hoy';
  int vehiculo = 0;
  bool cargandoLista = false;
  String? errorLista;
  String desde = '';
  String hasta = '';
  List<Map<String, dynamic>> filas = const [];
  List<Map<String, dynamic>> faltanHoy = const [];
  int _vez = 0;

  bool _cerrado = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Con [inicio] ya leído no lo vuelve a pedir: la entrada del panel (`ControlDiarioEntrada`, 18 nov 2026) lo lee para
  /// elegir entre la bitácora del día y estas pestañas, y con un servidor de antes se lo pasa tal cual.
  Future<void> abrir({Map<String, dynamic>? inicio}) async {
    cargando = true;
    error = null;
    _avisar();
    try {
      leerInicio(inicio ?? await api.get('/mi-panel/checkin-diario/inicio'));
      cargando = false;
      _avisar();
      // Con el control diario se abre en «El día»; los check-ins se cargan igual, para su pestaña.
      await Future.wait([cargar(), if (control.hay) control.cargarDia()]);
    } on ApiError catch (e) {
      error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
      cargando = false;
      _avisar();
    }
  }

  @visibleForTesting
  void leerInicio(Map<String, dynamic> r) {
    puedeEditar = aBool(r['puede_editar']);
    tipos = [for (final t in aListaDeMapas(r['tipos'])) (clave: aTexto(t['clave']), nombre: aTexto(t['nombre']))];
    final topes = aMapa(r['topes']);
    if (aInt(topes['preguntas']) > 0) topePreguntas = aInt(topes['preguntas']);
    if (aInt(topes['opciones']) > 0) topeOpciones = aInt(topes['opciones']);
    vehiculos = aListaDeMapas(r['vehiculos']);
    hoy = aTexto(r['hoy']);
    guardada = aListaDeMapas(r['preguntas']).map(PreguntaPlantilla.fromJson).toList();
    plantilla = [for (final p in guardada) p.copia()];
    sucia = false;
    control.leerInicio(r);
  }

  /// La bitácora del día (app 0.9.43, 18 nov 2026) ya leyó el inicio y no quiere ninguna lista todavía: el historial, los
  /// avisos y el ranking los pide cada pantalla de «Más» cuando se abre.
  void usarInicio(Map<String, dynamic> r) {
    leerInicio(r);
    cargando = false;
    error = null;
    _avisar();
  }

  String nombreTipo(String clave) => tipos.firstWhere((t) => t.clave == clave, orElse: () => (clave: clave, nombre: clave)).nombre;

  // ── Los check-ins ──

  static String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// El rango del período, contado desde el «hoy» del servidor (la hora de Caracas, no la del teléfono).
  (String, String) rango() {
    final h = DateTime.tryParse(hoy) ?? DateTime.now();
    switch (periodo) {
      case 'ayer':
        final a = _iso(h.subtract(const Duration(days: 1)));
        return (a, a);
      case '7':
        return (_iso(h.subtract(const Duration(days: 6))), _iso(h));
      case '30':
        return (_iso(h.subtract(const Duration(days: 29))), _iso(h));
    }
    return (_iso(h), _iso(h));
  }

  void elegirPeriodo(String p) {
    if (p == periodo) return;
    periodo = p;
    cargar();
  }

  void elegirVehiculo(int v) {
    if (v == vehiculo) return;
    vehiculo = v;
    cargar();
  }

  Future<void> cargar() async {
    final vez = ++_vez;
    final (d, h) = rango();
    cargandoLista = true;
    errorLista = null;
    _avisar();
    try {
      final r = await api.get('/mi-panel/checkin-diario/datos', query: {'desde': d, 'hasta': h, 'vehiculo': '$vehiculo'});
      if (vez != _vez) return;
      leerDatos(r);
    } on ApiError catch (e) {
      if (vez != _vez) return;
      errorLista = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
    }
    cargandoLista = false;
    _avisar();
  }

  @visibleForTesting
  void leerDatos(Map<String, dynamic> r) {
    desde = aTexto(r['desde']);
    hasta = aTexto(r['hasta']);
    filas = aListaDeMapas(r['filas']);
    faltanHoy = aListaDeMapas(r['faltan_hoy']);
  }

  bool get incluyeHoy => hoy.isNotEmpty && desde.compareTo(hoy) <= 0 && hoy.compareTo(hasta) <= 0;
  int get totalHoy => vehiculo > 0 ? 1 : vehiculos.length;
  int get hechosHoy => (totalHoy - faltanHoy.length).clamp(0, totalHoy);

  /// «Hoy», «Ayer» o «viernes, 30 de octubre».
  String nombreDia(String f) {
    if (f == hoy) return 'Hoy';
    final h = DateTime.tryParse(hoy);
    if (h != null && f == _iso(h.subtract(const Duration(days: 1)))) return 'Ayer';
    final d = DateTime.tryParse(f);
    if (d == null) return f;
    const dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
    const meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    return '${dias[d.weekday - 1]}, ${d.day} de ${meses[d.month - 1]}';
  }

  Future<Map<String, dynamic>> detalle(int id) async => aMapa((await api.get('/mi-panel/checkin-diario/$id'))['checkin']);

  // ── La plantilla ──

  void marcarSucia() {
    sucia = true;
    _avisar();
  }

  void mover(int k, int paso) {
    final j = k + paso;
    if (j < 0 || j >= plantilla.length) return;
    final t = plantilla[k];
    plantilla[k] = plantilla[j];
    plantilla[j] = t;
    marcarSucia();
  }

  /// Una pregunta nueva al final (como la web: opciones Bien / Mal, con foto y obligatoria). Devuelve su sitio.
  int agregar() {
    plantilla.add(PreguntaPlantilla());
    marcarSucia();
    return plantilla.length - 1;
  }

  void quitar(int k) {
    plantilla.removeAt(k);
    marcarSucia();
  }

  /// Poner en su sitio la pregunta editada. Devuelve lo que falta, o null.
  String? fijar(int k, PreguntaPlantilla p) {
    p.texto = p.texto.trim();
    if (p.texto.isEmpty) return 'Escribe la pregunta.';
    if (p.tipo == 'opciones') {
      p.opciones = [for (final o in p.opciones) if (o.t.trim().isNotEmpty) (t: o.t.trim(), mal: o.mal)];
      if (p.opciones.length < 2) return 'Pon al menos dos opciones.';
    }
    if (p.tipo == 'solo_foto') {
      p.conFoto = true;
      p.obligatoria = true;
    }
    plantilla[k] = p;
    marcarSucia();
    return null;
  }

  void descartar() {
    plantilla = [for (final p in guardada) p.copia()];
    sucia = false;
    _avisar();
  }

  /// Guardar. Null si quedó; si no, el motivo.
  Future<String?> guardar() async {
    if (plantilla.any((p) => p.texto.trim().isEmpty)) return 'Hay una pregunta sin texto.';
    guardando = true;
    _avisar();
    try {
      final r = await api.postJson('/mi-panel/checkin-diario/plantilla', {'preguntas': [for (final p in plantilla) p.toJson()]});
      guardando = false;
      if (r['ok'] == false) {
        _avisar();
        return aTexto(r['msg']).isEmpty ? 'No se pudo guardar la plantilla.' : aTexto(r['msg']);
      }
      guardada = aListaDeMapas(r['preguntas']).map(PreguntaPlantilla.fromJson).toList();
      plantilla = [for (final p in guardada) p.copia()];
      sucia = false;
      _avisar();
      return null;
    } on ApiError catch (e) {
      guardando = false;
      _avisar();
      return e.sinRed ? '${e.avisoCorto}: no se guardó. Los cambios siguen aquí.' : e.mensaje;
    }
  }

  void cerrar() {
    _cerrado = true;
    control.cerrar();
  }
}
