import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'ficha_pedido.dart';
import 'pos_solicitud.dart';

/// Abre el detalle de una cotización desde «Proceso de facturación». Devuelve `true` si hubo cambio (p. ej. pasó a
/// pedido) para que la lista se ponga al día.
Future<bool> abrirDetalleCotizacionProceso(
  BuildContext context,
  Api api, {
  required int cotizacionId,
  required String folio,
  Map<String, dynamic>? fila,
  int conv = 0,
}) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => ProcesoCotizacionDetallePantalla(
        api: api,
        cotizacionId: cotizacionId,
        folio: folio,
        fila: fila,
        conv: conv,
      ),
    ),
  );
  return r == true;
}

/// Detalle de una cotización dentro del Proceso de facturación (`ProcesoFacturacion::detalleCotizacion`, GET
/// `mi-panel/proceso/{id}`): muestra cliente, estado vigente/convertida, enlaces de envío al cliente (WhatsApp,
/// imprimir/PDF, compartir y copiar enlace), productos, totales, negociación, nota y botón «Pasar a pedido».
class ProcesoCotizacionDetallePantalla extends StatefulWidget {
  const ProcesoCotizacionDetallePantalla({
    super.key,
    required this.api,
    required this.cotizacionId,
    required this.folio,
    this.fila,
    this.conv = 0,
  });

  final Api api;
  final int cotizacionId;
  final String folio;
  final Map<String, dynamic>? fila;
  final int conv;

  @override
  State<ProcesoCotizacionDetallePantalla> createState() => _ProcesoCotizacionDetallePantallaState();
}

class _ProcesoCotizacionDetallePantallaState extends State<ProcesoCotizacionDetallePantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _huboCambio = false;

  static const _oro = Color(0xFFA16207);
  static const _azulCot = Color(0xFF0369A1);
  static const _azulCotFondo = Color(0xFFE0F2FE);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final ruta = '/mi-panel/proceso/${widget.cotizacionId}';
    if (_d == null) {
      final cache = await widget.api.leerCache(ruta);
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get(ruta));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
      } else if (!e.sinRed) {
        avisoCorto(context, e.mensaje, mal: true);
      }
    }
  }

  Future<void> _editarCotizacion() async {
    final msg = await abrirEditarCotizacionPos(
      context,
      api: widget.api,
      cotizacionId: widget.cotizacionId,
      conv: widget.conv,
    );
    if (!mounted) return;
    if (msg != null) {
      _huboCambio = true;
      avisoCorto(context, msg);
      await _cargar();
    }
  }

  Future<void> _pasarAPedido() async {
    final msg = await abrirPedidoDesdeCotizacion(
      context,
      api: widget.api,
      cotizacionId: widget.cotizacionId,
      conv: widget.conv,
    );
    if (!mounted) return;
    if (msg != null) {
      avisoCorto(context, msg);
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = _d != null && txt(_d!, 'folio').isNotEmpty ? 'Cotización ${txt(_d!, 'folio')}' : 'Cotización ${widget.folio}';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_huboCambio);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: Text(titulo), backgroundColor: pal.pantalla(pal.superficie)),
        body: _d == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(_d!)),
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final fila = widget.fila ?? const <String, dynamic>{};
    final folio = txt(d, 'folio').isNotEmpty ? txt(d, 'folio') : (txt(fila, 'folio').isNotEmpty ? txt(fila, 'folio') : widget.folio);
    final cliente = txt(d, 'cliente').isNotEmpty ? txt(d, 'cliente') : txt(fila, 'cliente');
    final vendedor = txt(d, 'vendedor').isNotEmpty ? txt(d, 'vendedor') : txt(fila, 'vendedor');
    final fecha = txt(d, 'fecha_completa').isNotEmpty ? txt(d, 'fecha_completa') : txt(fila, 'hace');
    final tienda = txt(d, 'tienda').isNotEmpty ? txt(d, 'tienda') : txt(fila, 'tienda');
    final vigente = d.containsKey('vigente') ? aBool(d['vigente']) : aBool(fila['vigente']);
    final pedidoConv = aMapa(d['pedido_convertido']).isNotEmpty ? aMapa(d['pedido_convertido']) : aMapa(fila['pedido_convertido']);
    final resumenRaw = aMapa(d['resumen']);
    final resumen = resumenRaw.containsKey('total') ? resumenRaw : {...resumenRaw, 'total': fila['total']};
    final lineas = aListaDeMapas(d['lineas']);
    final enlace = urlDelSitio(txt(d, 'enlace'));
    final whatsapp = txt(d, 'whatsapp');
    final puedePasar = aBool(d['puede_pasar']);
    final puedeEditar = aBool(d['puede_editar']);
    final subtitulo = [vendedor, fecha].where((x) => x.isNotEmpty).join(' · ');
    final textoShare = 'Hola${cliente.isEmpty ? '' : ', $cliente'}. Le envío la cotización $folio por ${usd(resumen['total'])}:\n$enlace';
    final conMedidas = aNum(resumen['litros_total']) > 0 || aNum(resumen['peso_total']) > 0;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        if (esRespuestaOffline(d))
          BannerDatosOffline(guardadoEn: fechaRespuestaOffline(d), alReintentar: _cargar),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.borde),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      folio,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: pal.oscuro(_azulCot), fontFamily: 'monospace'),
                    ),
                  ),
                  Text(
                    usd(resumen['total']),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
              if (cliente.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(cliente, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
                ),
              if (subtitulo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(subtitulo, style: TextStyle(fontSize: 12, color: pal.gris)),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (vigente)
                    const Pastilla('📄 Cotización vigente', fondo: _azulCotFondo, letra: _azulCot)
                  else
                    Pastilla(
                      '✅ ${pedidoConv.isNotEmpty ? 'Pasó a pedido ${txt(pedidoConv, 'folio')}' : 'Convertida'}',
                      fondo: const Color(0xFFDCFCE7),
                      letra: const Color(0xFF15803D),
                    ),
                  if (tienda.isNotEmpty)
                    Pastilla('🏬 $tienda', fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
                ],
              ),
            ],
          ),
        ),
        if (aInt(pedidoConv['id']) > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFF0FDF4)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.claro(const Color(0xFFBBF7D0))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '✅ Cotización convertida',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF15803D))),
                ),
                const SizedBox(height: 3),
                Text(
                  'Esta cotización pasó al pedido ${txt(pedidoConv, 'folio')}.',
                  style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => abrirFichaPedido(context, widget.api, pedidoId: aInt(pedidoConv['id']), conv: widget.conv),
                  icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                  label: Text('Ver pedido ${txt(pedidoConv, 'folio')}'),
                ),
              ],
            ),
          ),
        ],
        if (vigente && (enlace.isNotEmpty || puedePasar || puedeEditar)) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFEFCE8)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (puedeEditar) ...[
                  FilledButton.icon(
                    key: ValueKey('detalle_cot_editar_${widget.cotizacionId}'),
                    onPressed: _editarCotizacion,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('✏️ Editar cotización', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                  ),
                  if (puedePasar || enlace.isNotEmpty) const SizedBox(height: 8),
                ],
                if (puedePasar) ...[
                  FilledButton.icon(
                    key: ValueKey('detalle_cot_pasar_${widget.cotizacionId}'),
                    onPressed: _pasarAPedido,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.assignment_turned_in_outlined, size: 18),
                    label: const Text('📝 Pasar a pedido', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                  ),
                  if (enlace.isNotEmpty) const SizedBox(height: 10),
                ],
                if (enlace.isNotEmpty) ...[
                  Text('📤 MANDÁRSELA AL CLIENTE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_oro))),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _AccionCotizacion(
                        texto: '💬 WhatsApp',
                        color: const Color(0xFF16A34A),
                        alTocar: () => abrirEnlace(context, 'https://wa.me/$whatsapp?text=${Uri.encodeComponent(textoShare)}'),
                      ),
                      _AccionCotizacion(
                        texto: '🖨️ Imprimir / PDF',
                        color: _oro,
                        alTocar: () => abrirEnlace(context, enlace),
                      ),
                      _AccionCotizacion(
                        texto: '📤 Compartir',
                        color: pal.azulPrimario,
                        alTocar: () async {
                          try {
                            await SharePlus.instance.share(ShareParams(text: textoShare, subject: 'Cotización $folio'));
                          } catch (_) {
                            if (mounted) avisoCorto(context, 'No se pudo compartir.');
                          }
                        },
                      ),
                      _AccionCotizacion(
                        texto: '🔗 Copiar enlace',
                        color: pal.gris,
                        alTocar: () async {
                          await Clipboard.setData(ClipboardData(text: enlace));
                          if (mounted) avisoCorto(context, 'Enlace copiado.');
                        },
                      ),
                    ],
                  ),
                  if (whatsapp.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('El cliente no tiene teléfono para WhatsApp en su ficha: elige el chat al abrirlo.', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    ),
                ],
              ],
            ),
          ),
        ],
        SeccionFicha('🛍️ Productos (${lineas.length})'),
        LineasPedido(lineas: lineas, material: null, conMedidas: conMedidas),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TotalesPedido(
            r: resumen,
            lineas: lineas,
            material: null,
            etiquetaTotal: 'Total de la cotización',
            conMedidas: conMedidas,
          ),
        ),
        if (txt(resumen, 'nota').isNotEmpty) ...[
          const SeccionFicha('📝 Observación'),
          NotaBloque(texto: txt(resumen, 'nota')),
        ],
      ],
    );
  }
}

class _AccionCotizacion extends StatelessWidget {
  const _AccionCotizacion({required this.texto, required this.color, required this.alTocar});

  final String texto;
  final Color color;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: alTocar,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(texto, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
    );
  }
}
