import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart' show BannerDatosOffline, avisoCorto, txt;
import '../ui/flujo_caja_iconos.dart';
import '../ui/flujo_caja_ui.dart';
import 'egresos.dart';
import 'flujo_caja_hojas.dart';

/// Tablero nativo «Flujo de caja» en Mi panel (app 0.9.83), diseñado con Apple HIG + Liquid Glass:
/// - Períodos (`Hoy`, `Ayer`, `7 días`, `Mes`, `Más…`: `Mes anterior` y `Rango personalizado`).
/// - Hero de flujo neto + KPIs interactivos de Ingresos y Salidas + aviso directo a `Egresos por aprobar`.
/// - Cierres diarios integrados (Flujo de caja & Pagos físicos en efectivo).
/// - Saldos por canal (`Actual` / `Período`) en grupos `USD`, `Bolívares` y `Referencia`.
/// - Top categorías de egresos con barras proporcionales.
/// - Movimientos agrupados por día con buscador, chips por tipo/canal/categoría, detalle con soportes y registro rápido.
class FlujoCajaPantalla extends StatefulWidget {
  const FlujoCajaPantalla({
    super.key,
    required this.api,
    this.fechaInicial,
    this.abrirCierreInicial,
  });

  final Api api;

  /// Opcional: abre directamente en un rango de esa fecha (`YYYY-MM-DD`).
  final String? fechaInicial;

  /// Opcional: `'flujo'` o `'efectivo'` para abrir la hoja de cierres al entrar.
  final String? abrirCierreInicial;

  @override
  State<FlujoCajaPantalla> createState() => _FlujoCajaPantallaState();
}

class _FlujoCajaPantallaState extends State<FlujoCajaPantalla> {
  final _buscarCtrl = TextEditingController();
  Timer? _debounceBuscar;

  bool _cargandoInicio = true;
  bool _cargandoDatos = false;
  bool _cargandoMas = false;
  String? _errorInicio;

  // Config de `/mi-panel/flujo-caja/inicio`
  String _hoy = fcIsoFecha(DateTime.now());
  double _tasa = 0;
  double? _tasaGastosHoy;
  Map<String, dynamic> _permisos = const {};
  List<Map<String, dynamic>> _categorias = const [];
  List<Map<String, dynamic>> _tiposRetiro = const [];
  List<Map<String, dynamic>> _cuentas = const [];
  List<Map<String, dynamic>> _formas = const [];
  List<Map<String, dynamic>> _gastosFijos = const [];

  // Filtros reactivos
  String _periodo = 'hoy'; // hoy | ayer | semana | mes | mes_ant | rango
  String _desde = '';
  String _hasta = '';
  String _grupoCanal = 'usd'; // usd | bs | referencia
  String _canal = '';
  String _tipo = 'todos'; // todos | credito | debito | retiro | reembolso
  int _categoriaId = 0;
  String _categoriaNombre = '';
  String _q = '';
  int _pagina = 1;
  int _reqSeq = 0;

  // Datos de `/mi-panel/flujo-caja/datos`
  Map<String, dynamic>? _datos;
  List<Map<String, dynamic>> _movs = const [];
  bool _esOffline = false;
  String _offlineEn = '';
  bool _cierreInicialAbierto = false;

  bool get _verResumen => aBool(_permisos['ver_resumen']);
  bool get _puedeCrear => aBool(_permisos['crear']);
  bool get _puedeAprobar => aBool(_permisos['aprobar_egresos']);
  bool get _puedeTabFlujo => aBool(_permisos['ver_resumen']) || aBool(_permisos['cerrar_dia']);
  bool get _puedeTabEfec => aBool(_permisos['ver_cobros_efectivo']) || aBool(_permisos['cerrar_cobros_efectivo']);

  @override
  void initState() {
    super.initState();
    if (widget.fechaInicial != null && widget.fechaInicial!.isNotEmpty) {
      _periodo = 'rango';
      _desde = widget.fechaInicial!;
      _hasta = widget.fechaInicial!;
    }
    _cargarInicio();
  }

  @override
  void dispose() {
    _debounceBuscar?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Map<String, String> _queryDatos({int? paginaOverride}) => {
        'periodo': _periodo,
        if (_periodo == 'rango' && _desde.isNotEmpty) 'desde': _desde,
        if (_periodo == 'rango' && _hasta.isNotEmpty) 'hasta': _hasta,
        if (_canal.isNotEmpty) 'canal': _canal,
        if (_tipo != 'todos') 'tipo': _tipo,
        if (_categoriaId > 0) 'categoria_id': '$_categoriaId',
        if (_q.isNotEmpty) 'q': _q,
        'pagina': '${paginaOverride ?? _pagina}',
      };

  Future<void> _cargarInicio() async {
    setState(() {
      _cargandoInicio = true;
      _errorInicio = null;
    });
    try {
      final q = <String, String>{
        'con_datos': '1',
        ..._queryDatos(paginaOverride: 1),
      };
      final r = exigirExito(await widget.api.get('/mi-panel/flujo-caja/inicio', query: q));
      if (!mounted) return;
      final hoy = txt(r, 'hoy').isNotEmpty ? txt(r, 'hoy') : _hoy;
      final datosIni = r['datos_iniciales'] is Map<String, dynamic>
          ? r['datos_iniciales'] as Map<String, dynamic>
          : null;

      setState(() {
        _hoy = hoy;
        if (_desde.isEmpty) _desde = hoy;
        if (_hasta.isEmpty) _hasta = hoy;
        _tasa = aNum(r['tasa']);
        _tasaGastosHoy = aNumONulo(r['tasa_gastos_hoy']);
        _permisos = aMapa(r['permisos']);
        _categorias = List<Map<String, dynamic>>.from(aListaDeMapas(r['categorias']));
        _tiposRetiro = aListaDeMapas(r['tipos_retiro']);
        _cuentas = aListaDeMapas(r['cuentas']);
        _formas = aListaDeMapas(r['formas']);
        _gastosFijos = aListaDeMapas(r['gastos_fijos']);
        _cargandoInicio = false;
        _esOffline = esRespuestaOffline(r);
        _offlineEn = fechaRespuestaOffline(r);
        if (datosIni != null) {
          _aplicarDatos(datosIni, apendizar: false);
        }
      });

      if (datosIni == null) {
        await _cargarDatos(apendizar: false);
      }

      if (mounted && !_cierreInicialAbierto && widget.abrirCierreInicial != null) {
        _cierreInicialAbierto = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _abrirCierres(widget.abrirCierreInicial!, widget.fechaInicial ?? _hoy);
          }
        });
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargandoInicio = false;
          _errorInicio = e.sinRed ? '${e.avisoCorto}. Desliza o reintenta.' : e.mensaje;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _cargandoInicio = false;
          _errorInicio = 'No se pudo cargar Flujo de caja.';
        });
      }
    }
  }

  void _aplicarDatos(Map<String, dynamic> d, {required bool apendizar}) {
    _datos = d;
    final tasaObj = aMapa(d['tasa']);
    final tv = aNum(tasaObj['vigente']);
    if (tv > 0) _tasa = tv;
    final nuevos = aListaDeMapas(d['movimientos']);
    if (apendizar) {
      _movs = [..._movs, ...nuevos];
    } else {
      _movs = nuevos;
    }
    _esOffline = esRespuestaOffline(d);
    _offlineEn = fechaRespuestaOffline(d);
  }

  Future<void> _cargarDatos({required bool apendizar}) async {
    final seq = ++_reqSeq;
    setState(() {
      if (apendizar) {
        _cargandoMas = true;
      } else {
        _cargandoDatos = true;
      }
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/flujo-caja/datos', query: _queryDatos()));
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _aplicarDatos(r, apendizar: apendizar);
        _cargandoDatos = false;
        _cargandoMas = false;
      });
    } on ApiError catch (e) {
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _cargandoDatos = false;
        _cargandoMas = false;
      });
      avisoCorto(context, e.sinRed ? e.avisoCorto : e.mensaje, mal: true);
    } catch (_) {
      if (!mounted || seq != _reqSeq) return;
      setState(() {
        _cargandoDatos = false;
        _cargandoMas = false;
      });
      avisoCorto(context, 'Sin conexión con el servidor.', mal: true);
    }
  }

  Future<void> _seleccionarPeriodo(String p) async {
    if (p == 'mas') {
      await _abrirMenuMasPeriodos();
      return;
    }
    setState(() {
      _periodo = p;
      _pagina = 1;
    });
    await _cargarDatos(apendizar: false);
  }

  Future<void> _abrirMenuMasPeriodos() async {
    final p = FcPaleta.of(context);
    final sel = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FcGrupo(
                padding: EdgeInsets.zero,
                radio: 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: Icon(Icons.calendar_month_rounded, color: p.tint),
                      title: Text('Mes anterior', style: TextStyle(fontWeight: FontWeight.w700, color: p.label)),
                      trailing: _periodo == 'mes_ant' ? Icon(Icons.check_rounded, color: p.tint) : null,
                      onTap: () => Navigator.of(ctx).pop('mes_ant'),
                    ),
                    Divider(height: 0.75, thickness: 0.75, color: p.sep),
                    ListTile(
                      leading: Icon(Icons.date_range_rounded, color: p.tint),
                      title: Text('Rango personalizado…', style: TextStyle(fontWeight: FontWeight.w700, color: p.label)),
                      trailing: _periodo == 'rango' ? Icon(Icons.check_rounded, color: p.tint) : null,
                      onTap: () => Navigator.of(ctx).pop('rango'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              FcGrupo(
                padding: EdgeInsets.zero,
                radio: 16,
                child: ListTile(
                  title: Text('Cancelar', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: p.label)),
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (sel == null || !mounted) return;
    if (sel == 'mes_ant') {
      setState(() {
        _periodo = 'mes_ant';
        _pagina = 1;
      });
      await _cargarDatos(apendizar: false);
      return;
    }
    final maxD = fcParseFecha(_hoy);
    final ini = fcParseFecha(_desde.isNotEmpty ? _desde : _hoy, maxD);
    final fin = fcParseFecha(_hasta.isNotEmpty ? _hasta : _hoy, maxD);
    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024, 1, 1),
      lastDate: maxD,
      initialDateRange: DateTimeRange(
        start: ini.isAfter(maxD) ? maxD : ini,
        end: fin.isAfter(maxD) ? maxD : (fin.isBefore(ini) ? ini : fin),
      ),
      locale: const Locale('es', 'VE'),
    );
    if (rango != null && mounted) {
      setState(() {
        _periodo = 'rango';
        _desde = fcIsoFecha(rango.start);
        _hasta = fcIsoFecha(rango.end);
        _pagina = 1;
      });
      await _cargarDatos(apendizar: false);
    }
  }

  Future<void> _abrirRegistro(String tipoInicial) async {
    final res = await abrirRegistroMovimientoFlujo(
      context,
      api: widget.api,
      tipoInicial: tipoInicial,
      hoy: _hoy,
      tasaVigente: _tasa,
      tasaGastosHoy: _tasaGastosHoy,
      categorias: _categorias,
      tiposRetiro: _tiposRetiro,
      cuentas: _cuentas,
      formas: _formas,
      gastosFijos: _gastosFijos,
    );
    if (res != null && res.guardado && mounted) {
      if (res.nuevaCategoria != null && aInt(res.nuevaCategoria!['id']) > 0) {
        final nid = aInt(res.nuevaCategoria!['id']);
        if (!_categorias.any((c) => aInt(c['id']) == nid)) {
          _categorias = [..._categorias, res.nuevaCategoria!];
        }
      }
      if (res.msg != null) avisoCorto(context, res.msg!);
      _pagina = 1;
      await _cargarDatos(apendizar: false);
    }
  }

  Future<void> _abrirCierres(String tab, String fecha) async {
    final cambio = await abrirCierresDiariosFlujo(
      context,
      api: widget.api,
      tabInicial: tab,
      fechaInicial: fecha,
      hoy: _hoy,
      permisos: _permisos,
    );
    if (cambio == true && mounted) {
      _pagina = 1;
      await _cargarDatos(apendizar: false);
    }
  }

  Future<void> _abrirDetalle(Map<String, dynamic> mov) async {
    final cambio = await abrirDetalleMovimientoFlujo(
      context,
      api: widget.api,
      movimiento: mov,
      puedeAprobarEgresos: _puedeAprobar,
    );
    if (cambio == true && mounted) {
      _pagina = 1;
      await _cargarDatos(apendizar: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final padBot = MediaQuery.paddingOf(context).bottom;
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    final d = _datos;
    final periodoEtq = txt(aMapa(d?['periodo']), 'etiqueta');

    return Scaffold(
      backgroundColor: p.bg,
      body: Stack(
        children: [
          Column(
            children: [
              // Cabecera fija estilo Liquid Glass con período y tasa
              FcBarraCristal(
                bordeInferior: true,
                padding: EdgeInsets.fromLTRB(lado - 6, MediaQuery.paddingOf(context).top + 6, lado, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Semantics(
                          button: true,
                          label: 'Volver',
                          child: InkWell(
                            onTap: () => Navigator.of(context).pop(),
                            borderRadius: BorderRadius.circular(22),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Icon(Icons.arrow_back_ios_new_rounded, size: 20, color: p.tint),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Flujo de caja',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.4,
                                  color: p.label,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    periodoEtq.isNotEmpty ? periodoEtq : 'Hoy',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.label2),
                                  ),
                                  if (_tasa > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: p.card,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: p.sep),
                                      ),
                                      child: Text(
                                        'Tasa Bs ${fcNumero(_tasa)}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.label,
                                          fontFeatures: fcTabular,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: FcControlSegmentado<String>(
                        key: const ValueKey('fc_periodo_seg'),
                        opciones: [
                          const (valor: 'hoy', etiqueta: 'Hoy', badge: 0),
                          const (valor: 'ayer', etiqueta: 'Ayer', badge: 0),
                          const (valor: 'semana', etiqueta: '7 días', badge: 0),
                          const (valor: 'mes', etiqueta: 'Mes', badge: 0),
                          (
                            valor: 'mas',
                            etiqueta: _periodo == 'mes_ant'
                                ? 'Mes ant.'
                                : (_periodo == 'rango' ? 'Rango' : 'Más…'),
                            badge: 0,
                          ),
                        ],
                        valor: (_periodo == 'mes_ant' || _periodo == 'rango') ? 'mas' : _periodo,
                        alCambiar: _seleccionarPeriodo,
                        alto: 36,
                        tamanoLetra: 12.5,
                      ),
                    ),
                    if (_cargandoDatos)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 6),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(minHeight: 2, color: p.tint, backgroundColor: p.fill),
                        ),
                      ),
                  ],
                ),
              ),

              // Contenido principal desplazable
              Expanded(
                child: _cargandoInicio
                    ? const Center(child: CircularProgressIndicator())
                    : _errorInicio != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.account_balance_wallet_outlined, size: 42, color: p.label3),
                                  const SizedBox(height: 10),
                                  Text(_errorInicio!, textAlign: TextAlign.center, style: TextStyle(color: p.label2, fontSize: 14.5)),
                                  const SizedBox(height: 14),
                                  FilledButton(onPressed: _cargarInicio, child: const Text('Reintentar')),
                                ],
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: () {
                              _pagina = 1;
                              return _cargarDatos(apendizar: false);
                            },
                            child: ListView(
                              padding: EdgeInsets.fromLTRB(lado, 12, lado, (_puedeCrear ? 98 : 28) + padBot),
                              children: [
                                if (_esOffline)
                                  BannerDatosOffline(
                                    guardadoEn: _offlineEn,
                                    alReintentar: () => _cargarDatos(apendizar: false),
                                  ),
                                if (_verResumen && d != null) ...[
                                  _seccionHero(p, d),
                                  const SizedBox(height: 14),
                                ],
                                if ((_puedeTabFlujo || _puedeTabEfec) && d != null && d['cierres_dia'] is Map) ...[
                                  _seccionCierres(p, aMapa(d['cierres_dia'])),
                                  const SizedBox(height: 14),
                                ],
                                if (_verResumen && d != null) ...[
                                  _seccionCanales(p, d),
                                  const SizedBox(height: 14),
                                  if (aListaDeMapas(d['top_categorias']).isNotEmpty) ...[
                                    _seccionTopCategorias(p, aListaDeMapas(d['top_categorias'])),
                                    const SizedBox(height: 14),
                                  ],
                                ],
                                if (d != null) _seccionMovimientos(p, d),
                              ],
                            ),
                          ),
              ),
            ],
          ),

          // Dock inferior flotante Liquid Glass (solo si puede crear movimientos)
          if (!_cargandoInicio && _errorInicio == null && _puedeCrear)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FcBarraCristal(
                bordeSuperior: true,
                padding: EdgeInsets.fromLTRB(lado, 10, lado, padBot + 10),
                child: Row(
                  children: [
                    Expanded(
                      child: FcToque(
                        alTocar: () => _abrirRegistro('debito'),
                        child: Container(
                          key: const ValueKey('btn_dock_egreso'),
                          height: 46,
                          decoration: BoxDecoration(
                            color: p.red,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.north_east_rounded, color: Colors.white, size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Egreso',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FcToque(
                        alTocar: () => _abrirRegistro('credito'),
                        child: Container(
                          key: const ValueKey('btn_dock_ingreso'),
                          height: 46,
                          decoration: BoxDecoration(
                            color: p.green,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.south_west_rounded, color: Colors.white, size: 18),
                              SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Ingreso',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _seccionHero(FcPaleta p, Map<String, dynamic> d) {
    final r = aMapa(d['resumen']);
    final movs = aInt(r['movimientos']);
    final porAprobar = d['por_aprobar'] == null ? 0 : aInt(d['por_aprobar']);

    String canalTxt = '';
    if (_canal.isNotEmpty) {
      for (final c in aListaDeMapas(d['canales'])) {
        if (txt(c, 'slug') == _canal) {
          canalTxt = ' · ${txt(c, 'nombre')}';
          break;
        }
      }
    }

    final gastosUsd = r['egresos_usd'] != null ? aNum(r['egresos_usd']) : aNum(r['salidas_usd']);
    final gastosBs = r['egresos_bs'] != null ? aNum(r['egresos_bs']) : aNum(r['salidas_bs']);

    return FcGrupo(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Resumen$canalTxt',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: p.card2,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.sep),
                ),
                child: Text(
                  '$movs movs',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (ctx, box) {
              final escala = MediaQuery.textScalerOf(ctx).scale(14);
              final apilar = box.maxWidth < 300 || escala > 16.5;
              final kpiIng = _KpiHeroTile(
                key: const ValueKey('kpi_ingresos'),
                titulo: 'Total ingresos',
                icono: Icons.south_west_rounded,
                fondoIcono: p.greenSoft,
                colorIcono: p.greenInk,
                usd: fcUsd(aNum(r['ingresos_usd'])),
                bs: fcBs(aNum(r['ingresos_bs'])),
                activo: _tipo == 'credito',
                alTocar: () {
                  setState(() {
                    _tipo = _tipo == 'credito' ? 'todos' : 'credito';
                    _pagina = 1;
                  });
                  _cargarDatos(apendizar: false);
                },
              );
              final kpiEgr = _KpiHeroTile(
                key: const ValueKey('kpi_salidas'),
                titulo: 'Total gastos',
                icono: Icons.north_east_rounded,
                fondoIcono: p.redSoft,
                colorIcono: p.redInk,
                usd: fcUsd(gastosUsd),
                bs: fcBs(gastosBs),
                activo: _tipo == 'debito',
                alTocar: () {
                  setState(() {
                    _tipo = _tipo == 'debito' ? 'todos' : 'debito';
                    _pagina = 1;
                  });
                  _cargarDatos(apendizar: false);
                },
              );
              if (apilar) {
                return Column(children: [kpiIng, const SizedBox(height: 8), kpiEgr]);
              }
              return Row(
                children: [
                  Expanded(child: kpiIng),
                  const SizedBox(width: 10),
                  Expanded(child: kpiEgr),
                ],
              );
            },
          ),
          if (porAprobar > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.orangeSoft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, color: p.orangeInk, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$porAprobar ${porAprobar == 1 ? 'egreso por aprobar' : 'egresos por aprobar'}',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.orangeInk, fontFeatures: fcTabular),
                    ),
                  ),
                  if (_puedeAprobar || aBool(_permisos['ver_aprobar']))
                    FcToque(
                      alTocar: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => EgresosPantalla(api: widget.api)),
                        );
                        if (mounted) {
                          _pagina = 1;
                          _cargarDatos(apendizar: false);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: p.orange, borderRadius: BorderRadius.circular(999)),
                        child: const Text('Revisar', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _seccionCierres(FcPaleta p, Map<String, dynamic> cd) {
    final fechaRef = txt(cd, 'fecha_ref').isNotEmpty ? txt(cd, 'fecha_ref') : _hoy;
    final filas = <Widget>[];

    if (_puedeTabFlujo && cd['flujo'] is Map) {
      final fl = aMapa(cd['flujo']);
      final cerrado = aBool(fl['cerrado']);
      final porApr = aInt(fl['por_aprobar_dia']);
      final pdfUrl = txt(fl, 'pdf_url');
      final fCierre = txt(fl, 'fecha').isNotEmpty ? txt(fl, 'fecha') : fechaRef;
      final sub = cerrado
          ? 'Cerrado · ${txt(fl, 'cerrado_por')}'
          : (porApr > 0
              ? '$porApr ${porApr == 1 ? 'egreso por aprobar' : 'egresos por aprobar'}'
              : 'Abierto · ${txt(fl, 'fecha_etiqueta').isNotEmpty ? txt(fl, 'fecha_etiqueta') : 'Hoy'}');
      final colorIco = cerrado ? p.greenInk : (porApr > 0 ? p.orangeInk : p.tint);
      final fondoIco = cerrado ? p.greenSoft : (porApr > 0 ? p.orangeSoft : p.tintSoft);

      filas.add(
        _FilaCierreDiario(
          key: const ValueKey('fila_cierre_flujo'),
          icono: cerrado ? Icons.lock_rounded : Icons.schedule_rounded,
          fondoIcono: fondoIco,
          colorIcono: colorIco,
          titulo: 'Flujo de caja',
          subtitulo: sub,
          colorSubtitulo: cerrado ? p.greenInk : (porApr > 0 ? p.orangeInk : p.label2),
          pillTexto: cerrado && pdfUrl.isNotEmpty
              ? 'PDF'
              : (cerrado ? 'Cerrado' : (aBool(_permisos['cerrar_dia']) ? 'Cerrar' : 'Ver')),
          pillFondo: cerrado ? p.greenSoft : (aBool(_permisos['cerrar_dia']) ? p.label : p.fill),
          pillTinta: cerrado ? p.greenInk : (aBool(_permisos['cerrar_dia']) ? p.bg : p.label),
          alTocarPill: cerrado && pdfUrl.isNotEmpty
              ? () => fcAbrirPdfOSoporte(context, widget.api, pdfUrl, nombreSugerido: 'cierre_flujo_$fCierre.pdf')
              : null,
          alTocar: () => _abrirCierres('flujo', fCierre),
        ),
      );
    }

    if (_puedeTabEfec && cd['cobros_efectivo'] is Map) {
      final ef = aMapa(cd['cobros_efectivo']);
      final cerrado = aBool(ef['cerrado']);
      final rawPends = ef['dias_pendientes'];
      final pends = rawPends is List ? rawPends.map(aTexto).where((x) => x.isNotEmpty).toList() : <String>[];
      final nCob = aInt(ef['n_cobros']);
      final pdfUrl = txt(ef, 'pdf_url');
      final fCierre = txt(ef, 'fecha').isNotEmpty ? txt(ef, 'fecha') : fechaRef;

      String sub;
      if (pends.isNotEmpty && !cerrado) {
        sub = 'Pendiente ${pends.length} ${pends.length == 1 ? 'día (' : 'días (desde '}${fcDiaMes(pends.first)})';
      } else if (cerrado) {
        sub = 'Cerrado · ${fcUsd(aNum(ef['total_dolares']))} · ${fcBs(aNum(ef['total_bs_efec']))}';
      } else if (nCob > 0) {
        sub = '$nCob ${nCob == 1 ? 'cobro' : 'cobros'} · ${fcUsd(aNum(ef['total_dolares']))} · ${fcBs(aNum(ef['total_bs_efec']))}';
      } else {
        sub = 'Sin cobros físicos · cierre en \$0';
      }
      final alerta = pends.isNotEmpty && !cerrado;
      final colorIco = cerrado ? p.greenInk : (alerta ? p.orangeInk : p.tint);
      final fondoIco = cerrado ? p.greenSoft : (alerta ? p.orangeSoft : p.tintSoft);

      filas.add(
        _FilaCierreDiario(
          key: const ValueKey('fila_cierre_efectivo'),
          icono: Icons.payments_rounded,
          fondoIcono: fondoIco,
          colorIcono: colorIco,
          titulo: 'Pagos físicos (efectivo)',
          subtitulo: sub,
          colorSubtitulo: cerrado ? p.greenInk : (alerta ? p.orangeInk : p.label2),
          pillTexto: cerrado && pdfUrl.isNotEmpty
              ? 'PDF'
              : (alerta ? 'Cerrar' : (aBool(_permisos['cerrar_cobros_efectivo']) ? 'Cerrar' : 'Ver')),
          pillFondo: cerrado ? p.greenSoft : (alerta ? p.orange : (aBool(_permisos['cerrar_cobros_efectivo']) ? p.label : p.fill)),
          pillTinta: cerrado ? p.greenInk : (alerta ? Colors.white : (aBool(_permisos['cerrar_cobros_efectivo']) ? p.bg : p.label)),
          alTocarPill: cerrado && pdfUrl.isNotEmpty
              ? () => fcAbrirPdfOSoporte(context, widget.api, pdfUrl, nombreSugerido: 'cierre_efectivo_$fCierre.pdf')
              : null,
          alTocar: () => _abrirCierres('efectivo', fCierre),
        ),
      );
    }

    if (filas.isEmpty) return const SizedBox.shrink();

    return FcGrupo(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cierres diarios',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  fcFechaCorta(fechaRef),
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                ),
              ],
            ),
          ),
          for (var i = 0; i < filas.length; i++) ...[
            if (i > 0) Divider(height: 0.75, thickness: 0.75, indent: 66, color: p.sep),
            filas[i],
          ],
        ],
      ),
    );
  }

  Widget _seccionCanales(FcPaleta p, Map<String, dynamic> d) {
    final r = aMapa(d['resumen']);
    final canales = aListaDeMapas(d['canales']);
    final visibles = [for (final c in canales) if (txt(c, 'grupo') == _grupoCanal) c];
    final cantRef = canales.where((c) => txt(c, 'grupo') == 'referencia').length;

    return FcGrupo(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Cuentas y canales', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label)),
              ),
              const SizedBox(width: 8),
              Text(
                'Bancos: saldo hoy',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Tabs de grupo estilo Rial / Ruvi: Dólares ($) | Bolívares (Bs) | Otros · Período
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _TabGrupoCanal(
                  key: const ValueKey('tab_grupo_usd'),
                  grupo: 'usd',
                  titulo: 'Bancos / Efec. (\$)',
                  valor: fcUsd(aNum(r['total_disponible_usd'])),
                  activo: _grupoCanal == 'usd',
                  alTocar: () => setState(() => _grupoCanal = 'usd'),
                ),
                const SizedBox(width: 8),
                _TabGrupoCanal(
                  key: const ValueKey('tab_grupo_bs'),
                  grupo: 'bs',
                  titulo: 'Bancos / Efec. (Bs)',
                  valor: fcBs(aNum(r['total_disponible_bs'])),
                  activo: _grupoCanal == 'bs',
                  alTocar: () => setState(() => _grupoCanal = 'bs'),
                ),
                const SizedBox(width: 8),
                _TabGrupoCanal(
                  key: const ValueKey('tab_grupo_otros'),
                  grupo: 'referencia',
                  titulo: 'Otros · Período',
                  valor: '${cantRef > 0 ? cantRef : 5} canales',
                  activo: _grupoCanal == 'referencia',
                  alTocar: () => setState(() => _grupoCanal = 'referencia'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          LayoutBuilder(
            builder: (ctx, box) {
              final escala = MediaQuery.textScalerOf(ctx).scale(14);
              final cols = (box.maxWidth < 300 || escala > 16.5) ? 1 : 2;
              final w = cols == 1 ? box.maxWidth : (box.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in visibles)
                    SizedBox(
                      width: w,
                      child: _TarjetaCanal(
                        key: ValueKey('canal_${txt(c, 'slug')}'),
                        canal: c,
                        activo: _canal == txt(c, 'slug'),
                        alTocar: () {
                          final slug = txt(c, 'slug');
                          setState(() {
                            _canal = _canal == slug ? '' : slug;
                            _pagina = 1;
                          });
                          _cargarDatos(apendizar: false);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _seccionTopCategorias(FcPaleta p, List<Map<String, dynamic>> cats) {
    final totalUsd = cats.fold<double>(0, (acc, c) => acc + aNum(c['total_usd']));
    return FcGrupo(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Gastos por origen', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label)),
              ),
              Text(
                '${fcUsd(totalUsd)} · top ${cats.length}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final c in cats)
            Builder(builder: (_) {
              final cid = aInt(c['id']);
              final nombre = txt(c, 'nombre');
              final pct = aNum(c['pct']).clamp(0.0, 100.0);
              final color = aColor(c['color']) ?? p.tint;
              final on = _categoriaId == cid && cid > 0;
              return FcToque(
                alTocar: cid <= 0
                    ? null
                    : () {
                        setState(() {
                          if (_categoriaId == cid) {
                            _categoriaId = 0;
                            _categoriaNombre = '';
                          } else {
                            _categoriaId = cid;
                            _categoriaNombre = nombre;
                          }
                          _pagina = 1;
                        });
                        _cargarDatos(apendizar: false);
                      },
                child: Container(
                  key: ValueKey('cat_top_$cid'),
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: on ? p.tintSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              nombre,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${fcUsd(aNum(c['total_usd']))} ',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                          ),
                          Text(
                            '${pct.round()}%',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: math.max(0.03, pct / 100.0),
                          minHeight: 6,
                          color: color,
                          backgroundColor: p.fill,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _seccionMovimientos(FcPaleta p, Map<String, dynamic> d) {
    final pag = aMapa(d['paginacion']);
    final total = aInt(pag['total']);
    final hayMas = aBool(pag['hay_mas']);

    final filtrosTipo = <({String clave, String etq})>[
      (clave: 'todos', etq: 'Todos'),
      if (aBool(_permisos['ver_ingresos'])) (clave: 'credito', etq: 'Ingresos'),
      if (aBool(_permisos['ver_egresos'])) ...[
        (clave: 'debito', etq: 'Egresos'),
        (clave: 'retiro', etq: 'Retiros'),
      ],
      if (aBool(_permisos['ver_reembolsos'])) (clave: 'reembolso', etq: 'Reembolsos'),
    ];

    String nombreCanalActivo = _canal;
    if (_canal.isNotEmpty) {
      for (final c in aListaDeMapas(d['canales'])) {
        if (txt(c, 'slug') == _canal) {
          nombreCanalActivo = txt(c, 'nombre');
          break;
        }
      }
    }

    // Agrupar movimientos por fecha
    final grupos = <({String fecha, String titulo, List<Map<String, dynamic>> items})>[];
    final mapaG = <String, int>{};
    for (final m in _movs) {
      final f = txt(m, 'fecha');
      final idx = mapaG[f];
      if (idx == null) {
        mapaG[f] = grupos.length;
        grupos.add((fecha: f, titulo: txt(m, 'fecha_grupo').isNotEmpty ? txt(m, 'fecha_grupo') : fcFechaCorta(f), items: [m]));
      } else {
        grupos[idx].items.add(m);
      }
    }

    return FcGrupo(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Movimientos', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label)),
              ),
              Text(
                '$total ${total == 1 ? 'registro' : 'registros'}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Buscador estilo iOS
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: p.card2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.sep),
            ),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 19, color: p.label3),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('fc_buscar_movs'),
                    controller: _buscarCtrl,
                    decoration: InputDecoration(
                      hintText: 'Descripción, ref. u origen…',
                      hintStyle: TextStyle(color: p.label3, fontSize: 14.5),
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    style: TextStyle(fontSize: 15, color: p.label),
                    onChanged: (v) {
                      _debounceBuscar?.cancel();
                      _debounceBuscar = Timer(const Duration(milliseconds: 260), () {
                        if (!mounted) return;
                        setState(() {
                          _q = v.trim();
                          _pagina = 1;
                        });
                        _cargarDatos(apendizar: false);
                      });
                    },
                  ),
                ),
                if (_buscarCtrl.text.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _buscarCtrl.clear();
                      setState(() {
                        _q = '';
                        _pagina = 1;
                      });
                      _cargarDatos(apendizar: false);
                    },
                    child: Icon(Icons.cancel_rounded, size: 18, color: p.label3),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Chips de tipo
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filtrosTipo.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final f = filtrosTipo[i];
                final on = _tipo == f.clave;
                return FcToque(
                  alTocar: () {
                    if (on) return;
                    setState(() {
                      _tipo = f.clave;
                      _pagina = 1;
                    });
                    _cargarDatos(apendizar: false);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? p.label : p.card2,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: on ? p.label : p.sep),
                    ),
                    child: Text(
                      f.etq,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: on ? p.bg : p.label2,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Chips de filtros activos (canal / categoría)
          if (_canal.isNotEmpty || _categoriaId > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (_canal.isNotEmpty)
                  _ChipFiltroActivo(
                    icono: FcIconoBanco.deNombre(nombreCanalActivo, slug: _canal, size: 17),
                    etiqueta: 'Canal: $nombreCanalActivo',
                    alQuitar: () {
                      setState(() {
                        _canal = '';
                        _pagina = 1;
                      });
                      _cargarDatos(apendizar: false);
                    },
                  ),
                if (_categoriaId > 0)
                  _ChipFiltroActivo(
                    etiqueta: 'Origen: ${_categoriaNombre.isNotEmpty ? _categoriaNombre : '#$_categoriaId'}',
                    alQuitar: () {
                      setState(() {
                        _categoriaId = 0;
                        _categoriaNombre = '';
                        _pagina = 1;
                      });
                      _cargarDatos(apendizar: false);
                    },
                  ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          if (_movs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Column(
                  children: [
                    Icon(Icons.receipt_long_rounded, size: 36, color: p.label3),
                    const SizedBox(height: 8),
                    Text('Sin movimientos', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: p.label)),
                    const SizedBox(height: 4),
                    Text('No hay registros con los filtros seleccionados.', style: TextStyle(fontSize: 13.5, color: p.label2)),
                  ],
                ),
              ),
            )
          else ...[
            for (final g in grupos) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        g.titulo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.label2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('${g.items.length}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label3, fontFeatures: fcTabular)),
                  ],
                ),
              ),
              Divider(height: 0.75, thickness: 0.75, color: p.sep),
              for (var i = 0; i < g.items.length; i++) ...[
                if (i > 0) Divider(height: 0.75, thickness: 0.75, indent: 50, color: p.sep),
                _FilaMovimiento(
                  key: ValueKey('mov_${aInt(g.items[i]['id'])}'),
                  mov: g.items[i],
                  alTocar: () => _abrirDetalle(g.items[i]),
                ),
              ],
            ],
            if (hayMas) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: OutlinedButton(
                  onPressed: _cargandoMas
                      ? null
                      : () {
                          _pagina += 1;
                          _cargarDatos(apendizar: true);
                        },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.label,
                    side: BorderSide(color: p.sep),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _cargandoMas
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Cargar más movimientos', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

// ── Subwidgets de la pantalla principal ──

class _KpiHeroTile extends StatelessWidget {
  const _KpiHeroTile({
    super.key,
    required this.titulo,
    required this.icono,
    required this.fondoIcono,
    required this.colorIcono,
    required this.usd,
    required this.bs,
    required this.activo,
    required this.alTocar,
  });

  final String titulo;
  final IconData icono;
  final Color fondoIcono;
  final Color colorIcono;
  final String usd;
  final String bs;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return FcToque(
      alTocar: alTocar,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: activo ? p.fill : p.card2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: activo ? p.label : p.sep, width: activo ? 1.5 : 0.75),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: fondoIcono, shape: BoxShape.circle),
                  child: Icon(icono, size: 14, color: colorIcono),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              usd,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
            ),
            const SizedBox(height: 2),
            Text(
              bs,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaCierreDiario extends StatelessWidget {
  const _FilaCierreDiario({
    super.key,
    required this.icono,
    required this.fondoIcono,
    required this.colorIcono,
    required this.titulo,
    required this.subtitulo,
    required this.colorSubtitulo,
    required this.pillTexto,
    required this.pillFondo,
    required this.pillTinta,
    required this.alTocar,
    this.alTocarPill,
  });

  final IconData icono;
  final Color fondoIcono;
  final Color colorIcono;
  final String titulo;
  final String subtitulo;
  final Color colorSubtitulo;
  final String pillTexto;
  final Color pillFondo;
  final Color pillTinta;
  final VoidCallback alTocar;
  final VoidCallback? alTocarPill;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return InkWell(
      onTap: alTocar,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: fondoIcono, borderRadius: BorderRadius.circular(11)),
              child: Icon(icono, color: colorIcono, size: 19),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label)),
                  const SizedBox(height: 2),
                  Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colorSubtitulo, fontFeatures: fcTabular)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: alTocarPill ?? alTocar,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: pillFondo, borderRadius: BorderRadius.circular(999)),
                child: Text(pillTexto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pillTinta)),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: p.label3, size: 19),
          ],
        ),
      ),
    );
  }
}

class _TabGrupoCanal extends StatelessWidget {
  const _TabGrupoCanal({
    super.key,
    required this.grupo,
    required this.titulo,
    required this.valor,
    required this.activo,
    required this.alTocar,
  });

  final String grupo;
  final String titulo;
  final String valor;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return FcToque(
      alTocar: alTocar,
      child: Container(
        constraints: const BoxConstraints(minWidth: 124),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
        decoration: BoxDecoration(
          color: activo ? p.label : p.card2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: activo ? p.label : p.sep),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FcIconoGrupoMoneda(grupo: grupo, size: 30, activo: activo),
            const SizedBox(width: 9),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: activo ? p.bg.withValues(alpha: 0.80) : p.label2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  valor,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: activo ? p.bg : p.label,
                    fontFeatures: fcTabular,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaCanal extends StatelessWidget {
  const _TarjetaCanal({
    super.key,
    required this.canal,
    required this.activo,
    required this.alTocar,
  });

  final Map<String, dynamic> canal;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final esUsd = txt(canal, 'moneda') == 'usd';
    final porPeriodo = aBool(canal['por_periodo']);
    final saldo = aNum(canal['saldo']);
    final ing = aNum(canal['ing_rango']);
    final egr = aNum(canal['egr_rango']);
    final valTxt = esUsd ? fcUsd(saldo) : fcBs(saldo);

    return FcToque(
      alTocar: alTocar,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: activo ? p.label : p.card2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: activo ? p.label : p.sep),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FcIconoBanco.deCanal(canal, size: 34, activo: activo),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: activo ? p.bg.withValues(alpha: 0.16) : p.fill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    esUsd ? 'USD' : 'Bs',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: activo ? p.bg : p.label2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              txt(canal, 'nombre'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: activo ? p.bg.withValues(alpha: 0.84) : p.label2,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              valTxt,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.25,
                color: activo ? p.bg : (saldo < -0.004 ? p.redInk : p.label),
                fontFeatures: fcTabular,
              ),
            ),
            const SizedBox(height: 4),
            if (porPeriodo)
              Text(
                (ing > 0 || egr > 0) ? 'Acumulado del período' : 'Sin movs en período',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: activo ? p.bg.withValues(alpha: 0.65) : p.label3),
              )
            else if (ing > 0 || egr > 0)
              Wrap(
                spacing: 4,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Saldo hoy ·',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: activo ? p.bg.withValues(alpha: 0.7) : p.label3),
                  ),
                  if (ing > 0)
                    Text(
                      '+${esUsd ? '\$${fcNumero(ing, 0)}' : fcNumero(ing, 0)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: activo ? const Color(0xFF86EFAC) : p.greenInk,
                        fontFeatures: fcTabular,
                      ),
                    ),
                  if (egr > 0)
                    Text(
                      '−${esUsd ? '\$${fcNumero(egr, 0)}' : fcNumero(egr, 0)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: activo ? const Color(0xFFFCA5A5) : p.redInk,
                        fontFeatures: fcTabular,
                      ),
                    ),
                ],
              )
            else
              Text(
                'Saldo disponible hoy',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: activo ? p.bg.withValues(alpha: 0.65) : p.label3),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChipFiltroActivo extends StatelessWidget {
  const _ChipFiltroActivo({required this.etiqueta, required this.alQuitar, this.icono});

  final String etiqueta;
  final VoidCallback alQuitar;
  final Widget? icono;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return FcToque(
      alTocar: alQuitar,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: p.tintSoft, borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icono != null) ...[
              icono!,
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                etiqueta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.tint),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.close_rounded, size: 15, color: p.tint),
          ],
        ),
      ),
    );
  }
}

class _FilaMovimiento extends StatelessWidget {
  const _FilaMovimiento({super.key, required this.mov, required this.alTocar});

  final Map<String, dynamic> mov;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final tipo = txt(mov, 'tipo');
    final esPos = aInt(mov['signo']) > 0;
    final esUsdCanal = txt(mov, 'canal_moneda') == 'usd';
    final montoUsd = aNum(mov['monto_usd']);
    final totalBs = aNum(mov['total_bs']);

    final String m1;
    String m2 = '';
    if (esUsdCanal || (totalBs == 0 && montoUsd != 0)) {
      m1 = fcUsd(esPos ? montoUsd.abs() : -montoUsd.abs(), conSigno: true);
      if (totalBs > 0) m2 = fcBs(totalBs);
    } else {
      m1 = fcBs(esPos ? totalBs.abs() : -totalBs.abs(), conSigno: true);
      if (montoUsd != 0) m2 = fcUsd(montoUsd);
    }

    final (icono, fondoIco, tintaIco) = switch (tipo) {
      'credito' => (Icons.south_west_rounded, p.greenSoft, p.greenInk),
      'debito' => (Icons.north_east_rounded, p.redSoft, p.redInk),
      'retiro' => (Icons.east_rounded, p.fill, p.label2),
      _ => (Icons.replay_rounded, p.orangeSoft, p.orangeInk),
    };

    final soportes = aListaDeMapas(mov['soportes']);
    final aprobacion = txt(mov, 'aprobacion');
    final tipoRetiro = txt(mov, 'tipo_retiro');
    final catColor = aColor(mov['categoria_color']) ?? p.label3;

    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: fondoIco, borderRadius: BorderRadius.circular(12)),
              child: Icon(icono, size: 18, color: tintaIco),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txt(mov, 'descripcion').isNotEmpty ? txt(mov, 'descripcion') : txt(mov, 'tipo_label'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label, height: 1.25),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (tipoRetiro.isNotEmpty && tipoRetiro != 'egreso')
                        _EtiquetaMini(txt(mov, 'tipo_label'), p.fill, p.label2),
                      if (txt(mov, 'canal_nombre').isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FcIconoBanco.deNombre(
                              txt(mov, 'banco').isNotEmpty ? txt(mov, 'banco') : txt(mov, 'canal_nombre'),
                              formaPago: txt(mov, 'forma_pago_label'),
                              moneda: txt(mov, 'canal_moneda'),
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                txt(mov, 'canal_nombre'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2),
                              ),
                            ),
                          ],
                        ),
                      if (txt(mov, 'categoria').isNotEmpty)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 7, height: 7, decoration: BoxDecoration(color: catColor, shape: BoxShape.circle)),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                txt(mov, 'categoria'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2),
                              ),
                            ),
                          ],
                        ),
                      if (txt(mov, 'hora').isNotEmpty)
                        Text('· ${txt(mov, 'hora')}', style: TextStyle(fontSize: 12, color: p.label3)),
                      if (aprobacion == 'por_aprobar')
                        _EtiquetaMini('Por aprobar', p.orangeSoft, p.orangeInk)
                      else if (aprobacion == 'rechazado')
                        _EtiquetaMini('Rechazado', p.redSoft, p.redInk),
                      if (soportes.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.attach_file_rounded, size: 11.5, color: p.label2),
                              const SizedBox(width: 2),
                              Text('${soportes.length}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 138),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    m1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: esPos ? p.greenInk : p.label,
                      fontFeatures: fcTabular,
                    ),
                  ),
                  if (m2.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      m2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EtiquetaMini extends StatelessWidget {
  const _EtiquetaMini(this.texto, this.fondo, this.tinta);

  final String texto;
  final Color fondo;
  final Color tinta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tinta)),
    );
  }
}
