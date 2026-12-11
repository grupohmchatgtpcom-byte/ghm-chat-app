import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';

const fcTabular = [FontFeature.tabularFigures()];

/// Paleta semántica estilo Apple iOS (HIG + Liquid Glass) para el módulo Flujo de caja.
/// Contraste >= 4.5:1 en textos y adaptación automática a modo claro y nocturno.
class FcPaleta {
  const FcPaleta({
    required this.oscuro,
    required this.bg,
    required this.card,
    required this.card2,
    required this.fill,
    required this.fill2,
    required this.label,
    required this.label2,
    required this.label3,
    required this.sep,
    required this.glass,
    required this.glassBorder,
    required this.tint,
    required this.tintSoft,
    required this.green,
    required this.greenInk,
    required this.greenSoft,
    required this.orange,
    required this.orangeInk,
    required this.orangeSoft,
    required this.red,
    required this.redInk,
    required this.redSoft,
  });

  final bool oscuro;
  final Color bg;
  final Color card;
  final Color card2;
  final Color fill;
  final Color fill2;
  final Color label;
  final Color label2;
  final Color label3;
  final Color sep;
  final Color glass;
  final Color glassBorder;
  final Color tint;
  final Color tintSoft;
  final Color green;
  final Color greenInk;
  final Color greenSoft;
  final Color orange;
  final Color orangeInk;
  final Color orangeSoft;
  final Color red;
  final Color redInk;
  final Color redSoft;

  static const claro = FcPaleta(
    oscuro: false,
    bg: Color(0xFFF2F2F7),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFF2F2F7),
    fill: Color(0x1F787880),
    fill2: Color(0x33787880),
    label: Color(0xFF000000),
    label2: Color(0xB83C3C43),
    label3: Color(0x803C3C43),
    sep: Color(0x293C3C43),
    glass: Color(0xCCF9F9FB),
    glassBorder: Color(0x1F3C3C43),
    tint: Color(0xFF007AFF),
    tintSoft: Color(0x1F007AFF),
    green: Color(0xFF34C759),
    greenInk: Color(0xFF157A31),
    greenSoft: Color(0x2434C759),
    orange: Color(0xFFFF9500),
    orangeInk: Color(0xFF9A4D00),
    orangeSoft: Color(0x26FF9500),
    red: Color(0xFFFF3B30),
    redInk: Color(0xFFC02119),
    redSoft: Color(0x21FF3B30),
  );

  static const noche = FcPaleta(
    oscuro: true,
    bg: Color(0xFF000000),
    card: Color(0xFF1C1C1E),
    card2: Color(0xFF2C2C2E),
    fill: Color(0x3D787880),
    fill2: Color(0x5C787880),
    label: Color(0xFFFFFFFF),
    label2: Color(0xBFEBEBF5),
    label3: Color(0x8CEBEBF5),
    sep: Color(0x8C545458),
    glass: Color(0xCC1C1C1E),
    glassBorder: Color(0x24FFFFFF),
    tint: Color(0xFF0A84FF),
    tintSoft: Color(0x330A84FF),
    green: Color(0xFF30D158),
    greenInk: Color(0xFF4ADE80),
    greenSoft: Color(0x2E30D158),
    orange: Color(0xFFFF9F0A),
    orangeInk: Color(0xFFFBBF24),
    orangeSoft: Color(0x33FF9F0A),
    red: Color(0xFFFF453A),
    redInk: Color(0xFFF87171),
    redSoft: Color(0x33FF453A),
  );

  static FcPaleta of(BuildContext context) {
    final esOscuro = Apariencia.instancia.nocturno || Theme.of(context).brightness == Brightness.dark;
    return esOscuro ? noche : claro;
  }
}

/// Barra flotante translúcida estilo Liquid Glass (solo para barras funcionales, nunca sobre contenido).
/// En modo alto contraste cae automáticamente a superficie opaca.
class FcBarraCristal extends StatelessWidget {
  const FcBarraCristal({
    super.key,
    required this.child,
    this.bordeSuperior = false,
    this.bordeInferior = false,
    this.radio = 0,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final bool bordeSuperior;
  final bool bordeInferior;
  final double radio;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final altoContraste = MediaQuery.maybeHighContrastOf(context) ?? false;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: altoContraste ? p.card : p.glass,
        borderRadius: radio > 0 ? BorderRadius.circular(radio) : null,
        border: radio > 0
            ? Border.all(color: p.glassBorder, width: 0.75)
            : Border(
                top: bordeSuperior ? BorderSide(color: p.glassBorder, width: 0.75) : BorderSide.none,
                bottom: bordeInferior ? BorderSide(color: p.glassBorder, width: 0.75) : BorderSide.none,
              ),
      ),
      child: child,
    );
    if (altoContraste) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: box,
      ),
    );
  }
}

/// Contenedor opaco iOS Inset Grouped para tarjetas y listas de contenido.
class FcGrupo extends StatelessWidget {
  const FcGrupo({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radio = 20,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radio;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: p.sep.withValues(alpha: p.oscuro ? 0.5 : 0.35), width: 0.75),
      ),
      child: child,
    );
  }
}

/// Respuesta táctil sutil (escala 0.97) respetando `disableAnimations`.
class FcToque extends StatefulWidget {
  const FcToque({
    super.key,
    required this.child,
    required this.alTocar,
    this.habilitado = true,
  });

  final Widget child;
  final VoidCallback? alTocar;
  final bool habilitado;

  @override
  State<FcToque> createState() => _FcToqueState();
}

class _FcToqueState extends State<FcToque> {
  bool _presionado = false;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final activo = widget.habilitado && widget.alTocar != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: activo ? widget.alTocar : null,
      onTapDown: activo ? (_) => setState(() => _presionado = true) : null,
      onTapUp: activo ? (_) => setState(() => _presionado = false) : null,
      onTapCancel: activo ? () => setState(() => _presionado = false) : null,
      child: AnimatedScale(
        scale: _presionado && !quieto ? 0.97 : 1.0,
        duration: quieto ? Duration.zero : const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// Control segmentado estilo iOS con segmentos de igual ancho (máximo 5 en teléfono).
class FcControlSegmentado<T> extends StatelessWidget {
  const FcControlSegmentado({
    super.key,
    required this.opciones,
    required this.valor,
    required this.alCambiar,
    this.alto = 38,
    this.tamanoLetra = 13,
  });

  final List<({T valor, String etiqueta, int badge})> opciones;
  final T valor;
  final ValueChanged<T> alCambiar;
  final double alto;
  final double tamanoLetra;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final op in opciones)
            Expanded(
              child: Semantics(
                button: true,
                selected: op.valor == valor,
                label: op.etiqueta,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => alCambiar(op.valor),
                  child: AnimatedContainer(
                    duration: quieto ? Duration.zero : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    constraints: BoxConstraints(minHeight: alto),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    decoration: BoxDecoration(
                      color: op.valor == valor ? p.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(9.5),
                      boxShadow: op.valor == valor && !p.oscuro
                          ? const [
                              BoxShadow(color: Color(0x18000000), blurRadius: 4, offset: Offset(0, 1)),
                            ]
                          : null,
                    ),
                    child: Center(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              op.etiqueta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: tamanoLetra,
                                fontWeight: op.valor == valor ? FontWeight.w700 : FontWeight.w600,
                                color: op.valor == valor ? p.label : p.label2,
                              ),
                            ),
                          ),
                          if (op.badge > 0) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: p.orange,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${op.badge}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  fontFeatures: fcTabular,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Formateadores de moneda, fechas y cálculo de comisión ──

String fcNumero(num v, [int dec = 2]) {
  final neg = v < 0;
  final fijo = v.abs().toStringAsFixed(dec);
  final partes = fijo.split('.');
  final ent = partes[0];
  final buf = StringBuffer();
  for (var i = 0; i < ent.length; i++) {
    if (i > 0 && (ent.length - i) % 3 == 0) buf.write('.');
    buf.write(ent[i]);
  }
  final out = dec > 0 ? '${buf.toString()},${partes[1]}' : buf.toString();
  return neg ? '-$out' : out;
}

String fcUsd(num v, {bool conSigno = false, int dec = 2}) {
  final n = v.toDouble();
  final s = conSigno ? (n > 0.004 ? '+' : (n < -0.004 ? '−' : '')) : (n < -0.004 ? '−' : '');
  return '$s\$${fcNumero(n.abs(), dec)}';
}

String fcBs(num v, {bool conSigno = false, int dec = 2}) {
  final n = v.toDouble();
  final s = conSigno ? (n > 0.004 ? '+' : (n < -0.004 ? '−' : '')) : (n < -0.004 ? '−' : '');
  return '${s}Bs ${fcNumero(n.abs(), dec)}';
}

double fcParseMonto(String raw) {
  var s = raw.trim().replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty) return 0;
  if (s.contains(',') && s.contains('.')) {
    if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else {
      s = s.replaceAll(',', '');
    }
  } else if (s.contains(',')) {
    s = s.replaceAll(',', '.');
  }
  return double.tryParse(s) ?? 0;
}

/// Misma fórmula exacta que `GastosUtil::calcularComision` (0,3% mínimo Bs 2,00).
double fcComisionBancaria(double montoBs) {
  if (montoBs <= 0) return 0;
  return math.max((montoBs * 0.003 * 100).roundToDouble() / 100, 2.00);
}

String fcFechaCorta(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd.trim());
  if (m == null) return ymd;
  return '${m.group(3)}/${m.group(2)}/${m.group(1)}';
}

String fcDiaMes(String ymd) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd.trim());
  if (m == null) return ymd;
  return '${m.group(3)}/${m.group(2)}';
}

String fcIsoFecha(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime fcParseFecha(String ymd, [DateTime? fallback]) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(ymd.trim());
  if (m == null) return fallback ?? DateTime.now();
  return DateTime(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

// ── Resolución de URLs de soportes y PDFs (públicas vs autenticadas con Bearer) ──

({String url, bool requiereToken}) fcResolverUrlArchivo(String rawUrl) {
  final r = rawUrl.trim();
  if (r.isEmpty) return (url: '', requiereToken: false);

  String? path;
  if (r.startsWith('/')) {
    path = r;
  } else if (r.startsWith('http://') || r.startsWith('https://')) {
    final uri = Uri.tryParse(r);
    final srv = Uri.tryParse(servidor);
    if (uri != null && srv != null && uri.host.toLowerCase() == srv.host.toLowerCase()) {
      path = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
    }
  }

  if (path != null) {
    if (path.startsWith('/api/chat/v1/')) {
      return (url: '$servidor$path', requiereToken: true);
    }
    if (path.startsWith('/gastos/cierre-dia/') || path.startsWith('/gastos/cierre-cobros-efectivo/')) {
      return (url: '$apiBase$path', requiereToken: true);
    }
    if (path.startsWith('/chat/mi-panel/ubicaciones-usuarios/foto/')) {
      return (url: '$apiBase${path.substring(5)}', requiereToken: true);
    }
  }

  final resuelta = r.startsWith('http://') || r.startsWith('https://') ? r : urlDelSitio(r);
  return (url: resuelta, requiereToken: resuelta.startsWith(apiBase));
}

ImageProvider fcProveedorImagen(Api api, String rawUrl) {
  final res = fcResolverUrlArchivo(rawUrl);
  if (res.requiereToken) {
    return NetworkImage(res.url, headers: api.cabeceras);
  }
  return NetworkImage(res.url);
}

Future<void> fcAbrirPdfOSoporte(
  BuildContext context,
  Api api,
  String rawUrl, {
  String nombreSugerido = 'soporte.pdf',
}) async {
  final res = fcResolverUrlArchivo(rawUrl);
  if (res.url.isEmpty) return;
  if (!res.requiereToken) {
    await abrirEnlace(context, res.url);
    return;
  }
  final mensajero = ScaffoldMessenger.maybeOf(context);
  try {
    final dir = await getTemporaryDirectory();
    final limpio = nombreSugerido.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final f = await api.descargar(res.url, File('${dir.path}/$limpio'));
    final r = await OpenFilex.open(f.path, type: 'application/pdf');
    if (r.type == ResultType.noAppToOpen) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No hay en el teléfono una app que abra PDF.')));
    } else if (r.type != ResultType.done) {
      mensajero
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(r.message.isEmpty ? 'No se pudo abrir el archivo.' : r.message)));
    }
  } on ApiError catch (e) {
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.sinRed ? '${e.avisoCorto}: el archivo no se pudo bajar.' : e.mensaje)));
  } catch (_) {
    mensajero
      ?..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('No se pudo abrir el documento.')));
  }
}

/// Visor de galería a pantalla completa con zoom táctil (soporta imágenes públicas y con Bearer token).
Future<void> fcAbrirVisorGaleria(
  BuildContext context,
  Api api,
  List<String> urls, {
  int inicial = 0,
  List<String>? etiquetas,
}) {
  if (urls.isEmpty) return Future.value();
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _FcVisorGaleriaPantalla(
        api: api,
        urls: urls,
        inicial: inicial.clamp(0, urls.length - 1),
        etiquetas: etiquetas,
      ),
    ),
  );
}

class _FcVisorGaleriaPantalla extends StatefulWidget {
  const _FcVisorGaleriaPantalla({
    required this.api,
    required this.urls,
    required this.inicial,
    this.etiquetas,
  });

  final Api api;
  final List<String> urls;
  final int inicial;
  final List<String>? etiquetas;

  @override
  State<_FcVisorGaleriaPantalla> createState() => _FcVisorGaleriaPantallaState();
}

class _FcVisorGaleriaPantallaState extends State<_FcVisorGaleriaPantalla> {
  late final PageController _ctrl = PageController(initialPage: widget.inicial);
  late int _idx = widget.inicial;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final etiqueta = (widget.etiquetas != null && _idx < widget.etiquetas!.length) ? widget.etiquetas![_idx] : '';
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _ctrl,
            itemCount: widget.urls.length,
            onPageChanged: (i) => setState(() => _idx = i),
            itemBuilder: (context, i) => InteractiveViewer(
              minScale: 0.9,
              maxScale: 4.5,
              child: Center(
                child: Image(
                  image: fcProveedorImagen(widget.api, widget.urls[i]),
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, prog) => prog == null
                      ? child
                      : const Center(child: CircularProgressIndicator(color: Colors.white70)),
                  errorBuilder: (_, __, ___) => const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.broken_image_outlined, color: Colors.white54, size: 42),
                        SizedBox(height: 8),
                        Text('No se pudo cargar la imagen', style: TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  if (widget.urls.length > 1 || etiqueta.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xAA000000),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        etiqueta.isNotEmpty
                            ? (widget.urls.length > 1 ? '${_idx + 1} / ${widget.urls.length} · $etiqueta' : etiqueta)
                            : '${_idx + 1} / ${widget.urls.length}',
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: fcTabular),
                      ),
                    ),
                  const Spacer(),
                  Semantics(
                    button: true,
                    label: 'Cerrar visor',
                    child: InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(22),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          color: Color(0xAA1C1C1E),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                      ),
                    ),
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

// ── Tarjeta de entrada en Mi panel (`db_flujo_caja`) ──

class ResumenFlujoHoy {
  const ResumenFlujoHoy({
    required this.movsHoy,
    required this.netoUsd,
    required this.porAprobar,
    required this.cerradoHoy,
  });

  final int movsHoy;
  final double? netoUsd;
  final int porAprobar;
  final bool cerradoHoy;
}

Future<ResumenFlujoHoy?> pedirResumenFlujoCaja(Api api) async {
  try {
    final r = exigirExito(await api.get('/mi-panel/flujo-caja/resumen'));
    return ResumenFlujoHoy(
      movsHoy: aInt(r['movs_hoy']),
      netoUsd: aNumONulo(r['neto_usd']),
      porAprobar: aInt(r['por_aprobar']),
      cerradoHoy: aBool(r['cerrado_hoy']),
    );
  } on ApiError {
    return null;
  }
}

/// Tarjeta «Flujo de caja» de Mi panel, gemela de `db_flujo_caja` en la web:
/// carga `/mi-panel/flujo-caja/resumen` sin demorar el panel y nunca inventa un 0 sin señal.
class BotonFlujoCajaPanel extends StatefulWidget {
  const BotonFlujoCajaPanel({
    super.key,
    required this.api,
    required this.vez,
    required this.alTocar,
  });

  final Api api;
  final Object vez;
  final VoidCallback alTocar;

  @override
  State<BotonFlujoCajaPanel> createState() => _BotonFlujoCajaPanelState();
}

class _BotonFlujoCajaPanelState extends State<BotonFlujoCajaPanel> {
  ResumenFlujoHoy? _res;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant BotonFlujoCajaPanel old) {
    super.didUpdateWidget(old);
    if (old.vez != widget.vez) _cargar();
  }

  Future<void> _cargar() async {
    final r = await pedirResumenFlujoCaja(widget.api);
    if (mounted && r != null) {
      setState(() => _res = r);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _res;
    final p = FcPaleta.of(context);
    final tieneNeto = r?.netoUsd != null;
    final cifra = r == null
        ? null
        : (tieneNeto ? fcUsd(r.netoUsd!.round(), conSigno: true, dec: 0) : '${r.movsHoy}');

    String sub = 'Saldos y movimientos';
    Color subColor = pal.gris;
    if (r != null) {
      final base = r.movsHoy == 1 ? '1 mov hoy' : '${r.movsHoy} movs hoy';
      if (r.cerradoHoy) {
        sub = '$base · cerrado';
        subColor = p.greenInk;
      } else if (r.porAprobar > 0) {
        sub = '$base · ${r.porAprobar} por aprobar';
        subColor = p.orangeInk;
      } else {
        sub = base;
        if (tieneNeto && r.netoUsd! > 0.004) {
          subColor = p.greenInk;
        } else if (tieneNeto && r.netoUsd! < -0.004) {
          subColor = p.redInk;
        }
      }
    }

    return Semantics(
      button: true,
      label: 'Flujo de caja${cifra != null ? ', neto hoy $cifra' : ''}, $sub',
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: const ValueKey('boton_flujo_caja_panel'),
          borderRadius: BorderRadius.circular(18),
          onTap: widget.alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 118),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: pal.claro(const Color(0xFFE7E9EC))),
              boxShadow: const [BoxShadow(color: Color(0x0D11111A), blurRadius: 2, offset: Offset(0, 1))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pal.claro(const Color(0xFFDBEAFE)),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(Icons.account_balance_wallet_rounded, size: 22, color: p.tint),
                    ),
                    const Spacer(),
                    if (cifra != null)
                      Flexible(
                        child: Text(
                          cifra,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: pal.tinta,
                            fontFeatures: fcTabular,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Flujo de caja',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
                ),
                const SizedBox(height: 4),
                Text(
                  sub,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: subColor, fontFeatures: fcTabular),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
