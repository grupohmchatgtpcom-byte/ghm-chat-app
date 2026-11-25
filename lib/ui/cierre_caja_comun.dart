import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'apariencia.dart';

/// Colores de fondo y texto para cada `estado_clave` del cierre de caja (`incompleto`, `por_recibir`, `devuelto`,
/// `recibido`, `verificado`, `eliminado`), alineados con la web.
(Color fondo, Color letra) coloresEstadoCierre(String clave) => switch (clave) {
      'verificado' => (const Color(0xFFE6F7F5), const Color(0xFF0F766E)),
      'recibido' => (const Color(0xFFE7F6EC), const Color(0xFF15803D)),
      'por_recibir' => (const Color(0xFFE8EFFF), const Color(0xFF2563EB)),
      'devuelto' => (const Color(0xFFFFEDD5), const Color(0xFFC2410C)),
      'eliminado' => (const Color(0xFFFDECEC), const Color(0xFFC81E1E)),
      _ => (const Color(0xFFFFF4E5), const Color(0xFFB45309)),
    };

/// Color principal asociado a cada `estado_clave` del cierre de caja.
Color colorEstadoCierre(String clave) => coloresEstadoCierre(clave).$2;

/// Píldora del estado vivo del cierre de caja (`estado` + sufijo opcional como `recibido_por` o `verificado_por`).
class ChipEstadoCierre extends StatelessWidget {
  const ChipEstadoCierre({super.key, required this.clave, required this.etiqueta, this.sufijo});

  final String clave;
  final String etiqueta;
  final String? sufijo;

  @override
  Widget build(BuildContext context) {
    final texto = '${etiqueta.trim()}${(sufijo ?? '').isEmpty ? '' : ' ${sufijo!.trim()}'}'.trim();
    if (texto.isEmpty) return const SizedBox.shrink();
    final (fondo, letra) = coloresEstadoCierre(clave);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(letra)),
      ),
    );
  }
}

/// Barra de 3 pasos del cierre de caja (`Cerrada` → `Recibida` → `Verificada`) según `pasos` del servidor.
class PasosCierreCaja extends StatelessWidget {
  const PasosCierreCaja({super.key, required this.pasos, this.compacto = false});

  final List<Map<String, dynamic>> pasos;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    if (pasos.isEmpty) return const SizedBox.shrink();
    final radio = compacto ? 10.0 : 11.5;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < pasos.length; i++) _pasoColumna(i, radio),
        ],
      ),
    );
  }

  Widget _pasoColumna(int i, double radio) {
    final p = pasos[i];
    final estado = aTexto(p['estado']);
    final etiqueta = aTexto(p['etiqueta']);
    final (fondo, borde, letra, simbolo) = switch (estado) {
      'ok' => (const Color(0xFF16A34A), const Color(0xFF16A34A), Colors.white, '✓'),
      'warn' => (const Color(0xFFFFEDD5), const Color(0xFFC2410C), const Color(0xFFC2410C), '!'),
      'actual' => (const Color(0xFFE8EFFF), const Color(0xFF2563EB), const Color(0xFF2563EB), '${i + 1}'),
      _ => (pal.superficie, pal.borde, pal.gris2, '${i + 1}'),
    };
    final colorIzq = i > 0 && aTexto(pasos[i - 1]['estado']) == 'ok' ? const Color(0xFF16A34A) : pal.borde;
    final colorDer = estado == 'ok' ? const Color(0xFF16A34A) : pal.borde;

    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: i == 0 ? const SizedBox.shrink() : Container(height: 2, color: colorIzq)),
              Container(
                width: radio * 2,
                height: radio * 2,
                decoration: BoxDecoration(
                  color: estado == 'ok' ? fondo : pal.claro(fondo),
                  shape: BoxShape.circle,
                  border: Border.all(color: estado == 'ok' ? borde : pal.oscuro(borde), width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  simbolo,
                  style: TextStyle(
                    fontSize: compacto ? 10.5 : 11.5,
                    fontWeight: FontWeight.w800,
                    color: estado == 'ok' ? letra : pal.oscuro(letra),
                  ),
                ),
              ),
              Expanded(child: i == pasos.length - 1 ? const SizedBox.shrink() : Container(height: 2, color: colorDer)),
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                etiqueta,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: compacto ? 11 : 11.5,
                  fontWeight: estado == 'actual' || estado == 'ok' ? FontWeight.w800 : FontWeight.w600,
                  color: switch (estado) {
                    'ok' => pal.oscuro(const Color(0xFF15803D)),
                    'warn' => pal.oscuro(const Color(0xFFC2410C)),
                    'actual' => pal.oscuro(const Color(0xFF2563EB)),
                    _ => pal.gris,
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Línea de tiempo vertical con el historial de eventos de un cierre de caja.
class HistorialCierreCaja extends StatefulWidget {
  const HistorialCierreCaja({
    super.key,
    required this.historial,
    this.titulo = 'Historial del cierre',
    this.colapsable = false,
    this.inicialmenteAbierto = true,
  });

  final List<Map<String, dynamic>> historial;
  final String titulo;
  final bool colapsable;
  final bool inicialmenteAbierto;

  @override
  State<HistorialCierreCaja> createState() => _HistorialCierreCajaState();
}

class _HistorialCierreCajaState extends State<HistorialCierreCaja> {
  late bool _abierto = widget.inicialmenteAbierto;

  static Color _colorTono(String tono) => switch (tono) {
        'ok' => const Color(0xFF16A34A),
        'info' => const Color(0xFF2563EB),
        'warn' => const Color(0xFFD97706),
        _ => pal.gris2,
      };

  @override
  Widget build(BuildContext context) {
    if (widget.historial.isEmpty) return const SizedBox.shrink();
    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < widget.historial.length; i++) _filaEvento(widget.historial[i], ultimo: i == widget.historial.length - 1),
      ],
    );
    if (!widget.colapsable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(widget.titulo.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.4)),
          ),
          contenido,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _abierto = !_abierto),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              '${_abierto ? '▾' : '▸'} ${widget.titulo} (${widget.historial.length})',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.azulPrimario),
            ),
          ),
        ),
        if (_abierto)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: contenido,
          ),
      ],
    );
  }

  Widget _filaEvento(Map<String, dynamic> h, {required bool ultimo}) {
    final tono = aTexto(h['tono']);
    final color = _colorTono(tono);
    final quien = aTexto(h['quien']);
    final cuando = aTexto(h['cuando']);
    final obs = aTexto(h['observacion']);
    final meta = [if (quien.isNotEmpty) quien, if (cuando.isNotEmpty) cuando].join(' · ');

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                if (!ultimo)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: pal.borde,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: ultimo ? 0 : 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(h['etiqueta']), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.tinta)),
                  if (meta.isNotEmpty) Text(meta, style: TextStyle(fontSize: 11, color: pal.gris)),
                  if (obs.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('«$obs»', style: TextStyle(fontSize: 11.5, fontStyle: FontStyle.italic, color: pal.tinta2)),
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
