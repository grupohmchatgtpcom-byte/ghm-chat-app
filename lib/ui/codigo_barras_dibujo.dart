import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'etiqueta_codigo.dart';

// El código de barras DIBUJADO como en la web (10 nov 2026, JsBarcode en `chat/codigos_barras*.blade.php`): por su tipo
// —EAN-13, EAN-8, UPC-A— y, si no se puede o es Code 128 (casi todos los productos), en Code 128, como hace la web. Siempre
// negro sobre blanco: es para leerlo con un lector. La tabla de Code 128 es la de JsBarcode (`BARS`), copiada tal cual.

const _code128 = [
  '11011001100', '11001101100', '11001100110', '10010011000', '10010001100', '10001001100',
  '10011001000', '10011000100', '10001100100', '11001001000', '11001000100', '11000100100',
  '10110011100', '10011011100', '10011001110', '10111001100', '10011101100', '10011100110',
  '11001110010', '11001011100', '11001001110', '11011100100', '11001110100', '11101101110',
  '11101001100', '11100101100', '11100100110', '11101100100', '11100110100', '11100110010',
  '11011011000', '11011000110', '11000110110', '10100011000', '10001011000', '10001000110',
  '10110001000', '10001101000', '10001100010', '11010001000', '11000101000', '11000100010',
  '10110111000', '10110001110', '10001101110', '10111011000', '10111000110', '10001110110',
  '11101110110', '11010001110', '11000101110', '11011101000', '11011100010', '11011101110',
  '11101011000', '11101000110', '11100010110', '11101101000', '11101100010', '11100011010',
  '11101111010', '11001000010', '11110001010', '10100110000', '10100001100', '10010110000',
  '10010000110', '10000101100', '10000100110', '10110010000', '10110000100', '10011010000',
  '10011000010', '10000110100', '10000110010', '11000010010', '11001010000', '11110111010',
  '11000010100', '10001111010', '10100111100', '10010111100', '10010011110', '10111100100',
  '10011110100', '10011110010', '11110100100', '11110010100', '11110010010', '11011011110',
  '11011110110', '11110110110', '10101111000', '10100011110', '10001011110', '10111101000',
  '10111100010', '11110101000', '11110100010', '10111011110', '10111101110', '11101011110',
  '11110101110', '11010000100', '11010010000', '11010011100', '1100011101011',
];

/// Code 128 como lo arma JsBarcode: solo cifras (4 o más) en el juego C, de dos en dos, y si sobra una, la última en el A
/// (como JsBarcode; en el A y el B una cifra vale lo mismo); lo demás en el B. null si lleva algo que el juego B no tiene (acentos, ñ…).
String? modulosCode128(String valor) {
  if (valor.isEmpty) return null;
  final v = <int>[];
  if (valor.length >= 4 && RegExp(r'^\d+$').hasMatch(valor)) {
    v.add(105);
    final pares = valor.length - valor.length % 2;
    for (var i = 0; i < pares; i += 2) {
      v.add(int.parse(valor.substring(i, i + 2)));
    }
    if (valor.length.isOdd) {
      v
        ..add(101)
        ..add(valor.codeUnitAt(valor.length - 1) - 32);
    }
  } else {
    v.add(104);
    for (final c in valor.codeUnits) {
      if (c < 32 || c > 126) return null;
      v.add(c - 32);
    }
  }
  var suma = v[0];
  for (var i = 1; i < v.length; i++) {
    suma += v[i] * i;
  }
  v.add(suma % 103);
  return [for (final x in v) _code128[x], _code128[106]].join();
}

/// Las barras de un código y con qué formato se dibujaron: 'EAN13', 'EAN8', 'UPCA' o 'C128'.
class BarrasCodigo {
  const BarrasCodigo(this.modulos, this.formato);

  final List<bool> modulos;
  final String formato;
}

String _sinSignos(String t) => t.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Las barras de [valor] según su [tipo] (el `barcode_type` del producto: EAN13, EAN8, UPCA, C128…). Si el tipo no se puede
/// dibujar con ese valor (un EAN-13 con el dígito de control malo), en Code 128, como la web. null si ni así.
BarrasCodigo? barrasDe(String valor, String tipo) {
  final t = _sinSignos(tipo);
  if (t == 'EAN13') {
    final m = modulosEan13(valor);
    if (m != null) return BarrasCodigo(m, 'EAN13');
  } else if (t == 'EAN8') {
    final m = modulosEan8(valor);
    if (m != null) return BarrasCodigo(m, 'EAN8');
  } else if ((t == 'UPCA' || t == 'UPC') && RegExp(r'^\d{12}$').hasMatch(valor)) {
    final m = modulosEan13('0$valor');
    if (m != null) return BarrasCodigo(m, 'UPCA');
  }
  final c = modulosCode128(valor);
  return c == null ? null : BarrasCodigo([for (final x in c.split('')) x == '1'], 'C128');
}

/// El tipo de un código recién leído por la cámara (`EAN_13`, `UPC_A`…) o escrito, como lo guarda el servidor
/// (`CodigosDeBarras::tipoDe`): el formato del lector y, si no lo trae, por sus cifras y su dígito de control.
String tipoDeFormato(String formato, String codigo) {
  switch (_sinSignos(formato)) {
    case 'EAN13':
      return 'EAN13';
    case 'EAN8':
      return 'EAN8';
    case 'UPCA':
      return 'UPCA';
  }
  if (esEan13(codigo)) return 'EAN13';
  if (modulosEan8(codigo) != null) return 'EAN8';
  if (RegExp(r'^\d{12}$').hasMatch(codigo) && esEan13('0$codigo')) return 'UPCA';
  return 'C128';
}

/// Cómo se nombra el tipo en pantalla, como la web (`TIPO_TXT`).
String nombreDelTipo(String tipo) => switch (_sinSignos(tipo)) {
      'EAN13' => 'EAN-13',
      'EAN8' => 'EAN-8',
      'UPCA' || 'UPC' => 'UPC-A',
      'UPCE' => 'UPC-E',
      'C39' => 'Code 39',
      _ => 'Code 128',
    };

/// El código dibujado: las barras y, con [conTexto], su número debajo (como JsBarcode con `displayValue`: en los EAN, la
/// primera cifra fuera y las demás en dos grupos bajo cada mitad). Ocupa el ancho que haya, hasta [modulo] píxeles por
/// módulo; [alto] es el total, número incluido. Pintarlo sobre blanco.
class CodigoBarras extends StatelessWidget {
  const CodigoBarras({super.key, required this.valor, required this.tipo, this.alto = 76, this.modulo = 2, this.conTexto = true, this.letra = 15});

  final String valor;
  final String tipo;
  final double alto;
  final double modulo;
  final bool conTexto;
  final double letra;

  static const tinta = Color(0xFF0F172A);

  @override
  Widget build(BuildContext context) {
    final b = barrasDe(valor, tipo);
    if (b == null) {
      return Text(valor, style: const TextStyle(color: tinta, fontSize: 16, fontWeight: FontWeight.w800, fontFamily: 'monospace'));
    }
    final ean = b.formato != 'C128';
    // La zona en blanco a cada lado; en EAN-13 y UPC-A, con sitio para la cifra de fuera.
    final izq = ean && conTexto && b.formato != 'EAN8' ? 10 : 5;
    final der = b.formato == 'UPCA' && conTexto ? 10 : 5;
    final total = b.modulos.length + izq + der;
    return LayoutBuilder(
      builder: (context, c) {
        final cabe = c.hasBoundedWidth ? c.maxWidth / total : modulo;
        final m = math.min(modulo, cabe);
        return Semantics(
          label: 'Código $valor',
          child: SizedBox(
            width: total * m,
            height: alto,
            child: CustomPaint(painter: _Pintor(b, valor, izq, der, conTexto ? letra : 0)),
          ),
        );
      },
    );
  }
}

class _Pintor extends CustomPainter {
  _Pintor(this.b, this.valor, this.izq, this.der, this.letra);

  final BarrasCodigo b;
  final String valor;
  final int izq;
  final int der;
  final double letra;

  /// Los módulos de las guardas, que bajan entre las cifras (EAN y UPC).
  Set<int> get _guardas {
    final n = b.modulos.length;
    final medio = n ~/ 2;
    return switch (b.formato) {
      'C128' => const {},
      _ => {0, 1, 2, for (var i = medio - 2; i <= medio + 2; i++) i, n - 3, n - 2, n - 1},
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = size.width / (b.modulos.length + izq + der);
    final textoAlto = letra > 0 ? letra * 1.3 : 0.0;
    final barras = size.height - textoAlto;
    final guardas = _guardas;
    final p = Paint()..color = CodigoBarras.tinta;
    // Las barras seguidas, en un solo rectángulo: sin rayas finas entre módulos.
    var i = 0;
    while (i < b.modulos.length) {
      if (!b.modulos[i]) {
        i++;
        continue;
      }
      final larga = letra > 0 && guardas.contains(i);
      var j = i;
      while (j + 1 < b.modulos.length && b.modulos[j + 1] && guardas.contains(j + 1) == larga) {
        j++;
      }
      canvas.drawRect(Rect.fromLTWH((izq + i) * m, 0, (j - i + 1) * m, larga ? barras + textoAlto * 0.55 : barras), p);
      i = j + 1;
    }
    if (letra <= 0) return;

    void texto(String t, double centro) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(color: CodigoBarras.tinta, fontSize: letra, fontWeight: FontWeight.w700, height: 1, fontFeatures: const [FontFeature.tabularFigures()]),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(centro - tp.width / 2, barras + (textoAlto - tp.height) / 2 + 1));
    }

    double x(num modulo) => (izq + modulo) * m;
    switch (b.formato) {
      case 'EAN13':
        texto(valor[0], x(-izq / 2));
        texto(valor.substring(1, 7), x(24));
        texto(valor.substring(7), x(71));
      case 'UPCA':
        texto(valor[0], x(-izq / 2));
        texto(valor.substring(1, 6), x(27.5));
        texto(valor.substring(6, 11), x(67.5));
        texto(valor[11], x(b.modulos.length + der / 2));
      case 'EAN8':
        texto(valor.substring(0, 4), x(17));
        texto(valor.substring(4), x(50));
      default:
        texto(valor, size.width / 2);
    }
  }

  @override
  bool shouldRepaint(_Pintor old) => old.valor != valor || old.letra != letra || old.b.formato != b.formato || old.izq != izq;
}
