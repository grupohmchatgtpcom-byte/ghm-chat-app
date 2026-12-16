import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show bolivares, usd;
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/verificacion_pagos_tienda.dart';
import 'apariencia.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Sincronizador por lotes (`?ids=1,2,3`, igual a `chat-verificacion-pago-tienda.js`) para actualizar en vivo
/// el estado de cada ficha y saber si quien mira tiene permiso `puede_verificar`.
class _ColaEstadoVpt {
  _ColaEstadoVpt(this.api);

  final Api api;
  final Set<int> _cola = {};
  final Map<int, Map<String, dynamic>> _snapshots = {};
  final Set<VoidCallback> _oyentes = {};
  bool? puedeVerificar;
  Timer? _timer;

  static final Expando<_ColaEstadoVpt> _porApi = Expando<_ColaEstadoVpt>('cola_estado_vpt');

  static _ColaEstadoVpt de(Api api) {
    var inst = _porApi[api];
    if (inst == null) {
      inst = _ColaEstadoVpt(api);
      _porApi[api] = inst;
    }
    return inst;
  }

  Map<String, dynamic>? snapshotDe(int id) => _snapshots[id];

  void guardarSnapshot(int id, Map<String, dynamic> snap, {bool? puedeVer}) {
    if (id <= 0) return;
    _snapshots[id] = snap;
    if (puedeVer != null) puedeVerificar = puedeVer;
    for (final fn in List<VoidCallback>.of(_oyentes)) {
      fn();
    }
  }

  void suscribir(int id, VoidCallback oyente) {
    _oyentes.add(oyente);
    if (id > 0) {
      _cola.add(id);
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 160), _despachar);
    }
  }

  void desuscribir(VoidCallback oyente) {
    _oyentes.remove(oyente);
  }

  Future<void> _despachar() async {
    if (_cola.isEmpty) return;
    final ids = _cola.take(50).toList();
    _cola.removeAll(ids);
    try {
      final r = await api.get('/verificacion-pagos-tienda/estado', query: {'ids': ids.join(',')});
      if (!aBool(r['ok'])) return;
      puedeVerificar = aBool(r['puede_verificar']);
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

/// Ficha interactiva en el chat para `entidad_tipo == 'verificacion_pago_tienda'`
/// (Transferencia Banesco El Rey · Grupo «Verificación de pagos tiendas» #315).
class TarjetaVerificacionPagoTienda extends StatefulWidget {
  const TarjetaVerificacionPagoTienda({
    super.key,
    required this.ficha,
    required this.c,
  });

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaVerificacionPagoTienda> createState() => _TarjetaVerificacionPagoTiendaState();
}

class _TarjetaVerificacionPagoTiendaState extends State<TarjetaVerificacionPagoTienda> {
  late _ColaEstadoVpt _sinc;

  int get _id {
    final sId = aInt(widget.ficha.snapshot['id']);
    return sId > 0 ? sId : widget.ficha.entidadId;
  }

  @override
  void initState() {
    super.initState();
    _sinc = _ColaEstadoVpt.de(widget.c.api);
    _sinc.suscribir(_id, _alSincronizar);
  }

  @override
  void didUpdateWidget(covariant TarjetaVerificacionPagoTienda old) {
    super.didUpdateWidget(old);
    if (old.c.api != widget.c.api || old.ficha.entidadId != widget.ficha.entidadId) {
      _sinc.desuscribir(_alSincronizar);
      _sinc = _ColaEstadoVpt.de(widget.c.api);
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

  Map<String, dynamic> get _snap => _sinc.snapshotDe(_id) ?? widget.ficha.snapshot;

  bool get _puedeVerificar => _sinc.puedeVerificar ?? aBool(widget.ficha.snapshot['puede_verificar']);

  Future<void> _abrirDashboard() async {
    final id = _id;
    if (id <= 0) return;
    final folio = aTexto(_snap['folio']).isNotEmpty ? aTexto(_snap['folio']) : 'VPT-$id';
    final cambio = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VerificacionPagosTiendaPantalla(
          api: widget.c.api,
          verInicialId: id,
          folioInicial: folio,
        ),
      ),
    );
    if (!mounted) return;
    _sinc.suscribir(id, _alSincronizar);
    if (cambio == true) {
      widget.c.alCambiar?.call();
    }
  }

  Future<void> _resolver(String accion) async {
    final id = _id;
    if (id <= 0) return;
    final folio = aTexto(_snap['folio']).isNotEmpty ? aTexto(_snap['folio']) : 'VPT-$id';
    final nuevo = await pedirYResolverVerificacionPago(
      context,
      api: widget.c.api,
      id: id,
      accion: accion,
      folio: folio,
    );
    if (nuevo != null && mounted) {
      _sinc.guardarSnapshot(id, nuevo, puedeVer: true);
      widget.c.alCambiar?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final id = _id;
    final est = aTexto(s['estado']).isEmpty ? 'pendiente' : aTexto(s['estado']);
    final paso = s['paso'] != null
        ? aInt(s['paso'])
        : (est == 'rechazado' ? -1 : (est == 'procesado' ? 3 : (est == 'verificado' ? 2 : 1)));
    final folio = aTexto(s['folio']).isNotEmpty ? aTexto(s['folio']) : (id > 0 ? 'VPT-$id' : 'VPT');
    final tienda = aTexto(s['tienda_nombre']).isNotEmpty ? aTexto(s['tienda_nombre']) : 'Tienda';
    final estadoLbl = aTexto(s['estado_label']).isNotEmpty
        ? aTexto(s['estado_label'])
        : switch (est) {
            'verificado' => 'Pago verificado',
            'procesado' => 'Pago procesado',
            'rechazado' => 'Pago rechazado',
            _ => 'Verificación de pago',
          };

    final coloresHeader = switch (est) {
      'verificado' => const [Color(0xFF16A34A), Color(0xFF15803D)],
      'procesado' => const [Color(0xFF4F46E5), Color(0xFF4338CA)],
      'rechazado' => const [Color(0xFFDC2626), Color(0xFFB91C1C)],
      _ => const [Color(0xFF0284C7), Color(0xFF0369A1)],
    };

    final soportes = leerSoportesVpt(s);
    final pagos = aListaDeMapas(s['pagos']);
    final esMulti = aBool(s['es_multipago']) || pagos.length > 1;
    final montoUsd = aNum(s['monto_usd']);
    final montoBs = aNum(s['monto_bs']);
    final facTotal = aNum(s['factura_total_usd']);
    final diffFac = facTotal > 0 ? ((montoUsd - facTotal) * 100).round() / 100 : 0.0;

    final esRech = est == 'rechazado' || paso < 0;
    final esVer = !esRech && (est == 'verificado' || est == 'procesado' || paso >= 2);
    final esProc = !esRech && (est == 'procesado' || paso >= 3);

    return Container(
      constraints: const BoxConstraints(maxWidth: 424),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabecera con gradiente según estado
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(gradient: LinearGradient(colors: coloresHeader)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${estadoLbl.toUpperCase()}${aTexto(s['origen']) == 'pos' ? ' · POS' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '🏪 $tienda',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    folio,
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Línea de proceso en 3 pasos: Enviado -> Verificado -> Procesado (o Rechazado)
                LineaProcesoVpt(estado: est, paso: paso, compacta: true),

                // 2. Comprobante en grande arriba (justo debajo de la barra de progreso)
                if (soportes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  GaleriaSoportesVpt(
                    soportes: soportes,
                    tituloVisor: 'Comprobante · $folio',
                    alturaMaxHero: 380,
                  ),
                ],

                // 3. Monto USD + Bs + cuadre con factura
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            usd(montoUsd),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: pal.tinta,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (montoBs > 0)
                            Flexible(
                              child: Text(
                                bolivares(montoBs),
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: pal.gris,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (facTotal > 0) ...[
                        const SizedBox(height: 3),
                        Text(
                          diffFac.abs() <= 0.02
                              ? '✓ Cuadra exacto con factura (${usd(facTotal)})'
                              : 'Factura: ${usd(facTotal)} (${diffFac > 0 ? '+' : ''}${usd(diffFac)})',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: pal.oscuro(diffFac.abs() <= 0.02 ? const Color(0xFF15803D) : const Color(0xFFB45309)),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // 4. Datos clave del pago
                const SizedBox(height: 8),
                _KvFichaVpt('Factura', aTexto(s['invoice_no'])),
                _KvFichaVpt('Cliente', aTexto(s['cliente_nombre'])),
                if (esMulti && pagos.length > 1) ...[
                  const SizedBox(height: 4),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.claro(const Color(0xFFC7D2FE))),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          color: pal.claro(const Color(0xFFEEF2FF)),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('🔀 Multi-pago', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF4338CA)))),
                              Text('${pagos.length} formas', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF4338CA)))),
                            ],
                          ),
                        ),
                        for (var i = 0; i < pagos.length; i++)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            decoration: BoxDecoration(
                              color: pal.tarjeta,
                              border: Border(top: BorderSide(color: pal.borde)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${i + 1}. ${aTexto(pagos[i]['metodo_label']).isNotEmpty ? aTexto(pagos[i]['metodo_label']) : aTexto(pagos[i]['metodo_pago'])}',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.tinta),
                                      ),
                                      if ([
                                        if (aTexto(pagos[i]['banco_nombre']).isNotEmpty) aTexto(pagos[i]['banco_nombre']),
                                        if (aTexto(pagos[i]['referencia']).isNotEmpty) 'Ref ${aTexto(pagos[i]['referencia'])}',
                                      ].isNotEmpty)
                                        Text(
                                          [
                                            if (aTexto(pagos[i]['banco_nombre']).isNotEmpty) aTexto(pagos[i]['banco_nombre']),
                                            if (aTexto(pagos[i]['referencia']).isNotEmpty) 'Ref ${aTexto(pagos[i]['referencia'])}',
                                          ].join(' · '),
                                          style: TextStyle(fontSize: 10.5, color: pal.gris),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  usd(pagos[i]['monto_usd']),
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                ] else ...[
                  _KvFichaVpt(
                    'Método',
                    [
                      if (aTexto(s['metodo_label']).isNotEmpty) aTexto(s['metodo_label']) else aTexto(s['metodo_pago']),
                      if (aTexto(s['banco_nombre']).isNotEmpty && aTexto(s['banco_nombre']) != aTexto(s['metodo_label'])) aTexto(s['banco_nombre']),
                    ].where((x) => x.isNotEmpty).join(' · '),
                  ),
                  if (aTexto(s['referencia']).isNotEmpty) _KvFichaVpt('Referencia', aTexto(s['referencia']), tabular: true),
                ],
                _KvFichaVpt('Fecha pago', aTexto(s['fecha_pago_corta']).isNotEmpty ? aTexto(s['fecha_pago_corta']) : aTexto(s['fecha_pago'])),

                if (aTexto(s['nota_tienda']).trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(9)),
                    child: Text('📝 ${aTexto(s['nota_tienda']).trim()}', style: TextStyle(fontSize: 12, color: pal.tinta2)),
                  ),
                ],

                // 5. Bloques de resultado (Verificado / Procesado / Rechazado)
                if (esRech) ...[
                  const SizedBox(height: 7),
                  _BannerResultadoVpt(
                    encabezado: '❌ Rechazado por ${aTexto(s['verificado_por']).isEmpty ? 'Administración' : aTexto(s['verificado_por'])}',
                    fecha: aTexto(s['verificado_en']),
                    nota: aTexto(s['nota_verificacion']),
                    fondo: const Color(0xFFFEE2E2),
                    letra: const Color(0xFFB91C1C),
                  ),
                ] else ...[
                  if (esVer) ...[
                    const SizedBox(height: 7),
                    _BannerResultadoVpt(
                      encabezado: '✅ Verificado por ${aTexto(s['verificado_por']).isEmpty ? 'Administración' : aTexto(s['verificado_por'])}',
                      fecha: aTexto(s['verificado_en']),
                      nota: aTexto(s['nota_verificacion']),
                      fondo: const Color(0xFFDCFCE7),
                      letra: const Color(0xFF15803D),
                    ),
                  ],
                  if (esProc) ...[
                    const SizedBox(height: 6),
                    _BannerResultadoVpt(
                      encabezado: '⚡ Procesado por ${aTexto(s['procesado_por']).isEmpty ? 'Administración' : aTexto(s['procesado_por'])}',
                      fecha: aTexto(s['procesado_en']),
                      nota: aTexto(s['nota_procesado']),
                      fondo: const Color(0xFFEEF2FF),
                      letra: const Color(0xFF3730A3),
                    ),
                  ],
                ],

                // 6. Botones utilitarios: 📊 Abrir + 🧾 Ver factura
                const SizedBox(height: 9),
                Row(
                  children: [
                    if (id > 0)
                      Expanded(
                        child: _BotonSecundarioVpt(
                          key: ValueKey('vpt_ficha_abrir_$id'),
                          etiqueta: '📊 Abrir',
                          alTocar: _abrirDashboard,
                        ),
                      ),
                    if (id > 0) const SizedBox(width: 7),
                    Expanded(
                      child: _BotonSecundarioVpt(
                        key: ValueKey('vpt_ficha_factura_$id'),
                        etiqueta: '🧾 Ver factura',
                        alTocar: () => abrirFacturaVerificacionPago(
                          context,
                          widget.c.api,
                          id,
                          facturaUrlFallback: aTexto(s['factura_url']),
                        ),
                      ),
                    ),
                  ],
                ),

                // 7. Botones de acción (solo si puede_verificar == true)
                if (_puedeVerificar && id > 0 && est == 'pendiente') ...[
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: ValueKey('vpt_ficha_verificar_$id'),
                          onPressed: () => _resolver('verificar'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            minimumSize: const Size.fromHeight(38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('✅ Verificar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: FilledButton.tonal(
                          key: ValueKey('vpt_ficha_rechazar_$id'),
                          onPressed: () => _resolver('rechazar'),
                          style: FilledButton.styleFrom(
                            backgroundColor: pal.claro(const Color(0xFFFEE2E2)),
                            foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
                            minimumSize: const Size.fromHeight(38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('✕ Rechazar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ] else if (_puedeVerificar && id > 0 && est == 'verificado') ...[
                  const SizedBox(height: 7),
                  FilledButton(
                    key: ValueKey('vpt_ficha_procesar_$id'),
                    onPressed: () => _resolver('procesar'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      minimumSize: const Size.fromHeight(38),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('⚡ Procesar pago', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ],

                // 8. Pie con autor y hora
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Por: ${aTexto(s['creado_por']).isEmpty ? 'Tienda' : aTexto(s['creado_por'])}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: pal.gris),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(aTexto(s['creado_en']), style: TextStyle(fontSize: 11, color: pal.gris)),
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

class _KvFichaVpt extends StatelessWidget {
  const _KvFichaVpt(this.k, this.v, {this.tabular = false});

  final String k;
  final String v;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              v.trim().isEmpty ? '—' : v.trim(),
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: pal.tinta,
                fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerResultadoVpt extends StatelessWidget {
  const _BannerResultadoVpt({
    required this.encabezado,
    required this.fecha,
    required this.nota,
    required this.fondo,
    required this.letra,
  });

  final String encabezado;
  final String fecha;
  final String nota;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.claro(fondo),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$encabezado${fecha.isNotEmpty ? ' · $fecha' : ''}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(letra)),
          ),
          if (nota.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(nota.trim(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta)),
            ),
        ],
      ),
    );
  }
}

class _BotonSecundarioVpt extends StatelessWidget {
  const _BotonSecundarioVpt({super.key, required this.etiqueta, required this.alTocar});

  final String etiqueta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.superficie,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: alTocar,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.borde),
          ),
          child: Text(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta),
          ),
        ),
      ),
    );
  }
}
