part of '../ficha_tarjetas.dart';

class _Asistencia extends StatelessWidget {
  const _Asistencia({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final a = ficha.snapshot;
    final eliminado = aBool(a['eliminado']);
    final fondo = eliminado
        ? const Color(0xFF64748B)
        : (const {
              'marcada': Color(0xFF0D9488),
              'aprobada': Color(0xFF16A34A),
              'rechazada': Color(0xFFDC2626),
              'manual': Color(0xFFD97706),
              'modificada': Color(0xFF2563EB),
            }[txt(a, 'evento')] ??
            const Color(0xFF0F766E));
    final nuevo = txt(a, 'resumen').isNotEmpty;
    final marcas = aListaDeMapas(a['marcas']);
    final fotosMarcas = <Soporte>[
      for (final x in marcas)
        if (txt(x, 'foto').isNotEmpty)
          Soporte(
            imagen: NetworkImage(urlFotoRrhh(txt(x, 'foto')), headers: c.api.cabeceras),
            alAbrirAparte: () => verImagenes(context, [NetworkImage(urlFotoRrhh(txt(x, 'foto')), headers: c.api.cabeceras)], titulo: txt(x, 'tipo')),
          ),
    ];
    final cambios = aListaDeMapas(a['cambios']);
    final esAutorizacion = ficha.entidadTipo == 'asistencia_autorizacion';
    final nota = [
      if (txt(a, 'nota_ausencia').isNotEmpty) 'Ausencia: ${txt(a, 'nota_ausencia')}',
      if (txt(a, 'observacion').isNotEmpty) '${esAutorizacion ? 'Motivo: ' : 'Obs.: '}${txt(a, 'observacion')}',
    ].join('\n');
    final titulo = nuevo
        ? (txt(a, 'titulo').isEmpty ? (txt(a, 'evento_label').isEmpty ? 'Asistencia' : txt(a, 'evento_label')) : txt(a, 'titulo'))
        : '${txt(a, 'evento_label').isEmpty ? 'Asistencia' : txt(a, 'evento_label')}${eliminado ? ' · ELIMINADO' : ''}';
    final sub = [nuevo && txt(a, 'dia').isNotEmpty ? txt(a, 'dia') : txt(a, 'fecha'), txt(a, 'estado'), txt(a, 'cargo')].where((x) => x.isNotEmpty).join(' · ');
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: pal.claro(fondo),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text('🕒 ${titulo.toUpperCase()}', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fotosMarcas.isNotEmpty)
                  GaleriaSoportes(
                    key: const ValueKey('ficha_asistencia_fotos'),
                    soportes: fotosMarcas,
                    titulo: 'Foto de asistencia',
                  ),
                Row(
                  children: [
                    CaraColaborador(api: c.api, foto: txt(a, 'colaborador_foto'), nombre: txt(a, 'colaborador'), lado: 32),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(txt(a, 'colaborador'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                          if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                        ],
                      ),
                    ),
                  ],
                ),
                if (nuevo) ...[
                  const SizedBox(height: 8),
                  _ConNegritas(texto: txt(a, 'resumen'), negritas: [txt(a, 'quien'), txt(a, 'colaborador'), txt(a, 'dia')]),
                  if (cambios.isNotEmpty) ...[
                    const _TituloSeccion('Qué cambió'),
                    for (final x in cambios) _Cambio(que: txt(x, 'que'), antes: txt(x, 'antes'), despues: txt(x, 'despues')),
                  ] else if (txt(a, 'detalle').isNotEmpty)
                    _Detalle(txt(a, 'detalle')),
                ] else if (txt(a, 'detalle').isNotEmpty)
                  _Detalle(txt(a, 'detalle')),
                if (marcas.isNotEmpty) ...[
                  if (nuevo) _TituloSeccion(eliminado ? 'Lo que tenía el día' : 'Cómo quedó el día') else const SizedBox(height: 8),
                  _Marcas(marcas: marcas, api: c.api, tachadas: eliminado),
                ],
                if (nota.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 7), child: Text(nota, style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF334155))))),
                if (nuevo)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 9),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                    child: Text.rich(TextSpan(
                      style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569))),
                      children: txt(a, 'quien').isEmpty
                          ? [TextSpan(text: txt(a, 'hecho_el').isEmpty ? txt(a, 'cuando') : txt(a, 'hecho_el'))]
                          : [
                              const TextSpan(text: 'Hecho por '),
                              TextSpan(text: txt(a, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                              if (txt(a, 'quien_rol').isNotEmpty) TextSpan(text: ' (${txt(a, 'quien_rol')})'),
                              TextSpan(text: ' ${txt(a, 'hecho_el').isEmpty ? txt(a, 'cuando') : txt(a, 'hecho_el')}'),
                            ],
                    )),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${txt(a, 'quien').isEmpty ? '' : 'Por ${txt(a, 'quien')} · '}${txt(a, 'cuando')}',
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                    ),
                  ),
                if (txt(a, 'link').isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => abrirEnlace(context, urlDelSitio(txt(a, 'link'))),
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 0), visualDensity: VisualDensity.compact),
                      child: const Text('Ver en asistencia ↗', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TituloSeccion extends StatelessWidget {
  const _TituloSeccion(this.texto, {Color? color}) : _color = color;

  final String texto;
  final Color? _color;

  /// Si no se dio, el de la paleta del modo (un valor por defecto no puede leerla).
  Color get color => _color ?? pal.gris;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 9, bottom: 3),
      child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(color), letterSpacing: 0.3)),
    );
  }
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(8)),
      child: Text(texto, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
    );
  }
}

/// Un texto con ciertas palabras en negrita (el resumen de la asistencia: quién, a quién y qué día).
class _ConNegritas extends StatelessWidget {
  const _ConNegritas({required this.texto, required this.negritas});

  final String texto;
  final List<String> negritas;

  @override
  Widget build(BuildContext context) {
    final marcas = <({int desde, int hasta})>[];
    for (final n in negritas.where((x) => x.isNotEmpty)) {
      final i = texto.indexOf(n);
      if (i >= 0 && !marcas.any((m) => i < m.hasta && i + n.length > m.desde)) marcas.add((desde: i, hasta: i + n.length));
    }
    marcas.sort((a, b) => a.desde.compareTo(b.desde));
    final partes = <TextSpan>[];
    var pos = 0;
    for (final m in marcas) {
      if (m.desde > pos) partes.add(TextSpan(text: texto.substring(pos, m.desde)));
      partes.add(TextSpan(text: texto.substring(m.desde, m.hasta), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)));
      pos = m.hasta;
    }
    if (pos < texto.length) partes.add(TextSpan(text: texto.substring(pos)));
    return Text.rich(TextSpan(style: TextStyle(fontSize: 12.5, height: 1.45, color: pal.tinta2), children: partes));
  }
}

/// «Entrada  7:05 am → 7:30 am»: lo de antes tachado en rojo y lo de ahora en verde.
class _Cambio extends StatelessWidget {
  const _Cambio({required this.que, required this.antes, required this.despues});

  final String que;
  final String antes;
  final String despues;

  @override
  Widget build(BuildContext context) {
    final borrado = despues == '(eliminado)';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 82, child: Text(que, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF334155))))),
          Expanded(
            child: Text.rich(TextSpan(
              style: const TextStyle(fontSize: 12),
              children: [
                TextSpan(
                  text: antes,
                  style: TextStyle(color: pal.oscuro(Color(0xFFB91C1C)), decoration: TextDecoration.lineThrough, decorationColor: Color(0xFFFCA5A5)),
                ),
                TextSpan(text: '  →  ', style: TextStyle(color: pal.gris2)),
                TextSpan(
                  text: despues,
                  style: borrado
                      ? TextStyle(color: pal.gris, fontStyle: FontStyle.italic)
                      : TextStyle(color: pal.oscuro(Color(0xFF15803D)), fontWeight: FontWeight.w700),
                ),
              ],
            )),
          ),
        ],
      ),
    );
  }
}

/// Las marcas del día en una rejilla de dos, con su foto a un toque (la foto se pide con el token y el permiso).
class _Marcas extends StatelessWidget {
  const _Marcas({required this.marcas, required this.api, this.tachadas = false});

  final List<Map<String, dynamic>> marcas;
  final Api api;
  final bool tachadas;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: tachadas ? 0.6 : 1,
      child: LayoutBuilder(
        builder: (context, caja) {
          final ancho = (caja.maxWidth - 5) / 2;
          return Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final x in marcas)
                Container(
                  width: ancho,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(x, 'tipo').toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      Text(
                        txt(x, 'hora').isEmpty ? '—' : txt(x, 'hora'),
                        style: TextStyle(fontSize: 12, color: pal.tinta, decoration: tachadas ? TextDecoration.lineThrough : null),
                      ),
                      if (aBool(x['manual']) || aBool(x['fuera_horario']))
                        Wrap(spacing: 4, children: [
                          if (aBool(x['manual'])) const _Etiquetita('MANUAL', Color(0xFFFEF3C7), Color(0xFF92400E)),
                          if (aBool(x['fuera_horario'])) const _Etiquetita('FUERA DE HORA', Color(0xFFFEE2E2), Color(0xFF991B1B)),
                        ]),
                      if (txt(x, 'foto').isNotEmpty)
                        GestureDetector(
                          onTap: () => verImagenes(context, [NetworkImage(urlFotoRrhh(txt(x, 'foto')), headers: api.cabeceras)], titulo: txt(x, 'tipo')),
                          child: Padding(
                            padding: EdgeInsets.only(top: 2),
                            child: Text('📷 ver foto', style: TextStyle(fontSize: 11, color: pal.azulPrimario, fontWeight: FontWeight.w600)),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Etiquetita extends StatelessWidget {
  const _Etiquetita(this.texto, this.fondo, this.letra);

  final String texto;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 2),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(6)),
      child: Text(texto, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(letra))),
    );
  }
}

// ── Aviso de retraso o ausencia ──

class _AvisoAsistencia extends StatelessWidget {
  const _AvisoAsistencia({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final a = ficha.snapshot;
    final t = tonoDeAviso(a);
    final nombre = txt(a, 'colaborador');
    final propia = a['para_trabajador'] == true;
    final tipo = txt(a, 'aviso_tipo');
    final titulo = txt(a, 'titulo').isNotEmpty ? txt(a, 'titulo') : (txt(a, 'evento_label').isNotEmpty ? txt(a, 'evento_label') : 'Aviso de retraso o ausencia');
    // El nombre en negrita y separado de lo que pasa: «**Lionel Urrieta** — llega tarde (≈ 8:30) · caso transporte».
    final linea = txt(a, 'linea');
    final List<TextSpan> partes;
    if (tipo.isEmpty || linea.isEmpty) {
      partes = [TextSpan(text: nombre.isEmpty ? 'Aviso de asistencia' : nombre, style: const TextStyle(fontWeight: FontWeight.w800))];
    } else if (nombre.isNotEmpty && linea.startsWith('$nombre ')) {
      partes = [TextSpan(text: nombre, style: const TextStyle(fontWeight: FontWeight.w800)), TextSpan(text: ' — ${linea.substring(nombre.length + 1)}')];
    } else {
      partes = [TextSpan(text: linea)];
    }
    final sub = txt(a, 'sub').isNotEmpty ? txt(a, 'sub') : [txt(a, 'cargo'), txt(a, 'dia').isNotEmpty ? txt(a, 'dia') : txt(a, 'fecha')].where((x) => x.isNotEmpty).join(' · ');
    final relato = propia ? txt(a, 'relato') : '';
    final nota = propia ? txt(a, 'nota') : '';
    final resuelto = txt(a, 'resuelto');
    final hoy = DateTime.now();
    final hoyIso = '${hoy.year}-${'${hoy.month}'.padLeft(2, '0')}-${'${hoy.day}'.padLeft(2, '0')}';
    final fecha = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(txt(a, 'fecha_iso')) ? txt(a, 'fecha_iso') : '';
    final verMiAviso = propia && (fecha.isEmpty || fecha == hoyIso);
    final tenue = !(tipo.isNotEmpty && txt(a, 'estado_clave') == 'pendiente');
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.tono,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text('🕒 $titulo', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CaraColaborador(api: c.api, foto: txt(a, 'colaborador_foto'), nombre: txt(a, 'colaborador'), lado: 30),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(TextSpan(style: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w500, color: pal.tinta), children: partes)),
                    ),
                  ],
                ),
                if (sub.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, style: TextStyle(fontSize: 12, height: 1.4, color: pal.gris))),
                if (relato.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8)),
                    child: Text('«$relato»', style: TextStyle(fontSize: 13, height: 1.45, color: pal.tinta2)),
                  ),
                if (txt(a, 'origen').isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: relato.isNotEmpty ? 4 : 8),
                    child: Text(txt(a, 'origen'), style: TextStyle(fontSize: 12, height: 1.4, color: pal.oscuro(Color(0xFF475569)))),
                  ),
                if (nota.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(color: pal.claro(t.tinte), borderRadius: BorderRadius.circular(8)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(resuelto.isNotEmpty ? 'Lo resolvió $resuelto' : 'Nota de RRHH',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(t.tinta))),
                        Text('«$nota»', style: TextStyle(fontSize: 13, height: 1.45, color: pal.tinta2)),
                      ],
                    ),
                  )
                else if (resuelto.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Lo resolvió $resuelto', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(t.tinta))),
                  ),
                if (verMiAviso)
                  _BotonAviso(
                    texto: 'Ver mi aviso',
                    tono: t.tono,
                    tenue: tenue,
                    alTocar: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MiAvisoPantalla())),
                  )
                else if (!propia && c.gestionaAsistencia && !c.enHilo && aInt(a['colaborador_id']) > 0)
                  // A RRHH: ese día en «El día», con la hoja de esa persona abierta (el enlace de la web).
                  _BotonAviso(
                    texto: 'Revisar en Asistencias ›',
                    tono: t.tono,
                    tenue: tenue,
                    alTocar: () => abrirAsistencias(context, c.api, fecha: fecha, persona: aInt(a['colaborador_id'])),
                  ),
                _Comentar(ficha: ficha, c: c),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El botón ancho del aviso: lleno mientras el aviso siga abierto, en tenue lo ya decidido.
class _BotonAviso extends StatelessWidget {
  const _BotonAviso({required this.texto, required this.tono, required this.tenue, required this.alTocar});

  final String texto;
  final Color tono;
  final bool tenue;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: tenue ? pal.claro(Color(0xFFF0FDFA)) : tono,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              child: Text('$texto  ›',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tenue ? pal.oscuro(Color(0xFF115E59)) : Colors.white)),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Cobro ──

/// La tarjeta del cobro se pone al día sola (`ajax/cobro?accion=estado`), como la web: UNA petición para todas las
/// que se ven, y lo de hace menos de 20 segundos no se vuelve a pedir.
