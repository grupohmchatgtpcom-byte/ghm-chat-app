part of '../ficha_tarjetas.dart';

class _Observacion extends StatelessWidget {
  const _Observacion({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  Color _colorDepto(String hex) {
    final limpio = hex.replaceAll('#', '').trim();
    final val = int.tryParse(limpio.length == 6 ? 'FF$limpio' : limpio, radix: 16);
    return val != null ? Color(val) : const Color(0xFF1D4ED8);
  }

  @override
  Widget build(BuildContext context) {
    final o = ficha.snapshot;
    final (fondo, icono) = switch (txt(o, 'prioridad')) {
      'alta' => (const Color(0xFFDC2626), '🔴'),
      'baja' => (const Color(0xFF16A34A), '🟢'),
      _ => (const Color(0xFFD97706), '🟡'),
    };
    final fotos = (o['fotos'] is List ? o['fotos'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).map(urlDelSitio).toList();
    void ver(int i) => verImagenes(context, [for (final f in fotos) NetworkImage(f)], inicial: i, titulo: txt(o, 'tipo'));
    final etiqueta = txt(o, 'prioridad_label').isEmpty ? 'Media' : txt(o, 'prioridad_label');
    final tipoTxt = txt(o, 'tipo').trim();
    final catTxt = txt(o, 'categoria').trim();
    final tipoMostrar = (catTxt.isNotEmpty && tipoTxt.isNotEmpty && catTxt != tipoTxt)
        ? '$tipoTxt · $catTxt'
        : (catTxt.isNotEmpty ? catTxt : (tipoTxt.isNotEmpty ? tipoTxt : 'Observación'));
    final flujoEstado = txt(o, 'flujo_estado');
    final esObsLig = txt(o, 'clase') == 'observacion' || flujoEstado.startsWith('obs_');
    final esDirecta = aBool(o['es_directa']);
    final claseLabel = txt(o, 'clase_label').trim().isNotEmpty
        ? txt(o, 'clase_label').trim()
        : (esObsLig ? 'Observación' : (esDirecta ? 'Directa' : 'Solicitud / Tarea'));
    final (claseFondo, claseLetra, claseIcono) = esObsLig
        ? (const Color(0xFFCCFBF1), const Color(0xFF0F766E), '📌')
        : (esDirecta
            ? (const Color(0xFFDBEAFE), const Color(0xFF1D4ED8), '📌')
            : (const Color(0xFFE0E7FF), const Color(0xFF3730A3), '📋'));
    final depto = (txt(o, 'departamento').trim().isNotEmpty ? txt(o, 'departamento') : txt(o, 'seccion')).trim();
    final colorDepto = pal.oscuro(_colorDepto(txt(o, 'seccion_color')));
    final destNombre = txt(o, 'destinatario_nombre').trim();
    final titulo = txt(o, 'titulo').trim();
    final desc = txt(o, 'descripcion').trim();
    final devNombre = txt(o, 'asignado_a_nombre').trim();
    final durTexto = txt(o, 'duracion_proceso_texto').trim();
    final motivoRechazo = txt(o, 'motivo_rechazo').trim();
    final resolucion = txt(o, 'resolucion').trim();
    final fotosRev = (o['fotos_revision'] is List ? o['fotos_revision'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).map(urlDelSitio).toList();
    void verRev(int i) => verImagenes(context, [for (final f in fotosRev) NetworkImage(f)], inicial: i, titulo: 'Evidencia de revisión');
    final progreso = flujoEstado.isEmpty ? null : progresoFaseObs(flujoEstado, esDirecta: esDirecta, esObservacion: esObsLig);

    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: pal.claro(fondo),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              children: [
                Text('$icono ${etiqueta.toUpperCase()}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(claseLabel,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xEBFFFFFF), fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          if (fotos.length == 1)
            GestureDetector(onTap: () => ver(0), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: FotoDeRed(fotos.first, ancho: double.infinity)))
          else if (fotos.length > 1)
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1.25,
              children: [for (var i = 0; i < fotos.length; i++) GestureDetector(onTap: () => ver(i), child: FotoDeRed(fotos[i]))],
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (progreso != null) ...[
                  Container(
                    key: const ValueKey('obs_ficha_pasos'),
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.borde),
                    ),
                    child: LineaDePasos(
                      paso: progreso.paso,
                      denegado: progreso.rechazada,
                      compacta: true,
                      etiquetas: progreso.etiquetas,
                      textoDenegado: '⛔ Rechazada por Dirección',
                      textoFin: esObsLig ? '✓ Atendida' : '✓ Finalizado',
                    ),
                  ),
                ],
                Container(
                  key: const ValueKey('obs_ficha_clasif'),
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Pastilla('$claseIcono $claseLabel', fondo: claseFondo, letra: claseLetra),
                      if (depto.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text.rich(TextSpan(
                          style: const TextStyle(fontSize: 12, height: 1.35),
                          children: [
                            TextSpan(text: 'DEPARTAMENTO: ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: pal.gris)),
                            TextSpan(text: '🗂 $depto', style: TextStyle(fontWeight: FontWeight.w800, color: colorDepto)),
                          ],
                        )),
                      ],
                      if (tipoMostrar.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text.rich(TextSpan(
                          style: const TextStyle(fontSize: 12, height: 1.35),
                          children: [
                            TextSpan(text: 'TIPO: ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: pal.gris)),
                            TextSpan(text: '🏷 $tipoMostrar', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                          ],
                        )),
                      ],
                    ],
                  ),
                ),
                if (destNombre.isNotEmpty || devNombre.isNotEmpty || durTexto.isNotEmpty || aBool(o['en_pausa']))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (destNombre.isNotEmpty)
                          Text('👤 Para: $destNombre', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0F766E)))),
                        if (aBool(o['en_pausa']))
                          Text('⏸ En pausa${txt(o, 'motivo_pausa').isEmpty ? '' : ' · ${txt(o, 'motivo_pausa')}'}',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB45309)))),
                        if (devNombre.isNotEmpty) Text('👤 $devNombre', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
                        if (durTexto.isNotEmpty) Text('⏱ $durTexto', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
                      ],
                    ),
                  ),
                if (titulo.isNotEmpty && titulo != desc)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
                  ),
                SelectableText(desc, style: TextStyle(fontSize: 14, height: 1.4, color: pal.tinta2)),
                if (flujoEstado == 'rechazada' && motivoRechazo.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFFEE2E2)), borderRadius: BorderRadius.circular(8)),
                    child: Text('Motivo: $motivoRechazo', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF991B1B)), height: 1.35)),
                  )
                else if (flujoEstado == 'finalizado' && resolucion.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(color: pal.claro(const Color(0xFFDCFCE7)), borderRadius: BorderRadius.circular(8)),
                    child: Text('Resolución: $resolucion', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF166534)), height: 1.35)),
                  ),
                if (fotosRev.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 5),
                    child: Text('📸 Evidencia de revisión (${fotosRev.length})',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF5B21B6)))),
                  ),
                  SizedBox(
                    height: 54,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: fotosRev.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 5),
                      itemBuilder: (_, i) => GestureDetector(
                        onTap: () => verRev(i),
                        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: FotoDeRed(fotosRev[i], ancho: 54, alto: 54)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 9),
                Text.rich(TextSpan(
                  style: TextStyle(fontSize: 11.5, color: pal.gris),
                  children: [
                    TextSpan(text: txt(o, 'autor'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: ' · ${txt(o, 'fecha')}'),
                  ],
                )),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Asistencia (Reglas de notificación) ──

