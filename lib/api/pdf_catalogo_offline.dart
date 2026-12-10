import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../modelos/fichas.dart' show cantidad, usd;
import '../modelos/util.dart';
import 'catalogo_offline.dart';

/// Generador nativo de PDF 1.4 en Dart puro para el catálogo offline (y fichas del chat sin señal).
///
/// Embebe miniaturas JPEG (`/DCTDecode`) desde la caché local en disco cuando existen,
/// utiliza fuentes estándar Type1 (`/Helvetica`, `/Helvetica-Bold` con `/WinAnsiEncoding`)
/// y no requiere dependencias externas ni conexión a internet.
class PdfCatalogoOffline {
  PdfCatalogoOffline._();

  static const double _anchoA4 = 595.28;
  static const double _altoA4 = 841.89;
  static const double _margen = 28.0;
  static const int _maxImagenesEmbebidas = 200;

  /// Versión asíncrona que resuelve las rutas de fotos en caché y ensambla el PDF (incluyendo compresión/lectura de
  /// imágenes) en un `Isolate` secundario cuando hay varios productos, evitando bloquear la interfaz.
  static Future<Uint8List> generarAsync({
    required String titulo,
    required String ubicacion,
    required String vista,
    required String labelDetal,
    required String labelMayor,
    required List<Map<String, dynamic>> items,
    String nota = '',
    DateTime? fecha,
    bool esOffline = true,
  }) async {
    final rutasFotos = <int, String>{};
    var unicas = 0;
    final vistas = <String>{};
    for (var i = 0; i < items.length; i++) {
      if (unicas >= _maxImagenesEmbebidas) break;
      final url = _imagenDe(items[i]);
      if (url.isEmpty) continue;
      final archivo = CatalogoOffline.instancia.archivoFotoEnDisco(url);
      if (archivo == null) continue;
      rutasFotos[i] = archivo.path;
      if (vistas.add(archivo.path)) unicas++;
    }
    if (items.length <= 8) {
      return _generarConRutas(
        titulo: titulo,
        ubicacion: ubicacion,
        vista: vista,
        labelDetal: labelDetal,
        labelMayor: labelMayor,
        items: items,
        rutasFotos: rutasFotos,
        nota: nota,
        fecha: fecha,
        esOffline: esOffline,
      );
    }
    return Isolate.run(
      () => _generarConRutas(
        titulo: titulo,
        ubicacion: ubicacion,
        vista: vista,
        labelDetal: labelDetal,
        labelMayor: labelMayor,
        items: items,
        rutasFotos: rutasFotos,
        nota: nota,
        fecha: fecha,
        esOffline: esOffline,
      ),
    );
  }

  /// Genera los bytes de un documento PDF A4 válido con los [items] dados.
  static Uint8List generar({
    required String titulo,
    required String ubicacion,
    required String vista, // 'ambos' | 'detal' | 'mayor' | 'ninguno'
    required String labelDetal,
    required String labelMayor,
    required List<Map<String, dynamic>> items,
    String nota = '',
    DateTime? fecha,
    bool esOffline = true,
  }) {
    final rutasFotos = <int, String>{};
    var unicas = 0;
    final vistas = <String>{};
    for (var i = 0; i < items.length; i++) {
      if (unicas >= _maxImagenesEmbebidas) break;
      final url = _imagenDe(items[i]);
      if (url.isEmpty) continue;
      final archivo = CatalogoOffline.instancia.archivoFotoEnDisco(url);
      if (archivo == null) continue;
      rutasFotos[i] = archivo.path;
      if (vistas.add(archivo.path)) unicas++;
    }
    return _generarConRutas(
      titulo: titulo,
      ubicacion: ubicacion,
      vista: vista,
      labelDetal: labelDetal,
      labelMayor: labelMayor,
      items: items,
      rutasFotos: rutasFotos,
      nota: nota,
      fecha: fecha,
      esOffline: esOffline,
    );
  }

  static Uint8List _generarConRutas({
    required String titulo,
    required String ubicacion,
    required String vista,
    required String labelDetal,
    required String labelMayor,
    required List<Map<String, dynamic>> items,
    required Map<int, String> rutasFotos,
    String nota = '',
    DateTime? fecha,
    bool esOffline = true,
  }) {
    final ahora = fecha ?? DateTime.now();
    final fechaTxt = '${ahora.day.toString().padLeft(2, '0')}/${ahora.month.toString().padLeft(2, '0')}/${ahora.year} '
        '${ahora.hour.toString().padLeft(2, '0')}:${ahora.minute.toString().padLeft(2, '0')}';

    // Preparar miniaturas JPEG únicas en caché local (opcional).
    final imagenesPorClave = <String, _JpegEmbebida>{};
    final claveDeItem = <int, String>{};
    for (final e in rutasFotos.entries) {
      final i = e.key;
      final clave = e.value;
      if (imagenesPorClave.containsKey(clave)) {
        claveDeItem[i] = clave;
        continue;
      }
      if (imagenesPorClave.length >= _maxImagenesEmbebidas) continue;
      final embebida = _cargarMiniaturaJpeg(File(clave));
      if (embebida != null) {
        imagenesPorClave[clave] = embebida;
        claveDeItem[i] = clave;
      }
    }

    // Asignar IDs de objetos PDF:
    // 1: Catalog, 2: Pages, 3: Helvetica (/F1), 4: Helvetica-Bold (/F2),
    // 5..4+M: XObject imágenes (/Im1..), siguientes: cada página + su stream de contenido.
    var siguienteId = 5;
    final mapaImgs = <String, ({int objId, String nombrePdf, _JpegEmbebida datos})>{};
    var idxImg = 1;
    for (final e in imagenesPorClave.entries) {
      mapaImgs[e.key] = (objId: siguienteId++, nombrePdf: '/Im$idxImg', datos: e.value);
      idxImg++;
    }

    // Repartir productos por página (primera página con cabecera completa; siguientes compactas).
    final paginas = <List<int>>[];
    const maxPrimera = 9;
    const maxSiguiente = 10;
    if (items.isEmpty) {
      paginas.add(const []);
    } else {
      var cursor = 0;
      final nPrimera = min(maxPrimera, items.length);
      paginas.add([for (var i = 0; i < nPrimera; i++) i]);
      cursor = nPrimera;
      while (cursor < items.length) {
        final fin = min(items.length, cursor + maxSiguiente);
        paginas.add([for (var i = cursor; i < fin; i++) i]);
        cursor = fin;
      }
    }

    final totalPaginas = paginas.length;
    final paginasObjIds = <int>[];
    final objetos = <int, List<int>>{};

    for (var pIdx = 0; pIdx < totalPaginas; pIdx++) {
      final pageObjId = siguienteId++;
      final contentObjId = siguienteId++;
      paginasObjIds.add(pageObjId);

      final usadosImg = <String>{};
      final streamTxt = _dibujarPagina(
        pIdx: pIdx,
        totalPaginas: totalPaginas,
        indicesItems: paginas[pIdx],
        items: items,
        claveDeItem: claveDeItem,
        mapaImgs: mapaImgs,
        usadosImg: usadosImg,
        titulo: titulo,
        ubicacion: ubicacion,
        vista: vista,
        labelDetal: labelDetal,
        labelMayor: labelMayor,
        nota: nota,
        fechaTxt: fechaTxt,
        esOffline: esOffline,
      );

      final streamBytes = latin1.encode(streamTxt);
      final xobjs = usadosImg.isEmpty
          ? ''
          : ' /XObject << ${[for (final k in usadosImg) '${mapaImgs[k]!.nombrePdf} ${mapaImgs[k]!.objId} 0 R'].join(' ')} >>';

      objetos[pageObjId] = ascii.encode(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_anchoA4 $_altoA4] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >>$xobjs >> '
        '/Contents $contentObjId 0 R >>',
      );
      objetos[contentObjId] = [
        ...ascii.encode('<< /Length ${streamBytes.length} >>\nstream\n'),
        ...streamBytes,
        ...ascii.encode('\nendstream'),
      ];
    }

    objetos[1] = ascii.encode('<< /Type /Catalog /Pages 2 0 R >>');
    objetos[2] = ascii.encode('<< /Type /Pages /Kids [${paginasObjIds.map((id) => '$id 0 R').join(' ')}] /Count ${paginasObjIds.length} >>');
    objetos[3] = ascii.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    objetos[4] = ascii.encode('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');

    for (final e in mapaImgs.values) {
      final j = e.datos;
      objetos[e.objId] = [
        ...ascii.encode(
          '<< /Type /XObject /Subtype /Image /Width ${j.ancho} /Height ${j.alto} '
          '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${j.bytes.length} >>\nstream\n',
        ),
        ...j.bytes,
        ...ascii.encode('\nendstream'),
      ];
    }

    final totalObjetos = siguienteId;
    final out = BytesBuilder(copy: false);
    out.add(ascii.encode('%PDF-1.4\n%'));
    out.add(const [0xE2, 0xE3, 0xCF, 0xD3, 0x0A]); // marcador binario PDF estándar

    final offsets = List<int>.filled(totalObjetos, 0);
    for (var id = 1; id < totalObjetos; id++) {
      offsets[id] = out.length;
      out.add(ascii.encode('$id 0 obj\n'));
      out.add(objetos[id]!);
      out.add(ascii.encode('\nendobj\n'));
    }

    final xrefPos = out.length;
    out.add(ascii.encode('xref\n0 $totalObjetos\n'));
    out.add(ascii.encode('0000000000 65535 f \n'));
    for (var id = 1; id < totalObjetos; id++) {
      out.add(ascii.encode('${offsets[id].toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(ascii.encode('trailer\n<< /Size $totalObjetos /Root 1 0 R >>\nstartxref\n$xrefPos\n%%EOF\n'));
    return out.takeBytes();
  }

  /// Guarda los [bytes] en temporal con un nombre seguro y abre la hoja de compartir de Android.
  static Future<String?> compartirPdfLocal({
    required Uint8List bytes,
    required String nombre,
    required String texto,
  }) async {
    try {
      final carpeta = await getTemporaryDirectory();
      final limpio = nombre.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      final finalNombre = limpio.toLowerCase().endsWith('.pdf') ? limpio : '$limpio.pdf';
      final f = File('${carpeta.path}/$finalNombre');
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/pdf')],
          text: texto,
          subject: texto,
        ),
      );
      return null;
    } catch (_) {
      return 'No se pudo generar o compartir el PDF local.';
    }
  }

  static String _dibujarPagina({
    required int pIdx,
    required int totalPaginas,
    required List<int> indicesItems,
    required List<Map<String, dynamic>> items,
    required Map<int, String> claveDeItem,
    required Map<String, ({int objId, String nombrePdf, _JpegEmbebida datos})> mapaImgs,
    required Set<String> usadosImg,
    required String titulo,
    required String ubicacion,
    required String vista,
    required String labelDetal,
    required String labelMayor,
    required String nota,
    required String fechaTxt,
    required bool esOffline,
  }) {
    final b = StringBuffer();
    final contenidoW = _anchoA4 - (_margen * 2);
    var yTop = _altoA4 - _margen;

    // Cabecera azul superior
    final cabeceraH = pIdx == 0 ? (nota.trim().isNotEmpty ? 76.0 : 62.0) : 34.0;
    final cabBottom = yTop - cabeceraH;
    b.writeln('0.09 0.25 0.56 rg');
    b.writeln('$_margen $cabBottom $contenidoW $cabeceraH re f');

    if (pIdx == 0) {
      b.writeln('1 1 1 rg');
      _texto(b, '/F2', 14, _margen + 12, yTop - 22, _recortar(titulo, 52));
      final sub = [
        if (ubicacion.trim().isNotEmpty) 'Almacén: ${ubicacion.trim()}',
        '${items.length} ${items.length == 1 ? 'producto' : 'productos'}',
        fechaTxt,
        if (esOffline) 'Copia sin señal',
      ].join('  ·  ');
      b.writeln('0.86 0.92 1 rg');
      _texto(b, '/F1', 8.5, _margen + 12, yTop - 38, _recortar(sub, 92));
      if (nota.trim().isNotEmpty) {
        _texto(b, '/F1', 8.5, _margen + 12, yTop - 54, _recortar('Nota: ${nota.trim()}', 88));
      }
    } else {
      b.writeln('1 1 1 rg');
      _texto(b, '/F2', 10.5, _margen + 12, yTop - 21, _recortar('$titulo${ubicacion.isEmpty ? '' : ' · $ubicacion'}', 70));
      _texto(b, '/F1', 8.5, _anchoA4 - _margen - 78, yTop - 21, 'Pág. ${pIdx + 1}/$totalPaginas');
    }

    yTop = cabBottom - 12;

    if (indicesItems.isEmpty) {
      b.writeln('0.35 0.40 0.48 rg');
      _texto(b, '/F1', 11, _margen + 8, yTop - 24, 'No hay productos seleccionados para mostrar en este catálogo.');
    }

    const filaH = 68.0;
    const sep = 6.0;

    for (final idx in indicesItems) {
      final it = items[idx];
      final bottom = yTop - filaH;

      // Fondo y borde de tarjeta
      b.writeln('0.985 0.99 0.996 rg');
      b.writeln('0.86 0.89 0.93 RG 0.6 w');
      b.writeln('$_margen $bottom $contenidoW $filaH re B');

      // Miniatura a la izquierda (52x52)
      const fotoLado = 52.0;
      final fotoX = _margen + 8;
      final fotoY = bottom + (filaH - fotoLado) / 2;
      final imgClave = claveDeItem[idx];
      if (imgClave != null && mapaImgs.containsKey(imgClave)) {
        final reg = mapaImgs[imgClave]!;
        usadosImg.add(imgClave);
        final iw = reg.datos.ancho.toDouble();
        final ih = reg.datos.alto.toDouble();
        final esc = min(fotoLado / max(1.0, iw), fotoLado / max(1.0, ih));
        final dw = iw * esc;
        final dh = ih * esc;
        final dx = fotoX + (fotoLado - dw) / 2;
        final dy = fotoY + (fotoLado - dh) / 2;
        b.writeln('1 1 1 rg $fotoX $fotoY $fotoLado $fotoLado re f');
        b.writeln('q ${dw.toStringAsFixed(2)} 0 0 ${dh.toStringAsFixed(2)} ${dx.toStringAsFixed(2)} ${dy.toStringAsFixed(2)} cm ${reg.nombrePdf} Do Q');
      } else {
        b.writeln('0.94 0.96 0.98 rg');
        b.writeln('0.85 0.88 0.92 RG 0.5 w');
        b.writeln('$fotoX $fotoY $fotoLado $fotoLado re B');
        b.writeln('0.55 0.60 0.68 rg');
        _texto(b, '/F2', 8.5, fotoX + 12, fotoY + 23, 'GHM');
      }

      // Columna de texto central
      final txtX = fotoX + fotoLado + 10;
      final nombre = _nombreDe(it);
      final lineas = _envolverDosLineas(nombre, 52);
      b.writeln('0.08 0.11 0.16 rg');
      _texto(b, '/F2', 10, txtX, yTop - 16, lineas.$1);
      if (lineas.$2.isNotEmpty) {
        _texto(b, '/F2', 10, txtX, yTop - 28, lineas.$2);
      }

      final sku = _skuDe(it);
      final marca = _marcaDe(it);
      final emp = _empaqueDe(it);
      final meta1 = [
        if (sku.isNotEmpty) 'SKU: $sku',
        if (marca.isNotEmpty) marca,
        if (emp.isNotEmpty) 'Pres: $emp',
      ].join('  ·  ');
      b.writeln('0.36 0.42 0.50 rg');
      _texto(b, '/F1', 8.2, txtX, bottom + 22, _recortar(meta1.isEmpty ? 'Producto del catálogo' : meta1, 64));

      final stock = aNum(it['stock']);
      final enCajas = aTexto(it['presentacion']).trim().isNotEmpty;
      final stockTxt = stock > 0
          ? 'Existencia: ${cantidad(stock)}${enCajas ? (stock == 1 ? ' caja' : ' cajas') : ''}'
          : 'Sin existencia';
      final detalle = aTexto(it['stock_detalle']).trim();
      final lineaStock = detalle.isNotEmpty ? '$stockTxt  ·  $detalle' : stockTxt;
      b.writeln(stock > 0 ? '0.07 0.45 0.22 rg' : '0.68 0.14 0.10 rg');
      _texto(b, '/F2', 8.0, txtX, bottom + 10, _recortar(lineaStock, 64));

      // Columna derecha de precios
      final precioX = _anchoA4 - _margen - 122;
      final detal = aNumONulo(it['price_detal'] ?? it['detal']);
      final mayor = aNumONulo(it['price_mayor'] ?? it['mayor']);
      final verDetal = vista != 'mayor' && vista != 'ninguno' && detal != null && detal > 0;
      final verMayor = vista != 'detal' && vista != 'ninguno' && mayor != null && mayor > 0;
      if (!verDetal && !verMayor) {
        b.writeln('0.45 0.50 0.58 rg');
        _texto(b, '/F1', 8.5, precioX, yTop - 34, vista == 'ninguno' ? 'Sin precio visible' : 'Consultar precio');
      } else {
        var py = yTop - 22;
        if (verDetal) {
          b.writeln('0.10 0.30 0.72 rg');
          _texto(b, '/F1', 7.8, precioX, py, _recortar(labelDetal.isEmpty ? 'Detal' : labelDetal, 18));
          _texto(b, '/F2', 11.5, precioX, py - 12, usd(detal));
          py -= 28;
        }
        if (verMayor) {
          b.writeln('0.07 0.46 0.24 rg');
          _texto(b, '/F1', 7.8, precioX, py, _recortar(labelMayor.isEmpty ? 'Mayor' : labelMayor, 18));
          _texto(b, '/F2', 11.0, precioX, py - 12, usd(mayor));
        }
      }

      yTop = bottom - sep;
    }

    // Pie de página
    b.writeln('0.48 0.53 0.60 rg');
    _texto(b, '/F1', 8, _margen, 16, 'GHM Venezuela · Catálogo generado el $fechaTxt');
    _texto(b, '/F1', 8, _anchoA4 - _margen - 66, 16, 'Página ${pIdx + 1} de $totalPaginas');
    return b.toString();
  }

  static void _texto(StringBuffer b, String fuente, double tam, double x, double y, String texto) {
    final limpio = _aWinAnsiPdf(texto);
    b.writeln('BT $fuente ${tam.toStringAsFixed(1)} Tf ${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td ($limpio) Tj ET');
  }

  static String _aWinAnsiPdf(String texto) {
    final out = StringBuffer();
    for (final r in texto.runes) {
      int code;
      switch (r) {
        case 0x2013: // –
        case 0x2014: // —
          code = 0x2D; // -
        case 0x2018: // ‘
        case 0x2019: // ’
          code = 0x27;
        case 0x201C: // “
        case 0x201D: // ”
          code = 0x22;
        case 0x2022: // •
          code = 0xB7; // ·
        default:
          if (r >= 0x20 && r <= 0x7E) {
            code = r;
          } else if (r >= 0xA0 && r <= 0xFF) {
            code = r;
          } else {
            code = 0x3F; // ?
          }
      }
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

  /// Si el archivo ya es una miniatura JPEG RGB compacta (<= 45 KB, lado <= 320 px y sin rotación EXIF),
  /// extrae sus dimensiones de la cabecera SOF sin decodificar píxeles (ahorra ~99 % de CPU).
  static _JpegEmbebida? _intentarJpegDirecto(Uint8List raw) {
    if (raw.length < 24 || raw.length > 46080 || raw[0] != 0xFF || raw[1] != 0xD8) return null;
    var pos = 2;
    while (pos + 4 < raw.length) {
      if (raw[pos] != 0xFF) return null;
      while (pos < raw.length && raw[pos] == 0xFF) {
        pos++;
      }
      if (pos >= raw.length) return null;
      final marker = raw[pos++];
      if (marker == 0xD9 || marker == 0xDA) break;
      if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
      if (pos + 2 > raw.length) return null;
      final segLen = (raw[pos] << 8) | raw[pos + 1];
      if (segLen < 2 || pos + segLen > raw.length) return null;
      // Si trae bloque EXIF APP1, preferimos pasar por bakeOrientation por si requiere giro.
      if (marker == 0xE1 && segLen >= 8 && raw[pos + 2] == 0x45 && raw[pos + 3] == 0x78 && raw[pos + 4] == 0x69 && raw[pos + 5] == 0x66) {
        return null;
      }
      // SOF0 (Baseline) o SOF2 (Progressive)
      if ((marker == 0xC0 || marker == 0xC2) && segLen >= 8) {
        final precision = raw[pos + 2];
        final alto = (raw[pos + 3] << 8) | raw[pos + 4];
        final ancho = (raw[pos + 5] << 8) | raw[pos + 6];
        final comps = raw[pos + 7];
        if (precision == 8 && comps == 3 && ancho > 0 && alto > 0 && max(ancho, alto) <= 320) {
          return _JpegEmbebida(ancho: ancho, alto: alto, bytes: raw);
        }
        return null;
      }
      pos += segLen;
    }
    return null;
  }

  static _JpegEmbebida? _cargarMiniaturaJpeg(File archivo) {
    try {
      final raw = archivo.readAsBytesSync();
      final directo = _intentarJpegDirecto(raw);
      if (directo != null) return directo;
      final decoded = img.decodeImage(raw);
      if (decoded == null) return null;
      var foto = img.bakeOrientation(decoded);
      const ladoMax = 96;
      if (max(foto.width, foto.height) > ladoMax) {
        foto = foto.width >= foto.height
            ? img.copyResize(foto, width: ladoMax, interpolation: img.Interpolation.linear)
            : img.copyResize(foto, height: ladoMax, interpolation: img.Interpolation.linear);
      }
      if (foto.hasAlpha) {
        final fondo = img.Image(width: foto.width, height: foto.height, numChannels: 3);
        img.fill(fondo, color: img.ColorRgb8(255, 255, 255));
        img.compositeImage(fondo, foto);
        foto = fondo;
      }
      final jpg = Uint8List.fromList(img.encodeJpg(foto, quality: 72));
      return _JpegEmbebida(ancho: foto.width, alto: foto.height, bytes: jpg);
    } catch (_) {
      return null;
    }
  }

  static String _imagenDe(Map<String, dynamic> it) {
    final u = aTexto(it['image_url']).trim();
    if (u.isNotEmpty) return u;
    return aTexto(it['imagen']).trim();
  }

  static String _nombreDe(Map<String, dynamic> it) {
    final n = aTexto(it['nombre']).trim();
    if (n.isNotEmpty) return n;
    final p = aTexto(it['product_name']).trim();
    final v = aTexto(it['variation_name']).trim();
    if (aTexto(it['type']) == 'variable' && v.isNotEmpty) return '$p - $v';
    return p;
  }

  static String _skuDe(Map<String, dynamic> it) {
    final s = aTexto(it['sub_sku']).trim();
    return s.isNotEmpty ? s : aTexto(it['sku']).trim();
  }

  static String _marcaDe(Map<String, dynamic> it) {
    final m = aTexto(it['brand_name']).trim();
    return m.isNotEmpty ? m : aTexto(it['marca']).trim();
  }

  static String _empaqueDe(Map<String, dynamic> it) {
    final e = aTexto(it['empaque']).trim();
    if (e.isNotEmpty) return e;
    return aTexto(it['presentacion']).trim();
  }

  static String _recortar(String s, int maxChars) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').replaceAll('…', '...').trim();
    if (t.length <= maxChars) return t;
    return '${t.substring(0, maxChars - 3)}...';
  }

  static (String, String) _envolverDosLineas(String s, int anchoLinea) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= anchoLinea) return (t, '');
    var corte = t.lastIndexOf(' ', anchoLinea);
    if (corte < anchoLinea ~/ 2) corte = anchoLinea;
    final l1 = t.substring(0, corte).trim();
    final resto = t.substring(corte).trim();
    return (l1, _recortar(resto, anchoLinea));
  }
}

class _JpegEmbebida {
  const _JpegEmbebida({required this.ancho, required this.alto, required this.bytes});

  final int ancho;
  final int alto;
  final Uint8List bytes;
}
