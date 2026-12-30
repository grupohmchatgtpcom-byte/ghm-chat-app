part of '../ficha_tarjetas.dart';

class _Cobro extends StatefulWidget {
  const _Cobro({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<_Cobro> createState() => _CobroState();
}

class _CobroState extends State<_Cobro> {
  static final _frescos = <int, ({DateTime cuando, Map<String, dynamic> snap})>{};
  static final _pedidos = <int>{};
  static final _avisar = StreamController<void>.broadcast();
  static bool? _puedeCxc2;
  static Timer? _espera;
  static Api? _api;

  StreamSubscription<void>? _escucha;
  Timer? _cada;
  bool _bajandoPdf = false;
  bool _recibiendo = false;
  String? _abriendoFactura;

  int get _id {
    final s = widget.ficha.snapshot;
    return aInt(s['id']) > 0 ? aInt(s['id']) : widget.ficha.entidadId;
  }

  @override
  void initState() {
    super.initState();
    _escucha = _avisar.stream.listen((_) {
      if (mounted) setState(() {});
    });
    _pedir(widget.c.api, _id);
    _cada = Timer.periodic(const Duration(seconds: 60), (_) => _pedir(widget.c.api, _id));
  }

  @override
  void dispose() {
    _escucha?.cancel();
    _cada?.cancel();
    super.dispose();
  }

  static void _pedir(Api api, int id) {
    if (id <= 0) return;
    final f = _frescos[id];
    if (f != null && DateTime.now().difference(f.cuando) < const Duration(seconds: 20) && _puedeCxc2 != null) return;
    _api = api;
    _pedidos.add(id);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 400), _refrescar);
  }

  static Future<void> _refrescar() async {
    final api = _api;
    if (api == null || _pedidos.isEmpty) return;
    final ids = _pedidos.take(60).toList();
    _pedidos.removeAll(ids);
    try {
      final r = await api.get('/ajax/cobro', query: {'accion': 'estado', 'ids': ids.join(',')});
      _puedeCxc2 = aBool(r['puede_cxc2']);
      final cobros = aMapa(r['cobros']);
      final ahora = DateTime.now();
      for (final id in ids) {
        final s = cobros['$id'];
        if (s is Map<String, dynamic>) _frescos[id] = (cuando: ahora, snap: s);
      }
      _avisar.add(null);
    } on ApiError {
      // Se queda la ficha como llegó; el minuto siguiente lo intenta otra vez.
    }
  }

  Future<void> _verComprobante(int total) => verComprobanteCobro(context, widget.c.api, _id, total);

  Future<void> _escribirle(int usuario) => escribirleA(context, widget.c.api, widget.c.chats, usuario);

  /// El comprobante de ESTE cobro en PDF (7 nov 2026, el usuario: «el documento de ese cobro: el monto, la factura exacta,
  /// los productos, cómo está pagando el cliente, el vendedor, todo»): `cobro/{id}/pdf` con el token, el mismo
  /// `CobroComprobanteController` de la web. Se comparte (WhatsApp, correo), como la factura en PDF de Mis clientes.
  Future<void> _comprobantePdf(String cliente) async {
    if (_bajandoPdf) return;
    setState(() => _bajandoPdf = true);
    final id = _id;
    final nombre = 'Cobro $id${cliente.isEmpty ? '' : ' - $cliente'}.pdf';
    final error = await compartirPdf(widget.c.api, '$apiBase/cobro/$id/pdf', nombre, 'Comprobante del cobro #$id');
    if (!mounted) return;
    setState(() => _bajandoPdf = false);
    if (error != null) avisoCorto(context, error, mal: true);
  }

  Future<void> _editarCobro() async {
    final res = await abrirCobro(
      context,
      api: widget.c.api,
      local: widget.c.local ?? AlmacenEnArchivos(),
      miId: widget.c.miId,
      conv: widget.c.conv,
      chats: widget.c.chats,
      editarId: _id,
    );
    if (!mounted || res == null || res.isEmpty) return;
    _frescos[_id] = (cuando: DateTime.now(), snap: res);
    _avisar.add(null);
  }

  Future<void> _editarCasheaCobranza() async {
    final res = await abrirEditarCasheaCobranza(context, api: widget.c.api, registroId: _id);
    if (!mounted || res == null) return;
    if (res.isNotEmpty) {
      _frescos[_id] = (cuando: DateTime.now(), snap: res);
      _avisar.add(null);
    } else {
      _frescos.remove(_id);
      _pedir(widget.c.api, _id);
    }
  }

  /// «Marcar como recibido» (13 nov 2026, `App\Cxc2\RecibidoEfectivo`): Administración dice que ya tiene el efectivo, y
  /// el cobro pasa a verificación. Quién puede lo dice el servidor (`recibido.puede`); aquí se pregunta y se manda.
  Future<void> _recibir() async {
    final id = _id;
    final seguro = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Marcar como recibido'),
        content: const Text(textoConfirmarRecibido),
        actions: [
          TextButton(key: const ValueKey('cobro_recibir_no'), onPressed: () => Navigator.pop(c, false), child: const Text('Todavía no')),
          FilledButton(key: const ValueKey('cobro_recibir_si'), onPressed: () => Navigator.pop(c, true), child: const Text('Sí, lo tengo')),
        ],
      ),
    );
    if (seguro != true || !mounted) return;
    final mensajero = ScaffoldMessenger.maybeOf(context);
    setState(() => _recibiendo = true);
    try {
      final r = exigirExito(await widget.c.api.post('/ajax/cobro', {'accion': 'recibir', 'id': '$id'}));
      // La ficha al día que manda el servidor, sin esperar al minuto.
      if (r['cobro'] is Map<String, dynamic>) _frescos[id] = (cuando: DateTime.now(), snap: r['cobro'] as Map<String, dynamic>);
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('✅ ${txt(r, 'msg').isEmpty ? 'Efectivo recibido.' : txt(r, 'msg')}')));
      _avisar.add(null);
    } on ApiError catch (e) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('⚠️ ${e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje}'),
          backgroundColor: const Color(0xFF991B1B),
        ));
    }
    if (mounted) setState(() => _recibiendo = false);
  }

  /// «Ver factura» (13 nov 2026): la factura tal como la imprime el POS. El servidor da su enlace (`factura_impresa`, que
  /// comprueba que quien mira ve la ficha y que el número es del cobro) y se abre dentro de la app, como las demás páginas
  /// del sistema.
  Future<void> _verFacturaImpresa(String numero) async {
    if (_abriendoFactura != null) return;
    setState(() => _abriendoFactura = numero);
    try {
      final r = exigirExito(await widget.c.api.get('/ajax/cobro', query: {'accion': 'factura_impresa', 'id': '$_id', 'numero': numero}));
      final url = txt(r, 'url');
      if (!mounted) return;
      if (url.isEmpty) {
        avisoCorto(context, 'No se pudo abrir la factura.', mal: true);
      } else {
        await abrirEnlace(context, url);
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _abriendoFactura = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final s = _frescos[id]?.snap ?? widget.ficha.snapshot;
    final estado = txt(s, 'estado').isEmpty ? 'registrado' : txt(s, 'estado');
    final tono = tonoDeCobro(estado);
    // El efectivo por recibir (13 nov 2026): null si el cobro no lleva ese paso. Un servidor de antes no manda la clave,
    // y entonces la ficha y sus botones quedan como en la 0.9.36.
    final recibido = s['recibido'] is Map ? aMapa(s['recibido']) : null;
    final devolucion = s['devolucion'] is Map ? aMapa(s['devolucion']) : null;
    final devueltoActivo = devolucion != null && aBool(devolucion['activa']);
    final servidorNuevo = s.containsKey('recibido');
    final clase = claseCxc2(s);
    final cl = _clasesCxc2[clase]!;
    // Un «Cobro por Cashea» de facturas vencidas (17 nov 2026, `App\Cxc2\CobroCashea`): la C amarilla en la cabecera y su
    // sello con lo que financia Cashea, como la web (`esCashea` de chat-cobro.js).
    final esCashea = clase == 'cobro' && aNum(s['cashea_usd']) > 0.005;
    const suave = Color(0xFF556274);
    const texto = Color(0xFF334155);
    const verde = Color(0xFF13753C);
    if (s['existe'] == false) {
      return CajaFicha(
        child: Opacity(
          opacity: 0.8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CabeceraCobro(id: id, etiqueta: 'Borrado', tono: tonoGris),
              // Borrado a pedido de alguien (28 oct 2026): quién lo pidió, quién lo aprobó y por qué.
              Text(textoCobroEliminado(s).isEmpty ? 'Este cobro ya no está en CxC2.' : textoCobroEliminado(s),
                  style: TextStyle(fontSize: 13, height: 1.4, color: pal.oscuro(texto))),
            ],
          ),
        ),
      );
    }
    final cliente = aMapa(s['cliente']);
    final clientesLista = leerClientesCobro(s['clientes']);
    final cliTitulo = etiquetaClientesCobro(clientesLista, txt(cliente, 'nombre'));
    final cliCompleto = etiquetaClientesCobroCompleta(clientesLista, cliTitulo);
    final reporto = aMapa(s['reporto']);
    final verificado = aMapa(s['verificado']);
    final procesado = aMapa(s['procesado']);
    final facturas = aListaDeMapas(s['facturas']);
    final numerosDeFacturas = [for (final f in facturas) if (txt(f, 'numero').isNotEmpty) txt(f, 'numero')];
    String factura(Map<String, dynamic> f) => '${txt(f, 'numero')}${f['monto'] != null ? ' ${usd(f['monto'])}' : ''}';
    final lineaFacturas = facturas.length > 3
        ? '${facturas.take(2).map(factura).join(' · ')} y ${facturas.length - 2} más'
        : facturas.map(factura).join(' · ');
    String diaMes(String iso) {
      final p = iso.length >= 10 ? iso.substring(0, 10).split('-') : const <String>[];
      return p.length == 3 ? '${p[2]}/${p[1]}' : iso;
    }

    final dg = s['desglose'] is Map ? aMapa(s['desglose']) : null;
    final tieneDesglose = dg != null && (aNum(dg['bcv_bs']) > 0.005 || aNum(dg['usdt_bs']) > 0.005);
    final esTasaDesglose = tieneDesglose || txt(s, 'tasa_tipo').toLowerCase() == 'desglose';
    final tasa = aNum(s['monto_bs']) > 0
        ? (esTasaDesglose
            ? 'Desglose BCV + USDT'
            : '${txt(s, 'tasa_tipo').isEmpty ? 'tasa ' : '${txt(s, 'tasa_tipo').toUpperCase()} '}${formatoMonto(aNum(s['tasa']))}')
        : '';
    final nota = txt(procesado, 'nota').isNotEmpty ? txt(procesado, 'nota') : txt(verificado, 'nota');
    final pasos = [
      (t: 'Registrado', hecho: true, quien: txt(reporto, 'nombre'), cuando: txt(s, 'registrado_en')),
      // «Recibido» por Administración, entre Registrado y Verificado, en el cobro en efectivo (13 nov 2026).
      if (recibido != null)
        (
          t: 'Recibido',
          hecho: txt(recibido, 'fecha').isNotEmpty || verificado.isNotEmpty || procesado.isNotEmpty,
          quien: txt(recibido, 'por'),
          cuando: txt(recibido, 'fecha'),
        ),
      (t: 'Verificado', hecho: verificado.isNotEmpty, quien: txt(verificado, 'por'), cuando: txt(verificado, 'fecha')),
      (t: 'Procesado', hecho: procesado.isNotEmpty, quien: txt(procesado, 'por'), cuando: txt(procesado, 'fecha')),
    ];
    final soyQuienReporta = aInt(reporto['id']) == widget.c.miId && widget.c.miId > 0;
    final fotos = aInt(s['fotos']);
    final botones = <Widget>[
      // Lo primero que tiene que hacer Administración con esta ficha, a la vista.
      if (recibido != null && aBool(recibido['puede']))
        _BotonCobro(
          key: const ValueKey('cobro_recibir'),
          icono: _recibiendo ? Icons.hourglass_top_rounded : Icons.check_rounded,
          texto: 'Marcar como recibido',
          fuerte: true,
          alTocar: _recibiendo ? null : _recibir,
        ),
      if (devueltoActivo && aBool(devolucion['puede_editar']))
        _BotonCobro(
          key: const ValueKey('cobro_editar_devuelto'),
          icono: Icons.edit_rounded,
          texto: 'Editar cobro',
          fuerte: true,
          alTocar: _editarCobro,
        ),
      if (esCashea && aBool(s['puede_editar_cashea_cobranza']))
        _BotonCobro(
          key: const ValueKey('cobro_editar_cashea_cobranza'),
          icono: Icons.tune_rounded,
          texto: 'Editar monto Cashea',
          fuerte: true,
          alTocar: _editarCasheaCobranza,
        ),
      if (fotos > 0 && widget.c.enHilo) _BotonCobro(icono: Icons.attach_file_rounded, texto: 'Comprobante', alTocar: () => _verComprobante(fotos)),
      // La factura impresa, una por factura y hasta tres (13 nov 2026); el servidor de antes no la sabe dar.
      if (servidorNuevo)
        for (final n in numerosDeFacturas.take(3))
          _BotonCobro(
            key: ValueKey('cobro_factura_impresa_$n'),
            icono: _abriendoFactura == n ? Icons.hourglass_top_rounded : Icons.receipt_rounded,
            texto: numerosDeFacturas.length == 1 ? 'Ver factura' : 'Factura $n',
            alTocar: _abriendoFactura != null ? null : () => _verFacturaImpresa(n),
          ),
      // La factura y todo lo que le ha pasado (30 oct 2026): para quien ve la ficha, aunque no tenga CxC2. Desde el
      // 13 nov 2026, con «Ver factura» al lado, se llama «Historial».
      if (numerosDeFacturas.isNotEmpty)
        _BotonCobro(
          icono: servidorNuevo ? Icons.history_rounded : Icons.receipt_long_rounded,
          texto: servidorNuevo
              ? (numerosDeFacturas.length == 1 ? 'Historial de la factura' : 'Historial de las facturas')
              : (numerosDeFacturas.length == 1 ? 'Ver la factura' : 'Ver las facturas'),
          alTocar: () => verFacturaDeLaFicha(context, widget.c.api, id, numerosDeFacturas),
        ),
      // El comprobante de ESTE cobro en PDF (7 nov 2026): el monto, cómo pagó, sus facturas con los productos y el soporte.
      _BotonCobro(
        key: const ValueKey('cobro_comprobante_pdf'),
        icono: _bajandoPdf ? Icons.hourglass_top_rounded : Icons.picture_as_pdf_rounded,
        texto: _bajandoPdf ? 'Preparando el PDF…' : 'Comprobante PDF',
        alTocar: () => _comprobantePdf(cliTitulo),
      ),
      if (_puedeCxc2 == true) _BotonCobro(icono: Icons.open_in_new_rounded, texto: 'Abrir en CxC2', alTocar: () => abrirEnlace(context, '$servidor/cxc2/$id')),
      if (!soyQuienReporta && aInt(reporto['id']) > 0)
        _BotonCobro(icono: Icons.chat_bubble_outline_rounded, texto: 'Escribirle', alTocar: () => _escribirle(aInt(reporto['id']))),
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: devueltoActivo ? const Color(0xFFF59E0B) : (esCashea ? const Color(0xFFF0D400) : pal.claro(Color(0xFFE2E7EF)))),
        boxShadow: const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Opacity(
        opacity: estado == 'anulado' ? 0.8 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CabeceraCobro(id: id, etiqueta: txt(s, 'estado_label').isEmpty ? estado : txt(s, 'estado_label'), tono: tono, clase: clase, cashea: esCashea),
            if (devueltoActivo) ...[
              const Padding(padding: EdgeInsets.only(bottom: 6), child: Sello('Devuelto para corrección', tonoAmbar)),
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFFFCD34D))),
                ),
                child: Text(
                  'Devuelto por ${txt(devolucion, 'por').isEmpty ? 'CxC' : txt(devolucion, 'por')}: ${txt(devolucion, 'obs')}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF92400E)), height: 1.35),
                ),
              ),
            ],
            // Un descuento o una nota de CxC2 llega por aquí también (las Reglas de «Cobro»): su sello dice qué es.
            if (clase != 'cobro') Padding(padding: const EdgeInsets.only(bottom: 6), child: Sello(cl.sello, tonoAmbar)),
            if (esCashea)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SelloCobroCashea(
                  financia: aNum(s['cashea_usd']).toDouble(),
                  orden: txt(s, 'cashea_orden'),
                  inicialUsd: aNum(s['cashea_inicial_usd']).toDouble(),
                  inicialPct: aNum(s['cashea_inicial_pct']).toDouble(),
                ),
              ),
            // Los comprobantes en grande (24 oct 2026, como la web); en el hilo de comentarios, solo el botón.
            if (fotos > 0 && !widget.c.enHilo)
              GaleriaComprobantesCobro(api: widget.c.api, id: id, fotos: fotos, alVerTodos: () => _verComprobante(fotos)),
            Text(cliTitulo, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: pal.tinta)),
            if (clientesLista.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(cliCompleto, style: TextStyle(fontSize: 12, color: pal.oscuro(suave), height: 1.35)),
              ),
            const SizedBox(height: 2),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text('${clase == 'descuento' ? '− ' : ''}${usd(s['total_usd'])}',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: [FontFeature.tabularFigures()])),
                if (aNum(s['monto_bs']) > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(bolivares(s['monto_bs']), style: TextStyle(fontSize: 13, color: pal.oscuro(suave), fontFeatures: [FontFeature.tabularFigures()])),
                  ),
              ],
            ),
            // Qué % de la factura es el descuento (27 oct 2026, como la web: `pctDescuento` de chat-cobro.js).
            if (clase == 'descuento' && aNum(s['descuento_pct']) > 0) _PctDescuento(s),
            if (clase == 'cobro') ...[
              _LineaCobro('${txt(s, 'metodo_label')}${txt(s, 'banco').isEmpty ? '' : ' a ${txt(s, 'banco')}'}${tasa.isEmpty ? '' : ' · $tasa'}'),
              if (tieneDesglose) ...[
                if (aNum(dg['usdt_bs']) > 0.005)
                  _LineaCobro(
                    'Tramo Divisa: ${bolivares(dg['usdt_bs'])} a USDT ${formatoMonto(aNum(dg['usdt_tasa']))} (${usd(dg['usdt_usd'])})',
                  ),
                if (aNum(dg['bcv_bs']) > 0.005)
                  _LineaCobro(
                    'Tramo BCV: ${bolivares(dg['bcv_bs'])} a BCV ${formatoMonto(aNum(dg['bcv_tasa']))} (${usd(dg['bcv_usd'])})',
                  ),
              ],
              _LineaCobro('${txt(s, 'ref').isEmpty ? '' : 'Ref ${txt(s, 'ref')} · '}pagó el ${diaMes(txt(s, 'fecha_pago'))}'),
            ] else ...[
              // Un descuento o una nota no tiene método ni referencia: qué es y qué hace con la factura (como la web).
              _LineaCobro(
                  '${clase == 'descuento' ? (txt(s, 'descuento_tipo') == 'producto' ? 'Descuento por producto' : 'Descuento general') : cl.nombre} · pedido el ${diaMes(txt(s, 'fecha_pago'))}'),
              _LineaCobro(
                clase == 'descuento'
                    ? 'Baja la factura al procesarlo: no es un pago.'
                    : (clase == 'nc' ? 'Abona a la factura al procesarla.' : 'Sube la deuda de la factura al procesarla.'),
                color: const Color(0xFF93540A),
              ),
            ],
            if (lineaFacturas.isNotEmpty) _LineaCobro(lineaFacturas),
            if (aNum(s['iva_usd']) > 0) _LineaCobro('Incluye IVA ${usd(s['iva_usd'])} · no va a la factura'),
            if (aBool(s['anticipo_exceso'])) const _LineaCobro('Lo que sobra queda a favor del cliente'),
            if (aBool(s['pago_con_descuento'])) const _LineaCobro('El cliente dice que pagó con descuento', color: Color(0xFF93540A)),
            if (recibido != null && aBool(recibido['pendiente'])) const _LineaCobro('Efectivo por recibir en Administración', color: Color(0xFF93540A)),
            if (estado != 'anulado')
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 2),
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(Color(0xFFE2E7EF))))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < pasos.length; i++)
                      Expanded(
                        child: Column(
                          children: [
                            SizedBox(
                              height: 20,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == 0 ? Colors.transparent : (pasos[i].hecho && pasos[i - 1].hecho ? verde : pal.claro(Color(0xFFE2E7EF))),
                                    ),
                                  ),
                                  Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: pasos[i].hecho ? verde : pal.tarjeta,
                                      border: pasos[i].hecho ? null : Border.all(color: pal.claro(Color(0xFFCFD7E3)), width: 2),
                                    ),
                                    child: pasos[i].hecho ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
                                  ),
                                  Expanded(
                                    child: Container(
                                      height: 2,
                                      color: i == pasos.length - 1 ? Colors.transparent : (pasos[i].hecho && pasos[i + 1].hecho ? verde : pal.claro(Color(0xFFE2E7EF))),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(pasos[i].t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.oscuro(texto))),
                            if (pasos[i].hecho && pasos[i].quien.isNotEmpty)
                              Text(
                                '${pasos[i].quien.split(' ').first} · ${diaMes(pasos[i].cuando)}',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 10.5, color: pal.oscuro(suave)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            if (nota.isNotEmpty) _LineaCobro('«$nota»', cursiva: true),
            if (s['historial_cambios'] is List && (s['historial_cambios'] as List).isNotEmpty)
              Builder(builder: (_) {
                final ult = aMapa((s['historial_cambios'] as List).first);
                final cant = (s['historial_cambios'] as List).length;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '📝 ${txt(ult, 'titulo')}${txt(ult, 'quien').isEmpty ? '' : ' · ${txt(ult, 'quien')}'}${cant > 1 ? ' (+${cant - 1})' : ''}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta),
                        ),
                        if (txt(ult, 'resumen').isNotEmpty)
                          Text(txt(ult, 'resumen'), style: TextStyle(fontSize: 12, color: pal.oscuro(texto), height: 1.3)),
                        if (txt(ult, 'motivo').isNotEmpty)
                          Text('«${txt(ult, 'motivo')}»', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: pal.oscuro(suave))),
                      ],
                    ),
                  ),
                );
              }),
            // La solicitud de eliminación (28 oct 2026): su aviso y, a quien le toca, sus botones. La respuesta trae la
            // ficha al día y se pinta sin esperar al minuto.
            if (s['eliminacion'] is Map)
              ZonaEliminacionCobro(
                api: widget.c.api,
                id: id,
                eliminacion: aMapa(s['eliminacion']),
                alResponder: (cobro) {
                  _frescos[id] = (cuando: DateTime.now(), snap: cobro);
                  _avisar.add(null);
                },
              ),
            if (botones.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: botones)),
            _Comentar(ficha: widget.ficha, c: widget.c),
          ],
        ),
      ),
    );
  }
}

/// Cobro, descuento o nota de CxC2 (`CobrosChat::clase`, 26 oct 2026): cómo se llama, su sello y su icono. Los cuatro
/// llegan por las mismas Reglas de «Cobro»; sin esto, un descuento aprobado parecía un cobro (`CLASES_CXC2` de la web).
const _clasesCxc2 = <String, ({String nombre, String sello, IconData icono})>{
  'cobro': (nombre: 'Cobro', sello: '', icono: Icons.receipt_long_rounded),
  'descuento': (nombre: 'Descuento', sello: 'Descuento · no es un pago', icono: Icons.sell_rounded),
  'nc': (nombre: 'Nota de crédito', sello: 'Nota de crédito', icono: Icons.description_rounded),
  'nd': (nombre: 'Nota de débito', sello: 'Nota de débito', icono: Icons.description_rounded),
};

/// La clase del registro que trae la ficha; un valor raro (o ninguno, las fichas viejas) es un cobro.
String claseCxc2(Map<String, dynamic> s) => _clasesCxc2.containsKey(txt(s, 'clase')) ? txt(s, 'clase') : 'cobro';

class _CabeceraCobro extends StatelessWidget {
  const _CabeceraCobro({required this.id, required this.etiqueta, required this.tono, this.clase = 'cobro', this.cashea = false});

  final int id;
  final String etiqueta;
  final Tono tono;
  final String clase;

  /// Vino de un «Cobro por Cashea»: la pastilla amarilla con la C, antes del estado.
  final bool cashea;

  @override
  Widget build(BuildContext context) {
    final cl = _clasesCxc2[clase] ?? _clasesCxc2['cobro']!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: pal.claro(Color(0xFFE9EFF9)), borderRadius: BorderRadius.circular(9)),
            child: Icon(cl.icono, size: 16, color: pal.oscuro(azulGhm)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text('${cl.nombre} #$id', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF334155))))),
          if (cashea) ...[const PastillaCashea(), const SizedBox(width: 6)],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(999)),
            child: Text(etiqueta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.oscuro(tono.letra))),
          ),
        ],
      ),
    );
  }
}

/// «15 %», con hasta dos decimales y la coma de Venezuela (`fmtPct` de la web).
String porcentajeVe(num n) {
  final t = n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${t.replaceAll('.', ',')} %';
}

/// «10 %», «5 % y 10 %», o «del 5 % al 20 %» si son más de tres (`listaPct` de la web).
String listaDePorcentajes(List<num> l) {
  final v = [for (final x in l) if (x > 0) x];
  if (v.length > 3) {
    final menor = v.reduce((a, b) => a < b ? a : b);
    final mayor = v.reduce((a, b) => a > b ? a : b);
    return 'del ${porcentajeVe(menor)} al ${porcentajeVe(mayor)}';
  }
  if (v.length > 1) return '${v.sublist(0, v.length - 1).map(porcentajeVe).join(', ')} y ${porcentajeVe(v.last)}';
  return v.map(porcentajeVe).join();
}

/// Debajo del monto de un descuento: «**15 %** de la factura ($309,33)» y, en el de por producto, sus %.
class _PctDescuento extends StatelessWidget {
  const _PctDescuento(this.s);

  final Map<String, dynamic> s;

  @override
  Widget build(BuildContext context) {
    final total = aNum(s['factura_total']);
    final lineas = s['descuento_pct_lineas'] is List ? [for (final x in s['descuento_pct_lineas'] as List) aNum(x)] : <num>[];
    final porProducto = txt(s, 'descuento_tipo') == 'producto' && lineas.isNotEmpty;
    final color = pal.nocturno ? pal.tinta2 : const Color(0xFF334155);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: porcentajeVe(aNum(s['descuento_pct'])), style: const TextStyle(fontWeight: FontWeight.w800)),
          TextSpan(text: ' de la factura${total > 0 ? ' (${usd(total)})' : ''}'),
          if (porProducto) TextSpan(text: ' · por producto: ${listaDePorcentajes(lineas)}'),
        ]),
        style: TextStyle(fontSize: 13, height: 1.4, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

class _LineaCobro extends StatelessWidget {
  const _LineaCobro(this.texto, {this.color = _gris, this.cursiva = false});

  static const _gris = Color(0xFF334155);

  final String texto;
  final Color color;
  final bool cursiva;

  @override
  Widget build(BuildContext context) {
    // De noche la descripción va en blanco, que se lea (27 oct 2026, el usuario: «pon esas letras blancas»); un color
    // de aviso (el ámbar de «pagó con descuento») se aclara con su tono.
    final Color c;
    if (!pal.nocturno) {
      c = cursiva ? const Color(0xFF556274) : color;
    } else {
      c = cursiva || color == _gris ? pal.tinta2 : pal.oscuro(color);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(texto, style: TextStyle(fontSize: 13, height: 1.4, color: c, fontStyle: cursiva ? FontStyle.italic : null)),
    );
  }
}

class _BotonCobro extends StatelessWidget {
  const _BotonCobro({super.key, required this.icono, required this.texto, required this.alTocar, this.fuerte = false});

  final IconData icono;
  final String texto;

  /// Null: apagado mientras se manda.
  final VoidCallback? alTocar;

  /// Lleno, en azul: lo que le toca hacer a quien mira (`cob-btn-fuerte` de la web).
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final letra = fuerte ? Colors.white : pal.oscuro(azulGhm);
    return Opacity(
      opacity: alTocar == null ? 0.6 : 1,
      child: Material(
        color: fuerte ? (pal.nocturno ? pal.azulPrimario : azulGhm) : pal.claro(Color(0xFFF4F6FA)),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: alTocar,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icono, size: 15, color: letra),
                  const SizedBox(width: 6),
                  Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: fuerte ? FontWeight.w700 : FontWeight.w600, color: letra)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La pregunta antes de «Marcar como recibido», la misma de `ChatCobro.recibir` de la web.
const textoConfirmarRecibido = '¿Ya tienes el efectivo de este cobro en la mano? Se marca como recibido y pasa a verificación.';

// ── Ruta ──

