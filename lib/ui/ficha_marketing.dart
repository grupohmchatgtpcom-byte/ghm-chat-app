import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../modelos/marketing.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/marketing.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Sustituto en tests de `launchUrl` para comprobar enlaces externos (descarga y vista de video en Drive).
@visibleForTesting
Future<bool> Function(Uri url)? abrirDescargaFichaDePrueba;

/// Espera entre reintentos de miniatura de Drive (1,2 s en hero w1000→w600 y 1,5 s * intento, igual que la web).
Duration Function(int intento) esperaReintentoMiniaturaMarketing = (intento) => Duration(milliseconds: 1500 * intento);

/// Duración del estado visual `"Copiado"` tras copiar el texto del post.
@visibleForTesting
Duration esperaEstadoCopiadoMarketing = const Duration(milliseconds: 1800);

/// La tarjeta editorial de «Material de marketing» en la burbuja del chat (`entidad_tipo == 'marketing'`).
class TarjetaMarketing extends StatefulWidget {
  const TarjetaMarketing({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  State<TarjetaMarketing> createState() => _TarjetaMarketingState();
}

class _TarjetaMarketingState extends State<TarjetaMarketing> {
  static const _teal = Color(0xFF0F766E);
  static const _tealSuave = Color(0xFF0E7490);
  static const _oscuroMedia = Color(0xFF0F172A);

  bool _copiado = false;
  bool _compartiendo = false;
  Timer? _timerCopiado;

  @override
  void dispose() {
    _timerCopiado?.cancel();
    super.dispose();
  }

  Future<void> _abrirExterno(Uri uri, String errorMsg) async {
    if (!uri.hasScheme) {
      avisoCorto(context, errorMsg, mal: true);
      return;
    }
    final abrir = abrirDescargaFichaDePrueba ?? (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
    final ok = await abrir(uri);
    if (!ok && mounted) {
      avisoCorto(context, errorMsg, mal: true);
    }
  }

  Future<void> _descargar(ArchivoMarketing a) async {
    final raw = a.descarga.isNotEmpty ? a.descarga : urlDescargaDrive(a.id);
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) {
      avisoCorto(context, 'Este archivo no tiene enlace de descarga.', mal: true);
      return;
    }
    await _abrirExterno(uri, 'No se pudo abrir la descarga.');
  }

  Future<void> _abrirVisual(List<ArchivoMarketing> visuales, int indice) async {
    final a = visuales[indice];
    if (a.esVideo) {
      final raw = urlVerDrive(a.id);
      final uri = Uri.tryParse(raw);
      if (uri == null || !uri.hasScheme) {
        await _descargar(a);
        return;
      }
      await _abrirExterno(uri, 'No se pudo abrir el video.');
      return;
    }

    final imagenes = <ArchivoMarketing>[for (final v in visuales) if (!v.esVideo) v];
    if (imagenes.isEmpty) return;
    final providers = <ImageProvider>[];
    final titulos = <String>[];
    var inicial = 0;
    for (var i = 0; i < imagenes.length; i++) {
      final img = imagenes[i];
      if (img.id == a.id && img.nombre == a.nombre) inicial = i;
      final url = img.archivoLocal.isNotEmpty
          ? urlArchivoLocalMarketing(img.archivoLocal)
          : (img.id.isNotEmpty ? urlMiniaturaDrive(img.id, tamano: 'w1000') : img.miniatura);
      if (url.isNotEmpty) {
        providers.add(NetworkImage(url));
        titulos.add(img.nombre);
      }
    }
    if (providers.isEmpty) {
      await _descargar(a);
      return;
    }
    if (inicial >= providers.length) inicial = 0;
    await verImagenes(context, providers, inicial: inicial, titulo: 'Material de marketing', titulos: titulos);
  }

  void _copiarTexto(String texto) {
    Clipboard.setData(ClipboardData(text: texto));
    avisoCorto(context, 'Texto copiado');
    _timerCopiado?.cancel();
    setState(() => _copiado = true);
    _timerCopiado = Timer(esperaEstadoCopiadoMarketing, () {
      if (mounted) setState(() => _copiado = false);
    });
  }

  Future<void> _compartir(ArchivoMarketing a, String texto) async {
    if (_compartiendo) return;
    setState(() => _compartiendo = true);
    final err = await compartirArchivoMarketing(a, texto);
    if (!mounted) return;
    setState(() => _compartiendo = false);
    if (err != null) avisoCorto(context, err, mal: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ficha.snapshot;
    final texto = txt(s, 'texto');
    final fechaPub = fechaPublicarDMY(txt(s, 'fecha_publicar'));
    final tipos = s['tipos'] is List
        ? [for (final t in s['tipos'] as List) aTexto(t).trim().toUpperCase()].where((t) => t.isNotEmpty).toList()
        : const <String>[];
    final archivos = s['archivos'] is List
        ? [
            for (final a in s['archivos'] as List)
              if (a is Map) ArchivoMarketing.fromJson(Map<String, dynamic>.from(a)),
          ]
        : const <ArchivoMarketing>[];

    final visuales = [for (final a in archivos) if (a.esVisual) a];
    final docs = [for (final a in archivos) if (!a.esVisual) a];
    final principal = visuales.isNotEmpty ? visuales.first : (archivos.isNotEmpty ? archivos.first : null);
    final pie = [txt(s, 'usuario_nombre'), txt(s, 'fecha')].where((x) => x.isNotEmpty).join(' · ');

    return CajaFicha(
      padding: EdgeInsets.zero,
      recortar: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visuales.isNotEmpty)
            ColoredBox(
              color: _oscuroMedia,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HeroMarketing(
                    archivo: visuales.first,
                    totalVisuales: visuales.length,
                    onTap: () => _abrirVisual(visuales, 0),
                  ),
                  if (visuales.length > 1) ...[
                    const SizedBox(height: 3),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 3,
                        mainAxisSpacing: 3,
                        childAspectRatio: 4 / 3,
                      ),
                      itemCount: visuales.length - 1,
                      itemBuilder: (context, idx) {
                        final item = visuales[idx + 1];
                        return _CeldaGridMarketing(
                          archivo: item,
                          onTap: () => _abrirVisual(visuales, idx + 1),
                          onDescargar: () => _descargar(item),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: pal.claro(const Color(0xFFECFEFF)),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          alignment: Alignment.center,
                          child: Icon(Icons.campaign_rounded, size: 15, color: pal.oscuro(_tealSuave)),
                        ),
                        Text(
                          'Material de marketing',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta),
                        ),
                        for (final t in tipos)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: pal.claro(const Color(0xFFE0F2FE)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              t,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.2,
                                color: pal.oscuro(const Color(0xFF0369A1)),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (fechaPub.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: pal.claro(const Color(0xFFFEF3C7)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_today_rounded, size: 12, color: pal.oscuro(const Color(0xFF92400E))),
                            const SizedBox(width: 4),
                            Text(
                              'Publicar $fechaPub',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: pal.oscuro(const Color(0xFF92400E)),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (texto.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    texto,
                    style: TextStyle(fontSize: 13.5, height: 1.5, color: pal.tinta),
                  ),
                ],
                if (visuales.length == 1 && visuales.first.nombre.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: pal.superficie,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: pal.borde),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.description_outlined, size: 14, color: pal.gris),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            visuales.first.nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (docs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (var i = 0; i < docs.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    _FilaDocumentoMarketing(
                      archivo: docs[i],
                      onDescargar: () => _descargar(docs[i]),
                    ),
                  ],
                ],
                if (pie.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Text(
                    pie,
                    style: TextStyle(
                      fontSize: 11,
                      color: pal.gris,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: pal.superficie,
              border: Border(top: BorderSide(color: pal.rayaSuave)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (principal != null || texto.isNotEmpty) ...[
                  Row(
                    children: [
                      if (principal != null && principal.descarga.isNotEmpty) ...[
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('mkt_btn_descargar'),
                            onPressed: () => _descargar(principal),
                            style: FilledButton.styleFrom(
                              backgroundColor: _teal,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text(
                              'Descargar',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                      if (principal != null && principal.descarga.isNotEmpty && texto.isNotEmpty)
                        const SizedBox(width: 8),
                      if (texto.isNotEmpty)
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('mkt_btn_copiar'),
                            onPressed: () => _copiarTexto(texto),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: _copiado ? pal.claro(const Color(0xFFECFDF5)) : pal.tarjeta,
                              foregroundColor: _copiado ? pal.oscuro(const Color(0xFF15803D)) : pal.tinta,
                              side: BorderSide(color: _copiado ? const Color(0xFF86EFAC) : pal.borde),
                              minimumSize: const Size(0, 40),
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: Icon(_copiado ? Icons.check_rounded : Icons.copy_rounded, size: 15),
                            label: Text(
                              _copiado ? 'Copiado' : 'Copiar texto',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      if (principal != null) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Compartir',
                          child: Material(
                            color: pal.tarjeta,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(color: pal.borde),
                            ),
                            child: InkWell(
                              key: const ValueKey('mkt_compartir_principal'),
                              borderRadius: BorderRadius.circular(10),
                              onTap: _compartiendo ? null : () => _compartir(principal, texto),
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: Center(
                                  child: _compartiendo
                                      ? SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: pal.gris),
                                        )
                                      : Icon(Icons.share_outlined, size: 18, color: pal.tinta2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => MarketingPantalla(api: widget.c.api)),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: pal.oscuro(_tealSuave),
                    minimumSize: const Size.fromHeight(36),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Abrir Material de marketing', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      SizedBox(width: 5),
                      Icon(Icons.open_in_new_rounded, size: 13),
                    ],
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

class _HeroMarketing extends StatelessWidget {
  const _HeroMarketing({
    required this.archivo,
    required this.totalVisuales,
    required this.onTap,
  });

  final ArchivoMarketing archivo;
  final int totalVisuales;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('mkt_hero_${archivo.id}'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 190, maxHeight: 300),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: _ImagenMarketing(
                archivo: archivo,
                tamanoInicial: 'w1000',
                hero: true,
              ),
            ),
            if (totalVisuales > 1 || archivo.esVideo)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xBD0F172A),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (totalVisuales <= 1 && archivo.esVideo) ...[
                        const Icon(Icons.play_arrow_rounded, size: 14, color: Colors.white),
                        const SizedBox(width: 4),
                        const Text('Video', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                      ] else
                        Text(
                          '$totalVisuales archivos',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                    ],
                  ),
                ),
              ),
            Positioned(
              bottom: 10,
              right: 10,
              child: Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: Color(0xAD0F172A),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const Icon(Icons.zoom_in_rounded, size: 16, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CeldaGridMarketing extends StatelessWidget {
  const _CeldaGridMarketing({
    required this.archivo,
    required this.onTap,
    required this.onDescargar,
  });

  final ArchivoMarketing archivo;
  final VoidCallback onTap;
  final VoidCallback onDescargar;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          key: ValueKey('mkt_grid_item_${archivo.id}'),
          onTap: onTap,
          child: _ImagenMarketing(
            archivo: archivo,
            tamanoInicial: 'w600',
            hero: false,
          ),
        ),
        if (archivo.esVideo)
          const Positioned(
            top: 6,
            left: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(color: Color(0xB80F172A), shape: BoxShape.circle),
              child: Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.play_arrow_rounded, size: 14, color: Colors.white),
              ),
            ),
          ),
        Positioned(
          bottom: 6,
          right: 6,
          child: Tooltip(
            message: 'Descargar ${archivo.nombre}',
            child: Material(
              color: const Color(0xC70F172A),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: ValueKey('mkt_grid_dl_${archivo.id}'),
                borderRadius: BorderRadius.circular(8),
                onTap: onDescargar,
                child: const SizedBox(
                  width: 30,
                  height: 30,
                  child: Icon(Icons.download_rounded, size: 15, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FilaDocumentoMarketing extends StatelessWidget {
  const _FilaDocumentoMarketing({required this.archivo, required this.onDescargar});

  final ArchivoMarketing archivo;
  final VoidCallback onDescargar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          Icon(Icons.description_outlined, size: 16, color: pal.oscuro(const Color(0xFF0E7490))),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              archivo.nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: ValueKey('mkt_doc_dl_${archivo.id}'),
            onPressed: onDescargar,
            style: FilledButton.styleFrom(
              backgroundColor: _TarjetaMarketingState._teal,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
            ),
            icon: const Icon(Icons.download_rounded, size: 14),
            label: const Text('Bajar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _ImagenMarketing extends StatefulWidget {
  const _ImagenMarketing({
    required this.archivo,
    required this.tamanoInicial,
    required this.hero,
  });

  final ArchivoMarketing archivo;
  final String tamanoInicial;
  final bool hero;

  @override
  State<_ImagenMarketing> createState() => _ImagenMarketingState();
}

class _ImagenMarketingState extends State<_ImagenMarketing> {
  int _intento = 0;
  bool _agotado = false;
  Timer? _timer;

  @override
  void didUpdateWidget(covariant _ImagenMarketing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.archivo.id != widget.archivo.id ||
        oldWidget.archivo.miniatura != widget.archivo.miniatura ||
        oldWidget.tamanoInicial != widget.tamanoInicial) {
      _timer?.cancel();
      _intento = 0;
      _agotado = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _url() {
    if (widget.archivo.id.isNotEmpty) {
      final tam = _intento == 0 ? widget.tamanoInicial : (widget.tamanoInicial == 'w1000' ? 'w600' : widget.tamanoInicial);
      return urlMiniaturaDrive(widget.archivo.id, intento: _intento, tamano: tam);
    }
    final base = widget.archivo.miniatura;
    if (base.isEmpty || _intento == 0) return base;
    final sep = base.contains('?') ? '&' : '?';
    return '$base${sep}r=$_intento';
  }

  void _programarReintento() {
    if (_agotado || _timer?.isActive == true) return;
    if (_intento >= 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _agotado = true);
      });
      return;
    }
    final siguiente = _intento + 1;
    final duracion = (widget.tamanoInicial == 'w1000' && _intento == 0)
        ? Duration(milliseconds: esperaReintentoMiniaturaMarketing(1).inMilliseconds.clamp(0, 1200))
        : esperaReintentoMiniaturaMarketing(siguiente);
    _timer = Timer(duracion, () {
      if (!mounted) return;
      setState(() => _intento = siguiente);
    });
  }

  Widget _respaldo() {
    final etiqueta = widget.archivo.nombre.isNotEmpty ? widget.archivo.nombre : 'Vista previa no disponible';
    return Container(
      width: double.infinity,
      constraints: widget.hero ? const BoxConstraints(minHeight: 160) : null,
      padding: EdgeInsets.symmetric(horizontal: widget.hero ? 16 : 8, vertical: widget.hero ? 24 : 10),
      color: pal.superficie,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            widget.archivo.esVideo ? Icons.videocam_outlined : Icons.image_outlined,
            size: widget.hero ? 34 : 24,
            color: pal.gris,
          ),
          const SizedBox(height: 6),
          Text(
            etiqueta,
            maxLines: widget.hero ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: widget.hero ? 12 : 10.5, fontWeight: FontWeight.w700, color: pal.tinta2),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final url = _url();
    if (_agotado || url.isEmpty) return _respaldo();
    return ColoredBox(
      color: const Color(0xFF1E293B),
      child: Image.network(
        url,
        key: ValueKey('${url}_$_intento'),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stack) {
          _programarReintento();
          return _respaldo();
        },
      ),
    );
  }
}
