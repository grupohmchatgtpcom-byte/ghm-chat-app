import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/ritmo.dart';
import '../estado/egresos_estado.dart';
import '../modelos/egresos.dart';
import 'apariencia.dart';
import 'ficha_comun.dart' show avisoCorto;

/// La aprobación de un egreso dentro de su ficha del chat (app 0.9.45, 20 nov 2026), como `public/chat-egresos.js`: la del
/// movimiento de caja y la del trámite «egreso». Pide el estado de HOY (la ficha guardada es de cuando se publicó) y lo pinta:
/// «Por aprobar», «Aprobado por …» o «Rechazado por …» con su motivo. A quien aprueba, además, «Rechazar» y «✓ Aprobar», y
/// el motivo del rechazo se escribe ahí mismo. Sin estado (un egreso de antes, o uno que quien mira no puede ver) no pinta
/// nada.
class FranjaEgreso extends StatefulWidget {
  const FranjaEgreso({super.key, required this.api, required this.gastoId, this.margen = const EdgeInsets.only(top: 8)});

  final Api api;
  final int gastoId;

  /// Su hueco con lo de alrededor: sin estado no pinta nada, y tampoco deja el hueco.
  final EdgeInsets margen;

  @override
  State<FranjaEgreso> createState() => _FranjaEgresoState();
}

class _FranjaEgresoState extends State<FranjaEgreso> {
  StreamSubscription<void>? _escucha;
  Timer? _cada;
  final _motivo = TextEditingController();
  final _notaAprobar = TextEditingController();
  bool _rechazando = false;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    EstadosEgresos.unir();
    _escucha = EstadosEgresos.cambios.listen((_) {
      if (mounted) setState(() {});
    });
    EstadosEgresos.pedir(widget.api, widget.gastoId);
    // Lo que decidan otros se ve solo, cada 2 min y con la app a la vista (como las fichas de cambio de negociación).
    _cada = Timer.periodic(const Duration(minutes: 2), (_) {
      if (Ritmo.instancia.puedePedir) EstadosEgresos.pedir(widget.api, widget.gastoId);
    });
  }

  @override
  void didUpdateWidget(covariant FranjaEgreso viejo) {
    super.didUpdateWidget(viejo);
    if (viejo.gastoId != widget.gastoId) EstadosEgresos.pedir(widget.api, widget.gastoId);
  }

  @override
  void dispose() {
    _escucha?.cancel();
    _cada?.cancel();
    EstadosEgresos.soltar();
    _motivo.dispose();
    _notaAprobar.dispose();
    super.dispose();
  }

  Future<void> _aprobar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await aprobarEgreso(widget.api, widget.gastoId, nota: _notaAprobar.text);
      _notaAprobar.clear();
      if (mounted) avisoCorto(context, '✅ ${r.msg}');
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, '⚠️ ${e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje}', mal: true);
    }
    if (mounted) setState(() => _enviando = false);
  }

  Future<void> _rechazar() async {
    final motivo = _motivo.text.trim();
    if (motivo.length < motivoMinEgreso) {
      setState(() => _error = 'Escribe el motivo (al menos $motivoMinEgreso letras).');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await rechazarEgreso(widget.api, widget.gastoId, motivo);
      if (!mounted) return;
      avisoCorto(context, '✅ ${r.msg}');
      _motivo.clear();
      setState(() {
        _rechazando = false;
        _enviando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      final msg = e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje;
      // Si todavía se puede decidir (un motivo corto, sin red), el error va debajo del motivo; si no, ya lo decidió otro.
      final sigue = EstadosEgresos.de(widget.gastoId)?.puedeDecidir ?? false;
      setState(() {
        _enviando = false;
        if (sigue) {
          _error = msg;
        } else {
          _rechazando = false;
        }
      });
      if (!sigue) avisoCorto(context, '⚠️ $msg', mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = EstadosEgresos.de(widget.gastoId);
    final a = e?.aprobacion;
    if (e == null || a == null) return const SizedBox.shrink();
    final (fondo, letra) = switch (a.estado) {
      'aprobado' => (const Color(0xFFDCFCE7), const Color(0xFF166534)),
      'rechazado' => (const Color(0xFFFEE2E2), const Color(0xFF991B1B)),
      _ => (const Color(0xFFFEF3C7), const Color(0xFF92400E)),
    };
    final detalle = detalleDeEstadoEgreso(e);
    final decide = e.puedeDecidir;
    return Padding(
      key: ValueKey('egr_franja_${widget.gastoId}'),
      padding: widget.margen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.egr-est`: el punto y el estado, y debajo el motivo, cuándo o qué hacer.
          Container(
            key: ValueKey('egr_estado_${a.estado}'),
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
            decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4.5),
                  child: Container(width: 8, height: 8, decoration: BoxDecoration(color: pal.oscuro(letra), shape: BoxShape.circle)),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: e.texto.isEmpty ? a.label : e.texto),
                      if (detalle.isNotEmpty)
                        TextSpan(text: '\n$detalle', style: TextStyle(fontWeight: FontWeight.w600, color: pal.oscuro(letra).withValues(alpha: 0.85))),
                    ]),
                    style: TextStyle(fontSize: 12.5, height: 1.38, fontWeight: FontWeight.w700, color: pal.oscuro(letra)),
                  ),
                ),
              ],
            ),
          ),
          if (decide && _rechazando) ...[
            const SizedBox(height: 8),
            Text('Por qué no se aprueba', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF334155)))),
            const SizedBox(height: 5),
            TextField(
              key: ValueKey('egr_motivo_${widget.gastoId}'),
              controller: _motivo,
              autofocus: true,
              minLines: 2,
              maxLines: 5,
              maxLength: motivoMaxEgreso,
              enabled: !_enviando,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 14, height: 1.4, color: pal.tinta),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'Le avisamos a quien lo registró',
                hintStyle: TextStyle(color: pal.gris2),
                isDense: true,
                counterText: '',
                filled: true,
                fillColor: pal.tarjeta,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.claro(const Color(0xFFCBD5E1)))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.claro(const Color(0xFFCBD5E1)))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.oscuro(const Color(0xFFB91C1C)), width: 1.5)),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_error!,
                    key: const ValueKey('egr_error'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C)))),
              ),
          ],
          if (decide && !_rechazando) ...[
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('egr_nota_aprobar_${widget.gastoId}'),
              controller: _notaAprobar,
              maxLength: motivoMaxEgreso,
              enabled: !_enviando,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.tinta),
              decoration: InputDecoration(
                hintText: 'Observación al aprobar (opcional)',
                hintStyle: TextStyle(color: pal.gris2, fontSize: 13),
                isDense: true,
                counterText: '',
                filled: true,
                fillColor: pal.tarjeta,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.claro(const Color(0xFFCBD5E1)))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.claro(const Color(0xFFCBD5E1)))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: pal.oscuro(const Color(0xFF15803D)), width: 1.5)),
              ),
            ),
          ],
          if (decide)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 10,
                    child: _rechazando
                        ? _Boton(
                            llave: ValueKey('egr_volver_${widget.gastoId}'),
                            texto: 'Volver',
                            alTocar: _enviando
                                ? null
                                : () => setState(() {
                                      _rechazando = false;
                                      _error = null;
                                    }),
                          )
                        : _Boton(
                            llave: ValueKey('egr_rechazar_${widget.gastoId}'),
                            texto: 'Rechazar',
                            alTocar: _enviando ? null : () => setState(() => _rechazando = true),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 14,
                    child: _rechazando
                        ? _Boton(
                            llave: ValueKey('egr_confirmar_${widget.gastoId}'),
                            texto: 'Rechazar',
                            fondo: const Color(0xFFB91C1C),
                            cargando: _enviando,
                            alTocar: _enviando ? null : _rechazar,
                          )
                        : _Boton(
                            llave: ValueKey('egr_aprobar_${widget.gastoId}'),
                            texto: '✓ Aprobar',
                            fondo: const Color(0xFF15803D),
                            cargando: _enviando,
                            alTocar: _enviando ? null : _aprobar,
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

/// `.egr-btn`: blanco con borde, o verde («Aprobar») o rojo («Rechazar»).
class _Boton extends StatelessWidget {
  const _Boton({required this.llave, required this.texto, required this.alTocar, this.fondo, this.cargando = false});

  final Key llave;
  final String texto;
  final VoidCallback? alTocar;
  final Color? fondo;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final lleno = fondo != null;
    final color = lleno ? pal.oscuro(fondo!) : pal.tarjeta;
    final letra = lleno ? (pal.nocturno ? pal.fondo : Colors.white) : pal.tinta;
    return Opacity(
      opacity: alTocar == null && !cargando ? 0.6 : 1,
      child: Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: lleno ? BorderSide.none : BorderSide(color: pal.nocturno ? pal.borde : const Color(0xFFCBD5E1)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: llave,
          onTap: alTocar,
          child: SizedBox(
            height: 40,
            child: Center(
              child: cargando
                  ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: letra))
                  : Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: letra)),
            ),
          ),
        ),
      ),
    );
  }
}
