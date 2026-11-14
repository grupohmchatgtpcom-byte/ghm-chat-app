import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'tema.dart';
import 'apariencia.dart';

/// Un enlace dentro de un texto: con «http(s)://» o empezando por «www.». La puntuación pegada al final (el punto de
/// la frase, el paréntesis que lo encierra) no es parte del enlace.
final _enlace = RegExp(r'(?:https?://|www\.)[^\s<>"]+', caseSensitive: false);

String _sinPuntuacionFinal(String url) {
  var u = url;
  while (u.isNotEmpty && '.,;:!?»"\''.contains(u[u.length - 1])) {
    u = u.substring(0, u.length - 1);
  }
  if (u.endsWith(')') && !u.contains('(')) u = u.substring(0, u.length - 1);
  return u;
}

/// El mini-markdown del chat web: **negrita** y `código`. Lo demás va tal cual. Las fichas del servidor también vienen
/// escritas así.
///
/// En un grupo, además, las menciones (15 oct 2026, `mencResaltar` de la web): «@» + el nombre de un miembro
/// ([menciones]) o @todos sale en azul, y la mía ([yo]) y @todos, más fuertes. Quién queda mencionado lo decide el
/// servidor leyendo el texto (`App\Chat\Menciones`): aquí solo se enseña.
///
/// Con [alTocarEnlace], los enlaces salen subrayados y se abren al tocarlos; quien lo pinta guarda los
/// [reconocedores] que se crean y los libera (`dispose`) al repintar.
TextSpan textoConFormato(
  String texto,
  TextStyle base, {
  List<String> menciones = const [],
  String yo = '',
  void Function(String url)? alTocarEnlace,
  List<GestureRecognizer>? reconocedores,
  void Function(String folio)? alTocarPedido,
}) {
  final partes = <InlineSpan>[];
  final patron = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`', dotAll: true);
  final buscador = menciones.isEmpty ? null : _BuscadorDeMenciones.de(menciones, yo);
  // El pedido que nombra el aviso: su factura («con la factura `X`», «(factura `X`)», desde el 13 nov 2026) lleva a SU ficha.
  final folioDelAviso = alTocarPedido == null ? null : _pedidoDelAviso.firstMatch(texto)?.group(1);
  var desde = 0;
  void sinEnlaces(String t) {
    if (buscador == null || !t.contains('@')) {
      partes.add(TextSpan(text: t));
    } else {
      partes.addAll(buscador.partir(t));
    }
  }

  void suelto(String t) {
    final tocar = alTocarEnlace;
    if (tocar == null || !(t.contains('http') || t.contains('www.') || t.contains('HTTP') || t.contains('WWW.'))) {
      sinEnlaces(t);
      return;
    }
    var ult = 0;
    for (final m in _enlace.allMatches(t)) {
      final url = _sinPuntuacionFinal(m.group(0)!);
      if (url.length < 5) continue;
      if (m.start > ult) sinEnlaces(t.substring(ult, m.start));
      final r = TapGestureRecognizer()..onTap = () => tocar(url);
      reconocedores?.add(r);
      partes.add(TextSpan(
        text: url,
        style: TextStyle(color: pal.azulFuerte, decoration: TextDecoration.underline, decorationColor: pal.azulFuerte),
        recognizer: r,
      ));
      ult = m.start + url.length;
    }
    if (ult < t.length) sinEnlaces(t.substring(ult));
  }

  for (final m in patron.allMatches(texto)) {
    if (m.start > desde) {
      suelto(texto.substring(desde, m.start));
    }
    final antes = m.group(1) == null ? texto.substring(m.start < 12 ? 0 : m.start - 12, m.start) : '';
    // «… el pedido `2026/0271` de …»: el número lleva a la ficha del pedido (la web, `data-ir-pedido-folio`). Y la factura
    // del mismo aviso («con la factura `127089`»), a la ficha de ESE pedido (la web, `chat-ref-factura`, 13 nov 2026).
    final folio = m.group(1) != null || alTocarPedido == null
        ? null
        : _antesDeUnFolio.hasMatch(antes)
            ? m.group(2)
            : (folioDelAviso != null && _antesDeUnaFactura.hasMatch(antes) ? folioDelAviso : null);
    if (m.group(1) != null) {
      partes.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
    } else if (folio != null) {
      final r = TapGestureRecognizer()..onTap = () => alTocarPedido!(folio);
      reconocedores?.add(r);
      partes.add(TextSpan(
        text: m.group(2),
        recognizer: r,
        semanticsLabel: folio == m.group(2) ? null : 'factura ${m.group(2)}, ir a la ficha del pedido $folio',
        style: TextStyle(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w700,
          color: pal.oscuro(tgEnlace),
          decoration: TextDecoration.underline,
          decorationColor: tgEnlace,
          backgroundColor: tgEnlace.withValues(alpha: 0.08),
        ),
      ));
    } else {
      partes.add(TextSpan(
        text: m.group(2),
        style: TextStyle(fontFamily: 'monospace', backgroundColor: Colors.black.withValues(alpha: 0.06)),
      ));
    }
    desde = m.end;
  }
  if (desde < texto.length) {
    suelto(texto.substring(desde));
  }
  return TextSpan(style: base, children: partes);
}

/// Lo que va justo antes del número de un pedido en los avisos del pedido («autorizó el pedido `X`»).
final _antesDeUnFolio = RegExp(r'\bpedido $', caseSensitive: false);

/// Lo que va justo antes del número de la factura en esos avisos («con la factura `X`», «(factura `X`)»).
final _antesDeUnaFactura = RegExp(r'\bfactura $', caseSensitive: false);

/// El primer pedido que nombra un aviso: el de su factura.
final _pedidoDelAviso = RegExp(r'\bpedido `([^`]+)`', caseSensitive: false);

/// El texto sin las marcas, para una línea de vista previa.
String sinFormato(String texto) => texto.replaceAll('**', '').replaceAll('`', '').replaceAll(RegExp(r'^\s*>\s?', multiLine: true), '');

/// Sin acentos, en minúsculas y con un espacio entre palabras: así se compara un nombre (`mencNormal` de la web).
String normalNombre(String t) {
  const con = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const sin = 'aaaaaeeeeiiiiooooouuuuncAAAAAEEEEIIIIOOOOOUUUUNC';
  final b = StringBuffer();
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    final i = con.indexOf(c);
    b.write(i >= 0 ? sin[i] : c);
  }
  return b.toString().toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// La expresión de las menciones de un grupo, la misma de la web: «@» al principio o tras algo que no sea letra,
/// número, «_», «.» o «@», y el nombre entero (el más largo primero), sin letra pegada detrás.
class _BuscadorDeMenciones {
  _BuscadorDeMenciones(this.re, this.yo);

  static final Map<String, _BuscadorDeMenciones> _hechos = {};

  factory _BuscadorDeMenciones.de(List<String> nombres, String yo) {
    final clave = '${nombres.join('\u0001')}\u0002$yo';
    final ya = _hechos[clave];
    if (ya != null) return ya;
    final ordenados = nombres.where((n) => n.trim().isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
    final alternativas = ['todos', 'all', ...ordenados.map((n) => RegExp.escape(n.trim()).replaceAll(RegExp(r'\s+'), r'\s+'))];
    final re = RegExp(r'(^|[^\p{L}\p{N}_.@])@(' + alternativas.join('|') + r')(?![\p{L}\p{N}_])', caseSensitive: false, unicode: true);
    if (_hechos.length > 20) _hechos.clear();
    return _hechos[clave] = _BuscadorDeMenciones(re, normalNombre(yo));
  }

  final RegExp re;
  final String yo;

  List<InlineSpan> partir(String t) {
    final out = <InlineSpan>[];
    var ult = 0;
    for (final m in re.allMatches(t)) {
      final ini = m.start + (m.group(1)?.length ?? 0);
      if (ini > ult) out.add(TextSpan(text: t.substring(ult, ini)));
      final quien = normalNombre(m.group(2) ?? '');
      final esYo = quien == 'todos' || quien == 'all' || (yo.isNotEmpty && quien == yo);
      out.add(TextSpan(
        text: '@${m.group(2)}',
        style: TextStyle(
          color: pal.azulFuerte,
          fontWeight: esYo ? FontWeight.w800 : FontWeight.w700,
          backgroundColor: esYo ? const Color(0x262563EB) : null,
        ),
      ));
      ult = m.end;
    }
    if (ult < t.length) out.add(TextSpan(text: t.substring(ult)));
    return out;
  }
}
