import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/avatar.dart';
import '../ui/apariencia.dart';

const _indigo = Color(0xFF4F46E5);
const _morado = Color(0xFF6D28D9);
const _verde = Color(0xFF059669);
const _ambar = Color(0xFFD97706);
const _rojo = Color(0xFFDC2626);
const _teal = Color(0xFF0F766E);
const _tonos = [Color(0xFF4F46E5), Color(0xFF0F766E), Color(0xFFDB2777), Color(0xFFD97706), Color(0xFF2563EB), Color(0xFF7C3AED), Color(0xFF059669), Color(0xFFDC2626)];

/// «$1.234» sin decimales desde mil; «$56,40» por debajo (el `usd` de la página de metas).
String _usd(dynamic n) {
  final v = aNum(n);
  if (v.abs() >= 1000) return '\$${formatoEntero(v)}';
  return '\$${formatoMonto(v)}';
}

String _num(dynamic n) => cantidad(n);

/// «12,5 %», con un decimal como mucho (`maximumFractionDigits: 1` de la web).
String _pct(dynamic n) {
  final v = aNumONulo(n);
  if (v == null) return '—';
  final r = (v * 10).round() / 10;
  final t = r == r.roundToDouble() ? formatoEntero(r) : formatoMonto(r).replaceFirst(RegExp(r'0$'), '');
  return '$t %';
}

/// El color de una barra dice si va al ritmo del período: a mitad de período, el 50 % va bien; cerrado, solo el 100 %.
Color _color(double? p, double ritmo) {
  if (p == null) return const Color(0xFFCBD5E1);
  if (p >= 100) return _verde;
  if (p >= ritmo) return _teal;
  if (p >= ritmo * 0.6) return _ambar;
  return _rojo;
}

/// «Metas y logros» (`chat/metas.blade.php`): los números del vendedor en el período del 21 al 20, el ranking de su
/// equipo, lo más vendido y sus clientes nuevos; y lo cobrado con sus comisiones cuando se mira a sí mismo.
class MetasPantalla extends StatefulWidget {
  const MetasPantalla({super.key, required this.api});

  final Api api;

  @override
  State<MetasPantalla> createState() => _MetasPantallaState();
}

class _MetasPantallaState extends State<MetasPantalla> {
  List<({String clave, String nombre})> _periodos = const [];
  List<({int id, String nombre})> _opciones = const [];
  String _periodo = '';
  int _vendedor = 0;
  int _yo = 0;
  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;
  final _comisiones = <String, Map<String, dynamic>>{};
  bool _pidiendoComisiones = false;

  // «Venta de filtros» (28 oct 2026): si se pinta su botón (solo gerentes con equipo y Admin, lo decide el servidor) y
  // el «hoy» del servidor, que es el que vale para «Hoy» y el mes en curso.
  bool _filtros = false;
  String _hoy = '';

  // Lo que se elige en cada caja.
  String _modo = 'pct';
  String _orden = 'usd';
  String _top = 'yo';
  bool _todas = false;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    setState(() => _error = null);
    final cacheIni = await widget.api.leerCache('/mi-panel/metas/inicio');
    if (cacheIni != null && _periodos.isEmpty) {
      _periodos = aListaDeMapas(cacheIni['periodos']).map((p) => (clave: txt(p, 'clave'), nombre: txt(p, 'nombre'))).toList();
      _opciones = aListaDeMapas(cacheIni['opciones']).map((o) => (id: aInt(o['id']), nombre: txt(o, 'nombre'))).toList();
      _yo = aInt(cacheIni['yo']);
      _filtros = aBool(cacheIni['filtros']);
      _hoy = txt(cacheIni, 'hoy');
      _vendedor = aInt(cacheIni['inicial']) > 0 ? aInt(cacheIni['inicial']) : _yo;
      _periodo = _periodos.isEmpty ? '' : _periodos.first.clave;
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/metas/inicio'));
      _periodos = aListaDeMapas(r['periodos']).map((p) => (clave: txt(p, 'clave'), nombre: txt(p, 'nombre'))).toList();
      _opciones = aListaDeMapas(r['opciones']).map((o) => (id: aInt(o['id']), nombre: txt(o, 'nombre'))).toList();
      _yo = aInt(r['yo']);
      _filtros = aBool(r['filtros']);
      _hoy = txt(r, 'hoy');
      _vendedor = aInt(r['inicial']) > 0 ? aInt(r['inicial']) : _yo;
      _periodo = _periodos.isEmpty ? '' : _periodos.first.clave;
      await _cargar();
    } on ApiError catch (e) {
      if (_periodos.isNotEmpty) {
        await _cargar();
        return;
      }
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  Future<void> _cargar() async {
    final query = {
      'vendedor': '$_vendedor',
      if (_periodo.isNotEmpty) 'periodo': _periodo,
    };
    if (_d == null) {
      final cache = await widget.api.leerCache('/mi-panel/metas/datos', query: query);
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/metas/datos', query: query));
      if (!mounted) return;
      setState(() => _d = r);
      if (_vendedor == _yo) _cargarComisiones();
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d != null) {
        // Conserva los datos ya mostrados en pantalla si cambió a un vendedor/período que no estaba descargado offline.
        final vendCargado = aInt(aMapa(_d!['vendedor'])['id']);
        final perCargado = txt(aMapa(_d!['periodo']), 'clave');
        setState(() {
          if (vendCargado > 0) _vendedor = vendCargado;
          if (perCargado.isNotEmpty && _periodos.any((p) => p.clave == perCargado)) _periodo = perCargado;
        });
        avisoCorto(context, e.sinRed ? '${e.avisoCorto}: ese filtro aún no está descargado.' : e.mensaje, mal: true);
      } else {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
    if (mounted) setState(() => _cargando = false);
  }

  /// Lo cobrado y las comisiones del MISMO período: solo las de quien pregunta, y se calcula una vez por período.
  Future<void> _cargarComisiones() async {
    final hasta = _periodo;
    if (hasta.isEmpty || _comisiones.containsKey(hasta) || _pidiendoComisiones) return;
    _pidiendoComisiones = true;
    try {
      final r = await widget.api.get('/mi-panel/metas/datos', query: {'seccion': 'comisiones', 'cierre': hasta});
      _comisiones[hasta] = aBool(r['success']) ? r : {'error': txt(r, 'msg').isEmpty ? 'No se pudo calcular' : txt(r, 'msg')};
    } on ApiError catch (e) {
      _comisiones[hasta] = {'error': e.mensaje};
    }
    _pidiendoComisiones = false;
    if (mounted) setState(() {});
  }

  /// «Venta de filtros» (28 oct 2026): en la web es una capa a pantalla completa sobre Metas; aquí, su pantalla.
  void _abrirFiltros() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VentaFiltrosPantalla(api: widget.api, hoy: _hoy, periodos: _periodos, periodo: _periodo),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
      appBar: AppBar(
        title: const Text('Metas y logros'),
        backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
        bottom: _cargando && d != null ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _iniciar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
                children: [
                  if (esRespuestaOffline(d)) BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
                  _selectores(),
                  _Hero(d: d, yo: _yo, alFiltros: _filtros ? _abrirFiltros : null),
                  _kpis(d),
                  if (aInt(aMapa(d['vendedor'])['id']) == _yo) _cajaComisiones(),
                  _cajaMetas(d),
                  _cajaRanking(d),
                  _cajaTop(d),
                  _cajaNuevos(d),
                ],
              ),
            ),
    );
  }

  Widget _selectores() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: _Desplegable<String>(
              valor: _periodo,
              opciones: [for (final p in _periodos) (p.clave, p.nombre)],
              alCambiar: (v) {
                setState(() => _periodo = v);
                _cargar();
              },
            ),
          ),
          if (_opciones.length > 1) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _Desplegable<int>(
                valor: _vendedor,
                opciones: [for (final o in _opciones) (o.id, o.id == _yo ? '${o.nombre} (tú)' : o.nombre)],
                alCambiar: (v) {
                  setState(() => _vendedor = v);
                  _cargar();
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpis(Map<String, dynamic> d) {
    final k = aMapa(d['kpis']);
    final per = aMapa(d['periodo']);
    final cob = aMapa(k['cobertura']);
    final kpis = [
      ('🧾', _num(k['facturas']), 'Facturas', 'Ticket promedio ${_usd(k['ticket_usd'])}'),
      ('👥', _num(k['clientes']), 'Clientes atendidos', ''),
      ('✨', _num(k['clientes_nuevos']), 'Clientes nuevos', 'primera compra en el período'),
      ('🎯', _usd(k['foco_usd']), 'Venta foco', '${_pct(k['participacion_pct'])} de lo vendido'),
      ('📦', '${aInt(cob['vendidos'])} de ${aInt(cob['total'])}', 'Cobertura', '${_pct(cob['pct'])}${aBool(cob['de_metas']) ? ' de tus productos meta' : ' de los productos foco'}'),
      ('📈', _usd(k['ventas_antes_usd']), 'Período anterior', aBool(per['en_curso']) ? 'mismos días, ${txt(per, 'anterior')}' : txt(per, 'anterior')),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, caja) {
          final ancho = (caja.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final x in kpis)
                Container(
                  width: ancho,
                  padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(x.$1, style: const TextStyle(fontSize: 18)),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(x.$2, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                      ),
                      Text(x.$3, style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                      if (x.$4.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(x.$4, style: TextStyle(fontSize: 11.5, color: pal.gris2))),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _cajaComisiones() {
    final c = _comisiones[_periodo];
    Widget cuerpo;
    if (c == null) {
      cuerpo = Padding(padding: EdgeInsets.all(16), child: Center(child: Text('Calculando lo que llevas cobrado…', style: TextStyle(color: pal.gris))));
    } else if (c['error'] != null) {
      cuerpo = Column(
        children: [
          Text(txt(c, 'error'), textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
          TextButton(
            onPressed: () {
              _comisiones.remove(_periodo);
              _cargarComisiones();
              setState(() {});
            },
            child: const Text('Reintentar'),
          ),
        ],
      );
    } else if (!aBool(c['tiene'])) {
      cuerpo = Text('No tienes tipos de comisión asignados. Si vendes a comisión, pídeselo a administración.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris));
    } else {
      final estado = txt(c, 'estado');
      final estados = {
        'pendiente': 'Por verificar',
        'verificado': 'Verificado: por pagar',
        'pagado': 'Pagado${txt(c, 'fecha_pago').isEmpty ? '' : ' el ${_diaMes(txt(c, 'fecha_pago'))}'}',
      };
      final menos = [
        (aNum(c['retencion']), 'Retención (se devuelve a fin de año)'),
        (aNum(c['asistencia']), 'Asistencia${aInt(c['faltas']) > 0 ? ' (${aInt(c['faltas'])} falta${aInt(c['faltas']) == 1 ? '' : 's'})' : ''}'),
        (aNum(c['descontar']), 'Descontar'),
        (aNum(c['deuda']), 'Cuota de deuda'),
      ].where((x) => x.$1 > 0.004).toList();
      final per = aMapa(c['periodo']);
      cuerpo = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: _DatoCom('Lo que llevas cobrado', _usd(c['cobrado']))),
              Expanded(child: _DatoCom('Tu comisión', _usd(c['comision']))),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: pal.claro(Color(0xFFF0FDF4)), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Te toca cobrar', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                      Text(estados[estado] ?? estado, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_teal))),
                    ],
                  ),
                ),
                Text(_usd(c['pagar']), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: pal.oscuro(_verde))),
              ],
            ),
          ),
          for (final l in aListaDeMapas(c['lineas']))
            _FilaMeta(
              titulo: txt(l, 'tipo'),
              sub: '${l['pct'] == null ? 'sin % asignado' : _pct(l['pct'])} de lo cobrado: ${_usd(l['cobrado'])}',
              derecha: _usd(l['comision']),
            ),
          if (menos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                children: [
                  for (final x in menos)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(child: Text(x.$2, style: TextStyle(fontSize: 12.5, color: pal.oscuro(Color(0xFF475569))))),
                          Text('−${_usd(x.$1)}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${aNum(c['castigo_mora']) > 0.004 ? 'La comisión ya trae −${_usd(c['castigo_mora'])} por cobros con mora. ' : ''}'
              '${aBool(per['en_curso']) ? 'Período en curso: es lo cobrado hasta hoy y puede cambiar hasta el ${_diaMes(txt(per, 'hasta'))}. ' : ''}'
              'Calculado el ${txt(c, 'calculado')}.',
              style: TextStyle(fontSize: 11.5, color: pal.gris2),
            ),
          ),
        ],
      );
    }
    return _Caja(titulo: '💰 Mis cobros y comisiones', child: cuerpo);
  }

  Widget _cajaMetas(Map<String, dynamic> d) {
    final m = aMapa(d['metas']);
    final ritmo = aNum(aMapa(d['periodo'])['ritmo_pct']);
    final esYo = aInt(aMapa(d['vendedor'])['id']) == _yo;
    final productos = aListaDeMapas(m['productos']);
    const tope = 8;
    final mostrar = _todas ? productos : productos.take(tope).toList();
    return _Caja(
      titulo: '🎯 ${esYo ? 'Mis metas' : 'Sus metas'}',
      derecha: _Segmentos(opciones: const [('pct', '%'), ('und', 'Unidades')], actual: _modo, alElegir: (v) => setState(() => _modo = v)),
      child: productos.isEmpty
          ? Text('${esYo ? 'No tienes' : 'No tiene'} metas cargadas para este período.\nSe asignan en el Tablero › Metas e incentivos.',
              textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 13.5))
          : Column(
              children: [
                for (final p in mostrar)
                  _FilaMeta(
                    titulo: '${aNum(p['pct']) >= 100 ? '✅ ' : ''}${txt(p, 'nombre')}',
                    sub: '${txt(p, 'sku').isEmpty ? '' : 'Cód. ${txt(p, 'sku')} · '}${_usd(p['usd'])}',
                    barra: (aNumONulo(p['pct']), ritmo),
                    derecha: _modo == 'pct' ? _pct(p['pct']) : '${_num(p['vendido'])} / ${_num(p['meta'])}',
                    abajoDerecha: _modo == 'pct' ? '${_num(p['vendido'])}/${_num(p['meta'])} u' : 'unidades',
                    verde: aNum(p['pct']) >= 100,
                  ),
                if (productos.length > tope)
                  TextButton(
                    onPressed: () => setState(() => _todas = !_todas),
                    child: Text(_todas ? 'Ver menos ▴' : 'Ver las ${productos.length} metas ▾'),
                  ),
              ],
            ),
    );
  }

  Widget _cajaRanking(Map<String, dynamic> d) {
    final ritmo = aNum(aMapa(d['periodo'])['ritmo_pct']);
    final rk = aListaDeMapas(d['ranking']).toList();
    if (_orden == 'meta') {
      rk.sort((a, b) {
        final pa = aNumONulo(a['pct']) ?? -1;
        final pb = aNumONulo(b['pct']) ?? -1;
        final c = pb.compareTo(pa);
        return c != 0 ? c : aNum(b['usd']).compareTo(aNum(a['usd']));
      });
    }
    final visto = aInt(aMapa(d['vendedor'])['id']);
    return _Caja(
      titulo: '🏆 Ranking${aBool(d['de_todos']) ? '' : ' de tu equipo'}',
      derecha: _Segmentos(opciones: const [('usd', 'Ventas'), ('meta', 'Meta')], actual: _orden, alElegir: (v) => setState(() => _orden = v)),
      child: rk.isEmpty
          ? Text('Nadie tiene metas cargadas para este período.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris))
          : Column(
              children: [
                for (var i = 0; i < rk.length; i++)
                  Builder(builder: (context) {
                    final r = rk[i];
                    final pos = _orden == 'meta' ? i + 1 : aInt(r['posicion']);
                    final medalla = pos >= 1 && pos <= 3 ? const ['🥇', '🥈', '🥉'][pos - 1] : null;
                    final id = aInt(r['id']);
                    final meta = aNum(r['meta']) > 0
                        ? (_modo == 'pct' ? '${_pct(r['pct'])} de la meta' : '${_num(r['cumplido'])} / ${_num(r['meta'])} u de la meta')
                        : 'sin meta';
                    final tocable = _opciones.any((o) => o.id == id) && id != visto;
                    return InkWell(
                      onTap: tocable
                          ? () {
                              setState(() => _vendedor = id);
                              _cargar();
                            }
                          : null,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                        decoration: BoxDecoration(color: id == _yo ? pal.claro(Color(0xFFEEF2FF)) : null, borderRadius: BorderRadius.circular(12)),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 30,
                              child: Text(medalla ?? '$pos', textAlign: TextAlign.center, style: TextStyle(fontSize: medalla == null ? 14 : 20, fontWeight: FontWeight.w800, color: pal.gris)),
                            ),
                            const SizedBox(width: 6),
                            _Iniciales(id: id, nombre: txt(r, 'nombre'), foto: txt(r, 'foto'), color: _tonos[id.abs() % _tonos.length]),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(child: Text(txt(r, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta))),
                                      if (id == _yo)
                                        Container(
                                          margin: const EdgeInsets.only(left: 6),
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                          decoration: BoxDecoration(color: _indigo, borderRadius: BorderRadius.circular(8)),
                                          child: const Text('Tú', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white)),
                                        ),
                                    ],
                                  ),
                                  Text('$meta · ${_num(r['facturas'])} fact.', style: TextStyle(fontSize: 12, color: pal.gris)),
                                  if (aNum(r['meta']) > 0) _Barra(pct: aNumONulo(r['pct']), ritmo: ritmo),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(_usd(r['usd']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
    );
  }

  Widget _cajaTop(Map<String, dynamic> d) {
    final esYo = aInt(aMapa(d['vendedor'])['id']) == _yo;
    final lista = aListaDeMapas(_top == 'yo' ? d['top'] : d['top_equipo']);
    return _Caja(
      titulo: '🔥 Lo más vendido',
      derecha: _Segmentos(
        opciones: [('yo', esYo ? 'Tú' : 'Él'), ('equipo', aBool(d['de_todos']) ? 'Todos' : 'Equipo')],
        actual: _top,
        alElegir: (v) => setState(() => _top = v),
      ),
      child: lista.isEmpty
          ? Text('Sin ventas en este período.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris))
          : Column(
              children: [
                for (var i = 0; i < lista.length; i++)
                  _FilaMeta(
                    posicion: i + 1,
                    titulo: txt(lista[i], 'nombre'),
                    sub: '${txt(lista[i], 'sku').isEmpty ? '' : 'Cód. ${txt(lista[i], 'sku')} · '}${_num(lista[i]['unidades'])} u',
                    derecha: _usd(lista[i]['usd']),
                  ),
              ],
            ),
    );
  }

  Widget _cajaNuevos(Map<String, dynamic> d) {
    final k = aMapa(d['kpis']);
    final lista = aListaDeMapas(d['clientes_nuevos']);
    return _Caja(
      titulo: '✨ Clientes nuevos',
      derecha: Text(_num(k['clientes_nuevos']), style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: pal.oscuro(_teal), height: 1)),
      child: lista.isEmpty
          ? Text('Ningún cliente compró por primera vez en este período.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris))
          : Column(
              children: [
                for (final c in lista)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        _Iniciales(nombre: txt(c, 'nombre'), color: _tonos[txt(c, 'nombre').length % _tonos.length]),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(txt(c, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                              Text('Primera compra el ${txt(c, 'fecha')}', style: TextStyle(fontSize: 12, color: pal.gris)),
                            ],
                          ),
                        ),
                        Text(_usd(c['usd']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  static String _diaMes(String iso) {
    final p = iso.length >= 10 ? iso.substring(0, 10).split('-') : const <String>[];
    return p.length == 3 ? '${p[2]}/${p[1]}' : iso;
  }
}

/// La tarjeta grande: el anillo con el % de la meta, las ventas del período y si se va al ritmo.
class _Hero extends StatefulWidget {
  const _Hero({required this.d, required this.yo, this.alFiltros});

  final Map<String, dynamic> d;
  final int yo;

  /// El botón «Filtros» arriba a la derecha (28 oct 2026): null, no sale (el vendedor no lo ve).
  final VoidCallback? alFiltros;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> with SingleTickerProviderStateMixin {
  /// El anillo se llena al pintarse, no aparece ya lleno.
  late final AnimationController _llenar;

  @override
  void initState() {
    super.initState();
    _llenar = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();
  }

  @override
  void didUpdateWidget(covariant _Hero old) {
    super.didUpdateWidget(old);
    if (!identical(old.d, widget.d)) _llenar.forward(from: 0);
  }

  @override
  void dispose() {
    _llenar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final k = aMapa(d['kpis']);
    final m = aMapa(d['metas']);
    final per = aMapa(d['periodo']);
    final v = aMapa(d['vendedor']);
    final esYo = aInt(v['id']) == widget.yo;
    final nombre = txt(v, 'nombre');
    final pct = aNumONulo(m['pct']);
    final avance = pct == null ? 0.0 : (pct > 100 ? 100.0 : pct) / 100;
    final ritmo = aNum(per['ritmo_pct']);
    final variacion = aNumONulo(k['variacion_pct']);
    final enCurso = aBool(per['en_curso']);
    final meta = aNum(m['meta']);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(colors: [_indigo, _morado, Color(0xFF9333EA)], stops: [0, 0.55, 1], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: const [BoxShadow(color: Color(0x404F46E5), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Avatar(id: aInt(v['id']), titulo: nombre, foto: txt(v, 'foto'), radio: 22, color: pal.claro(Color(0x33FFFFFF))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(esYo ? 'Hola, ${nombre.split(' ').first}' : nombre, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text('${txt(per, 'nombre')}${enCurso ? ' · día ${aInt(per['dias'])} de ${aInt(per['dias_periodo'])}' : ''}',
                          style: const TextStyle(fontSize: 12.5, color: Color(0xD9FFFFFF))),
                    ],
                  ),
                ),
                if (widget.alFiltros case final abrir?) ...[
                  const SizedBox(width: 8),
                  _BotonFiltros(alTocar: abrir),
                ],
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                SizedBox(
                  width: 122,
                  height: 122,
                  child: AnimatedBuilder(
                    animation: _llenar,
                    builder: (context, _) => CustomPaint(
                      painter: _Anillo(avance * Curves.easeOut.transform(_llenar.value)),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(pct == null ? '—' : '${pct.round()}%', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, height: 1)),
                            const SizedBox(height: 3),
                            Text(meta > 0 ? 'de la meta' : 'sin metas\nen el período', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Color(0xD9FFFFFF))),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Ventas del período', style: TextStyle(fontSize: 12.5, color: Color(0xD9FFFFFF))),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(_usd(k['ventas_usd']), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(color: pal.claro(Color(0x33FFFFFF)), borderRadius: BorderRadius.circular(12)),
                        child: Text(
                          variacion == null ? 'sin ventas en el período anterior' : '${variacion >= 0 ? '▲ +' : '▼ '}${_pct(variacion)} vs período anterior',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (meta > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text('${_num(m['cumplido'])} de ${_num(m['meta'])} unidades de la meta', style: const TextStyle(fontSize: 13, color: Color(0xE6FFFFFF))),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (enCurso && meta > 0)
              Container(
                margin: const EdgeInsets.only(top: 14),
                padding: const EdgeInsets.only(top: 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0x33FFFFFF))))),
                width: double.infinity,
                child: Text(
                  (pct ?? 0) >= ritmo
                      ? '🔥 Vas por delante del ritmo del período'
                      : '⏳ A esta altura del período el ritmo es ${_pct(ritmo)}: te falta ${_pct(math.max(0, ritmo - (pct ?? 0)))}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Anillo extends CustomPainter {
  _Anillo(this.avance);

  final double avance;

  @override
  void paint(Canvas canvas, Size size) {
    final centro = size.center(Offset.zero);
    final radio = size.width / 2 - 8;
    final fondo = Paint()
      ..color = const Color(0x38FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11;
    canvas.drawCircle(centro, radio, fondo);
    if (avance <= 0) return;
    final arco = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: centro, radius: radio), -math.pi / 2, 2 * math.pi * avance, false, arco);
  }

  @override
  bool shouldRepaint(covariant _Anillo old) => old.avance != avance;
}

class _Caja extends StatelessWidget {
  const _Caja({required this.titulo, required this.child, this.derecha});

  final String titulo;
  final Widget child;
  final Widget? derecha;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(child: Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta))),
                if (derecha != null) derecha!,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _Segmentos extends StatelessWidget {
  const _Segmentos({required this.opciones, required this.actual, required this.alElegir, this.lleno = false});

  final List<(String, String)> opciones;
  final String actual;
  final ValueChanged<String> alElegir;

  /// A todo lo ancho, las opciones del mismo tamaño y más altas para el dedo (el período de «Venta de filtros»,
  /// 28 oct 2026). Sin él, pegadas a la derecha del título de una caja, como siempre.
  final bool lleno;

  @override
  Widget build(BuildContext context) {
    Widget opcion((String, String) o) => Semantics(
          button: true,
          selected: o.$1 == actual,
          child: GestureDetector(
            onTap: () => alElegir(o.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              alignment: lleno ? Alignment.center : null,
              constraints: lleno ? const BoxConstraints(minHeight: 38) : null,
              padding: EdgeInsets.symmetric(horizontal: lleno ? 6 : 10, vertical: 5),
              decoration: BoxDecoration(color: o.$1 == actual ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(8)),
              child: Text(o.$2, style: TextStyle(fontSize: lleno ? 13.5 : 12, fontWeight: FontWeight.w700, color: o.$1 == actual ? pal.tinta : pal.gris)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFEEF2F7)), borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: lleno ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (final o in opciones) lleno ? Expanded(child: opcion(o)) : opcion(o),
        ],
      ),
    );
  }
}

class _FilaMeta extends StatelessWidget {
  const _FilaMeta({required this.titulo, required this.sub, required this.derecha, this.barra, this.abajoDerecha, this.verde = false, this.posicion});

  final String titulo;
  final String sub;
  final String derecha;
  final (double?, double)? barra;
  final String? abajoDerecha;
  final bool verde;
  final int? posicion;

  @override
  Widget build(BuildContext context) {
    final b = barra;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          if (posicion != null) SizedBox(width: 26, child: Text('$posicion', style: TextStyle(fontWeight: FontWeight.w800, color: pal.gris))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
                if (b != null) _Barra(pct: b.$1, ritmo: b.$2),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(derecha, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(verde ? _verde : pal.tinta))),
              if (abajoDerecha != null) Text(abajoDerecha!, style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({required this.pct, required this.ritmo});

  final double? pct;
  final double ritmo;

  @override
  Widget build(BuildContext context) {
    final p = pct;
    final ancho = p == null ? 0.0 : (p < 0 ? 0.0 : (p > 100 ? 1.0 : p / 100));
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: ancho, minHeight: 7, color: _color(p, ritmo), backgroundColor: pal.claro(Color(0xFFEEF2F7))),
      ),
    );
  }
}

class _Iniciales extends StatelessWidget {
  const _Iniciales({this.id = 0, required this.nombre, this.foto = '', required this.color});

  final int id;
  final String nombre;
  final String foto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Avatar(
      id: id,
      titulo: nombre,
      foto: foto.isEmpty ? null : foto,
      radio: 17,
      color: color,
    );
  }
}

class _DatoCom extends StatelessWidget {
  const _DatoCom(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(etiqueta, style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
        Text(valor, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pal.tinta)),
      ],
    );
  }
}

class _Desplegable<T> extends StatelessWidget {
  const _Desplegable({required this.valor, required this.opciones, required this.alCambiar});

  final T valor;
  final List<(T, String)> opciones;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final hay = opciones.any((o) => o.$1 == valor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: hay ? valor : null,
          isExpanded: true,
          style: TextStyle(fontSize: 13.5, color: pal.tinta, fontWeight: FontWeight.w600),
          items: [for (final o in opciones) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) alCambiar(v);
          },
        ),
      ),
    );
  }
}

// ── «Venta de filtros» (28 oct 2026) ─────────────────────────────────────────────────────────────────────────────

String _dos(int n) => n.toString().padLeft(2, '0');

/// «2026-10-28», como lo pide el servidor.
String _isoDia(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_dos(d.month)}-${_dos(d.day)}';

/// «28/10/2026».
String _diaLargo(DateTime d) => '${_dos(d.day)}/${_dos(d.month)}/${d.year}';

const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/// El período de los vendedores que contiene [dia] (2 nov 2026, Marcos: «período de los vendedores, del 21 al 20»), como
/// `CierreComisiones::periodoDe`: del 21 de un mes al 20 del siguiente.
({DateTime desde, DateTime hasta}) periodoDeVendedores(DateTime dia) {
  final desde = dia.day >= 21 ? DateTime(dia.year, dia.month, 21) : DateTime(dia.year, dia.month - 1, 21);
  return (desde: desde, hasta: DateTime(desde.year, desde.month + 1, 20));
}

/// Los últimos [n] períodos hasta el de [hoy], del más nuevo al más viejo, con la clave (su 20) y el nombre de
/// `Logros::periodos` («21 oct – 20 nov 2026»). Lo que se usa si Metas no los pasó.
List<({String clave, String nombre})> periodosDeVendedores(DateTime hoy, {int n = 13}) {
  final out = <({String clave, String nombre})>[];
  var p = periodoDeVendedores(hoy);
  for (var i = 0; i < n; i++) {
    final d = p.desde, h = p.hasta;
    out.add((clave: _isoDia(h), nombre: '${d.day} ${_mesesCortos[d.month - 1]} – ${h.day} ${_mesesCortos[h.month - 1]} ${h.year}'));
    p = periodoDeVendedores(d.subtract(const Duration(days: 1)));
  }
  return out;
}

/// «2026-10-28» → el día, sin hora. Null si no es una fecha.
DateTime? _leerDia(String iso) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// «Venta de filtros» (28 oct 2026, Marcos: «de todos los productos que sean filtros, ver con todos los vendedores
/// quién ha vendido más, diario, mensual y fecha específica; solo los gerentes y los admins»), como la capa de
/// `chat/metas.blade.php`: Hoy / Período (del 21 al 20) / Fechas, los totales, quién vende más (con sus filtros al tocarlo), los que no
/// vendieron ninguno y los más vendidos. Qué es un filtro, a quién se ve y hasta dónde llega el rango lo decide el
/// servidor (`App\Metas\VentaFiltros`, `mi-panel/metas/filtros`): aquí solo se pinta lo que llega.
class VentaFiltrosPantalla extends StatefulWidget {
  const VentaFiltrosPantalla({super.key, required this.api, this.hoy = '', this.periodos = const [], this.periodo = ''});

  final Api api;

  /// El «hoy» del servidor (`metas/inicio`, Y-m-d): «Hoy» y el período en curso son los suyos aunque el reloj del
  /// teléfono vaya mal. Vacío, el del teléfono.
  final String hoy;

  /// Los períodos de Metas (`metas/inicio`, del más nuevo al más viejo) y el que se está mirando allí, por su clave (el
  /// 20 con que cierra): la venta de filtros abre en ese, como la web. Sin ellos, los del 21 al 20 hasta hoy.
  final List<({String clave, String nombre})> periodos;
  final String periodo;

  @override
  State<VentaFiltrosPantalla> createState() => _VentaFiltrosPantallaState();
}

class _VentaFiltrosPantallaState extends State<VentaFiltrosPantalla> {
  /// `hoy`, `periodo` o `fechas`. Empieza por el período (2 nov 2026, Marcos: «que no sea por mes sino por período»).
  String _modo = 'periodo';
  late final DateTime _hoy;
  late final List<({String clave, String nombre})> _periodos;

  /// La clave del período elegido: su último día, un 20.
  late String _periodo;
  late DateTimeRange _fechas;
  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;

  /// Cada petición lleva su número: la respuesta de un período que ya no se mira no pisa la del nuevo (como el
  /// `MF.peticion` de la web).
  int _peticion = 0;

  /// Los vendedores con su detalle abierto.
  final _abiertos = <int>{};

  @override
  void initState() {
    super.initState();
    final ahora = DateTime.now();
    _hoy = _leerDia(widget.hoy) ?? DateTime(ahora.year, ahora.month, ahora.day);
    _periodos = widget.periodos.isNotEmpty ? widget.periodos : periodosDeVendedores(_hoy);
    _periodo = _periodos.any((p) => p.clave == widget.periodo) ? widget.periodo : _periodos.first.clave;
    // «Fechas» empieza por lo que va de mes, como la web.
    _fechas = DateTimeRange(start: DateTime(_hoy.year, _hoy.month), end: _hoy);
    _cargar();
  }

  /// El rango de un período por su clave, como `mfPeriodoRango` de la web: del 21 del mes anterior al 20; el que sigue
  /// en curso, solo hasta hoy.
  (String, String) _rangoDelPeriodo(String clave) {
    final h = _leerDia(clave) ?? _hoy;
    final desde = _isoDia(DateTime(h.year, h.month - 1, 21));
    final hoy = _isoDia(_hoy);
    return (desde, clave.compareTo(hoy) > 0 && desde.compareTo(hoy) <= 0 ? hoy : clave);
  }

  String _nombreDelPeriodo(String clave) => _periodos.firstWhere((p) => p.clave == clave, orElse: () => (clave: clave, nombre: clave)).nombre;

  (String, String) _rango() => switch (_modo) {
        'hoy' => (_isoDia(_hoy), _isoDia(_hoy)),
        'periodo' => _rangoDelPeriodo(_periodo),
        _ => (_isoDia(_fechas.start), _isoDia(_fechas.end)),
      };

  /// Lo que dice debajo del título: «Hoy, 28/10/2026», «21 oct – 20 nov 2026 · hasta hoy» o «01/10/2026 al 28/10/2026».
  String _nombreRango() {
    final (desde, hasta) = _rango();
    if (_modo == 'periodo') return '${_nombreDelPeriodo(_periodo)}${hasta != _periodo ? ' · hasta hoy' : ''}';
    if (desde == hasta) {
      final dia = _diaLargo(_modo == 'hoy' ? _hoy : _fechas.start);
      return desde == _isoDia(_hoy) ? 'Hoy, $dia' : dia;
    }
    return '${_diaLargo(_fechas.start)} al ${_diaLargo(_fechas.end)}';
  }

  Future<void> _cargar() async {
    final mia = ++_peticion;
    final (desde, hasta) = _rango();
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/metas/filtros', query: {'desde': desde, 'hasta': hasta}));
      if (!mounted) return;
      if (mia != _peticion) return;
      final rango = aMapa(r['rango']);
      final d0 = _leerDia(txt(rango, 'desde'));
      final h0 = _leerDia(txt(rango, 'hasta'));
      // Lo que el servidor contó es lo que vale: si se pidió más de un año, recorta el «desde».
      final recorte = _modo == 'fechas' && d0 != null && h0 != null && !h0.isBefore(d0) && _isoDia(d0) != desde ? DateTimeRange(start: d0, end: h0) : null;
      setState(() {
        _d = r;
        if (recorte != null) _fechas = recorte;
      });
      if (recorte != null) avisoCorto(context, 'Como mucho un año: se cuenta desde el ${_diaLargo(recorte.start)}.');
    } on ApiError catch (e) {
      if (!mounted) return;
      if (mia != _peticion) return;
      final msg = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      // Al deslizar para actualizar se queda lo que había y se avisa abajo; sin nada en pantalla, el error en su sitio.
      if (_d == null) {
        setState(() => _error = msg);
      } else {
        avisoCorto(context, msg, mal: true);
      }
    }
    if (mounted && mia == _peticion) setState(() => _cargando = false);
  }

  /// Otro período: lo de antes se quita (no se enseñan los números de un mes bajo el nombre de otro) y se pide.
  void _otroPeriodo(VoidCallback cambio) {
    setState(() {
      cambio();
      _d = null;
      _abiertos.clear();
    });
    _cargar();
  }

  void _elegirModo(String m) {
    if (m != _modo) _otroPeriodo(() => _modo = m);
  }

  void _elegirPeriodo(String clave) {
    if (clave == _periodo || !_periodos.any((p) => p.clave == clave)) return;
    _otroPeriodo(() => _periodo = clave);
  }

  Future<void> _elegirFechas() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(_hoy.year - 3), lastDate: _hoy, initialDateRange: _fechas);
    if (r == null || !mounted) return;
    final nuevo = DateTimeRange(start: DateTime(r.start.year, r.start.month, r.start.day), end: DateTime(r.end.year, r.end.month, r.end.day));
    if (nuevo != _fechas) _otroPeriodo(() => _fechas = nuevo);
  }

  /// Tocar un filtro (de un vendedor, o de los más vendidos) abre sus facturas del MISMO período (Marcos, 28 oct 2026:
  /// «darle a uno me lleve a las facturas y me muestre los detalles, la negociación»). Sin vendedor, las de todos los
  /// que se miran.
  VoidCallback _facturasDe({int? vendedor, required int producto}) => () {
        final (desde, hasta) = _rango();
        var quien = aBool(_d?['de_todos']) ? 'Todos los vendedores' : 'Tu equipo';
        if (vendedor != null) {
          quien = 'Vendedor';
          for (final r in aListaDeMapas(_d?['ranking'])) {
            if (aInt(r['id']) == vendedor) quien = txt(r, 'nombre');
          }
        }
        Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => FacturasDeFiltroPantalla(
            api: widget.api,
            producto: producto,
            vendedor: vendedor,
            desde: desde,
            hasta: hasta,
            subtitulo: '$quien · ${_nombreRango()}',
          ),
        ));
      };

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
      appBar: _barra('Venta de filtros', _nombreRango(), cargando: _cargando && d != null),
      body: RefreshIndicator(
        onRefresh: _cargar,
        // Fila a fila en slivers, no dentro de una tarjeta con su Column: desde el 28 oct 2026 llegan TODOS los filtros
        // de cada vendedor y del total, y así solo se construye lo que se ve.
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _lados(SliverToBoxAdapter(child: _selectorDePeriodo()), arriba: 4),
            if (d == null) SliverToBoxAdapter(child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)) else ..._secciones(d),
          ],
        ),
      ),
    );
  }

  Widget _selectorDePeriodo() {
    final i = _periodos.indexWhere((p) => p.clave == _periodo);
    final campo = BoxDecoration(color: pal.claro(Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(10));
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Segmentos(opciones: const [('hoy', 'Hoy'), ('periodo', 'Período'), ('fechas', 'Fechas')], actual: _modo, alElegir: _elegirModo, lleno: true),
          if (_modo == 'periodo')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  // Los períodos van del más nuevo al más viejo: el anterior es el que sigue en la lista.
                  IconButton(
                    tooltip: 'Período anterior',
                    onPressed: i + 1 < _periodos.length ? () => _elegirPeriodo(_periodos[i + 1].clave) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    // La web usa un `<select>` con los mismos períodos de Metas; aquí, las flechas y la lista.
                    child: PopupMenuButton<String>(
                      tooltip: 'Elegir el período',
                      initialValue: _periodo,
                      onSelected: _elegirPeriodo,
                      itemBuilder: (_) => [for (final p in _periodos) PopupMenuItem<String>(value: p.clave, child: Text(p.nombre))],
                      child: Container(
                        height: 42,
                        alignment: Alignment.center,
                        decoration: campo,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: Text(_nombreDelPeriodo(_periodo), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
                            Icon(Icons.arrow_drop_down, size: 20, color: pal.gris),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Período siguiente',
                    onPressed: i > 0 ? () => _elegirPeriodo(_periodos[i - 1].clave) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          if (_modo == 'fechas')
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: _elegirFechas,
                  borderRadius: BorderRadius.circular(10),
                  child: Ink(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: campo,
                    child: Row(
                      children: [
                        Icon(Icons.date_range, size: 20, color: pal.oscuro(_teal)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Desde y hasta', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                              Text('${_diaLargo(_fechas.start)} al ${_diaLargo(_fechas.end)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('Cambiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(_indigo))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _secciones(Map<String, dynamic> d) {
    final ranking = aListaDeMapas(d['ranking']);
    final con = ranking.where((r) => aNum(r['unidades']) > 0).toList();
    final sin = ranking.where((r) => !(aNum(r['unidades']) > 0)).toList();
    final top = aListaDeMapas(d['top']);
    final max = con.fold<double>(0, (m, r) => math.max(m, aNum(r['unidades'])));
    return [
      _lados(SliverToBoxAdapter(child: _HeroFiltros(t: aMapa(d['totales']), deTodos: aBool(d['de_todos'])))),
      _tarjeta(
        titulo: '🏆 Quién vende más filtros',
        filas: con.isEmpty
            ? [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('Nadie vendió filtros en este período.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
                ),
              ]
            : [for (final r in con) ..._filasDeVendedor(r, max)],
      ),
      if (sin.isNotEmpty)
        _tarjeta(
          titulo: '⛔ Sin filtros en este período',
          derecha: '${sin.length}',
          filas: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in sin)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: pal.claro(Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(10)),
                    child: Text(txt(r, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
                  ),
              ],
            ),
          ],
        ),
      if (top.isNotEmpty)
        _tarjeta(
          titulo: '🔩 Los filtros más vendidos',
          derecha: '${top.length}',
          filas: [
            for (var i = 0; i < top.length; i++)
              _FilaFiltro(
                posicion: i + 1,
                nombre: txt(top[i], 'nombre'),
                sub: '${txt(top[i], 'sku').isEmpty ? '' : 'Cód. ${txt(top[i], 'sku')} · '}lo vendieron ${aInt(top[i]['vendedores'])} '
                    '${aInt(top[i]['vendedores']) == 1 ? 'vendedor' : 'vendedores'}',
                unidades: aNum(top[i]['unidades']),
                usd: aNum(top[i]['usd']),
                alTocar: _facturasDe(producto: aInt(top[i]['product_id'])),
              ),
          ],
        ),
      _lados(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
            child: Text(
              'Cuentan los productos de las categorías de filtros y los que llevan «FILTRO» en el nombre, vendidos con precio. '
              'El vendedor es el de la factura o el del cliente. Toca un filtro para ver sus facturas.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: pal.gris2),
            ),
          ),
        ),
        abajo: 30,
      ),
    ];
  }

  /// Un vendedor del ranking y, si está abierto, sus filtros debajo (cada uno, una fila de la lista).
  List<Widget> _filasDeVendedor(Map<String, dynamic> r, double max) {
    final id = aInt(r['id']);
    final pos = aInt(r['posicion']);
    final medalla = pos >= 1 && pos <= 3 ? const ['🥇', '🥈', '🥉'][pos - 1] : null;
    final abierto = _abiertos.contains(id);
    // Todos sus filtros: desde el 28 oct 2026 no hay tope (`mas_productos` llega siempre en 0 y no se mira).
    final productos = aListaDeMapas(r['productos']);
    final distintos = productos.length;
    final unidades = aNum(r['unidades']);
    return [
      Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => setState(() => abierto ? _abiertos.remove(id) : _abiertos.add(id)),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            child: Row(
              children: [
                SizedBox(
                  width: 30,
                  child: Text(medalla ?? '$pos', textAlign: TextAlign.center, style: TextStyle(fontSize: medalla == null ? 14 : 20, fontWeight: FontWeight.w800, color: pal.gris)),
                ),
                const SizedBox(width: 6),
                _Iniciales(id: id, nombre: txt(r, 'nombre'), foto: txt(r, 'foto'), color: _tonos[id.abs() % _tonos.length]),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(r, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                      Text(
                        '${_usd(r['usd'])} · ${_num(r['facturas'])} fact. · ${_num(r['clientes'])} cli. · $distintos ${distintos == 1 ? 'filtro distinto' : 'filtros distintos'}',
                        style: TextStyle(fontSize: 12, color: pal.gris),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: max > 0 ? math.max(0.04, unidades / max) : 0.0,
                            minHeight: 7,
                            color: _teal,
                            backgroundColor: pal.claro(Color(0xFFEEF2F7)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 92),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_num(unidades), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                      Text('unidades', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris)),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                AnimatedRotation(
                  turns: abierto ? 0.25 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(Icons.chevron_right, size: 20, color: pal.gris2),
                ),
              ],
            ),
          ),
        ),
      ),
      if (abierto)
        for (final p in productos)
          _FilaFiltro(
            detalle: true,
            nombre: txt(p, 'nombre'),
            unidades: aNum(p['unidades']),
            usd: aNum(p['usd']),
            alTocar: _facturasDe(vendedor: id, producto: aInt(p['product_id'])),
          ),
    ];
  }
}

/// Un sliver con el margen de los lados de estas pantallas.
Widget _lados(Widget sliver, {double arriba = 0, double abajo = 0}) => SliverPadding(padding: EdgeInsets.fromLTRB(14, arriba, 14, abajo), sliver: sliver);

/// Una caja con su título (si lo lleva) y sus filas. La tarjeta se pinta DEBAJO de la lista (`DecoratedSliver`): las
/// filas siguen siendo de la lista y solo se construyen las que se ven (desde el 28 oct 2026 llegan TODOS los filtros).
Widget _tarjeta({String? titulo, String? derecha, required List<Widget> filas}) {
  return _lados(
    DecoratedSliver(
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
      sliver: SliverPadding(
        padding: const EdgeInsets.all(14),
        sliver: SliverList.list(
          children: [
            if (titulo != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(child: Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta))),
                    if (derecha != null) Text(derecha, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris)),
                  ],
                ),
              ),
            ...filas,
          ],
        ),
      ),
    ),
    abajo: 14,
  );
}

/// La tarjeta de arriba de «Venta de filtros»: cuántos filtros, cuánto en dólares, en cuántas facturas y a cuántos
/// clientes, y cuántos de los vendedores vendieron alguno.
class _HeroFiltros extends StatelessWidget {
  const _HeroFiltros({required this.t, required this.deTodos});

  final Map<String, dynamic> t;
  final bool deTodos;

  @override
  Widget build(BuildContext context) {
    final unidades = aNum(t['unidades']);
    final facturas = aInt(t['facturas']);
    final clientes = aInt(t['clientes']);
    final vendieron = aInt(t['vendieron']);
    final vendedores = aInt(t['vendedores']);
    Widget dato(String valor, String etiqueta) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(color: const Color(0x24FFFFFF), borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(valor, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
                ),
                Text(etiqueta, style: const TextStyle(fontSize: 11.5, color: Color(0xD9FFFFFF))),
              ],
            ),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(colors: [Color(0xFF0F766E), Color(0xFF0E7490), _indigo], stops: [0, 0.55, 1], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: const [BoxShadow(color: Color(0x470E7490), blurRadius: 24, offset: Offset(0, 10))],
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Un solo texto: con un número largo, la etiqueta baja de línea en vez de salirse.
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: _num(unidades), style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w900, height: 1.1, fontFeatures: [FontFeature.tabularFigures()])),
                  TextSpan(text: unidades == 1 ? '  filtro vendido' : '  filtros vendidos', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xE6FFFFFF))),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                dato(_usd(t['usd']), 'en filtros'),
                const SizedBox(width: 8),
                dato(_num(facturas), facturas == 1 ? 'factura' : 'facturas'),
                const SizedBox(width: 8),
                dato(_num(clientes), clientes == 1 ? 'cliente' : 'clientes'),
              ],
            ),
            const SizedBox(height: 12),
            Text('$vendieron de $vendedores vendedores ${deTodos ? '' : 'de tu equipo '}vendieron filtros', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(value: vendedores > 0 ? vendieron / vendedores : 0.0, minHeight: 8, color: Colors.white, backgroundColor: const Color(0x38FFFFFF)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un filtro vendido: su nombre, las unidades y los dólares; en el detalle de un vendedor ([detalle]), con sangría y
/// una raya a la izquierda, como la web. [alTocar] abre sus facturas (Marcos, 28 oct 2026); sin él la fila no se toca
/// ni lleva flecha.
class _FilaFiltro extends StatelessWidget {
  const _FilaFiltro({required this.nombre, required this.unidades, required this.usd, this.sub = '', this.posicion, this.detalle = false, this.alTocar});

  final String nombre;
  final String sub;
  final double unidades;
  final double usd;
  final int? posicion;
  final bool detalle;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final p = posicion;
    final tocar = alTocar;
    Widget fila = Container(
      // La que se toca, de 44 px como mínimo: se toca con el pulgar.
      constraints: BoxConstraints(minHeight: tocar == null ? 0 : 44),
      padding: EdgeInsets.symmetric(vertical: detalle ? 5 : 7),
      child: Row(
        children: [
          if (p != null) SizedBox(width: 26, child: Text('$p', style: TextStyle(fontWeight: FontWeight.w800, color: pal.gris))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nombre,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: detalle ? 12.5 : 14, fontWeight: detalle ? FontWeight.w600 : FontWeight.w700, color: pal.tinta),
                ),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${_num(unidades)} u', style: TextStyle(fontSize: detalle ? 12.5 : 14, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(_usd(usd), style: TextStyle(fontSize: 11.5, color: pal.gris)),
            ],
          ),
          if (tocar != null) Padding(padding: const EdgeInsets.only(left: 2), child: Icon(Icons.chevron_right, size: 18, color: pal.gris2)),
        ],
      ),
    );
    if (detalle) {
      fila = Container(
        margin: const EdgeInsets.only(left: 40),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: pal.borde, width: 2))),
        child: fila,
      );
    }
    if (tocar == null) return fila;
    return Material(type: MaterialType.transparency, child: InkWell(onTap: tocar, borderRadius: BorderRadius.circular(10), child: fila));
  }
}

/// El botón «Filtros» de la tarjeta morada, arriba a la derecha (Marcos, 28 oct 2026: en la barra partía el título):
/// abre «Venta de filtros». Solo sale si el servidor lo da (`filtros` de `metas/inicio`).
class _BotonFiltros extends StatelessWidget {
  const _BotonFiltros({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: Material(
        color: const Color(0x2EFFFFFF),
        shape: const StadiumBorder(side: BorderSide(color: Color(0x47FFFFFF))),
        child: InkWell(
          onTap: alTocar,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(9, 0, 12, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(size: Size.square(18), painter: _IconoFiltro(Colors.white)),
                  SizedBox(width: 6),
                  Text('Filtros', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un filtro de aceite (el bote con su tapa y sus estrías), el mismo dibujo del botón de la web: un embudo diría
/// «filtrar la lista», que no es lo que abre.
class _IconoFiltro extends CustomPainter {
  const _IconoFiltro(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * k
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(10 * k, 2.5 * k), Offset(14 * k, 2.5 * k), p);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(6 * k, 4.5 * k, 12 * k, 16 * k), Radius.circular(2.6 * k)), p);
    for (final x in const [9.5, 12.0, 14.5]) {
      canvas.drawLine(Offset(x * k, 4.5 * k), Offset(x * k, 20.5 * k), p);
    }
  }

  @override
  bool shouldRepaint(covariant _IconoFiltro old) => old.color != color;
}

// ── Las facturas de un filtro y la factura entera (28 oct 2026) ──────────────────────────────────────────────────

/// La barra de estas pantallas: el título y, debajo, de qué es (el período, de quién, la fecha de la factura).
AppBar _barra(String titulo, String subtitulo, {bool cargando = false}) => AppBar(
      backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
          if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.gris)),
        ],
      ),
      bottom: cargando ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
    );

/// «$1.234,56», con dos decimales siempre y «−$» si es negativo (el `usd2` de la web: montos de facturas y pagos).
String _usd2(dynamic n) {
  final v = aNum(n);
  return v < 0 ? '−\$${formatoMonto(-v)}' : '\$${formatoMonto(v)}';
}

/// «2031-03-04» → «04/03/2031» (lo que no sea una fecha, tal cual).
String _fecha(String iso) {
  final d = _leerDia(iso);
  return d == null ? iso : _diaLargo(d);
}

/// «2031-03-04 10:00» → «04/03/2031 · 10:00».
String _fechaHora(String s) {
  final p = s.trim().split(' ');
  final dia = _fecha(p.first);
  return p.length > 1 && p[1].length >= 5 ? '$dia · ${p[1].substring(0, 5)}' : dia;
}

/// El descuento de una línea: «−10 %», o «−$1,50 c/u» (el de dólares es por unidad).
String _textoDescuento(Map<String, dynamic> d) => txt(d, 'tipo') == 'pct' ? '−${_pct(d['valor'])}' : '−${_usd2(d['valor'])} c/u';

/// «30 días», «2 meses», o «—» si la factura no trae plazo.
String _textoPlazo(Map<String, dynamic> p) {
  if (p['numero'] == null) return '—';
  final n = aInt(p['numero']);
  if (txt(p, 'tipo') == 'meses') return '$n ${n == 1 ? 'mes' : 'meses'}';
  return '$n ${n == 1 ? 'día' : 'días'}';
}

/// «3 u × $9,00  $10,00 −10 %»: lo cobrado por unidad y, si hubo descuento, el precio de lista tachado y el descuento.
InlineSpan _cuenta(dynamic cantidad, Map<String, dynamic> x, TextStyle base) {
  final desc = x['descuento'] is Map<String, dynamic> ? x['descuento'] as Map<String, dynamic> : null;
  return TextSpan(
    style: base,
    children: [
      TextSpan(text: '${_num(cantidad)} u × ${_usd2(x['precio'])}'),
      if (desc != null) ...[
        const TextSpan(text: '  '),
        TextSpan(text: _usd2(x['precio_lista']), style: TextStyle(decoration: TextDecoration.lineThrough, color: pal.gris2)),
        TextSpan(text: ' ${_textoDescuento(desc)}'),
      ],
    ],
  );
}

const _grisChip = (Color(0xFFF1F5F9), Color(0xFF475569));

/// La negociación en una pastilla: «Contado · Divisa · desc. 40 %» (verde azulado) o «Crédito · BCV» (ámbar), como
/// `chipNegociacion` de la web.
Widget _chipNegociacion(Map<String, dynamic> n) {
  final cond = txt(n, 'condicion');
  if (cond.isEmpty) return Pastilla('Sin negociación', fondo: _grisChip.$1, letra: _grisChip.$2, grande: true);
  final moneda = switch (txt(n, 'moneda')) {
    'bcv' => 'BCV',
    'divisa' => 'Divisa',
    _ => '—',
  };
  final desc = aNum(n['pct']) > 0 ? ' · desc. ${_pct(n['pct'])}' : '';
  final contado = cond == 'contado';
  return Pastilla(
    '${contado ? 'Contado' : 'Crédito'} · $moneda$desc',
    fondo: contado ? const Color(0xFFCCFBF1) : const Color(0xFFFEF3C7),
    letra: contado ? const Color(0xFF115E59) : const Color(0xFF92400E),
    grande: true,
  );
}

/// Si la factura está pagada, vencida (con sus días) o por cobrar (con cuándo vence), como `chipEstado` de la web. Los
/// días y el estado son de la factura entera y los cuenta el servidor.
Widget _chipEstado(Map<String, dynamic> f) {
  final estado = txt(f, 'estado');
  if (estado == 'pagada') return const Pastilla('Pagada', fondo: Color(0xFFDCFCE7), letra: Color(0xFF166534), grande: true);
  final dias = aInt(f['dias']);
  if (estado == 'vencida') {
    return Pastilla('Vencida · $dias ${dias == 1 ? 'día' : 'días'}', fondo: const Color(0xFFFEE2E2), letra: const Color(0xFF991B1B), grande: true);
  }
  final vence = txt(aMapa(f['plazo']), 'vence');
  final texto = vence.isEmpty ? 'Por cobrar' : (f['dias'] != null && dias == 0 ? 'Por cobrar · vence hoy' : 'Por cobrar · vence ${_fecha(vence)}');
  return Pastilla(texto, fondo: _grisChip.$1, letra: _grisChip.$2, grande: true);
}

/// Lo que comparten las facturas de un filtro y la factura entera: una petición a la vez (la respuesta vieja de un
/// «actualizar» no pisa la nueva), y el error en su sitio si no hay nada que enseñar o abajo si ya lo había.
mixin _UnaPeticion<T extends StatefulWidget> on State<T> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _cargando = false;
  int _peticion = 0;

  Future<Map<String, dynamic>> _pedir();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final mia = ++_peticion;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await _pedir());
      if (!mounted) return;
      if (mia != _peticion) return;
      setState(() => _d = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (mia != _peticion) return;
      final msg = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      if (_d == null) {
        setState(() => _error = msg);
      } else {
        avisoCorto(context, msg, mal: true);
      }
    }
    if (mounted && mia == _peticion) setState(() => _cargando = false);
  }
}

/// Las facturas de UN filtro en el período (28 oct 2026, Marcos: «darle a uno me lleve a las facturas»), como la capa
/// `#mfx` de `chat/metas.blade.php`: arriba el resumen y debajo una tarjeta por factura, de la más nueva a la más vieja,
/// con lo de ese filtro (unidades, precio, descuento) y lo de la factura entera (negociación y si está pagada). De un
/// vendedor, o de todos los que se miran si [vendedor] es null (entonces cada tarjeta dice de quién es). Tocar una
/// abre la factura entera; el «atrás» vuelve aquí.
class FacturasDeFiltroPantalla extends StatefulWidget {
  const FacturasDeFiltroPantalla({super.key, required this.api, required this.producto, this.vendedor, required this.desde, required this.hasta, this.subtitulo = ''});

  final Api api;
  final int producto;
  final int? vendedor;
  final String desde;
  final String hasta;

  /// «Ana Pérez · Octubre 2026»: de quién y de cuándo.
  final String subtitulo;

  @override
  State<FacturasDeFiltroPantalla> createState() => _FacturasDeFiltroPantallaState();
}

class _FacturasDeFiltroPantallaState extends State<FacturasDeFiltroPantalla> with _UnaPeticion<FacturasDeFiltroPantalla> {
  @override
  Future<Map<String, dynamic>> _pedir() => widget.api.get('/mi-panel/metas/filtros/facturas', query: {
        'producto': '${widget.producto}',
        if (widget.vendedor case final v?) 'vendedor': '$v',
        'desde': widget.desde,
        'hasta': widget.hasta,
      });

  void _abrir(Map<String, dynamic> f) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FacturaDeFiltroPantalla(api: widget.api, id: aInt(f['id']), numero: txt(f, 'numero'), fecha: txt(f, 'fecha'), tienda: txt(f, 'tienda')),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final facturas = aListaDeMapas(d?['facturas']);
    // De todos los que se miran: cada tarjeta lleva de quién es.
    final deVarios = d != null && d['vendedor'] == null;
    return Scaffold(
      backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
      appBar: _barra('Facturas', widget.subtitulo, cargando: _cargando && d != null),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (d == null)
              SliverToBoxAdapter(child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar))
            else ...[
              _lados(SliverToBoxAdapter(child: _ResumenFiltro(d: d)), arriba: 4),
              if (facturas.isEmpty)
                _lados(
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('No hay facturas de este filtro en el período.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
                    ),
                  ),
                )
              else
                _lados(
                  SliverList.builder(
                    itemCount: facturas.length,
                    itemBuilder: (context, i) => _TarjetaFactura(f: facturas[i], conVendedor: deVarios, alTocar: () => _abrir(facturas[i])),
                  ),
                  abajo: 30,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Arriba de las facturas: el filtro, su código y lo que suman (unidades, dólares, facturas y clientes).
class _ResumenFiltro extends StatelessWidget {
  const _ResumenFiltro({required this.d});

  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final p = aMapa(d['producto']);
    final t = aMapa(d['totales']);
    final unidades = aNum(t['unidades']);
    final facturas = aInt(t['facturas']);
    final clientes = aInt(t['clientes']);
    final cifra = TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]);
    Widget dato(String valor, String etiqueta) => Text.rich(
          TextSpan(children: [TextSpan(text: valor, style: cifra), if (etiqueta.isNotEmpty) TextSpan(text: ' $etiqueta')]),
          style: TextStyle(fontSize: 13, color: pal.gris),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(txt(p, 'nombre'), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
          if (txt(p, 'sku').isNotEmpty) Text('Cód. ${txt(p, 'sku')}', style: TextStyle(fontSize: 12, color: pal.gris)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              dato(_num(unidades), unidades == 1 ? 'unidad' : 'unidades'),
              dato(_usd2(t['usd']), ''),
              dato(_num(facturas), facturas == 1 ? 'factura' : 'facturas'),
              dato(_num(clientes), clientes == 1 ? 'cliente' : 'clientes'),
            ],
          ),
        ],
      ),
    );
  }
}

/// Una factura del filtro: N° y fecha, el cliente, «u × precio» (con el de lista tachado si hubo descuento), el total de
/// ese filtro y las pastillas de la negociación, el estado y, si son de todos, el vendedor.
class _TarjetaFactura extends StatelessWidget {
  const _TarjetaFactura({required this.f, required this.conVendedor, required this.alTocar});

  final Map<String, dynamic> f;
  final bool conVendedor;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontSize: 13, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1))]),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('N° ${txt(f, 'numero')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris))),
                    const SizedBox(width: 8),
                    Text(_fechaHora(txt(f, 'fecha')), style: TextStyle(fontSize: 12, color: pal.gris2)),
                    Icon(Icons.chevron_right, size: 18, color: pal.gris2),
                  ],
                ),
                const SizedBox(height: 2),
                Text(txt(f, 'cliente'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: Text.rich(_cuenta(f['unidades'], f, base))),
                    const SizedBox(width: 8),
                    Text(_usd2(f['total']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _chipNegociacion(aMapa(f['negociacion'])),
                    _chipEstado(f),
                    if (conVendedor) Pastilla(txt(aMapa(f['vendedor']), 'nombre'), fondo: _grisChip.$1, letra: _grisChip.$2, grande: true),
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

/// La factura entera (28 oct 2026, Marcos: «me muestre los detalles, la negociación»), como la capa `#mfd` de
/// `chat/metas.blade.php`: el cliente y su RIF; vendedor, quién facturó, el pedido y la tienda; la negociación y el pago
/// (plazo, vence, estado, Desc. 2); los productos con los filtros resaltados; los totales, los pagos y la nota. Solo se
/// abre una factura con filtros de un vendedor que se puede mirar (el servidor lo vuelve a mirar: 403/404 si no).
class FacturaDeFiltroPantalla extends StatefulWidget {
  const FacturaDeFiltroPantalla({super.key, required this.api, required this.id, this.numero = '', this.fecha = '', this.tienda = ''});

  final Api api;
  final int id;

  /// Lo que ya se sabe de la lista, para el título mientras llega la factura.
  final String numero;
  final String fecha;
  final String tienda;

  @override
  State<FacturaDeFiltroPantalla> createState() => _FacturaDeFiltroPantallaState();
}

class _FacturaDeFiltroPantallaState extends State<FacturaDeFiltroPantalla> with _UnaPeticion<FacturaDeFiltroPantalla> {
  @override
  Future<Map<String, dynamic>> _pedir() => widget.api.get('/mi-panel/metas/filtros/factura/${widget.id}');

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final numero = d == null ? widget.numero : txt(d, 'numero');
    final fecha = d == null ? widget.fecha : txt(d, 'fecha');
    final tienda = d == null ? widget.tienda : txt(d, 'tienda');
    final sub = fecha.isEmpty ? '' : '${_fechaHora(fecha)}${tienda.isEmpty ? '' : ' · $tienda'}';
    return Scaffold(
      backgroundColor: pal.pantalla(Color(0xFFF4F5FB)),
      appBar: _barra(numero.isEmpty ? 'Factura' : 'Factura $numero', sub, cargando: _cargando && d != null),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (d == null) SliverToBoxAdapter(child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)) else ..._partes(d),
          ],
        ),
      ),
    );
  }

  List<Widget> _partes(Map<String, dynamic> d) {
    final cliente = aMapa(d['cliente']);
    final plazo = aMapa(d['plazo']);
    final desc2 = d['desc2'] is Map<String, dynamic> ? d['desc2'] as Map<String, dynamic> : null;
    final descFactura = d['descuento_factura'] is Map<String, dynamic> ? d['descuento_factura'] as Map<String, dynamic> : null;
    final lineas = aListaDeMapas(d['lineas']);
    final pagos = aListaDeMapas(d['pagos']);
    final nota = txt(d, 'nota');
    return [
      const SliverToBoxAdapter(child: SizedBox(height: 4)),
      _tarjeta(filas: [
        Text(txt(cliente, 'nombre'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pal.tinta, height: 1.25)),
        if (txt(cliente, 'rif').isNotEmpty) Text('RIF ${txt(cliente, 'rif')}', style: TextStyle(fontSize: 12, color: pal.gris)),
        const SizedBox(height: 8),
        _Dato('Vendedor', texto: txt(aMapa(d['vendedor']), 'nombre')),
        if (txt(d, 'facturo').isNotEmpty) _Dato('Facturó', texto: txt(d, 'facturo')),
        if (txt(d, 'pedido').isNotEmpty) _Dato('Pedido', texto: txt(d, 'pedido')),
        _Dato('Tienda', texto: txt(d, 'tienda').isEmpty ? '—' : txt(d, 'tienda')),
      ]),
      _tarjeta(titulo: 'Negociación y pago', filas: [
        _Dato('Negociación', child: _chipNegociacion(aMapa(d['negociacion']))),
        _Dato('Plazo', texto: _textoPlazo(plazo)),
        if (txt(plazo, 'vence').isNotEmpty) _Dato('Vence', texto: _fecha(txt(plazo, 'vence'))),
        _Dato('Estado', child: _chipEstado(d)),
        if (desc2 != null) _Dato('Desc. 2 (pronto pago)', texto: '${_pct(desc2['pct'])} · ${txt(desc2, 'estado')}'),
      ]),
      _tarjeta(titulo: 'Productos', derecha: '${lineas.length}', filas: [
        for (var i = 0; i < lineas.length; i++)
          _LineaFactura(l: lineas[i], raya: i > 0 && !aBool(lineas[i]['es_filtro']) && !aBool(lineas[i - 1]['es_filtro'])),
      ]),
      _tarjeta(titulo: 'Totales', filas: [
        _Total('Subtotal', _usd2(d['subtotal'])),
        if (descFactura != null)
          _Total('Descuento de la factura${txt(descFactura, 'tipo') == 'pct' ? ' (${_pct(descFactura['valor'])})' : ''}', '−${_usd2(descFactura['monto'])}'),
        if (aNum(d['impuesto']) > 0) _Total('Impuesto', _usd2(d['impuesto'])),
        _Total('Total', _usd2(d['total']), fuerte: true),
        _Total('Pagado', _usd2(d['pagado'])),
        if (aNum(d['saldo']) > 0) _Total('Saldo', _usd2(d['saldo']), debe: txt(d, 'estado') == 'vencida'),
      ]),
      _tarjeta(titulo: 'Pagos', derecha: '${pagos.length}', filas: [
        if (pagos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Todavía no tiene pagos.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
          )
        else
          for (var i = 0; i < pagos.length; i++) _Pago(p: pagos[i], raya: i > 0),
      ]),
      if (nota.isNotEmpty) _tarjeta(titulo: 'Nota', filas: [Text(nota, style: TextStyle(fontSize: 13.5, color: pal.tinta, height: 1.45))]),
      const SliverToBoxAdapter(child: SizedBox(height: 16)),
    ];
  }
}

/// Una fila «etiqueta … valor» de la factura (un texto o una pastilla, a la derecha).
class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, {this.texto = '', this.child});

  final String etiqueta;
  final String texto;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Flexible(child: Text(etiqueta, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.gris))),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: child ?? Text(texto, textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una línea de la factura: el producto (los filtros, resaltados y con su etiqueta «Filtro»), su código y su precio
/// (PD/PM), «u × precio», el total y lo devuelto.
class _LineaFactura extends StatelessWidget {
  const _LineaFactura({required this.l, this.raya = false});

  final Map<String, dynamic> l;

  /// La raya de arriba, entre dos líneas que no son filtros (el resaltado ya las separa).
  final bool raya;

  @override
  Widget build(BuildContext context) {
    final filtro = aBool(l['es_filtro']);
    final tipo = txt(l, 'tipo_precio');
    final meta = [
      if (txt(l, 'sku').isNotEmpty) 'Cód. ${txt(l, 'sku')}',
      if (tipo.isNotEmpty) '$tipo${l['uds_pm'] == null ? '' : ' de ${_num(l['uds_pm'])} u'}',
    ].join(' · ');
    final base = TextStyle(fontSize: 13, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (raya) Divider(height: 1, thickness: 1, color: pal.claro(Color(0xFFF1F5F9))),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: filtro ? pal.claro(Color(0xFFF0FDFA)) : null, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: txt(l, 'nombre')),
                  if (filtro)
                    const WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(padding: EdgeInsets.only(left: 6), child: Pastilla('Filtro', fondo: Color(0xFFCCFBF1), letra: Color(0xFF115E59))),
                    ),
                ]),
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.3),
              ),
              if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(meta, style: TextStyle(fontSize: 11.5, color: pal.gris2))),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: Text.rich(_cuenta(l['cantidad'], l, base))),
                  const SizedBox(width: 8),
                  Text(_usd2(l['total']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
              if (aNum(l['devuelto']) > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text('Devolvió ${_num(l['devuelto'])} u', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar))),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Una fila de los totales; [fuerte] es el total, con su raya arriba, y [debe] pinta en rojo el saldo vencido.
class _Total extends StatelessWidget {
  const _Total(this.etiqueta, this.valor, {this.fuerte = false, this.debe = false});

  final String etiqueta;
  final String valor;
  final bool fuerte;
  final bool debe;

  @override
  Widget build(BuildContext context) {
    final tam = fuerte ? 17.0 : 14.0;
    return Container(
      margin: EdgeInsets.only(top: fuerte ? 4 : 0),
      padding: EdgeInsets.only(top: fuerte ? 9 : 5, bottom: 5),
      decoration: fuerte ? BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFF1F5F9))))) : null,
      child: Row(
        children: [
          Expanded(child: Text(etiqueta, style: TextStyle(fontSize: tam, fontWeight: fuerte ? FontWeight.w900 : FontWeight.w400, color: fuerte ? pal.tinta : pal.gris))),
          const SizedBox(width: 12),
          Text(
            valor,
            style: TextStyle(fontSize: tam, fontWeight: fuerte ? FontWeight.w900 : FontWeight.w700, color: debe ? pal.oscuro(_rojo) : pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

/// Un pago de la factura: el método, la fecha y la referencia; el monto (negativo si es una devolución) y, si se pagó
/// en bolívares, lo que fue en Bs y a qué tasa.
class _Pago extends StatelessWidget {
  const _Pago({required this.p, this.raya = false});

  final Map<String, dynamic> p;
  final bool raya;

  @override
  Widget build(BuildContext context) {
    final ref = txt(p, 'referencia');
    final enBs = p['monto_bs'] == null ? '' : '${bolivares(p['monto_bs'])}${p['tasa'] == null ? '' : ' a ${_num(p['tasa'])}'}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: raya ? BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFF1F5F9))))) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(p, 'metodo'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text('${_fechaHora(txt(p, 'fecha'))}${ref.isEmpty ? '' : ' · Ref. $ref'}', style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_usd2(p['monto']), textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                if (enBs.isNotEmpty) Text(enBs, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
