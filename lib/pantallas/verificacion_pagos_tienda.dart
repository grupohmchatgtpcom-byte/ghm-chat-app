import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show bolivares, urlDelSitio, usd;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart' show avisoCorto, txt;
import 'visor_imagenes.dart';

// ── Utilidades compartidas entre la Ficha de Chat y el Dashboard ─────────────

class SoporteVpt {
  const SoporteVpt({
    required this.nombre,
    required this.url,
    required this.previewUrl,
    required this.esPdf,
  });

  final String nombre;
  final String url;
  final String? previewUrl;
  final bool esPdf;

  String? get imagenVisual => (previewUrl != null && previewUrl!.trim().isNotEmpty)
      ? previewUrl!.trim()
      : (!esPdf && url.trim().isNotEmpty ? url.trim() : null);
}

List<SoporteVpt> leerSoportesVpt(Map<String, dynamic> snap) {
  final salida = <SoporteVpt>[];
  final sops = aListaDeMapas(snap['soportes']);
  if (sops.isNotEmpty) {
    for (var i = 0; i < sops.length; i++) {
      final m = sops[i];
      final url = aTexto(m['url']).trim();
      final prev = aTexto(m['preview_url']).trim();
      if (url.isEmpty && prev.isEmpty) continue;
      final esPdf = aBool(m['es_pdf']) || RegExp(r'\.pdf($|\?)', caseSensitive: false).hasMatch(url);
      final nom = aTexto(m['nombre']).trim();
      salida.add(SoporteVpt(
        nombre: nom.isNotEmpty ? nom : 'Comprobante ${i + 1}',
        url: url,
        previewUrl: prev.isNotEmpty ? prev : null,
        esPdf: esPdf,
      ));
    }
    return salida;
  }
  final fotos = snap['fotos'];
  if (fotos is List) {
    for (var i = 0; i < fotos.length; i++) {
      final u = aTexto(fotos[i]).trim();
      if (u.isEmpty) continue;
      final esPdf = RegExp(r'\.pdf($|\?)', caseSensitive: false).hasMatch(u);
      salida.add(SoporteVpt(
        nombre: 'Comprobante ${i + 1}',
        url: u,
        previewUrl: esPdf ? null : u,
        esPdf: esPdf,
      ));
    }
  }
  return salida;
}

/// Abre la factura POS vinculada a la verificación: pide primero al endpoint autenticado Bearer
/// `/mi-panel/verificacion-pagos-tienda/{id}/factura` el enlace público `/invoice/{token}` (para no depender
/// de cookies web en el navegador del teléfono) y usa `facturaUrlFallback` como respaldo.
Future<void> abrirFacturaVerificacionPago(
  BuildContext context,
  Api api,
  int id, {
  String facturaUrlFallback = '',
}) async {
  if (id > 0) {
    try {
      final r = await api.get('/mi-panel/verificacion-pagos-tienda/$id/factura');
      final urlPublica = aTexto(r['url']).trim();
      if (aBool(r['ok']) && urlPublica.isNotEmpty) {
        if (!context.mounted) return;
        await abrirEnlace(context, urlDelSitio(urlPublica));
        return;
      }
      final err = aTexto(r['error']).trim();
      if (err.isNotEmpty && facturaUrlFallback.trim().isEmpty) {
        if (context.mounted) avisoCorto(context, err, mal: true);
        return;
      }
    } on ApiError catch (e) {
      if (facturaUrlFallback.trim().isEmpty) {
        if (context.mounted) avisoCorto(context, e.mensaje, mal: true);
        return;
      }
    } catch (_) {}
  }
  if (facturaUrlFallback.trim().isNotEmpty && context.mounted) {
    await abrirEnlace(context, urlDelSitio(facturaUrlFallback.trim()));
  }
}

/// Hoja modal estilo Apple HIG para confirmar «Verificar», «Procesar» o «Rechazar» un pago de tienda,
/// con chips rápidos de observación y validación obligatoria en caso de rechazo.
/// Devuelve el `solicitud` actualizado si tuvo éxito, o `null` si se canceló.
Future<Map<String, dynamic>?> pedirYResolverVerificacionPago(
  BuildContext context, {
  required Api api,
  required int id,
  required String accion,
  String folio = '',
}) async {
  final esRechazo = accion == 'rechazar';
  final esProcesar = accion == 'procesar';
  final titulo = switch (accion) {
    'verificar' => 'Verificar pago${folio.isNotEmpty ? ' · $folio' : ''}',
    'procesar' => 'Procesar pago${folio.isNotEmpty ? ' · $folio' : ''}',
    _ => 'Rechazar pago${folio.isNotEmpty ? ' · $folio' : ''}',
  };
  final subtitulo = switch (accion) {
    'verificar' => 'Confirma que el comprobante de Banesco El Rey ingresó correctamente. La observación es opcional.',
    'procesar' => 'Marca el pago verificado como conciliado/procesado por Administración. La observación es opcional.',
    _ => 'Indica el motivo del rechazo (obligatorio) para que la tienda reciba el aviso en el grupo.',
  };
  final presets = switch (accion) {
    'verificar' => const ['Confirmado en banco Banesco El Rey', 'Referencia y monto verificados'],
    'procesar' => const ['Procesado y conciliado en banco', 'Aplicado en cierre administrativo'],
    _ => const ['Referencia no aparece en banco', 'Monto no coincide con la factura', 'Comprobante ilegible o incompleto'],
  };
  final colorAccion = esRechazo
      ? const Color(0xFFDC2626)
      : (esProcesar ? const Color(0xFF4F46E5) : const Color(0xFF16A34A));

  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => _HojaResolverVpt(
      api: api,
      id: id,
      accion: accion,
      titulo: titulo,
      subtitulo: subtitulo,
      presets: presets,
      notaObligatoria: esRechazo,
      colorAccion: colorAccion,
    ),
  );
}

class _HojaResolverVpt extends StatefulWidget {
  const _HojaResolverVpt({
    required this.api,
    required this.id,
    required this.accion,
    required this.titulo,
    required this.subtitulo,
    required this.presets,
    required this.notaObligatoria,
    required this.colorAccion,
  });

  final Api api;
  final int id;
  final String accion;
  final String titulo;
  final String subtitulo;
  final List<String> presets;
  final bool notaObligatoria;
  final Color colorAccion;

  @override
  State<_HojaResolverVpt> createState() => _HojaResolverVptState();
}

class _HojaResolverVptState extends State<_HojaResolverVpt> {
  final TextEditingController _notaCtrl = TextEditingController();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    final nota = _notaCtrl.text.trim();
    if (widget.notaObligatoria && nota.isEmpty) {
      setState(() => _error = 'Indica el motivo del rechazo para que la tienda pueda corregirlo.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = await widget.api.postJson(
        '/mi-panel/verificacion-pagos-tienda/${widget.id}/resolver',
        {'accion': widget.accion, 'nota': nota},
      );
      if (!aBool(r['ok'])) {
        final err = aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo actualizar el pago.';
        throw ApiError(422, err, null, r);
      }
      if (!mounted) return;
      final msg = aTexto(r['mensaje']);
      if (msg.isNotEmpty) avisoCorto(context, msg);
      Navigator.of(context).pop(aMapa(r['solicitud']));
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión al servidor.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = 'Error inesperado al actualizar el pago.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final etiquetaBoton = switch (widget.accion) {
      'verificar' => '✅ Confirmar verificación',
      'procesar' => '⚡ Confirmar procesado',
      _ => '✕ Confirmar rechazo',
    };
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 4),
              Text(widget.subtitulo, style: TextStyle(fontSize: 13, color: pal.tinta2, height: 1.35)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final pr in widget.presets)
                    ActionChip(
                      label: Text(pr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta)),
                      backgroundColor: pal.superficie,
                      side: BorderSide(color: pal.borde),
                      onPressed: _enviando
                          ? null
                          : () {
                              _notaCtrl.text = pr;
                              _notaCtrl.selection = TextSelection.collapsed(offset: pr.length);
                              if (_error != null) setState(() => _error = null);
                            },
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: ValueKey('vpt_resolver_nota_${widget.accion}'),
                controller: _notaCtrl,
                enabled: !_enviando,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                decoration: InputDecoration(
                  labelText: widget.notaObligatoria ? 'Motivo del rechazo *' : 'Observación (opcional)',
                  hintText: widget.notaObligatoria
                      ? 'Ej. Referencia no aparece en Banesco El Rey…'
                      : 'Escribe una nota o toca una opción rápida…',
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(_error!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFDC2626)))),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _enviando ? null : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: ValueKey('vpt_resolver_confirmar_${widget.accion}'),
                      onPressed: _enviando ? null : _confirmar,
                      style: FilledButton.styleFrom(backgroundColor: widget.colorAccion, minimumSize: const Size.fromHeight(46)),
                      child: _enviando
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.3, color: Colors.white))
                          : Text(etiquetaBoton, style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Componentes visuales compartidos (Línea de 3 pasos + Galería grande) ────

/// Línea de proceso en 3 pasos: `Enviado (1)` → `Verificado (2)` → `Procesado (3)`,
/// o `Enviado (1)` → `✕ Rechazado` cuando `paso == -1` / `estado == 'rechazado'`.
class LineaProcesoVpt extends StatelessWidget {
  const LineaProcesoVpt({super.key, required this.estado, required this.paso, this.compacta = false});

  final String estado;
  final int paso;
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final esRech = estado == 'rechazado' || paso < 0;
    final esVer = !esRech && (estado == 'verificado' || estado == 'procesado' || paso >= 2);
    final esProc = !esRech && (estado == 'procesado' || paso >= 3);

    const azul = Color(0xFF0284C7);
    const verde = Color(0xFF16A34A);
    const indigo = Color(0xFF4F46E5);
    const rojo = Color(0xFFDC2626);
    final inactivo = pal.claro(const Color(0xFFCBD5E1));

    return Container(
      padding: EdgeInsets.symmetric(horizontal: compacta ? 8 : 10, vertical: compacta ? 7 : 9),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF2F2F7)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: esRech
          ? Row(
              children: [
                _NodoPasoVpt(texto: 'Enviado', simbolo: '1', color: azul, activo: true, compacta: compacta),
                Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 6), color: rojo)),
                _NodoPasoVpt(texto: 'Rechazado', simbolo: '✕', color: rojo, activo: true, compacta: compacta),
              ],
            )
          : Row(
              children: [
                _NodoPasoVpt(texto: 'Enviado', simbolo: '✓', color: azul, activo: true, compacta: compacta),
                Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: esVer ? verde : inactivo)),
                _NodoPasoVpt(texto: 'Verificado', simbolo: esVer ? '✓' : '2', color: esVer ? verde : pal.gris, activo: esVer, compacta: compacta),
                Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: esProc ? indigo : inactivo)),
                _NodoPasoVpt(texto: 'Procesado', simbolo: esProc ? '✓' : '3', color: esProc ? indigo : pal.gris, activo: esProc, compacta: compacta),
              ],
            ),
    );
  }
}

class _NodoPasoVpt extends StatelessWidget {
  const _NodoPasoVpt({
    required this.texto,
    required this.simbolo,
    required this.color,
    required this.activo,
    required this.compacta,
  });

  final String texto;
  final String simbolo;
  final Color color;
  final bool activo;
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final c = activo ? pal.oscuro(color) : pal.gris;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compacta ? 17 : 19,
          height: compacta ? 17 : 19,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: activo ? color : pal.claro(const Color(0xFFCBD5E1)),
            shape: BoxShape.circle,
          ),
          child: Text(
            simbolo,
            style: TextStyle(fontSize: compacta ? 9.5 : 10.5, fontWeight: FontWeight.w900, color: Colors.white),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          texto,
          style: TextStyle(fontSize: compacta ? 10.5 : 11.5, fontWeight: FontWeight.w800, color: c),
        ),
      ],
    );
  }
}

/// Comprobantes en grande y sin recortar (`BoxFit.contain` en el principal + adicionales debajo + botón PDF original).
class GaleriaSoportesVpt extends StatelessWidget {
  const GaleriaSoportesVpt({
    super.key,
    required this.soportes,
    this.tituloVisor = 'Comprobante',
    this.alturaMaxHero = 380,
  });

  final List<SoporteVpt> soportes;
  final String tituloVisor;
  final double alturaMaxHero;

  void _ampliar(BuildContext context, List<SoporteVpt> visuales, int indiceInicial) {
    final proveedores = [
      for (final v in visuales)
        if (v.imagenVisual != null) NetworkImage(urlDelSitio(v.imagenVisual!)),
    ];
    if (proveedores.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VisorImagenes(
          imagenes: proveedores,
          inicial: indiceInicial.clamp(0, proveedores.length - 1),
          titulo: tituloVisor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (soportes.isEmpty) return const SizedBox.shrink();
    final visuales = soportes.where((s) => s.imagenVisual != null).toList();
    final pdfs = soportes.where((s) => s.esPdf && s.url.trim().isNotEmpty).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (visuales.isNotEmpty) ...[
          _HeroSoporteVpt(
            soporte: visuales.first,
            alturaMax: alturaMaxHero,
            alTocar: () => _ampliar(context, visuales, 0),
          ),
          if (visuales.length > 1) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                for (var i = 1; i < visuales.length; i++) ...[
                  if (i > 1) const SizedBox(width: 6),
                  Expanded(
                    child: _SecundarioSoporteVpt(
                      soporte: visuales[i],
                      numero: i + 1,
                      alTocar: () => _ampliar(context, visuales, i),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
        for (var i = 0; i < pdfs.length; i++) ...[
          if (visuales.isNotEmpty || i > 0) const SizedBox(height: 6),
          Material(
            color: pal.claro(const Color(0xFFFEF2F2)),
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => abrirEnlace(context, urlDelSitio(pdfs[i].url)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '📄 Abrir PDF original${pdfs.length > 1 ? ' #${i + 1}' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: pal.oscuro(const Color(0xFF991B1B)),
                        ),
                      ),
                    ),
                    Icon(Icons.open_in_new_rounded, size: 16, color: pal.oscuro(const Color(0xFF991B1B))),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _HeroSoporteVpt extends StatelessWidget {
  const _HeroSoporteVpt({
    required this.soporte,
    required this.alturaMax,
    required this.alTocar,
  });

  final SoporteVpt soporte;
  final double alturaMax;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final imgUrl = urlDelSitio(soporte.imagenVisual!);
    return Material(
      color: pal.claro(const Color(0xFFF8FAFC)),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: pal.borde),
          ),
          child: Stack(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: 210,
                  maxHeight: alturaMax,
                  minWidth: double.infinity,
                ),
                child: Image.network(
                  imgUrl,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => SizedBox(
                    height: 180,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(soporte.esPdf ? Icons.picture_as_pdf_rounded : Icons.broken_image_outlined, size: 36, color: pal.gris),
                          const SizedBox(height: 6),
                          Text(
                            soporte.nombre,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (soporte.esPdf)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(6)),
                    child: const Text('PDF', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.4)),
                  ),
                ),
              Positioned(
                right: 8,
                bottom: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xC80F172A),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '🔍 Tocar para ampliar',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SecundarioSoporteVpt extends StatelessWidget {
  const _SecundarioSoporteVpt({
    required this.soporte,
    required this.numero,
    required this.alTocar,
  });

  final SoporteVpt soporte;
  final int numero;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final imgUrl = urlDelSitio(soporte.imagenVisual!);
    return Material(
      color: pal.claro(const Color(0xFFF8FAFC)),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          height: 148,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.borde),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                imgUrl,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Center(
                  child: Icon(soporte.esPdf ? Icons.picture_as_pdf_rounded : Icons.image_not_supported_outlined, color: pal.gris),
                ),
              ),
              if (soporte.esPdf)
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(5)),
                    child: const Text('PDF', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white)),
                  ),
                ),
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: const Color(0xC80F172A), borderRadius: BorderRadius.circular(999)),
                  child: Text('🔍 #$numero', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Mosaico en «Mi panel» ────────────────────────────────────────────────────

class BotonVerificacionPagosTiendaPanel extends StatefulWidget {
  const BotonVerificacionPagosTiendaPanel({
    super.key,
    required this.api,
    required this.vez,
    required this.alTocar,
    this.resumenInicial,
  });

  final Api api;
  final Object vez;
  final VoidCallback alTocar;
  final Map<String, dynamic>? resumenInicial;

  @override
  State<BotonVerificacionPagosTiendaPanel> createState() => _BotonVerificacionPagosTiendaPanelState();
}

class _BotonVerificacionPagosTiendaPanelState extends State<BotonVerificacionPagosTiendaPanel> {
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _resumen = widget.resumenInicial;
    if (_resumen == null) _pedir();
  }

  @override
  void didUpdateWidget(covariant BotonVerificacionPagosTiendaPanel old) {
    super.didUpdateWidget(old);
    if (widget.resumenInicial != null && widget.resumenInicial != old.resumenInicial) {
      _resumen = widget.resumenInicial;
    } else if (old.vez != widget.vez && widget.resumenInicial == null) {
      _pedir();
    }
  }

  Future<void> _pedir() async {
    try {
      final r = await widget.api.get('/mi-panel/verificacion-pagos-tienda/resumen');
      if (aBool(r['ok']) && mounted) setState(() => _resumen = r);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final pend = aInt(_resumen?['pendientes']);
    final verif = aInt(_resumen?['verificados']);
    final pendTxt = txt(_resumen ?? const {}, 'pendientes_txt');
    final subtitulo = _resumen == null
        ? 'Banesco El Rey · POS'
        : (pend > 0
            ? '${pendTxt.isNotEmpty ? pendTxt : usd(_resumen?['pendientes_usd'])} por verificar'
            : (verif > 0 ? '$verif por procesar' : 'Al día'));

    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pal.borde, width: 1.5),
      ),
      child: InkWell(
        key: const ValueKey('mi_panel_verificacion_pagos_tienda'),
        borderRadius: BorderRadius.circular(14),
        onTap: widget.alTocar,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFE0F2FE)),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Text('🏦', style: TextStyle(fontSize: 20)),
                  ),
                  if (_resumen != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: pal.claro(pend > 0 ? const Color(0xFFFEF3C7) : (verif > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9))),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$pend',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: pal.oscuro(pend > 0 ? const Color(0xFFB45309) : (verif > 0 ? const Color(0xFF15803D) : const Color(0xFF475569))),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Verificación de pagos',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.2),
              ),
              const SizedBox(height: 3),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: pend > 0 ? FontWeight.w700 : FontWeight.w500,
                  color: pend > 0 ? pal.oscuro(const Color(0xFFB45309)) : pal.gris,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pantalla principal: Dashboard + Entrada directa a Detalle (?ver=id) ──────

class VerificacionPagosTiendaPantalla extends StatefulWidget {
  const VerificacionPagosTiendaPantalla({
    super.key,
    required this.api,
    this.verInicialId,
    this.folioInicial,
  });

  final Api api;

  /// Cuando se abre desde `📊 Abrir` en una ficha del chat, entra directo al detalle completo de ese pago.
  final int? verInicialId;
  final String? folioInicial;

  @override
  State<VerificacionPagosTiendaPantalla> createState() => _VerificacionPagosTiendaPantallaState();
}

class _VerificacionPagosTiendaPantallaState extends State<VerificacionPagosTiendaPantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  Timer? _debounce;

  bool _cargando = true;
  String? _error;

  bool _veTodas = false;
  double _tasaBcv = 0;
  List<Map<String, dynamic>> _tiendas = const [];
  Map<String, dynamic> _kpis = const {};
  List<Map<String, dynamic>> _solicitudes = const [];

  String _estado = '';
  int _locationId = 0;
  String _periodo = '30d';
  String _buscar = '';

  @override
  void initState() {
    super.initState();
    if ((widget.verInicialId ?? 0) <= 0) {
      _cargarDatos();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await widget.api.get(
        '/mi-panel/verificacion-pagos-tienda/datos',
        query: {
          if (_estado.isNotEmpty) 'estado': _estado,
          if (_locationId > 0) 'location_id': '$_locationId',
          'periodo': _periodo,
          if (_buscar.trim().isNotEmpty) 'buscar': _buscar.trim(),
        },
      );
      if (!aBool(r['ok'])) {
        throw ApiError(422, aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo cargar el panel.');
      }
      if (!mounted) return;
      setState(() {
        _veTodas = aBool(r['ve_todas']);
        _tasaBcv = aNum(r['tasa_bcv']);
        _tiendas = aListaDeMapas(r['tiendas']);
        _kpis = aMapa(r['kpis']);
        _solicitudes = aListaDeMapas(r['solicitudes']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? 'Sin conexión: desliza para reintentar.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar Verificación de pagos.';
      });
    }
  }

  void _cambiarEstado(String nuevo) {
    final prox = _estado == nuevo ? '' : nuevo;
    setState(() => _estado = prox);
    _cargarDatos();
  }

  Future<void> _abrirDetalle(int id, String folio) async {
    final cambio = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VerificacionPagoDetallePantalla(
          api: widget.api,
          id: id,
          folioInicial: folio,
        ),
      ),
    );
    if (cambio == true && mounted) {
      await _cargarDatos();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Entrada directa desde «📊 Abrir» en una ficha del chat: muestra el detalle completo de inmediato.
    if ((widget.verInicialId ?? 0) > 0) {
      return VerificacionPagoDetallePantalla(
        api: widget.api,
        id: widget.verInicialId!,
        folioInicial: widget.folioInicial,
        permitirIrAlListado: true,
      );
    }

    final pend = aInt(_kpis['pendientes']);
    final ver = aInt(_kpis['verificados']);
    final proc = aInt(_kpis['procesados']);
    final rech = aInt(_kpis['rechazados']);
    final total = aInt(_kpis['total']);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.tarjeta,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Verificación de pagos', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
            Text('POS · Transferencia Banesco El Rey', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.gris)),
          ],
        ),
        actions: [
          if (_tasaBcv > 0)
            Center(
              child: Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFE0F2FE)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'BCV Bs ${formatoMonto(_tasaBcv)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: pal.oscuro(const Color(0xFF0369A1)),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : _cargarDatos,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: _cargando
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : PreferredSize(preferredSize: const Size.fromHeight(1), child: Divider(height: 1, color: pal.borde)),
      ),
      body: RefreshIndicator(
        onRefresh: _cargarDatos,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            // KPIs 2x2 estilo Apple HIG
            Row(
              children: [
                Expanded(
                  child: _TarjetaKpiVpt(
                    titulo: 'Pendientes',
                    icono: '⏳',
                    cantidad: pend,
                    subtitulo: usd(_kpis['pendientes_usd']),
                    color: const Color(0xFF0284C7),
                    fondo: const Color(0xFFE0F2FE),
                    activo: _estado == 'pendiente',
                    alTocar: () => _cambiarEstado('pendiente'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TarjetaKpiVpt(
                    titulo: 'Verificados',
                    icono: '✅',
                    cantidad: ver,
                    subtitulo: usd(_kpis['verificados_usd']),
                    color: const Color(0xFF16A34A),
                    fondo: const Color(0xFFDCFCE7),
                    activo: _estado == 'verificado',
                    alTocar: () => _cambiarEstado('verificado'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _TarjetaKpiVpt(
                    titulo: 'Procesados',
                    icono: '⚡',
                    cantidad: proc,
                    subtitulo: usd(_kpis['procesados_usd']),
                    color: const Color(0xFF4F46E5),
                    fondo: const Color(0xFFEEF2FF),
                    activo: _estado == 'procesado',
                    alTocar: () => _cambiarEstado('procesado'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TarjetaKpiVpt(
                    titulo: 'Rechazados',
                    icono: '✕',
                    cantidad: rech,
                    subtitulo: 'Por corregir',
                    color: const Color(0xFFDC2626),
                    fondo: const Color(0xFFFEE2E2),
                    activo: _estado == 'rechazado',
                    alTocar: () => _cambiarEstado('rechazado'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Chips de filtro de estado
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in [
                    ('', 'Todos', total),
                    ('pendiente', 'Pendientes', pend),
                    ('verificado', 'Verificados', ver),
                    ('procesado', 'Procesados', proc),
                    ('rechazado', 'Rechazados', rech),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: _estado == f.$1,
                        label: Text('${f.$2} (${f.$3})'),
                        selectedColor: pal.azulPrimario,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _estado == f.$1 ? Colors.white : pal.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        onSelected: (_) {
                          setState(() => _estado = f.$1);
                          _cargarDatos();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Buscador + selectores de Tienda y Período
            TextField(
              controller: _buscarCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar factura, cliente o referencia…',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _buscar.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _buscarCtrl.clear();
                          setState(() => _buscar = '');
                          _cargarDatos();
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
              ),
              onChanged: (v) {
                setState(() => _buscar = v);
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 320), _cargarDatos);
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (_veTodas && _tiendas.length > 1) ...[
                  Expanded(
                    flex: 3,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: pal.tarjeta,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: pal.borde),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: _tiendas.any((t) => aInt(t['id']) == _locationId) ? _locationId : 0,
                          isExpanded: true,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta),
                          items: [
                            const DropdownMenuItem(value: 0, child: Text('Todas las tiendas', overflow: TextOverflow.ellipsis)),
                            for (final t in _tiendas)
                              DropdownMenuItem(
                                value: aInt(t['id']),
                                child: Text(aTexto(t['nombre']), overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) {
                            setState(() => _locationId = v ?? 0);
                            _cargarDatos();
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: pal.tarjeta,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: pal.borde),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _periodo,
                        isExpanded: true,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta),
                        items: const [
                          DropdownMenuItem(value: 'hoy', child: Text('Solo hoy')),
                          DropdownMenuItem(value: '7d', child: Text('Últimos 7 días')),
                          DropdownMenuItem(value: '30d', child: Text('Últimos 30 días')),
                          DropdownMenuItem(value: 'todo', child: Text('Todo el historial')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _periodo = v);
                          _cargarDatos();
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_error != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: pal.claro(const Color(0xFFFEF2F2)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
                ),
                child: Column(
                  children: [
                    Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C)))),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(onPressed: _cargarDatos, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
                  ],
                ),
              )
            else if (!_cargando && _solicitudes.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 32),
                decoration: BoxDecoration(
                  color: pal.tarjeta,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: pal.borde),
                ),
                child: Column(
                  children: [
                    const Text('🏦', style: TextStyle(fontSize: 34)),
                    const SizedBox(height: 8),
                    Text('Sin pagos con estos filtros', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 4),
                    Text(
                      'Los pagos cobrados en POS con Transferencia Banesco El Rey aparecen aquí automáticamente.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: pal.gris, height: 1.35),
                    ),
                  ],
                ),
              )
            else
              for (final s in _solicitudes)
                _FilaSolicitudVpt(
                  snap: s,
                  alTocar: () => _abrirDetalle(aInt(s['id']), aTexto(s['folio'])),
                ),
          ],
        ),
      ),
    );
  }
}

class _TarjetaKpiVpt extends StatelessWidget {
  const _TarjetaKpiVpt({
    required this.titulo,
    required this.icono,
    required this.cantidad,
    required this.subtitulo,
    required this.color,
    required this.fondo,
    required this.activo,
    required this.alTocar,
  });

  final String titulo;
  final String icono;
  final int cantidad;
  final String subtitulo;
  final Color color;
  final Color fondo;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: activo ? pal.claro(fondo) : pal.tarjeta,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: activo ? color : pal.borde, width: activo ? 1.6 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta2)),
                  Text(icono, style: const TextStyle(fontSize: 13)),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$cantidad',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: pal.oscuro(color),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: pal.gris,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaSolicitudVpt extends StatelessWidget {
  const _FilaSolicitudVpt({required this.snap, required this.alTocar});

  final Map<String, dynamic> snap;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final est = aTexto(snap['estado']).isEmpty ? 'pendiente' : aTexto(snap['estado']);
    final (colorEst, fondoEst, etiquetaEst) = switch (est) {
      'verificado' => (const Color(0xFF15803D), const Color(0xFFDCFCE7), '✅ Verificado'),
      'procesado' => (const Color(0xFF4338CA), const Color(0xFFEEF2FF), '⚡ Procesado'),
      'rechazado' => (const Color(0xFFB91C1C), const Color(0xFFFEE2E2), '✕ Rechazado'),
      _ => (const Color(0xFF0369A1), const Color(0xFFE0F2FE), '⏳ Pendiente'),
    };
    final sops = leerSoportesVpt(snap);
    final ref = aTexto(snap['referencia']).trim();
    final folio = aTexto(snap['folio']).isNotEmpty ? aTexto(snap['folio']) : 'VPT-${aInt(snap['id'])}';

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: pal.borde),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: pal.claro(fondoEst),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        etiquetaEst,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(colorEst)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(folio, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris)),
                    const Spacer(),
                    Text(
                      usd(snap['monto_usd']),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                        color: pal.tinta,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '🏪 ${aTexto(snap['tienda_nombre']).isEmpty ? 'Tienda' : aTexto(snap['tienda_nombre'])}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                    ),
                    if (aNum(snap['monto_bs']) > 0)
                      Text(
                        bolivares(snap['monto_bs']),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: pal.gris,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Fac. ${aTexto(snap['invoice_no']).isEmpty ? '—' : aTexto(snap['invoice_no'])} · ${aTexto(snap['cliente_nombre']).isEmpty ? 'Cliente' : aTexto(snap['cliente_nombre'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta2),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (ref.isNotEmpty) ...[
                      Text(
                        'Ref. $ref',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (sops.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          '📎 ${sops.length} ${sops.length == 1 ? 'soporte' : 'soportes'}',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.tinta2),
                        ),
                      ),
                    const Spacer(),
                    Text(
                      aTexto(snap['fecha_pago_corta']).isNotEmpty ? aTexto(snap['fecha_pago_corta']) : aTexto(snap['creado_en']),
                      style: TextStyle(fontSize: 11, color: pal.gris),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 18, color: pal.gris),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Pantalla de Detalle Completo (GET /mi-panel/verificacion-pagos-tienda/{id}/detalle) ──

class VerificacionPagoDetallePantalla extends StatefulWidget {
  const VerificacionPagoDetallePantalla({
    super.key,
    required this.api,
    required this.id,
    this.folioInicial,
    this.permitirIrAlListado = false,
  });

  final Api api;
  final int id;
  final String? folioInicial;
  final bool permitirIrAlListado;

  @override
  State<VerificacionPagoDetallePantalla> createState() => _VerificacionPagoDetallePantallaState();
}

class _VerificacionPagoDetallePantallaState extends State<VerificacionPagoDetallePantalla> {
  bool _cargando = true;
  String? _error;
  bool _puedeVerificar = false;
  Map<String, dynamic>? _solicitud;
  Map<String, dynamic>? _factura;
  bool _huboCambio = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await widget.api.get('/mi-panel/verificacion-pagos-tienda/${widget.id}/detalle');
      if (!aBool(r['ok']) || r['solicitud'] is! Map) {
        throw ApiError(422, aTexto(r['error']).isNotEmpty ? aTexto(r['error']) : 'No se pudo cargar el detalle del pago.');
      }
      if (!mounted) return;
      setState(() {
        _puedeVerificar = aBool(r['puede_verificar']);
        _solicitud = aMapa(r['solicitud']);
        _factura = aMapa(r['factura']);
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? 'Sin conexión al cargar el detalle.' : e.mensaje;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = 'No se pudo cargar el detalle del pago.';
      });
    }
  }

  Future<void> _resolver(String accion) async {
    final s = _solicitud;
    if (s == null) return;
    final actualizado = await pedirYResolverVerificacionPago(
      context,
      api: widget.api,
      id: widget.id,
      accion: accion,
      folio: aTexto(s['folio']),
    );
    if (actualizado != null && mounted) {
      setState(() {
        _solicitud = actualizado;
        _huboCambio = true;
      });
      await _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _solicitud;
    final f = _factura ?? const <String, dynamic>{};
    final folio = s != null && aTexto(s['folio']).isNotEmpty
        ? aTexto(s['folio'])
        : (widget.folioInicial?.isNotEmpty == true ? widget.folioInicial! : 'VPT-${widget.id}');
    final est = aTexto(s?['estado']).isEmpty ? 'pendiente' : aTexto(s?['estado']);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_huboCambio);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.tarjeta,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_huboCambio),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s != null && aTexto(s['invoice_no']).isNotEmpty ? '$folio · Fac. ${aTexto(s['invoice_no'])}' : folio,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta),
              ),
              if (s != null)
                Text(
                  '${aTexto(s['tienda_nombre'])} · ${aTexto(s['cliente_nombre'])}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w600),
                ),
            ],
          ),
          actions: [
            if (widget.permitirIrAlListado)
              TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(builder: (_) => VerificacionPagosTiendaPantalla(api: widget.api)),
                  );
                },
                icon: const Icon(Icons.dashboard_customize_rounded, size: 17),
                label: const Text('Todos'),
              ),
            if (s != null)
              IconButton(
                tooltip: 'Ver factura',
                onPressed: () => abrirFacturaVerificacionPago(
                  context,
                  widget.api,
                  widget.id,
                  facturaUrlFallback: aTexto(s['factura_url']),
                ),
                icon: const Icon(Icons.receipt_long_rounded),
              ),
          ],
          bottom: _cargando
              ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
              : PreferredSize(preferredSize: const Size.fromHeight(1), child: Divider(height: 1, color: pal.borde)),
        ),
        body: _error != null && s == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB91C1C)))),
                      const SizedBox(height: 12),
                      FilledButton.icon(onPressed: _cargar, icon: const Icon(Icons.refresh_rounded), label: const Text('Reintentar')),
                    ],
                  ),
                ),
              )
            : (s == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _cargar,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      children: [
                        _TarjetaCabeceraDetalleVpt(
                          snap: s,
                          factura: f,
                          alVerFactura: () => abrirFacturaVerificacionPago(
                            context,
                            widget.api,
                            widget.id,
                            facturaUrlFallback: aTexto(s['factura_url']),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _TarjetaComprobantesDetalleVpt(snap: s, folio: folio),
                        const SizedBox(height: 12),
                        if (aBool(f['encontrada'])) ...[
                          _TarjetaProductosYFacturaVpt(factura: f),
                          const SizedBox(height: 12),
                          if (aListaDeMapas(f['pagos_factura']).isNotEmpty) ...[
                            _TarjetaPagosFacturaVpt(pagos: aListaDeMapas(f['pagos_factura'])),
                            const SizedBox(height: 12),
                          ],
                        ],
                        _TarjetaTrazabilidadDetalleVpt(snap: s),
                      ],
                    ),
                  )),
        bottomNavigationBar: s != null && _puedeVerificar && (est == 'pendiente' || est == 'verificado')
            ? SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                  child: est == 'pendiente'
                      ? Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonal(
                                key: const ValueKey('vpt_detalle_btn_rechazar'),
                                onPressed: () => _resolver('rechazar'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: pal.claro(const Color(0xFFFEE2E2)),
                                  foregroundColor: pal.oscuro(const Color(0xFFB91C1C)),
                                  minimumSize: const Size.fromHeight(46),
                                ),
                                child: const Text('✕ Rechazar', style: TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: FilledButton(
                                key: const ValueKey('vpt_detalle_btn_verificar'),
                                onPressed: () => _resolver('verificar'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF16A34A),
                                  minimumSize: const Size.fromHeight(46),
                                ),
                                child: const Text('✅ Verificar pago', style: TextStyle(fontWeight: FontWeight.w800)),
                              ),
                            ),
                          ],
                        )
                      : FilledButton(
                          key: const ValueKey('vpt_detalle_btn_procesar'),
                          onPressed: () => _resolver('procesar'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF4F46E5),
                            minimumSize: const Size.fromHeight(46),
                          ),
                          child: const Text('⚡ Procesar pago', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                ),
              )
            : null,
      ),
    );
  }
}

class _TarjetaCabeceraDetalleVpt extends StatelessWidget {
  const _TarjetaCabeceraDetalleVpt({
    required this.snap,
    required this.factura,
    required this.alVerFactura,
  });

  final Map<String, dynamic> snap;
  final Map<String, dynamic> factura;
  final VoidCallback alVerFactura;

  @override
  Widget build(BuildContext context) {
    final est = aTexto(snap['estado']).isEmpty ? 'pendiente' : aTexto(snap['estado']);
    final paso = snap['paso'] != null ? aInt(snap['paso']) : (est == 'rechazado' ? -1 : (est == 'procesado' ? 3 : (est == 'verificado' ? 2 : 1)));
    final coloresGradiente = switch (est) {
      'verificado' => const [Color(0xFF16A34A), Color(0xFF15803D)],
      'procesado' => const [Color(0xFF4F46E5), Color(0xFF4338CA)],
      'rechazado' => const [Color(0xFFDC2626), Color(0xFFB91C1C)],
      _ => const [Color(0xFF0284C7), Color(0xFF0369A1)],
    };
    final facEncontrada = aBool(factura['encontrada']);
    final huboImp = aBool(factura['hubo_impuesto']);
    final impNombre = aTexto(factura['impuesto_nombre']).isNotEmpty ? aTexto(factura['impuesto_nombre']) : 'IVA';
    final impPct = aNum(factura['impuesto_pct']);

    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
            decoration: BoxDecoration(gradient: LinearGradient(colors: coloresGradiente)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${(aTexto(snap['estado_label']).isEmpty ? 'VERIFICACIÓN DE PAGO' : aTexto(snap['estado_label'])).toUpperCase()}${aTexto(snap['origen']) == 'pos' ? ' · POS' : ''}',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white70, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '🏪 ${aTexto(snap['tienda_nombre']).isEmpty ? 'Tienda' : aTexto(snap['tienda_nombre'])}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Fac. ${aTexto(snap['invoice_no']).isEmpty ? '—' : aTexto(snap['invoice_no'])} · ${aTexto(snap['cliente_nombre']).isEmpty ? 'Cliente' : aTexto(snap['cliente_nombre'])}',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    aTexto(snap['folio']).isNotEmpty ? aTexto(snap['folio']) : 'VPT-${aInt(snap['id'])}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LineaProcesoVpt(estado: est, paso: paso),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('MONTO ENVIADO A VERIFICAR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.gris)),
                          const SizedBox(height: 2),
                          Text(
                            usd(snap['monto_usd']),
                            style: TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                              color: pal.tinta,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (aNum(snap['monto_bs']) > 0)
                            Text(
                              bolivares(snap['monto_bs']),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: pal.tinta2,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          if (aNum(snap['tasa']) > 0)
                            Text(
                              'Tasa: Bs ${formatoMonto(aNum(snap['tasa']))}',
                              style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (facEncontrada) ...[
                  const SizedBox(height: 9),
                  Container(
                    key: const ValueKey('vpt_detalle_badge_impuesto'),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: pal.claro(huboImp ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9)),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: pal.claro(huboImp ? const Color(0xFFFCD34D) : const Color(0xFFCBD5E1))),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            huboImp
                                ? '🧾 Con impuesto: $impNombre${impPct > 0 ? ' (${formatoMonto(impPct)}%)' : ''}'
                                : '✓ Exento \$0,00',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: pal.oscuro(huboImp ? const Color(0xFFB45309) : const Color(0xFF475569)),
                            ),
                          ),
                        ),
                        if (huboImp)
                          Text(
                            '+${usd(factura['impuesto_total_usd'])}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: pal.oscuro(const Color(0xFFB45309)),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _FilaDatoVpt('Banco / Método', aTexto(snap['banco_nombre']).isNotEmpty ? aTexto(snap['banco_nombre']) : aTexto(snap['metodo_label'])),
                if (aTexto(snap['referencia']).isNotEmpty) _FilaDatoVpt('Referencia', aTexto(snap['referencia']), tabular: true),
                _FilaDatoVpt('Fecha del pago', aTexto(snap['fecha_pago_corta']).isNotEmpty ? aTexto(snap['fecha_pago_corta']) : aTexto(snap['fecha_pago'])),
                _FilaDatoVpt('Registrado por', '${aTexto(snap['creado_por']).isEmpty ? 'Tienda' : aTexto(snap['creado_por'])}${aTexto(snap['creado_en']).isNotEmpty ? ' · ${aTexto(snap['creado_en'])}' : ''}'),
                if (aTexto(snap['nota_tienda']).isNotEmpty) _FilaDatoVpt('Observación tienda', aTexto(snap['nota_tienda'])),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: alVerFactura,
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: const Text('🧾 Ver factura POS'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TarjetaComprobantesDetalleVpt extends StatelessWidget {
  const _TarjetaComprobantesDetalleVpt({required this.snap, required this.folio});

  final Map<String, dynamic> snap;
  final String folio;

  @override
  Widget build(BuildContext context) {
    final sops = leerSoportesVpt(snap);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('📎 Comprobantes adjuntos', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
              Text(
                '${sops.length} ${sops.length == 1 ? 'archivo' : 'archivos'}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (sops.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('Sin comprobantes adjuntos.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            )
          else
            GaleriaSoportesVpt(soportes: sops, tituloVisor: 'Comprobante · $folio', alturaMaxHero: 440),
        ],
      ),
    );
  }
}

class _TarjetaProductosYFacturaVpt extends StatelessWidget {
  const _TarjetaProductosYFacturaVpt({required this.factura});

  final Map<String, dynamic> factura;

  @override
  Widget build(BuildContext context) {
    final prods = aListaDeMapas(factura['productos']);
    final huboImp = aBool(factura['hubo_impuesto']);
    final impNombre = aTexto(factura['impuesto_nombre']).isNotEmpty ? aTexto(factura['impuesto_nombre']) : 'IVA';
    final impPct = aNum(factura['impuesto_pct']);
    final totalItems = aInt(factura['total_items']) > 0 ? aInt(factura['total_items']) : prods.length;
    final totalUds = aNum(factura['total_unidades']);

    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('🛒 Productos comprados', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text(
                  '$totalItems ${totalItems == 1 ? 'ítem' : 'ítems'}${totalUds > 0 ? ' · ${formatoMonto(totalUds)} uds' : ''}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: pal.borde),
          if (prods.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Sin líneas de productos registradas.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            )
          else
            for (var i = 0; i < prods.length; i++) ...[
              if (i > 0) Divider(height: 1, color: pal.borde),
              _FilaProductoFacturaVpt(producto: prods[i]),
            ],
          Divider(height: 1, color: pal.borde),
          Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              children: [
                _FilaDatoVpt('Subtotal productos', usd(factura['subtotal_usd']), tabular: true),
                if (aNum(factura['descuento_usd']) > 0)
                  _FilaDatoVpt('Descuento aplicado', '-${usd(factura['descuento_usd'])}', tabular: true, colorValor: const Color(0xFFB45309)),
                _FilaDatoVpt(
                  huboImp ? 'Impuesto · $impNombre${impPct > 0 ? ' (${formatoMonto(impPct)}%)' : ''}' : 'Impuestos',
                  huboImp ? '+${usd(factura['impuesto_total_usd'])}' : 'Exento \$0,00',
                  tabular: true,
                  colorValor: huboImp ? const Color(0xFFB45309) : null,
                ),
                if (aNum(factura['envio_usd']) > 0)
                  _FilaDatoVpt('Envío / cargos', '+${usd(factura['envio_usd'])}', tabular: true),
                const Divider(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Total factura', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: pal.tinta)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          usd(factura['total_factura_usd']),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                        if (aNum(factura['total_factura_bs']) > 0)
                          Text(
                            bolivares(factura['total_factura_bs']),
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _FilaDatoVpt('Total pagado en factura', usd(factura['total_pagado_usd']), tabular: true, colorValor: const Color(0xFF15803D)),
                if (aNum(factura['saldo_pendiente_usd']) > 0.01)
                  _FilaDatoVpt('Saldo pendiente', usd(factura['saldo_pendiente_usd']), tabular: true, colorValor: const Color(0xFFDC2626)),
                if (aTexto(factura['notas_venta']).trim().isNotEmpty)
                  _FilaDatoVpt('Notas de venta', aTexto(factura['notas_venta']).trim()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FilaProductoFacturaVpt extends StatelessWidget {
  const _FilaProductoFacturaVpt({required this.producto});

  final Map<String, dynamic> producto;

  @override
  Widget build(BuildContext context) {
    final nombre = aTexto(producto['nombre']);
    final variacion = aTexto(producto['variacion']).trim();
    final sku = aTexto(producto['sku']).trim();
    final imagen = aTexto(producto['imagen']).trim();
    final cant = aNum(producto['cantidad']);
    final unidad = aTexto(producto['unidad']).trim();
    final pUnit = aNum(producto['precio_inc_tax_usd']) > 0 ? aNum(producto['precio_inc_tax_usd']) : aNum(producto['precio_unit_usd']);
    final desc = aNum(producto['descuento_usd']);
    final imp = aNum(producto['impuesto_usd']);

    final imgResuelta = imagen.isNotEmpty ? urlDelSitio(imagen) : '';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: imgResuelta.isEmpty
                ? null
                : () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => VisorImagenes(
                          imagenes: [NetworkImage(imgResuelta)],
                          titulo: nombre.isNotEmpty ? nombre : 'Producto',
                        ),
                      ),
                    );
                  },
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: pal.borde),
              ),
              clipBehavior: Clip.antiAlias,
              child: imgResuelta.isNotEmpty
                  ? Image.network(
                      imgResuelta,
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Icon(Icons.inventory_2_outlined, size: 20, color: pal.gris),
                    )
                  : Icon(Icons.inventory_2_outlined, size: 20, color: pal.gris),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$nombre${variacion.isNotEmpty ? ' · $variacion' : ''}',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (sku.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(5)),
                        child: Text('SKU $sku', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      ),
                    Text(
                      '${formatoMonto(cant)}${unidad.isNotEmpty ? ' $unidad' : ''} × ${usd(pUnit)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    if (desc > 0)
                      Text('Desc -${usd(desc)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB45309)))),
                    if (imp > 0)
                      Text('Imp +${usd(imp)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF0369A1)))),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            usd(producto['subtotal_usd']),
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

class _TarjetaPagosFacturaVpt extends StatelessWidget {
  const _TarjetaPagosFacturaVpt({required this.pagos});

  final List<Map<String, dynamic>> pagos;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('💳 Pagos registrados en factura POS', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text('${pagos.length} ${pagos.length == 1 ? 'pago' : 'pagos'}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
              ],
            ),
          ),
          for (final p in pagos) ...[
            Divider(height: 1, color: pal.borde),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                aTexto(p['metodo_label']).isNotEmpty ? aTexto(p['metodo_label']) : aTexto(p['metodo']),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta),
                              ),
                            ),
                            if (aTexto(p['metodo']) == 'custom_pay_8') ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(color: pal.claro(const Color(0xFFE0F2FE)), borderRadius: BorderRadius.circular(5)),
                                child: Text('Verificable', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF0369A1)))),
                              ),
                            ],
                          ],
                        ),
                        if ([
                          if (aTexto(p['referencia']).isNotEmpty) 'Ref. ${aTexto(p['referencia'])}',
                          if (aTexto(p['fecha']).isNotEmpty) aTexto(p['fecha']),
                          if (aTexto(p['nota']).isNotEmpty) aTexto(p['nota']),
                        ].isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              [
                                if (aTexto(p['referencia']).isNotEmpty) 'Ref. ${aTexto(p['referencia'])}',
                                if (aTexto(p['fecha']).isNotEmpty) aTexto(p['fecha']),
                                if (aTexto(p['nota']).isNotEmpty) aTexto(p['nota']),
                              ].join(' · '),
                              style: TextStyle(fontSize: 11.5, color: pal.gris),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    usd(p['monto_usd']),
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TarjetaTrazabilidadDetalleVpt extends StatelessWidget {
  const _TarjetaTrazabilidadDetalleVpt({required this.snap});

  final Map<String, dynamic> snap;

  @override
  Widget build(BuildContext context) {
    final est = aTexto(snap['estado']).isEmpty ? 'pendiente' : aTexto(snap['estado']);
    final esRech = est == 'rechazado';
    final esVer = est == 'verificado' || est == 'procesado';
    final esProc = est == 'procesado';

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('📋 Trazabilidad del pago', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 10),
          _CajaTrazaVpt(
            titulo: '1. Enviado desde POS · ${aTexto(snap['creado_por']).isEmpty ? 'Tienda' : aTexto(snap['creado_por'])}',
            fecha: aTexto(snap['creado_en']),
            nota: aTexto(snap['nota_tienda']),
            fondo: const Color(0xFFE0F2FE),
            letra: const Color(0xFF0369A1),
          ),
          if (esRech) ...[
            const SizedBox(height: 8),
            _CajaTrazaVpt(
              titulo: '❌ Rechazado por ${aTexto(snap['verificado_por']).isEmpty ? 'Administración' : aTexto(snap['verificado_por'])}',
              fecha: aTexto(snap['verificado_en']),
              nota: aTexto(snap['nota_verificacion']),
              fondo: const Color(0xFFFEE2E2),
              letra: const Color(0xFFB91C1C),
            ),
          ] else ...[
            if (esVer) ...[
              const SizedBox(height: 8),
              _CajaTrazaVpt(
                titulo: '2. ✅ Verificado por ${aTexto(snap['verificado_por']).isEmpty ? 'Administración' : aTexto(snap['verificado_por'])}',
                fecha: aTexto(snap['verificado_en']),
                nota: aTexto(snap['nota_verificacion']),
                fondo: const Color(0xFFDCFCE7),
                letra: const Color(0xFF15803D),
              ),
            ],
            if (esProc) ...[
              const SizedBox(height: 8),
              _CajaTrazaVpt(
                titulo: '3. ⚡ Procesado por ${aTexto(snap['procesado_por']).isEmpty ? 'Administración' : aTexto(snap['procesado_por'])}',
                fecha: aTexto(snap['procesado_en']),
                nota: aTexto(snap['nota_procesado']),
                fondo: const Color(0xFFEEF2FF),
                letra: const Color(0xFF3730A3),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _CajaTrazaVpt extends StatelessWidget {
  const _CajaTrazaVpt({
    required this.titulo,
    required this.fecha,
    required this.nota,
    required this.fondo,
    required this.letra,
  });

  final String titulo;
  final String fecha;
  final String nota;
  final Color fondo;
  final Color letra;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.claro(fondo),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(letra))),
          if (fecha.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(fecha, style: TextStyle(fontSize: 11.5, color: pal.oscuro(letra).withValues(alpha: 0.85))),
            ),
          if (nota.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(nota, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta)),
            ),
        ],
      ),
    );
  }
}

class _FilaDatoVpt extends StatelessWidget {
  const _FilaDatoVpt(this.clave, this.valor, {this.tabular = false, this.colorValor});

  final String clave;
  final String valor;
  final bool tabular;
  final Color? colorValor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(clave, style: TextStyle(fontSize: 12.5, color: pal.gris)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              valor.isEmpty ? '—' : valor,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colorValor != null ? pal.oscuro(colorValor!) : pal.tinta,
                fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
