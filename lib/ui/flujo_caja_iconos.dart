import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'ficha_comun.dart' show txt;
import 'flujo_caja_ui.dart';

/// Identificador canónico de banco, billetera o canal en Flujo de caja.
enum FcMarcaBanco {
  efectivoUsd,
  efectivoBs,
  zelle,
  binance,
  banesco,
  banescoPanama,
  bdv,
  mercantil,
  provincial,
  bancamiga,
  bnc,
  banplus,
  bancaribe,
  exterior,
  bvc,
  plaza,
  tesoro,
  bicentenario,
  sofitasa,
  activo,
  caroni,
  bancrecer,
  r4,
  banfanb,
  cashea,
  zinli,
  ubii,
  wally,
  paypal,
  pagoMovil,
  transferencia,
  puntoVenta,
  facturadoCredito,
  bancosVarios,
  reembolsos,
  otros,
}

String _limpiarTextoMarca(String raw) {
  return raw
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u')
      .trim();
}

/// Resuelve la marca visual del banco, billetera o canal a partir de su `slug`,
/// `nombre`, `formaPago` o los primeros 4 dígitos SUDEBAN de `numeroCuenta`.
FcMarcaBanco fcResolverMarcaBanco({
  String slug = '',
  String nombre = '',
  String formaPago = '',
  String numeroCuenta = '',
  String moneda = '',
}) {
  final s = _limpiarTextoMarca(slug);
  final n = _limpiarTextoMarca(nombre);
  final fp = _limpiarTextoMarca(formaPago);
  final numLimpio = numeroCuenta.replaceAll(RegExp(r'[^0-9]'), '');
  final prefijo4 = numLimpio.length >= 4 ? numLimpio.substring(0, 4) : '';
  final todo = '$s $n $fp';

  // 1. Coincidencias exactas por slug de Flujo de caja
  switch (s) {
    case 'dolarefectivo':
      return FcMarcaBanco.efectivoUsd;
    case 'bsefectivo':
      return FcMarcaBanco.efectivoBs;
    case 'zelle':
      return FcMarcaBanco.zelle;
    case 'binance':
      return FcMarcaBanco.binance;
    case 'banescopanama':
    case 'banesco_panama':
      return FcMarcaBanco.banescoPanama;
    case 'banescovzla':
      return FcMarcaBanco.banesco;
    case 'bdv':
      return FcMarcaBanco.bdv;
    case 'cashea':
      return FcMarcaBanco.cashea;
    case 'facturadocredito':
      return FcMarcaBanco.facturadoCredito;
    case 'bancosvarios':
      return FcMarcaBanco.bancosVarios;
    case 'reembolsos':
      return FcMarcaBanco.reembolsos;
    case 'otros':
      return FcMarcaBanco.otros;
  }

  // 2. Billeteras internacionales y cripto / BNPL
  if (todo.contains('zelle')) return FcMarcaBanco.zelle;
  if (todo.contains('binance') || todo.contains('usdt')) return FcMarcaBanco.binance;
  if (todo.contains('cashea')) return FcMarcaBanco.cashea;
  if (todo.contains('zinli')) return FcMarcaBanco.zinli;
  if (todo.contains('ubii') || todo.contains('ruvi')) return FcMarcaBanco.ubii;
  if (todo.contains('wally')) return FcMarcaBanco.wally;
  if (todo.contains('paypal')) return FcMarcaBanco.paypal;

  // 3. Bancos por nombre o código SUDEBAN de 4 dígitos
  if (todo.contains('banesco')) {
    if (todo.contains('panama') || todo.contains('intl') || moneda.toLowerCase() == 'usd' && fp == 'banesco_panama') {
      return FcMarcaBanco.banescoPanama;
    }
    return FcMarcaBanco.banesco;
  }
  if (prefijo4 == '0134') return FcMarcaBanco.banesco;

  if (RegExp(r'\bbdv\b').hasMatch(todo) || todo.contains('banco de venezuela') || prefijo4 == '0102') {
    return FcMarcaBanco.bdv;
  }
  if (todo.contains('mercantil') || prefijo4 == '0105') {
    return FcMarcaBanco.mercantil;
  }
  if (todo.contains('provincial') || todo.contains('bbva') || prefijo4 == '0108') {
    return FcMarcaBanco.provincial;
  }
  if (todo.contains('bancamiga') || prefijo4 == '0172') {
    return FcMarcaBanco.bancamiga;
  }
  if (RegExp(r'\bbnc\b').hasMatch(todo) || todo.contains('nacional de credito') || prefijo4 == '0191') {
    return FcMarcaBanco.bnc;
  }
  if (todo.contains('banplus') || prefijo4 == '0174') {
    return FcMarcaBanco.banplus;
  }
  if (todo.contains('bancaribe') || prefijo4 == '0114') {
    return FcMarcaBanco.bancaribe;
  }
  if (todo.contains('exterior') || prefijo4 == '0115') {
    return FcMarcaBanco.exterior;
  }
  if (RegExp(r'\bbvc\b').hasMatch(todo) || todo.contains('venezolano de credito') || prefijo4 == '0104') {
    return FcMarcaBanco.bvc;
  }
  if (todo.contains('plaza') || prefijo4 == '0138') {
    return FcMarcaBanco.plaza;
  }
  if (todo.contains('tesoro') || prefijo4 == '0163') {
    return FcMarcaBanco.tesoro;
  }
  if (todo.contains('bicentenario') || prefijo4 == '0175') {
    return FcMarcaBanco.bicentenario;
  }
  if (todo.contains('sofitasa') || prefijo4 == '0137') {
    return FcMarcaBanco.sofitasa;
  }
  if (todo.contains('activo') || prefijo4 == '0171') {
    return FcMarcaBanco.activo;
  }
  if (todo.contains('caroni') || prefijo4 == '0128') {
    return FcMarcaBanco.caroni;
  }
  if (todo.contains('bancrecer') || prefijo4 == '0168') {
    return FcMarcaBanco.bancrecer;
  }
  if (RegExp(r'\br4\b').hasMatch(todo) || todo.contains('mi banco') || prefijo4 == '0169') {
    return FcMarcaBanco.r4;
  }
  if (todo.contains('banfanb') || prefijo4 == '0177') {
    return FcMarcaBanco.banfanb;
  }

  // 4. Efectivo, formas de pago y canales especiales
  if (fp == 'divisas' ||
      todo.contains('\$ efectivo') ||
      todo.contains('dolar efectivo') ||
      (todo.contains('efectivo') && (todo.contains('\$') || todo.contains('usd') || moneda.toLowerCase() == 'usd'))) {
    return FcMarcaBanco.efectivoUsd;
  }
  if (fp == 'bs_efectivo' || todo.contains('bs efectivo') || todo.contains('efectivo')) {
    return FcMarcaBanco.efectivoBs;
  }
  if (fp == 'pago_movil' || todo.contains('pago movil')) {
    return FcMarcaBanco.pagoMovil;
  }
  if (fp == 'tarjeta_debito' || todo.contains('tarjeta') || todo.contains('punto')) {
    return FcMarcaBanco.puntoVenta;
  }
  if (fp == 'transferencia' || fp == 'transferencia_otros' || todo.contains('transferencia')) {
    return FcMarcaBanco.transferencia;
  }
  if (todo.contains('facturado') || todo.contains('credito') || todo.contains('factura')) {
    return FcMarcaBanco.facturadoCredito;
  }
  if (todo.contains('reembolso')) {
    return FcMarcaBanco.reembolsos;
  }
  if (todo.contains('bancos varios') || todo.contains('banco')) {
    return FcMarcaBanco.bancosVarios;
  }

  return FcMarcaBanco.otros;
}

/// Insignia vectorial estilo Rial / Ruvi para las 3 pestañas de grupo de moneda:
/// - `'usd'` -> Dólares (`$`)
/// - `'bs'` -> Bolívares (`Bs`)
/// - `'referencia'` -> Otros (`Otros · Período`)
class FcIconoGrupoMoneda extends StatelessWidget {
  const FcIconoGrupoMoneda({
    super.key,
    required this.grupo,
    this.size = 30,
    this.activo = false,
  });

  final String grupo;
  final double size;
  final bool activo;

  @override
  Widget build(BuildContext context) {
    final (c1, c2, semLabel) = switch (grupo) {
      'usd' => (const Color(0xFF10B981), const Color(0xFF047857), 'Dólares'),
      'bs' => (const Color(0xFF3B82F6), const Color(0xFF1D4ED8), 'Bolívares'),
      _ => (const Color(0xFF8B5CF6), const Color(0xFF6D28D9), 'Otros'),
    };

    return Semantics(
      label: semLabel,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c1, c2],
          ),
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.50),
            side: BorderSide(
              color: Colors.white.withValues(alpha: activo ? 0.34 : 0.20),
              width: 0.9,
            ),
          ),
          shadows: [
            BoxShadow(
              color: c2.withValues(alpha: activo ? 0.36 : 0.18),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: CustomPaint(
          painter: _PintorGrupoMoneda(grupo: grupo),
        ),
      ),
    );
  }
}

class _PintorGrupoMoneda extends CustomPainter {
  const _PintorGrupoMoneda({required this.grupo});

  final String grupo;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;

    if (grupo == 'usd') {
      // Aro sutil de moneda + símbolo '$' nítido estilo fintech
      final ring = Paint()
        ..color = Colors.white.withValues(alpha: 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.055;
      canvas.drawCircle(Offset(cx, cy), w * 0.34, ring);

      _pintarTextoCentrado(
        canvas,
        size,
        '\$',
        TextStyle(
          color: Colors.white,
          fontSize: w * 0.52,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      );
      return;
    }

    if (grupo == 'bs') {
      // Tres micro-estrellas en arco superior + monograma 'Bs' firme
      final dotPaint = Paint()..color = const Color(0xFFFDE047);
      final rDot = w * 0.036;
      canvas.drawCircle(Offset(cx - w * 0.13, h * 0.22), rDot * 0.88, dotPaint);
      canvas.drawCircle(Offset(cx, h * 0.185), rDot, dotPaint);
      canvas.drawCircle(Offset(cx + w * 0.13, h * 0.22), rDot * 0.88, dotPaint);

      _pintarTextoCentrado(
        canvas,
        size,
        'Bs',
        TextStyle(
          color: Colors.white,
          fontSize: w * 0.39,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.5,
          height: 1.0,
        ),
        dyOffset: h * 0.055,
      );
      return;
    }

    // 'referencia' / Otros: Bento 2x2 con rombo superior derecho (estilo Rial / Wallet)
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final paintSoft = Paint()
      ..color = Colors.white.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;

    final g = w * 0.165;
    final gap = w * 0.045;
    final r = Radius.circular(w * 0.055);

    // Top-left
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(cx - gap - g, cy - gap - g, g, g), r),
      paint,
    );
    // Bottom-left
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(cx - gap - g, cy + gap, g, g), r),
      paintSoft,
    );
    // Bottom-right
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(cx + gap, cy + gap, g, g), r),
      paint,
    );
    // Top-right: rombo girado (destello fintech)
    canvas.save();
    canvas.translate(cx + gap + g / 2, cy - gap - g / 2);
    canvas.rotate(math.pi / 4);
    final rg = g * 0.82;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: rg, height: rg),
        Radius.circular(w * 0.045),
      ),
      Paint()..color = const Color(0xFFDDD6FE),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PintorGrupoMoneda oldDelegate) => oldDelegate.grupo != grupo;
}

/// Icono vectorial de marca bancaria / billetera estilo Rial y Ruvi (squircle continuo iOS).
class FcIconoBanco extends StatelessWidget {
  const FcIconoBanco({
    super.key,
    required this.marca,
    this.size = 34,
    this.activo = false,
  });

  factory FcIconoBanco.deCanal(
    Map<String, dynamic> canal, {
    Key? key,
    double size = 34,
    bool activo = false,
  }) {
    return FcIconoBanco(
      key: key,
      marca: fcResolverMarcaBanco(
        slug: txt(canal, 'slug'),
        nombre: txt(canal, 'nombre'),
        moneda: txt(canal, 'moneda'),
      ),
      size: size,
      activo: activo,
    );
  }

  factory FcIconoBanco.deNombre(
    String nombre, {
    Key? key,
    String slug = '',
    String formaPago = '',
    String moneda = '',
    double size = 24,
    bool activo = false,
  }) {
    return FcIconoBanco(
      key: key,
      marca: fcResolverMarcaBanco(
        slug: slug,
        nombre: nombre,
        formaPago: formaPago,
        moneda: moneda,
      ),
      size: size,
      activo: activo,
    );
  }

  factory FcIconoBanco.deFormaPago(
    Map<String, dynamic> forma, {
    Key? key,
    double size = 24,
  }) {
    return FcIconoBanco(
      key: key,
      marca: fcResolverMarcaBanco(
        formaPago: txt(forma, 'clave'),
        nombre: txt(forma, 'label'),
        moneda: txt(forma, 'moneda'),
      ),
      size: size,
    );
  }

  factory FcIconoBanco.deCuenta(
    Map<String, dynamic> cuenta, {
    Key? key,
    double size = 24,
  }) {
    return FcIconoBanco(
      key: key,
      marca: fcResolverMarcaBanco(
        nombre: txt(cuenta, 'nombre'),
        numeroCuenta: aTexto(cuenta['numero']),
      ),
      size: size,
    );
  }

  final FcMarcaBanco marca;
  final double size;
  final bool activo;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final cfg = _paletaDeMarca(marca);
    final esAmarilloClaro = marca == FcMarcaBanco.cashea;
    final esOscuroPropio = marca == FcMarcaBanco.binance;

    final Color colorBorde;
    if (activo) {
      colorBorde = Colors.white.withValues(alpha: 0.34);
    } else if (esAmarilloClaro) {
      colorBorde = const Color(0x26000000);
    } else if (esOscuroPropio && p.oscuro) {
      colorBorde = const Color(0x59F3BA2F);
    } else {
      colorBorde = Colors.white.withValues(alpha: 0.20);
    }

    Widget badge = Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: cfg.diagonal ? Alignment.topLeft : Alignment.topCenter,
          end: cfg.diagonal ? Alignment.bottomRight : Alignment.bottomCenter,
          colors: [cfg.c1, cfg.c2],
        ),
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(size * 0.50),
          side: BorderSide(color: colorBorde, width: size >= 26 ? 0.9 : 0.65),
        ),
        shadows: size >= 28
            ? [
                BoxShadow(
                  color: (esAmarilloClaro ? const Color(0xFFD97706) : cfg.c2)
                      .withValues(alpha: activo ? 0.32 : (p.oscuro ? 0.28 : 0.16)),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _PintorMarcaBanco(marca: marca),
      ),
    );

    // Sub-insignia internacional '$' para diferenciar al instante Banesco Panamá de Banesco Vzla
    if (marca == FcMarcaBanco.banescoPanama && size >= 22) {
      final sub = (size * 0.40).clamp(10.0, 15.0);
      badge = SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            badge,
            Positioned(
              right: -1.5,
              bottom: -1.5,
              child: Container(
                width: sub,
                height: sub,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF003893),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: activo ? const Color(0xFF111827) : p.card,
                    width: 1.3,
                  ),
                ),
                child: Text(
                  '\$',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: sub * 0.60,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ExcludeSemantics(child: badge);
  }
}

({Color c1, Color c2, bool diagonal}) _paletaDeMarca(FcMarcaBanco m) {
  return switch (m) {
    FcMarcaBanco.efectivoUsd => (c1: const Color(0xFF10B981), c2: const Color(0xFF059669), diagonal: true),
    FcMarcaBanco.efectivoBs => (c1: const Color(0xFF0EA5E9), c2: const Color(0xFF0369A1), diagonal: true),
    FcMarcaBanco.zelle => (c1: const Color(0xFF7D2AE8), c2: const Color(0xFF5B12B8), diagonal: true),
    FcMarcaBanco.binance => (c1: const Color(0xFF23262F), c2: const Color(0xFF14161B), diagonal: true),
    FcMarcaBanco.banesco || FcMarcaBanco.banescoPanama => (
        c1: const Color(0xFF008F60),
        c2: const Color(0xFF006341),
        diagonal: true
      ),
    FcMarcaBanco.bdv => (c1: const Color(0xFFE10634), c2: const Color(0xFFA80024), diagonal: true),
    FcMarcaBanco.mercantil => (c1: const Color(0xFF005EB8), c2: const Color(0xFF003B75), diagonal: true),
    FcMarcaBanco.provincial => (c1: const Color(0xFF0D3268), c2: const Color(0xFF072146), diagonal: true),
    FcMarcaBanco.bancamiga => (c1: const Color(0xFF00A648), c2: const Color(0xFF0055A5), diagonal: true),
    FcMarcaBanco.bnc => (c1: const Color(0xFF0047BA), c2: const Color(0xFF002A73), diagonal: true),
    FcMarcaBanco.banplus => (c1: const Color(0xFF65B841), c2: const Color(0xFF2F7A32), diagonal: true),
    FcMarcaBanco.bancaribe => (c1: const Color(0xFF00ACC1), c2: const Color(0xFF007685), diagonal: true),
    FcMarcaBanco.exterior => (c1: const Color(0xFF0062B8), c2: const Color(0xFF003F7A), diagonal: true),
    FcMarcaBanco.bvc => (c1: const Color(0xFF11643F), c2: const Color(0xFF0A4229), diagonal: true),
    FcMarcaBanco.plaza => (c1: const Color(0xFF008B87), c2: const Color(0xFF005C59), diagonal: true),
    FcMarcaBanco.tesoro => (c1: const Color(0xFF1E40AF), c2: const Color(0xFFB91C1C), diagonal: true),
    FcMarcaBanco.bicentenario => (c1: const Color(0xFF1D4ED8), c2: const Color(0xFF991B1B), diagonal: true),
    FcMarcaBanco.sofitasa => (c1: const Color(0xFF047857), c2: const Color(0xFF064E3B), diagonal: true),
    FcMarcaBanco.activo => (c1: const Color(0xFFE11D48), c2: const Color(0xFF9F1239), diagonal: true),
    FcMarcaBanco.caroni => (c1: const Color(0xFFD97706), c2: const Color(0xFF92400E), diagonal: true),
    FcMarcaBanco.bancrecer => (c1: const Color(0xFFEA580C), c2: const Color(0xFF1E3A8A), diagonal: true),
    FcMarcaBanco.r4 => (c1: const Color(0xFF4F46E5), c2: const Color(0xFF312E81), diagonal: true),
    FcMarcaBanco.banfanb => (c1: const Color(0xFF3F6212), c2: const Color(0xFF1A2E05), diagonal: true),
    FcMarcaBanco.cashea => (c1: const Color(0xFFFFEA00), c2: const Color(0xFFFACC15), diagonal: false),
    FcMarcaBanco.zinli => (c1: const Color(0xFF7C3AED), c2: const Color(0xFF0D9488), diagonal: true),
    FcMarcaBanco.ubii => (c1: const Color(0xFF00B4D8), c2: const Color(0xFF0077B6), diagonal: true),
    FcMarcaBanco.wally => (c1: const Color(0xFFFF5A5F), c2: const Color(0xFF7E22CE), diagonal: true),
    FcMarcaBanco.paypal => (c1: const Color(0xFF0079C1), c2: const Color(0xFF003087), diagonal: true),
    FcMarcaBanco.pagoMovil => (c1: const Color(0xFF06B6D4), c2: const Color(0xFF0284C7), diagonal: true),
    FcMarcaBanco.transferencia => (c1: const Color(0xFF3B82F6), c2: const Color(0xFF1E40AF), diagonal: true),
    FcMarcaBanco.puntoVenta => (c1: const Color(0xFF14B8A6), c2: const Color(0xFF0F766E), diagonal: true),
    FcMarcaBanco.facturadoCredito => (c1: const Color(0xFF6366F1), c2: const Color(0xFF4338CA), diagonal: true),
    FcMarcaBanco.bancosVarios => (c1: const Color(0xFF475569), c2: const Color(0xFF1E293B), diagonal: true),
    FcMarcaBanco.reembolsos => (c1: const Color(0xFFF97316), c2: const Color(0xFFC2410C), diagonal: true),
    FcMarcaBanco.otros => (c1: const Color(0xFF8B5CF6), c2: const Color(0xFF5B21B6), diagonal: true),
  };
}

class _PintorMarcaBanco extends CustomPainter {
  const _PintorMarcaBanco({required this.marca});

  final FcMarcaBanco marca;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;

    switch (marca) {
      case FcMarcaBanco.zelle:
        _pintarZelle(canvas, w, h, cx);
      case FcMarcaBanco.binance:
        _pintarBinance(canvas, w, h, cx, cy);
      case FcMarcaBanco.banesco || FcMarcaBanco.banescoPanama:
        _pintarBanesco(canvas, size, w, h);
      case FcMarcaBanco.bdv:
        _pintarBdv(canvas, w, h, cx);
      case FcMarcaBanco.cashea:
        _pintarCashea(canvas, w, h, cx, cy);
      case FcMarcaBanco.efectivoUsd:
        _pintarBillete(canvas, size, w, h, '\$');
      case FcMarcaBanco.efectivoBs:
        _pintarBillete(canvas, size, w, h, 'Bs');
      case FcMarcaBanco.mercantil:
        _pintarMercantil(canvas, size, w, h);
      case FcMarcaBanco.provincial:
        _pintarProvincial(canvas, size, w, h);
      case FcMarcaBanco.bancamiga:
        _pintarBancamiga(canvas, size, w, h);
      case FcMarcaBanco.bnc:
        _pintarBnc(canvas, size, w, h);
      case FcMarcaBanco.banplus:
        _pintarMonograma(canvas, size, 'B+', factor: 0.44);
      case FcMarcaBanco.bancaribe:
        _pintarMonograma(canvas, size, 'BC', factor: 0.40);
      case FcMarcaBanco.exterior:
        _pintarMonograma(canvas, size, 'EX', factor: 0.40);
      case FcMarcaBanco.bvc:
        _pintarMonograma(canvas, size, 'BVC', factor: 0.31);
      case FcMarcaBanco.plaza:
        _pintarMonograma(canvas, size, 'BP', factor: 0.40);
      case FcMarcaBanco.tesoro:
        _pintarMonograma(canvas, size, 'BT', factor: 0.40);
      case FcMarcaBanco.bicentenario:
        _pintarMonograma(canvas, size, 'BIC', factor: 0.31);
      case FcMarcaBanco.sofitasa:
        _pintarMonograma(canvas, size, 'SOF', factor: 0.31);
      case FcMarcaBanco.activo:
        _pintarMonograma(canvas, size, 'BA', factor: 0.40);
      case FcMarcaBanco.caroni:
        _pintarMonograma(canvas, size, 'CAR', factor: 0.30);
      case FcMarcaBanco.bancrecer:
        _pintarMonograma(canvas, size, 'BCR', factor: 0.30);
      case FcMarcaBanco.r4:
        _pintarMonograma(canvas, size, 'R4', factor: 0.42);
      case FcMarcaBanco.banfanb:
        _pintarMonograma(canvas, size, 'BF', factor: 0.40);
      case FcMarcaBanco.zinli:
        _pintarMonograma(canvas, size, 'Z', factor: 0.52);
      case FcMarcaBanco.ubii:
        _pintarMonograma(canvas, size, 'U', factor: 0.52);
      case FcMarcaBanco.wally:
        _pintarMonograma(canvas, size, 'W', factor: 0.48);
      case FcMarcaBanco.paypal:
        _pintarMonograma(canvas, size, 'P', factor: 0.52);
      case FcMarcaBanco.pagoMovil:
        _pintarIconoMaterial(canvas, size, Icons.send_to_mobile_rounded);
      case FcMarcaBanco.transferencia:
        _pintarIconoMaterial(canvas, size, Icons.swap_horiz_rounded);
      case FcMarcaBanco.puntoVenta:
        _pintarIconoMaterial(canvas, size, Icons.credit_card_rounded);
      case FcMarcaBanco.facturadoCredito:
        _pintarIconoMaterial(canvas, size, Icons.receipt_long_rounded);
      case FcMarcaBanco.bancosVarios:
        _pintarIconoMaterial(canvas, size, Icons.account_balance_rounded);
      case FcMarcaBanco.reembolsos:
        _pintarIconoMaterial(canvas, size, Icons.replay_rounded);
      case FcMarcaBanco.otros:
        _pintarIconoMaterial(canvas, size, Icons.widgets_rounded);
    }
  }

  /// Marca vectorial de Zelle: 'Z' geométrica blanca con barra vertical superior e inferior.
  void _pintarZelle(Canvas canvas, double w, double h, double cx) {
    final stroke = w * 0.115;
    final pZ = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final left = w * 0.29;
    final right = w * 0.71;
    final top = h * 0.29;
    final bot = h * 0.71;

    // Trazo Z
    final path = Path()
      ..moveTo(left, top)
      ..lineTo(right, top)
      ..lineTo(left, bot)
      ..lineTo(right, bot);
    canvas.drawPath(path, pZ);

    // Barras verticales icónicas arriba y abajo del centro de la Z
    final pBar = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.92
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx, h * 0.16), Offset(cx, top), pBar);
    canvas.drawLine(Offset(cx, bot), Offset(cx, h * 0.84), pBar);
  }

  /// Marca vectorial de Binance: 5 elementos rómbicos en dorado oficial `#F3BA2F`.
  void _pintarBinance(Canvas canvas, double w, double h, double cx, double cy) {
    const gold = Color(0xFFF3BA2F);
    final fill = Paint()
      ..color = gold
      ..style = PaintingStyle.fill;
    final chev = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.105
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.miter;

    final arm = w * 0.19;
    // Chevron superior
    final topPath = Path()
      ..moveTo(cx - arm, cy - w * 0.08)
      ..lineTo(cx, cy - w * 0.27)
      ..lineTo(cx + arm, cy - w * 0.08);
    canvas.drawPath(topPath, chev);

    // Chevron inferior
    final botPath = Path()
      ..moveTo(cx - arm, cy + w * 0.08)
      ..lineTo(cx, cy + w * 0.27)
      ..lineTo(cx + arm, cy + w * 0.08);
    canvas.drawPath(botPath, chev);

    void drawDiamond(double x, double y, double r) {
      final d = Path()
        ..moveTo(x, y - r)
        ..lineTo(x + r, y)
        ..lineTo(x, y + r)
        ..lineTo(x - r, y)
        ..close();
      canvas.drawPath(d, fill);
    }

    // Rombo central + dos laterales
    drawDiamond(cx, cy, w * 0.085);
    drawDiamond(cx - w * 0.275, cy, w * 0.068);
    drawDiamond(cx + w * 0.275, cy, w * 0.068);
  }

  /// Marca vectorial de Banesco: 'B' firme + doble arco dinámico superior con punto coral característico.
  void _pintarBanesco(Canvas canvas, Size size, double w, double h) {
    final arcWhite = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.068
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(w * 0.22, h * 0.16, w * 0.56, h * 0.34),
      math.pi * 1.08,
      math.pi * 0.72,
      false,
      arcWhite,
    );

    // Punto rojo/coral característico de Banesco arriba a la derecha
    canvas.drawCircle(
      Offset(w * 0.74, h * 0.25),
      w * 0.072,
      Paint()..color = const Color(0xFFFF3B4E),
    );

    _pintarTextoCentrado(
      canvas,
      size,
      'B',
      TextStyle(
        color: Colors.white,
        fontSize: w * 0.50,
        fontWeight: FontWeight.w900,
        height: 1.0,
      ),
      dyOffset: h * 0.08,
    );
  }

  /// Marca vectorial de BDV (Banco de Venezuela): franja azul real inferior + emblema 'V' en cinta blanca.
  void _pintarBdv(Canvas canvas, double w, double h, double cx) {
    // Franja diagonal azul BDV en la esquina inferior derecha
    final blueWing = Path()
      ..moveTo(w * 0.38, h)
      ..lineTo(w, h * 0.38)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(blueWing, Paint()..color = const Color(0xFF0033A0));

    // Emblema 'V' geométrico blanco estilo app BDV
    final vPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.125
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final vPath = Path()
      ..moveTo(w * 0.27, h * 0.29)
      ..lineTo(cx, h * 0.72)
      ..lineTo(w * 0.73, h * 0.29);
    canvas.drawPath(vPath, vPaint);
  }

  /// Marca vectorial de Cashea: 'C' geométrica negra gruesa sobre amarillo Cashea.
  void _pintarCashea(Canvas canvas, double w, double h, double cx, double cy) {
    final cPaint = Paint()
      ..color = const Color(0xFF111111)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.145
      ..strokeCap = StrokeCap.round;
    final r = w * 0.245;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx + w * 0.02, cy), radius: r),
      math.pi * 0.24,
      math.pi * 1.52,
      false,
      cPaint,
    );
  }

  /// Billete estilizado para `$ efectivo` y `Bs efectivo`.
  void _pintarBillete(Canvas canvas, Size size, double w, double h, String simbolo) {
    final frameRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.15, h * 0.24, w * 0.70, h * 0.52),
      Radius.circular(w * 0.10),
    );
    canvas.drawRRect(
      frameRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.20)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      frameRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.88)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.055,
    );

    _pintarTextoCentrado(
      canvas,
      size,
      simbolo,
      TextStyle(
        color: Colors.white,
        fontSize: simbolo.length == 1 ? w * 0.36 : w * 0.28,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.4,
        height: 1.0,
      ),
    );
  }

  /// Mercantil: 'M' blanca con arco naranja Mercantil.
  void _pintarMercantil(Canvas canvas, Size size, double w, double h) {
    final arcOrange = Paint()
      ..color = const Color(0xFFF37021)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromLTWH(w * 0.18, h * 0.16, w * 0.64, h * 0.68),
      -math.pi * 0.82,
      math.pi * 0.75,
      false,
      arcOrange,
    );
    _pintarMonograma(canvas, size, 'M', factor: 0.46, dyOffset: h * 0.03);
  }

  /// BBVA Provincial: 'BBVA' nítido con acento aguamarina superior.
  void _pintarProvincial(Canvas canvas, Size size, double w, double h) {
    final accent = Paint()
      ..color = const Color(0xFF2DCCCD)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.065
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(w * 0.24, h * 0.25), Offset(w * 0.76, h * 0.25), accent);
    _pintarMonograma(canvas, size, 'BBVA', factor: 0.255, dyOffset: h * 0.05);
  }

  /// Bancamiga: 'B' moderna con destello verde lima superior derecho.
  void _pintarBancamiga(Canvas canvas, Size size, double w, double h) {
    canvas.drawCircle(
      Offset(w * 0.74, h * 0.26),
      w * 0.065,
      Paint()..color = const Color(0xFF84CC16),
    );
    _pintarMonograma(canvas, size, 'B', factor: 0.50, dyOffset: h * 0.02);
  }

  /// BNC: franjas verde y naranja superiores + monograma 'BNC'.
  void _pintarBnc(Canvas canvas, Size size, double w, double h) {
    final sw = w * 0.07;
    canvas.drawLine(
      Offset(w * 0.24, h * 0.24),
      Offset(w * 0.48, h * 0.24),
      Paint()
        ..color = const Color(0xFF10B981)
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(w * 0.56, h * 0.24),
      Offset(w * 0.76, h * 0.24),
      Paint()
        ..color = const Color(0xFFF97316)
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round,
    );
    _pintarMonograma(canvas, size, 'BNC', factor: 0.30, dyOffset: h * 0.06);
  }

  void _pintarMonograma(
    Canvas canvas,
    Size size,
    String texto, {
    double factor = 0.42,
    double dyOffset = 0,
  }) {
    _pintarTextoCentrado(
      canvas,
      size,
      texto,
      TextStyle(
        color: Colors.white,
        fontSize: size.width * factor,
        fontWeight: FontWeight.w900,
        letterSpacing: texto.length >= 3 ? -0.6 : -0.3,
        height: 1.0,
      ),
      dyOffset: dyOffset,
    );
  }

  void _pintarIconoMaterial(Canvas canvas, Size size, IconData icon) {
    _pintarTextoCentrado(
      canvas,
      size,
      String.fromCharCode(icon.codePoint),
      TextStyle(
        color: Colors.white,
        fontSize: size.width * 0.54,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        height: 1.0,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _PintorMarcaBanco oldDelegate) => oldDelegate.marca != marca;
}

void _pintarTextoCentrado(
  Canvas canvas,
  Size size,
  String texto,
  TextStyle style, {
  double dyOffset = 0,
}) {
  final tp = TextPainter(
    text: TextSpan(text: texto, style: style),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout();
  final pos = Offset(
    (size.width - tp.width) / 2,
    (size.height - tp.height) / 2 + dyOffset,
  );
  tp.paint(canvas, pos);
}
