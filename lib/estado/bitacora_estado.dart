import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'checkin_panel_estado.dart';
import 'control_diario_estado.dart';

// «Control diario de vehículo» como LA BITÁCORA DEL DÍA (app 0.9.43, 18 nov 2026), como la web desde su rediseño
// (`chat/checkin_diario_panel.blade.php`, `App\Vehiculos\Diario\Bitacora::del`). El usuario la eligió entre tres
// estructuras porque es la más práctica: arriba lo que falta —carros sin chequeo, por lavar, averías abiertas y avisos por
// aprobar—, cada cosa a un toque de su pantalla, y debajo lo que pasó ese día en orden de hora, lo último primero.
//
// No cuenta nada por su cuenta: lo que falta y los eventos los arma el servidor (`GET mi-panel/checkin-diario/bitacora`),
// juntando `ControlDiario::dia`, `Lavado`, `Salida` y `Averia`. Aquí solo se decide cómo se pinta, como `pintarFalta` de la
// web: lo que falta HOY no es alarma (el día no ha terminado), y en rojo va solo lo que no se hizo un día pasado, el lavado
// vencido y la avería que no deja salir al carro.

/// El color de una pieza del panel, con los nombres de la web (`data-tono`, `.cv-ev.verde`…).
enum TonoControl { neutro, verde, ambar, rojo, gris, azul, cian }

/// Uno de los botones de «Falta hoy» (`boton()` de la web): la pantalla que abre (`chequeo`, `lavado`, `averias`,
/// `avisos`), su icono, el número (vacío = todo bien, ✓), lo que cuenta, el detalle de abajo, su color y lo que dice el
/// lector de pantalla.
class Pendiente {
  const Pendiente({
    required this.clave,
    required this.icono,
    required this.numero,
    required this.titulo,
    required this.detalle,
    required this.tono,
    required this.etiqueta,
  });

  final String clave;

  /// `reloj`, `alerta`, `check`, `luna`, `gota`, `llave` o `escudo`, como los `<symbol>` de la web.
  final String icono;
  final String numero;
  final String titulo;
  final String detalle;
  final TonoControl tono;
  final String etiqueta;
}

/// Los tipos de la bitácora, en el orden de sus chips (`TIPOS` de la web). «Lavados» cuenta también los empezados.
const tiposDeBitacora = [('chequeo', 'Chequeos'), ('salida', 'Salidas'), ('lavado', 'Lavados'), ('averia', 'Averías'), ('aviso', 'Avisos')];

/// AAAA-MM-DD de un día.
String isoDe(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Un día [dias] antes o después de [iso], contando días de calendario (no horas: un cambio de hora no se salta un día).
String moverIso(String iso, int dias) {
  final d = DateTime.tryParse(iso) ?? DateTime.now();
  return isoDe(DateTime(d.year, d.month, d.day + dias));
}

/// «3 carros», «1 carro».
String plural(int n, String uno, String varios) => '$n ${n == 1 ? uno : varios}';

const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

String _diaCorto(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_mesesCortos[d.month - 1]}';
}

class BitacoraEstado extends ChangeNotifier {
  BitacoraEstado(this.api, Map<String, dynamic> inicio) : panel = CheckinPanelEstado(api) {
    panel.usarInicio(inicio);
    hayLavado = aBool(inicio['lavado']);
    if (aInt(inicio['lavado_cada']) > 0) lavadoCada = aInt(inicio['lavado_cada']);
    haySalidas = aBool(inicio['salidas']);
    hayAverias = aBool(inicio['averias']);
    urgencias = _lista(inicio['urgencias']);
    estadosAveria = _lista(inicio['estados_averia']);
    hoy = aTexto(inicio['hoy']);
    fecha = hoy;
  }

  /// ¿Es un servidor con la bitácora? Su inicio trae `lavado` (aunque sea `false`: la tabla todavía no está). El de antes
  /// no la trae, y entonces se abre el panel de pestañas de siempre (`CheckinPanelPantalla`).
  static bool esBitacora(Map<String, dynamic> inicio) => inicio.containsKey('lavado');

  final Api api;

  /// El panel de siempre con el mismo inicio: la plantilla, los carros, quién aprueba y quién avisa, y el control del día
  /// (`control`). Las pantallas de «Más» y los avisos lo usan tal cual.
  final CheckinPanelEstado panel;

  ControlDiarioEstado get control => panel.control;

  /// Lo que el servidor tiene instalado: sin su tabla, esa parte no se ofrece (`Lavado::hayTabla()`…).
  bool hayLavado = false;
  bool haySalidas = false;
  bool hayAverias = false;
  int lavadoCada = 10;
  List<({String clave, String nombre})> urgencias = const [];
  List<({String clave, String nombre})> estadosAveria = const [];

  /// La fecha de hoy del servidor (la de Caracas, no la del teléfono) y el día que se mira.
  String hoy = '';
  String fecha = '';

  /// Lo que devolvió la bitácora de [fecha]: fecha, hoy, habil, falta, eventos y cuenta.
  Map<String, dynamic>? datos;
  bool cargando = false;
  String? error;
  int _vez = 0;
  bool _cerrado = false;

  /// Qué se ve de la bitácora: `todo` o uno de [tiposDeBitacora].
  String filtro = 'todo';

  static List<({String clave, String nombre})> _lista(dynamic v) => [
        for (final m in aListaDeMapas(v))
          if (aTexto(m['clave']).isNotEmpty) (clave: aTexto(m['clave']), nombre: aTexto(m['nombre'])),
      ];

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Pide la bitácora de [f] (o vuelve a pedir la del día que se mira). Otro día no se enseña debajo de la fecha nueva: se
  /// vacía.
  Future<void> cargar([String? f]) async {
    if (f != null && f != fecha) {
      fecha = f;
      datos = null;
    }
    final mia = ++_vez;
    final query = {if (fecha.isNotEmpty) 'fecha': fecha};
    if (datos == null) {
      final cache = await api.leerCache('/mi-panel/checkin-diario/bitacora', query: query.isEmpty ? null : query) ??
          (fecha == hoy && fecha.isNotEmpty ? await api.leerCache('/mi-panel/checkin-diario/bitacora') : null);
      if (cache != null && mia == _vez && datos == null) {
        datos = cache;
        if (aTexto(cache['fecha']).isNotEmpty) fecha = aTexto(cache['fecha']);
        if (aBool(cache['hoy'])) hoy = fecha;
        if (filtro != 'todo' && cuentaDe(filtro) == 0) filtro = 'todo';
        _avisar();
      }
    }
    cargando = true;
    error = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/checkin-diario/bitacora', query: query));
      if (mia != _vez) return;
      if (_cambioDeDia(aTexto(r['hoy_es']), volviendo: f == null) && !_cerrado) {
        // Se volvía a mirar el hoy de antes y ya no es hoy: lo que llegó es de ese día. Se pasa al nuevo.
        await cargar(hoy);
        return;
      }
      datos = r;
      if (aTexto(r['fecha']).isNotEmpty) fecha = aTexto(r['fecha']);
      if (aBool(r['hoy'])) hoy = fecha;
      if (filtro != 'todo' && cuentaDe(filtro) == 0) filtro = 'todo';
    } on ApiError catch (e) {
      if (mia != _vez) return;
      if (datos == null || !e.sinRed) {
        error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje;
      }
    }
    cargando = false;
    _avisar();
  }

  /// Pasada la medianoche con el panel abierto, «hoy» cambia: el servidor lo dice en `hoy_es` (18 nov 2026, como la web;
  /// uno de antes no lo trae, y todo sigue como estaba). El hoy nuevo vale para todo el panel —el ranking y el historial
  /// cuentan sus días desde ahí—. Devuelve si hay que pasar al día nuevo: al VOLVER a pedir el hoy de antes (al recargar,
  /// al volver a la pantalla, cada minuto). Quien fue a ese día con ‹ › o el calendario lo ve, ya como «Ayer».
  bool _cambioDeDia(String hoyEs, {required bool volviendo}) {
    if (hoyEs.isEmpty || hoyEs.compareTo(hoy) <= 0) return false;
    final era = hoy;
    hoy = hoyEs;
    panel.hoy = hoyEs;
    control.hoy = hoyEs;
    return volviendo && era.isNotEmpty && fecha == era;
  }

  /// El día del teléfono con el que ya se preguntó si cambió el día (`S.diaPedido` de la web).
  String _diaPedido = '';

  /// Una vez por minuto, con la portada a la vista (el `setInterval` de la web): si el reloj del teléfono ya pasó de día
  /// —va más allá del «hoy» del servidor—, se vuelve a pedir la bitácora, una sola vez por cada día del teléfono. Qué día
  /// es lo dice el servidor (`hoy_es`): un teléfono adelantado no cambia nada. Devuelve si la pidió.
  bool revisarDia(DateTime ahora) {
    final local = isoDe(ahora);
    if (local.compareTo(hoy) <= 0 || local == _diaPedido) return false;
    _diaPedido = local;
    cargar();
    return true;
  }

  bool get esHoy => fecha.isEmpty || fecha == hoy;

  /// «›» solo hasta hoy: nunca un día que no ha llegado (el servidor tampoco lo da).
  bool get puedeAvanzar => hoy.isNotEmpty && fecha.isNotEmpty && fecha.compareTo(hoy) < 0;

  Future<void> moverDia(int dias) async {
    if (dias > 0 && !puedeAvanzar) return;
    var otro = moverIso(fecha.isEmpty ? hoy : fecha, dias);
    if (hoy.isNotEmpty && otro.compareTo(hoy) > 0) otro = hoy;
    if (otro == fecha) return;
    await cargar(otro);
  }

  /// El día elegido en el calendario; uno que no ha llegado se queda en hoy.
  Future<void> irA(DateTime d) {
    final f = isoDe(d);
    return cargar(hoy.isNotEmpty && f.compareTo(hoy) > 0 ? hoy : f);
  }

  // ── Lo que falta ───────────────────────────────────────────

  bool get habil => aBool(datos?['habil']);
  bool get diaDeHoy => aBool(datos?['hoy']);
  Map<String, dynamic> get falta => aMapa(datos?['falta']);

  /// Los botones de «Falta hoy», como `pintarFalta` de la web: el chequeo, el lavado (si hay), las averías (si hay) y los
  /// avisos. Hoy el chequeo que falta va en azul (todavía se puede hacer); un día pasado, en rojo.
  List<Pendiente> get pendientes {
    if (datos == null) return const [];
    final out = <Pendiente>[];
    final c = aMapa(falta['chequeo']);
    final sin = aInt(c['sin']), hechos = aInt(c['hechos']), total = aInt(c['total']);
    final conAviso = aInt(c['avisos']), justificados = aInt(c['justificados']);
    if (!habil) {
      out.add(const Pendiente(
          clave: 'chequeo', icono: 'luna', numero: '—', titulo: 'Domingo', detalle: 'No lleva chequeo', tono: TonoControl.gris, etiqueta: 'Chequeo: domingo, no lleva control'));
    } else if (total == 0) {
      out.add(Pendiente(
          clave: 'chequeo',
          icono: 'reloj',
          numero: '—',
          titulo: 'Sin control',
          detalle: 'Empezó el ${_diaCorto(control.desde)}',
          tono: TonoControl.gris,
          etiqueta: 'Chequeo: ese día no había control'));
    } else if (sin == 0 && conAviso > 0) {
      // Sin chequeo pendiente, pero con avisos de «no se le pudo hacer» por aprobar: todavía no está al día.
      out.add(Pendiente(
          clave: 'chequeo',
          icono: 'alerta',
          numero: '$conAviso',
          titulo: conAviso == 1 ? 'carro con aviso' : 'carros con aviso',
          detalle: '$hechos de $total hechos · ${conAviso == 1 ? 'falta aprobarlo' : 'falta aprobarlos'}',
          tono: TonoControl.ambar,
          etiqueta: 'Chequeo: ${plural(conAviso, 'carro con aviso', 'carros con aviso')} por aprobar'));
    } else if (sin == 0) {
      // «Todos con chequeo» solo si de verdad lo tienen todos: con justificados, el día está al día pero no todos lo hicieron.
      out.add(justificados > 0
          ? Pendiente(
              clave: 'chequeo',
              icono: 'check',
              numero: '',
              titulo: 'Chequeo al día',
              detalle: '$hechos hechos · ${plural(justificados, 'justificado', 'justificados')}',
              tono: TonoControl.verde,
              etiqueta: 'Chequeo: nada pendiente')
          : Pendiente(
              clave: 'chequeo',
              icono: 'check',
              numero: '',
              titulo: 'Todos con chequeo',
              detalle: '$hechos de $total',
              tono: TonoControl.verde,
              etiqueta: 'Chequeo: todos los carros lo tienen'));
    } else {
      out.add(Pendiente(
          clave: 'chequeo',
          icono: diaDeHoy ? 'reloj' : 'alerta',
          numero: '$sin',
          titulo: diaDeHoy ? (sin == 1 ? 'carro sin chequeo' : 'carros sin chequeo') : (sin == 1 ? 'no se hizo' : 'no se hicieron'),
          detalle: '$hechos de $total hechos${conAviso > 0 ? ' · $conAviso con aviso' : ''}',
          tono: diaDeHoy ? TonoControl.azul : TonoControl.rojo,
          etiqueta: 'Chequeo: $sin sin hacer de $total'));
    }
    // El lavado es lo de ahora, sea cual sea el día que se mira (`Lavado::vehiculos`).
    final l = falta['lavado'];
    if (hayLavado && l is Map<String, dynamic>) {
      final porLavar = aInt(l['por_lavar']), vencidos = aInt(l['vencidos']), enCurso = aInt(l['en_curso']), pronto = aInt(l['pronto']);
      out.add(porLavar > 0
          ? Pendiente(
              clave: 'lavado',
              icono: 'gota',
              numero: '$porLavar',
              titulo: 'por lavar',
              detalle: '${vencidos > 0 ? plural(vencidos, 'vencido', 'vencidos') : 'le toca hoy'}${enCurso > 0 ? ' · $enCurso lavándose' : ''}',
              tono: vencidos > 0 ? TonoControl.rojo : TonoControl.ambar,
              etiqueta: 'Lavado: $porLavar por lavar')
          : Pendiente(
              clave: 'lavado',
              icono: 'gota',
              numero: '',
              titulo: 'Lavados al día',
              detalle: enCurso > 0 ? '$enCurso lavándose' : (pronto > 0 ? '$pronto le toca pronto' : plural(aInt(l['total']), 'carro', 'carros')),
              tono: TonoControl.verde,
              etiqueta: 'Lavado: todos al día'));
    }
    // Las averías abiertas: en rojo si alguna no deja salir al carro, en ámbar si hay urgentes.
    final av = falta['averias'];
    if (hayAverias && av is Map<String, dynamic>) {
      final t = aInt(av['total']), parado = aInt(av['parado']), urgente = aInt(av['urgente']);
      out.add(t > 0
          ? Pendiente(
              clave: 'averias',
              icono: 'llave',
              numero: '$t',
              titulo: t == 1 ? 'avería abierta' : 'averías abiertas',
              detalle: parado > 0 ? plural(parado, 'no debe salir', 'no deben salir') : (urgente > 0 ? plural(urgente, 'urgente', 'urgentes') : 'Pueden esperar'),
              tono: parado > 0 ? TonoControl.rojo : (urgente > 0 ? TonoControl.ambar : TonoControl.azul),
              etiqueta: plural(t, 'avería abierta', 'averías abiertas'))
          : const Pendiente(
              clave: 'averias', icono: 'llave', numero: '', titulo: 'Sin averías', detalle: 'Ninguna abierta', tono: TonoControl.verde, etiqueta: 'Ninguna avería abierta'));
    }
    final a = aInt(falta['avisos']);
    out.add(a > 0
        ? Pendiente(
            clave: 'avisos',
            icono: 'alerta',
            numero: '$a',
            titulo: a == 1 ? 'aviso por aprobar' : 'avisos por aprobar',
            detalle: control.puedeAprobar ? 'Toca para revisarlos' : 'Los aprueba Control de vehículos',
            tono: TonoControl.ambar,
            etiqueta: plural(a, 'aviso por aprobar', 'avisos por aprobar'))
        : const Pendiente(
            clave: 'avisos', icono: 'escudo', numero: '0', titulo: 'avisos por aprobar', detalle: 'Ninguno pendiente', tono: TonoControl.gris, etiqueta: 'Ningún aviso por aprobar'));
    return out;
  }

  // ── Lo que pasó ────────────────────────────────────────────

  /// Los tipos de evento que esta app sabe pintar y abrir.
  static const tiposConocidos = {'chequeo', 'salida', 'lavado', 'lavando', 'averia', 'aviso'};

  /// Los eventos del día, ya en orden (lo último primero): así los manda el servidor. Uno de un tipo que esta app no conoce
  /// (lo que el servidor sume después) se queda fuera: no se pinta, no se cuenta y no tiene chip.
  List<Map<String, dynamic>> get eventos => [
        for (final e in aListaDeMapas(datos?['eventos']))
          if (tiposConocidos.contains(aTexto(e['tipo']))) e,
      ];

  /// Cuántos hay de un tipo («Lavados» cuenta los empezados), contados de [eventos] y no de la `cuenta` del servidor, que
  /// contaría también los que aquí no se enseñan.
  int cuentaDe(String tipo) => eventos.where((e) => tipoDe(e) == tipo).length;

  /// Los chips del filtro: «Todo» y cada tipo que tiene algo ese día. Con un solo tipo no hacen falta (`cv_filtro` oculto).
  List<({String clave, String nombre, int n})> get chips {
    final hay = [
      for (final (k, nombre) in tiposDeBitacora)
        if (cuentaDe(k) > 0) (clave: k, nombre: nombre, n: cuentaDe(k)),
    ];
    return hay.length < 2 ? const [] : [(clave: 'todo', nombre: 'Todo', n: 0), ...hay];
  }

  /// El tipo de un evento para el filtro: el lavado empezado es un lavado.
  static String tipoDe(Map<String, dynamic> e) => aTexto(e['tipo']) == 'lavando' ? 'lavado' : aTexto(e['tipo']);

  List<Map<String, dynamic>> get eventosFiltrados => filtro == 'todo' ? eventos : [for (final e in eventos) if (tipoDe(e) == filtro) e];

  void elegirFiltro(String f) {
    if (f == filtro) return;
    filtro = f;
    _avisar();
  }

  /// El nombre de un estado de avería («En revisión»), el del servidor si lo mandó en el inicio.
  String nombreDeEstado(String clave) {
    for (final e in estadosAveria) {
      if (e.clave == clave && e.nombre.isNotEmpty) return e.nombre;
    }
    return switch (clave) {
      'reportada' => 'Reportada',
      'en_revision' => 'En revisión',
      'reparada' => 'Reparada',
      'descartada' => 'Descartada',
      _ => clave,
    };
  }

  void cerrar() {
    _cerrado = true;
    panel.cerrar();
  }
}
