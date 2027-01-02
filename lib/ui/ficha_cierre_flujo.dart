import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/flujo_caja.dart';
import '../pantallas/visor_imagenes.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;
import 'flujo_caja_iconos.dart';
import 'flujo_caja_ui.dart' show fcAbrirPdfOSoporte;
import 'galeria_soportes.dart';

// La ficha «Cierre del flujo de caja» en el chat (app 0.9.39, 14 nov 2026), la `renderizarTarjetaCierreFlujo` de la web: el
// día del Flujo de Caja como quedó al cerrarlo (`App\Gastos\AvisoCierreFlujo::ficha`). Sale por las Reglas de notificación
// (eventos `cierre_flujo.cerrado` y `.revertido`) desde que el cierre es obligatorio (13 nov 2026). Todo viene ya escrito
// en el snapshot («Bs 1.500.000,00»): aquí solo se acomoda. En el hilo de comentarios llega la de hoy (`fichaActual`), con
// los movimientos que entraron después del cierre.

const _verde = Color(0xFF15803D);
const _rojo = Color(0xFFB91C1C);
const _ambar = Color(0xFFB45309);
const _teal = Color(0xFF0F766E);
const _verdeEfectivo = Color(0xFF065F46);
const _azulEfectivo = Color(0xFF0369A1);
const _oscuro = Color(0xFF0F172A);
const _letra = Color(0xFF1E293B);
const _gris = Color(0xFF64748B);
const _raya = Color(0xFFEEF2F7);
const _cifras = [FontFeature.tabularFigures()];

String _urlApiCobros(String relativa) {
  final r = relativa.trim();
  if (r.startsWith('/gastos/cierre-cobros-efectivo/')) return '$apiBase$r';
  return r.startsWith('http://') || r.startsWith('https://') ? r : urlDelSitio(r);
}

Future<void> _bajarYAbrirPdfCobros(BuildContext context, Api api, String relativa, String nombreArchivo) async {
  final url = _urlApiCobros(relativa);
  if (!url.startsWith('$apiBase/gastos/cierre-cobros-efectivo/')) {
    await abrirEnlace(context, url);
    return;
  }
  final mensajero = ScaffoldMessenger.maybeOf(context);
  try {
    final dir = await getTemporaryDirectory();
    final limpio = nombreArchivo.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final f = await api.descargar(url, File('${dir.path}/$limpio'));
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
      ..showSnackBar(const SnackBar(content: Text('No se pudo abrir el PDF.')));
  }
}

/// Cuántos movimientos se ven antes de «Ver los N restantes», como la web.
const movimientosALaVista = 5;

/// «Bs 1.500,00» → «1.500,00»: en la tabla de totales la moneda ya la dice la fila.
String _sinMoneda(String v) => v.replaceFirst(RegExp(r'^\s*(Bs\.?|\$|USD)\s*'), '').trim();

/// «0,00», «0» o vacío: lo que no se movió va en gris.
bool _esCero(String v) => RegExp(r'^[0.,\s]*$').hasMatch(_sinMoneda(v));

class TarjetaCierreFlujo extends StatefulWidget {
  const TarjetaCierreFlujo({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  State<TarjetaCierreFlujo> createState() => _TarjetaCierreFlujoState();
}

class _TarjetaCierreFlujoState extends State<TarjetaCierreFlujo> {
  bool _todos = false;

  List<Soporte> _recogerSoportesFlujo(BuildContext context, Map<String, dynamic> s) {
    final vistos = <String>{};
    final out = <Soporte>[];
    void agregar(String rawUrl, {bool pdf = false}) {
      final url = urlDelSitio(rawUrl);
      if (url.isEmpty || !vistos.add(url)) return;
      final esDocPdf = pdf || esPdf(url);
      out.add(Soporte(
        imagen: esDocPdf ? null : NetworkImage(url),
        pdf: esDocPdf,
        alAbrirAparte: () => abrirEnlace(context, url),
      ));
    }

    for (final sp in aListaDeMapas(s['soportes_reales'])) {
      agregar(txt(sp, 'url'), pdf: aBool(sp['pdf']));
    }
    for (final clave in const ['soportes', 'fotos']) {
      final lista = s[clave];
      if (lista is! List) continue;
      for (final item in lista) {
        if (item is String) {
          agregar(item);
        } else if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          agregar(txt(m, 'url').isNotEmpty ? txt(m, 'url') : txt(m, 'foto'), pdf: aBool(m['pdf']));
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ficha.snapshot;
    final esCobrosEfectivo = widget.ficha.entidadTipo == 'cierre_cobros_efectivo' || txt(s, 'subformato') == 'cierre_cobros_efectivo';
    if (esCobrosEfectivo) return _construirCobrosEfectivo(context, s);
    final revertido = aBool(s['revertido']) || txt(s, 'evento') == 'revertido';
    final cabecera = aColor(s['color_cab']) ?? (revertido ? _ambar : _teal);
    final titulo = txt(s, 'titulo').isEmpty ? 'Cierre del flujo de caja' : txt(s, 'titulo');
    final id = aInt(s['id']) > 0 ? aInt(s['id']) : widget.ficha.entidadId;
    final n = aInt(s['n']);
    final sub = [
      if (id > 0) 'Cierre #$id',
      if (txt(s, 'tasa').isNotEmpty) 'Tasa ${txt(s, 'tasa')} Bs/\$',
      '$n movimiento${n == 1 ? '' : 's'}',
    ].join(' · ');
    final canales = aListaDeMapas(s['canales']);
    final movs = aListaDeMapas(s['movimientos']);
    final posteriores = aListaDeMapas(s['posteriores']);
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final restantes = movs.length - movimientosALaVista;
    final soportesGal = _recogerSoportesFlujo(context, s);

    return CajaFicha(
      key: const ValueKey('ficha_cierre_flujo'),
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // `.ccj-cab`.
          Container(
            color: cabecera,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              '${txt(s, 'emoji').isEmpty ? (revertido ? '⏪' : '🔒') : txt(s, 'emoji')} ${titulo.toUpperCase()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.3),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (soportesGal.isNotEmpty)
                  GaleriaSoportes(
                    key: const ValueKey('ficha_cierre_flujo_fotos'),
                    soportes: soportesGal,
                    titulo: 'Soporte',
                  ),
                Text(
                  txt(s, 'subtitulo_dia').isNotEmpty
                      ? txt(s, 'subtitulo_dia')
                      : 'Flujo de caja del día ${txt(s, 'fecha')}'.trim(),
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3, color: pal.oscuro(_oscuro)),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(sub, style: TextStyle(fontSize: 12, color: pal.oscuro(_gris), fontFeatures: _cifras)),
                ),
                if (revertido)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Sello('CIERRE REVERTIDO', tonoAmbar, key: const ValueKey('cierre_flujo_revertido')),
                  ),
                if (txt(s, 'motivo').isNotEmpty)
                  _Recuadro(
                    fondo: const Color(0xFFFFFBEB),
                    borde: const Color(0xFFFDE68A),
                    child: Text.rich(
                      TextSpan(children: [
                        const TextSpan(text: 'Motivo de la reapertura: ', style: TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(text: txt(s, 'motivo')),
                      ]),
                      style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                  ),
                _Totales(totales: aMapa(s['totales'])),
                if (canales.isNotEmpty) ...[
                  const _Seccion('Saldos finales por canal'),
                  for (final k in canales) _FilaCanal(k),
                ],
                if (aListaDeMapas(s['soportes_reales']).isNotEmpty) ...[
                  _Seccion('Soportes adjuntos (${aListaDeMapas(s['soportes_reales']).length})'),
                  for (final sp in aListaDeMapas(s['soportes_reales']))
                    if (txt(sp, 'url').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: BotonFicha(
                          texto: '📎 ${txt(sp, 'etiqueta').isEmpty ? 'Ver soporte' : txt(sp, 'etiqueta')}${txt(sp, 'monto').isEmpty ? '' : ' · ${txt(sp, 'monto')}'}',
                          etiqueta: 'Abrir soporte adjunto del cierre',
                          color: _teal,
                          claro: true,
                          alto: 40,
                          alTocar: () => fcAbrirPdfOSoporte(context, widget.c.api, txt(sp, 'url'), nombreSugerido: 'soporte_cierre_$id.pdf'),
                        ),
                      ),
                ],
                if (movs.isNotEmpty) ...[
                  _Seccion('Movimientos del día (${movs.length})'),
                  for (final x in movs.take(movimientosALaVista)) _FilaMovimiento(x),
                  if (restantes > 0) ...[
                    AnimatedSize(
                      duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _todos
                          ? Column(children: [for (final x in movs.skip(movimientosALaVista)) _FilaMovimiento(x)])
                          : const SizedBox(width: double.infinity),
                    ),
                    TextButton(
                      key: const ValueKey('cierre_flujo_ver_mas'),
                      onPressed: () => setState(() => _todos = !_todos),
                      style: TextButton.styleFrom(
                        foregroundColor: pal.oscuro(azulPedido),
                        minimumSize: const Size(64, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        alignment: Alignment.centerLeft,
                      ),
                      // La letra en el texto: un `textStyle` del botón reemplaza entero el del tema y se pierde la Inter.
                      child: Text(
                        _todos ? 'Ver menos' : (restantes == 1 ? 'Ver 1 más' : 'Ver los $restantes restantes'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ],
                if (posteriores.isNotEmpty) ...[
                  _Seccion('Movimientos posteriores al cierre (${posteriores.length})', color: _ambar),
                  for (final x in posteriores) _FilaMovimiento(x, posterior: true),
                ],
                if (txt(s, 'observacion').isNotEmpty)
                  _Recuadro(
                    child: Text('📝 ${txt(s, 'observacion')}', style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(_letra))),
                  ),
                if (txt(s, 'soporte').isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_soporte'),
                    texto: 'Abrir el soporte PDF',
                    etiqueta: 'Abrir el soporte PDF del cierre',
                    color: _teal,
                    alto: 44,
                    alTocar: () => fcAbrirPdfOSoporte(context, widget.c.api, txt(s, 'soporte'), nombreSugerido: 'cierre_flujo_$id.pdf'),
                  ),
                if (txt(s, 'link').isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_ver_flujo'),
                    texto: 'Ver en Flujo de Caja',
                    etiqueta: 'Ver este día en Flujo de Caja',
                    color: _teal,
                    claro: true,
                    alto: 44,
                    alTocar: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => FlujoCajaPantalla(
                          api: widget.c.api,
                          fechaInicial: txt(s, 'fecha').isNotEmpty ? txt(s, 'fecha') : null,
                        ),
                      ),
                    ),
                  ),
                // `.ccj-pie`: quién (en negrita) y cuándo.
                if (txt(s, 'quien').isNotEmpty || txt(s, 'cuando').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Text.rich(
                      TextSpan(children: [
                        if (txt(s, 'quien').isNotEmpty) ...[
                          TextSpan(text: txt(s, 'quien'), style: TextStyle(fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                          if (txt(s, 'cuando').isNotEmpty) const TextSpan(text: ' · '),
                        ],
                        TextSpan(text: txt(s, 'cuando')),
                      ]),
                      style: TextStyle(fontSize: 12, height: 1.4, color: pal.oscuro(_gris)),
                    ),
                  ),
                widget.comentar,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirCobrosEfectivo(BuildContext context, Map<String, dynamic> s) {
    final revertido = aBool(s['revertido']) || txt(s, 'evento') == 'revertido';
    final cabecera = aColor(s['color_cab']) ?? (revertido ? _ambar : _verdeEfectivo);
    final titulo = txt(s, 'titulo').isEmpty ? 'Cierre de cobros en efectivo' : txt(s, 'titulo');
    final id = aInt(s['cierre_id']) > 0 ? aInt(s['cierre_id']) : (aInt(s['id']) > 0 ? aInt(s['id']) : widget.ficha.entidadId);
    final cobros = aListaDeMapas(s['cobros']);
    final sops = aListaDeMapas(s['soportes']).isNotEmpty ? aListaDeMapas(s['soportes']) : aListaDeMapas(s['soportes_reales']);
    final n = s['n_cobros'] != null ? aInt(s['n_cobros']) : (s['n'] != null ? aInt(s['n']) : cobros.length);
    final totEf = aMapa(s['totales_efectivo']);
    final tots = aMapa(s['totales']);
    final declUsd = txt(totEf, 'declarado_usd').isNotEmpty ? txt(totEf, 'declarado_usd') : (txt(tots, 'ingresos_usd').isNotEmpty ? txt(tots, 'ingresos_usd') : r'$ 0,00');
    final declBs = txt(totEf, 'declarado_bs').isNotEmpty ? txt(totEf, 'declarado_bs') : (txt(tots, 'ingresos_bs').isNotEmpty ? txt(tots, 'ingresos_bs') : 'Bs 0,00');
    final cerradoPor = txt(s, 'cerrado_por').isNotEmpty ? txt(s, 'cerrado_por') : (txt(s, 'quien').isNotEmpty ? txt(s, 'quien') : 'Administración');
    final cerradoEn = txt(s, 'cerrado_en').isNotEmpty ? txt(s, 'cerrado_en') : txt(s, 'cuando');
    final restantes = cobros.length - 6;
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final soportePdf = txt(s, 'soporte');
    final link = txt(s, 'link');
    final sopsImg = [
      for (final sp in sops)
        if (txt(sp, 'url').isNotEmpty && !aBool(sp['es_pdf'])) sp,
    ];

    return CajaFicha(
      key: const ValueKey('ficha_cierre_cobros_efectivo'),
      recortar: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: cabecera,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${txt(s, 'emoji').isEmpty ? '💵' : txt(s, 'emoji')} ${titulo.toUpperCase()}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                  ),
                ),
                if (id > 0) Text('#$id', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txt(s, 'subtitulo_dia').isNotEmpty ? txt(s, 'subtitulo_dia') : 'Cobros en efectivo · ${txt(s, 'fecha')}'.trim(),
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.3, color: pal.oscuro(_oscuro)),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    n == 0 ? 'Sin cobros recibidos · Cierre en \$ 0,00' : '$n cobro${n == 1 ? '' : 's'} recibido${n == 1 ? '' : 's'}',
                    style: TextStyle(fontSize: 12, color: pal.oscuro(_gris), fontFeatures: _cifras),
                  ),
                ),
                _Recuadro(
                  fondo: const Color(0xFFF0FDF4),
                  borde: const Color(0xFFBBF7D0),
                  child: Text.rich(
                    TextSpan(children: [
                      const TextSpan(text: 'Cerró: ', style: TextStyle(fontWeight: FontWeight.w800)),
                      TextSpan(text: '$cerradoPor${cerradoEn.isEmpty ? '' : ' · $cerradoEn'}'),
                    ]),
                    style: TextStyle(fontSize: 12, height: 1.35, color: pal.oscuro(const Color(0xFF166534))),
                  ),
                ),
                if (revertido) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Sello('CIERRE REVERTIDO', tonoAmbar, key: const ValueKey('cierre_flujo_revertido')),
                  ),
                  if (txt(s, 'motivo').isNotEmpty)
                    _Recuadro(
                      fondo: const Color(0xFFFFFBEB),
                      borde: const Color(0xFFFDE68A),
                      child: Text.rich(
                        TextSpan(children: [
                          const TextSpan(text: 'Revertido: ', style: TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: txt(s, 'motivo')),
                        ]),
                        style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                      ),
                    ),
                ],
                Padding(
                  padding: const EdgeInsets.only(top: 9),
                  child: Row(
                    children: [
                      Expanded(child: _CajaEfectivo(etiqueta: 'Dólares en efectivo', valor: declUsd, color: _verdeEfectivo)),
                      const SizedBox(width: 7),
                      Expanded(child: _CajaEfectivo(etiqueta: 'Bolívares en efectivo', valor: declBs, color: _azulEfectivo)),
                    ],
                  ),
                ),
                if (cobros.isNotEmpty) ...[
                  _Seccion('Cobros recibidos (${cobros.length})'),
                  for (final c in cobros.take(6)) _FilaCobroEfectivo(c: c, alVer: () => _abrirCobro(context, aInt(c['id']))),
                  if (restantes > 0) ...[
                    AnimatedSize(
                      duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _todos
                          ? Column(children: [for (final c in cobros.skip(6)) _FilaCobroEfectivo(c: c, alVer: () => _abrirCobro(context, aInt(c['id'])))])
                          : const SizedBox(width: double.infinity),
                    ),
                    TextButton(
                      key: const ValueKey('cierre_flujo_ver_mas'),
                      onPressed: () => setState(() => _todos = !_todos),
                      style: TextButton.styleFrom(
                        foregroundColor: pal.oscuro(azulPedido),
                        minimumSize: const Size(64, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        alignment: Alignment.centerLeft,
                      ),
                      child: Text(_todos ? 'Ver menos' : 'Ver $restantes cobro${restantes == 1 ? '' : 's'} más', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ],
                if (sops.isNotEmpty) ...[
                  _Seccion('Imágenes de soporte (${sops.length})'),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < sops.length; i++)
                          if (txt(sops[i], 'url').isNotEmpty)
                            aBool(sops[i]['es_pdf'])
                                ? ActionChip(
                                    avatar: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                                    label: Text(txt(sops[i], 'etiqueta').isEmpty ? 'Soporte PDF' : txt(sops[i], 'etiqueta'), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                    onPressed: () => _bajarYAbrirPdfCobros(context, widget.c.api, txt(sops[i], 'url'), 'soporte_cierre_${id}_$i.pdf'),
                                  )
                                : GestureDetector(
                                    onTap: () {
                                      final imgs = [for (final x in sopsImg) NetworkImage(_urlApiCobros(txt(x, 'url')), headers: widget.c.api.cabeceras)];
                                      final idx = sopsImg.indexOf(sops[i]);
                                      verImagenes(context, imgs, inicial: idx >= 0 ? idx : 0, titulo: txt(sops[i], 'etiqueta').isEmpty ? 'Soporte #$id' : txt(sops[i], 'etiqueta'));
                                    },
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: FotoDeRed(_urlApiCobros(txt(sops[i], 'url')), alto: 64, ancho: 64, cabeceras: widget.c.api.cabeceras),
                                    ),
                                  ),
                      ],
                    ),
                  ),
                ],
                if (txt(s, 'observacion').isNotEmpty)
                  _Recuadro(
                    child: Text('📝 ${txt(s, 'observacion')}', style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(_letra))),
                  ),
                if (soportePdf.isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_soporte'),
                    texto: 'Soporte PDF',
                    etiqueta: 'Abrir el soporte PDF del cierre',
                    color: _verdeEfectivo,
                    alto: 42,
                    alTocar: () => _bajarYAbrirPdfCobros(context, widget.c.api, soportePdf, 'cierre_cobros_efectivo_$id.pdf'),
                  ),
                if (link.isNotEmpty)
                  BotonFicha(
                    key: const ValueKey('cierre_flujo_ver_flujo'),
                    texto: 'Ver en Flujo de Caja',
                    etiqueta: 'Ver este día en Flujo de Caja',
                    color: _verdeEfectivo,
                    claro: true,
                    alto: 42,
                    alTocar: () => abrirEnlace(context, urlDelSitio(link)),
                  ),
                widget.comentar,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _abrirCobro(BuildContext context, int cobroId) async {
    if (cobroId <= 0) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _HojaDetalleCobroEfectivo(api: widget.c.api, cobroId: cobroId),
    );
  }
}

/// `.ccj-sec`: el nombre de un bloque, en mayúsculas pequeñas.
class _Seccion extends StatelessWidget {
  const _Seccion(this.texto, {this.color = _gris});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 3),
      child: Semantics(
        header: true,
        child: Text(texto.toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(color))),
      ),
    );
  }
}

class _Recuadro extends StatelessWidget {
  const _Recuadro({required this.child, this.fondo = const Color(0xFFF8FAFC), this.borde = const Color(0xFFE2E8F0)});

  final Widget child;
  final Color fondo;
  final Color borde;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.claro(borde))),
      child: child,
    );
  }
}

/// Lo que entró y salió en el día, en bolívares y en dólares: una tabla de dos por dos, la moneda en la fila.
class _Totales extends StatelessWidget {
  const _Totales({required this.totales});

  final Map<String, dynamic> totales;

  @override
  Widget build(BuildContext context) {
    final cab = TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(_gris));
    Widget valor(String v, Color color) {
      final cero = _esCero(v);
      return Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              _sinMoneda(v).isEmpty ? '0,00' : _sinMoneda(v),
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: cero ? FontWeight.w600 : FontWeight.w800,
                color: pal.oscuro(cero ? _gris : color),
                fontFeatures: _cifras,
              ),
            ),
          ),
        ),
      );
    }

    Widget fila(String moneda, String ingresos, String egresos, {bool raya = true}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: BoxDecoration(border: raya ? Border(top: BorderSide(color: pal.claro(_raya))) : null),
          child: Row(
            children: [
              SizedBox(width: 38, child: Text(moneda, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_letra)))),
              valor(ingresos, _verde),
              const SizedBox(width: 10),
              valor(egresos, _rojo),
            ],
          ),
        );

    return Container(
      key: const ValueKey('cierre_flujo_totales'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 4),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 38),
              Expanded(child: Text('INGRESOS', textAlign: TextAlign.right, style: cab)),
              const SizedBox(width: 10),
              Expanded(child: Text('EGRESOS', textAlign: TextAlign.right, style: cab)),
            ],
          ),
          const SizedBox(height: 2),
          fila('Bs', txt(totales, 'ingresos_bs'), txt(totales, 'egresos_bs'), raya: false),
          fila('USD', txt(totales, 'ingresos_usd'), txt(totales, 'egresos_usd')),
        ],
      ),
    );
  }
}

/// Un canal: su nombre, lo que se movió en el día (si se movió) y cómo quedó, en rojo si quedó en negativo.
class _FilaCanal extends StatelessWidget {
  const _FilaCanal(this.k);

  final Map<String, dynamic> k;

  @override
  Widget build(BuildContext context) {
    final negativo = aBool(k['negativo']);
    final n = aInt(k['n']);
    final movido = [
      if (n > 0) '$n mov.',
      if (!_esCero(txt(k, 'ingresos'))) '+${_sinMoneda(txt(k, 'ingresos'))}',
      if (!_esCero(txt(k, 'egresos'))) '−${_sinMoneda(txt(k, 'egresos'))}',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(_raya)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FcIconoBanco.deCanal(k, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(k, 'nombre'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.oscuro(_letra))),
                if (movido.isNotEmpty) Text(movido, style: TextStyle(fontSize: 11, color: pal.oscuro(_gris), fontFeatures: _cifras)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            txt(k, 'final'),
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: negativo ? pal.oscuro(_rojo) : pal.oscuro(_letra), fontFeatures: _cifras),
          ),
        ],
      ),
    );
  }
}

/// Un movimiento: la hora, qué fue y, debajo, cuánto (verde si entró, rojo si salió) con su tipo y su canal. Uno de
/// después del cierre va sobre ámbar claro.
class _FilaMovimiento extends StatelessWidget {
  const _FilaMovimiento(this.x, {this.posterior = false});

  final Map<String, dynamic> x;
  final bool posterior;

  @override
  Widget build(BuildContext context) {
    final entra = aBool(x['entra']);
    final que = txt(x, 'descripcion').isEmpty ? txt(x, 'tipo') : txt(x, 'descripcion');
    final datos = [txt(x, 'tipo'), txt(x, 'canal')].where((t) => t.isNotEmpty && t != que).join(' · ');
    return Container(
      padding: EdgeInsets.symmetric(vertical: 5, horizontal: posterior ? 6 : 0),
      decoration: BoxDecoration(
        color: posterior ? pal.claro(const Color(0xFFFFFBEB)) : null,
        border: Border(top: BorderSide(color: pal.claro(_raya))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Crece con la letra del teléfono: a 42 fijos, al 130 % «16:20» se partía en «16:2» y «0».
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(42),
            child: Text(
              txt(x, 'hora').isEmpty ? '—' : txt(x, 'hora'),
              softWrap: false,
              style: TextStyle(fontSize: 11.5, color: pal.oscuro(_gris), fontFeatures: _cifras),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(que, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(_letra))),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(
                      text: '${entra ? '+' : '−'} ${txt(x, 'monto')}',
                      style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(entra ? _verde : _rojo)),
                    ),
                    if (datos.isNotEmpty) TextSpan(text: ' · $datos', style: TextStyle(color: pal.oscuro(_gris))),
                  ]),
                  style: const TextStyle(fontSize: 11.5, height: 1.35, fontFeatures: _cifras),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CajaEfectivo extends StatelessWidget {
  const _CajaEfectivo({required this.etiqueta, required this.valor, required this.color});

  final String etiqueta;
  final String valor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta.toUpperCase(), style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: pal.oscuro(_gris))),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(valor, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.oscuro(color), fontFeatures: _cifras)),
          ),
        ],
      ),
    );
  }
}

class _FilaCobroEfectivo extends StatelessWidget {
  const _FilaCobroEfectivo({required this.c, required this.alVer});

  final Map<String, dynamic> c;
  final VoidCallback alVer;

  @override
  Widget build(BuildContext context) {
    final cid = aInt(c['id']);
    final meta = [
      txt(c, 'hora_12').isNotEmpty ? txt(c, 'hora_12') : txt(c, 'hora'),
      if (txt(c, 'facturas_label').isNotEmpty) 'Fact. ${txt(c, 'facturas_label')}',
      if (txt(c, 'recibido_por').isNotEmpty) 'Recibió ${txt(c, 'recibido_por')}',
    ].where((x) => x.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.claro(_raya)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('#$cid · ${txt(c, 'cliente').isEmpty ? 'Cliente' : txt(c, 'cliente')}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
                if (meta.isNotEmpty)
                  Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: pal.oscuro(_gris))),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            txt(c, 'monto_texto').isEmpty ? r'$ 0,00' : txt(c, 'monto_texto'),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_verdeEfectivo), fontFeatures: _cifras),
          ),
          if (cid > 0) ...[
            const SizedBox(width: 6),
            OutlinedButton(
              key: ValueKey('ccef_ver_$cid'),
              onPressed: alVer,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                side: BorderSide(color: pal.borde),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text('Ver', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(_oscuro))),
            ),
          ],
        ],
      ),
    );
  }
}

class _HojaDetalleCobroEfectivo extends StatefulWidget {
  const _HojaDetalleCobroEfectivo({required this.api, required this.cobroId});

  final Api api;
  final int cobroId;

  @override
  State<_HojaDetalleCobroEfectivo> createState() => _HojaDetalleCobroEfectivoState();
}

class _HojaDetalleCobroEfectivoState extends State<_HojaDetalleCobroEfectivo> {
  Map<String, dynamic>? _cb;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/gastos/cierre-cobros-efectivo/cobro/${widget.cobroId}'));
      if (mounted) setState(() => _cb = aMapa(r['cobro']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cb = _cb;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (_, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('💵 Detalle del Cobro #${widget.cobroId}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
          if (cb == null || cb.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar),
            )
          else ..._contenido(cb),
        ],
      ),
    );
  }

  List<Widget> _contenido(Map<String, dynamic> cb) {
    final cli = aMapa(cb['cliente']);
    final pasos = aListaDeMapas(cb['pasos']);
    final facts = aListaDeMapas(cb['facturas']);
    final fotos = [
      for (final u in (cb['comprobantes_urls'] is List ? cb['comprobantes_urls'] as List : const []))
        if (aTexto(u).trim().isNotEmpty) aTexto(u).trim(),
    ];
    final dolEfec = aNum(cb['dolares_efectivo']);
    final bsEfec = aNum(cb['bs_efectivo']);
    final tasa = aNum(cb['tasa']);
    final meta = [
      txt(cb, 'metodo_label'),
      if (txt(cb, 'fecha_pago').isNotEmpty) 'Pagó: ${txt(cb, 'fecha_pago')}',
      if (txt(cb, 'vendedor').isNotEmpty) 'Vend.: ${txt(cb, 'vendedor')}',
    ].where((x) => x.isNotEmpty).join(' · ');
    final pdfRel = txt(cb, 'comprobante_pdf_url');
    final cxc2 = txt(cb, 'cxc2_url');
    return [
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(cli, 'nombre').isEmpty ? 'Cliente' : txt(cli, 'nombre'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                if (meta.isNotEmpty) Text(meta, style: TextStyle(fontSize: 12, color: pal.gris)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('\$ ${aNum(cb['total_usd']).toStringAsFixed(2).replaceFirst('.', ',')}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.oscuro(_verdeEfectivo), fontFeatures: _cifras)),
              if (txt(cb, 'estado_label').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Pastilla(txt(cb, 'estado_label'), fondo: const Color(0xFFDCFCE7), letra: const Color(0xFF166534)),
                ),
            ],
          ),
        ],
      ),
      if (dolEfec > 0 || bsEfec > 0 || txt(cb, 'ref').isNotEmpty)
        _Recuadro(
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              if (dolEfec > 0)
                Text('\$ Efectivo: \$ ${dolEfec.toStringAsFixed(2).replaceFirst('.', ',')}',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(_verdeEfectivo), fontFeatures: _cifras)),
              if (bsEfec > 0)
                Text(
                  'Bs Efectivo: Bs ${bsEfec.toStringAsFixed(2).replaceFirst('.', ',')}${tasa > 0 ? ' (Tasa ${tasa.toStringAsFixed(2).replaceFirst('.', ',')})' : ''}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(_azulEfectivo), fontFeatures: _cifras),
                ),
              if (txt(cb, 'ref').isNotEmpty) Text('Ref: ${txt(cb, 'ref')}', style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
            ],
          ),
        ),
      if (pasos.isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in pasos)
              Container(
                width: 156,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: pal.claro(aBool(p['hecho']) ? const Color(0xFFF0FDF4) : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: pal.claro(aBool(p['hecho']) ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0))),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${aBool(p['hecho']) ? '✓ ' : '○ '}${txt(p, 'label')}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(aBool(p['hecho']) ? const Color(0xFF166534) : _letra))),
                    Text(
                      [txt(p, 'quien'), if (txt(p, 'fecha').isNotEmpty) txt(p, 'fecha').substring(0, txt(p, 'fecha').length.clamp(0, 16))].where((x) => x.isNotEmpty).join(' · ').isEmpty
                          ? 'Pendiente'
                          : [txt(p, 'quien'), if (txt(p, 'fecha').isNotEmpty) txt(p, 'fecha').substring(0, txt(p, 'fecha').length.clamp(0, 16))].where((x) => x.isNotEmpty).join(' · '),
                      style: TextStyle(fontSize: 11, color: pal.gris),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
      if (facts.isNotEmpty) ...[
        _Seccion('Facturas (${facts.length})'),
        Container(
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: pal.borde)),
          child: Column(
            children: [
              for (final f in facts)
                ListTile(
                  dense: true,
                  title: Text(
                    'Fact. ${txt(f, 'numero')}${f['monto'] != null ? ' · \$ ${aNum(f['monto']).toStringAsFixed(2).replaceFirst('.', ',')}' : ''}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  trailing: txt(f, 'url_impresa').isNotEmpty
                      ? TextButton(
                          onPressed: () => abrirEnlace(context, urlDelSitio(txt(f, 'url_impresa'))),
                          child: const Text('Ver factura ↗'),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ],
      if (fotos.isNotEmpty) ...[
        _Seccion('Comprobantes del cobro (${fotos.length})'),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < fotos.length; i++)
                GestureDetector(
                  onTap: () => verImagenes(
                    context,
                    [for (final u in fotos) NetworkImage(_urlApiCobros(u), headers: widget.api.cabeceras)],
                    inicial: i,
                    titulo: 'Comprobante #${i + 1}',
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: FotoDeRed(_urlApiCobros(fotos[i]), alto: 74, ancho: 74, cabeceras: widget.api.cabeceras),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (pdfRel.isNotEmpty)
        BotonFicha(
          texto: 'Comprobante PDF',
          etiqueta: 'Abrir comprobante PDF del cobro',
          color: _verdeEfectivo,
          alto: 42,
          alTocar: () => _bajarYAbrirPdfCobros(context, widget.api, pdfRel, 'cobro_${widget.cobroId}.pdf'),
        ),
      if (cxc2.isNotEmpty)
        BotonFicha(
          texto: 'Abrir en CxC2',
          etiqueta: 'Abrir este cobro en CxC2',
          color: _verdeEfectivo,
          claro: true,
          alto: 42,
          alTocar: () => abrirEnlace(context, urlDelSitio(cxc2)),
        ),
    ];
  }
}
