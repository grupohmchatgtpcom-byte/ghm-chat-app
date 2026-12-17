import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import 'apariencia.dart';

/// Paleta semántica estilo Apple iOS (HIG + Liquid Glass) compartida entre la herramienta del chat
/// y el Dashboard de Supervisión Master. Se adapta automáticamente al modo nocturno de la app.
class SupPaleta {
  const SupPaleta({
    required this.oscuro,
    required this.bg,
    required this.card,
    required this.card2,
    required this.fill,
    required this.fill2,
    required this.label,
    required this.label2,
    required this.label3,
    required this.sep,
    required this.glass,
    required this.glassBorder,
    required this.tint,
    required this.tintSoft,
    required this.green,
    required this.greenInk,
    required this.greenSoft,
    required this.orange,
    required this.orangeInk,
    required this.orangeSoft,
    required this.red,
    required this.redInk,
    required this.redSoft,
    required this.gray,
  });

  final bool oscuro;
  final Color bg;
  final Color card;
  final Color card2;
  final Color fill;
  final Color fill2;
  final Color label;
  final Color label2;
  final Color label3;
  final Color sep;
  final Color glass;
  final Color glassBorder;
  final Color tint;
  final Color tintSoft;
  final Color green;
  final Color greenInk;
  final Color greenSoft;
  final Color orange;
  final Color orangeInk;
  final Color orangeSoft;
  final Color red;
  final Color redInk;
  final Color redSoft;
  final Color gray;

  static const claro = SupPaleta(
    oscuro: false,
    bg: Color(0xFFF2F2F7),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFF2F2F7),
    fill: Color(0x1F787880),
    fill2: Color(0x33787880),
    label: Color(0xFF000000),
    label2: Color(0xA33C3C43),
    label3: Color(0x613C3C43),
    sep: Color(0x293C3C43),
    glass: Color(0xCCF9F9FB),
    glassBorder: Color(0x1F3C3C43),
    tint: Color(0xFF007AFF),
    tintSoft: Color(0x1F007AFF),
    green: Color(0xFF34C759),
    greenInk: Color(0xFF1B7A34),
    greenSoft: Color(0x2434C759),
    orange: Color(0xFFFF9500),
    orangeInk: Color(0xFFA65600),
    orangeSoft: Color(0x26FF9500),
    red: Color(0xFFFF3B30),
    redInk: Color(0xFFC9231B),
    redSoft: Color(0x21FF3B30),
    gray: Color(0xFF8E8E93),
  );

  static const noche = SupPaleta(
    oscuro: true,
    bg: Color(0xFF000000),
    card: Color(0xFF1C1C1E),
    card2: Color(0xFF2C2C2E),
    fill: Color(0x3D787880),
    fill2: Color(0x5C787880),
    label: Color(0xFFFFFFFF),
    label2: Color(0xA8EBEBF5),
    label3: Color(0x66EBEBF5),
    sep: Color(0x8C545458),
    glass: Color(0xCC1C1C1E),
    glassBorder: Color(0x1FFFFFFF),
    tint: Color(0xFF0A84FF),
    tintSoft: Color(0x330A84FF),
    green: Color(0xFF30D158),
    greenInk: Color(0xFF30D158),
    greenSoft: Color(0x2E30D158),
    orange: Color(0xFFFF9F0A),
    orangeInk: Color(0xFFFF9F0A),
    orangeSoft: Color(0x33FF9F0A),
    red: Color(0xFFFF453A),
    redInk: Color(0xFFFF453A),
    redSoft: Color(0x33FF453A),
    gray: Color(0xFF8E8E93),
  );

  static SupPaleta of(BuildContext context) {
    final esOscuro = Apariencia.instancia.nocturno || Theme.of(context).brightness == Brightness.dark;
    return esOscuro ? noche : claro;
  }
}

String supPctTxt(double valor) => '${valor.toStringAsFixed(1).replaceAll('.', ',')}%';

String supClasificar(double pct) {
  if (pct >= 85.0) return 'aprobado';
  if (pct >= 65.0) return 'atencion';
  return 'critico';
}

String supEtiquetaResultado(String resultado) => switch (resultado) {
      'aprobado' => 'Aprobado',
      'atencion' => 'Atención',
      'critico' => 'Crítico',
      _ => 'Pendiente',
    };

Color supColorPuntaje(SupPaleta p, double pct) {
  if (pct >= 85.0) return p.green;
  if (pct >= 65.0) return p.orange;
  return p.red;
}

({Color bg, Color fg}) supColoresPill(SupPaleta p, String clave) => switch (clave) {
      'aprobado' || 'cumple' => (bg: p.greenSoft, fg: p.greenInk),
      'atencion' || 'regular' => (bg: p.orangeSoft, fg: p.orangeInk),
      'critico' || 'no_cumple' => (bg: p.redSoft, fg: p.redInk),
      'texto' => (bg: p.tintSoft, fg: p.tint),
      _ => (bg: p.fill, fg: p.label2),
    };

/// Anillo circular estilo Apple Activity / Health con porcentaje central en cifras tabulares.
class SupAnilloPorcentaje extends StatelessWidget {
  const SupAnilloPorcentaje({
    super.key,
    required this.porcentaje,
    required this.color,
    required this.centro,
    required this.subtitulo,
    this.tamano = 112,
    this.grosor = 11,
    this.tamanoCentro = 22,
  });

  final double porcentaje;
  final Color color;
  final String centro;
  final String subtitulo;
  final double tamano;
  final double grosor;
  final double tamanoCentro;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final sinAnim = MediaQuery.disableAnimationsOf(context);
    final objetivo = (porcentaje / 100.0).clamp(0.0, 1.0);

    Widget anillo(double fraccion) => SizedBox(
          width: tamano,
          height: tamano,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(tamano),
                painter: _AnilloPainter(
                  fraccion: fraccion,
                  color: color,
                  fondo: p.fill,
                  grosor: grosor,
                ),
              ),
              Padding(
                padding: EdgeInsets.all(grosor + 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        centro,
                        style: TextStyle(
                          fontSize: tamanoCentro,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.label2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    if (sinAnim) return anillo(objetivo);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: objetivo),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => anillo(v),
    );
  }
}

class _AnilloPainter extends CustomPainter {
  const _AnilloPainter({
    required this.fraccion,
    required this.color,
    required this.fondo,
    required this.grosor,
  });

  final double fraccion;
  final Color color;
  final Color fondo;
  final double grosor;

  @override
  void paint(Canvas canvas, Size size) {
    final centro = Offset(size.width / 2, size.height / 2);
    final radio = (math.min(size.width, size.height) - grosor) / 2;
    final paintFondo = Paint()
      ..color = fondo
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor;
    canvas.drawCircle(centro, radio, paintFondo);

    if (fraccion > 0.001) {
      final paintArco = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = grosor
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: centro, radius: radio),
        -math.pi / 2,
        2 * math.pi * fraccion,
        false,
        paintArco,
      );
    }
  }

  @override
  bool shouldRepaint(_AnilloPainter old) =>
      old.fraccion != fraccion || old.color != color || old.fondo != fondo || old.grosor != grosor;
}

/// Barra superior translúcida estilo Liquid Glass (solo en capa funcional de navegación).
class SupGlassNavBar extends StatelessWidget {
  const SupGlassNavBar({
    super.key,
    required this.titulo,
    this.subtitulo,
    this.mostrarTitulo = true,
    this.textoAtras,
    this.alVolver,
    this.derecha,
    this.inferior,
  });

  final String titulo;
  final String? subtitulo;
  final bool mostrarTitulo;
  final String? textoAtras;
  final VoidCallback? alVolver;
  final Widget? derecha;
  final Widget? inferior;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final altoContraste = MediaQuery.highContrastOf(context);
    final contenido = Container(
      decoration: BoxDecoration(
        color: altoContraste ? p.card : p.glass,
        border: Border(bottom: BorderSide(color: p.glassBorder, width: 0.6)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 44,
                child: Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 72, maxWidth: 112),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: alVolver == null
                            ? const SizedBox.shrink()
                            : Semantics(
                                button: true,
                                label: textoAtras ?? 'Atrás',
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: alVolver,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.chevron_left_rounded, color: p.tint, size: 26),
                                        Flexible(
                                          child: Text(
                                            textoAtras ?? 'Atrás',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: p.tint),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: AnimatedOpacity(
                        opacity: mostrarTitulo ? 1 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              titulo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.25,
                                color: p.label,
                              ),
                            ),
                            if (subtitulo != null && subtitulo!.isNotEmpty)
                              Text(
                                subtitulo!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: p.label2),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 72),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: derecha ?? const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ),
              ),
              if (inferior != null) ...[
                const SizedBox(height: 6),
                inferior!,
              ],
            ],
          ),
        ),
      ),
    );

    if (altoContraste) return contenido;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: contenido,
      ),
    );
  }
}

/// Cápsula inferior flotante estilo Liquid Glass para el dock de acciones o las 3 pestañas del Dashboard.
class SupGlassDock extends StatelessWidget {
  const SupGlassDock({
    super.key,
    required this.child,
    this.radio = 24,
    this.padding = const EdgeInsets.all(6),
    this.margen = const EdgeInsets.fromLTRB(16, 0, 16, 12),
  });

  final Widget child;
  final double radio;
  final EdgeInsets padding;
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final altoContraste = MediaQuery.highContrastOf(context);
    final cuerpo = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: altoContraste ? p.card : p.glass,
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: p.glassBorder, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.oscuro ? 0.45 : 0.09),
            blurRadius: 28,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: margen,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radio),
          child: altoContraste
              ? cuerpo
              : BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                  child: cuerpo,
                ),
        ),
      ),
    );
  }
}

/// Control segmentado estilo iOS (`Todas` / `Pendientes`, `Hoy` / `Semana` / `Mes` / `Todo`).
class SupSegmentedControl<T> extends StatelessWidget {
  const SupSegmentedControl({
    super.key,
    required this.valor,
    required this.opciones,
    required this.alCambiar,
  });

  final T valor;
  final List<({T valor, String etiqueta})> opciones;
  final ValueChanged<T> alCambiar;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final o in opciones)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (o.valor != valor) alCambiar(o.valor);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  constraints: const BoxConstraints(minHeight: 34),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: o.valor == valor ? p.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(8.5),
                    boxShadow: o.valor == valor
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: p.oscuro ? 0.25 : 0.1),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    o.etiqueta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.label,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Buscador estilo iOS con esquinas suaves y botón limpiar.
class SupSearchField extends StatelessWidget {
  const SupSearchField({
    super.key,
    required this.controlador,
    required this.placeholder,
    required this.alCambiar,
    this.campoKey,
  });

  final TextEditingController controlador;
  final String placeholder;
  final ValueChanged<String> alCambiar;
  final Key? campoKey;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    return TextField(
      key: campoKey,
      controller: controlador,
      onChanged: alCambiar,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, color: p.label),
      decoration: InputDecoration(
        hintText: placeholder,
        hintStyle: TextStyle(fontSize: 16, color: p.label2),
        prefixIcon: Icon(Icons.search_rounded, size: 20, color: p.label2),
        suffixIcon: controlador.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Limpiar',
                onPressed: () {
                  controlador.clear();
                  alCambiar('');
                },
                icon: Icon(Icons.cancel_rounded, size: 19, color: p.label3),
              ),
        filled: true,
        fillColor: p.fill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.tint, width: 1.5)),
      ),
    );
  }
}

/// Encabezado de sección iOS en mayúsculas discretas.
class SupSectionHeader extends StatelessWidget {
  const SupSectionHeader(this.titulo, {super.key, this.derecha});

  final String titulo;
  final String? derecha;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              titulo.toUpperCase(),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
                color: p.label2,
              ),
            ),
          ),
          if (derecha != null && derecha!.isNotEmpty)
            Text(
              derecha!,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.label2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}

/// Contenedor Inset Grouped List estilo iOS (`#FFFFFF` / `#1C1C1E`, radio 20).
class SupInsetGroup extends StatelessWidget {
  const SupInsetGroup({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: padding ?? EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Separador fino de fila iOS con sangría izquierda.
class SupSeparador extends StatelessWidget {
  const SupSeparador({super.key, this.sangria = 16});

  final double sangria;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    return Padding(
      padding: EdgeInsets.only(left: sangria),
      child: Divider(height: 0.6, thickness: 0.6, color: p.sep),
    );
  }
}

/// Pastilla semántica de estado o puntaje.
class SupPastilla extends StatelessWidget {
  const SupPastilla({super.key, required this.texto, required this.clave});

  final String texto;
  final String clave;

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final c = supColoresPill(p, clave);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        texto,
        maxLines: 1,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: c.fg,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
