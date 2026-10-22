import 'package:flutter/material.dart';

import 'tema.dart';

/// El mini-markdown del chat web: **negrita** y `código`. Lo demás va tal cual. Las fichas del servidor también vienen
/// escritas así.
///
/// En un grupo, además, las menciones (15 oct 2026, `mencResaltar` de la web): «@» + el nombre de un miembro
/// ([menciones]) o @todos sale en azul, y la mía ([yo]) y @todos, más fuertes. Quién queda mencionado lo decide el
/// servidor leyendo el texto (`App\Chat\Menciones`): aquí solo se enseña.
TextSpan textoConFormato(String texto, TextStyle base, {List<String> menciones = const [], String yo = ''}) {
  final partes = <InlineSpan>[];
  final patron = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`', dotAll: true);
  final buscador = menciones.isEmpty ? null : _BuscadorDeMenciones.de(menciones, yo);
  var desde = 0;
  void suelto(String t) {
    if (buscador == null || !t.contains('@')) {
      partes.add(TextSpan(text: t));
    } else {
      partes.addAll(buscador.partir(t));
    }
  }

  for (final m in patron.allMatches(texto)) {
    if (m.start > desde) {
      suelto(texto.substring(desde, m.start));
    }
    if (m.group(1) != null) {
      partes.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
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
          color: azulFuerte,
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
