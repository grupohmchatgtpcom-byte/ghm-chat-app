import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../modelos/fichas.dart' show Tono, urlDelSitio;
import 'apariencia.dart';
import 'ficha_comun.dart' show FotoDeRed;

// Lo que comparten «Lavado de carro» y «Marcar salida» (18 nov 2026), las dos herramientas nuevas del grupo «Control de
// vehículo»: TOMAR las 4 vistas del carro (`App\Vehiculos\Diario\CuatroFotos` las exige las cuatro y en este orden), el
// círculo del final, los cuadros y chips de cada carro y cómo se dicen las fechas. Se ven y se tocan igual en las dos a
// propósito: quien marca una salida ya sabe tomar las fotos de un lavado. Lo que se VE después (la ficha del chat, el
// panel) es `vistas_del_carro.dart`.

Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));

const _cifras = [FontFeature.tabularFigures()];

/// La curva de salida fuerte de las dos herramientas (la `--ease-out` de la web).
const curvaControl = Cubic(0.23, 1, 0.32, 1);

/// Donde va una foto mientras baja, o detrás de la de antes tenue: oscuro, como la web (`.lv-slot.lleno`).
const _fondoFoto = Color(0xFF0F172A);

/// La foto de antes en grises (`.lv-slot.guia img` de la web): se ve el encuadre sin confundirla con la nueva.
const _enGrises = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0,
]);

// ── Cómo se dicen las fechas (`diaCorto` y `fechaCorta` de la web) ──

const _dias = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

DateTime? _fechaDe(String f) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(f.trim());
  return m == null ? null : DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
}

/// «viernes 28 nov», de una fecha `Y-m-d` (vacío si no lo es).
String diaCortoDe(String fecha) {
  final d = _fechaDe(fecha);
  return d == null ? '' : '${_dias[d.weekday % 7]} ${d.day} ${_mesesCortos[d.month - 1]}';
}

/// «miércoles 18 de noviembre».
String diaLargoDe(String fecha) {
  final d = _fechaDe(fecha);
  return d == null ? '' : '${_dias[d.weekday % 7]} ${d.day} de ${_meses[d.month - 1]}';
}

/// «hoy» o «17 nov», contra [hoy] (la fecha del servidor, la de Caracas, no la del teléfono).
String fechaCortaDe(String fecha, String hoy) {
  if (fecha.isNotEmpty && fecha == hoy) return 'hoy';
  final d = _fechaDe(fecha);
  return d == null ? '' : '${d.day} ${_mesesCortos[d.month - 1]}';
}

/// «Juan Pérez» → «Juan».
String primerNombreDe(String nombre) => nombre.trim().split(RegExp(r'\s+')).first;

/// «JESUS RUIZ» → «Jesus Ruiz», como la ficha de la web.
String nombrePropioDe(String nombre) => nombre.trim().toLowerCase().replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}');

/// «1 día», «3 días».
String diasDe(int n) => n == 1 ? '1 día' : '$n días';

String conMayuscula(String t) => t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}';

// ── Las 4 vistas para tomar ──

/// Las 4 vistas para tomar, como la web (`.lv-grid`, `.sv-grid`): dos columnas de huecos 4:3, cada uno con el nombre de su
/// vista y «1 de 4». Vacío: el borde discontinuo y la cámara. Tomada: la foto con su ✓ y el icono de repetirla. La que falta (al
/// enviar, o porque el servidor la rechazó), en rojo y diciéndolo. Con [guias] (las de después de un lavado, por clave),
/// la de antes tenue en el hueco vacío y, ya tomada la nueva, pequeña en la esquina, para encuadrarla igual.
class CuatroFotos extends StatelessWidget {
  const CuatroFotos({
    super.key,
    required this.vistas,
    required this.fotos,
    required this.alTocar,
    this.guias = const {},
    this.falta = '',
    this.prefijo = 'vista',
  });

  final List<({String clave, String nombre})> vistas;
  final Map<String, File> fotos;
  final ValueChanged<String> alTocar;

  /// La foto de antes de cada vista (dirección entera o relativa al sitio), por su clave.
  final Map<String, String> guias;

  /// La clave de la vista que falta, para pintarla en rojo.
  final String falta;

  /// El comienzo de la clave de cada hueco (`lv_frente`…), para las pruebas.
  final String prefijo;

  @override
  Widget build(BuildContext context) {
    Widget hueco(int i) {
      final v = vistas[i];
      return AspectRatio(
        aspectRatio: 4 / 3,
        child: _Hueco(
          key: ValueKey('${prefijo}_${v.clave}'),
          nombre: v.nombre,
          orden: i + 1,
          total: vistas.length,
          foto: fotos[v.clave],
          guia: guias[v.clave] ?? '',
          falta: falta == v.clave,
          alTocar: () => alTocar(v.clave),
        ),
      );
    }

    // En filas de dos con Expanded, no con Wrap: medio ancho calculado a mano a veces no cabe por una milésima y la
    // segunda baja de fila.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < vistas.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: hueco(i)),
              const SizedBox(width: 10),
              Expanded(child: i + 1 < vistas.length ? hueco(i + 1) : const SizedBox.shrink()),
            ],
          ),
        ],
      ],
    );
  }
}

class _Hueco extends StatelessWidget {
  const _Hueco({
    super.key,
    required this.nombre,
    required this.orden,
    required this.total,
    required this.foto,
    required this.guia,
    required this.falta,
    required this.alTocar,
  });

  final String nombre;
  final int orden;
  final int total;
  final File? foto;
  final String guia;
  final bool falta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final f = foto;
    final que = f != null ? 'foto tomada, toca para repetirla' : (falta ? 'falta esta foto, toca para tomarla' : 'tomar la foto');
    return Semantics(
      button: true,
      label: '$nombre: $que',
      excludeSemantics: true,
      child: Apretable(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: alTocar,
          child: f != null ? _tomada(context, f) : (guia.isNotEmpty ? _conGuia() : _vacio()),
        ),
      ),
    );
  }

  /// Lo de en medio de un hueco sin foto: la cámara, el nombre y la cuenta (o «Falta esta foto»). Con la letra grande del
  /// teléfono se achica en vez de salirse del hueco.
  Widget _rotulo({required Color tinta, required Color gris, required String abajo}) => LayoutBuilder(
        builder: (context, caja) => FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: math.max(0, caja.maxWidth - 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.photo_camera_outlined, size: 28, color: tinta),
                const SizedBox(height: 4),
                Text(nombre, textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800, color: tinta)),
                const SizedBox(height: 2),
                Text(abajo,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: TextStyle(fontSize: 11.5, height: 1.3, fontWeight: falta ? FontWeight.w800 : FontWeight.w600, color: gris, fontFeatures: _cifras)),
              ],
            ),
          ),
        ),
      );

  Widget _vacio() {
    return CustomPaint(
      foregroundPainter: _Borde(color: falta ? _rojo : pal.oscuro(const Color(0xFF94A3B8)), grosor: falta ? 2.5 : 2, continuo: falta),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(color: pal.claro(falta ? const Color(0xFFFEF2F2) : const Color(0xFFF8FAFC)), borderRadius: BorderRadius.circular(16)),
        child: _rotulo(tinta: falta ? _rojo : _tinta, gris: falta ? _rojo : _gris, abajo: falta ? 'Falta esta foto' : '$orden de $total'),
      ),
    );
  }

  /// Vacío con la de antes detrás: tenue y en grises, sobre oscuro.
  Widget _conGuia() {
    return Container(
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: falta ? const Color(0xFFEF4444) : const Color(0xFFCBD5E1), width: falta ? 2.5 : 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: _fondoFoto),
            Opacity(opacity: 0.38, child: ColorFiltered(colorFilter: _enGrises, child: FotoDeRed(urlDelSitio(guia), respaldo: const SizedBox.shrink()))),
            Center(
              child: _rotulo(
                tinta: Colors.white,
                gris: falta ? const Color(0xFFFECACA) : const Color(0xFFE2E8F0),
                abajo: falta ? 'Falta esta foto' : '$orden de $total · como en la de antes',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tomada(BuildContext context, File f) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Container(
      // La que el servidor rechazó y todavía no se repitió: el aro rojo, como `.lv-slot.falta` de la web.
      foregroundDecoration: falta ? BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFEF4444), width: 3)) : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: _fondoFoto),
            // Entra con un fundido corto, para que se note cuál cambió; las que ya estaban en memoria salen sin él.
            Image.file(
              f,
              fit: BoxFit.cover,
              cacheWidth: 640,
              gaplessPlayback: true,
              frameBuilder: (context, hijo, cuadro, sincronica) => sincronica || quieto
                  ? hijo
                  : AnimatedOpacity(opacity: cuadro == null ? 0 : 1, duration: const Duration(milliseconds: 180), curve: Curves.easeOut, child: hijo),
              errorBuilder: (context, error, pila) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54)),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(
                  color: Color(0xFF16A34A),
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Color(0x4D000000), blurRadius: 3, offset: Offset(0, 1))],
                ),
                child: const Icon(Icons.check_rounded, size: 16, color: Colors.white),
              ),
            ),
            if (guia.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Align(
                  alignment: Alignment.topRight,
                  child: FractionallySizedBox(widthFactor: 0.36, child: AspectRatio(aspectRatio: 4 / 3, child: _Esquina(url: guia))),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 20, 10, 8),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD90F172A), Color(0x000F172A)]),
                ),
                // El nombre de la vista entero (con «Repetir» en palabras no cabía «Lado del chofer»); que se repite tocándola
                // lo dice el icono, y al lector de pantalla, la etiqueta del hueco.
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.refresh_rounded, size: 18, color: Color(0xD9FFFFFF)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La de antes en la esquina de la de después (`.lv-esquina` de la web).
class _Esquina extends StatelessWidget {
  const _Esquina({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF334155),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FotoDeRed(urlDelSitio(url), respaldo: const SizedBox.shrink()),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ColoredBox(
                color: Color(0xB30F172A),
                child: Text('Antes', textAlign: TextAlign.center, style: TextStyle(fontSize: 9.5, height: 1.5, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// El borde del hueco: discontinuo mientras espera su foto (el `dashed` de la web, rayas de 7 con huecos de 5) y continuo
/// cuando falta.
class _Borde extends CustomPainter {
  const _Borde({required this.color, required this.grosor, this.continuo = false});

  final Color color;
  final double grosor;
  final bool continuo;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(grosor / 2), Radius.circular(16 - grosor / 2));
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor;
    if (continuo) {
      canvas.drawRRect(r, p);
      return;
    }
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, math.min(d + 7, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Borde antes) => antes.color != color || antes.grosor != grosor || antes.continuo != continuo;
}

/// «Antes ············ 2 de 4»: cuántas van de las cuatro.
class CuentaDeFotos extends StatelessWidget {
  const CuentaDeFotos({super.key, required this.titulo, required this.hechas, required this.total, this.grande = false});

  final String titulo;
  final int hechas;
  final int total;

  /// Como título de su bloque (la salida), no como rótulo encima de la cuadrícula (el lavado).
  final bool grande;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(titulo, style: grande ? TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta) : TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _suave)),
        ),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '$hechas', style: TextStyle(fontWeight: FontWeight.w800, color: _tinta)),
            TextSpan(text: ' de $total'),
          ]),
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _gris, fontFeatures: _cifras),
        ),
      ],
    );
  }
}

// ── Las piezas de la lista de carros ──

/// El cuadro de un carro en la lista, del color de lo que le pasa: así se lee de un vistazo cuál toca.
class CuadroDeEstado extends StatelessWidget {
  const CuadroDeEstado({super.key, required this.icono, required this.tono});

  final IconData icono;
  final Tono tono;

  @override
  Widget build(BuildContext context) => Container(
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(14)),
        child: Icon(icono, size: 24, color: tono.letra),
      );
}

/// El chip de lo que le pasa a un carro («Vencido hace 2 días», «Salió 9:44 am a Galpón»).
class ChipDeEstado extends StatelessWidget {
  const ChipDeEstado(this.texto, this.tono, {super.key});

  final String texto;
  final Tono tono;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(20), border: Border.all(color: tono.borde)),
        child: Text(texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w800, color: tono.letra, fontFeatures: _cifras)),
      );
}

/// Se achica un poco mientras se aprieta (el `:active { scale(.97) }` de la web): el dedo ve que la pantalla lo oyó. Si el
/// dedo se mueve (es para desplazar la lista), se suelta. Sin animación si el teléfono las quitó.
class Apretable extends StatefulWidget {
  const Apretable({super.key, required this.child, this.escala = 0.97});

  final Widget child;
  final double escala;

  @override
  State<Apretable> createState() => _ApretableState();
}

class _ApretableState extends State<Apretable> {
  bool _abajo = false;
  Offset _desde = Offset.zero;

  void _poner(bool v) {
    if (_abajo != v && mounted) setState(() => _abajo = v);
  }

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (e) {
        _desde = e.position;
        _poner(true);
      },
      onPointerMove: (e) {
        if (_abajo && (e.position - _desde).distance > 10) _poner(false);
      },
      onPointerUp: (_) => _poner(false),
      onPointerCancel: (_) => _poner(false),
      child: AnimatedScale(
        scale: _abajo && !quieto ? widget.escala : 1,
        duration: Duration(milliseconds: _abajo ? 100 : 160),
        curve: curvaControl,
        child: widget.child,
      ),
    );
  }
}

/// El círculo del final con su icono («Quedó lavado», «Salió»): entra creciendo un poco, de 0,82 a 1 en 420 ms (`lv-pop`
/// de la web). Es el único momento con animación propia de las dos herramientas: ya está guardado. Quieto si el teléfono
/// quitó las animaciones.
class CirculoDeListo extends StatelessWidget {
  const CirculoDeListo({super.key, required this.icono, required this.fondo, required this.color});

  final IconData icono;
  final Color fondo;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final circulo = Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(color: fondo, shape: BoxShape.circle),
      child: Icon(icono, size: 46, color: color),
    );
    if (MediaQuery.disableAnimationsOf(context)) return circulo;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.82, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: curvaControl,
      builder: (context, t, hijo) => Opacity(opacity: ((t - 0.82) / 0.18).clamp(0.0, 1.0), child: Transform.scale(scale: t, child: hijo)),
      child: circulo,
    );
  }
}
