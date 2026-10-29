import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../api/fotos.dart';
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

/// La pestaña «Perfil» de la barra de abajo con la foto propia, como Telegram (29 oct 2026): sin foto, el icono de
/// siempre; con ella, la foto en un círculo y, si la pestaña está elegida, un aro de su color alrededor. Mientras la
/// foto baja se ve el icono. Escucha [FotosDeGente]: al cambiarla en el Perfil, cambia aquí.
class IconoDePerfil extends StatelessWidget {
  const IconoDePerfil({
    super.key,
    required this.miId,
    required this.propia,
    required this.activa,
    required this.icono,
    required this.color,
  });

  final int miId;

  /// La del arranque, hasta que llegue el mapa de fotos.
  final String propia;
  final bool activa;
  final IconData icono;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FotosDeGente.instancia,
      builder: (context, _) {
        final ruta = FotosDeGente.instancia.de(miId) ?? propia;
        if (ruta.isEmpty) return Icon(icono, size: 24, color: color);
        return Container(
          width: 26,
          height: 26,
          padding: EdgeInsets.all(activa ? 1.5 : 0),
          decoration: BoxDecoration(shape: BoxShape.circle, border: activa ? Border.all(color: color, width: 2) : null),
          child: ClipOval(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(child: Icon(icono, size: 22, color: color)),
                FotoDeAvatar(ruta, lado: 26),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// La foto de un avatar desde el teléfono ([CacheFotos]). Si ya estaba guardada sale al instante; si hubo que bajarla,
/// entra con un fundido corto (sin él, las iniciales cambiarían de golpe por la foto).
///
/// **Si no baja, lo vuelve a intentar sola y no se rinde** (29 oct 2026): a los 3, 6, 12, 25, 45 y luego cada 60 s,
/// cada foto con su desfase para que no vuelvan todas a la vez, y en el acto si [CacheFotos.otraVez] avisa de que la
/// red volvió. Hasta ese día se rendía al quinto intento (unos dos minutos) y la foto solo salía al rehacerse la
/// pantalla, y además se pedía otra vez por la red a la vez: más peticiones justo cuando el servidor desconfiaba (con
/// el anti-bots del hosting, a ratos contesta su página en vez de la foto). Un archivo que no se puede pintar (borrado
/// por Android, o roto) se descarta y se baja otra vez.
class FotoDeAvatar extends StatefulWidget {
  const FotoDeAvatar(this.ruta, {super.key, required this.lado});

  final String ruta;
  final double lado;

  @override
  State<FotoDeAvatar> createState() => _FotoDeAvatarState();
}

class _FotoDeAvatarState extends State<FotoDeAvatar> {
  static const _esperas = [3, 6, 12, 25, 45, 60];

  File? _archivo;
  bool _recienBajada = false;
  Timer? _reintento;
  int _intentos = 0;
  bool _descartando = false;

  @override
  void initState() {
    super.initState();
    CacheFotos.otraVez.addListener(_alVolverLaRed);
    _cargar();
  }

  @override
  void didUpdateWidget(FotoDeAvatar antes) {
    super.didUpdateWidget(antes);
    if (antes.ruta != widget.ruta) {
      _intentos = 0;
      _cargar();
    }
  }

  @override
  void dispose() {
    CacheFotos.otraVez.removeListener(_alVolverLaRed);
    _reintento?.cancel();
    super.dispose();
  }

  /// Llegó otra foto tras un fallo, o el servidor volvió a contestar: si a esta le falta la suya, la pide ya.
  void _alVolverLaRed() {
    if (!mounted || _archivo != null || _descartando) return;
    _intentos = 0;
    _cargar();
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
        _otraVez(ruta);
        return;
      }
      _reintento?.cancel();
      setState(() {
        _archivo = f;
        _recienBajada = true;
      });
    });
  }

  /// Otro intento más tarde (sin con qué bajar —las pruebas— no hay intentos). La última espera se repite: no se
  /// rinde. Cada foto lleva hasta un 30 % más, siempre el mismo para ella, para que no vuelvan todas en el mismo
  /// segundo.
  void _otraVez(String ruta) {
    if (CacheFotos.api == null) return;
    _reintento?.cancel();
    final segundos = _esperas[_intentos < _esperas.length ? _intentos : _esperas.length - 1];
    _intentos++;
    final desfase = 1 + (ruta.hashCode.abs() % 30) / 100;
    _reintento = Timer(Duration(milliseconds: (segundos * 1000 * desfase).round()), () {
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
    // Mientras no está, las iniciales del círculo de debajo.
    if (f == null) return const SizedBox.shrink();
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
