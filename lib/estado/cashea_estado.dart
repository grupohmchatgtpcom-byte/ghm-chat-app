import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/montos.dart';
import '../modelos/util.dart';

// «Cashea» de Mi panel (app 0.9.8, 29 oct 2026), como la página del teléfono de la web (`chat/cashea.blade.php`): lo
// que Cashea le debe al grupo semana por semana, lo vendido con Cashea y los pagos que va haciendo. Lo que se pinta es
// lo del módulo, sin cuentas propias: `mi-panel/cashea/datos`, `facturas`, `pagos` y `tasa` son los MISMOS métodos de
// `CasheaController` con el token, y el pago se guarda con su `registrarPago`, que lo valida entero (semanas, suma,
// repetidos): aquí solo se guía, con los mismos mensajes que la web.
//
// Lo que debe Cashea es del GRUPO o, con una tienda elegida, de esa tienda: lo financiado exacto y lo pagado estimado
// (`estimado` en `datos` y en cada pago, `App\Cashea\Cuenta::cuotas`). Lo vendido sigue todos los filtros (`Ventas`).
// Registrar un pago va siempre contra el saldo del grupo, porque Cashea paga todo junto.

/// Un saldo hasta esta cifra, en dólares, es cero (`Semana::SALDO_CERO`).
const czCero = 0.005;

const czMeses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/// Los periodos de la pantalla, en el orden de la web (`Filtros::PERIODOS`), con su nombre.
const czPeriodos = [('dia', 'Día'), ('semana', 'Semana'), ('mes', 'Mes'), ('anio', 'Año'), ('rango', 'Rango'), ('todo', 'Todo')];

// ── Formatos, como los de la página (`Intl.NumberFormat('es-VE')`) ──

String _miles(String entero) => entero.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// «1.234,56» con [dec] decimales, sin signo.
String czNumero(num n, [int dec = 2]) {
  final p = n.abs().toStringAsFixed(dec).split('.');
  final entero = _miles(p[0]);
  return dec == 0 ? entero : '$entero,${p[1]}';
}

/// «$1.234,56», y «−$1,00» cuando es negativo (una semana pagada de más), como `usd()` de la web.
String czUsd(dynamic v) {
  final n = aNum(v);
  return '${n < -czCero ? '−' : ''}\$${czNumero(n)}';
}

/// «Bs 1.234,56».
String czBs(dynamic v) => 'Bs ${czNumero(aNum(v))}';

/// La tasa con 2 decimales si no tiene más, y con 4 si los tiene («36,5957»).
String czTasa(dynamic v) {
  final t = aNum(v);
  final dec = (t * 100 - (t * 100).round()).abs() < 1e-6 ? 2 : 4;
  return czNumero(t, dec);
}

/// El eje de la gráfica: «$950», «$12 mil», «$1,5 M».
String czCompacto(num v) {
  if (v.abs() >= 1e6) return '\$${czNumero(v / 1e6).replaceFirst(RegExp(r',00$'), '')} M';
  if (v.abs() >= 1e4) return '\$${czNumero(v / 1e3, 0)} mil';
  return '\$${czNumero(v.round(), 0)}';
}

/// «3 facturas», «1 semana».
String czPlural(num n, String uno, String varios) => '${czNumero(n, 0)} ${n == 1 ? uno : varios}';

/// El porcentaje de [a] en [b], con un decimal (0 si [b] es 0).
double czPct(num a, num b) => b > czCero ? (a / b * 1000).round() / 10 : 0;

/// «12,5 %», «50 %».
String czPctTxt(double p) => '${p == p.roundToDouble() ? p.round() : p}'.replaceFirst('.', ',') + ' %';

/// El % de la inicial de una factura: el resto de lo que financia Cashea, y los dos suman 100 (`pctInicial` de la web).
double czPctInicial(Map<String, dynamic> f) => aNum(f['total']) > 0 ? r2(100 - aNum(f['porcentaje'])) : 0;

/// «26 oct» (y el año si no es el de [hoy]) de una fecha `YYYY-MM-DD…`.
String czFechaCorta(String ymd, String hoy) {
  final p = ymd.length >= 10 ? ymd.substring(0, 10).split('-') : const <String>[];
  if (p.length != 3) return '';
  final mes = int.tryParse(p[1]) ?? 0;
  if (mes < 1 || mes > 12) return '';
  final t = '${int.tryParse(p[2]) ?? 0} ${czMeses[mes - 1]}';
  return hoy.length >= 4 && p[0] == hoy.substring(0, 4) ? t : '$t ${p[0]}';
}

/// «3:10 p. m.» de una fecha con hora (`2026-10-28 15:10:00`); vacío si no la trae.
String czHora(String ts) {
  final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(ts.length > 11 ? ts.substring(11) : '');
  if (m == null) return '';
  final h = int.parse(m.group(1)!);
  return '${h % 12 == 0 ? 12 : h % 12}:${m.group(2)} ${h < 12 ? 'a. m.' : 'p. m.'}';
}

String _iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// La fecha de hoy del teléfono, `YYYY-MM-DD` (solo mientras no llega la del servidor).
String czHoyDelTelefono() => _iso(DateTime.now());

DateTime? czDia(String ymd) {
  final p = ymd.length >= 10 ? ymd.substring(0, 10).split('-') : const <String>[];
  if (p.length != 3) return null;
  final a = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  return a == null || m == null || d == null ? null : DateTime(a, m, d, 12);
}

/// El lunes de la semana de una fecha `YYYY-MM-DD`.
String czLunesDe(String ymd) {
  final d = czDia(ymd);
  return d == null ? '' : _iso(d.subtract(Duration(days: d.weekday - 1)));
}

/// «26 oct al 1 nov», «16 al 22 nov» (`Semana::etiqueta`), para una semana que la respuesta no trae.
String czEtiquetaSemana(String lunes) {
  final d = czDia(lunes);
  if (d == null) return lunes;
  final f = d.add(const Duration(days: 6));
  return '${d.day}${d.month == f.month ? '' : ' ${czMeses[d.month - 1]}'} al ${f.day} ${czMeses[f.month - 1]}';
}

/// «26/10/2026» de `YYYY-MM-DD`.
String czFechaLarga(String ymd) {
  final p = ymd.length >= 10 ? ymd.substring(0, 10).split('-') : const <String>[];
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : ymd;
}

/// El tope del eje de la gráfica: 1, 2, 2,5, 5 o 10 por su potencia de 10 (`escalaBonita` de la web).
double czEscalaBonita(double max) {
  if (max <= czCero) return 100;
  final e = _potencia10(max);
  final m = max / e;
  final paso = m <= 1
      ? 1.0
      : m <= 2
          ? 2.0
          : m <= 2.5
              ? 2.5
              : m <= 5
                  ? 5.0
                  : 10.0;
  return paso * e;
}

/// 10 elevado al orden de magnitud de [v] (`10 ** floor(log10(v))`), con potencias exactas.
double _potencia10(double v) {
  var p = 1.0;
  while (p * 10 <= v) {
    p *= 10;
  }
  while (p > v && p > 1e-6) {
    p /= 10;
  }
  return p;
}

// ── Los montos que se teclean (como una caja registradora: los dígitos entran por los céntimos) ──

/// Los dígitos de lo tecleado como un entero en la unidad más chica: «1.234,56» con 2 decimales son 123456. Hasta 15
/// dígitos, como la web.
int czDigitos(String texto) {
  final d = texto.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (d.isEmpty) return 0;
  return int.tryParse(d.length > 15 ? d.substring(0, 15) : d) ?? 0;
}

/// Lo que se ve en el campo: «1.234,56»; vacío si es 0.
String czDeEnteros(int valor, int dec) {
  if (valor <= 0) return '';
  final s = valor.toString().padLeft(dec + 1, '0');
  final entero = _miles(s.substring(0, s.length - dec));
  return dec == 0 ? entero : '$entero,${s.substring(s.length - dec)}';
}

/// Como lo lee `num_uf()` del servidor: sin miles y con el decimal de la sesión (`decimal` del inicio). Un «36.5957»
/// con miles «.» serían 365.957: por eso viaja como texto y armado desde los enteros, sin pasar por un `double`.
String textoServidor(int valor, int dec, String decimal) {
  final s = valor.abs().toString().padLeft(dec + 1, '0');
  final signo = valor < 0 ? '-' : '';
  if (dec == 0) return '$signo$s';
  return '$signo${s.substring(0, s.length - dec)}${decimal.isEmpty ? ',' : decimal}${s.substring(s.length - dec)}';
}

/// Céntimos de un monto en dólares que manda el servidor.
int czCentimos(dynamic v) => (aNum(v) * 100).round();

// ── Errores ──

/// El texto de un error para la pantalla. El `message` suelto de Laravel viene en inglés («Unauthorized action.»): se
/// dice el del código, como `porCodigo` de la web. Un 422 de validación trae sus `errors`: el primero.
String czError(ApiError e, {bool pago = false}) {
  if (e.sinRed) return '${e.avisoCorto}: revisa la señal y vuelve a intentar.';
  final errores = e.cuerpo?['errors'];
  if (errores is Map) {
    for (final v in errores.values) {
      if (v is List && v.isNotEmpty && '${v.first}'.isNotEmpty) return '${v.first}';
    }
  }
  if (e.status == 403) return pago ? 'Tu rol no puede registrar pagos de Cashea.' : 'Tu rol no tiene el módulo Cashea.';
  if (e.status == 404) return 'Eso ya no existe.';
  if (e.status == 413) return 'El soporte pesa demasiado: prueba con una foto o un PDF más liviano.';
  if (e.status >= 500) return 'El servidor dio un error. Prueba otra vez.';
  return e.mensaje.isEmpty ? 'No se pudo.' : e.mensaje;
}

/// Pide el número del botón amarillo de Mi panel: `{total, vencido, vencido_semanas}`. Null sin señal: el botón se
/// queda sin número, nunca con un 0 falso.
Future<({double total, double vencido, int semanas})?> pedirResumenCashea(Api api) async {
  try {
    final r = exigirExito(await api.get('/mi-panel/cashea/resumen'));
    if (!r.containsKey('total')) return null;
    return (total: aNum(r['total']), vencido: aNum(r['vencido']), semanas: aInt(r['vencido_semanas']));
  } on ApiError {
    return null;
  }
}

/// Las pestañas de la página, en su orden.
enum PestanaCashea { resumen, semanas, facturas, pagos }

/// Todo lo de la página: el inicio, los filtros, lo que pinta cada pestaña y cuándo se vuelve a pedir.
class CasheaEstado extends ChangeNotifier {
  CasheaEstado(this.api);

  final Api api;

  // ── El inicio (lo que la web mete en su HTML) ──
  bool iniciado = false;
  String? errorInicio;
  List<({int id, String nombre})> ubicaciones = const [];
  bool puedePagar = false;
  String decimal = ',';
  String hoy = czHoyDelTelefono();

  // ── Los filtros (`Filtros::desdeRequest`) ──
  String periodo = 'mes';
  String ref = '';
  String desde = '';
  String hasta = '';
  String semana = '';

  /// Las tiendas elegidas (11 nov 2026, como el selector múltiple de la web): vacía = todas, y entonces la deuda es la
  /// del grupo. Con una o varias, la deuda es la de ellas juntas, con lo pagado estimado (`Filtros::estimado`). Van en el
  /// orden de [ubicaciones], no en el que se marcaron: así el nombre que se enseña no cambia según cómo se tocó.
  List<int> elegidas = const [];
  String q = '';

  // ── Lo que pinta: la deuda, el periodo, las semanas, lo vendido y lo pagado ──
  Map<String, dynamic>? datos;

  /// La tienda de lo que hay en [datos]; vacía si es del grupo. Se apunta al pedirlo, no se lee del filtro: al cambiar
  /// de tienda, lo de antes sigue pintado hasta que llega lo nuevo, y llevaría el nombre de la otra.
  String tiendaDeDatos = '';

  /// Cuántas tiendas se eligieron para lo que hay en [datos] (0 = el grupo), apuntado igual que [tiendaDeDatos]: con
  /// varias, las notas dicen «cada tienda» en vez de «esta tienda».
  int tiendasDeDatos = 0;
  String? errorDatos;
  bool cargandoDatos = false;
  DateTime? ultimaCarga;
  int _vezDatos = 0;

  PestanaCashea pestana = PestanaCashea.resumen;

  // ── Facturas, de 50 en 50 ──
  List<Map<String, dynamic>> facturas = [];
  int facTotal = 0;
  int facPagina = 0;
  int facPorPagina = 50;
  bool facSucia = true;
  bool cargandoFac = false;
  bool cargandoMasFac = false;
  String? errorFac;
  int _vezFac = 0;

  // ── Pagos ──
  List<Map<String, dynamic>> pagos = [];
  bool pagSucia = true;
  bool cargandoPag = false;
  String? errorPag;
  int _vezPag = 0;

  /// Lo que se avisa abajo (un fallo con algo ya pintado: no se vacía la pantalla por él).
  void Function(String texto)? alAvisar;

  bool _cerrado = false;

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// Los filtros como los manda la web (`qs()`): el PDF y el Excel salen con los mismos. Una tienda va como
  /// `ubicacion=4`, que es lo que entienden todos los servidores; varias, como lista (`ubicacion[0]=4&ubicacion[1]=5`):
  /// `Filtros::ubicaciones` lee las dos formas.
  Map<String, String> query([Map<String, String> extra = const {}]) => {
        'periodo': periodo,
        'ref': ref.isEmpty ? hoy : ref,
        if (periodo == 'rango' && desde.isNotEmpty) 'desde': desde,
        if (periodo == 'rango' && hasta.isNotEmpty) 'hasta': hasta,
        if (semana.isNotEmpty) 'semana': semana,
        if (elegidas.length == 1) 'ubicacion': '${elegidas.single}',
        if (elegidas.length > 1)
          for (var i = 0; i < elegidas.length; i++) 'ubicacion[$i]': '${elegidas[i]}',
        if (q.isNotEmpty) 'q': q,
        ...extra,
      };

  Map<String, dynamic> get deuda => aMapa(datos?['deuda']);
  Map<String, dynamic> get periodoInfo => aMapa(datos?['periodo']);
  List<Map<String, dynamic>> get semanas => aListaDeMapas(datos?['semanas']);
  Map<String, dynamic> get ventas => aMapa(datos?['ventas']);
  Map<String, dynamic> get cuenta => aMapa(datos?['cuenta']);

  /// En «Día», los siete días de su semana (`Ventas::diasDeLaSemana`). En los demás periodos no viene.
  List<Map<String, dynamic>> get diasSemana => aListaDeMapas(datos?['dias_semana']);

  /// Lo que hay en [datos] es de una tienda: lo financiado es exacto y lo pagado, estimado (`Filtros::estimado`).
  bool get estimado => aBool(datos?['estimado']);

  /// Con más tiendas elegidas, el nombre dice cuántas en vez de nombrarlas (`MAX_NOMBRES` de `cashea.js`).
  static const maxNombres = 3;

  /// De qué tiendas es lo que se ve: «GHM CENTRO», «GHM CENTRO y GHM ESTE», «A, B y C» o, con más de [maxNombres],
  /// «4 tiendas». Vacío con «Todas», y también si ninguna de las elegidas está en la lista (la pantalla dice «esta
  /// tienda»). Una que ya no sale en la lista se cuenta pero no se nombra, como `ubicacionesPropias` en el servidor.
  String get nombreUbicacion {
    final nombres = [
      for (final u in ubicaciones)
        if (elegidas.contains(u.id)) u.nombre,
    ];
    if (elegidas.length > maxNombres || (elegidas.length > 1 && nombres.length < elegidas.length)) {
      return czPlural(elegidas.length, 'tienda', 'tiendas');
    }
    if (nombres.length <= 1) return nombres.isEmpty ? '' : nombres.single;
    return '${nombres.sublist(0, nombres.length - 1).join(', ')} y ${nombres.last}';
  }

  /// La etiqueta de una semana («19 al 25 oct»): la de la respuesta, o armada aquí si no la trae.
  String etiquetaDe(String lunes) {
    for (final s in semanas) {
      if (aTexto(s['lunes']) == lunes) return aTexto(s['etiqueta']);
    }
    return czEtiquetaSemana(lunes);
  }

  String? get anterior => _textoONulo(periodoInfo['anterior']);
  String? get siguiente => _textoONulo(periodoInfo['siguiente']);

  /// Las flechas: solo en Día, Semana, Mes y Año.
  bool get seMueve => anterior != null || siguiente != null;

  /// Un periodo que empieza después de hoy no tiene nada todavía.
  bool get puedeSiguiente {
    final s = siguiente;
    return s != null && s.compareTo(hoy) <= 0;
  }

  static String? _textoONulo(dynamic v) {
    final t = aTexto(v).trim();
    return t.isEmpty ? null : t;
  }

  /// Abre la página: el inicio y, detrás, lo de los filtros.
  Future<void> abrir() async {
    errorInicio = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/cashea/inicio'));
      ubicaciones = [
        for (final u in aListaDeMapas(r['ubicaciones']))
          if (aInt(u['id']) > 0) (id: aInt(u['id']), nombre: aTexto(u['nombre']).trim()),
      ];
      puedePagar = aBool(r['puede_pagar']);
      final dec = aTexto(r['decimal']).trim();
      decimal = dec.isEmpty ? ',' : dec;
      final h = aTexto(r['hoy']).trim();
      if (czDia(h) != null) hoy = h.substring(0, 10);
      if (ref.isEmpty) ref = hoy;
      // Con una sola tienda (o ninguna) no hay selector: la web la deja en «Todas».
      if (ubicaciones.length <= 1) elegidas = const [];
      iniciado = true;
    } on ApiError catch (e) {
      errorInicio = czError(e);
      _avisar();
      return;
    }
    _avisar();
    await cargarDatos();
  }

  /// Lo que pinta la página para estos filtros. Con algo ya pintado, un fallo no la vacía: solo se avisa.
  Future<void> cargarDatos({bool silencio = false}) async {
    final vez = ++_vezDatos;
    final tienda = nombreUbicacion;
    final cuantas = elegidas.length;
    cargandoDatos = true;
    _avisar();
    try {
      final d = exigirExito(await api.get('/mi-panel/cashea/datos', query: query()));
      if (vez != _vezDatos || _cerrado) return;
      datos = d;
      tiendaDeDatos = tienda;
      tiendasDeDatos = cuantas;
      errorDatos = null;
      ultimaCarga = DateTime.now();
      final p = aMapa(d['periodo']);
      // Como `pintarPeriodo`: la referencia, la semana y el rango los deja limpios el servidor.
      final r = aTexto(p['ref']).trim();
      if (r.isNotEmpty) ref = r;
      semana = aTexto(p['semana']).trim();
      if (periodo == 'rango') {
        desde = aTexto(p['desde']).trim();
        hasta = aTexto(p['hasta']).trim();
      }
    } on ApiError catch (e) {
      if (vez != _vezDatos || _cerrado) return;
      if (datos != null) {
        if (!silencio) alAvisar?.call(czError(e));
      } else {
        errorDatos = czError(e);
      }
    } finally {
      if (vez == _vezDatos) {
        cargandoDatos = false;
        _avisar();
      }
    }
  }

  /// Una página de facturas ([mas]: la siguiente, debajo de las que ya hay).
  Future<void> cargarFacturas({bool mas = false}) async {
    final vez = ++_vezFac;
    final pagina = mas ? facPagina + 1 : 1;
    if (mas) {
      cargandoMasFac = true;
    } else {
      cargandoFac = true;
      errorFac = null;
    }
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/cashea/facturas', query: query({'pagina': '$pagina'})));
      if (vez != _vezFac || _cerrado) return;
      final filas = aListaDeMapas(r['filas']);
      facturas = mas ? [...facturas, ...filas] : filas;
      facTotal = aInt(r['total']);
      facPagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : pagina;
      facPorPagina = aInt(r['por_pagina']) > 0 ? aInt(r['por_pagina']) : 50;
      facSucia = false;
    } on ApiError catch (e) {
      if (vez != _vezFac || _cerrado) return;
      if (mas) {
        alAvisar?.call(czError(e));
      } else {
        errorFac = czError(e);
      }
    } finally {
      if (vez == _vezFac) {
        cargandoFac = false;
        cargandoMasFac = false;
        _avisar();
      }
    }
  }

  /// Los pagos y ajustes de la semana elegida (o del periodo).
  Future<void> cargarPagos() async {
    final vez = ++_vezPag;
    cargandoPag = true;
    errorPag = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/cashea/pagos', query: query()));
      if (vez != _vezPag || _cerrado) return;
      pagos = aListaDeMapas(r['pagos']);
      if (r.containsKey('puede_pagar')) puedePagar = aBool(r['puede_pagar']);
      pagSucia = false;
    } on ApiError catch (e) {
      if (vez != _vezPag || _cerrado) return;
      errorPag = czError(e);
    } finally {
      if (vez == _vezPag) {
        cargandoPag = false;
        _avisar();
      }
    }
  }

  /// Un filtro cambió: todo lo de abajo se vuelve a pedir; lo que no se está viendo, cuando se abra.
  void _alCambiarFiltros() {
    facSucia = true;
    pagSucia = true;
    _avisar();
    cargarDatos();
    if (pestana == PestanaCashea.facturas) cargarFacturas();
    if (pestana == PestanaCashea.pagos) cargarPagos();
  }

  /// Todo de nuevo (deslizar hacia abajo, o volver a la app después de un rato).
  Future<void> refrescar({bool silencio = false}) async {
    facSucia = true;
    pagSucia = true;
    await Future.wait([
      cargarDatos(silencio: silencio),
      if (pestana == PestanaCashea.facturas) cargarFacturas(),
      if (pestana == PestanaCashea.pagos) cargarPagos(),
    ]);
  }

  void irA(PestanaCashea p) {
    pestana = p;
    _avisar();
    if (p == PestanaCashea.facturas && facSucia && !cargandoFac) cargarFacturas();
    if (p == PestanaCashea.pagos && pagSucia && !cargandoPag) cargarPagos();
  }

  void ponerPeriodo(String p) {
    if (p == periodo) return;
    periodo = p;
    ref = hoy;
    semana = '';
    _alCambiarFiltros();
  }

  /// Las flechas: el periodo anterior (−1) o el siguiente (1).
  void mover(int paso) {
    final nuevo = paso < 0 ? anterior : (puedeSiguiente ? siguiente : null);
    if (nuevo == null) return;
    ref = nuevo;
    semana = '';
    _alCambiarFiltros();
  }

  /// «Día»: abre otro día de la semana.
  void abrirDia(String fecha) {
    if (fecha == ref) return;
    ref = fecha;
    semana = '';
    _alCambiarFiltros();
  }

  /// «Ver la semana entera»: de «Día» a «Semana», con ese lunes.
  void verSemanaEntera(String lunes) {
    periodo = 'semana';
    ref = lunes;
    semana = '';
    _alCambiarFiltros();
  }

  void ponerRango(String d, String h) {
    desde = d;
    hasta = h;
    semana = '';
    _alCambiarFiltros();
  }

  /// Las tiendas que se marcaron en la hoja; vacía = todas. Se guardan sin repetir y en el orden de [ubicaciones] (las
  /// que no están en ella van al final, en el orden en que llegaron). Si es lo mismo que ya había, no se pide nada.
  void ponerUbicaciones(Iterable<int> ids) {
    final marcadas = ids.where((id) => id > 0).toSet();
    final nuevas = [
      for (final u in ubicaciones)
        if (marcadas.contains(u.id)) u.id,
      for (final id in marcadas)
        if (!ubicaciones.any((u) => u.id == id)) id,
    ];
    if (listEquals(nuevas, elegidas)) return;
    elegidas = List.unmodifiable(nuevas);
    semana = '';
    _alCambiarFiltros();
  }

  /// La búsqueda de facturas (hasta 80 letras, `Filtros::LARGO_BUSQUEDA`). Acota también lo vendido del resumen.
  void buscar(String texto) {
    var t = texto.trim();
    if (t.length > 80) t = t.substring(0, 80).trim();
    if (t == q) return;
    q = t;
    _alCambiarFiltros();
  }

  void quitarSemana() {
    if (semana.isEmpty) return;
    semana = '';
    _alCambiarFiltros();
  }

  /// «Ver sus facturas» o «Ver sus pagos» de la hoja de una semana: la semana como filtro, y esa pestaña.
  void verSemana(String lunes, PestanaCashea p) {
    semana = lunes;
    pestana = p;
    _alCambiarFiltros();
  }

  /// Un pago recién guardado: lo debido y los pagos cambian.
  void trasPagar() {
    pagSucia = true;
    cargarDatos(silencio: true);
    if (pestana == PestanaCashea.pagos) cargarPagos();
  }

  /// La dirección de un reporte con el token, con los filtros de la pantalla como la web (`qs()`): el reporte, el Excel
  /// y el estado de cuenta de una semana (`semana/{lunes}/pdf`), que de ellos solo mira la tienda.
  Uri urlReporte(String ruta) => Uri.parse('$apiBase$ruta').replace(queryParameters: query());
}

// ── Registrar un pago ──

/// El soporte del pago: la foto ya achicada o el PDF, con su tipo (el servidor mira el contenido).
typedef SoporteCashea = ({File archivo, String nombre, String tipo, bool pdf, int bytes});

/// `Adjuntos::REGLA_ARCHIVO`: imagen o PDF de hasta 10 MB.
const czTopeSoporte = 10 * 1024 * 1024;

/// El tipo de un soporte por su extensión; null si no sirve (`mimes:jpeg,jpg,png,webp,pdf`).
String? czTipoSoporte(String nombre) {
  final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'webp' => 'image/webp',
    'pdf' => 'application/pdf',
    _ => null,
  };
}

/// Lo que dice debajo del formulario y si ya se puede guardar.
typedef EstadoPagoCashea = ({String texto, bool listo, bool mal});

/// El formulario de «Registrar pago de Cashea» (`cashea_ventanas.js` y la hoja del teléfono de la web). Los montos se
/// guardan como ENTEROS en su unidad más chica (céntimos de Bs, diezmilésimas de la tasa, céntimos de dólar del
/// reparto), que es como se teclean: así nada pasa por un `double` antes de ir al servidor.
class PagoCasheaEstado extends ChangeNotifier {
  PagoCasheaEstado({required this.api, required this.hoy, required this.decimal, this.filtros = const {}}) : fecha = hoy;

  final Api api;
  final String hoy;
  final String decimal;

  /// Los filtros de la pantalla: `pagos` los pide aunque `semanas_con_saldo` no los mire.
  final Map<String, String> filtros;

  String fecha;

  /// Céntimos de bolívar.
  int bs = 0;

  /// Diezmilésimas de la tasa (36,5957 → 365957).
  int tasa = 0;

  String referencia = '';
  String nota = '';
  SoporteCashea? soporte;

  /// Las semanas a las que se puede aplicar un pago (`Cuenta::semanasConSaldo`), de la más vieja a la más nueva.
  List<Map<String, dynamic>> semanas = [];

  /// Céntimos de dólar que van a cada semana.
  List<int> reparto = [];

  /// La persona tocó el reparto: ya no se rellena solo al cambiar el total.
  bool manual = false;

  /// La persona tecleó la tasa: ya no se cambia sola al cambiar la fecha.
  bool tasaManual = false;

  bool cargandoSemanas = true;
  String? errorSemanas;
  bool enviando = false;
  String? errorEnvio;

  /// Sube cada vez que la app (no el teclado) cambia un campo: la tasa que llega o el reparto automático. La pantalla
  /// vuelve a escribir los campos.
  int vezCampos = 0;

  int _vezTasa = 0;
  bool _cerrado = false;

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  /// ¿Hay algo escrito? Cerrar el formulario entonces pregunta antes.
  bool get escrito => bs > 0 || referencia.trim().isNotEmpty || soporte != null || nota.trim().isNotEmpty || manual;

  /// Los dólares del pago, en céntimos: los Bs entre la tasa, redondeados a 2 decimales (`round(monto_bs / tasa, 2)`).
  int get total => tasa > 0 ? (r2((bs / 100) / (tasa / 10000)) * 100).round() : 0;

  int saldoDe(int i) => czCentimos(semanas[i]['saldo']);

  Future<void> abrir() async {
    await Future.wait([pedirTasa(), _pedirSemanas()]);
  }

  /// La tasa BCV de la fecha del pago (`CasheaController::tasa`); sin ella, se teclea.
  Future<void> pedirTasa() async {
    final vez = ++_vezTasa;
    try {
      final r = exigirExito(await api.get('/mi-panel/cashea/tasa', query: {'fecha': fecha}));
      if (_cerrado || vez != _vezTasa || tasaManual) return;
      final t = aNum(r['tasa']);
      if (t > 0) {
        tasa = (t * 10000).round();
        vezCampos++;
        _alCambiarTotal();
      }
    } on ApiError {
      // Sin tasa: se teclea.
    }
  }

  Future<void> _pedirSemanas() async {
    cargandoSemanas = true;
    errorSemanas = null;
    _avisar();
    try {
      final r = exigirExito(await api.get('/mi-panel/cashea/pagos', query: filtros));
      if (_cerrado) return;
      semanas = aListaDeMapas(r['semanas_con_saldo']);
      reparto = List<int>.filled(semanas.length, 0);
      cargandoSemanas = false;
      repartirSolo();
    } on ApiError catch (e) {
      if (_cerrado) return;
      errorSemanas = czError(e);
      cargandoSemanas = false;
      _avisar();
    }
  }

  /// Vuelve a pedir las semanas (tras un fallo).
  Future<void> reintentarSemanas() => _pedirSemanas();

  /// De la semana más vieja a la más nueva, cada una hasta su saldo (`repartirSolo` de la web).
  void repartirSolo() {
    var resto = total;
    for (var i = 0; i < reparto.length; i++) {
      final c = resto < saldoDe(i) ? resto : saldoDe(i);
      reparto[i] = c < 0 ? 0 : c;
      resto -= reparto[i];
    }
    manual = false;
    vezCampos++;
    _avisar();
  }

  void _alCambiarTotal() {
    if (!manual) {
      repartirSolo();
    } else {
      _avisar();
    }
  }

  void ponerBs(int v) {
    bs = v;
    errorEnvio = null;
    _alCambiarTotal();
  }

  void ponerTasa(int v) {
    tasa = v;
    errorEnvio = null;
    tasaManual = true;
    _alCambiarTotal();
  }

  void ponerReparto(int i, int v) {
    if (i < 0 || i >= reparto.length) return;
    reparto[i] = v;
    manual = true;
    errorEnvio = null;
    _avisar();
  }

  void ponerFecha(String f) {
    if (f == fecha) return;
    fecha = f;
    errorEnvio = null;
    _avisar();
    if (!tasaManual) pedirTasa();
  }

  void ponerReferencia(String t) {
    referencia = t;
    errorEnvio = null;
    _avisar();
  }

  void ponerNota(String t) {
    nota = t;
    errorEnvio = null;
    _avisar();
  }

  /// Revisa el archivo elegido y lo pone de soporte. Devuelve por qué no sirve, o null si quedó.
  Future<String?> ponerSoporte(File archivo, String nombre) async {
    final tipo = czTipoSoporte(nombre);
    if (tipo == null) return 'Ese archivo no sirve de soporte: usa una foto, una captura o un PDF.';
    final int bytes;
    try {
      bytes = await archivo.length();
    } on FileSystemException {
      return 'El archivo ya no está en el teléfono: elígelo otra vez.';
    }
    if (bytes > czTopeSoporte) return 'El soporte pesa más de 10 MB: prueba con una captura.';
    soporte = (archivo: archivo, nombre: nombre, tipo: tipo, pdf: tipo == 'application/pdf', bytes: bytes);
    errorEnvio = null;
    _avisar();
    return null;
  }

  /// Lo que falta para guardar, con los mismos mensajes de la web (`recalcular`).
  EstadoPagoCashea get estado {
    if (cargandoSemanas) return (texto: 'Buscando las semanas que tienen saldo…', listo: false, mal: false);
    if (errorSemanas != null) return (texto: errorSemanas!, listo: false, mal: true);
    final total = this.total;
    var repartido = 0;
    Map<String, dynamic>? pasada;
    for (var i = 0; i < reparto.length; i++) {
      if (reparto[i] > saldoDe(i) && pasada == null) pasada = semanas[i];
      repartido += reparto[i];
    }
    final dif = repartido - total;
    final mal = pasada != null || (total > 0 && dif > 0);
    final hecho = 'Repartido ${czUsd(repartido / 100)} de ${czUsd(total / 100)}.';
    if (semanas.isEmpty) return (texto: 'No hay semanas con saldo: no hay a qué aplicar el pago.', listo: false, mal: mal);
    if (total <= 0) return (texto: 'Escribe los Bs y la tasa para saber cuánto es en \$.', listo: false, mal: mal);
    if (pasada != null) {
      return (texto: 'La semana del ${aTexto(pasada['etiqueta'])} solo debe ${czUsd(pasada['saldo'])}: baja ese monto.', listo: false, mal: mal);
    }
    if (dif != 0) {
      return (
        texto: dif < 0 ? 'Falta repartir ${czUsd(-dif / 100)} de ${czUsd(total / 100)}.' : 'Te pasaste por ${czUsd(dif / 100)}: baja alguna semana.',
        listo: false,
        mal: mal,
      );
    }
    if (referencia.trim().isEmpty) return (texto: '$hecho Escribe la referencia del banco para guardar.', listo: false, mal: mal);
    if (soporte == null) return (texto: '$hecho Adjunta el soporte del pago para guardar.', listo: false, mal: mal);
    return (texto: '$hecho Listo para guardar.', listo: true, mal: false);
  }

  bool get puedeGuardar => estado.listo && !enviando;

  /// Los campos del formulario, como el `FormData` de la web: los montos como texto para `num_uf()`, y en el reparto
  /// solo las semanas con algo.
  Map<String, String> campos() => {
        'fecha': fecha,
        'monto_bs': textoServidor(bs, 2, decimal),
        'tasa': textoServidor(tasa, 4, decimal),
        'referencia': referencia.trim(),
        'nota': nota.trim(),
        for (var i = 0; i < reparto.length; i++)
          if (reparto[i] > 0) 'reparto[${aTexto(semanas[i]['lunes'])}]': textoServidor(reparto[i], 2, decimal),
      };

  /// Guarda el pago (`CasheaController::registrarPago`). Devuelve el mensaje del servidor si quedó, o null con
  /// [errorEnvio] puesto.
  Future<String?> guardar() async {
    final s = soporte;
    if (!puedeGuardar || s == null) return null;
    enviando = true;
    errorEnvio = null;
    _avisar();
    try {
      final r = exigirExito(await api.formulario(
        '/mi-panel/cashea/pagos',
        campos: campos(),
        archivo: s.archivo,
        campoArchivo: 'soporte',
        nombre: s.nombre,
        tipo: s.tipo,
      ));
      final msg = aTexto(r['msg']).trim();
      return msg.isEmpty ? 'Pago registrado' : msg;
    } on ApiError catch (e) {
      errorEnvio = e.sinRed ? '${e.avisoCorto}: el pago no se guardó. Vuelve a intentarlo.' : czError(e, pago: true);
      return null;
    } finally {
      enviando = false;
      _avisar();
    }
  }
}
