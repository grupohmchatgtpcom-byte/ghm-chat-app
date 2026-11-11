import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'apariencia.dart';

/// Las herramientas que la app ya hace por sí misma (fase 6, una por una). Las demás se ofrecen igual y dicen que
/// por ahora se usan desde el chat web.
const herramientasNativas = {'revision_gratis', 'mi_aviso', 'cobro', 'descuento', 'solicitud_pago', 'presupuesto', 'egreso', 'ingreso', 'observacion', 'catalogo', 'mi_planificacion', 'panel_equipo', 'cierre_cajas', 'mi_ruta', 'planificar_rutas', 'pedido_pop', 'pedido_comodato', 'pedido', 'cotizacion', 'pos', 'asistencia', 'carga_compra', 'descuentos_dia', 'checkin_diario', 'checkin_equipos', 'checkin_llaves', 'checkin_vehiculos', 'cambio_negociacion', 'conteo_inventario', 'codigos_barras'};

/// El ⊞ del chat (las herramientas del grupo, o las de «Tú»), como el menú de la web (`ajax/integraciones`): cada
/// una con su icono y su color. Devuelve la clave elegida, o null. [sinRed]: son las guardadas en el teléfono, y lo dice.
Future<String?> elegirHerramienta(BuildContext context, List<Map<String, dynamic>> lista, {bool sinRed = false}) {
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text('Herramientas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            if (sinRed)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEF3C7)), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 18, color: pal.oscuro(const Color(0xFF92400E))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sin conexión: son las que el teléfono tenía guardadas. «Tomar asistencia» funciona igual y sus marcas suben solas cuando vuelva el internet.',
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                      ),
                    ),
                  ],
                ),
              ),
            if (lista.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 10, 20, 30),
                child: Text('Este chat no tiene herramientas.', style: TextStyle(color: pal.gris)),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                  itemCount: lista.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final h = lista[i];
                    final clave = aTexto(h['clave']);
                    final puede = h['puede_crear'] != false;
                    final color = aColor(h['color']) ?? pal.azulPrimario;
                    final nativa = herramientasNativas.contains(clave);
                    return Opacity(
                      opacity: puede ? 1 : 0.55,
                      child: Material(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => Navigator.of(hoja).pop(puede ? clave : '!$clave'),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                                  child: Text(aTexto(h['icono']), style: const TextStyle(fontSize: 24)),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(aTexto(h['titulo']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                                      if (aTexto(h['subtitulo']).isNotEmpty)
                                        Text(aTexto(h['subtitulo']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(color))),
                                      const SizedBox(height: 3),
                                      Text(aTexto(h['descripcion']), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.3)),
                                      if (!puede)
                                        Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text('Tu rol no puede usarla.', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFFB91C1C)))),
                                        )
                                      else if (!nativa)
                                        Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text('Por ahora, desde el chat web.', style: TextStyle(fontSize: 12, color: pal.gris2)),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
