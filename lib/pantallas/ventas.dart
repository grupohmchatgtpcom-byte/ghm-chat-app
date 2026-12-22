import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../config.dart';
import '../estado/cashea_estado.dart' show czCompacto, czNumero, czPlural, czUsd;
import '../modelos/fichas.dart' show fechaErp;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'cashea.dart' show MontoCz;

// «Ventas» de Mi panel (app 0.9.15, 3 nov 2026). Marcos: «un nuevo botón en Mi panel, las ventas: el total de las ventas
// en todas las ubicaciones, por día, mes, año y fecha personalizada… como si fuera una app». Es la página del teléfono de
// la web (`chat/ventas.blade.php`, la «Tira del tiempo» que eligió Marcos) en nativo: arriba Día / Mes / Año / Rango y la
// tienda; la tira de días (o meses, o años) vecinos con su barra, que es a la vez gráfica y selector; lo vendido, que
// rueda hasta su valor al cambiar de período (el único movimiento de la pantalla); cómo fue por dentro; las tiendas
// (tocar una deja solo esa) y las facturas, con su detalle en una hoja y la foto de cada producto.
//
// Las cuentas son todas del servidor (`App\Ventas\PanelVentas`, por `mi-panel/ventas/*` con los métodos de la web): aquí
// solo se pinta lo que llega. Cada quien, solo sus ubicaciones permitidas; la lista de facturas, solo a quien puede abrir
// ventas (`mi-panel/ventas/inicio`, `facturas`).

// ── El mundo de la página (`:root` de `chat/ventas.blade.php`), con sus capas de noche ──

Color get _vSuelo => pal.pantalla(const Color(0xFFF1F5F9));
Color get _vPapel => pal.tarjeta;
Color get _vHueco => pal.claro(const Color(0xFFF1F5F9));
Color get _vTinta => pal.tinta;
Color get _vGris => pal.gris;
Color get _vLinea => pal.claro(const Color(0xFFE2E8F0));
Color get _vBarra => pal.claro(const Color(0xFFCBD5E1));
Color get _vBarra2 => pal.nocturno ? pal.gris2 : const Color(0xFF94A3B8);
Color get _vVerde => pal.oscuro(const Color(0xFF15803D));
Color get _vVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _vRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _vRojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _vAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _vAmbar => pal.oscuro(const Color(0xFF92400E));
Color get _vAmbarVelo => pal.claro(const Color(0xFFFEF3C7));

const _tabular = [FontFeature.tabularFigures()];

/// «1.234», «20» o «1.234,5»: una cantidad, sin ceros de más en los decimales (nunca en el entero: 20 es 20).
String _cantidad(num n) {
  if (n == n.roundToDouble()) return czNumero(n, 0);
  return czNumero(n, 2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r',$'), '');
}

/// «+12,5 %», «−3 %», «0 %».
String _pctTxt(double p) => '${p > 0.04 ? '+' : (p < -0.04 ? '−' : '')}${czNumero(p.abs(), 1).replaceFirst(RegExp(r',0$'), '')} %';

/// «Por cobrar» / «Abonada»: lo que la web enseña de una factura sin pagar entera (`estadoTexto`).
String _estadoTexto(String e) => e == 'due' ? 'Por cobrar' : (e == 'partial' ? 'Abonada' : '');

/// La hora de una factura: «4:11» y «p. m.» aparte, para alinearla en la lista.
(String, String) _hora(String ts) {
  final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(ts.length > 10 ? ts.substring(10) : '');
  if (m == null) return ('', '');
  final h = int.parse(m.group(1)!);
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return ('$h12:${m.group(2)}', h < 12 ? 'a. m.' : 'p. m.');
}

/// «03/11» de un `YYYY-MM-DD…`.
String _diaMes(String ts) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ts);
  return m == null ? ts : '${m.group(3)}/${m.group(2)}';
}

/// «03/11/2026» de un `YYYY-MM-DD`.
String _fechaLarga(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd);
  return m == null ? ymd : '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _leerDia(String iso) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// El tope del eje: el máximo redondeado a 1, 2, 2,5 o 5 por su potencia de 10 (`escala()` de la web).
double _escala(double max) {
  if (max <= 0) return 1;
  final p = math.pow(10, (math.log(max) / math.ln10).floor()).toDouble();
  for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
    if (m * p >= max) return m * p;
  }
  return 10 * p;
}

// ── El botón de Mi panel ──

/// Lo que dice el botón: lo vendido hoy y cómo va contra el mismo día de la semana pasada a esta hora
/// (`PanelVentas::resumenDeHoy`). Sin señal, null: el botón se queda sin número, nunca con un 0 falso.
Future<({double vendido, double? pct})?> pedirResumenVentas(Api api) async {
  try {
    final r = exigirExito(await api.get('/mi-panel/ventas/resumen'));
    if (!r.containsKey('vendido')) return null;
    return (vendido: aNum(r['vendido']), pct: aNumONulo(r['pct']));
  } on ApiError {
    return null;
  }
}

/// El botón «Ventas» de Mi panel, como el verde de la web: el 📈, lo vendido hoy en el grupo y, debajo, cómo va contra el
/// mismo día de la semana pasada. El número llega después de pintarse el panel; [vez] cambia cada vez que el panel se
/// pone al día y entonces lo vuelve a pedir.
class BotonVentasPanel extends StatefulWidget {
  const BotonVentasPanel({super.key, required this.api, required this.alTocar, this.vez});

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonVentasPanel> createState() => _BotonVentasPanelState();
}

class _BotonVentasPanelState extends State<BotonVentasPanel> {
  ({double vendido, double? pct})? _r;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonVentasPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.vez, widget.vez)) _pedir();
  }

  Future<void> _pedir() async {
    final r = await pedirResumenVentas(widget.api);
    if (mounted && r != null) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final pct = r?.pct;
    final pv = pct ?? 0;
    final igual = pct == null || pv.abs() < 0.05;
    final color = igual ? _vGris : (pv > 0 ? _vVerde : _vRojo);
    final sub = pct == null ? 'Lo vendido hoy' : '${czNumero(pv.abs(), 1).replaceFirst(RegExp(r',0$'), '')} % vs la semana pasada';
    final etiqueta = r == null
        ? 'Ventas del grupo'
        : 'Ventas: hoy ${czUsd(r.vendido)}${pct == null ? '' : ', ${pv >= 0 ? 'sube' : 'baja'} ${czNumero(pv.abs(), 1)} por ciento contra el mismo día de la semana pasada'}';
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: widget.alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 118),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
              boxShadow: const [BoxShadow(color: Color(0x0D11111A), blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _vVerdeVelo, borderRadius: BorderRadius.circular(13)),
                      child: const Text('📈', style: TextStyle(fontSize: 21)),
                    ),
                    const SizedBox(width: 8),
                    const Spacer(),
                    if (r != null)
                      Flexible(
                        flex: 4,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text('\$${czNumero(r.vendido.round(), 0)}',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.tinta, letterSpacing: -0.2, fontFeatures: _tabular)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Ventas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (!igual) Icon(pv > 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 15, color: color),
                    if (!igual) const SizedBox(width: 3),
                    Flexible(
                      child: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color, fontFeatures: _tabular)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── La pantalla ──

class VentasPantalla extends StatefulWidget {
  const VentasPantalla({super.key, required this.api});

  final Api api;

  @override
  State<VentasPantalla> createState() => _VentasPantallaState();
}

class _VentasPantallaState extends State<VentasPantalla> {
  /// `dia`, `mes`, `anio` o `rango`, y lo que el servidor devolvió como el abierto (`ref`) o el rango.
  String _periodo = 'dia';
  String? _ref;
  String? _desde;
  String? _hasta;

  /// Las tiendas elegidas; vacía = todas. Desde el 7 nov 2026 pueden ser varias (el usuario: «poder seleccionar varias
  /// tiendas para ver las ventas de esas dos tiendas o 3, modo checklist»): viajan en `ubicacion` separadas por coma.
  List<int> _tiendas = [];

  /// «Cómo pagaron» y «Negociación» (app 0.9.16, la web de 878cbee9): la clave elegida de cada lista, o null. Filtran toda
  /// la pantalla, como la tienda; la que vale es la que el servidor dice que aplicó (`filtro_pago`).
  String? _metodo;
  String? _negociacion;

  /// Lo de `mi-panel/ventas/inicio`.
  bool _iniciado = false;
  String _hoy = '';
  bool _verFacturas = false;
  bool _parcial = false;

  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;

  /// Cada petición lleva su número: la respuesta de un período que ya no se mira no pisa la del nuevo.
  int _peticion = 0;

  /// La barra elegida de la gráfica (-1: la más alta).
  int _sel = -1;

  final _tira = ScrollController();
  bool _tiraPrimera = true;

  /// La lista de la pantalla: al cambiar de período vuelve arriba, donde está lo que cambió (la tira, el rango, el monto).
  final _lista = ScrollController();
  final _claveFacturas = GlobalKey();

  // Las facturas: de 40 en 40, con la búsqueda.
  final _fac = <Map<String, dynamic>>[];
  final _facBaseOffline = <Map<String, dynamic>>[];
  int _facPagina = 0;
  int _facTotal = 0;
  double _facSuma = 0;
  bool _facCargando = false;
  bool _facLista = false;
  String? _facError;
  int _facPeticion = 0;
  final _q = TextEditingController();
  Timer? _qEspera;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  @override
  void dispose() {
    _qEspera?.cancel();
    _q.dispose();
    _tira.dispose();
    _lista.dispose();
    super.dispose();
  }

  String _mensaje(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

  Future<void> _iniciar() async {
    setState(() => _error = null);
    final cacheIni = await widget.api.leerCache('/mi-panel/ventas/inicio');
    if (cacheIni != null && !_iniciado) {
      _hoy = txt(cacheIni, 'hoy');
      _verFacturas = aBool(cacheIni['facturas']);
      _parcial = aBool(cacheIni['parcial']);
      _iniciado = true;
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ventas/inicio'));
      _hoy = txt(r, 'hoy');
      _verFacturas = aBool(r['facturas']);
      _parcial = aBool(r['parcial']);
      _iniciado = true;
      await _cargar();
    } on ApiError catch (e) {
      if (_iniciado) {
        await _cargar();
        return;
      }
      if (mounted) setState(() => _error = _mensaje(e));
    }
  }

  /// Lo que se pide: el período, el abierto (o el rango) y la tienda.
  Map<String, String> _query() => {
        'periodo': _periodo,
        if (_periodo != 'rango' && _ref != null && _ref!.isNotEmpty) 'ref': _ref!,
        if (_periodo == 'rango' && _desde != null) 'desde': _desde!,
        if (_periodo == 'rango' && _hasta != null) 'hasta': _hasta!,
        if (_tiendas.isNotEmpty) 'ubicacion': _tiendas.join(','),
        if (_metodo != null) 'metodo': _metodo!,
        if (_negociacion != null) 'negociacion': _negociacion!,
      };

  Future<void> _cargar() async {
    if (!_iniciado) return _iniciar();
    final mia = ++_peticion;
    final query = _query();
    if (_d == null) {
      final cache = await widget.api.leerCache('/mi-panel/ventas/datos', query: query);
      if (cache != null && mounted && mia == _peticion && _d == null) {
        final pCache = aMapa(cache['periodo']);
        setState(() {
          _d = cache;
          if (txt(pCache, 'periodo').isNotEmpty) _periodo = txt(pCache, 'periodo');
          if (_periodo != 'rango' && txt(pCache, 'ref').isNotEmpty) _ref = txt(pCache, 'ref');
        });
      }
    }
    setState(() => _cargando = true);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ventas/datos', query: query));
      if (!mounted || mia != _peticion) return;
      final p = aMapa(r['periodo']);
      setState(() {
        _d = r;
        _error = null;
        _sel = -1;
        if (txt(p, 'periodo').isNotEmpty) _periodo = txt(p, 'periodo');
        if (_periodo == 'rango') {
          _desde = txt(p, 'desde');
          _hasta = txt(p, 'hasta');
        } else {
          _ref = txt(p, 'ref');
        }
        // Las que el servidor aceptó: una que no puede ver se cae, y sin ninguna son «todas».
        _tiendas = tiendasFiltradas(r).map((t) => aInt(t['id'])).toList();
        // Igual con cómo pagaron y la negociación: lo que no reconoció no filtra.
        final fp = aMapa(r['filtro_pago']);
        _metodo = txt(fp, 'metodo').isEmpty ? null : txt(fp, 'metodo');
        _negociacion = txt(fp, 'negociacion').isEmpty ? null : txt(fp, 'negociacion');
        if (txt(r, 'hoy').isNotEmpty) _hoy = txt(r, 'hoy');
      });
      _centrarTira();
      if (_verFacturas) unawaited(_cargarFacturas(primera: true));
    } on ApiError catch (e) {
      if (!mounted || mia != _peticion) return;
      // Sin nada en pantalla, el error en su sitio; si ya había, se queda lo de antes y se avisa abajo.
      if (_d == null) {
        setState(() => _error = _mensaje(e));
      } else {
        avisoCorto(context, _mensaje(e), mal: true);
      }
    }
    if (mounted && mia == _peticion) setState(() => _cargando = false);
  }

  Future<void> _cargarFacturas({bool primera = false}) async {
    final mia = ++_facPeticion;
    final pagina = primera ? 1 : _facPagina + 1;
    setState(() {
      _facCargando = true;
      _facError = null;
    });
    final q = _q.text.trim();
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/ventas/facturas', query: {..._query(), 'pagina': '$pagina', if (q.isNotEmpty) 'q': q}));
      if (!mounted || mia != _facPeticion) return;
      final llegadas = aListaDeMapas(r['facturas']);
      setState(() {
        if (primera) {
          _fac.clear();
          if (q.isEmpty) {
            _facBaseOffline
              ..clear()
              ..addAll(llegadas);
          }
        }
        _fac.addAll(llegadas);
        _facPagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : pagina;
        _facTotal = aInt(r['total']);
        _facSuma = aNum(r['suma']);
        _facLista = true;
      });
    } on ApiError catch (e) {
      if (!mounted || mia != _facPeticion) return;
      if (e.sinRed && primera && q.isNotEmpty && _facBaseOffline.isNotEmpty) {
        final aguja = q.toLowerCase();
        final filtradas = _facBaseOffline.where((f) {
          final pajar = '${txt(f, 'numero')} ${txt(f, 'cliente')} ${txt(f, 'tienda')} ${txt(f, 'vendedor')}'.toLowerCase();
          return pajar.contains(aguja);
        }).toList();
        setState(() {
          _fac
            ..clear()
            ..addAll(filtradas);
          _facPagina = 1;
          _facTotal = filtradas.length;
          _facSuma = filtradas.fold<double>(0, (s, f) => s + aNum(f['total']));
          _facLista = true;
          _facError = null;
        });
      } else {
        setState(() => _facError = _mensaje(e));
      }
    }
    if (mounted && mia == _facPeticion) setState(() => _facCargando = false);
  }

  void _buscar(String _) {
    _qEspera?.cancel();
    _qEspera = Timer(const Duration(milliseconds: 350), () => _cargarFacturas(primera: true));
  }

  void _elegirPeriodo(String p) {
    if (p == _periodo || _cargando && _d == null) return;
    setState(() {
      _periodo = p;
      if (p == 'rango') {
        // Como la web: el rango arranca en los últimos 7 días.
        _desde = null;
        _hasta = null;
      }
    });
    _arriba();
    _cargar();
  }

  /// La lista vuelve arriba, donde está lo que cambió (la tira, el rango, el monto y sus filtros).
  void _arriba() {
    if (!_lista.hasClients || _lista.offset <= 0) return;
    if (MediaQuery.of(context).disableAnimations) {
      _lista.jumpTo(0);
    } else {
      _lista.animateTo(0, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  /// Tocar un método deja solo las facturas pagadas con él (o las por cobrar); tocar el marcado lo quita.
  void _elegirMetodo(String clave) {
    setState(() => _metodo = _metodo == clave ? null : clave);
    _arriba();
    _cargar();
  }

  /// Igual con la negociación.
  void _elegirNegociacion(String clave) {
    setState(() => _negociacion = _negociacion == clave ? null : clave);
    _arriba();
    _cargar();
  }

  void _abrir(String ref) {
    if (ref.isEmpty || ref == _ref) return;
    setState(() => _ref = ref);
    _cargar();
  }

  void _irAHoy() {
    setState(() => _ref = _hoy);
    _cargar();
  }

  /// Ver solo esa tienda (tocarla en «Por tienda»), o todas con null.
  void _elegirTienda(int? id) => _elegirTiendas(id == null ? const [] : [id]);

  void _elegirTiendas(List<int> ids) {
    if (ids.join(',') == _tiendas.join(',')) return;
    setState(() => _tiendas = List.of(ids));
    _cargar();
  }

  void _rangoUltimos(int dias) {
    final hoy = _leerDia(_hoy) ?? DateTime.now();
    setState(() {
      _desde = _iso(hoy.subtract(Duration(days: dias - 1)));
      _hasta = _iso(hoy);
    });
    _cargar();
  }

  Future<void> _elegirFechas() async {
    final hoy = _leerDia(_hoy) ?? DateTime.now();
    final d = _leerDia(_desde ?? '') ?? hoy.subtract(const Duration(days: 6));
    final h = _leerDia(_hasta ?? '') ?? hoy;
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: hoy,
      initialDateRange: DateTimeRange(start: d.isAfter(h) ? h : d, end: h.isAfter(hoy) ? hoy : h),
      helpText: 'Desde y hasta',
    );
    if (r == null || !mounted) return;
    setState(() {
      _desde = _iso(r.start);
      _hasta = _iso(r.end);
    });
    _cargar();
  }

  /// El abierto de la tira, al centro: deslizándose al cambiar, en su sitio la primera vez.
  void _centrarTira() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tira.hasClients) return;
      final tira = aListaDeMapas(_d?['tira']);
      final i = tira.indexWhere((x) => aBool(x['abierto']));
      if (i < 0) return;
      final ancho = _anchoCelda;
      final pos = _tira.position;
      final destino = (8 + i * ancho - (pos.viewportDimension - ancho) / 2).clamp(0.0, pos.maxScrollExtent);
      if (_tiraPrimera || MediaQuery.of(context).disableAnimations) {
        _tira.jumpTo(destino);
      } else {
        _tira.animateTo(destino, duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic);
      }
      _tiraPrimera = false;
    });
  }

  double get _anchoCelda => switch (_periodo) {
        'mes' => 58,
        'anio' => 70,
        _ => 50,
      };

  /// La hoja de las tiendas (7 nov 2026): una casilla por tienda, se marcan varias sin cerrarla y «Ver» aplica;
  /// «Todas las tiendas» aplica al instante. Devuelve las marcadas (vacía = todas), o null si se cerró sin elegir.
  Future<void> _elegirTiendaHoja() async {
    final lista = aListaDeMapas(_d?['ubicaciones']);
    final elegidas = await showModalBottomSheet<List<int>>(
      context: context,
      backgroundColor: _vPapel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => _HojaTiendas(ubicaciones: lista, elegidas: _tiendas),
    );
    if (elegidas == null || !mounted) return;
    _elegirTiendas(elegidas);
  }

  Future<void> _verFactura(Map<String, dynamic> f) => abrirHojaFactura(context, widget.api, id: aInt(f['id']), numero: txt(f, 'numero'));

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final p = aMapa(d?['periodo']);
    final filtros = d == null ? const <Map<String, dynamic>>[] : tiendasFiltradas(d);
    final ubicaciones = aListaDeMapas(d?['ubicaciones']);
    final enCurso = aBool(p['en_curso']);
    return Scaffold(
      backgroundColor: _vSuelo,
      appBar: AppBar(
        backgroundColor: _vSuelo,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: const Text('Ventas'),
        actions: [
          if (d != null && _periodo != 'rango' && !enCurso)
            TextButton(key: const ValueKey('v_hoy'), onPressed: _irAHoy, child: Text('Hoy', style: TextStyle(fontWeight: FontWeight.w800, color: _vAzul))),
          if (d != null && (ubicaciones.length >= 2 || filtros.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 10),
              child: _BotonTienda(
                nombre: filtros.isEmpty ? null : (filtros.length == 1 ? txt(filtros.first, 'nombre') : '${filtros.length} tiendas'),
                todas: nombresDeTiendas(filtros),
                alTocar: _elegirTiendaHoja,
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(58),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                child: _Segmentado(
                  valor: _periodo,
                  opciones: const [('dia', 'Día'), ('mes', 'Mes'), ('anio', 'Año'), ('rango', 'Rango')],
                  alElegir: _elegirPeriodo,
                ),
              ),
              SizedBox(height: 2, child: _cargando && d != null ? const LinearProgressIndicator(minHeight: 2) : null),
            ],
          ),
        ),
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _iniciar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                controller: _lista,
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
                children: [
                  if (esRespuestaOffline(d)) BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
                  _panelLectura(d, p, filtros),
                  _panelEvolucion(aMapa(d['evolucion'])),
                  // Con una tienda no hay «Por tienda»; con varias, solo esas, para compararlas.
                  if (filtros.length != 1 && _tiendasDelPanel(d, filtros).isNotEmpty) _panelTiendas(_tiendasDelPanel(d, filtros), elegidas: filtros.isNotEmpty),
                  // Un servidor sin el filtro de pago (antes del 3 nov 2026) no manda `metodos`: no se enseña.
                  if (d.containsKey('metodos')) _panelPagos(aListaDeMapas(d['metodos'])),
                  if (aListaDeMapas(d['negociaciones']).isNotEmpty) _panelNegociaciones(aListaDeMapas(d['negociaciones'])),
                  if (_verFacturas) _panelFacturas(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                    child: Text(
                      'Lo vendido son las facturas emitidas (sin cotizaciones ni pedidos) en dólares, como el tablero de inicio. '
                      'Las devoluciones van aparte, con el neto.',
                      style: TextStyle(fontSize: 12, color: _vGris, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  // ── La lectura: la tira (o el rango), lo vendido y cómo va ──

  /// Las filas de «Por tienda»: todas, o con varias elegidas, solo esas.
  List<Map<String, dynamic>> _tiendasDelPanel(Map<String, dynamic> d, List<Map<String, dynamic>> filtros) {
    final todas = aListaDeMapas(d['tiendas']);
    if (filtros.isEmpty) return todas;
    final ids = filtros.map((f) => aInt(f['id'])).toSet();
    return todas.where((t) => ids.contains(aInt(t['id']))).toList();
  }

  Widget _panelLectura(Map<String, dynamic> d, Map<String, dynamic> p, List<Map<String, dynamic>> filtros) {
    final t = aMapa(d['total']);
    final a = aMapa(d['anterior']);
    final tira = d['tira'] is List ? aListaDeMapas(d['tira']) : null;
    final titulo = txt(p, 'titulo');
    // En «Día» el título ya dice la fecha entera, salvo «Hoy» y «Ayer», que llevan la suya debajo (como la web).
    final sub = _periodo == 'dia' && titulo != 'Hoy' && titulo != 'Ayer' ? '' : txt(p, 'sub');
    final n = aInt(t['facturas']);
    final conLista = _verFacturas && !_parcial && n > 0;
    // Lo que está filtrando, cada uno con su ✕ para quitarlo: la tienda, cómo pagaron y la negociación.
    final fp = aMapa(d['filtro_pago']);
    final metodo = txt(fp, 'metodo');
    final negociacion = txt(fp, 'negociacion');
    final quitan = <Widget>[
      if (filtros.isNotEmpty)
        _ChipQuitar(clave: 'v_quitar_tienda', icono: Icons.storefront_outlined, texto: 'Solo ${nombresDeTiendas(filtros)}', ayuda: 'Ver todas las tiendas', alQuitar: () => _elegirTienda(null)),
      if (metodo.isNotEmpty)
        _ChipQuitar(
          clave: 'v_quitar_metodo',
          icono: Icons.payments_outlined,
          texto: metodo == 'por_cobrar' ? 'Por cobrar' : 'Pagadas con ${txt(fp, 'metodo_nombre')}',
          ayuda: 'Ver todas, se pagaran como se pagaran',
          alQuitar: () => _elegirMetodo(metodo),
        ),
      if (negociacion.isNotEmpty)
        _ChipQuitar(
          clave: 'v_quitar_negociacion',
          icono: Icons.handshake_outlined,
          texto: txt(fp, 'negociacion_nombre'),
          ayuda: 'Ver todas las negociaciones',
          alQuitar: () => _elegirNegociacion(negociacion),
        ),
    ];
    return _Panel(
      relleno: const EdgeInsets.fromLTRB(0, 10, 0, 16),
      hijos: [
        if (tira != null && tira.isNotEmpty) _tiraDelTiempo(tira),
        if (_periodo == 'rango') _rango(p),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: titulo, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _vTinta, letterSpacing: -0.4)),
                    if (sub.isNotEmpty) TextSpan(text: '   $sub', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _vGris)),
                  ]),
                ),
              ),
              const SizedBox(height: 6),
              _MontoRodante(valor: aNum(t['vendido'])),
              const SizedBox(height: 8),
              _Comparacion(a),
              if (quitan.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Wrap(spacing: 8, runSpacing: 8, children: quitan)),
              const SizedBox(height: 12),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (conLista)
                    InkWell(
                      key: const ValueKey('v_ver_fac'),
                      borderRadius: BorderRadius.circular(6),
                      onTap: () {
                        final c = _claveFacturas.currentContext;
                        if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(n == 1 ? 'Ver la factura' : 'Ver las ${czNumero(n, 0)} facturas',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _vAzul, decoration: TextDecoration.underline, decorationColor: _vAzul)),
                      ),
                    )
                  else
                    Text(czPlural(n, 'factura', 'facturas'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vTinta)),
                  if (n > 0) Text('  ·  ticket promedio ', style: TextStyle(fontSize: 14, color: _vGris)),
                  if (n > 0) Text(czUsd(t['ticket']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                ],
              ),
              const SizedBox(height: 12),
              _Neto(t),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tiraDelTiempo(List<Map<String, dynamic>> tira) {
    final max = tira.fold<double>(0, (m, x) => math.max(m, aNum(x['total'])));
    final ancho = _anchoCelda;
    return SizedBox(
      height: 134,
      child: ListView.builder(
        key: const ValueKey('v_tira'),
        controller: _tira,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        itemCount: tira.length,
        itemExtent: ancho,
        itemBuilder: (_, i) {
          final x = tira[i];
          return _CeldaTira(x: x, max: max, periodo: _periodo, alTocar: () => _abrir(txt(x, 'ref')));
        },
      ),
    );
  }

  Widget _rango(Map<String, dynamic> p) {
    final desde = txt(p, 'desde');
    final hasta = txt(p, 'hasta');
    final hoy = _leerDia(_hoy);
    final d = _leerDia(desde);
    final h = _leerDia(hasta);
    final n = d != null && h != null ? h.difference(d).inDays + 1 : 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: _vHueco,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const ValueKey('v_fechas'),
              borderRadius: BorderRadius.circular(12),
              onTap: _elegirFechas,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.date_range_rounded, size: 20, color: _vGris),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Desde y hasta', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _vGris)),
                          Text('${_fechaLarga(desde)} al ${_fechaLarga(hasta)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                        ],
                      ),
                    ),
                    Text('Cambiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _vAzul)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (dias, texto) in const [(7, 'Últimos 7 días'), (30, '30 días'), (90, '90 días')])
                ChoiceChip(
                  key: ValueKey('v_atajo_$dias'),
                  label: Text(texto),
                  selected: hoy != null && h == hoy && n == dias,
                  showCheckmark: false,
                  onSelected: (_) => _rangoUltimos(dias),
                  labelStyle: TextStyle(fontWeight: FontWeight.w700, color: hoy != null && h == hoy && n == dias ? pal.fondo : _vTinta),
                  selectedColor: _vTinta,
                  backgroundColor: _vPapel,
                  side: BorderSide(color: _vLinea),
                  shape: const StadiumBorder(),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Cómo fue por dentro ──

  Widget _panelEvolucion(Map<String, dynamic> evo) {
    final puntos = aListaDeMapas(evo['puntos']);
    var iMax = -1;
    var max = 0.0;
    for (var i = 0; i < puntos.length; i++) {
      final v = aNum(puntos[i]['total']);
      if (v > max) {
        max = v;
        iMax = i;
      }
    }
    final sel = _sel >= 0 && _sel < puntos.length ? _sel : iMax;
    final elegido = sel >= 0 ? puntos[sel] : null;
    return _Panel(
      titulo: txt(evo, 'titulo').isEmpty ? 'Cómo fue' : txt(evo, 'titulo'),
      sub: puntos.isEmpty ? null : 'Toca una barra para ver su monto',
      hijos: [
        if (max <= 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text('Sin ventas en este período.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _vGris)),
          )
        else ...[
          _Grafica(puntos: puntos, sel: sel, alElegir: (i) => setState(() => _sel = i)),
          if (elegido != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(child: Text(txt(elegido, 'largo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _vGris))),
                  Text(czUsd(elegido['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                  Text('  ·  ${czPlural(aInt(elegido['facturas']), 'factura', 'facturas')}', style: TextStyle(fontSize: 12.5, color: _vGris)),
                ],
              ),
            ),
        ],
      ],
    );
  }

  // ── Las tiendas ──

  Widget _panelTiendas(List<Map<String, dynamic>> tiendas, {bool elegidas = false}) {
    final max = tiendas.fold<double>(0, (m, x) => math.max(m, aNum(x['vendido'])));
    return _Panel(
      titulo: elegidas ? 'Las tiendas elegidas' : 'Por tienda',
      sub: tiendas.length > 1 ? 'Toca una para ver solo esa' : null,
      hijos: [
        for (var i = 0; i < tiendas.length; i++)
          _FilaTienda(
            key: ValueKey('v_tienda_${aInt(tiendas[i]['id'])}'),
            posicion: i + 1,
            t: tiendas[i],
            fraccion: max > 0 ? aNum(tiendas[i]['vendido']) / max : 0,
            alTocar: tiendas.length > 1 ? () => _elegirTienda(aInt(tiendas[i]['id'])) : null,
          ),
      ],
    );
  }

  // ── Cómo pagaron y la negociación (3 nov 2026, Marcos: «un filtro para traer las ventas y su método de pago») ──

  String _pct(dynamic v) => czNumero(aNum(v), 1).replaceFirst(RegExp(r',0$'), '');

  Widget _panelPagos(List<Map<String, dynamic>> lista) {
    final max = lista.fold<double>(0, (m, x) => math.max(m, aNum(x['monto'])));
    return _Panel(
      titulo: 'Cómo pagaron',
      sub: _metodo != null ? 'Toca el marcado para volver a verlas todas' : 'Lo que entró por cada método (sin el cambio devuelto). Toca uno para ver solo esas facturas',
      hijos: [
        if (lista.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text('Sin pagos en este período.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _vGris)),
          )
        else
          for (final x in lista)
            _FilaPago(
              key: ValueKey('v_pago_${txt(x, 'clave')}'),
              nombre: txt(x, 'nombre'),
              monto: aNum(x['monto']),
              // «Por cobrar» cuenta facturas con saldo; los métodos, pagos (no facturas: una se paga con varios).
              pie: txt(x, 'clave') == 'por_cobrar'
                  ? czPlural(aInt(x['facturas']), 'factura con saldo', 'facturas con saldo')
                  : '${x['pct'] == null ? '' : '${_pct(x['pct'])} % de lo cobrado · '}${czPlural(aInt(x['pagos']), 'pago', 'pagos')}',
              fraccion: max > 0 ? aNum(x['monto']) / max : 0,
              elegida: _metodo == txt(x, 'clave'),
              apagada: txt(x, 'clave') == 'por_cobrar',
              alTocar: () => _elegirMetodo(txt(x, 'clave')),
            ),
      ],
    );
  }

  Widget _panelNegociaciones(List<Map<String, dynamic>> lista) {
    final max = lista.fold<double>(0, (m, x) => math.max(m, aNum(x['vendido'])));
    return _Panel(
      titulo: 'Negociación',
      sub: _negociacion != null ? 'Toca la marcada para volver a verlas todas' : 'Contado o crédito, en divisa o a BCV. Las ventas de tienda no la registran',
      hijos: [
        for (final x in lista)
          _FilaPago(
            key: ValueKey('v_neg_${txt(x, 'clave')}'),
            nombre: txt(x, 'nombre'),
            monto: aNum(x['vendido']),
            pie: '${_pct(x['pct'])} % de lo vendido · ${czPlural(aInt(x['facturas']), 'factura', 'facturas')}',
            fraccion: max > 0 ? aNum(x['vendido']) / max : 0,
            elegida: _negociacion == txt(x, 'clave'),
            alTocar: () => _elegirNegociacion(txt(x, 'clave')),
          ),
      ],
    );
  }

  // ── Las facturas ──

  Widget _panelFacturas() {
    final q = _q.text.trim();
    final quedan = _facTotal - _fac.length;
    final sub = !_facLista
        ? null
        : '${czPlural(_facTotal, 'factura', 'facturas')} · ${czUsd(_facSuma)}${_parcial ? ' · solo las que puedes ver' : ''}';
    return KeyedSubtree(
      key: _claveFacturas,
      child: _Panel(
        titulo: 'Facturas',
        sub: sub,
        hijos: [
          TextField(
            key: const ValueKey('v_fac_q'),
            controller: _q,
            onChanged: _buscar,
            textInputAction: TextInputAction.search,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            maxLength: 60,
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Buscar por número o cliente',
              prefixIcon: Icon(Icons.search_rounded, color: _vGris),
              filled: true,
              fillColor: _vHueco,
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 6),
          if (_facError != null && _fac.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                children: [
                  Text(_facError!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: _vRojo)),
                  TextButton(onPressed: () => _cargarFacturas(primera: true), child: const Text('Reintentar')),
                ],
              ),
            )
          else if (!_facLista)
            const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)))
          else if (_fac.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(q.isNotEmpty ? 'Nada coincide con «$q» en este período.' : 'No hay facturas en este período.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _vGris)),
            )
          else ...[
            for (var i = 0; i < _fac.length; i++) ...[
              if (i > 0) Divider(height: 1, color: _vLinea),
              _FilaFactura(key: ValueKey('v_fac_${aInt(_fac[i]['id'])}'), f: _fac[i], conHora: _periodo == 'dia', alTocar: () => _verFactura(_fac[i])),
            ],
            if (quedan > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                  key: const ValueKey('v_fac_mas'),
                  onPressed: _facCargando ? null : () => _cargarFacturas(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    side: BorderSide(color: _vLinea),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: _facCargando
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text('Ver ${czNumero(math.min(quedan, 40), 0)} más de ${czNumero(quedan, 0)}', style: TextStyle(fontWeight: FontWeight.w800, color: _vTinta)),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// ── Piezas ──

/// Un panel de la página: blanco, con su título y su línea de ayuda. Sin tarjetas dentro de tarjetas.
class _Panel extends StatelessWidget {
  const _Panel({this.titulo, this.sub, required this.hijos, this.relleno = const EdgeInsets.fromLTRB(16, 14, 16, 16)});

  final String? titulo;
  final String? sub;
  final List<Widget> hijos;
  final EdgeInsets relleno;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: relleno,
      decoration: BoxDecoration(
        color: _vPapel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _vLinea),
        boxShadow: const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null) Semantics(header: true, child: Text(titulo!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _vTinta, letterSpacing: -0.2))),
          if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: TextStyle(fontSize: 12.5, color: _vGris, fontFeatures: _tabular))),
          if (titulo != null) const SizedBox(height: 12),
          ...hijos,
        ],
      ),
    );
  }
}

class _Segmentado extends StatelessWidget {
  const _Segmentado({required this.valor, required this.opciones, required this.alElegir});

  final String valor;
  final List<(String, String)> opciones;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _vPapel, borderRadius: BorderRadius.circular(999), border: Border.all(color: _vLinea)),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: Semantics(
                button: true,
                selected: o.$1 == valor,
                child: Material(
                  key: ValueKey('v_per_${o.$1}'),
                  color: o.$1 == valor ? _vTinta : Colors.transparent,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: () => alElegir(o.$1),
                    child: SizedBox(
                      height: 38,
                      child: Center(
                        child: Text(o.$2,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: o.$1 == valor ? pal.fondo : _vGris)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Las tiendas que el servidor de verdad filtró: `filtros` (7 nov 2026) o, de un servidor de antes, `filtro`.
List<Map<String, dynamic>> tiendasFiltradas(Map<String, dynamic> d) {
  if (d['filtros'] is List) return aListaDeMapas(d['filtros']);
  return d['filtro'] is Map ? [aMapa(d['filtro'])] : const [];
}

/// «ABANICO», «ABANICO y CARVAJAL», «ABANICO, CARVAJAL y JUNCAL».
String nombresDeTiendas(List<Map<String, dynamic>> tiendas) {
  final n = tiendas.map((t) => txt(t, 'nombre')).toList();
  return n.length < 2 ? (n.isEmpty ? '' : n.first) : '${n.sublist(0, n.length - 1).join(', ')} y ${n.last}';
}

/// El botón de la tienda en la cabecera: «Todas», la elegida o «3 tiendas» (en tinta). Los nombres enteros van en la
/// lectura.
class _BotonTienda extends StatelessWidget {
  const _BotonTienda({required this.nombre, required this.alTocar, this.todas = ''});

  final String? nombre;
  final VoidCallback alTocar;

  /// Los nombres de todas las elegidas, para el lector de pantalla.
  final String todas;

  @override
  Widget build(BuildContext context) {
    final on = nombre != null;
    return Semantics(
      button: true,
      label: 'Tienda: ${on ? (todas.isEmpty ? nombre : todas) : 'todas'}. Toca para elegir',
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('v_tsel'),
        color: on ? _vTinta : _vPapel,
        shape: StadiumBorder(side: BorderSide(color: on ? _vTinta : _vLinea)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150, minHeight: 38),
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.storefront_outlined, size: 18, color: on ? pal.fondo : _vTinta),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(nombre ?? 'Todas',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: on ? pal.fondo : _vTinta)),
                  ),
                  Icon(Icons.expand_more_rounded, size: 18, color: on ? pal.fondo : _vGris),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Elegir las tiendas: «Todas las tiendas» (aplica al instante) y una casilla por tienda; se marcan varias y «Ver»
/// aplica. Como la hoja de la web (`chat/ventas`).
class _HojaTiendas extends StatefulWidget {
  const _HojaTiendas({required this.ubicaciones, required this.elegidas});

  final List<Map<String, dynamic>> ubicaciones;
  final List<int> elegidas;

  @override
  State<_HojaTiendas> createState() => _HojaTiendasState();
}

class _HojaTiendasState extends State<_HojaTiendas> {
  late final List<int> _sel = [...widget.elegidas];

  void _alternar(int id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_sel.remove(id)) _sel.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = _sel.length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
              child: Text('Tiendas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _vTinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Marca una o varias para ver lo que vendieron juntas.', style: TextStyle(fontSize: 13, color: _vGris)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                children: [
                  ListTile(
                    key: const ValueKey('v_tienda_todas'),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(Icons.storefront_outlined, color: n == 0 ? _vTinta : _vGris),
                    title: Text('Todas las tiendas', style: TextStyle(fontWeight: n == 0 ? FontWeight.w800 : FontWeight.w600, color: _vTinta)),
                    trailing: n == 0 ? Icon(Icons.check_rounded, color: _vTinta) : null,
                    onTap: () => Navigator.of(context).pop(const <int>[]),
                  ),
                  Divider(height: 9, indent: 12, endIndent: 12, color: _vLinea),
                  for (final u in widget.ubicaciones) _fila(aInt(u['id']), txt(u, 'nombre')),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: _vLinea))),
              child: FilledButton(
                key: const ValueKey('v_tiendas_ver'),
                onPressed: () => Navigator.of(context).pop(List<int>.of(_sel)),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: _vTinta, foregroundColor: pal.fondo),
                child: Text(
                  n == 0 ? 'Ver todas las tiendas' : (n == 1 ? 'Ver esta tienda' : 'Ver estas $n tiendas'),
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fila(int id, String nombre) {
    final marcada = _sel.contains(id);
    return Semantics(
      checked: marcada,
      button: true,
      label: nombre,
      excludeSemantics: true,
      child: Material(
        color: marcada ? _vHueco : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: ValueKey('v_hoja_tienda_$id'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => _alternar(id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
              child: Row(
                children: [
                  Checkbox(value: marcada, activeColor: _vTinta, checkColor: pal.fondo, onChanged: (_) => _alternar(id)),
                  Expanded(child: Text(nombre, style: TextStyle(fontSize: 15, fontWeight: marcada ? FontWeight.w800 : FontWeight.w600, color: _vTinta))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que filtra la pantalla, con su forma de quitarlo: «Solo GHMOIL ✕», «Pagadas con Pago móvil ✕», «Crédito · BCV ✕».
class _ChipQuitar extends StatelessWidget {
  const _ChipQuitar({required this.clave, required this.icono, required this.texto, required this.ayuda, required this.alQuitar});

  final String clave;
  final IconData icono;
  final String texto;
  final String ayuda;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    return InputChip(
      key: ValueKey(clave),
      avatar: Icon(icono, size: 17, color: pal.fondo),
      label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis),
      labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.fondo),
      backgroundColor: _vTinta,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      deleteIcon: Icon(Icons.close_rounded, size: 16, color: pal.fondo),
      deleteButtonTooltipMessage: ayuda,
      onDeleted: alQuitar,
    );
  }
}

/// Una fila de «Cómo pagaron» o de «Negociación», como la de una tienda: el nombre y el monto, la barra y su parte. La
/// elegida, marcada; tocarla otra vez quita el filtro. «Por cobrar» lleva la barra apagada: no es dinero que entró.
class _FilaPago extends StatelessWidget {
  const _FilaPago({
    super.key,
    required this.nombre,
    required this.monto,
    required this.pie,
    required this.fraccion,
    required this.elegida,
    required this.alTocar,
    this.apagada = false,
  });

  final String nombre;
  final double monto;
  final String pie;
  final double fraccion;
  final bool elegida;
  final bool apagada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final barra = elegida ? _vTinta : (apagada ? _vBarra : _vBarra2);
    return Semantics(
      button: true,
      selected: elegida,
      label: '$nombre: ${czUsd(monto)}, $pie. ${elegida ? 'Toca para quitar el filtro' : 'Toca para ver solo esas facturas'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: alTocar,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              decoration: BoxDecoration(
                color: elegida ? _vHueco : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: elegida ? _vTinta : Colors.transparent, width: 1.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _vTinta))),
                      const SizedBox(width: 10),
                      Text(czUsd(monto), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Stack(
                      children: [
                        Container(height: 6, color: elegida ? _vLinea : _vHueco),
                        FractionallySizedBox(
                          widthFactor: fraccion.clamp(0.0, 1.0),
                          child: Container(height: 6, decoration: BoxDecoration(color: barra, borderRadius: BorderRadius.circular(99))),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(pie, style: TextStyle(fontSize: 12, color: _vGris, fontFeatures: _tabular)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un día (o mes, o año) de la tira: su barra, su nombre y su número. El abierto, en tinta; hoy, con su punto.
class _CeldaTira extends StatelessWidget {
  const _CeldaTira({required this.x, required this.max, required this.periodo, required this.alTocar});

  final Map<String, dynamic> x;
  final double max;
  final String periodo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final abierto = aBool(x['abierto']);
    final hoy = aBool(x['hoy']);
    final total = aNum(x['total']);
    final alto = max > 0 ? math.max(3.0, total / max * 62) : 3.0;
    final arriba = txt(x, 'arriba');
    final abajo = txt(x, 'abajo');
    final mes = txt(x, 'mes');
    final nombre = periodo == 'dia' ? '$arriba $abajo' : (periodo == 'mes' ? '$arriba ${abajo.isEmpty ? txt(x, 'ref').substring(0, math.min(4, txt(x, 'ref').length)) : abajo}' : arriba);
    final barra = abierto ? _vTinta : (total <= 0 ? _vLinea : _vBarra);
    return Semantics(
      button: true,
      selected: abierto,
      label: '$nombre${hoy ? ' (hoy)' : ''}: ${czUsd(total)}, ${czPlural(aInt(x['facturas']), 'factura', 'facturas')}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('v_tira_${txt(x, 'ref')}'),
        borderRadius: BorderRadius.circular(14),
        onTap: abierto ? null : alTocar,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.only(top: 4, bottom: 6),
          decoration: abierto ? BoxDecoration(color: _vHueco, borderRadius: BorderRadius.circular(14)) : null,
          child: Column(
            children: [
              SizedBox(
                height: 14,
                child: mes.isEmpty ? null : Text(mes, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _vAzul, letterSpacing: 0.3)),
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    width: periodo == 'dia' ? 16 : 22,
                    height: alto,
                    decoration: BoxDecoration(color: barra, borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2))),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(arriba, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: abierto ? _vTinta : _vGris)),
              Text(abajo.isEmpty ? ' ' : abajo,
                  maxLines: 1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: abierto ? _vTinta : _vGris, fontFeatures: _tabular)),
              const SizedBox(height: 3),
              Container(width: 5, height: 5, decoration: hoy ? BoxDecoration(color: _vVerde, shape: BoxShape.circle) : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo vendido, grande: rueda hasta su valor al cambiar de período (la señal de la pantalla) con una salida exponencial,
/// y sin moverse si el teléfono pide menos movimiento.
class _MontoRodante extends StatelessWidget {
  const _MontoRodante({required this.valor});

  final double valor;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: valor),
      duration: quieto ? Duration.zero : const Duration(milliseconds: 620),
      curve: Curves.easeOutExpo,
      builder: (_, v, __) => SizedBox(
        height: 50,
        child: Align(alignment: Alignment.centerLeft, child: MontoCz((v * 100).round() / 100, tamano: 42, color: _vTinta)),
      ),
    );
  }
}

/// Cómo va contra el anterior: «+12,5 %» en verde (o rojo) y el monto de comparación; sin nada antes, lo dice.
class _Comparacion extends StatelessWidget {
  const _Comparacion(this.a);

  final Map<String, dynamic> a;

  @override
  Widget build(BuildContext context) {
    final pct = aNumONulo(a['pct']);
    final texto = txt(a, 'texto');
    if (pct == null) {
      final t = texto.isEmpty ? 'El período anterior' : '${texto[0].toUpperCase()}${texto.substring(1)}';
      return Text('$t: sin ventas para comparar', style: TextStyle(fontSize: 13.5, color: _vGris));
    }
    final igual = pct.abs() < 0.05;
    final color = igual ? _vGris : (pct > 0 ? _vVerde : _vRojo);
    final velo = igual ? _vHueco : (pct > 0 ? _vVerdeVelo : _vRojoVelo);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(999)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(igual ? Icons.remove_rounded : (pct > 0 ? Icons.north_east_rounded : Icons.south_east_rounded), size: 15, color: color),
              const SizedBox(width: 3),
              Text(_pctTxt(pct), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: color, fontFeatures: _tabular)),
            ],
          ),
        ),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: texto),
            TextSpan(text: ' (${czUsd(a['vendido'])})', style: const TextStyle(fontFeatures: _tabular)),
          ]),
          style: TextStyle(fontSize: 13.5, color: _vGris),
        ),
      ],
    );
  }
}

/// Las devoluciones y el neto, o que no hubo.
class _Neto extends StatelessWidget {
  const _Neto(this.t);

  final Map<String, dynamic> t;

  @override
  Widget build(BuildContext context) {
    final n = aInt(t['devoluciones_n']);
    // Con un filtro de pago el servidor no cuenta las devoluciones (`devoluciones_aplica`): no tienen método ni negociación.
    final aplica = t['devoluciones_aplica'] != false;
    return Container(
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: _vLinea))),
      child: !aplica
          ? Text('Con este filtro no se cuentan las devoluciones: no tienen método de pago ni negociación.',
              style: TextStyle(fontSize: 13, color: _vGris, height: 1.4))
          : n == 0
          ? Text('Sin devoluciones en este período', style: TextStyle(fontSize: 13, color: _vGris))
          : Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(czPlural(n, 'devolución', 'devoluciones'), style: TextStyle(fontSize: 14, color: _vGris))),
                    Text('−${czUsd(t['devoluciones'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _vRojo, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(child: Text('Neto', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vTinta))),
                    Text(czUsd(t['neto']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                  ],
                ),
              ],
            ),
    );
  }
}

/// La gráfica de cómo fue: columnas que nacen de una línea, la elegida en tinta y su monto encima; el eje a la
/// izquierda, como la de la web. Lo que aún no llega (la hora que no ha pasado), apagado.
class _Grafica extends StatelessWidget {
  const _Grafica({required this.puntos, required this.sel, required this.alElegir});

  final List<Map<String, dynamic>> puntos;
  final int sel;
  final ValueChanged<int> alElegir;

  static const _izq = 44.0;
  static const _alto = 176.0;

  @override
  Widget build(BuildContext context) {
    final total = puntos.where((p) => aNum(p['total']) > 0.004).map((p) => '${txt(p, 'largo')}, ${czUsd(p['total'])}').join('; ');
    return Semantics(
      label: total.isEmpty ? 'Sin ventas' : total,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, caja) {
          final ancho = caja.maxWidth;
          return GestureDetector(
            key: const ValueKey('v_graf'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (e) {
              if (puntos.isEmpty) return;
              final hueco = (ancho - _izq - 4) / puntos.length;
              final i = ((e.localPosition.dx - _izq) / hueco).floor();
              if (i >= 0 && i < puntos.length) alElegir(i);
            },
            child: CustomPaint(
              size: Size(ancho, _alto),
              painter: _PintorGrafica(
                puntos: puntos,
                sel: sel,
                izq: _izq,
                tinta: _vTinta,
                barra: _vBarra2,
                apagada: _vLinea,
                linea: _vLinea,
                gris: _vGris,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PintorGrafica extends CustomPainter {
  _PintorGrafica({required this.puntos, required this.sel, required this.izq, required this.tinta, required this.barra, required this.apagada, required this.linea, required this.gris});

  final List<Map<String, dynamic>> puntos;
  final int sel;
  final double izq;
  final Color tinta;
  final Color barra;
  final Color apagada;
  final Color linea;
  final Color gris;

  void _texto(Canvas c, String t, Offset o, {required TextStyle estilo, TextAlign alinear = TextAlign.left, double? ancho}) {
    final tp = TextPainter(text: TextSpan(text: t, style: estilo), textDirection: TextDirection.ltr, textAlign: alinear, maxLines: 1)..layout(maxWidth: ancho ?? 200);
    final dx = switch (alinear) {
      TextAlign.right => o.dx - tp.width,
      TextAlign.center => o.dx - tp.width / 2,
      _ => o.dx,
    };
    tp.paint(c, Offset(dx, o.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const arriba = 24.0, abajo = 22.0, der = 4.0;
    final alto = size.height - arriba - abajo;
    final base = arriba + alto;
    final n = puntos.isEmpty ? 1 : puntos.length;
    final hueco = (size.width - izq - der) / n;
    final ancho = math.max(3.0, math.min(22.0, hueco * 0.62));
    var max = 0.0;
    for (final p in puntos) {
      max = math.max(max, aNum(p['total']));
    }
    final tope = _escala(max);
    final y = (double v) => base - (v / tope) * alto;
    final eje = TextStyle(fontSize: 10.5, color: gris, fontFeatures: _tabular);

    // Las líneas del eje: 0, la mitad y el tope.
    final pLinea = Paint()
      ..color = linea
      ..strokeWidth = 1;
    for (final v in [0.0, tope / 2, tope]) {
      canvas.drawLine(Offset(izq, y(v)), Offset(size.width - der, y(v)), pLinea);
      _texto(canvas, czCompacto(v), Offset(izq - 6, y(v)), estilo: eje, alinear: TextAlign.right, ancho: izq - 6);
    }

    // Las etiquetas de abajo, sin pisarse: una de cada [paso].
    final paso = math.max(1, (n / math.max(1, (size.width - izq) / 34)).ceil());
    for (var i = 0; i < puntos.length; i++) {
      final p = puntos[i];
      final v = aNum(p['total']);
      final cx = izq + hueco * (i + 0.5);
      final futuro = aBool(p['futuro']);
      final elegido = i == sel;
      if (v > 0) {
        final r = RRect.fromRectAndCorners(
          Rect.fromLTRB(cx - ancho / 2, math.min(y(v), base - 2), cx + ancho / 2, base),
          topLeft: Radius.circular(math.min(5, ancho / 2)),
          topRight: Radius.circular(math.min(5, ancho / 2)),
        );
        canvas.drawRRect(r, Paint()..color = elegido ? tinta : (futuro ? apagada : barra));
      }
      if (elegido && v > 0) {
        _texto(canvas, czCompacto(v), Offset(cx, math.max(8, y(v) - 10)),
            estilo: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tinta, fontFeatures: _tabular), alinear: TextAlign.center);
      }
      if (i % paso == 0 || elegido) {
        _texto(canvas, txt(p, 'etiqueta'), Offset(cx, base + abajo / 2 + 2),
            estilo: TextStyle(fontSize: 10.5, fontWeight: elegido ? FontWeight.w800 : FontWeight.w500, color: elegido ? tinta : gris), alinear: TextAlign.center);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PintorGrafica old) => old.puntos != puntos || old.sel != sel || old.tinta != tinta || old.barra != barra;
}

/// Una tienda: su puesto, su nombre con la barra de lo vendido y, a la derecha, el monto y su parte del grupo.
class _FilaTienda extends StatelessWidget {
  const _FilaTienda({super.key, required this.posicion, required this.t, required this.fraccion, this.alTocar});

  final int posicion;
  final Map<String, dynamic> t;
  final double fraccion;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final pct = aNum(t['pct']);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Text('$posicion', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _vGris, fontFeatures: _tabular)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(t, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _vTinta)),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Stack(
                      children: [
                        Container(height: 6, color: _vHueco),
                        FractionallySizedBox(
                          widthFactor: fraccion.clamp(0.0, 1.0),
                          child: Container(height: 6, decoration: BoxDecoration(color: posicion == 1 ? _vTinta : _vBarra2, borderRadius: BorderRadius.circular(99))),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(czUsd(t['vendido']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                const SizedBox(height: 2),
                Text('${czNumero(pct, 1).replaceFirst(RegExp(r',0$'), '')} % · ${czPlural(aInt(t['facturas']), 'fact.', 'fact.')}',
                    style: TextStyle(fontSize: 11.5, color: _vGris, fontFeatures: _tabular)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Una factura de la lista: la hora (o el día), el número y el cliente, la tienda y quien vendió, el total y si se debe.
class _FilaFactura extends StatelessWidget {
  const _FilaFactura({super.key, required this.f, required this.conHora, required this.alTocar});

  final Map<String, dynamic> f;
  final bool conHora;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final fecha = txt(f, 'fecha');
    final (h, ap) = _hora(fecha);
    final estado = _estadoTexto(txt(f, 'estado'));
    // Como la web: con qué se pagó y la negociación primero («Pago móvil + Tarjeta · Crédito · BCV»), luego dónde y quién.
    final debajo = [txt(f, 'pagos'), txt(f, 'negociacion'), txt(f, 'tienda'), txt(f, 'vendedor')].where((s) => s.isNotEmpty).join(' · ');
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 52,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(conHora ? h : _diaMes(fecha), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                  Text(conHora ? ap : (h.isEmpty ? '' : '$h $ap'), style: TextStyle(fontSize: 10.5, color: _vGris, fontFeatures: _tabular)),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(f, 'cliente'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _vTinta)),
                  const SizedBox(height: 1),
                  Text('N° ${txt(f, 'numero')}${debajo.isEmpty ? '' : ' · $debajo'}',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: _vGris, height: 1.35)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(czUsd(f['total']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
                if (estado.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Pastilla(estado, fondo: estado == 'Abonada' ? pal.claro(const Color(0xFFDBEAFE)) : _vAmbarVelo, letra: estado == 'Abonada' ? _vAzul : _vAmbar),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── La hoja de una factura ──

/// La hoja de una factura con cada producto y su foto, para «Ventas» y para otras pantallas de Mi panel: la meta de la
/// tienda (0.9.31) la pide por su [ruta] (`mi-panel/meta-tienda/factura`), que no exige los totales del tablero.
Future<void> abrirHojaFactura(
  BuildContext context,
  Api api, {
  required int id,
  required String numero,
  String ruta = '/mi-panel/ventas/factura',
  String destacarProducto = '',
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: _vPapel,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (_, scroll) => _HojaFactura(
        api: api,
        id: id,
        numero: numero,
        ruta: ruta,
        scroll: scroll,
        destacarProducto: destacarProducto,
      ),
    ),
  );
}

/// Una fila de la lista de facturas de «Ventas» (la hora, el cliente, cómo se pagó y el total), para otras pantallas.
class FilaFacturaVentas extends StatelessWidget {
  const FilaFacturaVentas({super.key, required this.f, required this.alTocar});

  final Map<String, dynamic> f;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => _FilaFactura(f: f, conHora: true, alTocar: alTocar);
}

/// Una factura entera (`mi-panel/ventas/factura/{id}`, o la [ruta] que se le dé): quién, dónde, la negociación y cada
/// producto con su foto.
class _HojaFactura extends StatefulWidget {
  const _HojaFactura({
    required this.api,
    required this.id,
    required this.numero,
    required this.scroll,
    this.ruta = '/mi-panel/ventas/factura',
    this.destacarProducto = '',
  });

  final Api api;
  final int id;
  final String numero;
  final ScrollController scroll;
  final String ruta;
  final String destacarProducto;

  @override
  State<_HojaFactura> createState() => _HojaFacturaState();
}

class _HojaFacturaState extends State<_HojaFactura> {
  Map<String, dynamic>? _f;
  String? _error;
  bool _bajandoPdf = false;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  Future<void> _pedir() async {
    setState(() => _error = null);
    final ruta = '${widget.ruta}/${widget.id}';
    if (_f == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _f == null) {
        setState(() => _f = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (mounted) setState(() => _f = r);
    } on ApiError catch (e) {
      if (mounted && _f == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
  }

  bool get _conPdf => widget.ruta == '/mi-panel/ventas/factura' && widget.id > 0;

  Future<void> _pdf({required bool compartir}) async {
    final f = _f;
    if (f == null || _bajandoPdf) return;
    final numero = txt(f, 'numero').isEmpty ? '${widget.id}' : txt(f, 'numero');
    final cliente = txt(f, 'cliente').isEmpty ? 'Cliente' : txt(f, 'cliente');
    String limpio(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
    final nombreArchivo = 'Factura_${limpio(numero)}_-_${limpio(cliente)}.pdf'.replaceAll(' ', '_');
    final texto = 'Hola ${limpio(cliente)}, te compartimos tu Factura N.º $numero por ${czUsd(f['total'])}.';
    final mensajero = ScaffoldMessenger.maybeOf(context);
    setState(() => _bajandoPdf = true);
    try {
      final dir = await getTemporaryDirectory();
      final archivo = await widget.api.descargar('$apiBase/mi-panel/ventas/factura/${widget.id}/pdf', File('${dir.path}/$nombreArchivo'));
      if (!mounted) return;
      if (compartir) {
        await SharePlus.instance.share(ShareParams(
          files: [XFile(archivo.path, mimeType: 'application/pdf')],
          text: texto,
          subject: 'Factura N.º $numero',
        ));
      } else {
        final r = await OpenFilex.open(archivo.path, type: 'application/pdf');
        if (!mounted) return;
        if (r.type == ResultType.noAppToOpen) {
          await SharePlus.instance.share(ShareParams(
            files: [XFile(archivo.path, mimeType: 'application/pdf')],
            text: texto,
            subject: 'Factura N.º $numero',
          ));
        } else if (r.type != ResultType.done) {
          mensajero
            ?..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el PDF.' : r.message)));
        }
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se pudo bajar el PDF.' : e.mensaje, mal: true);
    } catch (_) {
      if (mounted) avisoCorto(context, 'No se pudo generar el PDF de la factura.', mal: true);
    } finally {
      if (mounted) setState(() => _bajandoPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    final numero = f == null ? widget.numero : txt(f, 'numero');
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
      children: [
        Semantics(header: true, child: Text('Factura N° $numero', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _vTinta, letterSpacing: -0.3))),
        if (f == null)
          Padding(padding: const EdgeInsets.only(top: 24), child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _pedir))
        else
          ..._contenido(f),
      ],
    );
  }

  List<Widget> _contenido(Map<String, dynamic> f) {
    final lineas = aListaDeMapas(f['lineas']);
    final pagos = aListaDeMapas(f['pagos']);
    final estado = _estadoTexto(txt(f, 'estado'));
    final cliente = txt(f, 'cliente') + (txt(f, 'codigo').isEmpty ? '' : ' · ${txt(f, 'codigo')}');
    final datos = <(String, String)>[
      ('Cliente', cliente),
      if (txt(f, 'tienda').isNotEmpty) ('Tienda', txt(f, 'tienda')),
      if (txt(f, 'vendedor').isNotEmpty) ('Facturó', txt(f, 'vendedor')),
      if (txt(f, 'agente').isNotEmpty) ('Vendedor', txt(f, 'agente')),
      if (txt(f, 'negociacion').isNotEmpty) ('Negociación', txt(f, 'negociacion')),
      ('Estado', estado.isEmpty ? 'Pagada' : estado),
    ];
    final subtotal = aNum(f['subtotal']);
    final total = aNum(f['total']);
    return [
      if (esRespuestaOffline(f))
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 8),
          child: BannerDatosOffline(guardadoEn: fechaRespuestaOffline(f), alReintentar: _pedir),
        ),
      Padding(padding: const EdgeInsets.only(top: 2), child: Text(fechaErp(txt(f, 'fecha')), style: TextStyle(fontSize: 13, color: _vGris))),
      if (_conPdf) ...[
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('v_fac_pdf_btn'),
                onPressed: _bajandoPdf ? null : () => _pdf(compartir: true),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
                icon: _bajandoPdf
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.share_rounded, size: 19),
                label: Text(_bajandoPdf ? 'Generando PDF…' : 'Compartir PDF por WhatsApp'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              key: const ValueKey('v_fac_pdf_abrir'),
              tooltip: 'Abrir PDF',
              onPressed: _bajandoPdf ? null : () => _pdf(compartir: false),
              style: IconButton.styleFrom(
                minimumSize: const Size(44, 44),
                side: BorderSide(color: _vLinea),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
              icon: Icon(Icons.picture_as_pdf_outlined, color: _vTinta, size: 20),
            ),
          ],
        ),
      ],
      const SizedBox(height: 14),
      for (final (k, v) in datos)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 104, child: Text(k, style: TextStyle(fontSize: 13.5, color: _vGris))),
              Expanded(child: Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vTinta))),
            ],
          ),
        ),
      const SizedBox(height: 10),
      Divider(height: 1, color: _vLinea),
      // Cada pago, con su método y su monto (el cambio devuelto, en negativo), como la web. Un servidor de antes del
      // 3 nov 2026 no lo manda.
      if (f.containsKey('pagos')) ...[
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 4),
          child: Text('Cómo se pagó', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _vTinta)),
        ),
        if (pagos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('Sin pagos todavía: está por cobrar.', style: TextStyle(fontSize: 13.5, color: _vGris)),
          )
        else
          for (final x in pagos)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(x, 'metodo'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vTinta)),
                        if (txt(x, 'fecha').isNotEmpty) Text(_fechaLarga(txt(x, 'fecha')), style: TextStyle(fontSize: 12, color: _vGris, fontFeatures: _tabular)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(czUsd(x['monto']),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: aNum(x['monto']) < 0 ? _vRojo : _vTinta, fontFeatures: _tabular)),
                ],
              ),
            ),
        const SizedBox(height: 8),
        Divider(height: 1, color: _vLinea),
      ],
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(czPlural(lineas.length, 'producto', 'productos'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _vTinta)),
      ),
      for (final l in lineas) _LineaFactura(l, destacarProducto: widget.destacarProducto),
      const SizedBox(height: 8),
      Divider(height: 1, color: _vLinea),
      const SizedBox(height: 10),
      if ((subtotal - total).abs() > 0.009)
        Row(
          children: [
            Expanded(child: Text('Suma de las líneas', style: TextStyle(fontSize: 13.5, color: _vGris))),
            Text(czUsd(subtotal), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vGris, fontFeatures: _tabular)),
          ],
        ),
      Row(
        children: [
          Expanded(child: Text('Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _vTinta))),
          Text(czUsd(total), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: _vTinta, fontFeatures: _tabular)),
        ],
      ),
    ];
  }
}

class _LineaFactura extends StatelessWidget {
  const _LineaFactura(this.l, {this.destacarProducto = ''});

  final Map<String, dynamic> l;
  final String destacarProducto;

  @override
  Widget build(BuildContext context) {
    final nombre = txt(l, 'producto') + (txt(l, 'variante').isEmpty ? '' : ' · ${txt(l, 'variante')}');
    final buscado = destacarProducto.trim().toLowerCase();
    final esDestacada = buscado.isNotEmpty &&
        (nombre.trim().toLowerCase() == buscado || txt(l, 'producto').trim().toLowerCase() == buscado);
    final cant = aNum(l['cantidad']);
    final desc = aNumONulo(l['descuento_pct']);
    final devuelto = aNum(l['devuelto']);
    return Container(
      key: esDestacada ? const ValueKey('v_fac_linea_seleccionada') : null,
      margin: esDestacada ? const EdgeInsets.symmetric(vertical: 4) : EdgeInsets.zero,
      padding: esDestacada ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10) : const EdgeInsets.symmetric(vertical: 8),
      decoration: esDestacada
          ? BoxDecoration(
              color: pal.claro(const Color(0xFFEFF6FF)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FotoProducto(txt(l, 'imagen'), lado: 54, nombre: txt(l, 'producto')),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: nombre),
                      if (esDestacada) ...[
                        const TextSpan(text: ' '),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(color: _vAzul, borderRadius: BorderRadius.circular(999)),
                            child: const Text(
                              'Seleccionado',
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _vTinta, height: 1.25),
                ),
                if (txt(l, 'sku').isNotEmpty) Text('Cód. ${txt(l, 'sku')}', style: TextStyle(fontSize: 12, color: _vGris)),
                const SizedBox(height: 2),
                Text('${_cantidad(cant)} ${txt(l, 'unidad')} × ${czUsd(l['precio'])}'.replaceAll('  ', ' '),
                    style: TextStyle(fontSize: 12.5, color: _vGris, fontFeatures: _tabular)),
                if ((desc != null && desc > 0) || devuelto > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (desc != null && desc > 0) Pastilla('Desc. ${czNumero(desc, 2).replaceFirst(RegExp(r',?0+$'), '')} %', fondo: _vAmbarVelo, letra: _vAmbar),
                        if (devuelto > 0) Pastilla('Devuelto ${_cantidad(devuelto)}', fondo: _vRojoVelo, letra: _vRojo),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(czUsd(l['importe']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _vTinta, fontFeatures: _tabular)),
        ],
      ),
    );
  }
}
