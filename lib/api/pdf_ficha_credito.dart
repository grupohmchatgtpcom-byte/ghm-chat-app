import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../modelos/fichas.dart' show cantidad, usd;
import '../modelos/util.dart';
import 'pdf_catalogo_offline.dart';

/// Generador nativo en Dart puro (PDF 1.4 A4, sin paquetes externos ni sesión web) de la
/// **Ficha de Crédito del Cliente** de Grupo HM Venezuela, replicando la planilla oficial
/// (`resources/views/contact/ficha_credito_imprimir.blade.php`).
class PdfFichaCredito {
  PdfFichaCredito._();

  static const double _anchoA4 = 595.28;
  static const double _altoA4 = 841.89;
  static const double _margen = 28.0;

  /// Genera los bytes de un documento PDF A4 válido con toda la información de la ficha de crédito.
  static Uint8List generar({
    required Map<String, dynamic> ficha,
    required Map<String, dynamic> estado,
    Map<String, dynamic>? cliente,
    Map<String, dynamic>? creditoAprobado,
    double deudaActual = 0,
    DateTime? generadoEn,
  }) {
    final ahora = generadoEn ?? DateTime.now();
    final impresoTxt = _formatearFechaHora(ahora);

    final totalReq = aInt(estado['total']) > 0 ? aInt(estado['total']) : 9;
    final llenosReq = aInt(estado['llenos']).clamp(0, totalReq);
    final existe = aBool(estado['existe']);
    final completa = aBool(estado['completa']) || (existe && llenosReq >= totalReq);
    final estadoTxt = completa
        ? 'COMPLETA ($llenosReq/$totalReq)'
        : (!existe && llenosReq == 0 ? 'SIN LLENAR (0/$totalReq)' : 'INCOMPLETA ($llenosReq/$totalReq)');

    final cli = cliente ?? const <String, dynamic>{};
    final fechaTxt = _formatearFechaCorta(aTexto(ficha['fecha']));
    final vendedor = _valorOGuion(aTexto(ficha['vendedor_nombre']).isNotEmpty ? aTexto(ficha['vendedor_nombre']) : aTexto(cli['vendedor']));
    final codigo = _valorOGuion(aTexto(ficha['codigo_cliente']).isNotEmpty ? aTexto(ficha['codigo_cliente']) : aTexto(cli['codigo']));
    final razon = _valorOGuion(aTexto(ficha['razon_social']).isNotEmpty ? aTexto(ficha['razon_social']) : aTexto(cli['nombre']));
    final direccion = _valorOGuion(aTexto(ficha['direccion']).isNotEmpty ? aTexto(ficha['direccion']) : aTexto(cli['direccion']));
    final tipoNegocio = _valorOGuion(aTexto(ficha['tipo_negocio']));
    final puntoRef = _valorOGuion(aTexto(ficha['punto_referencia']));
    final rif = _valorOGuion(aTexto(ficha['rif']).isNotEmpty ? aTexto(ficha['rif']) : aTexto(cli['rif']));
    final tel1 = _valorOGuion(aTexto(ficha['telefono_1']).isNotEmpty ? aTexto(ficha['telefono_1']) : aTexto(cli['telefono']));
    final tel2 = _valorOGuion(aTexto(ficha['telefono_2']));
    final c1Nom = _valorOGuion(aTexto(ficha['contacto_1_nombre']));
    final c1Cargo = _valorOGuion(aTexto(ficha['contacto_1_cargo']));
    final c2Nom = _valorOGuion(aTexto(ficha['contacto_2_nombre']));
    final c2Cargo = _valorOGuion(aTexto(ficha['contacto_2_cargo']));

    // Referencias comerciales (mínimo 3 filas en planilla impresa)
    final refsCrudas = aListaDeMapas(ficha['referencias_comerciales']);
    final refs = <({String marcas, String distribuidor, String confirmada})>[
      for (final r in refsCrudas)
        if (aTexto(r['marcas']).trim().isNotEmpty ||
            aTexto(r['distribuidor']).trim().isNotEmpty ||
            aTexto(r['confirmada_por']).trim().isNotEmpty)
          (
            marcas: aTexto(r['marcas']).trim(),
            distribuidor: aTexto(r['distribuidor']).trim(),
            confirmada: aTexto(r['confirmada_por']).trim(),
          ),
    ];
    while (refs.length < 3) {
      refs.add((marcas: '', distribuidor: '', confirmada: ''));
    }

    // Propuesta de venta (mínimo 6 filas en planilla impresa)
    final propCrudas = aListaDeMapas(ficha['propuesta_venta']);
    final propuestas = <({String cant, String nombre, String marca, String unitario, String total, double subtotalNum})>[];
    var sumaPropuesta = 0.0;
    for (final p in propCrudas) {
      final nom = aTexto(p['nombre']).trim();
      final mar = aTexto(p['marca']).trim();
      final cNum = aNum(p['cant']);
      final uNum = aNum(p['precio_unitario']);
      final tNum = p['total'] != null && aNum(p['total']) > 0 ? aNum(p['total']) : (cNum * uNum);
      if (nom.isEmpty && mar.isEmpty && cNum <= 0 && uNum <= 0) continue;
      sumaPropuesta += tNum;
      propuestas.add((
        cant: cNum > 0 ? cantidad(cNum) : '',
        nombre: nom,
        marca: mar,
        unitario: uNum > 0 ? usd(uNum) : '',
        total: tNum > 0 ? usd(tNum) : '',
        subtotalNum: tNum,
      ));
    }
    final totalPropuesta = aNum(ficha['propuesta_total']) > 0 && sumaPropuesta == 0 ? aNum(ficha['propuesta_total']) : sumaPropuesta;
    while (propuestas.length < 6) {
      propuestas.add((cant: '', nombre: '', marca: '', unitario: '', total: '', subtotalNum: 0));
    }

    // Aprobadores (mínimo 3 filas para firmas)
    final aprobCrudos = aListaDeMapas(ficha['aprobadores']);
    final aprobadores = <({String nombre, String firma})>[
      for (final a in aprobCrudos)
        if (aTexto(a['nombre_apellido']).trim().isNotEmpty || aTexto(a['firma_ci']).trim().isNotEmpty)
          (nombre: aTexto(a['nombre_apellido']).trim(), firma: aTexto(a['firma_ci']).trim()),
    ];
    while (aprobadores.length < 3) {
      aprobadores.add((nombre: '', firma: ''));
    }

    final numCotizacion = aTexto(ficha['numero_cotizacion']).trim();
    final diasSolRaw = ficha['dias_solicitados'];
    final tieneDiasSol = diasSolRaw != null && aTexto(diasSolRaw).trim().isNotEmpty;
    final diasSolTxt = tieneDiasSol ? '${aInt(diasSolRaw)} días' : '—';

    final montoSolRaw = ficha['monto_solicitado'];
    final tieneMontoSol = montoSolRaw != null && aTexto(montoSolRaw).trim().isNotEmpty;
    final montoSolTxt = tieneMontoSol ? usd(aNum(montoSolRaw)) : '—';

    final cred = creditoAprobado != null && creditoAprobado.isNotEmpty ? creditoAprobado : null;
    final diasAprobTxt = cred != null ? '${aInt(cred['dias'])} días' : 'Pendiente';
    final montoAprobTxt = cred != null ? usd(aNum(cred['monto'])) : 'Pendiente';

    final w = _anchoA4 - (_margen * 2); // 539.28 pt
    final paginas = <StringBuffer>[];
    var b = StringBuffer();
    paginas.add(b);
    var y = _altoA4 - _margen;

    void asegurarEspacio(double altoNecesario) {
      if (y - altoNecesario >= _margen + 26) return;
      b = StringBuffer();
      paginas.add(b);
      y = _altoA4 - _margen;
      // Cabecera compacta de continuación
      b.writeln('0.06 0.30 0.51 rg');
      _texto(b, '/F2', 11.0, _margen, y - 12, _recortar('FICHA DE CRÉDITO · $razon', 72));
      b.writeln('0.35 0.42 0.50 rg');
      _textoDerecha(b, '/F1', 8.5, _margen + w, y - 12, 'Continuación');
      b.writeln('0.06 0.30 0.51 RG 1.2 w');
      b.writeln('$_margen ${y - 18} m ${_margen + w} ${y - 18} l S');
      y -= 28;
    }

    // ── Cabecera oficial estilo hoja impresa ──
    b.writeln('0.06 0.30 0.51 rg');
    _texto(b, '/F2', 14.0, _margen, y - 14, 'FICHA DE CRÉDITO DEL CLIENTE');
    b.writeln('0.28 0.34 0.42 rg');
    _texto(b, '/F1', 8.5, _margen, y - 26, 'GRUPO HM VENEZUELA  ·  EXPEDIENTE COMERCIAL Y SOLICITUD DE CRÉDITO');

    if (completa) {
      b.writeln('0.07 0.46 0.24 rg');
    } else if (!existe && llenosReq == 0) {
      b.writeln('0.71 0.14 0.09 rg');
    } else {
      b.writeln('0.58 0.33 0.04 rg');
    }
    _textoDerecha(b, '/F2', 9.0, _margen + w, y - 13, 'Estado ficha: $estadoTxt');
    b.writeln('0.35 0.42 0.50 rg');
    _textoDerecha(b, '/F1', 8.2, _margen + w, y - 25, 'Impreso: $impresoTxt');

    b.writeln('0.06 0.30 0.51 RG 1.6 w');
    b.writeln('$_margen ${y - 33} m ${_margen + w} ${y - 33} l S');
    y -= 42;

    // ── Bloque 1: Datos del comercio y contactos ──
    final col3 = w / 3;
    final col4 = (w * 2) / 3;
    final col2 = w / 3;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: col3, lbl: 'FECHA:', val: fechaTxt, maxChars: 20),
      (x: _margen + col3, w: col3, lbl: 'VENDEDOR:', val: vendedor, maxChars: 24),
      (x: _margen + col3 * 2, w: col3, lbl: 'CÓDIGO:', val: codigo, maxChars: 22),
    ]);
    y -= 20;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: w, lbl: 'Razón Social o Nombre del Comercio:', val: razon, maxChars: 74),
    ]);
    y -= 20;

    final hDir = _filaMultilinea(b, y, _margen, w, 'Dirección:', direccion);
    y -= hDir;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: w, lbl: 'Tipo de negocio:', val: tipoNegocio, maxChars: 88),
    ]);
    y -= 20;

    final hRef = _filaMultilinea(b, y, _margen, w, 'Punto de Referencia:', puntoRef);
    y -= hRef;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: col3, lbl: 'RIF:', val: rif, maxChars: 24),
      (x: _margen + col3, w: col3, lbl: 'TELÉFONO 1:', val: tel1, maxChars: 22),
      (x: _margen + col3 * 2, w: col3, lbl: 'TELÉFONO 2:', val: tel2, maxChars: 22),
    ]);
    y -= 20;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: col4, lbl: 'Nombre y apellido del contacto 1:', val: c1Nom, maxChars: 46),
      (x: _margen + col4, w: col2, lbl: 'CARGO:', val: c1Cargo, maxChars: 24),
    ]);
    y -= 20;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: col4, lbl: 'Nombre y apellido del contacto 2:', val: c2Nom, maxChars: 46),
      (x: _margen + col4, w: col2, lbl: 'CARGO:', val: c2Cargo, maxChars: 24),
    ]);
    y -= 20;

    // ── Bloque 2: Referencia Comercial ──
    asegurarEspacio(38 + (min(refs.length, 3) * 19.0));
    _barraSeccion(b, _margen, y, w, 19, 'REFERENCIA COMERCIAL');
    y -= 19;
    _encabezadoColumnas(b, y, 18, [
      (x: _margen, w: col3, txt: 'MARCAS'),
      (x: _margen + col3, w: col3, txt: 'DISTRIBUIDOR'),
      (x: _margen + col3 * 2, w: col3, txt: 'CONFIRMADA POR'),
    ]);
    y -= 18;

    for (final r in refs) {
      asegurarEspacio(20);
      _filaTablaSimple(b, y, 19, [
        (x: _margen, w: col3, txt: r.marcas, der: false, bold: false, maxChars: 32),
        (x: _margen + col3, w: col3, txt: r.distribuidor, der: false, bold: false, maxChars: 32),
        (x: _margen + col3 * 2, w: col3, txt: r.confirmada, der: false, bold: false, maxChars: 32),
      ]);
      y -= 19;
    }

    // ── Bloque 3: Propuesta para Venta ──
    final wCant = w * 0.09;
    final wNom = w * 0.45;
    final wMar = w * 0.18;
    final wUnit = w * 0.14;
    final wTot = w - wCant - wNom - wMar - wUnit;

    asegurarEspacio(60);
    _barraSeccion(b, _margen, y, w, 19, 'PROPUESTA PARA VENTA');
    y -= 19;
    _encabezadoColumnas(b, y, 18, [
      (x: _margen, w: wCant, txt: 'CANT.'),
      (x: _margen + wCant, w: wNom, txt: 'NOMBRE / PRODUCTO'),
      (x: _margen + wCant + wNom, w: wMar, txt: 'MARCA'),
      (x: _margen + wCant + wNom + wMar, w: wUnit, txt: 'PRECIO UNT.'),
      (x: _margen + wCant + wNom + wMar + wUnit, w: wTot, txt: 'TOTAL'),
    ]);
    y -= 18;

    for (final p in propuestas) {
      asegurarEspacio(20);
      _filaTablaSimple(b, y, 18.5, [
        (x: _margen, w: wCant, txt: p.cant, der: true, bold: false, maxChars: 9),
        (x: _margen + wCant, w: wNom, txt: p.nombre, der: false, bold: false, maxChars: 46),
        (x: _margen + wCant + wNom, w: wMar, txt: p.marca, der: false, bold: false, maxChars: 18),
        (x: _margen + wCant + wNom + wMar, w: wUnit, txt: p.unitario, der: true, bold: false, maxChars: 14),
        (x: _margen + wCant + wNom + wMar + wUnit, w: wTot, txt: p.total, der: true, bold: true, maxChars: 14),
      ]);
      y -= 18.5;
    }

    // Totales de propuesta + solicitud y aprobación
    asegurarEspacio(64);
    final wCot = wCant + wNom + wMar;
    _celda(b, _margen, y, wCot, 20);
    b.writeln('0.12 0.16 0.23 rg');
    _texto(b, '/F2', 8.2, _margen + 6, y - 13, 'NÚMERO DE COTIZACIÓN:');
    _texto(b, '/F1', 8.8, _margen + 122, y - 13, _recortar(numCotizacion.isEmpty ? '—' : numCotizacion, 38));

    _celda(b, _margen + wCot, y, wUnit, 20, grisFondo: true);
    b.writeln('0.12 0.16 0.23 rg');
    _textoDerecha(b, '/F2', 8.4, _margen + wCot + wUnit - 6, y - 13, 'TOTAL:');

    _celda(b, _margen + wCot + wUnit, y, wTot, 20);
    b.writeln('0.08 0.11 0.16 rg');
    _textoDerecha(
      b,
      '/F2',
      8.8,
      _margen + w - 6,
      y - 13,
      totalPropuesta > 0 ? usd(totalPropuesta) : '—',
    );
    y -= 20;

    final mitad = w / 2;
    _filaCeldas(b, y, 20, [
      (x: _margen, w: mitad, lbl: 'DÍAS SOLICITADOS:', val: diasSolTxt, maxChars: 26),
      (x: _margen + mitad, w: mitad, lbl: 'MONTO SOLICITADO (\$):', val: montoSolTxt, maxChars: 24),
    ]);
    y -= 20;

    _filaCeldas(b, y, 20, [
      (x: _margen, w: mitad, lbl: 'DÍAS DE CRÉDITO (APROB.):', val: diasAprobTxt, maxChars: 22),
      (x: _margen + mitad, w: mitad, lbl: 'MONTO APROBADO (\$):', val: montoAprobTxt, maxChars: 24),
    ]);
    y -= 20;

    // ── Bloque 4: Aprobado por (firmas) ──
    asegurarEspacio(19 + (aprobadores.length * 24.0) + 56);
    _barraSeccion(b, _margen, y, w, 19, 'APROBADO POR');
    y -= 19;

    for (final a in aprobadores) {
      _filaCeldas(b, y, 24, [
        (x: _margen, w: col4, lbl: 'NOMBRE Y APELLIDO:', val: a.nombre, maxChars: 44),
        (x: _margen + col4, w: col2, lbl: 'FIRMA / C.I.:', val: a.firma, maxChars: 22),
      ]);
      y -= 24;
    }

    // ── Caja inferior de Aprobación en sistema ──
    y -= 10;
    final actPor = aTexto(ficha['actualizado_por']).trim();
    final actEn = aTexto(ficha['actualizado_en']).trim();
    final tieneAct = actPor.isNotEmpty || actEn.isNotEmpty;
    final hCaja = tieneAct ? 46.0 : 34.0;

    b.writeln('0.97 0.985 1 rg');
    b.writeln('0.06 0.30 0.51 RG 0.9 w');
    b.writeln('$_margen ${y - hCaja} $w $hCaja re B');

    b.writeln('0.06 0.30 0.51 rg');
    _texto(b, '/F2', 8.8, _margen + 10, y - 13, 'Aprobación en sistema (Dirección / Lismaury):');

    if (cred != null) {
      final por = aTexto(cred['por']).trim().isEmpty ? 'Dirección' : aTexto(cred['por']).trim();
      final cuando = aTexto(cred['cuando']).trim();
      final resumen = 'Aprobado por $por${cuando.isEmpty ? '' : ' el $cuando'} — '
          '${aInt(cred['dias'])} días · límite hasta ${usd(aNum(cred['monto']))}'
          '${deudaActual > 0.009 ? ' (deuda actual: ${usd(deudaActual)})' : ''}.';
      b.writeln('0.07 0.42 0.22 rg');
      _texto(b, '/F2', 8.5, _margen + 10, y - 26, _recortar(resumen, 102));
    } else {
      b.writeln('0.35 0.40 0.48 rg');
      _texto(b, '/F2', 8.5, _margen + 10, y - 26, 'Pendiente de aprobación por Dirección.');
    }

    if (tieneAct) {
      b.writeln('0.40 0.46 0.54 rg');
      final metaAct = [
        if (actPor.isNotEmpty) 'Última edición por $actPor',
        if (actEn.isNotEmpty) actEn,
      ].join(' · ');
      _texto(b, '/F1', 7.8, _margen + 10, y - 38, _recortar(metaAct, 105));
    }

    // Pie de página en todas las hojas
    final totalPag = paginas.length;
    final streams = <String>[];
    for (var i = 0; i < totalPag; i++) {
      final sb = paginas[i];
      sb.writeln('0.45 0.50 0.58 rg');
      _texto(sb, '/F1', 7.6, _margen, 16, 'Grupo HM Venezuela · Ficha de crédito generada desde GHM App.');
      _textoDerecha(sb, '/F1', 7.8, _margen + w, 16, 'Página ${i + 1} de $totalPag');
      streams.add(sb.toString());
    }

    return _ensamblarPdf(streams);
  }

  /// Nombre de archivo limpio sugerido para exportar la ficha del cliente.
  static String nombreArchivoSugerido({
    required Map<String, dynamic> ficha,
    Map<String, dynamic>? cliente,
  }) {
    final cod = aTexto(ficha['codigo_cliente']).trim().isNotEmpty
        ? aTexto(ficha['codigo_cliente']).trim()
        : aTexto(cliente?['codigo']).trim();
    final nom = aTexto(ficha['razon_social']).trim().isNotEmpty
        ? aTexto(ficha['razon_social']).trim()
        : aTexto(cliente?['nombre']).trim();
    final base = [
      'Ficha_Credito',
      if (cod.isNotEmpty) cod,
      if (nom.isNotEmpty) nom,
    ].join('_');
    final limpio = base
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
    final rec = limpio.length > 64 ? limpio.substring(0, 64) : limpio;
    return '${rec.isEmpty ? 'Ficha_Credito_Cliente' : rec}.pdf';
  }

  /// Guarda los [bytes] del PDF en la carpeta temporal del teléfono y devuelve el [File].
  static Future<File> guardarTemporal({
    required Uint8List bytes,
    required String nombreArchivo,
  }) async {
    final dir = await getTemporaryDirectory();
    final limpio = nombreArchivo.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    final finalNombre = limpio.toLowerCase().endsWith('.pdf') ? limpio : '$limpio.pdf';
    final f = File('${dir.path}/$finalNombre');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  /// Genera el PDF oficial y abre la hoja de compartir del sistema (WhatsApp, correo, Guardar en archivos…).
  static Future<String?> exportarYCompartir({
    required Map<String, dynamic> ficha,
    required Map<String, dynamic> estado,
    Map<String, dynamic>? cliente,
    Map<String, dynamic>? creditoAprobado,
    double deudaActual = 0,
  }) {
    final bytes = generar(
      ficha: ficha,
      estado: estado,
      cliente: cliente,
      creditoAprobado: creditoAprobado,
      deudaActual: deudaActual,
    );
    final nombre = nombreArchivoSugerido(ficha: ficha, cliente: cliente);
    final razon = aTexto(ficha['razon_social']).trim().isNotEmpty
        ? aTexto(ficha['razon_social']).trim()
        : (aTexto(cliente?['nombre']).trim().isEmpty ? 'Cliente' : aTexto(cliente?['nombre']).trim());
    return PdfCatalogoOffline.compartirPdfLocal(
      bytes: bytes,
      nombre: nombre,
      texto: 'Ficha de Crédito · $razon',
    );
  }

  /// Genera el PDF oficial y lo abre directamente con el visor/impresora PDF del teléfono;
  /// si el dispositivo no tiene lector PDF, abre la hoja de compartir como respaldo.
  static Future<String?> abrirParaVerOImprimir({
    required Map<String, dynamic> ficha,
    required Map<String, dynamic> estado,
    Map<String, dynamic>? cliente,
    Map<String, dynamic>? creditoAprobado,
    double deudaActual = 0,
  }) async {
    try {
      final bytes = generar(
        ficha: ficha,
        estado: estado,
        cliente: cliente,
        creditoAprobado: creditoAprobado,
        deudaActual: deudaActual,
      );
      final nombre = nombreArchivoSugerido(ficha: ficha, cliente: cliente);
      final archivo = await guardarTemporal(bytes: bytes, nombreArchivo: nombre);
      final res = await OpenFilex.open(archivo.path, type: 'application/pdf');
      if (res.type == ResultType.done) return null;
      final razon = aTexto(ficha['razon_social']).trim().isNotEmpty
          ? aTexto(ficha['razon_social']).trim()
          : (aTexto(cliente?['nombre']).trim().isEmpty ? 'Cliente' : aTexto(cliente?['nombre']).trim());
      return PdfCatalogoOffline.compartirPdfLocal(
        bytes: bytes,
        nombre: nombre,
        texto: 'Ficha de Crédito · $razon',
      );
    } catch (_) {
      return 'No se pudo abrir el PDF en este dispositivo.';
    }
  }

  // ── Primitivas vectoriales de tabla PDF ──

  static void _celda(StringBuffer b, double x, double yTop, double w, double h, {bool grisFondo = false}) {
    if (grisFondo) {
      b.writeln('0.945 0.96 0.978 rg');
      b.writeln('${x.toStringAsFixed(2)} ${(yTop - h).toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re f');
    }
    b.writeln('0.20 0.25 0.33 RG 0.65 w');
    b.writeln('${x.toStringAsFixed(2)} ${(yTop - h).toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re S');
  }

  static void _barraSeccion(StringBuffer b, double x, double yTop, double w, double h, String titulo) {
    b.writeln('0.885 0.91 0.945 rg');
    b.writeln('0.20 0.25 0.33 RG 0.65 w');
    b.writeln('${x.toStringAsFixed(2)} ${(yTop - h).toStringAsFixed(2)} ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)} re B');
    b.writeln('0.10 0.15 0.22 rg');
    _textoCentrado(b, '/F2', 8.8, x + (w / 2), yTop - 12.8, titulo);
  }

  static void _encabezadoColumnas(
    StringBuffer b,
    double yTop,
    double h,
    List<({double x, double w, String txt})> cols,
  ) {
    for (final c in cols) {
      _celda(b, c.x, yTop, c.w, h, grisFondo: true);
      b.writeln('0.14 0.20 0.28 rg');
      _textoCentrado(b, '/F2', 7.8, c.x + (c.w / 2), yTop - 12, c.txt);
    }
  }

  static void _filaCeldas(
    StringBuffer b,
    double yTop,
    double h,
    List<({double x, double w, String lbl, String val, int maxChars})> celdas,
  ) {
    for (final c in celdas) {
      _celda(b, c.x, yTop, c.w, h);
      b.writeln('0.12 0.16 0.23 rg');
      _texto(b, '/F2', 8.0, c.x + 5, yTop - 13, c.lbl);
      final desplazamiento = _anchoAprox(c.lbl, 8.0, bold: true) + 9;
      b.writeln('0.07 0.09 0.13 rg');
      _texto(b, '/F1', 8.5, c.x + desplazamiento, yTop - 13, _recortar(c.val, c.maxChars));
    }
  }

  static double _filaMultilinea(
    StringBuffer b,
    double yTop,
    double x,
    double w,
    String lbl,
    String val,
  ) {
    final desp = _anchoAprox(lbl, 8.0, bold: true) + 10;
    final limpio = val.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (limpio.length <= 78) {
      _celda(b, x, yTop, w, 20);
      b.writeln('0.12 0.16 0.23 rg');
      _texto(b, '/F2', 8.0, x + 5, yTop - 13, lbl);
      b.writeln('0.07 0.09 0.13 rg');
      _texto(b, '/F1', 8.5, x + desp, yTop - 13, limpio);
      return 20;
    }
    var corte = limpio.lastIndexOf(' ', 78);
    if (corte < 35) corte = 78;
    final l1 = limpio.substring(0, corte).trim();
    final l2 = _recortar(limpio.substring(corte).trim(), 96);
    _celda(b, x, yTop, w, 31);
    b.writeln('0.12 0.16 0.23 rg');
    _texto(b, '/F2', 8.0, x + 5, yTop - 12, lbl);
    b.writeln('0.07 0.09 0.13 rg');
    _texto(b, '/F1', 8.4, x + desp, yTop - 12, l1);
    _texto(b, '/F1', 8.4, x + 6, yTop - 24, l2);
    return 31;
  }

  static void _filaTablaSimple(
    StringBuffer b,
    double yTop,
    double h,
    List<({double x, double w, String txt, bool der, bool bold, int maxChars})> celdas,
  ) {
    for (final c in celdas) {
      _celda(b, c.x, yTop, c.w, h);
      if (c.txt.isEmpty) continue;
      b.writeln('0.08 0.11 0.16 rg');
      final fuente = c.bold ? '/F2' : '/F1';
      final rec = _recortar(c.txt, c.maxChars);
      if (c.der) {
        _textoDerecha(b, fuente, 8.3, c.x + c.w - 5, yTop - 12.5, rec);
      } else {
        _texto(b, fuente, 8.3, c.x + 5, yTop - 12.5, rec);
      }
    }
  }

  static String _valorOGuion(String s) {
    final t = s.trim();
    return t.isEmpty ? '—' : t;
  }

  static String _formatearFechaCorta(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return '____/____/______';
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(t);
    if (m != null) return '${m.group(3)}/${m.group(2)}/${m.group(1)}';
    return t;
  }

  static String _formatearFechaHora(DateTime d) {
    final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final ampm = d.hour >= 12 ? 'p. m.' : 'a. m.';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
        '$h12:${d.minute.toString().padLeft(2, '0')} $ampm';
  }

  static double _anchoAprox(String texto, double tam, {bool bold = false}) {
    final factor = bold ? 0.56 : 0.51;
    return texto.runes.length * tam * factor;
  }

  static void _texto(StringBuffer b, String fuente, double tam, double x, double y, String texto) {
    final limpio = _aWinAnsiPdf(texto);
    b.writeln('BT $fuente ${tam.toStringAsFixed(1)} Tf ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td ($limpio) Tj ET');
  }

  static void _textoDerecha(StringBuffer b, String fuente, double tam, double xDer, double y, String texto) {
    final bold = fuente == '/F2';
    final x = max(_margen, xDer - _anchoAprox(texto, tam, bold: bold));
    _texto(b, fuente, tam, x, y, texto);
  }

  static void _textoCentrado(StringBuffer b, String fuente, double tam, double xCentro, double y, String texto) {
    final bold = fuente == '/F2';
    final x = max(_margen, xCentro - (_anchoAprox(texto, tam, bold: bold) / 2));
    _texto(b, fuente, tam, x, y, texto);
  }

  static String _recortar(String s, int maxChars) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').replaceAll('…', '...').trim();
    if (t.length <= maxChars) return t;
    return '${t.substring(0, max(1, maxChars - 3))}...';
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

  static Uint8List _ensamblarPdf(List<String> paginasStream) {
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
}
