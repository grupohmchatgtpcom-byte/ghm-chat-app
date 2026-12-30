import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import '../ui/soportes_pedido.dart';
import '../ui/traslado_comun.dart';
import 'solicitud_traslado.dart';

const _tabular = [FontFeature.tabularFigures()];
const _pasosLbl = ['Solicitada', 'Autorizada', 'Preparada', 'Verificada', 'En camino', 'Entregada'];

class TrasladosPanelPantalla extends StatefulWidget {
  const TrasladosPanelPantalla({super.key, required this.api, this.puedeSolicitar = false});

  final Api api;
  final bool puedeSolicitar;

  @override
  State<TrasladosPanelPantalla> createState() => _TrasladosPanelPantallaState();
}

class _TrasladosPanelPantallaState extends State<TrasladosPanelPantalla> {
  String _vista = 'por_hacer';
  int _ubicacionId = 0;
  int _origenId = 0;
  int _destinoId = 0;
  String _periodo = '30d';
  final _buscarCtrl = TextEditingController();
  Timer? _debounce;

  bool _cargando = true;
  String? _error;
  bool _esOffline = false;
  String _offlineEn = '';
  List<Map<String, dynamic>> _ubicaciones = const [];
  List<Map<String, dynamic>> _periodos = const [];
  List<Map<String, dynamic>> _vistas = const [];
  Map<String, dynamic> _conteos = const {};
  List<Map<String, dynamic>> _items = const [];
  bool _puedeSolicitar = false;

  @override
  void initState() {
    super.initState();
    _puedeSolicitar = widget.puedeSolicitar;
    _cargar(inicio: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  void _aplicarDatosLista(Map<String, dynamic> r) {
    if (r['ubicaciones'] is List) _ubicaciones = aListaDeMapas(r['ubicaciones']);
    if (r['periodos'] is List) _periodos = aListaDeMapas(r['periodos']);
    if (r.containsKey('puede_solicitar')) _puedeSolicitar = aBool(r['puede_solicitar']);
    _vista = txt(r, 'vista').isEmpty ? _vista : txt(r, 'vista');
    _vistas = aListaDeMapas(r['vistas']);
    _conteos = aMapa(r['conteos']);
    _items = aListaDeMapas(r['items']);
    _esOffline = esRespuestaOffline(r);
    _offlineEn = fechaRespuestaOffline(r);
  }

  Future<void> _cargar({bool inicio = false}) async {
    final path = inicio && _ubicaciones.isEmpty ? '/mi-panel/traslados/inicio' : '/mi-panel/traslados/datos';
    final q = <String, String>{
      'vista': _vista,
      if (_ubicacionId > 0) 'ubicacion_id': '$_ubicacionId',
      if (_origenId > 0) 'origen_id': '$_origenId',
      if (_destinoId > 0) 'destino_id': '$_destinoId',
      'periodo': _periodo,
      if (_buscarCtrl.text.trim().isNotEmpty) 'q': _buscarCtrl.text.trim(),
    };
    setState(() {
      _cargando = true;
      _error = null;
    });
    if (_items.isEmpty) {
      final cache = await widget.api.leerCache(path, query: q) ??
          (inicio ? await widget.api.leerCache('/mi-panel/traslados/inicio') : null);
      if (cache != null && mounted && _items.isEmpty) {
        setState(() {
          _aplicarDatosLista(cache);
          _cargando = false;
        });
      }
    }
    try {
      final r = exigirExito(await widget.api.get(path, query: q));
      if (!mounted) return;
      setState(() => _aplicarDatosLista(r));
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_items.isEmpty) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      } else if (!e.sinRed) {
        avisoCorto(context, e.mensaje, mal: true);
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  String _nombreUb(int id) {
    if (id <= 0) return 'Todas';
    return txt(_ubicaciones.where((u) => aInt(u['id']) == id).firstOrNull ?? const {}, 'nombre');
  }

  Future<void> _abrirFiltrosUbicacion() async {
    var uTmp = _ubicacionId;
    var oTmp = _origenId;
    var dTmp = _destinoId;
    var pTmp = _periodo;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Filtrar por tienda y ubicación', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  value: uTmp,
                  decoration: InputDecoration(labelText: 'Tienda / Ubicación (origen o destino)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('Todas las ubicaciones / tiendas')),
                    for (final u in _ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(txt(u, 'nombre'))),
                  ],
                  onChanged: (v) => setM(() => uTmp = v ?? 0),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: oTmp,
                  decoration: InputDecoration(labelText: 'Sale de (Origen)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('Cualquier origen')),
                    for (final u in _ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(txt(u, 'nombre'))),
                  ],
                  onChanged: (v) => setM(() => oTmp = v ?? 0),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: dTmp,
                  decoration: InputDecoration(labelText: 'Llega a (Destino / Tienda)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('Cualquier destino / tienda')),
                    for (final u in _ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(txt(u, 'nombre'))),
                  ],
                  onChanged: (v) => setM(() => dTmp = v ?? 0),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: pTmp,
                  decoration: InputDecoration(labelText: 'Período', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
                  items: [
                    for (final p in _periodos) DropdownMenuItem(value: txt(p, 'clave'), child: Text(txt(p, 'nombre'))),
                  ],
                  onChanged: (v) => setM(() => pTmp = v ?? '30d'),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => setM(() {
                        uTmp = 0;
                        oTmp = 0;
                        dTmp = 0;
                        pTmp = '30d';
                      }),
                      child: const Text('Limpiar'),
                    ),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size(140, 46)),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Aplicar filtros'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) {
      setState(() {
        _ubicacionId = uTmp;
        _origenId = oTmp;
        _destinoId = dTmp;
        _periodo = pTmp;
      });
      await _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hayFiltroUb = _ubicacionId > 0 || _origenId > 0 || _destinoId > 0;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.tarjeta,
        title: const Text('Traslados'),
        actions: [
          IconButton(
            icon: Badge(isLabelVisible: hayFiltroUb, child: const Icon(Icons.storefront_outlined)),
            tooltip: 'Filtrar por tienda y ubicación',
            onPressed: _abrirFiltrosUbicacion,
          ),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: () => _cargar()),
        ],
      ),
      floatingActionButton: _puedeSolicitar
          ? FloatingActionButton.extended(
              backgroundColor: cianTraslado,
              foregroundColor: Colors.white,
              onPressed: () async {
                final res = await abrirSolicitudTraslado(context, api: widget.api);
                if (res != null) unawaited(_cargar());
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Solicitar'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => _cargar(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
          children: [
            if (_esOffline)
              BannerDatosOffline(
                guardadoEn: _offlineEn,
                alReintentar: () => _cargar(),
              ),
            // Buscador + chip rápido de tienda
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _buscarCtrl,
                    onChanged: (v) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 240), () => _cargar());
                    },
                    decoration: InputDecoration(
                      hintText: 'Folio, producto o nota…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      filled: true,
                      fillColor: pal.tarjeta,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: Icon(Icons.filter_list_rounded, size: 16, color: hayFiltroUb ? cianTraslado : pal.gris),
                  label: Text(_ubicacionId > 0 ? _nombreUb(_ubicacionId) : (hayFiltroUb ? 'Sede filtrada' : 'Tienda')),
                  onPressed: _abrirFiltrosUbicacion,
                ),
              ],
            ),
            const SizedBox(height: 10),
            // KPIs
            SizedBox(
              height: 68,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final k in const [
                    ('por_hacer', 'Por hacer'),
                    ('por_autorizar', '1 · Autorizar'),
                    ('predespacho', '2 · Predespacho'),
                    ('verificacion', '3 · Verificar'),
                    ('en_ruta', '4 · En camino'),
                    ('alertas', 'Alertas'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _vista = k.$1);
                          _cargar();
                        },
                        child: Container(
                          width: 112,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: _vista == k.$1 ? pal.claro(const Color(0xFFECFEFF)) : pal.tarjeta,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _vista == k.$1 ? cianTraslado : pal.borde, width: _vista == k.$1 ? 1.8 : 1.2),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${aInt(_conteos[k.$1])}',
                                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: k.$1 == 'alertas' && aInt(_conteos[k.$1]) > 0 ? const Color(0xFFB45309) : pal.tinta, fontFeatures: _tabular)),
                              Text(k.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Pestañas etapa
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final v in _vistas)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text('${txt(v, 'nombre')} (${aInt(v['total'])})'),
                        selected: txt(v, 'clave') == _vista,
                        onSelected: (_) {
                          setState(() => _vista = txt(v, 'clave'));
                          _cargar();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (_cargando && _items.isEmpty)
              const CargandoFicha()
            else if (_error != null)
              CargandoFicha(error: _error, alReintentar: _cargar)
            else if (_items.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
                child: Column(
                  children: [
                    Text('Sin traslados en esta vista', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 4),
                    Text('Prueba otra etapa o cambia el filtro de tienda/ubicación.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: pal.gris)),
                  ],
                ),
              )
            else
              for (final it in _items) _TarjetaTrasladoPanel(it: it, api: widget.api, alCambiar: _cargar),
          ],
        ),
      ),
    );
  }
}

class _TarjetaTrasladoPanel extends StatelessWidget {
  const _TarjetaTrasladoPanel({required this.it, required this.api, required this.alCambiar});
  final Map<String, dynamic> it;
  final Api api;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final id = aInt(it['id']);
    final alerta = aBool(it['alerta']);
    final paso = aInt(it['paso']).clamp(1, 6);
    final previews = aListaDeMapas(it['productos_preview']);
    final accion = (it['acciones'] is List ? (it['acciones'] as List).map(aTexto).toList() : const <String>[]).firstOrNull ?? '';
    final accionLbl = switch (accion) {
      'autorizar_traslado' => 'Autorizar / Revisar',
      'apartar_traslado' => 'Predespachar',
      'verificar_traslado' => 'Verificar salida',
      'devolver_traslado' => 'Devolver a predespacho',
      'reenviar_traslado' => 'Reenviar',
      _ => 'Ver detalle',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => TrasladoDetallePanelPantalla(api: api, id: id, alCambiar: alCambiar),
          )),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: alerta ? pal.claro(const Color(0xFFFCD34D)) : pal.borde, width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Pastilla(txt(it, 'folio'), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF334155)),
                    const Spacer(),
                    Pastilla(
                      txt(it, 'estado_label'),
                      fondo: alerta ? const Color(0xFFFEF3C7) : (paso >= 6 ? const Color(0xFFDCFCE7) : const Color(0xFFECFEFF)),
                      letra: alerta ? const Color(0xFFB45309) : (paso >= 6 ? const Color(0xFF15803D) : cianTraslado),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                RutaDeTraslado(origen: txt(it, 'origen'), destino: txt(it, 'destino')),
                const SizedBox(height: 8),
                LineaDePasos(paso: paso, denegado: alerta, compacta: true, etiquetas: _pasosLbl, colorActivo: cianTraslado),
                if (txt(it, 'motivo_alerta').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('⚠️ ${txt(it, 'motivo_alerta')}', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFFB45309)))),
                  ),
                Row(
                  children: [
                    for (final pr in previews) ...[
                      FotoProducto(txt(pr, 'imagen'), lado: 32, nombre: txt(pr, 'producto')),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text('${aInt(it['lineas'])} lín · ${txt(it, 'solicitante')}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(txt(it, 'total_texto'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _tabular)),
                    const SizedBox(width: 6),
                    Text(txt(it, 'hace'), style: TextStyle(fontSize: 12, color: pal.gris)),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => TrasladoDetallePanelPantalla(api: api, id: id, alCambiar: alCambiar),
                      )),
                      child: Text(accionLbl, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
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

/// Detalle y gestión completa de un traslado desde el Dashboard o desde cualquier ficha del chat.
class TrasladoDetallePanelPantalla extends StatefulWidget {
  const TrasladoDetallePanelPantalla({super.key, required this.api, required this.id, this.alCambiar});

  final Api api;
  final int id;
  final VoidCallback? alCambiar;

  @override
  State<TrasladoDetallePanelPantalla> createState() => _TrasladoDetallePanelPantallaState();
}

class _TrasladoDetallePanelPantallaState extends State<TrasladoDetallePanelPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _ocupado = false;
  bool _ajustando = false;
  final _cantAjuste = <int, int>{};
  final _apartado = <int, bool>{};
  final _verificado = <int, bool>{};
  final _motivoCtrl = TextEditingController();
  final _notasCtrl = TextEditingController();
  final _motivoSacarRutaCtrl = TextEditingController();
  final _fotosFactura = <File>[];
  final _fotosProd = <File>[];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _motivoCtrl.dispose();
    _notasCtrl.dispose();
    _motivoSacarRutaCtrl.dispose();
    super.dispose();
  }

  void _aplicarDetalle(Map<String, dynamic> r) {
    for (final l in aListaDeMapas(r['lineas'])) {
      final lid = aInt(l['id']);
      _apartado[lid] = aBool(l['apartado']);
      _verificado[lid] = aBool(l['ok']);
    }
    _d = r;
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final ruta = '/mi-panel/traslados/${widget.id}';
    if (_d == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _d == null) {
        setState(() => _aplicarDetalle(cache));
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (!mounted) return;
      setState(() => _aplicarDetalle(r));
    } on ApiError catch (e) {
      if (mounted && _d == null) setState(() => _error = e.mensaje);
    }
  }

  void _aviso(String m, {bool mal = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  Future<void> _enviarAccion(
    String accion, {
    Map<String, dynamic>? cuerpo,
    bool multipart = false,
    Map<String, String>? campos,
    List<({String campo, File archivo, String nombre, String? tipo})>? archivos,
  }) async {
    setState(() => _ocupado = true);
    try {
      final dynamic rRaw;
      if (multipart) {
        rRaw = await widget.api.enviarConArchivos(
          '/mi-panel/traslados/${widget.id}/$accion',
          campos: campos ?? const {},
          archivos: archivos ?? const [],
        );
      } else {
        rRaw = await widget.api.postJson('/mi-panel/traslados/${widget.id}/$accion', cuerpo ?? const {});
      }
      final r = exigirExito(rRaw);
      if (!mounted) return;
      _aviso(txt(r, 'msg').isEmpty ? 'Actualizado' : txt(r, 'msg'));
      _ajustando = false;
      _fotosFactura.clear();
      _fotosProd.clear();
      _motivoCtrl.clear();
      _notasCtrl.clear();
      if (r['detalle'] is Map<String, dynamic>) {
        setState(() => _d = r['detalle'] as Map<String, dynamic>);
      } else {
        await _cargar();
      }
      widget.alCambiar?.call();
    } on ApiError catch (e) {
      _aviso(e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _sacarDeRuta(Map<String, dynamic> rutaActiva) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post(
        '/mi-panel/rutas/paradas/${aInt(rutaActiva['parada'])}/quitar',
        {'motivo': _motivoSacarRutaCtrl.text.trim()},
      ));
      if (!mounted) return;
      _motivoSacarRutaCtrl.clear();
      _aviso(txt(r, 'msg').isEmpty ? 'Devuelto a Verificación.' : txt(r, 'msg'));
      await _cargar();
      widget.alCambiar?.call();
    } on ApiError catch (e) {
      _aviso(e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final puede = aMapa(d?['puede']);
    final rutaActiva = aMapa(d?['ruta_activa']);
    final lineas = aListaDeMapas(d?['lineas']);
    final hist = aListaDeMapas(d?['historial']);
    final fotosMapa = aMapa(d?['fotos']);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.tarjeta,
        title: Text(d == null ? 'Traslado' : '${txt(d, 'folio')} · ${txt(d, 'estado_label')}'),
        actions: [
          if (d != null && txt(d, 'factura_url').isNotEmpty)
            IconButton(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              tooltip: 'Factura PDF',
              onPressed: () => abrirFacturaTraslado(context, widget.api, id: widget.id, folio: txt(d, 'folio')),
            ),
        ],
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _cargar)
          : ListView(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 40),
              children: [
                if (esRespuestaOffline(d))
                  BannerDatosOffline(
                    guardadoEn: fechaRespuestaOffline(d),
                    alReintentar: _cargar,
                  ),
                RutaDeTraslado(origen: txt(aMapa(d['origen']), 'nombre'), destino: txt(aMapa(d['destino']), 'nombre')),
                const SizedBox(height: 12),
                LineaDePasos(
                  paso: aInt(d['paso']).clamp(1, 6),
                  denegado: aBool(d['alerta']),
                  etiquetas: _pasosLbl,
                  colorActivo: cianTraslado,
                ),
                const SizedBox(height: 14),
                if (d['rechazo'] is Map)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEE2E2)), borderRadius: BorderRadius.circular(12)),
                    child: Text('⛔ Rechazado: ${txt(aMapa(d['rechazo']), 'motivo')}', style: TextStyle(color: pal.oscuro(const Color(0xFF991B1B)), fontWeight: FontWeight.w700)),
                  ),
                if (d['devuelto'] is Map)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(12)),
                    child: Text('↩️ Devuelto al almacén: ${txt(aMapa(d['devuelto']), 'notas')}', style: TextStyle(color: pal.oscuro(const Color(0xFF92400E)), fontWeight: FontWeight.w700)),
                  ),
                if (d['no_entregado'] is Map)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      '⚠️ Devuelto por el chofer${txt(aMapa(d['no_entregado']), 'quien').isEmpty ? '' : ' · ${txt(aMapa(d['no_entregado']), 'quien')}'}: ${txt(aMapa(d['no_entregado']), 'notas')}',
                      style: TextStyle(color: pal.oscuro(const Color(0xFF92400E)), fontWeight: FontWeight.w700),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('PRODUCTOS (${lineas.length})', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris)),
                          const Spacer(),
                          Text('\$ ${aNum(d['total']).toStringAsFixed(2)}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _tabular)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final l in lineas) ...[
                        Row(
                          children: [
                            FotoProducto(txt(l, 'imagen_rel').isNotEmpty ? txt(l, 'imagen_rel') : txt(l, 'imagen'), lado: 44, nombre: txt(l, 'producto')),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(txt(l, 'producto'), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                                  Text('${txt(l, 'sku').isNotEmpty ? 'SKU: ${txt(l, 'sku')} · ' : ''}Stock origen: ${txt(l, 'hay')}',
                                      style: TextStyle(fontSize: 11.5, color: aBool(l['alcanza']) ? const Color(0xFF15803D) : const Color(0xFFB91C1C), fontWeight: FontWeight.w700)),
                                  if (_ajustando)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.remove_circle_outline_rounded),
                                          onPressed: () {
                                            final lid = aInt(l['id']);
                                            final cur = _cantAjuste[lid] ?? aInt(l['cantidad']);
                                            setState(() => _cantAjuste[lid] = cur > 0 ? cur - 1 : 0);
                                          },
                                        ),
                                        Text('${_cantAjuste[aInt(l['id'])] ?? aInt(l['cantidad'])}', style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: _tabular)),
                                        IconButton(
                                          icon: const Icon(Icons.add_circle_outline_rounded),
                                          onPressed: () {
                                            final lid = aInt(l['id']);
                                            final cur = _cantAjuste[lid] ?? aInt(l['cantidad']);
                                            setState(() => _cantAjuste[lid] = cur + 1);
                                          },
                                        ),
                                      ],
                                    ),
                                  if (aBool(puede['apartar']))
                                    CheckboxListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Apartado'),
                                      value: _apartado[aInt(l['id'])] ?? false,
                                      onChanged: (v) => setState(() => _apartado[aInt(l['id'])] = v ?? false),
                                    ),
                                  if (aBool(puede['verificar']))
                                    CheckboxListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Verificado OK'),
                                      value: _verificado[aInt(l['id'])] ?? false,
                                      onChanged: (v) => setState(() => _verificado[aInt(l['id'])] = v ?? false),
                                    ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('${txt(l, 'cantidad')} ${txt(l, 'unidad')}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado), fontFeatures: _tabular)),
                                if (txt(l, 'entrada').isNotEmpty) Text('→ ${txt(l, 'entrada')}', style: TextStyle(fontSize: 11, color: pal.gris)),
                                Text('\$ ${aNum(l['subtotal']).toStringAsFixed(2)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: _tabular)),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 14),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Acciones según permiso
                if (aBool(puede['autorizar'])) ...[
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D), minimumSize: const Size.fromHeight(48)),
                    onPressed: _ocupado
                        ? null
                        : () => _enviarAccion('autorizar', cuerpo: _ajustando ? {'cantidades': {for (final e in _cantAjuste.entries) '${e.key}': e.value}} : {}),
                    child: const Text('Autorizar y facturar', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _ajustando = !_ajustando;
                        if (_ajustando) {
                          for (final l in lineas) {
                            _cantAjuste[aInt(l['id'])] = aInt(l['cantidad']) > 0 ? aInt(l['cantidad']) : 1;
                          }
                        }
                      });
                    },
                    child: Text(_ajustando ? 'Cancelar ajuste' : 'Ajustar cantidades antes de aprobar'),
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: _motivoCtrl, decoration: InputDecoration(labelText: 'Motivo de rechazo (mín. 5 letras)', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
                  const SizedBox(height: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), minimumSize: const Size.fromHeight(46)),
                    onPressed: _ocupado ? null : () => _enviarAccion('rechazar', cuerpo: {'motivo': _motivoCtrl.text.trim()}),
                    child: const Text('Rechazar solicitud'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (aBool(puede['reenviar']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size.fromHeight(48)),
                      onPressed: _ocupado ? null : () => _enviarAccion('reenviar'),
                      child: const Text('Reenviar a Dirección'),
                    ),
                  ),
                if (aBool(puede['facturar']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size.fromHeight(48)),
                      onPressed: _ocupado ? null : () => _enviarAccion('facturar'),
                      child: const Text('Facturar traslado'),
                    ),
                  ),
                if (aBool(puede['apartar'])) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: Text(_fotosFactura.isEmpty ? 'Foto factura (1–3)' : 'Factura (${_fotosFactura.length}/3) ✓'),
                          onPressed: _fotosFactura.length >= 3
                              ? null
                              : () async {
                                  final x = await pedirFoto(context, ImageSource.camera);
                                  if (x != null && _fotosFactura.length < 3) setState(() => _fotosFactura.add(File(x.path)));
                                },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.photo_camera_back_outlined),
                          label: Text('Fotos (${_fotosProd.length}/20)'),
                          onPressed: _fotosProd.length >= 20
                              ? null
                              : () async {
                                  final x = await pedirFoto(context, ImageSource.camera);
                                  if (x != null && _fotosProd.length < 20) setState(() => _fotosProd.add(File(x.path)));
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size.fromHeight(48)),
                    onPressed: _ocupado
                        ? null
                        : () => _enviarAccion(
                              'apartar',
                              multipart: true,
                              campos: {
                                'confirmar': '1',
                                'lineas': jsonEncode({for (final e in _apartado.entries) '${e.key}': {'apartado': e.value ? 1 : 0}}),
                              },
                              archivos: [
                                for (var i = 0; i < _fotosFactura.length; i++)
                                  (
                                    campo: _fotosFactura.length == 1 ? 'foto_factura' : 'foto_factura[]',
                                    archivo: _fotosFactura[i],
                                    nombre: 'factura_${i + 1}.jpg',
                                    tipo: 'image/jpeg',
                                  ),
                                for (var i = 0; i < _fotosProd.length; i++)
                                  (campo: 'fotos[]', archivo: _fotosProd[i], nombre: 'prod_${i + 1}.jpg', tipo: 'image/jpeg'),
                              ],
                            ),
                    child: const Text('Confirmar predespacho'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (aBool(puede['sacar_de_ruta']) && rutaActiva.isNotEmpty) ...[
                  Container(
                    key: const ValueKey('tp_bloque_sacar_ruta'),
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFFEF2F2)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '🚚 En ruta (${txt(rutaActiva, 'nombre')}) con ${txt(rutaActiva, 'chofer').isNotEmpty ? txt(rutaActiva, 'chofer') : txt(d, 'chofer')}',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B))),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Si necesitas devolverla al almacén o cambiar su ruta, sácala primero a Verificación › Por asignar.',
                          style: TextStyle(fontSize: 12, color: pal.tinta2, height: 1.35),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const ValueKey('tp_motivo_sacar_ruta'),
                          controller: _motivoSacarRutaCtrl,
                          enabled: !_ocupado,
                          decoration: InputDecoration(
                            labelText: 'Motivo para devolver a Verificación (opcional)',
                            isDense: true,
                            filled: true,
                            fillColor: pal.tarjeta,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          key: const ValueKey('tp_sacar_de_ruta'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFB91C1C),
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(46),
                          ),
                          onPressed: _ocupado ? null : () => _sacarDeRuta(rutaActiva),
                          child: const Text('↩️ Devolver de la ruta a Verificación', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                ],
                if (aBool(puede['verificar'])) ...[
                  TextField(
                    controller: _notasCtrl,
                    decoration: InputDecoration(
                      labelText: aBool(puede['devolver_predespacho']) ? 'Observación para el almacén (obligatoria)' : 'Observación (obligatoria si devuelves)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (aBool(puede['devolver_predespacho']))
                    FilledButton(
                      key: const ValueKey('tp_devolver_predespacho'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB45309), minimumSize: const Size.fromHeight(46)),
                      onPressed: _ocupado
                          ? null
                          : () {
                              if (_notasCtrl.text.trim().isEmpty) {
                                _aviso('Escribe la observación para el almacén.', mal: true);
                                return;
                              }
                              _enviarAccion('verificar', cuerpo: {
                                'decision': 'rechazar',
                                'notas': _notasCtrl.text.trim(),
                                'lineas': jsonEncode({for (final e in _verificado.entries) '${e.key}': {'ok': e.value ? 1 : 0}}),
                              });
                            },
                      child: const Text('↩️ Devolver al almacén (predespacho)', style: TextStyle(fontWeight: FontWeight.w800)),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15803D), minimumSize: const Size.fromHeight(46)),
                            onPressed: _ocupado
                                ? null
                                : () => _enviarAccion('verificar', cuerpo: {
                                      'decision': 'aprobar',
                                      'notas': _notasCtrl.text.trim(),
                                      'lineas': jsonEncode({for (final e in _verificado.entries) '${e.key}': {'ok': e.value ? 1 : 0}}),
                                    }),
                            child: const Text('Aprobar salida'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB45309), minimumSize: const Size.fromHeight(46)),
                            onPressed: _ocupado
                                ? null
                                : () => _enviarAccion('verificar', cuerpo: {
                                      'decision': 'rechazar',
                                      'notas': _notasCtrl.text.trim(),
                                      'lineas': '{}',
                                    }),
                            child: const Text('Devolver'),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                ],
                SoportesDelPedido(
                  soportes: aListaDeMapas(d['soportes']),
                  fotos: fotosMapa,
                  fotosMini: aMapa(d['fotos_mini']),
                  entregado: txt(d, 'estado') == 'entregado' || aMapa(d['entregado']).isNotEmpty,
                  esTraslado: true,
                  enHoja: true,
                  margen: const EdgeInsets.only(bottom: 14),
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('HISTORIAL NUMERADO DE AVANCE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris)),
                      const SizedBox(height: 8),
                      if (hist.isEmpty)
                        Text('Sin movimientos aún.', style: TextStyle(color: pal.gris))
                      else
                        for (var i = 0; i < hist.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 22,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: pal.claro(const Color(0xFFECFEFF)), shape: BoxShape.circle, border: Border.all(color: pal.claro(const Color(0xFFA5F3FC)))),
                                  child: Text('${i + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado), fontFeatures: _tabular)),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(txt(hist[i], 'label'), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta, fontSize: 13)),
                                      if (txt(hist[i], 'quien').isNotEmpty || txt(hist[i], 'cuando').isNotEmpty)
                                        Text('${txt(hist[i], 'quien')}${txt(hist[i], 'cuando').isNotEmpty ? ' · ${txt(hist[i], 'cuando')}' : ''}',
                                            style: TextStyle(fontSize: 11.5, color: pal.gris)),
                                      if (txt(hist[i], 'notas').isNotEmpty)
                                        Text(txt(hist[i], 'notas'), style: TextStyle(fontSize: 12, color: pal.tinta2)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
