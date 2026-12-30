import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../config.dart';
import '../modelos/fichas.dart' show bolivares, usd;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show BannerDatosOffline, avisoCorto, txt;
import '../ui/ficha_solicitud_deuda.dart' show ColaEstadoSolicitudesDeuda;
import 'solicitudes_deuda_form.dart';

/// Mosaico de «Solicitudes de carga de deuda» en Mi panel (`secciones['solicitudes_deuda'] == true`).
class BotonSolicitudesDeudaPanel extends StatefulWidget {
  const BotonSolicitudesDeudaPanel({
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
  State<BotonSolicitudesDeudaPanel> createState() => _BotonSolicitudesDeudaPanelState();
}

class _BotonSolicitudesDeudaPanelState extends State<BotonSolicitudesDeudaPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _resumen = widget.resumenInicial;
    if (_resumen == null) _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonSolicitudesDeudaPanel old) {
    super.didUpdateWidget(old);
    if (widget.resumenInicial != null && widget.resumenInicial != old.resumenInicial) {
      _resumen = widget.resumenInicial;
    } else if (old.vez != widget.vez && widget.resumenInicial == null) {
      _pedir();
    }
  }

  Future<void> _pedir() async {
    const ruta = '/mi-panel/solicitudes-deuda/resumen';
    if (_resumen == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _resumen == null) {
        setState(() => _resumen = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (mounted) setState(() => _resumen = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final pendientes = aInt(_resumen?['pendientes']);
    final montoPend = aNum(_resumen?['monto_pendiente_usd']);
    final subSrv = txt(_resumen ?? const {}, 'subtitulo');
    final subtitulo = _resumen == null
        ? 'Deudas de colaboradores'
        : (subSrv.isNotEmpty
            ? subSrv
            : (pendientes > 0
                ? '$pendientes ${pendientes == 1 ? 'pendiente' : 'pendientes'} · ${usd(montoPend)}'
                : 'Al día · Sin pendientes'));

    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pal.borde, width: 1.5),
      ),
      child: InkWell(
        key: const ValueKey('mi_panel_solicitudes_deuda'),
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
                      color: pal.claro(colorSolicitudDeudaSuave),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Text('🧾', style: TextStyle(fontSize: 20)),
                  ),
                  if (_resumen != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: pendientes > 0
                            ? pal.claro(const Color(0xFFFEF3C7))
                            : pal.claro(const Color(0xFFDCFCE7)),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        pendientes > 0 ? '$pendientes' : '✓',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pendientes > 0
                              ? pal.oscuro(const Color(0xFFB45309))
                              : pal.oscuro(const Color(0xFF15803D)),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Solicitudes de carga de deuda',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
              ),
              const SizedBox(height: 3),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashboard completo en Mi panel para consultar, crear y aprobar/rechazar «Solicitudes de carga de deuda».
class SolicitudesDeudaPantalla extends StatefulWidget {
  const SolicitudesDeudaPantalla({
    super.key,
    required this.api,
    this.verInicialId = 0,
  });

  final Api api;
  final int verInicialId;

  @override
  State<SolicitudesDeudaPantalla> createState() => _SolicitudesDeudaPantallaState();
}

class _SolicitudesDeudaPantallaState extends State<SolicitudesDeudaPantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  Timer? _debounce;

  bool _cargando = true;
  String? _error;
  bool _esOffline = false;
  String _offlineEn = '';
  bool _puedeAprobar = false;
  bool _veTodas = false;
  double _tasaBcv = 0;

  List<Map<String, dynamic>> _tiposDeuda = const [];
  List<Map<String, dynamic>> _colaboradoresElegibles = const [];
  List<String> _sedes = const [];
  Map<String, dynamic> _kpis = const {};
  List<Map<String, dynamic>> _solicitudes = const [];

  String _estadoFiltro = 'todos';
  String _sedeFiltro = '';
  bool _abrioInicial = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  void _aplicarRespuestaDatos(Map<String, dynamic> r) {
    final sols = aListaDeMapas(r['solicitudes']);
    final sedesRaw = r['sedes'] is List
        ? (r['sedes'] as List).map((e) => aTexto(e).trim()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    _puedeAprobar = aBool(r['puede_aprobar']);
    _veTodas = aBool(r['ve_todas']);
    _tasaBcv = aNum(r['tasa_bcv']);
    _tiposDeuda = aListaDeMapas(r['tipos_deuda']);
    _colaboradoresElegibles = aListaDeMapas(r['colaboradores_elegibles']);
    _sedes = sedesRaw;
    _kpis = aMapa(r['kpis']);
    _solicitudes = sols;
    _esOffline = esRespuestaOffline(r);
    _offlineEn = fechaRespuestaOffline(r);
    _cargando = false;
    _error = null;
  }

  Future<void> _cargar({bool silencioso = false}) async {
    final query = <String, String>{
      'estado': _estadoFiltro,
      if (_sedeFiltro.isNotEmpty) 'sede': _sedeFiltro,
      if (_buscarCtrl.text.trim().isNotEmpty) 'q': _buscarCtrl.text.trim(),
    };
    if (!silencioso) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    }
    if (_solicitudes.isEmpty) {
      final cache = await widget.api.leerCache('/solicitudes-deuda/datos', query: query) ??
          await widget.api.leerCache('/mi-panel/solicitudes-deuda/datos', query: query) ??
          (query.length == 1 && _estadoFiltro == 'todos'
              ? (await widget.api.leerCache('/solicitudes-deuda/datos') ??
                  await widget.api.leerCache('/mi-panel/solicitudes-deuda/datos'))
              : null);
      if (cache != null && aBool(cache['ok']) && mounted && _solicitudes.isEmpty) {
        setState(() => _aplicarRespuestaDatos(cache));
      }
    }
    try {
      final r = await widget.api.get('/solicitudes-deuda/datos', query: query);
      if (!mounted) return;
      if (!aBool(r['ok'])) {
        setState(() {
          _cargando = false;
          if (_solicitudes.isEmpty) {
            _error = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo cargar el listado.';
          }
        });
        return;
      }

      setState(() => _aplicarRespuestaDatos(r));
      final sols = _solicitudes;

      final sinc = ColaEstadoSolicitudesDeuda.de(widget.api);
      for (final s in sols) {
        final sid = aInt(s['id']);
        if (sid > 0) sinc.guardarSnapshot(sid, s, puedeApr: _puedeAprobar);
      }

      if (!_abrioInicial && widget.verInicialId > 0) {
        _abrioInicial = true;
        final objetivo = sols.where((x) => aInt(x['id']) == widget.verInicialId).firstOrNull;
        if (objetivo != null && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _verDetalle(objetivo);
          });
        }
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (_solicitudes.isEmpty) {
          _error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (_solicitudes.isEmpty) {
          _error = 'Error al cargar las solicitudes de deuda.';
        }
      });
    }
  }

  Future<void> _nuevaSolicitud() async {
    final msg = await abrirNuevaSolicitudDeuda(
      context,
      api: widget.api,
      colaboradoresIniciales: _colaboradoresElegibles.isNotEmpty ? _colaboradoresElegibles : null,
      tiposIniciales: _tiposDeuda.isNotEmpty ? _tiposDeuda : null,
      tasaInicial: _tasaBcv > 0 ? _tasaBcv : null,
    );
    if (!mounted || msg == null) return;
    avisoCorto(context, msg);
    await _cargar(silencioso: true);
  }

  Future<void> _aprobarItem(Map<String, dynamic> s) async {
    final nuevo = await pedirYAprobarSolicitudDeuda(
      context,
      api: widget.api,
      solicitud: s,
      tiposDeuda: _tiposDeuda,
    );
    if (!mounted || nuevo == null || nuevo.isEmpty) return;
    ColaEstadoSolicitudesDeuda.de(widget.api).guardarSnapshot(aInt(s['id']), nuevo, puedeApr: true);
    avisoCorto(context, 'Solicitud aprobada y cargada a Deudas.');
    await _cargar(silencioso: true);
  }

  Future<void> _rechazarItem(Map<String, dynamic> s) async {
    final nuevo = await pedirYRechazarSolicitudDeuda(
      context,
      api: widget.api,
      solicitud: s,
    );
    if (!mounted || nuevo == null || nuevo.isEmpty) return;
    ColaEstadoSolicitudesDeuda.de(widget.api).guardarSnapshot(aInt(s['id']), nuevo, puedeApr: true);
    avisoCorto(context, 'Solicitud rechazada.');
    await _cargar(silencioso: true);
  }

  void _verDetalle(Map<String, dynamic> s) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (bCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: _TarjetaItemDashboardDeuda(
            api: widget.api,
            item: s,
            puedeAprobar: _puedeAprobar,
            expandida: true,
            onAprobar: () async {
              Navigator.of(bCtx).pop();
              await _aprobarItem(s);
            },
            onRechazar: () async {
              Navigator.of(bCtx).pop();
              await _rechazarItem(s);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _elegirSede() async {
    final elegida = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(h).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: Icon(_sedeFiltro.isEmpty ? Icons.radio_button_checked : Icons.radio_button_off, color: colorSolicitudDeuda),
                title: const Text('Todas las sedes'),
                onTap: () => Navigator.of(h).pop(''),
              ),
              for (final s in _sedes)
                ListTile(
                  leading: Icon(_sedeFiltro == s ? Icons.radio_button_checked : Icons.radio_button_off, color: colorSolicitudDeuda),
                  title: Text(s),
                  onTap: () => Navigator.of(h).pop(s),
                ),
            ],
          ),
        ),
      ),
    );
    if (elegida == null || !mounted || elegida == _sedeFiltro) return;
    setState(() => _sedeFiltro = elegida);
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final pendCnt = aInt(_kpis['pendientes']);
    final pendUsd = aNum(_kpis['monto_pendiente_usd']);
    final aprMesCnt = aInt(_kpis['aprobadas_mes']);
    final aprMesUsd = aNum(_kpis['monto_aprobado_mes_usd']);
    final rechCnt = aInt(_kpis['rechazadas']);
    final totVis = aInt(_kpis['total_visibles']);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        foregroundColor: pal.tinta,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Solicitudes de carga de deuda', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            Text(
              _veTodas ? 'Todas las sedes · CxP colaboradores' : 'Solicitudes de mi tienda',
              style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargar,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: pal.borde),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('sd_dash_nueva'),
        onPressed: _nuevaSolicitud,
        backgroundColor: colorSolicitudDeuda,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Nueva solicitud', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        color: colorSolicitudDeuda,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 88),
          children: [
            if (_esOffline)
              BannerDatosOffline(
                guardadoEn: _offlineEn,
                alReintentar: _cargar,
              ),
            // KPIs
            Row(
              children: [
                Expanded(
                  child: _KpiTarjetaDeuda(
                    etiqueta: 'Pendientes',
                    valor: '$pendCnt',
                    subtitulo: usd(pendUsd),
                    acento: const Color(0xFFD97706),
                    activo: _estadoFiltro == 'pendiente',
                    onTap: () {
                      setState(() => _estadoFiltro = _estadoFiltro == 'pendiente' ? 'todos' : 'pendiente');
                      _cargar();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _KpiTarjetaDeuda(
                    etiqueta: 'Aprobadas mes',
                    valor: '$aprMesCnt',
                    subtitulo: usd(aprMesUsd),
                    acento: const Color(0xFF16A34A),
                    activo: _estadoFiltro == 'aprobada',
                    onTap: () {
                      setState(() => _estadoFiltro = _estadoFiltro == 'aprobada' ? 'todos' : 'aprobada');
                      _cargar();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _KpiTarjetaDeuda(
                    etiqueta: 'Rechazadas',
                    valor: '$rechCnt',
                    subtitulo: 'Sin cargo',
                    acento: const Color(0xFFDC2626),
                    activo: _estadoFiltro == 'rechazada',
                    onTap: () {
                      setState(() => _estadoFiltro = _estadoFiltro == 'rechazada' ? 'todos' : 'rechazada');
                      _cargar();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _KpiTarjetaDeuda(
                    etiqueta: 'Total visibles',
                    valor: '$totVis',
                    subtitulo: _tasaBcv > 0 ? 'BCV ${formatoMonto(_tasaBcv)}' : 'Solicitudes',
                    acento: colorSolicitudDeuda,
                    activo: _estadoFiltro == 'todos',
                    onTap: () {
                      if (_estadoFiltro != 'todos') {
                        setState(() => _estadoFiltro = 'todos');
                        _cargar();
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Buscador + filtro de sede
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('sd_dash_buscar'),
                    controller: _buscarCtrl,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) {
                      setState(() {});
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 350), _cargar);
                    },
                    decoration: InputDecoration(
                      hintText: 'Buscar colaborador, folio, motivo…',
                      hintStyle: TextStyle(fontSize: 13.5, color: pal.gris2),
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _buscarCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _buscarCtrl.clear();
                                setState(() {});
                                _cargar();
                              },
                            )
                          : null,
                      isDense: true,
                      filled: true,
                      fillColor: pal.tarjeta,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                    ),
                  ),
                ),
                if (_sedes.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('sd_dash_filtro_sede'),
                    onPressed: _elegirSede,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: _sedeFiltro.isNotEmpty ? pal.claro(colorSolicitudDeudaSuave) : pal.tarjeta,
                      foregroundColor: _sedeFiltro.isNotEmpty ? pal.oscuro(colorSolicitudDeudaOscuro) : pal.tinta,
                      side: BorderSide(color: _sedeFiltro.isNotEmpty ? colorSolicitudDeuda : pal.borde),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.storefront_rounded, size: 17),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Text(
                        _sedeFiltro.isEmpty ? 'Sede' : _sedeFiltro,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),

            // Filtros por estado
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final opt in const [
                    ('todos', 'Todas'),
                    ('pendiente', 'Pendientes'),
                    ('aprobada', 'Aprobadas'),
                    ('rechazada', 'Rechazadas'),
                  ]) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: ChoiceChip(
                        key: ValueKey('sd_dash_estado_${opt.$1}'),
                        selected: _estadoFiltro == opt.$1,
                        selectedColor: pal.claro(colorSolicitudDeudaSuave),
                        backgroundColor: pal.tarjeta,
                        side: BorderSide(
                          color: _estadoFiltro == opt.$1 ? colorSolicitudDeuda : pal.borde,
                        ),
                        label: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _estadoFiltro == opt.$1 ? pal.oscuro(colorSolicitudDeudaOscuro) : pal.tinta,
                          ),
                        ),
                        onSelected: (_) {
                          if (_estadoFiltro == opt.$1) return;
                          setState(() => _estadoFiltro = opt.$1);
                          _cargar();
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (_cargando)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: Center(child: CircularProgressIndicator(color: colorSolicitudDeuda)),
              )
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
                child: Column(
                  children: [
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.tinta, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _cargar,
                      style: FilledButton.styleFrom(backgroundColor: colorSolicitudDeuda),
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              )
            else if (_solicitudes.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
                child: Column(
                  children: [
                    const Text('🧾', style: TextStyle(fontSize: 34)),
                    const SizedBox(height: 8),
                    Text(
                      'Sin solicitudes de carga de deuda',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Usa el botón «+ Nueva solicitud» para solicitar cargar una deuda a un colaborador con fotos de soporte.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.38),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < _solicitudes.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _TarjetaItemDashboardDeuda(
                  api: widget.api,
                  item: _solicitudes[i],
                  puedeAprobar: _puedeAprobar,
                  onTap: () => _verDetalle(_solicitudes[i]),
                  onAprobar: () => _aprobarItem(_solicitudes[i]),
                  onRechazar: () => _rechazarItem(_solicitudes[i]),
                ),
              ],
          ],
        ),
      ),
    );
  }
}

class _KpiTarjetaDeuda extends StatelessWidget {
  const _KpiTarjetaDeuda({
    required this.etiqueta,
    required this.valor,
    required this.subtitulo,
    required this.acento,
    required this.activo,
    required this.onTap,
  });

  final String etiqueta;
  final String valor;
  final String subtitulo;
  final Color acento;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: activo ? acento : pal.borde,
              width: activo ? 1.7 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiqueta, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
              const SizedBox(height: 3),
              Text(
                valor,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: pal.oscuro(acento),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: pal.gris,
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

class _TarjetaItemDashboardDeuda extends StatelessWidget {
  const _TarjetaItemDashboardDeuda({
    required this.api,
    required this.item,
    required this.puedeAprobar,
    this.expandida = false,
    this.onTap,
    required this.onAprobar,
    required this.onRechazar,
  });

  final Api api;
  final Map<String, dynamic> item;
  final bool puedeAprobar;
  final bool expandida;
  final VoidCallback? onTap;
  final VoidCallback onAprobar;
  final VoidCallback onRechazar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(item['id']);
    final folio = aTexto(item['folio']).isNotEmpty ? aTexto(item['folio']) : 'SD-$id';
    final est = aTexto(item['estado']).isNotEmpty ? aTexto(item['estado']) : 'pendiente';
    final estLbl = aTexto(item['estado_etiqueta']).isNotEmpty ? aTexto(item['estado_etiqueta']) : est;
    final colabId = aInt(item['colaborador_id']);
    final colabNom = aTexto(item['colaborador_nombre']).isNotEmpty ? aTexto(item['colaborador_nombre']) : 'Colaborador';
    final cargo = aTexto(item['colaborador_cargo']).trim();
    final sede = aTexto(item['sede_nombre']).trim();
    final tipoNom = aTexto(item['tipo_deuda_nombre']).isNotEmpty ? aTexto(item['tipo_deuda_nombre']) : 'Cargo de deuda';

    final tieneApr = item['monto_aprobado_usd'] != null;
    final montoUsd = tieneApr ? aNum(item['monto_aprobado_usd']) : aNum(item['monto_solicitado_usd']);
    final montoBs = tieneApr ? aNum(item['monto_aprobado_bs']) : aNum(item['monto_solicitado_bs']);
    final cuotas = aInt(item['cuotas_sugeridas']) > 0 ? aInt(item['cuotas_sugeridas']) : 1;
    final saldoPrev = aNum(item['saldo_previo_usd']);
    final saldoPost = item['saldo_posterior_usd'] != null ? aNum(item['saldo_posterior_usd']) : (saldoPrev + montoUsd);

    final motivo = aTexto(item['motivo']).trim();
    final obs = aTexto(item['observacion']).trim();
    final fotos = leerFotosSolicitudDeuda(item);
    final solicitadoPor = aTexto(item['solicitado_por']).trim();
    final creadoEn = aTexto(item['creado_en']).trim();
    final resueltoPor = aTexto(item['resuelto_por']).trim();
    final notaRes = aTexto(item['nota_resolucion']).trim();

    final (bgEst, txtEst) = switch (est) {
      'aprobada' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'rechazada' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFFEF3C7), const Color(0xFFB45309)),
    };

    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: ValueKey('sd_dash_item_$id'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: pal.borde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AvatarColaboradorDeuda(
                    api: api,
                    colaboradorId: colabId,
                    nombre: colabNom,
                    fotoUrl: aTexto(item['colaborador_foto']),
                    lado: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              folio,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: pal.oscuro(colorSolicitudDeuda),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: pal.claro(bgEst),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                estLbl,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(txtEst)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          colabNom,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                        ),
                        Text(
                          [if (cargo.isNotEmpty) cargo, if (sede.isNotEmpty) '🏪 $sede'].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: pal.gris),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        usd(montoUsd),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: pal.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (montoBs > 0)
                        Text(
                          bolivares(montoBs),
                          style: TextStyle(
                            fontSize: 11,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      Text(
                        '$cuotas ${cuotas == 1 ? 'cuota' : 'cuotas'} · $tipoNom',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(9)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Deuda: ${usd(saldoPrev)} → ${usd(saldoPost)}',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()])),
                    Text('Por: ${solicitadoPor.isEmpty ? '—' : solicitadoPor}',
                        style: TextStyle(fontSize: 11, color: pal.gris)),
                  ],
                ),
              ),
              if (motivo.isNotEmpty) ...[
                const SizedBox(height: 7),
                Text(
                  motivo,
                  maxLines: expandida ? null : 2,
                  overflow: expandida ? null : TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.35),
                ),
              ],
              if (expandida && obs.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(obs, style: TextStyle(fontSize: 12, color: pal.gris, height: 1.35)),
              ],
              if (fotos.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 58,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: fotos.length,
                    separatorBuilder: (context, index) => const SizedBox(width: 6),
                    itemBuilder: (ctx, idx) {
                      final u = fotos[idx];
                      return GestureDetector(
                        onTap: () => abrirFotosSolicitudDeuda(ctx, api, fotos, inicial: idx, folio: folio),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Container(
                            width: 58,
                            height: 58,
                            color: pal.superficie,
                            child: Image.network(
                              u,
                              headers: u.startsWith(apiBase) ? api.cabeceras : null,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Icon(Icons.image_not_supported_outlined, color: pal.gris),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (est != 'pendiente' && (resueltoPor.isNotEmpty || notaRes.isNotEmpty)) ...[
                const SizedBox(height: 7),
                Text(
                  '${est == 'aprobada' ? '✅ Aprobado' : '❌ Rechazado'}${resueltoPor.isNotEmpty ? ' por $resueltoPor' : ''}${notaRes.isNotEmpty ? ' · $notaRes' : ''}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(txtEst)),
                ),
              ],
              if (est == 'pendiente' && puedeAprobar) ...[
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: SizedBox(
                        height: 35,
                        child: FilledButton(
                          key: ValueKey('sd_dash_aprobar_$id'),
                          onPressed: onAprobar,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                          ),
                          child: const Text('✅ Aprobar y cargar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 35,
                        child: FilledButton(
                          key: ValueKey('sd_dash_rechazar_$id'),
                          onPressed: onRechazar,
                          style: FilledButton.styleFrom(
                            backgroundColor: pal.claro(const Color(0xFFFEE2E2)),
                            foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                          ),
                          child: const Text('❌ Rechazar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (creadoEn.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(creadoEn, textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, color: pal.gris2)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
