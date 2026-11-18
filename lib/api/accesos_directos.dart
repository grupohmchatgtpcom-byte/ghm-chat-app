import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../modelos/conversacion.dart';
import '../modelos/util.dart';
import '../ui/tema.dart';
import 'avisos_push.dart';
import 'fotos.dart';

/// Los accesos directos de un chat en la pantalla de inicio del teléfono (26 oct 2026, como «Añadir a la pantalla de
/// inicio» de Telegram). Android los fija con la foto del chat (`MainActivity`, canal `ghm.chat/accesos`); tocar uno
/// abre la app en ese chat por el mismo camino que un aviso tocado ([AvisosPush.conversacionPedida]).
class AccesosDirectos {
  AccesosDirectos._();

  static const _canal = MethodChannel('ghm.chat/accesos');

  /// El lado del icono en píxeles: 108 dp a 4x, lo que pide un icono adaptable. Android enseña solo el centro (los
  /// 72 dp de en medio) y lo recorta en círculo, gota o cuadrado según el teléfono.
  static const lado = 432;

  /// La parte del icono que se ve siempre.
  static const _visible = 72 / 108;

  static bool _escuchando = false;

  /// Al entrar: el acceso que abrió la app cerrada («inicial») y, desde ahí, los que se toquen con ella abierta.
  static Future<void> escuchar() async {
    if (!_escuchando) {
      _escuchando = true;
      _canal.setMethodCallHandler((llamada) async {
        if (llamada.method == 'abrir') pedir(aInt(llamada.arguments));
      });
    }
    try {
      pedir(aInt(await _canal.invokeMethod<int>('inicial')));
    } catch (_) {
      // Sin Android (las pruebas, un teléfono viejo): nada que abrir.
    }
  }

  /// Abre ese chat como si se hubiera tocado su aviso.
  static void pedir(int conv) {
    if (conv > 0) AvisosPush.instancia.conversacionPedida.value = conv;
  }

  /// Pide a Android fijar el acceso del chat. Devuelve lo que hay que decirle a la persona.
  static Future<String> crear(Conversacion c) async {
    try {
      final icono = await iconoDeConversacion(c);
      return mensajeDe(await _canal.invokeMethod<String>('crear', {'conv': c.id, 'titulo': c.titulo, 'icono': icono}));
    } catch (_) {
      return mensajeDe(null);
    }
  }

  /// El icono de un chat (su foto, o sus iniciales sobre su color; «Mis notas», con su marcador): el del acceso fijado y
  /// el de los chats recientes del «Compartir» de Android (18 nov 2026), que son el mismo atajo.
  static Future<Uint8List> iconoDeConversacion(Conversacion c) async {
    final ruta = c.foto.isNotEmpty ? c.foto : (c.esGrupo ? null : FotosDeGente.instancia.de(c.otroUsuarioId));
    File? foto;
    if (ruta != null && ruta.isNotEmpty && !c.esPropia) {
      try {
        foto = await CacheFotos.archivo(ruta);
      } catch (_) {
        // Sin la foto (sin señal): las iniciales.
      }
    }
    return iconoDe(
      id: c.esGrupo || c.otroUsuarioId == 0 ? c.id : c.otroUsuarioId,
      titulo: c.titulo,
      foto: foto,
      simbolo: c.esPropia ? Icons.bookmark_rounded : null,
    );
  }

  /// Lo que contesta `MainActivity`, dicho para la persona.
  static String mensajeDe(String? respuesta) => switch (respuesta) {
        'ok' => 'Acceso directo enviado a tu pantalla de inicio.',
        'ya' => 'Ese chat ya tenía su acceso directo: se puso al día con su nombre y su foto.',
        _ => 'Tu teléfono no deja crear accesos directos desde las apps.',
      };

  /// El icono del acceso, en PNG: la foto del chat o sus iniciales sobre su color, como el avatar de la lista ([simbolo]
  /// en lugar de las iniciales: el marcador de «Mis notas»).
  static Future<Uint8List> iconoDe({required int id, required String titulo, File? foto, IconData? simbolo}) async {
    final grabadora = ui.PictureRecorder();
    final lienzo = Canvas(grabadora);
    const l = lado * 1.0;
    const caja = Rect.fromLTWH(0, 0, l, l);
    final i = indiceDeColor(id, titulo);
    lienzo.drawRect(caja, Paint()..shader = ui.Gradient.linear(Offset.zero, const Offset(0, l), [tgAvatarArriba[i], tgAvatarAbajo[i]]));

    ui.Image? imagen;
    if (foto != null) {
      try {
        final codec = await ui.instantiateImageCodec(await foto.readAsBytes(), targetWidth: lado);
        imagen = (await codec.getNextFrame()).image;
      } catch (_) {
        // Una foto que no se lee: quedan las iniciales.
      }
    }
    if (imagen != null) {
      // La foto entera en la parte que se ve (un poco más, para que ningún recorte deje ver el color).
      final w = imagen.width.toDouble();
      final h = imagen.height.toDouble();
      final s = math.min(w, h);
      final destino = Rect.fromCenter(center: caja.center, width: l * (_visible + 0.04), height: l * (_visible + 0.04));
      lienzo.drawImageRect(imagen, Rect.fromLTWH((w - s) / 2, (h - s) / 2, s, s), destino, Paint()..filterQuality = FilterQuality.high);
    } else {
      final s = simbolo;
      final texto = TextPainter(
        text: s != null
            ? TextSpan(
                text: String.fromCharCode(s.codePoint),
                style: TextStyle(color: Colors.white, fontSize: l * _visible * 0.5, fontFamily: s.fontFamily, package: s.fontPackage, height: 1),
              )
            : TextSpan(
                text: inicialesDe(titulo),
                style: TextStyle(color: Colors.white, fontSize: l * _visible * 0.39, fontWeight: FontWeight.w600, height: 1),
              ),
        textDirection: TextDirection.ltr,
      )..layout();
      texto.paint(lienzo, Offset((l - texto.width) / 2, (l - texto.height) / 2));
    }
    final dibujo = await grabadora.endRecording().toImage(lado, lado);
    final png = await dibujo.toByteData(format: ui.ImageByteFormat.png);
    dibujo.dispose();
    imagen?.dispose();
    return png!.buffer.asUint8List();
  }
}
