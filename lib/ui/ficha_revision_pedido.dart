import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/pos_solicitud.dart' show abrirMontarPedidoClientePos;
import '../pantallas/visor_imagenes.dart' show verImagenes;
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

const _tealPedido = Color(0xFF0F766E);
const _verdeMontar = Color(0xFF059669);
const _verdeWhatsapp = Color(0xFF15803D);
const _rojoRechazo = Color(0xFFBE123C);

/// Curva `ease-out` con arranque inmediato para micro-interacciones operativas.
const _curvaRespuesta = Cubic(0.23, 1, 0.32, 1);

const _motivosRapidosRechazo = [
  'Sin existencia en tienda',
  'Cliente canceló el pedido',
  'Pedido duplicado',
  'Requiere confirmar aplicación',
];

/// Tarjeta operativa de Pedido de cliente del portal «Revisión gratis» (`entidad_tipo = 'revision_pedido'`).
///
/// Diseñada en modo *Operate* para lectura en menos de 2 segundos en los grupos de tienda:
/// - Superficie única sin cajas anidadas redundantes, dividida por líneas finas y pie de resumen integrado.
/// - Contacto en 1 toque desde la tarjeta: copiar C.I. al portapapeles, WhatsApp con saludo prellenado y llamada.
/// - Líneas listas para mostrador/almacén: pastilla de cantidad destacada cuando `cant > 1`, SKU visible y expansión
///   en sitio (`AnimatedSize`) sin obligar a abrir un modal para ver todos los ítems.
/// - Acción primaria inequívoca («Montar en POS») con retroalimentación táctil (`scale 0.97`) y diálogo de rechazo
///   con motivos rápidos de un toque.
class TarjetaRevisionPedido extends StatefulWidget {
  const TarjetaRevisionPedido({
    super.key,
    required this.ficha,
    required this.c,
    required this.comentar,
  });

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  State<TarjetaRevisionPedido> createState() => _TarjetaRevisionPedidoState();
}

class _TarjetaRevisionPedidoState extends State<TarjetaRevisionPedido> {
  static const _maxPreview = 3;

  Map<String, dynamic>? _override;
  bool _expandido = false;
  bool _descargandoPdf = false;
  bool _rechazando = false;

  @override
  void didUpdateWidget(covariant TarjetaRevisionPedido oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ficha.snapshot != widget.ficha.snapshot) {
      final nuevoEstado = txt(widget.ficha.snapshot, 'estado').toLowerCase();
      if (_override != null && nuevoEstado.isNotEmpty && nuevoEstado != 'enviado') {
        _override = null;
      }
    }
  }

  Map<String, dynamic> get _snap => _override == null ? widget.ficha.snapshot : {...widget.ficha.snapshot, ..._override!};

  int _pedidoId(Map<String, dynamic> s) => widget.ficha.entidadId > 0 ? widget.ficha.entidadId : aInt(s['pedido_id']);

  ({IconData icono, String etiqueta, Tono tono}) _estadoVisual(Map<String, dynamic> s) {
    final st = txt(s, 'estado').toLowerCase();
    final lbl = txt(s, 'estado_label');
    if (st == 'atendido') {
      return (
        icono: Icons.check_circle_rounded,
        etiqueta: lbl.isEmpty ? 'Montado' : lbl,
        tono: tonoVerde,
      );
    }
    if (st == 'rechazado') {
      return (
        icono: Icons.cancel_rounded,
        etiqueta: lbl.isEmpty ? 'Rechazado' : lbl,
        tono: tonoRojo,
      );
    }
    if (st == 'eliminado' || st == 'cancelado') {
      return (
        icono: Icons.delete_outline_rounded,
        etiqueta: lbl.isEmpty ? 'Eliminado por el cliente' : lbl,
        tono: tonoGris,
      );
    }
    return (
      icono: Icons.schedule_rounded,
      etiqueta: lbl.isEmpty ? 'Pendiente' : lbl,
      tono: tonoAmbar,
    );
  }

  String _totalUsdTexto(Map<String, dynamic> s) {
    final fmt = txt(s, 'total_fmt');
    if (fmt.isNotEmpty) return fmt;
    final total = aNum(s['total']);
    return total > 0 ? usd(total) : 'Por cotizar';
  }

  String _totalBsTexto(Map<String, dynamic> s) {
    final fmt = txt(s, 'total_bs_fmt');
    if (fmt.isNotEmpty) return fmt;
    final bs = aNum(s['total_bs']);
    return bs > 0 ? bolivares(bs) : '';
  }

  String _subtotalItemTexto(Map<String, dynamic> it) {
    final fmt = txt(it, 'subtotal_fmt');
    if (fmt.isNotEmpty) return fmt;
    final sub = aNum(it['subtotal']);
    if (sub > 0) return usd(sub);
    final p = aNum(it['precio']);
    return p > 0 ? usd(p * (aNum(it['cantidad']) > 0 ? aNum(it['cantidad']) : 1)) : 'Consultar';
  }

  String _whatsappConSaludo(Map<String, dynamic> s, String codigo) {
    final base = txt(s, 'whatsapp_cliente');
    final telDigitos = txt(s, 'cliente_tel').replaceAll(RegExp(r'\D'), '');
    String urlBase = base;
    if (urlBase.isEmpty && telDigitos.length >= 10) {
      final intl = telDigitos.startsWith('0') ? '58${telDigitos.substring(1)}' : telDigitos;
      urlBase = 'https://wa.me/$intl';
    }
    if (urlBase.isEmpty) return '';
    if (urlBase.contains('text=')) return urlBase;
    final nombre = txt(s, 'cliente').split(RegExp(r'\s+')).first;
    final tienda = txt(s, 'tienda').isEmpty ? 'la tienda' : txt(s, 'tienda');
    final saludo = '${nombre.isEmpty ? 'Hola' : 'Hola $nombre'}, te escribimos de $tienda sobre tu pedido $codigo.';
    final sep = urlBase.contains('?') ? '&' : '?';
    return '$urlBase${sep}text=${Uri.encodeComponent(saludo)}';
  }

  String _llamadaUrl(Map<String, dynamic> s) {
    final t = txt(s, 'cliente_tel').replaceAll(RegExp(r'[^\d+]'), '');
    return t.isEmpty ? '' : 'tel:$t';
  }

  Future<void> _copiarCedula(String cedula) async {
    if (cedula.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: cedula.trim()));
    unawaited(HapticFeedback.selectionClick());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Cédula copiada: ${cedula.trim()}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _montarEnPos(Map<String, dynamic> s) async {
    final id = _pedidoId(s);
    if (id <= 0) return;
    unawaited(HapticFeedback.lightImpact());
    final locId = aInt(s['location_id']);
    final msg = await abrirMontarPedidoClientePos(
      context,
      api: widget.c.api,
      pedidoClienteId: id,
      ubicacionInicial: locId,
    );
    widget.c.alCambiar?.call();
    if (msg != null && msg.trim().isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _abrirPdf(Map<String, dynamic> s) async {
    if (_descargandoPdf) return;
    final id = _pedidoId(s);
    if (id <= 0) return;
    final codigoLimpio = (txt(s, 'codigo').isEmpty ? 'PED_$id' : txt(s, 'codigo')).replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    setState(() => _descargandoPdf = true);
    try {
      final dir = await getTemporaryDirectory();
      final destino = File('${dir.path}/pedido_portal_${codigoLimpio}_$id.pdf');
      await widget.c.api.descargar('$apiBase/pos/pedidos-clientes/$id/pdf', destino);
      if (!mounted) return;
      setState(() => _descargandoPdf = false);
      final r = await OpenFilex.open(destino.path, type: 'application/pdf');
      if (r.type != ResultType.done && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el PDF.' : r.message)),
        );
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _descargandoPdf = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: no se pudo descargar el PDF.' : e.mensaje)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _descargandoPdf = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _rechazar(Map<String, dynamic> s) async {
    if (_rechazando) return;
    final id = _pedidoId(s);
    if (id <= 0) return;
    final codigo = txt(s, 'codigo').isEmpty ? 'PED-$id' : txt(s, 'codigo');
    final locId = aInt(s['location_id']);
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoRechazoPedido(pedidoId: id, codigo: codigo),
    );
    if (motivo == null || !mounted) return;

    setState(() => _rechazando = true);
    try {
      final r = exigirExito(await widget.c.api.post(
        '/pos/pedidos-clientes/$id/rechazar',
        {
          if (locId > 0) 'location_id': '$locId',
          'motivo': motivo,
        },
      ));
      if (!mounted) return;
      final pedResp = aMapa(r['pedido']);
      setState(() {
        _rechazando = false;
        _override = {
          'estado': txt(pedResp, 'estado').isEmpty ? 'rechazado' : txt(pedResp, 'estado'),
          'estado_label': 'Rechazado',
          'motivo_rechazo': txt(pedResp, 'motivo_rechazo').isEmpty ? motivo : txt(pedResp, 'motivo_rechazo'),
          if (txt(pedResp, 'rechazado_por').isNotEmpty) 'rechazado_por': txt(pedResp, 'rechazado_por'),
          if (txt(pedResp, 'rechazado_en').isNotEmpty) 'rechazado_en': txt(pedResp, 'rechazado_en'),
        };
      });
      widget.c.alCambiar?.call();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pedido $codigo rechazado.')));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _rechazando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: no se pudo rechazar el pedido.' : e.mensaje)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _rechazando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget? _franjaResolucion(Map<String, dynamic> s) {
    final st = txt(s, 'estado').toLowerCase();
    if (st == 'atendido') {
      final quien = txt(s, 'atendido_por');
      final cuando = txt(s, 'atendido_en');
      final colorTinta = pal.oscuro(const Color(0xFF065F46));
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFECFDF5)),
          border: Border(bottom: BorderSide(color: pal.claro(const Color(0xFFA7F3D0)))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Icon(Icons.task_alt_rounded, size: 15, color: colorTinta),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Pedido montado y procesado${quien.isEmpty ? '' : ' por $quien'}${cuando.isEmpty ? '' : ' · $cuando'}',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.32, color: colorTinta),
              ),
            ),
          ],
        ),
      );
    }
    if (st == 'rechazado') {
      final quien = txt(s, 'rechazado_por');
      final cuando = txt(s, 'rechazado_en');
      final motivo = txt(s, 'motivo_rechazo');
      final colorTinta = pal.oscuro(const Color(0xFF991B1B));
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFFEF2F2)),
          border: Border(bottom: BorderSide(color: pal.claro(const Color(0xFFFECACA)))),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5),
              child: Icon(Icons.block_rounded, size: 15, color: colorTinta),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Rechazado${quien.isEmpty ? '' : ' por $quien'}${cuando.isEmpty ? '' : ' · $cuando'}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.32, color: colorTinta),
                  ),
                  if (motivo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Motivo: $motivo',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, height: 1.3, color: colorTinta),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    if (st == 'eliminado' || st == 'cancelado') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
        decoration: BoxDecoration(
          color: pal.superficie,
          border: Border(bottom: BorderSide(color: pal.rayaSuave)),
        ),
        child: Row(
          children: [
            Icon(Icons.delete_outline_rounded, size: 15, color: pal.gris),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'El cliente eliminó este pedido desde el portal.',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, height: 1.32, color: pal.gris),
              ),
            ),
          ],
        ),
      );
    }
    return null;
  }

  Widget _miniFoto(BuildContext context, String imgRelativa, String nombre, double lado) {
    final url = imgRelativa.trim().isEmpty ? '' : urlDelSitio(imgRelativa.trim());
    if (url.isEmpty) {
      return Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(
          color: pal.superficie,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: pal.borde),
        ),
        alignment: Alignment.center,
        child: Icon(Icons.inventory_2_outlined, size: lado * 0.48, color: pal.gris),
      );
    }
    return GestureDetector(
      onTap: () => verImagenes(context, [NetworkImage(url)], titulo: nombre.isEmpty ? 'Producto' : nombre),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: FotoDeRed(url, ancho: lado, alto: lado, fit: BoxFit.cover),
      ),
    );
  }

  Widget _filaProductoCompacta(BuildContext context, Map<String, dynamic> it, {bool conSeparador = false}) {
    final cantNum = aNum(it['cantidad']) > 0 ? aNum(it['cantidad']) : 1;
    final multiple = cantNum > 1;
    final nombre = txt(it, 'nombre').isEmpty ? 'Producto' : txt(it, 'nombre');
    final marca = txt(it, 'marca');
    final sku = txt(it, 'sku');
    final precioUnit = aNum(it['precio']);
    final submeta = [
      if (marca.isNotEmpty) marca,
      if (sku.isNotEmpty) sku,
      if (precioUnit > 0 && multiple) '${usd(precioUnit)} c/u',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6.5),
      decoration: conSeparador ? BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))) : null,
      child: LayoutBuilder(
        builder: (context, caja) {
          final compacto = caja.maxWidth < 235;
          final tieneFoto = txt(it, 'imagen').trim().isNotEmpty;
          final mostrarFoto = !compacto || tieneFoto;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                constraints: BoxConstraints(minWidth: compacto ? 24 : 28),
                padding: EdgeInsets.symmetric(horizontal: compacto ? 5 : 6, vertical: 3),
                decoration: BoxDecoration(
                  color: multiple ? pal.claro(const Color(0xFFCCFBF1)) : pal.superficie,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: multiple ? (pal.nocturno ? const Color(0xFF115E59) : const Color(0xFF5EEAD4)) : pal.borde,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${cantidad(cantNum)}×',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: multiple ? pal.oscuro(_tealPedido) : pal.texto,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (mostrarFoto) ...[
                SizedBox(width: compacto ? 5 : 7),
                _miniFoto(context, txt(it, 'imagen'), nombre, compacto ? 26 : 34),
              ],
              SizedBox(width: compacto ? 6 : 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.22, color: pal.texto),
                    ),
                    if (submeta.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1.5),
                        child: Text(
                          submeta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: compacto ? 5 : 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: caja.maxWidth * 0.36),
                child: Text(
                  _subtotalItemTexto(it),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: pal.texto,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _abrirDetalle(BuildContext context, Map<String, dynamic> s) {
    final id = _pedidoId(s);
    final codigo = txt(s, 'codigo').isEmpty ? 'PED-$id' : txt(s, 'codigo');
    final est = _estadoVisual(s);
    final st = txt(s, 'estado').toLowerCase().isEmpty ? 'enviado' : txt(s, 'estado').toLowerCase();
    final items = aListaDeMapas(s['items']);
    final totalItems = aInt(s['items_count']) > 0 ? aInt(s['items_count']) : items.length;
    final totalUds = aInt(s['total_unidades']);
    final totalUsd = _totalUsdTexto(s);
    final totalBs = _totalBsTexto(s);
    final nota = txt(s, 'nota');
    final wa = _whatsappConSaludo(s, codigo);
    final telUrl = _llamadaUrl(s);
    final cedula = txt(s, 'cliente_cedula');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: pal.fondo,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        minChildSize: 0.45,
        maxChildSize: 0.95,
        builder: (_, ctrl) => ListView(
          controller: ctrl,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 26),
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 6,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pedido $codigo',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.35,
                        color: pal.texto,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (txt(s, 'tienda').isNotEmpty || txt(s, 'fecha').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [if (txt(s, 'tienda').isNotEmpty) txt(s, 'tienda'), if (txt(s, 'fecha').isNotEmpty) txt(s, 'fecha')].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: pal.gris, fontWeight: FontWeight.w500),
                        ),
                      ),
                  ],
                ),
                _PastillaEstado(icono: est.icono, etiqueta: est.etiqueta, tono: est.tono, grande: true),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.borde),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          txt(s, 'cliente').isEmpty ? 'Cliente' : txt(s, 'cliente'),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: pal.texto),
                        ),
                      ),
                      if (cedula.isNotEmpty)
                        InkWell(
                          onTap: () => _copiarCedula(cedula),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                            decoration: BoxDecoration(
                              color: pal.superficie,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: pal.borde),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  cedula,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: pal.texto,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(Icons.copy_rounded, size: 12, color: pal.gris),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (txt(s, 'cliente_tel').isNotEmpty || txt(s, 'vehiculo').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (txt(s, 'cliente_tel').isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.phone_outlined, size: 14, color: pal.gris),
                              const SizedBox(width: 4),
                              Text(
                                txt(s, 'cliente_tel'),
                                style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                              ),
                            ],
                          ),
                        if (txt(s, 'vehiculo').isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.directions_car_filled_outlined, size: 14, color: pal.gris),
                              const SizedBox(width: 4),
                              Text(txt(s, 'vehiculo'), style: TextStyle(fontSize: 12.5, color: pal.gris, fontWeight: FontWeight.w600)),
                            ],
                          ),
                      ],
                    ),
                  ],
                  if (wa.isNotEmpty || telUrl.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        if (wa.isNotEmpty)
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => abrirEnlace(ctx, wa),
                              icon: const Icon(Icons.chat_rounded, size: 16),
                              label: const Text('WhatsApp', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              style: FilledButton.styleFrom(
                                backgroundColor: _verdeWhatsapp,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 38),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                              ),
                            ),
                          ),
                        if (wa.isNotEmpty && telUrl.isNotEmpty) const SizedBox(width: 8),
                        if (telUrl.isNotEmpty)
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => abrirEnlace(ctx, telUrl),
                              icon: const Icon(Icons.call_rounded, size: 16),
                              label: const Text('Llamar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: pal.texto,
                                side: BorderSide(color: pal.borde),
                                minimumSize: const Size(0, 38),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (_franjaResolucion(s) case final resBox?) ...[
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(10), child: resBox),
            ],
            if (nota.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.nocturno ? const Color(0xFF6F5E2A) : const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(Icons.sticky_note_2_outlined, size: 15, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        nota,
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF78350F))),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const MiniEtiqueta('Productos solicitados'),
                Text(
                  '$totalItems ${totalItems == 1 ? 'ítem' : 'ítems'}${totalUds > 0 ? ' · $totalUds uds.' : ''}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (items.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                child: Text('Sin líneas detalladas en la ficha.', style: TextStyle(fontSize: 12.5, color: pal.gris)),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) _filaProductoCompacta(ctx, items[i], conSeparador: i > 0),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Total estimado', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.texto)),
                      Text(
                        totalUsd,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.texto, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                  if (totalBs.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Equivalente Bs', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.gris)),
                        Text(
                          totalBs,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (id > 0) ...[
              const SizedBox(height: 14),
              if (st == 'enviado' || st == 'atendido') ...[
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _montarEnPos(s);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: _verdeMontar,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: Icon(st == 'enviado' ? Icons.shopping_cart_checkout_rounded : Icons.refresh_rounded, size: 18),
                  label: Text(
                    st == 'enviado' ? 'Montar en POS' : 'Volver a montar en POS',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  if (st != 'eliminado' && st != 'cancelado')
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _abrirPdf(s);
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                        label: const Text('Abrir PDF', style: TextStyle(fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: pal.texto,
                          side: BorderSide(color: pal.borde),
                          minimumSize: const Size.fromHeight(42),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  if (st == 'enviado') ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _rechazar(s);
                        },
                        icon: const Icon(Icons.close_rounded, size: 17),
                        label: const Text('Rechazar', style: TextStyle(fontWeight: FontWeight.w800)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: pal.oscuro(_rojoRechazo),
                          backgroundColor: pal.claro(const Color(0xFFFFF1F2)),
                          side: BorderSide(color: pal.claro(const Color(0xFFFECDD3))),
                          minimumSize: const Size.fromHeight(42),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _snap;
    final id = _pedidoId(s);
    final st = txt(s, 'estado').toLowerCase().isEmpty ? 'enviado' : txt(s, 'estado').toLowerCase();
    final est = _estadoVisual(s);
    final codigo = txt(s, 'codigo').isEmpty ? 'PED-$id' : txt(s, 'codigo');
    final tienda = txt(s, 'tienda');
    final fecha = txt(s, 'fecha');
    final cliente = txt(s, 'cliente').isEmpty ? 'Cliente' : txt(s, 'cliente');
    final cedula = txt(s, 'cliente_cedula');
    final telefono = txt(s, 'cliente_tel');
    final vehiculo = txt(s, 'vehiculo');
    final items = aListaDeMapas(s['items']);
    final totalItems = aInt(s['items_count']) > 0 ? aInt(s['items_count']) : items.length;
    final totalUds = aInt(s['total_unidades']);
    final visibles = _expandido ? items : items.take(_maxPreview).toList();
    final ocultos = items.length > _maxPreview ? items.length - _maxPreview : (totalItems > items.length ? totalItems - items.length : 0);
    final puedeExpandirInline = items.length > _maxPreview;
    final totalUsd = _totalUsdTexto(s);
    final totalBs = _totalBsTexto(s);
    final nota = txt(s, 'nota');
    final waUrl = _whatsappConSaludo(s, codigo);
    final telUrl = _llamadaUrl(s);
    final sinAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final subCabecera = [if (tienda.isNotEmpty) tienda, if (fecha.isNotEmpty) fecha].join(' · ');

    return CajaFicha(
      key: ValueKey('ficha_revision_pedido_$id'),
      padding: EdgeInsets.zero,
      recortar: true,
      apagada: st == 'eliminado' || st == 'cancelado',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── 1. Cabecera operativa: folio tabular, tienda/hora y estado semántico ──
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: pal.claro(const Color(0xFFCCFBF1)),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          alignment: Alignment.center,
                          child: Icon(Icons.storefront_rounded, size: 14.5, color: pal.oscuro(_tealPedido)),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Pedido de cliente',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.oscuro(_tealPedido)),
                              ),
                              Text(
                                codigo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1,
                                  letterSpacing: -0.3,
                                  color: pal.texto,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    _PastillaEstado(icono: est.icono, etiqueta: est.etiqueta, tono: est.tono),
                  ],
                ),
                if (subCabecera.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      subCabecera,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: pal.gris,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: pal.rayaSuave),

          // ── 2. Franja de resolución (solo cuando ya fue montado, rechazado o eliminado) ──
          if (_franjaResolucion(s) case final resBox?) resBox,

          // ── 3. Cliente + copiar C.I. en 1 toque + contacto rápido WhatsApp / Llamar ──
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 9, 11, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cliente,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.texto, letterSpacing: -0.15),
                      ),
                      if (cedula.isNotEmpty || vehiculo.isNotEmpty || (telefono.isNotEmpty && waUrl.isEmpty && telUrl.isEmpty)) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (cedula.isNotEmpty)
                              Tooltip(
                                message: 'Copiar cédula / RIF',
                                child: InkWell(
                                  key: ValueKey('rped_copiar_ci_$id'),
                                  onTap: () => _copiarCedula(cedula),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: pal.superficie,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: pal.borde),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            cedula,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: pal.texto,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 3.5),
                                        Icon(Icons.copy_rounded, size: 11, color: pal.gris),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (vehiculo.isNotEmpty)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.directions_car_filled_outlined, size: 13, color: pal.gris),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      vehiculo,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (waUrl.isNotEmpty || telUrl.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  if (waUrl.isNotEmpty)
                    _BotonContactoRapido(
                      key: ValueKey('rped_wa_$id'),
                      icono: Icons.chat_rounded,
                      etiquetaSemantica: 'Escribir por WhatsApp a $cliente',
                      fondo: pal.claro(const Color(0xFFECFDF5)),
                      borde: pal.claro(const Color(0xFFA7F3D0)),
                      colorIcono: pal.oscuro(_verdeWhatsapp),
                      alTocar: () => abrirEnlace(context, waUrl),
                    ),
                  if (waUrl.isNotEmpty && telUrl.isNotEmpty) const SizedBox(width: 5),
                  if (telUrl.isNotEmpty)
                    _BotonContactoRapido(
                      key: ValueKey('rped_tel_$id'),
                      icono: Icons.call_rounded,
                      etiquetaSemantica: 'Llamar a $cliente',
                      fondo: pal.superficie,
                      borde: pal.borde,
                      colorIcono: pal.texto,
                      alTocar: () => abrirEnlace(context, telUrl),
                    ),
                ],
              ],
            ),
          ),

          // ── 4. Nota del cliente (solo cuando existe) ──
          if (nota.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 0, 13, 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6.5),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFFFBEB)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: pal.nocturno ? const Color(0xFF6F5E2A) : const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(Icons.sticky_note_2_outlined, size: 14, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        nota,
                        style: TextStyle(fontSize: 11.5, height: 1.32, color: pal.oscuro(const Color(0xFF78350F))),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ── 5. Líneas de productos listas para mostrador + despliegue en sitio ──
          if (visibles.isNotEmpty) ...[
            Divider(height: 1, thickness: 1, color: pal.rayaSuave),
            Padding(
              padding: const EdgeInsets.fromLTRB(13, 2, 13, 4),
              child: AnimatedSize(
                duration: sinAnim ? Duration.zero : const Duration(milliseconds: 180),
                curve: _curvaRespuesta,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < visibles.length; i++)
                      _filaProductoCompacta(context, visibles[i], conSeparador: i > 0),
                    if (ocultos > 0 || _expandido)
                      InkWell(
                        key: ValueKey('rped_mas_$id'),
                        onTap: () {
                          if (puedeExpandirInline) {
                            setState(() => _expandido = !_expandido);
                          } else {
                            _abrirDetalle(context, s);
                          }
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _expandido ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: pal.oscuro(_tealPedido),
                              ),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  _expandido
                                      ? 'Mostrar menos'
                                      : 'Ver $ocultos ${ocultos == 1 ? 'producto más' : 'productos más'}',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_tealPedido)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],

          // ── 6. Pie unificado: resumen tabular + barra ergonómica de acciones ──
          Container(
            padding: const EdgeInsets.fromLTRB(13, 9, 13, 11),
            decoration: BoxDecoration(
              color: pal.superficie,
              border: Border(top: BorderSide(color: pal.borde)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$totalItems ${totalItems == 1 ? 'ítem' : 'ítems'}'
                            '${totalUds > 0 ? ' · $totalUds ${totalUds == 1 ? 'ud.' : 'uds.'}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: pal.texto,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            'Total estimado',
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          totalUsd,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: pal.texto,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (totalBs.isNotEmpty)
                          Text(
                            totalBs,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: pal.gris,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                if (id > 0 || items.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  if (st == 'enviado' && id > 0)
                    _EscalaAlTocar(
                      child: FilledButton.icon(
                        key: ValueKey('rped_montar_$id'),
                        onPressed: () => _montarEnPos(s),
                        style: FilledButton.styleFrom(
                          backgroundColor: _verdeMontar,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(42),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                        icon: const Icon(Icons.shopping_cart_checkout_rounded, size: 17),
                        label: const Text(
                          'Montar en POS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                      ),
                    )
                  else if (st == 'atendido' && id > 0)
                    _EscalaAlTocar(
                      child: OutlinedButton.icon(
                        key: ValueKey('rped_montar_$id'),
                        onPressed: () => _montarEnPos(s),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: pal.oscuro(const Color(0xFF065F46)),
                          backgroundColor: pal.claro(const Color(0xFFECFDF5)),
                          side: BorderSide(color: pal.claro(const Color(0xFF6EE7B7))),
                          minimumSize: const Size.fromHeight(40),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text(
                          'Volver a montar en POS',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  if ((id > 0 && st != 'eliminado' && st != 'cancelado') || items.isNotEmpty) ...[
                    if ((st == 'enviado' || st == 'atendido') && id > 0) const SizedBox(height: 6),
                    LayoutBuilder(
                      builder: (context, caja) {
                        final angosto = caja.maxWidth < 250;
                        return Row(
                          children: [
                            if (items.isNotEmpty)
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: ValueKey('rped_ver_$id'),
                                  onPressed: () => _abrirDetalle(context, s),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: pal.texto,
                                    backgroundColor: pal.tarjeta,
                                    side: BorderSide(color: pal.borde),
                                    minimumSize: const Size(0, 38),
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  icon: const Icon(Icons.receipt_long_rounded, size: 15),
                                  label: Text(
                                    angosto ? 'Ficha' : 'Detalle',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            if (items.isNotEmpty && id > 0 && st != 'eliminado' && st != 'cancelado')
                              const SizedBox(width: 6),
                            if (id > 0 && st != 'eliminado' && st != 'cancelado')
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: ValueKey('rped_pdf_$id'),
                                  onPressed: _descargandoPdf ? null : () => _abrirPdf(s),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: pal.texto,
                                    backgroundColor: pal.tarjeta,
                                    side: BorderSide(color: pal.borde),
                                    minimumSize: const Size(0, 38),
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  icon: _descargandoPdf
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.picture_as_pdf_outlined, size: 15),
                                  label: const Text(
                                    'PDF',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            if (st == 'enviado' && id > 0) ...[
                              const SizedBox(width: 6),
                              Tooltip(
                                message: 'Rechazar pedido',
                                child: OutlinedButton(
                                  key: ValueKey('rped_rechazar_$id'),
                                  onPressed: _rechazando ? null : () => _rechazar(s),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: pal.oscuro(_rojoRechazo),
                                    backgroundColor: pal.claro(const Color(0xFFFFF1F2)),
                                    side: BorderSide(color: pal.claro(const Color(0xFFFECDD3))),
                                    minimumSize: const Size(40, 38),
                                    padding: EdgeInsets.symmetric(horizontal: angosto ? 9 : 11),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  child: _rechazando
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.close_rounded, size: 15),
                                            if (!angosto) ...[
                                              const SizedBox(width: 3),
                                              const Text('Rechazar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                                            ],
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ],
                widget.comentar,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PastillaEstado extends StatelessWidget {
  const _PastillaEstado({
    required this.icono,
    required this.etiqueta,
    required this.tono,
    this.grande = false,
  });

  final IconData icono;
  final String etiqueta;
  final Tono tono;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: grande ? 10 : 8, vertical: grande ? 4.5 : 3),
      decoration: BoxDecoration(
        color: tono.fondo,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tono.borde),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: grande ? 14.5 : 13, color: tono.letra),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              etiqueta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: grande ? 12 : 11,
                fontWeight: FontWeight.w800,
                color: tono.letra,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BotonContactoRapido extends StatelessWidget {
  const _BotonContactoRapido({
    super.key,
    required this.icono,
    required this.etiquetaSemantica,
    required this.fondo,
    required this.borde,
    required this.colorIcono,
    required this.alTocar,
  });

  final IconData icono;
  final String etiquetaSemantica;
  final Color fondo;
  final Color borde;
  final Color colorIcono;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiquetaSemantica,
      child: _EscalaAlTocar(
        child: Material(
          color: fondo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9),
            side: BorderSide(color: borde),
          ),
          child: InkWell(
            onTap: alTocar,
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(icono, size: 17.5, color: colorIcono),
            ),
          ),
        ),
      ),
    );
  }
}

/// Retroalimentación táctil sutil (`scale 0.97` con `ease-out` rápido, respetando accesibilidad de movimiento reducido).
class _EscalaAlTocar extends StatefulWidget {
  const _EscalaAlTocar({required this.child});

  final Widget child;

  @override
  State<_EscalaAlTocar> createState() => _EscalaAlTocarState();
}

class _EscalaAlTocarState extends State<_EscalaAlTocar> {
  bool _presionado = false;

  @override
  Widget build(BuildContext context) {
    final sinAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Listener(
      onPointerDown: (_) {
        if (!_presionado) setState(() => _presionado = true);
      },
      onPointerUp: (_) {
        if (_presionado) setState(() => _presionado = false);
      },
      onPointerCancel: (_) {
        if (_presionado) setState(() => _presionado = false);
      },
      child: AnimatedScale(
        scale: !sinAnim && _presionado ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: _curvaRespuesta,
        child: widget.child,
      ),
    );
  }
}

/// Diálogo de rechazo con motivos rápidos en 1 toque ("choices over typing") + campo libre opcional.
class _DialogoRechazoPedido extends StatefulWidget {
  const _DialogoRechazoPedido({required this.pedidoId, required this.codigo});

  final int pedidoId;
  final String codigo;

  @override
  State<_DialogoRechazoPedido> createState() => _DialogoRechazoPedidoState();
}

class _DialogoRechazoPedidoState extends State<_DialogoRechazoPedido> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _seleccionarRapido(String texto) {
    setState(() {
      if (_ctrl.text.trim() == texto) {
        _ctrl.clear();
      } else {
        _ctrl.text = texto;
        _ctrl.selection = TextSelection.collapsed(offset: texto.length);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final actual = _ctrl.text.trim();
    return AlertDialog(
      title: Text('Rechazar ${widget.codigo}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Selecciona un motivo rápido o escríbelo (opcional):',
              style: TextStyle(fontSize: 13, color: pal.gris),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in _motivosRapidosRechazo)
                  ChoiceChip(
                    label: Text(m, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    selected: actual == m,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _seleccionarRapido(m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: ValueKey('rped_motivo_rechazo_${widget.pedidoId}'),
              controller: _ctrl,
              onChanged: (_) => setState(() {}),
              maxLength: 200,
              decoration: const InputDecoration(
                hintText: 'Otro motivo…',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: ValueKey('rped_confirmar_rechazo_${widget.pedidoId}'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('Rechazar pedido'),
        ),
      ],
    );
  }
}
