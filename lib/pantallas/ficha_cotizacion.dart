import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import 'ficha_pedido.dart';
import '../ui/apariencia.dart';

/// Abre una cotización del chat, con datos frescos.
Future<void> abrirCotizacion(BuildContext context, Api api, {required int mensajeId, int conv = 0, VoidCallback? alCambiar}) async {
  await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => FichaCotizacionPantalla(api: api, mensajeId: mensajeId, conv: conv)));
  // Abrirla la pone al día en el servidor (`CotizacionesChat::refrescar`): la ficha del chat también cambió.
  alCambiar?.call();
}

/// La cotización (`abrirCotizacionChat` de la web, `ajax/cotizacion`): cómo mandársela al cliente —WhatsApp a su
/// teléfono, el enlace para abrir o imprimir, copiarlo o compartirlo— mientras siga vigente, y el detalle del pedido sin
/// pasos ni historial: una cotización no los tiene.
class FichaCotizacionPantalla extends StatefulWidget {
  const FichaCotizacionPantalla({super.key, required this.api, required this.mensajeId, this.conv = 0});

  final Api api;
  final int mensajeId;
  final int conv;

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
    try {
      final r = exigirExito(await widget.api.get('/ajax/cotizacion', query: {'mensaje_id': '${widget.mensajeId}'}));
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(title: const Text('Cotización')),
      body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(_d!)),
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
        Row(
          children: [
            Expanded(child: Text(txt(c, 'folio'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.oscuro(azulPedido), fontFamily: 'monospace'))),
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
                const Text('📤 MANDÁRSELA AL CLIENTE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_oro))),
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
                    if (aBool(d['puede_pasar']))
                      _Accion(
                        texto: '🛒 Pasar a pedido',
                        color: const Color(0xFF1D4ED8),
                        alTocar: () => avisoCorto(context, 'Pasarla a pedido abre el POS: por ahora se hace desde el chat web.'),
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
  const _Accion({required this.texto, required this.color, required this.alTocar});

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
