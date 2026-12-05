import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import 'proceso_devoluciones.dart';
import 'rostro_autoriza.dart';
import 'visor_imagenes.dart';

/// Abre la herramienta «Devolución de factura» para tiendas:
/// - Si [facturaInicialId] viene indicado (desde el botón «Devolver» de una ficha POS), abre directo esa factura.
/// - En caso contrario, abre el listado con búsqueda, filtro de fechas y la pestaña «En proceso».
///
/// Devuelve un mensaje corto si se registró una solicitud (para refrescar el chat y avisar), o `null`.
Future<String?> abrirDevolucionFactura(
  BuildContext context, {
  required Api api,
  int? facturaInicialId,
  Future<QuienAutoriza?> Function(BuildContext context, int facturaId)? identificar,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => facturaInicialId != null && facturaInicialId > 0
          ? DetalleFacturaDevolucionPantalla(
              api: api,
              facturaId: facturaInicialId,
              identificar: identificar,
            )
          : DevolucionFacturaPantalla(
              api: api,
              identificar: identificar,
            ),
    ),
  );
}

class DevolucionFacturaPantalla extends StatefulWidget {
  const DevolucionFacturaPantalla({
    super.key,
    required this.api,
    this.identificar,
  });

  final Api api;
  final Future<QuienAutoriza?> Function(BuildContext context, int facturaId)? identificar;

  @override
  State<DevolucionFacturaPantalla> createState() => _DevolucionFacturaPantallaState();
}

class _DevolucionFacturaPantallaState extends State<DevolucionFacturaPantalla> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _buscarCtrl = TextEditingController();
  Timer? _debounce;

  // Pestaña 1: Facturas
  bool _cargandoFacturas = true;
  String? _errorFacturas;
  String _filtroDias = '30d';
  DateTimeRange? _rangoCustom;
  List<Map<String, dynamic>> _facturas = const [];
  Map<String, dynamic> _permisos = const {};
  Map<String, dynamic> _procesoConteos = const {};

  // Pestaña 2: En proceso
  String _vistaProceso = 'verificar';
  bool _cargandoProceso = false;
  String? _errorProceso;
  List<Map<String, dynamic>> _procesoLista = const [];
  bool _hayMasProceso = false;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && _tabs.index == 1 && _procesoLista.isEmpty && !_cargandoProceso) {
        unawaited(_cargarProceso());
      }
    });
    unawaited(_cargarFacturas());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    _tabs.dispose();
    super.dispose();
  }

  String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Map<String, String> _queryFacturas() {
    final q = <String, String>{};
    final texto = _buscarCtrl.text.trim();
    if (texto.isNotEmpty) q['buscar'] = texto;
    final hoy = DateTime.now();
    if (_filtroDias == 'hoy') {
      final h = _iso(hoy);
      q['desde'] = h;
      q['hasta'] = h;
    } else if (_filtroDias == '7d') {
      q['desde'] = _iso(hoy.subtract(const Duration(days: 7)));
      q['hasta'] = _iso(hoy);
    } else if (_filtroDias == 'rango' && _rangoCustom != null) {
      q['desde'] = _iso(_rangoCustom!.start);
      q['hasta'] = _iso(_rangoCustom!.end);
    }
    return q;
  }

  Future<void> _cargarFacturas() async {
    setState(() {
      _cargandoFacturas = true;
      _errorFacturas = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/devolucion-factura/facturas', query: _queryFacturas()));
      if (!mounted) return;
      final conteos = aMapa(r['proceso_conteos']);
      setState(() {
        _facturas = aListaDeMapas(r['facturas']);
        _permisos = aMapa(r['permisos']);
        _procesoConteos = conteos;
        _cargandoFacturas = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoFacturas = false;
        _errorFacturas = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  Future<void> _cargarProceso({bool mas = false}) async {
    setState(() {
      _cargandoProceso = true;
      _errorProceso = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/devoluciones/datos', query: {
        'vista': _vistaProceso,
        'desde': '${mas ? _procesoLista.length : 0}',
        'periodo': 'todo',
        if (_buscarCtrl.text.trim().isNotEmpty) 'buscar': _buscarCtrl.text.trim(),
      }));
      if (!mounted) return;
      final nuevas = aListaDeMapas(r['devoluciones']);
      setState(() {
        _procesoLista = mas ? [..._procesoLista, ...nuevas] : nuevas;
        _hayMasProceso = aBool(r['hay_mas']);
        final conteos = aMapa(r['conteos']);
        if (conteos.isNotEmpty) _procesoConteos = conteos;
        _cargandoProceso = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoProceso = false;
        _errorProceso = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  Future<void> _elegirRango() async {
    final hoy = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: hoy.subtract(const Duration(days: 365)),
      lastDate: hoy,
      initialDateRange: _rangoCustom,
    );
    if (r == null || !mounted) return;
    setState(() {
      _rangoCustom = r;
      _filtroDias = 'rango';
    });
    await _cargarFacturas();
  }

  void _alBuscarCambio(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      if (_tabs.index == 0) {
        unawaited(_cargarFacturas());
      } else {
        unawaited(_cargarProceso());
      }
    });
  }

  int _totalPendientesProceso() =>
      aInt(_procesoConteos['verificar']) + aInt(_procesoConteos['aprobar']) + aInt(_procesoConteos['procesar']);

  Future<void> _abrirFactura(int id) async {
    final msg = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => DetalleFacturaDevolucionPantalla(
          api: widget.api,
          facturaId: id,
          identificar: widget.identificar,
        ),
      ),
    );
    if (!mounted) return;
    if (msg != null && msg.isNotEmpty) {
      unawaited(_cargarFacturas());
      if (_tabs.index == 1 || _permisos['ve_proceso'] == true) {
        unawaited(_cargarProceso());
      }
      Navigator.of(context).pop(msg);
    }
  }

  Future<void> _abrirDevolucionProceso(Map<String, dynamic> d) async {
    final hecho = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ProcesoDevolucionPantalla(
          api: widget.api,
          devolucion: d,
          maxFotos: 5,
          maxFotosFactura: 3,
        ),
      ),
    );
    if (hecho == true && mounted) {
      unawaited(_cargarProceso());
      unawaited(_cargarFacturas());
    }
  }

  @override
  Widget build(BuildContext context) {
    final veProceso = _permisos['ve_proceso'] == true;
    final pend = _totalPendientesProceso();

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: const Color(0xFFBE123C).withAlpha(22),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.assignment_return_outlined, size: 18, color: Color(0xFFBE123C)),
            ),
            const SizedBox(width: 10),
            const Flexible(child: Text('Devolución de factura', overflow: TextOverflow.ellipsis)),
          ],
        ),
        backgroundColor: pal.pantalla(pal.superficie),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _tabs.index == 0 ? _cargarFacturas : () => _cargarProceso(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(veProceso ? 104 : 56),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: TextField(
                  controller: _buscarCtrl,
                  onChanged: _alBuscarCambio,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Buscar folio, cliente o RIF/CI…',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _buscarCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _buscarCtrl.clear();
                              _alBuscarCambio('');
                            },
                          ),
                    filled: true,
                    fillColor: pal.tarjeta,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                  ),
                ),
              ),
              if (veProceso)
                TabBar(
                  controller: _tabs,
                  tabs: [
                    const Tab(text: 'Facturas'),
                    Tab(text: pend > 0 ? 'En proceso ($pend)' : 'En proceso'),
                  ],
                ),
            ],
          ),
        ),
      ),
      body: veProceso
          ? TabBarView(
              controller: _tabs,
              children: [
                _tabFacturas(),
                _tabEnProceso(),
              ],
            )
          : _tabFacturas(),
    );
  }

  Widget _tabFacturas() {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              _chipFiltro('Últimos 30 días', _filtroDias == '30d', () {
                setState(() => _filtroDias = '30d');
                unawaited(_cargarFacturas());
              }),
              const SizedBox(width: 8),
              _chipFiltro('7 días', _filtroDias == '7d', () {
                setState(() => _filtroDias = '7d');
                unawaited(_cargarFacturas());
              }),
              const SizedBox(width: 8),
              _chipFiltro('Hoy', _filtroDias == 'hoy', () {
                setState(() => _filtroDias = 'hoy');
                unawaited(_cargarFacturas());
              }),
              const SizedBox(width: 8),
              _chipFiltro(
                _filtroDias == 'rango' && _rangoCustom != null
                    ? '${_iso(_rangoCustom!.start)} → ${_iso(_rangoCustom!.end)}'
                    : 'Fechas…',
                _filtroDias == 'rango',
                _elegirRango,
              ),
            ],
          ),
        ),
        Expanded(
          child: _cargandoFacturas
              ? const CargandoFicha()
              : _errorFacturas != null
                  ? CargandoFicha(error: _errorFacturas, alReintentar: _cargarFacturas)
                  : _facturas.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'No hay facturas que coincidan con ese filtro.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: pal.gris, fontSize: 14),
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _cargarFacturas,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                            itemCount: _facturas.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) => _tarjetaFactura(_facturas[i]),
                          ),
                        ),
        ),
      ],
    );
  }

  Widget _chipFiltro(String label, bool activo, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: activo ? FontWeight.w700 : FontWeight.w500)),
      selected: activo,
      onSelected: (_) => onTap(),
    );
  }

  Widget _tarjetaFactura(Map<String, dynamic> f) {
    final id = aInt(f['id']);
    final folio = txt(f, 'folio');
    final preview = aListaDeMapas(f['items_preview']);
    final activa = f['solicitud_activa'] is Map ? aMapa(f['solicitud_activa']) : null;
    final vencida = aBool(f['vencida']);
    final generico = aBool(f['cliente_es_generico']);
    final disp = aNum(f['disponible_total']);
    final puedeDevolver = aBool(f['devolvible']);

    return InkWell(
      onTap: () => _abrirFactura(id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.borde),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(folio, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(width: 8),
                _badge(
                  txt(f, 'estado_pago_label'),
                  txt(f, 'estado_pago') == 'paid' ? const Color(0xFF047857) : const Color(0xFFB45309),
                ),
                if (generico) ...[
                  const SizedBox(width: 6),
                  _badge('Genérico', const Color(0xFFD97706)),
                ],
                const Spacer(),
                Text(usd(f['total']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.person_outline_rounded, size: 15, color: pal.gris),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '${txt(f, 'cliente')}${txt(f, 'cliente_doc').isNotEmpty ? ' · ${txt(f, 'cliente_doc')}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.texto),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 3,
              children: [
                if (txt(f, 'tienda').isNotEmpty) _metaIcon(Icons.storefront_outlined, txt(f, 'tienda')),
                if (txt(f, 'fecha').isNotEmpty) _metaIcon(Icons.schedule_rounded, txt(f, 'fecha')),
                if (txt(f, 'cajero').isNotEmpty) _metaIcon(Icons.badge_outlined, txt(f, 'cajero')),
              ],
            ),
            if (preview.isNotEmpty) ...[
              const SizedBox(height: 9),
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: pal.superficie,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.rayaSuave),
                ),
                child: Column(
                  children: [
                    for (final it in preview.take(3))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2.5),
                        child: Row(
                          children: [
                            _miniaturaProducto(txt(it, 'imagen'), lado: 32),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                txt(it, 'nombre'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.texto),
                              ),
                            ),
                            Text(
                              '×${cantidad(it['cantidad'])}',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 9),
            Row(
              children: [
                if (activa != null)
                  _badge('Dev #${activa['id']} · ${txt(activa, 'status_label')}', const Color(0xFF0369A1))
                else if (vencida)
                  _badge('Vencida (>30 días)', const Color(0xFFDC2626))
                else if (disp <= 0)
                  _badge('Sin unidades', const Color(0xFF64748B))
                else
                  _badge('Disp: ${cantidad(disp)} u', const Color(0xFF047857)),
                const Spacer(),
                Text(
                  puedeDevolver ? 'Devolver / Reembolsar →' : 'Ver detalle →',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: puedeDevolver ? const Color(0xFFBE123C) : pal.azulPrimario,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabEnProceso() {
    const vistas = [
      ('verificar', 'Por verificar'),
      ('aprobar', 'Por aprobar'),
      ('procesar', 'Por procesar'),
      ('hechas', 'Hechas'),
    ];
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              for (final v in vistas) ...[
                ChoiceChip(
                  label: Text('${v.$2} (${aInt(_procesoConteos[v.$1])})'),
                  selected: _vistaProceso == v.$1,
                  onSelected: (_) {
                    setState(() => _vistaProceso = v.$1);
                    unawaited(_cargarProceso());
                  },
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        Expanded(
          child: _cargandoProceso && _procesoLista.isEmpty
              ? const CargandoFicha()
              : _errorProceso != null && _procesoLista.isEmpty
                  ? CargandoFicha(error: _errorProceso, alReintentar: () => _cargarProceso())
                  : _procesoLista.isEmpty
                      ? Center(
                          child: Text(
                            'No hay devoluciones en esta bandeja.',
                            style: TextStyle(color: pal.gris, fontSize: 14),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: () => _cargarProceso(),
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                            itemCount: _procesoLista.length + (_hayMasProceso ? 1 : 0),
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              if (i >= _procesoLista.length) {
                                return TextButton(
                                  onPressed: _cargandoProceso ? null : () => _cargarProceso(mas: true),
                                  child: Text(_cargandoProceso ? 'Cargando…' : 'Ver más'),
                                );
                              }
                              final d = _procesoLista[i];
                              return InkWell(
                                onTap: () => _abrirDevolucionProceso(d),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: pal.tarjeta,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: pal.borde),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text('Dev #${aInt(d['id'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.texto)),
                                          if (txt(d, 'folio').isNotEmpty) ...[
                                            const SizedBox(width: 8),
                                            Text('· ${txt(d, 'folio')}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                                          ],
                                          const Spacer(),
                                          _badge(txt(d, 'estado_label'), const Color(0xFFB45309)),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      if (txt(d, 'cliente').isNotEmpty)
                                        Text(txt(d, 'cliente'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.texto)),
                                      const SizedBox(height: 3),
                                      Text(
                                        [
                                          if (txt(d, 'solicitante').isNotEmpty) 'Pidió ${txt(d, 'solicitante')}',
                                          txt(d, 'hace'),
                                          usd(d['monto']),
                                        ].where((x) => x.isNotEmpty).join(' · '),
                                        style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ],
    );
  }
}

class _BeneficiarioForm {
  _BeneficiarioForm();

  String tipo = 'pago_movil';
  String banco = '';
  final cuentaCtrl = TextEditingController();
  final docCtrl = TextEditingController();
  final titularCtrl = TextEditingController();
  final binanceIdCtrl = TextEditingController();
  final binanceNombreCtrl = TextEditingController();
  final binanceCorreoCtrl = TextEditingController();

  Map<String, dynamic> toJson() => {
        'tipo': tipo,
        'banco': banco,
        'cuenta': cuentaCtrl.text.trim(),
        'documento': docCtrl.text.trim(),
        'titular': titularCtrl.text.trim(),
        'binance_id': binanceIdCtrl.text.trim(),
        'binance_nombre': binanceNombreCtrl.text.trim(),
        'binance_correo': binanceCorreoCtrl.text.trim(),
      };

  void dispose() {
    cuentaCtrl.dispose();
    docCtrl.dispose();
    titularCtrl.dispose();
    binanceIdCtrl.dispose();
    binanceNombreCtrl.dispose();
    binanceCorreoCtrl.dispose();
  }
}

class _RepartoLinea {
  _RepartoLinea({required this.metodo, double monto = 0, this.autoMonto = false})
      : montoCtrl = TextEditingController(text: monto > 0 ? monto.toStringAsFixed(2) : '');

  String metodo;
  bool autoMonto;
  final TextEditingController montoCtrl;
  final _BeneficiarioForm benef = _BeneficiarioForm();

  double get monto => double.tryParse(montoCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;

  void setMonto(double v) {
    montoCtrl.text = v > 0 ? v.toStringAsFixed(2) : '';
  }

  Map<String, dynamic> toJson() => {
        'metodo': metodo,
        'monto': monto,
        'benef': benef.toJson(),
      };

  void dispose() {
    montoCtrl.dispose();
    benef.dispose();
  }
}

/// Vista detallada de una factura para solicitar devolución (anticipo) o reembolso (Administración / Tienda).
class DetalleFacturaDevolucionPantalla extends StatefulWidget {
  const DetalleFacturaDevolucionPantalla({
    super.key,
    required this.api,
    required this.facturaId,
    this.identificar,
  });

  final Api api;
  final int facturaId;
  final Future<QuienAutoriza?> Function(BuildContext context, int facturaId)? identificar;

  @override
  State<DetalleFacturaDevolucionPantalla> createState() => _DetalleFacturaDevolucionPantallaState();
}

class _DetalleFacturaDevolucionPantallaState extends State<DetalleFacturaDevolucionPantalla> {
  static const _motivosRapidos = [
    'Producto equivocado',
    'Defecto de fábrica',
    'Empaque dañado',
    'Cambio de modelo',
    'Cliente desistió',
    'Mala facturación',
  ];

  final _picker = ImagePicker();
  final _motivoCtrl = TextEditingController();
  final _notaCtrl = TextEditingController();

  Map<String, dynamic>? _datos;
  String? _error;
  bool _enviando = false;
  double _progreso = 0;

  String _modo = 'anticipo'; // 'anticipo' | 'reembolso' | 'mala_factura'
  String _tipo = 'contado';
  String? _modalidadReembolso; // 'administracion' | 'tienda'
  final List<_RepartoLinea> _reparto = [];

  bool _verificarEnActo = true;
  final Map<int, int> _cantidades = {};
  final List<File> _fotosMercancia = [];
  final List<File> _fotosFactura = [];
  QuienAutoriza? _rostro;

  @override
  void initState() {
    super.initState();
    unawaited(_cargar());
  }

  @override
  void dispose() {
    _motivoCtrl.dispose();
    _notaCtrl.dispose();
    for (final r in _reparto) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/devolucion-factura/factura/${widget.facturaId}'));
      if (!mounted) return;
      final lineas = aListaDeMapas(r['lineas']);
      final mapCant = <int, int>{};
      for (final l in lineas) {
        final lid = aInt(l['sell_line_id']);
        final disp = aNum(l['disponible']).floor();
        if (lid > 0) mapCant[lid] = disp > 0 ? disp : 0;
      }
      final metodos = aMapa(r['metodos_permitidos']);
      final primerMetodo = metodos.keys.isNotEmpty ? metodos.keys.first : 'transferencia';
      final generico = aBool(r['cliente_es_generico']);
      final puedeReemb = aBool(r['puede_reembolso']);

      for (final rep in _reparto) {
        rep.dispose();
      }
      _reparto.clear();

      setState(() {
        _datos = r;
        _modo = !generico ? 'anticipo' : (puedeReemb ? 'reembolso' : 'mala_factura');
        _tipo = txt(r, 'tipo_sugerido').isNotEmpty ? txt(r, 'tipo_sugerido') : 'contado';
        _modalidadReembolso = null;
        _verificarEnActo = aBool(r['puede_verificar_aqui']);
        _cantidades
          ..clear()
          ..addAll(mapCant);
        _reparto.add(_RepartoLinea(metodo: primerMetodo, autoMonto: true));
      });
      _sincronizarMontoRepartoAuto();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  double _devueltoUsd() {
    final d = _datos;
    if (d == null) return 0;
    var sum = 0.0;
    for (final l in aListaDeMapas(d['lineas'])) {
      final lid = aInt(l['sell_line_id']);
      final q = _cantidades[lid] ?? 0;
      sum += q * aNum(l['precio']);
    }
    final frac = d['fraccion_pagada'] == null ? 1.0 : aNum(d['fraccion_pagada']);
    return ((sum * frac) * 100).round() / 100;
  }

  double _reembolsableUsd() {
    final d = _datos;
    if (d == null) return 0;
    final pend = aNum(d['pendiente']);
    final diff = ((_devueltoUsd() - pend) * 100).round() / 100;
    return diff > 0 ? diff : 0.0;
  }

  void _sincronizarMontoRepartoAuto() {
    if (_reparto.length == 1 && _reparto.first.autoMonto) {
      _reparto.first.setMonto(_reembolsableUsd());
    }
  }

  String _motivoSinTienda(double reembUsd) {
    final d = _datos;
    if (d == null) return '';
    final tasa = aNum(d['tasa_dia']);
    final fisico = aNum(aMapa(d['topes'])['_fisico']);
    if (tasa <= 0) return 'No hay tasa del día cargada para calcular los bolívares en caja.';
    if (fisico <= 0) return 'Esta factura no tuvo pagos en efectivo físico en tienda.';
    if (reembUsd > fisico + 0.01) return 'Supera lo pagado en efectivo físico en la factura (${usd(fisico)}).';
    return '';
  }

  bool _esModoReembolsoConDinero() => _modo == 'reembolso' && _reembolsableUsd() > 0;

  Future<void> _identificar() async {
    if (_enviando) return;
    final propio = widget.identificar;
    final QuienAutoriza? q;
    if (propio != null) {
      q = await propio(context, widget.facturaId);
    } else {
      q = await identificarQuienAutoriza(
        context,
        api: widget.api,
        rutaRostro: '/devolucion-factura/factura/${widget.facturaId}/rostro',
        titulo: 'Verificación facial en tienda',
      );
    }
    if (q == null || !mounted) return;
    setState(() => _rostro = q);
    avisoCorto(context, 'Autoriza ${q.nombre}${q.cargo.isEmpty ? '' : ' (${q.cargo})'}.');
  }

  Future<void> _tomarFoto(ImageSource origen, List<File> fotos, int max) async {
    final libres = max - fotos.length;
    if (libres <= 0) {
      avisoCorto(context, 'Son hasta $max fotos.', mal: true);
      return;
    }
    try {
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
        xs = x == null ? const [] : [x];
      } else {
        xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 72, limit: libres > 1 ? libres : null);
      }
      if (!mounted || xs.isEmpty) return;
      setState(() => fotos.addAll(xs.take(libres).map((x) => File(x.path))));
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    }
  }

  Future<void> _enviar() async {
    final d = _datos;
    if (d == null || _enviando) return;
    final motivo = _motivoCtrl.text.trim();
    if (motivo.isEmpty) {
      avisoCorto(context, 'Indica el motivo de la devolución.', mal: true);
      return;
    }

    final lineas = aListaDeMapas(d['lineas']);
    final linesMap = <String, int>{};
    var totalUnidades = 0;
    for (final l in lineas) {
      final lid = aInt(l['sell_line_id']);
      final cant = _cantidades[lid] ?? 0;
      if (cant > 0) {
        linesMap['$lid'] = cant;
        totalUnidades += cant;
      }
    }
    if (totalUnidades <= 0) {
      avisoCorto(context, 'Elige al menos 1 producto para devolver.', mal: true);
      return;
    }

    final reemb = _reembolsableUsd();
    final esReembolso = _modo == 'reembolso' && reemb > 0;
    final puedeVerificar = aBool(d['puede_verificar_aqui']);
    final rostroOblig = aBool(d['rostro_obligatorio']);
    final verificaEnActo = !esReembolso && puedeVerificar && (rostroOblig || _verificarEnActo);

    if (esReembolso) {
      if (_modalidadReembolso == null) {
        avisoCorto(context, 'Elige quién devuelve el dinero: Por Administración o Por la tienda.', mal: true);
        return;
      }
      if (_modalidadReembolso == 'administracion') {
        final suma = _reparto.fold<double>(0, (acc, r) => acc + r.monto);
        if ((suma - reemb).abs() > 0.05) {
          avisoCorto(context, 'El reparto suma ${usd(suma)} y debe cuadrar con ${usd(reemb)}.', mal: true);
          return;
        }
        for (final f in _reparto) {
          if (f.monto <= 0) {
            avisoCorto(context, 'Cada método del reparto debe tener monto mayor a cero.', mal: true);
            return;
          }
          if (f.metodo == 'transferencia' &&
              (f.benef.banco.isEmpty ||
                  f.benef.cuentaCtrl.text.trim().isEmpty ||
                  f.benef.docCtrl.text.trim().isEmpty ||
                  f.benef.titularCtrl.text.trim().isEmpty)) {
            avisoCorto(context, 'Completa los datos bancarios del beneficiario (banco, cuenta/teléfono, cédula y titular).', mal: true);
            return;
          }
          if (f.metodo == 'binance' &&
              (f.benef.binanceIdCtrl.text.trim().isEmpty ||
                  f.benef.binanceNombreCtrl.text.trim().isEmpty ||
                  f.benef.binanceCorreoCtrl.text.trim().isEmpty)) {
            avisoCorto(context, 'Completa los datos de Binance del beneficiario.', mal: true);
            return;
          }
        }
      }
    } else if (verificaEnActo && _rostro == null) {
      avisoCorto(context, 'Falta la verificación facial (Face ID) para autorizar en tienda.', mal: true);
      return;
    }

    final puedeParcial = aBool(d['puede_parcial']);
    final campos = <String, String>{
      'transaction_id': '${widget.facturaId}',
      'reason': motivo,
      if (_notaCtrl.text.trim().isNotEmpty) 'nota': _notaCtrl.text.trim(),
      'parcial': puedeParcial ? '1' : '0',
      'lines_json': jsonEncode(linesMap),
      if (_modo == 'mala_factura') ...{
        'maneja_anticipo': 'mala_factura',
        'mala_facturacion': '1',
        'tipo': _tipo,
      } else ...{
        'maneja_anticipo': _modo == 'anticipo' ? '1' : '0',
        if (esReembolso) ...{
          'tipo': 'reembolso',
          'modalidad_reembolso': _modalidadReembolso!,
          if (_modalidadReembolso == 'administracion') 'reparto_json': jsonEncode([for (final r in _reparto) r.toJson()]),
        } else
          'tipo': _tipo,
      },
      if (verificaEnActo) 'verificar_en_acto': '1',
      if (verificaEnActo && _rostro != null) 'autoriza_token': _rostro!.token,
    };

    setState(() {
      _enviando = true;
      _progreso = 0;
    });
    try {
      final archivos = [
        for (var i = 0; i < _fotosMercancia.length; i++) (campo: 'soportes[]', archivo: _fotosMercancia[i], nombre: 'mercancia_${i + 1}.jpg', tipo: null),
        for (var i = 0; i < _fotosFactura.length; i++) (campo: 'soportes_factura[]', archivo: _fotosFactura[i], nombre: 'factura_${i + 1}.jpg', tipo: null),
      ];
      final r = exigirExito(await (archivos.isNotEmpty
          ? widget.api.enviarConArchivos(
              '/devolucion-factura/solicitar',
              campos: campos,
              archivos: archivos,
              alProgreso: (p) {
                if (mounted) setState(() => _progreso = p);
              },
            )
          : widget.api.post('/devolucion-factura/solicitar', campos)));
      if (!mounted) return;
      final msg = txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'Solicitud registrada.';
      avisoCorto(context, msg);
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (!mounted) return;
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
      if (e.mensaje.contains('rostro') || e.mensaje.contains('Face ID')) {
        setState(() => _rostro = null);
      }
      setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final factura = aMapa(d?['factura']);
    final folio = txt(factura, 'folio').isEmpty ? 'Factura #${widget.facturaId}' : 'Factura ${txt(factura, 'folio')}';
    final tasa = aNum(d?['tasa_dia']);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text(folio),
        backgroundColor: pal.pantalla(pal.superficie),
        actions: [
          if (tasa > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(child: _badge('BCV ${_fmtBsNum(tasa)} Bs/\$', const Color(0xFF475569))),
            ),
        ],
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : _cuerpo(d, factura),
      bottomNavigationBar: d == null ? null : _pie(d),
    );
  }

  String _fmtBsNum(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

  Widget _cuerpo(Map<String, dynamic> d, Map<String, dynamic> f) {
    final lineas = aListaDeMapas(d['lineas']);
    final solicitudes = aListaDeMapas(d['solicitudes']);
    final vencida = aBool(d['vencida']);
    final generico = aBool(d['cliente_es_generico']);
    final puedeSolicitar = aBool(d['puede_solicitar']);
    final puedeReembolso = aBool(d['puede_reembolso']);
    final puedeParcial = aBool(d['puede_parcial']);
    final puedeVerificar = aBool(d['puede_verificar_aqui']);
    final rostroOblig = aBool(d['rostro_obligatorio']);
    final maxFotos = aInt(d['max_fotos']) > 0 ? aInt(d['max_fotos']) : 5;
    final maxFotosFac = aInt(d['max_fotos_factura']) > 0 ? aInt(d['max_fotos_factura']) : 3;
    final hayDisp = lineas.any((l) => aNum(l['disponible']) > 0);
    final habilitado = !vencida && puedeSolicitar && hayDisp;
    final esReembolsoConDinero = _esModoReembolsoConDinero();
    final verificaEnActo = !esReembolsoConDinero && puedeVerificar && (rostroOblig || _verificarEnActo);

    final totalGastado = aNum(f['cliente_total_gastado']);
    final comprasCount = aInt(f['cliente_compras_count']);
    final devUsd = _devueltoUsd();
    final reembUsd = _reembolsableUsd();
    final pend = aNum(d['pendiente']);
    final tasa = aNum(d['tasa_dia']);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        _bloque(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(txt(f, 'folio').isEmpty ? '#${widget.facturaId}' : txt(f, 'folio'),
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
                  const SizedBox(width: 8),
                  if (txt(f, 'estado_label').isNotEmpty)
                    _badge(txt(f, 'estado_label'), txt(f, 'estado') == 'paid' ? const Color(0xFF047857) : const Color(0xFFB45309)),
                  if (generico) ...[
                    const SizedBox(width: 6),
                    _badge('Cliente genérico', const Color(0xFFD97706)),
                  ],
                  const Spacer(),
                  Text(usd(f['total']), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (txt(f, 'tienda').isNotEmpty) _metaIcon(Icons.storefront_outlined, txt(f, 'tienda')),
                  if (txt(f, 'fecha').isNotEmpty) _metaIcon(Icons.schedule_rounded, txt(f, 'fecha')),
                  if (txt(f, 'cajero').isNotEmpty) _metaIcon(Icons.badge_outlined, 'Facturó: ${txt(f, 'cajero')}'),
                ],
              ),
              Divider(height: 18, color: pal.rayaSuave),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: pal.azulPrimario.withAlpha(20), borderRadius: BorderRadius.circular(9)),
                    child: Icon(Icons.person_outline_rounded, size: 18, color: pal.azulPrimario),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${txt(f, 'cliente').isEmpty ? 'Cliente' : txt(f, 'cliente')}${txt(f, 'cliente_doc').isNotEmpty ? ' · ${txt(f, 'cliente_doc')}' : ''}',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.texto),
                        ),
                        if (txt(f, 'cliente_tel').isNotEmpty)
                          Padding(padding: const EdgeInsets.only(top: 2), child: _metaIcon(Icons.phone_outlined, txt(f, 'cliente_tel'))),
                        if (txt(f, 'cliente_dir').isNotEmpty)
                          Padding(padding: const EdgeInsets.only(top: 2), child: _metaIcon(Icons.place_outlined, txt(f, 'cliente_dir'))),
                        if (totalGastado > 0 || comprasCount > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: _badge(
                              'Total gastado: ${usd(totalGastado)}${comprasCount > 0 ? ' · $comprasCount compra(s)' : ''}',
                              const Color(0xFF0369A1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (vencida)
          _avisoAlerta('Esta factura superó el límite de 30 días desde su vencimiento.')
        else if (!puedeSolicitar)
          _avisoAlerta('Tu usuario no tiene permiso para solicitar devoluciones.')
        else if (!hayDisp)
          _avisoAlerta('No quedan unidades disponibles para devolver en esta factura.'),
        if (solicitudes.isNotEmpty)
          _bloque(
            titulo: 'Solicitudes previas',
            icono: Icons.history_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final s in solicitudes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '#${aInt(s['id'])} · ${txt(s, 'modalidad_reembolso') == 'mala_factura' ? 'Mala facturación · ' : ''}${txt(s, 'status_label')} (${txt(s, 'fecha')}) — ${txt(s, 'reason')}',
                      style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                    ),
                  ),
              ],
            ),
          ),
        _bloque(
          titulo: 'Productos a devolver',
          icono: Icons.inventory_2_outlined,
          extra: habilitado && puedeParcial
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () {
                        setState(() {
                          for (final l in lineas) {
                            _cantidades[aInt(l['sell_line_id'])] = aNum(l['disponible']).floor();
                          }
                          _sincronizarMontoRepartoAuto();
                        });
                      },
                      child: const Text('Todo'),
                    ),
                    TextButton(
                      onPressed: () {
                        setState(() {
                          for (final l in lineas) {
                            _cantidades[aInt(l['sell_line_id'])] = 0;
                          }
                          _sincronizarMontoRepartoAuto();
                        });
                      },
                      child: const Text('Limpiar'),
                    ),
                  ],
                )
              : null,
          child: Column(
            children: [
              for (var i = 0; i < lineas.length; i++) _filaLinea(lineas[i], habilitado && puedeParcial, primera: i == 0),
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: pal.superficie,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.rayaSuave),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        pend > 0
                            ? 'Devuelto ${usd(devUsd)} · Deuda ${usd(pend)} · Reembolsable ${usd(reembUsd)}'
                            : 'Estimado a devolver: ${usd(devUsd)}',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                    if (tasa > 0)
                      Text(
                        'Bs ${_fmtBsNum((_modo == 'reembolso' ? reembUsd : devUsd) * tasa)}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (habilitado) ...[
          _bloque(
            titulo: '¿Qué solicita el cliente? *',
            icono: Icons.account_balance_wallet_outlined,
            child: Column(
              children: [
                _opcionTarjeta(
                  key: const ValueKey('opt_anticipo'),
                  icono: Icons.savings_outlined,
                  titulo: 'Saldo a favor (Anticipo)',
                  descripcion: 'Queda abonado en la cuenta del cliente para próximas compras.',
                  avisoDeshabilitada: generico ? 'No disponible para cliente genérico.' : null,
                  seleccionada: _modo == 'anticipo',
                  habilitada: !generico,
                  colorActivo: pal.azulPrimario,
                  onTap: () => setState(() => _modo = 'anticipo'),
                ),
                if (puedeReembolso) ...[
                  const SizedBox(height: 8),
                  _opcionTarjeta(
                    key: const ValueKey('opt_reembolso'),
                    icono: Icons.payments_outlined,
                    titulo: 'Reembolso de dinero',
                    descripcion: 'Retorna la mercancía y se devuelve el dinero por Administración o caja.',
                    seleccionada: _modo == 'reembolso',
                    habilitada: true,
                    colorActivo: const Color(0xFFBE123C),
                    onTap: () => setState(() {
                      _modo = 'reembolso';
                      _sincronizarMontoRepartoAuto();
                    }),
                  ),
                ],
                const SizedBox(height: 8),
                _opcionTarjeta(
                  key: const ValueKey('opt_mala_factura'),
                  icono: Icons.warning_amber_rounded,
                  titulo: 'Devolución por mala facturación',
                  descripcion: 'Factura mal facturada, doble o con error. Sin datos bancarios ni saldo a favor ni reembolso.',
                  seleccionada: _modo == 'mala_factura',
                  habilitada: true,
                  colorActivo: const Color(0xFFD97706),
                  onTap: () => setState(() => _modo = 'mala_factura'),
                ),
              ],
            ),
          ),
          if (_modo == 'reembolso')
            _bloqueReembolso(d, reembUsd, tasa)
          else ...[
            if (_modo == 'mala_factura')
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 18, color: pal.oscuro(const Color(0xFFB45309))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        aBool(d['es_de_tienda'])
                            ? 'Devolución en tienda por mala facturación: la mercancía la verifica la propia tienda con rostro (no pasa por Predespacho) y no genera saldo a favor ni reembolso.'
                            : 'Devolución por mala facturación: no solicita datos bancarios ni genera saldo a favor ni reembolso. Seguirá el proceso normal de verificación y aprobación.',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF92400E)), height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            _bloque(
              titulo: 'Tipo de solicitud *',
              icono: Icons.tune_rounded,
              subtitulo: 'Según cómo se pagó',
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'contado', label: Text('Contado')),
                  ButtonSegment(value: 'credito', label: Text('Crédito / cambio')),
                ],
                selected: {_tipo},
                onSelectionChanged: (s) => setState(() => _tipo = s.first),
              ),
            ),
          ],
          _bloque(
            titulo: 'Motivo y observación *',
            icono: Icons.edit_note_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in _motivosRapidos)
                      ActionChip(
                        label: Text(m, style: const TextStyle(fontSize: 12)),
                        onPressed: () {
                          final actual = _motivoCtrl.text.trim();
                          _motivoCtrl.text = actual.isEmpty ? m : (actual.contains(m) ? actual : '$actual. $m');
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('motivo_input'),
                  controller: _motivoCtrl,
                  minLines: 2,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Motivo de la devolución *',
                    hintText: 'Ej. Producto dañado, cliente cambió de presentación…',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _notaCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nota adicional (opcional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ],
            ),
          ),
          _bloque(
            titulo: 'Fotos de la mercancía',
            icono: Icons.photo_camera_outlined,
            subtitulo: 'opcional · hasta $maxFotos',
            child: _zonaFotos(_fotosMercancia, maxFotos, 'mercancia'),
          ),
          _bloque(
            titulo: 'Fotos de la factura',
            icono: Icons.receipt_long_outlined,
            subtitulo: 'opcional · hasta $maxFotosFac',
            child: _zonaFotos(_fotosFactura, maxFotosFac, 'factura'),
          ),
          if (!esReembolsoConDinero && puedeVerificar) ...[
            if (!rostroOblig)
              _bloque(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Verificar mercancía en el acto con Face ID', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  value: _verificarEnActo,
                  onChanged: (v) => setState(() => _verificarEnActo = v),
                ),
              ),
            if (verificaEnActo) _bloqueRostro(),
          ],
        ],
      ],
    );
  }

  Widget _bloqueReembolso(Map<String, dynamic> d, double reembUsd, double tasa) {
    if (reembUsd <= 0) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFEFF6FF)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 18, color: pal.oscuro(const Color(0xFF1E40AF))),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Lo devuelto no supera la deuda pendiente de la factura: no hay excedente que reembolsar. Se descontará de la deuda sin saldo a favor.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF1E40AF))),
              ),
            ),
          ],
        ),
      );
    }

    final sinTienda = _motivoSinTienda(reembUsd);
    if (_modalidadReembolso == 'tienda' && sinTienda.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _modalidadReembolso == 'tienda') {
          setState(() => _modalidadReembolso = 'administracion');
        }
      });
    }
    final bsTienda = tasa > 0 ? 'Bs ${_fmtBsNum(reembUsd * tasa)}' : 'Bs';

    return _bloque(
      titulo: '¿Quién devuelve el dinero? *',
      icono: Icons.account_balance_outlined,
      subtitulo: 'A reembolsar: ${usd(reembUsd)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _opcionTarjeta(
            key: const ValueKey('mod_administracion'),
            icono: Icons.account_balance_outlined,
            titulo: 'Por Administración',
            descripcion: 'Administración verifica y paga (transferencia, Pago Móvil, Binance o efectivo). Tu caja no cambia.',
            seleccionada: _modalidadReembolso == 'administracion',
            habilitada: true,
            colorActivo: pal.azulPrimario,
            onTap: () => setState(() {
              _modalidadReembolso = 'administracion';
              _sincronizarMontoRepartoAuto();
            }),
          ),
          const SizedBox(height: 8),
          _opcionTarjeta(
            key: const ValueKey('mod_tienda'),
            icono: Icons.point_of_sale_rounded,
            titulo: 'Por la tienda (caja)',
            descripcion: 'Entregas efectivo ($bsTienda) de tu gaveta cuando Dirección lo autorice. Se resta del cierre de hoy.',
            avisoDeshabilitada: sinTienda.isNotEmpty ? sinTienda : null,
            seleccionada: _modalidadReembolso == 'tienda',
            habilitada: sinTienda.isEmpty,
            colorActivo: const Color(0xFF15803D),
            onTap: () => setState(() => _modalidadReembolso = 'tienda'),
          ),
          if (_modalidadReembolso == 'tienda')
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFFFBEB)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
              ),
              child: Text(
                'Va primero a Dirección. Cuando autorice recibirás un aviso para entregar $bsTienda en efectivo.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF92400E))),
              ),
            ),
          if (_modalidadReembolso == 'administracion') ...[
            const SizedBox(height: 12),
            _editorRepartoAdmin(d, reembUsd, tasa),
          ],
        ],
      ),
    );
  }

  Widget _editorRepartoAdmin(Map<String, dynamic> d, double reembUsd, double tasa) {
    final metodos = aMapa(d['metodos_permitidos']);
    final topes = aMapa(d['topes']);
    final bancos = [for (final b in (d['bancos_beneficiario'] is List ? d['bancos_beneficiario'] as List : const [])) '$b'];
    final enUsd = {for (final m in (d['metodos_en_usd'] is List ? d['metodos_en_usd'] as List : const [])) '$m'};
    final suma = (_reparto.fold<double>(0, (a, r) => a + r.monto) * 100).round() / 100;
    final cuadra = (suma - reembUsd).abs() <= 0.05;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Reparto y beneficiario *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.texto)),
            ),
            _badge(
              'Asignado ${usd(suma)} / ${usd(reembUsd)}',
              cuadra ? const Color(0xFF047857) : const Color(0xFFB45309),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _reparto.length; i++) _tarjetaReparto(i, _reparto[i], metodos, topes, bancos, enUsd, tasa),
        Row(
          children: [
            OutlinedButton.icon(
              key: const ValueKey('reparto_agregar'),
              onPressed: () {
                final resto = ((reembUsd - suma) * 100).round() / 100;
                final firstM = metodos.keys.isNotEmpty ? metodos.keys.first : 'transferencia';
                setState(() => _reparto.add(_RepartoLinea(metodo: firstM, monto: resto > 0 ? resto : 0)));
              },
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Agregar otro pago'),
            ),
            const Spacer(),
            if (!cuadra)
              TextButton(
                onPressed: () {
                  setState(() {
                    if (_reparto.length == 1) {
                      _reparto.first.setMonto(reembUsd);
                    } else {
                      final otros = _reparto.sublist(0, _reparto.length - 1).fold<double>(0, (a, r) => a + r.monto);
                      final diff = ((reembUsd - otros) * 100).round() / 100;
                      _reparto.last.setMonto(diff > 0 ? diff : 0);
                    }
                  });
                },
                child: Text('Cuadrar (${usd(reembUsd)})'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _tarjetaReparto(
    int idx,
    _RepartoLinea fila,
    Map<String, dynamic> metodos,
    Map<String, dynamic> topes,
    List<String> bancos,
    Set<String> enUsd,
    double tasa,
  ) {
    final tope = topes[fila.metodo] == null ? null : aNum(topes[fila.metodo]);
    final muestraBs = tasa > 0 && !enUsd.contains(fila.metodo) && fila.monto > 0;
    final dropdownMetodos = metodos.keys.contains(fila.metodo)
        ? metodos.keys.toList()
        : [fila.metodo, ...metodos.keys];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Pago ${idx + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.texto)),
              if (tope != null) Text(' · Máx ${usd(tope)}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
              const Spacer(),
              if (_reparto.length > 1)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Quitar pago',
                  icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                  onPressed: () {
                    setState(() {
                      final removed = _reparto.removeAt(idx);
                      removed.dispose();
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            value: dropdownMetodos.contains(fila.metodo) ? fila.metodo : null,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Método *',
              isDense: true,
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
            ),
            items: [
              for (final k in dropdownMetodos)
                DropdownMenuItem(
                  value: k,
                  child: Text(
                    '${metodos[k] ?? k}${topes[k] != null ? ' (máx ${usd(topes[k])})' : ''}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => fila.metodo = v);
            },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: fila.montoCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => fila.autoMonto = false),
            decoration: InputDecoration(
              labelText: 'Monto (\$ USD) *',
              prefixText: r'$ ',
              helperText: muestraBs ? '≈ Bs ${_fmtBsNum(fila.monto * tasa)}' : null,
              isDense: true,
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
            ),
          ),
          if (fila.metodo == 'transferencia') ...[
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'pago_movil', label: Text('Pago Móvil')),
                ButtonSegment(value: 'transferencia', label: Text('Transferencia')),
              ],
              selected: {fila.benef.tipo},
              onSelectionChanged: (s) => setState(() => fila.benef.tipo = s.first),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: bancos.contains(fila.benef.banco) ? fila.benef.banco : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Banco *',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
              items: [for (final b in bancos) DropdownMenuItem(value: b, child: Text(b))],
              onChanged: (v) => setState(() => fila.benef.banco = v ?? ''),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: fila.benef.cuentaCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: fila.benef.tipo == 'pago_movil' ? 'Teléfono Pago Móvil *' : 'Número de cuenta *',
                hintText: fila.benef.tipo == 'pago_movil' ? '04141234567' : '0134…',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: fila.benef.docCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Cédula / RIF *',
                hintText: 'V-12345678',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: fila.benef.titularCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Titular de la cuenta *',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
          ] else if (fila.metodo == 'binance') ...[
            const SizedBox(height: 10),
            TextField(
              controller: fila.benef.binanceIdCtrl,
              decoration: InputDecoration(
                labelText: 'Binance ID / Pay ID *',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: fila.benef.binanceNombreCtrl,
              decoration: InputDecoration(
                labelText: 'Nombre en Binance *',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: fila.benef.binanceCorreoCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'Correo de Binance *',
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _opcionTarjeta({
    Key? key,
    required IconData icono,
    required String titulo,
    required String descripcion,
    String? avisoDeshabilitada,
    required bool seleccionada,
    required bool habilitada,
    required Color colorActivo,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: habilitada ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Opacity(
        opacity: habilitada ? 1 : 0.62,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: seleccionada ? colorActivo.withAlpha(14) : pal.superficie,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: seleccionada ? colorActivo : pal.borde, width: seleccionada ? 1.6 : 1),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: seleccionada ? colorActivo.withAlpha(28) : pal.tarjeta,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icono, size: 18, color: seleccionada ? colorActivo : pal.gris),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.texto)),
                    const SizedBox(height: 2),
                    Text(descripcion, style: TextStyle(fontSize: 12, color: pal.gris, height: 1.35)),
                    if (avisoDeshabilitada != null && avisoDeshabilitada.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(avisoDeshabilitada, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB45309)))),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 20,
                height: 20,
                margin: const EdgeInsets.only(top: 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: seleccionada ? colorActivo : Colors.transparent,
                  border: Border.all(color: seleccionada ? colorActivo : pal.borde, width: 2),
                ),
                child: seleccionada ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filaLinea(Map<String, dynamic> l, bool editable, {required bool primera}) {
    final lid = aInt(l['sell_line_id']);
    final disp = aNum(l['disponible']).floor();
    final sel = _cantidades[lid] ?? 0;

    return Container(
      padding: EdgeInsets.only(top: primera ? 0 : 10, bottom: 10),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.rayaSuave))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _miniaturaProducto(txt(l, 'imagen'), lado: 46),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(l, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.texto)),
                if (txt(l, 'variante').isNotEmpty) Text(txt(l, 'variante'), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                Text(
                  '${txt(l, 'sku').isNotEmpty ? '${txt(l, 'sku')} · ' : ''}${usd(l['precio'])} · Disp: ${cantidad(l['disponible'])}',
                  style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          if (editable && disp > 0)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: sel > 0
                      ? () => setState(() {
                            _cantidades[lid] = sel - 1;
                            _sincronizarMontoRepartoAuto();
                          })
                      : null,
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                SizedBox(
                  width: 26,
                  child: Text('$sel', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: sel < disp
                      ? () => setState(() {
                            _cantidades[lid] = sel + 1;
                            _sincronizarMontoRepartoAuto();
                          })
                      : null,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ],
            )
          else
            _badge('×${cantidad(l['disponible'])}', const Color(0xFF475569)),
        ],
      ),
    );
  }

  Widget _zonaFotos(List<File> fotos, int max, String clave) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fotos.isNotEmpty) ...[
          SizedBox(
            height: 84,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (var i = 0; i < fotos.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Stack(
                      children: [
                        GestureDetector(
                          onTap: () => verImagenes(context, [for (final f in fotos) FileImage(f)], inicial: i),
                          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(fotos[i], width: 78, height: 78, fit: BoxFit.cover)),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: GestureDetector(
                            onTap: _enviando ? null : () => setState(() => fotos.removeAt(i)),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
                              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: ValueKey('cam_$clave'),
                onPressed: _enviando ? null : () => _tomarFoto(ImageSource.camera, fotos, max),
                icon: const Icon(Icons.camera_alt_outlined, size: 18),
                label: const Text('Cámara'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: ValueKey('gal_$clave'),
                onPressed: _enviando ? null : () => _tomarFoto(ImageSource.gallery, fotos, max),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Galería'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _bloqueRostro() {
    final q = _rostro;
    return _bloque(
      titulo: 'Verificación facial en tienda',
      icono: Icons.face_retouching_natural_rounded,
      subtitulo: 'obligatorio',
      child: q == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'La persona de tienda que recibe la mercancía debe identificarse frente a la cámara (Face ID).',
                  style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.4),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const ValueKey('rostro_factura'),
                  onPressed: _enviando ? null : _identificar,
                  icon: const Icon(Icons.face_retouching_natural_rounded),
                  label: const Text('Identificar con el rostro (Face ID)', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (q.foto != null && q.foto!.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(q.foto!, width: 64, height: 64, fit: BoxFit.cover),
                      )
                    else
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFD1FAE5)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.verified_user_rounded, color: pal.oscuro(const Color(0xFF047857)), size: 32),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(q.nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.texto)),
                          if (q.cargo.isNotEmpty) Text(q.cargo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                          Text('Rostro verificado', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF047857)))),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _enviando ? null : _identificar,
                  child: const Text('Tomar otra vez'),
                ),
              ],
            ),
    );
  }

  Widget _pie(Map<String, dynamic> d) {
    final vencida = aBool(d['vencida']);
    final puedeSolicitar = aBool(d['puede_solicitar']);
    final lineas = aListaDeMapas(d['lineas']);
    final hayDisp = lineas.any((l) => aNum(l['disponible']) > 0);
    final habilitado = !vencida && puedeSolicitar && hayDisp;
    if (!habilitado) return const SizedBox.shrink();

    final devUsd = _devueltoUsd();
    final reembUsd = _reembolsableUsd();
    final esReembolso = _modo == 'reembolso' && reembUsd > 0;
    final verificaEnActo = !esReembolso && aBool(d['puede_verificar_aqui']) && (aBool(d['rostro_obligatorio']) || _verificarEnActo);
    final montoMostrar = _modo == 'reembolso' ? reembUsd : devUsd;

    final subtitulo = _modo == 'anticipo'
        ? 'Saldo a favor (${_tipo == 'credito' ? 'Crédito' : 'Contado'})'
        : (_modo == 'mala_factura'
            ? 'Devolución por mala facturación (verificación y aprobación)'
            : (reembUsd <= 0
                ? 'Descuenta de deuda pendiente'
                : (_modalidadReembolso == 'tienda'
                    ? 'Reembolso por tienda (Dirección)'
                    : (_modalidadReembolso == 'administracion' ? 'Reembolso por Administración' : 'Elige Administración o caja'))));

    final btnLabel = _enviando
        ? 'Enviando…'
        : (esReembolso
            ? 'Solicitar reembolso'
            : (verificaEnActo ? 'Solicitar y verificar' : 'Solicitar devolución'));

    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_enviando && _progreso > 0 && _progreso < 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: LinearProgressIndicator(value: _progreso),
                ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(usd(montoMostrar), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()])),
                        Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    key: const ValueKey('enviar_devolucion'),
                    onPressed: _enviando ? null : _enviar,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFBE123C),
                      minimumSize: const Size(156, 46),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    child: Text(btnLabel, style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bloque({String? titulo, IconData? icono, String? subtitulo, Widget? extra, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titulo != null) ...[
            Row(
              children: [
                if (icono != null) ...[
                  Icon(icono, size: 17, color: pal.azulPrimario),
                  const SizedBox(width: 6),
                ],
                Expanded(child: Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.texto))),
                if (subtitulo != null) Text(subtitulo, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                if (extra != null) extra,
              ],
            ),
            const SizedBox(height: 10),
          ],
          child,
        ],
      ),
    );
  }

  Widget _avisoAlerta(String texto) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFEF2F2)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
      ),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C)))),
    );
  }
}

Widget _metaIcon(IconData icono, String texto) {
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icono, size: 13.5, color: pal.gris),
      const SizedBox(width: 4),
      Flexible(child: Text(texto, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris))),
    ],
  );
}

Widget _miniaturaProducto(String imgRelativa, {double lado = 36}) {
  final url = imgRelativa.trim().isEmpty ? '' : urlDelSitio(imgRelativa.trim());
  if (url.isEmpty) {
    return Container(
      width: lado,
      height: lado,
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.borde),
      ),
      child: Icon(Icons.inventory_2_outlined, size: lado * 0.5, color: pal.gris),
    );
  }
  return ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: FotoDeRed(url, ancho: lado, alto: lado, fit: BoxFit.cover),
  );
}

Widget _badge(String texto, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withAlpha(24),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: color.withAlpha(70)),
    ),
    child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
  );
}
