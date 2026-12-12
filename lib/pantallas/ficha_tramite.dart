import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../api/cache_offline.dart';
import '../config.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/ficha_comun.dart';
import '../ui/galeria_soportes.dart' show esPdf;
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// Abre la ficha completa de una solicitud de pago, un presupuesto o un egreso.
Future<void> abrirFichaTramite(
  BuildContext context,
  Api api, {
  int mensajeId = 0,
  String entidadTipo = '',
  int entidadId = 0,
  VoidCallback? alCambiar,
  Map<String, dynamic>? snapshotInicial,
}) async {
  final cambio = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => FichaTramitePantalla(
      api: api,
      mensajeId: mensajeId,
      entidadTipo: entidadTipo,
      entidadId: entidadId,
      snapshotInicial: snapshotInicial,
    ),
  ));
  if (cambio == true) alCambiar?.call();
}

/// «Ver Ficha Completa» de un trámite (`abrirFichaInfo` de la web, `ajax/ficha_info`): el estado de hoy, los montos, el
/// desglose, los ítems, el comprobante y lo que quien mira puede hacer (`ajax/accion_tramite`).
class FichaTramitePantalla extends StatefulWidget {
  const FichaTramitePantalla({
    super.key,
    required this.api,
    this.mensajeId = 0,
    this.entidadTipo = '',
    this.entidadId = 0,
    this.snapshotInicial,
  });

  final Api api;
  final int mensajeId;
  final String entidadTipo;
  final int entidadId;
  final Map<String, dynamic>? snapshotInicial;

  @override
  State<FichaTramitePantalla> createState() => _FichaTramitePantallaState();
}

class _FichaTramitePantallaState extends State<FichaTramitePantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _cambio = false;
  bool _ocupado = false;

  static const _estados = <String, (String, Tono)>{
    'borrador': ('📝 Borrador', tonoGris),
    'solicitado': ('📩 Solicitud Enviada', tonoAmbar),
    'en_espera': ('⏳ En Espera', tonoCeleste),
    'en_observacion': ('⚠️ En Observación', tonoNaranja),
    'aprobado': ('✓ Aprobado', tonoVerde),
    'rechazado': ('✕ Rechazado', tonoRojo),
    'ejecutado': ('✓ Procesado', tonoVerde),
    'registrado': ('✓ Registrado', tonoVerde),
  };

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    final query = widget.mensajeId > 0
        ? {'mensaje_id': '${widget.mensajeId}'}
        : {'entidad_tipo': widget.entidadTipo, 'entidad_id': '${widget.entidadId}'};
    if (_d == null) {
      final cache = await widget.api.leerCache('/ajax/ficha_info', query: query);
      if (cache != null && mounted && _d == null) {
        setState(() => _d = cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/ajax/ficha_info', query: query));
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
    return {
      'ok': true,
      '_offline': true,
      '_solo_resumen': true,
      'mensaje_id': widget.mensajeId,
      'entidad_tipo': widget.entidadTipo,
      'entidad_id': widget.entidadId,
      'snapshot': s,
      'detalles_completos': s,
      'acciones_disponibles': const <Map<String, dynamic>>[],
    };
  }

  Future<void> _accion(Map<String, dynamic> a) async {
    final clave = txt(a, 'clave');
    if (a['es_enlace'] == true) {
      await abrirEnlace(context, urlDelSitio(txt(a, 'url')));
      return;
    }
    String nota = '';
    if (aBool(a['requiere_nota'])) {
      final escrita = await _pedirNota(clave == 'rechazar' ? 'Motivo del rechazo (obligatorio)' : 'Observación / corrección requerida', txt(a, 'label'));
      if (escrita == null || !mounted) return;
      nota = escrita;
    } else {
      final si = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(txt(a, 'label')),
          content: Text(txt(a, 'confirm_msg').isEmpty ? '¿Seguro?' : txt(a, 'confirm_msg')),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Sí')),
          ],
        ),
      );
      if (si != true || !mounted) return;
    }
    setState(() => _ocupado = true);
    try {
      final d = _d!;
      final r = exigirExito(await widget.api.post('/ajax/accion_tramite', {
        'mensaje_id': '${aInt(d['mensaje_id']) > 0 ? aInt(d['mensaje_id']) : widget.mensajeId}',
        'entidad_id': '${aInt(d['entidad_id'])}',
        'accion': clave,
        'nota': nota,
      }));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'mensaje').isEmpty ? 'Listo.' : txt(r, 'mensaje'));
      _cambio = true;
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _ocupado = false);
  }

  /// Un comprobante que no es foto (un PDF): se baja con el token y se abre con la app del teléfono que lo lea.
  Future<void> _abrirDocumento(String url, String nombre) async {
    final mensajero = ScaffoldMessenger.of(context);
    try {
      final carpeta = await getTemporaryDirectory();
      final limpio = nombre.replaceAll(RegExp(r'[^\w.\- ]'), '_').trim();
      final f = await widget.api.descargar(url, File('${carpeta.path}/${limpio.isEmpty ? 'comprobante' : limpio}'));
      final r = await OpenFilex.open(f.path);
      if (r.type == ResultType.noAppToOpen) {
        mensajero.showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra este tipo de archivo.')));
      }
    } on ApiError catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: no se pudo bajar.' : e.mensaje)));
    }
  }

  Future<String?> _pedirNota(String etiqueta, String titulo) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, ponerEstado) => AlertDialog(
          title: Text(titulo),
          content: TextField(
            controller: c,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => ponerEstado(() {}),
            decoration: InputDecoration(labelText: etiqueta, border: const OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancelar')),
            FilledButton(onPressed: c.text.trim().isEmpty ? null : () => Navigator.of(d).pop(c.text.trim()), child: const Text('Enviar')),
          ],
        ),
      ),
    ).whenComplete(c.dispose);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_cambio);
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(title: Text(_titulo())),
        body: _d == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : RefreshIndicator(onRefresh: _cargar, child: _cuerpo(_d!)),
      ),
    );
  }

  String _titulo() {
    final t = txt(_d ?? const {}, 'entidad_tipo').isEmpty ? widget.entidadTipo : txt(_d!, 'entidad_tipo');
    return switch (t) {
      'solicitud_pago' => 'Solicitud de pago',
      'presupuesto' => 'Presupuesto',
      _ => 'Egreso',
    };
  }

  Widget _cuerpo(Map<String, dynamic> data) {
    final s = aMapa(data['snapshot']);
    final dc = data['detalles_completos'] is Map<String, dynamic> ? data['detalles_completos'] as Map<String, dynamic> : s;
    String de(List<String> claves) {
      for (final k in claves) {
        final v = txt(dc, k).isNotEmpty ? txt(dc, k) : txt(s, k);
        if (v.isNotEmpty) return v;
      }
      return '';
    }

    final estado = (txt(data, 'estado_vivo').isEmpty ? (txt(s, 'estado').isEmpty ? 'registrado' : txt(s, 'estado')) : txt(data, 'estado_vivo')).toLowerCase();
    final e = _estados[estado] ?? _estados['registrado']!;
    final tasa = aNum(data['tasa_bcv']) > 0 ? aNum(data['tasa_bcv']) : (aNum(dc['tasa']) > 0 ? aNum(dc['tasa']) : aNum(s['tasa']));
    var usdV = aNum(dc['monto_usd']) > 0 ? aNum(dc['monto_usd']) : (aNum(s['monto_usd']) > 0 ? aNum(s['monto_usd']) : aNum(dc['total_usd']));
    var bsV = aNum(data['total_bs']) > 0 ? aNum(data['total_bs']) : (aNum(dc['total_bs']) > 0 ? aNum(dc['total_bs']) : aNum(s['total_bs']));
    if (bsV <= 0 && usdV > 0 && tasa > 0) bsV = usdV * tasa;
    if (usdV <= 0 && bsV > 0 && tasa > 0) usdV = bsV / tasa;
    final tipo = txt(data, 'entidad_tipo');
    final prefijo = tipo == 'solicitud_pago' ? 'SOL' : (tipo == 'presupuesto' ? 'PRE' : 'EGR');
    final folio = '#$prefijo-${'${aInt(data['entidad_id']) > 0 ? aInt(data['entidad_id']) : aInt(s['gasto_id'])}'.padLeft(4, '0')}';
    final titulo = de(const ['descripcion', 'titulo']);
    final usuario = de(const ['usuario_nombre_completo', 'usuario_username', 'usuario_nombre', 'usuario']);
    final fechaCruda = de(const ['fecha']);
    final fecha = fechaCruda.contains('-') ? fechaCruda.split('-').reversed.join('/') : fechaCruda;
    final proveedor = de(const ['proveedor', 'proveedor_nombre']);
    final nota = de(const ['nota_observacion', 'motivo_rechazo']);
    final rechazado = estado == 'rechazado';
    final adjunto = aMapa(data['adjunto']);
    final rutaAdjunto = txt(adjunto, 'ruta_relativa').isNotEmpty ? txt(adjunto, 'ruta_relativa') : txt(s, 'adjunto_ruta');
    final nombreAdjunto = txt(adjunto, 'nombre_original').isNotEmpty ? txt(adjunto, 'nombre_original') : txt(s, 'adjunto_nombre');
    final soportes = <({String url, String etiqueta, String nombre, bool esChat, bool pdf})>[];
    final vistos = <String>{};
    void agregarSoporte(String raw, String etiqueta, {String nombre = '', bool pdf = false}) {
      final r = raw.trim();
      if (r.isEmpty) return;
      final limpia = r.startsWith('/') ? r.substring(1) : r;
      final esChat = limpia.startsWith('uploads/chat/');
      // Nunca la ruta de `uploads/chat` a pelo: es pública y se salta el control de quién es del chat. `archivo` lo valida.
      final url = esChat ? '$apiBase/archivo?ruta=${Uri.encodeQueryComponent(limpia)}' : urlDelSitio(r);
      if (url.isEmpty || !vistos.add(url)) return;
      final nom = nombre.trim().isNotEmpty ? nombre.trim() : limpia.split('/').last;
      soportes.add((url: url, etiqueta: etiqueta, nombre: nom, esChat: esChat, pdf: pdf || esPdf(r)));
    }

    final sDetalle = aListaDeMapas(s['soportes_detalle']);
    final sUrls = s['soportes'] is List ? (s['soportes'] as List).map(aTexto).where((u) => u.isNotEmpty).toList() : const <String>[];
    for (var i = 0; i < sDetalle.length; i++) {
      final sp = sDetalle[i];
      final et = txt(sp, 'etiqueta').isNotEmpty ? txt(sp, 'etiqueta') : (i == 0 ? 'Pago / referencia' : (i == 1 ? 'Factura' : 'Soporte ${i + 1}'));
      agregarSoporte(txt(sp, 'url'), et, nombre: i == 0 ? nombreAdjunto : '', pdf: aBool(sp['pdf']));
    }
    for (var i = 0; i < sUrls.length; i++) {
      agregarSoporte(sUrls[i], i == 0 ? 'Pago / referencia' : (i == 1 ? 'Factura' : 'Soporte ${i + 1}'), nombre: i == 0 ? nombreAdjunto : '');
    }
    if (rutaAdjunto.isNotEmpty) agregarSoporte(rutaAdjunto, 'Pago / referencia', nombre: nombreAdjunto);
    if (txt(s, 'comprobante_egreso').isNotEmpty) agregarSoporte(txt(s, 'comprobante_egreso'), 'Pago / referencia');
    if (txt(s, 'comprobante').isNotEmpty) agregarSoporte(txt(s, 'comprobante'), 'Pago / referencia');
    if (txt(s, 'soporte_factura').isNotEmpty) agregarSoporte(txt(s, 'soporte_factura'), 'Factura');

    final fotosSoportes = <ImageProvider>[];
    final indiceFotoSoporte = <int, int>{};
    for (var i = 0; i < soportes.length; i++) {
      if (!soportes[i].pdf) {
        indiceFotoSoporte[i] = fotosSoportes.length;
        fotosSoportes.add(NetworkImage(soportes[i].url, headers: soportes[i].esChat ? widget.api.cabeceras : null));
      }
    }
    final offline = esRespuestaOffline(data);
    final items = aListaDeMapas(dc['items']);
    final acciones = offline ? const <Map<String, dynamic>>[] : aListaDeMapas(data['acciones_disponibles']);
    final urlVer = txt(data, 'url_ver');

    Widget caja(Widget hijo, {Color? fondo, Color? borde_}) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: pal.claro(fondo ?? pal.superficie), borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.claro(borde_ ?? pal.borde), width: 1.5)),
          child: hijo,
        );
    Widget dato(String etiqueta, String valor, {Color? color, bool mono = false}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MiniEtiqueta(etiqueta),
            const SizedBox(height: 3),
            Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: color ?? pal.tinta, fontFamily: mono ? 'monospace' : null)),
          ],
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        if (offline)
          BannerDatosOffline(
            guardadoEn: fechaRespuestaOffline(data),
            soloResumen: esSoloResumenOffline(data),
            alReintentar: _cargar,
          ),
        caja(Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('📑 $folio', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF0284C7)), fontFamily: 'monospace'))),
                Sello(e.$1.toUpperCase(), e.$2),
              ],
            ),
            const SizedBox(height: 6),
            Text(titulo.isEmpty ? 'Trámite ERP' : titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.35)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text('📅 ${fecha.isEmpty ? '-' : fecha}', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                Text('👤 ${usuario.isEmpty ? 'Usuario' : usuario}', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w600)),
                if (proveedor.isNotEmpty) Text('🏢 $proveedor', style: TextStyle(fontSize: 12, color: pal.gris, fontWeight: FontWeight.w700)),
              ],
            ),
          ],
        )),
        if (nota.isNotEmpty)
          caja(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rechazado ? '✕ SOLICITUD RECHAZADA' : '⚠️ MOTIVO / OBSERVACIÓN REGISTRADA',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: rechazado ? pal.oscuro(Color(0xFFB91C1C)) : pal.oscuro(Color(0xFFC2410C)))),
                const SizedBox(height: 4),
                Text(nota, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: rechazado ? pal.oscuro(Color(0xFF991B1B)) : pal.oscuro(Color(0xFF9A3412)))),
              ],
            ),
            fondo: rechazado ? const Color(0xFFFEF2F2) : const Color(0xFFFFF7ED),
            borde_: rechazado ? const Color(0xFFFCA5A5) : const Color(0xFFFDBA74),
          ),
        caja(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('💵 MONTO REGISTRADO', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF15803D))))),
                  if (tasa > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(6), border: Border.all(color: pal.claro(Color(0xFFBAE6FD)))),
                      child: Text('Tasa: ${formatoMonto(tasa)} Bs/\$', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF0369A1)), fontFamily: 'monospace')),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (bsV > 0) Text('Bs. ${formatoMonto(bsV)}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: pal.oscuro(Color(0xFF14532D)))),
                  if (usdV > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: pal.claro(Color(0xFFD1FAE5)), borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.claro(Color(0xFFA7F3D0)))),
                      child: Text('\$ ${formatoMonto(usdV)} USD', style: TextStyle(fontSize: bsV > 0 ? 14 : 22, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF047857)))),
                    ),
                ],
              ),
            ],
          ),
          fondo: const Color(0xFFF0FDF4),
          borde_: const Color(0xFF86EFAC),
        ),
        caja(LayoutBuilder(
          builder: (context, cajaAncho) {
            final medio = (cajaAncho.maxWidth - 12) / 2;
            final forma = de(const ['forma_pago']).replaceFirst('_', ' ').toUpperCase();
            final cuenta = de(const ['cuenta_nombre']);
            final referencia = de(const ['referencia']);
            final observacion = de(const ['observacion']);
            final esEgreso = tipo != 'solicitud_pago' && tipo != 'presupuesto';
            final tipoRetiroLabel = de(const ['tipo_retiro_label', 'tipo_retiro']);
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(width: medio, child: dato(esEgreso ? 'Origen' : 'Categoría', de(const ['categoria_nombre']).isEmpty ? 'General' : de(const ['categoria_nombre']))),
                SizedBox(width: medio, child: dato('Forma de pago', forma.isEmpty ? '—' : forma)),
                if (esEgreso && tipoRetiroLabel.isNotEmpty) SizedBox(width: medio, child: dato('Tipo de retiro', tipoRetiroLabel)),
                if (proveedor.isNotEmpty) SizedBox(width: medio, child: dato('Proveedor', proveedor)),
                if (cuenta.isNotEmpty) SizedBox(width: proveedor.isEmpty ? cajaAncho.maxWidth : medio, child: dato('Banco / Cuenta', cuenta, color: const Color(0xFF0369A1))),
                if (referencia.isNotEmpty) SizedBox(width: cajaAncho.maxWidth, child: dato('Referencia / N° operación', referencia, color: const Color(0xFFB45309), mono: true)),
                if (observacion.isNotEmpty) SizedBox(width: cajaAncho.maxWidth, child: dato('Observación', observacion, color: const Color(0xFF334155))),
              ],
            );
          },
        )),
        if (items.isNotEmpty)
          caja(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MiniEtiqueta('📦 Ítems del presupuesto (${items.length})'),
              const SizedBox(height: 8),
              for (var i = 0; i < items.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(txt(items[i], 'descripcion').isEmpty ? 'Ítem ${i + 1}' : txt(items[i], 'descripcion'),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                            Text(
                              'Cant: ${cantidad(items[i]['cantidad'] ?? 1)}${aNum(items[i]['precio_unitario']) > 0 ? ' • ${usd(items[i]['precio_unitario'])} c/u' : ''}',
                              style: TextStyle(fontSize: 11, color: pal.gris),
                            ),
                          ],
                        ),
                      ),
                      Text(usd(items[i]['precio_total']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF047857)))),
                    ],
                  ),
                ),
            ],
          )),
        if (soportes.isNotEmpty)
          caja(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MiniEtiqueta(soportes.length > 1 ? '📎 Soportes adjuntos (${soportes.length})' : '📎 Comprobante adjunto'),
              for (var i = 0; i < soportes.length; i++) ...[
                const SizedBox(height: 8),
                if (soportes.length > 1 || soportes[i].etiqueta.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(soportes[i].etiqueta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2)),
                  ),
                if (!soportes[i].pdf)
                  GestureDetector(
                    onTap: () => verImagenes(context, fotosSoportes, inicial: indiceFotoSoporte[i] ?? 0, titulo: soportes[i].nombre.isEmpty ? soportes[i].etiqueta : soportes[i].nombre),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: FotoDeRed(soportes[i].url, alto: 200, ancho: double.infinity, cabeceras: soportes[i].esChat ? widget.api.cabeceras : null),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: () => soportes[i].esChat ? _abrirDocumento(soportes[i].url, soportes[i].nombre) : abrirEnlace(context, soportes[i].url),
                    icon: const Icon(Icons.description_outlined),
                    label: Text(soportes[i].nombre.isEmpty ? 'Abrir ${soportes[i].etiqueta}' : soportes[i].nombre, overflow: TextOverflow.ellipsis),
                  ),
              ],
            ],
          )),
        if (acciones.isNotEmpty)
          caja(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const MiniEtiqueta('⚡ Acciones'),
                const SizedBox(height: 8),
                for (final a in acciones)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          onPressed: _ocupado || aBool(a['deshabilitado']) ? null : () => _accion(a),
                          style: FilledButton.styleFrom(
                            backgroundColor: aColor(a['color']) ?? pal.azulPrimario,
                            minimumSize: const Size.fromHeight(46),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('${txt(a, 'icono')} ${txt(a, 'label')}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                        if (aBool(a['deshabilitado']) && txt(a, 'tooltip').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(txt(a, 'tooltip'), style: TextStyle(fontSize: 11.5, color: pal.gris)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            fondo: const Color(0xFFFFFBEB),
            borde_: const Color(0xFFFDE68A),
          )
        else if (!offline && const ['solicitado', 'en_espera', 'en_observacion'].contains(estado))
          caja(Text('🔒 Este trámite sigue abierto. Solo los usuarios con permisos de aprobación pueden actuar sobre él.',
              style: TextStyle(fontSize: 12.5, color: pal.gris))),
        if (urlVer.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => abrirEnlace(context, urlDelSitio(urlVer)),
            icon: const Icon(Icons.open_in_new_rounded),
            label: Text(tipo == 'solicitud_pago' ? 'Ver en Solicitudes de pago' : (tipo == 'presupuesto' ? 'Ver en Presupuestos' : 'Ver en el módulo de Gastos')),
          ),
      ],
    );
  }
}
