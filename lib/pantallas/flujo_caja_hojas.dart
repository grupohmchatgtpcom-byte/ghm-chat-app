import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart' show avisoCorto, txt;
import '../ui/flujo_caja_iconos.dart';
import '../ui/flujo_caja_ui.dart';
import 'comentarios.dart';
import 'egresos.dart';

/// Archivo elegido en el teléfono (foto o PDF) listo para subirse.
class FcArchivoLocal {
  const FcArchivoLocal({
    required this.archivo,
    required this.nombre,
    required this.esPdf,
    this.mime,
  });

  final File archivo;
  final String nombre;
  final bool esPdf;
  final String? mime;
}

const _canalesSoportesReales = <({String nombre, String moneda})>[
  (nombre: 'BDV', moneda: 'bs'),
  (nombre: 'Banesco Vzla', moneda: 'bs'),
  (nombre: 'Bs efectivo', moneda: 'bs'),
  (nombre: 'Bancos varios', moneda: 'bs'),
  (nombre: '\$ efectivo', moneda: 'usd'),
  (nombre: 'Zelle', moneda: 'usd'),
  (nombre: 'Binance', moneda: 'usd'),
  (nombre: 'Banesco Panamá', moneda: 'usd'),
  (nombre: 'Cashea', moneda: 'usd'),
  (nombre: 'Factura general', moneda: 'bs'),
];

String _mimeDeNombre(String nombre, bool esPdf) {
  if (esPdf) return 'application/pdf';
  final lower = nombre.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  return 'image/jpeg';
}

/// Selector nativo estilo iOS Action Sheet para elegir Cámara, Galería o PDF.
Future<FcArchivoLocal?> _elegirArchivo(BuildContext context, {bool permitirPdf = true}) async {
  final p = FcPaleta.of(context);
  final opcion = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FcGrupo(
              padding: EdgeInsets.zero,
              radio: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _OpcionAccionSheet(
                    icono: Icons.camera_alt_rounded,
                    etiqueta: 'Tomar foto con cámara',
                    color: p.tint,
                    alTocar: () => Navigator.of(ctx).pop('camara'),
                  ),
                  Divider(height: 0.75, thickness: 0.75, color: p.sep),
                  _OpcionAccionSheet(
                    icono: Icons.photo_library_rounded,
                    etiqueta: 'Elegir de galería',
                    color: p.tint,
                    alTocar: () => Navigator.of(ctx).pop('galeria'),
                  ),
                  if (permitirPdf) ...[
                    Divider(height: 0.75, thickness: 0.75, color: p.sep),
                    _OpcionAccionSheet(
                      icono: Icons.picture_as_pdf_rounded,
                      etiqueta: 'Adjuntar documento PDF',
                      color: p.redInk,
                      alTocar: () => Navigator.of(ctx).pop('pdf'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            FcGrupo(
              padding: EdgeInsets.zero,
              radio: 16,
              child: _OpcionAccionSheet(
                etiqueta: 'Cancelar',
                color: p.label,
                negrita: true,
                alTocar: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (opcion == null || !context.mounted) return null;

  if (opcion == 'camara' || opcion == 'galeria') {
    final x = await pedirFoto(
      context,
      opcion == 'camara' ? ImageSource.camera : ImageSource.gallery,
    );
    if (x == null) return null;
    final nom = x.name.isNotEmpty ? x.name : 'soporte.jpg';
    return FcArchivoLocal(
      archivo: File(x.path),
      nombre: nom,
      esPdf: false,
      mime: _mimeDeNombre(nom, false),
    );
  }

  final res = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
  );
  final path = res?.files.single.path;
  if (path == null || path.isEmpty) return null;
  final nom = res!.files.single.name;
  final esPdf = nom.toLowerCase().endsWith('.pdf');
  return FcArchivoLocal(
    archivo: File(path),
    nombre: nom,
    esPdf: esPdf,
    mime: _mimeDeNombre(nom, esPdf),
  );
}

class _OpcionAccionSheet extends StatelessWidget {
  const _OpcionAccionSheet({
    required this.etiqueta,
    required this.color,
    required this.alTocar,
    this.icono,
    this.negrita = false,
  });

  final IconData? icono;
  final String etiqueta;
  final Color color;
  final bool negrita;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: alTocar,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icono != null) ...[
              Icon(icono, size: 20, color: color),
              const SizedBox(width: 10),
            ],
            Text(
              etiqueta,
              style: TextStyle(
                fontSize: 16,
                fontWeight: negrita ? FontWeight.w700 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cabecera común de hoja modal estilo iOS (grabber + Cancelar/Título/Acción).
class _CabeceraHoja extends StatelessWidget {
  const _CabeceraHoja({
    required this.titulo,
    required this.alCerrar,
    this.textoCerrar = 'Cerrar',
  });

  final String titulo;
  final VoidCallback alCerrar;
  final String textoCerrar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return FcBarraCristal(
      bordeInferior: true,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4.5,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: p.fill2,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Row(
            children: [
              Semantics(
                button: true,
                label: textoCerrar,
                child: InkWell(
                  onTap: alCerrar,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44, minWidth: 56),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      textoCerrar,
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: p.tint),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  titulo,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.label),
                ),
              ),
              const SizedBox(width: 68),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 1. HOJA DETALLE DE MOVIMIENTO
// ============================================================================

Future<bool?> abrirDetalleMovimientoFlujo(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> movimiento,
  required bool puedeAprobarEgresos,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaDetalleMovimiento(
      api: api,
      mov: movimiento,
      puedeAprobarEgresos: puedeAprobarEgresos,
    ),
  );
}

class _HojaDetalleMovimiento extends StatelessWidget {
  const _HojaDetalleMovimiento({
    required this.api,
    required this.mov,
    required this.puedeAprobarEgresos,
  });

  final Api api;
  final Map<String, dynamic> mov;
  final bool puedeAprobarEgresos;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final id = aInt(mov['id']);
    final tipo = txt(mov, 'tipo');
    final tipoLabel = txt(mov, 'tipo_label').isNotEmpty ? txt(mov, 'tipo_label') : 'Movimiento';
    final signo = aInt(mov['signo']);
    final esPos = signo > 0;
    final esUsdCanal = txt(mov, 'canal_moneda') == 'usd';
    final montoUsd = aNum(mov['monto_usd']);
    final totalBs = aNum(mov['total_bs']);
    final tasa = aNum(mov['tasa']);
    final comision = aNum(mov['comision']);
    final aprobacion = txt(mov, 'aprobacion');

    final montoPrincipal = (esUsdCanal || (totalBs == 0 && montoUsd != 0))
        ? fcUsd(esPos ? montoUsd.abs() : -montoUsd.abs(), conSigno: true)
        : fcBs(esPos ? totalBs.abs() : -totalBs.abs(), conSigno: true);

    final subPartes = <String>[
      if (esUsdCanal && totalBs > 0) fcBs(totalBs),
      if (!esUsdCanal && montoUsd != 0) fcUsd(montoUsd),
      if (tasa > 0) 'Tasa Bs ${fcNumero(tasa)}',
    ];

    final soportes = aListaDeMapas(mov['soportes']);
    final imgs = <Map<String, dynamic>>[];
    final pdfs = <Map<String, dynamic>>[];
    for (final s in soportes) {
      if (txt(s, 'url').isEmpty) continue;
      if (aBool(s['es_pdf'])) {
        pdfs.add(s);
      } else {
        imgs.add(s);
      }
    }
    final imgsUrls = [for (final s in imgs) txt(s, 'url')];
    final imgsEtq = [
      for (var i = 0; i < imgs.length; i++)
        if (tipo == 'debito' && soportes.length == 2) (i == 0 ? 'Pago' : 'Factura') else 'Soporte ${i + 1}',
    ];

    final filas = <({String k, String v, bool copiable})>[
      (k: 'Descripción', v: txt(mov, 'descripcion').isNotEmpty ? txt(mov, 'descripcion') : '—', copiable: false),
      (
        k: 'Fecha',
        v: [txt(mov, 'fecha_grupo'), if (txt(mov, 'hora').isNotEmpty) txt(mov, 'hora')].join(' · '),
        copiable: false,
      ),
      (
        k: 'Canal',
        v: txt(mov, 'forma_pago_label').isNotEmpty && txt(mov, 'forma_pago_label') != txt(mov, 'canal_nombre')
            ? '${txt(mov, 'canal_nombre')} (${txt(mov, 'forma_pago_label')})'
            : txt(mov, 'canal_nombre'),
        copiable: false,
      ),
      if (txt(mov, 'banco').isNotEmpty) (k: 'Banco', v: txt(mov, 'banco'), copiable: false),
      if (txt(mov, 'categoria').isNotEmpty) (k: 'Origen', v: txt(mov, 'categoria'), copiable: false),
      if (tipo != 'credito' && mov['cuenta_gasto_final'] == false)
        (k: 'Gasto final', v: 'No suma como egreso al gasto final', copiable: false),
      if (txt(mov, 'referencia').isNotEmpty) (k: 'Referencia', v: txt(mov, 'referencia'), copiable: true),
      if (comision > 0) (k: 'Comisión bancaria', v: fcBs(comision), copiable: false),
      if (txt(mov, 'usuario').isNotEmpty) (k: 'Registrado por', v: txt(mov, 'usuario'), copiable: false),
      if (txt(mov, 'aprobado_por').isNotEmpty)
        (
          k: aprobacion == 'rechazado' ? 'Rechazado por' : 'Aprobado por',
          v: [txt(mov, 'aprobado_por'), if (txt(mov, 'aprobado_en').isNotEmpty) txt(mov, 'aprobado_en')].join(' · '),
          copiable: false,
        ),
    ];

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CabeceraHoja(
            titulo: '$tipoLabel #$id',
            alCerrar: () => Navigator.of(context).pop(false),
          ),
          Flexible(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              children: [
                // Hero monto + badges
                FcGrupo(
                  child: Column(
                    children: [
                      Text(
                        montoPrincipal,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                          color: esPos ? p.greenInk : p.label,
                          fontFeatures: fcTabular,
                        ),
                      ),
                      if (subPartes.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          subPartes.join(' · '),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.label2,
                            fontFeatures: fcTabular,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          _InsigniaSemantica(
                            texto: tipoLabel,
                            fondo: esPos ? p.greenSoft : (tipo == 'debito' ? p.redSoft : p.fill),
                            tinta: esPos ? p.greenInk : (tipo == 'debito' ? p.redInk : p.label2),
                          ),
                          if (txt(mov, 'origen_label').isNotEmpty)
                            _InsigniaSemantica(
                              texto: txt(mov, 'origen_label'),
                              fondo: p.fill,
                              tinta: p.label2,
                            ),
                          if (aprobacion == 'por_aprobar')
                            _InsigniaSemantica(texto: 'Por aprobar', fondo: p.orangeSoft, tinta: p.orangeInk)
                          else if (aprobacion == 'aprobado')
                            _InsigniaSemantica(texto: 'Aprobado', fondo: p.greenSoft, tinta: p.greenInk)
                          else if (aprobacion == 'rechazado')
                            _InsigniaSemantica(texto: 'Rechazado', fondo: p.redSoft, tinta: p.redInk),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Soportes en grande justo debajo del monto
                if (imgs.isNotEmpty || pdfs.isNotEmpty) ...[
                  if (imgs.isNotEmpty)
                    SizedBox(
                      height: 210,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: imgs.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 10),
                        itemBuilder: (ctx, i) {
                          final anchoCard = imgs.length == 1
                              ? MediaQuery.sizeOf(ctx).width - 32
                              : (MediaQuery.sizeOf(ctx).width - 32) * 0.86;
                          return FcToque(
                            alTocar: () => fcAbrirVisorGaleria(ctx, api, imgsUrls, inicial: i, etiquetas: imgsEtq),
                            child: Container(
                              width: anchoCard,
                              decoration: BoxDecoration(
                                color: p.card,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: p.sep),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image(
                                    image: fcProveedorImagen(api, imgsUrls[i]),
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => Center(
                                      child: Icon(Icons.image_not_supported_outlined, color: p.label3, size: 36),
                                    ),
                                  ),
                                  if (imgs.length > 1)
                                    Positioned(
                                      top: 10,
                                      left: 10,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xBF0F172A),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '${i + 1} / ${imgs.length} · ${imgsEtq[i]}',
                                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ),
                                  Positioned(
                                    right: 10,
                                    bottom: 10,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: const Color(0xBF0F172A),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.zoom_in_rounded, size: 15, color: Colors.white),
                                          SizedBox(width: 4),
                                          Text('Ampliar', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  for (var i = 0; i < pdfs.length; i++) ...[
                    const SizedBox(height: 8),
                    FcToque(
                      alTocar: () => fcAbrirPdfOSoporte(
                        context,
                        api,
                        txt(pdfs[i], 'url'),
                        nombreSugerido: 'movimiento_${id}_soporte_${i + 1}.pdf',
                      ),
                      child: FcGrupo(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        radio: 16,
                        child: Row(
                          children: [
                            Icon(Icons.picture_as_pdf_rounded, color: p.redInk, size: 22),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                pdfs.length > 1 ? 'Abrir soporte PDF (${i + 1})' : 'Abrir soporte PDF',
                                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.tint),
                              ),
                            ),
                            Icon(Icons.open_in_new_rounded, color: p.tint, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                ] else
                  FcGrupo(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    radio: 16,
                    child: Text(
                      'Este movimiento no trae soporte adjunto.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.label2),
                    ),
                  ),

                const SizedBox(height: 14),

                // Metadatos en lista agrupada iOS
                FcGrupo(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < filas.length; i++) ...[
                        if (i > 0) Divider(height: 0.75, thickness: 0.75, indent: 16, color: p.sep),
                        InkWell(
                          onTap: filas[i].copiable
                              ? () async {
                                  await Clipboard.setData(ClipboardData(text: filas[i].v));
                                  HapticFeedback.lightImpact();
                                  if (context.mounted) avisoCorto(context, 'Referencia copiada');
                                }
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  filas[i].k,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label2),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (filas[i].k == 'Canal' || filas[i].k == 'Banco') ...[
                                        FcIconoBanco.deNombre(
                                          filas[i].k == 'Banco' ? txt(mov, 'banco') : txt(mov, 'canal_nombre'),
                                          formaPago: txt(mov, 'forma_pago_label'),
                                          moneda: esUsdCanal ? 'usd' : 'bs',
                                          size: 20,
                                        ),
                                        const SizedBox(width: 7),
                                      ],
                                      Flexible(
                                        child: Text(
                                          filas[i].v,
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: p.label,
                                            fontFeatures: fcTabular,
                                          ),
                                        ),
                                      ),
                                      if (filas[i].copiable) ...[
                                        const SizedBox(width: 6),
                                        Icon(Icons.copy_rounded, size: 16, color: p.tint),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (txt(mov, 'observacion').isNotEmpty) ...[
                  const SizedBox(height: 12),
                  FcGrupo(
                    padding: const EdgeInsets.all(14),
                    radio: 16,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'Observación: ', style: TextStyle(fontWeight: FontWeight.w800, color: p.label)),
                          TextSpan(text: txt(mov, 'observacion'), style: TextStyle(color: p.label2)),
                        ],
                      ),
                      style: const TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                ],
                if (txt(mov, 'aprobacion_nota').isNotEmpty) ...[
                  const SizedBox(height: 10),
                  FcGrupo(
                    padding: const EdgeInsets.all(14),
                    radio: 16,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'Nota de aprobación: ', style: TextStyle(fontWeight: FontWeight.w800, color: p.label)),
                          TextSpan(text: txt(mov, 'aprobacion_nota'), style: TextStyle(color: p.label2)),
                        ],
                      ),
                      style: const TextStyle(fontSize: 14, height: 1.4),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Pie con acciones: Comentar + Ir a aprobar (si aplica)
          FcBarraCristal(
            bordeSuperior: true,
            padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final tit = '$tipoLabel #$id · ${txt(mov, 'descripcion').isNotEmpty ? txt(mov, 'descripcion') : txt(mov, 'canal_nombre')}';
                        abrirComentarios(context, api, tipo: 'gasto', id: id, titulo: tit);
                      },
                      icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                      label: const Text('Comentar', style: TextStyle(fontWeight: FontWeight.w700)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.label,
                        side: BorderSide(color: p.sep),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ),
                if (aprobacion == 'por_aprobar' && puedeAprobarEgresos) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: FilledButton(
                        onPressed: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => EgresosPantalla(api: api)),
                          );
                          if (context.mounted) Navigator.of(context).pop(true);
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: p.orange,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Ir a aprobar', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InsigniaSemantica extends StatelessWidget {
  const _InsigniaSemantica({required this.texto, required this.fondo, required this.tinta});

  final String texto;
  final Color fondo;
  final Color tinta;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tinta)),
    );
  }
}

// ============================================================================
// 2. HOJA REGISTRO DIFERENCIADO (EGRESO VS INGRESO)
// ============================================================================

const _tiposRetiroDefault = <Map<String, dynamic>>[
  {'clave': 'egreso', 'label': 'Egreso', 'cuenta_gasto_final': true},
  {'clave': 'retiro', 'label': 'Retiro', 'cuenta_gasto_final': false},
  {'clave': 'reembolso', 'label': 'Reembolso', 'cuenta_gasto_final': false},
  {'clave': 'pago_atrasado', 'label': 'Pago atrasado', 'cuenta_gasto_final': true},
  {'clave': 'deposito_bancario_hm', 'label': 'Depósito bancario HM', 'cuenta_gasto_final': false},
];

Future<({bool guardado, Map<String, dynamic>? nuevaCategoria, String? msg})?> abrirRegistroMovimientoFlujo(
  BuildContext context, {
  required Api api,
  required String tipoInicial,
  required String hoy,
  required double tasaVigente,
  required double? tasaGastosHoy,
  required List<Map<String, dynamic>> categorias,
  List<Map<String, dynamic>> tiposRetiro = const [],
  required List<Map<String, dynamic>> cuentas,
  required List<Map<String, dynamic>> formas,
  required List<Map<String, dynamic>> gastosFijos,
}) {
  return showModalBottomSheet<({bool guardado, Map<String, dynamic>? nuevaCategoria, String? msg})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaRegistrarMovimiento(
      api: api,
      tipoInicial: tipoInicial,
      hoy: hoy,
      tasaVigente: tasaVigente,
      tasaGastosHoy: tasaGastosHoy,
      categorias: categorias,
      tiposRetiro: tiposRetiro,
      cuentas: cuentas,
      formas: formas,
      gastosFijos: gastosFijos,
    ),
  );
}

class _HojaRegistrarMovimiento extends StatefulWidget {
  const _HojaRegistrarMovimiento({
    required this.api,
    required this.tipoInicial,
    required this.hoy,
    required this.tasaVigente,
    required this.tasaGastosHoy,
    required this.categorias,
    required this.tiposRetiro,
    required this.cuentas,
    required this.formas,
    required this.gastosFijos,
  });

  final Api api;
  final String tipoInicial;
  final String hoy;
  final double tasaVigente;
  final double? tasaGastosHoy;
  final List<Map<String, dynamic>> categorias;
  final List<Map<String, dynamic>> tiposRetiro;
  final List<Map<String, dynamic>> cuentas;
  final List<Map<String, dynamic>> formas;
  final List<Map<String, dynamic>> gastosFijos;

  @override
  State<_HojaRegistrarMovimiento> createState() => _HojaRegistrarMovimientoState();
}

class _HojaRegistrarMovimientoState extends State<_HojaRegistrarMovimiento> {
  late String _tipo = widget.tipoInicial == 'credito' ? 'credito' : 'debito';
  late String _fecha = widget.hoy;
  int? _gastoFijoId;
  String _categoriaVal = '';
  String _tipoRetiro = 'egreso';
  String _formaClave = '';
  String _bancoId = '';
  String _origenMonto = 'bs';
  bool _enviando = false;
  String? _error;

  FcArchivoLocal? _sopPago;
  FcArchivoLocal? _sopFactura;
  final List<FcArchivoLocal> _soportesIngreso = [];

  final _catOtroCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _montoBsCtrl = TextEditingController();
  final _montoUsdEqCtrl = TextEditingController();
  final _montoUsdCtrl = TextEditingController();
  final _tasaCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();

  bool get _esEgreso => _tipo == 'debito';
  bool get _tasaBloqueada => (widget.tasaGastosHoy ?? 0) > 0;

  List<Map<String, dynamic>> get _listaTiposRetiro =>
      widget.tiposRetiro.isNotEmpty ? widget.tiposRetiro : _tiposRetiroDefault;

  bool get _tipoRetiroNoSumaGasto {
    for (final tr in _listaTiposRetiro) {
      if (txt(tr, 'clave') == _tipoRetiro) {
        return tr['cuenta_gasto_final'] == false;
      }
    }
    return const {'retiro', 'reembolso', 'deposito_bancario_hm'}.contains(_tipoRetiro);
  }

  List<Map<String, dynamic>> get _formasFiltradas => [
        for (final f in widget.formas)
          if (_esEgreso ? aBool(f['egreso']) : aBool(f['ingreso'])) f,
      ];

  Map<String, dynamic>? get _formaActual {
    for (final f in _formasFiltradas) {
      if (txt(f, 'clave') == _formaClave) return f;
    }
    return _formasFiltradas.isNotEmpty ? _formasFiltradas.first : null;
  }

  @override
  void initState() {
    super.initState();
    final t = _tasaBloqueada ? widget.tasaGastosHoy! : widget.tasaVigente;
    if (t > 0) _tasaCtrl.text = t.toStringAsFixed(2);
    _asegurarFormaValida();
  }

  @override
  void dispose() {
    _catOtroCtrl.dispose();
    _descCtrl.dispose();
    _refCtrl.dispose();
    _montoBsCtrl.dispose();
    _montoUsdEqCtrl.dispose();
    _montoUsdCtrl.dispose();
    _tasaCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  void _asegurarFormaValida() {
    final lista = _formasFiltradas;
    if (lista.isEmpty) {
      _formaClave = '';
      return;
    }
    if (!lista.any((f) => txt(f, 'clave') == _formaClave)) {
      _formaClave = txt(lista.first, 'clave');
    }
  }

  void _cambiarTipo(String nuevo) {
    if (nuevo == _tipo) return;
    setState(() {
      _tipo = nuevo;
      _error = null;
      _asegurarFormaValida();
      if (_esEgreso && _formaActual != null && aBool(_formaActual!['efectivo'])) {
        _refCtrl.clear();
      }
    });
  }

  void _aplicarGastoFijo(int? gid) {
    setState(() {
      _gastoFijoId = gid;
      if (gid == null) return;
      final gf = widget.gastosFijos.cast<Map<String, dynamic>?>().firstWhere(
            (x) => aInt(x?['id']) == gid,
            orElse: () => null,
          );
      if (gf == null) return;
      final cid = aInt(gf['categoria_id']);
      if (cid > 0) _categoriaVal = '$cid';
      final desc = txt(gf, 'descripcion');
      if (desc.isNotEmpty) _descCtrl.text = desc;
      final fp = txt(gf, 'forma_pago');
      if (fp.isNotEmpty && _formasFiltradas.any((f) => txt(f, 'clave') == fp)) {
        _formaClave = fp;
      }
      final f = _formaActual;
      final mUsd = aNum(gf['monto_usd']);
      final mBs = aNum(gf['monto_bs']);
      if (f != null && txt(f, 'moneda') == 'usd') {
        if (mUsd > 0) _montoUsdCtrl.text = mUsd.toStringAsFixed(2);
      } else if (mBs > 0) {
        _montoBsCtrl.text = mBs.toStringAsFixed(2).replaceAll('.', ',');
        _origenMonto = 'bs';
        _sincronizarMontos('bs');
      } else if (mUsd > 0) {
        _montoUsdEqCtrl.text = mUsd.toStringAsFixed(2);
        _origenMonto = 'usd';
        _sincronizarMontos('usd');
      }
    });
  }

  void _sincronizarMontos(String? origen) {
    if (origen != null) _origenMonto = origen;
    final f = _formaActual;
    if (f != null && txt(f, 'moneda') == 'bs') {
      final tasa = fcParseMonto(_tasaCtrl.text);
      if (tasa > 0 && _origenMonto == 'usd') {
        final usdEq = fcParseMonto(_montoUsdEqCtrl.text);
        final nuevoBs = usdEq > 0 ? (usdEq * tasa).toStringAsFixed(2).replaceAll('.', ',') : '';
        if (_montoBsCtrl.text != nuevoBs) _montoBsCtrl.text = nuevoBs;
      } else if (tasa > 0) {
        final bsVal = fcParseMonto(_montoBsCtrl.text);
        final nuevoUsd = bsVal > 0 ? (bsVal / tasa).toStringAsFixed(2) : '';
        if (_montoUsdEqCtrl.text != nuevoUsd) _montoUsdEqCtrl.text = nuevoUsd;
      }
    }
    setState(() {});
  }

  Future<void> _seleccionarFecha() async {
    final actual = fcParseFecha(_fecha);
    final elegida = await showDatePicker(
      context: context,
      initialDate: actual,
      firstDate: DateTime(2024, 1, 1),
      lastDate: DateTime(2030, 12, 31),
      locale: const Locale('es', 'VE'),
    );
    if (elegida != null && mounted) {
      setState(() => _fecha = fcIsoFecha(elegida));
    }
  }

  Future<void> _guardar() async {
    if (_enviando) return;
    final f = _formaActual;
    final desc = _descCtrl.text.trim();
    if (_esEgreso) {
      if (_categoriaVal.isEmpty || _categoriaVal == 'otro') {
        setState(() => _error = 'Selecciona el origen del movimiento.');
        return;
      }
    }
    if (desc.isEmpty) {
      setState(() => _error = 'Escribe una descripción del movimiento.');
      return;
    }
    if (f == null) {
      setState(() => _error = 'Selecciona la forma de pago.');
      return;
    }
    final requiereBanco = aBool(f['banco']);
    if (requiereBanco && _bancoId.isEmpty) {
      setState(() => _error = 'Selecciona el banco para esta forma de pago.');
      return;
    }
    final esUsd = txt(f, 'moneda') == 'usd';
    final montoEnviar = esUsd ? fcParseMonto(_montoUsdCtrl.text) : fcParseMonto(_montoBsCtrl.text);
    if (montoEnviar <= 0) {
      setState(() => _error = esUsd ? 'El monto en USD debe ser mayor a 0.' : 'El monto en Bs debe ser mayor a 0.');
      return;
    }
    final tasa = fcParseMonto(_tasaCtrl.text);
    if (!esUsd && tasa <= 0) {
      setState(() => _error = 'Ingresa una tasa Bs/\$ válida.');
      return;
    }
    if (_esEgreso && _sopPago == null) {
      setState(() => _error = 'Adjunta el soporte de pago / referencia (foto o PDF).');
      return;
    }
    if (!_esEgreso && _soportesIngreso.isEmpty) {
      setState(() => _error = 'Adjunta al menos 1 soporte del ingreso (foto o PDF).');
      return;
    }

    setState(() {
      _enviando = true;
      _error = null;
    });

    final ocultarRef = _esEgreso && aBool(f['efectivo']);
    final campos = <String, String>{
      'tipo': _tipo,
      'fecha': _fecha,
      'forma_pago': txt(f, 'clave'),
      'monto': montoEnviar.toStringAsFixed(2),
      'descripcion': desc,
      if (requiereBanco) 'cuenta_bancaria_id': _bancoId,
      if (!esUsd) 'tasa': tasa.toStringAsFixed(2),
      if (!ocultarRef && _refCtrl.text.trim().isNotEmpty) 'referencia': _refCtrl.text.trim(),
      if (_esEgreso) 'categoria_id': _categoriaVal,
      if (_esEgreso) 'tipo_retiro': _tipoRetiro,
      if (!_esEgreso && _obsCtrl.text.trim().isNotEmpty) 'observacion': _obsCtrl.text.trim(),
    };

    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
    if (_esEgreso) {
      archivos.add((
        campo: 'comprobante',
        archivo: _sopPago!.archivo,
        nombre: _sopPago!.nombre,
        tipo: _sopPago!.mime,
      ));
      if (_sopFactura != null) {
        archivos.add((
          campo: 'soporte_factura',
          archivo: _sopFactura!.archivo,
          nombre: _sopFactura!.nombre,
          tipo: _sopFactura!.mime,
        ));
      }
    } else {
      for (final a in _soportesIngreso) {
        archivos.add((campo: 'soportes[]', archivo: a.archivo, nombre: a.nombre, tipo: a.mime));
      }
    }

    try {
      final resp = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/flujo-caja/registrar',
        campos: campos,
        archivos: archivos,
      ));
      if (!mounted) return;
      final nuevaCat = resp['nueva_categoria'] is Map<String, dynamic>
          ? resp['nueva_categoria'] as Map<String, dynamic>
          : null;
      Navigator.of(context).pop((
        guardado: true,
        nuevaCategoria: nuevaCat,
        msg: txt(resp, 'msg').isNotEmpty ? txt(resp, 'msg') : 'Movimiento registrado.',
      ));
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = e.mensaje;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _enviando = false;
          _error = 'Error de conexión al guardar.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final f = _formaActual;
    final esUsd = f == null || txt(f, 'moneda') == 'usd';
    final ocultarRef = _esEgreso && f != null && aBool(f['efectivo']);
    final requiereBanco = f != null && aBool(f['banco']);
    final comisionAplica = _esEgreso && f != null && aBool(f['comision_egr']);

    double totalUsd = 0;
    double comisionBs = 0;
    double totalBsDebitar = 0;
    if (esUsd) {
      totalUsd = fcParseMonto(_montoUsdCtrl.text);
    } else {
      final bsBase = fcParseMonto(_montoBsCtrl.text);
      final tasa = fcParseMonto(_tasaCtrl.text);
      comisionBs = comisionAplica ? fcComisionBancaria(bsBase) : 0;
      totalBsDebitar = bsBase + comisionBs;
      totalUsd = tasa > 0 ? totalBsDebitar / tasa : 0;
    }

    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final bancoLabel = _esEgreso
        ? (txt(f ?? const {}, 'banco_lbl_egr').isNotEmpty ? txt(f!, 'banco_lbl_egr') : 'Banco origen')
        : (txt(f ?? const {}, 'banco_lbl_ing').isNotEmpty ? txt(f!, 'banco_lbl_ing') : 'Banco destino');

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _CabeceraHoja(
            titulo: _esEgreso ? 'Nuevo egreso' : 'Nuevo ingreso',
            textoCerrar: 'Cancelar',
            alCerrar: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + kb),
              children: [
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(12)),
                    child: Text(_error!, style: TextStyle(color: p.redInk, fontSize: 13.5, fontWeight: FontWeight.w700)),
                  ),

                // Selector Egreso | Ingreso
                FcControlSegmentado<String>(
                  key: const ValueKey('reg_tipo_seg'),
                  opciones: const [
                    (valor: 'debito', etiqueta: '− Egreso', badge: 0),
                    (valor: 'credito', etiqueta: '+ Ingreso', badge: 0),
                  ],
                  valor: _tipo,
                  alCambiar: _cambiarTipo,
                  alto: 40,
                  tamanoLetra: 14,
                ),
                const SizedBox(height: 12),

                // Plantilla de gasto fijo (solo Egreso)
                if (_esEgreso && widget.gastosFijos.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.tintSoft,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.tint.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Cargar desde gasto fijo', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: p.tint)),
                        const SizedBox(height: 6),
                        DropdownButtonFormField<int?>(
                          key: const ValueKey('reg_gasto_fijo'),
                          value: _gastoFijoId,
                          isExpanded: true,
                          decoration: _decoCampo(p, hint: '— Seleccionar plantilla —'),
                          items: [
                            const DropdownMenuItem<int?>(value: null, child: Text('— Seleccionar plantilla —')),
                            for (final gf in widget.gastosFijos)
                              DropdownMenuItem<int?>(
                                value: aInt(gf['id']),
                                child: Text(
                                  [
                                    txt(gf, 'nombre'),
                                    if (aNum(gf['monto_usd']) > 0) fcUsd(aNum(gf['monto_usd']))
                                    else if (aNum(gf['monto_bs']) > 0) fcBs(aNum(gf['monto_bs'])),
                                    if (aInt(gf['dia_pago']) > 0) 'Día ${aInt(gf['dia_pago'])}',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _aplicarGastoFijo,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Datos principales
                FcGrupo(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Fecha
                      _EtiquetaCampo('Fecha *', p),
                      FcToque(
                        alTocar: _seleccionarFecha,
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: p.card2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: p.sep),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.calendar_today_rounded, size: 17, color: p.tint),
                              const SizedBox(width: 8),
                              Text(
                                fcFechaCorta(_fecha),
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                              ),
                              const Spacer(),
                              Icon(Icons.chevron_right_rounded, size: 20, color: p.label3),
                            ],
                          ),
                        ),
                      ),

                      // Orígenes y Tipo de retiro (solo Egreso)
                      if (_esEgreso) ...[
                        const SizedBox(height: 12),
                        _EtiquetaCampo('Orígenes *', p),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('reg_categoria'),
                          value: _categoriaVal.isEmpty || _categoriaVal == 'otro' ? null : _categoriaVal,
                          isExpanded: true,
                          decoration: _decoCampo(p, hint: '— Seleccionar origen —'),
                          items: [
                            for (final c in widget.categorias)
                              DropdownMenuItem<String>(
                                value: '${aInt(c['id'])}',
                                child: Text(txt(c, 'nombre'), maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() => _categoriaVal = v ?? ''),
                        ),
                        const SizedBox(height: 12),
                        _EtiquetaCampo('Tipo de retiro *', p),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('reg_tipo_retiro'),
                          value: _listaTiposRetiro.any((t) => txt(t, 'clave') == _tipoRetiro) ? _tipoRetiro : 'egreso',
                          isExpanded: true,
                          decoration: _decoCampo(p, hint: '— Seleccionar tipo —'),
                          items: [
                            for (final tr in _listaTiposRetiro)
                              DropdownMenuItem<String>(
                                value: txt(tr, 'clave'),
                                child: Text(txt(tr, 'label'), maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() => _tipoRetiro = v ?? 'egreso'),
                        ),
                        if (_tipoRetiroNoSumaGasto) ...[
                          const SizedBox(height: 8),
                          Container(
                            key: const ValueKey('reg_tipo_retiro_info'),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: p.tintSoft,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.tint.withValues(alpha: 0.25)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.info_outline_rounded, size: 17, color: p.tint),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Descuenta del saldo de la cuenta/canal, pero no cuenta como egreso para el gasto final.',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.tint, height: 1.35),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],

                      const SizedBox(height: 12),
                      _EtiquetaCampo(_esEgreso ? 'Descripción del gasto *' : 'Descripción del ingreso *', p),
                      TextField(
                        key: const ValueKey('reg_descripcion'),
                        controller: _descCtrl,
                        maxLines: 2,
                        maxLength: 240,
                        decoration: _decoCampo(
                          p,
                          hint: _esEgreso
                              ? 'Ej. Pago de servicio, flete, compra operativa...'
                              : 'Ej. Inyección de capital, cobro extraordinario...',
                        ).copyWith(counterText: ''),
                      ),

                      const SizedBox(height: 12),
                      _EtiquetaCampo('Forma de pago *', p),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('reg_forma_pago'),
                        value: _formaClave.isEmpty ? null : _formaClave,
                        isExpanded: true,
                        decoration: _decoCampo(p, hint: 'Seleccionar forma de pago'),
                        items: [
                          for (final op in _formasFiltradas)
                            DropdownMenuItem<String>(
                              value: txt(op, 'clave'),
                              child: Row(
                                children: [
                                  FcIconoBanco.deFormaPago(op, size: 22),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Text(txt(op, 'label'), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _formaClave = v ?? '';
                            if (_esEgreso && _formaActual != null && aBool(_formaActual!['efectivo'])) {
                              _refCtrl.clear();
                            }
                          });
                        },
                      ),

                      if (!ocultarRef) ...[
                        const SizedBox(height: 12),
                        _EtiquetaCampo(_esEgreso ? 'N.° de referencia' : 'Referencia / Comprobante', p),
                        TextField(
                          key: const ValueKey('reg_referencia'),
                          controller: _refCtrl,
                          maxLength: 80,
                          decoration: _decoCampo(p, hint: 'Opcional').copyWith(counterText: ''),
                        ),
                      ],

                      if (requiereBanco) ...[
                        const SizedBox(height: 12),
                        _EtiquetaCampo('$bancoLabel *', p),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('reg_banco'),
                          value: _bancoId.isEmpty ? null : _bancoId,
                          isExpanded: true,
                          decoration: _decoCampo(p, hint: 'Selecciona el banco...'),
                          items: [
                            for (final c in widget.cuentas)
                              DropdownMenuItem<String>(
                                value: '${aInt(c['id'])}',
                                child: Row(
                                  children: [
                                    FcIconoBanco.deCuenta(c, size: 22),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Text(
                                        txt(c, 'numero').length >= 4
                                            ? '${txt(c, 'nombre')} · ${txt(c, 'numero').substring(txt(c, 'numero').length - 4)}'
                                            : txt(c, 'nombre'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (v) => setState(() => _bancoId = v ?? ''),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Montos (USD directo o Bimonetario Bs + USD + Tasa + Comisión 0.3%)
                FcGrupo(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (esUsd) ...[
                        _EtiquetaCampo(
                          f != null && txt(f, 'clave') == 'divisas' ? 'Monto \$ Efectivo *' : 'Monto USD (\$) *',
                          p,
                        ),
                        TextField(
                          key: const ValueKey('reg_monto_usd'),
                          controller: _montoUsdCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                          decoration: _decoCampo(p, hint: '0.00', prefijo: '\$ '),
                          onChanged: (_) => setState(() {}),
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              flex: 12,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _EtiquetaCampo(comisionAplica ? 'Monto Bs *' : 'Total Bs *', p),
                                  TextField(
                                    key: const ValueKey('reg_monto_bs'),
                                    controller: _montoBsCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                                    decoration: _decoCampo(p, hint: '0,00'),
                                    onChanged: (_) => _sincronizarMontos('bs'),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 10,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _EtiquetaCampo('Monto USD', p),
                                  TextField(
                                    key: const ValueKey('reg_monto_usd_eq'),
                                    controller: _montoUsdEqCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                                    decoration: _decoCampo(p, hint: '0.00'),
                                    onChanged: (_) => _sincronizarMontos('usd'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _EtiquetaCampo(_tasaBloqueada ? 'Tasa Bs/\$ (fija hoy)' : 'Tasa Bs/\$ *', p),
                        TextField(
                          key: const ValueKey('reg_tasa'),
                          controller: _tasaCtrl,
                          readOnly: _tasaBloqueada,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: _tasaBloqueada ? p.label2 : p.label,
                            fontFeatures: fcTabular,
                          ),
                          decoration: _decoCampo(p, hint: '0,00'),
                          onChanged: (_) => _sincronizarMontos(null),
                        ),
                        if (comisionBs > 0) ...[
                          const SizedBox(height: 10),
                          Container(
                            key: const ValueKey('reg_comision_aviso'),
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(color: p.orangeSoft, borderRadius: BorderRadius.circular(12)),
                            child: Text(
                              'Comisión bancaria (0,3%): ${fcBs(comisionBs)} · Total a debitar: ${fcBs(totalBsDebitar)}',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.orangeInk, fontFeatures: fcTabular),
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: _esEgreso ? p.redSoft : p.greenSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _esEgreso ? 'Total USD del egreso' : 'Total USD del ingreso',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: _esEgreso ? p.redInk : p.greenInk,
                                ),
                              ),
                            ),
                            Text(
                              fcUsd(totalUsd),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: _esEgreso ? p.redInk : p.greenInk,
                                fontFeatures: fcTabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // Soportes diferenciados
                if (_esEgreso)
                  FcGrupo(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SlotSoporteEgreso(
                          etiqueta: 'Soporte de pago / ref. *',
                          archivo: _sopPago,
                          alElegir: () async {
                            final a = await _elegirArchivo(context);
                            if (a != null && mounted) setState(() => _sopPago = a);
                          },
                          alQuitar: () => setState(() => _sopPago = null),
                        ),
                        const SizedBox(height: 12),
                        _SlotSoporteEgreso(
                          etiqueta: 'Soporte de factura (opcional)',
                          archivo: _sopFactura,
                          alElegir: () async {
                            final a = await _elegirArchivo(context);
                            if (a != null && mounted) setState(() => _sopFactura = a);
                          },
                          alQuitar: () => setState(() => _sopFactura = null),
                        ),
                      ],
                    ),
                  )
                else ...[
                  FcGrupo(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _EtiquetaCampo('Soportes * (de 1 a 4 fotos o PDF)', p),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < _soportesIngreso.length; i++)
                              _MiniArchivoLocal(
                                item: _soportesIngreso[i],
                                alQuitar: () => setState(() => _soportesIngreso.removeAt(i)),
                              ),
                            if (_soportesIngreso.length < 4)
                              FcToque(
                                alTocar: () async {
                                  final a = await _elegirArchivo(context);
                                  if (a != null && mounted && _soportesIngreso.length < 4) {
                                    setState(() => _soportesIngreso.add(a));
                                  }
                                },
                                child: Container(
                                  width: 82,
                                  height: 82,
                                  decoration: BoxDecoration(
                                    color: p.greenSoft,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: p.greenInk.withValues(alpha: 0.45)),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.add_rounded, color: p.greenInk, size: 22),
                                      const SizedBox(height: 2),
                                      Text('Añadir', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.greenInk)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _soportesIngreso.isEmpty
                              ? 'Adjunta al menos 1 soporte del ingreso.'
                              : '${_soportesIngreso.length} de 4 soportes listos.',
                          style: TextStyle(fontSize: 12.5, color: p.label2),
                        ),
                        const SizedBox(height: 12),
                        _EtiquetaCampo('Observación adicional', p),
                        TextField(
                          key: const ValueKey('reg_observacion'),
                          controller: _obsCtrl,
                          maxLength: 500,
                          decoration: _decoCampo(p, hint: 'Detalles u observaciones extras (opcional)').copyWith(counterText: ''),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Pie con botón Guardar
          FcBarraCristal(
            bordeSuperior: true,
            padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const ValueKey('btn_guardar_movimiento'),
                onPressed: _enviando ? null : _guardar,
                style: FilledButton.styleFrom(
                  backgroundColor: _esEgreso ? p.red : p.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _enviando
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                      )
                    : Text(
                        _esEgreso ? 'Guardar egreso' : 'Guardar ingreso',
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SlotSoporteEgreso extends StatelessWidget {
  const _SlotSoporteEgreso({
    required this.etiqueta,
    required this.archivo,
    required this.alElegir,
    required this.alQuitar,
  });

  final String etiqueta;
  final FcArchivoLocal? archivo;
  final VoidCallback alElegir;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _EtiquetaCampo(etiqueta, p),
        if (archivo == null)
          FcToque(
            alTocar: alElegir,
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: p.card2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.sep),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.upload_file_rounded, size: 19, color: p.tint),
                  const SizedBox(width: 8),
                  Text('Foto o PDF', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.tint)),
                ],
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.card2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.sep),
            ),
            child: Row(
              children: [
                if (archivo!.esPdf)
                  Icon(Icons.picture_as_pdf_rounded, size: 32, color: p.redInk)
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      archivo!.archivo,
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(Icons.image_rounded, size: 32, color: p.tint),
                    ),
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    archivo!.nombre,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label),
                  ),
                ),
                IconButton(
                  onPressed: alQuitar,
                  tooltip: 'Quitar archivo',
                  icon: Icon(Icons.close_rounded, color: p.label2),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MiniArchivoLocal extends StatelessWidget {
  const _MiniArchivoLocal({required this.item, required this.alQuitar});

  final FcArchivoLocal item;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Stack(
      children: [
        Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            color: p.card2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.sep),
          ),
          clipBehavior: Clip.antiAlias,
          child: item.esPdf
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.picture_as_pdf_rounded, color: p.redInk, size: 26),
                      const SizedBox(height: 2),
                      Text('PDF', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.redInk)),
                    ],
                  ),
                )
              : Image.file(
                  item.archivo,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(Icons.image_rounded, color: p.tint),
                ),
        ),
        Positioned(
          top: 4,
          right: 4,
          child: GestureDetector(
            onTap: alQuitar,
            child: Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(color: Color(0xCC0F172A), shape: BoxShape.circle),
              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 3. HOJA UNIFICADA DE CIERRES DIARIOS (FLUJO DE CAJA & PAGOS FÍSICOS)
// ============================================================================

Future<bool?> abrirCierresDiariosFlujo(
  BuildContext context, {
  required Api api,
  required String tabInicial,
  required String fechaInicial,
  required String hoy,
  required Map<String, dynamic> permisos,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HojaCierresDiarios(
      api: api,
      tabInicial: tabInicial,
      fechaInicial: fechaInicial,
      hoy: hoy,
      permisos: permisos,
    ),
  );
}

class _SoporteRealDraft {
  _SoporteRealDraft();

  String etiqueta = 'BDV';
  String moneda = 'bs';
  final TextEditingController montoCtrl = TextEditingController();
  FcArchivoLocal? archivo;

  void dispose() => montoCtrl.dispose();
}

class _HojaCierresDiarios extends StatefulWidget {
  const _HojaCierresDiarios({
    required this.api,
    required this.tabInicial,
    required this.fechaInicial,
    required this.hoy,
    required this.permisos,
  });

  final Api api;
  final String tabInicial;
  final String fechaInicial;
  final String hoy;
  final Map<String, dynamic> permisos;

  @override
  State<_HojaCierresDiarios> createState() => _HojaCierresDiariosState();
}

class _HojaCierresDiariosState extends State<_HojaCierresDiarios> {
  late final bool _puedeTabFlujo = aBool(widget.permisos['ver_resumen']) || aBool(widget.permisos['cerrar_dia']);
  late final bool _puedeTabEfec =
      aBool(widget.permisos['ver_cobros_efectivo']) || aBool(widget.permisos['cerrar_cobros_efectivo']);
  late final bool _puedeRevertir = aBool(widget.permisos['revertir_cierre']);

  late String _tab;
  late String _fecha;
  bool _cargando = true;
  bool _enviando = false;
  bool _huboCambios = false;
  String? _error;

  Map<String, dynamic>? _resFlujo;
  Map<String, dynamic>? _resEfec;
  List<String> _pendientesEfec = const [];

  bool _verCanales = false;
  bool _verCobros = false;
  bool _mostrarReabrir = false;

  final List<_SoporteRealDraft> _soportesReales = [];
  final List<FcArchivoLocal> _fotosEfec = [];
  final _obsFlujoCtrl = TextEditingController();
  final _obsEfecCtrl = TextEditingController();
  final _motivoRevCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tab = widget.tabInicial;
    if (!_puedeTabFlujo && _puedeTabEfec) _tab = 'efectivo';
    if (_puedeTabFlujo && !_puedeTabEfec) _tab = 'flujo';
    _fecha = widget.fechaInicial.compareTo(widget.hoy) <= 0 ? widget.fechaInicial : widget.hoy;
    _cargar();
  }

  @override
  void dispose() {
    for (final s in _soportesReales) {
      s.dispose();
    }
    _obsFlujoCtrl.dispose();
    _obsEfecCtrl.dispose();
    _motivoRevCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
      _mostrarReabrir = false;
      _motivoRevCtrl.clear();
    });
    final ruta = _tab == 'flujo'
        ? '/mi-panel/flujo-caja/cierre-flujo/resumen'
        : '/mi-panel/flujo-caja/cierre-efectivo/resumen';
    try {
      final r = exigirExito(await widget.api.get(ruta, query: {'fecha': _fecha}));
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (_tab == 'flujo') {
          _resFlujo = r;
        } else {
          _resEfec = r;
          final rawPend = r['pendientes'];
          _pendientesEfec = rawPend is List ? rawPend.map(aTexto).where((x) => x.isNotEmpty).toList() : const [];
        }
      });
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = e.mensaje;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _cargando = false;
          _error = 'No se pudo cargar el cierre.';
        });
      }
    }
  }

  Future<void> _elegirFecha() async {
    final maxD = fcParseFecha(widget.hoy);
    final ini = fcParseFecha(_fecha, maxD);
    final elegida = await showDatePicker(
      context: context,
      initialDate: ini.isAfter(maxD) ? maxD : ini,
      firstDate: DateTime(2024, 1, 1),
      lastDate: maxD,
      locale: const Locale('es', 'VE'),
    );
    if (elegida != null && mounted) {
      final iso = fcIsoFecha(elegida);
      if (iso != _fecha) {
        setState(() {
          _fecha = iso;
          for (final s in _soportesReales) {
            s.dispose();
          }
          _soportesReales.clear();
          _fotosEfec.clear();
        });
        _cargar();
      }
    }
  }

  Future<void> _cerrarFlujo() async {
    if (_enviando) return;
    setState(() => _enviando = true);
    final campos = <String, String>{
      'fecha': _fecha,
      if (_obsFlujoCtrl.text.trim().isNotEmpty) 'observacion': _obsFlujoCtrl.text.trim(),
    };
    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
    for (var i = 0; i < _soportesReales.length; i++) {
      final it = _soportesReales[i];
      campos['soportes_reales[$i][etiqueta]'] = it.etiqueta;
      campos['soportes_reales[$i][moneda]'] = it.moneda;
      if (it.montoCtrl.text.trim().isNotEmpty) {
        campos['soportes_reales[$i][monto]'] = it.montoCtrl.text.trim();
      }
      if (it.archivo != null) {
        archivos.add((
          campo: 'soportes_reales[$i][archivo]',
          archivo: it.archivo!.archivo,
          nombre: it.archivo!.nombre,
          tipo: it.archivo!.mime,
        ));
      }
    }
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/mi-panel/flujo-caja/cierre-flujo/cerrar',
        campos: campos,
        archivos: archivos,
      ));
      if (!mounted) return;
      _huboCambios = true;
      for (final s in _soportesReales) {
        s.dispose();
      }
      _soportesReales.clear();
      _obsFlujoCtrl.clear();
      avisoCorto(context, txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'Flujo cerrado con éxito.');
      setState(() => _enviando = false);
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, e.mensaje, mal: true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, 'Error de conexión al cerrar el flujo.', mal: true);
      }
    }
  }

  Future<void> _cerrarEfectivo(int nCobros) async {
    if (_enviando) return;
    if (nCobros > 0 && _fotosEfec.isEmpty) {
      avisoCorto(context, 'Adjunta al menos 1 foto de soporte para cerrar.', mal: true);
      return;
    }
    setState(() => _enviando = true);
    final campos = <String, String>{
      'fecha': _fecha,
      if (_obsEfecCtrl.text.trim().isNotEmpty) 'observacion': _obsEfecCtrl.text.trim(),
    };
    try {
      final r = exigirExito(await widget.api.enviarConFotos(
        '/mi-panel/flujo-caja/cierre-efectivo/cerrar',
        campos: campos,
        fotos: [for (final f in _fotosEfec) f.archivo],
        campo: 'imagenes[]',
        nombres: [for (final f in _fotosEfec) f.nombre],
      ));
      if (!mounted) return;
      _huboCambios = true;
      _fotosEfec.clear();
      _obsEfecCtrl.clear();
      avisoCorto(context, txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'Pagos físicos cerrados.');
      setState(() => _enviando = false);
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, e.mensaje, mal: true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, 'Error de conexión al cerrar pagos físicos.', mal: true);
      }
    }
  }

  Future<void> _revertir(String ruta) async {
    if (_enviando) return;
    final mot = _motivoRevCtrl.text.trim();
    if (mot.isEmpty) {
      avisoCorto(context, 'Escribe el motivo obligatorio.', mal: true);
      return;
    }
    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.post(ruta, {'motivo': mot}));
      if (!mounted) return;
      _huboCambios = true;
      avisoCorto(context, txt(r, 'msg').isNotEmpty ? txt(r, 'msg') : 'Cierre revertido.');
      setState(() => _enviando = false);
      await _cargar();
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, e.mensaje, mal: true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _enviando = false);
        avisoCorto(context, 'Error de conexión al reabrir.', mal: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.94),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _CabeceraHoja(
            titulo: 'Cierres diarios',
            alCerrar: () => Navigator.of(context).pop(_huboCambios),
          ),

          // Controles fijos: pestañas Flujo / Pagos físicos + Fecha + chips pendientes
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(
              color: p.card,
              border: Border(bottom: BorderSide(color: p.sep, width: 0.75)),
            ),
            child: Column(
              children: [
                if (_puedeTabFlujo && _puedeTabEfec) ...[
                  FcControlSegmentado<String>(
                    key: const ValueKey('cierre_tab_seg'),
                    opciones: [
                      const (valor: 'flujo', etiqueta: 'Flujo de caja', badge: 0),
                      (valor: 'efectivo', etiqueta: 'Pagos físicos', badge: _pendientesEfec.length),
                    ],
                    valor: _tab,
                    alCambiar: (t) {
                      if (t == _tab) return;
                      setState(() => _tab = t);
                      _cargar();
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Text('Fecha del cierre', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label2)),
                    const Spacer(),
                    FcToque(
                      alTocar: _elegirFecha,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: p.card2,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.sep),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.calendar_today_rounded, size: 15, color: p.tint),
                            const SizedBox(width: 6),
                            Text(
                              fcFechaCorta(_fecha),
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (_tab == 'efectivo' && _pendientesEfec.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _pendientesEfec.length.clamp(0, 6),
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, i) {
                        final f = _pendientesEfec[i];
                        final on = f == _fecha;
                        return FcToque(
                          alTocar: () {
                            setState(() {
                              _fecha = f;
                              _fotosEfec.clear();
                            });
                            _cargar();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: on ? p.orange : p.orangeSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Pendiente ${fcDiaMes(f)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: on ? Colors.white : p.orangeInk,
                                fontFeatures: fcTabular,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),

          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: p.label2, fontSize: 14.5)),
                              const SizedBox(height: 12),
                              FilledButton(onPressed: _cargar, child: const Text('Reintentar')),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                        padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + kb),
                        children: _tab == 'flujo' ? _cuerpoFlujo(p) : _cuerpoEfectivo(p),
                      ),
          ),

          _pieCierre(p),
        ],
      ),
    );
  }

  List<Widget> _cuerpoFlujo(FcPaleta p) {
    final d = _resFlujo ?? const <String, dynamic>{};
    final tot = aMapa(d['totales']);
    final canales = aListaDeMapas(d['canales']);
    final yaCerrado = aBool(d['ya_cerrado']) && d['cierre'] is Map;
    final fechaLabel = txt(d, 'fecha_label').isNotEmpty ? txt(d, 'fecha_label') : fcFechaCorta(_fecha);

    final kpis = _RejillaKpisCierre(items: [
      (etq: 'Ingresos USD', val: fcUsd(aNum(tot['ingresos_usd'])), color: p.greenInk),
      (etq: 'Egresos USD', val: fcUsd(aNum(tot['egresos_usd'])), color: p.redInk),
      (etq: 'Ingresos Bs', val: fcBs(aNum(tot['ingresos_bs'])), color: p.greenInk),
      (etq: 'Egresos Bs', val: fcBs(aNum(tot['egresos_bs'])), color: p.redInk),
    ]);

    final discCanales = _BloqueDesplegable(
      titulo: 'Ver saldos por canal (${canales.length})',
      abierto: _verCanales,
      alAlternar: () => setState(() => _verCanales = !_verCanales),
      hijo: canales.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Text('Sin movimientos ni saldos en canales.', style: TextStyle(color: p.label2, fontSize: 13.5)),
            )
          : Column(
              children: [
                for (var i = 0; i < canales.length; i++) ...[
                  if (i > 0) Divider(height: 0.75, thickness: 0.75, color: p.sep),
                  Builder(builder: (_) {
                    final c = canales[i];
                    final esUsd = txt(c, 'moneda') == 'usd';
                    String fm(num v) => esUsd ? fcUsd(v) : fcBs(v);
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          FcIconoBanco.deCanal(c, size: 30),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(txt(c, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label)),
                                const SizedBox(height: 2),
                                Text(
                                  'Ini ${fm(aNum(c['inicial']))} · +${fm(aNum(c['ingresos']))} / −${fm(aNum(c['egresos']))}',
                                  style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            fm(aNum(c['final'])),
                            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
    );

    if (yaCerrado) {
      final ci = aMapa(d['cierre']);
      final sops = aListaDeMapas(ci['soportes']);
      final imgs = [for (final s in sops) if (txt(s, 'url').isNotEmpty && !aBool(s['es_pdf'])) s];
      final pdfs = [for (final s in sops) if (txt(s, 'url').isNotEmpty && aBool(s['es_pdf'])) s];

      return [
        _BannerEstadoCierre(
          icono: Icons.check_circle_rounded,
          titulo: 'Flujo cerrado · $fechaLabel',
          subtitulo: 'Por ${txt(ci, 'cerrado_por')}${txt(ci, 'cerrado_en').isNotEmpty ? ' · ${txt(ci, 'cerrado_en')}' : ''} · ${aInt(ci['n_movs'])} movs',
          fondo: p.greenSoft,
          tinta: p.greenInk,
        ),
        const SizedBox(height: 12),
        kpis,
        if (txt(ci, 'observacion').isNotEmpty) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            radio: 16,
            child: Text('Observación: ${txt(ci, 'observacion')}', style: TextStyle(fontSize: 14, color: p.label2)),
          ),
        ],
        if (imgs.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Soportes reales adjuntos (${sops.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label)),
          const SizedBox(height: 8),
          SizedBox(
            height: 170,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: imgs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (ctx, i) {
                final sp = imgs[i];
                final etq = txt(sp, 'etiqueta') +
                    (sp['monto'] != null
                        ? ' · ${txt(sp, 'moneda') == 'usd' ? fcUsd(aNum(sp['monto'])) : fcBs(aNum(sp['monto']))}'
                        : '');
                return FcToque(
                  alTocar: () => fcAbrirVisorGaleria(
                    ctx,
                    widget.api,
                    [for (final x in imgs) txt(x, 'url')],
                    inicial: i,
                    etiquetas: [for (final x in imgs) txt(x, 'etiqueta')],
                  ),
                  child: Container(
                    width: 240,
                    decoration: BoxDecoration(
                      color: p.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.sep),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image(image: fcProveedorImagen(widget.api, txt(sp, 'url')), fit: BoxFit.cover),
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: const Color(0xBF0F172A), borderRadius: BorderRadius.circular(999)),
                            child: Text(etq, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        for (var i = 0; i < pdfs.length; i++) ...[
          const SizedBox(height: 8),
          FcToque(
            alTocar: () => fcAbrirPdfOSoporte(
              context,
              widget.api,
              txt(pdfs[i], 'url'),
              nombreSugerido: 'cierre_flujo_${aInt(ci['id'])}_soporte_$i.pdf',
            ),
            child: FcGrupo(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              radio: 14,
              child: Row(
                children: [
                  Icon(Icons.picture_as_pdf_rounded, color: p.redInk, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${txt(pdfs[i], 'etiqueta')} (PDF)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.tint),
                    ),
                  ),
                  Icon(Icons.open_in_new_rounded, color: p.tint, size: 18),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        discCanales,
        if (_puedeRevertir) ...[
          const SizedBox(height: 12),
          _SeccionReabrir(
            etiquetaBoton: 'Reabrir flujo del día…',
            fechaLabel: fechaLabel,
            abierto: _mostrarReabrir,
            enviando: _enviando,
            ctrl: _motivoRevCtrl,
            alAlternar: () => setState(() => _mostrarReabrir = !_mostrarReabrir),
            alConfirmar: () => _revertir('/mi-panel/flujo-caja/cierre-flujo/${aInt(ci['id'])}/revertir'),
          ),
        ],
      ];
    }

    // Flujo abierto
    final porAprobarDia = aInt(d['por_aprobar_dia']);
    final puedeCerrar = aBool(d['puede_cerrar']);
    return [
      if (porAprobarDia > 0)
        _BannerEstadoCierre(
          icono: Icons.warning_amber_rounded,
          titulo: 'Hay $porAprobarDia ${porAprobarDia == 1 ? 'egreso por aprobar' : 'egresos por aprobar'}',
          subtitulo: 'Deben aprobarse o rechazarse antes de cerrar el día.',
          fondo: p.orangeSoft,
          tinta: p.orangeInk,
          accionTexto: aBool(widget.permisos['aprobar_egresos']) ? 'Revisar' : null,
          alAccion: aBool(widget.permisos['aprobar_egresos'])
              ? () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => EgresosPantalla(api: widget.api)),
                  );
                  if (mounted) _cargar();
                }
              : null,
        )
      else
        _BannerEstadoCierre(
          icono: Icons.schedule_rounded,
          titulo: 'Día abierto · $fechaLabel',
          subtitulo: '${aInt(d['n_movs'])} movimientos · Tasa Bs ${fcNumero(aNum(d['tasa']))}',
          fondo: p.card,
          tinta: p.label,
        ),
      const SizedBox(height: 12),
      kpis,
      const SizedBox(height: 12),
      discCanales,
      if (puedeCerrar) ...[
        const SizedBox(height: 14),
        FcGrupo(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Soportes de saldos reales (opcional)',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: p.label),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() => _soportesReales.add(_SoporteRealDraft())),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Agregar'),
                  ),
                ],
              ),
              if (_soportesReales.isEmpty)
                Text(
                  'Opcional: adjunta captures de bancos o facturas generales con su monto.',
                  style: TextStyle(fontSize: 13, color: p.label2),
                )
              else
                for (var i = 0; i < _soportesReales.length; i++)
                  _TarjetaSoporteRealDraft(
                    draft: _soportesReales[i],
                    alCambiar: () => setState(() {}),
                    alAdjuntar: () async {
                      final a = await _elegirArchivo(context);
                      if (a != null && mounted) setState(() => _soportesReales[i].archivo = a);
                    },
                    alQuitar: () {
                      setState(() {
                        _soportesReales[i].dispose();
                        _soportesReales.removeAt(i);
                      });
                    },
                  ),
              const SizedBox(height: 12),
              _EtiquetaCampo('Observación del cierre (opcional)', p),
              TextField(
                controller: _obsFlujoCtrl,
                maxLines: 2,
                maxLength: 500,
                decoration: _decoCampo(p, hint: 'Notas del día, conteo físico...').copyWith(counterText: ''),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _cuerpoEfectivo(FcPaleta p) {
    final d = _resEfec ?? const <String, dynamic>{};
    final yaCerrado = aBool(d['ya_cerrado']) && d['cierre_vivo'] is Map;
    final fechaLabel = txt(d, 'fecha_label').isNotEmpty ? txt(d, 'fecha_label') : fcFechaCorta(_fecha);

    Widget listaCobros(List<Map<String, dynamic>> cobros) {
      if (cobros.isEmpty) {
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Text('Sin cobros en efectivo recibidos en esta fecha.', style: TextStyle(color: p.label2, fontSize: 13.5)),
        );
      }
      return Column(
        children: [
          for (var i = 0; i < cobros.length; i++) ...[
            if (i > 0) Divider(height: 0.75, thickness: 0.75, color: p.sep),
            Builder(builder: (_) {
              final c = cobros[i];
              final amts = <String>[
                if (aNum(c['dolares']) > 0) fcUsd(aNum(c['dolares'])),
                if (aNum(c['bs_efec']) > 0) fcBs(aNum(c['bs_efec'])),
              ];
              final meta = [
                txt(c, 'facturas_label'),
                txt(c, 'hora_12').isNotEmpty ? txt(c, 'hora_12') : txt(c, 'hora'),
                txt(c, 'recibido_por'),
              ].where((s) => s.isNotEmpty).join(' · ');
              final pdfUrl = txt(c, 'pdf_url');
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${aInt(c['id'])} · ${txt(c, 'cliente').isNotEmpty ? txt(c, 'cliente') : 'Cliente'}',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label),
                          ),
                          if (meta.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(meta, style: TextStyle(fontSize: 12, color: p.label2)),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          amts.isNotEmpty ? amts.join(' / ') : '\$0,00',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                        ),
                        if (pdfUrl.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          FcToque(
                            alTocar: () => fcAbrirPdfOSoporte(
                              context,
                              widget.api,
                              pdfUrl,
                              nombreSugerido: 'cobro_${aInt(c['id'])}.pdf',
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: p.tintSoft, borderRadius: BorderRadius.circular(999)),
                              child: Text('PDF', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: p.tint)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      );
    }

    if (yaCerrado) {
      final cv = aMapa(d['cierre_vivo']);
      final cobros = aListaDeMapas(cv['cobros']);
      final sops = aListaDeMapas(cv['soportes']);
      final imgs = [for (final s in sops) if (txt(s, 'url').isNotEmpty && !aBool(s['es_pdf'])) txt(s, 'url')];

      return [
        _BannerEstadoCierre(
          icono: Icons.check_circle_rounded,
          titulo: 'Pagos físicos cerrados · $fechaLabel',
          subtitulo: 'Por ${txt(cv, 'cerrado_por')}${txt(cv, 'cerrado_en').isNotEmpty ? ' · ${txt(cv, 'cerrado_en')}' : ''}',
          fondo: p.greenSoft,
          tinta: p.greenInk,
        ),
        const SizedBox(height: 12),
        _RejillaKpisCierre(items: [
          (etq: 'Cobros', val: '${aInt(cv['n_cobros'])}', color: p.label),
          (etq: '\$ Efectivo', val: fcUsd(aNum(cv['declarado_dolares'])), color: p.greenInk),
          (etq: 'Bs Efectivo', val: fcBs(aNum(cv['declarado_bs_efec'])), color: p.tint),
        ]),
        if (imgs.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 170,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: imgs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (ctx, i) => FcToque(
                alTocar: () => fcAbrirVisorGaleria(ctx, widget.api, imgs, inicial: i),
                child: Container(
                  width: 240,
                  decoration: BoxDecoration(
                    color: p.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.sep),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image(image: fcProveedorImagen(widget.api, imgs[i]), fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ],
        if (txt(cv, 'observacion').isNotEmpty) ...[
          const SizedBox(height: 12),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            radio: 16,
            child: Text('Observación: ${txt(cv, 'observacion')}', style: TextStyle(fontSize: 14, color: p.label2)),
          ),
        ],
        const SizedBox(height: 12),
        _BloqueDesplegable(
          titulo: 'Ver cobros incluidos (${cobros.length})',
          abierto: _verCobros,
          alAlternar: () => setState(() => _verCobros = !_verCobros),
          hijo: listaCobros(cobros),
        ),
        if (_puedeRevertir) ...[
          const SizedBox(height: 12),
          _SeccionReabrir(
            etiquetaBoton: 'Reabrir pagos físicos…',
            fechaLabel: fechaLabel,
            abierto: _mostrarReabrir,
            enviando: _enviando,
            ctrl: _motivoRevCtrl,
            alAlternar: () => setState(() => _mostrarReabrir = !_mostrarReabrir),
            alConfirmar: () => _revertir('/mi-panel/flujo-caja/cierre-efectivo/${aInt(cv['id'])}/revertir'),
          ),
        ],
      ];
    }

    // Pagos físicos abierto
    final dat = aMapa(d['datos']);
    final nCob = aInt(dat['n_cobros']);
    final pendRec = aInt(dat['pendientes_recibir']);
    final cobros = aListaDeMapas(dat['cobros']);
    final puedeCerrar = aBool(d['puede_cerrar']);

    return [
      _BannerEstadoCierre(
        icono: Icons.payments_rounded,
        titulo: 'Pagos físicos · $fechaLabel',
        subtitulo: 'Montos calculados automáticamente de lo recibido',
        fondo: p.card,
        tinta: p.label,
      ),
      if (pendRec > 0) ...[
        const SizedBox(height: 10),
        _BannerEstadoCierre(
          icono: Icons.warning_amber_rounded,
          titulo: '$pendRec ${pendRec == 1 ? 'cobro por recibir' : 'cobros por recibir'} en CxC2',
          subtitulo: 'Si te entregaron ese efectivo hoy, márcalo recibido antes de cerrar.',
          fondo: p.orangeSoft,
          tinta: p.orangeInk,
        ),
      ],
      const SizedBox(height: 12),
      _RejillaKpisCierre(items: [
        (etq: 'Cobros', val: '$nCob', color: p.label),
        (etq: '\$ Efectivo', val: fcUsd(aNum(dat['total_dolares'])), color: p.greenInk),
        (etq: 'Bs Efectivo', val: fcBs(aNum(dat['total_bs_efec'])), color: p.tint),
      ]),
      const SizedBox(height: 12),
      _BloqueDesplegable(
        titulo: 'Ver cobros recibidos (${cobros.length})',
        abierto: _verCobros,
        alAlternar: () => setState(() => _verCobros = !_verCobros),
        hijo: listaCobros(cobros),
      ),
      if (puedeCerrar) ...[
        const SizedBox(height: 14),
        FcGrupo(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _EtiquetaCampo(
                nCob > 0 ? 'Fotos de soporte del efectivo * (1 a 5 fotos)' : 'Fotos de soporte (opcional en \$0,00)',
                p,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _fotosEfec.length; i++)
                    _MiniArchivoLocal(
                      item: _fotosEfec[i],
                      alQuitar: () => setState(() => _fotosEfec.removeAt(i)),
                    ),
                  if (_fotosEfec.length < 5)
                    FcToque(
                      alTocar: () async {
                        final a = await _elegirArchivo(context, permitirPdf: false);
                        if (a != null && mounted && _fotosEfec.length < 5) {
                          setState(() => _fotosEfec.add(a));
                        }
                      },
                      child: Container(
                        width: 82,
                        height: 82,
                        decoration: BoxDecoration(
                          color: p.greenSoft,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.greenInk.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo_rounded, color: p.greenInk, size: 22),
                            const SizedBox(height: 2),
                            Text('Foto', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.greenInk)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                nCob > 0
                    ? 'Sube entre 1 y 5 fotos del efectivo o recibo.'
                    : 'Sin cobros hoy: puedes cerrar en \$0,00 sin subir fotos.',
                style: TextStyle(fontSize: 12.5, color: p.label2),
              ),
              const SizedBox(height: 12),
              _EtiquetaCampo('Observación del cierre (opcional)', p),
              TextField(
                controller: _obsEfecCtrl,
                maxLines: 2,
                maxLength: 500,
                decoration: _decoCampo(p, hint: 'Detalle opcional de arqueo o entrega...').copyWith(counterText: ''),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  Widget _pieCierre(FcPaleta p) {
    if (_cargando || _error != null) return const SizedBox.shrink();
    Widget boton;
    if (_tab == 'flujo') {
      final d = _resFlujo ?? const <String, dynamic>{};
      final yaCerrado = aBool(d['ya_cerrado']) && d['cierre'] is Map;
      if (yaCerrado) {
        final ci = aMapa(d['cierre']);
        final pdfUrl = txt(ci, 'pdf_url');
        boton = pdfUrl.isNotEmpty
            ? FilledButton.icon(
                onPressed: () => fcAbrirPdfOSoporte(
                  context,
                  widget.api,
                  pdfUrl,
                  nombreSugerido: 'cierre_flujo_${_fecha}_${aInt(ci['id'])}.pdf',
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
                label: const Text('Abrir PDF oficial', style: TextStyle(fontWeight: FontWeight.w800)),
                style: FilledButton.styleFrom(
                  backgroundColor: p.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              )
            : OutlinedButton(
                onPressed: () => Navigator.of(context).pop(_huboCambios),
                child: const Text('Listo'),
              );
      } else if (aBool(d['puede_cerrar'])) {
        final bloq = aInt(d['por_aprobar_dia']) > 0;
        boton = FilledButton(
          key: const ValueKey('btn_confirmar_cierre_flujo'),
          onPressed: (_enviando || bloq) ? null : _cerrarFlujo,
          style: FilledButton.styleFrom(
            backgroundColor: p.label,
            foregroundColor: p.bg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: _enviando
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Cerrar flujo del día', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
        );
      } else {
        return const SizedBox.shrink();
      }
    } else {
      final d = _resEfec ?? const <String, dynamic>{};
      final yaCerrado = aBool(d['ya_cerrado']) && d['cierre_vivo'] is Map;
      if (yaCerrado) {
        final cv = aMapa(d['cierre_vivo']);
        final pdfUrl = txt(cv, 'pdf_url');
        boton = pdfUrl.isNotEmpty
            ? FilledButton.icon(
                onPressed: () => fcAbrirPdfOSoporte(
                  context,
                  widget.api,
                  pdfUrl,
                  nombreSugerido: 'cierre_efectivo_${_fecha}_${aInt(cv['id'])}.pdf',
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 19),
                label: const Text('Abrir PDF oficial', style: TextStyle(fontWeight: FontWeight.w800)),
                style: FilledButton.styleFrom(
                  backgroundColor: p.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              )
            : OutlinedButton(
                onPressed: () => Navigator.of(context).pop(_huboCambios),
                child: const Text('Listo'),
              );
      } else if (aBool(d['puede_cerrar'])) {
        final nCob = aInt(aMapa(d['datos'])['n_cobros']);
        boton = FilledButton(
          key: const ValueKey('btn_confirmar_cierre_efectivo'),
          onPressed: _enviando ? null : () => _cerrarEfectivo(nCob),
          style: FilledButton.styleFrom(
            backgroundColor: p.green,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: _enviando
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(
                  nCob == 0 ? 'Cerrar día en \$0,00' : 'Cerrar pagos físicos',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
        );
      } else {
        return const SizedBox.shrink();
      }
    }

    return FcBarraCristal(
      bordeSuperior: true,
      padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.paddingOf(context).bottom + 12),
      child: SizedBox(width: double.infinity, height: 48, child: boton),
    );
  }
}

class _TarjetaSoporteRealDraft extends StatelessWidget {
  const _TarjetaSoporteRealDraft({
    required this.draft,
    required this.alCambiar,
    required this.alAdjuntar,
    required this.alQuitar,
  });

  final _SoporteRealDraft draft;
  final VoidCallback alCambiar;
  final VoidCallback alAdjuntar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.card2,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.sep),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  value: draft.etiqueta,
                  isExpanded: true,
                  decoration: _decoCampo(p, hint: 'Canal'),
                  items: [
                    for (final c in _canalesSoportesReales)
                      DropdownMenuItem(
                        value: c.nombre,
                        child: Row(
                          children: [
                            FcIconoBanco.deNombre(c.nombre, moneda: c.moneda, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(c.nombre, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    draft.etiqueta = v;
                    final hit = _canalesSoportesReales.firstWhere((c) => c.nombre == v, orElse: () => (nombre: v, moneda: 'bs'));
                    draft.moneda = hit.moneda;
                    alCambiar();
                  },
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 78,
                child: DropdownButtonFormField<String>(
                  value: draft.moneda,
                  decoration: _decoCampo(p, hint: 'Mon'),
                  items: const [
                    DropdownMenuItem(value: 'bs', child: Text('Bs')),
                    DropdownMenuItem(value: 'usd', child: Text('USD')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      draft.moneda = v;
                      alCambiar();
                    }
                  },
                ),
              ),
              IconButton(
                onPressed: alQuitar,
                tooltip: 'Quitar soporte',
                icon: Icon(Icons.close_rounded, color: p.label2, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.montoCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _decoCampo(p, hint: 'Monto (opcional)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: alAdjuntar,
                  icon: Icon(draft.archivo != null ? Icons.check_circle_rounded : Icons.attach_file_rounded, size: 17),
                  label: Text(
                    draft.archivo?.nombre ?? 'Foto o PDF',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BannerEstadoCierre extends StatelessWidget {
  const _BannerEstadoCierre({
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.fondo,
    required this.tinta,
    this.accionTexto,
    this.alAccion,
  });

  final IconData icono;
  final String titulo;
  final String subtitulo;
  final Color fondo;
  final Color tinta;
  final String? accionTexto;
  final VoidCallback? alAccion;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icono, color: tinta, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tinta)),
                const SizedBox(height: 2),
                Text(subtitulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tinta.withValues(alpha: 0.9))),
              ],
            ),
          ),
          if (accionTexto != null && alAccion != null) ...[
            const SizedBox(width: 8),
            FilledButton(
              onPressed: alAccion,
              style: FilledButton.styleFrom(
                backgroundColor: tinta,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              child: Text(accionTexto!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }
}

class _RejillaKpisCierre extends StatelessWidget {
  const _RejillaKpisCierre({required this.items});

  final List<({String etq, String val, Color color})> items;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return LayoutBuilder(
      builder: (ctx, box) {
        final cols = box.maxWidth < 300 ? 1 : 2;
        final w = cols == 1 ? box.maxWidth : (box.maxWidth - 8) / 2;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final it in items)
              Container(
                width: w,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.sep.withValues(alpha: 0.5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(it.etq, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.label2)),
                    const SizedBox(height: 3),
                    Text(
                      it.val,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: it.color, fontFeatures: fcTabular),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _BloqueDesplegable extends StatelessWidget {
  const _BloqueDesplegable({
    required this.titulo,
    required this.abierto,
    required this.alAlternar,
    required this.hijo,
  });

  final String titulo;
  final bool abierto;
  final VoidCallback alAlternar;
  final Widget hijo;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return FcGrupo(
      padding: EdgeInsets.zero,
      radio: 16,
      child: Column(
        children: [
          InkWell(
            onTap: alAlternar,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label)),
                  ),
                  AnimatedRotation(
                    turns: abierto ? 0.25 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.chevron_right_rounded, color: p.label2),
                  ),
                ],
              ),
            ),
          ),
          if (abierto) ...[
            Divider(height: 0.75, thickness: 0.75, color: p.sep),
            hijo,
          ],
        ],
      ),
    );
  }
}

class _SeccionReabrir extends StatelessWidget {
  const _SeccionReabrir({
    required this.etiquetaBoton,
    required this.fechaLabel,
    required this.abierto,
    required this.enviando,
    required this.ctrl,
    required this.alAlternar,
    required this.alConfirmar,
  });

  final String etiquetaBoton;
  final String fechaLabel;
  final bool abierto;
  final bool enviando;
  final TextEditingController ctrl;
  final VoidCallback alAlternar;
  final VoidCallback alConfirmar;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: const ValueKey('btn_toggle_reabrir'),
          onPressed: alAlternar,
          style: OutlinedButton.styleFrom(
            foregroundColor: p.redInk,
            side: BorderSide(color: p.red.withValues(alpha: 0.45)),
            minimumSize: const Size(0, 44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text(etiquetaBoton, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        if (abierto) ...[
          const SizedBox(height: 10),
          FcGrupo(
            padding: const EdgeInsets.all(14),
            radio: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Motivo obligatorio para reabrir el $fechaLabel',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.redInk),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('txt_motivo_reabrir'),
                  controller: ctrl,
                  maxLines: 2,
                  decoration: _decoCampo(p, hint: 'Explica por qué se reabre este cierre...'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: alAlternar,
                        child: const Text('Cancelar'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('btn_confirmar_reabrir'),
                        onPressed: enviando ? null : alConfirmar,
                        style: FilledButton.styleFrom(backgroundColor: p.red, foregroundColor: Colors.white),
                        child: const Text('Confirmar', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

Widget _EtiquetaCampo(String texto, FcPaleta p) => Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label2)),
    );

InputDecoration _decoCampo(FcPaleta p, {required String hint, String? prefijo}) => InputDecoration(
      hintText: hint,
      prefixText: prefijo,
      hintStyle: TextStyle(color: p.label3, fontSize: 14.5),
      filled: true,
      fillColor: p.card2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.sep)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.tint, width: 1.5)),
    );
