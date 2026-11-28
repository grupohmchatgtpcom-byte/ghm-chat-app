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

  /// [formato]: '' (el catálogo en la web), 'pdf' o 'excel' (31 oct 2026, la misma ruta del PDF con otro nombre:
  /// `/catalogo-publico/excel` con el mismo enlace firmado; un .xlsx con foto, SKU y un precio por columna).
  Future<void> _compartir(BuildContext context, Map<String, dynamic> s, String formato) async {
    final q = txt(s, 'enlace');
    if (q.isEmpty) {
      avisoCorto(context, 'Esta ficha no trae enlace');
      return;
    }
    final donde = txt(s, 'ubicacion');
    final url = '$servidor/catalogo-publico${formato.isEmpty ? '' : '/$formato'}?$q';
    final excel = formato == 'excel';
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
            child: Container(color: pal.superficie, height: 150, width: double.infinity, child: FotoDeRed(img(it), fit: BoxFit.contain)),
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
                    child: Container(color: pal.tarjeta, width: 40, height: 40, child: FotoDeRed(img(it), fit: BoxFit.contain)),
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
                        final error = await compartirPdf(pdf, url, nombrePdf, texto, excel: excel);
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

/// Baja el PDF (o el Excel, con [excel]) de [url] y lo manda como archivo con la hoja de compartir de Android.
/// Devuelve el motivo si no se pudo (el 422 de «más de 1500 productos» trae el suyo).
Future<String?> compartirPdf(Api api, String url, String nombre, String texto, {bool excel = false}) async {
  final tipo = excel ? 'el Excel' : 'el PDF';
  try {
    final carpeta = await getTemporaryDirectory();
    final limpio = nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final f = File('${carpeta.path}/$limpio');
    await api.descargar(url, f);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: excel ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' : 'application/pdf')], text: texto, subject: texto));
    return null;
  } on ApiError catch (e) {
    return e.sinRed ? '${e.avisoCorto}: no se pudo bajar $tipo.' : e.mensaje;
  } catch (_) {
    return 'No se pudo compartir $tipo.';
  }
}

// ── Trámites: solicitud de pago, presupuesto, egreso ──

