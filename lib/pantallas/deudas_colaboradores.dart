import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show usd, bolivares;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/ficha_comun.dart' show avisoCorto, txt;
import 'deudas_colaboradores_form.dart';

/// Mosaico de «Deudas de colaboradores» en Mi panel: usa el resumen inicial si llegó en `/mi-panel/datos`
/// y consulta `/mi-panel/deudas-colaboradores/resumen` como respaldo cuando falta.
class BotonDeudasColaboradoresPanel extends StatefulWidget {
  const BotonDeudasColaboradoresPanel({
    super.key,
    required this.api,
    required this.vez,
    required this.alTocar,
    this.resumenInicial,
  });

  final Api api;
  final Object vez;
  final VoidCallback alTocar;
  final Map<String, dynamic>? resumenInicial;

  @override
  State<BotonDeudasColaboradoresPanel> createState() => _BotonDeudasColaboradoresPanelState();
}

class _BotonDeudasColaboradoresPanelState extends State<BotonDeudasColaboradoresPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _resumen = widget.resumenInicial;
    if (_resumen == null) _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonDeudasColaboradoresPanel old) {
    super.didUpdateWidget(old);
    if (widget.resumenInicial != null && widget.resumenInicial != old.resumenInicial) {
      _resumen = widget.resumenInicial;
    } else if (old.vez != widget.vez && widget.resumenInicial == null) {
      _pedir();
    }
  }

  Future<void> _pedir() async {
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/deudas-colaboradores/resumen'));
      if (mounted) setState(() => _resumen = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final conDeuda = aInt(_resumen?['con_deuda']);
    final saldoTxt = txt(_resumen ?? const {}, 'saldo_pendiente_txt');
    final subtitulo = _resumen == null
        ? 'CxP · Libro mayor'
        : (conDeuda > 0 ? '${saldoTxt.isNotEmpty ? saldoTxt : usd(_resumen?['saldo_pendiente'])} pendiente' : 'Todo saldado');

    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pal.borde, width: 1.5),
      ),
      child: InkWell(
        key: const ValueKey('mi_panel_deudas_colaboradores'),
        borderRadius: BorderRadius.circular(14),
        onTap: widget.alTocar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFFEF3C7)),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Text('🧾', style: TextStyle(fontSize: 20)),
                  ),
                  if (_resumen != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: conDeuda > 0 ? pal.claro(const Color(0xFFFEF3C7)) : pal.claro(const Color(0xFFDCFCE7)),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$conDeuda',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: conDeuda > 0 ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Deudas de colaboradores',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
              ),
              const SizedBox(height: 3),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: conDeuda > 0 ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pantalla nativa de «Mi panel › Deudas de colaboradores» (estilo Apple HIG).
class DeudasColaboradoresPantalla extends StatefulWidget {
  const DeudasColaboradoresPantalla({
    super.key,
    required this.api,
    this.colaboradorInicial = 0,
  });

  final Api api;

  /// Si > 0, abre automáticamente el bottom sheet de Estado de cuenta de ese colaborador al cargar.
  final int colaboradorInicial;

  @override
  State<DeudasColaboradoresPantalla> createState() => _DeudasColaboradoresPantallaState();
}

class _DeudasColaboradoresPantallaState extends State<DeudasColaboradoresPantalla> {
  static const _ambar = Color(0xFFD97706);
  static const _ambarFuerte = Color(0xFFB45309);
  static const _verde = Color(0xFF16A34A);
  static const _verdeFuerte = Color(0xFF15803D);

  Map<String, dynamic>? _datos;
  String? _error;
  bool _cargando = true;

  int _tab = 0; // 0 = Colaboradores, 1 = Recientes
  String _filtroEstado = 'con_deuda'; // con_deuda | todos | al_dia
  String _filtroTipo = '';
  final _buscarCtrl = TextEditingController();
  String _buscar = '';
  bool _abrioInicial = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  bool get _puedeCrear => _datos?['puede_crear'] == true;
  double get _tasaBcv => aNum(_datos?['tasa_bcv']).toDouble();
  Map<String, dynamic> get _kpis => aMapa(_datos?['kpis']);
  List<Map<String, dynamic>> get _tipos => aListaDeMapas(_datos?['tipos_deuda']);
  List<Map<String, dynamic>> get _colaboradores => aListaDeMapas(_datos?['colaboradores']);
  List<Map<String, dynamic>> get _recientes => aListaDeMapas(_datos?['recientes']);

  Future<void> _cargar() async {
    if (_datos == null) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    }
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/deudas-colaboradores/datos'));
      if (!mounted) return;
      setState(() {
        _datos = r;
        _cargando = false;
        _error = null;
      });
      if (!_abrioInicial && widget.colaboradorInicial > 0) {
        _abrioInicial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _abrirEstadoDeCuenta(widget.colaboradorInicial);
        });
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_datos == null) {
        setState(() {
          _error = e.mensaje;
          _cargando = false;
        });
      } else {
        avisoCorto(context, e.mensaje, mal: true);
      }
    }
  }

  Future<void> _abrirFormulario({String operacion = 'credito', int colaboradorId = 0}) async {
    final msg = await abrirNuevoMovimientoDeuda(
      context,
      api: widget.api,
      operacionInicial: operacion,
      colaboradorInicial: colaboradorId,
      colaboradoresIniciales: _colaboradores,
      tiposIniciales: _tipos,
      tasaInicial: _tasaBcv,
      alCrearTipo: (nuevo) {
        if (!mounted || _datos == null) return;
        setState(() {
          _datos = {
            ..._datos!,
            'tipos_deuda': [..._tipos, nuevo],
          };
        });
      },
    );
    if (msg != null && mounted) {
      avisoCorto(context, msg);
      await _cargar();
    }
  }

  Future<void> _abrirEstadoDeCuenta(int colaboradorId) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.fondo,
      builder: (ctx) => _HojaEstadoCuenta(
        api: widget.api,
        colaboradorId: colaboradorId,
        puedeCrear: _puedeCrear,
        alNuevoMovimiento: (op) async {
          Navigator.of(ctx).pop();
          await _abrirFormulario(operacion: op, colaboradorId: colaboradorId);
        },
      ),
    );
  }

  List<Map<String, dynamic>> get _colaboradoresFiltrados {
    final q = _buscar.trim().toLowerCase();
    return _colaboradores.where((c) {
      final conDeuda = aBool(c['con_deuda']) || aNum(c['saldo_usd']) > 0.01;
      if (_filtroEstado == 'con_deuda' && !conDeuda) return false;
      if (_filtroEstado == 'al_dia' && conDeuda) return false;
      if (_filtroTipo.isNotEmpty) {
        final tiposCol = (c['tipos_activos'] is List)
            ? (c['tipos_activos'] as List).map((e) => aTexto(e).trim().toLowerCase()).toList()
            : const <String>[];
        if (!tiposCol.contains(_filtroTipo.toLowerCase())) return false;
      }
      if (q.isNotEmpty) {
        final pajar = '${txt(c, 'nombre')} ${txt(c, 'cedula')} ${txt(c, 'cargo')}'.toLowerCase();
        if (!pajar.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final conDeudaCount = aInt(_kpis['con_deuda']);
    final saldadosCount = aInt(_kpis['saldados']);
    final totalCount = aInt(_kpis['total_colaboradores']);
    final saldoPendienteUsd = aNum(_kpis['saldo_pendiente_usd']);
    final saldoPendienteBs = aNum(_kpis['saldo_pendiente_bs']);
    final creditosMes = aNum(_kpis['creditos_mes_usd']);
    final debitosMes = aNum(_kpis['debitos_mes_usd']);
    final filtrados = _colaboradoresFiltrados;

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Deudas de colaboradores', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text('CxP · Libro mayor al día', style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w500)),
          ],
        ),
        actions: [
          if (_puedeCrear)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: FilledButton.tonal(
                key: const ValueKey('dc_btn_nuevo_top'),
                onPressed: () => _abrirFormulario(operacion: 'credito'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                child: const Text('+ Movimiento', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)))),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _cargar,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(14, 12, 14, _puedeCrear ? 96 : 28),
                    children: [
                      // Hero KPI Card
                      Container(
                        key: const ValueKey('dc_hero_card'),
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                        decoration: BoxDecoration(
                          color: pal.tarjeta,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: pal.borde),
                          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 16, offset: Offset(0, 4))],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Saldo pendiente total', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.gris)),
                                      const SizedBox(height: 4),
                                      Text(
                                        usd(saldoPendienteUsd),
                                        style: TextStyle(
                                          fontSize: 32,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.8,
                                          color: pal.tinta,
                                          height: 1.1,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        bolivares(saldoPendienteBs),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: pal.gris,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: pal.superficie,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: pal.borde),
                                  ),
                                  child: Text(
                                    'BCV ${usd(_tasaBcv).replaceFirst('\$', '')}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: pal.gris,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Divider(height: 24, color: pal.rayaSuave),
                            Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: pal.superficie,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Con deuda activa', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                        const SizedBox(height: 2),
                                        Text(
                                          '$conDeudaCount',
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w800,
                                            color: pal.oscuro(_ambarFuerte),
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                        Text(
                                          '$saldadosCount al día',
                                          style: TextStyle(fontSize: 11, color: pal.gris2),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: pal.superficie,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Cargos del mes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
                                        const SizedBox(height: 2),
                                        Text(
                                          '+${usd(creditosMes)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                            color: pal.tinta,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                        Text(
                                          'Abonos ${usd(debitosMes)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: pal.oscuro(_verdeFuerte),
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Control segmentado iOS: Colaboradores | Recientes
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: pal.borde.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _BotonSegmento(
                                key: const ValueKey('dc_tab_colaboradores'),
                                texto: 'Colaboradores',
                                activo: _tab == 0,
                                alTocar: () => setState(() => _tab = 0),
                              ),
                            ),
                            Expanded(
                              child: _BotonSegmento(
                                key: const ValueKey('dc_tab_recientes'),
                                texto: 'Recientes',
                                activo: _tab == 1,
                                alTocar: () => setState(() => _tab = 1),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_tab == 0) ...[
                        // Buscador
                        TextField(
                          key: const ValueKey('dc_buscar_input'),
                          controller: _buscarCtrl,
                          onChanged: (v) => setState(() => _buscar = v),
                          decoration: InputDecoration(
                            hintText: 'Buscar por nombre, cédula o cargo…',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
                            suffixIcon: _buscar.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () {
                                      _buscarCtrl.clear();
                                      setState(() => _buscar = '');
                                    },
                                  )
                                : null,
                            isDense: true,
                            filled: true,
                            fillColor: pal.tarjeta,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Chips de filtro: Con deuda, Todos, Al día + tipos_deuda dinámicos
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _PillFiltro(
                                key: const ValueKey('dc_filtro_con_deuda'),
                                texto: 'Con deuda',
                                conteo: conDeudaCount,
                                activo: _filtroEstado == 'con_deuda' && _filtroTipo.isEmpty,
                                alTocar: () => setState(() {
                                  _filtroEstado = 'con_deuda';
                                  _filtroTipo = '';
                                }),
                              ),
                              const SizedBox(width: 7),
                              _PillFiltro(
                                key: const ValueKey('dc_filtro_todos'),
                                texto: 'Todos',
                                conteo: totalCount,
                                activo: _filtroEstado == 'todos' && _filtroTipo.isEmpty,
                                alTocar: () => setState(() {
                                  _filtroEstado = 'todos';
                                  _filtroTipo = '';
                                }),
                              ),
                              const SizedBox(width: 7),
                              _PillFiltro(
                                key: const ValueKey('dc_filtro_al_dia'),
                                texto: 'Al día',
                                conteo: saldadosCount,
                                activo: _filtroEstado == 'al_dia' && _filtroTipo.isEmpty,
                                alTocar: () => setState(() {
                                  _filtroEstado = 'al_dia';
                                  _filtroTipo = '';
                                }),
                              ),
                              for (final t in _tipos) ...[
                                const SizedBox(width: 7),
                                _PillFiltro(
                                  texto: txt(t, 'nombre'),
                                  activo: _filtroTipo == txt(t, 'nombre'),
                                  alTocar: () => setState(() {
                                    final nom = txt(t, 'nombre');
                                    if (_filtroTipo == nom) {
                                      _filtroTipo = '';
                                    } else {
                                      _filtroTipo = nom;
                                      _filtroEstado = 'con_deuda';
                                    }
                                  }),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'COLABORADORES',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: pal.gris),
                              ),
                              Text(
                                '${filtrados.length}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.gris,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),

                        if (filtrados.isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                            decoration: BoxDecoration(
                              color: pal.tarjeta,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: pal.borde),
                            ),
                            alignment: Alignment.center,
                            child: Text('No hay colaboradores con este filtro.', style: TextStyle(color: pal.gris)),
                          )
                        else
                          Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: pal.tarjeta,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: pal.borde),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < filtrados.length; i++)
                                  _FilaColaboradorDeuda(
                                    api: widget.api,
                                    colab: filtrados[i],
                                    mostrarSeparador: i < filtrados.length - 1,
                                    alTocar: () => _abrirEstadoDeCuenta(aInt(filtrados[i]['id'])),
                                  ),
                              ],
                            ),
                          ),
                      ] else ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'ÚLTIMOS MOVIMIENTOS',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: pal.gris),
                              ),
                              Text(
                                '${_recientes.length}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: pal.gris,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_recientes.isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                            decoration: BoxDecoration(
                              color: pal.tarjeta,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: pal.borde),
                            ),
                            alignment: Alignment.center,
                            child: Text('Todavía no hay movimientos registrados.', style: TextStyle(color: pal.gris)),
                          )
                        else
                          Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: pal.tarjeta,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: pal.borde),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < _recientes.length; i++)
                                  _FilaMovimientoReciente(
                                    mov: _recientes[i],
                                    mostrarSeparador: i < _recientes.length - 1,
                                    alTocar: () => _abrirEstadoDeCuenta(aInt(_recientes[i]['colaborador_id'])),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
      bottomNavigationBar: _puedeCrear
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(
                  color: pal.tarjeta.withValues(alpha: 0.96),
                  border: Border(top: BorderSide(color: pal.borde)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('dc_fab_credito'),
                        onPressed: () => _abrirFormulario(operacion: 'credito'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _ambar,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('↑ Sumar deuda', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('dc_fab_debito'),
                        onPressed: () => _abrirFormulario(operacion: 'debito'),
                        style: FilledButton.styleFrom(
                          backgroundColor: _verde,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('↓ Registrar pago', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }
}

class _BotonSegmento extends StatelessWidget {
  const _BotonSegmento({super.key, required this.texto, required this.activo, required this.alTocar});

  final String texto;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: alTocar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? pal.tarjeta : Colors.transparent,
          borderRadius: BorderRadius.circular(9.5),
          boxShadow: activo ? const [BoxShadow(color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 1))] : null,
        ),
        child: Text(
          texto,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: activo ? pal.tinta : pal.gris,
          ),
        ),
      ),
    );
  }
}

class _PillFiltro extends StatelessWidget {
  const _PillFiltro({super.key, required this.texto, this.conteo, required this.activo, required this.alTocar});

  final String texto;
  final int? conteo;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: alTocar,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: activo ? pal.tinta : pal.tarjeta,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: activo ? pal.tinta : pal.borde),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              texto,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: activo ? pal.tarjeta : pal.gris,
              ),
            ),
            if (conteo != null) ...[
              const SizedBox(width: 5),
              Text(
                '$conteo',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: (activo ? pal.tarjeta : pal.gris).withValues(alpha: 0.8),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FilaColaboradorDeuda extends StatelessWidget {
  const _FilaColaboradorDeuda({
    required this.api,
    required this.colab,
    required this.mostrarSeparador,
    required this.alTocar,
  });

  final Api api;
  final Map<String, dynamic> colab;
  final bool mostrarSeparador;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final saldoUsd = aNum(colab['saldo_usd']).toDouble();
    final saldoBs = aNum(colab['saldo_bs']).toDouble();
    final debe = aBool(colab['con_deuda']) || saldoUsd > 0.01;
    final sub = [
      if (txt(colab, 'cargo').isNotEmpty) txt(colab, 'cargo'),
      if (txt(colab, 'cedula').isNotEmpty) 'CI ${txt(colab, 'cedula')}',
    ].join(' · ');
    final tiposActivos = (colab['tipos_activos'] is List)
        ? (colab['tipos_activos'] as List).map((e) => aTexto(e).trim()).where((s) => s.isNotEmpty).toList()
        : const <String>[];

    return InkWell(
      onTap: alTocar,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: mostrarSeparador
            ? BoxDecoration(border: Border(bottom: BorderSide(color: pal.rayaSuave)))
            : null,
        child: Row(
          children: [
            CaraColaborador(
              api: api,
              foto: txt(colab, 'foto'),
              nombre: txt(colab, 'nombre'),
              lado: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txt(colab, 'nombre'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta),
                  ),
                  if (sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ],
                  if (tiposActivos.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final t in tiposActivos)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: pal.claro(const Color(0xFFFFFBEB)),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
                            ),
                            child: Text(
                              t,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: pal.oscuro(const Color(0xFFB45309)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  debe ? usd(saldoUsd) : '✓ Al día',
                  style: TextStyle(
                    fontSize: debe ? 15.5 : 13,
                    fontWeight: FontWeight.w800,
                    color: debe ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (debe && saldoBs > 0)
                  Text(
                    bolivares(saldoBs),
                    style: TextStyle(
                      fontSize: 11,
                      color: pal.gris2,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris2),
          ],
        ),
      ),
    );
  }
}

class _FilaMovimientoReciente extends StatelessWidget {
  const _FilaMovimientoReciente({
    required this.mov,
    required this.mostrarSeparador,
    required this.alTocar,
  });

  final Map<String, dynamic> mov;
  final bool mostrarSeparador;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final esCred = txt(mov, 'tipo') == 'credito';
    final montoUsd = aNum(mov['monto_usd']).toDouble();
    final montoBs = aNum(mov['monto_bs']).toDouble();

    return InkWell(
      onTap: alTocar,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: mostrarSeparador
            ? BoxDecoration(border: Border(bottom: BorderSide(color: pal.rayaSuave)))
            : null,
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: esCred ? pal.claro(const Color(0xFFFEF3C7)) : pal.claro(const Color(0xFFDCFCE7)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                esCred ? '↑' : '↓',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: esCred ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txt(mov, 'colaborador_nombre'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                  ),
                  Text(
                    txt(mov, 'concepto'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: pal.gris),
                  ),
                  Text(
                    [txt(mov, 'tipo_deuda_nombre'), txt(mov, 'fecha_corta')].where((s) => s.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: pal.gris2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${esCred ? '+' : '-'}${usd(montoUsd)}',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: esCred ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (montoBs > 0)
                  Text(
                    bolivares(montoBs),
                    style: TextStyle(fontSize: 11, color: pal.gris2, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HojaEstadoCuenta extends StatefulWidget {
  const _HojaEstadoCuenta({
    required this.api,
    required this.colaboradorId,
    required this.puedeCrear,
    required this.alNuevoMovimiento,
  });

  final Api api;
  final int colaboradorId;
  final bool puedeCrear;
  final Future<void> Function(String operacion) alNuevoMovimiento;

  @override
  State<_HojaEstadoCuenta> createState() => _HojaEstadoCuentaState();
}

class _HojaEstadoCuentaState extends State<_HojaEstadoCuenta> {
  Map<String, dynamic>? _datos;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/deudas-colaboradores/colaborador/${widget.colaboradorId}'));
      if (mounted) setState(() => _datos = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colab = aMapa(_datos?['colaborador']);
    final movs = aListaDeMapas(_datos?['movimientos']);
    final saldoUsd = aNum(colab['saldo_usd']).toDouble();
    final saldoBs = aNum(colab['saldo_bs']).toDouble();
    final cuota = aNum(colab['cuota_sugerida']).toDouble();
    final debe = saldoUsd > 0.01;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: SafeArea(
        top: false,
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C)))),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
                  ],
                ),
              )
            : _datos == null
                ? const SizedBox(height: 220, child: Center(child: CircularProgressIndicator()))
                : ListView(
                    key: const ValueKey('dc_hoja_estado_cuenta'),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    children: [
                      // Cabecera del colaborador
                      Row(
                        children: [
                          CaraColaborador(api: widget.api, foto: txt(colab, 'foto'), nombre: txt(colab, 'nombre'), lado: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  txt(colab, 'nombre'),
                                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta),
                                ),
                                Text(
                                  [if (txt(colab, 'cargo').isNotEmpty) txt(colab, 'cargo'), if (txt(colab, 'cedula').isNotEmpty) 'CI ${txt(colab, 'cedula')}'].join(' · '),
                                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Tarjeta de saldo actual + cuota sugerida
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: pal.tarjeta,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: pal.borde),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('Saldo actual', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                                      const SizedBox(height: 2),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          debe ? usd(saldoUsd) : '✓ Al día (\$0,00)',
                                          style: TextStyle(
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800,
                                            color: debe ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                      if (debe && saldoBs > 0)
                                        Text(
                                          bolivares(saldoBs),
                                          style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                                        ),
                                    ],
                                  ),
                                ),
                                if (cuota > 0 && debe) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: pal.superficie,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: pal.borde),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text('Cuota sugerida', style: TextStyle(fontSize: 10.5, color: pal.gris)),
                                        Text(
                                          usd(cuota),
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: pal.tinta,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (widget.puedeCrear) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: FilledButton(
                                      key: const ValueKey('dc_det_btn_credito'),
                                      onPressed: () => widget.alNuevoMovimiento('credito'),
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFD97706),
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(0, 42),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      child: const Text('↑ Sumar deuda', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: FilledButton(
                                      key: const ValueKey('dc_det_btn_debito'),
                                      onPressed: debe ? () => widget.alNuevoMovimiento('debito') : null,
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFF16A34A),
                                        foregroundColor: Colors.white,
                                        minimumSize: const Size(0, 42),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      child: const Text('↓ Registrar pago', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      Text(
                        'HISTORIAL DE MOVIMIENTOS (${movs.length})',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: pal.gris),
                      ),
                      const SizedBox(height: 8),
                      if (movs.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: pal.tarjeta,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pal.borde),
                          ),
                          alignment: Alignment.center,
                          child: Text('Sin movimientos registrados.', style: TextStyle(color: pal.gris)),
                        )
                      else
                        for (final m in movs) _TarjetaMovimientoDetalle(m: m),
                    ],
                  ),
      ),
    );
  }
}

class _TarjetaMovimientoDetalle extends StatelessWidget {
  const _TarjetaMovimientoDetalle({required this.m});

  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    final esCred = txt(m, 'tipo') == 'credito';
    final montoUsd = aNum(m['monto_usd']).toDouble();
    final montoBs = aNum(m['monto_bs']).toDouble();
    final saldoDespues = aNum(m['saldo_despues']).toDouble();
    final saldado = saldoDespues <= 0.01;
    final extras = [
      if (txt(m, 'referencia').isNotEmpty) 'Ref: ${txt(m, 'referencia')}',
      if (txt(m, 'observacion').isNotEmpty) txt(m, 'observacion'),
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: esCred ? pal.claro(const Color(0xFFFEF3C7)) : pal.claro(const Color(0xFFDCFCE7)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  esCred ? '↑' : '↓',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: esCred ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(m, 'concepto'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                    const SizedBox(height: 2),
                    Text(
                      [txt(m, 'tipo_deuda_nombre'), txt(m, 'fecha_corta'), txt(m, 'origen_label')].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                    ),
                    if (extras.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(extras, style: TextStyle(fontSize: 11.5, color: pal.gris2)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${esCred ? '+' : '-'}${usd(montoUsd)}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: esCred ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D)),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (montoBs > 0)
                    Text(
                      bolivares(montoBs),
                      style: TextStyle(fontSize: 11, color: pal.gris2, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                ],
              ),
            ],
          ),
          Divider(height: 16, color: pal.rayaSuave),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Saldo después', style: TextStyle(fontSize: 11.5, color: pal.gris)),
              Text(
                saldado ? '✓ Saldado (\$0,00)' : usd(saldoDespues),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: saldado ? pal.oscuro(const Color(0xFF15803D)) : pal.tinta,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
