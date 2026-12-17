import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../pantallas/observacion_nueva.dart';
import 'apariencia.dart';

// Las piezas que comparten las herramientas de inspección («Checkin de equipos», «Checkin de vehículos») y sus pantallas de
// Mi panel: se ven y se comportan igual a propósito, y quien hace una ya sabe hacer la otra.

Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));

// De fondo de un botón con letra blanca: fijos, para que se lean de día y de noche.
const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

const _cifras = [FontFeature.tabularFigures()];

InputDecoration decoracionCheckin(String pista, {IconData? icono}) => InputDecoration(
      hintText: pista,
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: _papel,
      prefixIcon: icono == null ? null : Icon(icono),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
    );

/// Botón compacto para registrar una observación o tarea sin salir ni perder el avance del check-in.
class BotonObservacionCheckin extends StatelessWidget {
  const BotonObservacionCheckin({
    super.key,
    this.api,
    this.conv = 0,
    this.soloIcono = false,
  });

  final Api? api;
  final int conv;
  final bool soloIcono;

  Api? _apiDeContexto(BuildContext context) {
    if (api != null) return api;
    try {
      return Provider.of<AppEstado?>(context, listen: false)?.api;
    } catch (_) {
      return null;
    }
  }

  Future<void> _abrir(BuildContext context) async {
    final resolvedApi = _apiDeContexto(context);
    if (resolvedApi == null) return;
    final msg = await abrirObservacionNueva(
      context,
      api: resolvedApi,
      conv: conv,
      desdeChat: false,
      claseInicial: 'observacion',
    );
    if (!context.mounted || msg == null || msg.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Crear observación o tarea',
      child: Tooltip(
        message: 'Crear observación o tarea',
        child: Material(
          color: const Color(0xFF0F766E),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: key == null ? const ValueKey('btn_obs_checkin') : null,
            onTap: () => _abrir(context),
            borderRadius: BorderRadius.circular(999),
            child: Container(
              constraints: const BoxConstraints(minHeight: 32, minWidth: 32),
              padding: EdgeInsets.symmetric(horizontal: soloIcono ? 9 : 11, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.edit_outlined, size: 15, color: Colors.white),
                  if (!soloIcono) ...[
                    const SizedBox(width: 5),
                    const Text(
                      'Observación',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La barra de arriba de una pantalla de Mi panel.
Widget cabeceraCheckin(
  BuildContext context, {
  required String titulo,
  String subtitulo = '',
  Api? api,
  bool mostrarObservacion = true,
}) =>
    Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
      child: Row(
        children: [
          IconButton(tooltip: 'Volver', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: _tinta)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
              ],
            ),
          ),
          if (mostrarObservacion) ...[const SizedBox(width: 6), BotonObservacionCheckin(api: api)],
        ],
      ),
    );

/// El botón grande del pie.
Widget botonDePieCheckin({required Key key, required String texto, required IconData icono, required Color color, required VoidCallback? alTocar, bool ocupado = false}) => Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 50,
          width: double.infinity,
          child: FilledButton.icon(
            key: key,
            onPressed: alTocar,
            icon: ocupado ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : Icon(icono, size: 20),
            label: Text(texto, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          ),
        ),
      ),
    );

/// Una tarjeta del detalle, con su título si lo lleva.
class BloqueCheckin extends StatelessWidget {
  const BloqueCheckin({super.key, this.titulo = '', this.lado, required this.child});

  final String titulo;

  /// Lo que va a la derecha del título.
  final Widget? lado;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final derecha = lado;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(child: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
                  if (derecha != null) ...[const SizedBox(width: 8), derecha],
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Rótulo y valor, en dos columnas.
class DatosCheckin extends StatelessWidget {
  const DatosCheckin(this.datos, {super.key});

  final List<(String, String)> datos;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, caja) => Wrap(
          spacing: 14,
          runSpacing: 10,
          children: [
            for (final d in datos)
              SizedBox(
                width: (caja.maxWidth - 14) / 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.$1, style: TextStyle(fontSize: 12.5, color: _gris)),
                    Text(d.$2, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _tinta, fontFeatures: _cifras)),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Un filtro. [resaltar]: su número es lo que está esperando a alguien.
Widget chipCheckin({required Key key, required String texto, required bool on, required VoidCallback alTocar, int? numero, bool resaltar = false, IconData? icono}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? _azulBoton : _papel,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(18),
            onTap: alTocar,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? _azulBoton : _linea)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icono != null) Padding(padding: const EdgeInsets.only(right: 5), child: Icon(icono, size: 16, color: on ? Colors.white : _suave)),
                  Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : _tinta)),
                  if (numero != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 5),
                      child: Text('$numero', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? Colors.white : (resaltar && numero > 0 ? _ambar : _gris), fontFeatures: _cifras)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

/// Una fila de filtros que se desliza.
Widget tiraCheckin(List<Widget> chips) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: chips)),
    );

Widget vacioCheckin(String titulo, String texto, {VoidCallback? reintentar}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
      child: Column(
        children: [
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: _gris)),
          if (reintentar != null) Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: reintentar, child: const Text('Reintentar'))),
        ],
      ),
    );

/// La ventana mientras se suben las fotos y se guarda: tapa todo, porque cerrar a medias dejaría un envío cortado.
class VentanaEnvioCheckin extends StatelessWidget {
  const VentanaEnvioCheckin({super.key, required this.titulo, required this.texto, required this.detalle, required this.avance});

  final String titulo;
  final String texto;
  final String detalle;
  final double avance;

  @override
  Widget build(BuildContext context) {
    final pct = (avance * 100).round();
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0x800F172A),
        child: Center(
          child: Container(
            margin: const EdgeInsets.all(16),
            padding: const EdgeInsets.all(20),
            constraints: const BoxConstraints(maxWidth: 380),
            decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x4D0F172A), blurRadius: 40, offset: Offset(0, 18))]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta)),
                Padding(padding: const EdgeInsets.only(top: 2, bottom: 14), child: Text(texto, style: TextStyle(fontSize: 14, color: _suave))),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(value: avance, minHeight: 8, color: _verdeBoton, backgroundColor: _linea),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: Text(detalle, style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras))),
                    Text('$pct %', style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _cifras)),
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

/// Cada pantalla entra deslizándose un poco desde el lado hacia donde se avanza, y sin animación si el teléfono la quitó.
class EntraCheckin extends StatelessWidget {
  const EntraCheckin({required super.key, required this.atras, required this.child});

  final bool atras;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 220),
      curve: const Cubic(0.23, 1, 0.32, 1),
      builder: (_, t, hijo) => Opacity(opacity: t, child: Transform.translate(offset: Offset((atras ? -14 : 14) * (1 - t), 0), child: hijo)),
      child: child,
    );
  }
}

/// Un puntaje: se encoge al apretarlo y al elegirlo toma el color de lo que dice. Con [soloTexto], un «Sí» o un «No».
class BotonPuntos extends StatefulWidget {
  const BotonPuntos({super.key, required this.puntos, required this.texto, required this.elegido, required this.alTocar, this.soloTexto = false});

  final int puntos;
  final String texto;
  final bool elegido;
  final VoidCallback alTocar;
  final bool soloTexto;

  @override
  State<BotonPuntos> createState() => _BotonPuntosState();
}

class _BotonPuntosState extends State<BotonPuntos> {
  bool _abajo = false;

  Color get _color => switch (widget.puntos) {
        10 => const Color(0xFF15803D),
        8 => const Color(0xFF1D4ED8),
        5 => const Color(0xFFB45309),
        _ => const Color(0xFFB91C1C),
      };

  @override
  Widget build(BuildContext context) {
    final on = widget.elegido;
    return Semantics(
      button: true,
      selected: on,
      label: widget.soloTexto ? widget.texto : '${widget.puntos}, ${widget.texto}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _abajo = true),
        onTapUp: (_) => setState(() => _abajo = false),
        onTapCancel: () => setState(() => _abajo = false),
        onTap: widget.alTocar,
        child: AnimatedScale(
          scale: _abajo ? 0.95 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
            decoration: BoxDecoration(color: on ? _color : _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? _color : _linea, width: 2)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: widget.soloTexto
                  ? Text(widget.texto, style: TextStyle(fontSize: 24, height: 1.1, fontWeight: FontWeight.w900, color: on ? Colors.white : _tinta))
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${widget.puntos}', style: TextStyle(fontSize: 24, height: 1.1, fontWeight: FontWeight.w900, color: on ? Colors.white : _tinta, fontFeatures: _cifras)),
                        Text(widget.texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? Colors.white : _suave)),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una frase de un toque.
class FraseCheckin extends StatelessWidget {
  const FraseCheckin({super.key, required this.texto, required this.elegida, required this.alTocar});

  final String texto;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
        color: elegida ? _azulBoton : _papel,
        borderRadius: BorderRadius.circular(21),
        child: InkWell(
          key: ValueKey('eq_frase_$texto'),
          borderRadius: BorderRadius.circular(21),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(21), border: Border.all(color: elegida ? _azulBoton : pal.claro(const Color(0xFFCBD5E1)))),
            child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: elegida ? Colors.white : _tinta)),
          ),
        ),
      );
}

/// La caja de una observación. Lo que le llega de fuera (una frase tocada) pisa lo escrito; lo que se teclea sube por
/// [alCambiar] y vuelve igual, sin mover el cursor.
class CampoObsCheckin extends StatefulWidget {
  const CampoObsCheckin({super.key, required this.valor, required this.alCambiar, this.pista = 'O escribe la tuya', this.max = 500, this.lineas = 2});

  final String valor;
  final ValueChanged<String> alCambiar;
  final String pista;
  final int max;
  final int lineas;

  @override
  State<CampoObsCheckin> createState() => _CampoObsCheckinState();
}

class _CampoObsCheckinState extends State<CampoObsCheckin> {
  late final _c = TextEditingController(text: widget.valor);

  @override
  void didUpdateWidget(CampoObsCheckin antes) {
    super.didUpdateWidget(antes);
    if (widget.valor != _c.text) _c.text = widget.valor;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        minLines: widget.lineas,
        maxLines: 6,
        maxLength: widget.max,
        textCapitalization: TextCapitalization.sentences,
        onChanged: widget.alCambiar,
        decoration: decoracionCheckin(widget.pista),
      );
}
