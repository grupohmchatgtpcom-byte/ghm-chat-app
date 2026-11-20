import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../modelos/marketing.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, avisoCorto;
import '../ui/tareas_comun.dart';

// «Material de marketing» de Mi panel (app 0.9.45, 20 nov 2026; Jesús eligió solo VER y DESCARGAR, y publicar sigue en la
// web). Es la página del teléfono de la web (`chat/marketing` con `marketing/_contenido`), en nativo y con el mundo de Mi
// panel: arriba los tipos y las fechas, que filtran; debajo cada publicación con cuándo se publica («Para hoy» resalta),
// la tienda, el texto para copiar y sus archivos de Google Drive, cada uno con su miniatura, «Descargar» y «Compartir».
// La descarga y la miniatura van DIRECTO a Drive, sin el token del chat: ningún archivo pasa por el hosting.

/// El cian de marketing (el cuadro de Mi panel y «Para hoy»), como la web.
Color get _cian => pal.oscuro(const Color(0xFF0E7490));
Color get _cianVelo => pal.claro(const Color(0xFFCFFAFE));

/// Para las pruebas: en vez de abrir la descarga de Drive fuera de la app.
@visibleForTesting
Future<bool> Function(Uri url)? abrirDescargaDePrueba;

/// Para las pruebas: en vez de la hoja de compartir de Android.
@visibleForTesting
Future<void> Function(File archivo, String mime, String texto)? compartirMarketingDePrueba;

/// Para las pruebas: el cliente con que se baja de Drive (sin el token del chat, que no se le manda a Google).
@visibleForTesting
http.Client Function()? clienteDriveDePrueba;

class MarketingPantalla extends StatefulWidget {
  const MarketingPantalla({super.key, required this.api});

  final Api api;

  @override
  State<MarketingPantalla> createState() => _MarketingPantallaState();
}

class _MarketingPantallaState extends State<MarketingPantalla> {
  final List<PublicacionMarketing> _lista = [];
  List<String> _tipos = const [];
  String _hoy = '';
  int _pagina = 0;
  int _total = 0;
  bool _hayMas = false;
  bool _cargando = false;
  bool _masCargando = false;
  bool _cargado = false;
  String? _error;

  String _tipo = '';
  String _desde = '';
  String _hasta = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  bool get _conFiltros => _tipo.isNotEmpty || _desde.isNotEmpty || _hasta.isNotEmpty;

  /// La primera página con los filtros de ahora ([mas]: la siguiente, que se suma debajo).
  Future<void> _cargar({bool mas = false}) async {
    if (mas && _masCargando) return;
    setState(() {
      if (mas) {
        _masCargando = true;
      } else {
        _cargando = true;
      }
    });
    try {
      final d = PaginaMarketing.fromJson(exigirExito(await widget.api.get('/mi-panel/marketing', query: {
        if (_tipo.isNotEmpty) 'tipo': _tipo,
        if (_desde.isNotEmpty) 'desde': _desde,
        if (_hasta.isNotEmpty) 'hasta': _hasta,
        if (mas) 'page': '${_pagina + 1}',
      })));
      if (!mounted) return;
      setState(() {
        if (!mas) _lista.clear();
        final ya = {for (final p in _lista) p.id};
        _lista.addAll(d.publicaciones.where((p) => !ya.contains(p.id)));
        if (d.tipos.isNotEmpty) _tipos = d.tipos;
        _hoy = d.hoy;
        _pagina = d.pagina;
        _total = d.total;
        _hayMas = d.hayMas;
        _error = null;
        _cargado = true;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      final texto = e.sinRed ? '${e.avisoCorto}. Desliza hacia abajo para intentarlo otra vez.' : e.mensaje;
      if (mas) {
        avisoCorto(context, texto, mal: true);
      } else {
        setState(() => _error = texto);
      }
    } finally {
      if (mounted) {
        setState(() {
          _cargando = false;
          _masCargando = false;
        });
      }
    }
  }

  void _elegirTipo(String t) {
    if (_tipo == t) return;
    setState(() => _tipo = t);
    _cargar();
  }

  Future<void> _elegirFechas() async {
    final hoy = DateTime.tryParse(_hoy) ?? DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(hoy.year - 2),
      lastDate: DateTime(hoy.year + 1, 12, 31),
      initialDateRange: _desde.isNotEmpty && _hasta.isNotEmpty ? DateTimeRange(start: DateTime.parse(_desde), end: DateTime.parse(_hasta)) : null,
      helpText: 'Se publica entre',
      saveText: 'Filtrar',
    );
    if (r == null || !mounted) return;
    String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    setState(() {
      _desde = ymd(r.start);
      _hasta = ymd(r.end);
    });
    _cargar();
  }

  void _quitarFechas() {
    setState(() {
      _desde = '';
      _hasta = '';
    });
    _cargar();
  }

  void _quitarFiltros() {
    setState(() {
      _tipo = '';
      _desde = '';
      _hasta = '';
    });
    _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final lado = math.max(16.0, (ancho - 640) / 2 + 16);
    return Scaffold(
      backgroundColor: tSuelo,
      appBar: AppBar(
        title: const Text('Material de marketing'),
        backgroundColor: tSuelo,
        foregroundColor: tTinta,
        surfaceTintColor: Colors.transparent,
        bottom: _cargando && _cargado ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2)) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(lado, 6, lado, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (!_cargado && _error != null)
              VacioTareas(
                key: const ValueKey('mk_error'),
                icono: Icons.cloud_off_rounded,
                azul: true,
                titulo: 'No se pudo cargar',
                texto: _error!,
                accion: BotonTarea(texto: 'Reintentar', icono: Icons.refresh_rounded, estilo: EstiloBoton.claro, alTocar: _cargar),
              )
            else if (!_cargado)
              const _Esqueleto()
            else ...[
              _filtros(),
              const SizedBox(height: 14),
              if (_lista.isEmpty)
                _conFiltros
                    ? VacioTareas(
                        key: const ValueKey('mk_sin_resultado'),
                        icono: Icons.search_rounded,
                        azul: true,
                        titulo: 'Nada con esos filtros',
                        texto: 'Prueba con otro tipo u otras fechas.',
                        accion: BotonTarea(texto: 'Quitar filtros', estilo: EstiloBoton.claro, alTocar: _quitarFiltros),
                      )
                    : const VacioTareas(
                        key: ValueKey('mk_vacio'),
                        icono: Icons.campaign_outlined,
                        azul: true,
                        titulo: 'Todavía no hay material de marketing',
                        texto: 'Cuando marketing publique algo para tus tiendas, aparece aquí con su texto para copiar y sus archivos para descargar.',
                      )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                  child: Text(
                    '$_total ${_total == 1 ? 'publicación' : 'publicaciones'}',
                    key: const ValueKey('mk_total'),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tGris, fontFeatures: tTabular),
                  ),
                ),
                for (final p in _lista) Padding(padding: const EdgeInsets.only(bottom: 14), child: _Publicacion(p: p, hoy: _hoy)),
                if (_hayMas)
                  BotonTarea(
                    key: const ValueKey('mk_mas'),
                    texto: 'Ver más',
                    icono: Icons.expand_more_rounded,
                    estilo: EstiloBoton.claro,
                    cargando: _masCargando,
                    alTocar: () => _cargar(mas: true),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Los tipos (que filtran por los archivos de cada publicación) y las fechas en que se publica.
  Widget _filtros() {
    final conFechas = _desde.isNotEmpty && _hasta.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: _tipos.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final t = i == 0 ? '' : _tipos[i - 1];
              return ChipTarea(
                key: ValueKey('mk_tipo_${t.isEmpty ? 'todos' : t}'),
                texto: t.isEmpty ? 'Todo' : nombreTipoMarketing(t),
                elegido: _tipo == t,
                alTocar: () => _elegirTipo(t),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Flexible(
              child: OutlinedButton.icon(
                key: const ValueKey('mk_fechas'),
                onPressed: _elegirFechas,
                style: OutlinedButton.styleFrom(
                  foregroundColor: conFechas ? tSobreBoton : tTinta2,
                  backgroundColor: conFechas ? tBoton : tPapel,
                  side: conFechas ? BorderSide.none : BorderSide(color: tLinea, width: 1.5),
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w700),
                ),
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(conFechas ? 'Del ${fechaCortaMarketing(_desde)} al ${fechaCortaMarketing(_hasta)}' : 'Cualquier fecha', overflow: TextOverflow.ellipsis),
              ),
            ),
            if (conFechas)
              IconButton(
                key: const ValueKey('mk_quitar_fechas'),
                tooltip: 'Quitar las fechas',
                onPressed: _quitarFechas,
                icon: Icon(Icons.close_rounded, color: tGris2),
              ),
          ],
        ),
      ],
    );
  }
}

// ── Una publicación ──

class _Publicacion extends StatelessWidget {
  const _Publicacion({required this.p, required this.hoy});

  final PublicacionMarketing p;
  final String hoy;

  @override
  Widget build(BuildContext context) {
    final esHoy = p.fechaPublicar.isNotEmpty && p.fechaPublicar == hoy;
    final cuando = cuandoPublicar(p.fechaPublicar, hoy);
    return Container(
      key: ValueKey('mk_pub_${p.id}'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: tPapel,
        borderRadius: BorderRadius.circular(22),
        boxShadow: tSombra,
        border: esHoy ? Border.all(color: _cian, width: 1.5) : tBordeDeNoche,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (cuando.isNotEmpty)
                _Etiqueta(
                  key: esHoy ? const ValueKey('mk_para_hoy') : null,
                  texto: cuando,
                  icono: esHoy ? Icons.today_rounded : Icons.event_outlined,
                  tono: esHoy ? _cian : tGris,
                  velo: esHoy ? _cianVelo : tHueco,
                  fuerte: esHoy,
                ),
              for (final t in p.tipos) _Etiqueta(texto: nombreTipoMarketing(t), tono: tTinta2, velo: tLinea),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.storefront_outlined, size: 17, color: tGris2),
              const SizedBox(width: 6),
              Expanded(child: Text(p.ubicacion, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tGris))),
            ],
          ),
          if (p.texto.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SelectableText(p.texto, style: TextStyle(fontSize: 15, height: 1.45, color: tTinta)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: EnlaceTarea(
                      key: ValueKey('mk_copiar_${p.id}'),
                      texto: 'Copiar texto',
                      icono: Icons.content_copy_rounded,
                      alTocar: () async {
                        await Clipboard.setData(ClipboardData(text: p.texto));
                        if (context.mounted) avisoCorto(context, 'Texto copiado: pégalo en la publicación.');
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (p.archivos.isNotEmpty) ...[
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, c) {
              // Dos por fila en el teléfono; tres si hay sitio.
              final columnas = c.maxWidth >= 520 ? 3 : 2;
              const hueco = 10.0;
              final w = (c.maxWidth - hueco * (columnas - 1)) / columnas;
              return Wrap(
                spacing: hueco,
                runSpacing: 14,
                children: [for (final a in p.archivos) SizedBox(width: w, child: _Archivo(a: a, texto: p.texto))],
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta({super.key, required this.texto, required this.tono, required this.velo, this.icono, this.fuerte = false});

  final String texto;
  final Color tono;
  final Color velo;
  final IconData? icono;
  final bool fuerte;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: velo, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[Icon(icono, size: 15, color: tono), const SizedBox(width: 5)],
          Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: fuerte ? FontWeight.w800 : FontWeight.w700, color: tono)),
        ],
      ),
    );
  }
}

/// Un archivo: su miniatura (con ▶ si es video y «Compartir» en la esquina), el nombre, el tamaño y «Descargar».
class _Archivo extends StatefulWidget {
  const _Archivo({required this.a, required this.texto});

  final ArchivoMarketing a;

  /// El texto de la publicación, que acompaña al archivo al compartirlo.
  final String texto;

  @override
  State<_Archivo> createState() => _ArchivoState();
}

class _ArchivoState extends State<_Archivo> {
  bool _compartiendo = false;

  Future<void> _descargar() async {
    final uri = Uri.parse(widget.a.descarga);
    bool ok;
    try {
      final prueba = abrirDescargaDePrueba;
      ok = prueba != null ? await prueba(uri) : await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) avisoCorto(context, 'No se pudo abrir la descarga.', mal: true);
  }

  Future<void> _compartir() async {
    if (_compartiendo) return;
    setState(() => _compartiendo = true);
    final error = await compartirArchivoMarketing(widget.a, widget.texto);
    if (!mounted) return;
    setState(() => _compartiendo = false);
    if (error != null) avisoCorto(context, error, mal: true);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final tam = tamanoMarketing(a.tamano);
    // Sin miniatura (un video recién subido que Drive aún no tiene): el hueco, y el ▶ de encima dice que es video.
    final hueco = Container(
      color: tLinea,
      alignment: Alignment.center,
      child: a.esVideo ? null : Icon(Icons.image_outlined, size: 30, color: tGris2),
    );
    return Column(
      key: ValueKey('mk_archivo_${a.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                a.miniatura.isEmpty ? hueco : FotoDeRed(a.miniatura, respaldo: hueco),
                if (a.esVideo)
                  Center(
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(color: Color(0x8C0F172A), shape: BoxShape.circle),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                    ),
                  ),
                // «Compartir», en la esquina: así «Descargar» va entero debajo, aunque el teléfono sea estrecho.
                Positioned(
                  top: 6,
                  right: 6,
                  child: Material(
                    color: tPapel.withValues(alpha: 0.94),
                    shape: const CircleBorder(),
                    elevation: 1,
                    shadowColor: const Color(0x4D0F172A),
                    child: InkWell(
                      key: ValueKey('mk_compartir_${a.id}'),
                      customBorder: const CircleBorder(),
                      onTap: _compartiendo ? null : _compartir,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: _compartiendo
                              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: tGris))
                              : Icon(Icons.share_rounded, size: 19, color: tTinta2, semanticLabel: 'Compartir ${a.nombre}'),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(a.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: tTinta)),
        if (tam.isNotEmpty) Text(tam, style: TextStyle(fontSize: 12, color: tGris2, fontFeatures: tTabular)),
        const SizedBox(height: 8),
        // «Descargar» en el tono de marketing (cian, como su cuadro): una rejilla de botones negros pesaría más que el
        // material mismo.
        FilledButton.icon(
          key: ValueKey('mk_descargar_${a.id}'),
          onPressed: _descargar,
          style: FilledButton.styleFrom(
            backgroundColor: _cianVelo,
            foregroundColor: _cian,
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w800),
          ),
          icon: const Icon(Icons.download_rounded, size: 19),
          label: const Text('Descargar', maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// Baja el archivo de Drive a la carpeta temporal (sin el token del chat) y lo manda a la hoja de compartir con el texto de
/// su publicación. Devuelve el motivo si no se pudo. Un archivo grande (más de ~100 MB) Drive no lo da directo: contesta
/// una página para confirmar, y entonces se pide usar «Descargar».
Future<String?> compartirArchivoMarketing(ArchivoMarketing a, String texto) async {
  final cliente = clienteDriveDePrueba?.call() ?? http.Client();
  try {
    final dir = await getTemporaryDirectory();
    final limpio = a.nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').trim();
    final f = File('${dir.path}/${limpio.isEmpty ? 'marketing-${a.id}' : limpio}');
    final r = await cliente.send(http.Request('GET', Uri.parse(a.descarga))).timeout(const Duration(seconds: 60));
    if (r.statusCode < 200 || r.statusCode >= 300) {
      await r.stream.drain<void>();
      return 'Drive no dio el archivo (${r.statusCode}). Usa «Descargar».';
    }
    if ((r.headers['content-type'] ?? '').toLowerCase().startsWith('text/html')) {
      await r.stream.drain<void>();
      return 'Drive no deja bajarlo directo (es muy grande): usa «Descargar» y compártelo desde el teléfono.';
    }
    final salida = f.openWrite();
    await r.stream.pipe(salida);
    final mime = a.mime.isNotEmpty ? a.mime : (r.headers['content-type'] ?? 'application/octet-stream');
    final prueba = compartirMarketingDePrueba;
    if (prueba != null) {
      await prueba(f, mime, texto);
    } else {
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)], text: texto.isEmpty ? null : texto));
    }
    return null;
  } on SocketException {
    return 'Sin conexión: el archivo no se pudo bajar.';
  } catch (_) {
    return 'No se pudo compartir el archivo. Usa «Descargar».';
  } finally {
    cliente.close();
  }
}

class _Esqueleto extends StatelessWidget {
  const _Esqueleto();

  @override
  Widget build(BuildContext context) {
    Widget hueso(double alto, double radio) => Container(height: alto, decoration: BoxDecoration(color: tLinea, borderRadius: BorderRadius.circular(radio)));
    return ExcludeSemantics(
      child: Column(
        key: const ValueKey('mk_cargando'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hueso(40, 999), const SizedBox(height: 14), hueso(320, 22), const SizedBox(height: 14), hueso(320, 22)],
      ),
    );
  }
}
