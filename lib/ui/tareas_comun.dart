import 'package:flutter/material.dart';

import '../modelos/tareas.dart';
import '../modelos/util.dart';
import 'apariencia.dart';
import 'avatar.dart';

// Lo que comparten las pantallas de «Tareas asignadas» (app 0.9.38): el mundo de Mi panel de la web (`chat/tareas.blade.php`)
// en nativo. El color hace UN trabajo, la urgencia: verde a tiempo, ámbar por vencer, rojo vencida y tinta lo hecho. Todo
// lo demás es tinta y papel. Cada color fijo pasa por `pal.claro` (fondos) o `pal.oscuro` (textos): de noche, las capas
// oscuras de la app con todo texto a 4,5:1.

Color get tSuelo => pal.pantalla(const Color(0xFFF1F5F9));
Color get tPapel => pal.tarjeta;
Color get tHueco => pal.claro(const Color(0xFFF8FAFC));
Color get tTinta => pal.oscuro(const Color(0xFF0F172A));
Color get tTinta2 => pal.oscuro(const Color(0xFF334155));
Color get tGris => pal.oscuro(const Color(0xFF475569));
Color get tGris2 => pal.oscuro(const Color(0xFF64748B));
Color get tLinea => pal.claro(const Color(0xFFE2E8F0));
Color get tLinea2 => pal.claro(const Color(0xFFCBD5E1));
Color get tAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get tAzulVelo => pal.claro(const Color(0xFFDBEAFE));
Color get tRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get tRojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get tVerde => pal.oscuro(const Color(0xFF15803D));
Color get tVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get tAmbar => pal.oscuro(const Color(0xFFB45309));
Color get tAmbarVelo => pal.claro(const Color(0xFFFEF3C7));

/// La flecha «›» de una fila que se abre: apenas se ve de día, como la web; de noche, un gris que se lee.
Color get tFlecha => pal.nocturno ? tGris2 : tLinea2;

/// El texto de una caja ámbar (la prórroga): más oscuro que [tAmbar], para leerse sobre su velo.
Color get tAmbarTexto => pal.oscuro(const Color(0xFF78350F));

/// El relleno del botón principal (la tinta) y lo que va encima.
Color get tBoton => pal.nocturno ? pal.tinta : const Color(0xFF0F172A);
Color get tSobreBoton => pal.nocturno ? pal.fondo : Colors.white;

const tTabular = [FontFeature.tabularFigures()];

/// El tono de una urgencia: el que se lee y su velo (`.u-*` de la web).
({Color tono, Color velo}) tonoDeUrgencia(String u) => switch (u) {
      urgPorVencer => (tono: tAmbar, velo: tAmbarVelo),
      urgVencida => (tono: tRojo, velo: tRojoVelo),
      urgHecha => (tono: tTinta2, velo: tLinea),
      urgHechaTarde => (tono: tAmbar, velo: tHueco),
      urgCancelada => (tono: tGris2, velo: tLinea),
      _ => (tono: tVerde, velo: tVerdeVelo),
    };

IconData iconoDeUrgencia(String u) => switch (u) {
      urgVencida => Icons.priority_high_rounded,
      urgHecha || urgHechaTarde => Icons.check_rounded,
      urgCancelada => Icons.close_rounded,
      _ => Icons.schedule_rounded,
    };

/// La sombra de las listas y las tarjetas (`--sombra-2` de la web); de noche no se ve y lleva borde.
List<BoxShadow> get tSombra => pal.nocturno
    ? const []
    : const [BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x290F172A), blurRadius: 28, spreadRadius: -16, offset: Offset(0, 12))];

Border? get tBordeDeNoche => pal.nocturno ? Border.all(color: pal.borde) : null;

/// La cara de una persona: su foto del chat encima de sus iniciales en su color (el mismo `Avatar` de los chats).
class CaraTarea extends StatelessWidget {
  const CaraTarea(this.p, {super.key, this.lado = 28, this.aro});

  final PersonaTarea p;
  final double lado;

  /// Un aro del papel alrededor (las caritas encimadas).
  final Color? aro;

  @override
  Widget build(BuildContext context) {
    final cara = ExcludeSemantics(
      child: Avatar(id: p.id, titulo: p.nombre, radio: lado / 2, color: aColor(p.color) ?? const Color(0xFF475569), foto: p.foto, usuarioId: p.id),
    );
    if (aro == null) return SizedBox(width: lado, height: lado, child: cara);
    return Container(
      width: lado + 4,
      height: lado + 4,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: aro, shape: BoxShape.circle),
      child: cara,
    );
  }
}

/// Hasta tres caritas encimadas (la gente de un equipo).
class CaritasTarea extends StatelessWidget {
  const CaritasTarea(this.gente, {super.key});

  final List<PersonaTarea> gente;

  @override
  Widget build(BuildContext context) {
    final tres = gente.take(3).toList();
    if (tres.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: 28.0 + (tres.length - 1) * 20,
      height: 28,
      child: Stack(
        children: [
          for (var i = 0; i < tres.length; i++) Positioned(left: i * 20.0, child: CaraTarea(tres[i], lado: 24, aro: tPapel)),
        ],
      ),
    );
  }
}

/// La pastilla del estado: el punto y el nombre en el tono de la urgencia, sobre el papel.
class PastillaUrgencia extends StatelessWidget {
  const PastillaUrgencia(this.urgencia, {super.key});

  final String urgencia;

  @override
  Widget build(BuildContext context) {
    final t = tonoDeUrgencia(urgencia);
    return Container(
      height: 28,
      padding: const EdgeInsets.fromLTRB(10, 0, 12, 0),
      decoration: BoxDecoration(
        color: tPapel,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.tono.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: t.tono, shape: BoxShape.circle)),
          const SizedBox(width: 7),
          Text(nombresDeUrgencia[urgencia] ?? '', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.tono)),
        ],
      ),
    );
  }
}

/// La cuenta regresiva: «Te quedan» / «Le quedan» / «Venció hace», el número grande en su color, la barra del tiempo que
/// se gasta y «Vence hoy 5:00 pm · 40 % del tiempo».
class RelojTarea extends StatelessWidget {
  const RelojTarea({super.key, required this.t, required this.ahora, this.mia = true, this.numero = 46});

  final TareaAsignada t;
  final DateTime ahora;
  final bool mia;
  final double numero;

  @override
  Widget build(BuildContext context) {
    final u = urgenciaDe(t, ahora);
    final tono = tonoDeUrgencia(u).tono;
    final vencida = u == urgVencida;
    final f = fraccionDe(t, ahora);
    final pct = (f * 100).round();
    final cifra = duracionTexto(quedaDe(t, ahora));
    final lbl = vencida ? 'Venció hace' : (mia ? 'Te quedan' : 'Le quedan');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(lbl, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  cifra,
                  key: ValueKey('t_reloj_${t.id}'),
                  maxLines: 1,
                  style: TextStyle(fontSize: numero, fontWeight: FontWeight.w800, letterSpacing: -numero * 0.03, height: 1.08, color: tono, fontFeatures: tTabular),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          label: 'Tiempo que queda',
          value: '$pct %',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: Color.alphaBlend(tono.withValues(alpha: 0.14), tLinea))),
                  // El único momento animado: la barra se acorta sola cuando la cuenta se rehace.
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: f),
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600),
                    curve: Curves.easeOutExpo,
                    builder: (context, v, _) => FractionallySizedBox(
                      widthFactor: v.clamp(0.0, 1.0),
                      alignment: Alignment.centerLeft,
                      child: DecoratedBox(decoration: BoxDecoration(color: tono, borderRadius: BorderRadius.circular(6))),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Vence '),
                  TextSpan(text: t.venceTexto, style: TextStyle(color: tTinta2, fontWeight: FontWeight.w700)),
                ]),
                style: TextStyle(fontSize: 13, color: tGris, fontFeatures: tTabular),
              ),
            ),
            const SizedBox(width: 12),
            Text(vencida ? 'Sin marcar' : '$pct % del tiempo', style: TextStyle(fontSize: 13, color: tGris, fontFeatures: tTabular)),
          ],
        ),
      ],
    );
  }
}

/// Cómo se ve una fila de tarea: la mía («De X»), la del equipo («Para X», con su cara) o dentro de una persona (sin
/// «Para», y el «De» solo si no la asignó quien mira).
enum ComoFila { mia, equipo, persona }

/// Una tarea en una lista: el icono en el velo de su urgencia, el título a dos líneas, quién y cuándo, y la pastilla con
/// el tiempo.
class FilaTarea extends StatelessWidget {
  const FilaTarea({super.key, required this.t, required this.ahora, required this.como, required this.alTocar, this.yoId = 0});

  final TareaAsignada t;
  final DateTime ahora;
  final ComoFila como;
  final VoidCallback alTocar;
  final int yoId;

  @override
  Widget build(BuildContext context) {
    final u = urgenciaDe(t, ahora);
    final tono = tonoDeUrgencia(u);
    final cerrada = !t.pendiente;
    final corto = tiempoCorto(t, ahora);
    String meta;
    if (cerrada) {
      meta = t.estado == 'hecha' ? 'Hecha ${t.hechaTexto}${u == urgHechaTarde ? ' · tarde' : ''}' : 'Cancelada ${t.canceladaTexto}';
      if (como == ComoFila.equipo) meta = '${t.para.primerNombre} · $meta';
    } else {
      meta = switch (como) {
        ComoFila.mia => 'De ${t.de.primerNombre} · vence ${t.venceTexto}',
        ComoFila.equipo => 'Para ${t.para.primerNombre} · vence ${t.venceTexto}',
        ComoFila.persona => '${t.de.id != yoId ? 'De ${t.de.primerNombre} · ' : ''}vence ${t.venceTexto}',
      };
    }
    final apagada = cerrada;
    final etiqueta = '${t.titulo} — ${nombresDeUrgencia[u] ?? ''}${cerrada ? '' : ', ${u == urgVencida ? 'venció ' : 'quedan '}$corto'}';
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('t_fila_${t.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: tono.velo, borderRadius: BorderRadius.circular(13)),
                child: Icon(iconoDeUrgencia(u), size: 21, color: tono.tono),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.titulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: apagada ? tGris : tTinta,
                        decoration: t.estado == 'cancelada' ? TextDecoration.lineThrough : null,
                        decorationColor: tLinea2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (como == ComoFila.equipo) ...[
                          Padding(padding: const EdgeInsets.only(top: 1), child: CaraTarea(t.para, lado: 18)),
                          const SizedBox(width: 6),
                        ],
                        Expanded(child: Text(meta, style: TextStyle(fontSize: 13, height: 1.35, color: tGris, fontFeatures: tTabular))),
                      ],
                    ),
                    if (!cerrada && t.prorroga != null) const Padding(padding: EdgeInsets.only(top: 5), child: MarcaProrroga()),
                  ],
                ),
              ),
              if (!cerrada) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(color: tono.velo, borderRadius: BorderRadius.circular(999)),
                    child: Text(corto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.25, color: tono.tono, fontFeatures: tTabular)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// «Pidió más tiempo», la marca ámbar debajo de una fila.
class MarcaProrroga extends StatelessWidget {
  const MarcaProrroga({super.key, this.texto = 'Pidió más tiempo'});

  final String texto;

  @override
  Widget build(BuildContext context) {
    // Sin fila: con la letra grande del teléfono, la marca se corta con «…» en vez de salirse.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: tAmbarVelo, borderRadius: BorderRadius.circular(999)),
      child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tAmbar, height: 1.2)),
    );
  }
}

/// La lista blanca de filas, con la raya entre una y otra a partir del texto.
class CajaLista extends StatelessWidget {
  const CajaLista({super.key, required this.filas, this.sangria = 66, this.plana = false});

  final List<Widget> filas;
  final double sangria;

  /// Dentro de una hoja: sin sombra, con su borde.
  final bool plana;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tPapel,
        borderRadius: BorderRadius.circular(plana ? 18 : 22),
        boxShadow: plana ? null : tSombra,
        border: plana ? Border.all(color: tLinea) : tBordeDeNoche,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < filas.length; i++) ...[
              if (i > 0) Padding(padding: EdgeInsets.only(left: sangria, right: 14), child: Divider(height: 1, thickness: 1, color: tLinea)),
              filas[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// El título de un grupo: el punto de su urgencia, el nombre y cuántas.
class TituloGrupo extends StatelessWidget {
  const TituloGrupo({super.key, required this.titulo, required this.cuantas, this.urgencia});

  final String titulo;
  final int cuantas;
  final String? urgencia;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            if (urgencia != null) ...[
              Container(width: 9, height: 9, decoration: BoxDecoration(color: tonoDeUrgencia(urgencia!).tono, shape: BoxShape.circle)),
              const SizedBox(width: 8),
            ],
            Flexible(child: Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tTinta2, letterSpacing: 0.1))),
            const SizedBox(width: 6),
            Text('$cuantas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris2, fontFeatures: tTabular)),
          ],
        ),
      ),
    );
  }
}

/// Un grupo de tareas (Vencidas, Por vencer, A tiempo): su título y su lista. Vacío, no sale.
class GrupoTareas extends StatelessWidget {
  const GrupoTareas({super.key, required this.titulo, required this.urgencia, required this.tareas, required this.ahora, required this.como, required this.alTocar, this.yoId = 0});

  final String titulo;
  final String urgencia;
  final List<TareaAsignada> tareas;
  final DateTime ahora;
  final ComoFila como;
  final void Function(TareaAsignada t) alTocar;
  final int yoId;

  @override
  Widget build(BuildContext context) {
    if (tareas.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TituloGrupo(titulo: titulo, cuantas: tareas.length, urgencia: urgencia),
          CajaLista(filas: [for (final t in tareas) FilaTarea(t: t, ahora: ahora, como: como, yoId: yoId, alTocar: () => alTocar(t))]),
        ],
      ),
    );
  }
}

/// «Hechas y canceladas», plegado: se abre al tocarlo.
class HechasPlegadas extends StatefulWidget {
  const HechasPlegadas({super.key, required this.tareas, required this.ahora, required this.como, required this.alTocar, this.yoId = 0});

  final List<TareaAsignada> tareas;
  final DateTime ahora;
  final ComoFila como;
  final void Function(TareaAsignada t) alTocar;
  final int yoId;

  @override
  State<HechasPlegadas> createState() => _HechasPlegadasState();
}

class _HechasPlegadasState extends State<HechasPlegadas> {
  bool _abierta = false;

  @override
  Widget build(BuildContext context) {
    if (widget.tareas.isEmpty) return const SizedBox.shrink();
    final sinAnimar = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: tPapel,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              key: const ValueKey('t_hechas'),
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => _abierta = !_abierta),
              child: Semantics(
                button: true,
                expanded: _abierta,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
                  child: Row(
                    children: [
                      Icon(Icons.check_rounded, size: 20, color: tTinta2),
                      const SizedBox(width: 8),
                      Expanded(child: Text('Hechas y canceladas', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: tTinta2))),
                      Text('${widget.tareas.length}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tGris2, fontFeatures: tTabular)),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _abierta ? 0.5 : 0,
                        duration: sinAnimar ? Duration.zero : const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Icon(Icons.expand_more_rounded, color: tGris2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_abierta) ...[
            const SizedBox(height: 10),
            CajaLista(filas: [
              for (final t in widget.tareas) FilaTarea(t: t, ahora: widget.ahora, como: widget.como, yoId: widget.yoId, alTocar: () => widget.alTocar(t)),
            ]),
          ],
        ],
      ),
    );
  }
}

/// Lo que se ve cuando no hay nada: el icono en su velo, la frase y la explicación.
class VacioTareas extends StatelessWidget {
  const VacioTareas({super.key, required this.titulo, required this.texto, this.icono = Icons.check_rounded, this.azul = false, this.accion});

  final String titulo;
  final String texto;
  final IconData icono;
  final bool azul;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.fromLTRB(22, 28, 22, 28),
      decoration: BoxDecoration(color: tPapel, borderRadius: BorderRadius.circular(22), boxShadow: tSombra, border: tBordeDeNoche),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: azul ? tAzulVelo : tVerdeVelo, borderRadius: BorderRadius.circular(18)),
            child: Icon(icono, size: 28, color: azul ? tAzul : tVerde),
          ),
          const SizedBox(height: 12),
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: tTinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, height: 1.45, color: tGris)),
          if (accion != null) ...[const SizedBox(height: 16), accion!],
        ],
      ),
    );
  }
}

/// Los botones de la pantalla: el principal (tinta), el claro, el de peligro (rojo) y el enlace azul.
enum EstiloBoton { principal, claro, peligro }

class BotonTarea extends StatelessWidget {
  const BotonTarea({super.key, required this.texto, required this.alTocar, this.icono, this.estilo = EstiloBoton.principal, this.cargando = false, this.alto = 52});

  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;
  final EstiloBoton estilo;
  final bool cargando;
  final double alto;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra, borde) = switch (estilo) {
      EstiloBoton.principal => (tBoton, tSobreBoton, null),
      EstiloBoton.claro => (tPapel, tTinta, BorderSide(color: tLinea, width: 1.5)),
      EstiloBoton.peligro => (tRojoVelo, tRojo, null),
    };
    final estiloBoton = FilledButton.styleFrom(
      backgroundColor: fondo,
      foregroundColor: letra,
      disabledBackgroundColor: estilo == EstiloBoton.principal ? tLinea2 : fondo.withValues(alpha: 0.6),
      disabledForegroundColor: estilo == EstiloBoton.principal ? tGris : letra.withValues(alpha: 0.6),
      minimumSize: Size(0, alto),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      side: borde,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      // Con su familia: el estilo de un botón no hereda la del tema, y sin ella saldría en Roboto.
      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 15, fontWeight: FontWeight.w700),
    );
    final etiqueta = Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (cargando) {
      return FilledButton.icon(
        onPressed: null,
        style: estiloBoton,
        icon: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: estilo == EstiloBoton.principal ? tGris : letra)),
        label: etiqueta,
      );
    }
    return icono == null
        ? FilledButton(onPressed: alTocar, style: estiloBoton, child: etiqueta)
        : FilledButton.icon(onPressed: alTocar, style: estiloBoton, icon: Icon(icono, size: 20), label: etiqueta);
  }
}

class EnlaceTarea extends StatelessWidget {
  const EnlaceTarea({super.key, required this.texto, required this.alTocar, this.icono, this.rojo = false});

  final String texto;
  final VoidCallback? alTocar;
  final IconData? icono;
  final bool rojo;

  @override
  Widget build(BuildContext context) {
    final c = rojo ? tRojo : tAzul;
    final estilo = TextButton.styleFrom(
      foregroundColor: c,
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14.5, fontWeight: FontWeight.w700),
    );
    return icono == null
        ? TextButton(onPressed: alTocar, style: estilo, child: Text(texto))
        : TextButton.icon(onPressed: alTocar, style: estilo, icon: Icon(icono, size: 20), label: Text(texto));
  }
}

/// Un atajo de hora (o un filtro): la pastilla con borde que, elegida, se rellena de tinta.
class ChipTarea extends StatelessWidget {
  const ChipTarea({super.key, required this.texto, required this.elegido, required this.alTocar});

  final String texto;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: elegido,
      child: Material(
        color: elegido ? tBoton : tPapel,
        shape: StadiumBorder(side: elegido ? BorderSide.none : BorderSide(color: tLinea, width: 1.5)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: alTocar,
          // Del ancho de su texto (dentro de un `Wrap`, un `Container` con `alignment` se estiraría a todo lo ancho).
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Align(
              widthFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: elegido ? tSobreBoton : tTinta2)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La etiqueta de un campo, con lo que va al lado en gris («· opcional»).
class RotuloTarea extends StatelessWidget {
  const RotuloTarea(this.texto, {super.key, this.extra = ''});

  final String texto;
  final String extra;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: texto),
          if (extra.isNotEmpty) TextSpan(text: ' · $extra', style: TextStyle(fontWeight: FontWeight.w600, color: tGris2)),
        ]),
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: tTinta2),
      ),
    );
  }
}

/// La caja de un campo: el hueco con su borde, la tinta azul al enfocar.
InputDecoration campoTarea({String? pista, Widget? prefijo}) {
  OutlineInputBorder borde(Color c, [double w = 1.5]) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    hintText: pista,
    hintStyle: TextStyle(color: tGris2, fontWeight: FontWeight.w500),
    prefixIcon: prefijo,
    counterText: '',
    filled: true,
    fillColor: tHueco,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    enabledBorder: borde(tLinea2),
    focusedBorder: borde(tAzul, 2),
    border: borde(tLinea2),
  );
}

/// El error de un formulario, en su caja roja.
class ErrorTarea extends StatelessWidget {
  const ErrorTarea(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('t_error'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: tRojoVelo, borderRadius: BorderRadius.circular(12)),
        child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.35, color: tRojo)),
      ),
    );
  }
}

/// Una persona en una lista: su cara, su nombre, lo de debajo y lo de la derecha. Sin [alTocar], solo se lee.
class FilaPersonaTarea extends StatelessWidget {
  const FilaPersonaTarea({super.key, required this.p, this.debajo, this.debajoRico, this.derecha, this.alTocar, this.marcada, this.lado = 44, this.llave});

  final PersonaTarea p;
  final String? debajo;
  final InlineSpan? debajoRico;
  final Widget? derecha;
  final VoidCallback? alTocar;

  /// En una lista para marcar: si está marcada (el fondo azul y su círculo con ✓).
  final bool? marcada;
  final double lado;
  final Key? llave;

  @override
  Widget build(BuildContext context) {
    final sub = debajoRico ?? (debajo == null || debajo!.isEmpty ? null : TextSpan(text: debajo));
    final fila = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          CaraTarea(p, lado: lado),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.25, color: tTinta)),
                if (sub != null) ...[
                  const SizedBox(height: 2),
                  Text.rich(sub, style: TextStyle(fontSize: 13, height: 1.3, color: tGris)),
                ],
              ],
            ),
          ),
          if (derecha != null) ...[const SizedBox(width: 10), derecha!],
          if (marcada != null) ...[
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: marcada! ? tBoton : Colors.transparent,
                border: marcada! ? null : Border.all(color: tLinea2, width: 2),
              ),
              child: marcada! ? Icon(Icons.check_rounded, size: 16, color: tSobreBoton) : null,
            ),
          ],
        ],
      ),
    );
    if (alTocar == null) return MergeSemantics(child: fila);
    return Semantics(
      button: true,
      selected: marcada,
      child: Material(
        color: marcada == true ? tAzulVelo : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(key: llave, borderRadius: BorderRadius.circular(18), onTap: alTocar, child: fila),
      ),
    );
  }
}

/// La línea de cómo va una persona, con lo vencido en rojo y lo que está por vencer en ámbar.
TextSpan resumenRico(ResumenPersona r) {
  final partes = r.partes;
  return TextSpan(children: [
    for (var i = 0; i < partes.length; i++) ...[
      if (i > 0) const TextSpan(text: ' · '),
      TextSpan(
        text: partes[i].$1,
        style: partes[i].$2 == null ? null : TextStyle(fontWeight: FontWeight.w700, color: partes[i].$2 == 'r' ? tRojo : tAmbar),
      ),
    ],
  ]);
}

/// El número de la derecha de una persona: sus pendientes en el color de su peor urgencia, o ✓ si está al día.
class NumeroPersona extends StatelessWidget {
  const NumeroPersona(this.r, {super.key});

  final ResumenPersona r;

  @override
  Widget build(BuildContext context) {
    if (r.pendientes == 0) {
      return Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: tVerdeVelo, shape: BoxShape.circle),
        child: Icon(Icons.check_rounded, size: 17, color: tVerde, semanticLabel: 'Al día'),
      );
    }
    final t = tonoDeUrgencia(r.urgencia);
    return Container(
      constraints: const BoxConstraints(minWidth: 34),
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.velo, borderRadius: BorderRadius.circular(999)),
      child: Text('${r.pendientes}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: t.tono, fontFeatures: tTabular)),
    );
  }
}

/// El buscador de las listas largas de gente.
class BuscadorTarea extends StatelessWidget {
  const BuscadorTarea({super.key, required this.alCambiar, this.llave});

  final ValueChanged<String> alCambiar;
  final Key? llave;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: llave,
      onChanged: alCambiar,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16, color: tTinta),
      decoration: campoTarea(pista: 'Buscar por nombre', prefijo: Icon(Icons.search_rounded, color: tGris2)),
    );
  }
}
