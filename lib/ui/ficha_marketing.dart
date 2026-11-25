import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../modelos/marketing.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/marketing.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Sustituto en tests de `launchUrl` para comprobar el enlace directo a Drive desde la tarjeta del chat.
@visibleForTesting
Future<bool> Function(Uri url)? abrirDescargaFichaDePrueba;

/// Espera entre reintentos de miniatura de Drive (1,5 s y 3 s, igual que `reintentarMiniaturaMkt` de la web).
Duration Function(int intento) esperaReintentoMiniaturaMarketing = (intento) => Duration(milliseconds: 1500 * intento);

/// La tarjeta de «Material de marketing» en la burbuja del chat (`entidad_tipo == 'marketing'`).
class TarjetaMarketing extends StatelessWidget {
  const TarjetaMarketing({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  static const _acento = Color(0xFF0891B2);
  static const _ambar = Color(0xFFB45309);

  Future<void> _descargar(BuildContext context, ArchivoMarketing a) async {
    final uri = Uri.tryParse(a.descarga.isNotEmpty ? a.descarga : urlDescargaDrive(a.id));
    if (uri == null || !uri.hasScheme) {
      avisoCorto(context, 'Este archivo no tiene enlace de descarga.', mal: true);
      return;
    }
    final abrir = abrirDescargaFichaDePrueba ?? (Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
    final ok = await abrir(uri);
    if (!ok && context.mounted) {
      avisoCorto(context, 'No se pudo abrir la descarga.', mal: true);
    }
  }

  Future<void> _compartir(BuildContext context, ArchivoMarketing a, String texto) async {
    final err = await compartirArchivoMarketing(a, texto);
    if (err != null && context.mounted) {
      avisoCorto(context, err, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final texto = txt(s, 'texto');
    final fechaPub = fechaPublicarDMY(txt(s, 'fecha_publicar'));
    final tipos = s['tipos'] is List
        ? [for (final t in s['tipos'] as List) nombreTipoMarketing(aTexto(t)).trim()].where((t) => t.isNotEmpty).toList()
        : const <String>[];
    final archivos = s['archivos'] is List
        ? [
            for (final a in s['archivos'] as List)
              if (a is Map) ArchivoMarketing.fromJson(Map<String, dynamic>.from(a)),
          ]
        : const <ArchivoMarketing>[];
    final pie = [txt(s, 'usuario_nombre'), txt(s, 'fecha')].where((x) => x.isNotEmpty).join(' · ');

    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '📣',
            titulo: tipos.isEmpty ? 'Material de marketing' : 'Material de marketing · ${tipos.join(', ')}',
            color: _acento,
            envolver: true,
          ),
          if (fechaPub.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Publicar: $fechaPub',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(_ambar)),
            ),
          ],
          if (texto.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: pal.superficie,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: pal.borde),
              ),
              child: SelectableText(
                texto,
                style: TextStyle(fontSize: 13, height: 1.35, color: pal.tinta),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: texto));
                avisoCorto(context, 'Texto copiado');
              },
              style: FilledButton.styleFrom(
                backgroundColor: _acento,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(42),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Copiar texto', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
          if (archivos.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < archivos.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _FilaArchivoMarketing(
                archivo: archivos[i],
                onDescargar: () => _descargar(context, archivos[i]),
                onCompartir: () => _compartir(context, archivos[i], texto),
              ),
            ],
          ],
          if (pie.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(pie, style: TextStyle(fontSize: 11.5, color: pal.gris)),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => MarketingPantalla(api: c.api)),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tinta2,
              backgroundColor: pal.superficie,
              side: BorderSide(color: pal.borde),
              minimumSize: const Size.fromHeight(42),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Abrir Material de marketing', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _FilaArchivoMarketing extends StatelessWidget {
  const _FilaArchivoMarketing({
    required this.archivo,
    required this.onDescargar,
    required this.onCompartir,
  });

  final ArchivoMarketing archivo;
  final VoidCallback onDescargar;
  final VoidCallback onCompartir;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.borde),
      ),
      child: Row(
        children: [
          _MiniaturaDrive(archivo: archivo),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              archivo.nombre,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onCompartir,
            tooltip: 'Compartir',
            icon: Icon(Icons.share_outlined, size: 19, color: pal.tinta2),
            visualDensity: VisualDensity.compact,
          ),
          FilledButton(
            onPressed: onDescargar,
            style: FilledButton.styleFrom(
              backgroundColor: TarjetaMarketing._acento,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Descargar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _MiniaturaDrive extends StatefulWidget {
  const _MiniaturaDrive({required this.archivo});

  final ArchivoMarketing archivo;

  @override
  State<_MiniaturaDrive> createState() => _MiniaturaDriveState();
}

class _MiniaturaDriveState extends State<_MiniaturaDrive> {
  int _intento = 0;
  bool _agotado = false;
  Timer? _timer;

  @override
  void didUpdateWidget(covariant _MiniaturaDrive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.archivo.id != widget.archivo.id || oldWidget.archivo.miniatura != widget.archivo.miniatura) {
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

  String _icono() {
    final m = widget.archivo.mime.toLowerCase();
    if (m.startsWith('video/')) return '🎬';
    if (m.startsWith('image/')) return '🖼️';
    return '📄';
  }

  String _url() {
    if (widget.archivo.id.isNotEmpty) return urlMiniaturaDrive(widget.archivo.id, intento: _intento);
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
    _timer = Timer(esperaReintentoMiniaturaMarketing(siguiente), () {
      if (!mounted) return;
      setState(() => _intento = siguiente);
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = _url();
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: pal.borde),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: _agotado || url.isEmpty
          ? Text(_icono(), style: const TextStyle(fontSize: 24))
          : Image.network(
              url,
              key: ValueKey('${url}_$_intento'),
              width: 52,
              height: 52,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) {
                _programarReintento();
                return Text(_icono(), style: const TextStyle(fontSize: 24));
              },
            ),
    );
  }
}
