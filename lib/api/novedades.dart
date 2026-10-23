import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../config.dart';
import '../modelos/util.dart';
import 'almacen_local.dart';

/// Lo nuevo de una versión (23 oct 2026). Se escribe UNA vez, en `assets/novedades.json`: la app lo enseña al abrirse
/// por primera vez tras actualizar, y `tools/publicar.py` lo copia a las `notas` del servidor (una línea por novedad,
/// «🧾 Título — texto») para la tarjeta de «hay versión nueva».
class Novedad {
  const Novedad({required this.emoji, required this.titulo, this.texto = ''});

  factory Novedad.desdeJson(Map<String, dynamic> j) => Novedad(
        emoji: aTexto(j['emoji']).isEmpty ? '✨' : aTexto(j['emoji']),
        titulo: aTexto(j['titulo']),
        texto: aTexto(j['texto']),
      );

  final String emoji;
  final String titulo;
  final String texto;

  /// Una línea de las notas del servidor: «🧾 Vender desde el chat — Cobra en $ y en Bs». Sin emoji delante, ✨; sin
  /// «—» (o « - », o «: »), todo es el título.
  static Novedad? deLinea(String linea) {
    var s = linea.trim().replaceFirst(RegExp(r'^[-•*·]\s*'), '');
    if (s.isEmpty) return null;
    var emoji = '✨';
    final primera = s.characters.first;
    if (primera.runes.first >= 0x2190) {
      emoji = primera;
      s = s.substring(primera.length).trim();
    }
    if (s.isEmpty) return null;
    for (final separador in [' — ', ' – ', ' - ', ': ']) {
      final i = s.indexOf(separador);
      if (i > 0) {
        return Novedad(emoji: emoji, titulo: s.substring(0, i).trim(), texto: s.substring(i + separador.length).trim());
      }
    }
    return Novedad(emoji: emoji, titulo: s);
  }

  static List<Novedad> deNotas(String notas) => const LineSplitter().convert(notas).map(deLinea).whereType<Novedad>().toList();
}

/// Una versión de `assets/novedades.json`.
class EntradaNovedades {
  EntradaNovedades({required this.version, required this.build, required this.fecha, required this.novedades});

  factory EntradaNovedades.desdeJson(Map<String, dynamic> j) => EntradaNovedades(
        version: aTexto(j['version']),
        build: aInt(j['build']),
        fecha: aTexto(j['fecha']),
        novedades: [for (final n in aListaDeMapas(j['novedades'])) Novedad.desdeJson(n)],
      );

  final String version;
  final int build;
  final String fecha;
  final List<Novedad> novedades;
}

class Novedades {
  static const archivo = 'assets/novedades.json';

  /// La compilación que la app ya enseñó (sus novedades) en este teléfono.
  static const claveVisto = 'build_visto';

  /// Todas, de la más nueva a la más vieja.
  static Future<List<EntradaNovedades>> todas({AssetBundle? bundle}) async {
    try {
      final texto = await (bundle ?? rootBundle).loadString(archivo);
      final l = [for (final e in aListaDeMapas(jsonDecode(texto))) EntradaNovedades.desdeJson(e)];
      l.sort((a, b) => b.build.compareTo(a.build));
      return l;
    } catch (_) {
      return const [];
    }
  }

  /// Las de esta versión (y las de las que se saltó) si es la primera vez que se abre tras actualizar; vacío si no, o
  /// si es la app recién instalada. Deja anotado que ya se vieron.
  static Future<List<EntradaNovedades>> pendientes(AlmacenLocal local, {AssetBundle? bundle, int build = buildApp}) async {
    var antes = int.tryParse(await local.leer(claveVisto) ?? '');
    // La 0.6.0 (compilación 8) no anotaba esto, pero sí el día que buscó versión: venía de ella.
    if (antes == null && await local.leer('version_revisada') != null) antes = 8;
    await local.guardar(claveVisto, '$build');
    if (antes == null || antes >= build) return const [];
    return [for (final e in await todas(bundle: bundle)) if (e.build > antes && e.build <= build) e];
  }

  /// Las de la versión instalada, para «Novedades de esta versión» del perfil.
  static Future<EntradaNovedades?> deEstaVersion({AssetBundle? bundle}) async =>
      (await todas(bundle: bundle)).where((e) => e.build == buildApp).firstOrNull;
}
