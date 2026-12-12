import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/planificacion_diaria_panel.dart';
import '../pantallas/ubicaciones_panel_hojas.dart' show UbicAvatarUsuario;
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart';
import 'flujo_caja_ui.dart';

/// Tarjeta en el chat de «Planificación diaria» (`renderizarTarjetaPlanificacionDiaria` en `chat/index.blade.php`).
class TarjetaPlanificacionDiaria extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final s = ficha.snapshot;
    final planId = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['plan_id']);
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
            SizedBox(
              width: double.infinity,
              height: 40,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: teal,
                  side: BorderSide(color: teal.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
                onPressed: () => abrirDetallePlanificacionDesdeFicha(
                  context,
                  api: c.api,
                  planId: planId,
                  fecha: txt(s, 'fecha'),
                  alCambiar: c.alCambiar,
                ),
                child: const Text('Marcar avance'),
              ),
            ),
          ],
          if (comentar != null) ...[
            const SizedBox(height: 6),
            comentar!,
          ],
        ],
      ),
    );
  }
}
