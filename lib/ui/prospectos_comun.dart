import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/prospectos_estado.dart';
import '../modelos/util.dart';
import 'abrir_archivo.dart';
import 'apariencia.dart';

// Las piezas de «Prospectos» que comparten la pila de «Revisar», la Lista y la ficha (app 0.9.11). El mundo es el de Mi
// panel, como la página de la web: tarjetas blancas muy redondeadas sobre el gris azulado, tinta casi negra y el gris que
// se lee; el color lo ponen los estados del módulo (`Prospecto::ESTADOS`): la pastilla tintada y el botón de avanzar
// relleno con el tono oscuro del estado siguiente. De noche, las capas oscuras de la app ([pal]).

Color get prSuelo => pal.pantalla(pal.superficie);
Color get prPapel => pal.tarjeta;
Color get prHueco => pal.claro(const Color(0xFFF8FAFC));
Color get prTinta => pal.tinta;
Color get prTinta2 => pal.oscuro(const Color(0xFF334155));
Color get prGris => pal.oscuro(const Color(0xFF475569));
Color get prLinea => pal.claro(const Color(0xFFE2E8F0));
Color get prAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get prVerde => pal.oscuro(const Color(0xFF166534));
Color get prVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get prAmbar => pal.oscuro(const Color(0xFF92400E));
Color get prAmbarVelo => pal.claro(const Color(0xFFFEF3C7));
Color get prRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get prRojoVelo => pal.claro(const Color(0xFFFEE2E2));

/// El verde de WhatsApp que se lee con letra blanca (4,5:1).
const prWa = Color(0xFF15803D);

const prTabular = [FontFeature.tabularFigures()];

/// La sombra de las tarjetas: separada del suelo, sin halo.
List<BoxShadow> get prSombra => pal.nocturno
    ? const []
    : const [BoxShadow(color: Color(0x0F0F172A), blurRadius: 2, offset: Offset(0, 1)), BoxShadow(color: Color(0x1A0F172A), blurRadius: 24, offset: Offset(0, 12), spreadRadius: -14)];

/// La pastilla de un estado: el punto, el nombre, sobre el tinte de su color. La letra es su tono oscuro (sobre el tinte
/// con el blanco debajo, a 4,5:1).
class PastillaEstado extends StatelessWidget {
  const PastillaEstado({super.key, required this.estado, required this.texto, this.grande = false});

  final EstadoProspecto? estado;
  final String texto;
  final bool grande;

  @override
  Widget build(BuildContext context) {
    final color = estado?.color ?? const Color(0xFF64748B);
    final tono = pal.oscuro(estado?.tono ?? const Color(0xFF475569));
    return Container(
      padding: EdgeInsets.symmetric(horizontal: grande ? 12 : 9, vertical: grande ? 5 : 3),
      decoration: BoxDecoration(color: Color.alphaBlend(color.withValues(alpha: 0.14), prPapel), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: grande ? 8 : 7, height: grande ? 8 : 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          SizedBox(width: grande ? 7 : 5),
          Flexible(
            child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: grande ? 14 : 12.5, fontWeight: FontWeight.w700, color: tono)),
          ),
        ],
      ),
    );
  }
}

/// La foto del prospecto (por la puerta del token, [urlDeProspectos]) o sus iniciales sobre el tinte de su estado.
class FotoProspecto extends StatelessWidget {
  const FotoProspecto({super.key, required this.api, required this.url, required this.iniciales, this.lado = 48, this.color, this.redondo = true});

  final Api api;
  final String url;
  final String iniciales;
  final double lado;
  final Color? color;
  final bool redondo;

  @override
  Widget build(BuildContext context) {
    final tinte = color ?? const Color(0xFF64748B);
    final radio = redondo ? BorderRadius.circular(lado) : BorderRadius.circular(lado * 0.22);
    final hueco = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: Color.alphaBlend(tinte.withValues(alpha: 0.16), prPapel),
      child: Text(iniciales.isEmpty ? '?' : iniciales,
          style: TextStyle(fontSize: lado * 0.36, fontWeight: FontWeight.w800, color: pal.oscuro(Color.lerp(tinte, Colors.black, 0.35)!))),
    );
    final u = urlDeProspectos(url);
    return ClipRRect(
      borderRadius: radio,
      child: SizedBox(
        width: lado,
        height: lado,
        child: u.isEmpty
            ? hueco
            : Image.network(
                u,
                headers: api.cabeceras,
                fit: BoxFit.cover,
                cacheWidth: (lado * 3).round(),
                errorBuilder: (_, __, ___) => hueco,
                loadingBuilder: (_, hijo, avance) => avance == null ? hijo : hueco,
              ),
      ),
    );
  }
}

/// Una etiqueta corta de la tarjeta (formulario, prueba, cita, enviado), con su icono y su tono.
class EtiquetaProspecto extends StatelessWidget {
  const EtiquetaProspecto({super.key, required this.icono, required this.texto, required this.tinta, required this.fondo});

  final IconData icono;
  final String texto;
  final Color tinta;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 15, color: tinta),
          const SizedBox(width: 5),
          Flexible(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tinta))),
        ],
      ),
    );
  }
}

/// Las etiquetas de una fila de la lista (`EnMiPanel::fila`): formulario complementario, prueba, cita y «Enviado».
List<Widget> etiquetasDeFila(Map<String, dynamic> f) {
  final out = <Widget>[];
  switch (aTexto(f['complementario'])) {
    case 'firmado':
      out.add(EtiquetaProspecto(icono: Icons.task_alt, texto: 'Formulario firmado', tinta: prVerde, fondo: prVerdeVelo));
    case 'en_progreso':
      out.add(EtiquetaProspecto(icono: Icons.edit_note, texto: 'Llenando el formulario', tinta: prAmbar, fondo: prAmbarVelo));
    case 'rechazado':
      out.add(EtiquetaProspecto(icono: Icons.block, texto: 'No aceptó el formulario', tinta: prRojo, fondo: prRojoVelo));
    default:
      if (aBool(f['enviado'])) out.add(EtiquetaProspecto(icono: Icons.send_outlined, texto: 'Formulario enviado', tinta: prAzul, fondo: pal.claro(const Color(0xFFDBEAFE))));
  }
  final prueba = aMapa(f['prueba']);
  if (prueba.isNotEmpty) {
    final hecha = aBool(prueba['hecha']);
    final t = tonoDePrueba(aTexto(prueba['tono']));
    out.add(EtiquetaProspecto(
      icono: Icons.psychology_outlined,
      texto: hecha ? 'Prueba ${aInt(prueba['score'])}/100 · ${aTexto(prueba['clasificacion'])}' : 'Prueba sin terminar',
      tinta: hecha ? t.$1 : prAmbar,
      fondo: hecha ? t.$2 : prAmbarVelo,
    ));
  }
  final cita = aMapa(f['cita']);
  if (aTexto(cita['texto']).isNotEmpty) {
    out.add(EtiquetaProspecto(icono: Icons.event_outlined, texto: aTexto(cita['texto']), tinta: prTinta2, fondo: prHueco));
  }
  return out;
}

/// El tono de la prueba (`PruebaPsicotecnica::badge`: success, info, warning, danger…) como tinta y fondo.
(Color, Color) tonoDePrueba(String tono) {
  if (tono.contains('success') || tono.contains('verde')) return (prVerde, prVerdeVelo);
  if (tono.contains('danger') || tono.contains('rojo')) return (prRojo, prRojoVelo);
  if (tono.contains('warning') || tono.contains('ambar')) return (prAmbar, prAmbarVelo);
  return (prAzul, pal.claro(const Color(0xFFDBEAFE)));
}

/// Una hoja para escribir algo (el motivo de «No califica», la nota de una nueva postulación): null si se cerró sin
/// confirmar. [minimo] 0 la deja opcional.
Future<String?> pedirTexto(
  BuildContext context, {
  required String titulo,
  required String pista,
  required String boton,
  String ayuda = '',
  int minimo = 1,
  int maximo = 1000,
  Color? tono,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: prPapel,
    builder: (_) => _HojaTexto(titulo: titulo, pista: pista, boton: boton, ayuda: ayuda, minimo: minimo, maximo: maximo, tono: tono),
  );
}

class _HojaTexto extends StatefulWidget {
  const _HojaTexto({required this.titulo, required this.pista, required this.boton, required this.ayuda, required this.minimo, required this.maximo, this.tono});

  final String titulo;
  final String pista;
  final String boton;
  final String ayuda;
  final int minimo;
  final int maximo;
  final Color? tono;

  @override
  State<_HojaTexto> createState() => _HojaTextoState();
}

class _HojaTextoState extends State<_HojaTexto> {
  final _texto = TextEditingController();

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _texto.text.trim();
    final vale = t.length >= widget.minimo && t.length <= widget.maximo;
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.titulo, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta, letterSpacing: -0.3)),
          if (widget.ayuda.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(widget.ayuda, style: TextStyle(fontSize: 14, height: 1.4, color: prGris)),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _texto,
            autofocus: true,
            minLines: 3,
            maxLines: 6,
            maxLength: widget.maximo,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            style: TextStyle(fontSize: 16, color: prTinta),
            decoration: InputDecoration(
              hintText: widget.pista,
              filled: true,
              fillColor: prHueco,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: prLinea)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: prLinea)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: widget.tono ?? prAzul, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: vale ? () => Navigator.of(context).pop(t) : null,
              child: Text(widget.boton, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}

/// La hoja de elegir el cargo final al contratar (`cargos_contratar` de la ficha): los sugeridos primero, con un buscador.
Future<String?> elegirCargo(BuildContext context, List<Map<String, dynamic>> cargos) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: prPapel,
    builder: (_) => _HojaCargo(cargos: cargos),
  );
}

class _HojaCargo extends StatefulWidget {
  const _HojaCargo({required this.cargos});

  final List<Map<String, dynamic>> cargos;

  @override
  State<_HojaCargo> createState() => _HojaCargoState();
}

class _HojaCargoState extends State<_HojaCargo> {
  final _buscar = TextEditingController();

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _buscar.text.trim().toLowerCase();
    final todos = widget.cargos.where((c) => q.isEmpty || aTexto(c['nombre']).toLowerCase().contains(q)).toList();
    final sugeridos = todos.where((c) => aBool(c['sugerido'])).toList();
    final otros = todos.where((c) => !aBool(c['sugerido'])).toList();
    Widget fila(Map<String, dynamic> c) => ListTile(
          title: Text(aTexto(c['nombre']), style: TextStyle(fontSize: 16, color: prTinta, fontWeight: aBool(c['sugerido']) ? FontWeight.w700 : FontWeight.w500)),
          trailing: Icon(Icons.chevron_right, color: prGris),
          onTap: () => Navigator.of(context).pop(aTexto(c['nombre'])),
        );
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.78,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
              child: Text('¿Con qué cargo entra?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta, letterSpacing: -0.3)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text('Se crea su ficha de colaborador: el salario, la empresa y la fecha de ingreso se completan en el sistema.',
                  style: TextStyle(fontSize: 14, height: 1.4, color: prGris)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                controller: _buscar,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Buscar un cargo',
                  filled: true,
                  fillColor: prHueco,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(
                children: [
                  if (sugeridos.isNotEmpty) _TituloGrupo('A los que se postuló'),
                  ...sugeridos.map(fila),
                  if (otros.isNotEmpty) _TituloGrupo('Otro cargo'),
                  ...otros.map(fila),
                  if (todos.isEmpty)
                    Padding(padding: const EdgeInsets.all(24), child: Text('Ningún cargo con ese nombre.', textAlign: TextAlign.center, style: TextStyle(color: prGris))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TituloGrupo extends StatelessWidget {
  const _TituloGrupo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
        child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: prGris)),
      );
}

/// Decidir sobre un prospecto: el motivo si es «No califica», y luego [ProspectosEstado.decidir], que lo saca de la pila
/// y espera 5 s con «Deshacer» (lo pinta [AvisoDeshacer]). Dice si quedó decidido.
Future<bool> decidirProspecto(BuildContext context, ProspectosEstado e, int id, String hacia, {String tipo = 'estado'}) async {
  var obs = '';
  if (hacia == 'no_calificado') {
    final m = await pedirMotivoNoCalifica(context, e);
    if (m == null) return false;
    obs = m;
  }
  HapticFeedback.lightImpact();
  return e.decidir(id, hacia, tipo: tipo, obs: obs) != null;
}

/// El motivo de «No califica», que el servidor exige (`cambiarEstado`, hasta 1.000 letras). Null si se cerró.
Future<String?> pedirMotivoNoCalifica(BuildContext context, ProspectosEstado e) => pedirTexto(
      context,
      titulo: '¿Por qué no califica?',
      ayuda: 'El motivo queda en sus notas y se ve en su ficha.',
      pista: 'Escribe el motivo',
      boton: 'No califica',
      tono: pal.oscuro(e.estado('no_calificado')?.tono ?? const Color(0xFFB91C1C)),
    );

/// Un aviso corto que flota por encima de la barra de decisión, sin taparla (en «Revisar» se sigue decidiendo).
void avisoSobreLaBarra(BuildContext context, String texto, {double margenAbajo = 12}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(texto),
      behavior: SnackBarBehavior.floating,
      margin: EdgeInsets.fromLTRB(12, 0, 12, margenAbajo),
      duration: const Duration(milliseconds: 2400),
    ));
}

/// El aviso de abajo mientras una decisión espera: quién pasó a dónde, «Deshacer» y la cuenta atrás de 5 s (como la web).
class AvisoDeshacer extends StatelessWidget {
  const AvisoDeshacer({super.key, required this.e, this.margenAbajo = 12});

  final ProspectosEstado e;

  /// Lo que deja libre abajo el aviso de después de deshacer: en «Revisar», la barra de decisión.
  final double margenAbajo;

  @override
  Widget build(BuildContext context) {
    final p = e.pendiente;
    if (p == null) return const SizedBox.shrink();
    final est = e.estado(p.hacia);
    final quien = primerNombreDe(p.nombre).isEmpty ? 'Listo' : primerNombreDe(p.nombre);
    final texto = p.hacia == 'no_calificado'
        ? '$quien no califica'
        : (p.tipo == 'restablecer' ? '$quien vuelve a ${est?.label ?? 'Activo'}' : '$quien pasó a ${est?.label ?? p.hacia}');
    final fondo = pal.nocturno ? const Color(0xFF1E293B) : const Color(0xFF0F172A);
    return Semantics(
      liveRegion: true,
      child: Material(
        key: ValueKey('aviso_${p.id}_${p.hacia}'),
        color: fondo,
        elevation: 6,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
              child: Row(
                children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: est?.color ?? Colors.white, shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(texto, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.w600))),
                  TextButton.icon(
                    onPressed: () {
                      if (!identical(e.pendiente, p)) return;
                      e.deshacer();
                      final antes = e.estado(p.desde);
                      avisoSobreLaBarra(context, '$quien sigue en ${antes?.label ?? p.desde}.', margenAbajo: margenAbajo);
                    },
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFF93C5FD), minimumSize: const Size(48, 48)),
                    icon: const Icon(Icons.undo, size: 20),
                    label: const Text('Deshacer', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            // La cuenta atrás: se vacía en los 5 s que faltan para mandarlo.
            TweenAnimationBuilder<double>(
              key: ValueKey('cuenta_${identityHashCode(p)}'),
              tween: Tween(begin: 1, end: 0),
              duration: ProspectosEstado.esperaDeshacer,
              builder: (_, v, __) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(widthFactor: v, child: Container(height: 3, color: est?.color ?? const Color(0xFF93C5FD))),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La barra de decisión, bajo el pulgar, con los botones de la web (`.decision`): «No califica» a la izquierda, «Pasar
/// a …» con el tono del estado siguiente y «Más» para lo demás (`acciones` de la ficha, las de `_acciones.blade.php`).
/// Sin [acciones] todavía (la ficha viene en camino), los botones esperan apagados. Sin nada que decidir, solo
/// [alVerFicha].
class BarraDecision extends StatelessWidget {
  const BarraDecision({super.key, required this.e, required this.acciones, required this.alDecidir, required this.alMas, this.alVerFicha, this.ocupada = false});

  final ProspectosEstado e;
  final Map<String, dynamic>? acciones;
  final void Function(String hacia) alDecidir;
  final VoidCallback alMas;
  final VoidCallback? alVerFicha;
  final bool ocupada;

  @override
  Widget build(BuildContext context) {
    final a = acciones;
    final siguiente = a == null ? null : (aTexto(a['siguiente']).isEmpty ? null : aTexto(a['siguiente']));
    final noCalifica = a != null && aBool(a['no_califica']);
    final hayMas = a != null && tieneMasAcciones(a, siguiente);
    if (a != null && siguiente == null && !noCalifica && !hayMas) {
      if (alVerFicha == null) return const SizedBox.shrink();
      return _BotonWeb(
        clave: 'decidir_ficha',
        alTocar: alVerFicha,
        fondo: prPapel,
        borde: prLinea,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.badge_outlined, size: 20, color: prTinta),
            const SizedBox(width: 8),
            Text('Ver ficha completa', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: prTinta)),
          ],
        ),
      );
    }
    final est = siguiente == null ? null : e.estado(siguiente);
    final listo = a != null && !ocupada;
    final rojo = pal.oscuro(e.estado('no_calificado')?.tono ?? const Color(0xFFB91C1C));
    final conNoCalifica = a == null || noCalifica;
    final conSiguiente = a == null || siguiente != null;
    final angosta = MediaQuery.sizeOf(context).width < 380;
    final tono = est?.tono ?? const Color(0xFF1D4ED8);
    return Row(
      children: [
        // «No califica» a su medida (`.btn-no`): blanca, con la letra y el borde rojos.
        if (conNoCalifica)
          _BotonWeb(
            clave: 'decidir_no_califica',
            alTocar: listo && noCalifica ? () => alDecidir('no_calificado') : null,
            fondo: prPapel,
            borde: pal.claro(const Color(0xFFFECACA)),
            anchoBorde: 1.5,
            relleno: EdgeInsets.symmetric(horizontal: angosta ? 12 : 16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!angosta) ...[Icon(Icons.close_rounded, size: 20, color: rojo), const SizedBox(width: 6)],
                Text('No califica', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: rojo)),
              ],
            ),
          ),
        if (conNoCalifica && conSiguiente) const SizedBox(width: 8),
        // «Pasar a …» con el tono del estado siguiente, en dos renglones (`.btn-si`), y su sombra del mismo color.
        if (conSiguiente)
          Expanded(
            child: _BotonWeb(
              clave: 'decidir_siguiente',
              alTocar: listo && siguiente != null ? () => alDecidir(siguiente) : null,
              fondo: tono,
              sombra: [BoxShadow(color: tono.withValues(alpha: 0.55), blurRadius: 20, offset: const Offset(0, 10), spreadRadius: -12)],
              relleno: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Pasar a', maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2, color: Colors.white)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(est?.label ?? '…', maxLines: 1, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.2, color: Colors.white)),
                        ),
                      ],
                    ),
                  ),
                  if (!angosta) ...[const SizedBox(width: 8), const Icon(Icons.arrow_forward_rounded, size: 20, color: Colors.white)],
                ],
              ),
            ),
          ),
        if (!conNoCalifica && !conSiguiente) const Spacer(),
        if (a == null || hayMas || alVerFicha != null) ...[
          const SizedBox(width: 8),
          SizedBox(
            width: 52,
            child: Tooltip(
              message: 'Más acciones',
              child: _BotonWeb(
                clave: 'decidir_mas',
                alTocar: listo ? alMas : null,
                fondo: prPapel,
                borde: prLinea,
                relleno: EdgeInsets.zero,
                child: Icon(Icons.more_horiz_rounded, color: prTinta),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Un botón de la barra (`.btn` de la web): 52 de alto, esquinas de 16, se encoge al presionarlo y apagado al 45 %.
class _BotonWeb extends StatefulWidget {
  const _BotonWeb({required this.clave, required this.alTocar, required this.fondo, required this.child, this.borde, this.anchoBorde = 1, this.sombra, this.relleno = const EdgeInsets.symmetric(horizontal: 16)});

  final String clave;
  final VoidCallback? alTocar;
  final Color fondo;
  final Color? borde;
  final double anchoBorde;
  final List<BoxShadow>? sombra;
  final EdgeInsets relleno;
  final Widget child;

  @override
  State<_BotonWeb> createState() => _BotonWebState();
}

class _BotonWebState extends State<_BotonWeb> {
  bool _abajo = false;

  @override
  Widget build(BuildContext context) {
    final activo = widget.alTocar != null;
    return Listener(
      onPointerDown: (_) => setState(() => _abajo = activo),
      onPointerUp: (_) => setState(() => _abajo = false),
      onPointerCancel: (_) => setState(() => _abajo = false),
      child: AnimatedScale(
        scale: _abajo ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        curve: const Cubic(0.23, 1, 0.32, 1),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: activo ? 1 : 0.45,
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              color: widget.fondo,
              borderRadius: BorderRadius.circular(16),
              border: widget.borde == null ? null : Border.all(color: widget.borde!, width: widget.anchoBorde),
              boxShadow: activo && !pal.nocturno ? widget.sombra : null,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey(widget.clave),
                borderRadius: BorderRadius.circular(16),
                onTap: widget.alTocar,
                child: Padding(padding: widget.relleno, child: Center(child: widget.child)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ¿Hay algo para el menú «Más», fuera de «No califica» y del paso siguiente?
bool tieneMasAcciones(Map<String, dynamic> a, String? siguiente) {
  final otras = aListaDeMapas(a['transiciones']).where((t) => aTexto(t['estado']) != siguiente && aTexto(t['estado']) != 'no_calificado');
  return otras.isNotEmpty || aBool(a['restablecer']) || aBool(a['repostular']) || aBool(a['contratar']);
}

/// El menú «Más»: las demás transiciones, restablecer, una nueva postulación y contratar, según `acciones` de la ficha.
/// Devuelve `estado:<clave>`, `restablecer`, `repostular`, `contratar` o `ficha`, o null si se cerró.
Future<String?> hojaMasAcciones(BuildContext context, ProspectosEstado e, Map<String, dynamic> ficha, {bool conFicha = false}) {
  final a = aMapa(ficha['acciones']);
  final siguiente = aTexto(a['siguiente']);
  final otras = aListaDeMapas(a['transiciones']).where((t) => aTexto(t['estado']) != siguiente && aTexto(t['estado']) != 'no_calificado').toList();
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: prPapel,
    builder: (ctx) {
      Widget op(String valor, IconData icono, String texto, {String ayuda = '', Color? color}) => ListTile(
            key: ValueKey('mas_$valor'),
            leading: Icon(icono, color: color ?? prTinta2),
            title: Text(texto, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: color ?? prTinta)),
            subtitle: ayuda.isEmpty ? null : Text(ayuda, style: TextStyle(fontSize: 13, color: prGris)),
            minVerticalPadding: 12,
            onTap: () => Navigator.of(ctx).pop(valor),
          );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text(aTexto(ficha['nombre']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: prTinta)),
              ),
              if (conFicha) op('ficha', Icons.badge_outlined, 'Ver ficha completa', ayuda: 'Datos, formulario, prueba, documentos y envíos'),
              for (final t in otras)
                op(
                  'estado:${aTexto(t['estado'])}',
                  Icons.arrow_forward,
                  aTexto(t['verbo']).isEmpty ? 'Pasar a ${aTexto(t['label'])}' : aTexto(t['verbo']),
                  color: pal.oscuro(e.estado(aTexto(t['estado']))?.tono ?? const Color(0xFF0F172A)),
                ),
              if (aBool(a['restablecer'])) op('restablecer', Icons.restart_alt, 'Restablecer a Activo', ayuda: 'Vuelve a la cola de los que esperan revisión'),
              if (aBool(a['repostular'])) op('repostular', Icons.replay, 'Nueva postulación', ayuda: 'Reinicia el formulario complementario y la prueba'),
              if (aBool(a['contratar'])) op('contratar', Icons.how_to_reg_outlined, 'Contratar', ayuda: 'Crea su ficha de colaborador', color: prVerde),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// Lo del menú «Más» que el servidor hace en el acto, sin «Deshacer»: una nueva postulación (con su nota cuando la pide)
/// y contratar (con el cargo). Dice si el prospecto cambió de estado.
Future<bool> pasoInmediato(BuildContext context, ProspectosEstado e, Map<String, dynamic> ficha, String accion) async {
  final id = aInt(ficha['id']);
  final a = aMapa(ficha['acciones']);
  final mensajero = ScaffoldMessenger.of(context);
  void decir(String t, {bool mal = false}) => mensajero
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t), backgroundColor: mal ? const Color(0xFF991B1B) : null));
  if (accion == 'repostular') {
    final pide = aBool(a['repostular_pide_nota']);
    final nota = await pedirTexto(
      context,
      titulo: 'Nueva postulación',
      ayuda: pide
          ? 'Vuelve a Activos con el formulario complementario y la prueba en cero.'
          : 'Vuelve a Activos con el formulario complementario y la prueba en cero. La nota es opcional.',
      pista: pide ? 'Escribe el motivo de la nueva postulación' : 'Una nota (opcional)',
      boton: 'Iniciar nueva postulación',
      minimo: pide ? 1 : 0,
    );
    if (nota == null) return false;
    try {
      decir(await e.repostular(id, nota));
      return true;
    } on ApiError catch (x) {
      decir(x.mensaje, mal: true);
      return false;
    }
  }
  if (accion == 'contratar') {
    final cargo = await elegirCargo(context, aListaDeMapas(ficha['cargos_contratar']));
    if (cargo == null) return false;
    try {
      final r = await e.contratar(id, cargo);
      final url = aTexto(r['colaborador_url']);
      if (!context.mounted) return true;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.how_to_reg, color: prVerde, size: 32),
          title: const Text('Contratado'),
          content: Text(aTexto(r['msg'])),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Listo')),
            if (url.isNotEmpty)
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  abrirEnlace(context, url);
                },
                child: const Text('Completar su ficha'),
              ),
          ],
        ),
      );
      return true;
    } on ApiError catch (x) {
      decir(x.mensaje, mal: true);
      return false;
    }
  }
  return false;
}
