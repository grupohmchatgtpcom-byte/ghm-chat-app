import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../modelos/fichas.dart' show cantidad, usd;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import 'cobros_offline.dart';
import 'pdf_catalogo_offline.dart';
import 'pos_offline.dart';

/// Generador nativo de comprobantes PDF 1.4 en Dart puro (sin paquetes externos ni conexión a internet)
/// para Pedidos, Cotizaciones, Solicitudes (`PedidoPendiente`) y Recibos de Cobro (`CobroPendiente`)
/// creados sin señal.
class PdfComprobanteOffline {
  PdfComprobanteOffline._();

  static const double _anchoA4 = 595.28;
  static const double _altoA4 = 841.89;
  static const double _margen = 32.0;

  /// Genera los bytes de un PDF A4 válido con el detalle de un [PedidoPendiente] (cotización, pedido o solicitud).
  static Uint8List generarDePedido(PedidoPendiente p) {
    final lineas = _lineasDePedido(p);
    const maxPrimera = 15;
    const maxSiguiente = 21;
    final paginas = <List<int>>[];
    if (lineas.isEmpty) {
      paginas.add(const []);
    } else {
      final n1 = min(maxPrimera, lineas.length);
      paginas.add([for (var i = 0; i < n1; i++) i]);
      var cur = n1;
      while (cur < lineas.length) {
        final fin = min(cur + maxSiguiente, lineas.length);
        paginas.add([for (var i = cur; i < fin; i++) i]);
        cur = fin;
      }
    }

    final folioTmp = _folioCorto(p.claveEnvio, prefijo: p.tipo == 'cotizacion' ? 'COT' : 'PED');
    final fechaTxt = p.creadoEn.trim().isEmpty ? _fechaActualCorta() : p.creadoEn.trim();
    final clienteTxt = p.clienteNombre.trim().isEmpty ? 'Cliente #${p.clienteId}' : p.clienteNombre.trim();
    final almacenTxt = p.ubicacionNombre.trim().isEmpty ? 'Almacén #${p.ubicacionId}' : p.ubicacionNombre.trim();
    final dias = aInt(p.payload['dias']);
    final condTxt = '${p.condicion.toUpperCase()}${dias > 0 ? ' ($dias días)' : ''}';
    final monedaTxt = switch (p.moneda) {
      'bcv' => 'Bolívares (Tasa BCV)',
      'mixta' => 'Pago múltiple (Divisa + BCV)',
      _ => 'Divisa (USD)',
    };
    final notaTxt = aTexto(p.payload['nota']).trim();
    final descGeneral = aNum(p.payload['descuento_pct']) > 0
        ? aNum(p.payload['descuento_pct'])
        : aNum(p.payload['desc_1_pct']);
    final esMaterial = p.tipo == 'pop' || p.tipo == 'comodato';

    final streams = <String>[];
    final totalPag = paginas.length;

    for (var pIdx = 0; pIdx < totalPag; pIdx++) {
      final b = StringBuffer();
      final w = _anchoA4 - (_margen * 2);
      var y = _altoA4 - _margen;

      if (pIdx == 0) {
        // Cabecera principal azul corporativo
        const cabH = 66.0;
        b.writeln('0.07 0.22 0.50 rg');
        b.writeln('$_margen ${y - cabH} $w $cabH re f');
        b.writeln('1 1 1 rg');
        _texto(b, '/F2', 14.5, _margen + 14, y - 24, 'GRUPO HM VENEZUELA  ·  ${p.etiquetaTipo.toUpperCase()}');
        b.writeln('0.85 0.92 1 rg');
        _texto(b, '/F1', 9.0, _margen + 14, y - 42, 'Ref. temporal: $folioTmp   ·   Fecha: $fechaTxt');
        _texto(b, '/F2', 8.5, _margen + 14, y - 56, 'COMPROBANTE PROVISIONAL GENERADO SIN CONEXIÓN (PENDIENTE DE SINCRONIZAR)');
        y -= cabH + 12;

        // Ficha del cliente y negociación
        final altoFicha = notaTxt.isEmpty ? 64.0 : 80.0;
        b.writeln('0.97 0.98 0.995 rg');
        b.writeln('0.83 0.87 0.92 RG 0.7 w');
        b.writeln('$_margen ${y - altoFicha} $w $altoFicha re B');

        b.writeln('0.08 0.11 0.16 rg');
        _texto(b, '/F2', 10.0, _margen + 12, y - 18, _recortar('Cliente: $clienteTxt', 78));
        b.writeln('0.28 0.34 0.42 rg');
        _texto(b, '/F1', 9.0, _margen + 12, y - 34, _recortar('Sede / Almacén: $almacenTxt', 78));
        _texto(b, '/F1', 9.0, _margen + 12, y - 49, _recortar('Condición: $condTxt   ·   Moneda: $monedaTxt', 82));
        if (notaTxt.isNotEmpty) {
          b.writeln('0.36 0.40 0.48 rg');
          _texto(b, '/F1', 8.5, _margen + 12, y - 65, _recortar('Observación: $notaTxt', 88));
        }
        y -= altoFicha + 12;
      } else {
        const cabH = 34.0;
        b.writeln('0.07 0.22 0.50 rg');
        b.writeln('$_margen ${y - cabH} $w $cabH re f');
        b.writeln('1 1 1 rg');
        _texto(b, '/F2', 10.5, _margen + 12, y - 21, _recortar('${p.etiquetaTipo} ($folioTmp) · $clienteTxt', 68));
        _texto(b, '/F1', 8.5, _anchoA4 - _margen - 74, y - 21, 'Pág. ${pIdx + 1}/$totalPag');
        y -= cabH + 12;
      }

      // Encabezado de tabla
      const thH = 22.0;
      b.writeln('0.91 0.94 0.98 rg');
      b.writeln('$_margen ${y - thH} $w $thH re f');
      b.writeln('0.12 0.20 0.34 rg');
      _texto(b, '/F2', 8.5, _margen + 8, y - 14.5, '#');
      _texto(b, '/F2', 8.5, _margen + 28, y - 14.5, 'DESCRIPCIÓN / SKU');
      _texto(b, '/F2', 8.5, _anchoA4 - _margen - 196, y - 14.5, 'CANT.');
      _texto(b, '/F2', 8.5, _anchoA4 - _margen - 142, y - 14.5, esMaterial ? 'COSTO REF.' : 'P. UNIT.');
      _texto(b, '/F2', 8.5, _anchoA4 - _margen - 68, y - 14.5, 'SUBTOTAL');
      y -= thH;

      const filaH = 24.0;
      final idxs = paginas[pIdx];
      if (idxs.isEmpty) {
        b.writeln('0.40 0.45 0.52 rg');
        _texto(b, '/F1', 9.5, _margen + 12, y - 20, 'Sin líneas detalladas registradas.');
        y -= 32;
      } else {
        for (var r = 0; r < idxs.length; r++) {
          final i = idxs[r];
          final lin = lineas[i];
          final bottom = y - filaH;
          if (r.isOdd) {
            b.writeln('0.985 0.99 0.998 rg');
            b.writeln('$_margen $bottom $w $filaH re f');
          }
          b.writeln('0.90 0.92 0.95 RG 0.4 w');
          b.writeln('$_margen $bottom m ${_margen + w} $bottom l S');

          final desc = [
            lin.nombre,
            if (lin.sku.isNotEmpty) '(${lin.sku})',
          ].join(' ');
          final dtoSuf = lin.dtoPct > 0 ? ' (-${cantidad(lin.dtoPct)}%)' : '';

          b.writeln('0.10 0.14 0.20 rg');
          _texto(b, '/F1', 8.5, _margen + 8, bottom + 8, '${i + 1}');
          _texto(b, '/F2', 8.5, _margen + 28, bottom + 8, _recortar('$desc$dtoSuf', 52));
          _texto(b, '/F1', 8.5, _anchoA4 - _margen - 196, bottom + 8, _recortar('${cantidad(lin.cantidad)} ${lin.unidad}'.trim(), 12));
          _texto(b, '/F1', 8.5, _anchoA4 - _margen - 142, bottom + 8, usd(lin.precioUnit));
          _texto(b, '/F2', 8.5, _anchoA4 - _margen - 68, bottom + 8, esMaterial ? usd(0) : usd(lin.subtotal));
          y = bottom;
        }
      }

      // Totales en la última página
      if (pIdx == totalPag - 1) {
        y -= 12;
        const totH = 56.0;
        final totW = 230.0;
        final totX = _anchoA4 - _margen - totW;
        b.writeln('0.96 0.98 1 rg');
        b.writeln('0.76 0.84 0.95 RG 0.8 w');
        b.writeln('$totX ${y - totH} $totW $totH re B');

        b.writeln('0.24 0.30 0.40 rg');
        _texto(b, '/F1', 8.8, totX + 12, y - 16, 'Unidades totales: ${cantidad(p.unidades)}');
        if (descGeneral > 0 && !esMaterial) {
          _texto(b, '/F1', 8.5, totX + 12, y - 29, 'Descuento aplicado: ${cantidad(descGeneral)} %');
        } else if (esMaterial && p.costoEstimado > 0) {
          _texto(b, '/F1', 8.5, totX + 12, y - 29, 'Costo interno ref.: ${usd(p.costoEstimado)}');
        }
        b.writeln('0.07 0.22 0.50 rg');
        final totalMostrar = esMaterial ? 0.0 : p.totalEstimado;
        _texto(b, '/F2', 11.5, totX + 12, y - 46, 'TOTAL ESTIMADO: ${usd(totalMostrar)}');
      }

      // Pie de página
      b.writeln('0.45 0.50 0.58 rg');
      _texto(
        b,
        '/F1',
        7.8,
        _margen,
        22,
        'Comprobante provisional emitido sin señal desde GHM App. Sujeto a validación final de inventario y precios al sincronizar.',
      );
      _texto(b, '/F1', 8.0, _anchoA4 - _margen - 66, 10, 'Página ${pIdx + 1} de $totalPag');
      streams.add(b.toString());
    }

    return _ensamblarPdf(streams);
  }

  /// Genera los bytes de un PDF A4 válido con el recibo provisional de un [CobroPendiente].
  static Uint8List generarDeCobro(CobroPendiente c) {
    final facturas = _facturasDeCobro(c);
    final folioTmp = _folioCorto(c.claveUuid, prefijo: 'COB');
    final clienteTxt = c.clienteNombre.trim().isNotEmpty
        ? c.clienteNombre.trim()
        : (c.clientes.isNotEmpty ? c.clientes.map((x) => x.nombre).join(', ') : 'Cliente');
    final metodoTxt = _etiquetaMetodoCobro(c);
    final banco = aTexto(c.campos['banco']).trim();
    final ref = aTexto(c.campos['ref']).trim();
    final tasa = aNum(c.campos['tasa']);
    final tasaTipo = aTexto(c.campos['tasa_tipo']).trim().toUpperCase();
    final esDesglose = tasaTipo == 'DESGLOSE';
    final desgloseUsdtBs = aNum(c.campos['desglose_usdt_bs']);
    final desgloseBcvBs = aNum(c.campos['desglose_bcv_bs']);
    final desgloseUsdtUsd = facturas.fold<double>(0, (a, f) => a + f.usdt);
    final desgloseBcvUsd = facturas.fold<double>(0, (a, f) => a + f.bcv);
    final montoOrig = aNum(c.campos['monto']);
    final ivaUsd = aNum(c.campos['iva']);
    final nota = aTexto(c.campos['nota']).trim();

    final b = StringBuffer();
    final w = _anchoA4 - (_margen * 2);
    var y = _altoA4 - _margen;

    // Cabecera verde esmeralda corporativa
    const cabH = 68.0;
    b.writeln('0.04 0.42 0.27 rg');
    b.writeln('$_margen ${y - cabH} $w $cabH re f');
    b.writeln('1 1 1 rg');
    _texto(b, '/F2', 14.5, _margen + 14, y - 24, 'GRUPO HM VENEZUELA  ·  RECIBO PROVISIONAL DE COBRO');
    b.writeln('0.86 0.98 0.91 rg');
    _texto(b, '/F1', 9.0, _margen + 14, y - 42, 'Ref. temporal: $folioTmp   ·   Fecha del pago: ${c.fecha.isEmpty ? _fechaActualCorta() : c.fecha}');
    _texto(b, '/F2', 8.5, _margen + 14, y - 56, 'REGISTRADO SIN CONEXIÓN  ·  SUJETO A VERIFICACIÓN POR COBRANZA');
    y -= cabH + 14;

    // Datos del cliente y medio de pago
    final tramosDesg = <String>[
      if (desgloseUsdtBs > 0.005)
        'Tramo Divisa: Bs ${formatoMonto(desgloseUsdtBs)}${desgloseUsdtUsd > 0.004 ? ' (${usd(desgloseUsdtUsd)})' : ''}',
      if (desgloseBcvBs > 0.005)
        'Tramo BCV: Bs ${formatoMonto(desgloseBcvBs)}${desgloseBcvUsd > 0.004 ? ' (${usd(desgloseBcvUsd)})' : ''}',
    ];
    final lineasFicha = <String>[
      'Método de pago: $metodoTxt',
      if (banco.isNotEmpty || ref.isNotEmpty)
        [
          if (banco.isNotEmpty) 'Banco: $banco',
          if (ref.isNotEmpty) 'Referencia: $ref',
        ].join('   ·   '),
      if (esDesglose && montoOrig > 0) ...[
        'Monto en Bs: Bs ${formatoMonto(montoOrig)}   ·   Desglose BCV + USDT',
        if (tramosDesg.isNotEmpty) tramosDesg.join('   ·   '),
      ] else if (tasa > 0 && montoOrig > 0)
        'Monto en Bs: Bs ${formatoMonto(montoOrig)}   ·   Tasa ${tasaTipo.isEmpty ? 'BCV' : tasaTipo}: ${formatoMonto(tasa)}',
      'Comprobantes resguardados: ${c.fotosLocales.length} archivo(s)',
      if (nota.isNotEmpty) 'Nota: $nota',
    ];

    final altoFicha = 30.0 + (lineasFicha.length * 15.0);
    b.writeln('0.97 0.99 0.98 rg');
    b.writeln('0.80 0.89 0.84 RG 0.7 w');
    b.writeln('$_margen ${y - altoFicha} $w $altoFicha re B');

    b.writeln('0.08 0.14 0.11 rg');
    _texto(b, '/F2', 10.5, _margen + 12, y - 19, _recortar('Cliente(s): $clienteTxt', 78));
    b.writeln('0.22 0.30 0.26 rg');
    var fy = y - 36;
    for (final lf in lineasFicha) {
      _texto(b, '/F1', 9.0, _margen + 12, fy, _recortar(lf, 86));
      fy -= 15.0;
    }
    y -= altoFicha + 14;

    // Tabla de facturas abonadas
    const thH = 22.0;
    b.writeln('0.90 0.96 0.93 rg');
    b.writeln('$_margen ${y - thH} $w $thH re f');
    b.writeln('0.06 0.32 0.20 rg');
    _texto(b, '/F2', 8.5, _margen + 10, y - 14.5, '#');
    _texto(b, '/F2', 8.5, _margen + 36, y - 14.5, 'FACTURA / DOCUMENTO ABONADO');
    _texto(b, '/F2', 8.5, _anchoA4 - _margen - 108, y - 14.5, 'MONTO ABONADO');
    y -= thH;

    const filaH = 24.0;
    final maxFilas = min(facturas.length, 18);
    if (maxFilas == 0) {
      b.writeln('0.35 0.42 0.38 rg');
      _texto(
        b,
        '/F1',
        9.2,
        _margen + 12,
        y - 18,
        c.facturasResumen.trim().isNotEmpty ? 'Facturas: ${c.facturasResumen}' : 'Abono registrado en cuenta del cliente.',
      );
      y -= 30;
    } else {
      for (var i = 0; i < maxFilas; i++) {
        final f = facturas[i];
        final bottom = y - filaH;
        if (i.isOdd) {
          b.writeln('0.985 0.996 0.99 rg');
          b.writeln('$_margen $bottom $w $filaH re f');
        }
        b.writeln('0.88 0.93 0.90 RG 0.4 w');
        b.writeln('$_margen $bottom m ${_margen + w} $bottom l S');

        final tramoTag = f.usdt > 0.004 && f.bcv > 0.004
            ? ' (USDT + BCV)'
            : (f.usdt > 0.004 ? ' (USDT)' : (f.bcv > 0.004 ? ' (BCV)' : ''));
        b.writeln('0.10 0.16 0.13 rg');
        _texto(b, '/F1', 8.8, _margen + 10, bottom + 8, '${i + 1}');
        _texto(b, '/F2', 9.0, _margen + 36, bottom + 8, 'Factura ${f.numero}$tramoTag');
        _texto(b, '/F2', 9.0, _anchoA4 - _margen - 108, bottom + 8, usd(f.monto));
        y = bottom;
      }
    }

    // Caja de total USD
    y -= 14;
    final totH = ivaUsd > 0 ? 54.0 : 40.0;
    const totW = 235.0;
    final totX = _anchoA4 - _margen - totW;
    b.writeln('0.94 0.99 0.96 rg');
    b.writeln('0.68 0.87 0.76 RG 0.8 w');
    b.writeln('$totX ${y - totH} $totW $totH re B');

    if (ivaUsd > 0) {
      b.writeln('0.25 0.34 0.29 rg');
      _texto(b, '/F1', 8.5, totX + 12, y - 16, 'IVA incluido: ${usd(ivaUsd)}');
      b.writeln('0.04 0.42 0.27 rg');
      _texto(b, '/F2', 12.0, totX + 12, y - 38, 'TOTAL COBRADO: ${usd(c.totalUsd)}');
    } else {
      b.writeln('0.04 0.42 0.27 rg');
      _texto(b, '/F2', 12.0, totX + 12, y - 25, 'TOTAL COBRADO: ${usd(c.totalUsd)}');
    }

    // Pie de página
    b.writeln('0.45 0.50 0.48 rg');
    _texto(
      b,
      '/F1',
      7.8,
      _margen,
      20,
      'Recibo provisional generado sin señal en GHM App. Válido una vez sincronizado y verificado por el departamento de Cobranza.',
    );

    return _ensamblarPdf([b.toString()]);
  }

  /// Genera y abre la hoja nativa de compartir para un [PedidoPendiente].
  static Future<String?> compartirPedido(PedidoPendiente p) {
    final bytes = generarDePedido(p);
    final folio = _folioCorto(p.claveEnvio, prefijo: p.tipo == 'cotizacion' ? 'COT' : 'PED');
    final cli = p.clienteNombre.trim().isEmpty ? 'Cliente' : p.clienteNombre.trim();
    return PdfCatalogoOffline.compartirPdfLocal(
      bytes: bytes,
      nombre: '${p.etiquetaTipo}_provisional_$folio.pdf',
      texto: '${p.etiquetaTipo} provisional ($folio) · $cli',
    );
  }

  /// Genera y abre la hoja nativa de compartir para un [CobroPendiente].
  static Future<String?> compartirCobro(CobroPendiente c) {
    final bytes = generarDeCobro(c);
    final folio = _folioCorto(c.claveUuid, prefijo: 'COB');
    final cli = c.clienteNombre.trim().isEmpty ? 'Cliente' : c.clienteNombre.trim();
    return PdfCatalogoOffline.compartirPdfLocal(
      bytes: bytes,
      nombre: 'Recibo_cobro_provisional_$folio.pdf',
      texto: 'Recibo provisional de cobro ($folio) · $cli · ${usd(c.totalUsd)}',
    );
  }

  static List<({String nombre, String sku, String unidad, double cantidad, double precioUnit, double dtoPct, double subtotal})>
      _lineasDePedido(PedidoPendiente p) {
    if (p.lineasResumen.isNotEmpty) {
      return [
        for (final l in p.lineasResumen)
          (
            nombre: aTexto(l['nombre']).trim().isEmpty ? 'Producto #${aInt(l['variation_id'])}' : aTexto(l['nombre']).trim(),
            sku: aTexto(l['sku']).trim(),
            unidad: aTexto(l['unidad']).trim(),
            cantidad: aNum(l['cantidad']),
            precioUnit: aNum(l['precio_unit']),
            dtoPct: aNum(l['dto_pct']),
            subtotal: aNum(l['subtotal']),
          ),
      ];
    }
    final crudas = aListaDeMapas(p.payload['lineas']);
    final cantTotal = p.unidades > 0 ? p.unidades : crudas.fold<double>(0, (a, x) => a + aNum(x['cantidad']));
    final unitarioProm = cantTotal > 0 ? (p.totalEstimado / cantTotal) : 0.0;
    return [
      for (final l in crudas)
        () {
          final cant = aNum(l['cantidad']);
          final dto = aNum(l['dto_pct']);
          return (
            nombre: 'Producto #${aInt(l['variation_id'])}',
            sku: '',
            unidad: 'Und',
            cantidad: cant,
            precioUnit: unitarioProm,
            dtoPct: dto,
            subtotal: cant * unitarioProm,
          );
        }(),
    ];
  }

  static List<({String numero, double monto, double bcv, double usdt})> _facturasDeCobro(CobroPendiente c) {
    final raw = aTexto(c.campos['reparto']).trim();
    if (raw.isNotEmpty) {
      try {
        final dec = jsonDecode(raw);
        if (dec is List) {
          return [
            for (final item in dec)
              if (aTexto(aMapa(item)['numero']).trim().isNotEmpty)
                (
                  numero: aTexto(aMapa(item)['numero']).trim(),
                  monto: aNum(aMapa(item)['monto']),
                  bcv: aNum(aMapa(item)['bcv']),
                  usdt: aNum(aMapa(item)['usdt']),
                ),
          ];
        }
      } catch (_) {}
    }
    return const [];
  }

  static String _etiquetaMetodoCobro(CobroPendiente c) {
    final m = c.metodo.trim().toLowerCase();
    final d = c.divisa.trim().toLowerCase();
    if (m == 'remanente') return 'Remanente (saldo a favor)';
    if (m == 'transferencia') return 'Transferencia bancaria (Bs)';
    if (m == 'pago_movil') return 'Pago móvil (Bs)';
    if (m == 'efectivo_bs') return 'Efectivo en bolívares';
    if (m == 'divisa') {
      if (d == 'binance') return 'Binance (USDT)';
      if (d == 'zelle') return 'Zelle (USD)';
      if (d == 'euros') return 'Euros en efectivo';
      return 'Dólares en efectivo';
    }
    return c.metodo.isEmpty ? 'Cobro registrado' : c.metodo;
  }

  static String _folioCorto(String uuid, {required String prefijo}) {
    final limpio = uuid.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    if (limpio.isEmpty) return '$prefijo-OFFLINE';
    final tramo = limpio.length > 8 ? limpio.substring(0, 8) : limpio;
    return '$prefijo-$tramo';
  }

  static String _fechaActualCorta() {
    final a = DateTime.now();
    return '${a.day.toString().padLeft(2, '0')}/${a.month.toString().padLeft(2, '0')}/${a.year} '
        '${a.hour.toString().padLeft(2, '0')}:${a.minute.toString().padLeft(2, '0')}';
  }

  static Uint8List _ensamblarPdf(List<String> paginasStream) {
    // 1: Catalog, 2: Pages, 3: Helvetica (/F1), 4: Helvetica-Bold (/F2), 5..: Page + Content
    var sigId = 5;
    final pageIds = <int>[];
    final objetos = <int, List<int>>{};

    for (final st in paginasStream) {
      final pageId = sigId++;
      final contentId = sigId++;
      pageIds.add(pageId);
      final bytes = latin1.encode(st);
      objetos[pageId] = ascii.encode(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_anchoA4 $_altoA4] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> '
        '/Contents $contentId 0 R >>',
      );
      objetos[contentId] = [
        ...ascii.encode('<< /Length ${bytes.length} >>\nstream\n'),
        ...bytes,
        ...ascii.encode('\nendstream'),
      ];
    }

    objetos[1] = ascii.encode('<< /Type /Catalog /Pages 2 0 R >>');
    objetos[2] = ascii.encode('<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pageIds.length} >>');
    objetos[3] = ascii.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    objetos[4] = ascii.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');

    final totalObj = sigId;
    final out = BytesBuilder(copy: false);
    out.add(ascii.encode('%PDF-1.4\n%'));
    out.add(const [0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    final offsets = List<int>.filled(totalObj, 0);
    for (var id = 1; id < totalObj; id++) {
      offsets[id] = out.length;
      out.add(ascii.encode('$id 0 obj\n'));
      out.add(objetos[id]!);
      out.add(ascii.encode('\nendobj\n'));
    }

    final xrefPos = out.length;
    out.add(ascii.encode('xref\n0 $totalObj\n'));
    out.add(ascii.encode('0000000000 65535 f \n'));
    for (var id = 1; id < totalObj; id++) {
      out.add(ascii.encode('${offsets[id].toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(ascii.encode('trailer\n<< /Size $totalObj /Root 1 0 R >>\nstartxref\n$xrefPos\n%%EOF\n'));
    return out.takeBytes();
  }

  static void _texto(StringBuffer b, String fuente, double tam, double x, double y, String texto) {
    final limpio = _aWinAnsiPdf(texto);
    b.writeln('BT $fuente ${tam.toStringAsFixed(1)} Tf ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td ($limpio) Tj ET');
  }

  static String _recortar(String s, int maxChars) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').replaceAll('…', '...').trim();
    if (t.length <= maxChars) return t;
    return '${t.substring(0, maxChars - 3)}...';
  }

  static String _aWinAnsiPdf(String texto) {
    final out = StringBuffer();
    for (final r in texto.runes) {
      int? code;
      switch (r) {
        case 0x2013:
        case 0x2014:
          code = 0x2D;
        case 0x2018:
        case 0x2019:
          code = 0x27;
        case 0x201C:
        case 0x201D:
          code = 0x22;
        case 0x2022:
          code = 0xB7;
        default:
          if ((r >= 0x20 && r <= 0x7E) || (r >= 0xA0 && r <= 0xFF)) {
            code = r;
          } else {
            // Omite emojis fuera de Latin-1 en lugar de imprimir '?'
            code = null;
          }
      }
      if (code == null) continue;
      if (code == 0x28 || code == 0x29 || code == 0x5C) {
        out.write('\\');
        out.writeCharCode(code);
      } else if (code >= 0x80) {
        out.write('\\');
        out.write(code.toRadixString(8).padLeft(3, '0'));
      } else {
        out.writeCharCode(code);
      }
    }
    return out.toString();
  }
}
