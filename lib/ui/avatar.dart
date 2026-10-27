import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/fotos.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import 'tema.dart';
import 'apariencia.dart';

/// El color de un chat o una persona: el de abajo del degradado de Telegram ([tgAvatarAbajo]), el mismo índice que el
/// color de su nombre en los grupos.
Color colorDeAvatar(int id, String titulo) => tgAvatarAbajo[indiceDeColor(id, titulo)];

/// Círculo con las iniciales (o un icono para los grupos y «Tú»), como los de Telegram (24 oct 2026): un degradado de
/// arriba a abajo en uno de sus siete colores y las iniciales en blanco. [id] decide el color: el de la persona en un
/// privado o en un grupo, para que su avatar y su nombre salgan del mismo color.
///
/// Con foto (26 oct 2026) la foto va ENCIMA del círculo: mientras baja, o si no baja, se ven las iniciales y nada
/// salta. La foto se da directa ([foto]: la de la lista, la del grupo) o se busca por la persona ([usuarioId]) en
/// [FotosDeGente], y entonces el avatar se repinta solo cuando alguien cambia la suya.
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.id,
    required this.titulo,
    this.radio = 24,
    this.icono,
    this.color,
    this.enLinea = false,
    this.foto,
    this.usuarioId,
  });

  final int id;
  final String titulo;
  final double radio;

  /// En vez de las iniciales: un grupo, las notas personales…
  final IconData? icono;

  /// Si ya viene dado (el del perfil propio): un color liso.
  final Color? color;
  final bool enLinea;

  /// La ruta pública de la foto («/uploads/…»), si ya se sabe.
  final String? foto;

  /// De quién es, si es una persona: sin [foto], se busca la suya.
  final int? usuarioId;

  @override
  Widget build(BuildContext context) {
    final directa = foto;
    final quien = usuarioId ?? 0;
    if ((directa == null || directa.isEmpty) && quien > 0) {
      return ListenableBuilder(
        listenable: FotosDeGente.instancia,
        builder: (context, _) => _pintar(FotosDeGente.instancia.de(quien)),
      );
    }
    return _pintar(directa);
  }

  Widget _pintar(String? ruta) {
    final i = indiceDeColor(id, titulo);
    final c = color;
    Widget circulo = Container(
      width: radio * 2,
      height: radio * 2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c,
        gradient: c != null
            ? null
            : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [tgAvatarArriba[i], tgAvatarAbajo[i]]),
      ),
      child: icono != null
          ? Icon(icono, size: radio, color: Colors.white)
          : Text(
              inicialesDe(titulo),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: radio * 0.78, height: 1),
            ),
    );
    if (ruta != null && ruta.isNotEmpty) {
      circulo = Stack(
        children: [
          circulo,
          Positioned.fill(child: ClipOval(child: FotoDeAvatar(ruta, lado: radio * 2))),
        ],
      );
    }
    if (!enLinea) return circulo;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        circulo,
        // El punto verde de «en línea», con su aro blanco (Telegram lo pone abajo a la derecha).
        Positioned(
          right: radio * 0.02,
          bottom: radio * 0.02,
          child: Container(
            width: radio * 0.56,
            height: radio * 0.56,
            decoration: BoxDecoration(
              color: tgEnLinea,
              shape: BoxShape.circle,
              border: Border.all(color: pal.tarjeta, width: radio * 0.1),
            ),
          ),
        ),
      ],
    );
  }
}

/// La foto de un avatar desde el teléfono ([CacheFotos]). Si ya estaba guardada sale al instante; si hubo que bajarla,
/// entra con un fundido corto (sin él, las iniciales cambiarían de golpe por la foto).
///
/// **Si no baja, lo vuelve a intentar sola** (27 oct 2026): a los 2, 5, 15, 30 y 60 s. Antes se quedaba con las
/// iniciales para siempre, y en una pantalla que no se rehace —el Perfil vive toda la sesión— la foto nueva no salía
/// nunca (con datos móviles, el anti-bots del hosting contesta a ratos su página en vez de la foto). Un archivo que no
/// se puede pintar (borrado por Android, o roto) se descarta y se baja otra vez.
class FotoDeAvatar extends StatefulWidget {
  const FotoDeAvatar(this.ruta, {super.key, required this.lado});

  final String ruta;
  final double lado;

  @override
  State<FotoDeAvatar> createState() => _FotoDeAvatarState();
}

class _FotoDeAvatarState extends State<FotoDeAvatar> {
  static const _esperas = [2, 5, 15, 30, 60];

  File? _archivo;
  bool _recienBajada = false;
  Timer? _reintento;
  int _intentos = 0;
  bool _descartando = false;

  /// Plan B: la caché no la consiguió y se pide directo a la red, como el visor de fotos.
  bool _porRed = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(FotoDeAvatar antes) {
    super.didUpdateWidget(antes);
    if (antes.ruta != widget.ruta) {
      _intentos = 0;
      _porRed = false;
      _cargar();
    }
  }

  @override
  void dispose() {
    _reintento?.cancel();
    super.dispose();
  }

  void _cargar() {
    _reintento?.cancel();
    final ruta = widget.ruta;
    final ya = CacheFotos.yaBajada(ruta);
    _recienBajada = false;
    _archivo = ya;
    if (ya != null) return;
    CacheFotos.archivo(ruta).then((f) {
      if (!mounted || widget.ruta != ruta) return;
      if (f == null) {
        // Mientras la caché lo reintenta, la foto se pide directo a la red.
        if (!_porRed && CacheFotos.api != null) setState(() => _porRed = true);
        _otraVez(ruta);
        return;
      }
      setState(() {
        _archivo = f;
        _recienBajada = true;
        _porRed = false;
      });
    });
  }

  /// Otro intento más tarde (sin con qué bajar —las pruebas— no hay intentos).
  void _otraVez(String ruta) {
    if (CacheFotos.api == null || _intentos >= _esperas.length) return;
    _reintento = Timer(Duration(seconds: _esperas[_intentos++]), () {
      if (mounted && widget.ruta == ruta) _cargar();
    });
  }

  /// El archivo guardado no se pudo pintar: fuera, y a bajarlo de nuevo.
  void _noSePinto(String ruta) {
    if (_descartando) return;
    _descartando = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await CacheFotos.descartar(ruta);
      _descartando = false;
      if (!mounted || widget.ruta != ruta) return;
      setState(() => _archivo = null);
      _otraVez(ruta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _archivo;
    final lado = widget.lado;
    if (f == null) {
      if (!_porRed) return const SizedBox.shrink();
      final ruta = widget.ruta;
      return Image.network(
        urlDelSitio(ruta),
        width: lado,
        height: lado,
        fit: BoxFit.cover,
        cacheWidth: (lado * MediaQuery.devicePixelRatioOf(context)).round().clamp(32, 1080),
        gaplessPlayback: true,
        frameBuilder: (context, hijo, cuadro, _) {
          if (cuadro != null) WidgetsBinding.instance.addPostFrameCallback((_) => CacheFotos.quitarFallo(ruta));
          return hijo;
        },
        errorBuilder: (context, error, pila) {
          WidgetsBinding.instance.addPostFrameCallback((_) => CacheFotos.anotarFallo(ruta, 'tampoco por la red: $error'));
          return const SizedBox.shrink();
        },
      );
    }
    final img = Image.file(
      f,
      width: lado,
      height: lado,
      fit: BoxFit.cover,
      cacheWidth: (lado * MediaQuery.devicePixelRatioOf(context)).round().clamp(32, 1080),
      gaplessPlayback: true,
      errorBuilder: (context, error, pila) {
        _noSePinto(widget.ruta);
        return const SizedBox.shrink();
      },
    );
    if (!_recienBajada) return img;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      builder: (context, v, hijo) => Opacity(opacity: v, child: hijo),
      child: img,
    );
  }
}
