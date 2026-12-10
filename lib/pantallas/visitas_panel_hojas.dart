import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/flujo_caja_ui.dart';
import '../ui/visitas_mapa.dart';
import 'visita_nueva.dart';

// ── Utilidades compartidas de formato ──

String visUsd(num v) => '\$${fcNumero(v.abs(), 2)}';

String visUsdCorto(num v) {
  final n = v.abs();
  return n >= 1000 ? '\$${fcNumero(n, 0)}' : '\$${fcNumero(n, 2)}';
}

String visFechaCorta(String ymd) {
  if (ymd.isEmpty) return '—';
  final p = ymd.length >= 10 ? ymd.substring(0, 10).split('-') : ymd.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : ymd;
}

String visCant(num q) {
  if ((q - q.round()).abs() < 0.001) return fcNumero(q.round(), 0);
  return fcNumero(q, 2);
}

Color visRolColor(FcPaleta p, bool esGerente) =>
    esGerente ? (p.oscuro ? const Color(0xFFC084FC) : const Color(0xFF7E22CE)) : p.tint;

Color visRolFondo(FcPaleta p, bool esGerente) =>
    esGerente ? (p.oscuro ? const Color(0x33A855F7) : const Color(0xFFF3E8FF)) : p.tintSoft;

// ── Contenedor estándar de Bottom Sheet estilo Apple HIG ──

Future<T?> _mostrarHojaVisitas<T>(BuildContext context, {required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = FcPaleta.of(ctx);
      return FractionallySizedBox(
        heightFactor: 0.92,
        child: Container(
          decoration: BoxDecoration(
            color: p.bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: builder(ctx),
        ),
      );
    },
  );
}

class _CabeceraHoja extends StatelessWidget {
  const _CabeceraHoja({required this.titulo, required this.alCerrar});

  final String titulo;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Container(
      color: p.card,
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(color: p.fill2, borderRadius: BorderRadius.circular(999)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Cerrar',
                child: FcToque(
                  alTocar: alCerrar,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                        child: Icon(Icons.close_rounded, size: 18, color: p.label2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelloVis extends StatelessWidget {
  const _SelloVis(this.texto, {required this.fondo, required this.color});

  final String texto;
  final Color fondo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color, fontFeatures: fcTabular),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 1: DETALLE COMPLETO DE UNA VISITA
// ═══════════════════════════════════════════════════════════════════════════

Future<bool?> mostrarHojaDetalleVisita(
  BuildContext context, {
  required Api api,
  required int visitaId,
  required bool puedeGestionar,
}) {
  return _mostrarHojaVisitas<bool>(
    context,
    builder: (ctx) => _HojaDetalleVisita(
      api: api,
      visitaId: visitaId,
      puedeGestionar: puedeGestionar,
    ),
  );
}

class _HojaDetalleVisita extends StatefulWidget {
  const _HojaDetalleVisita({
    required this.api,
    required this.visitaId,
    required this.puedeGestionar,
  });

  final Api api;
  final int visitaId;
  final bool puedeGestionar;

  @override
  State<_HojaDetalleVisita> createState() => _HojaDetalleVisitaState();
}

class _HojaDetalleVisitaState extends State<_HojaDetalleVisita> {
  Map<String, dynamic>? _datos;
  String? _error;
  bool _cargando = true;
  bool _facturasAbiertas = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/detalle/${widget.visitaId}'));
      if (!mounted) return;
      final facs = aMapa(r['cliente'])['facturas_pendientes'];
      final nFacs = facs is List ? facs.length : 0;
      setState(() {
        _datos = r;
        _cargando = false;
        _facturasAbiertas = nFacs > 0 && nFacs <= 3;
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? '${e.avisoCorto}. Revisa tu conexión.' : e.mensaje;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final v = aMapa(_datos?['visita']);
    final c = aMapa(_datos?['cliente']);
    final vId = aInt(v['id']) > 0 ? aInt(v['id']) : widget.visitaId;

    return Column(
      children: [
        _CabeceraHoja(titulo: 'Visita #$vId', alCerrar: () => Navigator.of(context).pop()),
        Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
        Expanded(
          child: _cargando
              ? _EsqueletoHoja(p: p)
              : _error != null
                  ? _ErrorHoja(mensaje: _error!, alReintentar: _cargar, p: p)
                  : _construirContenido(context, p, v, c),
        ),
        if (!_cargando && _error == null) _construirPie(context, p, c),
      ],
    );
  }

  Widget _construirContenido(BuildContext context, FcPaleta p, Map<String, dynamic> v, Map<String, dynamic> c) {
    final esGer = txt(v, 'rol_tipo') == 'gerente';
    final tipo = txt(v, 'tipo');
    final puntua = aBool(v['puntua']);
    final pct = v['porcentaje'] is num ? (v['porcentaje'] as num).toInt() : null;
    final fotos = (v['fotos'] is List ? v['fotos'] as List : const [])
        .map((e) => aMapa(e))
        .where((e) => txt(e, 'url').isNotEmpty)
        .toList();
    final fotosUrls = fotos.map((e) => txt(e, 'url')).toList();
    final fotosTitulos = fotos.map((e) => txt(e, 'titulo')).toList();

    final deudaTotal = aNum(c['deuda_total']);
    final vencidasN = aInt(c['vencidas_n']);
    final vencidasSaldo = aNum(c['vencidas_saldo']);
    final vigentesN = aInt(c['vigentes_n']);
    final facs = (c['facturas_pendientes'] is List ? c['facturas_pendientes'] as List : const [])
        .map((e) => aMapa(e))
        .toList();

    final vLat = v['lat'] is num ? (v['lat'] as num).toDouble() : null;
    final vLng = v['lng'] is num ? (v['lng'] as num).toDouble() : null;
    final cLat = c['lat'] is num ? (c['lat'] as num).toDouble() : null;
    final cLng = c['lng'] is num ? (c['lng'] as num).toDouble() : null;
    final tieneMapa = (vLat != null && vLng != null) || (cLat != null && cLng != null);
    final enRango = v['en_rango'] is bool ? v['en_rango'] as bool : null;
    final distanciaM = v['distancia_m'] is num ? (v['distancia_m'] as num).toInt() : null;
    final confirmoUbi = v['confirmo_ubicacion'] is bool ? v['confirmo_ubicacion'] as bool : null;

    final comprobantes = (v['comprobantes'] is List ? v['comprobantes'] as List : const [])
        .map((e) => aMapa(e))
        .toList();
    final categorias = (v['categorias'] is List ? v['categorias'] as List : const [])
        .map((e) => aMapa(e))
        .toList();

    final Color deudaBg = deudaTotal <= 0.01
        ? p.greenSoft
        : vencidasN > 0
            ? p.redSoft
            : p.orangeSoft;
    final Color deudaFg = deudaTotal <= 0.01
        ? p.greenInk
        : vencidasN > 0
            ? p.redInk
            : p.orangeInk;
    final deudaSub = deudaTotal <= 0.01
        ? 'Cliente solvente hoy'
        : vencidasN > 0
            ? '$vencidasN ${vencidasN == 1 ? 'factura vencida' : 'facturas vencidas'} (${visUsd(vencidasSaldo)})'
            : '$vigentesN factura(s) vigente(s)';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        // Hero cliente + puntaje
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          txt(c, 'nombre').isEmpty ? 'Cliente' : txt(c, 'nombre'),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label, height: 1.25),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${txt(v, 'fecha')} · ${txt(v, 'hora')}${txt(c, 'zona').isNotEmpty ? ' · ${txt(c, 'zona')}' : ''}',
                          style: TextStyle(fontSize: 13, color: p.label2, fontFeatures: fcTabular),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _BadgeScoreVisita(
                    tipo: tipo,
                    puntua: puntua,
                    porcentaje: pct,
                    puntuacion: aInt(v['puntuacion']),
                    totalPuntos: aInt(v['total_puntos']),
                    p: p,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _SelloVis(
                    '${txt(v, 'rol_label')}: ${txt(v, 'visitante')}',
                    fondo: visRolFondo(p, esGer),
                    color: visRolColor(p, esGer),
                  ),
                  if (enRango == true)
                    _SelloVis(
                      'En dirección${distanciaM != null ? ' · $distanciaM m' : ''}',
                      fondo: p.greenSoft,
                      color: p.greenInk,
                    )
                  else if (enRango == false)
                    _SelloVis(
                      'Fuera de rango${distanciaM != null ? ' · $distanciaM m' : ''}',
                      fondo: p.redSoft,
                      color: p.redInk,
                    ),
                  if (confirmoUbi == false)
                    _SelloVis('Declaró estar en otro sitio', fondo: p.orangeSoft, color: p.orangeInk),
                ],
              ),
            ],
          ),
        ),

        // Fotos de la visita
        if (fotosUrls.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 196,
            child: fotosUrls.length == 1
                ? _TarjetaFotoVisita(
                    api: widget.api,
                    url: fotosUrls.first,
                    etiqueta: 'Tocar para ampliar',
                    onTap: () => fcAbrirVisorGaleria(context, widget.api, fotosUrls, inicial: 0, etiquetas: fotosTitulos),
                    p: p,
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: fotosUrls.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, idx) => SizedBox(
                      width: 260,
                      child: _TarjetaFotoVisita(
                        api: widget.api,
                        url: fotosUrls[idx],
                        etiqueta: '${idx + 1} / ${fotosUrls.length}',
                        onTap: () => fcAbrirVisorGaleria(context, widget.api, fotosUrls, inicial: idx, etiquetas: fotosTitulos),
                        p: p,
                      ),
                    ),
                  ),
          ),
        ],

        // Deuda viva y facturas pendientes
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: deudaBg, borderRadius: BorderRadius.circular(14)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Deuda actual del cliente', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: deudaFg)),
                    const SizedBox(height: 2),
                    Text(
                      visUsd(deudaTotal),
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: deudaFg, fontFeatures: fcTabular),
                    ),
                    const SizedBox(height: 2),
                    Text(deudaSub, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: deudaFg)),
                  ],
                ),
              ),
              if (facs.isNotEmpty) ...[
                const SizedBox(height: 10),
                FcToque(
                  alTocar: () => setState(() => _facturasAbiertas = !_facturasAbiertas),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Ver facturas pendientes (${facs.length})',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label),
                          ),
                        ),
                        Icon(
                          _facturasAbiertas ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                          color: p.label2,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_facturasAbiertas) ...[
                  const SizedBox(height: 8),
                  for (var i = 0; i < facs.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                    _FilaFacturaPendiente(
                      factura: facs[i],
                      p: p,
                      onTap: () => mostrarHojaFacturaVisita(
                        context,
                        api: widget.api,
                        txId: aInt(facs[i]['id']),
                        numeroHint: txt(facs[i], 'numero'),
                      ),
                    ),
                  ],
                ],
              ],
            ],
          ),
        ),

        // Observación
        if (txt(v, 'observacion').isNotEmpty) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Observación', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                const SizedBox(height: 6),
                Text(txt(v, 'observacion'), style: TextStyle(fontSize: 14, color: p.label2, height: 1.4)),
              ],
            ),
          ),
        ],

        // Mapa OpenFreeMap con zoom bloqueado al punto exacto
        if (tieneMapa) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text('Ubicación', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
          ),
          MapaVisitaOpenFreeMap(
            visitLat: vLat,
            visitLng: vLng,
            enRango: enRango,
            distanciaM: distanciaM,
            clientLat: cLat,
            clientLng: cLng,
            zona: txt(c, 'zona'),
            mapsUrl: txt(v, 'maps_url').isNotEmpty ? txt(v, 'maps_url') : txt(c, 'maps_url'),
          ),
        ],

        // Comprobantes de esta visita
        if (comprobantes.isNotEmpty) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Comprobantes de esta visita', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                const SizedBox(height: 8),
                for (var i = 0; i < comprobantes.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                  _FilaComprobanteVisita(
                    cp: comprobantes[i],
                    p: p,
                    onAbrir: (txId, folio) => mostrarHojaFacturaVisita(
                      context,
                      api: widget.api,
                      txId: txId,
                      numeroHint: folio,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        // Datos del cliente
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Datos del cliente', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
              const SizedBox(height: 8),
              if (txt(c, 'ci').isNotEmpty)
                _FilaDatoCliente(
                  etiqueta: 'RIF / Cédula',
                  valor: txt(c, 'ci'),
                  copiable: true,
                  p: p,
                ),
              if (txt(c, 'codigo').isNotEmpty)
                _FilaDatoCliente(etiqueta: 'Código', valor: txt(c, 'codigo'), p: p),
              if (txt(c, 'vendedor_cartera').isNotEmpty)
                _FilaDatoCliente(etiqueta: 'Vendedor de cartera', valor: txt(c, 'vendedor_cartera'), p: p),
              if (txt(c, 'direccion').isNotEmpty)
                _FilaDatoCliente(etiqueta: 'Dirección', valor: txt(c, 'direccion'), p: p),
            ],
          ),
        ),

        // Evaluación registrada
        if (categorias.isNotEmpty) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text('Evaluación registrada', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
          ),
          for (final cat in categorias) ...[
            FcGrupo(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txt(cat, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                  const SizedBox(height: 8),
                  for (final rawItem in (cat['items'] is List ? cat['items'] as List : const []))
                    _FilaItemEvaluacion(item: aMapa(rawItem), p: p),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Widget _construirPie(BuildContext context, FcPaleta p, Map<String, dynamic> c) {
    final wa = txt(c, 'whatsapp_url');
    final tel = txt(c, 'telefono');
    final cid = aInt(c['id']);
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.4))),
      ),
      child: Row(
        children: [
          if (wa.isNotEmpty)
            Expanded(
              child: _BotonAccionPie(
                icono: Icons.chat_bubble_outline_rounded,
                etiqueta: 'WhatsApp',
                primario: false,
                onTap: () => abrirEnlace(context, wa),
                p: p,
              ),
            )
          else if (tel.isNotEmpty)
            Expanded(
              child: _BotonAccionPie(
                icono: Icons.phone_outlined,
                etiqueta: 'Llamar',
                primario: false,
                onTap: () => abrirEnlace(context, 'tel:$tel'),
                p: p,
              ),
            ),
          if ((wa.isNotEmpty || tel.isNotEmpty) && widget.puedeGestionar && cid > 0) const SizedBox(width: 10),
          if (widget.puedeGestionar && cid > 0)
            Expanded(
              child: _BotonAccionPie(
                icono: Icons.location_on_outlined,
                etiqueta: 'Visitar cliente',
                primario: true,
                onTap: () async {
                  final ok = await abrirVisita(context, widget.api, cliente: cid);
                  if (ok == true && context.mounted) {
                    Navigator.of(context).pop(true);
                  }
                },
                p: p,
              ),
            )
          else if (wa.isEmpty && tel.isEmpty)
            Expanded(
              child: _BotonAccionPie(
                icono: Icons.close_rounded,
                etiqueta: 'Cerrar',
                primario: false,
                onTap: () => Navigator.of(context).pop(),
                p: p,
              ),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 2: DETALLE DE FACTURA / PEDIDO PENDIENTE + PDF
// ═══════════════════════════════════════════════════════════════════════════

Future<void> mostrarHojaFacturaVisita(
  BuildContext context, {
  required Api api,
  required int txId,
  String numeroHint = '',
}) {
  return _mostrarHojaVisitas<void>(
    context,
    builder: (ctx) => _HojaFacturaVisita(api: api, txId: txId, numeroHint: numeroHint),
  );
}

class _HojaFacturaVisita extends StatefulWidget {
  const _HojaFacturaVisita({required this.api, required this.txId, required this.numeroHint});

  final Api api;
  final int txId;
  final String numeroHint;

  @override
  State<_HojaFacturaVisita> createState() => _HojaFacturaVisitaState();
}

class _HojaFacturaVisitaState extends State<_HojaFacturaVisita> {
  Map<String, dynamic>? _datos;
  String? _error;
  bool _cargando = true;
  bool _descargandoPdf = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/factura/${widget.txId}'));
      if (mounted) {
        setState(() {
          _datos = r;
          _cargando = false;
        });
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? '${e.avisoCorto}. Revisa tu conexión.' : e.mensaje;
        });
      }
    }
  }

  Future<void> _descargarPdf() async {
    if (_descargandoPdf || _datos == null) return;
    final o = aMapa(_datos!['documento']);
    final cli = aMapa(_datos!['cliente']);
    final nombre = '${txt(o, 'tipo')} ${txt(o, 'numero')} - ${txt(cli, 'nombre').isEmpty ? 'cliente' : txt(cli, 'nombre')}.pdf';
    setState(() => _descargandoPdf = true);
    try {
      await fcAbrirPdfOSoporte(
        context,
        widget.api,
        '/api/chat/v1/mi-panel/visitas/factura/${widget.txId}/pdf',
        nombreSugerido: nombre,
      );
    } finally {
      if (mounted) setState(() => _descargandoPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final o = aMapa(_datos?['documento']);
    final titulo = o.isNotEmpty
        ? '${txt(o, 'tipo')} ${txt(o, 'numero')}'
        : (widget.numeroHint.isNotEmpty ? 'Factura ${widget.numeroHint}' : 'Documento #${widget.txId}');

    return Column(
      children: [
        _CabeceraHoja(titulo: titulo, alCerrar: () => Navigator.of(context).pop()),
        Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
        Expanded(
          child: _cargando
              ? _EsqueletoHoja(p: p)
              : _error != null
                  ? _ErrorHoja(mensaje: _error!, alReintentar: _cargar, p: p)
                  : _construirContenido(context, p),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
          decoration: BoxDecoration(
            color: p.card,
            border: Border(top: BorderSide(color: p.sep.withValues(alpha: 0.4))),
          ),
          child: Row(
            children: [
              Expanded(
                child: _BotonAccionPie(
                  icono: Icons.arrow_back_rounded,
                  etiqueta: 'Volver',
                  primario: false,
                  onTap: () => Navigator.of(context).pop(),
                  p: p,
                ),
              ),
              if (!_cargando && _error == null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: _BotonAccionPie(
                    icono: Icons.download_rounded,
                    etiqueta: _descargandoPdf ? 'Preparando...' : 'Descargar PDF',
                    primario: true,
                    onTap: _descargandoPdf ? null : _descargarPdf,
                    p: p,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _construirContenido(BuildContext context, FcPaleta p) {
    final d = _datos!;
    final o = aMapa(d['documento']);
    final cli = aMapa(d['cliente']);
    final mon = txt(d, 'moneda').isEmpty ? '\$' : txt(d, 'moneda');
    String fmtM(num v) => '$mon${fcNumero(v.abs(), 2)}';

    final saldo = aNum(o['saldo']);
    final diasVenc = aInt(o['dias_vencidos']);
    final esPedido = aBool(o['es_pedido']);
    final estTxt = saldo <= 0.009
        ? (esPedido ? txt(o, 'estado') : 'Pagada')
        : diasVenc > 0
            ? 'Vencida · ${diasVenc}d'
            : (txt(o, 'vence').isNotEmpty ? 'Vence ${visFechaCorta(txt(o, 'vence'))}' : txt(o, 'estado'));
    final Color estBg = saldo <= 0.009 ? p.greenSoft : (diasVenc > 0 ? p.redSoft : p.orangeSoft);
    final Color estFg = saldo <= 0.009 ? p.greenInk : (diasVenc > 0 ? p.redInk : p.orangeInk);

    final dto = aMapa(d['descuento']);
    final lineas = (d['lineas'] is List ? d['lineas'] as List : const []).map((e) => aMapa(e)).toList();
    final pagos = (d['pagos'] is List ? d['pagos'] as List : const []).map((e) => aMapa(e)).toList();
    final nota = txt(d, 'nota');
    final unidades = aNum(d['unidades']);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                txt(cli, 'nombre').isEmpty ? 'Cliente' : txt(cli, 'nombre'),
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label),
              ),
              const SizedBox(height: 4),
              Text(
                'Fecha ${visFechaCorta(txt(o, 'fecha'))}${txt(d, 'vendedor').isNotEmpty ? ' · ${txt(d, 'vendedor')}' : ''}',
                style: TextStyle(fontSize: 13, color: p.label2, fontFeatures: fcTabular),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _SelloVis(estTxt, fondo: estBg, color: estFg),
                  if (txt(o, 'negociacion').isNotEmpty)
                    _SelloVis(txt(o, 'negociacion'), fondo: p.tintSoft, color: p.tint),
                  if (txt(o, 'sede').isNotEmpty)
                    _SelloVis(txt(o, 'sede'), fondo: p.fill, color: p.label2),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (ctx, box) {
                  final apilar = box.maxWidth < 290 || MediaQuery.textScalerOf(ctx).scale(14) > 16.5;
                  final kpis = [
                    _KpiFactura(etiqueta: 'Total', valor: fmtM(aNum(o['total'])), fondo: p.card2, color: p.label),
                    _KpiFactura(etiqueta: 'Abonado', valor: fmtM(aNum(o['abonado'])), fondo: p.card2, color: p.label),
                    _KpiFactura(
                      etiqueta: 'Por pagar',
                      valor: saldo > 0.009 ? fmtM(saldo) : 'Pagada',
                      fondo: estBg,
                      color: estFg,
                    ),
                  ];
                  if (apilar) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < kpis.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          kpis[i],
                        ],
                      ],
                    );
                  }
                  return Row(
                    children: [
                      for (var i = 0; i < kpis.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: kpis[i]),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),

        if (dto.isNotEmpty && (aNum(dto['tenia']) > 0 || txt(dto, 'resumen').isNotEmpty)) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        txt(dto, 'titulo').isEmpty ? 'Descuento' : txt(dto, 'titulo'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label),
                      ),
                    ),
                    if (txt(dto, 'etiqueta').isNotEmpty)
                      _SelloVis(
                        txt(dto, 'etiqueta'),
                        fondo: txt(dto, 'estado') == 'perdido'
                            ? p.redSoft
                            : (txt(dto, 'estado') == 'conservado' || txt(dto, 'estado') == 'recuperado' ? p.greenSoft : p.orangeSoft),
                        color: txt(dto, 'estado') == 'perdido'
                            ? p.redInk
                            : (txt(dto, 'estado') == 'conservado' || txt(dto, 'estado') == 'recuperado' ? p.greenInk : p.orangeInk),
                      ),
                  ],
                ),
                if (aNum(dto['tenia']) > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${fmtM(aNum(dto['tenia']))}${aNum(dto['pct']) > 0 ? ' · ${visCant(aNum(dto['pct']))}%' : ''}',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                  ),
                ],
                if (txt(dto, 'resumen').isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(txt(dto, 'resumen'), style: TextStyle(fontSize: 13, color: p.label2)),
                ],
              ],
            ),
          ),
        ],

        // Productos facturados / pedidos
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      esPedido ? 'Lo que se pidió' : 'Productos facturados',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label),
                    ),
                  ),
                  Text(
                    '${lineas.length} ${lineas.length == 1 ? 'prod.' : 'prods.'}${unidades > 0 ? ' · ${visCant(unidades)} uds' : ''}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (lineas.isEmpty)
                Text('Este documento no tiene líneas de producto detalladas.', style: TextStyle(fontSize: 13.5, color: p.label2))
              else
                for (var i = 0; i < lineas.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                  _FilaProductoFactura(api: widget.api, linea: lineas[i], fmtM: fmtM, p: p),
                ],
            ],
          ),
        ),

        // Abonos registrados
        const SizedBox(height: 12),
        FcGrupo(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Abonos registrados', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                  ),
                  Text('${pagos.length}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2, fontFeatures: fcTabular)),
                ],
              ),
              const SizedBox(height: 8),
              if (pagos.isEmpty)
                Text('Sin abonos registrados todavía.', style: TextStyle(fontSize: 13.5, color: p.label2))
              else
                for (var i = 0; i < pagos.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${txt(pagos[i], 'metodo')}${txt(pagos[i], 'referencia').isNotEmpty ? ' · ${txt(pagos[i], 'referencia')}' : ''}',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${visFechaCorta(txt(pagos[i], 'fecha'))}${txt(pagos[i], 'nota').isNotEmpty ? ' · ${txt(pagos[i], 'nota')}' : ''}',
                                style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${aBool(pagos[i]['devolucion']) ? '−' : '+'}${fmtM(aNum(pagos[i]['monto']))}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: aBool(pagos[i]['devolucion']) ? p.redInk : p.greenInk,
                            fontFeatures: fcTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
            ],
          ),
        ),

        if (nota.isNotEmpty) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Nota del vendedor', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
                const SizedBox(height: 6),
                Text(nota, style: TextStyle(fontSize: 13.5, color: p.label2, height: 1.4)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 3: PARADAS DE UNA RUTA ASIGNADA / DEL DÍA
// ═══════════════════════════════════════════════════════════════════════════

Future<bool?> mostrarHojaDetalleRuta(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> ruta,
  required bool puedeGestionar,
}) {
  return _mostrarHojaVisitas<bool>(
    context,
    builder: (ctx) {
      final p = FcPaleta.of(ctx);
      final paradas = (ruta['paradas'] is List ? ruta['paradas'] as List : const []).map((e) => aMapa(e)).toList();
      final rutaId = aInt(ruta['id']);
      return Column(
        children: [
          _CabeceraHoja(titulo: txt(ruta, 'nombre').isEmpty ? 'Ruta' : txt(ruta, 'nombre'), alCerrar: () => Navigator.of(ctx).pop()),
          Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                FcGrupo(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${txt(ruta, 'vendedor')} (${txt(ruta, 'rol_label')})',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        txt(ruta, 'origen') == 'asignada'
                            ? 'Ciclo cada ${aInt(ruta['intervalo_dias'])} días'
                            : txt(ruta, 'fecha_label'),
                        style: TextStyle(fontSize: 13, color: p.label2),
                      ),
                      if (txt(ruta, 'notas').isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(txt(ruta, 'notas'), style: TextStyle(fontSize: 13.5, color: p.label2)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FcGrupo(
                  padding: const EdgeInsets.all(14),
                  child: paradas.isEmpty
                      ? Text('Esta ruta no tiene paradas cargadas.', style: TextStyle(fontSize: 14, color: p.label2))
                      : Column(
                          children: [
                            for (var i = 0; i < paradas.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.35)),
                              _FilaParadaRuta(
                                parada: paradas[i],
                                rutaId: rutaId,
                                api: api,
                                puedeGestionar: puedeGestionar,
                                p: p,
                                alVisitarHecha: () => Navigator.of(ctx).pop(true),
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 4: SELECTOR DE PERSONA (VENDEDOR O GERENTE)
// ═══════════════════════════════════════════════════════════════════════════

Future<({int sigehId, int userId, String nombre})?> mostrarHojaSelectorPersona(
  BuildContext context, {
  required List<Map<String, dynamic>> equipo,
  required int personaIdActual,
}) {
  return _mostrarHojaVisitas<({int sigehId, int userId, String nombre})>(
    context,
    builder: (ctx) {
      final p = FcPaleta.of(ctx);
      return Column(
        children: [
          _CabeceraHoja(titulo: 'Elegir vendedor o gerente', alCerrar: () => Navigator.of(ctx).pop()),
          Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                FcGrupo(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _FilaPersonaOpcion(
                        iniciales: 'All',
                        nombre: 'Todo el equipo',
                        subtitulo: 'Vendedores y gerentes',
                        esGerente: false,
                        seleccionado: personaIdActual == 0,
                        neutro: true,
                        p: p,
                        onTap: () => Navigator.of(ctx).pop((sigehId: 0, userId: 0, nombre: '')),
                      ),
                      for (final per in equipo) ...[
                        Divider(height: 1, indent: 62, color: p.sep.withValues(alpha: 0.35)),
                        _FilaPersonaOpcion(
                          iniciales: txt(per, 'iniciales'),
                          nombre: txt(per, 'nombre'),
                          subtitulo: '${txt(per, 'rol_label')} · ${aInt(per['visitas'])} visitas',
                          esGerente: txt(per, 'rol_tipo') == 'gerente',
                          seleccionado: personaIdActual == aInt(per['sigeh_id']),
                          p: p,
                          onTap: () => Navigator.of(ctx).pop((
                            sigehId: aInt(per['sigeh_id']),
                            userId: aInt(per['user_id']),
                            nombre: txt(per, 'nombre'),
                          )),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// HOJA 5: INICIAR VISITA RÁPIDA (FAB + VISITAR)
// ═══════════════════════════════════════════════════════════════════════════

Future<bool?> mostrarHojaIniciarVisita(BuildContext context, {required Api api}) {
  return _mostrarHojaVisitas<bool>(
    context,
    builder: (ctx) => _HojaIniciarVisita(api: api),
  );
}

class _HojaIniciarVisita extends StatefulWidget {
  const _HojaIniciarVisita({required this.api});

  final Api api;

  @override
  State<_HojaIniciarVisita> createState() => _HojaIniciarVisitaState();
}

class _HojaIniciarVisitaState extends State<_HojaIniciarVisita> {
  final _ctrl = TextEditingController();
  Timer? _deb;
  List<Map<String, dynamic>> _clientes = [];
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _buscar('');
  }

  @override
  void dispose() {
    _deb?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _buscar(String q) async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/visitas/clientes-visitar', query: {'q': q}));
      if (!mounted) return;
      final lista = r['clientes'] is List ? (r['clientes'] as List).map((e) => aMapa(e)).toList() : <Map<String, dynamic>>[];
      setState(() {
        _clientes = lista;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? e.avisoCorto : e.mensaje;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Column(
      children: [
        _CabeceraHoja(titulo: 'Iniciar visita', alCerrar: () => Navigator.of(context).pop()),
        Divider(height: 1, thickness: 0.75, color: p.sep.withValues(alpha: 0.4)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _ctrl,
            onChanged: (v) {
              _deb?.cancel();
              _deb = Timer(const Duration(milliseconds: 240), () => _buscar(v.trim()));
            },
            style: TextStyle(color: p.label, fontSize: 15),
            decoration: InputDecoration(
              hintText: 'Buscar cliente por nombre, RIF o código...',
              hintStyle: TextStyle(color: p.label3, fontSize: 14),
              prefixIcon: Icon(Icons.search_rounded, color: p.label2),
              filled: true,
              fillColor: p.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.4))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.sep.withValues(alpha: 0.4))),
            ),
          ),
        ),
        Expanded(
          child: _cargando
              ? _EsqueletoHoja(p: p)
              : _error != null
                  ? _ErrorHoja(mensaje: _error!, alReintentar: () => _buscar(_ctrl.text.trim()), p: p)
                  : _clientes.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text('Sin clientes que coincidan.', style: TextStyle(color: p.label2, fontSize: 14)),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          itemCount: _clientes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final c = _clientes[i];
                            final deuda = aNum(c['deuda_usd']);
                            final venc = aInt(c['dias_vencidos']);
                            final sub = [
                              txt(c, 'zona'),
                              txt(c, 'vendedor'),
                              txt(c, 'ultima_visita').isNotEmpty ? 'Últ. ${txt(c, 'ultima_visita')}' : 'Sin visita',
                            ].where((s) => s.isNotEmpty).join(' · ');
                            return FcToque(
                              alTocar: () async {
                                final ok = await abrirVisita(context, widget.api, cliente: aInt(c['id']));
                                if (ok == true && context.mounted) {
                                  Navigator.of(context).pop(true);
                                }
                              },
                              child: FcGrupo(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                radio: 16,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            txt(c, 'nombre'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12.5, color: p.label2),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (deuda > 0.01) ...[
                                      const SizedBox(width: 8),
                                      _SelloVis(
                                        visUsdCorto(deuda),
                                        fondo: venc > 0 ? p.redSoft : p.orangeSoft,
                                        color: venc > 0 ? p.redInk : p.orangeInk,
                                      ),
                                    ],
                                    const SizedBox(width: 4),
                                    Icon(Icons.chevron_right_rounded, color: p.label3),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

// ── Piezas internas de hojas ──

class _BadgeScoreVisita extends StatelessWidget {
  const _BadgeScoreVisita({
    required this.tipo,
    required this.puntua,
    required this.porcentaje,
    required this.puntuacion,
    required this.totalPuntos,
    required this.p,
  });

  final String tipo;
  final bool puntua;
  final int? porcentaje;
  final int puntuacion;
  final int totalPuntos;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    if (tipo == 'no_estaba') {
      return _SelloVis('No estaba', fondo: p.redSoft, color: p.redInk);
    }
    if (puntua && porcentaje != null) {
      final bg = porcentaje! >= 70 ? p.greenSoft : (porcentaje! >= 40 ? p.orangeSoft : p.redSoft);
      final fg = porcentaje! >= 70 ? p.greenInk : (porcentaje! >= 40 ? p.orangeInk : p.redInk);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _SelloVis('$porcentaje%', fondo: bg, color: fg),
          const SizedBox(height: 3),
          Text('$puntuacion/$totalPuntos pts', style: TextStyle(fontSize: 11.5, color: p.label3, fontFeatures: fcTabular)),
        ],
      );
    }
    return _SelloVis('Sin evaluar', fondo: p.fill, color: p.label2);
  }
}

class _TarjetaFotoVisita extends StatelessWidget {
  const _TarjetaFotoVisita({
    required this.api,
    required this.url,
    required this.etiqueta,
    required this.onTap,
    required this.p,
  });

  final Api api;
  final String url;
  final String etiqueta;
  final VoidCallback onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: p.card2),
            Image(
              image: fcProveedorImagen(api, url),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Center(child: Icon(Icons.broken_image_outlined, color: p.label3, size: 32)),
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.zoom_in_rounded, size: 14, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(etiqueta, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, fontFeatures: fcTabular)),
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

class _FilaFacturaPendiente extends StatelessWidget {
  const _FilaFacturaPendiente({required this.factura, required this.p, required this.onTap});

  final Map<String, dynamic> factura;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final esVenc = txt(factura, 'estado') == 'vencida';
    final estTxt = esVenc
        ? 'Vencida · ${aInt(factura['dias_vencidos'])}d'
        : 'Vence ${visFechaCorta(txt(factura, 'vence'))}';
    final pagado = aNum(factura['pagado']);
    final abTxt = pagado > 0.01 ? ' · Total ${visUsd(aNum(factura['total']))}' : '';
    return FcToque(
      alTocar: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txt(factura, 'numero'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$estTxt$abTxt',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: esVenc ? p.redInk : p.label2, fontFeatures: fcTabular),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              visUsd(aNum(factura['saldo'])),
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: p.label3),
          ],
        ),
      ),
    );
  }
}

class _FilaComprobanteVisita extends StatelessWidget {
  const _FilaComprobanteVisita({required this.cp, required this.p, required this.onAbrir});

  final Map<String, dynamic> cp;
  final FcPaleta p;
  final void Function(int txId, String folio) onAbrir;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(cp, 'tipo');
    final lbl = tipo == 'cobro' ? 'Cobro' : (tipo == 'cotizacion' ? 'Cotización' : 'Pedido');
    final id = aInt(cp['id']);
    final abrible = tipo != 'cobro' && id > 0;
    final contenido = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$lbl ${txt(cp, 'folio')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label)),
                if (txt(cp, 'estado').isNotEmpty)
                  Text(txt(cp, 'estado'), style: TextStyle(fontSize: 12, color: p.label2)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(visUsd(aNum(cp['total'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular)),
          if (abrible) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: p.label3),
          ],
        ],
      ),
    );
    return abrible ? FcToque(alTocar: () => onAbrir(id, txt(cp, 'folio')), child: contenido) : contenido;
  }
}

class _FilaDatoCliente extends StatelessWidget {
  const _FilaDatoCliente({required this.etiqueta, required this.valor, required this.p, this.copiable = false});

  final String etiqueta;
  final String valor;
  final FcPaleta p;
  final bool copiable;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.label2)),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: copiable
                  ? () {
                      Clipboard.setData(ClipboardData(text: valor));
                      HapticFeedback.selectionClick();
                      ScaffoldMessenger.maybeOf(context)
                        ?..hideCurrentSnackBar()
                        ..showSnackBar(SnackBar(content: Text('$etiqueta copiado: $valor')));
                    }
                  : null,
              child: Text(
                valor,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: copiable ? p.tint : p.label,
                  fontFeatures: fcTabular,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaItemEvaluacion extends StatelessWidget {
  const _FilaItemEvaluacion({required this.item, required this.p});

  final Map<String, dynamic> item;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(item, 'tipo');
    if (tipo == 'si_no') {
      final esSi = aBool(item['es_si']);
      final campos = (item['campos'] is List ? item['campos'] as List : const []).map((e) => aMapa(e)).toList();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(txt(item, 'texto'), style: TextStyle(fontSize: 13.5, color: p.label))),
                const SizedBox(width: 8),
                _SelloVis(txt(item, 'respuesta'), fondo: esSi ? p.greenSoft : p.fill, color: esSi ? p.greenInk : p.label2),
              ],
            ),
            for (final x in campos)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('${txt(x, 'label')}: ${txt(x, 'valor')}', style: TextStyle(fontSize: 12.5, color: p.label2)),
              ),
          ],
        ),
      );
    }
    if (tipo == 'checklist') {
      final marcadas = (item['marcadas'] is List ? item['marcadas'] as List : const []).map(aTexto).where((s) => s.isNotEmpty).toList();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(txt(item, 'texto'), style: TextStyle(fontSize: 13.5, color: p.label))),
                const SizedBox(width: 8),
                _SelloVis('${marcadas.length}/${aInt(item['total_opciones'])}', fondo: p.fill, color: p.label2),
              ],
            ),
            if (marcadas.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(marcadas.join(' · '), style: TextStyle(fontSize: 12.5, color: p.label2)),
              ),
          ],
        ),
      );
    }
    final pct = aInt(item['pct']);
    final bg = pct >= 70 ? p.greenSoft : (pct >= 40 ? p.orangeSoft : p.redSoft);
    final fg = pct >= 70 ? p.greenInk : (pct >= 40 ? p.orangeInk : p.redInk);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(txt(item, 'texto'), style: TextStyle(fontSize: 13.5, color: p.label))),
              const SizedBox(width: 8),
              _SelloVis('${aInt(item['puntos'])}/${aInt(item['max'])}', fondo: bg, color: fg),
            ],
          ),
          if (txt(item, 'observacion').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(txt(item, 'observacion'), style: TextStyle(fontSize: 12.5, color: p.label2)),
            ),
        ],
      ),
    );
  }
}

class _KpiFactura extends StatelessWidget {
  const _KpiFactura({required this.etiqueta, required this.valor, required this.fondo, required this.color});

  final String etiqueta;
  final String valor;
  final Color fondo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color.withValues(alpha: 0.78))),
          const SizedBox(height: 2),
          Text(valor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: color, fontFeatures: fcTabular)),
        ],
      ),
    );
  }
}

class _FilaProductoFactura extends StatelessWidget {
  const _FilaProductoFactura({required this.api, required this.linea, required this.fmtM, required this.p});

  final Api api;
  final Map<String, dynamic> linea;
  final String Function(num) fmtM;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    final img = txt(linea, 'imagen');
    final meta = [
      '${visCant(aNum(linea['cantidad']))}${txt(linea, 'unidad').isNotEmpty ? ' ${txt(linea, 'unidad')}' : ''} × ${fmtM(aNum(linea['precio']))}',
      if (aNum(linea['descuento_pct']) > 0) 'dto. ${visCant(aNum(linea['descuento_pct']))}%',
      if (aNum(linea['devuelto']) > 0) 'dev. ${visCant(aNum(linea['devuelto']))}',
      if (txt(linea, 'sku').isNotEmpty) txt(linea, 'sku'),
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: img.isNotEmpty
                ? Image(
                    image: fcProveedorImagen(api, img),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(Icons.inventory_2_outlined, size: 18, color: p.label3),
                  )
                : Icon(Icons.inventory_2_outlined, size: 18, color: p.label3),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(linea, 'producto'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label, height: 1.25)),
                const SizedBox(height: 2),
                Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(fmtM(aNum(linea['subtotal'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular)),
        ],
      ),
    );
  }
}

class _FilaParadaRuta extends StatelessWidget {
  const _FilaParadaRuta({
    required this.parada,
    required this.rutaId,
    required this.api,
    required this.puedeGestionar,
    required this.p,
    required this.alVisitarHecha,
  });

  final Map<String, dynamic> parada;
  final int rutaId;
  final Api api;
  final bool puedeGestionar;
  final FcPaleta p;
  final VoidCallback alVisitarHecha;

  @override
  Widget build(BuildContext context) {
    final ciclo = txt(parada, 'ciclo');
    final perdidos = aInt(parada['perdidos']);
    final Color bg = ciclo == 'vencido'
        ? p.redSoft
        : (ciclo == 'hoy' || ciclo == 'pronto')
            ? p.orangeSoft
            : (ciclo == 'al_dia' || ciclo == 'visitada')
                ? p.greenSoft
                : p.fill;
    final Color fg = ciclo == 'vencido'
        ? p.redInk
        : (ciclo == 'hoy' || ciclo == 'pronto')
            ? p.orangeInk
            : (ciclo == 'al_dia' || ciclo == 'visitada')
                ? p.greenInk
                : p.label2;
    final estTxt = switch (ciclo) {
      'vencido' => 'Vencido${perdidos > 1 ? ' · $perdidos ciclos' : ''}',
      'hoy' => 'Toca hoy',
      'pronto' => 'En ${aInt(parada['dias'])}d',
      'al_dia' => 'Al día',
      'visitada' => 'Visitada${txt(parada, 'hora_visita').isNotEmpty ? ' ${txt(parada, 'hora_visita')}' : ''}',
      _ => 'Pendiente',
    };
    final deuda = aNum(parada['deuda_usd']);
    final wa = txt(parada, 'whatsapp_url');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${aInt(parada['orden'])}. ${txt(parada, 'nombre')}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _SelloVis(estTxt, fondo: bg, color: fg),
                    if (deuda > 0.01)
                      _SelloVis(
                        'Debe ${visUsdCorto(deuda)}',
                        fondo: aInt(parada['dias_vencidos']) > 0 ? p.redSoft : p.orangeSoft,
                        color: aInt(parada['dias_vencidos']) > 0 ? p.redInk : p.orangeInk,
                      ),
                  ],
                ),
                if (txt(parada, 'nota').isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(txt(parada, 'nota'), style: TextStyle(fontSize: 12.5, color: p.label2)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (wa.isNotEmpty)
                FcToque(
                  alTocar: () => abrirEnlace(context, wa),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
                    child: Icon(Icons.chat_bubble_outline_rounded, size: 17, color: p.label),
                  ),
                ),
              if (puedeGestionar) ...[
                if (wa.isNotEmpty) const SizedBox(width: 6),
                FcToque(
                  alTocar: () async {
                    final ok = await abrirVisita(
                      context,
                      api,
                      cliente: aInt(parada['contact_id']),
                      parada: aInt(parada['id']),
                      ruta: rutaId,
                    );
                    if (ok == true) alVisitarHecha();
                  },
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.label, borderRadius: BorderRadius.circular(999)),
                    child: Text('Visitar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.bg)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FilaPersonaOpcion extends StatelessWidget {
  const _FilaPersonaOpcion({
    required this.iniciales,
    required this.nombre,
    required this.subtitulo,
    required this.esGerente,
    required this.seleccionado,
    required this.p,
    required this.onTap,
    this.neutro = false,
  });

  final String iniciales;
  final String nombre;
  final String subtitulo;
  final bool esGerente;
  final bool seleccionado;
  final bool neutro;
  final FcPaleta p;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        color: seleccionado ? p.fill.withValues(alpha: 0.45) : Colors.transparent,
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: neutro ? p.fill : visRolFondo(p, esGerente),
                shape: BoxShape.circle,
              ),
              child: Text(
                iniciales,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: neutro ? p.label : visRolColor(p, esGerente)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
                  Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular)),
                ],
              ),
            ),
            if (seleccionado) Icon(Icons.check_rounded, color: p.tint, size: 20),
          ],
        ),
      ),
    );
  }
}

class _BotonAccionPie extends StatelessWidget {
  const _BotonAccionPie({
    required this.icono,
    required this.etiqueta,
    required this.primario,
    required this.onTap,
    required this.p,
  });

  final IconData icono;
  final String etiqueta;
  final bool primario;
  final VoidCallback? onTap;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return FcToque(
      alTocar: onTap,
      habilitado: onTap != null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: primario ? p.tint : p.fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, size: 18, color: primario ? Colors.white : p.label),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                etiqueta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: primario ? Colors.white : p.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EsqueletoHoja extends StatelessWidget {
  const _EsqueletoHoja({required this.p});

  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final h in [76.0, 180.0, 96.0]) ...[
          Container(
            height: h,
            decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(18)),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _ErrorHoja extends StatelessWidget {
  const _ErrorHoja({required this.mensaje, required this.alReintentar, required this.p});

  final String mensaje;
  final VoidCallback alReintentar;
  final FcPaleta p;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 36, color: p.label3),
            const SizedBox(height: 10),
            Text(mensaje, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.label2)),
            const SizedBox(height: 14),
            FcToque(
              alTocar: alReintentar,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(color: p.tint, borderRadius: BorderRadius.circular(999)),
                child: const Text('Reintentar', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
