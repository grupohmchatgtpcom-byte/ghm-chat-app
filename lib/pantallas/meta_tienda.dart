import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart' show czNumero, czPlural, czUsd;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'cashea.dart' show MontoCz;
import 'meta_tienda_gestion.dart';
import 'meta_tienda_productos.dart';
import 'ventas.dart' show FilaFacturaVentas, abrirHojaFactura;

// «Meta de la tienda» de Mi panel (app 0.9.31, 9 nov 2026). El usuario: «un dashboard de metas para las tiendas, que puedan
// ver cuánto han vendido y cuánto les falta para la meta, y cuántos productos deben vender para alcanzarla… y en el chat
// poder ver las facturas de su día». Es la página de la web (`chat/metas_tienda.blade.php`, el «Anillo y tira del mes» que
// eligió el usuario) en nativo: el anillo que se llena con el % del mes, lo que falta en $, en productos y por día, en
// cuánto cierra al ritmo de los días cerrados; la tira de los días del mes contra la raya de lo que toca vender por día
// (tocar un día abre sus facturas, y una factura, lo que se vendió con sus fotos); y lo que más vende la tienda.
//
// Todas las cuentas son del servidor (`App\Metas\MetaTienda`, por `mi-panel/meta-tienda/*` con los métodos de la web): aquí
// solo se pinta lo que llega. La ve quien tiene la tienda entre sus ubicaciones y solo si la tienda tiene meta ese mes.

// ── El mundo de la página (`:root` de `chat/metas_tienda.blade.php`), con sus capas de noche ──

Color get _mSuelo => pal.pantalla(const Color(0xFFF1F5F9));
Color get _mPapel => pal.tarjeta;
Color get _mHueco => pal.claro(const Color(0xFFF1F5F9));
Color get _mTinta => pal.tinta;
Color get _mGris => pal.gris;
Color get _mLinea => pal.claro(const Color(0xFFE2E8F0));
Color get _mBarra => pal.claro(const Color(0xFFCBD5E1));
Color get _mRaya => pal.nocturno ? pal.gris2 : const Color(0xFF64748B);
Color get _mVerde => pal.oscuro(const Color(0xFF15803D));
Color get _mVerdeVivo => pal.oscuro(const Color(0xFF16A34A));
Color get _mVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _mRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _mRojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _mAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _mAmbarVelo => pal.claro(const Color(0xFFFEF3C7));
// El botón de ranking en cabecera.
Color get _mCopa => pal.oscuro(const Color(0xFFB45309));

const _tabular = [FontFeature.tabularFigures()];

const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
const _mesesC = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _dias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

DateTime? _parseYmd(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd);
  if (m == null) return null;
  return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _mesVecino(String ym, int delta) {
  final p = ym.split('-');
  if (p.length != 2) return ym;
  final d = DateTime(int.parse(p[0]), int.parse(p[1]) + delta, 1);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
}

String _finMes(String ym) {
  final p = ym.split('-');
  if (p.length != 2) return '$ym-28';
  final d = DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0);
  return _ymd(d);
}

String _rangoCorto(DateTime d, DateTime h) {
  String mc(int m) => _mesesC[m - 1];
  if (d.year == h.year) {
    if (d.month == h.month) {
      return d.day == h.day ? '${d.day} ${mc(d.month)}' : '${d.day} – ${h.day} ${mc(h.month)}';
    }
    return '${d.day} ${mc(d.month)} – ${h.day} ${mc(h.month)}';
  }
  return '${d.day} ${mc(d.month)} ${d.year} – ${h.day} ${mc(h.month)} ${h.year}';
}

/// «$4.760»: los montos de la lectura, sin céntimos.
String metaUsd0(num v) => '${v < -0.004 ? '−' : ''}\$${czNumero(v.abs().round(), 0)}';

/// Lo que falta: sin céntimos, salvo que sea menos de un dólar («$0,40», no «$0», que diría que ya se llegó).
String metaFaltaTxt(num v) => v > 0.004 && v < 1 ? czUsd(v) : metaUsd0(v);

/// Un % para enseñar: entero hacia abajo y nunca negativo (el neto puede serlo, con más devoluciones que ventas).
String metaPct(num p) => czNumero(math.max(0, p).floor(), 0);

/// «12», «12,5»: una cantidad de productos, sin ceros de más.
String metaCantidad(num n) => n == n.roundToDouble() ? czNumero(n, 0) : czNumero(n, 2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r',$'), '');

/// «noviembre 2026» de un `YYYY-MM`.
String metaNombreMes(String ym) {
  final p = ym.split('-');
  final m = p.length == 2 ? int.tryParse(p[1]) ?? 0 : 0;
  return m >= 1 && m <= 12 ? '${_meses[m - 1]} ${p[0]}' : ym;
}

/// «Sábado 19 de septiembre» de un `YYYY-MM-DD`.
String metaDiaLargo(String ymd) {
  final d = DateTime.tryParse(ymd.length >= 10 ? ymd.substring(0, 10) : ymd);
  if (d == null) return ymd;
  final t = '${_dias[d.weekday - 1]} ${d.day} de ${_meses[d.month - 1]}';
  return t[0].toUpperCase() + t.substring(1);
}

/// El día que se abre al llegar: el pedido si es del mes y ya pasó; si no, hoy; en un mes cerrado, el último con ventas
/// (o el último que pasó). Vacío si todavía no pasó ninguno (un mes que no empieza).
String metaDiaInicial(List<Map<String, dynamic>> tira, String pedido) {
  bool valido(String k) => tira.any((x) => txt(x, 'dia') == k && !aBool(x['futuro']));
  if (pedido.isNotEmpty && valido(pedido)) return pedido;
  for (final x in tira) {
    if (aBool(x['hoy'])) return txt(x, 'dia');
  }
  final pasados = tira.where((x) => !aBool(x['futuro'])).toList();
  final conVentas = pasados.where((x) => aInt(x['facturas']) > 0).toList();
  if (conVentas.isNotEmpty) return txt(conVentas.last, 'dia');
  return pasados.isEmpty ? '' : txt(pasados.last, 'dia');
}

/// El ranking de las tiendas del mes (18 nov 2026, `ranking` de `mi-panel/meta-tienda/datos`): todas las que tienen meta,
/// cada una contra la suya, 1, 2, 3… y solo con su % (nunca los $ de las otras). Como el botón de la web, sale con dos o
/// más tiendas y un mes que ya empezó; si no (o un servidor de antes, que no lo manda), null.
Map<String, dynamic>? metaRanking(Map<String, dynamic>? d) {
  if (d == null || d['ranking'] is! Map) return null;
  final rk = aMapa(d['ranking']);
  if (txt(rk, 'estado') == 'futuro' || aListaDeMapas(rk['filas']).length < 2) return null;
  return rk;
}

/// Lo que dice el ranking arriba de las tiendas: contra qué va cada una y qué es la raya.
String metaRankingIntro(Map<String, dynamic> d, Map<String, dynamic> rk) {
  final esMes = d['es_mes'] != false;
  final deTxt = esMes
      ? (txt(d, 'nombre_mes').isNotEmpty ? txt(d, 'nombre_mes') : metaNombreMes(txt(d, 'mes')).replaceFirst(RegExp(r' \d+$'), ''))
      : (txt(d, 'nombre_corto').isNotEmpty ? txt(d, 'nombre_corto') : txt(d, 'titulo'));
  final esperado = txt(rk, 'estado') == 'en_curso' ? aNumONulo(rk['esperado']) : null;
  return 'Cada tienda contra su propia meta de $deTxt.'
      '${esperado != null ? ' La raya de cada barra es lo que toca a hoy: el ${metaPct(esperado)} % del ${esMes ? 'mes' : 'período'}.' : (txt(rk, 'estado') == 'cerrado' ? (esMes ? ' Así cerró el mes.' : ' Así cerró.') : '')}';
}

/// Debajo de la barra: se celebra a quien llegó y, en curso, en cuánto cierra al ritmo que va. A las demás no se les
/// repite que no llegaron (su % ya lo dice). '' si no va nada.
String metaRankingSub(Map<String, dynamic> f, String estado) {
  if (aBool(f['llego'])) return 'Llegó a su meta';
  final ritmo = aNumONulo(f['ritmo_pct']);
  return estado == 'en_curso' && ritmo != null && ritmo >= 1 ? 'Al ritmo que va, cierra en ${metaPct(ritmo)} %' : '';
}

// ── El botón de Mi panel ──

/// Lo que dice el botón (`MetaTienda::resumen`): el % del mes de su tienda (o de todas las suyas) y lo que falta. Sin
/// señal, o sin meta, null: el botón se queda sin número, nunca con un 0 falso.
Future<Map<String, dynamic>?> pedirResumenMetaTienda(Api api) async {
  try {
    final r = exigirExito(await api.get('/mi-panel/meta-tienda/resumen'));
    return aInt(r['tiendas']) > 0 ? r : null;
  } on ApiError {
    return null;
  }
}

/// El botón «Meta de la tienda» de Mi panel, como el de la web: la 🎯, el % del mes y, debajo, lo que falta (o «¡Meta
/// lograda!» en verde). El número llega después de pintarse el panel; [vez] cambia cada vez que el panel se pone al día.
class BotonMetaTiendaPanel extends StatefulWidget {
  const BotonMetaTiendaPanel({super.key, required this.api, required this.alTocar, this.vez});

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;

  @override
  State<BotonMetaTiendaPanel> createState() => _BotonMetaTiendaPanelState();
}

class _BotonMetaTiendaPanelState extends State<BotonMetaTiendaPanel> {
  Map<String, dynamic>? _r;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonMetaTiendaPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.vez, widget.vez)) _pedir();
  }

  Future<void> _pedir() async {
    final r = await pedirResumenMetaTienda(widget.api);
    if (mounted && r != null) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final pct = r == null ? null : aNumONulo(r['pct']);
    final falta = r == null ? 0.0 : aNum(r['falta']);
    final logro = r != null && falta <= 0.004;
    final tiendas = r == null ? 0 : aInt(r['tiendas']);
    final sub = r == null ? 'La meta del mes' : (logro ? '¡Meta lograda!' : 'Faltan ${metaFaltaTxt(falta)}${tiendas > 1 ? ' · $tiendas tiendas' : ''}');
    final etiqueta = r == null
        ? 'Meta de la tienda'
        : 'Meta de la tienda: ${pct == null ? '' : '${metaPct(pct)} por ciento del mes, '}${logro ? 'meta lograda' : 'faltan ${metaFaltaTxt(falta)}'}';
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
                      decoration: BoxDecoration(color: _mAmbarVelo, borderRadius: BorderRadius.circular(13)),
                      child: const Text('🎯', style: TextStyle(fontSize: 21)),
                    ),
                    const Spacer(),
                    if (pct != null)
                      Text('${metaPct(pct)} %',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.tinta, letterSpacing: -0.2, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 10),
                Text('Meta de la tienda', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2)),
                const SizedBox(height: 4),
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: logro ? _mVerde : _mGris, fontFeatures: _tabular)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La franja «Meta de la tienda» de Mi panel (app 0.9.32, 10 nov 2026, el usuario: «a las tiendas como una franja y a los
/// demás como un botón normal»), como la de «Metas y logros» pero en verde azulado: el %, lo que falta, los días que
/// quedan y la barra del mes con la marca de dónde debería ir hoy. Los números llegan después de pintarse el panel.
class FranjaMetaTiendaPanel extends StatefulWidget {
  const FranjaMetaTiendaPanel({super.key, required this.api, required this.alTocar, this.vez, this.espacioDerecha = 0});

  final Api api;
  final VoidCallback alTocar;
  final Object? vez;
  final double espacioDerecha;

  @override
  State<FranjaMetaTiendaPanel> createState() => _FranjaMetaTiendaPanelState();
}

class _FranjaMetaTiendaPanelState extends State<FranjaMetaTiendaPanel> {
  Map<String, dynamic>? _r;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  @override
  void didUpdateWidget(covariant FranjaMetaTiendaPanel old) {
    super.didUpdateWidget(old);
    if (!identical(old.vez, widget.vez)) _pedir();
  }

  Future<void> _pedir() async {
    final r = await pedirResumenMetaTienda(widget.api);
    if (mounted && r != null) setState(() => _r = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final pct = r == null ? null : aNumONulo(r['pct']);
    final falta = r == null ? 0.0 : aNum(r['falta']);
    final logro = r != null && falta <= 0.004;
    final tiendas = r == null ? 0 : aInt(r['tiendas']);
    final quedan = r == null ? 0 : aInt(r['quedan']);
    final diasMes = r == null ? 0 : aInt(r['dias_mes']);
    final hoy = r == null ? 0 : aInt(r['hoy']);
    final sub = r == null
        ? 'La meta del mes'
        : (logro
            ? '¡Meta lograda!'
            : 'Faltan ${metaFaltaTxt(falta)}${tiendas > 1 ? ' · $tiendas tiendas' : ''}${quedan > 0 ? ' · ${quedan == 1 ? 'queda 1 día' : 'quedan $quedan días'}' : ''}');
    final avance = pct == null ? 0.0 : (math.max(0, math.min(100, pct)) / 100).toDouble();
    final quieto = MediaQuery.of(context).disableAnimations;
    return Semantics(
      button: true,
      label: r == null ? 'Meta de la tienda' : 'Meta de la tienda: ${pct == null ? '' : '${metaPct(pct)} por ciento del mes, '}${logro ? 'meta lograda' : 'faltan ${metaFaltaTxt(falta)}'}',
      excludeSemantics: true,
      child: DecoratedBox(
        key: const ValueKey('mt_franja'),
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(18)),
          gradient: LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF0E7490), Color(0xFF1D4ED8)], stops: [0, 0.52, 1], begin: Alignment.topLeft, end: Alignment.bottomRight),
          boxShadow: [BoxShadow(color: Color(0x470E7490), blurRadius: 22, offset: Offset(0, 10))],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: widget.alTocar,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(13)),
                    child: const Text('🎯', style: TextStyle(fontSize: 26)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Meta de la tienda', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
                        const SizedBox(height: 2),
                        Text(sub,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: logro ? const Color(0xFFBBF7D0) : const Color(0xE6FFFFFF), fontFeatures: _tabular)),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, caja) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(height: 6, decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(999))),
                              AnimatedContainer(
                                duration: quieto ? Duration.zero : const Duration(milliseconds: 600),
                                curve: Curves.easeOutCubic,
                                height: 6,
                                width: caja.maxWidth * avance,
                                decoration: BoxDecoration(color: logro ? const Color(0xFF86EFAC) : Colors.white, borderRadius: BorderRadius.circular(999)),
                              ),
                              if (diasMes > 0 && hoy > 0 && quedan > 0)
                                Positioned(
                                  left: caja.maxWidth * hoy / diasMes - 1,
                                  top: -3,
                                  child: Container(width: 2, height: 12, decoration: BoxDecoration(color: const Color(0xBFFFFFFF), borderRadius: BorderRadius.circular(2))),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (pct != null)
                    Text('${metaPct(pct)} %', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.4, fontFeatures: _tabular)),
                  if (widget.espacioDerecha > 0) SizedBox(width: widget.espacioDerecha),
                  const SizedBox(width: 6),
                  const Text('›', style: TextStyle(fontSize: 26, color: Color(0xCCFFFFFF))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── La pantalla ──

class MetaTiendaPantalla extends StatefulWidget {
  const MetaTiendaPantalla({super.key, required this.api});

  final Api api;

  @override
  State<MetaTiendaPantalla> createState() => _MetaTiendaPantallaState();
}

class _MetaTiendaPantallaState extends State<MetaTiendaPantalla> {
  /// Lo de `mi-panel/meta-tienda/inicio`.
  bool _iniciado = false;
  String _hoy = '';
  String _mesHoy = '';
  bool _verFacturas = false;
  bool _parcial = false;
  bool _gestiona = false;
  String _sepMiles = '.';
  String _sepDecimal = ',';

  /// El período, rango, ubicación ('todas' o id numérico) y día que de verdad están en pantalla: si falla un cambio,
  /// se vuelve a ellos.
  ({String periodo, String mes, String desde, String hasta, String? ubicacion, String dia})? _vigente;

  /// El período, mes, rango, ubicación ('todas' o id de tienda) y día que se miran.
  String _periodo = 'mes';
  String _mes = '';
  String _desde = '';
  String _hasta = '';
  String? _ubicacion;
  String _dia = '';
  String _mesTira = '';

  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;
  int _peticion = 0;

  final _tira = ScrollController();
  bool _tiraPrimera = true;
  final _lista = ScrollController();

  // Las facturas del día abierto: de 40 en 40, con la búsqueda.
  final _fac = <Map<String, dynamic>>[];
  int _facPagina = 0;
  int _facTotal = 0;
  bool _facCargando = false;
  bool _facLista = false;
  String? _facError;
  int _facPeticion = 0;
  final _q = TextEditingController();
  Timer? _qEspera;

  // Pestaña activa y orden del catálogo de productos del mes + caché de facturas por producto.
  String _tabTop = 'mas_vendidos';
  String _ordTop = 'monto';
  final _cacheFacturasProd = <String, Map<String, dynamic>>{};

  static const _anchoCelda = 50.0;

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
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/meta-tienda/inicio'));
      if (!mounted) return;
      _hoy = txt(r, 'hoy');
      _mesHoy = txt(r, 'mes');
      if (_mes.isEmpty) _mes = _mesHoy;
      _verFacturas = aBool(r['facturas']);
      _parcial = aBool(r['parcial']);
      _gestiona = aBool(r['gestionar']);
      final sep = aMapa(r['separadores']);
      if (txt(sep, 'miles').isNotEmpty) _sepMiles = txt(sep, 'miles');
      if (txt(sep, 'decimal').isNotEmpty) _sepDecimal = txt(sep, 'decimal');
      _iniciado = true;
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _mensaje(e));
    }
  }

  Future<void> _cargar() async {
    if (!_iniciado) return _iniciar();
    final mia = ++_peticion;
    setState(() => _cargando = true);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/meta-tienda/datos', query: {
        if (_periodo != 'mes') 'periodo': _periodo,
        if (_periodo != 'mes' && _desde.isNotEmpty) 'desde': _desde,
        if (_periodo != 'mes' && _hasta.isNotEmpty) 'hasta': _hasta,
        if (_periodo == 'mes' && _mes.isNotEmpty) 'mes': _mes,
        if (_ubicacion != null && _ubicacion!.isNotEmpty) 'ubicacion': _ubicacion!,
      }));
      if (!mounted || mia != _peticion) return;
      final t = aMapa(r['tablero']);
      setState(() {
        _d = r;
        _cacheFacturasProd.clear();
        _error = null;
        _periodo = txt(r, 'periodo').isEmpty ? _periodo : txt(r, 'periodo');
        _mes = txt(r, 'mes').isEmpty ? _mes : txt(r, 'mes');
        if (txt(r, 'desde').isNotEmpty) _desde = txt(r, 'desde');
        if (txt(r, 'hasta').isNotEmpty) _hasta = txt(r, 'hasta');
        if (txt(r, 'hoy').isNotEmpty) _hoy = txt(r, 'hoy');
        final tienda = aMapa(r['tienda']);
        final todas = aBool(r['todas']);
        _ubicacion = todas ? 'todas' : (tienda.isEmpty ? null : txt(tienda, 'id'));
        final items = aListaDeMapas(t['tira']);
        if (r['tablero'] == null) {
          _dia = '';
          _mesTira = '';
        } else if (txt(t, 'tira_tipo') == 'mes') {
          _dia = '';
          if (!items.any((x) => txt(x, 'mes') == _mesTira && !aBool(x['futuro']))) {
            final hoyM = items.where((x) => aBool(x['hoy'])).toList();
            final pas = items.where((x) => !aBool(x['futuro'])).toList();
            final conV = pas.where((x) => aInt(x['facturas']) > 0).toList();
            _mesTira = hoyM.isNotEmpty ? txt(hoyM.first, 'mes') : (conV.isNotEmpty ? txt(conV.last, 'mes') : (pas.isNotEmpty ? txt(pas.last, 'mes') : ''));
          }
        } else {
          _mesTira = '';
          _dia = metaDiaInicial(items, _dia);
        }
        _vigente = (periodo: _periodo, mes: _mes, desde: _desde, hasta: _hasta, ubicacion: _ubicacion, dia: _dia);
      });
      _centrarTira();
      if (_verFacturas) unawaited(_cargarFacturas(primera: true));
    } on ApiError catch (e) {
      if (!mounted || mia != _peticion) return;
      if (_d == null) {
        setState(() => _error = _mensaje(e));
      } else {
        final v = _vigente;
        if (v != null) {
          setState(() {
            _periodo = v.periodo;
            _mes = v.mes;
            _desde = v.desde;
            _hasta = v.hasta;
            _ubicacion = v.ubicacion;
            _dia = v.dia;
          });
        }
        avisoCorto(context, _mensaje(e), mal: true);
      }
    }
    if (mounted && mia == _peticion) setState(() => _cargando = false);
  }

  Future<void> _cargarFacturas({bool primera = false}) async {
    if (_dia.isEmpty || _ubicacion == null || _ubicacion!.isEmpty) {
      setState(() {
        _fac.clear();
        _facTotal = 0;
        _facLista = true;
      });
      return;
    }
    final mia = ++_facPeticion;
    final pagina = primera ? 1 : _facPagina + 1;
    setState(() {
      _facCargando = true;
      _facError = null;
      if (primera) {
        _facLista = false;
        _fac.clear();
        _facTotal = 0;
      }
    });
    try {
      final q = _q.text.trim();
      final r = exigirExito(await widget.api.get('/mi-panel/meta-tienda/facturas', query: {
        'ubicacion': _ubicacion!,
        'dia': _dia,
        if (_periodo != 'mes' && _desde.isNotEmpty) 'desde': _desde,
        if (_periodo != 'mes' && _hasta.isNotEmpty) 'hasta': _hasta,
        'pagina': '$pagina',
        if (q.isNotEmpty) 'q': q,
      }));
      if (!mounted || mia != _facPeticion) return;
      setState(() {
        if (primera) _fac.clear();
        final ya = {for (final f in _fac) aInt(f['id'])};
        _fac.addAll(aListaDeMapas(r['facturas']).where((f) => ya.add(aInt(f['id']))));
        _facPagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : pagina;
        _facTotal = aInt(r['total']);
        _facLista = true;
      });
    } on ApiError catch (e) {
      if (!mounted || mia != _facPeticion) return;
      setState(() => _facError = _mensaje(e));
    }
    if (mounted && mia == _facPeticion) setState(() => _facCargando = false);
  }

  void _buscar(String _) {
    _qEspera?.cancel();
    _qEspera = Timer(const Duration(milliseconds: 350), () => _cargarFacturas(primera: true));
  }

  void _abrirDia(String dia) {
    if (dia == _dia) return;
    setState(() {
      _dia = dia;
      final v = _vigente;
      if (v != null) _vigente = (periodo: v.periodo, mes: v.mes, desde: v.desde, hasta: v.hasta, ubicacion: v.ubicacion, dia: dia);
      _q.clear();
    });
    _centrarTira();
    if (_verFacturas) _cargarFacturas(primera: true);
  }

  void _abrirMesTira(String mes) {
    if (mes == _mesTira) return;
    setState(() => _mesTira = mes);
    _centrarTira();
  }

  void _irAPeriodo(Map<String, dynamic> nav) {
    final p = txt(nav, 'periodo').isEmpty ? 'mes' : txt(nav, 'periodo');
    final m = txt(nav, 'mes');
    final d = txt(nav, 'desde');
    final h = txt(nav, 'hasta');
    if (p == _periodo && m == _mes && d == _desde && h == _hasta) return;
    setState(() {
      _periodo = p;
      if (m.isNotEmpty) _mes = m;
      _desde = d;
      _hasta = h;
      _dia = '';
      _mesTira = '';
      _tiraPrimera = true;
    });
    _arriba();
    _cargar();
  }

  void _irAMes(String? mes) {
    if (mes == null || mes.isEmpty || (mes == _mes && _periodo == 'mes')) return;
    _irAPeriodo({'periodo': 'mes', 'mes': mes, 'desde': '$mes-01', 'hasta': _finMes(mes)});
  }

  void _irAHoy() {
    final hoy = _hoy.isNotEmpty ? _hoy : (_mesHoy.isNotEmpty ? '$_mesHoy-01' : _ymd(DateTime.now()));
    final d = _parseYmd(hoy) ?? DateTime.now();
    if (_periodo == 'dia') {
      _irAPeriodo({'periodo': 'dia', 'mes': hoy.substring(0, 7), 'desde': hoy, 'hasta': hoy});
      return;
    }
    if (_periodo == 'semana') {
      final lun = d.subtract(Duration(days: d.weekday - 1));
      final dom = lun.add(const Duration(days: 6));
      _irAPeriodo({'periodo': 'semana', 'mes': _ymd(dom).substring(0, 7), 'desde': _ymd(lun), 'hasta': _ymd(dom)});
      return;
    }
    if (_periodo == 'anio') {
      _irAPeriodo({'periodo': 'anio', 'mes': hoy.substring(0, 7), 'desde': '${d.year}-01-01', 'hasta': '${d.year}-12-31'});
      return;
    }
    _irAMes(_mesHoy);
  }

  List<({String id, String nombre, String sub, String periodo, String mes, String desde, String hasta})> _presetsFecha() {
    final hoyStr = _hoy.isNotEmpty ? _hoy : (_mesHoy.isNotEmpty ? '$_mesHoy-01' : _ymd(DateTime.now()));
    final hoy = _parseYmd(hoyStr) ?? DateTime.now();
    final ayer = hoy.subtract(const Duration(days: 1));
    final lun = hoy.subtract(Duration(days: hoy.weekday - 1));
    final dom = lun.add(const Duration(days: 6));
    final lunAnt = lun.subtract(const Duration(days: 7));
    final domAnt = lun.subtract(const Duration(days: 1));
    final mesHoy = _mesHoy.isNotEmpty ? _mesHoy : hoyStr.substring(0, 7);
    final mesAnt = _mesVecino(mesHoy, -1);
    final anioHoy = hoy.year;
    final anioAnt = anioHoy - 1;
    final u7d = hoy.subtract(const Duration(days: 6));
    final u30d = hoy.subtract(const Duration(days: 29));
    return [
      (id: 'hoy', nombre: 'Hoy', sub: _rangoCorto(hoy, hoy), periodo: 'dia', mes: hoyStr.substring(0, 7), desde: hoyStr, hasta: hoyStr),
      (id: 'ayer', nombre: 'Ayer', sub: _rangoCorto(ayer, ayer), periodo: 'dia', mes: _ymd(ayer).substring(0, 7), desde: _ymd(ayer), hasta: _ymd(ayer)),
      (id: 'semana', nombre: 'Esta semana', sub: _rangoCorto(lun, dom), periodo: 'semana', mes: _ymd(dom).substring(0, 7), desde: _ymd(lun), hasta: _ymd(dom)),
      (id: 'semana_ant', nombre: 'Semana pasada', sub: _rangoCorto(lunAnt, domAnt), periodo: 'semana', mes: _ymd(domAnt).substring(0, 7), desde: _ymd(lunAnt), hasta: _ymd(domAnt)),
      (id: 'u7', nombre: 'Últimos 7 días', sub: _rangoCorto(u7d, hoy), periodo: 'rango', mes: mesHoy, desde: _ymd(u7d), hasta: hoyStr),
      (id: 'u30', nombre: 'Últimos 30 días', sub: _rangoCorto(u30d, hoy), periodo: 'rango', mes: mesHoy, desde: _ymd(u30d), hasta: hoyStr),
      (id: 'mes', nombre: 'Este mes', sub: metaNombreMes(mesHoy), periodo: 'mes', mes: mesHoy, desde: '$mesHoy-01', hasta: _finMes(mesHoy)),
      (id: 'mes_ant', nombre: 'Mes pasado', sub: metaNombreMes(mesAnt), periodo: 'mes', mes: mesAnt, desde: '$mesAnt-01', hasta: _finMes(mesAnt)),
      (id: 'anio', nombre: 'Este año', sub: '$anioHoy', periodo: 'anio', mes: mesHoy, desde: '$anioHoy-01-01', hasta: '$anioHoy-12-31'),
      (id: 'anio_ant', nombre: 'Año pasado', sub: '$anioAnt', periodo: 'anio', mes: '$anioAnt-12', desde: '$anioAnt-01-01', hasta: '$anioAnt-12-31'),
    ];
  }

  Future<void> _elegirFechas() async {
    final presets = _presetsFecha();
    final hoyStr = _hoy.isNotEmpty ? _hoy : _ymd(DateTime.now());
    final hoyDt = _parseYmd(hoyStr) ?? DateTime.now();
    var rDesde = _parseYmd(_desde) ?? hoyDt.subtract(const Duration(days: 6));
    var rHasta = _parseYmd(_hasta) ?? hoyDt;
    final res = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: _mPapel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text('Elegir fechas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _mTinta)),
                ),
                for (final pr in presets)
                  _OpcionFecha(
                    key: ValueKey('mt_fp_${pr.id}'),
                    nombre: pr.nombre,
                    sub: pr.sub,
                    elegida: _periodo == pr.periodo && (_periodo == 'mes' ? _mes == pr.mes : (_desde == pr.desde && _hasta == pr.hasta)),
                    alTocar: () => Navigator.of(c).pop({'periodo': pr.periodo, 'mes': pr.mes, 'desde': pr.desde, 'hasta': pr.hasta}),
                  ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), child: Divider(height: 1, color: _mLinea)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                  child: Text('Rango personalizado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta2)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('mt_fp_desde'),
                          onPressed: () async {
                            final f = await showDatePicker(context: ctx, initialDate: rDesde, firstDate: DateTime(2020), lastDate: DateTime(2099, 12, 31));
                            if (f != null) setSheet(() => rDesde = f);
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            side: BorderSide(color: _mLinea),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Desde', style: TextStyle(fontSize: 11, color: _mGris)),
                              Text(_rangoCorto(rDesde, rDesde), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _mTinta)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('mt_fp_hasta'),
                          onPressed: () async {
                            final f = await showDatePicker(context: ctx, initialDate: rHasta, firstDate: DateTime(2020), lastDate: DateTime(2099, 12, 31));
                            if (f != null) setSheet(() => rHasta = f);
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            side: BorderSide(color: _mLinea),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Hasta', style: TextStyle(fontSize: 11, color: _mGris)),
                              Text(_rangoCorto(rHasta, rHasta), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _mTinta)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: FilledButton(
                    key: const ValueKey('mt_fp_aplicar'),
                    onPressed: () {
                      final d0 = rDesde.isAfter(rHasta) ? rHasta : rDesde;
                      final h0 = rDesde.isAfter(rHasta) ? rDesde : rHasta;
                      final ds = _ymd(d0), hs = _ymd(h0);
                      Navigator.of(c).pop(ds == hs
                          ? {'periodo': 'dia', 'mes': ds.substring(0, 7), 'desde': ds, 'hasta': ds}
                          : {'periodo': 'rango', 'mes': hs.substring(0, 7), 'desde': ds, 'hasta': hs});
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: _mTinta,
                      foregroundColor: pal.fondo,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Aplicar rango', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (res != null) _irAPeriodo(res);
  }

  void _arriba() {
    if (!_lista.hasClients || _lista.offset <= 0) return;
    if (MediaQuery.of(context).disableAnimations) {
      _lista.jumpTo(0);
    } else {
      _lista.animateTo(0, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  /// El día (o mes) abierto, al centro de la tira: deslizándose al cambiar, en su sitio la primera vez.
  void _centrarTira() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tira.hasClients) return;
      final t = aMapa(_d?['tablero']);
      final tira = aListaDeMapas(t['tira']);
      final esMes = txt(t, 'tira_tipo') == 'mes';
      final i = tira.indexWhere((x) => esMes ? txt(x, 'mes') == _mesTira : txt(x, 'dia') == _dia);
      if (i < 0) return;
      final pos = _tira.position;
      final ancho = esMes ? 56.0 : _anchoCelda;
      final destino = (8 + i * ancho - (pos.viewportDimension - ancho) / 2).clamp(0.0, pos.maxScrollExtent);
      if (_tiraPrimera || MediaQuery.of(context).disableAnimations) {
        _tira.jumpTo(destino);
      } else {
        _tira.animateTo(destino, duration: const Duration(milliseconds: 360), curve: Curves.easeOutCubic);
      }
      _tiraPrimera = false;
    });
  }

  void _seleccionarUbicacion(String id) {
    if (id == _ubicacion || !mounted) return;
    setState(() {
      _ubicacion = id;
      _dia = '';
      _tiraPrimera = true;
    });
    _arriba();
    _cargar();
  }

  /// Con varias tiendas, la hoja para elegir «Todas las tiendas» o una individual (con el % de cada una).
  Future<void> _elegirTienda() async {
    final tiendas = aListaDeMapas(_d?['tiendas']);
    final totMeta = tiendas.fold<double>(0, (a, t) => a + aNum(t['meta']));
    final totNeto = tiendas.fold<double>(0, (a, t) => a + aNum(t['neto']));
    final totPct = totMeta > 0 ? totNeto / totMeta * 100 : null;
    final elegida = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _mPapel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text('Ver la meta de', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _mTinta)),
              ),
              if (tiendas.length > 1) ...[
                _OpcionTienda(
                  key: const ValueKey('mt_tienda_todas'),
                  t: {
                    'id': 'todas',
                    'nombre': 'Todas las tiendas (${tiendas.length})',
                    'pct': totPct,
                    'subtitulo': totMeta > 0 ? '${czUsd(totNeto)} de ${metaUsd0(totMeta)}' : '',
                  },
                  elegida: _ubicacion == 'todas',
                  alTocar: () => Navigator.of(c).pop('todas'),
                ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Divider(height: 1, color: _mLinea)),
              ],
              for (final t in tiendas)
                _OpcionTienda(
                  key: ValueKey('mt_tienda_${aInt(t['id'])}'),
                  t: t,
                  elegida: _ubicacion == '${aInt(t['id'])}',
                  alTocar: () => Navigator.of(c).pop('${aInt(t['id'])}'),
                ),
            ],
          ),
        ),
      ),
    );
    if (elegida == null) return;
    _seleccionarUbicacion(elegida);
  }

  Future<void> _abrirEditarTodas() async {
    if (!_gestiona || !mounted) return;
    final d = _d;
    final mes = d != null && txt(d, 'mes').isNotEmpty ? txt(d, 'mes') : _mes;
    final titulo = d != null ? txt(d, 'titulo') : metaNombreMes(mes);
    final guardo = await abrirHojaEditarTodasMetas(
      context,
      api: widget.api,
      mes: mes,
      tituloMes: titulo,
      sepMiles: _sepMiles,
      sepDecimal: _sepDecimal,
    );
    if (guardo && mounted) {
      avisoCorto(context, 'Metas actualizadas');
      await _cargar();
    }
  }

  Future<void> _abrirEditarUna(int locId) async {
    final d = _d;
    if (!_gestiona || d == null || !mounted) return;
    if (d['es_mes'] == false) {
      await _abrirEditarTodas();
      return;
    }
    Map<String, dynamic>? fila;
    for (final x in aListaDeMapas(d['detalle_tiendas'])) {
      if (aInt(x['id']) == locId) {
        fila = x;
        break;
      }
    }
    if (fila == null) {
      for (final x in aListaDeMapas(d['sin_meta'])) {
        if (aInt(x['id']) == locId) {
          fila = x;
          break;
        }
      }
    }
    final tienda = aMapa(d['tienda']);
    final tb = aMapa(d['tablero']);
    if (fila == null && aInt(tienda['id']) == locId && d['tablero'] != null) {
      fila = {'id': locId, 'nombre': txt(tienda, 'nombre'), 'meta': tb['meta'], 'neto': tb['neto'], 'meta_anterior': null};
    }
    if (fila == null) {
      await _abrirEditarTodas();
      return;
    }
    final guardo = await abrirHojaEditarUnaMeta(
      context,
      api: widget.api,
      mes: txt(d, 'mes').isEmpty ? _mes : txt(d, 'mes'),
      tituloMes: txt(d, 'titulo'),
      nombreMes: txt(d, 'nombre_mes'),
      locId: locId,
      nombreTienda: txt(fila, 'nombre'),
      neto: aNum(fila['neto']),
      metaActual: aNumONulo(fila['meta']),
      metaAnterior: aNumONulo(fila['meta_anterior']),
      estado: txt(tb, 'estado'),
      diasQuedan: aInt(aMapa(tb['dias'])['quedan']),
      sepMiles: _sepMiles,
      sepDecimal: _sepDecimal,
      alAbrirTodas: () => unawaited(_abrirEditarTodas()),
    );
    if (guardo && mounted) {
      avisoCorto(context, 'Meta actualizada');
      await _cargar();
    }
  }

  /// «Ranking de tiendas» en la hoja de abajo, como la de elegir tienda.
  Future<void> _verRanking(Map<String, dynamic> d, Map<String, dynamic> rk) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: _mPapel,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.88),
          child: HojaRankingTiendasMeta(intro: metaRankingIntro(d, rk), rk: rk),
        ),
      ),
    );
  }

  /// Cuánto agranda la letra el teléfono (1 a 2): las alturas fijas de la barra del mes y de la tira crecen con ella.
  double _escalaLetra(BuildContext context) => MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final t = aMapa(d?['tablero']);
    final hay = d != null && d['tablero'] != null;
    final rk = metaRanking(d);
    final altoMes = math.max(44.0, 31 * _escalaLetra(context) + 10);
    final esActual = d != null && (d.containsKey('es_actual') ? aBool(d['es_actual']) : (_mesHoy.isNotEmpty && _mes == _mesHoy));
    final txtHoy = _periodo == 'dia' ? 'Hoy' : (_periodo == 'semana' ? 'Esta semana' : (_periodo == 'anio' ? 'Este año' : 'Este mes'));
    return Scaffold(
      backgroundColor: _mSuelo,
      appBar: AppBar(
        backgroundColor: _mSuelo,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: const Text('Meta de la tienda'),
        actions: [
          if (d != null && !esActual && (_mesHoy.isNotEmpty || _hoy.isNotEmpty))
            TextButton(
              key: const ValueKey('mt_este_mes'),
              onPressed: _irAHoy,
              child: Text(txtHoy, style: TextStyle(fontWeight: FontWeight.w800, color: _mAzul)),
            ),
          if (d != null && _gestiona)
            Padding(
              padding: EdgeInsets.only(left: 4, right: rk != null ? 2 : 10),
              child: BotonEditarMetasCabecera(soloIcono: MediaQuery.sizeOf(context).width <= 420, alTocar: _abrirEditarTodas),
            ),
          // A la derecha y siempre en su sitio (aparezca o no «Este mes»). En un teléfono angosto, solo la copa, como la web.
          if (d != null && rk != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 10),
              child: _BotonRanking(soloCopa: MediaQuery.sizeOf(context).width <= 400, alTocar: () => _verRanking(d, rk)),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(altoMes + 12),
          child: Column(
            children: [
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8), child: _selectorPeriodo(d, t, hay, altoMes)),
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
                // Son pocos paneles: se quedan construidos, y la tira de los días no vuelve al 1 al bajar a las facturas.
                cacheExtent: 4000,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
                children: hay
                    ? [
                        _panelMeta(d, t),
                        if (aBool(d['todas']) && aListaDeMapas(d['detalle_tiendas']).isNotEmpty)
                          PanelDetalleTiendas(
                            datos: d,
                            gestiona: _gestiona,
                            alVerTienda: (id) => _seleccionarUbicacion('$id'),
                            alEditarUna: _abrirEditarUna,
                            alEditarTodas: _abrirEditarTodas,
                          ),
                        if (t['catalogo_mes'] is Map || aListaDeMapas(aMapa(t['recomendados'])['lista']).isNotEmpty || aListaDeMapas(t['top']).isNotEmpty) _panelTop(d, t),
                        _panelDias(d, t),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
                          child: Text(
                            '${d['es_mes'] != false ? 'Lo vendido son las facturas de la tienda en dólares menos lo devuelto, del 1 al último día del mes. ' : 'Lo vendido son las facturas de la tienda en dólares menos lo devuelto en el período elegido, comparado contra la meta prorrateada desde las metas mensuales. '}'
                            // 90 días, o menos mientras no haya tantos con el tipo de precio guardado (desde el 7 oct 2026).
                            'Lo recomendado sale de lo que más vendió la tienda en los últimos '
                            '${aInt(aMapa(t['recomendados'])['dias']) > 0 ? aInt(aMapa(t['recomendados'])['dias']) : 90} días y tiene en existencia.',
                            style: TextStyle(fontSize: 12, color: _mGris, height: 1.4),
                          ),
                        ),
                      ]
                    : [_sinMeta(d)],
              ),
            ),
    );
  }

  /// ‹ 📅 Septiembre 2026 ▾ · Día 20 de 30 ›: selector de período/fechas y flechas anterior/siguiente.
  Widget _selectorPeriodo(Map<String, dynamic>? d, Map<String, dynamic> t, bool hay, double alto) {
    final titulo = d == null ? '' : txt(d, 'titulo');
    final per = d == null || txt(d, 'periodo').isEmpty ? _periodo : txt(d, 'periodo');
    final estado = txt(t, 'estado');
    final dias = aMapa(t['dias']);
    final sub = d == null
        ? ''
        : (!hay
            ? 'Sin meta'
            : (per == 'dia'
                ? (estado == 'en_curso' ? 'En curso · hoy' : (estado == 'cerrado' ? 'Día cerrado' : 'Todavía no empieza'))
                : (estado == 'en_curso' ? 'Día ${aInt(dias['hoy'])} de ${aInt(dias['mes'])}' : (estado == 'cerrado' ? 'Ya cerró' : 'Todavía no empieza'))));
    final antNav = d != null && d['anterior_nav'] is Map ? aMapa(d['anterior_nav']) : null;
    final sigNav = d != null && d['siguiente_nav'] is Map ? aMapa(d['siguiente_nav']) : null;
    final antMes = d == null ? '' : txt(d, 'anterior');
    final sigMes = d == null ? '' : txt(d, 'siguiente');
    final tieneAnt = antNav != null || antMes.isNotEmpty;
    final tieneSig = sigNav != null || sigMes.isNotEmpty;
    return Container(
      height: alto,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: _mLinea, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('mt_mes_ant'),
            tooltip: !tieneAnt ? 'No hay período anterior' : (antMes.isNotEmpty ? 'Ver ${metaNombreMes(antMes)}' : 'Período anterior'),
            onPressed: !tieneAnt ? null : () => antNav != null ? _irAPeriodo(antNav) : _irAMes(antMes),
            icon: const Icon(Icons.chevron_left_rounded),
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: InkWell(
              key: const ValueKey('mt_selector_fecha'),
              borderRadius: BorderRadius.circular(11),
              onTap: d == null ? null : _elegirFechas,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 13.5, color: pal.tinta2),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          titulo.isEmpty ? '' : titulo[0].toUpperCase() + titulo.substring(1),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _mTinta, height: 1.1),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.expand_more_rounded, size: 17, color: pal.tinta2),
                    ],
                  ),
                  if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _mGris, height: 1.2)),
                ],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('mt_mes_sig'),
            tooltip: !tieneSig ? 'No hay período siguiente' : (sigMes.isNotEmpty ? 'Ver ${metaNombreMes(sigMes)}' : 'Período siguiente'),
            onPressed: !tieneSig ? null : () => sigNav != null ? _irAPeriodo(sigNav) : _irAMes(sigMes),
            icon: const Icon(Icons.chevron_right_rounded),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  // ── El anillo y su lectura ──

  Widget _panelMeta(Map<String, dynamic> d, Map<String, dynamic> t) {
    final tienda = aMapa(d['tienda']);
    final todas = aBool(d['todas']);
    final tiendasLista = aListaDeMapas(d['tiendas']);
    final varias = tiendasLista.length > 1;
    final nombreSel = todas ? 'Todas las tiendas (${tiendasLista.length})' : txt(tienda, 'nombre');
    final estado = txt(t, 'estado');
    final pct = aNum(t['pct']);
    final llego = aBool(t['llego']);
    final dias = aMapa(t['dias']);
    final quedan = aInt(dias['quedan']);
    final nombreMes = txt(d, 'nombre_mes');
    final per = txt(d, 'periodo').isEmpty ? _periodo : txt(d, 'periodo');
    final esMes = d['es_mes'] != false;
    final nombreCorto = txt(d, 'nombre_corto').isNotEmpty ? txt(d, 'nombre_corto') : txt(d, 'titulo');

    String falta;
    String faltaSub;
    if (estado == 'futuro') {
      falta = esMes ? 'Empieza el 1 de $nombreMes' : 'Todavía no empieza';
      faltaSub = per == 'dia' ? 'Meta del día: ${metaUsd0(aNum(t['meta']))}' : 'Para llegar: ${metaUsd0(aNum(t['por_dia']))} por día en ${czPlural(aInt(dias['mes']), 'día', 'días')}';
    } else if (llego) {
      falta = estado == 'cerrado' ? 'Llegó a la meta' : '¡Meta lograda!';
      faltaSub = aNum(t['superado']) > 0.5 ? '${estado == 'cerrado' ? 'Cerró' : 'Van'} ${metaUsd0(aNum(t['superado']))} por encima' : 'Justo en la meta';
    } else if (estado == 'cerrado') {
      falta = 'Le faltaron ${metaFaltaTxt(aNum(t['falta']))}';
      faltaSub = 'Cerró en ${metaPct(pct)} % de la meta';
    } else {
      falta = 'Te faltan ${metaFaltaTxt(aNum(t['falta']))}';
      faltaSub = per == 'dia' ? 'Meta del día: ${metaUsd0(aNum(t['meta']))}' : (quedan > 0 ? (quedan == 1 ? 'Queda 1 día, hoy' : 'Quedan $quedan días, hoy incluido') : '');
    }

    final cifras = <Widget>[];
    if (per != 'dia' && estado == 'en_curso' && !llego && quedan > 0) {
      cifras.add(_Cifra('Por día', metaUsd0(aNum(t['por_dia'])), sub: quedan == 1 ? 'en el día que queda' : 'en los $quedan días que quedan'));
    }
    final pr = t['proyeccion'] is Map ? aMapa(t['proyeccion']) : null;
    if (per != 'dia' && pr != null) {
      final llega = aBool(pr['llega']);
      cifras.add(_Cifra(
        'Al ritmo que vas, cierras en',
        metaUsd0(aNum(pr['monto'])),
        sub: 'si cada día que queda vende como el promedio hasta ayer',
        pastilla: llega
            ? _PastillaEstado('Llegas', bien: true, icono: Icons.check_rounded)
            : _PastillaEstado('Faltarían ${metaUsd0(-aNum(pr['diferencia']))}', bien: false),
      ));
    }
    if (per != 'dia' && estado == 'en_curso') {
      final hoy = aMapa(t['hoy']);
      cifras.add(_Cifra('Hoy', czUsd(hoy['neto']),
          sub: '${czPlural(aInt(hoy['facturas']), 'factura', 'facturas')}${aNum(t['por_dia']) > 0 ? ' · tocan ${metaUsd0(aNum(t['por_dia']))} al día' : ''}'));
    }
    if (todas && aInt(t['total_tiendas']) > 0) {
      final lograron = aInt(t['lograron']);
      final totT = aInt(t['total_tiendas']);
      final sinMetaN = _gestiona ? aListaDeMapas(d['sin_meta']).length : 0;
      cifras.add(_Cifra(
        'Tiendas en meta',
        '$lograron de $totT',
        sub: '${lograron == 1 ? '1 tienda ya llegó' : '$lograron tiendas ya llegaron'}${sinMetaN > 0 ? ' · $sinMetaN sin meta' : ''}',
      ));
    }
    // Cuánto vendió la tienda en productos CM y CX en el período (monto en $ principal y unidades debajo, tocable con catalogo_mes).
    final cmcx = t['cmcx'] is Map ? aMapa(t['cmcx']) : null;
    final hayCatalogoMes = t['catalogo_mes'] is Map;
    if (cmcx != null) {
      final cuando = esMes
          ? (estado == 'cerrado' ? 'en $nombreMes' : 'este mes')
          : (estado == 'cerrado' ? 'en $nombreCorto' : (per == 'dia' ? 'hoy' : (per == 'semana' ? 'esta semana' : (per == 'anio' ? 'este año' : 'en el período'))));
      for (final k in const ['CM', 'CX']) {
        final c = aMapa(cmcx[k]);
        final u = aNum(c['unidades']);
        if (hayCatalogoMes) {
          final kl = k.toLowerCase();
          cifras.add(
            CifraCmcxInteractiva(
              key: ValueKey('mt_cifra_$kl'),
              tipo: k,
              monto: aNum(c['monto']),
              unidades: u,
              cuando: cuando,
              alTocar: () => _abrirCatalogoCompleto(d, t, kl),
            ),
          );
        } else {
          cifras.add(_Cifra('Productos $k vendidos', czUsd(c['monto']),
              sub: u > 0.0005 ? '${metaCantidad(u)} ${(u - 1).abs() < 0.0005 ? 'vendido' : 'vendidos'} $cuando' : 'ninguno $cuando'));
        }
      }
    }
    final comp = t['comparacion'] is Map ? aMapa(t['comparacion']) : null;
    if (comp != null) {
      final cp = aNumONulo(comp['pct']);
      cifras.add(_Cifra(txt(comp, 'texto'), metaUsd0(aNum(comp['neto'])),
          pastilla: cp == null ? null : _PastillaEstado('${cp > 0.04 ? '+' : (cp < -0.04 ? '−' : '')}${czNumero(cp.abs(), 1)} %', bien: cp >= -0.04, igual: cp.abs() < 0.05)));
    }
    if (estado != 'futuro') {
      final n = aInt(t['facturas']);
      cifras.add(_Cifra('Facturas', czNumero(n, 0), sub: n > 0 ? 'ticket de ${czUsd(t['ticket'])}' : null));
    }
    if (aNum(t['devuelto']) > 0.004) {
      cifras.add(_Cifra('Devuelto', '−${czUsd(t['devuelto'])}', sub: 'ya restado de lo vendido (${czUsd(t['vendido'])})'));
    }

    return _Panel(
      relleno: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      hijos: [
        if (tienda.isNotEmpty)
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: varias
                      ? Material(
                          color: _mHueco,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            key: const ValueKey('mt_tienda'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: _elegirTienda,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 40),
                              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _mLinea)),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.storefront_outlined, size: 18, color: _mGris),
                                  const SizedBox(width: 7),
                                  Flexible(child: Text(nombreSel, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _mTinta))),
                                  const SizedBox(width: 4),
                                  Icon(Icons.expand_more_rounded, size: 18, color: _mGris),
                                ],
                              ),
                            ),
                          ),
                        )
                      : Row(
                          children: [
                            Icon(Icons.storefront_outlined, size: 18, color: _mGris),
                            const SizedBox(width: 7),
                            Flexible(child: Text(nombreSel, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _mTinta))),
                          ],
                        ),
                ),
              ),
              if (_gestiona && !todas) ...[
                const SizedBox(width: 8),
                Material(
                  color: _mHueco,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: const ValueKey('mt_edit_uno'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _abrirEditarUna(aInt(tienda['id'])),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _mLinea)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_outlined, size: 16, color: _mAzul),
                          const SizedBox(width: 5),
                          Text('Cambiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _mAzul)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        const SizedBox(height: 14),
        Center(child: _Anillo(pct: pct, llego: llego, clave: '$per#${txt(d, 'desde')}#${txt(d, 'hasta')}#${txt(d, 'mes')}#${txt(tienda, 'id')}')),
        const SizedBox(height: 14),
        Center(child: _LlevaRodante(valor: aNum(t['neto']))),
        const SizedBox(height: 2),
        Text(
            'de ${metaUsd0(aNum(t['meta']))} ${esMes ? 'de meta${estado == 'cerrado' ? '' : ' en $nombreMes'}' : (per == 'dia' ? 'de meta diaria' : (per == 'semana' ? 'de meta semanal' : (per == 'anio' ? 'de meta anual' : 'de meta del período')))}',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: _mGris, fontFeatures: _tabular)),
        const SizedBox(height: 14),
        _Rayado(color: _mBarra),
        const SizedBox(height: 14),
        Text(falta,
            key: const ValueKey('mt_falta'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: llego ? _mVerde : _mTinta, fontFeatures: _tabular)),
        if (faltaSub.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(faltaSub, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: _mGris, fontFeatures: _tabular)),
          ),
        if (cifras.isNotEmpty) const SizedBox(height: 8),
        for (var i = 0; i < cifras.length; i++) ...[
          if (i > 0) Divider(height: 1, color: _mLinea),
          cifras[i],
        ],
      ],
    );
  }

  // ── Los días (o los meses si el rango supera 62 días) ──

  Widget _panelDias(Map<String, dynamic> d, Map<String, dynamic> t) {
    final tira = aListaDeMapas(t['tira']);
    final ritmo = aNum(t['ritmo_meta']);
    final estado = txt(t, 'estado');
    final per = txt(d, 'periodo').isEmpty ? _periodo : txt(d, 'periodo');
    final esPorMes = txt(t, 'tira_tipo') == 'mes';
    if (esPorMes) {
      final topeM = tira.fold<double>(0, (a, x) => math.max(a, math.max(aNum(x['neto']), aNum(x['meta']))));
      final abiertoM = tira.firstWhere((x) => txt(x, 'mes') == _mesTira, orElse: () => <String, dynamic>{});
      return _Panel(
        relleno: const EdgeInsets.fromLTRB(0, 14, 0, 12),
        hijos: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text('Los meses', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, letterSpacing: -0.2))),
                const SizedBox(height: 3),
                Text('Toca un mes para ver su resumen contra su meta', style: TextStyle(fontSize: 12.5, color: _mGris)),
              ],
            ),
          ),
          SizedBox(
            height: 104 + 42 * _escalaLetra(context),
            child: ListView.builder(
              controller: _tira,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
              itemCount: tira.length,
              itemExtent: 56.0,
              itemBuilder: (_, i) => _CeldaMesTira(
                x: tira[i],
                tope: topeM <= 0 ? 1 : topeM,
                abierto: txt(tira[i], 'mes') == _mesTira,
                alTocar: () => _abrirMesTira(txt(tira[i], 'mes')),
              ),
            ),
          ),
          if (abiertoM.isNotEmpty) _mesAbierto(abiertoM),
        ],
      );
    }

    final soloUnDia = per == 'dia' && tira.length <= 1;
    final tope = math.max(ritmo * 1.25, tira.fold<double>(0, (a, x) => math.max(a, aNum(x['neto']))));
    final abierto = tira.firstWhere((x) => txt(x, 'dia') == _dia, orElse: () => <String, dynamic>{});
    return _Panel(
      relleno: const EdgeInsets.fromLTRB(0, 14, 0, 8),
      hijos: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(soloUnDia ? 'El día' : 'Los días', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, letterSpacing: -0.2))),
              const SizedBox(height: 3),
              if (soloUnDia)
                Text(_verFacturas ? 'Facturas del día' : 'Resumen del día', style: TextStyle(fontSize: 12.5, color: _mGris))
              else
                Row(
                  children: [
                    if (ritmo > 0) ...[
                      SizedBox(width: 18, child: _Rayado(color: _mRaya, grosor: 2)),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        ritmo > 0
                            ? 'La raya: ${metaUsd0(ritmo)} por día para llegar${estado == 'en_curso' ? ' · en verde, los días que la pasaron' : ''}'
                            : 'Toca un día para ver sus facturas',
                        style: TextStyle(fontSize: 12.5, color: _mGris, fontFeatures: _tabular),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (!soloUnDia)
          // La barra (62), el día de la semana, el número y el punto de hoy, con su relleno: 146 con la letra normal (con 128
          // se desbordaba 10 px), y más con la letra grande del teléfono.
          SizedBox(
            height: 104 + 42 * _escalaLetra(context),
            child: ListView.builder(
              controller: _tira,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
              itemCount: tira.length,
              itemExtent: _anchoCelda,
              itemBuilder: (_, i) => _CeldaDia(
                x: tira[i],
                tope: tope <= 0 ? 1 : tope,
                ritmo: ritmo,
                abierto: txt(tira[i], 'dia') == _dia,
                alTocar: () => _abrirDia(txt(tira[i], 'dia')),
              ),
            ),
          ),
        if (abierto.isNotEmpty) _diaAbierto(abierto, ritmo),
        if (_verFacturas && abierto.isNotEmpty) ..._facturas(),
      ],
    );
  }

  Widget _mesAbierto(Map<String, dynamic> x) {
    final tit = txt(x, 'titulo').isNotEmpty ? txt(x, 'titulo') : txt(x, 'd');
    final titCap = tit.isEmpty ? '' : tit[0].toUpperCase() + tit.substring(1);
    final neto = aNum(x['neto']);
    final meta = aNum(x['meta']);
    final cumplio = aBool(x['cumplio']);
    final mesYm = txt(x, 'mes');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, color: _mLinea),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(titCap, key: const ValueKey('mt_mes_tira_t'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, letterSpacing: -0.2)),
              ),
              Text(czUsd(neto), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, fontFeatures: _tabular)),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${czPlural(aInt(x['facturas']), 'factura', 'facturas')}${meta > 0 ? ' · meta ${metaUsd0(meta)}' : ''}',
                  style: TextStyle(fontSize: 13, color: _mGris, fontFeatures: _tabular)),
              if (cumplio) _PastillaEstado('Meta lograda', bien: true, icono: Icons.check_rounded),
            ],
          ),
          if (mesYm.isNotEmpty) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              key: ValueKey('mt_ir_mes_$mesYm'),
              onPressed: () => _irAMes(mesYm),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text('Ver días y facturas de $tit'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _diaAbierto(Map<String, dynamic> x, double ritmo) {
    final hoy = aBool(x['hoy']);
    final neto = aNum(x['neto']);
    final cumplio = aBool(x['cumplio']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, color: _mLinea),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(hoy ? 'Hoy' : metaDiaLargo(txt(x, 'dia')),
                    key: const ValueKey('mt_dia_t'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, letterSpacing: -0.2)),
              ),
              Text(czUsd(neto), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, fontFeatures: _tabular)),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(czPlural(aInt(x['facturas']), 'factura', 'facturas'), style: TextStyle(fontSize: 13, color: _mGris, fontFeatures: _tabular)),
              if (ritmo > 0 && cumplio) _PastillaEstado('Pasó la raya', bien: true, icono: Icons.check_rounded),
              if (ritmo > 0 && !cumplio)
                Text(hoy ? '· faltan ${metaUsd0(math.max(0, ritmo - neto))} para la raya' : '· la raya es ${metaUsd0(ritmo)}',
                    style: TextStyle(fontSize: 13, color: _mGris, fontFeatures: _tabular)),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _facturas() {
    final quedan = _facTotal - _fac.length;
    return [
      if (_parcial)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text('Ves solo las facturas que hiciste tú; el total del día es el de toda la tienda.',
              style: TextStyle(fontSize: 12.5, color: _mGris, height: 1.35)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          key: const ValueKey('mt_buscar'),
          controller: _q,
          onChanged: _buscar,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _cargarFacturas(primera: true),
          style: const TextStyle(fontSize: 16),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Buscar por número o cliente',
            prefixIcon: Icon(Icons.search_rounded, color: _mGris),
            filled: true,
            fillColor: _mHueco,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _mLinea, width: 1.5)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _mLinea, width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _mAzul, width: 2)),
          ),
        ),
      ),
      if (!_facLista && _facCargando)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (_facError != null && _fac.isEmpty)
        Padding(padding: const EdgeInsets.all(12), child: CargandoFicha(error: _facError, alReintentar: () => _cargarFacturas(primera: true)))
      else if (_fac.isEmpty)
        _Vacio(_q.text.trim().isNotEmpty ? 'Ninguna factura coincide' : (_parcial ? 'No hay facturas tuyas' : 'No hay facturas'),
            _q.text.trim().isNotEmpty ? 'con «${_q.text.trim()}» en este día.' : 'en este día.')
      else ...[
        for (final f in _fac)
          Padding(
            key: ValueKey('mt_fac_${aInt(f['id'])}'),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilaFacturaVentas(
              f: f,
              alTocar: () => abrirHojaFactura(context, widget.api, id: aInt(f['id']), numero: txt(f, 'numero'), ruta: '/mi-panel/meta-tienda/factura'),
            ),
          ),
        if (quedan > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: OutlinedButton(
              key: const ValueKey('mt_fac_mas'),
              onPressed: _facCargando ? null : () => _cargarFacturas(),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(_facCargando ? 'Cargando…' : 'Ver ${math.min(quedan, 40)} más · van ${_fac.length} de $_facTotal'),
            ),
          ),
      ],
    ];
  }

  Future<void> _abrirCatalogoCompleto(Map<String, dynamic> d, Map<String, dynamic> t, String tipo) {
    return abrirHojaProductosMeta(
      context,
      api: widget.api,
      datos: d,
      tablero: t,
      tipoInicial: tipo,
      ordenInicial: _ordTop,
      verFacturas: _verFacturas,
      cacheFacturasProd: _cacheFacturasProd,
      alCambiarOrdenGlobal: (nuevo) {
        if (mounted && _ordTop != nuevo) setState(() => _ordTop = nuevo);
      },
    );
  }

  Future<void> _abrirFacturasDeProducto(Map<String, dynamic> d, Map<String, dynamic> prod) {
    if (!_verFacturas) return Future.value();
    return abrirHojaFacturasProductoMeta(
      context,
      api: widget.api,
      datos: d,
      producto: prod,
      cache: _cacheFacturasProd,
    );
  }

  List<Widget> _hijosRecomendados(Map<String, dynamic> t, Map<String, dynamic> rec) {
    final recomendados = aListaDeMapas(rec['lista']);
    final cubre = aNum(rec['cubre']);
    final falta = aNum(t['falta']);
    return [
      for (var i = 0; i < recomendados.length; i++) ...[
        if (i > 0) Divider(height: 1, color: _mLinea),
        _FilaRecomendado(x: recomendados[i]),
      ],
      Container(
        key: const ValueKey('mt_rec_pie'),
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: _mHueco, borderRadius: BorderRadius.circular(14)),
        child: Text(
          cubre + 0.5 >= falta
              ? 'Vendiendo esto suman ${metaUsd0(cubre)}: con eso llegas a la meta.'
              : 'Vendiendo esto suman ${metaUsd0(cubre)} de los ${metaUsd0(falta)} que faltan: es lo que hay en existencia de lo que más vendes. '
                  'Lo demás, con el resto de la tienda.',
          style: TextStyle(fontSize: 13, color: _mGris, height: 1.4, fontFeatures: _tabular),
        ),
      ),
    ];
  }

  // ── Productos del mes (Más vendidos, CM, CX y Recomendados) o respaldo clásico ──

  Widget _panelTop(Map<String, dynamic> d, Map<String, dynamic> t) {
    if (t['catalogo_mes'] is Map) {
      return PanelCatalogoProductosMeta(
        datos: d,
        tablero: t,
        tabActiva: _tabTop,
        orden: _ordTop,
        verFacturas: _verFacturas,
        alCambiarTab: (nueva) => setState(() => _tabTop = nueva),
        alCambiarOrden: (nuevo) => setState(() => _ordTop = nuevo),
        alAbrirCatalogoCompleto: (tipo) => _abrirCatalogoCompleto(d, t, tipo),
        alAbrirFacturasProducto: (prod) => _abrirFacturasDeProducto(d, prod),
        constructorRecomendados: (rec) => _hijosRecomendados(t, rec),
      );
    }
    final rec = aMapa(t['recomendados']);
    final recomendados = aListaDeMapas(rec['lista']);
    if (recomendados.isNotEmpty) {
      return _Panel(
        titulo: 'Te recomendamos vender',
        sub: 'Lo que más vende la tienda y tienes en existencia, con cuántos vender de cada uno para llegar a la meta',
        hijos: _hijosRecomendados(t, rec),
      );
    }
    final lista = aListaDeMapas(t['top']);
    final enSub = d['es_mes'] != false ? 'En ${txt(d, 'nombre_mes')}' : 'En ${txt(d, 'nombre_corto').isNotEmpty ? txt(d, 'nombre_corto') : txt(d, 'titulo')}';
    return _Panel(
      titulo: 'Lo que más se vendió',
      // En un período que no empieza, o sin ventas todavía, es lo del mes anterior.
      sub: '${txt(t, 'top_de') == 'mes_anterior' ? 'El mes pasado' : enSub}, por lo cobrado',
      hijos: [
        for (var i = 0; i < lista.length; i++) ...[
          if (i > 0) Divider(height: 1, color: _mLinea),
          _FilaTop(x: lista[i], faltaAlgo: false),
        ],
      ],
    );
  }

  Widget _sinMeta(Map<String, dynamic> d) {
    final antNav = d['anterior_nav'] is Map ? aMapa(d['anterior_nav']) : null;
    final ant = txt(d, 'anterior');
    final esMes = d['es_mes'] != false;
    final esActual = d.containsKey('es_actual') ? aBool(d['es_actual']) : txt(d, 'mes') == _mesHoy;
    final tieneAnt = antNav != null || ant.isNotEmpty;
    return _Panel(
      relleno: const EdgeInsets.fromLTRB(22, 28, 22, 24),
      hijos: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _mHueco, borderRadius: BorderRadius.circular(20), border: Border.all(color: _mLinea)),
            child: Icon(Icons.track_changes_rounded, size: 30, color: _mGris),
          ),
        ),
        const SizedBox(height: 12),
        Text(aListaDeMapas(d['tiendas']).isEmpty && esActual && esMes ? 'Tu tienda no tiene meta este mes' : 'Sin meta en ${txt(d, 'titulo')}',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _mTinta)),
        const SizedBox(height: 6),
        Text(
          _gestiona ? 'Ninguna tienda tiene meta en ${txt(d, 'titulo')}. Ponlas aquí para activar su tablero.' : 'La meta de cada tienda la pone la oficina. Cuando la pongan, sale aquí.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: _mGris, height: 1.4),
        ),
        if (_gestiona || tieneAnt) ...[
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (_gestiona)
                FilledButton.icon(
                  key: const ValueKey('mt_sin_poner'),
                  onPressed: _abrirEditarTodas,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: Text('Poner metas de ${txt(d, 'nombre_mes')}'),
                  style: FilledButton.styleFrom(
                      backgroundColor: _mAzul, foregroundColor: Colors.white, minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                ),
              if (tieneAnt)
                FilledButton(
                  key: const ValueKey('mt_sin_ant'),
                  onPressed: () => antNav != null ? _irAPeriodo(antNav) : _irAMes(ant),
                  style: FilledButton.styleFrom(
                      backgroundColor: _mTinta, foregroundColor: pal.fondo, minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text(ant.isNotEmpty ? 'Ver ${metaNombreMes(ant)}' : 'Ver período anterior'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── Piezas ──

class _Panel extends StatelessWidget {
  const _Panel({this.titulo, this.sub, required this.hijos, this.relleno = const EdgeInsets.fromLTRB(16, 14, 16, 12)});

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
        color: _mPapel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _mLinea),
        boxShadow: const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null) Semantics(header: true, child: Text(titulo!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _mTinta, letterSpacing: -0.2))),
          if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: TextStyle(fontSize: 12.5, color: _mGris, fontFeatures: _tabular))),
          if (titulo != null) const SizedBox(height: 8),
          ...hijos,
        ],
      ),
    );
  }
}

/// El anillo de la meta: se llena hasta el % con una salida exponencial (y sin moverse si el teléfono pide menos
/// movimiento); lograda, en verde y con su ✓. [clave] es el mes y la tienda: al cambiar de uno a otro vuelve a llenarse.
class _Anillo extends StatelessWidget {
  const _Anillo({required this.pct, required this.llego, required this.clave});

  final double pct;
  final bool llego;
  final String clave;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.of(context).disableAnimations;
    final color = llego ? _mVerdeVivo : _mTinta;
    return Semantics(
      label: '${metaPct(pct)} por ciento de la meta${llego ? ': meta lograda' : ''}',
      excludeSemantics: true,
      child: SizedBox(
        width: 188,
        height: 188,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(clave),
          tween: Tween<double>(begin: quieto ? pct : 0, end: pct),
          duration: quieto ? Duration.zero : const Duration(milliseconds: 1100),
          curve: Curves.easeOutExpo,
          builder: (_, v, __) => Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: _PintorAnillo(pct: v, carril: _mLinea, color: color))),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: czNumero(math.max(0, v).floor(), 0), style: TextStyle(fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1.6, color: _mTinta, height: 1)),
                        TextSpan(text: '%', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: pal.tinta2, height: 1)),
                      ]),
                      key: const ValueKey('mt_pct'),
                      style: const TextStyle(fontFeatures: _tabular),
                    ),
                    const SizedBox(height: 6),
                    Text(llego ? '¡Meta lograda!' : 'de la meta', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: llego ? _mVerde : _mGris)),
                  ],
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: AnimatedScale(
                  scale: llego ? 1 : 0.6,
                  duration: quieto ? Duration.zero : const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  child: AnimatedOpacity(
                    opacity: llego ? 1 : 0,
                    duration: quieto ? Duration.zero : const Duration(milliseconds: 220),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: _mVerdeVivo, shape: BoxShape.circle, border: Border.all(color: _mPapel, width: 4)),
                      child: const Icon(Icons.check_rounded, color: Colors.white, size: 22),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PintorAnillo extends CustomPainter {
  _PintorAnillo({required this.pct, required this.carril, required this.color});

  final double pct;
  final Color carril;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const grosor = 15.0;
    final centro = size.center(Offset.zero);
    final radio = math.min(size.width, size.height) / 2 - grosor / 2 - 1;
    final rect = Rect.fromCircle(center: centro, radius: radio);
    canvas.drawCircle(centro, radio, Paint()
      ..color = carril
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor);
    final f = pct.clamp(0.0, 100.0) / 100;
    if (f <= 0.0005) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * f,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = grosor,
    );
  }

  @override
  bool shouldRepaint(_PintorAnillo old) => old.pct != pct || old.color != color || old.carril != carril;
}

/// Lo que lleva la tienda, grande: rueda hasta su valor al cambiar de mes o de tienda.
class _LlevaRodante extends StatelessWidget {
  const _LlevaRodante({required this.valor});

  final double valor;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.of(context).disableAnimations;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: quieto ? valor : 0, end: valor),
      duration: quieto ? Duration.zero : const Duration(milliseconds: 620),
      curve: Curves.easeOutExpo,
      builder: (_, v, __) => MontoCz((v * 100).round() / 100, tamano: 30, color: _mTinta),
    );
  }
}

/// Una cifra de la lectura: lo que es (con su explicación debajo) y el monto (con su pastilla debajo, si la lleva).
class _Cifra extends StatelessWidget {
  const _Cifra(this.titulo, this.valor, {this.sub, this.pastilla});

  final String titulo;
  final String valor;
  final String? sub;
  final Widget? pastilla;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _mGris, height: 1.3)),
                if (sub != null && sub!.isNotEmpty) Text(sub!, style: TextStyle(fontSize: 12, color: _mGris, height: 1.35, fontFeatures: _tabular)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(valor, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _mTinta, fontFeatures: _tabular)),
              if (pastilla != null) Padding(padding: const EdgeInsets.only(top: 5), child: pastilla),
            ],
          ),
        ],
      ),
    );
  }
}

/// «Llegas» en verde, «Faltarían $183» en rojo, o el delta contra el mes anterior.
class _PastillaEstado extends StatelessWidget {
  const _PastillaEstado(this.texto, {required this.bien, this.igual = false, this.icono});

  final String texto;
  final bool bien;
  final bool igual;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final fondo = igual ? _mHueco : (bien ? _mVerdeVelo : _mRojoVelo);
    final letra = igual ? pal.tinta2 : (bien ? _mVerde : _mRojo);
    return Container(
      height: 26,
      padding: EdgeInsets.fromLTRB(icono == null ? 10.0 : 7.0, 0, 10, 0),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[Icon(icono, size: 15, color: letra), const SizedBox(width: 3)],
          Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: letra, fontFeatures: _tabular)),
        ],
      ),
    );
  }
}

/// Una línea discontinua: el separador de la lectura y la raya de la tira.
class _Rayado extends StatelessWidget {
  const _Rayado({required this.color, this.grosor = 1});

  final Color color;
  final double grosor;

  @override
  Widget build(BuildContext context) => SizedBox(height: grosor, child: CustomPaint(painter: _PintorRayado(color: color, grosor: grosor)));
}

class _PintorRayado extends CustomPainter {
  _PintorRayado({required this.color, required this.grosor});

  final Color color;
  final double grosor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = grosor;
    const trazo = 5.0;
    const hueco = 4.0;
    for (var x = 0.0; x < size.width; x += trazo + hueco) {
      canvas.drawLine(Offset(x, grosor / 2), Offset(math.min(x + trazo, size.width), grosor / 2), p);
    }
  }

  @override
  bool shouldRepaint(_PintorRayado old) => old.color != color || old.grosor != grosor;
}

/// Un día de la tira: su barra contra la raya (la meta entre los días del mes); verde si la pasó, punteado si no ha
/// llegado, el abierto en tinta y hoy con su punto azul.
class _CeldaDia extends StatelessWidget {
  const _CeldaDia({required this.x, required this.tope, required this.ritmo, required this.abierto, required this.alTocar});

  final Map<String, dynamic> x;
  final double tope;
  final double ritmo;
  final bool abierto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final futuro = aBool(x['futuro']);
    final hoy = aBool(x['hoy']);
    final cumplio = aBool(x['cumplio']);
    final neto = aNum(x['neto']);
    const alto = 62.0;
    final double h = futuro ? 10.0 : math.max(3.0, math.max(0.0, neto) / tope * alto);
    final double? raya = ritmo > 0 ? (ritmo / tope * alto).clamp(0.0, alto).toDouble() : null;
    // Lo que va sobre la pastilla de tinta del día abierto: el color del fondo (blanco de día; oscuro de noche, cuando la
    // tinta es clara), y el verde y el azul que se leen sobre ella.
    final sobre = pal.fondo;
    final verdeSobre = pal.nocturno ? const Color(0xFF15803D) : const Color(0xFF4ADE80);
    final azulSobre = pal.nocturno ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD);
    final barra = abierto
        ? (cumplio ? verdeSobre : sobre)
        : (cumplio ? _mVerdeVivo : (neto <= 0 ? _mLinea : _mBarra));
    final letra = abierto ? sobre : (futuro ? _mGris : pal.tinta2);
    final nombre = '${metaDiaLargo(txt(x, 'dia'))}${hoy ? ' (hoy)' : ''}'
        '${futuro ? ': todavía no' : ': ${czUsd(neto)}, ${czPlural(aInt(x['facturas']), 'factura', 'facturas')}${cumplio ? ', pasó la raya' : ''}'}';
    return Semantics(
      button: !futuro,
      selected: abierto,
      label: nombre,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('mt_dia_${txt(x, 'dia')}'),
        borderRadius: BorderRadius.circular(14),
        onTap: futuro || abierto ? null : alTocar,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.only(top: 6, bottom: 5),
          decoration: abierto ? BoxDecoration(color: _mTinta, borderRadius: BorderRadius.circular(14)) : null,
          child: Column(
            children: [
              SizedBox(
                height: alto,
                width: double.infinity,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    if (raya != null)
                      Positioned(
                        left: -2,
                        right: -2,
                        bottom: raya,
                        child: Opacity(opacity: abierto ? 0.5 : 0.55, child: _Rayado(color: abierto ? sobre : _mRaya, grosor: 2)),
                      ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      width: 16,
                      height: h,
                      decoration: futuro
                          ? BoxDecoration(border: Border.all(color: _mBarra, width: 1.5), borderRadius: BorderRadius.circular(4))
                          : BoxDecoration(color: barra, borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2))),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(txt(x, 'sem'), maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: abierto ? sobre : _mGris)),
              Text('${aInt(x['d'])}', maxLines: 1, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: letra, fontFeatures: _tabular)),
              const SizedBox(height: 3),
              Container(width: 5, height: 5, decoration: hoy ? BoxDecoration(color: abierto ? azulSobre : _mAzul, shape: BoxShape.circle) : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un mes de la tira cuando el rango supera los 62 días (Año o rango largo).
class _CeldaMesTira extends StatelessWidget {
  const _CeldaMesTira({required this.x, required this.tope, required this.abierto, required this.alTocar});

  final Map<String, dynamic> x;
  final double tope;
  final bool abierto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final futuro = aBool(x['futuro']);
    final hoy = aBool(x['hoy']);
    final cumplio = aBool(x['cumplio']);
    final neto = aNum(x['neto']);
    final meta = aNum(x['meta']);
    const alto = 62.0;
    final double h = futuro ? 10.0 : math.max(3.0, math.max(0.0, neto) / tope * alto);
    final double? raya = meta > 0 ? (meta / tope * alto).clamp(0.0, alto).toDouble() : null;
    final sobre = pal.fondo;
    final verdeSobre = pal.nocturno ? const Color(0xFF15803D) : const Color(0xFF4ADE80);
    final azulSobre = pal.nocturno ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD);
    final barra = abierto ? (cumplio ? verdeSobre : sobre) : (cumplio ? _mVerdeVivo : (neto <= 0 ? _mLinea : _mBarra));
    final letra = abierto ? sobre : (futuro ? _mGris : pal.tinta2);
    return Semantics(
      button: !futuro,
      selected: abierto,
      label: '${txt(x, 'titulo')}: ${czUsd(neto)}',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('mt_mes_tira_${txt(x, 'mes')}'),
        borderRadius: BorderRadius.circular(14),
        onTap: futuro || abierto ? null : alTocar,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2),
          padding: const EdgeInsets.only(top: 6, bottom: 5),
          decoration: abierto ? BoxDecoration(color: _mTinta, borderRadius: BorderRadius.circular(14)) : null,
          child: Column(
            children: [
              SizedBox(
                height: alto,
                width: double.infinity,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    if (raya != null)
                      Positioned(
                        left: -2,
                        right: -2,
                        bottom: raya,
                        child: Opacity(opacity: abierto ? 0.5 : 0.55, child: _Rayado(color: abierto ? sobre : _mRaya, grosor: 2)),
                      ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      width: 18,
                      height: h,
                      decoration: futuro
                          ? BoxDecoration(border: Border.all(color: _mBarra, width: 1.5), borderRadius: BorderRadius.circular(4))
                          : BoxDecoration(color: barra, borderRadius: const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(2))),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(txt(x, 'sem'), maxLines: 1, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: abierto ? sobre : _mGris)),
              Text(txt(x, 'd'), maxLines: 1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: letra)),
              const SizedBox(height: 3),
              Container(width: 5, height: 5, decoration: hoy ? BoxDecoration(color: abierto ? azulSobre : _mAzul, shape: BoxShape.circle) : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una opción del selector de fechas rápido.
class _OpcionFecha extends StatelessWidget {
  const _OpcionFecha({super.key, required this.nombre, required this.sub, required this.elegida, required this.alTocar});

  final String nombre;
  final String sub;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: elegida ? _mHueco : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(nombre, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _mTinta)),
                    if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _mGris, fontFeatures: _tabular)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(width: 22, child: elegida ? Icon(Icons.check_rounded, color: _mAzul, size: 22) : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una de las tiendas en la hoja para elegir: su nombre, su % (en verde si ya llegó) y la ✓ de la elegida.
class _OpcionTienda extends StatelessWidget {
  const _OpcionTienda({super.key, required this.t, required this.elegida, required this.alTocar});

  final Map<String, dynamic> t;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final pct = aNumONulo(t['pct']);
    final meta = aNumONulo(t['meta']);
    final neto = aNum(t['neto']);
    final ok = pct != null && pct >= 100;
    final subDirecto = txt(t, 'subtitulo');
    final sub = subDirecto.isNotEmpty
        ? subDirecto
        : (meta != null && meta > 0
            ? '${czUsd(neto)} de ${metaUsd0(meta)}${ok ? ' · Meta lograda' : ' · faltan ${metaFaltaTxt(math.max(0, meta - neto))}'}'
            : '');
    return Material(
      color: elegida ? _mHueco : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(t, 'nombre'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: _mTinta)),
                    if (sub.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(sub, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _mGris, fontFeatures: _tabular)),
                      ),
                  ],
                ),
              ),
              if (pct != null)
                Text('${metaPct(pct)} %',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pct >= 100 ? _mVerde : _mGris, fontFeatures: _tabular)),
              const SizedBox(width: 10),
              SizedBox(width: 22, child: elegida ? Icon(Icons.check_rounded, color: _mAzul, size: 22) : null),
            ],
          ),
        ),
      ),
    );
  }
}

/// El botón «Ranking» de la cabecera (18 nov 2026): la copa y la palabra en una pastilla clara, o solo la copa.
class _BotonRanking extends StatelessWidget {
  const _BotonRanking({required this.soloCopa, required this.alTocar});

  final bool soloCopa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final forma = BorderRadius.circular(999);
    return Tooltip(
      message: 'Ranking de tiendas',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Ranking de tiendas',
        excludeSemantics: true,
        child: Material(
          color: _mPapel,
          borderRadius: forma,
          elevation: 0,
          child: InkWell(
            key: const ValueKey('mt_ranking'),
            borderRadius: forma,
            onTap: alTocar,
            child: Container(
              height: 40,
              width: soloCopa ? 40 : null,
              padding: soloCopa ? null : const EdgeInsets.fromLTRB(11, 0, 14, 0),
              decoration: BoxDecoration(
                borderRadius: forma,
                border: Border.all(color: pal.nocturno ? _mLinea : const Color(0x0F0F172A)),
                boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 3, offset: Offset(0, 1))],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.emoji_events_outlined, size: 20, color: _mCopa),
                  if (!soloCopa) ...[
                    const SizedBox(width: 6),
                    Text('Ranking', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _mTinta)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un producto de lo que más vende: su foto, cuántos se vendieron y a cuánto, y cuántos de él solo cubren lo que falta.
class _FilaTop extends StatelessWidget {
  const _FilaTop({required this.x, required this.faltaAlgo});

  final Map<String, dynamic> x;
  final bool faltaAlgo;

  @override
  Widget build(BuildContext context) {
    final unidades = aNum(x['unidades']);
    final faltan = aInt(x['faltan']);
    final uds = unidades == unidades.roundToDouble() ? czNumero(unidades, 0) : czNumero(unidades, 2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          FotoProducto(txt(x, 'imagen'), lado: 56, nombre: txt(x, 'nombre')),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(x, 'nombre'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _mTinta, height: 1.3)),
                const SizedBox(height: 2),
                Text('$uds vendidos · a ${czUsd(x['precio'])}', style: TextStyle(fontSize: 12, color: _mGris, fontFeatures: _tabular)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(faltaAlgo && faltan > 0 ? '≈ ${czNumero(faltan, 0)}' : uds,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: _mTinta, fontFeatures: _tabular)),
              Text(faltaAlgo && faltan > 0 ? 'más de este' : 'vendidos', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _mGris)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Un recomendado: su foto, su precio y lo que hay en existencia, y cuántos vender y cuánto suman a la meta. Nunca el costo.
class _FilaRecomendado extends StatelessWidget {
  const _FilaRecomendado({required this.x});

  final Map<String, dynamic> x;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          FotoProducto(txt(x, 'imagen'), lado: 56, nombre: txt(x, 'nombre')),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(x, 'nombre'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _mTinta, height: 1.3)),
                const SizedBox(height: 2),
                Text('a ${czUsd(x['precio'])} · tienes ${metaCantidad(aNum(x['existencia']))}', style: TextStyle(fontSize: 12, color: _mGris, fontFeatures: _tabular)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(czNumero(aInt(x['vender']), 0),
                  key: ValueKey('mt_rec_${aInt(x['producto_id'])}'),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: _mTinta, fontFeatures: _tabular)),
              Text('por vender', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _mGris)),
              Text('+${metaUsd0(aNum(x['aporte']))}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.tinta2, fontFeatures: _tabular)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio(this.titulo, this.texto);

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: _mHueco, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _mTinta)),
          const SizedBox(height: 2),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _mGris)),
        ],
      ),
    );
  }
}
