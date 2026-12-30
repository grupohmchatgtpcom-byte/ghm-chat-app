import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/cache_offline.dart';
import '../api/cobros_offline.dart';
import '../estado/app_estado.dart';
import '../estado/chats_estado.dart';
import '../estado/cobro_cashea_estado.dart';
import '../estado/cobro_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/eliminacion_cobro.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_tarjetas.dart';
import '../ui/foto_producto.dart';
import '../ui/historia_factura.dart';
import 'cashea.dart' show PastillaCashea, SelloCobroCashea;
import 'cobro.dart';
import 'cobro_cashea_editar_cobranza.dart' show ListaHistorialCashea, abrirEditarCasheaCobranza;
import 'comentarios.dart';
import '../ui/apariencia.dart';

/// El color de cada estado del cobro, como los chips de la web (`.cob-chip[data-e]`).
(Color, Color) tonoEstadoCobro(String e) => switch (e) {
      'verificado' => (cobAzulT, cobAzul),
      'procesado' => (cobVerdeT, cobVerde),
      'anulado' => (const Color(0xFFEEF1F5), cobSuave),
      'borrado' => (cobRojoT, cobRojo),
      _ => (cobAmbarT, cobAmbar),
    };

String etiquetaEstadoCobro(String e) =>
    const {'registrado': 'Registrado', 'verificado': 'Verificado', 'procesado': 'Procesado', 'anulado': 'Anulado', 'borrado': 'Borrado'}[e] ?? 'Registrado';

class _ChipEstado extends StatelessWidget {
  const _ChipEstado(this.estado, {this.texto});

  final String estado;
  final String? texto;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = tonoEstadoCobro(estado);
    return Pastilla(texto ?? etiquetaEstadoCobro(estado), fondo: fondo, letra: letra);
  }
}

/// «Mis cobros» (`misCobros` de la web): lo que registré en 30 días y lo que la cobranza cargó de mis clientes.
class MisCobrosPantalla extends StatefulWidget {
  const MisCobrosPantalla({super.key, required this.estado, this.chats});

  final CobroEstado estado;
  final ChatsEstado? chats;

  @override
  State<MisCobrosPantalla> createState() => _MisCobrosPantallaState();
}

class _MisCobrosPantallaState extends State<MisCobrosPantalla> {
  String _pestana = 'mios';
  Map<String, dynamic>? _datos;
  String? _error;
  bool _subiendoCola = false;

  @override
  void initState() {
    super.initState();
    ColaCobrosOffline.instancia.cargar(widget.estado.miId, local: widget.estado.local);
    _cargar();
  }

  Future<void> _cargar() async {
    if (_datos == null) {
      final cache = await widget.estado.api.leerCache('/ajax/cobro', query: const {'accion': 'mis_cobros'});
      if (cache != null && mounted && _datos == null) {
        setState(() => _datos = cache);
      }
    }
    try {
      final d = await widget.estado.misCobros();
      if (!mounted) return;
      setState(() {
        _datos = d;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      final hayEnCola = ColaCobrosOffline.instancia.pendientesDe(widget.estado.miId).isNotEmpty;
      if (e.sinRed && (_datos != null || hayEnCola)) {
        setState(() {
          _datos ??= const {'ok': true, 'mios': [], 'de_mis_clientes': [], '_offline': true};
          _error = null;
        });
      } else {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      }
    }
  }

  Future<void> _sincronizarCola() async {
    if (_subiendoCola) return;
    setState(() => _subiendoCola = true);
    try {
      final n = await ColaCobrosOffline.instancia.sincronizar(
        widget.estado.api,
        widget.estado.miId,
        local: widget.estado.local,
      );
      if (!mounted) return;
      if (n > 0) {
        avisoCorto(context, n == 1 ? '✅ 1 cobro subido al sistema.' : '✅ $n cobros subidos al sistema.');
        await _cargar();
      } else {
        final rem = ColaCobrosOffline.instancia.pendientesDe(widget.estado.miId);
        if (rem.isNotEmpty) {
          avisoCorto(context, rem.first.ultimoError ?? 'Sin conexión: siguen en cola para subir.', mal: rem.first.ultimoError != null);
        }
      }
    } finally {
      if (mounted) setState(() => _subiendoCola = false);
    }
  }

  Future<void> _descartarPendiente(CobroPendiente c) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar cobro en cola?'),
        content: Text('Se borrará el cobro sin enviar de «${c.clienteNombre}» (${cobUsd(c.totalUsd)}).'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Descartar')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    await ColaCobrosOffline.instancia.eliminar(widget.estado.miId, c.claveUuid, local: widget.estado.local);
    setState(() {});
  }

  Widget _bloquePendientes() {
    return ValueListenableBuilder<int>(
      valueListenable: ColaCobrosOffline.instancia.cambios,
      builder: (context, _, __) {
        final cola = ColaCobrosOffline.instancia.pendientesDe(widget.estado.miId);
        if (cola.isEmpty) return const SizedBox.shrink();
        return Container(
          key: const ValueKey('mis_cobros_cola_offline'),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pal.claro(cobAmbarT),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.claro(cobAmbar).withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.cloud_upload_outlined, size: 19, color: pal.oscuro(cobAmbar)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      cola.length == 1
                          ? '1 cobro pendiente por subir'
                          : '${cola.length} cobros pendientes por subir',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(cobAmbar)),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('mis_cobros_subir_ahora'),
                    onPressed: _subiendoCola ? null : _sincronizarCola,
                    child: Text(_subiendoCola ? 'Subiendo…' : 'Subir ahora'),
                  ),
                ],
              ),
              for (final c in cola)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${c.clienteNombre} · ${cobUsd(c.totalUsd)}',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta)),
                            ),
                            if (c.facturasResumen.isNotEmpty)
                              Text('Facturas: ${c.facturasResumen}', style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
                            if (c.ultimoError != null)
                              Text(c.ultimoError!, style: TextStyle(fontSize: 12, color: pal.oscuro(cobRojo), fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Descartar',
                        icon: Icon(Icons.delete_outline_rounded, size: 19, color: pal.oscuro(cobRojo)),
                        onPressed: () => _descartarPendiente(c),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final lista = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(_pestana == 'mios' ? d['mios'] : d['de_mis_clientes']);
    return Scaffold(
      backgroundColor: cobFondo,
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.oscuro(cobTinta),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mis cobros', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text('Últimos 30 días', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(62),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: _Pestanas(
              actual: _pestana,
              alElegir: (p) => setState(() => _pestana = p),
              opciones: const [('mios', 'Míos', ''), ('clientes', 'De mis clientes', 'por el dpto. de CxC')],
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: _error != null && d == null
            ? ListView(children: [CargandoFicha(error: _error, alReintentar: _cargar)])
            : d == null
                ? const CargandoFicha()
                : lista.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        children: [
                          if (_pestana == 'mios') _bloquePendientes(),
                          if (esRespuestaOffline(d))
                            BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 58, 16, 30),
                            child: Column(
                              children: [
                                const Icon(Icons.receipt_long_rounded, size: 46, color: Color(0xFF9AA6B8)),
                                const SizedBox(height: 10),
                                Text(
                                  _pestana == 'clientes'
                                      ? 'El dpto. de CxC no ha registrado cobros de tus clientes en los últimos 30 días.'
                                      : 'No hay cobros enviados en los últimos 30 días.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14.5, color: pal.oscuro(cobSuave), height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                        children: [
                          if (_pestana == 'mios') _bloquePendientes(),
                          if (esRespuestaOffline(d))
                            BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
                          for (var i = 0; i < lista.length; i++) ...[
                            if (i > 0) const SizedBox(height: 8),
                            _FilaMio(
                              x: lista[i],
                              conQuien: _pestana == 'clientes',
                              alTocar: () async {
                                await Navigator.of(context).push(MaterialPageRoute<void>(
                                  builder: (_) => DetalleCobroPantalla(estado: widget.estado, id: aInt(lista[i]['id']), chats: widget.chats),
                                ));
                                _cargar();
                              },
                            ),
                          ],
                        ],
                      ),
      ),
    );
  }
}

class _FilaMio extends StatelessWidget {
  const _FilaMio({required this.x, required this.conQuien, required this.alTocar});

  final Map<String, dynamic> x;
  final bool conQuien;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final meta = [
      '#${aInt(x['id'])}',
      fechaErp(aTexto(x['fecha'])),
      if (aTexto(x['factura']).isNotEmpty) aTexto(x['factura']),
      if (conQuien && aTexto(x['registro']).isNotEmpty) aTexto(x['registro']),
    ].join(' · ');
    final nota = aTexto(x['nota']);
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      etiquetaClientesCobro(leerClientesCobro(x['clientes']), aTexto(x['cliente'])),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (aBool(x['devuelto'])) ...[
                    const Pastilla('Devuelto para corrección', fondo: cobAmbarT, letra: cobAmbar),
                    const SizedBox(width: 6),
                  ],
                  // Con una eliminación esperando a CxC (28 oct 2026), su marca, como la web.
                  if (aBool(x['eliminacion_pendiente'])) ...[
                    const Pastilla('Eliminación pedida', fondo: cobRojoT, letra: cobRojo),
                    const SizedBox(width: 6),
                  ],
                  _ChipEstado(aTexto(x['estado'])),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(cobUsd(aNum(x['total_usd'])), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()])),
                  const SizedBox(width: 10),
                  Expanded(child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave)))),
                  Text('Ver detalle', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(cobAzul))),
                  Icon(Icons.chevron_right_rounded, size: 18, color: pal.oscuro(cobAzul)),
                ],
              ),
              // Pagado con el remanente del cliente (11 nov 2026): con su rótulo, que sin él parecería un cobro sin foto.
              if (aTexto(x['metodo']) == metodoRemanente)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.account_balance_wallet_rounded, size: 15, color: pal.oscuro(cobSuave)),
                      const SizedBox(width: 6),
                      Text('Saldo a favor del cliente', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobSuave))),
                    ],
                  ),
                ),
              if (aBool(x['devuelto']) && aTexto(x['devuelto_obs']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Devuelto: «${aTexto(x['devuelto_obs'])}»',
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobAmbar))),
                ),
              if (nota.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('«$nota»', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: pal.oscuro(cobTexto))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El detalle de un cobro (`detalle` de la web): el recibo, su línea de tiempo (quién dio cada paso, cuándo y qué
/// anotó), el pago, las facturas con «Ver qué compró», el comprobante y la conversación con la cobranza.
class DetalleCobroPantalla extends StatefulWidget {
  const DetalleCobroPantalla({super.key, required this.estado, required this.id, this.chats});

  final CobroEstado estado;
  final int id;
  final ChatsEstado? chats;

  @override
  State<DetalleCobroPantalla> createState() => _DetalleCobroPantallaState();
}

class _DetalleCobroPantallaState extends State<DetalleCobroPantalla> {
  Map<String, dynamic>? _s;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final s = await widget.estado.detalle(widget.id);
      if (!mounted) return;
      setState(() {
        _s = s;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final cliente = s == null ? const <String, dynamic>{} : aMapa(s['cliente']);
    final clientesLista = s == null ? const <({int id, String nombre})>[] : leerClientesCobro(s['clientes']);
    final cliSub = etiquetaClientesCobro(clientesLista, aTexto(cliente['nombre']));
    return Scaffold(
      backgroundColor: cobFondo,
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.oscuro(cobTinta),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cobro #${widget.id}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            Text(cliSub.isEmpty ? 'Detalle del cobro' : cliSub,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
          ],
        ),
      ),
      body: s == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(s)),
      bottomNavigationBar: s == null ? null : _pie(s),
    );
  }

  Widget _cuerpo(Map<String, dynamic> s) {
    if (s['existe'] == false) {
      return ListView(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(30, 80, 30, 30),
            child: Column(
              children: [
                Icon(Icons.delete_outline_rounded, size: 48, color: Color(0xFF9AA6B8)),
                SizedBox(height: 10),
                Text('Ya no está en CxC2', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                SizedBox(height: 4),
                Text(textoCobroEliminado(s).isEmpty ? 'Este cobro se borró en CxC2.' : textoCobroEliminado(s),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: pal.oscuro(cobSuave))),
              ],
            ),
          ),
        ],
      );
    }
    final estado = aTexto(s['estado']);
    final cliente = aMapa(s['cliente']);
    final clientesLista = leerClientesCobro(s['clientes']);
    final nombreCab = etiquetaClientesCobro(clientesLista, aTexto(cliente['nombre']));
    final montoBs = aNumONulo(s['monto_bs']);
    final tasaTipo = aTexto(s['tasa_tipo']);
    final dg = s['desglose'] is Map ? aMapa(s['desglose']) : null;
    final tieneDesglose = dg != null && (aNum(dg['bcv_bs']) > 0.005 || aNum(dg['usdt_bs']) > 0.005);
    final esTasaDesglose = tieneDesglose || tasaTipo.toLowerCase() == 'desglose';
    final tasa = montoBs != null && montoBs > 0
        ? (esTasaDesglose
            ? 'Desglose BCV + USDT'
            : '${tasaTipo.isEmpty ? 'Tasa' : tasaTipo.toUpperCase()} ${formatoMonto(aNum(s['tasa']))}')
        : '';
    final pasos = aListaDeMapas(s['pasos']);
    final facturas = aListaDeMapas(s['facturas']);
    final fotos = aInt(s['fotos']);
    final aprobado = s['aprobado'] is Map ? aMapa(s['aprobado']) : null;
    final devolucion = s['devolucion'] is Map ? aMapa(s['devolucion']) : null;
    final devueltoActivo = devolucion != null && aBool(devolucion['activa']);
    final reporto = aMapa(s['reporto']);
    final queFalta = aTexto(s['que_falta']);
    // Con el remanente del cliente (`anticipo_cliente`, «Saldo a favor del cliente»): no lleva comprobante, y se dice.
    final conRemanente = aTexto(s['metodo']) == metodoRemanente;
    final datos = <(String, String, String?)>[
      ('Cómo pagó', '${aTexto(s['metodo_label'])}${aTexto(s['banco']).isNotEmpty ? ' a ${aTexto(s['banco'])}' : ''}', null),
      if (aTexto(s['ref']).isNotEmpty) ('Referencia', aTexto(s['ref']), null),
      ('Fecha del pago', fechaErp(aTexto(s['fecha_pago'])), null),
      if (conRemanente && fotos == 0) ('Comprobante', 'No lleva: es saldo a favor', null),
      if (tieneDesglose) ...[
        if (aNum(dg['usdt_bs']) > 0.005)
          (
            'Tramo Divisa',
            '${bolivares(dg['usdt_bs'])} a USDT ${formatoMonto(aNum(dg['usdt_tasa']))} (${cobUsd(aNum(dg['usdt_usd']))})',
            null,
          ),
        if (aNum(dg['bcv_bs']) > 0.005)
          (
            'Tramo BCV',
            '${bolivares(dg['bcv_bs'])} a BCV ${formatoMonto(aNum(dg['bcv_tasa']))} (${cobUsd(aNum(dg['bcv_usd']))})',
            null,
          ),
      ] else if (tasa.isNotEmpty)
        ('Tasa', tasa, null),
      if (aNum(s['iva_usd']) > 0) ('IVA incluido', cobUsd(aNum(s['iva_usd'])), 'no se abona a la factura'),
      if (aTexto(s['vendedor']).isNotEmpty) ('Comisiona', aTexto(s['vendedor']), null),
      if (aTexto(reporto['nombre']).isNotEmpty) ('Lo registró', aTexto(reporto['nombre']), s['del_chat'] == true ? 'desde el chat' : null),
      if (s['anticipo_exceso'] == true) ('Lo que sobra', 'A favor del cliente', null),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _Caja(
          child: Column(
            children: [
              _ChipEstado(estado, texto: aTexto(s['estado_label']).isEmpty ? null : aTexto(s['estado_label'])),
              if (devueltoActivo)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Pastilla('Devuelto para corrección', fondo: cobAmbarT, letra: cobAmbar),
                ),
              const SizedBox(height: 8),
              Text(cobUsd(aNum(s['total_usd'])), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()])),
              if (montoBs != null && montoBs > 0) Text('${bolivares(montoBs)} · $tasa', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
              const SizedBox(height: 4),
              Text(nombreCab, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTexto))),
              if (clientesLista.length > 1) ...[
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in clientesLista)
                      if (c.nombre.isNotEmpty) Pastilla(c.nombre, fondo: cobFondo, letra: cobTexto),
                  ],
                ),
              ],
              // Un «Cobro por Cashea» (17 nov 2026): lo que financia Cashea y su orden, con la C.
              if (aNum(s['cashea_usd']) > 0.005) ...[
                const SizedBox(height: 10),
                SelloCobroCashea(
                  financia: aNum(s['cashea_usd']).toDouble(),
                  orden: aTexto(s['cashea_orden']),
                  inicialUsd: aNum(s['cashea_inicial_usd']).toDouble(),
                  inicialPct: aNum(s['cashea_inicial_pct']).toDouble(),
                ),
                if (aBool(s['puede_editar_cashea_cobranza'])) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('detalle_editar_cashea_cobranza'),
                    onPressed: () async {
                      final f = await abrirEditarCasheaCobranza(context, api: widget.estado.api, registroId: widget.id);
                      if (f != null && mounted) _cargar();
                    },
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Editar monto Cashea'),
                  ),
                ],
              ],
            ],
          ),
        ),
        const _Etiqueta('Estatus'),
        _Caja(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < pasos.length; i++) _PasoLinea(p: pasos[i], ultimo: i == pasos.length - 1),
              if (estado == 'anulado')
                const _Aviso(texto: 'Este cobro está anulado en CxC2.', fondo: Color(0xFFEEF1F5), letra: cobSuave, icono: Icons.block_rounded)
              else if (queFalta.isNotEmpty)
                _Aviso(
                  texto: queFalta,
                  fondo: estado == 'procesado' ? cobVerdeT : cobAmbarT,
                  letra: estado == 'procesado' ? cobVerde : cobAmbar,
                  icono: estado == 'procesado' ? Icons.check_circle_rounded : Icons.schedule_rounded,
                ),
              if (aprobado != null)
                _Aviso(
                  texto: 'Aprobado${aTexto(aprobado['quien']).isNotEmpty ? ' por ${aTexto(aprobado['quien'])}' : ''}'
                      '${aTexto(aprobado['fecha']).isNotEmpty ? ' el ${fechaErp(aTexto(aprobado['fecha']))}' : ''}.',
                  fondo: cobAzulT,
                  letra: cobAzul,
                  icono: Icons.verified_rounded,
                ),
              if (devueltoActivo) ...[
                _Aviso(
                  texto: 'Devuelto por ${aTexto(devolucion['por']).isEmpty ? 'CxC' : aTexto(devolucion['por'])}: «${aTexto(devolucion['obs'])}»',
                  fondo: cobAmbarT,
                  letra: cobAmbar,
                  icono: Icons.reply_rounded,
                ),
                if (aBool(devolucion['puede_editar']))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: cobAzul, minimumSize: const Size(double.infinity, 46)),
                      onPressed: () async {
                        await abrirCobro(
                          context,
                          api: widget.estado.api,
                          local: widget.estado.local,
                          miId: widget.estado.miId,
                          conv: widget.estado.conv,
                          chats: widget.chats,
                          editarId: widget.id,
                        );
                        if (mounted) _cargar();
                      },
                      icon: const Icon(Icons.edit_rounded, size: 18),
                      label: const Text('Editar cobro'),
                    ),
                  ),
              ],
              if (s['eliminacion'] is Map)
                ZonaEliminacionCobro(
                  api: widget.estado.api,
                  id: widget.id,
                  eliminacion: aMapa(s['eliminacion']),
                  // Borrado, de vuelta a la lista (que se pide otra vez); si no, el detalle al día, como la web.
                  alResponder: (cobro) {
                    if (!mounted) return;
                    if (cobro['existe'] == false) {
                      Navigator.of(context).maybePop();
                    } else {
                      _cargar();
                    }
                  },
                ),
            ],
          ),
        ),
        const _Etiqueta('El pago'),
        _Caja(
          child: Column(
            children: [
              for (final d in datos)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 118, child: Text(d.$1, style: TextStyle(fontSize: 13.5, color: pal.oscuro(cobSuave)))),
                      Expanded(
                        child: Text.rich(TextSpan(
                          text: d.$2,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta)),
                          children: [
                            if (d.$3 != null) TextSpan(text: '  ${d.$3}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: pal.oscuro(cobSuave))),
                          ],
                        )),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (s['pago_con_descuento'] == true)
          const _Aviso(texto: 'El cliente dice que pagó con descuento.', fondo: cobAmbarT, letra: cobAmbar, icono: Icons.warning_amber_rounded),
        if (facturas.isNotEmpty) ...[
          _Etiqueta(facturas.length == 1 ? 'La factura' : '${facturas.length} facturas'),
          _Caja(
            relleno: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < facturas.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: cobLinea),
                  _FacturaDelCobro(
                    f: facturas[i],
                    alVer: aInt(facturas[i]['contact_id']) > 0
                        ? () => verFacturaCobro(context, widget.estado, aTexto(facturas[i]['numero']), contacto: aInt(facturas[i]['contact_id']))
                        : (clientesLista.length > 1
                            ? () => verFacturaDeLaFicha(context, widget.estado.api, widget.id, [aTexto(facturas[i]['numero'])])
                            : (aInt(cliente['id']) > 0
                                ? () => verFacturaCobro(context, widget.estado, aTexto(facturas[i]['numero']), contacto: aInt(cliente['id']))
                                : null)),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (fotos > 0) ...[
          const _Etiqueta('Comprobante'),
          Material(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => verComprobanteCobro(context, widget.estado.api, widget.id, fotos),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: cobAzulT, borderRadius: BorderRadius.circular(12)),
                      child: Icon(Icons.image_rounded, color: pal.oscuro(cobAzul)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fotos == 1 ? '1 foto' : '$fotos fotos', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta))),
                          Text('Toca para verlo en grande', style: TextStyle(fontSize: 13, color: pal.oscuro(cobSuave))),
                        ],
                      ),
                    ),
                    Icon(Icons.open_in_full_rounded, color: pal.oscuro(cobSuave)),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (s['historial_cambios'] is List && (s['historial_cambios'] as List).isNotEmpty) ...[
          const _Etiqueta('Historial del cobro'),
          ListaHistorialCashea(
            cambios: [for (final h in aListaDeMapas(s['historial_cambios'])) CambioHistorialCashea.deServidor(h)],
            titulo: 'Ediciones y correcciones',
          ),
        ],
      ],
    );
  }

  Widget? _pie(Map<String, dynamic> s) {
    if (s['existe'] == false) return null;
    final hilo = s['hilo'] is Map ? aMapa(s['hilo']) : null;
    final reporto = aMapa(s['reporto']);
    final escribir = aInt(reporto['id']) > 0 && aInt(reporto['id']) != widget.estado.miId;
    if (hilo == null && !escribir) return null;
    final nombre = etiquetaClientesCobro(leerClientesCobro(s['clientes']), aTexto(aMapa(s['cliente'])['nombre']));
    final nuevos = hilo == null ? 0 : aInt(hilo['sin_leer']);
    final comentarios = hilo == null ? 0 : aInt(hilo['comentarios']);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: cobLinea))),
        child: Row(
          children: [
            if (hilo != null)
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: nuevos > 0 ? const Color(0xFFDC2626) : cobAzul, minimumSize: const Size(0, 48)),
                  onPressed: () async {
                    await abrirComentarios(context, widget.estado.api, tipo: 'cobro', id: widget.id, titulo: 'Cobro #${widget.id}${nombre.isEmpty ? '' : ' · $nombre'}');
                    _cargar();
                  },
                  icon: const Icon(Icons.forum_rounded, size: 19),
                  label: Text(nuevos > 0 ? 'Comentarios · $nuevos nuevo${nuevos == 1 ? '' : 's'}' : (comentarios > 0 ? 'Comentarios ($comentarios)' : 'Comentar')),
                ),
              ),
            if (hilo != null && escribir) const SizedBox(width: 8),
            if (escribir)
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: pal.oscuro(cobAzul), minimumSize: const Size(0, 48), side: const BorderSide(color: cobLineaF)),
                  onPressed: () => escribirleA(context, widget.estado.api, widget.chats, aInt(reporto['id'])),
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                  label: const Text('Escribirle'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PasoLinea extends StatelessWidget {
  const _PasoLinea({required this.p, required this.ultimo});

  final Map<String, dynamic> p;
  final bool ultimo;

  @override
  Widget build(BuildContext context) {
    final hecho = p['hecho'] == true;
    final actual = p['actual'] == true;
    final fecha = aTexto(p['fecha']);
    final quien = aTexto(p['quien']);
    final sub = fecha.isNotEmpty
        ? '${fechaErp(fecha)}${quien.isNotEmpty ? ' · $quien' : ''}'
        : (hecho ? (quien.isEmpty ? 'Hecho' : quien) : (actual ? 'En este paso' : 'Pendiente'));
    final nota = aTexto(p['nota']);
    final color = hecho ? cobVerde : (actual ? cobAzul : cobLineaF);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 26,
            child: Column(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    color: hecho ? cobVerde : pal.tarjeta,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2),
                  ),
                  child: hecho ? const Icon(Icons.check_rounded, size: 13, color: Colors.white) : null,
                ),
                if (!ultimo) Expanded(child: Container(width: 2, color: hecho ? cobVerde : cobLinea)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: ultimo ? 4 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(p['label']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(hecho || actual ? cobTinta : cobSuave))),
                  Text(sub, style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                  if (nota.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(color: cobFondo, borderRadius: BorderRadius.circular(9)),
                      child: Text(nota, style: TextStyle(fontSize: 13, color: pal.oscuro(cobTexto))),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FacturaDelCobro extends StatelessWidget {
  const _FacturaDelCobro({required this.f, required this.alVer});

  final Map<String, dynamic> f;
  final VoidCallback? alVer;

  @override
  Widget build(BuildContext context) {
    final monto = aNumONulo(f['monto']);
    final saldo = aNumONulo(f['saldo']);
    final bcv = aNumONulo(f['bcv']);
    final usdt = aNumONulo(f['usdt']);
    final tieneBcv = bcv != null && bcv > 0.004;
    final tieneUsdt = usdt != null && usdt > 0.004;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(aTexto(f['numero']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta)))),
              if (monto != null) Text(cobUsd(monto), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
              const SizedBox(width: 6),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (f['pagada'] == true)
                      const Pastilla('Quedó pagada', fondo: cobVerdeT, letra: cobVerde)
                    else if (saldo != null)
                      Pastilla('Le quedan ${cobUsd(saldo)}', fondo: cobAmbarT, letra: cobAmbar),
                    if (tieneUsdt && tieneBcv)
                      Pastilla('USDT ${cobUsd(usdt)} · BCV ${cobUsd(bcv)}', fondo: cobDivisaT, letra: cobDivisa)
                    else if (tieneUsdt)
                      Pastilla('USDT ${cobUsd(usdt)}', fondo: cobDivisaT, letra: cobDivisa)
                    else if (tieneBcv)
                      Pastilla('BCV ${cobUsd(bcv)}', fondo: cobBcvT, letra: cobBcv),
                  ],
                ),
              ),
              if (alVer != null)
                TextButton.icon(
                  onPressed: alVer,
                  icon: const Icon(Icons.shopping_bag_outlined, size: 17),
                  label: const Text('Ver qué compró'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.child, this.relleno = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsets relleno;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      padding: relleno,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x0F0F172A), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: child,
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(cobSuave), letterSpacing: 0.2)),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, required this.fondo, required this.letra, required this.icono});

  final String texto;
  final Color fondo;
  final Color letra;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 19, color: pal.oscuro(letra)),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(letra), height: 1.35))),
        ],
      ),
    );
  }
}

/// Las pestañas de la herramienta, con su aclaración debajo («De mis clientes / por el dpto. de CxC»).
class _Pestanas extends StatelessWidget {
  const _Pestanas({required this.opciones, required this.actual, required this.alElegir});

  final List<(String, String, String)> opciones;
  final String actual;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: pal.claro(Color(0xFFE7EBF2)), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: GestureDetector(
                onTap: () => alElegir(o.$1),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: o.$1 == actual ? pal.tarjeta : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: o.$1 == actual ? const [BoxShadow(color: Color(0x140F172A), blurRadius: 8, offset: Offset(0, 2))] : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(o.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(o.$1 == actual ? cobAzul : cobTexto))),
                      if (o.$3.isNotEmpty) Text(o.$3, style: TextStyle(fontSize: 11, color: pal.oscuro(cobSuave))),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Abre la ficha detallada de un cobro (`DetalleCobroPantalla`) desde el historial de una factura.
Future<void> abrirFichaDeCobro(BuildContext context, Api api, int cobroId) {
  if (cobroId <= 0) return Future<void>.value();
  AppEstado? app;
  ChatsEstado? chats;
  try {
    app = Provider.of<AppEstado?>(context, listen: false);
    chats = Provider.of<ChatsEstado?>(context, listen: false);
  } catch (_) {}
  final estado = CobroEstado(
    api: api,
    miId: app?.arranque?.usuarioId ?? api.cacheOffline?.usuarioActual ?? 0,
    local: app?.local ?? api.cacheOffline?.almacen ?? AlmacenEnMemoria(),
  );
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => DetalleCobroPantalla(estado: estado, id: cobroId, chats: chats),
    ),
  );
}

/// «Ver qué compró» (`verFactura` de la web): las cifras, los productos y los movimientos de una factura de la
/// cartera, en una hoja desde abajo.
Future<void> verFacturaCobro(BuildContext context, CobroEstado e, String numero, {int? contacto}) {
  final cid = contacto ?? e.cliente?.id ?? 0;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaFactura(numeros: [numero], cargar: (n) => e.factura(cid, n), clave: (n) => '$cid:$n', api: e.api),
  );
}

/// «Ver qué compró» de una factura del «Cobro por Cashea» (17 nov 2026): la misma hoja, con lo que da
/// `cobro-cashea/datos?accion=factura` (`CobroFormulario::contenidoDeFactura`, como el cobro del chat).
Future<void> verFacturaCashea(BuildContext context, CobroCasheaEstado e, int cliente, String numero) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaFactura(numeros: [numero], cargar: (n) => e.factura(cliente, n), clave: (n) => 'cz$cliente:$n', api: e.api),
  );
}

/// «Ver la factura» de la ficha de un cobro o un descuento (30 oct 2026, «un botón extra para abrir la factura y ver
/// todos sus procesos de pago o cobro»): la misma hoja, pero abierta en los movimientos —los pagos, los cobros y
/// descuentos de CxC2 con su estado, las devoluciones—. La da `factura_del_cobro` a quien ve la ficha, y solo de las
/// facturas de ese cobro. Con varias, arriba se elige cuál.
Future<void> verFacturaDeLaFicha(BuildContext context, Api api, int cobro, List<String> numeros) {
  if (numeros.isEmpty) return Future<void>.value();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaFactura(
      numeros: numeros,
      productosPrimero: false,
      cargar: (n) async => exigirExito(await api.get('/ajax/cobro', query: {'accion': 'factura_del_cobro', 'id': '$cobro', 'numero': n})),
      clave: (n) => 'cobro$cobro:$n',
      api: api,
    ),
  );
}

class _HojaFactura extends StatefulWidget {
  const _HojaFactura({
    required this.numeros,
    required this.cargar,
    required this.clave,
    this.productosPrimero = true,
    this.api,
  });

  /// Las facturas que se pueden mirar; con más de una, arriba se elige cuál.
  final List<String> numeros;
  final Future<Map<String, dynamic>> Function(String numero) cargar;

  /// Dónde se recuerda lo ya pedido de cada una.
  final String Function(String numero) clave;
  final bool productosPrimero;
  final Api? api;

  @override
  State<_HojaFactura> createState() => _HojaFacturaState();
}

class _HojaFacturaState extends State<_HojaFactura> {
  static final _cache = <String, Map<String, dynamic>>{};
  Map<String, dynamic>? _d;
  String? _error;
  late bool _productos = widget.productosPrimero;
  late String _numero = widget.numeros.first;

  String get _clave => widget.clave(_numero);

  @override
  void initState() {
    super.initState();
    _d = _cache[_clave];
    if (_d == null) _cargar();
  }

  Future<void> _cargar() async {
    final n = _numero;
    try {
      final d = await widget.cargar(n);
      _cache[widget.clave(n)] = d;
      if (mounted && n == _numero) setState(() => _d = d);
    } on ApiError catch (e) {
      if (mounted && n == _numero) setState(() => _error = e.sinRed ? '${e.avisoCorto}: no se pudo abrir la factura.' : e.mensaje);
    }
  }

  void _elegir(String n) {
    if (n == _numero) return;
    setState(() {
      _numero = n;
      _d = _cache[_clave];
      _error = null;
    });
    if (_d == null) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final f = d == null ? const <String, dynamic>{} : aMapa(d['factura']);
    final lineas = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(d['lineas']);
    final movs = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(d['movimientos']);
    // La historia de la factura y su descuento (19 nov 2026, `HistoriaDeFactura` y `DescuentoDeLaFactura` del servidor). Un
    // servidor de antes no los manda: entonces, los movimientos de siempre.
    final historia = d != null && d['historia'] is Map && aMapa(d['historia'])['items'] is List ? aListaDeMapas(aMapa(d['historia'])['items']) : null;
    final descuento = d != null && d['descuento'] is Map ? aMapa(d['descuento']) : null;
    final nMov = (historia ?? movs).length;
    final sub = [fechaErp(aTexto(f['fecha'])), aTexto(f['ubicacion']), aTexto(f['vendedor'])].where((x) => x.isNotEmpty).join(' · ');
    final pagada = aNum(f['saldo']) <= 0.005;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: cobAzulT, borderRadius: BorderRadius.circular(11)),
                    child: Icon(Icons.receipt_rounded, color: pal.oscuro(cobAzul)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Factura $_numero', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.oscuro(cobTinta))),
                        if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (widget.numeros.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final n in widget.numeros)
                      ChoiceChip(
                        label: Text(n, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                        selected: n == _numero,
                        onSelected: (_) => _elegir(n),
                      ),
                  ],
                ),
              ),
            if (d == null)
              CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                  children: [
                    Row(
                      children: [
                        _Cifra(titulo: 'Total', valor: cobUsd(aNum(f['total']))),
                        const SizedBox(width: 8),
                        _Cifra(titulo: 'Pagado', valor: cobUsd(aNum(f['pagado']))),
                        const SizedBox(width: 8),
                        _Cifra(titulo: pagada ? 'Estado' : 'Debe', valor: pagada ? 'Pagada' : cobUsd(aNum(f['saldo'])), tono: pagada ? cobVerde : cobRojo),
                      ],
                    ),
                    if (descuento != null) TarjetaDescuentoFactura(key: ValueKey('dto_$_numero'), d: descuento),
                    const SizedBox(height: 12),
                    _Pestanas(
                      actual: _productos ? 'prod' : 'mov',
                      alElegir: (p) => setState(() => _productos = p == 'prod'),
                      opciones: [
                        ('prod', 'Productos', lineas.isEmpty ? '' : '${lineas.length}'),
                        ('mov', 'Movimientos', nMov == 0 ? '' : '$nMov'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...(_productos
                        ? _panelProductos(f, lineas)
                        : (historia != null
                            ? panelHistoriaFactura(
                                historia,
                                alAbrirCobro: widget.api == null ? null : (cid) => abrirFichaDeCobro(context, widget.api!, cid),
                              )
                            : _panelMovimientos(movs))),
                    if (aTexto(f['notas']).isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: pal.claro(cobFondo), borderRadius: BorderRadius.circular(12)),
                        child: Text(aTexto(f['notas']), style: TextStyle(fontSize: 13, color: pal.oscuro(cobTexto))),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

List<Widget> _panelProductos(Map<String, dynamic> f, List<Map<String, dynamic>> lineas) {
  if (lineas.isEmpty) {
    return [
      Padding(
        padding: EdgeInsets.all(24),
        child: Text('Esta factura no trae sus productos.', textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(cobSuave))),
      ),
    ];
  }
  // El descuento de la factura (el de la cabecera, aparte del de cada producto), también en % de lo que sumaban los
  // productos (4 nov 2026, «que los descuentos salgan en dólares y %»).
  final descuento = aNum(f['descuento']);
  final base = aNum(f['subtotal']);
  return [
    for (final l in lineas) _LineaFactura(l: l),
    const Divider(height: 18),
    if (descuento > 0) _Total('Descuento', '−${cobUsd(descuento)}${base > 0.004 ? ' · ${porcentajeVe(descuento / base * 100)}' : ''}'),
    if (aNum(f['impuesto']) > 0) _Total('Impuesto', cobUsd(aNum(f['impuesto']))),
    if (aNum(f['envio']) > 0) _Total('Envío', cobUsd(aNum(f['envio']))),
    _Total('Total', cobUsd(aNum(f['total'])), fuerte: true),
  ];
}

List<Widget> _panelMovimientos(List<Map<String, dynamic>> movs) {
  if (movs.isEmpty) {
    return [
      Padding(
        padding: EdgeInsets.all(24),
        child: Text('Sin movimientos.', textAlign: TextAlign.center, style: TextStyle(color: pal.oscuro(cobSuave))),
      ),
    ];
  }
  return [for (final m in movs) _Movimiento(m: m)];
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.titulo, required this.valor, this.tono = cobTinta});

  final String titulo;
  final String valor;
  final Color tono;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(color: pal.claro(cobFondo), borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            Text(titulo, style: TextStyle(fontSize: 12, color: pal.oscuro(cobSuave))),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(valor, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(tono), fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ],
        ),
      ),
    );
  }
}

/// El descuento de un producto de la factura en % de lo que valía la línea: el que manda el servidor
/// (`descuento_pct`, exacto si se puso por %) y, de un servidor que todavía no lo manda, la cuenta con su precio de lista.
double? pctDeLineaFactura(Map<String, dynamic> l) {
  final descuento = aNum(l['descuento']);
  if (descuento <= 0.004) return null;
  final delServidor = aNumONulo(l['descuento_pct']);
  if (delServidor != null && delServidor > 0) return delServidor;
  final lista = aNum(l['precio']) * aNum(l['cantidad']);
  return lista > 0.004 ? descuento / lista * 100 : null;
}

class _LineaFactura extends StatelessWidget {
  const _LineaFactura({required this.l});

  final Map<String, dynamic> l;

  @override
  Widget build(BuildContext context) {
    final descuento = aNum(l['descuento']);
    final pct = pctDeLineaFactura(l);
    final producto = aTexto(l['producto']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // La foto al lado (4 nov 2026); tocarla la abre en grande. Sin foto, el hueco con la caja.
          FotoProducto(aTexto(l['imagen']), lado: 48, nombre: producto),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(producto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta))),
                Text(
                  [
                    if (aTexto(l['codigo']).isNotEmpty) aTexto(l['codigo']),
                    '${cantidad(l['cantidad'])}${aTexto(l['unidad']).isNotEmpty ? ' ${aTexto(l['unidad'])}' : ''} × ${cobUsd(aNum(l['precio']))}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave)),
                ),
                // El descuento en dólares y en % (4 nov 2026), en verde: lo que se rebajó del precio de lista.
                if (descuento > 0.004)
                  Container(
                    margin: const EdgeInsets.only(top: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: pal.claro(cobVerdeT), borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sell_outlined, size: 13, color: pal.oscuro(cobVerde)),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Descuento −${cobUsd(descuento)}${pct == null ? '' : ' · ${porcentajeVe(pct)}'}',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(cobVerde), fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(cobUsd(aNum(l['subtotal'])), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(cobTinta), fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.titulo, this.valor, {this.fuerte = false});

  final String titulo;
  final String valor;
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    final estilo = TextStyle(fontSize: fuerte ? 15.5 : 13.5, fontWeight: fuerte ? FontWeight.w800 : FontWeight.w500, color: pal.oscuro(fuerte ? cobTinta : cobTexto));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [Expanded(child: Text(titulo, style: estilo)), Text(valor, style: estilo)]),
    );
  }
}

class _Movimiento extends StatelessWidget {
  const _Movimiento({required this.m});

  final Map<String, dynamic> m;

  @override
  Widget build(BuildContext context) {
    // Como la web (`movimientosHtml`): lo que baja la deuda en verde con «−», lo que la sube con «+».
    final signo = aInt(m['signo']);
    final color = signo < 0 ? cobVerde : (signo > 0 ? cobRojo : cobSuave);
    final monto = aNum(m['monto']).abs();
    // Un movimiento de un «Cobro por Cashea» (17 nov 2026: su registro en CxC2, la inicial y lo que financia Cashea)
    // lleva la pastilla con la C y un fondo amarillo muy claro (`.cob-mov.es-cashea`).
    final cashea = m['cashea'] == true;
    final titulo = Text(aTexto(m['titulo']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.oscuro(cobTinta)));
    return Container(
      key: cashea ? const ValueKey('mov_cashea') : null,
      margin: cashea ? const EdgeInsets.symmetric(vertical: 2) : EdgeInsets.zero,
      padding: cashea ? const EdgeInsets.symmetric(vertical: 7, horizontal: 8) : const EdgeInsets.symmetric(vertical: 7),
      decoration: cashea ? BoxDecoration(color: pal.nocturno ? const Color(0x14FFE600) : const Color(0xFFFFFDF0), borderRadius: BorderRadius.circular(10)) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (cashea)
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [const PastillaCashea(), titulo],
                  )
                else
                  titulo,
                Text(
                  [fechaErp(aTexto(m['fecha'])), aTexto(m['detalle'])].where((x) => x.isNotEmpty).join(' · '),
                  style: TextStyle(fontSize: 12.5, color: pal.oscuro(cobSuave)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (monto > 0.004)
            Text('${signo < 0 ? '−' : (signo > 0 ? '+' : '')}${cobUsd(monto)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(color))),
        ],
      ),
    );
  }
}
