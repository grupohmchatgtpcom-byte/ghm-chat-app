import 'dart:io';

import 'package:flutter/material.dart';

import '../api/fotos.dart';
import '../modelos/util.dart';
import 'tema.dart';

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
              border: Border.all(color: Colors.white, width: radio * 0.1),
            ),
          ),
        ),
      ],
    );
  }
}

/// La foto de un avatar desde el teléfono ([CacheFotos]). Si ya estaba guardada sale al instante; si hubo que bajarla,
/// entra con un fundido corto (sin él, las iniciales cambiarían de golpe por la foto).
class FotoDeAvatar extends StatefulWidget {
  const FotoDeAvatar(this.ruta, {super.key, required this.lado});

  final String ruta;
  final double lado;

  @override
  State<FotoDeAvatar> createState() => _FotoDeAvatarState();
}

class _FotoDeAvatarState extends State<FotoDeAvatar> {
  File? _archivo;
  bool _recienBajada = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(FotoDeAvatar antes) {
    super.didUpdateWidget(antes);
    if (antes.ruta != widget.ruta) _cargar();
  }

  void _cargar() {
    final ruta = widget.ruta;
    final ya = CacheFotos.yaBajada(ruta);
    _recienBajada = false;
    _archivo = ya;
    if (ya != null) return;
    CacheFotos.archivo(ruta).then((f) {
      if (!mounted || f == null || widget.ruta != ruta) return;
      setState(() {
        _archivo = f;
        _recienBajada = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _archivo;
    if (f == null) return const SizedBox.shrink();
    final lado = widget.lado;
    final img = Image.file(
      f,
      width: lado,
      height: lado,
      fit: BoxFit.cover,
      cacheWidth: (lado * MediaQuery.devicePixelRatioOf(context)).round().clamp(32, 1080),
      gaplessPlayback: true,
      errorBuilder: (context, error, pila) => const SizedBox.shrink(),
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
