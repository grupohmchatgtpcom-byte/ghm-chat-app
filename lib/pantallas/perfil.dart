import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/fotos.dart';
import '../estado/app_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';
import '../ui/foto_de_perfil.dart';
import 'ajustes.dart';

/// La pestaña «Perfil» como Telegram (26 oct 2026): tu foto redonda con tu nombre y, al tirar hacia abajo, la foto
/// se expande a toda la cabecera (y se recoge al subir); los botones «Establecer foto», «Editar info.» y «Ajustes»,
/// que sobre la foto grande van translúcidos; y debajo tus datos. Tocar la foto abre tus fotos de perfil (deslizar
/// para ver las anteriores).
///
/// El movimiento es un resorte críticamente amortiguado (sin rebote, ~0,35 s) que se puede interrumpir: arranca de
/// donde esté. Con «quitar animaciones» del teléfono, salta.
class PerfilPantalla extends StatefulWidget {
  const PerfilPantalla({super.key, this.cuentas});

  /// El bloque «Cuentas» de los Ajustes (cambiar de cuenta), si lo hay.
  final Widget? cuentas;

  @override
  State<PerfilPantalla> createState() => _PerfilPantallaState();
}

class _PerfilPantallaState extends State<PerfilPantalla> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _expansion = AnimationController(vsync: this, lowerBound: 0, upperBound: 1);
  bool _expandida = false;
  bool _subiendo = false;

  /// La foto que se acaba de poner o quitar aquí, antes de que el mapa de fotos la traiga (null = la del mapa).
  String? _fotoLocal;

  static const _resorte = SpringDescription(mass: 1, stiffness: 322, damping: 35.9);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_alDesplazar);
    FotosDeGente.instancia.addListener(_alCambiarFotos);
  }

  @override
  void dispose() {
    FotosDeGente.instancia.removeListener(_alCambiarFotos);
    _scroll.dispose();
    _expansion.dispose();
    super.dispose();
  }

  void _alCambiarFotos() {
    if (mounted) setState(() => _fotoLocal = null);
  }

  String _foto(AppEstado app) {
    final local = _fotoLocal;
    if (local != null) return local;
    final id = app.arranque?.usuarioId ?? 0;
    return FotosDeGente.instancia.de(id) ?? app.arranque?.foto ?? '';
  }

  /// Tirar hacia abajo más allá del tope expande la foto; subir la recoge.
  void _alDesplazar() {
    if (!_scroll.hasClients) return;
    final y = _scroll.offset;
    if (!_expandida && y < -64 && _foto(context.read<AppEstado>()).isNotEmpty) {
      HapticFeedback.selectionClick();
      _ir(true);
    } else if (_expandida && y > 24) {
      _ir(false);
    }
  }

  void _ir(bool expandir) {
    _expandida = expandir;
    if (MediaQuery.disableAnimationsOf(context)) {
      _expansion.value = expandir ? 1 : 0;
      return;
    }
    _expansion.animateWith(SpringSimulation(_resorte, _expansion.value, expandir ? 1 : 0, _expansion.velocity));
  }

  Future<void> _establecerFoto(AppEstado app) async {
    final foto = _foto(app);
    final r = await elegirFotoRedonda(context, puedeQuitar: foto.isNotEmpty);
    if (r == null || !mounted) return;
    setState(() => _subiendo = true);
    try {
      final servicio = ServicioFotos(app.api);
      final archivo = r.archivo;
      final nueva = r.accion == AccionFoto.quitar || archivo == null ? await servicio.quitarMia() : await servicio.ponerMia(archivo);
      if (!mounted) return;
      FotosDeGente.instancia.poner(app.arranque?.usuarioId ?? 0, nueva);
      setState(() => _fotoLocal = nueva ?? '');
      if ((nueva ?? '').isEmpty && _expandida) _ir(false);
      avisoDeFoto(context, nueva == null ? 'Foto quitada.' : 'Foto de perfil actualizada.');
    } on ApiError catch (e) {
      if (mounted) avisoDeFoto(context, e.mensaje);
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  void _verFotos(AppEstado app) {
    final a = app.arranque;
    final foto = _foto(app);
    if (a == null || foto.isEmpty) return;
    verFotosDePerfil(context, app.api, a.usuarioId, a.nombre, fotoFallback: foto);
  }

  void _abrirAjustes() =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AjustesPantalla(cuentas: widget.cuentas)));

  void _abrirCuenta() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CuentaPantalla()));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppEstado>();
    final a = app.arranque;
    final p = a?.perfil ?? const <String, dynamic>{};
    final foto = _foto(app);
    final datos = <(String, String)>[
      if (aTexto(p['telefono']).trim().isNotEmpty) (aTexto(p['telefono']).trim(), 'Teléfono'),
      if ((a?.username ?? '').isNotEmpty) ('@${a!.username}', 'Nombre de usuario'),
      if ((a?.cargo ?? '').isNotEmpty) (a!.cargo, 'Cargo'),
      if (aTexto(p['correo']).trim().isNotEmpty) (aTexto(p['correo']).trim(), 'Correo'),
    ];
    return Scaffold(
      backgroundColor: pal.fondoAgrupado,
      body: AnimatedBuilder(
        animation: _expansion,
        builder: (context, _) {
          final t = _expansion.value;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: t > 0.5 || pal.nocturno ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
            child: CustomScrollView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
              slivers: [
                SliverToBoxAdapter(
                  child: _Cabecera(
                    t: t,
                    id: a?.usuarioId ?? 0,
                    nombre: a?.nombre ?? '',
                    sub: (a?.cargo ?? '').isNotEmpty ? a!.cargo : 'en línea',
                    color: a?.color,
                    foto: foto,
                    subiendo: _subiendo,
                    alTocarFoto: () => foto.isEmpty ? _establecerFoto(app) : _verFotos(app),
                    botones: [
                      _Boton(icono: Icons.add_a_photo_outlined, texto: 'Establecer foto', alTocar: () => _establecerFoto(app)),
                      _Boton(icono: Icons.edit_outlined, texto: 'Editar info.', alTocar: _abrirCuenta),
                      _Boton(icono: Icons.settings_outlined, texto: 'Ajustes', alTocar: _abrirAjustes),
                    ],
                  ),
                ),
                if (datos.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                    sliver: SliverToBoxAdapter(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < datos.length; i++)
                              Padding(
                                padding: EdgeInsets.fromLTRB(16, i == 0 ? 12 : 8, 16, i == datos.length - 1 ? 12 : 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(datos[i].$1, style: TextStyle(fontSize: 16, color: pal.tinta)),
                                    const SizedBox(height: 1),
                                    Text(datos[i].$2, style: TextStyle(fontSize: 13, color: pal.gris)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (foto.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                    sliver: SliverToBoxAdapter(
                      child: GrupoAjustes(
                        hijos: [
                          // Si la foto no se pudo pintar, aquí se dice por qué (para no adivinar).
                          ValueListenableBuilder<int>(
                            valueListenable: CacheFotos.cambios,
                            builder: (context, _, __) {
                              final fallo = CacheFotos.fallos[foto];
                              return FilaAjuste(
                                icono: Icons.photo_library_rounded,
                                color: const Color(0xFF3E8FE0),
                                titulo: 'Mis fotos de perfil',
                                subtitulo: fallo == null
                                    ? 'Las que has tenido, de la más nueva a la más vieja'
                                    : 'Tu foto no se pudo cargar: $fallo',
                                alTocar: () => _verFotos(app),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                // Lo que ocupa la barra de abajo, para poder subir hasta el final.
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// La cabecera del perfil, de recogida (t = 0: la foto redonda, el nombre debajo y los botones) a expandida (t = 1:
/// la foto cuadrada a todo lo ancho, con el nombre y los botones encima).
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.t,
    required this.id,
    required this.nombre,
    required this.sub,
    required this.color,
    required this.foto,
    required this.subiendo,
    required this.alTocarFoto,
    required this.botones,
  });

  final double t;
  final int id;
  final String nombre;
  final String sub;
  final Color? color;
  final String foto;
  final bool subiendo;
  final VoidCallback alTocarFoto;
  final List<Widget> botones;

  static const _avatar = 100.0;
  static const _altoBotones = 62.0;

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final arriba = MediaQuery.paddingOf(context).top;
    // Recogida: la foto, el nombre (y su línea), los botones; expandida: un cuadrado a todo lo ancho.
    final topeAvatar = arriba + 22;
    final altoRecogida = topeAvatar + _avatar + 12 + 28 + 20 + 18 + _altoBotones + 6;
    final alto = ui.lerpDouble(altoRecogida, ancho > altoRecogida ? ancho : altoRecogida, t)!;
    final lado = ui.lerpDouble(_avatar, ancho, t)!;
    final radio = ui.lerpDouble(_avatar / 2, 0, t)!;
    final topFoto = ui.lerpDouble(topeAvatar, 0, t)!;
    final topBotones = ui.lerpDouble(topeAvatar + _avatar + 12 + 28 + 20 + 18, alto - _altoBotones - 14, t)!;
    final sobreFoto = t > 0.01;
    return SizedBox(
      height: alto,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: topFoto,
            left: (ancho - lado) / 2,
            width: lado,
            height: lado,
            child: GestureDetector(
              onTap: alTocarFoto,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radio),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Las iniciales de siempre debajo y, encima, la foto bajada a todo lo ancho (se decodifica una sola
                    // vez al tamaño grande: crecer no la vuelve a leer ni la deja borrosa).
                    FittedBox(fit: BoxFit.cover, child: Avatar(id: id, titulo: nombre, radio: _avatar / 2, color: color)),
                    if (foto.isNotEmpty) FotoDeAvatar(foto, lado: ancho),
                    // Para que el nombre se lea sobre la foto grande: un degradado oscuro abajo.
                    if (sobreFoto)
                      Opacity(
                        opacity: t,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.center,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x00000000), Color(0x8C000000)],
                            ),
                          ),
                        ),
                      ),
                    if (subiendo)
                      const ColoredBox(
                        color: Color(0x73020617),
                        child: Center(child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // El nombre recogido (centrado bajo la foto) y el expandido (abajo a la izquierda, en blanco): se cruzan.
          Positioned(
            top: topeAvatar + _avatar + 12,
            left: 16,
            right: 16,
            child: IgnorePointer(
              ignoring: t > 0.5,
              child: Opacity(
                opacity: (1 - t * 2).clamp(0, 1),
                child: Column(
                  children: [
                    Text(nombre,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: pal.tinta)),
                    const SizedBox(height: 2),
                    Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris)),
                  ],
                ),
              ),
            ),
          ),
          if (sobreFoto)
            Positioned(
              left: 18,
              right: 18,
              top: alto - _altoBotones - 14 - 58,
              child: Opacity(
                opacity: ((t - 0.5) * 2).clamp(0, 1),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: Colors.white)),
                    Text(sub, style: const TextStyle(fontSize: 14, color: Color(0xCCFFFFFF))),
                  ],
                ),
              ),
            ),
          Positioned(
            top: topBotones,
            left: 14,
            right: 14,
            height: _altoBotones,
            child: _FondoBotones(t: t, child: Row(children: [for (final b in botones) Expanded(child: b)])),
          ),
        ],
      ),
    );
  }
}

/// El fondo de los tres botones: tarjeta normal recogido; sobre la foto, un vidrio translúcido desenfocado.
class _FondoBotones extends StatelessWidget {
  const _FondoBotones({required this.t, required this.child});

  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fondo = Color.lerp(pal.tarjeta, const Color(0x33000000), t)!;
    final contenido = DecoratedBox(
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(16)),
      child: IconTheme.merge(
        data: IconThemeData(color: Color.lerp(pal.tgAzul, Colors.white, t)),
        child: DefaultTextStyle.merge(style: TextStyle(color: Color.lerp(pal.tgAzul, Colors.white, t)), child: child),
      ),
    );
    if (t < 0.02) return contenido;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 18 * t, sigmaY: 18 * t), child: contenido),
    );
  }
}

class _Boton extends StatelessWidget {
  const _Boton({required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: alTocar,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, size: 22),
            const SizedBox(height: 4),
            Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
