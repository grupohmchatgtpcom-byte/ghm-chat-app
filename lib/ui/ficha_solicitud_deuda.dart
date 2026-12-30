import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart' show bolivares, usd;
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/solicitudes_deuda.dart';
import '../pantallas/solicitudes_deuda_form.dart';
import 'apariencia.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Hidratador en lote (`GET /solicitudes-deuda/estado-lote?ids=1,2,3`, equivalente a `public/chat-solicitud-deuda.js`)
/// compartido entre las tarjetas del chat y el dashboard en Mi panel.
class ColaEstadoSolicitudesDeuda {
  ColaEstadoSolicitudesDeuda(this.api);

  final Api api;
  final Set<int> _cola = {};
  final Map<int, Map<String, dynamic>> _snapshots = {};
  final Set<VoidCallback> _oyentes = {};
  bool puedeAprobar = false;
  Timer? _timer;

  static final Expando<ColaEstadoSolicitudesDeuda> _porApi =
      Expando<ColaEstadoSolicitudesDeuda>('cola_estado_solicitudes_deuda');

  static ColaEstadoSolicitudesDeuda de(Api api) {
    var inst = _porApi[api];
    if (inst == null) {
      inst = ColaEstadoSolicitudesDeuda(api);
      _porApi[api] = inst;
    }
    return inst;
  }

  Map<String, dynamic>? snapshotDe(int id) => _snapshots[id];

  void guardarSnapshot(int id, Map<String, dynamic> snap, {bool? puedeApr}) {
    if (id <= 0 || snap.isEmpty) return;
    _snapshots[id] = snap;
    if (puedeApr != null) puedeAprobar = puedeApr;
    for (final fn in List<VoidCallback>.of(_oyentes)) {
      fn();
    }
  }

  void suscribir(int id, VoidCallback oyente) {
    _oyentes.add(oyente);
    if (id > 0) _encolar(id);
  }

  void refrescar(int id) {
    if (id > 0) _encolar(id);
  }

  void _encolar(int id) {
    _cola.add(id);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 120), _despachar);
  }

  void desuscribir(VoidCallback oyente) {
    _oyentes.remove(oyente);
  }

  Future<void> _despachar() async {
    if (_cola.isEmpty) return;
    final ids = (_cola.toList()..sort()).take(50).toList();
    _cola.removeAll(ids);
    try {
      final r = await api.get('/solicitudes-deuda/estado-lote', query: {'ids': ids.join(',')});
      if (!aBool(r['ok'])) return;
      puedeAprobar = aBool(r['puede_aprobar']);
      final items = aMapa(r['items']);
      for (final e in items.entries) {
        final k = int.tryParse(e.key) ?? 0;
        if (k > 0 && e.value is Map) {
          _snapshots[k] = aMapa(e.value);
        }
      }
      for (final fn in List<VoidCallback>.of(_oyentes)) {
        fn();
      }
    } catch (_) {}
  }
}

/// Tarjeta interactiva en el chat para `entidad_tipo == 'solicitud_deuda'` / `clave == 'solicitud_deuda'`
/// («Solicitud de carga de deuda» · Grupo «Deudas de colaboradores»).
class TarjetaSolicitudDeuda extends StatefulWidget {
  const TarjetaSolicitudDeuda({
    super.key,
    required this.ficha,
    required this.c,
  });

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaSolicitudDeuda> createState() => _TarjetaSolicitudDeudaState();
}

class _TarjetaSolicitudDeudaState extends State<TarjetaSolicitudDeuda> {
  late ColaEstadoSolicitudesDeuda _sinc;
  bool _procesando = false;

  int get _id {
    final sId = aInt(widget.ficha.snapshot['id']);
    return sId > 0 ? sId : widget.ficha.entidadId;
  }

  Map<String, dynamic> get _snap => _sinc.snapshotDe(_id) ?? widget.ficha.snapshot;

  @override
  void initState() {
    super.initState();
    _sinc = ColaEstadoSolicitudesDeuda.de(widget.c.api);
    _sinc.suscribir(_id, _alSincronizar);
  }

  @override
  void didUpdateWidget(covariant TarjetaSolicitudDeuda old) {
    super.didUpdateWidget(old);
    if (old.c.api != widget.c.api || old.ficha.entidadId != widget.ficha.entidadId) {
      _sinc.desuscribir(_alSincronizar);
      _sinc = ColaEstadoSolicitudesDeuda.de(widget.c.api);
      _sinc.suscribir(_id, _alSincronizar);
    }
  }

  @override
  void dispose() {
    _sinc.desuscribir(_alSincronizar);
    super.dispose();
  }

  void _alSincronizar() {
    if (mounted) setState(() {});
  }

  Future<void> _aprobar() async {
    if (_procesando) return;
    final id = _id;
    if (id <= 0) return;
    setState(() => _procesando = true);
    final nuevo = await pedirYAprobarSolicitudDeuda(
      context,
      api: widget.c.api,
      solicitud: {..._snap, 'id': id},
    );
    if (!mounted) return;
    setState(() => _procesando = false);
    if (nuevo != null && nuevo.isNotEmpty) {
      _sinc.guardarSnapshot(id, nuevo, puedeApr: true);
      widget.c.alCambiar?.call();
    }
  }

  Future<void> _rechazar() async {
    if (_procesando) return;
    final id = _id;
    if (id <= 0) return;
    setState(() => _procesando = true);
    final nuevo = await pedirYRechazarSolicitudDeuda(
      context,
      api: widget.c.api,
      solicitud: {..._snap, 'id': id},
    );
    if (!mounted) return;
    setState(() => _procesando = false);
    if (nuevo != null && nuevo.isNotEmpty) {
      _sinc.guardarSnapshot(id, nuevo, puedeApr: true);
      widget.c.alCambiar?.call();
    }
  }

  Future<void> _abrirDashboard() async {
    final id = _id;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SolicitudesDeudaPantalla(
          api: widget.c.api,
          verInicialId: id,
        ),
      ),
    );
    if (mounted && id > 0) {
      _sinc.refrescar(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final id = _id;
    final est = aTexto(s['estado']).isNotEmpty ? aTexto(s['estado']) : 'pendiente';
    final folio = aTexto(s['folio']).isNotEmpty ? aTexto(s['folio']) : (id > 0 ? 'SD-${'$id'.padLeft(4, '0')}' : 'SD');
    final colabId = aInt(s['colaborador_id']);
    final colabNombre = aTexto(s['colaborador_nombre']).isNotEmpty ? aTexto(s['colaborador_nombre']) : 'Colaborador';
    final cargo = aTexto(s['colaborador_cargo']).trim();
    final cedula = aTexto(s['colaborador_cedula']).trim();
    final sede = aTexto(s['sede_nombre']).trim();
    final tipoNombre = aTexto(s['tipo_deuda_nombre']).isNotEmpty ? aTexto(s['tipo_deuda_nombre']) : 'Cargo de deuda';

    final tieneAprobado = s['monto_aprobado_usd'] != null;
    final montoSolUsd = aNum(s['monto_solicitado_usd']);
    final montoUsd = tieneAprobado ? aNum(s['monto_aprobado_usd']) : montoSolUsd;
    final montoBs = tieneAprobado ? aNum(s['monto_aprobado_bs']) : aNum(s['monto_solicitado_bs']);
    final cuotas = aInt(s['cuotas_sugeridas']) > 0 ? aInt(s['cuotas_sugeridas']) : 1;
    final cuotaEst = aNum(s['cuota_estimada_usd']) > 0 ? aNum(s['cuota_estimada_usd']) : (montoUsd / cuotas);

    final saldoPrev = aNum(s['saldo_previo_usd']);
    final saldoPost = s['saldo_posterior_usd'] != null ? aNum(s['saldo_posterior_usd']) : (saldoPrev + montoUsd);

    final motivo = aTexto(s['motivo']).trim();
    final observacion = aTexto(s['observacion']).trim();
    final fotos = leerFotosSolicitudDeuda(s);

    final solicitadoPor = aTexto(s['solicitado_por']).trim();
    final creadoEn = aTexto(s['creado_en']).trim();
    final resueltoPor = aTexto(s['resuelto_por']).isNotEmpty ? aTexto(s['resuelto_por']) : 'Administración';
    final resueltoEn = aTexto(s['resuelto_en']).trim();
    final notaRes = aTexto(s['nota_resolucion']).trim();
    final movId = aInt(s['movimiento_id']);

    final (coloresHeader, kickerHeader) = switch (est) {
      'aprobada' => (const [Color(0xFF16A34A), Color(0xFF15803D)], 'CARGA APROBADA · EN DEUDA'),
      'rechazada' => (const [Color(0xFFDC2626), Color(0xFFB91C1C)], 'SOLICITUD RECHAZADA'),
      _ => (const [colorSolicitudDeuda, colorSolicitudDeudaOscuro], 'SOLICITUD DE CARGA DE DEUDA · PENDIENTE'),
    };

    final subColab = [
      if (cargo.isNotEmpty) cargo,
      if (cedula.isNotEmpty) 'CI $cedula',
    ].join(' · ');

    final puedeAccionar = est == 'pendiente' && _sinc.puedeAprobar && id > 0;

    return Container(
      key: ValueKey('ficha_solicitud_deuda_${widget.c.mensajeId > 0 ? widget.c.mensajeId : id}'),
      constraints: const BoxConstraints(maxWidth: 416),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Cabecera
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: coloresHeader,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        kickerHeader,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.92),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Deudas de colaboradores',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    folio,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Cuerpo
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Colaborador
                Row(
                  children: [
                    AvatarColaboradorDeuda(
                      api: widget.c.api,
                      colaboradorId: colabId,
                      nombre: colabNombre,
                      fotoUrl: aTexto(s['colaborador_foto']),
                      lado: 38,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CARGAR DEUDA A:',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: pal.oscuro(colorSolicitudDeuda),
                            ),
                          ),
                          Text(
                            colabNombre,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
                          ),
                          if (subColab.isNotEmpty)
                            Text(
                              subColab,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: pal.gris),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Divider(height: 1, color: pal.borde),
                const SizedBox(height: 8),

                // Monto USD / Bs
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            usd(montoUsd),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: pal.tinta,
                              letterSpacing: -0.4,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (tieneAprobado && (montoUsd - montoSolUsd).abs() > 0.009)
                            Text(
                              'Solicitado: ${usd(montoSolUsd)}',
                              style: TextStyle(fontSize: 11, color: pal.gris),
                            ),
                        ],
                      ),
                      if (montoBs > 0)
                        Text(
                          bolivares(montoBs),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),

                // Chips: Sede, Tipo de deuda, Cuotas
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    if (sede.isNotEmpty)
                      _ChipFichaDeuda(
                        texto: '🏪 $sede',
                        fondo: pal.claro(colorSolicitudDeudaSuave),
                        letra: pal.oscuro(colorSolicitudDeudaOscuro),
                      ),
                    _ChipFichaDeuda(
                      texto: tipoNombre,
                      fondo: pal.superficie,
                      letra: pal.tinta2,
                    ),
                    _ChipFichaDeuda(
                      texto: '$cuotas ${cuotas == 1 ? 'cuota' : 'cuotas'} (~${usd(cuotaEst)})',
                      fondo: pal.superficie,
                      letra: pal.tinta2,
                    ),
                  ],
                ),
                const SizedBox(height: 7),

                // Franja Saldo previo -> Saldo posterior
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 3,
                    children: [
                      Text.rich(
                        TextSpan(
                          style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                          children: [
                            const TextSpan(text: 'Deuda previa: '),
                            TextSpan(text: usd(saldoPrev), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                          ],
                        ),
                      ),
                      Text('→', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.gris)),
                      Text.rich(
                        TextSpan(
                          style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                          children: [
                            TextSpan(text: est == 'aprobada' ? 'Deuda actual: ' : 'Quedaría en: '),
                            TextSpan(
                              text: usd(saldoPost),
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: est == 'aprobada' ? pal.oscuro(const Color(0xFF15803D)) : pal.tinta,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Motivo y observación
                if (motivo.isNotEmpty || observacion.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(9),
                        bottomRight: Radius.circular(9),
                      ),
                      border: const Border(
                        left: BorderSide(color: colorSolicitudDeuda, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (motivo.isNotEmpty)
                          Text.rich(
                            TextSpan(
                              style: TextStyle(fontSize: 12.5, color: pal.tinta2, height: 1.38),
                              children: [
                                TextSpan(text: 'Motivo: ', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                                TextSpan(text: motivo),
                              ],
                            ),
                          ),
                        if (observacion.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(top: motivo.isNotEmpty ? 4 : 0),
                            child: Text(
                              observacion,
                              style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.35),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // Miniaturas de fotos de soporte
                if (fotos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '📷 Soporte adjunto (${fotos.length} ${fotos.length == 1 ? 'foto' : 'fotos'}):',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris),
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 64,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: fotos.length,
                      separatorBuilder: (context, index) => const SizedBox(width: 6),
                      itemBuilder: (ctx, idx) {
                        final u = fotos[idx];
                        return GestureDetector(
                          key: ValueKey('ficha_sd_foto_${id}_$idx'),
                          onTap: () => abrirFotosSolicitudDeuda(ctx, widget.c.api, fotos, inicial: idx, folio: folio),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: pal.superficie,
                                border: Border.all(color: pal.borde),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Image.network(
                                u,
                                headers: u.startsWith(apiBase) ? widget.c.api.cabeceras : null,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Icon(Icons.broken_image_outlined, color: pal.gris),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],

                // Bloque de resolución
                if (est != 'pendiente') ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: pal.claro(est == 'aprobada' ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2)),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          est == 'aprobada'
                              ? '✅ Aprobado por $resueltoPor'
                              : '❌ Rechazado por $resueltoPor',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: pal.oscuro(est == 'aprobada' ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
                          ),
                        ),
                        if (movId > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Cargado automáticamente a Deudas (Mov. #$movId)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: pal.oscuro(const Color(0xFF15803D)),
                              ),
                            ),
                          ),
                        if (notaRes.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              'Nota: $notaRes',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: pal.oscuro(est == 'aprobada' ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
                              ),
                            ),
                          ),
                        if (resueltoEn.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              resueltoEn,
                              style: TextStyle(
                                fontSize: 11,
                                color: pal.oscuro(est == 'aprobada' ? const Color(0xFF15803D) : const Color(0xFFB91C1C)).withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                // Botones de acción para aprobadores
                if (puedeAccionar) ...[
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: SizedBox(
                          height: 36,
                          child: FilledButton(
                            key: ValueKey('ficha_sd_aprobar_$id'),
                            onPressed: _procesando ? null : _aprobar,
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                            ),
                            child: const Text(
                              '✅ Aprobar y cargar deuda',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 36,
                          child: FilledButton(
                            key: ValueKey('ficha_sd_rechazar_$id'),
                            onPressed: _procesando ? null : _rechazar,
                            style: FilledButton.styleFrom(
                              backgroundColor: pal.claro(const Color(0xFFFEE2E2)),
                              foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                              elevation: 0,
                            ),
                            child: const Text(
                              '❌ Rechazar',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 8),
                SizedBox(
                  height: 35,
                  child: OutlinedButton(
                    key: ValueKey('ficha_sd_dashboard_$id'),
                    onPressed: _abrirDashboard,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: pal.superficie,
                      foregroundColor: pal.tinta,
                      side: BorderSide(color: pal.borde),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                    ),
                    child: const Text(
                      '📊 Ver en Dashboard de solicitudes',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),

                const SizedBox(height: 8),
                Divider(height: 1, color: pal.borde),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Solicitó: ${solicitadoPor.isEmpty ? '—' : solicitadoPor}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: pal.gris),
                      ),
                    ),
                    if (creadoEn.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        creadoEn,
                        style: TextStyle(
                          fontSize: 11,
                          color: pal.gris,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipFichaDeuda extends StatelessWidget {
  const _ChipFichaDeuda({
    required this.texto,
    required this.fondo,
    required this.letra,
  });

  final String texto;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        texto,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: letra),
      ),
    );
  }
}
