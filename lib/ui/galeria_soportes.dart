import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';

/// Un soporte del mosaico: una foto (su [imagen]) o un PDF. [alAbrirAparte]: un PDF o una foto que no cargó se abren
/// fuera (el navegador o la app del teléfono).
class Soporte {
  const Soporte({this.imagen, this.miniatura, this.pdf = false, this.cargando = false, this.alAbrirAparte});

  final ImageProvider? imagen;

  /// Versión ligera para la rejilla (p. ej. `?thumb=1` en conteo); al tocar abre [imagen].
  final ImageProvider? miniatura;
  final bool pdf;

  /// Todavía se está pidiendo (los comprobantes del cobro).
  final bool cargando;
  final VoidCallback? alAbrirAparte;
}

/// ¿Es un PDF por su dirección? (`/\.pdf($|[?#])/i` de la web.)
bool esPdf(String url) => RegExp(r'\.pdf($|[?#])', caseSensitive: false).hasMatch(url);

/// Los soportes en grande dentro de su ficha, como la web (`chatGaleriaSoportes`, 24 oct 2026): uno entero; dos lado a
/// lado; tres, uno arriba y dos debajo; cuatro o más, en 2 × 2 con «+N» en la cuarta. Tocar una foto abre el visor
/// con todas (zoom de dos dedos); un PDF o una foto que no cargó se abre aparte.
class GaleriaSoportes extends StatelessWidget {
  const GaleriaSoportes({super.key, required this.soportes, this.titulo = 'Soporte', this.alVerTodos});

  final List<Soporte> soportes;
  final String titulo;

  /// «+N»: con él, lo abre quien sabe traerlos todos (el cobro); sin él, el visor desde el quinto.
  final VoidCallback? alVerTodos;

  void _abrir(BuildContext context, int i) {
    final s = soportes[i];
    if (s.cargando) return;
    if (s.pdf || s.imagen == null) {
      s.alAbrirAparte?.call();
      return;
    }
    // Al visor van solo las fotos; empieza por la tocada.
    final fotos = <ImageProvider>[];
    var inicial = 0;
    for (var k = 0; k < soportes.length; k++) {
      final x = soportes[k];
      if (x.pdf || x.imagen == null) continue;
      if (k == i) inicial = fotos.length;
      fotos.add(x.imagen!);
    }
    verImagenes(context, fotos, inicial: inicial, titulo: titulo);
  }

  Widget _casilla(BuildContext context, int i, double alto, {bool entera = false, int mas = 0}) {
    final s = soportes[i];
    final Widget dentro;
    if (s.cargando) {
      dentro = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2)));
    } else if (s.pdf || s.imagen == null) {
      dentro = _Caja(icono: s.pdf ? Icons.picture_as_pdf_rounded : Icons.attach_file_rounded, texto: '${s.pdf ? 'PDF · ' : ''}$titulo ${i + 1}');
    } else {
      dentro = Image(
        image: s.miniatura ?? s.imagen!,
        fit: entera ? BoxFit.contain : BoxFit.cover,
        width: double.infinity,
        height: alto,
        gaplessPlayback: true,
        loadingBuilder: (context, hijo, progreso) => progreso == null
            ? hijo
            : ColoredBox(
                color: pal.claro(Color(0xFFE9EDF2)),
                child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.2))),
              ),
        // Una foto que no llega (borrada, o el anti-bots del hosting) se cambia por su recuadro, y se abre aparte.
        errorBuilder: (context, _, __) => _Caja(icono: Icons.attach_file_rounded, texto: '$titulo ${i + 1}'),
      );
    }
    return GestureDetector(
      onTap: () {
        if (mas > 0 && alVerTodos != null) {
          alVerTodos!();
        } else {
          _abrir(context, mas > 0 ? 4 : i);
        }
      },
      child: SizedBox(
        height: alto,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: pal.claro(Color(0xFFF1F5F9)), child: dentro),
            if (mas > 0)
              ColoredBox(
                color: const Color(0x8C0F172A),
                child: Center(child: Text('+$mas', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800))),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = soportes.length;
    if (n == 0) return const SizedBox.shrink();
    const hueco = 3.0;
    final Widget rejilla;
    // Las alturas de la web: una, 340 entera; dos, 230; tres, 200 arriba y 150 abajo; cuatro o más, 150.
    if (n == 1) {
      rejilla = _casilla(context, 0, 320, entera: true);
    } else if (n == 2) {
      rejilla = Row(children: [
        Expanded(child: _casilla(context, 0, 220)),
        const SizedBox(width: hueco),
        Expanded(child: _casilla(context, 1, 220)),
      ]);
    } else if (n == 3) {
      rejilla = Column(children: [
        _casilla(context, 0, 195),
        const SizedBox(height: hueco),
        Row(children: [
          Expanded(child: _casilla(context, 1, 145)),
          const SizedBox(width: hueco),
          Expanded(child: _casilla(context, 2, 145)),
        ]),
      ]);
    } else {
      rejilla = Column(children: [
        Row(children: [
          Expanded(child: _casilla(context, 0, 145)),
          const SizedBox(width: hueco),
          Expanded(child: _casilla(context, 1, 145)),
        ]),
        const SizedBox(height: hueco),
        Row(children: [
          Expanded(child: _casilla(context, 2, 145)),
          const SizedBox(width: hueco),
          Expanded(child: _casilla(context, 3, 145, mas: n > 4 ? n - 4 : 0)),
        ]),
      ]);
    }
    // El hueco entre fotos es del gris de la web (`.sop-gal` lleva ese fondo).
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: ColoredBox(color: pal.claro(Color(0xFFE2E8F0)), child: rejilla)),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    // `.sop-gal-doc`: el icono grande y debajo, en azul, qué es.
    return ColoredBox(
      color: pal.claro(Color(0xFFF1F5F9)),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, color: pal.oscuro(Color(0xFF475569)), size: 32),
            const SizedBox(height: 4),
            Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(Color(0xFF1D4ED8)))),
          ],
        ),
      ),
    );
  }
}

/// Los comprobantes de un cobro en el mosaico: el snapshot solo dice cuántos son (`fotos`), y cada uno se pide por la
/// puerta de la app (`ajax/cobro?accion=foto`, que pregunta `CobrosChat::puedeVer`). Se guardan en memoria: la ficha se
/// repinta con cada sondeo y no los vuelve a pedir.
class GaleriaComprobantesCobro extends StatefulWidget {
  const GaleriaComprobantesCobro({super.key, required this.api, required this.id, required this.fotos, required this.alVerTodos});

  final Api api;
  final int id;
  final int fotos;

  /// «+N» o un PDF: el visor de siempre del cobro, con todos.
  final VoidCallback alVerTodos;

  @override
  State<GaleriaComprobantesCobro> createState() => _GaleriaComprobantesCobroState();
}

class _GaleriaComprobantesCobroState extends State<GaleriaComprobantesCobro> {
  static final _guardados = <String, ({Uint8List datos, bool imagen})>{};
  static final _pidiendo = <String, Future<void>>{};
  static final _fallidos = <String>{};

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  Future<void> _pedir() async {
    final hasta = widget.fotos < 4 ? widget.fotos : 4;
    for (var n = 0; n < hasta; n++) {
      final clave = '${widget.id}-$n';
      if (_guardados.containsKey(clave)) continue;
      final f = _pidiendo[clave] ??= _uno(clave, n);
      await f;
      if (mounted) setState(() {});
    }
  }

  Future<void> _uno(String clave, int n) async {
    try {
      final r = exigirExito(await widget.api.get('/ajax/cobro', query: {'accion': 'foto', 'id': '${widget.id}', 'n': '$n'}));
      final datos = base64Decode(aTexto(r['datos']));
      // Que la memoria no crezca sin fin en un chat de cobranza: se olvidan los primeros.
      if (_guardados.length > 60) _guardados.remove(_guardados.keys.first);
      _guardados[clave] = (datos: datos, imagen: aTexto(r['tipo']).startsWith('image/'));
    } catch (_) {
      // Sin red o sin permiso: queda su recuadro, y tocarlo abre el visor de siempre.
      _fallidos.add(clave);
    } finally {
      _pidiendo.remove(clave);
    }
  }

  @override
  Widget build(BuildContext context) {
    final soportes = <Soporte>[];
    for (var n = 0; n < widget.fotos; n++) {
      final g = _guardados['${widget.id}-$n'];
      soportes.add(Soporte(
        imagen: g != null && g.imagen ? MemoryImage(g.datos) : null,
        pdf: g != null && !g.imagen,
        cargando: g == null && n < 4 && !_fallidos.contains('${widget.id}-$n'),
        alAbrirAparte: widget.alVerTodos,
      ));
    }
    return GaleriaSoportes(soportes: soportes, titulo: 'Comprobante', alVerTodos: widget.alVerTodos);
  }
}
