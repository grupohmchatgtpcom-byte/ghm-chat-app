part of '../ficha_tarjetas.dart';

class _Ruta extends StatelessWidget {
  const _Ruta({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final r = ficha.snapshot;
    final id = aInt(r['ruta_id']) > 0 ? aInt(r['ruta_id']) : ficha.entidadId;
    final paradas = aInt(r['paradas']);
    final clientes = (r['clientes'] is List ? r['clientes'] as List : const []).map(aTexto).where((x) => x.isNotEmpty).toList();
    final mas = paradas - clientes.length;
    final cerrada = aBool(r['cerrada']);
    return CajaFicha(
      apagada: cerrada,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(
              children: [
                const Text('🗺️', style: TextStyle(fontSize: 16)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Ruta asignada',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(cerrada ? pal.gris : azulPedido))),
                ),
                if (cerrada)
                  const Sello('Cerrada', tonoGris)
                else if (aInt(r['intervalo_dias']) > 0)
                  Sello('cada ${aInt(r['intervalo_dias'])} días', const Tono(Color(0xFFEFF6FF), azulPedido, Color(0xFFBFDBFE))),
              ],
            ),
          ),
          Text(
            txt(r, 'nombre').isEmpty ? 'Ruta #$id' : txt(r, 'nombre'),
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: pal.tinta,
              decoration: cerrada ? TextDecoration.lineThrough : null,
              decorationColor: grisClaro,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text.rich(TextSpan(
              style: TextStyle(fontSize: 13, color: pal.tinta2),
              children: [const TextSpan(text: '👤 '), TextSpan(text: txt(r, 'vendedor').isEmpty ? '—' : txt(r, 'vendedor'), style: const TextStyle(fontWeight: FontWeight.w700))],
            )),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: DatosFicha([
              if (txt(r, 'fecha').isNotEmpty) '📅 ${txt(r, 'fecha')}',
              '📍 $paradas ${paradas == 1 ? 'cliente' : 'clientes'}',
              if (txt(r, 'creada_por').isNotEmpty) '📝 ${txt(r, 'creada_por')}',
            ]),
          ),
          if (clientes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text.rich(TextSpan(
                style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF475569))),
                children: [TextSpan(text: clientes.join(' · ')), if (mas > 0) TextSpan(text: ' +$mas más', style: TextStyle(color: pal.gris2))],
              )),
            ),
          if (txt(r, 'notas').isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 7), child: Text('“${txt(r, 'notas')}”', style: TextStyle(fontSize: 12, color: pal.oscuro(Color(0xFF475569))))),
          if (cerrada && txt(r, 'cerrada_por').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text('Reemplazada por «${txt(r, 'cerrada_por')}»', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
            ),
          BotonFicha(
            texto: '🗺️ ${cerrada ? 'Ver mi ruta actual' : 'Ver mi ruta'} ↗',
            color: pal.azulPrimario,
            claro: cerrada,
            // En la pestaña Asignada de «Mis clientes»: la que está vigente, aunque esta ficha sea de una ya cerrada.
            alTocar: () => abrirMisClientes(context, c.api, conv: c.conv, pestana: 2),
          ),
        ],
      ),
    );
  }
}

// ── Catálogo ──

/// « cajas» tras el stock de un producto con presentación: en esa ubicación `qty_available` está en cajas.
String _enCajas(Map<String, dynamic> it, num stock) => txt(it, 'presentacion').isEmpty ? '' : (stock == 1 ? ' caja' : ' cajas');

/// La presentación que se enseña: `empaque` («1x6», o «1»), o en una ficha de antes, `presentacion`.
String _empaque(Map<String, dynamic> it) => txt(it, 'empaque').isNotEmpty ? txt(it, 'empaque') : txt(it, 'presentacion');

/// En la fila corta de una ficha con varios: «· 1x6», nada si va suelto.
String _empaqueCorto(Map<String, dynamic> it) {
  final e = _empaque(it);
  return e.isEmpty || e == '1' ? '' : ' · $e';
}

class _Catalogo extends StatelessWidget {
  const _Catalogo({required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _cian = Color(0xFF0E7490);

  List<Widget> _precios(Map<String, dynamic> it, Map<String, dynamic> s) {
    final vista = txt(s, 'vista');
    final p = <Widget>[
      if (vista != 'detal' && it['mayor'] != null)
        Text('${txt(s, 'label_mayor').isEmpty ? 'Mayor' : txt(s, 'label_mayor')}: ${usd(it['mayor'])}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF15803D)))),
      if (vista != 'mayor' && it['detal'] != null)
        Text('${txt(s, 'label_detal').isEmpty ? 'Detal' : txt(s, 'label_detal')}: ${usd(it['detal'])}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(azulPedido))),
    ];
    return p.isEmpty ? [Text('Sin precio', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris2))] : p;
  }

  Future<String?> _compartirPdfLocal(Map<String, dynamic> s) async {
    final items = aListaDeMapas(s['items']);
    if (items.isEmpty) return 'Esta tarjeta no tiene productos guardados para generar el PDF.';
    await CatalogoOffline.instancia.preparar();
    final donde = txt(s, 'ubicacion');
    final bytes = PdfCatalogoOffline.generar(
      titulo: donde.isEmpty ? 'Catálogo de productos' : 'GHM · $donde',
      ubicacion: donde,
      vista: txt(s, 'vista').isEmpty ? 'ambos' : txt(s, 'vista'),
      labelDetal: txt(s, 'label_detal'),
      labelMayor: txt(s, 'label_mayor'),
      items: items,
      nota: txt(s, 'nota'),
      esOffline: true,
    );
    final nombre = 'Catalogo${donde.isEmpty ? '' : ' $donde'}.pdf';
    return PdfCatalogoOffline.compartirPdfLocal(
      bytes: bytes,
      nombre: nombre,
      texto: 'Catálogo de productos${donde.isEmpty ? '' : ' de $donde'}',
    );
  }

  /// [formato]: '' (el catálogo en la web), 'pdf' o 'excel' (31 oct 2026, la misma ruta del PDF con otro nombre:
  /// `/catalogo-publico/excel` con el mismo enlace firmado; un .xlsx con foto, SKU y un precio por columna).
  Future<void> _compartir(BuildContext context, Map<String, dynamic> s, String formato) async {
    final q = txt(s, 'enlace');
    final excel = formato == 'excel';
    if (q.isEmpty) {
      if (formato == 'pdf') {
        final err = await _compartirPdfLocal(s);
        if (err != null && context.mounted) avisoCorto(context, err, mal: true);
        return;
      }
      avisoCorto(context, 'Esta ficha no trae enlace');
      return;
    }
    final donde = txt(s, 'ubicacion');
    final url = '$servidor/catalogo-publico${formato.isEmpty ? '' : '/$formato'}?$q';
    final hoy = DateTime.now();
    final fecha = '${hoy.day.toString().padLeft(2, '0')}-${hoy.month.toString().padLeft(2, '0')}-${hoy.year}';
    await mostrarCompartir(
      context,
      url: url,
      titulo: excel ? 'Excel del catálogo' : (formato == 'pdf' ? 'PDF del catálogo' : 'Catálogo público'),
      sub: donde.isEmpty ? 'Enlace público, se ve sin entrar al sistema' : donde,
      texto: '${excel ? 'Excel del catálogo' : (formato == 'pdf' ? 'PDF del catálogo' : 'Catálogo de productos')}${donde.isEmpty ? '' : ' de $donde'}',
      // Un Excel no se ve en el navegador: el enlace lo descarga.
      abrir: excel ? '⬇️ Descargar Excel' : (formato == 'pdf' ? '👁️ Ver PDF' : '🔗 Abrir catálogo'),
      // El archivo va como ARCHIVO, como en la web (24 oct 2026): al cliente le llega el catálogo, no un enlace que abrir.
      pdf: formato.isEmpty ? null : c.api,
      nombrePdf: excel ? 'Catálogo${donde.isEmpty ? '' : ' $donde'} $fecha.xlsx' : 'Catalogo${donde.isEmpty ? '' : ' $donde'}.pdf',
      excel: excel,
      respaldoPdfOffline: formato == 'pdf' ? () => _compartirPdfLocal(s) : null,
    );
  }

  void _verProductosEnApp(BuildContext context, Map<String, dynamic> s) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VistaItemsCatalogoFichaPantalla(
          api: c.api,
          snapshot: s,
          preciosBuilder: _precios,
          generarPdfLocal: () => _compartirPdfLocal(s),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final items = aListaDeMapas(s['items']);
    final total = aInt(s['total']) > 0 ? aInt(s['total']) : items.length;
    String img(Map<String, dynamic> it) => urlDelSitio(txt(it, 'imagen').isEmpty ? '/img/default.png' : txt(it, 'imagen'));
    final Widget cuerpo;
    if (items.length == 1) {
      final it = items.first;
      final stock = aNum(it['stock']);
      cuerpo = Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(color: pal.superficie, height: 150, width: double.infinity, child: FotoProductoCatalogo(api: c.api, url: img(it), fit: BoxFit.contain)),
          ),
          const SizedBox(height: 8),
          Text(txt(it, 'nombre'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.3)),
          Text('${txt(it, 'sku')}${txt(it, 'marca').isEmpty ? '' : ' · ${txt(it, 'marca')}'}', style: TextStyle(fontSize: 11, color: pal.gris)),
          // Lo que se enseña es `empaque` («1x6», o «1»; 7 nov 2026); una ficha de antes solo trae `presentacion`, que sale
          // donde la ubicación cuenta por caja (ahí el stock son cajas).
          if (_empaque(it).isNotEmpty)
            Text.rich(
              TextSpan(children: [const TextSpan(text: 'Presentación: '), TextSpan(text: _empaque(it), style: const TextStyle(fontWeight: FontWeight.w700))]),
              style: TextStyle(fontSize: 11.5, color: pal.tinta2),
            ),
          Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: _precios(it, s))),
          Pastilla(stock > 0 ? 'Stock: ${cantidad(stock)}${_enCajas(it, stock)}' : 'Sin stock',
              fondo: stock > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2), letra: stock > 0 ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
          if (txt(it, 'ficha').isNotEmpty)
            TextButton(
              onPressed: () => abrirEnlace(context, urlDelSitio(txt(it, 'ficha'))),
              child: Text('📑 Ver ficha técnica', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFFC2410C)))),
            ),
        ],
      );
    } else {
      cuerpo = Column(
        children: [
          for (final it in items.take(4))
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Container(color: pal.tarjeta, width: 40, height: 40, child: FotoProductoCatalogo(api: c.api, url: img(it), fit: BoxFit.contain, ancho: 40, alto: 40)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${txt(it, 'nombre')}${_empaqueCorto(it)}',
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta)),
                        Wrap(spacing: 8, children: _precios(it, s)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (total > 4) Text('+${total - 4} más en el catálogo', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_cian))),
        ],
      );
    }
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(icono: '🏷️', titulo: total == 1 ? 'Producto del catálogo' : 'Catálogo · $total productos', color: _cian),
          if (txt(s, 'nota').isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: BoxDecoration(
                color: pal.superficie,
                border: Border(left: BorderSide(color: Color(0xFF67E8F9), width: 3)),
                borderRadius: BorderRadius.only(topRight: Radius.circular(6), bottomRight: Radius.circular(6)),
              ),
              child: Text(txt(s, 'nota'), style: TextStyle(fontSize: 12.5, color: pal.tinta)),
            ),
          cuerpo,
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('📍 ${txt(s, 'ubicacion')} · ${txt(s, 'usuario_nombre')}${txt(s, 'fecha').isEmpty ? '' : ' · ${txt(s, 'fecha')}'}',
                style: TextStyle(fontSize: 11, color: pal.gris2)),
          ),
          BotonFicha(texto: '🔗 Abrir catálogo', color: _cian, alTocar: () => _compartir(context, s, '')),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 6),
            BotonFicha(texto: '👁️ Ver productos (${items.length})', color: _cian, claro: true, alTocar: () => _verProductosEnApp(context, s)),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: BotonFicha(texto: '📄 PDF', color: _cian, claro: true, alTocar: () => _compartir(context, s, 'pdf'))),
              const SizedBox(width: 6),
              Expanded(child: BotonFicha(texto: '📊 Excel', color: const Color(0xFF15803D), claro: true, alTocar: () => _compartir(context, s, 'excel'))),
            ],
          ),
        ],
      ),
    );
  }
}

/// La hoja de compartir un enlace público (el catálogo, la cotización): abrirlo, mandarlo por donde el teléfono
/// sepa (WhatsApp, Telegram, correo…) o copiarlo.
///
/// Con [pdf] (la API con que bajarlo), lo primero es mandar el PDF como ARCHIVO (24 oct 2026, Marcos: que al cliente
/// le llegue el catálogo, no un enlace), como hace la web; el enlace queda debajo. El PDF ya pesa poco: lleva
/// miniaturas de las fotos (`CatalogoUbicacionUtil`).
Future<void> mostrarCompartir(
  BuildContext context, {
  required String url,
  required String titulo,
  required String sub,
  required String texto,
  required String abrir,
  Api? pdf,
  String nombrePdf = 'documento.pdf',
  bool excel = false,
  Future<String?> Function()? respaldoPdfOffline,
}) {
  var preparando = false;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (hoja) => StatefulBuilder(
      builder: (hoja, repintar) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            Text(sub, style: TextStyle(fontSize: 13, color: pal.gris)),
            const SizedBox(height: 14),
            if (pdf != null) ...[
              FilledButton.icon(
                onPressed: preparando
                    ? null
                    : () async {
                        repintar(() => preparando = true);
                        var error = (!excel && pdf.sinRedReciente && respaldoPdfOffline != null)
                            ? await respaldoPdfOffline()
                            : await compartirPdf(pdf, url, nombrePdf, texto, excel: excel);
                        if (error != null && !excel && respaldoPdfOffline != null && error.toLowerCase().contains('conexión')) {
                          error = await respaldoPdfOffline();
                        }
                        if (!hoja.mounted) return;
                        repintar(() => preparando = false);
                        if (error == null) {
                          Navigator.of(hoja).pop();
                        } else {
                          avisoCorto(hoja, error);
                        }
                      },
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), backgroundColor: const Color(0xFF15803D)),
                icon: preparando
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : Icon(excel ? Icons.table_chart_rounded : Icons.picture_as_pdf_rounded),
                label: Text(preparando ? 'Preparando el ${excel ? 'Excel' : 'PDF'}…' : '📤 Compartir el ${excel ? 'Excel' : 'PDF'}'),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: () {
                Navigator.of(hoja).pop();
                abrirEnlace(context, url);
              },
              style: pdf != null
                  ? FilledButton.styleFrom(minimumSize: const Size.fromHeight(48), backgroundColor: pal.tarjeta, foregroundColor: pal.oscuro(azulGhm),
                      side: BorderSide(color: pal.borde))
                  : FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(abrir),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(hoja).pop();
                try {
                  await SharePlus.instance.share(ShareParams(text: '$texto\n$url', subject: texto));
                } catch (_) {
                  if (context.mounted) avisoCorto(context, 'No se pudo compartir.');
                }
              },
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: const Text('📤 Compartir enlace'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                Navigator.of(hoja).pop();
                await Clipboard.setData(ClipboardData(text: url));
                if (context.mounted) avisoCorto(context, 'Enlace copiado.');
              },
              child: const Text('🔗 Copiar enlace'),
            ),
          ],
        ),
      ),
    ),
    ),
  );
}

/// Caché temporal en memoria (5 minutos) de archivos PDF/Excel ya descargados en la sesión, para que reenviar o volver
/// a compartir el mismo catálogo filtrado sea instantáneo sin volver a generarlo ni descargarlo.
final Map<String, ({String path, DateTime en})> _cacheArchivosCatalogo = {};

int _hashCortoUrl(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0x7FFFFFFF;
  }
  return h;
}

/// Baja el PDF (o el Excel, con [excel]) de [url] y lo manda como archivo con la hoja de compartir de Android.
/// Devuelve el motivo si no se pudo (el 422 de «más de 1500 productos» trae el suyo).
Future<String?> compartirPdf(Api api, String url, String nombre, String texto, {bool excel = false}) async {
  final tipo = excel ? 'el Excel' : 'el PDF';
  final mime = excel ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : 'application/pdf';
  try {
    final claveCache = '${api.token ?? ''}|$url';
    final previo = _cacheArchivosCatalogo[claveCache];
    if (previo != null && DateTime.now().difference(previo.en) < const Duration(minutes: 5)) {
      final fPrevio = File(previo.path);
      if (await fPrevio.exists() && await fPrevio.length() > 0) {
        await SharePlus.instance.share(ShareParams(files: [XFile(fPrevio.path, mimeType: mime)], text: texto, subject: texto));
        return null;
      }
    }

    final carpeta = await getTemporaryDirectory();
    final limpio = nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final subDir = Directory('${carpeta.path}/cat_exp_${_hashCortoUrl(claveCache).toRadixString(16)}');
    if (!await subDir.exists()) await subDir.create(recursive: true);
    final f = File('${subDir.path}/$limpio');
    await api.descargar(url, f, esperaRespuesta: const Duration(seconds: 90));
    _cacheArchivosCatalogo[claveCache] = (path: f.path, en: DateTime.now());
    if (_cacheArchivosCatalogo.length > 24) {
      _cacheArchivosCatalogo.remove(_cacheArchivosCatalogo.keys.first);
    }
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)], text: texto, subject: texto));
    return null;
  } on ApiError catch (e) {
    return e.sinRed ? '${e.avisoCorto}: no se pudo bajar $tipo.' : e.mensaje;
  } catch (_) {
    return 'No se pudo compartir $tipo.';
  }
}

/// Visor nativo offline para inspeccionar y exportar en PDF los productos guardados en una tarjeta `_Catalogo` del chat.
class VistaItemsCatalogoFichaPantalla extends StatefulWidget {
  const VistaItemsCatalogoFichaPantalla({
    super.key,
    required this.api,
    required this.snapshot,
    required this.preciosBuilder,
    required this.generarPdfLocal,
  });

  final Api api;
  final Map<String, dynamic> snapshot;
  final List<Widget> Function(Map<String, dynamic> item, Map<String, dynamic> snapshot) preciosBuilder;
  final Future<String?> Function() generarPdfLocal;

  @override
  State<VistaItemsCatalogoFichaPantalla> createState() => _VistaItemsCatalogoFichaPantallaState();
}

class _VistaItemsCatalogoFichaPantallaState extends State<VistaItemsCatalogoFichaPantalla> {
  final _buscar = TextEditingController();
  bool _exportando = false;

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _exportar() async {
    if (_exportando) return;
    setState(() => _exportando = true);
    final err = await widget.generarPdfLocal();
    if (!mounted) return;
    setState(() => _exportando = false);
    if (err != null) avisoCorto(context, err, mal: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final todos = aListaDeMapas(s['items']);
    final q = _buscar.text.trim().toLowerCase();
    final filtrados = q.isEmpty
        ? todos
        : todos.where((it) {
            final t = '${txt(it, 'nombre')} ${txt(it, 'sku')} ${txt(it, 'marca')}'.toLowerCase();
            return t.contains(q);
          }).toList();
    final total = aInt(s['total']) > 0 ? aInt(s['total']) : todos.length;
    final ubic = txt(s, 'ubicacion');

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        foregroundColor: pal.tinta,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ubic.isEmpty ? 'Productos del catálogo' : ubic, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
            Text('${filtrados.length} de $total productos', style: TextStyle(fontSize: 12, color: pal.gris)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Compartir PDF sin conexión',
            onPressed: _exportando ? null : _exportar,
            icon: _exportando
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.picture_as_pdf_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: TextField(
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Filtrar en esta tarjeta…',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
              ),
            ),
          ),
          if (total > todos.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Text(
                'Mostrando los primeros ${todos.length} productos guardados en esta tarjeta.',
                style: TextStyle(fontSize: 12, color: pal.gris),
              ),
            ),
          Expanded(
            child: filtrados.isEmpty
                ? Center(child: Text('Sin coincidencias.', style: TextStyle(color: pal.gris)))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 20),
                    itemCount: filtrados.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final it = filtrados[i];
                      final img = urlDelSitio(txt(it, 'imagen').isEmpty ? '/img/default.png' : txt(it, 'imagen'));
                      final stock = aNum(it['stock']);
                      final emp = _empaque(it);
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: pal.tarjeta,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: pal.borde),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 56,
                                height: 56,
                                color: pal.superficie,
                                child: FotoProductoCatalogo(api: widget.api, url: img, fit: BoxFit.contain, ancho: 56, alto: 56),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(txt(it, 'nombre'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                                  if (txt(it, 'sku').isNotEmpty || emp.isNotEmpty)
                                    Text(
                                      [if (txt(it, 'sku').isNotEmpty) txt(it, 'sku'), if (txt(it, 'marca').isNotEmpty) txt(it, 'marca'), if (emp.isNotEmpty) 'Pres: $emp'].join(' · '),
                                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                                    ),
                                  const SizedBox(height: 4),
                                  Wrap(spacing: 10, runSpacing: 4, children: widget.preciosBuilder(it, s)),
                                  const SizedBox(height: 3),
                                  Text(
                                    stock > 0 ? 'Stock: ${cantidad(stock)}${_enCajas(it, stock)}' : 'Sin stock',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: stock > 0 ? pal.oscuro(const Color(0xFF15803D)) : pal.oscuro(const Color(0xFFB91C1C))),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ── Trámites: solicitud de pago, presupuesto, egreso ──

