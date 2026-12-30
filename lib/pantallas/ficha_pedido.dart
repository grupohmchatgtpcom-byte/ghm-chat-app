import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../config.dart' show apiBase;
import '../modelos/fichas.dart';
import '../modelos/notificacion.dart' show AbreAviso, devolucionDelEnlace;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/soportes_pedido.dart';
import 'asistencias_ranking.dart' show abrirPdfDeAsistencias;
import 'comentarios.dart';
import 'devolucion_factura.dart';
import 'paso_pedido.dart';
import 'pos_solicitud.dart';
import 'proceso_devoluciones.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// Abre la ficha completa de un pedido: por el mensaje que la tiene, o por su número y una conversación de quien mira
/// (desde un hilo de comentarios, Mi panel o una visita).
Future<void> abrirFichaPedido(
  BuildContext context,
  Api api, {
  int mensajeId = 0,
  int pedidoId = 0,
  int conv = 0,
  VoidCallback? alCambiar,
  Map<String, dynamic>? snapshotInicial,
}) async {
  final cambio = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => FichaPedidoPantalla(
        api: api,
        mensajeId: mensajeId,
        pedidoId: pedidoId,
        conv: conv,
        snapshotInicial: snapshotInicial,
      ),
    ),
  );
  if (cambio == true) alCambiar?.call();
}

/// La ficha del pedido (`abrirPedidoChat` + `detallePedidoHtml` de la web): el paso en el que va, los datos, «Te toca a
/// ti» con lo que quien mira puede hacer, los productos, la cuenta, la observación y el historial.
class FichaPedidoPantalla extends StatefulWidget {
  const FichaPedidoPantalla({
    super.key,
    required this.api,
    this.mensajeId = 0,
    this.pedidoId = 0,
    this.conv = 0,
    this.snapshotInicial,
  });

  final Api api;
  final int mensajeId;
  final int pedidoId;
  final int conv;
  final Map<String, dynamic>? snapshotInicial;

  @override
  State<FichaPedidoPantalla> createState() => _FichaPedidoPantallaState();
}

class _FichaPedidoPantallaState extends State<FichaPedidoPantalla> {
  Map<String, dynamic>? _datos;
  String? _error;
  bool _cambio = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final query = widget.mensajeId > 0
        ? {'mensaje_id': '${widget.mensajeId}'}
        : {'pedido_id': '${widget.pedidoId}', 'conv': '${widget.conv}'};
    if (_datos == null) {
      final cache = await widget.api.leerCache('/ajax/pedido', query: query);
      if (cache != null && mounted && _datos == null) {
        setState(() => _datos = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/ajax/pedido', query: query));
      if (mounted) setState(() => _datos = r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (_datos == null) {
        final respaldo = e.sinRed ? _respaldoDeSnapshot() : null;
        if (respaldo != null) {
          setState(() => _datos = respaldo);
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
    final primerRaw = s['primer_item'];
    final primerItem = primerRaw is Map ? txt(aMapa(primerRaw), 'descripcion') : txt(s, 'primer_item');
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
    final ultimo = aMapa(s['ultimo']);
    final historial = ultimo.isNotEmpty ? [ultimo] : const <Map<String, dynamic>>[];
    return {
      'ok': true,
      '_offline': true,
      '_solo_resumen': true,
      'conversacion_id': widget.conv,
      'inhabilitada': aBool(s['inhabilitada']),
      'mensaje_vigente_id': aInt(s['reemplazada_por']),
      'acciones': const <Map<String, dynamic>>[],
      'puede_ver': true,
      'pedido': {
        ...s,
        if (aInt(s['pedido_id']) <= 0 && widget.pedidoId > 0) 'pedido_id': widget.pedidoId,
        'lineas': lineas,
        'historial': historial,
      },
    };
  }

  Map<String, dynamic> get _pedido => aMapa(_datos?['pedido']);

  int get _id {
    final p = _pedido;
    return aInt(p['pedido_id']) > 0 ? aInt(p['pedido_id']) : widget.pedidoId;
  }

  /// La carta de exposición de motivos con que el gerente autorizó el pedido de un cliente en mora (9 nov 2026), en PDF
  /// y con el token (`pedidos/{id}/carta-mora/pdf`): la de la web (`historial[].carta`) pide la sesión del navegador.
  Future<void> _verCarta() async {
    final m = ScaffoldMessenger.of(context);
    final folio = txt(_pedido, 'folio').replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '-');
    m.showSnackBar(const SnackBar(content: Text('Abriendo la carta de exposición de motivos…'), duration: Duration(seconds: 2)));
    await abrirPdfDeAsistencias(m, widget.api, '$apiBase/pedidos/$_id/carta-mora/pdf', 'Exposicion-de-motivos-${folio.isEmpty ? '$_id' : folio}.pdf');
  }

  /// Lo que se puede hacer sobre el pedido. La web abre aquí los modales del sistema; la app hace cada paso con su
  /// pantalla, contra los mismos métodos del servidor.
  Future<void> _accion(Map<String, dynamic> a) async {
    final clave = txt(a, 'clave');
    final folio = txt(_pedido, 'folio');
    final paso = switch (clave) {
      'autorizar' => PasoPedido.autorizar,
      // La verificación de negociación (7 nov 2026): la ficha la manda como `modal` desde la 0.9.28.
      'verificar_negociacion' => PasoPedido.verificarNegociacion,
      'apartar' => PasoPedido.apartar,
      'verificar' => PasoPedido.verificar,
      'ruta' => PasoPedido.ruta,
      'entregado' || 'entregar_oficina' => PasoPedido.entregar,
      _ => null,
    };
    if (paso != null) {
      final hecho = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => PasoPedidoPantalla(api: widget.api, paso: paso, pedidoId: _id, folio: folio, pedido: _pedido),
      ));
      if (hecho == true) {
        _cambio = true;
        await _cargar();
      }
      return;
    }
    // «Facturar en el POS» (27 oct 2026): el POS de venta de la app con el pedido cargado, como el `?so_id=` de la web.
    // La ficha pasa a Facturado en la conversación de donde se abrió (`conversacion_id` de `ajax/pedido`).
    if (clave == 'facturar') {
      final conv = aInt(_datos?['conversacion_id']) > 0 ? aInt(_datos?['conversacion_id']) : widget.conv;
      final msg = await abrirFacturarPedido(context, api: widget.api, pedidoId: _id, conv: conv);
      if (!mounted || msg == null) return;
      avisoCorto(context, msg);
      _cambio = true;
      await _cargar();
      return;
    }
    await _segunSuForma(a, clave);
  }

  /// Las que el servidor manda con su forma (`tipo`), como las de deshacer el pedido (26 oct 2026: solicitar, aprobar
  /// o rechazar la eliminación y solicitar la devolución), igual que `accionPedidoChat` de la web: «motivo» pide un
  /// texto, «avanzar» pide confirmar y «pantalla» es una pantalla del sistema web. La `url` es la de la web; la API de
  /// la app repite la misma ruta (`routes/chat_app.php`).
  Future<void> _segunSuForma(Map<String, dynamic> a, String clave) async {
    final tipo = txt(a, 'tipo');
    final url = txt(a, 'url');
    final dev = devolucionDelEnlace(url);
    if (dev != null && dev.abre == AbreAviso.devolucion && dev.id > 0) {
      await _abrirDevolucionActiva(dev.id);
      return;
    }
    if (clave == 'solicitar_devolucion' || (dev != null && dev.abre == AbreAviso.solicitarDevolucion)) {
      final facId = (dev != null && dev.id > 0) ? dev.id : aInt(_pedido['factura_id']);
      final msg = await abrirDevolucionFactura(
        context,
        api: widget.api,
        facturaInicialId: facId > 0 ? facId : null,
      );
      if (!mounted || msg == null) return;
      if (msg.isNotEmpty) avisoCorto(context, msg);
      _cambio = true;
      await _cargar();
      return;
    }
    if (tipo == 'pantalla') {
      await _enLaWeb(txt(a, 'titulo').isEmpty ? txt(a, 'label') : txt(a, 'titulo'), url);
      return;
    }
    final ruta = _rutaDeLaApi(url);
    if (ruta == null || (tipo != 'motivo' && tipo != 'avanzar')) {
      avisoCorto(context, 'Esto todavía se hace desde el chat web.');
      return;
    }
    Map<String, String>? campos;
    if (tipo == 'motivo') {
      final motivo = await _pedirMotivo(a);
      if (motivo == null || !mounted) return;
      campos = {'motivo': motivo};
    } else {
      final si = await _confirmar(txt(a, 'label'), txt(a, 'confirm'));
      if (si != true || !mounted) return;
    }
    try {
      final r = exigirExito(await widget.api.post(ruta, campos));
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
      _cambio = true;
      // Aprobar la eliminación borra el pedido: ya no hay ficha que recargar.
      if (clave == 'aprobar_eliminacion') {
        Navigator.of(context).pop(true);
        return;
      }
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se hizo.' : e.mensaje, mal: true);
    }
  }

  /// `…/sales-order/123/solicitar-eliminacion` o `…/mi-panel/proceso/123/reenviar-predespacho` de la web → la misma ruta en la API de la app.
  static String? _rutaDeLaApi(String url) {
    final camino = Uri.tryParse(url)?.path ?? '';
    for (final prefijo in const ['/sales-order/', '/mi-panel/proceso/']) {
      final i = camino.indexOf(prefijo);
      if (i >= 0) return camino.substring(i);
    }
    return null;
  }

  /// El cuadro del motivo (`pedidoPedirMotivo` de la web): hasta 500 letras; si es obligatorio, no se envía vacío.
  Future<String?> _pedirMotivo(Map<String, dynamic> a) {
    final campo = TextEditingController();
    final obligatorio = a['obligatorio'] != false;
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, cambiar) => AlertDialog(
          title: Text(txt(a, 'titulo').isEmpty ? txt(a, 'label') : txt(a, 'titulo')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (txt(a, 'texto').isNotEmpty) Text(txt(a, 'texto'), style: TextStyle(fontSize: 14, color: pal.gris, height: 1.35)),
              const SizedBox(height: 10),
              TextField(
                controller: campo,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => cambiar(() {}),
                decoration: InputDecoration(
                  hintText: obligatorio ? 'Escribe el motivo' : 'Motivo (opcional)',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancelar')),
            FilledButton(
              onPressed: obligatorio && campo.text.trim().isEmpty ? null : () => Navigator.of(d).pop(campo.text.trim()),
              child: Text(txt(a, 'boton').isEmpty ? 'Enviar' : txt(a, 'boton')),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool?> _confirmar(String titulo, String texto) {
    return showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(titulo.isEmpty ? '¿Seguir?' : titulo),
        content: texto.isEmpty ? null : Text(texto),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Sí, seguir')),
        ],
      ),
    );
  }

  Future<void> _abrirDevolucionActiva(int devId) async {
    if (devId <= 0) return;
    final hecho = await abrirProcesoDevolucion(context, widget.api, id: devId);
    if (!mounted || hecho != true) return;
    _cambio = true;
    await _cargar();
  }

  /// Una pantalla del sistema que aún no sea nativa: se abre en el navegador, que pide su sesión.
  Future<void> _enLaWeb(String titulo, String url) async {
    final abrir = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('«$titulo» se hace en el sistema web', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 8),
              Text('Se abre en el navegador, con tu usuario del sistema.', style: TextStyle(fontSize: 14, color: pal.gris, height: 1.4)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(h).pop(true),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                icon: const Icon(Icons.open_in_browser_rounded),
                label: const Text('Abrir en el navegador'),
              ),
              TextButton(onPressed: () => Navigator.of(h).pop(false), child: const Text('Ahora no')),
            ],
          ),
        ),
      ),
    );
    if (abrir == true && mounted && url.isNotEmpty) await abrirEnlace(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final p = _pedido;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_cambio);
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(
          title: Text(materialDePedido(p)?.nombre ?? (aBool(p['es_traslado']) ? 'Traslado' : 'Pedido')),
          actions: [IconButton(tooltip: 'Actualizar', onPressed: _cargar, icon: const Icon(Icons.refresh_rounded))],
        ),
        body: _datos == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(p)),
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> p) {
    final e = estadoDePedido(p);
    final mat = materialDePedido(p);
    final offline = esRespuestaOffline(_datos);
    final inhabilitada = _datos?['inhabilitada'] == true || aBool(p['inhabilitada']);
    final vigenteMid = aInt(_datos?['mensaje_vigente_id']);
    final acciones = (inhabilitada || offline)
        ? const <Map<String, dynamic>>[]
        : aListaDeMapas(_datos?['acciones']).where((a) => txt(a, 'clave') != 'estatus').toList();
    final puedeVer = _datos?['puede_ver'] != false;
    final lineas = aListaDeMapas(p['lineas']);
    // Del primer paso al último, en el orden en que llega (por id), como la web (20 nov 2026).
    final historial = aListaDeMapas(p['historial']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
      children: [
        if (offline)
          BannerDatosOffline(
            guardadoEn: fechaRespuestaOffline(_datos),
            soloResumen: esSoloResumenOffline(_datos),
            alReintentar: _cargar,
          ),
        if (inhabilitada)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFF1F5F9)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('🔒 Ficha inhabilitada', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: pal.oscuro(const Color(0xFF334155)))),
                const SizedBox(height: 4),
                Text(
                  txt(p, 'nuevo_estado_label').isNotEmpty
                      ? 'Este mensaje quedó inhabilitado porque el pedido pasó a «${txt(p, 'nuevo_estado_label')}».'
                      : 'Este mensaje quedó inhabilitado porque el estado del pedido se actualizó.',
                  style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35),
                ),
                if (vigenteMid > 0) ...[
                  const SizedBox(height: 8),
                  BotonFicha(
                    texto: '📦 Abrir ficha vigente ↗',
                    alTocar: () {
                      Navigator.of(context).pushReplacement(
                        MaterialPageRoute(builder: (_) => FichaPedidoPantalla(api: widget.api, mensajeId: vigenteMid, pedidoId: _id, conv: widget.conv)),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.start,
          spacing: 10,
          runSpacing: 8,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(p, 'folio'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.oscuro(azulPedido), fontFamily: 'monospace')),
                Text('${txt(p, 'fecha')} · ${txt(p, 'ubicacion')}', style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
            Sello('${e.icono} ${e.texto}', e.tono, grande: true),
          ],
        ),
        if (devolucionDePedido(p) case final dev?)
          FranjaDevolucionPedido(
            info: dev,
            enTarjeta: false,
            alTocar: dev.id > 0 ? () => _abrirDevolucionActiva(dev.id) : null,
          ),
        if (aBool(p['eliminacion_pendiente']))
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFEF2F2)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
            ),
            child: Text(
              '🗑️ Eliminación solicitada · falta que la aprueben o la rechacen',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB91C1C))),
            ),
          ),
        Padding(padding: const EdgeInsets.only(top: 10, bottom: 14), child: LineaDePasos(paso: pasoPedidoV2(p), denegado: aBool(p['denegado']))),
        RejillaDatos(datos: [
          (aBool(p['es_traslado']) ? 'Destino' : 'Cliente', txt(p, 'cliente').isEmpty ? '—' : txt(p, 'cliente'), null),
          (aBool(p['es_traslado']) ? 'Solicitó' : 'Vendedor', txt(p, 'vendedor').isEmpty ? '—' : txt(p, 'vendedor'), null),
          ('Total', usd(p['total']), const Color(0xFF15803D)),
          if (mat != null) ('${mat.icono} Costo interno (${mat.material})', usd(p['costo_pop']), mat.color),
          if (txt(p, 'factura').isNotEmpty) ('Factura', txt(p, 'factura'), null),
          if (txt(p, 'chofer').isNotEmpty) ('Chofer', txt(p, 'chofer'), null),
          if (txt(p, 'direccion').isNotEmpty) ('Entrega', txt(p, 'direccion'), null),
        ]),
        if (acciones.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: pal.claro(Color(0xFFFFFBEB)), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFDE68A), width: 1.5)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const MiniEtiqueta('⚡ Te toca a ti'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final a in acciones)
                      FilledButton(
                        onPressed: () => _accion(a),
                        style: FilledButton.styleFrom(
                          backgroundColor: aColor(a['color']) ?? azulPedido,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('${txt(a, 'icono')} ${txt(a, 'label')}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                      ),
                  ],
                ),
              ],
            ),
          )
        else
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10), border: Border.all(color: grisClaro)),
            child: Text(
              offline
                  ? '📡 Sin conexión: estás viendo el detalle guardado. Las acciones se habilitan al recuperar internet.'
                  : '🔒 En este paso no hay nada que te toque hacer${puedeVer ? '' : ' (no tienes permiso para ver el detalle del pedido)'}.',
              style: TextStyle(fontSize: 12.5, color: pal.gris),
            ),
          ),
        if (_id > 0)
          BotonFicha(
            texto: aBool(p['es_traslado']) ? '💬 Comentarios del traslado' : '💬 Comentarios del pedido',
            claro: true,
            color: pal.azulPrimario,
            alTocar: () => abrirComentarios(
              context,
              widget.api,
              tipo: aBool(p['es_traslado']) ? 'traslado' : 'pedido',
              id: _id,
              titulo: '${aBool(p['es_traslado']) ? 'Traslado' : 'Pedido'} ${txt(p, 'folio')}',
            ),
          ),
        SoportesDelPedido(
          soportes: aListaDeMapas(p['soportes']),
          fotos: aMapa(p['fotos']),
          fotosMini: aMapa(p['fotos_mini']),
          entregado: (!esSoloResumenOffline(_datos) || p.containsKey('soportes')) &&
              const {'entregado', 'despachado', 'completed'}.contains(txt(p, 'estado')),
          esComodato: aBool(p['comodato']),
          esPop: aBool(p['pop']),
          esTraslado: aBool(p['es_traslado']),
        ),
        SeccionFicha('🛍️ Productos (${lineas.length})'),
        LineasPedido(lineas: lineas, material: mat),
        if (esSoloResumenOffline(_datos) && aInt(p['items_count']) > lineas.length)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Este pedido tiene ${aInt(p['items_count'])} productos en total; sin conexión solo se muestra el resumen del chat.',
              style: TextStyle(fontSize: 12, color: pal.gris),
            ),
          ),
        _Totales(p: p, lineas: lineas),
        if (txt(p, 'nota').isNotEmpty || txt(p, 'nota_interna').isNotEmpty) ...[
          const SeccionFicha('📝 Observación'),
          if (txt(p, 'nota').isNotEmpty) NotaBloque(texto: txt(p, 'nota')),
          if (txt(p, 'nota_interna').isNotEmpty) NotaBloque(texto: txt(p, 'nota_interna'), interna: true),
        ],
        const SeccionFicha('🕓 Historial'),
        if (historial.isEmpty)
          Text('Sin movimientos todavía.', style: TextStyle(color: pal.gris2, fontSize: 12))
        else
          for (final h in historial) _FilaHistorial(h: h, alVerCarta: txt(h, 'carta').isEmpty ? null : _verCarta),
      ],
    );
  }
}

class SeccionFicha extends StatelessWidget {
  const SeccionFicha(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF334155)), letterSpacing: 0.5)),
    );
  }
}

/// Los datos del pedido en una rejilla gris (`.ped-det-grid`).
class RejillaDatos extends StatelessWidget {
  const RejillaDatos({super.key, required this.datos});

  final List<(String, String, Color?)> datos;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: LayoutBuilder(
        builder: (context, caja) {
          final columnas = caja.maxWidth >= 300 ? 2 : 1;
          final ancho = (caja.maxWidth - 14 * (columnas - 1)) / columnas;
          return Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              for (final d in datos)
                SizedBox(
                  width: d.$1 == 'Entrega' ? caja.maxWidth : ancho,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MiniEtiqueta(d.$1),
                      const SizedBox(height: 2),
                      Text(d.$2, style: TextStyle(fontSize: 13.5, fontWeight: d.$3 == null ? FontWeight.w700 : FontWeight.w900, color: d.$3 ?? pal.tinta)),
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

/// Los productos: la foto (que se abre), el nombre, el precio c/u con lo rebajado y el subtotal. En la cotización
/// (`conMedidas`), también los litros y el peso de cada línea.
class LineasPedido extends StatelessWidget {
  const LineasPedido({super.key, required this.lineas, required this.material, this.conMedidas = false});

  final List<Map<String, dynamic>> lineas;
  final ({String nombre, String icono, Color color, String material})? material;
  final bool conMedidas;

  @override
  Widget build(BuildContext context) {
    if (lineas.isEmpty) {
      return Padding(padding: EdgeInsets.all(12), child: Text('Sin productos', textAlign: TextAlign.center, style: TextStyle(color: pal.gris2)));
    }
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
      child: Column(
        children: [
          for (var i = 0; i < lineas.length; i++) FilaProducto(l: lineas[i], material: material, primera: i == 0, conMedidas: conMedidas),
        ],
      ),
    );
  }
}

/// Una línea de producto, en la ficha y en los pasos del pedido.
class FilaProducto extends StatelessWidget {
  const FilaProducto({super.key, required this.l, this.material, this.primera = false, this.izquierda, this.debajo, this.conPrecio = true, this.conMedidas = false});

  final Map<String, dynamic> l;
  final ({String nombre, String icono, Color color, String material})? material;
  final bool primera;

  /// La marca de apartado o de correcto, en los pasos.
  final Widget? izquierda;

  /// La nota de lo que no cuadra, al verificar.
  final Widget? debajo;
  final bool conPrecio;

  /// Los litros y el peso de la línea, en la línea gris (en la cotización, como el pie de la factura).
  final bool conMedidas;

  @override
  Widget build(BuildContext context) {
    final imagen = urlDelSitio(txt(l, 'imagen'));
    final antes = aNumONulo(l['precio_antes']);
    final precio = aNumONulo(l['precio']);
    final sub = [
      txt(l, 'variante'),
      if (txt(l, 'sku').isNotEmpty) 'Cód. ${txt(l, 'sku')}',
      if (conMedidas && aNum(l['litros']) > 0) '${cantidad(l['litros'])} L',
      if (conMedidas && aNum(l['peso']) > 0) '${cantidad(l['peso'])} Kg',
    ].where((x) => x.isNotEmpty).join(' · ');
    final empaque = txt(l, 'empaque');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: pal.rayaSuave))),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (izquierda != null) ...[izquierda!, const SizedBox(width: 8)],
              GestureDetector(
                onTap: imagen.isEmpty ? null : () => verImagenes(context, [NetworkImage(imagen)], titulo: txt(l, 'producto')),
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                  clipBehavior: Clip.antiAlias,
                  child: imagen.isEmpty
                      ? const Center(child: Text('📦', style: TextStyle(fontSize: 18)))
                      : FotoDeRed(imagen, respaldo: const Center(child: Text('📦', style: TextStyle(fontSize: 18)))),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(txt(l, 'producto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                    if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: [FontFeature.tabularFigures()])),
                    if (conPrecio && precio != null)
                      Text.rich(TextSpan(
                        style: TextStyle(fontSize: 11.5, color: pal.gris),
                        children: [
                          if (antes != null)
                            TextSpan(text: '${usd(antes)} ', style: TextStyle(decoration: TextDecoration.lineThrough, color: pal.gris2)),
                          TextSpan(text: '${usd(precio)} c/u'),
                          if (txt(l, 'descuento').isNotEmpty)
                            TextSpan(text: '  −${txt(l, 'descuento')}', style: TextStyle(color: pal.oscuro(Color(0xFF15803D)), fontWeight: FontWeight.w700)),
                        ],
                      )),
                    if (material != null && l['costo'] != null)
                      Text('costo ${usd(l['costo'])} c/u', style: TextStyle(fontSize: 11.5, color: material!.color)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${cantidad(l['cantidad'])} ${txt(l, 'unidad')}', style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
                  // La caja del producto (26 oct 2026): un chip callado bajo la cantidad, que es lo que manda aquí.
                  if (empaque.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(6)),
                      child: Text(empaque,
                          semanticsLabel: 'Caja de $empaque',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF475569)), fontFeatures: [FontFeature.tabularFigures()])),
                    ),
                  // El total de la línea sin el descuento, tachado, encima del que se cobra (7 nov 2026).
                  if (conPrecio && l['subtotal'] != null && antes != null && antes > aNum(precio))
                    Text(usd(antes * aNum(l['cantidad'])),
                        key: const ValueKey('fila_total_antes'),
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris, decoration: TextDecoration.lineThrough)),
                  if (conPrecio && l['subtotal'] != null)
                    Text(usd(l['subtotal']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                ],
              ),
            ],
          ),
          if (debajo != null) Padding(padding: const EdgeInsets.only(top: 6), child: debajo!),
        ],
      ),
    );
  }
}

/// Subtotal → descuentos → total, y con qué se cerró la negociación (`.ped-tot`).
class _Totales extends StatelessWidget {
  const _Totales({required this.p, required this.lineas});

  final Map<String, dynamic> p;
  final List<Map<String, dynamic>> lineas;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TotalesPedido(r: p, lineas: lineas, material: materialDePedido(p)),
    );
  }
}

/// La cuenta de un pedido (en la ficha y al autorizar): precio de lista, descuentos, subtotal, impuesto, envío, total.
class TotalesPedido extends StatelessWidget {
  const TotalesPedido({super.key, required this.r, required this.lineas, this.material, this.etiquetaTotal = 'Total del pedido', this.conMedidas = false});

  final Map<String, dynamic> r;
  final List<Map<String, dynamic>> lineas;
  final ({String nombre, String icono, Color color, String material})? material;
  final String etiquetaTotal;

  /// «Total litros» y «Total peso» arriba, como el pie de la factura (en la cotización).
  final bool conMedidas;

  @override
  Widget build(BuildContext context) {
    final ahorro = lineas.fold<double>(0, (a, l) => a + aNum(l['ahorro']));
    Widget fila(String a, String b, {bool grande = false, Color? color, bool ahorroVerde = false}) => Container(
          padding: EdgeInsets.fromLTRB(2, grande ? 7 : 3, 2, 3),
          margin: EdgeInsets.only(top: grande ? 4 : 0),
          decoration: BoxDecoration(border: grande ? Border(top: BorderSide(color: pal.borde)) : null),
          child: Row(
            children: [
              Expanded(child: Text(a, style: TextStyle(fontSize: grande ? 15 : 13, fontWeight: grande ? FontWeight.w800 : FontWeight.w400, color: color ?? (grande ? pal.tinta : pal.oscuro(Color(0xFF475569)))))),
              Text(b,
                  style: TextStyle(
                    fontSize: grande ? 15 : 13,
                    fontWeight: grande || ahorroVerde ? FontWeight.w800 : FontWeight.w400,
                    color: pal.oscuro(ahorroVerde ? pal.oscuro(Color(0xFF15803D)) : (color ?? (grande ? pal.tinta : pal.oscuro(Color(0xFF475569))))),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
            ],
          ),
        );
    // La negociación es texto, no un monto. Si es larga (desde el 20 nov 2026 trae los días de crédito, «Crédito ·
    // Divisa · ⚠ sin días de crédito»), la que se parte en dos líneas es ELLA, alineada a la derecha. La etiqueta queda
    // entera: con [fila] se apretaba en una columna de 3 o 4 líneas.
    Widget filaTexto(String a, String b) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 3, 2, 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF475569)))),
              const SizedBox(width: 12),
              Expanded(child: Text(b, textAlign: TextAlign.end, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF475569))))),
            ],
          ),
        );
    final mat = material;
    final negociacion = aMapa(r['negociacion']);
    return Container(
      padding: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Column(
        children: [
          if (mat != null) ...[
            fila('Al cliente', usd(0), grande: true),
            if (r['costo_pop'] != null) fila('${mat.icono} Costo interno (no sale en la factura)', usd(r['costo_pop']), color: mat.color),
          ] else ...[
            if (conMedidas) ...[
              fila('Total litros', aNum(r['litros_total']) > 0 ? '${cantidad(r['litros_total'])} L' : '—'),
              fila('Total peso', aNum(r['peso_total']) > 0 ? '${cantidad(r['peso_total'])} Kg' : '—'),
            ],
            if (ahorro > 0.009) ...[
              fila('Precio de lista', usd(aNum(r['subtotal']) + ahorro)),
              fila('Descuentos por producto', '− ${usd(ahorro)}', ahorroVerde: true),
            ],
            fila('Subtotal', usd(r['subtotal'])),
            if (aNum(r['descuento']) > 0.009)
              fila('Descuento del pedido', '${txt(r, 'descuento_etiqueta').isEmpty ? '' : '${txt(r, 'descuento_etiqueta')} · '}− ${usd(r['descuento'])}', ahorroVerde: true),
            if (aNum(r['impuesto']) > 0.009) fila('Impuesto', usd(r['impuesto'])),
            if (aNum(r['envio']) > 0.009) fila('Envío', usd(r['envio'])),
            fila(etiquetaTotal, usd(r['total']), grande: true),
          ],
          if (txt(negociacion, 'base').isNotEmpty) filaTexto('🤝 Negociación', txt(negociacion, 'base')),
        ],
      ),
    );
  }
}

class NotaBloque extends StatelessWidget {
  const NotaBloque({super.key, required this.texto, this.interna = false});

  final String texto;
  final bool interna;

  @override
  Widget build(BuildContext context) {
    // El borde redondeado tiene que ser de UN color (Flutter no pinta esquinas con lados de colores distintos: en debug
    // es una aserción). La raya de color de la izquierda va dentro, recortada por las mismas esquinas.
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: interna ? pal.claro(Color(0xFFFFFBEB)) : pal.superficie,
            border: Border(left: BorderSide(color: interna ? const Color(0xFFB45309) : const Color(0xFF0F766E), width: 3)),
          ),
          child: _texto(),
        ),
      ),
    );
  }

  Widget _texto() {
    return Text.rich(TextSpan(
        style: TextStyle(fontSize: 13, color: pal.oscuro(Color(0xFF334155))),
        children: [
          if (interna)
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(right: 7),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xFFB45309), borderRadius: BorderRadius.all(Radius.circular(8))),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 7),
                    child: Text('INTERNA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 0.4)),
                  ),
                ),
              ),
            ),
          TextSpan(text: texto),
        ],
      ));
  }
}

class _FilaHistorial extends StatelessWidget {
  const _FilaHistorial({required this.h, this.alVerCarta});

  final Map<String, dynamic> h;

  /// El paso trae la carta de exposición de motivos (autorizado con cliente en mora).
  final VoidCallback? alVerCarta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(txt(h, 'fecha'), style: TextStyle(fontSize: 11.5, color: pal.gris2))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(TextSpan(
                  style: TextStyle(fontSize: 12.5, color: pal.tinta2),
                  children: [
                    TextSpan(text: txt(h, 'label'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: ' · ${txt(h, 'usuario')}'),
                  ],
                )),
                if (txt(h, 'notas').isNotEmpty) NotaCitada(txt(h, 'notas')),
                if (alVerCarta != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      key: const ValueKey('ver_carta_mora'),
                      onPressed: alVerCarta,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        foregroundColor: pal.oscuro(const Color(0xFF9A3412)),
                        side: BorderSide(color: pal.claro(const Color(0xFFFDBA74))),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Ver la carta de exposición de motivos', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
