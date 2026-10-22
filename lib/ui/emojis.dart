import 'dart:convert';

import 'package:flutter/services.dart';

/// Lo que la web sabe de los emojis (16 oct 2026, «Emojis como Telegram»), para que la app los pinte igual: cuántos
/// trae un mensaje que es SOLO emojis (1 a 3 salen en grande), cuál tiene animación de Noto y qué efecto suelta al
/// tocarlo.

/// ¿Es un pictograma? Los mismos rangos que `ajax_efecto.php` mira código a código.
bool _esPictograma(int c) =>
    (c >= 0x1F000 && c <= 0x1FAFF) ||
    (c >= 0x2600 && c <= 0x27BF) ||
    (c >= 0x2300 && c <= 0x23FF) ||
    (c >= 0x2B00 && c <= 0x2BFF) ||
    (c >= 0x2194 && c <= 0x21AA) ||
    (c >= 0x25AA && c <= 0x25FE) ||
    (c >= 0x2934 && c <= 0x2935) ||
    const {0xA9, 0xAE, 0x203C, 0x2049, 0x2122, 0x2139, 0x3030, 0x303D, 0x3297, 0x3299}.contains(c);

/// Acompañan a un emoji sin ser otro: la variante, la tecla, el tono de piel y las etiquetas de las banderas.
bool _acompana(int c) => c == 0xFE0F || c == 0x20E3 || (c >= 0x1F3FB && c <= 0x1F3FF) || (c >= 0xE0020 && c <= 0xE007F);

bool _esBandera(int c) => c >= 0x1F1E6 && c <= 0x1F1FF;

bool _esEspacio(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0xA0;

/// Cuántos emojis trae el texto si NO trae nada más: 0 si trae letras, números sueltos o más de 3 (como
/// `contarSoloEmojis` de la web). 👍🏽 y 👨‍👩‍👧 cuentan uno; una bandera son dos letras regionales y cuenta uno.
int contarSoloEmojis(String texto) {
  final t = texto.trim();
  if (t.isEmpty || t.length > 60) return 0;
  final cs = t.runes.toList();
  var n = 0;
  var trasUnion = false;
  var regionales = 0;
  for (var i = 0; i < cs.length; i++) {
    final c = cs[i];
    if (_esEspacio(c)) {
      trasUnion = false;
      continue;
    }
    if (c == 0x200D) {
      trasUnion = true;
      continue;
    }
    if (_acompana(c)) continue;
    if (_esBandera(c)) {
      // Dos regionales seguidas son una bandera.
      if (regionales.isEven) n++;
      regionales++;
      if (n > 3) return 0;
      continue;
    }
    regionales = 0;
    // «#️⃣», «1️⃣»: una tecla. El dígito o el símbolo solo, sin la tecla, es texto.
    final esTecla = (c == 0x23 || c == 0x2A || (c >= 0x30 && c <= 0x39)) &&
        cs.skip(i + 1).takeWhile((x) => x == 0xFE0F || x == 0x20E3).contains(0x20E3);
    if (!esTecla && !_esPictograma(c)) return 0;
    if (!trasUnion) n++;
    trasUnion = false;
    if (n > 3) return 0;
  }
  return n;
}

/// La clave con la que se buscan: sin la variante U+FE0F, como `epClave` de la web.
String claveDeEmoji(String emoji) => emoji.trim().replaceAll('️', '');

/// Los emojis que tienen animación de Noto y su código para la dirección del Lottie. Sale de la misma lista de la web
/// (`public/chat-pwa/emojis.json`, en `assets/emojis_animados.json`).
class EmojisAnimados {
  EmojisAnimados._();

  static Map<String, String>? _codigos;
  static Future<Map<String, String>>? _cargando;

  static Future<Map<String, String>> _cargar() {
    return _cargando ??= rootBundle.loadString('assets/emojis_animados.json').then((crudo) {
      final d = jsonDecode(crudo);
      final m = <String, String>{};
      if (d is Map) {
        d.forEach((k, v) => m['$k'] = '$v');
      }
      return _codigos = m;
    }).catchError((Object _) {
      _cargando = null;
      return <String, String>{};
    });
  }

  /// El código de Noto («1f602»), o null si no tiene animación. Espera a la lista la primera vez.
  static Future<String?> codigo(String emoji) async {
    final m = _codigos ?? await _cargar();
    return m[claveDeEmoji(emoji)];
  }

  /// La dirección del Lottie del emoji, la misma de la web.
  static String url(String codigo) => 'https://fonts.gstatic.com/s/e/notoemoji/latest/$codigo/lottie.json';
}

/// Qué efecto suelta al tocarlo, como `emoTipo` de la web: corazones que suben, caritas con «JAJA», confeti, fuego,
/// o una lluvia del propio emoji.
enum TipoDeEfecto { corazones, risa, fiesta, fuego, lluvia }

const _grupos = <TipoDeEfecto, List<String>>{
  TipoDeEfecto.corazones: ['❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❣️', '💕', '💞', '💓', '💗', '💖', '💘', '💝', '💟', '😍', '🥰', '😘', '😻', '💋', '😚', '💑', '💏'],
  TipoDeEfecto.risa: ['😂', '🤣', '😆', '😹', '😄', '😁', '😅', '😃', '😀', '😸', '😝', '😜'],
  TipoDeEfecto.fiesta: ['🎉', '🎊', '🥳', '✅', '✔️', '☑️', '🏆', '👏', '🙌', '💯', '⭐', '🌟', '✨', '🎈', '👍', '👌', '🎁', '🥇', '🍾', '🥂', '🤝', '💪'],
  TipoDeEfecto.fuego: ['🔥', '💥', '🚀', '⚡'],
};

TipoDeEfecto tipoDeEfecto(String emoji) {
  final k = claveDeEmoji(emoji);
  for (final g in _grupos.entries) {
    if (g.value.any((x) => claveDeEmoji(x) == k)) return g.key;
  }
  return TipoDeEfecto.lluvia;
}

/// ¿Es un corazón de verdad (y no una carita enamorada)? Entonces suben copias de ese mismo corazón.
bool esCorazon(String emoji) {
  for (final c in emoji.runes) {
    if (c == 0x2764 || c == 0x2763 || (c >= 0x1F494 && c <= 0x1F49F) || c == 0x1F5A4 || c == 0x1F90D || c == 0x1F90E || c == 0x1F9E1) {
      return true;
    }
  }
  return false;
}
