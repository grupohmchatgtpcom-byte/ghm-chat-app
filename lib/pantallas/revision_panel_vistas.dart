part of 'revision_panel.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PESTAÑA 2: ACTIVIDAD UNIFICADA (Carros nuevos · Ingresos QR · Revisiones · Clientes)
// ═══════════════════════════════════════════════════════════════════════════

class _ActividadVista extends StatefulWidget {
  const _ActividadVista({
    super.key,
    required this.api,
    required this.query,
    required this.subInicial,
    required this.periodoInicial,
    required this.pulso,
  });

  final Api api;
  final Map<String, String> query;
  final String subInicial;
  final String periodoInicial;
  final int pulso;

  @override
  State<_ActividadVista> createState() => _ActividadVistaState();
}

class _ActividadVistaState extends State<_ActividadVista> {
  static const _opciones = [
    (valor: 'carros', texto: 'Carros nuevos', conteo: null),
    (valor: 'ingresos', texto: 'Ingresos QR', conteo: null),
    (valor: 'revisiones', texto: 'Revisiones', conteo: null),
    (valor: 'clientes', texto: 'Clientes', conteo: null),
  ];

  late String _sub = widget.subInicial;
  late String _periodoSalto = widget.periodoInicial;
  late final Set<String> _vistas = {_sub};

  final _buscarCtrl = TextEditingController();
  Timer? _debounce;
  String _q = '';

  @override
  void didUpdateWidget(covariant _ActividadVista oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulso != oldWidget.pulso) {
      setState(() {
        _sub = widget.subInicial;
        _periodoSalto = widget.periodoInicial;
        _vistas.add(_sub);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  String get _pistaBusqueda => switch (_sub) {
        'carros' => 'Buscar vehículo, dueño, cédula o aceite…',
        'ingresos' => 'Buscar cliente, cédula o tienda…',
        'revisiones' => 'Buscar por carro, cliente o cédula…',
        _ => 'Buscar por nombre, cédula o teléfono…',
      };

  void _cambiarTexto(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      if (!mounted) return;
      final limpio = v.trim();
      if (limpio != _q) setState(() => _q = limpio);
    });
    setState(() {});
  }

  void _limpiarBusqueda() {
    _debounce?.cancel();
    _buscarCtrl.clear();
    if (_q.isNotEmpty) {
      setState(() => _q = '');
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final idx = _opciones.indexWhere((o) => o.valor == _sub).clamp(0, _opciones.length - 1);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: pal.barra,
            border: Border(bottom: BorderSide(color: pal.rayaSuave)),
          ),
          child: Column(
            children: [
              _SegmentoIos<String>(
                opciones: _opciones,
                valor: _sub,
                llaveDe: (k) => ValueKey('rp_act_tab_$k'),
                alCambiar: (nuevo) => setState(() {
                  _sub = nuevo;
                  _vistas.add(nuevo);
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('rp_act_buscar'),
                controller: _buscarCtrl,
                textInputAction: TextInputAction.search,
                onChanged: _cambiarTexto,
                decoration: decoracionCheckin(_pistaBusqueda, icono: Icons.search_rounded).copyWith(
                  suffixIcon: _buscarCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey('rp_act_limpiar'),
                          tooltip: 'Limpiar búsqueda',
                          onPressed: _limpiarBusqueda,
                          icon: Icon(Icons.close_rounded, size: 19, color: pal.gris),
                        ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: idx,
            children: [
              _vistas.contains('carros')
                  ? _SubCarrosNuevos(
                      api: widget.api,
                      query: widget.query,
                      buscar: _q,
                      periodoInicial: _sub == 'carros' ? _periodoSalto : 'todos',
                      pulso: widget.pulso,
                    )
                  : const SizedBox.shrink(),
              _vistas.contains('ingresos')
                  ? _SubIngresosQr(
                      api: widget.api,
                      query: widget.query,
                      buscar: _q,
                      periodoInicial: _sub == 'ingresos' ? _periodoSalto : 'mes',
                      pulso: widget.pulso,
                    )
                  : const SizedBox.shrink(),
              _vistas.contains('revisiones')
                  ? _SubRevisiones(
                      api: widget.api,
                      query: widget.query,
                      buscar: _q,
                    )
                  : const SizedBox.shrink(),
              _vistas.contains('clientes')
                  ? _SubClientes(
                      api: widget.api,
                      query: widget.query,
                      buscar: _q,
                    )
                  : const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

const _periodosFiltroActividad = <({String k, String t})>[
  (k: 'todos', t: 'Todos'),
  (k: 'hoy', t: 'Hoy'),
  (k: 'semana', t: 'Semana'),
  (k: 'mes', t: 'Mes'),
  (k: 'anio', t: 'Año'),
];

class _SubCarrosNuevos extends StatefulWidget {
  const _SubCarrosNuevos({
    required this.api,
    required this.query,
    required this.buscar,
    required this.periodoInicial,
    required this.pulso,
  });

  final Api api;
  final Map<String, String> query;
  final String buscar;
  final String periodoInicial;
  final int pulso;

  @override
  State<_SubCarrosNuevos> createState() => _SubCarrosNuevosState();
}

class _SubCarrosNuevosState extends State<_SubCarrosNuevos> {
  final _filas = <Map<String, dynamic>>[];
  late String _periodo = widget.periodoInicial;
  bool _cargando = true;
  bool _mas = false;
  int _total = 0;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _SubCarrosNuevos oldWidget) {
    super.didUpdateWidget(oldWidget);
    var recargar = widget.buscar != oldWidget.buscar;
    if (widget.pulso != oldWidget.pulso && widget.periodoInicial != _periodo) {
      _periodo = widget.periodoInicial;
      recargar = true;
    }
    if (recargar) _cargar();
  }

  Future<void> _cargar({bool mas = false}) async {
    final mio = ++_seq;
    final q = <String, String>{
      ...widget.query,
      'periodo': _periodo,
      'desde': '${mas ? _filas.length : 0}',
      if (widget.buscar.isNotEmpty) 'q': widget.buscar,
    };
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (!mas && _filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/carros-nuevos', query: q);
      if (cache != null && mounted && mio == _seq && _filas.isEmpty) {
        setState(() {
          _filas.addAll(aListaDeMapas(cache['filas']));
          _mas = aBool(cache['mas']);
          _total = cache.containsKey('total') ? aInt(cache['total']) : _filas.length;
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/carros-nuevos', query: q));
      if (!mounted || mio != _seq) return;
      setState(() {
        if (!mas) _filas.clear();
        _filas.addAll(aListaDeMapas(r['filas']));
        _mas = aBool(r['mas']);
        _total = r.containsKey('total') ? aInt(r['total']) : _filas.length;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted || mio != _seq) return;
      setState(() {
        if (_filas.isEmpty) _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          tiraCheckin([
            for (final p in _periodosFiltroActividad)
              chipCheckin(
                key: ValueKey('rp_carros_per_${p.k}'),
                texto: p.t,
                on: _periodo == p.k,
                alTocar: () {
                  if (_periodo == p.k) return;
                  setState(() => _periodo = p.k);
                  _cargar();
                },
              ),
          ]),
          if (!_cargando && _error == null && _filas.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 2),
              child: Text(
                '$_total ${_total == 1 ? 'vehículo registrado' : 'vehículos registrados'}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: _cifrasTabulares),
              ),
            ),
          if (_error != null && _filas.isEmpty)
            vacioCheckin('No se pudieron cargar los vehículos', _error!, reintentar: _cargar)
          else if (!_cargando && _filas.isEmpty)
            vacioCheckin('Sin vehículos en este filtro', 'Prueba cambiando el período o limpiando el texto buscado.')
          else
            for (final c in _filas) _TarjetaCarroActividad(api: widget.api, c: c),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_mas && !_cargando)
            OutlinedButton(
              key: const ValueKey('rp_carros_mas'),
              onPressed: () => _cargar(mas: true),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ver más vehículos'),
            ),
        ],
      ),
    );
  }
}

class _TarjetaCarroActividad extends StatelessWidget {
  const _TarjetaCarroActividad({required this.api, required this.c});

  final Api api;
  final Map<String, dynamic> c;

  @override
  Widget build(BuildContext context) {
    final id = aInt(c['id']);
    final clienteId = aInt(c['cliente_id']);
    final visitaId = aInt(c['ultima_visita_id']);
    final foto = txt(c, 'foto');
    final nombreCarro = txt(c, 'carro').isNotEmpty ? txt(c, 'carro') : [txt(c, 'marca'), txt(c, 'modelo')].where((s) => s.isNotEmpty).join(' ');
    final titulo = '$nombreCarro ${aInt(c['anio']) == 0 ? '' : aInt(c['anio'])}'.trim();
    final proximo = aMapa(c['proximo']);
    final whatsapp = txt(c, 'whatsapp');

    return BloqueCheckin(
      key: ValueKey('rp_carro_$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: foto.isEmpty ? null : () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: titulo),
                child: _fotoCarroPanel(foto, ancho: 74, alto: 56),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo.isEmpty ? 'Vehículo' : titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 2),
                    Text(
                      [txt(c, 'cliente'), if (txt(c, 'cedula').isNotEmpty) 'C.I. ${txt(c, 'cedula')}'].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.tinta2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (txt(c, 'tienda').isNotEmpty) txt(c, 'tienda'),
                        if (txt(c, 'fecha').isNotEmpty) '${txt(c, 'fecha')}${txt(c, 'hora').isEmpty ? '' : ' ${txt(c, 'hora')}'}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                    if (txt(c, 'creado_por').isNotEmpty)
                      Text('Creó: ${txt(c, 'creado_por')}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  ],
                ),
              ),
            ],
          ),
          if (txt(c, 'aceite').isNotEmpty || txt(proximo, 'texto').isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (txt(c, 'aceite').isNotEmpty)
                  Pastilla('🛢️ ${txt(c, 'aceite')}', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                if (txt(proximo, 'texto').isNotEmpty)
                  Pastilla(
                    txt(proximo, 'texto'),
                    fondo: txt(proximo, 'estado') == 'vencido'
                        ? _rojoFondo
                        : (txt(proximo, 'estado') == 'pronto' ? _ambarFondo : _verdeFondo),
                    letra: colorDeProximo(txt(proximo, 'estado')),
                  ),
              ],
            ),
          ],
          if (whatsapp.isNotEmpty || clienteId > 0 || visitaId > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (whatsapp.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => abrirEnlace(context, 'https://wa.me/$whatsapp'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 42)),
                    icon: Icon(Icons.chat_rounded, size: 17, color: pal.oscuro(_verdeTaller)),
                    label: const Text('WhatsApp'),
                  ),
                if (clienteId > 0)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ClientePantalla(api: api, id: clienteId))),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 42)),
                    icon: const Icon(Icons.person_outline_rounded, size: 17),
                    label: const Text('Ver cliente'),
                  ),
                if (visitaId > 0)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionVisitaPantalla(api: api, id: visitaId))),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 42)),
                    icon: const Icon(Icons.assignment_outlined, size: 17),
                    label: const Text('Revisión'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SubIngresosQr extends StatefulWidget {
  const _SubIngresosQr({
    required this.api,
    required this.query,
    required this.buscar,
    required this.periodoInicial,
    required this.pulso,
  });

  final Api api;
  final Map<String, String> query;
  final String buscar;
  final String periodoInicial;
  final int pulso;

  @override
  State<_SubIngresosQr> createState() => _SubIngresosQrState();
}

class _SubIngresosQrState extends State<_SubIngresosQr> {
  static const _tipos = <({String k, String t})>[
    (k: 'todos', t: 'Todos'),
    (k: 'entrada', t: 'Con cédula'),
    (k: 'escaneo', t: 'Solo escaneos'),
  ];

  final _filas = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _porTienda = const [];
  late String _periodo = widget.periodoInicial;
  String _tipo = 'todos';
  bool _tieneBitacora = true;
  int _entradasPeriodo = 0;
  int _escaneosPeriodo = 0;
  int _clientesUnicos = 0;
  int _entradasHist = 0;
  int _escaneosHist = 0;
  bool _cargando = true;
  bool _mas = false;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _SubIngresosQr oldWidget) {
    super.didUpdateWidget(oldWidget);
    var recargar = widget.buscar != oldWidget.buscar;
    if (widget.pulso != oldWidget.pulso && widget.periodoInicial != _periodo) {
      _periodo = widget.periodoInicial;
      recargar = true;
    }
    if (recargar) _cargar();
  }

  void _aplicarIngresos(Map<String, dynamic> r, {required bool mas}) {
    if (!mas) _filas.clear();
    _filas.addAll(aListaDeMapas(r['filas']));
    _porTienda = aListaDeMapas(r['por_tienda']);
    _tieneBitacora = r.containsKey('tiene_bitacora') ? aBool(r['tiene_bitacora']) : true;
    _entradasPeriodo = aInt(r['entradas_periodo']);
    _escaneosPeriodo = aInt(r['escaneos_periodo']);
    _clientesUnicos = aInt(r['clientes_unicos']);
    _entradasHist = aInt(r['entradas_historico']);
    _escaneosHist = aInt(r['escaneos_historico']);
    _mas = aBool(r['mas']);
    _cargando = false;
  }

  Future<void> _cargar({bool mas = false}) async {
    final mio = ++_seq;
    final q = <String, String>{
      ...widget.query,
      'periodo': _periodo,
      'tipo': _tipo,
      'desde': '${mas ? _filas.length : 0}',
      if (widget.buscar.isNotEmpty) 'q': widget.buscar,
    };
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (!mas && _filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/ingresos', query: q);
      if (cache != null && mounted && mio == _seq && _filas.isEmpty) {
        setState(() => _aplicarIngresos(cache, mas: false));
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/ingresos', query: q));
      if (!mounted || mio != _seq) return;
      setState(() => _aplicarIngresos(r, mas: mas));
    } on ApiError catch (e) {
      if (!mounted || mio != _seq) return;
      setState(() {
        if (_filas.isEmpty && _porTienda.isEmpty) _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ent = _tieneBitacora ? _entradasPeriodo : _entradasHist;
    final esc = _tieneBitacora ? _escaneosPeriodo : _escaneosHist;
    final conv = esc > 0 ? ((ent / esc) * 100).clamp(0, 100).round() : null;

    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          tiraCheckin([
            for (final t in _tipos)
              chipCheckin(
                key: ValueKey('rp_ing_tipo_${t.k}'),
                texto: t.t,
                on: _tipo == t.k,
                alTocar: () {
                  if (_tipo == t.k) return;
                  setState(() => _tipo = t.k);
                  _cargar();
                },
              ),
          ]),
          tiraCheckin([
            for (final p in _periodosFiltroActividad)
              chipCheckin(
                key: ValueKey('rp_ing_per_${p.k}'),
                texto: p.t,
                on: _periodo == p.k,
                alTocar: () {
                  if (_periodo == p.k) return;
                  setState(() => _periodo = p.k);
                  _cargar();
                },
              ),
          ]),
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.borde),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _EmbudoQrBarra(escaneos: esc, entradas: ent, conversionPct: conv),
                if (_clientesUnicos > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '$_clientesUnicos ${_clientesUnicos == 1 ? 'cliente único ingresó con su cédula' : 'clientes únicos ingresaron con su cédula'}',
                      style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: _cifrasTabulares),
                    ),
                  ),
              ],
            ),
          ),
          if (_error != null && _filas.isEmpty)
            vacioCheckin('No se pudieron cargar los ingresos QR', _error!, reintentar: _cargar)
          else if (!_cargando && _filas.isEmpty && _porTienda.isNotEmpty)
            BloqueCheckin(
              titulo: 'Acumulado QR por tienda',
              child: Column(
                children: [
                  for (var idx = 0; idx < _porTienda.length; idx++) ...[
                    if (idx > 0) Divider(height: 14, color: pal.rayaSuave),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            txt(_porTienda[idx], 'nombre'),
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta),
                          ),
                        ),
                        Text(
                          '${aInt(_porTienda[idx]['escaneos_total'])} esc. · ${aInt(_porTienda[idx]['entradas_total'])} ing.',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: _cifrasTabulares),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            )
          else if (!_cargando && _filas.isEmpty)
            vacioCheckin('Sin eventos QR en este filtro', 'Aquí aparecen en vivo cada escaneo del código QR y cada ingreso con cédula.')
          else
            BloqueCheckin(
              child: Column(
                children: [
                  for (var idx = 0; idx < _filas.length; idx++) ...[
                    if (idx > 0) Divider(height: 16, color: pal.rayaSuave),
                    _FilaIngresoPortal(api: widget.api, f: _filas[idx]),
                  ],
                ],
              ),
            ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_mas && !_cargando)
            OutlinedButton(
              key: const ValueKey('rp_ingresos_mas'),
              onPressed: () => _cargar(mas: true),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ver más eventos'),
            ),
        ],
      ),
    );
  }
}

class _SubRevisiones extends StatefulWidget {
  const _SubRevisiones({required this.api, required this.query, required this.buscar});

  final Api api;
  final Map<String, String> query;
  final String buscar;

  @override
  State<_SubRevisiones> createState() => _SubRevisionesState();
}

class _SubRevisionesState extends State<_SubRevisiones> {
  final _filas = <Map<String, dynamic>>[];
  bool _cargando = true;
  bool _mas = false;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _SubRevisiones oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.buscar != oldWidget.buscar) _cargar();
  }

  Future<void> _cargar({bool mas = false}) async {
    final mio = ++_seq;
    final pagina = (mas ? _filas.length : 0) ~/ 30 + 1;
    final q = <String, String>{
      ...widget.query,
      'pagina': '$pagina',
      if (widget.buscar.isNotEmpty) 'q': widget.buscar,
    };
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (!mas && _filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/visitas', query: q);
      if (cache != null && mounted && mio == _seq && _filas.isEmpty) {
        setState(() {
          _filas.addAll(aListaDeMapas(cache['filas']));
          _mas = aBool(cache['mas']);
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/visitas', query: q));
      if (!mounted || mio != _seq) return;
      setState(() {
        if (!mas) _filas.clear();
        _filas.addAll(aListaDeMapas(r['filas']));
        _mas = aBool(r['mas']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted || mio != _seq) return;
      setState(() {
        if (_filas.isEmpty) _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          if (_error != null && _filas.isEmpty)
            vacioCheckin('No se pudieron cargar las revisiones', _error!, reintentar: _cargar)
          else if (!_cargando && _filas.isEmpty)
            vacioCheckin('Sin revisiones todavía', 'Las revisiones registradas aparecerán aquí.')
          else
            BloqueCheckin(
              child: Column(
                children: [
                  for (var idx = 0; idx < _filas.length; idx++) ...[
                    if (idx > 0) Divider(height: 1, color: pal.rayaSuave),
                    FilaDeVisita(
                      x: _filas[idx],
                      api: widget.api,
                      titulo: '${txt(_filas[idx], 'carro')} · ${txt(_filas[idx], 'cliente')}',
                    ),
                  ],
                ],
              ),
            ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_mas && !_cargando)
            OutlinedButton(
              key: const ValueKey('rp_visitas_mas'),
              onPressed: () => _cargar(mas: true),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ver más revisiones'),
            ),
        ],
      ),
    );
  }
}

class _SubClientes extends StatefulWidget {
  const _SubClientes({required this.api, required this.query, required this.buscar});

  final Api api;
  final Map<String, String> query;
  final String buscar;

  @override
  State<_SubClientes> createState() => _SubClientesState();
}

class _SubClientesState extends State<_SubClientes> {
  final _filas = <Map<String, dynamic>>[];
  bool _cargando = true;
  bool _mas = false;
  String? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _SubClientes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.buscar != oldWidget.buscar) _cargar();
  }

  Future<void> _cargar({bool mas = false}) async {
    final mio = ++_seq;
    final q = <String, String>{
      ...widget.query,
      'desde': '${mas ? _filas.length : 0}',
      if (widget.buscar.isNotEmpty) 'q': widget.buscar,
    };
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (!mas && _filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/clientes', query: q);
      if (cache != null && mounted && mio == _seq && _filas.isEmpty) {
        setState(() {
          _filas.addAll(aListaDeMapas(cache['filas']));
          _mas = aBool(cache['mas']);
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/clientes', query: q));
      if (!mounted || mio != _seq) return;
      setState(() {
        if (!mas) _filas.clear();
        _filas.addAll(aListaDeMapas(r['filas']));
        _mas = aBool(r['mas']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted || mio != _seq) return;
      setState(() {
        if (_filas.isEmpty) _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          if (_error != null && _filas.isEmpty)
            vacioCheckin('No se pudieron cargar los clientes', _error!, reintentar: _cargar)
          else if (!_cargando && _filas.isEmpty)
            vacioCheckin('Sin clientes todavía', 'Los clientes atendidos en Revisión gratis saldrán aquí.')
          else
            BloqueCheckin(
              child: Column(
                children: [
                  for (var idx = 0; idx < _filas.length; idx++) ...[
                    if (idx > 0) Divider(height: 1, color: pal.rayaSuave),
                    Builder(
                      builder: (_) {
                        final f = _filas[idx];
                        final id = aInt(f['id']);
                        final carros = aInt(f['carros']);
                        return ListTile(
                          key: ValueKey('rp_cliente_$id'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(txt(f, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                          subtitle: Text(
                            'Cédula ${txt(f, 'cedula')} · $carros ${carros == 1 ? 'carro' : 'carros'} · ${txt(f, 'ultima')}',
                            style: TextStyle(fontSize: 12.5, color: pal.gris),
                          ),
                          trailing: Icon(Icons.chevron_right_rounded, color: pal.gris),
                          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _ClientePantalla(api: widget.api, id: id))),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_mas && !_cargando)
            OutlinedButton(
              key: const ValueKey('rp_clientes_mas'),
              onPressed: () => _cargar(mas: true),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ver más clientes'),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PESTAÑA 3: BUZÓN UNIFICADO (Sugerencias · Pedidos del portal)
// ═══════════════════════════════════════════════════════════════════════════

class _BuzonVista extends StatefulWidget {
  const _BuzonVista({
    super.key,
    required this.api,
    required this.query,
    required this.subInicial,
    required this.pulso,
    required this.sugerenciasSinLeer,
    required this.pedidosPendientes,
    required this.alNuevasSugerencias,
    required this.alPendientesPedidos,
  });

  final Api api;
  final Map<String, String> query;
  final String subInicial;
  final int pulso;
  final int sugerenciasSinLeer;
  final int pedidosPendientes;
  final ValueChanged<int> alNuevasSugerencias;
  final ValueChanged<int> alPendientesPedidos;

  @override
  State<_BuzonVista> createState() => _BuzonVistaState();
}

class _BuzonVistaState extends State<_BuzonVista> {
  late String _sub = widget.subInicial;
  late final Set<String> _vistas = {_sub};

  @override
  void didUpdateWidget(covariant _BuzonVista oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulso != oldWidget.pulso && widget.subInicial != _sub) {
      setState(() {
        _sub = widget.subInicial;
        _vistas.add(_sub);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final opciones = [
      (valor: 'sugerencias', texto: 'Sugerencias', conteo: widget.sugerenciasSinLeer > 0 ? widget.sugerenciasSinLeer : null),
      (valor: 'pedidos', texto: 'Pedidos del portal', conteo: widget.pedidosPendientes > 0 ? widget.pedidosPendientes : null),
    ];
    final idx = _sub == 'pedidos' ? 1 : 0;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: pal.barra,
            border: Border(bottom: BorderSide(color: pal.rayaSuave)),
          ),
          child: _SegmentoIos<String>(
            opciones: opciones,
            valor: _sub,
            llaveDe: (k) => ValueKey('rp_buzon_$k'),
            alCambiar: (nuevo) => setState(() {
              _sub = nuevo;
              _vistas.add(nuevo);
            }),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: idx,
            children: [
              _vistas.contains('sugerencias')
                  ? _Sugerencias(
                      api: widget.api,
                      query: widget.query,
                      alNuevas: widget.alNuevasSugerencias,
                    )
                  : const SizedBox.shrink(),
              _vistas.contains('pedidos')
                  ? _PedidosPortal(
                      api: widget.api,
                      query: widget.query,
                      alPendientes: widget.alPendientesPedidos,
                    )
                  : const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

class _Sugerencias extends StatefulWidget {
  const _Sugerencias({required this.api, required this.query, required this.alNuevas});

  final Api api;
  final Map<String, String> query;
  final ValueChanged<int> alNuevas;

  @override
  State<_Sugerencias> createState() => _SugerenciasState();
}

class _SugerenciasState extends State<_Sugerencias> with AutomaticKeepAliveClientMixin {
  final _filas = <Map<String, dynamic>>[];
  final _marcando = <int>{};
  bool _cargando = true;
  bool _cargandoMas = false;
  bool _mas = false;
  ApiError? _fallo;
  int _nuevas = 0;
  int _pedido = 0;
  int _siguiente = 0;

  bool get _filtrada => widget.query.containsKey('ubicacion');

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final mio = ++_pedido;
    final q = <String, String>{...widget.query, 'desde': '0'};
    setState(() {
      _cargando = true;
      _fallo = null;
    });
    if (_filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/sugerencias', query: q);
      if (cache != null && mounted && mio == _pedido && _filas.isEmpty) {
        final filasCache = aListaDeMapas(cache['filas']);
        setState(() {
          _filas
            ..clear()
            ..addAll(filasCache);
          _siguiente = filasCache.length;
          _mas = aBool(cache['mas']);
          _nuevas = aInt(cache['nuevas']);
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/sugerencias', query: q));
      if (!mounted || mio != _pedido) return;
      final filas = aListaDeMapas(r['filas']);
      setState(() {
        _filas
          ..clear()
          ..addAll(filas);
        _siguiente = filas.length;
        _mas = aBool(r['mas']);
        _nuevas = aInt(r['nuevas']);
        _cargando = false;
      });
      widget.alNuevas(_nuevas);
    } on ApiError catch (e) {
      if (!mounted || mio != _pedido) return;
      setState(() {
        _fallo = e;
        _cargando = false;
      });
      if (_filas.isNotEmpty && !e.sinRed) avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _verMas() async {
    if (_cargandoMas) return;
    final mio = _pedido;
    final desde = _siguiente;
    setState(() => _cargandoMas = true);
    try {
      final r = exigirExito(await widget.api.get('$_base/sugerencias', query: {...widget.query, 'desde': '$desde'}));
      if (!mounted || mio != _pedido) return;
      final llegaron = aListaDeMapas(r['filas']);
      final ya = {for (final f in _filas) aInt(f['id'])};
      setState(() {
        _filas.addAll(llegaron.where((f) => !ya.contains(aInt(f['id']))));
        _siguiente = desde + llegaron.length;
        _mas = aBool(r['mas']);
        _cargandoMas = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _cargandoMas = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _marcar(Map<String, dynamic> f) async {
    final id = aInt(f['id']);
    if (_marcando.contains(id)) return;
    setState(() => _marcando.add(id));
    try {
      final r = exigirExito(await widget.api.post('$_base/sugerencias/$id/leida'));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _marcando.remove(id);
        final i = _filas.indexWhere((x) => aInt(x['id']) == id);
        if (i < 0) return;
        final eraNueva = !aBool(_filas[i]['leida']);
        _filas[i] = r['fila'] is Map ? aMapa(r['fila']) : {..._filas[i], 'leida': true};
        if (!eraNueva) return;
        if (_siguiente > 0) _siguiente--;
        _nuevas = r.containsKey('nuevas') && !_filtrada ? aInt(r['nuevas']) : (_nuevas > 0 ? _nuevas - 1 : 0);
      });
      widget.alNuevas(_nuevas);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _marcando.remove(id));
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se marcó. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
  }

  Widget _falloDe(ApiError e) {
    if (e.status == 403 && !e.sinRed) {
      return vacioCheckin('No tienes acceso a las sugerencias', 'Pídele a quien administra los roles el permiso de Revisión gratis.');
    }
    if (e.sinRed) return vacioCheckin('Sin conexión', 'Las sugerencias no llegaron. Revisa la señal e inténtalo de nuevo.', reintentar: _cargar);
    return vacioCheckin('No se pudieron cargar las sugerencias', e.mensaje, reintentar: _cargar);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final fallo = _fallo;
    final hijos = <Widget>[
      if (_cargando && _filas.isEmpty)
        for (var k = 0; k < 2; k++) _HuesoSugerencia()
      else if (fallo != null && _filas.isEmpty)
        _falloDe(fallo)
      else if (_filas.isEmpty)
        vacioCheckin('Todavía no hay sugerencias', 'Aquí salen las que escriban los clientes en el buzón de su ficha, en el portal de la tienda.')
      else ...[
        for (final f in _filas)
          _FilaSugerencia(
            key: ValueKey('rp_sug_${aInt(f['id'])}'),
            f: f,
            marcando: _marcando.contains(aInt(f['id'])),
            alMarcar: () => _marcar(f),
          ),
        if (_mas)
          OutlinedButton(
            key: const ValueKey('rp_sug_mas'),
            onPressed: _cargandoMas ? null : _verMas,
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(_cargandoMas ? 'Cargando…' : 'Ver más'),
          ),
      ],
    ];
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        key: const ValueKey('rp_sug_lista'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: hijos,
      ),
    );
  }
}

class _FilaSugerencia extends StatelessWidget {
  const _FilaSugerencia({super.key, required this.f, required this.marcando, required this.alMarcar});

  final Map<String, dynamic> f;
  final bool marcando;
  final VoidCallback alMarcar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(f['id']);
    final leida = aBool(f['leida']);
    final cliente = txt(f, 'cliente').isEmpty ? 'Cliente' : txt(f, 'cliente');
    final donde = [txt(f, 'tienda'), cuandoDeSugerencia(f)].where((x) => x.isNotEmpty).join(' · ');
    final datos = datosDeSugerencia(f);
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final gris = TextStyle(fontSize: 12.5, height: 1.35, color: pal.gris);
    return BloqueCheckin(
      child: AnimatedSize(
        duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(cliente, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta))),
                if (!leida)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 1),
                    child: Pastilla('Nueva', key: ValueKey('rp_sug_nueva_$id'), fondo: _ambarFondo, letra: _ambarLetra, grande: true),
                  ),
              ],
            ),
            if (donde.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(donde, style: gris)),
            TextoDeSugerencia(texto: txt(f, 'texto'), lineas: 5, leida: leida, clave: 'rp_sug_$id'),
            if (datos.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(datos, style: gris)),
            if (leida)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(Icons.done_all_rounded, size: 16, color: pal.gris),
                    const SizedBox(width: 6),
                    Expanded(child: Text(txt(f, 'leida_txt').isEmpty ? 'Leída' : txt(f, 'leida_txt'), style: gris.copyWith(fontWeight: FontWeight.w600))),
                  ],
                ),
              ),
            AccionesDeSugerencia(s: f, clave: 'rp_sug_$id', alto: 48, radio: 12, quieta: leida),
            if (!leida)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: FilledButton.icon(
                  key: ValueKey('rp_sug_leida_$id'),
                  onPressed: marcando ? null : alMarcar,
                  style: FilledButton.styleFrom(
                    backgroundColor: pal.claro(const Color(0xFFF1F5F9)),
                    foregroundColor: pal.tinta,
                    disabledBackgroundColor: pal.claro(const Color(0xFFF1F5F9)),
                    disabledForegroundColor: pal.gris,
                    side: BorderSide(color: pal.borde),
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: marcando
                      ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: pal.gris))
                      : const Icon(Icons.done_rounded, size: 18),
                  label: Text(
                    marcando ? 'Marcando…' : 'Marcar como leída',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    semanticsLabel: marcando ? 'Marcando como leída' : 'Marcar como leída la sugerencia de $cliente',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HuesoSugerencia extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final hueso = pal.claro(const Color(0xFFE2E8F0));
    Widget barra(double ancho, double alto, {double radio = 6}) => FractionallySizedBox(
          widthFactor: ancho,
          alignment: Alignment.centerLeft,
          child: Container(height: alto, decoration: BoxDecoration(color: hueso, borderRadius: BorderRadius.circular(radio))),
        );
    return Semantics(
      label: 'Cargando las sugerencias',
      child: BloqueCheckin(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            barra(0.5, 16),
            const SizedBox(height: 8),
            barra(0.68, 11),
            const SizedBox(height: 14),
            barra(1, 72, radio: 10),
            const SizedBox(height: 14),
            Row(children: [Expanded(child: barra(1, 44, radio: 12)), const SizedBox(width: 8), Expanded(child: barra(1, 44, radio: 12))]),
          ],
        ),
      ),
    );
  }
}

/// Pedidos realizados por clientes desde el portal web de Revisión gratis (`GET /pedidos`, `POST /pedidos/{id}/estado`).
class _PedidosPortal extends StatefulWidget {
  const _PedidosPortal({required this.api, required this.query, required this.alPendientes});

  final Api api;
  final Map<String, String> query;
  final ValueChanged<int> alPendientes;

  @override
  State<_PedidosPortal> createState() => _PedidosPortalState();
}

class _PedidosPortalState extends State<_PedidosPortal> with AutomaticKeepAliveClientMixin {
  final _filas = <Map<String, dynamic>>[];
  final _cambiando = <int>{};
  bool _cargando = true;
  bool _mas = false;
  String? _error;
  int _pendientes = 0;
  int _seq = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  static bool _esPendiente(String estado) => estado == 'enviado' || estado == 'pendiente' || estado.isEmpty;

  Future<void> _cargar({bool mas = false}) async {
    final mio = ++_seq;
    final q = <String, String>{...widget.query, 'desde': '${mas ? _filas.length : 0}'};
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (!mas && _filas.isEmpty) {
      final cache = await widget.api.leerCache('$_base/pedidos', query: q);
      if (cache != null && mounted && mio == _seq && _filas.isEmpty) {
        final llegaron = aListaDeMapas(cache['filas']);
        setState(() {
          _filas
            ..clear()
            ..addAll(llegaron);
          _mas = aBool(cache['mas']);
          _pendientes = cache.containsKey('pendientes')
              ? aInt(cache['pendientes'])
              : _filas.where((f) => _esPendiente(txt(f, 'estado'))).length;
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get('$_base/pedidos', query: q));
      if (!mounted || mio != _seq) return;
      final llegaron = aListaDeMapas(r['filas']);
      setState(() {
        if (!mas) _filas.clear();
        _filas.addAll(llegaron);
        _mas = aBool(r['mas']);
        _pendientes = r.containsKey('pendientes')
            ? aInt(r['pendientes'])
            : _filas.where((f) => _esPendiente(txt(f, 'estado'))).length;
        _cargando = false;
      });
      widget.alPendientes(_pendientes);
    } on ApiError catch (e) {
      if (!mounted || mio != _seq) return;
      setState(() {
        if (_filas.isEmpty) _error = _textoDe(e);
        _cargando = false;
      });
    }
  }

  Future<void> _cambiarEstado(Map<String, dynamic> f, String accion) async {
    final id = aInt(f['id']);
    if (_cambiando.contains(id)) return;
    setState(() => _cambiando.add(id));
    // En producción `PedidosPortal::cambiarEstado` usa `atendido`, `rechazado` (descartar) y `enviado` (pendiente).
    // Si un entorno alterno esperara `descartado` o `pendiente` literal y respondiera 404/422, hacemos fallback limpio.
    final estadoServidor = switch (accion) {
      'descartado' => 'rechazado',
      'pendiente' => 'enviado',
      _ => accion,
    };
    try {
      Map<String, dynamic> r;
      try {
        r = exigirExito(await widget.api.post('$_base/pedidos/$id/estado', {'estado': estadoServidor}));
      } on ApiError catch (e) {
        if ((e.status == 404 || e.status == 422) && estadoServidor != accion) {
          r = exigirExito(await widget.api.post('$_base/pedidos/$id/estado', {'estado': accion}));
        } else {
          rethrow;
        }
      }
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _cambiando.remove(id);
        final idx = _filas.indexWhere((x) => aInt(x['id']) == id);
        if (idx >= 0) {
          final antesPend = _esPendiente(txt(_filas[idx], 'estado'));
          _filas[idx] = r['fila'] is Map ? aMapa(r['fila']) : {..._filas[idx], 'estado': estadoServidor};
          final ahoraPend = _esPendiente(txt(_filas[idx], 'estado'));
          if (r.containsKey('pendientes') && !widget.query.containsKey('ubicacion')) {
            _pendientes = aInt(r['pendientes']);
          } else if (antesPend != ahoraPend) {
            _pendientes = (_pendientes + (ahoraPend ? 1 : -1)).clamp(0, 99999);
          }
        }
      });
      widget.alPendientes(_pendientes);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _cambiando.remove(id));
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        key: const ValueKey('rp_pedidos_lista'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          if (_error != null && _filas.isEmpty)
            vacioCheckin('No se pudieron cargar los pedidos', _error!, reintentar: _cargar)
          else if (!_cargando && _filas.isEmpty)
            vacioCheckin('Todavía no hay pedidos del portal', 'Aquí llegan los pedidos de repuestos o aceites que envíen los clientes desde el portal QR.')
          else
            for (final f in _filas)
              _TarjetaPedidoPortal(
                f: f,
                ocupado: _cambiando.contains(aInt(f['id'])),
                alEstado: (nuevo) => _cambiarEstado(f, nuevo),
              ),
          if (_cargando)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_mas && !_cargando)
            OutlinedButton(
              key: const ValueKey('rp_pedidos_mas'),
              onPressed: () => _cargar(mas: true),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              child: const Text('Ver más pedidos'),
            ),
        ],
      ),
    );
  }
}

class _TarjetaPedidoPortal extends StatelessWidget {
  const _TarjetaPedidoPortal({
    required this.f,
    required this.ocupado,
    required this.alEstado,
  });

  final Map<String, dynamic> f;
  final bool ocupado;
  final ValueChanged<String> alEstado;

  @override
  Widget build(BuildContext context) {
    final id = aInt(f['id']);
    final estado = txt(f, 'estado');
    final pendiente = _PedidosPortalState._esPendiente(estado);
    final atendido = estado == 'atendido';
    final codigo = txt(f, 'codigo').isNotEmpty ? txt(f, 'codigo') : 'Pedido #$id';
    final estadoTxt = txt(f, 'estado_texto').isNotEmpty
        ? txt(f, 'estado_texto')
        : (pendiente ? 'Pendiente' : (atendido ? 'Atendido' : 'Descartado'));
    final items = aListaDeMapas(f['items']);
    final waUrl = txt(f, 'whatsapp_cliente');
    final pdfUrl = txt(f, 'pdf_url');

    return BloqueCheckin(
      key: ValueKey('rp_pedido_$id'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(codigo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: _cifrasTabulares)),
              ),
              Pastilla(
                estadoTxt,
                fondo: pendiente ? _ambarFondo : (atendido ? _verdeFondo : const Color(0xFFF1F5F9)),
                letra: pendiente ? _ambarLetra : (atendido ? _verdeLetra : const Color(0xFF475569)),
                grande: true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [txt(f, 'cliente'), if (txt(f, 'cedula').isNotEmpty) 'C.I. ${txt(f, 'cedula')}'].where((s) => s.isNotEmpty).join(' · '),
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta),
          ),
          Text(
            [txt(f, 'tienda'), txt(f, 'vehiculo'), txt(f, 'fecha')].where((s) => s.isNotEmpty).join(' · '),
            style: TextStyle(fontSize: 12, color: pal.gris),
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.nocturno ? pal.superficie : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.rayaSuave),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final it in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${aInt(it['cantidad']) > 0 ? '${aInt(it['cantidad'])}× ' : ''}${txt(it, 'nombre')}${txt(it, 'marca').isEmpty ? '' : ' (${txt(it, 'marca')})'}',
                              style: TextStyle(fontSize: 12.5, color: pal.tinta),
                            ),
                          ),
                          if (txt(it, 'subtotal_fmt').isNotEmpty)
                            Text(
                              txt(it, 'subtotal_fmt'),
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: _cifrasTabulares),
                            ),
                        ],
                      ),
                    ),
                  if (txt(f, 'total_fmt').isNotEmpty) ...[
                    Divider(height: 12, color: pal.rayaSuave),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total estimado', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
                        Text(txt(f, 'total_fmt'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: _cifrasTabulares)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (txt(f, 'nota').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Nota: «${txt(f, 'nota')}»', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: pal.tinta2)),
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (waUrl.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => abrirEnlace(context, waUrl.startsWith('http') ? waUrl : 'https://wa.me/$waUrl'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                  icon: Icon(Icons.chat_rounded, size: 17, color: pal.oscuro(_verdeTaller)),
                  label: const Text('WhatsApp'),
                ),
              if (pdfUrl.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => abrirEnlace(context, urlDelSitio(pdfUrl)),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                  label: const Text('PDF'),
                ),
              if (pendiente) ...[
                FilledButton.icon(
                  key: ValueKey('rp_pedido_atender_$id'),
                  onPressed: ocupado ? null : () => alEstado('atendido'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _verdeTaller,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(44, 44),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Atendido'),
                ),
                OutlinedButton.icon(
                  key: ValueKey('rp_pedido_descartar_$id'),
                  onPressed: ocupado ? null : () => alEstado('descartado'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                  icon: Icon(Icons.close_rounded, size: 17, color: pal.oscuro(_rojoLetra)),
                  label: const Text('Descartar'),
                ),
              ] else
                TextButton.icon(
                  key: ValueKey('rp_pedido_pendiente_$id'),
                  onPressed: ocupado ? null : () => alEstado('pendiente'),
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  icon: const Icon(Icons.replay_rounded, size: 17),
                  label: const Text('Volver a pendiente'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// FICHA DEL CLIENTE & PESTAÑA 4: TIENDAS (QR, portales y plantilla)
// ═══════════════════════════════════════════════════════════════════════════

class _ClientePantalla extends StatefulWidget {
  const _ClientePantalla({required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<_ClientePantalla> createState() => _ClientePantallaState();
}

class _ClientePantallaState extends State<_ClientePantalla> {
  Map<String, dynamic>? _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final ruta = '$_base/clientes/${widget.id}';
    setState(() => _error = null);
    if (_c == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _c == null) {
        setState(() => _c = aMapa(cache['cliente']));
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (mounted) setState(() => _c = aMapa(r['cliente']));
    } on ApiError catch (e) {
      if (mounted && _c == null) setState(() => _error = _textoDe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final compra = c == null ? const <String, dynamic>{} : aMapa(c['compra']);
    final compras = c == null ? const <String, dynamic>{} : aMapa(c['compras']);
    final telefono = c == null ? '' : txt(c, 'telefono');
    final whatsapp = c == null ? '' : txt(c, 'whatsapp');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(c == null ? 'Cliente' : txt(c, 'nombre'))),
      body: c == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BloqueCheckin(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Cédula ${txt(c, 'cedula')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                      if (telefono.isNotEmpty) Text(telefono, style: TextStyle(fontSize: 13, color: pal.gris)),
                      if (telefono.isNotEmpty || whatsapp.isNotEmpty) const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (whatsapp.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => abrirEnlace(context, 'https://wa.me/$whatsapp'),
                              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                              icon: Icon(Icons.chat_rounded, size: 17, color: pal.oscuro(_verdeTaller)),
                              label: const Text('WhatsApp'),
                            ),
                          if (telefono.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: () => abrirEnlace(context, 'tel:$telefono'),
                              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                              icon: const Icon(Icons.call_rounded, size: 17),
                              label: const Text('Llamar'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (aInt(compras['total']) > 0)
                  BloqueCheckin(titulo: 'Compras · ${aInt(compras['total'])}', child: ComprasDelCliente(compras: compras, tope: 3))
                else if (compra.isNotEmpty)
                  BloqueCheckin(
                    titulo: 'Lo último que compró · ${txt(compra, 'fecha')}',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final l in aListaDeMapas(compra['lineas']))
                          Text('${txt(l, 'cantidad')} · ${txt(l, 'nombre')}', style: TextStyle(fontSize: 13, color: pal.tinta)),
                        if (aInt(compra['mas']) > 0)
                          Text('y ${aInt(compra['mas'])} más', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ],
                    ),
                  ),
                for (final v in aListaDeMapas(c['vehiculos']))
                  BloqueCheckin(
                    titulo: '${txt(v, 'titulo')} ${aInt(v['anio'])}',
                    lado: Text(
                      txt(aMapa(v['estado']), 'texto'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorDeEstado(txt(aMapa(v['estado']), 'estado'))),
                    ),
                    child: Column(children: [for (final x in aListaDeMapas(v['historial'])) FilaDeVisita(x: x, api: widget.api)]),
                  ),
              ],
            ),
    );
  }
}

class _Tiendas extends StatefulWidget {
  const _Tiendas({super.key, required this.api, this.alAbrirPlantilla});

  final Api api;
  final VoidCallback? alAbrirPlantilla;

  @override
  State<_Tiendas> createState() => _TiendasState();
}

class _TiendasState extends State<_Tiendas> with AutomaticKeepAliveClientMixin {
  List<Map<String, dynamic>>? _tiendas;
  String? _error;
  int _ocupada = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    const ruta = '$_base/tiendas';
    setState(() => _error = null);
    if (_tiendas == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _tiendas == null) {
        setState(() => _tiendas = aListaDeMapas(cache['tiendas']));
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (mounted) setState(() => _tiendas = aListaDeMapas(r['tiendas']));
    } on ApiError catch (e) {
      if (mounted && _tiendas == null) setState(() => _error = _textoDe(e));
    }
  }

  Future<void> _guardar(int id, Map<String, String> campos) async {
    setState(() => _ocupada = id);
    try {
      final r = exigirExito(await widget.api.post('$_base/tiendas/$id', campos));
      if (!mounted) return;
      setState(() {
        _tiendas = aListaDeMapas(r['tiendas']);
        _ocupada = 0;
      });
      if (txt(r, 'aviso').isNotEmpty) avisoCorto(context, txt(r, 'aviso'), mal: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupada = 0);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _telefono(int id, String actual) async {
    final c = TextEditingController(text: actual);
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Teléfono de la tienda'),
        content: TextField(
          controller: c,
          keyboardType: TextInputType.phone,
          maxLength: 30,
          decoration: const InputDecoration(hintText: 'El que ve el cliente en el portal'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Guardar')),
        ],
      ),
    );
    final texto = c.text.trim();
    c.dispose();
    if (si == true && mounted) await _guardar(id, {'telefono': texto});
  }

  Widget _tienda(Map<String, dynamic> t) {
    final id = aInt(t['id']);
    final p = aMapa(t['portal']);
    final ocupada = _ocupada == id;
    if (p.isEmpty) {
      return BloqueCheckin(
        titulo: txt(t, 'nombre'),
        child: FilledButton.icon(
          key: ValueKey('rp_crear_$id'),
          onPressed: ocupada ? null : () => _guardar(id, const {}),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          icon: const Icon(Icons.qr_code_rounded, size: 19),
          label: Text(ocupada ? 'Creando…' : 'Crear portal y QR'),
        ),
      );
    }
    final qr = txt(p, 'qr');
    final activo = aBool(p['activo']);
    return BloqueCheckin(
      titulo: txt(t, 'nombre'),
      lado: Pastilla(
        activo ? 'Abierto' : 'Cerrado',
        fondo: activo ? _verdeFondo : const Color(0xFFF1F5F9),
        letra: activo ? _verdeLetra : const Color(0xFF475569),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: ValueKey('rp_activo_$id'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Portal abierto'),
            subtitle: Text(
              '${aInt(p['escaneos'])} escaneos · ${aInt(p['entradas'])} entradas',
              style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: _cifrasTabulares),
            ),
            value: activo,
            onChanged: ocupada ? null : (v) => _guardar(id, {'activo': v ? '1' : '0'}),
          ),
          if (qr.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: GestureDetector(
                  onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(qr))], titulo: 'QR · ${txt(t, 'nombre')}'),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.borde),
                    ),
                    child: FotoDeRed(urlDelSitio(qr), alto: 148, ancho: 148, fit: BoxFit.contain),
                  ),
                ),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: ocupada ? null : () => _telefono(id, txt(p, 'telefono')),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: const Icon(Icons.phone_outlined, size: 17),
                label: Text(txt(p, 'telefono').isEmpty ? 'Poner teléfono' : txt(p, 'telefono')),
              ),
              OutlinedButton.icon(
                onPressed: () => abrirEnlace(context, txt(p, 'url')),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: const Text('Abrir portal'),
              ),
              OutlinedButton.icon(
                onPressed: () => abrirEnlace(context, urlDelSitio('/chat/mi-panel/revision-gratis/tiendas/$id/cartel')),
                style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                icon: const Icon(Icons.print_outlined, size: 17),
                label: const Text('Cartel'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = _tiendas;
    if (l == null) return CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar);
    return RefreshIndicator(
      onRefresh: _cargar,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 116),
        children: [
          if (widget.alAbrirPlantilla != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Material(
                color: pal.tarjeta,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: pal.borde),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const ValueKey('rp_tiendas_plantilla'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  leading: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _verdeTaller.withValues(alpha: pal.nocturno ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.edit_note_rounded, color: pal.oscuro(_verdeTaller)),
                  ),
                  title: Text('Preguntas de la revisión', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                  subtitle: Text('Personalizar el checklist de puntos por tienda', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  trailing: Icon(Icons.chevron_right_rounded, color: pal.gris),
                  onTap: widget.alAbrirPlantilla,
                ),
              ),
            ),
          for (final t in l) _tienda(t),
        ],
      ),
    );
  }
}
