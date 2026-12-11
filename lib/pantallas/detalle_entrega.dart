import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/soportes_pedido.dart';
import 'comentarios.dart';
import 'ficha_pedido.dart';

/// Hoja detallada de un pedido ya entregado (`ver_entrega` de la web): pone por delante la factura firmada por el
/// cliente y las fotos de entrega, y deja colapsada la evidencia previa de predespacho/carga para no confundirla.
class DetalleEntregaPantalla extends StatefulWidget {
  const DetalleEntregaPantalla({
    super.key,
    required this.api,
    required this.pedidoId,
    required this.folio,
    this.pedido = const {},
    this.conv,
  });

  final Api api;
  final int pedidoId;
  final String folio;
  final Map<String, dynamic> pedido;
  final int? conv;

  @override
  State<DetalleEntregaPantalla> createState() => _DetalleEntregaPantallaState();
}

class _DetalleEntregaPantallaState extends State<DetalleEntregaPantalla> {
  Map<String, dynamic>? _d;
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/proceso/${widget.pedidoId}'));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d ?? widget.pedido;
    final ent = aMapa(d['entregado']).isNotEmpty ? aMapa(d['entregado']) : aMapa(widget.pedido['entregado']);
    final fotos = aMapa(d['fotos']).isNotEmpty ? aMapa(d['fotos']) : aMapa(widget.pedido['fotos']);
    final fotosMini = aMapa(d['fotos_mini']).isNotEmpty ? aMapa(d['fotos_mini']) : aMapa(widget.pedido['fotos_mini']);
    final soportes = aListaDeMapas(d['soportes']).isNotEmpty ? aListaDeMapas(d['soportes']) : aListaDeMapas(widget.pedido['soportes']);
    final tipo = txt(d, 'tipo').isNotEmpty ? txt(d, 'tipo') : txt(widget.pedido, 'tipo');

    final oficina = aBool(d['oficina']) || aBool(widget.pedido['oficina']);
    final quienEnt = [txt(ent, 'quien'), txt(d, 'chofer'), txt(widget.pedido, 'chofer')].firstWhere((s) => s.isNotEmpty, orElse: () => '—');
    final fechaEnt = txt(ent, 'fecha_completa').isNotEmpty ? txt(ent, 'fecha_completa') : txt(ent, 'cuando');
    final dirEnt = txt(d, 'direccion').isNotEmpty ? txt(d, 'direccion') : txt(widget.pedido, 'direccion');
    final mapaEnt = txt(d, 'mapa').isNotEmpty ? txt(d, 'mapa') : txt(widget.pedido, 'mapa');
    final facNum = txt(d, 'factura').isNotEmpty ? txt(d, 'factura') : txt(widget.pedido, 'factura');
    final facUrl = txt(d, 'factura_url').isNotEmpty ? txt(d, 'factura_url') : txt(widget.pedido, 'factura_url');
    final contratoUrl = txt(d, 'contrato_comodato_url').isNotEmpty ? txt(d, 'contrato_comodato_url') : txt(widget.pedido, 'contrato_comodato_url');
    final notasEnt = txt(ent, 'notas');
    final lineas = aListaDeMapas(d['lineas']);
    final historial = aListaDeMapas(d['historial']);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Text('Detalle de entrega · ${widget.folio}'),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _cargando ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: _error != null && _d == null && widget.pedido.isEmpty
          ? CargandoFicha(error: _error, alReintentar: _cargar)
          : RefreshIndicator(
              onRefresh: _cargar,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                children: [
                  HeroEntrega(
                    fechaEnt: fechaEnt,
                    quienEnt: quienEnt,
                    valorModalidad: oficina ? '🏢 Retiro en oficina' : '🚚 Entrega en ruta',
                    facNum: facNum,
                    dirEnt: oficina ? '' : dirEnt,
                    notasEnt: notasEnt,
                    mapaEnt: oficina ? '' : mapaEnt,
                    contratoComodatoUrl: contratoUrl,
                  ),
                  SoportesDelPedido(
                    soportes: soportes,
                    fotos: fotos,
                    fotosMini: fotosMini,
                    entregado: true,
                    esComodato: tipo == 'comodato',
                    esPop: tipo == 'pop',
                    enHoja: true,
                    margen: const EdgeInsets.only(top: 12),
                  ),
                  if (lineas.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _BloqueLineas(lineas: lineas, total: d['total'] ?? widget.pedido['total'], tipo: txt(d, 'tipo')),
                  ],
                  if (historial.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _BloqueHistorial(historial: historial),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            border: Border(top: BorderSide(color: pal.claro(const Color(0xFFE7E9EC)))),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => abrirComentarios(context, widget.api, tipo: 'pedido', id: widget.pedidoId, titulo: 'Pedido ${widget.folio}'),
                  child: const Text('💬 Comentar'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => abrirFichaPedido(context, widget.api, pedidoId: widget.pedidoId, conv: widget.conv ?? 0),
                  child: const Text('Ficha'),
                ),
              ),
              if (facUrl.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => abrirEnlace(context, facUrl),
                    child: const Text('🧾 Factura'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class HeroEntrega extends StatelessWidget {
  const HeroEntrega({
    super.key,
    this.tituloEstado = '✅ Pedido entregado',
    required this.fechaEnt,
    required this.quienEnt,
    this.etiquetaModalidad = 'Modalidad',
    required this.valorModalidad,
    this.etiquetaFactura = 'Factura',
    required this.facNum,
    this.etiquetaDireccion = 'Dirección',
    required this.dirEnt,
    required this.notasEnt,
    required this.mapaEnt,
    this.contratoComodatoUrl = '',
  });

  final String tituloEstado;
  final String fechaEnt;
  final String quienEnt;
  final String etiquetaModalidad;
  final String valorModalidad;
  final String etiquetaFactura;
  final String facNum;
  final String etiquetaDireccion;
  final String dirEnt;
  final String notasEnt;
  final String mapaEnt;
  final String contratoComodatoUrl;

  @override
  Widget build(BuildContext context) {
    final verde = pal.oscuro(const Color(0xFF166534));
    final fondo = pal.nocturno ? const Color(0xFF052E16) : const Color(0xFFF0FDF4);
    final borde = pal.nocturno ? const Color(0xFF166534) : const Color(0xFFBBF7D0);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(16), border: Border.all(color: borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(tituloEstado, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: verde)),
              if (fechaEnt.isNotEmpty) Text(fechaEnt, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF15803D)))),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _DatoHero(etiqueta: 'Entregado por', valor: quienEnt),
              if (valorModalidad.isNotEmpty) _DatoHero(etiqueta: etiquetaModalidad, valor: valorModalidad),
              if (facNum.isNotEmpty) _DatoHero(etiqueta: etiquetaFactura, valor: '🧾 $facNum'),
              if (dirEnt.isNotEmpty) _DatoHero(etiqueta: etiquetaDireccion, valor: dirEnt),
            ],
          ),
          if (notasEnt.isNotEmpty)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borde),
              ),
              child: Text('Nota de entrega: $notasEnt', style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
            ),
          if (mapaEnt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => abrirEnlace(context, mapaEnt),
                  child: const Text('📍 Ver ubicación en el mapa'),
                ),
              ),
            ),
          if (contratoComodatoUrl.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => abrirEnlace(context, contratoComodatoUrl),
                  child: const Text('📄 Contrato de comodato'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DatoHero extends StatelessWidget {
  const _DatoHero({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.nocturno ? const Color(0xFF14532D) : const Color(0xFFDCFCE7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(etiqueta, style: TextStyle(fontSize: 11, color: pal.gris, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(valor, style: TextStyle(fontSize: 13, color: pal.tinta, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _BloqueLineas extends StatelessWidget {
  const _BloqueLineas({required this.lineas, required this.total, required this.tipo});

  final List<Map<String, dynamic>> lineas;
  final dynamic total;
  final String tipo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Productos (${lineas.length})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta))),
              Text(tipo.isNotEmpty ? '0 al cliente' : usd(total), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
            ],
          ),
          const SizedBox(height: 8),
          for (final l in lineas)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      txt(l, 'producto').isNotEmpty ? txt(l, 'producto') : txt(l, 'nombre'),
                      style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('x${aNum(l['cantidad']).toStringAsFixed(aNum(l['cantidad']) % 1 == 0 ? 0 : 2)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BloqueHistorial extends StatelessWidget {
  const _BloqueHistorial({required this.historial});

  final List<Map<String, dynamic>> historial;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Historial', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 8),
          for (final h in historial)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      [
                        txt(h, 'label').isNotEmpty ? txt(h, 'label') : txt(h, 'estado'),
                        txt(h, 'quien').isNotEmpty ? txt(h, 'quien') : txt(h, 'usuario'),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 12.5, color: pal.tinta2, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (txt(h, 'cuando').isNotEmpty) Text(txt(h, 'cuando'), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
