part of '../ficha_tarjetas.dart';

class _Tramite extends StatelessWidget {
  const _Tramite({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  /// Lo que el snapshot no trae y el texto viejo sí (`**Descripción:** …`).
  static String _delTexto(String contenido, List<String> etiquetas) {
    for (final e in etiquetas) {
      final m = RegExp('\\*\\*$e:\\*\\*\\s*([^\\n•]+)', caseSensitive: false).firstMatch(contenido);
      if (m != null) return m.group(1)!.trim();
    }
    return '';
  }

  static double _monto(String crudo) => double.tryParse(crudo.replaceAll('.', '').replaceAll(',', '.')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final contenido = c.contenido;
    final cab = cabeceraDeTramite(ficha, contenido);
    final estadoCrudo = txt(s, 'estado').isNotEmpty ? txt(s, 'estado') : (contenido.contains('Aprobado') ? 'APROBADO' : 'registrado');
    final estado = estadoCrudo.toUpperCase();
    final sello = estadoDeTramite(estado);
    var desc = txt(s, 'descripcion').isNotEmpty ? txt(s, 'descripcion') : txt(s, 'titulo');
    if (desc.isEmpty) desc = _delTexto(contenido, const ['Descripción', 'Título', 'Concepto']);
    var prov = txt(s, 'proveedor').isNotEmpty ? txt(s, 'proveedor') : txt(s, 'proveedor_nombre');
    if (prov.isEmpty) prov = _delTexto(contenido, const ['Proveedor']);
    var forma = txt(s, 'forma_pago').replaceFirst('_', ' ').toUpperCase();
    if (forma.isEmpty) forma = _delTexto(contenido, const ['Forma de Pago']).toUpperCase();
    var bs = aNum(s['total_bs']);
    var montoUsd = aNum(s['monto_usd']) > 0 ? aNum(s['monto_usd']) : aNum(s['total_usd']);
    if (bs == 0 && montoUsd == 0 && contenido.isNotEmpty) {
      final mBs = RegExp(r'Bs\s*([\d.,]+)', caseSensitive: false).firstMatch(contenido);
      if (mBs != null) bs = _monto(mBs.group(1)!);
      final mUsd = RegExp(r'\$([\d.,]+)').firstMatch(contenido);
      if (mUsd != null) montoUsd = _monto(mUsd.group(1)!);
    }
    final folio = folioDeTramite(ficha, contenido);
    final nota = txt(s, 'nota_observacion');
    final quien = txt(s, 'usuario_accion');
    final primer = txt(s, 'primer_item');
    final items = aInt(s['items_count']) > 0 ? aInt(s['items_count']) : (primer.isNotEmpty ? 1 : 0);
    final fecha = c.fecha != null
        ? fechaErp('${c.fecha!.year}-${'${c.fecha!.month}'.padLeft(2, '0')}-${'${c.fecha!.day}'.padLeft(2, '0')} ${'${c.fecha!.hour}'.padLeft(2, '0')}:${'${c.fecha!.minute}'.padLeft(2, '0')}')
        : fechaErp(txt(s, 'fecha'));
    final soportesLista = <({String url, String etiqueta, bool pdf})>[];
    final vistosSop = <String>{};
    void pushSop(String raw, String etiqueta, {bool pdf = false}) {
      final u = urlDelSitio(raw);
      if (u.isEmpty || !vistosSop.add(u)) return;
      soportesLista.add((url: u, etiqueta: etiqueta, pdf: pdf || esPdf(u)));
    }

    final rawComprobante = txt(s, 'comprobante_egreso').isNotEmpty
        ? txt(s, 'comprobante_egreso')
        : (txt(s, 'comprobante').isNotEmpty
            ? txt(s, 'comprobante')
            : (txt(s, 'foto').isNotEmpty ? txt(s, 'foto') : txt(s, 'adjunto_ruta')));
    final esEgreso = txt(s, 'comprobante_egreso').isNotEmpty || (estado == 'APROBADO' && rawComprobante.isNotEmpty);
    final aprobado = estado == 'APROBADO' || estado == 'EJECUTADO' || esEgreso;
    final observado = estado == 'EN_OBSERVACION' || (nota.isNotEmpty && estado != 'RECHAZADO' && estado != 'APROBADO' && estado != 'EJECUTADO');
    // La aprobación del egreso (0.9.45): la de la web pide `esEgreso` (su clave, su tipo o el texto) y el egreso que nació
    // de ella (`gasto_id`) o, en el trámite «egreso», su propio número.
    final fichaDeEgreso = ficha.clave == 'egreso' || ficha.clave == 'egreso_tarjeta' || ficha.entidadTipo == 'egreso' || contenido.contains('Egreso');
    final gastoId = aInt(s['gasto_id']) > 0 ? aInt(s['gasto_id']) : (ficha.entidadTipo == 'egreso' ? ficha.entidadId : 0);

    final sDetalle = aListaDeMapas(s['soportes_detalle']);
    final sUrls = s['soportes'] is List ? (s['soportes'] as List).map(aTexto).where((u) => u.isNotEmpty).toList() : const <String>[];
    if (sDetalle.isNotEmpty) {
      for (var i = 0; i < sDetalle.length; i++) {
        final sp = sDetalle[i];
        final et = txt(sp, 'etiqueta').isNotEmpty ? txt(sp, 'etiqueta') : (i == 0 ? 'Pago / referencia' : (i == 1 ? 'Factura' : 'Soporte ${i + 1}'));
        pushSop(txt(sp, 'url'), et, pdf: aBool(sp['pdf']));
      }
    } else if (sUrls.isNotEmpty) {
      for (var i = 0; i < sUrls.length; i++) {
        pushSop(sUrls[i], i == 0 ? 'Pago / referencia' : (i == 1 ? 'Factura' : 'Soporte ${i + 1}'));
      }
    } else {
      if (rawComprobante.isNotEmpty) {
        pushSop(rawComprobante, (esEgreso || fichaDeEgreso) ? 'Pago / referencia' : 'Soporte');
      }
      if (txt(s, 'soporte_factura').isNotEmpty) {
        pushSop(txt(s, 'soporte_factura'), 'Factura');
      }
    }
    if (s['fotos'] is List) {
      var idx = soportesLista.length;
      for (final item in s['fotos'] as List) {
        idx++;
        if (item is String) {
          pushSop(item, 'Foto $idx');
        } else if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final u = txt(m, 'url').isNotEmpty ? txt(m, 'url') : txt(m, 'foto');
          pushSop(u, txt(m, 'nombre').isNotEmpty ? txt(m, 'nombre') : 'Foto $idx', pdf: aBool(m['pdf']));
        }
      }
    }
    final soporte = soportesLista.isNotEmpty;
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: cab.icono, titulo: cab.titulo, color: cab.color, sello: Sello(sello.texto, sello.tono)),
          if (folio.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(folio, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF0284C7)), fontFamily: 'monospace', letterSpacing: 0.5)),
            ),
          if (fichaDeEgreso && gastoId > 0) FranjaEgreso(api: c.api, gastoId: gastoId, margen: const EdgeInsets.only(bottom: 8)),
          if (estado == 'EN_ESPERA')
            _Banner(
              fondo: const Color(0xFFF0F9FF),
              borde: const Color(0xFFBAE6FD),
              color: const Color(0xFF0369A1),
              titulo: '👍 Solicitud Aceptada (En Espera de Pago)',
              lineas: [if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (observado)
            _Banner(
              fondo: const Color(0xFFFFF7ED),
              borde: const Color(0xFFFDBA74),
              color: const Color(0xFFC2410C),
              titulo: '⚠️ Puesto en Observación',
              lineas: [nota.isEmpty ? 'Requiere corrección' : nota, if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (estado == 'RECHAZADO')
            _Banner(
              fondo: const Color(0xFFFEF2F2),
              borde: const Color(0xFFFCA5A5),
              color: const Color(0xFFB91C1C),
              titulo: '❌ Solicitud Rechazada',
              lineas: [if (nota.isNotEmpty) 'Motivo: $nota', if (quien.isNotEmpty) 'Por: $quien'],
            ),
          if (aprobado)
            _Banner(
              fondo: const Color(0xFFF0FDF4),
              borde: const Color(0xFF86EFAC),
              color: const Color(0xFF15803D),
              titulo: '✅ Pago Aprobado y Procesado',
              lineas: [
                if (txt(s, 'egreso_folio').isNotEmpty || aInt(s['gasto_id']) > 0)
                  'Egreso: ${txt(s, 'egreso_folio').isNotEmpty ? txt(s, 'egreso_folio') : '#EGR-${'${aInt(s['gasto_id'])}'.padLeft(4, '0')}'}',
                if (txt(s, 'referencia').isNotEmpty) 'Ref / Op: ${txt(s, 'referencia')}',
                if (quien.isNotEmpty) 'Procesado por: $quien',
              ],
            ),
          if (fecha.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('📅 $fecha', style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600)),
            ),
          if (desc.isNotEmpty) ...[
            const MiniEtiqueta('Concepto / Descripción'),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(desc, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.35)),
            ),
          ],
          if (prov.isNotEmpty ||
              forma.isNotEmpty ||
              (primer.isEmpty && items > 0) ||
              (fichaDeEgreso && (txt(s, 'categoria_nombre').isNotEmpty || (txt(s, 'tipo_retiro').isNotEmpty && txt(s, 'tipo_retiro') != 'egreso'))))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (fichaDeEgreso && txt(s, 'tipo_retiro').isNotEmpty && txt(s, 'tipo_retiro') != 'egreso')
                    _Chip(
                      '🏷️ ${txt(s, 'tipo_retiro_label').isNotEmpty ? txt(s, 'tipo_retiro_label') : txt(s, 'tipo_retiro')}',
                      const Color(0xFFE0F2FE),
                      const Color(0xFF0369A1),
                      const Color(0xFFBAE6FD),
                    ),
                  if (fichaDeEgreso && txt(s, 'categoria_nombre').isNotEmpty)
                    _Chip('📍 ${txt(s, 'categoria_nombre')}', pal.superficie, pal.tinta2, pal.borde),
                  if (prov.isNotEmpty) _Chip('🏢 $prov', pal.superficie, pal.tinta2, pal.borde),
                  if (forma.isNotEmpty) _Chip('💳 $forma', const Color(0xFFEFF6FF), azulPedido, const Color(0xFFBFDBFE)),
                  if (primer.isEmpty && items > 0) _Chip('📦 $items ítem(s)', const Color(0xFFFAF5FF), const Color(0xFF7E22CE), const Color(0xFFE9D5FF)),
                ],
              ),
            ),
          if (primer.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: PrimerProducto(icono: '🛒', nombre: primer, total: items)),
          if (bs > 0 || montoUsd > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde, width: 1.5)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MiniEtiqueta('Monto Total'),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (bs > 0) Text(bolivares(bs), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.tinta)),
                      if (montoUsd > 0 && bs > 0) _Chip('(${usd(montoUsd)} USD)', const Color(0xFFDCFCE7), const Color(0xFF15803D), const Color(0xFF86EFAC)),
                      if (montoUsd > 0 && bs == 0) Text('${usd(montoUsd)} USD', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF15803D)))),
                    ],
                  ),
                ],
              ),
            ),
          if (soporte) _SoportesTramite(soportes: soportesLista, esEgreso: esEgreso || fichaDeEgreso),
          BotonFicha(
            texto: '📄 Ver Ficha Completa ↗',
            color: const Color(0xFF0284C7),
            alTocar: () => abrirFichaTramite(
              context,
              c.api,
              mensajeId: c.mensajeId,
              entidadTipo: ficha.entidadTipo.isEmpty ? ficha.clave : ficha.entidadTipo,
              entidadId: ficha.entidadId,
              alCambiar: c.alCambiar,
              snapshotInicial: s,
            ),
          ),
          if (fichaDeEgreso && gastoId > 0) _Comentar(ficha: ficha, c: c),
        ],
      ),
    );
  }
}

/// Bloque de soportes en la ficha de trámite/egreso: muestra 1 o 2+ soportes (pago/referencia + factura) igual que la web.
class _SoportesTramite extends StatelessWidget {
  const _SoportesTramite({required this.soportes, required this.esEgreso});

  final List<({String url, String etiqueta, bool pdf})> soportes;
  final bool esEgreso;

  @override
  Widget build(BuildContext context) {
    final fotos = <ImageProvider>[];
    final indiceFoto = <int, int>{};
    for (var i = 0; i < soportes.length; i++) {
      if (!soportes[i].pdf) {
        indiceFoto[i] = fotos.length;
        fotos.add(NetworkImage(soportes[i].url));
      }
    }

    Widget vistaContenido(int i, double alto) {
      final sp = soportes[i];
      if (sp.pdf) {
        return InkWell(
          onTap: () => abrirEnlace(context, sp.url),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: alto,
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFEFF6FF)),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
            ),
            alignment: Alignment.center,
            child: Text(
              '📄 Ver PDF',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0284C7))),
            ),
          ),
        );
      }
      return GestureDetector(
        onTap: () => verImagenes(context, fotos, inicial: indiceFoto[i] ?? 0, titulo: sp.etiqueta),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.network(
            sp.url,
            height: alto,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => InkWell(
              onTap: () => abrirEnlace(context, sp.url),
              child: Container(
                height: alto,
                color: pal.claro(const Color(0xFFF1F5F9)),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.attach_file_rounded, color: pal.oscuro(const Color(0xFF475569))),
                    const SizedBox(height: 3),
                    Text('Abrir soporte', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF0284C7)))),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (soportes.length == 1) {
      final unico = soportes.first;
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 4, bottom: 6),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    esEgreso ? '🧾 Soporte de Pago / Referencia' : '📷 Soporte adjunto',
                    style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFF475569)), fontWeight: FontWeight.w700),
                  ),
                ),
                InkWell(
                  onTap: () => abrirEnlace(context, unico.url),
                  child: Text('Ver completo ↗', style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFF0284C7)), fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            vistaContenido(0, unico.pdf ? 68 : 140),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '🧾 Soportes (${soportes.length}) · Pago y Factura',
            style: TextStyle(fontSize: 11, color: pal.oscuro(const Color(0xFF475569)), fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < soportes.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _tarjetaMiniSoporte(context, soportes[i], vistaContenido(i, 105))),
                const SizedBox(width: 8),
                Expanded(
                  child: i + 1 < soportes.length
                      ? _tarjetaMiniSoporte(context, soportes[i + 1], vistaContenido(i + 1, 105))
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _tarjetaMiniSoporte(BuildContext context, ({String url, String etiqueta, bool pdf}) sp, Widget contenido) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sp.etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => abrirEnlace(context, sp.url),
                child: Text('↗', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0284C7)))),
              ),
            ],
          ),
          const SizedBox(height: 4),
          contenido,
        ],
      ),
    );
  }
}

/// Un movimiento del flujo de caja, IGUAL que la web (`renderizarTarjetaMovimientoCaja` y su CSS `.ccj-*`/`.mvc-*`,
/// 23-24 oct 2026; el usuario mandó la captura de un egreso): la cabecera de su color («💸 EGRESO REGISTRADO»), los
/// soportes en grande, qué fue, «Egreso · fecha · #id · origen», el monto (verde si entra, ámbar si sale), lo que
/// cambió, el detalle en filas (la etiqueta a la izquierda y el valor a la derecha, en negrita), la observación y quién
/// y cuándo con «Abrir Flujo de Caja ↗».
class _Movimiento extends StatelessWidget {
  const _Movimiento({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _letra = Color(0xFF1E293B);
  static const _gris = Color(0xFF64748B);
  static const _oscuro = Color(0xFF0F172A);
  static const _raya = Color(0xFFEEF2F7);

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final id = aInt(s['id']) > 0 ? aInt(s['id']) : ficha.entidadId;
    final entra = aBool(s['entra']);
    final eliminado = aBool(s['eliminado']);
    // Las fichas viejas solo traen `soporte`.
    final lista = [for (final x in (s['soportes'] is List ? s['soportes'] as List : const [])) aTexto(x)].where((u) => u.isNotEmpty).toList();
    final urls = lista.isNotEmpty ? lista : [if (txt(s, 'soporte').isNotEmpty) txt(s, 'soporte')];
    final soportes = [
      for (final u in urls)
        Soporte(
          imagen: esPdf(u) ? null : NetworkImage(urlDelSitio(u)),
          pdf: esPdf(u),
          alAbrirAparte: () => abrirEnlace(context, urlDelSitio(u)),
        ),
    ];
    final cambios = aListaDeMapas(s['cambios']);
    final detalle = <(String, String)>[
      ('Categoría', txt(s, 'categoria')),
      ('Cuenta', txt(s, 'cuenta')),
      ('Forma de pago', txt(s, 'forma_pago')),
      ('Referencia', txt(s, 'referencia')),
      ('Beneficiario', txt(s, 'beneficiario')),
      ('Tasa', txt(s, 'tasa')),
      ('Registró', txt(s, 'registro')),
    ].where((d) => d.$2.isNotEmpty).toList();
    final sub = [txt(s, 'tipo'), txt(s, 'fecha'), if (id > 0) '#$id', txt(s, 'origen')].where((x) => x.isNotEmpty).join(' · ');

    final estiloEt = TextStyle(fontSize: 12.5, color: pal.oscuro(_gris), fontWeight: FontWeight.w600, height: 1.3);
    final estiloValor = TextStyle(fontSize: 12.5, color: pal.oscuro(_letra), fontWeight: FontWeight.w700, height: 1.35, fontFeatures: const [FontFeature.tabularFigures()]);
    // `.ccj-fila`: fila adaptativa (en bloque si el valor es largo, en 2 columnas si cabe holgado).
    Widget filaTexto(String et, String valor) => FilaDatoFicha(
          etiqueta: et,
          valorTexto: valor,
          estiloEtiqueta: estiloEt,
          estiloValor: estiloValor,
          colorBorde: pal.claro(_raya),
          padding: const EdgeInsets.symmetric(vertical: 4),
        );
    Widget filaCambio(Map<String, dynamic> x) {
      final et = txt(x, 'que');
      final antes = txt(x, 'antes').isEmpty ? '—' : txt(x, 'antes');
      final despues = txt(x, 'despues').isEmpty ? '—' : txt(x, 'despues');
      final plano = '$antes → $despues';
      final bloque = esDatoLargoFicha(et, plano);
      return FilaDatoFicha(
        etiqueta: et,
        valorTexto: plano,
        estiloEtiqueta: estiloEt,
        estiloValor: estiloValor,
        colorBorde: pal.claro(_raya),
        padding: const EdgeInsets.symmetric(vertical: 4),
        valorWidget: Text.rich(
          TextSpan(children: [
            TextSpan(
              text: antes,
              style: const TextStyle(decoration: TextDecoration.lineThrough, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
            ),
            TextSpan(text: ' → $despues'),
          ]),
          textAlign: bloque ? TextAlign.left : TextAlign.right,
          style: estiloValor,
        ),
      );
    }
    // `.ccj-sec`.
    Widget seccion(String t) => Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 3),
          child: Text(t.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.oscuro(_gris), letterSpacing: 0.3)),
        );

    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(Color(0xFFE2E8F0)), width: 1.5),
        boxShadow: const [BoxShadow(color: Color(0x0D000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.ccj-cab`.
          Container(
            color: aColor(s['color_cab']) ?? const Color(0xFF334155),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '${txt(s, 'emoji').isEmpty ? '🧾' : txt(s, 'emoji')} ${(txt(s, 'titulo').isEmpty ? 'Movimiento de caja' : txt(s, 'titulo')).toUpperCase()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ),
          // `.ccj-cuerpo` (un borrado se ve algo apagado).
          Opacity(
            opacity: eliminado ? 0.85 : 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GaleriaSoportes(soportes: soportes),
                  Text(
                    txt(s, 'descripcion').isEmpty ? 'Movimiento #$id' : txt(s, 'descripcion'),
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(_oscuro), height: 1.3),
                  ),
                  if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 1), child: Text(sub, style: TextStyle(fontSize: 12, color: pal.oscuro(_gris)))),
                  // `.mvc-monto`: verde si entra, ámbar si sale.
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${entra ? '+' : '−'} ${txt(s, 'monto')}',
                      style: TextStyle(
                        fontSize: 19.5,
                        fontWeight: FontWeight.w900,
                        height: 1.15,
                        color: entra ? pal.oscuro(Color(0xFF15803D)) : pal.oscuro(Color(0xFFB45309)),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  // La aprobación de HOY (0.9.45, `chat-egresos.js`): solo de lo que sale de la caja y sigue en el flujo.
                  if (!eliminado && id > 0 && (txt(s, 'tipo') == 'Egreso' || txt(s, 'tipo') == 'Reembolso'))
                    FranjaEgreso(api: c.api, gastoId: id),
                  if (eliminado)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFFEE2E2)), borderRadius: BorderRadius.circular(999)),
                      child: Text('Eliminado', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF991B1B)))),
                    ),
                  if (cambios.isNotEmpty) ...[
                    seccion('Lo que cambió'),
                    for (final x in cambios) filaCambio(x),
                  ],
                  if (detalle.isNotEmpty) ...[
                    seccion('Detalle'),
                    for (final d in detalle) filaTexto(d.$1, d.$2),
                  ],
                  if (txt(s, 'observacion').isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: pal.claro(Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pal.claro(Color(0xFFE2E8F0))),
                      ),
                      child: Text('📝 ${txt(s, 'observacion')}', style: TextStyle(fontSize: 12.5, color: pal.oscuro(_letra))),
                    ),
                  // `.ccj-pie`: quién (en negrita), cuándo y el enlace al Flujo de Caja.
                  if (txt(s, 'quien').isNotEmpty || txt(s, 'cuando').isNotEmpty || txt(s, 'link').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 9),
                      child: Text.rich(
                        TextSpan(children: [
                          if (txt(s, 'quien').isNotEmpty) ...[
                            TextSpan(text: txt(s, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                            const TextSpan(text: ' · '),
                          ],
                          TextSpan(text: txt(s, 'cuando')),
                          if (txt(s, 'link').isNotEmpty) ...[
                            const TextSpan(text: ' · '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: GestureDetector(
                                onTap: () => abrirEnlace(context, urlDelSitio(txt(s, 'link'))),
                                child: const Text('Abrir Flujo de Caja ↗', style: TextStyle(fontSize: 12, color: Color(0xFF2563EB), fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ],
                        ]),
                        style: TextStyle(fontSize: 12, color: pal.oscuro(_gris), height: 1.4),
                      ),
                    ),
                  _Comentar(ficha: ficha, c: c),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.fondo, required this.borde, required this.color, required this.titulo, required this.lineas});

  final Color fondo;
  final Color borde;
  final Color color;
  final String titulo;
  final List<String> lineas;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.claro(borde), width: 1.5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo.toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
          for (final l in lineas)
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(l, style: TextStyle(fontSize: 11.5, color: pal.oscuro(color), fontWeight: FontWeight.w600, height: 1.35))),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.texto, this.fondo, this.letra, this.borde);

  final String texto;
  final Color fondo;
  final Color letra;
  final Color borde;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(6), border: Border.all(color: pal.claro(borde))),
      child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(letra))),
    );
  }
}
