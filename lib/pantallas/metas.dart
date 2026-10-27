import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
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
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/metas/inicio'));
      _periodos = aListaDeMapas(r['periodos']).map((p) => (clave: txt(p, 'clave'), nombre: txt(p, 'nombre'))).toList();
      _opciones = aListaDeMapas(r['opciones']).map((o) => (id: aInt(o['id']), nombre: txt(o, 'nombre'))).toList();
      _yo = aInt(r['yo']);
      _vendedor = aInt(r['inicial']) > 0 ? aInt(r['inicial']) : _yo;
      _periodo = _periodos.isEmpty ? '' : _periodos.first.clave;
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/metas/datos', query: {
        'vendedor': '$_vendedor',
        if (_periodo.isNotEmpty) 'periodo': _periodo,
      }));
      if (!mounted) return;
      setState(() => _d = r);
      if (_vendedor == _yo) _cargarComisiones();
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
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
                  _selectores(),
                  _Hero(d: d, yo: _yo),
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
                      Text(estados[estado] ?? estado, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_teal))),
                    ],
                  ),
                ),
                Text(_usd(c['pagar']), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: pal.oscuro(_verde))),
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
                          Text('−${_usd(x.$1)}', style: const TextStyle(fontSize: 12.5, color: pal.oscuro(_rojo), fontWeight: FontWeight.w700)),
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
                            _Iniciales(nombre: txt(r, 'nombre'), color: _tonos[id.abs() % _tonos.length]),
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
      derecha: Text(_num(k['clientes_nuevos']), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: pal.oscuro(_teal), height: 1)),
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
  const _Hero({required this.d, required this.yo});

  final Map<String, dynamic> d;
  final int yo;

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
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: pal.claro(Color(0x33FFFFFF))),
                  child: Text(inicialesDe(nombre), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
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
  const _Segmentos({required this.opciones, required this.actual, required this.alElegir});

  final List<(String, String)> opciones;
  final String actual;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFEEF2F7)), borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in opciones)
            GestureDetector(
              onTap: () => alElegir(o.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: o.$1 == actual ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                child: Text(o.$2, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: o.$1 == actual ? pal.tinta : pal.gris)),
              ),
            ),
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
              Text(derecha, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: verde ? _verde : pal.tinta)),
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
  const _Iniciales({required this.nombre, required this.color});

  final String nombre;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      child: Text(inicialesDe(nombre), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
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
