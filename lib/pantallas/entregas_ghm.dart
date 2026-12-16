import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart' show CaraColaborador;
import '../ui/ficha_comun.dart' show CargandoFicha, FotoDeRed, avisoCorto, txt;
import '../ui/ficha_entrega_ghm.dart' show ColaEstadoEntregasGhm;
import 'entregas_ghm_hacer.dart';
import 'visor_imagenes.dart';

const _tealOscuro = Color(0xFF0F766E);
const _tealVivo = Color(0xFF0D9488);
const _tealSuave = Color(0xFFCCFBF1);
const _verdeOk = Color(0xFF15803D);
const _verdeSuave = Color(0xFFDCFCE7);

/// Extrae las URLs completas de las fotos de una entrega (`fotos: [{url, ruta, nombre}]`).
List<({String url, String nombre})> leerFotosEntregaGhm(Map<String, dynamic> snap) {
  final salida = <({String url, String nombre})>[];
  final raw = snap['fotos'];
  if (raw is! List) return salida;
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is Map) {
      final m = aMapa(item);
      final u = aTexto(m['url']).trim().isNotEmpty ? aTexto(m['url']).trim() : aTexto(m['ruta']).trim();
      if (u.isEmpty) continue;
      final nom = aTexto(m['nombre']).trim();
      salida.add((url: urlDelSitio(u), nombre: nom.isNotEmpty ? nom : 'Foto ${i + 1}'));
    } else {
      final u = aTexto(item).trim();
      if (u.isNotEmpty) {
        salida.add((url: urlDelSitio(u), nombre: 'Foto ${i + 1}'));
      }
    }
  }
  return salida;
}

/// Abre el visor a pantalla completa para las fotos de una entrega.
Future<void> abrirGaleriaEntregaGhm(
  BuildContext context,
  Api api,
  List<({String url, String nombre})> fotos, {
  int inicial = 0,
  String folio = '',
}) async {
  if (fotos.isEmpty) return;
  final proveedores = [
    for (final f in fotos) NetworkImage(f.url, headers: api.cabeceras),
  ];
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => VisorImagenes(
        imagenes: proveedores,
        inicial: inicial.clamp(0, proveedores.length - 1),
        titulo: folio.isNotEmpty ? 'Entrega $folio' : 'Soporte de entrega',
      ),
    ),
  );
}

/// Hoja estilo Apple HIG para confirmar la recepción de una entrega (con nota opcional).
/// Devuelve el `item` actualizado si se confirmó, o `null` si se canceló.
Future<Map<String, dynamic>?> pedirYConfirmarEntregaGhm(
  BuildContext context, {
  required Api api,
  required int id,
  String folio = '',
  String deNombre = '',
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaConfirmarRecepcionGhm(
      api: api,
      id: id,
      folio: folio,
      deNombre: deNombre,
    ),
  );
}

class _HojaConfirmarRecepcionGhm extends StatefulWidget {
  const _HojaConfirmarRecepcionGhm({
    required this.api,
    required this.id,
    required this.folio,
    required this.deNombre,
  });

  final Api api;
  final int id;
  final String folio;
  final String deNombre;

  @override
  State<_HojaConfirmarRecepcionGhm> createState() => _HojaConfirmarRecepcionGhmState();
}

class _HojaConfirmarRecepcionGhmState extends State<_HojaConfirmarRecepcionGhm> {
  final TextEditingController _notaCtrl = TextEditingController();
  bool _enviando = false;
  String? _error;

  static const _presets = [
    'Recibido conforme',
    'Recibido completo y verificado',
    'Recibido en oficina / tienda',
  ];

  @override
  void dispose() {
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.postJson(
        '/entregas-ghm/${widget.id}/confirmar',
        {'nota': _notaCtrl.text.trim()},
      );
      if (!aBool(r['ok'])) {
        final msg = aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'No se pudo confirmar la recepción.';
        throw ApiError(422, msg, null, r);
      }
      final item = aMapa(r['item']);
      ColaEstadoEntregasGhm.de(widget.api).guardarSnapshot(widget.id, item);
      if (!mounted) return;
      final msg = aTexto(r['msg']);
      if (msg.isNotEmpty) avisoCorto(context, msg);
      Navigator.of(context).pop(item);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + bottomInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Confirmar recepción${widget.folio.isNotEmpty ? ' · ${widget.folio}' : ''}',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
            ),
            const SizedBox(height: 4),
            Text(
              widget.deNombre.isNotEmpty
                  ? 'Quedará constancia en Entregas GHM de que recibiste lo entregado por ${widget.deNombre}.'
                  : 'Quedará constancia en Entregas GHM de que recibiste esta entrega.',
              style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.gris),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in _presets)
                  ActionChip(
                    label: Text(p, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta)),
                    backgroundColor: pal.superficie,
                    side: BorderSide(color: pal.borde),
                    visualDensity: VisualDensity.compact,
                    onPressed: _enviando
                        ? null
                        : () {
                            _notaCtrl.text = p;
                            _notaCtrl.selection = TextSelection.fromPosition(TextPosition(offset: p.length));
                            setState(() {});
                          },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('entrega_ghm_confirmar_nota'),
              controller: _notaCtrl,
              enabled: !_enviando,
              maxLines: 3,
              minLines: 2,
              maxLength: 500,
              decoration: InputDecoration(
                hintText: 'Observación al recibir (opcional)...',
                hintStyle: TextStyle(fontSize: 13.5, color: pal.gris2),
                counterText: '',
                filled: true,
                fillColor: pal.superficie,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: pal.borde),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: pal.borde),
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C))),
                ),
              ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: const ValueKey('entrega_ghm_confirmar_enviar'),
                onPressed: _enviando ? null : _confirmar,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                ),
                icon: _enviando
                    ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_rounded, size: 20),
                label: Text(
                  _enviando ? 'Confirmando…' : 'Confirmar recibido',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mosaico de «Entregas GHM» en Mi panel (`secciones.entregas_ghm == true`).
class BotonEntregasGhmPanel extends StatefulWidget {
  const BotonEntregasGhmPanel({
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
  State<BotonEntregasGhmPanel> createState() => _BotonEntregasGhmPanelState();
}

class _BotonEntregasGhmPanelState extends State<BotonEntregasGhmPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _resumen = widget.resumenInicial;
    if (_resumen == null) _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonEntregasGhmPanel old) {
    super.didUpdateWidget(old);
    if (widget.resumenInicial != null && widget.resumenInicial != old.resumenInicial) {
      _resumen = widget.resumenInicial;
    } else if (old.vez != widget.vez && widget.resumenInicial == null) {
      _pedir();
    }
  }

  Future<void> _pedir() async {
    try {
      final r = await widget.api.get('/mi-panel/entregas-ghm/resumen');
      if (aBool(r['ok']) && mounted) {
        setState(() => _resumen = r);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final porRecibir = aInt(_resumen?['por_recibir_mias']);
    final hoy = aInt(_resumen?['hoy']);
    final total = aInt(_resumen?['total']);
    final veTodos = aBool(_resumen?['ve_todos']);

    final numeroDestacado = porRecibir > 0 ? porRecibir : hoy;
    final String subtitulo;
    if (_resumen == null) {
      subtitulo = 'Soporte fotográfico interno';
    } else if (porRecibir > 0) {
      subtitulo = porRecibir == 1 ? '1 por confirmar recepción' : '$porRecibir por confirmar recepción';
    } else if (hoy > 0) {
      subtitulo = '$hoy ${hoy == 1 ? 'entrega' : 'entregas'} hoy · $total total';
    } else {
      subtitulo = veTodos ? 'Supervisión · $total registradas' : '$total ${total == 1 ? 'entrega' : 'entregas'}';
    }

    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pal.borde, width: 1.5),
      ),
      child: InkWell(
        key: const ValueKey('mi_panel_entregas_ghm'),
        borderRadius: BorderRadius.circular(14),
        onTap: widget.alTocar,
        child: Padding(
          padding: const EdgeInsets.all(12),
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
                      color: pal.claro(_tealSuave),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Text('📦', style: TextStyle(fontSize: 20)),
                  ),
                  if (_resumen != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: porRecibir > 0
                            ? pal.claro(const Color(0xFFFEF3C7))
                            : pal.claro(_tealSuave),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$numeroDestacado',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: porRecibir > 0
                              ? pal.oscuro(const Color(0xFFB45309))
                              : pal.oscuro(_tealOscuro),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Entregas GHM',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
              ),
              const SizedBox(height: 3),
              Text(
                subtitulo,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: porRecibir > 0 ? FontWeight.w700 : FontWeight.w500,
                  color: porRecibir > 0 ? pal.oscuro(const Color(0xFFB45309)) : pal.gris,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashboard nativo estilo Apple HIG de «Entregas GHM» (para Mi panel y «📦 Ver detalle» de las fichas).
class EntregasGhmPantalla extends StatefulWidget {
  const EntregasGhmPantalla({
    super.key,
    required this.api,
    this.verInicialId = 0,
    this.convId = 0,
  });

  final Api api;
  final int verInicialId;
  final int convId;

  @override
  State<EntregasGhmPantalla> createState() => _EntregasGhmPantallaState();
}

class _EntregasGhmPantallaState extends State<EntregasGhmPantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  Timer? _debounce;

  bool _cargando = true;
  String? _error;
  bool _veTodos = false;
  Map<String, dynamic> _kpis = const {};
  List<Map<String, dynamic>> _items = const [];

  String _alcance = 'todas'; // todas | enviadas | recibidas
  String _estado = ''; // '' | entregada | recibida
  String _busqueda = '';
  int _pendienteVerId = 0;
  bool _huboCambios = false;

  @override
  void initState() {
    super.initState();
    _pendienteVerId = widget.verInicialId;
    _cargar();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool silencioso = false}) async {
    if (!silencioso) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    }
    try {
      final r = await widget.api.get(
        '/entregas-ghm/lista',
        query: {
          'alcance': _alcance,
          if (_estado.isNotEmpty) 'estado': _estado,
          if (_busqueda.trim().isNotEmpty) 'q': _busqueda.trim(),
        },
      );
      if (!aBool(r['ok'])) {
        throw ApiError(422, 'No se pudieron cargar las entregas.');
      }
      if (!mounted) return;
      final items = aListaDeMapas(r['items']);
      setState(() {
        _veTodos = aBool(r['ve_todos']);
        _kpis = aMapa(r['kpis']);
        _items = items;
        _cargando = false;
        _error = null;
      });

      if (_pendienteVerId > 0) {
        final objetivo = _pendienteVerId;
        _pendienteVerId = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _abrirDetallePorId(objetivo);
        });
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _cargando = false;
      });
    }
  }

  Future<void> _abrirDetallePorId(int id) async {
    Map<String, dynamic>? encontrado;
    for (final it in _items) {
      if (aInt(it['id']) == id || aInt(it['entrega_id']) == id) {
        encontrado = it;
        break;
      }
    }
    if (encontrado == null) {
      try {
        final r = await widget.api.get('/entregas-ghm/$id');
        if (aBool(r['ok']) && r['item'] is Map) {
          encontrado = aMapa(r['item']);
        }
      } on ApiError catch (e) {
        if (mounted) avisoCorto(context, e.mensaje, mal: true);
        return;
      }
    }
    if (encontrado != null && mounted) {
      await _mostrarHojaDetalle(encontrado);
    }
  }

  Future<void> _mostrarHojaDetalle(Map<String, dynamic> inicial) async {
    final actualizado = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _HojaDetalleEntregaGhm(
        api: widget.api,
        entregaInicial: inicial,
      ),
    );
    if (actualizado != null && mounted) {
      _huboCambios = true;
      await _cargar(silencioso: true);
    }
  }

  Future<void> _crearNueva() async {
    final msg = await abrirHacerEntrega(
      context,
      api: widget.api,
      conv: widget.convId,
      desdeDashboard: true,
    );
    if (msg != null && mounted) {
      _huboCambios = true;
      avisoCorto(context, msg);
      await _cargar(silencioso: true);
    }
  }

  void _alBuscar(String valor) {
    setState(() => _busqueda = valor);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 240), () {
      if (mounted) _cargar(silencioso: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_huboCambios);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.pantalla(pal.superficie),
          leading: IconButton(
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => Navigator.of(context).pop(_huboCambios),
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('📦', style: TextStyle(fontSize: 18)),
                  SizedBox(width: 6),
                  Text('Entregas GHM', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ],
              ),
              Text(
                _veTodos ? 'Supervisión · Todas las entregas' : 'Tus entregas enviadas y recibidas',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: pal.gris),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: FilledButton.icon(
                key: const ValueKey('entregas_ghm_btn_nueva'),
                onPressed: _crearNueva,
                style: FilledButton.styleFrom(
                  backgroundColor: _tealOscuro,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                  minimumSize: const Size(0, 36),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Hacer entrega', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
          bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1)),
        ),
        body: RefreshIndicator(
          onRefresh: () => _cargar(silencioso: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 36),
            children: [
              // KPIs
              Row(
                children: [
                  Expanded(
                    child: _TarjetaKpi(
                      etiqueta: 'Total',
                      valor: aInt(_kpis['total']),
                      colorValor: pal.oscuro(_tealOscuro),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: _TarjetaKpi(
                      etiqueta: 'Hoy',
                      valor: aInt(_kpis['hoy']),
                      colorValor: pal.tinta,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: _TarjetaKpi(
                      etiqueta: 'Recibidas',
                      valor: aInt(_kpis['recibidas']),
                      colorValor: pal.oscuro(_verdeOk),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),

              // Control segmentado iOS: Todas | Enviadas | Recibidas
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: pal.gris2.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    for (final seg in const [
                      ('todas', 'Todas'),
                      ('enviadas', 'Enviadas'),
                      ('recibidas', 'Recibidas'),
                    ])
                      Expanded(
                        child: GestureDetector(
                          key: ValueKey('entregas_ghm_seg_${seg.$1}'),
                          onTap: () {
                            if (_alcance == seg.$1) return;
                            setState(() => _alcance = seg.$1);
                            _cargar();
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _alcance == seg.$1 ? pal.tarjeta : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: _alcance == seg.$1
                                  ? const [BoxShadow(color: Color(0x14000000), blurRadius: 4, offset: Offset(0, 1))]
                                  : null,
                            ),
                            child: Text(
                              seg.$2,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _alcance == seg.$1 ? pal.tinta : pal.gris,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 11),

              // Buscador
              TextField(
                key: const ValueKey('entregas_ghm_buscar'),
                controller: _buscarCtrl,
                onChanged: _alBuscar,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Buscar folio, persona, cargo o nota...',
                  hintStyle: TextStyle(fontSize: 14, color: pal.gris2),
                  prefixIcon: Icon(Icons.search_rounded, size: 20, color: pal.gris),
                  suffixIcon: _busqueda.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar',
                          icon: Icon(Icons.cancel_rounded, size: 18, color: pal.gris),
                          onPressed: () {
                            _buscarCtrl.clear();
                            _alBuscar('');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: pal.tarjeta,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: pal.borde),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: pal.borde),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _tealVivo, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Chips de estado
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final ch in const [
                    ('', 'Todas'),
                    ('entregada', 'Entregadas'),
                    ('recibida', 'Recibidas'),
                  ])
                    ChoiceChip(
                      key: ValueKey('entregas_ghm_chip_${ch.$1.isEmpty ? 'todas' : ch.$1}'),
                      label: Text(ch.$2),
                      selected: _estado == ch.$1,
                      onSelected: (_) {
                        if (_estado == ch.$1) return;
                        setState(() => _estado = ch.$1);
                        _cargar();
                      },
                      selectedColor: pal.tinta,
                      backgroundColor: pal.tarjeta,
                      side: BorderSide(color: _estado == ch.$1 ? pal.tinta : pal.borde),
                      labelStyle: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _estado == ch.$1 ? pal.tarjeta : pal.gris,
                      ),
                      showCheckmark: false,
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Contenido del listado
              if (_cargando)
                const Padding(
                  padding: EdgeInsets.only(top: 28),
                  child: CargandoFicha(),
                )
              else if (_error != null)
                CargandoFicha(error: _error, alReintentar: _cargar)
              else if (_items.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 42),
                  decoration: BoxDecoration(
                    color: pal.tarjeta,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Column(
                    children: [
                      const Text('📦', style: TextStyle(fontSize: 38)),
                      const SizedBox(height: 8),
                      Text(
                        'Sin entregas por mostrar',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Cuando registres o recibas una entrega, aparecerá aquí con su foto y soporte.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35),
                      ),
                    ],
                  ),
                )
              else
                for (final it in _items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _TarjetaFeedEntrega(
                      api: widget.api,
                      item: it,
                      alTocar: () => _mostrarHojaDetalle(it),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaKpi extends StatelessWidget {
  const _TarjetaKpi({
    required this.etiqueta,
    required this.valor,
    required this.colorValor,
  });

  final String etiqueta;
  final int valor;
  final Color colorValor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$valor',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: colorValor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            etiqueta,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris),
          ),
        ],
      ),
    );
  }
}

class _TarjetaFeedEntrega extends StatelessWidget {
  const _TarjetaFeedEntrega({
    required this.api,
    required this.item,
    required this.alTocar,
  });

  final Api api;
  final Map<String, dynamic> item;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final fotos = leerFotosEntregaGhm(item);
    final esRecibida = txt(item, 'estado') == 'recibida';
    final folio = txt(item, 'folio').isNotEmpty ? txt(item, 'folio') : 'ENT-${aInt(item['id'])}';
    final nota = txt(item, 'nota');
    final paraSub = txt(item, 'para_cargo').isNotEmpty
        ? txt(item, 'para_cargo')
        : (txt(item, 'para_empresa').isNotEmpty ? txt(item, 'para_empresa') : 'Entrega interna');

    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('entrega_ghm_item_${aInt(item['id'])}'),
        onTap: alTocar,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.borde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Foto hero 16:10
              AspectRatio(
                aspectRatio: 16 / 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(color: const Color(0xFF0F172A)),
                    if (fotos.isNotEmpty)
                      FotoDeRed(
                        fotos.first.url,
                        cabeceras: api.cabeceras,
                      ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xC70F172A),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          folio,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: esRecibida ? _verdeSuave : _tealSuave,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          esRecibida ? '✓ Recibida' : 'Entregada',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: esRecibida ? _verdeOk : _tealOscuro,
                          ),
                        ),
                      ),
                    ),
                    if (fotos.length > 1)
                      Positioned(
                        bottom: 10,
                        right: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xBF0F172A),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '📷 ${fotos.length}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _PersonaMini(
                            api: api,
                            etiqueta: 'DE',
                            nombre: txt(item, 'de_nombre'),
                            foto: txt(item, 'de_foto'),
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Text('→', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: _tealVivo)),
                        ),
                        Expanded(
                          child: _PersonaMini(
                            api: api,
                            etiqueta: 'PARA',
                            nombre: txt(item, 'para_nombre'),
                            foto: txt(item, 'para_foto'),
                          ),
                        ),
                      ],
                    ),
                    if (nota.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        nota,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, height: 1.35, color: pal.tinta),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Divider(height: 1, color: pal.rayaSuave),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            paraSub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: pal.gris),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          txt(item, 'fecha_corta'),
                          style: TextStyle(fontSize: 11.5, color: pal.gris),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PersonaMini extends StatelessWidget {
  const _PersonaMini({
    required this.api,
    required this.etiqueta,
    required this.nombre,
    required this.foto,
  });

  final Api api;
  final String etiqueta;
  final String nombre;
  final String foto;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        CaraColaborador(api: api, foto: foto, nombre: nombre, lado: 32),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                etiqueta,
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: pal.gris2, letterSpacing: 0.4),
              ),
              Text(
                nombre.isNotEmpty ? nombre : '—',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HojaDetalleEntregaGhm extends StatefulWidget {
  const _HojaDetalleEntregaGhm({
    required this.api,
    required this.entregaInicial,
  });

  final Api api;
  final Map<String, dynamic> entregaInicial;

  @override
  State<_HojaDetalleEntregaGhm> createState() => _HojaDetalleEntregaGhmState();
}

class _HojaDetalleEntregaGhmState extends State<_HojaDetalleEntregaGhm> {
  late Map<String, dynamic> _it;
  int _fotoActiva = 0;

  @override
  void initState() {
    super.initState();
    _it = widget.entregaInicial;
  }

  Future<void> _confirmar() async {
    final id = aInt(_it['id']) > 0 ? aInt(_it['id']) : aInt(_it['entrega_id']);
    if (id <= 0) return;
    final nuevo = await pedirYConfirmarEntregaGhm(
      context,
      api: widget.api,
      id: id,
      folio: txt(_it, 'folio'),
      deNombre: txt(_it, 'de_nombre'),
    );
    if (nuevo != null && mounted) {
      setState(() => _it = nuevo);
      Navigator.of(context).pop(nuevo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fotos = leerFotosEntregaGhm(_it);
    final idxSeguro = fotos.isEmpty ? 0 : _fotoActiva.clamp(0, fotos.length - 1);
    final esRecibida = txt(_it, 'estado') == 'recibida';
    final puedeConfirmar = !esRecibida && aBool(_it['puede_confirmar']);
    final folio = txt(_it, 'folio').isNotEmpty ? txt(_it, 'folio') : 'Entrega';
    final nota = txt(_it, 'nota');
    final paraSub = [txt(_it, 'para_cargo'), txt(_it, 'para_empresa')].where((s) => s.isNotEmpty).join(' · ');

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.90),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$folio · ${esRecibida ? 'Recibida' : 'Entregada'}',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (fotos.isNotEmpty) ...[
                      GestureDetector(
                        onTap: () => abrirGaleriaEntregaGhm(context, widget.api, fotos, inicial: idxSeguro, folio: folio),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            constraints: const BoxConstraints(maxHeight: 330, minHeight: 190),
                            color: const Color(0xFF0F172A),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Image.network(
                                  fotos[idxSeguro].url,
                                  headers: widget.api.cabeceras,
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Padding(
                                    padding: EdgeInsets.all(32),
                                    child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 40),
                                  ),
                                ),
                                Positioned(
                                  bottom: 10,
                                  right: 10,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xC70F172A),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '🔍 Ampliar (${idxSeguro + 1}/${fotos.length})',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (fotos.length > 1) ...[
                        const SizedBox(height: 9),
                        SizedBox(
                          height: 58,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: fotos.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final activa = i == idxSeguro;
                              return GestureDetector(
                                onTap: () => setState(() => _fotoActiva = i),
                                child: Container(
                                  width: 72,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: activa ? _tealVivo : pal.borde,
                                      width: activa ? 2.2 : 1,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: FotoDeRed(fotos[i].url, cabeceras: widget.api.cabeceras),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],

                    // Tarjetas De / Para
                    _TarjetaPersonaDetalle(
                      api: widget.api,
                      etiqueta: 'DE (QUIEN ENTREGÓ)',
                      nombre: txt(_it, 'de_nombre'),
                      subtitulo: txt(_it, 'de_cargo'),
                      foto: txt(_it, 'de_foto'),
                    ),
                    const SizedBox(height: 10),
                    _TarjetaPersonaDetalle(
                      api: widget.api,
                      etiqueta: 'PARA (DESTINATARIO)',
                      nombre: txt(_it, 'para_nombre'),
                      subtitulo: paraSub,
                      foto: txt(_it, 'para_foto'),
                    ),

                    if (nota.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                        decoration: BoxDecoration(
                          color: pal.superficie,
                          borderRadius: const BorderRadius.only(
                            topRight: Radius.circular(12),
                            bottomRight: Radius.circular(12),
                          ),
                          border: const Border(left: BorderSide(color: _tealVivo, width: 3.5)),
                        ),
                        child: Text(
                          nota,
                          style: TextStyle(fontSize: 14, height: 1.4, color: pal.tinta),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                    Text(
                      'Registrada el ${txt(_it, 'fecha_corta')}',
                      style: TextStyle(fontSize: 12.5, color: pal.gris),
                    ),

                    if (esRecibida) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: pal.claro(_verdeSuave),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '✅ Recibido por ${txt(_it, 'recibida_por_nombre').isNotEmpty ? txt(_it, 'recibida_por_nombre') : txt(_it, 'para_nombre')}'
                              '${txt(_it, 'recibida_en').isNotEmpty ? ' · ${txt(_it, 'recibida_en')}' : ''}',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_verdeOk)),
                            ),
                            if (txt(_it, 'recibida_nota').isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  txt(_it, 'recibida_nota'),
                                  style: TextStyle(fontSize: 13, color: pal.oscuro(_verdeOk)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ] else if (puedeConfirmar) ...[
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 48,
                        child: FilledButton.icon(
                          key: const ValueKey('entrega_ghm_detalle_confirmar'),
                          onPressed: _confirmar,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                          ),
                          icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                          label: const Text(
                            'Confirmar que recibí esta entrega',
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaPersonaDetalle extends StatelessWidget {
  const _TarjetaPersonaDetalle({
    required this.api,
    required this.etiqueta,
    required this.nombre,
    required this.subtitulo,
    required this.foto,
  });

  final Api api;
  final String etiqueta;
  final String nombre;
  final String subtitulo;
  final String foto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          CaraColaborador(api: api, foto: foto, nombre: nombre, lado: 44),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  etiqueta,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.4),
                ),
                const SizedBox(height: 1),
                Text(
                  nombre.isNotEmpty ? nombre : '—',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                ),
                if (subtitulo.isNotEmpty)
                  Text(
                    subtitulo,
                    style: TextStyle(fontSize: 12, color: pal.gris),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
