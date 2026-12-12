import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import 'ficha_pedido.dart';
import 'pos_solicitud.dart';
import '../ui/apariencia.dart';

/// Abre una cotización del chat, con datos frescos.
Future<void> abrirCotizacion(
  BuildContext context,
  Api api, {
  required int mensajeId,
  int conv = 0,
  VoidCallback? alCambiar,
  Map<String, dynamic>? snapshotInicial,
}) async {
  final refresco = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => FichaCotizacionPantalla(
        api: api,
        mensajeId: mensajeId,
        conv: conv,
        snapshotInicial: snapshotInicial,
      ),
    ),
  );
  // Abrirla la pone al día en el servidor (`CotizacionesChat::refrescar`): solo avisa si hubo respuesta del servidor.
  if (refresco == true) alCambiar?.call();
}

/// La cotización (`abrirCotizacionChat` de la web, `ajax/cotizacion`): cómo mandársela al cliente —WhatsApp a su
/// teléfono, el enlace para abrir o imprimir, copiarlo o compartirlo— mientras siga vigente, y el detalle del pedido sin
/// pasos ni historial: una cotización no los tiene.
class FichaCotizacionPantalla extends StatefulWidget {
  const FichaCotizacionPantalla({
    super.key,
    required this.api,
    required this.mensajeId,
    this.conv = 0,
    this.snapshotInicial,
  });

  final Api api;
  final int mensajeId;
  final int conv;
  final Map<String, dynamic>? snapshotInicial;

  @override
  State<FichaCotizacionPantalla> createState() => _FichaCotizacionPantallaState();
}

class _FichaCotizacionPantallaState extends State<FichaCotizacionPantalla> {
  Map<String, dynamic>? _d;
  String? _error;

  static const _oro = Color(0xFFA16207);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final query = {'mensaje_id': '${widget.mensajeId}'};
    if (_d == null) {
      final cache = await widget.api.leerCache('/ajax/cotizacion', query: query);
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/ajax/cotizacion', query: query));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_d == null) {
        final respaldo = e.sinRed ? _respaldoDeSnapshot() : null;
        if (respaldo != null) {
          setState(() => _d = respaldo);
        } else {
          setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
        }
      } else if (!e.sinRed) {
        avisoCorto(context, e.mensaje, mal: true);
      }
    }
  }

  Map<String, dynamic>? _respaldoDeSnapshot() {
    final s = widget.snapshotInicial;
    if (s == null || s.isEmpty) return null;
    final itemsCount = aInt(s['items_count']);
    final primerItem = txt(s, 'primer_item');
    final lineas = s['lineas'] is List && (s['lineas'] as List).isNotEmpty
        ? s['lineas']
        : (primerItem.isNotEmpty
            ? [
                {
                  'producto': primerItem,
                  'cantidad': 1,
                  'unidad': 'ítem',
                  if (itemsCount <= 1 && aNum(s['total']) > 0) 'subtotal': s['total'],
                },
              ]
            : const <Map<String, dynamic>>[]);
    return {
      'ok': true,
      '_offline': true,
      '_solo_resumen': true,
      'conversacion_id': widget.conv,
      'enlace': txt(s, 'enlace'),
      'whatsapp': txt(s, 'whatsapp'),
      'puede_pasar': false,
      'puede_editar': false,
      'cotizacion': {
        ...s,
        'lineas': lineas,
      },
    };
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_d != null && !esRespuestaOffline(_d));
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(title: const Text('Cotización')),
        body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(_d!)),
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> d) {
    final c = aMapa(d['cotizacion']);
    final e = estadoDePedido(c);
    final enlace = urlDelSitio(txt(d, 'enlace'));
    final whatsapp = txt(d, 'whatsapp');
    final pedido = aMapa(c['pedido']);
    final lineas = aListaDeMapas(c['lineas']);
    final conv = aInt(d['conversacion_id']) > 0 ? aInt(d['conversacion_id']) : widget.conv;
    final texto = 'Hola, ${txt(c, 'cliente')}. Le envío la cotización ${txt(c, 'folio')} por ${usd(c['total'])}:\n$enlace';
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        if (esRespuestaOffline(d))
          BannerDatosOffline(
            guardadoEn: fechaRespuestaOffline(d),
            soloResumen: esSoloResumenOffline(d),
            alReintentar: _cargar,
          ),
        Row(
          children: [
            Expanded(child: Text(txt(c, 'folio'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.oscuro(azulPedido), fontFamily: 'monospace'))),
            Sello('${e.icono} ${e.texto}', e.tono, grande: true),
          ],
        ),
        Text('${txt(c, 'fecha')} · ${txt(c, 'ubicacion')}', style: TextStyle(fontSize: 12, color: pal.gris)),
        const SizedBox(height: 12),
        if (enlace.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.claro(Color(0xFFFEFCE8)), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFDE68A), width: 1.5)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('📤 MANDÁRSELA AL CLIENTE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_oro))),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Accion(
                      texto: '💬 WhatsApp',
                      color: const Color(0xFF16A34A),
                      alTocar: () => abrirEnlace(context, 'https://wa.me/$whatsapp?text=${Uri.encodeComponent(texto)}'),
                    ),
                    _Accion(texto: '🖨️ Abrir para imprimir', color: _oro, alTocar: () => abrirEnlace(context, enlace)),
                    _Accion(
                      texto: '📤 Compartir',
                      color: pal.azulPrimario,
                      alTocar: () async {
                        try {
                          await SharePlus.instance.share(ShareParams(text: texto, subject: 'Cotización ${txt(c, 'folio')}'));
                        } catch (_) {
                          if (mounted) avisoCorto(context, 'No se pudo compartir.');
                        }
                      },
                    ),
                    _Accion(
                      texto: '🔗 Copiar enlace',
                      color: pal.gris,
                      alTocar: () async {
                        await Clipboard.setData(ClipboardData(text: enlace));
                        if (mounted) avisoCorto(context, 'Enlace copiado.');
                      },
                    ),
                    if (aBool(d['puede_editar']))
                      _Accion(
                        key: const ValueKey('ficha_cot_editar'),
                        texto: '✏️ Editar cotización',
                        color: const Color(0xFF0F766E),
                        alTocar: () async {
                          final cotId = aInt(c['cotizacion_id']) > 0
                              ? aInt(c['cotizacion_id'])
                              : (aInt(c['id']) > 0 ? aInt(c['id']) : aInt(c['pedido_id']));
                          if (cotId <= 0) return;
                          final msg = await abrirEditarCotizacionPos(
                            context,
                            api: widget.api,
                            cotizacionId: cotId,
                            conv: conv,
                          );
                          if (!mounted) return;
                          if (msg != null) {
                            avisoCorto(context, msg);
                            await _cargar();
                          }
                        },
                      ),
                    if (aBool(d['puede_pasar']))
                      _Accion(
                        texto: '🛒 Pasar a pedido',
                        color: const Color(0xFF1D4ED8),
                        alTocar: () async {
                          final cotId = aInt(c['id']) > 0 ? aInt(c['id']) : aInt(c['pedido_id']);
                          if (cotId <= 0) return;
                          final msg = await abrirPedidoDesdeCotizacion(
                            context,
                            api: widget.api,
                            cotizacionId: cotId,
                            conv: conv,
                          );
                          if (!mounted) return;
                          if (msg != null) {
                            avisoCorto(context, msg);
                            await _cargar();
                          }
                        },
                      ),
                  ],
                ),
                if (whatsapp.isEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('El cliente no tiene un teléfono para WhatsApp en su ficha: elige el chat al abrirlo.', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(10)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  aInt(pedido['id']) > 0
                      ? 'Esta cotización ya pasó al pedido ${txt(pedido, 'folio')}: su enlace enseñaría otra cosa, así que ya no se manda.'
                      : 'Esta cotización ya no está vigente: no se puede mandar.',
                  style: TextStyle(fontSize: 12.5, color: pal.oscuro(Color(0xFF475569)), height: 1.45),
                ),
                if (aInt(pedido['id']) > 0)
                  BotonFicha(
                    texto: '🛒 Ver el pedido',
                    alTocar: () => abrirFichaPedido(context, widget.api, pedidoId: aInt(pedido['id']), conv: conv),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        RejillaDatos(datos: [
          ('Cliente', txt(c, 'cliente').isEmpty ? '—' : txt(c, 'cliente'), null),
          ('Vendedor', txt(c, 'vendedor').isEmpty ? '—' : txt(c, 'vendedor'), null),
          ('Total', usd(c['total']), const Color(0xFF15803D)),
        ]),
        SeccionFicha('🛍️ Productos (${lineas.length})'),
        LineasPedido(lineas: lineas, material: materialDePedido(c), conMedidas: true),
        if (esSoloResumenOffline(d) && aInt(c['items_count']) > lineas.length)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Esta cotización tiene ${aInt(c['items_count'])} productos en total; sin conexión solo se muestra el resumen del chat.',
              style: TextStyle(fontSize: 12, color: pal.gris),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: TotalesPedido(r: c, lineas: lineas, material: materialDePedido(c), etiquetaTotal: 'Total de la cotización', conMedidas: true),
        ),
        if (txt(c, 'nota').isNotEmpty) ...[const SeccionFicha('📝 Observación'), NotaBloque(texto: txt(c, 'nota'))],
      ],
    );
  }
}

class _Accion extends StatelessWidget {
  const _Accion({super.key, required this.texto, required this.color, required this.alTocar});

  final String texto;
  final Color color;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: alTocar,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        minimumSize: const Size(0, 42),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(texto, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
    );
  }
}
