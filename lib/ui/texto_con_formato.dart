import 'package:flutter/material.dart';

/// El mini-markdown del chat web: **negrita** y `código`. Lo demás va tal
/// cual. Las fichas del servidor también vienen escritas así.
TextSpan textoConFormato(String texto, TextStyle base) {
  final partes = <InlineSpan>[];
  final patron = RegExp(r'\*\*(.+?)\*\*|`([^`]+)`', dotAll: true);
  var desde = 0;
  for (final m in patron.allMatches(texto)) {
    if (m.start > desde) {
      partes.add(TextSpan(text: texto.substring(desde, m.start)));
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
    partes.add(TextSpan(text: texto.substring(desde)));
  }
  return TextSpan(style: base, children: partes);
}

/// El texto sin las marcas, para una línea de vista previa.
String sinFormato(String texto) => texto.replaceAll('**', '').replaceAll('`', '').replaceAll(RegExp(r'^\s*>\s?', multiLine: true), '');
