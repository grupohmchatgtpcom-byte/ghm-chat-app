import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_cambio_negociacion.dart';
import '../ui/ficha_comun.dart';

// «Cambio de negociación» del ⊞ (app 0.9.17, 4 nov 2026), la herramienta del chat web (`chat/cambio_negociacion`):
//  - Pedir, en 4 pasos: el cliente (sin buscar, los que deben, los que más deben primero), la factura con saldo, la
//    negociación nueva (Contado/Crédito × Divisa/BCV, y con Contado su modalidad) y por qué, con el borrador del motivo.
//  - Mis solicitudes y Responder (con el número de lo que le toca), cada una abre la factura entera, en qué va y, a quien
//    le toca, sus botones.
// Todo lo lee y lo escribe `CambioNegociacionController` con el token (`routes/chat_app.php`); quién puede qué lo decide
// el servidor (`App\Negociacion\Flujo`).

/// Abre la herramienta. Devuelve el aviso para el chat si se envió una solicitud, o null.
Future<String?> abrirCambioNegociacion(BuildContext context, {required Api api, int conv = 0}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => CambioNegociacionPantalla(api: api, conv: conv)));

class CambioNegociacionPantalla extends StatefulWidget {
  const CambioNegociacionPantalla({super.key, required this.api, this.conv = 0});

  final Api api;

  /// El chat desde donde se abre: la ficha queda ahí si tiene la herramienta; si no, en «Tú».
  final int conv;

  @override
  State<CambioNegociacionPantalla> createState() => _CambioNegociacionPantallaState();
}

class _CambioNegociacionPantallaState extends State<CambioNegociacionPantalla> {
  /// El motivo escrito a medias de cada factura, mientras la app siga abierta (el borrador de la web).
  static final _borradores = <int, String>{};

  Map<String, dynamic>? _inicio;
  String? _errorInicio;

  String _vista = 'pedir';
  int _paso = 1; // 1 cliente · 2 factura · 3 negociación · 4 motivo · 5 listo

  final _buscar = TextEditingController();
  final _buscarFac = TextEditingController();
  final _motivo = TextEditingController();
  Timer? _espera;
  int _genBusca = 0;
  List<Map<String, dynamic>>? _clientes;
  String? _errorClientes;
  Map<String, dynamic>? _cliente;
  List<Map<String, dynamic>>? _facturas;
  String? _errorFacturas;
  Map<String, dynamic>? _factura;
  String? _condicion;
  String? _moneda;
  String? _modalidad;
  bool _enviando = false;
  String _error = '';
  Map<String, dynamic>? _hecha;

  List<Map<String, dynamic>>? _mias;
  List<Map<String, dynamic>>? _porHacer;
  String? _errorListas;
  int _cuentaPorHacer = 0;
  bool _puedeResponder = false;

  Map<String, dynamic> get _cfg => _inicio ?? const {};
  bool get _puedeSolicitar => aBool(_cfg['puede_solicitar']);
  int get _motivoMin => aInt(_cfg['motivo_min']) > 0 ? aInt(_cfg['motivo_min']) : 10;
  Map<String, dynamic> get _condiciones => aMapa(_cfg['condiciones']);
  Map<String, dynamic> get _monedas => aMapa(_cfg['monedas']);
  Map<String, dynamic> get _modalidades => aMapa(_cfg['modalidades']);
  bool get _enPasos => _vista == 'pedir' && _paso > 1 && _paso < 5;
  bool get _listo => _vista == 'pedir' && _paso == 5;

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    _buscarFac.dispose();
    _motivo.dispose();
    super.dispose();
  }

  String _sinRed(ApiError e, String texto) => e.sinRed ? texto : e.mensaje;

  // ── Lo que se pide al servidor ──

  Future<void> _cargarInicio() async {
    setState(() => _errorInicio = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-negociacion/inicio', query: {'conv': '${widget.conv}'}));
      if (!mounted) return;
      setState(() {
        _inicio = d;
        _cuentaPorHacer = aInt(d['por_hacer']);
        _puedeResponder = _cuentaPorHacer > 0 || aBool(d['puede_responder']);
        // Con algo por responder, abre ahí, como la web.
        _vista = aBool(d['puede_solicitar']) && _cuentaPorHacer == 0 ? 'pedir' : 'responder';
      });
      if (_vista == 'pedir') {
        unawaited(_cargarClientes());
      } else {
        unawaited(_cargarListas());
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorInicio = _sinRed(e, 'Sin conexión. Revisa la señal e inténtalo otra vez.'));
    }
  }

  Future<void> _cargarClientes() async {
    final gen = ++_genBusca;
    final q = _buscar.text.trim();
    setState(() => _errorClientes = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-negociacion/api/clientes', query: {'q': q, if (q.isEmpty) 'deben': '1'}));
      if (!mounted || gen != _genBusca) return;
      setState(() => _clientes = aListaDeMapas(d['clientes']));
    } on ApiError catch (e) {
      if (!mounted || gen != _genBusca) return;
      setState(() => _errorClientes = _sinRed(e, 'Sin conexión: no se pudieron traer tus clientes.'));
    }
  }

  Future<void> _cargarFacturas() async {
    final cliente = _cliente;
    if (cliente == null) return;
    setState(() => _errorFacturas = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-negociacion/api/clientes/${aInt(cliente['id'])}/facturas'));
      if (!mounted || _cliente != cliente) return;
      setState(() => _facturas = aListaDeMapas(d['facturas']));
    } on ApiError catch (e) {
      if (!mounted || _cliente != cliente) return;
      setState(() => _errorFacturas = _sinRed(e, 'Sin conexión: no se pudieron traer las facturas.'));
    }
  }

  Future<void> _cargarListas() async {
    setState(() => _errorListas = null);
    try {
      final d = exigirExito(await widget.api.get('/cambios-negociacion/api/mias'));
      if (!mounted) return;
      setState(() {
        _mias = aListaDeMapas(d['mias']);
        _porHacer = aListaDeMapas(d['por_hacer']);
        _cuentaPorHacer = _porHacer!.length;
        if (_cuentaPorHacer > 0) _puedeResponder = true;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorListas = _sinRed(e, 'Sin conexión: no se pudo traer la lista.'));
    }
  }

  Future<void> _enviar() async {
    final f = _factura;
    if (_enviando || f == null || _condicion == null || _moneda == null || _motivo.text.trim().length < _motivoMin) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = '';
    });
    try {
      final d = exigirExito(await widget.api.post('/cambios-negociacion', {
        'transaction_id': '${aInt(f['id'])}',
        'condicion': _condicion!,
        'moneda': _moneda!,
        'modalidad': _modalidad ?? '',
        'motivo': _motivo.text.trim(),
        'conv': widget.conv > 0 ? '${widget.conv}' : '',
      }));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      _borradores.remove(aInt(f['id']));
      setState(() {
        _hecha = {'id': aInt(aMapa(d['solicitud'])['id']), 'msg': aTexto(d['msg']), 'factura': aTexto(f['numero']), 'nueva': _nombreNueva()};
        _enviando = false;
        _motivo.clear();
        _facturas = null;
        _mias = null;
        _paso = 5;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _enviando = false;
        _error = _sinRed(e, 'Sin conexión: no salió. Sigue aquí; inténtalo otra vez.');
      });
    }
  }

  // ── Moverse ──

  void _ir(int paso) {
    setState(() {
      _error = '';
      _paso = paso;
      if (paso == 4) {
        final b = _borradores[aInt(_factura?['id'])];
        if (b != null && _motivo.text.trim().isEmpty) _motivo.text = b;
      }
    });
  }

  bool _atras() {
    if (!_enPasos) return false;
    FocusScope.of(context).unfocus();
    _ir(_paso - 1);
    return true;
  }

  String get _avisoHecha => '🔁 Solicitud #${aInt(_hecha?['id'])} de cambio de negociación enviada';

  void _elegirVista(String v) {
    if (v == _vista) return;
    setState(() => _vista = v);
    if (v == 'pedir') {
      if (_paso == 1 && _clientes == null) unawaited(_cargarClientes());
    } else if (_mias == null) {
      unawaited(_cargarListas());
    }
  }

  void _elegirCliente(Map<String, dynamic> c) {
    if (aInt(c['facturas']) <= 0) return;
    HapticFeedback.selectionClick();
    if (aInt(_cliente?['id']) != aInt(c['id'])) {
      _facturas = null;
      _factura = null;
      _buscarFac.clear();
    }
    _cliente = c;
    _ir(2);
    if (_facturas == null) unawaited(_cargarFacturas());
  }

  void _elegirFactura(Map<String, dynamic> f) {
    if (aInt(f['solicitud_abierta']) > 0) return;
    HapticFeedback.selectionClick();
    if (aInt(_factura?['id']) != aInt(f['id'])) {
      _condicion = null;
      _moneda = null;
      _modalidad = null;
    }
    _factura = f;
    _ir(3);
  }

  void _pedirOtra() {
    setState(() {
      _hecha = null;
      _cliente = null;
      _factura = null;
      _condicion = null;
      _moneda = null;
      _modalidad = null;
      _clientes = null;
      _paso = 1;
    });
    _buscarFac.clear();
    unawaited(_cargarClientes());
  }

  String _nombreNueva() {
    final c = _condicion == 'contado'
        ? (_modalidad != null ? aTexto(_modalidades[_modalidad]) : (aTexto(_condiciones['contado']).isEmpty ? 'Contado' : aTexto(_condiciones['contado'])))
        : (aTexto(_condiciones['credito']).isEmpty ? 'Crédito' : aTexto(_condiciones['credito']));
    return '$c · ${aTexto(_monedas[_moneda]).isEmpty ? (_moneda ?? '') : aTexto(_monedas[_moneda])}';
  }

  /// La negociación elegida es la que ya tiene la factura: no hay cambio que pedir.
  bool get _igual {
    final hoy = aMapa(_factura?['negociacion']);
    final modHoy = aTexto(hoy['modalidad']).isEmpty ? null : aTexto(hoy['modalidad']);
    return _condicion != null && aTexto(hoy['condicion']) == _condicion && aTexto(hoy['moneda']) == _moneda && modHoy == _modalidad;
  }

  // ── Pantalla ──

  List<(String, String)> get _opciones => [
        if (_puedeSolicitar) ('pedir', 'Pedir'),
        if (_puedeSolicitar) ('mias', 'Mis solicitudes'),
        if (_puedeResponder || !_puedeSolicitar) ('responder', 'Responder'),
      ];

  String get _titulo {
    if (_vista != 'pedir' || _paso == 1) return 'Cambio de negociación';
    return const {2: '¿Qué factura?', 3: '¿A qué negociación?', 4: '¿Por qué el cambio?', 5: 'Solicitud enviada'}[_paso] ?? 'Cambio de negociación';
  }

  String get _subtitulo {
    if (_vista != 'pedir' || _paso < 2 || _paso > 4 || _cliente == null) return '';
    return '${aTexto(_cliente!['nombre'])}${_paso >= 3 && _factura != null ? ' · Factura ${aTexto(_factura!['numero'])}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final cargado = _inicio != null;
    final seg = cargado && !_enPasos && !_listo && _opciones.length >= 2;
    return PopScope(
      canPop: !_enPasos && !_listo,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_listo) {
          Navigator.of(context).pop(_avisoHecha);
          return;
        }
        _atras();
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(negFondo),
        appBar: AppBar(
          backgroundColor: pal.tarjeta,
          surfaceTintColor: Colors.transparent,
          foregroundColor: negTinta,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: _enPasos ? 'Atrás' : 'Cerrar',
            icon: Icon(_enPasos ? Icons.arrow_back_rounded : Icons.close_rounded),
            onPressed: () {
              if (!_atras()) Navigator.of(context).maybePop();
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_titulo, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (_subtitulo.isNotEmpty)
                Text(_subtitulo, key: const ValueKey('neg_subtitulo'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: negSuave)),
            ],
          ),
          bottom: _enPasos
              ? PreferredSize(preferredSize: const Size.fromHeight(10), child: _progreso())
              : (seg ? PreferredSize(preferredSize: const Size.fromHeight(60), child: _segmentos()) : null),
        ),
        body: !cargado
            ? CargandoFicha(error: _errorInicio, alReintentar: _errorInicio == null ? null : _cargarInicio)
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (hijo, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: hijo),
                ),
                child: KeyedSubtree(key: ValueKey('$_vista$_paso'), child: _cuerpo()),
              ),
        bottomNavigationBar: cargado ? _pie() : null,
      ),
    );
  }

  Widget _progreso() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 4,
                decoration: BoxDecoration(color: i < _paso ? negAzul : negLinea, borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _segmentos() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          key: const ValueKey('neg_seg'),
          showSelectedIcon: false,
          segments: [
            for (final o in _opciones)
              ButtonSegment(
                value: o.$1,
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (o.$1 == 'responder' && _cuentaPorHacer > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        key: const ValueKey('neg_cuenta'),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: negRojo, borderRadius: BorderRadius.circular(999)),
                        child: Text('$_cuentaPorHacer', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.tarjeta)),
                      ),
                    ],
                  ],
                ),
              ),
          ],
          selected: {_vista},
          onSelectionChanged: (s) => _elegirVista(s.first),
          style: ButtonStyle(visualDensity: VisualDensity.compact, textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700))),
        ),
      ),
    );
  }

  Widget _cuerpo() {
    if (_vista == 'pedir') {
      return switch (_paso) {
        1 => _pasoCliente(),
        2 => _pasoFactura(),
        3 => _pasoNegociacion(),
        4 => _pasoMotivo(),
        _ => _pasoListo(),
      };
    }
    return _lista(_vista);
  }

  Widget? _pie() {
    Widget boton(String texto, VoidCallback? alTocar, {Key? key, bool cargando = false}) => FilledButton(
          key: key,
          onPressed: alTocar,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52), backgroundColor: negAzul, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cargando) ...[
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: pal.tarjeta)),
                const SizedBox(width: 10),
              ],
              Text(texto, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    Widget? dentro;
    if (_vista == 'pedir' && _paso == 3) {
      dentro = boton('Seguir', _condicion != null && !_igual ? () => _ir(4) : null, key: const ValueKey('neg_seguir'));
    } else if (_vista == 'pedir' && _paso == 4) {
      final falta = _motivo.text.trim().length < _motivoMin;
      dentro = boton(_enviando ? 'Enviando…' : 'Enviar solicitud', falta || _enviando ? null : _enviar, key: const ValueKey('neg_enviar'), cargando: _enviando);
    } else if (_listo) {
      dentro = Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('neg_otra'),
              onPressed: _pedirOtra,
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52), foregroundColor: negAzul, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: const Text('Pedir otra', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: boton('Listo', () => Navigator.of(context).pop(_avisoHecha), key: const ValueKey('neg_listo'))),
        ],
      );
    }
    if (dentro == null) return null;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: negLinea))),
        child: dentro,
      ),
    );
  }

  // ── Paso 1: el cliente ──

  Widget _pasoCliente() {
    final q = _buscar.text.trim();
    final lista = _clientes;
    final ayuda = q.isEmpty
        ? 'Tus clientes que deben, los que más deben primero. Solo se cambia la negociación de una factura con saldo.'
        : (lista == null || lista.isEmpty ? '' : '${lista.length} ${lista.length == 1 ? 'cliente' : 'clientes'}');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        _campoBuscar(
          key: const ValueKey('neg_buscar'),
          controlador: _buscar,
          pista: 'Busca por nombre, código o RIF',
          alCambiar: () {
            setState(() {});
            _espera?.cancel();
            _espera = Timer(const Duration(milliseconds: 260), _cargarClientes);
          },
          alBorrar: () => unawaited(_cargarClientes()),
        ),
        if (ayuda.isNotEmpty) _ayuda(ayuda),
        const SizedBox(height: 4),
        if (_errorClientes != null && lista == null)
          _vacio(Icons.cloud_off_rounded, _errorClientes!, '', reintentar: _cargarClientes)
        else if (lista == null)
          ..._esqueletos(4, 66)
        else if (lista.isEmpty)
          _vacio(
            Icons.person_search_rounded,
            q.isEmpty ? 'No tienes clientes con facturas por cobrar' : 'Ningún cliente con «$q»',
            q.isEmpty ? 'Cuando un cliente tuyo deba una factura, aparece aquí.' : 'Busca por otra parte del nombre, el código (GHM-…) o el RIF.',
          )
        else
          for (final c in lista) Padding(padding: const EdgeInsets.only(bottom: 8), child: _filaCliente(c)),
      ],
    );
  }

  Widget _filaCliente(Map<String, dynamic> c) {
    final debe = aInt(c['facturas']) > 0;
    final sub = [aTexto(c['codigo']), if (aBool(_cfg['ve_vendedor'])) aTexto(c['vendedor'])].where((x) => x.trim().isNotEmpty).join(' · ');
    final n = aInt(c['facturas']);
    return Opacity(
      opacity: debe ? 1 : 0.55,
      child: _Tarjeta(
        key: ValueKey('neg_cliente_${aInt(c['id'])}'),
        alTocar: debe ? () => _elegirCliente(c) : null,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: negAzulT, shape: BoxShape.circle),
              child: Text(_iniciales(aTexto(c['nombre'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: negAzul)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(c['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: negTinta)),
                  if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: negSuave)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: debe
                  ? [
                      Text(usd(c['saldo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: negTinta, fontFeatures: const [FontFeature.tabularFigures()])),
                      Text('$n ${n == 1 ? 'factura' : 'facturas'}', style: TextStyle(fontSize: 12, color: negSuave)),
                    ]
                  : [Text('Al día', style: TextStyle(fontSize: 12.5, color: negSuave))],
            ),
            if (debe) Icon(Icons.chevron_right_rounded, color: negSuave),
          ],
        ),
      ),
    );
  }

  // ── Paso 2: la factura ──

  /// Lo que se busca de una factura (4 nov 2026, Marcos: «un buscador en las facturas… para agilizar si hay muchas»),
  /// como la web (`textoFactura`): el número (y solo sus dígitos), la fecha («5 feb» y «05/02/2026»), la tienda, la
  /// negociación, «vencida»/«vigente», «valery» y el saldo y el total («1150», «1150,00», «1150.00»), sin acentos.
  static String textoDeFactura(Map<String, dynamic> f) {
    final d = DateTime.tryParse(aTexto(f['fecha']).replaceFirst(' ', 'T'));
    final dmy = d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    final montos = [f['saldo'], f['total']].map((n) {
      final v = aNum(n).toStringAsFixed(2);
      return '$v ${v.replaceFirst('.', ',')} ${aNum(n).round()}';
    }).join(' ');
    return sinAcentosNeg([
      aTexto(f['numero']),
      aTexto(f['numero']).replaceAll(RegExp(r'\D'), ''),
      fechaNeg(aTexto(f['fecha'])),
      dmy,
      aTexto(f['ubicacion']),
      aTexto(aMapa(f['negociacion'])['nombre']),
      aInt(f['dias_vencida']) > 0 ? 'vencida' : 'vigente',
      if (aBool(f['valery'])) 'valery',
      montos,
    ].join(' '));
  }

  /// Las facturas que tienen TODAS las palabras buscadas.
  static List<Map<String, dynamic>> filtrarFacturas(List<Map<String, dynamic>> lista, String q) {
    final palabras = sinAcentosNeg(q).split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (palabras.isEmpty) return lista;
    return [
      for (final f in lista)
        if (palabras.every(textoDeFactura(f).contains)) f,
    ];
  }

  Widget _pasoFactura() {
    final lista = _facturas;
    final q = _buscarFac.text.trim();
    final vistas = lista == null ? null : filtrarFacturas(lista, q);
    final nombre = aTexto(_cliente?['nombre']);
    final String ayuda;
    if (lista == null || lista.isEmpty) {
      ayuda = 'Las facturas de $nombre que todavía deben, de la más vieja a la más nueva.';
    } else if (q.isEmpty) {
      ayuda = '${lista.length} ${lista.length == 1 ? 'factura' : 'facturas'} de $nombre que todavía deben, de la más vieja a la más nueva.';
    } else {
      ayuda = vistas!.isEmpty ? '' : '${vistas.length} de ${lista.length} ${lista.length == 1 ? 'factura' : 'facturas'}';
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        // Con una sola factura no hace falta buscar.
        if (lista != null && lista.length >= 2)
          _campoBuscar(
            key: const ValueKey('neg_buscar_factura'),
            controlador: _buscarFac,
            pista: 'Busca por número, fecha, tienda o monto',
            alCambiar: () => setState(() {}),
          ),
        if (ayuda.isNotEmpty) _ayuda(ayuda),
        if (_errorFacturas != null && lista == null)
          _vacio(Icons.cloud_off_rounded, _errorFacturas!, '', reintentar: _cargarFacturas)
        else if (lista == null)
          ..._esqueletos(2, 112)
        else if (lista.isEmpty)
          _vacio(Icons.task_alt_rounded, 'No tiene facturas con saldo', 'Este cliente ya pagó todo.')
        else if (vistas!.isEmpty)
          _vacio(Icons.search_off_rounded, 'Ninguna factura con «$q»', 'Busca por el número, la fecha (5 feb o 05/02/2026), la tienda o el monto.')
        else
          for (final f in vistas) Padding(padding: const EdgeInsets.only(bottom: 8), child: _filaFactura(f)),
      ],
    );
  }

  Widget _filaFactura(Map<String, dynamic> f) {
    final espera = aInt(f['solicitud_abierta']);
    final detalle = [
      fechaNeg(aTexto(f['fecha'])),
      if (aTexto(f['ubicacion']).isNotEmpty) aTexto(f['ubicacion']),
      'total ${usd(f['total'])}',
      if (aNum(f['pagado']) > 0) 'abonado ${usd(f['pagado'])}',
    ].join(' · ');
    return Opacity(
      opacity: espera > 0 ? 0.6 : 1,
      child: _Tarjeta(
        key: ValueKey('neg_factura_${aInt(f['id'])}'),
        alTocar: espera > 0 ? null : () => _elegirFactura(f),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Factura ${aTexto(f['numero'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: negTinta))),
                Text(usd(f['saldo']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: negTinta, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                PastillaNegociacion(aMapa(f['negociacion'])),
                if (aInt(f['dias_vencida']) > 0) _sello('Vencida ${aInt(f['dias_vencida'])} d', negAmbar, negAmbarT),
                if (aBool(f['valery'])) _sello('Valery', negSuave, negFondo),
              ],
            ),
            const SizedBox(height: 6),
            Text(detalle, style: TextStyle(fontSize: 12.5, color: negSuave, fontFeatures: const [FontFeature.tabularFigures()])),
            if (espera > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Ya tiene un cambio esperando respuesta (#$espera)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: negAmbar)),
              ),
          ],
        ),
      ),
    );
  }

  // ── Paso 3: la negociación nueva ──

  Widget _pasoNegociacion() {
    final hoy = aMapa(_factura?['negociacion']);
    const combos = [('contado', 'divisa'), ('contado', 'bcv'), ('credito', 'divisa'), ('credito', 'bcv')];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: negLinea)),
          child: Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [Text('Hoy está en', style: TextStyle(fontSize: 13.5, color: negSuave)), PastillaNegociacion(hoy, grande: true)],
          ),
        ),
        _titulo2('Elige la negociación nueva'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.45,
          children: [for (final c in combos) _opcion(c.$1, c.$2, hoy)],
        ),
        if (_condicion == 'contado') ...[
          _titulo2('¿Qué contado?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const ValueKey('neg_mod_ninguna'),
                label: const Text('Sin especificar'),
                selected: _modalidad == null,
                onSelected: (_) => setState(() => _modalidad = null),
              ),
              for (final k in _modalidades.keys)
                ChoiceChip(
                  key: ValueKey('neg_mod_$k'),
                  label: Text(aTexto(_modalidades[k])),
                  selected: _modalidad == k,
                  onSelected: (_) => setState(() => _modalidad = k),
                ),
            ],
          ),
        ],
        if (_igual) _cajaError('La factura ya está en ${aTexto(hoy['nombre'])}: elige otra.'),
      ],
    );
  }

  Widget _opcion(String c, String m, Map<String, dynamic> hoy) {
    final on = _condicion == c && _moneda == m;
    final esHoy = aTexto(hoy['condicion']) == c && aTexto(hoy['moneda']) == m;
    final (letra, fondo) = tonoDeMoneda(m);
    final cond = aTexto(_condiciones[c]).isEmpty ? (c == 'contado' ? 'Contado' : 'Crédito') : aTexto(_condiciones[c]);
    final mon = aTexto(_monedas[m]).isEmpty ? m : aTexto(_monedas[m]);
    return Semantics(
      button: true,
      selected: on,
      label: '$cond $mon${esHoy ? ', la de hoy' : ''}',
      excludeSemantics: true,
      child: AnimatedContainer(
        key: ValueKey('neg_op_${c}_$m'),
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: on ? fondo : pal.tarjeta,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: on ? letra : negLinea, width: on ? 2 : 1.5),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (_condicion != c) _modalidad = null;
                _condicion = c;
                _moneda = m;
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cond, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: negTinta)),
                        Text(mon, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: letra)),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.topRight,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: on ? letra : Colors.transparent,
                        border: on ? null : Border.all(color: negLinea2, width: 2),
                      ),
                      child: on ? Icon(Icons.check_rounded, size: 15, color: pal.tarjeta) : null,
                    ),
                  ),
                  if (esHoy) Align(alignment: Alignment.topLeft, child: _sello('Hoy', negSuave, negFondo)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Paso 4: por qué ──

  Widget _pasoMotivo() {
    final f = _factura ?? const <String, dynamic>{};
    final g = _cfg['gerentes'];
    final gerentes = g is List ? g.map(aTexto).where((x) => x.trim().isNotEmpty).toList() : const <String>[];
    final largo = _motivo.text.trim().length;
    final falta = _motivoMin - largo;
    final cab = [
      'Factura ${aTexto(f['numero'])}',
      fechaNeg(aTexto(f['fecha'])),
      if (aTexto(f['ubicacion']).isNotEmpty) aTexto(f['ubicacion']),
    ].join(' · ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: negLinea)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(aTexto(_cliente?['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.25, color: negTinta)),
              Text(cab, style: TextStyle(fontSize: 13, color: negSuave)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _montoEnLinea('Saldo', usd(f['saldo'])),
                  _montoEnLinea('Total', usd(f['total'])),
                  if (aInt(f['dias_vencida']) > 0) _sello('Vencida ${aInt(f['dias_vencida'])} d', negAmbar, negAmbarT),
                ],
              ),
              const SizedBox(height: 10),
              CambioDeNegociacion(antes: aMapa(f['negociacion']), nueva: {'nombre': _nombreNueva(), 'moneda': _moneda ?? ''}),
              const SizedBox(height: 10),
              BotonNegociacion(
                key: const ValueKey('neg_ver_factura_paso'),
                texto: 'Ver la factura',
                icono: Icons.receipt_long_rounded,
                alTocar: () => verFacturaNegociacion(context, api: widget.api, factura: aInt(f['id'])),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('¿Por qué hay que cambiarla?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: negTinta)),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('neg_motivo'),
          controller: _motivo,
          minLines: 4,
          maxLines: 8,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (t) {
            final id = aInt(_factura?['id']);
            if (t.trim().isEmpty) {
              _borradores.remove(id);
            } else {
              _borradores[id] = t;
            }
            setState(() {});
          },
          decoration: InputDecoration(
            hintText: 'Ej.: el cliente pagará en bolívares a tasa BCV, lo acordamos con él el 3 de noviembre.',
            hintMaxLines: 3,
            counterText: '',
            filled: true,
            fillColor: pal.tarjeta,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea2, width: 1.5)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea2, width: 1.5)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negAzul, width: 2)),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              falta > 0 ? 'Faltan $falta ${falta == 1 ? 'letra' : 'letras'}' : 'Listo',
              key: const ValueKey('neg_contador'),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: falta > 0 ? negSuave : negVerde),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.person_outline_rounded, size: 20, color: negSuave),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                gerentes.isNotEmpty
                    ? 'La recibe ${gerentes.join(' o ')} para aprobarla; después Dirección la procesa.'
                    : 'Como no tienes un gerente que la apruebe, va directo a Dirección.',
                key: const ValueKey('neg_quien'),
                style: TextStyle(fontSize: 13.5, height: 1.35, color: negTexto),
              ),
            ),
          ],
        ),
        if (_error.isNotEmpty) _cajaError(_error),
      ],
    );
  }

  // ── Paso 5: listo ──

  Widget _pasoListo() {
    final h = _hecha ?? const <String, dynamic>{};
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(color: negVerdeT, shape: BoxShape.circle),
            child: Icon(Icons.check_rounded, size: 40, color: negVerde),
          ),
        ),
        const SizedBox(height: 18),
        Text('Solicitud #${aInt(h['id'])} enviada', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: negTinta)),
        const SizedBox(height: 8),
        Text(
          'Factura ${aTexto(h['factura'])} a ${aTexto(h['nueva'])}. ${aTexto(h['msg'])}'.trim(),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5, height: 1.45, color: negTexto),
        ),
      ],
    );
  }

  // ── Mis solicitudes / Responder ──

  Widget _lista(String cual) {
    final datos = cual == 'mias' ? _mias : _porHacer;
    if (datos == null) {
      return _errorListas != null ? CargandoFicha(error: _errorListas, alReintentar: _cargarListas) : const CargandoFicha();
    }
    return RefreshIndicator(
      onRefresh: _cargarListas,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (datos.isEmpty)
            cual == 'mias'
                ? _vacio(Icons.swap_horiz_rounded, 'Todavía no has pedido ningún cambio', 'Desde «Pedir» eliges el cliente, la factura y la negociación nueva.')
                : _vacio(Icons.inbox_rounded, 'Nada por responder', 'Cuando un vendedor de tu equipo pida un cambio, o te toque procesarlo, aparece aquí.')
          else ...[
            _ayuda(cual == 'mias' ? 'Las últimas que pediste. Toca una para ver en qué va.' : 'Toca una para ver la factura y responderla.'),
            for (final s in datos) Padding(padding: const EdgeInsets.only(bottom: 8), child: _filaSolicitud(s, responder: cual == 'responder')),
          ],
        ],
      ),
    );
  }

  Widget _filaSolicitud(Map<String, dynamic> s, {required bool responder}) {
    final id = aInt(s['id']);
    final pie = [
      'Factura ${aTexto(s['factura'])}',
      '#$id',
      if (aTexto(s['fecha']).isNotEmpty) fechaHoraNeg(aTexto(s['fecha'])),
      if (responder && aTexto(s['solicitante']).isNotEmpty) 'pide ${aTexto(s['solicitante'])}',
    ].join(' · ');
    return _Tarjeta(
      key: ValueKey('neg_sol_$id'),
      alTocar: () async {
        final msg = await verFacturaNegociacion(context, api: widget.api, solicitud: id, conAcciones: true);
        if (msg == null || !mounted) return;
        avisoCorto(context, msg);
        unawaited(_cargarListas());
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(aTexto(s['cliente']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: negTinta))),
              const SizedBox(width: 8),
              EstadoNegociacion(s),
            ],
          ),
          const SizedBox(height: 8),
          CambioDeNegociacion(antes: aMapa(s['antes']), nueva: aMapa(s['nueva'])),
          const SizedBox(height: 6),
          Text(pie, style: TextStyle(fontSize: 12.5, color: negSuave)),
        ],
      ),
    );
  }

  // ── Piezas ──

  /// La caja de buscar, con su ✕ para borrar lo escrito.
  Widget _campoBuscar({required Key key, required TextEditingController controlador, required String pista, required VoidCallback alCambiar, VoidCallback? alBorrar}) {
    return TextField(
      key: key,
      controller: controlador,
      textInputAction: TextInputAction.search,
      onChanged: (_) => alCambiar(),
      decoration: InputDecoration(
        hintText: pista,
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: controlador.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar la búsqueda',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  controlador.clear();
                  setState(() {});
                  alBorrar?.call();
                },
              ),
        filled: true,
        fillColor: pal.tarjeta,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: negLinea)),
      ),
    );
  }

  Widget _ayuda(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
        child: Text(t, style: TextStyle(fontSize: 13.5, height: 1.4, color: negSuave)),
      );

  Widget _titulo2(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 10),
        child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: negTinta)),
      );

  Widget _sello(String t, Color letra, Color fondo) => Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: letra)),
      );

  Widget _montoEnLinea(String etiqueta, String valor) => Text.rich(
        TextSpan(children: [
          TextSpan(text: '$etiqueta '),
          TextSpan(text: valor, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: negTinta)),
        ]),
        style: TextStyle(fontSize: 13, color: negSuave, fontFeatures: const [FontFeature.tabularFigures()]),
      );

  Widget _cajaError(String t) => Container(
        key: const ValueKey('neg_error'),
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: negRojoT, borderRadius: BorderRadius.circular(12)),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: negRojo)),
      );

  Widget _vacio(IconData icono, String titulo, String texto, {Future<void> Function()? reintentar}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 20),
      child: Column(
        children: [
          Icon(icono, size: 44, color: negLinea2),
          const SizedBox(height: 10),
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: negTinta)),
          if (texto.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.4, color: negSuave)),
          ],
          if (reintentar != null) TextButton(onPressed: reintentar, child: const Text('Reintentar')),
        ],
      ),
    );
  }

  List<Widget> _esqueletos(int n, double alto) => [
        for (var i = 0; i < n; i++)
          Container(
            height: alto,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: negLinea, borderRadius: BorderRadius.circular(16)),
          ),
      ];

  static String _iniciales(String t) {
    final p = t.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    return ((p.isNotEmpty ? p[0][0] : '') + (p.length > 1 ? p[1][0] : '')).toUpperCase();
  }
}

/// Una fila tocable de la herramienta: blanca, con borde y la respuesta al dedo.
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({super.key, required this.child, this.alTocar});

  final Widget child;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: negLinea)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: Padding(padding: const EdgeInsets.fromLTRB(14, 12, 12, 12), child: child),
      ),
    );
  }
}
