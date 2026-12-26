import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../api/actualizador.dart';
import '../api/novedades.dart';
import '../config.dart';
import 'emojis.dart';
import 'tema.dart';
import 'apariencia.dart';

/// Las dos tarjetas de las versiones (23 oct 2026), como las de Xuper: «Hay una versión nueva» (con lo que trae y el
/// botón que la baja con su barra) y, la primera vez que se abre la versión nueva, «Esto es lo nuevo».
///
/// Las dos con la cabecera en el azul marino del chat (`azulGhm`), el logo y la misma entrada: aparecen desde un poco
/// más pequeñas, sin rebote, en 220 ms.
Future<T?> _tarjeta<T>(BuildContext context, {required bool cerrable, required Widget Function(BuildContext) builder}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: cerrable,
    barrierLabel: 'Cerrar',
    barrierColor: const Color(0x990F172A),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, __) => SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Material(type: MaterialType.transparency, child: builder(context))),
        ),
      ),
    ),
    transitionBuilder: (context, animacion, _, hijo) {
      final curva = CurvedAnimation(parent: animacion, curve: Curves.easeOutCubic);
      return FadeTransition(opacity: curva, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(curva), child: hijo));
    },
  );
}

/// La tarjeta de la versión nueva. Con [Actualizador.aplazar] si se deja para más tarde. No se cierra tocando fuera:
/// se cerraba sin querer a media descarga (24 oct 2026); para dejarla está «Más tarde».
Future<void> mostrarActualizacion(BuildContext context, Actualizador a, VersionPublicada v) {
  return _tarjeta<void>(
    context,
    cerrable: false,
    builder: (_) => PopScope(canPop: !v.obligatoria, child: TarjetaActualizacion(actualizador: a, version: v)),
  );
}

/// «Esto es lo nuevo» de las versiones [entradas] (la más nueva primero). [conAnimacion]: el 🎉 de Noto, que se baja
/// de la red (las pruebas lo apagan).
Future<void> mostrarNovedades(BuildContext context, List<EntradaNovedades> entradas, {bool conAnimacion = true}) {
  if (entradas.isEmpty) return Future<void>.value();
  return _tarjeta<void>(context, cerrable: true, builder: (_) => TarjetaNovedades(entradas: entradas, conAnimacion: conAnimacion));
}

const _degradado = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [azulGhm, Color(0xFF0B3D91), azulFuerte],
);

/// La cabecera de las dos: el degradado con dos círculos de adorno, el logo y los textos.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.etiqueta, required this.titulo, required this.subtitulo, this.figura});

  final String etiqueta;
  final String titulo;
  final String subtitulo;

  /// Lo que va a la izquierda en lugar del logo (el 🎉 de las novedades).
  final Widget? figura;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(gradient: _degradado),
      child: Stack(
        children: [
          Positioned(right: -36, top: -46, child: _circulo(150, 0.08)),
          Positioned(right: 48, bottom: -60, child: _circulo(110, 0.06)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
            child: Row(
              children: [
                figura ??
                    Container(
                      width: 58,
                      height: 58,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: pal.tarjeta,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 6))],
                      ),
                      child: Image.asset('assets/logo.png', fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(Icons.chat_rounded, color: pal.oscuro(azulGhm))),
                    ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: pal.tarjeta.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(999)),
                        child: Text(etiqueta, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: Colors.white)),
                      ),
                      const SizedBox(height: 6),
                      Text(titulo, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: Colors.white, height: 1.15)),
                      const SizedBox(height: 3),
                      Text(subtitulo, style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.78))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _circulo(double lado, double opacidad) => Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(shape: BoxShape.circle, color: pal.tarjeta.withValues(alpha: opacidad)),
      );
}

/// Una novedad: el emoji en su ficha, el título y el texto.
class _FilaNovedad extends StatelessWidget {
  const _FilaNovedad(this.n);

  final Novedad n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: pal.claro(Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(12)),
            child: Text(n.emoji, style: const TextStyle(fontSize: 19)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(n.titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta, height: 1.25)),
                if (n.texto.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(n.texto, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La lista de novedades, con su propio desplazamiento si no cabe.
class _Lista extends StatelessWidget {
  const _Lista({required this.hijos});

  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.42),
      child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos)),
    );
  }
}

class _Marco extends StatelessWidget {
  const _Marco({required this.hijos});

  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: DecoratedBox(
        decoration: BoxDecoration(color: pal.tarjeta, boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 30, offset: Offset(0, 14))]),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
      ),
    );
  }
}

const _rojo = Color(0xFFB42318);

enum _Paso { listo, sinPermiso, bajando, instalador, error }

/// «Hay una versión nueva»: lo que trae y el botón que se vuelve la barra de la descarga.
class TarjetaActualizacion extends StatefulWidget {
  const TarjetaActualizacion({super.key, required this.actualizador, required this.version});

  final Actualizador actualizador;
  final VersionPublicada version;

  @override
  State<TarjetaActualizacion> createState() => _TarjetaActualizacionState();
}

class _TarjetaActualizacionState extends State<TarjetaActualizacion> with WidgetsBindingObserver {
  _Paso _paso = _Paso.listo;
  double _progreso = 0;
  String? _error;

  VersionPublicada get _v => widget.version;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Al volver de los ajustes de Android con el permiso dado, sigue sola; y al volver a la app después de que la
  /// descarga se cortara, también (sigue desde lo ya bajado).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_paso == _Paso.sinPermiso) {
      widget.actualizador.puedeInstalar().then((si) {
        if (si && mounted && _paso == _Paso.sinPermiso) _actualizar();
      });
    } else if (_paso == _Paso.error && _cortada) {
      _actualizar();
    }
  }

  /// Que el último error fue la red: al volver a la app se sigue sola.
  bool _cortada = false;

  Future<void> _actualizar() async {
    if (!await widget.actualizador.puedeInstalar()) {
      if (mounted) setState(() => _paso = _Paso.sinPermiso);
      return;
    }
    setState(() {
      _paso = _Paso.bajando;
      _progreso = 0;
      _error = null;
    });
    final e = await widget.actualizador.instalar(_v, alProgreso: (p) {
      if (!mounted) return;
      final sig = p.clamp(0.0, 1.0);
      if (sig < _progreso) return;
      if (sig < 1.0 && _progreso > 0 && (sig - _progreso) < 0.002) return;
      setState(() => _progreso = sig);
    });
    if (!mounted) return;
    setState(() {
      _paso = e == null ? _Paso.instalador : _Paso.error;
      _error = e;
      _cortada = e != null && e.contains('se cortó');
    });
  }

  Future<void> _despues() async {
    await widget.actualizador.aplazar(_v);
    if (mounted) Navigator.of(context).pop();
  }

  String get _mb {
    if (_v.tamanio <= 0) return '';
    final total = _v.tamanio / (1024 * 1024);
    final bajados = (total * _progreso).clamp(0.0, total);
    final faltan = (total - bajados).clamp(0.0, total);
    String f(double x) => x.toStringAsFixed(1).replaceAll('.', ',');
    return '${f(bajados)} de ${f(total)} MB · faltan ${f(faltan)} MB';
  }

  @override
  Widget build(BuildContext context) {
    // Mientras baja, «atrás» no la cierra: se perdía la descarga.
    return PopScope(canPop: !_v.obligatoria && _paso != _Paso.bajando, child: _marco(_v.novedades));
  }

  Widget _marco(List<Novedad> novedades) {
    return _Marco(
      hijos: [
        _Cabecera(
          etiqueta: _v.obligatoria ? 'ACTUALIZACIÓN NECESARIA' : 'NUEVA VERSIÓN',
          titulo: 'GHM Chat ${_v.version}',
          subtitulo: ['Tienes la $versionApp', if (_v.tamanioLegible.isNotEmpty) _v.tamanioLegible].join(' · '),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_v.obligatoria)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: pal.claro(Color(0xFFFFF4E0)), borderRadius: BorderRadius.circular(12)),
                  child: Text('Para seguir usando la app hay que instalar esta versión.',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFF93540A)))),
                ),
              Text('LO NUEVO', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: pal.gris)),
              const SizedBox(height: 10),
              _Lista(
                hijos: novedades.isEmpty
                    ? const [_FilaNovedad(Novedad(emoji: '✨', titulo: 'Mejoras y arreglos', texto: 'Para que todo vaya más rápido y sin tropiezos.'))]
                    : [for (final n in novedades) _FilaNovedad(n)],
              ),
            ],
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 18), child: _pie()),
      ],
    );
  }

  Widget _pie() {
    final boton = FilledButton.styleFrom(
      backgroundColor: azulGhm,
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
    );
    final despues = !_v.obligatoria && _paso != _Paso.bajando
        ? TextButton(onPressed: _despues, child: Text('Más tarde', style: TextStyle(color: pal.gris, fontWeight: FontWeight.w600)))
        : const SizedBox(height: 8);
    switch (_paso) {
      case _Paso.bajando:
        final pct = (_progreso * 100).floor().clamp(0, 99);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _progreso <= 0 ? null : _progreso.clamp(0.0, 1.0),
                minHeight: 10,
                color: pal.azulPrimario,
                backgroundColor: pal.claro(const Color(0xFFE0E7FF)),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  _progreso >= 1 ? 'Abriendo el instalador…' : 'Bajando… $pct %',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: pal.tinta,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                if (_mb.isNotEmpty && _progreso < 1)
                  Flexible(
                    child: Text(
                      _mb,
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text('La pantalla se queda encendida mientras baja. Si se corta la señal, sigue sola desde donde iba.',
                style: TextStyle(fontSize: 12, color: pal.gris, height: 1.35)),
            const SizedBox(height: 14),
          ],
        );
      case _Paso.sinPermiso:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Falta un permiso', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 4),
            Text('Android pide permitir que GHM Chat instale sus actualizaciones. Activa «Permitir de esta fuente» y vuelve: sigue sola.',
                style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: widget.actualizador.abrirAjustesInstalar,
              style: boton,
              icon: const Icon(Icons.settings_rounded),
              label: const Text('Abrir el ajuste'),
            ),
            despues,
          ],
        );
      case _Paso.instalador:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ya casi: toca «Instalar» en la ventana de Android.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.tinta2, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: _actualizar,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: const Text('Abrir el instalador otra vez'),
            ),
            despues,
          ],
        );
      case _Paso.error:
      case _Paso.listo:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: TextStyle(fontSize: 13, color: pal.oscuro(_rojo), fontWeight: FontWeight.w600))),
            FilledButton.icon(
              onPressed: _actualizar,
              style: boton,
              icon: const Icon(Icons.download_rounded),
              label: Text(_paso == _Paso.error ? 'Reintentar' : 'Actualizar ahora'),
            ),
            despues,
          ],
        );
    }
  }
}

/// «Esto es lo nuevo»: la primera vez que se abre la versión nueva.
class TarjetaNovedades extends StatelessWidget {
  const TarjetaNovedades({super.key, required this.entradas, this.conAnimacion = true});

  final List<EntradaNovedades> entradas;
  final bool conAnimacion;

  @override
  Widget build(BuildContext context) {
    final nueva = entradas.first;
    final varias = entradas.length > 1;
    return _Marco(
      hijos: [
        _Cabecera(
          etiqueta: 'ACTUALIZADA',
          titulo: '¡Ya tienes la ${nueva.version}!',
          subtitulo: 'Esto es lo nuevo',
          figura: _Festejo(conAnimacion: conAnimacion),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: _Lista(
            hijos: [
              for (final e in entradas) ...[
                if (varias)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text('VERSIÓN ${e.version}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1, color: pal.gris)),
                  ),
                for (final n in e.novedades) _FilaNovedad(n),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: azulGhm,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            child: const Text('¡A usarla!'),
          ),
        ),
      ],
    );
  }
}

/// El 🎉 animado de Noto (el mismo Lottie de los emojis grandes del chat), sobre el círculo blanco; quieto si no carga.
class _Festejo extends StatelessWidget {
  const _Festejo({required this.conAnimacion});

  final bool conAnimacion;

  @override
  Widget build(BuildContext context) {
    const quieto = Text('🎉', style: TextStyle(fontSize: 34));
    return Container(
      width: 62,
      height: 62,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 6))],
      ),
      child: !conAnimacion || MediaQuery.disableAnimationsOf(context)
          ? quieto
          : Lottie.network(
              EmojisAnimados.url('1f389'),
              width: 50,
              height: 50,
              repeat: true,
              frameBuilder: (context, hijo, composicion) => composicion == null ? quieto : hijo,
              errorBuilder: (_, __, ___) => quieto,
            ),
    );
  }
}
