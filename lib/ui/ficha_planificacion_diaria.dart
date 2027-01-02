import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../estado/conversacion_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/planificacion_diaria.dart';
import '../pantallas/planificacion_diaria_panel.dart';
import '../pantallas/ubicaciones_panel_hojas.dart' show UbicAvatarUsuario;
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart';
import 'flujo_caja_ui.dart';

/// Tarjeta en el chat de «Planificación diaria» (`renderizarTarjetaPlanificacionDiaria` en `chat/index.blade.php`).
class TarjetaPlanificacionDiaria extends StatefulWidget {
  const TarjetaPlanificacionDiaria({
    super.key,
    required this.ficha,
    required this.c,
    this.comentar,
  });

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget? comentar;

  @override
  State<TarjetaPlanificacionDiaria> createState() => _TarjetaPlanificacionDiariaState();
}

class _TarjetaPlanificacionDiariaState extends State<TarjetaPlanificacionDiaria> {
  Map<String, dynamic>? _snapshotLocal;

  @override
  void didUpdateWidget(covariant TarjetaPlanificacionDiaria oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ficha.entidadId != widget.ficha.entidadId ||
        jsonEncode(oldWidget.ficha.snapshot) != jsonEncode(widget.ficha.snapshot)) {
      _snapshotLocal = null;
    }
  }

  Map<String, dynamic> get _snapshotActivo => _snapshotLocal ?? widget.ficha.snapshot;

  int get _planId {
    final s = _snapshotActivo;
    return widget.ficha.entidadId > 0 ? widget.ficha.entidadId : aInt(s['plan_id']);
  }

  void _sincronizarRegistroEnFichaYChat(Map<String, dynamic> registro) {
    final planId = _planId > 0 ? _planId : aInt(registro['id']);
    final nuevoSnap = snapshotPlanificacionDesdeRegistro(registro, previo: _snapshotActivo);
    if (mounted) {
      setState(() => _snapshotLocal = nuevoSnap);
    }

    final c = widget.c;
    ConversacionEstado? convEst = c.chats?.abierta;
    if (convEst == null && mounted) {
      try {
        convEst = Provider.of<ConversacionEstado?>(context, listen: false);
      } catch (_) {}
    }

    if (convEst != null && (c.conv <= 0 || convEst.id == c.conv)) {
      convEst.actualizarFichaPlanificacionEnSitio(
        mensajeId: c.mensajeId,
        planId: planId,
        snapshot: nuevoSnap,
      );
    } else if (c.local != null && c.miId > 0 && c.conv > 0) {
      unawaited(
        ConversacionEstado.actualizarCacheLocalPlanificacion(
          local: c.local,
          miId: c.miId,
          convId: c.conv,
          mensajeId: c.mensajeId,
          planId: planId,
          snapshot: nuevoSnap,
        ),
      );
    }

    _dispararSondeoIncremental(convEst);
  }

  void _dispararSondeoIncremental([ConversacionEstado? convEst]) {
    final c = widget.c;
    if (c.chats != null) {
      unawaited(c.chats!.sondear());
    } else if (convEst != null) {
      unawaited(convEst.sondearEdiciones());
    } else {
      c.alCambiar?.call();
    }
  }

  Future<void> _abrirEdicion(BuildContext context, int planId) async {
    var recibioRegistro = false;
    final msg = await abrirPlanificacionDiaria(
      context,
      api: widget.c.api,
      conv: widget.c.conv,
      editarId: planId,
      alGuardarRegistro: (reg) {
        recibioRegistro = true;
        _sincronizarRegistroEnFichaYChat(reg);
      },
    );
    if (msg != null && !recibioRegistro) {
      _dispararSondeoIncremental();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final p = FcPaleta.of(context);
    final s = _snapshotActivo;
    final planId = _planId;
    final tareas = aListaDeMapas(s['tareas']);
    final acomp = s['acompanantes'] is List ? s['acompanantes'] as List : const [];
    final total = aInt(s['total_tareas']) > 0 ? aInt(s['total_tareas']) : tareas.length;
    final cumplidas = s.containsKey('tareas_cumplidas')
        ? aInt(s['tareas_cumplidas'])
        : tareas.where((t) => aBool(t['hecho'])).length;
    final pct = total > 0 ? ((cumplidas / total) * 100).round() : 0;
    final completa = total > 0 && cumplidas >= total;

    final colabNombre = txt(s, 'colaborador_nombre').isNotEmpty ? txt(s, 'colaborador_nombre') : 'Colaborador';
    final iniciales = colabNombre
        .trim()
        .split(RegExp(r'\s+'))
        .where((x) => x.isNotEmpty)
        .take(2)
        .map((x) => x[0].toUpperCase())
        .join();
    final ubicacion = txt(s, 'ubicacion');
    final cargo = txt(s, 'colaborador_cargo');
    final fechaHumana = txt(s, 'fecha_humana');
    final hora = txt(s, 'hora');
    final observacion = txt(s, 'observacion');
    final foto = txt(s, 'colaborador_foto');

    final teal = p.oscuro ? const Color(0xFF14B8A6) : const Color(0xFF0F766E);
    final barraColor = completa ? p.green : teal;
    final sello = Sello(
      '$cumplidas/$total · $pct%',
      completa ? tonoVerde : const Tono(Color(0xFFF0FDFA), Color(0xFF0F766E), Color(0xFF99F6E4)),
    );

    final nombresAcomp = acomp
        .map((a) => a is Map ? txt(aMapa(a), 'nombre') : '$a'.trim())
        .where((n) => n.isNotEmpty)
        .toList();

    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(
            icono: '📋',
            titulo: 'Planificación diaria',
            color: teal,
            sello: sello,
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: p.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.sep.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                UbicAvatarUsuario(
                  api: c.api,
                  fotoUrl: foto,
                  iniciales: iniciales.isEmpty ? 'C' : iniciales,
                  size: 40,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        colabNombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                      if (ubicacion.isNotEmpty || cargo.isNotEmpty)
                        Text(
                          [ubicacion, cargo].where((x) => x.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris),
                        ),
                      if (fechaHumana.isNotEmpty)
                        Text(
                          '$fechaHumana${hora.isNotEmpty ? ' · $hora' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.label2),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (nombresAcomp.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final nom in nombresAcomp)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: p.sep.withValues(alpha: 0.35)),
                    ),
                    child: Text(nom, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (pct / 100).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: p.fill,
              valueColor: AlwaysStoppedAnimation(barraColor),
            ),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < tareas.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.sep.withValues(alpha: 0.2)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: aBool(tareas[i]['hecho']) ? p.green : Colors.transparent,
                      border: Border.all(
                        color: aBool(tareas[i]['hecho']) ? p.green : p.label3,
                        width: 1.7,
                      ),
                    ),
                    child: aBool(tareas[i]['hecho'])
                        ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      txt(tareas[i], 'texto'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: aBool(tareas[i]['hecho']) ? pal.gris : pal.tinta,
                        decoration: aBool(tareas[i]['hecho']) ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  if (aBool(tareas[i]['hecho']) && txt(tareas[i], 'hora').isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      txt(tareas[i], 'hora'),
                      style: TextStyle(fontSize: 11, color: pal.gris, fontFeatures: fcTabular),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (observacion.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.bg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.sep.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Observación', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
                  const SizedBox(height: 2),
                  Text(observacion, style: TextStyle(fontSize: 12.5, color: pal.tinta)),
                ],
              ),
            ),
          ],
          if (planId > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      key: Key('pdi_ficha_btn_avance_$planId'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: teal,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        side: BorderSide(color: teal.withValues(alpha: 0.45)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () => abrirDetallePlanificacionDesdeFicha(
                        context,
                        api: c.api,
                        planId: planId,
                        convId: c.conv,
                        fecha: txt(s, 'fecha'),
                        alActualizarRegistro: _sincronizarRegistroEnFichaYChat,
                        alCambiar: _dispararSondeoIncremental,
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Marcar avance', maxLines: 1),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                      key: Key('pdi_ficha_btn_editar_$planId'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: teal.withValues(alpha: p.oscuro ? 0.18 : 0.09),
                        foregroundColor: teal,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        side: BorderSide(color: teal.withValues(alpha: 0.45)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () => _abrirEdicion(context, planId),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('✏️ Editar', maxLines: 1),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (widget.comentar != null) ...[
            const SizedBox(height: 6),
            widget.comentar!,
          ],
        ],
      ),
    );
  }
}
