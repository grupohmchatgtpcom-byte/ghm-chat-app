part of '../ficha_tarjetas.dart';

class _Pedido extends StatelessWidget {
  const _Pedido({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final e = estadoDePedido(s);
    final mat = materialDePedido(s);
    final items = aInt(s['items_count']);
    final ultimo = aMapa(s['ultimo']);
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['pedido_id']);
    final vigente = !c.enHilo && id > 0 ? c.ultimoMensajeDePedido?.call(id) : null;
    final superadaEnVivo = vigente != null && c.mensajeId > 0 && vigente.mensajeId > c.mensajeId;
    final inhabilitada = !c.enHilo && (aBool(s['inhabilitada']) || superadaEnVivo);
    final vigenteMid = superadaEnVivo ? vigente.mensajeId : aInt(s['reemplazada_por']);
    final nuevoEstadoLbl = superadaEnVivo && vigente.estadoLabel.isNotEmpty
        ? vigente.estadoLabel
        : txt(s, 'nuevo_estado_label');
    final factura = txt(s, 'factura');
    final chofer = txt(s, 'chofer');
    final vendedorEntrega = txt(s, 'vendedor_entrega');
    final devolucion = devolucionDePedido(s);

    final cuerpoDatos = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CabeceraFicha(
          icono: mat?.icono ?? '🛒',
          titulo: mat?.nombre ?? 'Pedido de venta',
          color: inhabilitada ? pal.gris : (mat?.color ?? azulPedido),
          sello: Sello('${e.icono} ${e.texto}', inhabilitada ? tonoGris : e.tono),
        ),
        _Folio(txt(s, 'folio').isEmpty ? '#$id' : txt(s, 'folio')),
        if (aBool(s['eliminacion_pendiente']) && !inhabilitada)
          const Padding(padding: EdgeInsets.only(bottom: 6), child: Sello('🗑️ Eliminación solicitada', tonoRojo)),
        LineaDePasos(paso: pasoPedidoV2(s), denegado: aBool(s['denegado']), compacta: true),
        _Cliente(txt(s, 'cliente')),
        DatosFicha([
          '📍 ${txt(s, 'ubicacion').isEmpty ? '—' : txt(s, 'ubicacion')}',
          '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
          if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
        ]),
        CajaTotal(
          izquierda: mat != null
              ? DatoFicha(etiqueta: 'Costo interno', valor: usd(s['costo_pop']), color: mat.color, tamanio: 17, debajo: 'Para el cliente: ${usd(0)}')
              : DatoFicha(etiqueta: 'Total', valor: usd(s['total']), color: const Color(0xFF15803D), tamanio: 17),
          derecha: DatoFicha(etiqueta: 'Productos', valor: '$items ítem${items == 1 ? '' : 's'}', derecha: true),
        ),
        if (txt(s, 'primer_item').isNotEmpty) PrimerProducto(icono: '🛍️', nombre: txt(s, 'primer_item'), total: items),
        if (ultimo.isNotEmpty) _Ultimo(ultimo),
      ],
    );

    return CajaFicha(
      recortar: true,
      apagada: inhabilitada,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (inhabilitada)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFE2E8F0)),
                border: Border(bottom: BorderSide(color: pal.claro(const Color(0xFFCBD5E1)))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🔒 FICHA INHABILITADA',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.4, color: pal.oscuro(const Color(0xFF475569))),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    nuevoEstadoLbl.isNotEmpty
                        ? 'Estado actualizado a: $nuevoEstadoLbl${txt(s, 'nueva_factura').isNotEmpty ? ' · Factura #${txt(s, 'nueva_factura')}' : ''}'
                        : 'El estado de este pedido se actualizó en una ficha más reciente.',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF334155))),
                  ),
                ],
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: e.tono.fondo,
                border: Border(bottom: BorderSide(color: e.tono.borde, width: 1.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${e.icono} ESTADO: ${e.texto.toUpperCase()}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, letterSpacing: 0.4, color: pal.oscuro(e.tono.letra)),
                  ),
                  if (factura.isNotEmpty || (txt(s, 'estado') == 'ruta' && chofer.isNotEmpty) || vendedorEntrega.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (factura.isNotEmpty)
                          Pastilla('🧾 Factura #$factura', fondo: const Color(0xFFFFFFFF), letra: const Color(0xFF0F172A)),
                        if (txt(s, 'estado') == 'ruta' && chofer.isNotEmpty)
                          Pastilla('🚚 Chofer: $chofer', fondo: const Color(0xFFFFFFFF), letra: const Color(0xFF0F172A)),
                        if (vendedorEntrega.isNotEmpty)
                          Pastilla('👤 Entrega: $vendedorEntrega', fondo: const Color(0xFFFFFFFF), letra: const Color(0xFF0F172A)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          if (devolucion != null)
            FranjaDevolucionPedido(
              info: devolucion,
              alTocar: !inhabilitada && devolucion.id > 0
                  ? () async {
                      final hecho = await abrirProcesoDevolucion(context, c.api, id: devolucion.id);
                      if (hecho == true) c.alCambiar?.call();
                    }
                  : null,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (inhabilitada)
                  IgnorePointer(child: Opacity(opacity: 0.56, child: cuerpoDatos))
                else
                  cuerpoDatos,
                if (inhabilitada)
                  BotonFicha(
                    texto: vigenteMid > 0 && c.irAMensaje != null
                        ? '🔒 Estado actualizado · Ir a ficha vigente ↓'
                        : '🔒 Ficha inhabilitada por actualización',
                    color: const Color(0xFF64748B),
                    claro: true,
                    alTocar: vigenteMid > 0 && c.irAMensaje != null ? () => c.irAMensaje!(vigenteMid) : null,
                  )
                else ...[
                  SoportesDelPedido(
                    soportes: aListaDeMapas(s['soportes']),
                    fotos: aMapa(s['fotos']),
                    fotosMini: aMapa(s['fotos_mini']),
                    entregado: (c.enHilo || s.containsKey('soportes')) &&
                        const {'entregado', 'despachado', 'completed'}.contains(txt(s, 'estado')),
                    esComodato: aBool(s['comodato']),
                    esPop: aBool(s['pop']),
                    compacto: true,
                    margen: const EdgeInsets.only(top: 10),
                  ),
                  BotonFicha(
                    texto: '📦 Ver pedido y gestionar ↗',
                    alTocar: () => abrirFichaPedido(context, c.api, mensajeId: c.enHilo ? 0 : c.mensajeId, pedidoId: id, conv: c.conv, alCambiar: c.alCambiar, snapshotInicial: s),
                  ),
                  _Comentar(ficha: ficha, c: c),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Cotización ──

class _Cotizacion extends StatelessWidget {
  const _Cotizacion({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _oro = Color(0xFFA16207);

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final e = estadoDePedido(s);
    final items = aInt(s['items_count']);
    final pedido = aMapa(s['pedido']);
    final idPedido = aInt(pedido['id']);
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: '📄', titulo: 'Cotización', color: _oro, sello: Sello('${e.icono} ${e.texto}', e.tono)),
          _Folio(txt(s, 'folio').isEmpty ? '#${ficha.entidadId}' : txt(s, 'folio')),
          if (idPedido > 0)
            InkWell(
              onTap: () => abrirFichaPedido(context, c.api, pedidoId: idPedido, conv: c.conv, alCambiar: c.alCambiar, snapshotInicial: pedido),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(TextSpan(
                  style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569))),
                  children: [
                    const TextSpan(text: '🛒 Pasó al pedido '),
                    TextSpan(text: txt(pedido, 'folio'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const TextSpan(text: ' ↗'),
                  ],
                )),
              ),
            ),
          _Cliente(txt(s, 'cliente')),
          DatosFicha([
            '📍 ${txt(s, 'ubicacion').isEmpty ? '—' : txt(s, 'ubicacion')}',
            '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
            if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
          ]),
          CajaTotal(
            izquierda: DatoFicha(etiqueta: 'Total', valor: usd(s['total']), color: const Color(0xFF15803D), tamanio: 17),
            derecha: DatoFicha(etiqueta: 'Productos', valor: '$items ítem${items == 1 ? '' : 's'}', derecha: true),
          ),
          if (txt(s, 'primer_item').isNotEmpty) PrimerProducto(icono: '🛍️', nombre: txt(s, 'primer_item'), total: items),
          BotonFicha(
            texto: s['vigente'] == false ? '📄 Ver la cotización ↗' : '📄 Ver, editar o enviar ↗',
            color: _oro,
            alTocar: c.mensajeId > 0 ? () => abrirCotizacion(context, c.api, mensajeId: c.mensajeId, conv: c.conv, alCambiar: c.alCambiar, snapshotInicial: s) : null,
          ),
        ],
      ),
    );
  }
}

// ── Visita ──

class _Visita extends StatelessWidget {
  const _Visita({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _marino = Color(0xFF0C4A6E);

  void _abrir(BuildContext context) {
    if (c.mensajeId > 0) abrirVisita(context, c.api, mensajeId: c.mensajeId, conv: c.conv, alCambiar: c.alCambiar, snapshotInicial: ficha.snapshot);
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final r = resultadoDeVisita(s);
    final comprobantes = aListaDeMapas(s['comprobantes']);
    final fotos = (s['fotos'] is List ? s['fotos'] as List : const []).map(aTexto).where((f) => f.isNotEmpty).toList();
    final sellos = sellosDeVisita(s);
    final cotizacionViva = comprobantes.any((x) => txt(x, 'tipo') == 'cotizacion' && x['vigente'] != false);
    return CajaFicha(
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: GaleriaSoportes(
                key: const ValueKey('ficha_visita_fotos'),
                titulo: txt(s, 'cliente').isEmpty ? 'Visita' : txt(s, 'cliente'),
                soportes: [
                  for (final f in fotos)
                    Soporte(
                      imagen: NetworkImage(urlDelSitio(f)),
                      alAbrirAparte: () => _abrir(context),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CabeceraFicha(icono: '📍', titulo: 'Visita a cliente', color: _marino, sello: Sello('${r.icono} ${r.texto}', r.tono)),
                _Folio(txt(s, 'cliente').isEmpty ? '—' : txt(s, 'cliente'), grande: true),
                DatosFicha([
                  '👤 ${txt(s, 'vendedor').isEmpty ? '—' : txt(s, 'vendedor')}',
                  if (txt(s, 'fecha').isNotEmpty) '📅 ${txt(s, 'fecha')}',
                  if (fotos.isEmpty) '📸 sin fotos',
                  if (aBool(s['gps'])) '🛰️ con ubicación',
                ]),
                if (sellos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 2),
                    child: Wrap(spacing: 5, runSpacing: 5, children: [for (final x in sellos) Pastilla(x.texto, fondo: x.fondo, letra: x.letra)]),
                  ),
                if (r.porcentaje != null)
                  CajaTotal(
                    centrar: true,
                    izquierda: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const MiniEtiqueta('Evaluación'),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: (r.porcentaje! / 100).clamp(0.0, 1.0),
                            minHeight: 8,
                            color: r.colorPorcentaje,
                            backgroundColor: pal.borde,
                          ),
                        ),
                      ],
                    ),
                    derecha: DatoFicha(
                      etiqueta: '',
                      valor: '${r.porcentaje!.round()}%',
                      color: r.colorPorcentaje,
                      tamanio: 17,
                      derecha: true,
                      debajo: '${txt(s, 'puntos')}/${txt(s, 'total_puntos')} pts',
                    ),
                  )
                else
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Sin preguntas puntuables: esta plantilla no lleva porcentaje.', style: TextStyle(fontSize: 11.5, color: pal.oscuro(Color(0xFF475569)))),
                  ),
                if (txt(s, 'nota').isNotEmpty) NotaCitada(txt(s, 'nota')),
                if (comprobantes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final cp in comprobantes) ChipDocumento(cp: cp, alTocarPedido: (id) => abrirFichaPedido(context, c.api, pedidoId: id, conv: c.conv, snapshotInicial: cp))],
                    ),
                  ),
                BotonFicha(
                  texto: '📍 Ver visita${cotizacionViva ? ' y su cotización' : ''} ↗',
                  color: _marino,
                  alTocar: c.mensajeId > 0 ? () => _abrir(context) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un pedido, cotización o cobro hecho en la visita (`visitaComprobanteChip`). El del pedido lleva a su ficha.
class ChipDocumento extends StatelessWidget {
  const ChipDocumento({super.key, required this.cp, this.alTocarPedido});

  final Map<String, dynamic> cp;
  final void Function(int id)? alTocarPedido;

  @override
  Widget build(BuildContext context) {
    final tipo = txt(cp, 'tipo');
    final pop = aBool(cp['pop']);
    final icono = pop ? '📦' : (const {'pedido': '🛒', 'cotizacion': '📄', 'cobro': '💵'}[tipo] ?? '🧾');
    final colores = const {
          'pedido': (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
          'cotizacion': (Color(0xFFFEF9C3), Color(0xFFA16207)),
          'cobro': (Color(0xFFDCFCE7), Color(0xFF15803D)),
        }[tipo] ??
        (const Color(0xFFE2E8F0), const Color(0xFF334155));
    final id = aInt(cp['id']);
    final irA = tipo == 'pedido' && id > 0 && alTocarPedido != null;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: colores.$1, borderRadius: BorderRadius.circular(999)),
      child: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(colores.$2)),
          children: [
            TextSpan(text: '$icono ${txt(cp, 'folio')} · ${pop ? 'costo ${usd(cp['costo'])}' : usd(cp['total'])} '),
            TextSpan(text: txt(cp, 'estado'), style: const TextStyle(fontWeight: FontWeight.w600)),
            if (irA) const TextSpan(text: ' ↗'),
          ],
        ),
      ),
    );
    return irA ? GestureDetector(onTap: () => alTocarPedido!(id), child: chip) : chip;
  }
}

// ── Observación ──

