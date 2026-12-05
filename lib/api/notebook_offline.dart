import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'agenda_offline.dart';
import 'almacen_local.dart';
import 'api.dart';

/// Geometría canónica compartida Web + App Android:
/// Hoja `1 : 1.40` con `20` columnas × `28` bandas cuadradas (`H / 28 == W / 20`).
class GeometriaNotebook {
  static const double aspectoHoja = 1.40;
  static const int bandasY = 28;
  static const int columnasX = 20;
  static const int primeraLineaRayado = 3;
  static const int ultimaLineaRayado = 26;
  static const double anchoBase = 380.0;

  static double ratioAscensoFuente(String clave) {
    switch (clave) {
      case 'caligrafia':
        return 0.76;
      case 'manuscrita':
        return 0.77;
      case 'serif':
        return 0.79;
      default:
        return 0.78;
    }
  }

  /// Calcula la coordenada `y` normalizada (`0..1`) para que la línea base del texto
  /// descanse matemáticamente sobre el renglón `lineaK` (`3..26`).
  static double calcularYEnRenglon({
    required int lineaK,
    required String fuente,
    required double tamanoBase,
  }) {
    const pasoBase = (anchoBase * aspectoHoja) / bandasY; // 19.0 px
    final escalaExtra = (fuente == 'manuscrita' || fuente == 'caligrafia') ? 1.10 : 1.0;
    final fsReal = tamanoBase * escalaExtra;
    final ratioAsc = ratioAscensoFuente(fuente);
    final offsetNorm = ((ratioAsc * fsReal) + 1.0) / (bandasY * pasoBase);
    return ((lineaK / bandasY) - offsetNorm).clamp(0.01, 0.965);
  }
}

/// Colores de hoja curados para Notebook Digital (además de admitir cualquier color libre hexadecimal).
class ColorHojaNotebook {
  const ColorHojaNotebook({required this.hex, required this.nombre});

  final String hex;
  final String nombre;

  static const todos = <ColorHojaNotebook>[
    ColorHojaNotebook(hex: '#fbf8f1', nombre: 'Crema'),
    ColorHojaNotebook(hex: '#ffffff', nombre: 'Blanco'),
    ColorHojaNotebook(hex: '#18191e', nombre: 'Pizarra'),
    ColorHojaNotebook(hex: '#fdf2f8', nombre: 'Rosa'),
    ColorHojaNotebook(hex: '#f5f3ff', nombre: 'Lavanda'),
    ColorHojaNotebook(hex: '#eff6ff', nombre: 'Cielo'),
    ColorHojaNotebook(hex: '#f0fdf4', nombre: 'Menta'),
    ColorHojaNotebook(hex: '#fef9c3', nombre: 'Ámbar'),
    ColorHojaNotebook(hex: '#efe5d5', nombre: 'Kraft'),
    ColorHojaNotebook(hex: '#232038', nombre: 'Índigo'),
  ];

  static Color aColor(String hex, [Color respaldo = const Color(0xFFFBF8F1)]) {
    final limpio = hex.trim().replaceFirst('#', '');
    if (limpio.length == 6) {
      final v = int.tryParse('FF$limpio', radix: 16);
      if (v != null) return Color(v);
    }
    return respaldo;
  }

  static String aHex(Color c) {
    final r = (c.r * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (c.g * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (c.b * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }

  static bool esOscuro(String hex) => aColor(hex).computeLuminance() < 0.34;
}

/// Las 6 familias tipográficas curadas para escritura en hoja, etiquetas y Auto-letra.
class FuenteNotebook {
  const FuenteNotebook({
    required this.clave,
    required this.nombre,
    required this.familia,
  });

  final String clave;
  final String nombre;
  final String familia;

  static const todas = <FuenteNotebook>[
    FuenteNotebook(clave: 'manuscrita', nombre: 'Manuscrita', familia: 'Caveat'),
    FuenteNotebook(clave: 'marcador', nombre: 'Marcador', familia: 'PatrickHand'),
    FuenteNotebook(clave: 'caligrafia', nombre: 'Caligrafía', familia: 'DancingScript'),
    FuenteNotebook(clave: 'serif', nombre: 'Editorial', familia: 'PlayfairDisplay'),
    FuenteNotebook(clave: 'moderna', nombre: 'Moderna', familia: 'Inter'),
    FuenteNotebook(clave: 'mono', nombre: 'Máquina', familia: 'monospace'),
  ];

  static String familiaDe(String clave) =>
      todas.firstWhere((f) => f.clave == clave, orElse: () => todas.first).familia;

  static TextStyle estilo({
    required String clave,
    required double fontSize,
    required Color color,
    bool negrita = false,
    bool cursiva = false,
    double? height,
  }) {
    final fam = familiaDe(clave);
    final escalaExtra = clave == 'manuscrita' || clave == 'caligrafia' ? 1.10 : 1.0;
    return TextStyle(
      fontFamily: fam,
      fontSize: fontSize * escalaExtra,
      fontWeight: negrita ? FontWeight.w800 : FontWeight.w600,
      fontStyle: cursiva ? FontStyle.italic : FontStyle.normal,
      color: color,
      height: height,
    );
  }
}

/// Texto escrito directamente con el teclado sobre los renglones de la hoja.
class TextoHojaNotebook {
  TextoHojaNotebook({
    this.contenido = '',
    this.fuente = 'manuscrita',
    this.tamano = 16.5,
    this.color = '',
    this.negrita = false,
    this.cursiva = false,
    this.alineacion = 'left',
  });

  String contenido;
  String fuente;
  double tamano;
  String color;
  bool negrita;
  bool cursiva;
  String alineacion;

  factory TextoHojaNotebook.fromJson(Map<String, dynamic> j) => TextoHojaNotebook(
        contenido: aTexto(j['contenido']),
        fuente: FuenteNotebook.todas.any((f) => f.clave == aTexto(j['fuente']))
            ? aTexto(j['fuente'])
            : 'manuscrita',
        tamano: aNumONulo(j['tamano']) ?? 16.5,
        color: aTexto(j['color']),
        negrita: aBool(j['negrita']),
        cursiva: aBool(j['cursiva']),
        alineacion: const ['left', 'center', 'right'].contains(aTexto(j['alineacion']))
            ? aTexto(j['alineacion'])
            : 'left',
      );

  Map<String, dynamic> toJson() => {
        'contenido': contenido,
        'fuente': fuente,
        'tamano': tamano,
        'color': color,
        'negrita': negrita,
        'cursiva': cursiva,
        'alineacion': alineacion,
      };
}

class CapaNotebook {
  CapaNotebook({
    required this.id,
    required this.nombre,
    this.visible = true,
  });

  final String id;
  String nombre;
  bool visible;

  factory CapaNotebook.fromJson(Map<String, dynamic> j) => CapaNotebook(
        id: aTexto(j['id']).isEmpty ? 'capa_1' : aTexto(j['id']),
        nombre: aTexto(j['nombre']).isEmpty ? 'Capa 1' : aTexto(j['nombre']),
        visible: j['visible'] == null ? true : aBool(j['visible']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre': nombre,
        'visible': visible,
      };
}

class TrazoNotebook {
  TrazoNotebook({
    required this.id,
    this.capaId = 'capa_1',
    required this.tipo,
    required this.color,
    required this.grosor,
    required this.puntos,
  });

  final String id;
  String capaId;
  final String tipo; // 'pluma' | 'resaltador'
  final String color;
  final double grosor;
  final List<Offset> puntos;

  factory TrazoNotebook.fromJson(Map<String, dynamic> j) => TrazoNotebook(
        id: aTexto(j['id']).isEmpty ? 'tr_0' : aTexto(j['id']),
        capaId: aTexto(j['capa_id']).isEmpty ? 'capa_1' : aTexto(j['capa_id']),
        tipo: aTexto(j['tipo']) == 'resaltador' ? 'resaltador' : 'pluma',
        color: aTexto(j['color']).isEmpty ? '#18181b' : aTexto(j['color']),
        grosor: aNumONulo(j['grosor']) ?? 3.0,
        puntos: [
          if (j['puntos'] is List)
            for (final pt in j['puntos'] as List)
              if (pt is List && pt.length >= 2) Offset(aNum(pt[0]), aNum(pt[1])),
        ],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'capa_id': capaId,
        'tipo': tipo,
        'color': color,
        'grosor': grosor,
        'puntos': [
          for (final p in puntos)
            [double.parse(p.dx.toStringAsFixed(4)), double.parse(p.dy.toStringAsFixed(4))],
        ],
      };
}

class FormaNotebook {
  FormaNotebook({
    required this.id,
    this.capaId = 'capa_1',
    required this.tipo,
    required this.color,
    required this.grosor,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
  });

  final String id;
  String capaId;
  final String tipo; // 'flecha' | 'caja' | 'caja_punteada' | 'circulo' | 'linea' | 'linea_punteada' | 'linea_ondulada'
  final String color;
  final double grosor;
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  static const tiposValidos = <String>[
    'flecha',
    'caja',
    'caja_punteada',
    'circulo',
    'linea',
    'linea_punteada',
    'linea_ondulada',
  ];

  factory FormaNotebook.fromJson(Map<String, dynamic> j) => FormaNotebook(
        id: aTexto(j['id']).isEmpty ? 'fm_0' : aTexto(j['id']),
        capaId: aTexto(j['capa_id']).isEmpty ? 'capa_1' : aTexto(j['capa_id']),
        tipo: tiposValidos.contains(aTexto(j['tipo'])) ? aTexto(j['tipo']) : 'flecha',
        color: aTexto(j['color']).isEmpty ? '#18181b' : aTexto(j['color']),
        grosor: aNumONulo(j['grosor']) ?? 2.5,
        x1: aNumONulo(j['x1']) ?? 0.1,
        y1: aNumONulo(j['y1']) ?? 0.1,
        x2: aNumONulo(j['x2']) ?? 0.4,
        y2: aNumONulo(j['y2']) ?? 0.2,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'capa_id': capaId,
        'tipo': tipo,
        'color': color,
        'grosor': grosor,
        'x1': double.parse(x1.toStringAsFixed(4)),
        'y1': double.parse(y1.toStringAsFixed(4)),
        'x2': double.parse(x2.toStringAsFixed(4)),
        'y2': double.parse(y2.toStringAsFixed(4)),
      };
}

class TextoNotebook {
  TextoNotebook({
    required this.id,
    this.capaId = 'capa_1',
    required this.estilo,
    this.fuente = 'manuscrita',
    this.negrita = false,
    this.cursiva = false,
    this.subrayado = false,
    required this.x,
    required this.y,
    required this.w,
    required this.texto,
    required this.colorTexto,
    required this.colorFondo,
    required this.tamano,
    required this.rotacion,
    this.lineaK,
  });

  final String id;
  String capaId;
  final String estilo; // 'texto' | 'etiqueta' | 'postit' | 'titulo'
  String fuente;
  bool negrita;
  bool cursiva;
  bool subrayado;
  double x;
  double y;
  double w;
  String texto;
  String colorTexto;
  String colorFondo;
  double tamano;
  double rotacion;
  int? lineaK;

  factory TextoNotebook.fromJson(Map<String, dynamic> j) => TextoNotebook(
        id: aTexto(j['id']).isEmpty ? 'tx_0' : aTexto(j['id']),
        capaId: aTexto(j['capa_id']).isEmpty ? 'capa_1' : aTexto(j['capa_id']),
        estilo: const ['texto', 'etiqueta', 'postit', 'titulo'].contains(aTexto(j['estilo']))
            ? aTexto(j['estilo'])
            : 'texto',
        fuente: FuenteNotebook.todas.any((f) => f.clave == aTexto(j['fuente']))
            ? aTexto(j['fuente'])
            : 'manuscrita',
        negrita: aBool(j['negrita']),
        cursiva: aBool(j['cursiva']),
        subrayado: aBool(j['subrayado']),
        x: aNumONulo(j['x']) ?? 0.12,
        y: aNumONulo(j['y']) ?? 0.14,
        w: aNumONulo(j['w']) ?? 0.44,
        texto: aTexto(j['texto']),
        colorTexto: aTexto(j['color_texto']).isEmpty ? '#18181b' : aTexto(j['color_texto']),
        colorFondo: aTexto(j['color_fondo']).isEmpty ? '#fde047' : aTexto(j['color_fondo']),
        tamano: aNumONulo(j['tamano']) ?? 18.0,
        rotacion: aNumONulo(j['rotacion']) ?? 0.0,
        lineaK: j['linea_k'] == null ? null : aInt(j['linea_k']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'capa_id': capaId,
        'estilo': estilo,
        'fuente': fuente,
        'negrita': negrita,
        'cursiva': cursiva,
        'subrayado': subrayado,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
        'w': double.parse(w.toStringAsFixed(4)),
        'texto': texto,
        'color_texto': colorTexto,
        'color_fondo': colorFondo,
        'tamano': tamano,
        'rotacion': rotacion,
        if (lineaK != null) 'linea_k': lineaK,
      };
}

class ImagenNotebook {
  ImagenNotebook({
    required this.id,
    this.capaId = 'capa_1',
    this.archivo,
    required this.url,
    this.rutaLocal,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.rotacion,
    required this.stickerBorde,
    this.recorteRect,
    this.recortePoligono,
  });

  final String id;
  String capaId;
  String? archivo;
  String url;
  String? rutaLocal;
  double x;
  double y;
  double w;
  double h;
  double rotacion;
  bool stickerBorde;
  List<double>? recorteRect; // [l, t, r, b] 0..1
  List<Offset>? recortePoligono; // [[x, y], ...] 0..1

  factory ImagenNotebook.fromJson(Map<String, dynamic> j) {
    List<double>? rect;
    if (j['recorte_rect'] is List && (j['recorte_rect'] as List).length == 4) {
      final l = j['recorte_rect'] as List;
      rect = [
        aNum(l[0]),
        aNum(l[1]),
        aNumONulo(l[2]) ?? 1.0,
        aNumONulo(l[3]) ?? 1.0,
      ];
    }
    List<Offset>? poly;
    if (j['recorte_poligono'] is List && (j['recorte_poligono'] as List).length >= 3) {
      poly = [
        for (final pt in j['recorte_poligono'] as List)
          if (pt is List && pt.length >= 2) Offset(aNum(pt[0]), aNum(pt[1])),
      ];
      if (poly.length < 3) poly = null;
    }
    return ImagenNotebook(
      id: aTexto(j['id']).isEmpty ? 'im_0' : aTexto(j['id']),
      capaId: aTexto(j['capa_id']).isEmpty ? 'capa_1' : aTexto(j['capa_id']),
      archivo: aTexto(j['archivo']).isEmpty ? null : aTexto(j['archivo']),
      url: aTexto(j['url']),
      rutaLocal: aTexto(j['ruta_local']).isEmpty ? null : aTexto(j['ruta_local']),
      x: aNumONulo(j['x']) ?? 0.2,
      y: aNumONulo(j['y']) ?? 0.2,
      w: aNumONulo(j['w']) ?? 0.36,
      h: aNumONulo(j['h']) ?? 0.26,
      rotacion: aNumONulo(j['rotacion']) ?? 0.0,
      stickerBorde: j['sticker_borde'] == null ? true : aBool(j['sticker_borde']),
      recorteRect: rect,
      recortePoligono: poly,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'capa_id': capaId,
        if (archivo != null) 'archivo': archivo,
        'url': url,
        if (rutaLocal != null) 'ruta_local': rutaLocal,
        'x': double.parse(x.toStringAsFixed(4)),
        'y': double.parse(y.toStringAsFixed(4)),
        'w': double.parse(w.toStringAsFixed(4)),
        'h': double.parse(h.toStringAsFixed(4)),
        'rotacion': rotacion,
        'sticker_borde': stickerBorde,
        'recorte_rect': recorteRect,
        'recorte_poligono': recortePoligono == null
            ? null
            : [
                for (final p in recortePoligono!)
                  [double.parse(p.dx.toStringAsFixed(4)), double.parse(p.dy.toStringAsFixed(4))],
              ],
      };
}

/// Sticker guardado en la biblioteca personal «Mis Stickers» para reutilizarlo en cualquier hoja o cuaderno.
class StickerGuardadoNotebook {
  StickerGuardadoNotebook({
    required this.id,
    this.clienteUuid,
    required this.titulo,
    this.archivo,
    required this.url,
    this.rutaLocal,
    this.stickerBorde = true,
    this.aspecto = 1.0,
    this.recorteRect,
    this.recortePoligono,
    this.pendienteSync = false,
  });

  int id;
  final String? clienteUuid;
  String titulo;
  String? archivo;
  String url;
  String? rutaLocal;
  bool stickerBorde;
  double aspecto;
  List<double>? recorteRect;
  List<Offset>? recortePoligono;
  bool pendienteSync;

  factory StickerGuardadoNotebook.fromJson(Map<String, dynamic> j) {
    List<double>? rect;
    if (j['recorte_rect'] is List && (j['recorte_rect'] as List).length == 4) {
      final l = j['recorte_rect'] as List;
      rect = [aNum(l[0]), aNum(l[1]), aNumONulo(l[2]) ?? 1.0, aNumONulo(l[3]) ?? 1.0];
    }
    List<Offset>? poly;
    if (j['recorte_poligono'] is List && (j['recorte_poligono'] as List).length >= 3) {
      poly = [
        for (final pt in j['recorte_poligono'] as List)
          if (pt is List && pt.length >= 2) Offset(aNum(pt[0]), aNum(pt[1])),
      ];
      if (poly.length < 3) poly = null;
    }
    return StickerGuardadoNotebook(
      id: aInt(j['id']),
      clienteUuid: aTexto(j['cliente_uuid']).isEmpty ? null : aTexto(j['cliente_uuid']),
      titulo: aTexto(j['titulo']).isEmpty ? 'Sticker' : aTexto(j['titulo']),
      archivo: aTexto(j['archivo']).isEmpty ? null : aTexto(j['archivo']),
      url: aTexto(j['url']),
      rutaLocal: aTexto(j['ruta_local']).isEmpty ? null : aTexto(j['ruta_local']),
      stickerBorde: j['sticker_borde'] == null ? true : aBool(j['sticker_borde']),
      aspecto: (aNumONulo(j['aspecto']) ?? 1.0).clamp(0.2, 4.0),
      recorteRect: rect,
      recortePoligono: poly,
      pendienteSync: aBool(j['_pendiente_sync']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (clienteUuid != null) 'cliente_uuid': clienteUuid,
        'titulo': titulo,
        if (archivo != null) 'archivo': archivo,
        'url': url,
        if (rutaLocal != null) 'ruta_local': rutaLocal,
        'sticker_borde': stickerBorde,
        'aspecto': double.parse(aspecto.toStringAsFixed(4)),
        'recorte_rect': recorteRect,
        'recorte_poligono': recortePoligono == null
            ? null
            : [
                for (final p in recortePoligono!)
                  [double.parse(p.dx.toStringAsFixed(4)), double.parse(p.dy.toStringAsFixed(4))],
              ],
        if (pendienteSync) '_pendiente_sync': true,
      };

  ImagenNotebook aImagenEnHoja({double x = 0.30, double y = 0.22}) {
    const w = 0.36;
    final h = ((w * aspecto) / GeometriaNotebook.aspectoHoja).clamp(0.08, 0.68);
    return ImagenNotebook(
      id: 'im_${DateTime.now().microsecondsSinceEpoch}',
      archivo: archivo,
      url: url,
      rutaLocal: rutaLocal,
      x: x,
      y: y,
      w: w,
      h: h,
      rotacion: 0.0,
      stickerBorde: stickerBorde,
      recorteRect: recorteRect == null ? null : List<double>.from(recorteRect!),
      recortePoligono: recortePoligono == null ? null : List<Offset>.from(recortePoligono!),
    );
  }
}

class LienzoNotebook {
  LienzoNotebook({
    this.coordV = 2,
    List<CapaNotebook>? capas,
    List<TrazoNotebook>? trazos,
    List<FormaNotebook>? formas,
    List<TextoNotebook>? textos,
    List<ImagenNotebook>? imagenes,
    TextoHojaNotebook? textoHoja,
    this.videoUrl = '',
  })  : capas = (capas == null || capas.isEmpty)
            ? <CapaNotebook>[CapaNotebook(id: 'capa_1', nombre: 'Capa 1', visible: true)]
            : capas,
        trazos = trazos ?? <TrazoNotebook>[],
        formas = formas ?? <FormaNotebook>[],
        textos = textos ?? <TextoNotebook>[],
        imagenes = imagenes ?? <ImagenNotebook>[],
        textoHoja = textoHoja ?? TextoHojaNotebook();

  int coordV;
  List<CapaNotebook> capas;
  List<TrazoNotebook> trazos;
  List<FormaNotebook> formas;
  List<TextoNotebook> textos;
  List<ImagenNotebook> imagenes;
  TextoHojaNotebook textoHoja;
  String videoUrl;

  bool capaVisible(String id) {
    final cp = capas.where((c) => c.id == id).firstOrNull;
    return cp == null ? true : cp.visible;
  }

  factory LienzoNotebook.fromJson(Map<String, dynamic> j) {
    final cv = aInt(j['coord_v']) <= 0 ? 1 : aInt(j['coord_v']);
    final cps = aListaDeMapas(j['capas']).map(CapaNotebook.fromJson).toList();
    var trs = aListaDeMapas(j['trazos']).map(TrazoNotebook.fromJson).toList();
    var fms = aListaDeMapas(j['formas']).map(FormaNotebook.fromJson).toList();
    final txs = aListaDeMapas(j['textos']).map(TextoNotebook.fromJson).toList();
    final ims = aListaDeMapas(j['imagenes']).map(ImagenNotebook.fromJson).toList();

    if (cv < 2) {
      final tieneYWebAntiguo = trs.any((t) => t.puntos.any((p) => p.dy > 1.02)) ||
          txs.any((tx) => tx.y > 1.02) ||
          ims.any((im) => (im.y + im.h) > 1.04);
      if (tieneYWebAntiguo) {
        const fc = 1.42;
        trs = [
          for (final t in trs)
            TrazoNotebook(
              id: t.id,
              capaId: t.capaId,
              tipo: t.tipo,
              color: t.color,
              grosor: t.grosor,
              puntos: [for (final p in t.puntos) Offset(p.dx, p.dy / fc)],
            ),
        ];
        fms = [
          for (final f in fms)
            FormaNotebook(
              id: f.id,
              capaId: f.capaId,
              tipo: f.tipo,
              color: f.color,
              grosor: f.grosor,
              x1: f.x1,
              y1: f.y1 / fc,
              x2: f.x2,
              y2: f.y2 / fc,
            ),
        ];
        for (final tx in txs) {
          tx.y = tx.y / fc;
        }
        for (final im in ims) {
          im.y = im.y / fc;
          im.h = im.h / fc;
        }
      }
    }

    return LienzoNotebook(
      coordV: 2,
      capas: cps.isEmpty ? [CapaNotebook(id: 'capa_1', nombre: 'Capa 1', visible: true)] : cps,
      trazos: trs,
      formas: fms,
      textos: txs,
      imagenes: ims,
      textoHoja: TextoHojaNotebook.fromJson(aMapa(j['texto_hoja'])),
      videoUrl: aTexto(j['video_url']),
    );
  }

  Map<String, dynamic> toJson() => {
        'coord_v': 2,
        'capas': [for (final c in capas) c.toJson()],
        'trazos': [for (final t in trazos) t.toJson()],
        'formas': [for (final f in formas) f.toJson()],
        'textos': [for (final tx in textos) tx.toJson()],
        'imagenes': [for (final im in imagenes) im.toJson()],
        'texto_hoja': textoHoja.toJson(),
        if (videoUrl.trim().isNotEmpty) 'video_url': videoUrl.trim(),
      };

  LienzoNotebook clonar() => LienzoNotebook.fromJson(toJson());
}

class PaginaNotebook {
  PaginaNotebook({
    required this.id,
    required this.cuadernoId,
    this.clienteUuid,
    required this.numero,
    required this.titulo,
    required this.colorPestana,
    required this.plantilla,
    required this.colorHoja,
    required this.lienzo,
    this.pendienteSync = false,
  });

  int id;
  int cuadernoId;
  final String? clienteUuid;
  int numero;
  String titulo;
  String colorPestana;
  String plantilla;
  String colorHoja;
  LienzoNotebook lienzo;
  bool pendienteSync;

  factory PaginaNotebook.fromJson(Map<String, dynamic> j) => PaginaNotebook(
        id: aInt(j['id']),
        cuadernoId: aInt(j['cuaderno_id']),
        clienteUuid: aTexto(j['cliente_uuid']).isEmpty ? null : aTexto(j['cliente_uuid']),
        numero: aInt(j['numero']) <= 0 ? 1 : aInt(j['numero']),
        titulo: aTexto(j['titulo']).isEmpty ? 'Página 1' : aTexto(j['titulo']),
        colorPestana: aTexto(j['color_pestana']).isEmpty ? '#ec4899' : aTexto(j['color_pestana']),
        plantilla: const ['rayado', 'cuadricula', 'puntos', 'cornell', 'blanco'].contains(aTexto(j['plantilla']))
            ? aTexto(j['plantilla'])
            : 'rayado',
        colorHoja: aTexto(j['color_hoja']).isEmpty ? '#fbf8f1' : aTexto(j['color_hoja']),
        lienzo: LienzoNotebook.fromJson(aMapa(j['lienzo'])),
        pendienteSync: aBool(j['_pendiente_sync']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cuaderno_id': cuadernoId,
        if (clienteUuid != null) 'cliente_uuid': clienteUuid,
        'numero': numero,
        'titulo': titulo,
        'color_pestana': colorPestana,
        'plantilla': plantilla,
        'color_hoja': colorHoja,
        'lienzo': lienzo.toJson(),
        if (pendienteSync) '_pendiente_sync': true,
      };
}

class CuadernoNotebook {
  CuadernoNotebook({
    required this.id,
    this.clienteUuid,
    required this.titulo,
    required this.colorPortada,
    required this.icono,
    required this.fijado,
    required this.paginas,
    this.pendienteSync = false,
  });

  int id;
  final String? clienteUuid;
  String titulo;
  String colorPortada;
  String icono;
  bool fijado;
  List<PaginaNotebook> paginas;
  bool pendienteSync;

  factory CuadernoNotebook.fromJson(Map<String, dynamic> j) => CuadernoNotebook(
        id: aInt(j['id']),
        clienteUuid: aTexto(j['cliente_uuid']).isEmpty ? null : aTexto(j['cliente_uuid']),
        titulo: aTexto(j['titulo']).isEmpty ? 'Mi cuaderno' : aTexto(j['titulo']),
        colorPortada: aTexto(j['color_portada']).isEmpty ? 'lavanda' : aTexto(j['color_portada']),
        icono: aTexto(j['icono']).isEmpty ? '📓' : aTexto(j['icono']),
        fijado: aBool(j['fijado']),
        paginas: aListaDeMapas(j['paginas']).map(PaginaNotebook.fromJson).toList(),
        pendienteSync: aBool(j['_pendiente_sync']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (clienteUuid != null) 'cliente_uuid': clienteUuid,
        'titulo': titulo,
        'color_portada': colorPortada,
        'icono': icono,
        'fijado': fijado,
        'paginas': [for (final p in paginas) p.toJson()],
        if (pendienteSync) '_pendiente_sync': true,
      };
}

/// Persistencia local y sincronización 100 % sin conexión para «Notebook Digital» + «Mis Stickers».
class NotebookOffline {
  NotebookOffline._();

  static final NotebookOffline instancia = NotebookOffline._();

  static const pestanasHex = <String>[
    '#ec4899',
    '#8b5cf6',
    '#3b82f6',
    '#10b981',
    '#f59e0b',
    '#ef4444',
    '#14b8a6',
    '#6366f1',
  ];

  Future<List<CuadernoNotebook>> listar(int uid) async {
    final pkg = await AgendaOffline.instancia.leerPaquete(uid);
    return aListaDeMapas(pkg['cuadernos']).map(CuadernoNotebook.fromJson).toList();
  }

  Future<List<StickerGuardadoNotebook>> listarStickers(int uid) async {
    final pkg = await AgendaOffline.instancia.leerPaquete(uid);
    return aListaDeMapas(pkg['stickers']).map(StickerGuardadoNotebook.fromJson).toList();
  }

  Future<StickerGuardadoNotebook> guardarSticker(
    Api api,
    int uid, {
    File? archivoOrigen,
    String? archivoServidor,
    String? urlServidor,
    String? rutaLocalExistente,
    String titulo = 'Sticker',
    bool stickerBorde = true,
    double aspecto = 1.0,
    List<double>? recorteRect,
    List<Offset>? recortePoligono,
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final stickers = aListaDeMapas(p['stickers']);
    final ahoraUs = DateTime.now().microsecondsSinceEpoch;
    final uuid = 'nbs_${uid}_$ahoraUs';

    var rutaLocalFinal = rutaLocalExistente;
    if (archivoOrigen != null && archivoOrigen.existsSync()) {
      final dirBase = await AgendaOffline.instancia.carpetaUsuario();
      if (dirBase != null) {
        final sub = Directory('${dirBase.path}/nb_img');
        if (!sub.existsSync()) sub.createSync(recursive: true);
        final ext = archivoOrigen.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
        final copia = File('${sub.path}/stk_$ahoraUs.$ext');
        archivoOrigen.copySync(copia.path);
        rutaLocalFinal = copia.path;
      } else {
        rutaLocalFinal = archivoOrigen.path;
      }
    }

    var archivoRem = archivoServidor;
    var urlRem = urlServidor ?? '';

    try {
      if ((archivoRem ?? '').isEmpty && (rutaLocalFinal ?? '').isNotEmpty) {
        final f = File(rutaLocalFinal!);
        if (f.existsSync()) {
          final rUp = exigirExito(await api.formulario(
            '/mi-panel/agenda/notebook/imagen',
            campos: const {},
            archivo: f,
            campoArchivo: 'imagen',
            nombre: f.path.split(Platform.pathSeparator).last,
            tipo: f.path.endsWith('.png') ? 'image/png' : 'image/jpeg',
          ));
          archivoRem = aTexto(rUp['archivo']).isEmpty ? null : aTexto(rUp['archivo']);
          urlRem = aTexto(rUp['url']);
        }
      }

      if ((archivoRem ?? '').isNotEmpty) {
        final payload = <String, dynamic>{
          'cliente_uuid': uuid,
          'titulo': titulo,
          'archivo': archivoRem,
          'sticker_borde': stickerBorde,
          'aspecto': double.parse(aspecto.toStringAsFixed(4)),
          'recorte_rect': recorteRect,
          'recorte_poligono': recortePoligono == null
              ? null
              : [
                  for (final pt in recortePoligono)
                    [double.parse(pt.dx.toStringAsFixed(4)), double.parse(pt.dy.toStringAsFixed(4))],
                ],
        };
        final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/sticker', payload));
        final guardado = StickerGuardadoNotebook.fromJson(aMapa(r['sticker']))..rutaLocal = rutaLocalFinal;
        stickers.insert(0, guardado.toJson());
        p['stickers'] = stickers;
        await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
        return guardado;
      }
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    } catch (_) {}

    // Guardado 100 % sin internet en el teléfono, encolado para cuando regrese la señal.
    final idLocal = -(ahoraUs % 700000000) - 1;
    final stkLocal = StickerGuardadoNotebook(
      id: idLocal,
      clienteUuid: uuid,
      titulo: titulo,
      archivo: archivoRem,
      url: urlRem,
      rutaLocal: rutaLocalFinal,
      stickerBorde: stickerBorde,
      aspecto: aspecto,
      recorteRect: recorteRect,
      recortePoligono: recortePoligono,
      pendienteSync: true,
    );
    stickers.insert(0, stkLocal.toJson());
    final cola = aListaDeMapas(p['cola'])
      ..add({
        'accion': 'nb_sticker',
        'id_local': idLocal,
        'cliente_uuid': uuid,
        'sticker': stkLocal.toJson(),
      });
    p['stickers'] = stickers;
    p['cola'] = cola;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    return stkLocal;
  }

  Future<void> eliminarSticker(Api api, int uid, int stickerId, {AlmacenLocal? local}) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final stickers = aListaDeMapas(p['stickers'])..removeWhere((x) => aInt(x['id']) == stickerId);
    final cola = aListaDeMapas(p['cola']);

    if (stickerId < 0) {
      cola.removeWhere((op) => aTexto(op['accion']) == 'nb_sticker' && aInt(op['id_local']) == stickerId);
      p['stickers'] = stickers;
      p['cola'] = cola;
      await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
      return;
    }

    p['stickers'] = stickers;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    try {
      await api.postJson('/mi-panel/agenda/notebook/sticker/$stickerId/eliminar', const {});
      return;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }
    cola.add({'accion': 'nb_eliminar_sticker', 'id': stickerId});
    p['cola'] = cola;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
  }

  Future<CuadernoNotebook> guardarCuaderno(
    Api api,
    int uid, {
    int? id,
    String? clienteUuid,
    required String titulo,
    String colorPortada = 'lavanda',
    String icono = '📓',
    String plantillaInicial = 'rayado',
    String colorHojaInicial = '#fbf8f1',
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final cuadernos = aListaDeMapas(p['cuadernos']);
    final ahoraUs = DateTime.now().microsecondsSinceEpoch;
    final uuid = (clienteUuid ?? '').isNotEmpty ? clienteUuid! : 'nbc_${uid}_$ahoraUs';
    final pagUuid = 'nbp_${uid}_${ahoraUs + 1}';

    final payload = <String, dynamic>{
      if (id != null && id > 0) 'id': id,
      'cliente_uuid': uuid,
      'pagina_inicial_uuid': pagUuid,
      'titulo': titulo,
      'color_portada': colorPortada,
      'icono': icono,
      'plantilla_inicial': plantillaInicial,
      'color_hoja_inicial': colorHojaInicial,
    };

    try {
      final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/cuaderno', payload));
      final guardado = CuadernoNotebook.fromJson(aMapa(r['cuaderno']));
      final idx = cuadernos.indexWhere((x) => aInt(x['id']) == guardado.id || aTexto(x['cliente_uuid']) == uuid);
      if (idx >= 0) {
        cuadernos[idx] = guardado.toJson();
      } else {
        cuadernos.insert(0, guardado.toJson());
      }
      p['cuadernos'] = cuadernos;
      await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
      return guardado;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }

    final idLocal = (id != null && id != 0) ? id : -(ahoraUs % 900000000);
    final idxExist = cuadernos.indexWhere((x) => aInt(x['id']) == idLocal || aTexto(x['cliente_uuid']) == uuid);
    CuadernoNotebook localCuad;
    if (idxExist >= 0) {
      final prev = CuadernoNotebook.fromJson(cuadernos[idxExist]);
      prev.titulo = titulo;
      prev.colorPortada = colorPortada;
      prev.icono = icono;
      prev.pendienteSync = true;
      localCuad = prev;
      cuadernos[idxExist] = localCuad.toJson();
    } else {
      final pagLocal = PaginaNotebook(
        id: -(ahoraUs % 800000000) - 1,
        cuadernoId: idLocal,
        clienteUuid: pagUuid,
        numero: 1,
        titulo: 'Página 1',
        colorPestana: pestanasHex.first,
        plantilla: plantillaInicial,
        colorHoja: colorHojaInicial,
        lienzo: LienzoNotebook(),
        pendienteSync: true,
      );
      localCuad = CuadernoNotebook(
        id: idLocal,
        clienteUuid: uuid,
        titulo: titulo,
        colorPortada: colorPortada,
        icono: icono,
        fijado: false,
        paginas: [pagLocal],
        pendienteSync: true,
      );
      cuadernos.insert(0, localCuad.toJson());
    }

    final cola = aListaDeMapas(p['cola']);
    cola.removeWhere((op) => aTexto(op['accion']) == 'nb_cuaderno' && aTexto(op['cliente_uuid']) == uuid);
    cola.add({
      'accion': 'nb_cuaderno',
      'id_local': idLocal,
      'cliente_uuid': uuid,
      'payload': payload,
    });
    p['cuadernos'] = cuadernos;
    p['cola'] = cola;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    return localCuad;
  }

  Future<void> eliminarCuaderno(Api api, int uid, int cuadernoId, {AlmacenLocal? local}) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final cuadernos = aListaDeMapas(p['cuadernos'])..removeWhere((x) => aInt(x['id']) == cuadernoId);
    final cola = aListaDeMapas(p['cola']);

    if (cuadernoId < 0) {
      cola.removeWhere((op) => aInt(op['id_local']) == cuadernoId || aInt(aMapa(op['payload'])['cuaderno_id']) == cuadernoId);
      p['cuadernos'] = cuadernos;
      p['cola'] = cola;
      await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
      return;
    }

    p['cuadernos'] = cuadernos;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    try {
      await api.postJson('/mi-panel/agenda/notebook/cuaderno/$cuadernoId/eliminar', const {});
      return;
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
    }

    cola.add({'accion': 'nb_eliminar_cuaderno', 'id': cuadernoId});
    p['cola'] = cola;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
  }

  Future<PaginaNotebook> guardarPagina(
    Api api,
    int uid,
    PaginaNotebook pagina, {
    String? cuadernoUuid,
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final cuadernos = aListaDeMapas(p['cuadernos']);
    final cIdx = cuadernos.indexWhere((c) => aInt(c['id']) == pagina.cuadernoId);
    final cUuid = cuadernoUuid ?? (cIdx >= 0 ? aTexto(cuadernos[cIdx]['cliente_uuid']) : '');
    final ahoraUs = DateTime.now().microsecondsSinceEpoch;
    final pUuid = (pagina.clienteUuid ?? '').isNotEmpty ? pagina.clienteUuid! : 'nbp_${uid}_$ahoraUs';

    if (pagina.id == 0) {
      pagina.id = -(ahoraUs % 850000000);
    }

    if (cIdx >= 0) {
      final cuad = CuadernoNotebook.fromJson(cuadernos[cIdx]);
      final pIdx = cuad.paginas.indexWhere((x) => x.id == pagina.id || (x.clienteUuid != null && x.clienteUuid == pUuid));
      final copiaLocal = PaginaNotebook(
        id: pagina.id,
        cuadernoId: pagina.cuadernoId,
        clienteUuid: pUuid,
        numero: pagina.numero,
        titulo: pagina.titulo,
        colorPestana: pagina.colorPestana,
        plantilla: pagina.plantilla,
        colorHoja: pagina.colorHoja,
        lienzo: pagina.lienzo.clonar(),
        pendienteSync: true,
      );
      if (pIdx >= 0) {
        cuad.paginas[pIdx] = copiaLocal;
      } else {
        cuad.paginas.add(copiaLocal);
      }
      cuadernos[cIdx] = cuad.toJson();
      p['cuadernos'] = cuadernos;
      await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
    }

    if (pagina.cuadernoId > 0) {
      try {
        await _subirImagenesPendientesDeLienzo(api, pagina.lienzo);
        final payload = <String, dynamic>{
          if (pagina.id > 0) 'id': pagina.id,
          'cuaderno_id': pagina.cuadernoId,
          if (cUuid.isNotEmpty) 'cuaderno_uuid': cUuid,
          'cliente_uuid': pUuid,
          'numero': pagina.numero,
          'titulo': pagina.titulo,
          'color_pestana': pagina.colorPestana,
          'plantilla': pagina.plantilla,
          'color_hoja': pagina.colorHoja,
          'lienzo': pagina.lienzo.toJson(),
        };
        final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/pagina', payload));
        final remota = PaginaNotebook.fromJson(aMapa(r['pagina']));
        for (final imRem in remota.lienzo.imagenes) {
          final imLoc = pagina.lienzo.imagenes.where((x) => x.id == imRem.id).firstOrNull;
          if (imLoc?.rutaLocal != null) imRem.rutaLocal = imLoc!.rutaLocal;
        }
        final pRef = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
        final cuadsRef = aListaDeMapas(pRef['cuadernos']);
        final ci = cuadsRef.indexWhere((c) => aInt(c['id']) == remota.cuadernoId);
        if (ci >= 0) {
          final cuad = CuadernoNotebook.fromJson(cuadsRef[ci]);
          final pi = cuad.paginas.indexWhere((x) => x.id == pagina.id || x.id == remota.id || x.clienteUuid == pUuid);
          if (pi >= 0) {
            cuad.paginas[pi] = remota;
          } else {
            cuad.paginas.add(remota);
          }
          cuadsRef[ci] = cuad.toJson();
          pRef['cuadernos'] = cuadsRef;
          await AgendaOffline.instancia.guardarPaqueteExterno(uid, pRef);
        }
        return remota;
      } on ApiError catch (e) {
        if (!e.sinRed) rethrow;
      }
    }

    final pCola = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final cola = aListaDeMapas(pCola['cola']);
    cola.removeWhere((op) => aTexto(op['accion']) == 'nb_pagina' && aTexto(op['cliente_uuid']) == pUuid);
    cola.add({
      'accion': 'nb_pagina',
      'id_local': pagina.id,
      'cliente_uuid': pUuid,
      'cuaderno_id': pagina.cuadernoId,
      'cuaderno_uuid': cUuid,
      'pagina': PaginaNotebook(
        id: pagina.id,
        cuadernoId: pagina.cuadernoId,
        clienteUuid: pUuid,
        numero: pagina.numero,
        titulo: pagina.titulo,
        colorPestana: pagina.colorPestana,
        plantilla: pagina.plantilla,
        colorHoja: pagina.colorHoja,
        lienzo: pagina.lienzo.clonar(),
        pendienteSync: true,
      ).toJson(),
    });
    pCola['cola'] = cola;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, pCola);
    await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    return pagina..pendienteSync = true;
  }

  Future<CuadernoNotebook?> eliminarPagina(
    Api api,
    int uid,
    PaginaNotebook pagina, {
    AlmacenLocal? local,
  }) async {
    final p = Map<String, dynamic>.from(await AgendaOffline.instancia.leerPaquete(uid));
    final cuadernos = aListaDeMapas(p['cuadernos']);
    final ci = cuadernos.indexWhere((c) => aInt(c['id']) == pagina.cuadernoId);
    if (ci < 0) return null;

    final cuad = CuadernoNotebook.fromJson(cuadernos[ci]);
    if (cuad.paginas.length <= 1) {
      cuad.paginas.first.lienzo = LienzoNotebook();
      cuad.paginas.first.titulo = 'Página 1';
      await guardarPagina(api, uid, cuad.paginas.first, local: local);
      return cuad;
    }

    cuad.paginas.removeWhere((x) => x.id == pagina.id);
    for (var i = 0; i < cuad.paginas.length; i++) {
      cuad.paginas[i].numero = i + 1;
    }
    cuadernos[ci] = cuad.toJson();
    p['cuadernos'] = cuadernos;
    await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);

    if (pagina.id > 0) {
      try {
        final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/pagina/${pagina.id}/eliminar', const {}));
        final rem = CuadernoNotebook.fromJson(aMapa(r['cuaderno']));
        cuadernos[ci] = rem.toJson();
        p['cuadernos'] = cuadernos;
        await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
        return rem;
      } on ApiError catch (e) {
        if (!e.sinRed) rethrow;
      }
      final cola = aListaDeMapas(p['cola'])..add({'accion': 'nb_eliminar_pagina', 'id': pagina.id});
      p['cola'] = cola;
      await AgendaOffline.instancia.guardarPaqueteExterno(uid, p);
      await local?.guardar('u_${uid}_hay_cola_agenda', '1');
    }
    return cuad;
  }

  /// Guarda una copia privada de la foto en el teléfono para uso instantáneo sin internet y, si hay señal, la sube.
  Future<ImagenNotebook> prepararImagenParaHoja(Api api, int uid, File origen) async {
    final dirBase = await AgendaOffline.instancia.carpetaUsuario();
    String rutaFinal = origen.path;
    if (dirBase != null) {
      final sub = Directory('${dirBase.path}/nb_img');
      if (!sub.existsSync()) sub.createSync(recursive: true);
      final ext = origen.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
      final copia = File('${sub.path}/loc_${DateTime.now().microsecondsSinceEpoch}.$ext');
      origen.copySync(copia.path);
      rutaFinal = copia.path;
    }

    String? archivoRemoto;
    String urlRemota = '';
    try {
      final r = exigirExito(await api.formulario(
        '/mi-panel/agenda/notebook/imagen',
        campos: const {},
        archivo: File(rutaFinal),
        campoArchivo: 'imagen',
        nombre: rutaFinal.split(Platform.pathSeparator).last,
        tipo: rutaFinal.endsWith('.png') ? 'image/png' : 'image/jpeg',
      ));
      archivoRemoto = aTexto(r['archivo']).isEmpty ? null : aTexto(r['archivo']);
      urlRemota = aTexto(r['url']);
    } catch (_) {}

    return ImagenNotebook(
      id: 'im_${DateTime.now().microsecondsSinceEpoch}',
      archivo: archivoRemoto,
      url: urlRemota,
      rutaLocal: rutaFinal,
      x: 0.28,
      y: 0.20,
      w: 0.36,
      h: 0.26,
      rotacion: 0,
      stickerBorde: true,
    );
  }

  Future<void> _subirImagenesPendientesDeLienzo(Api api, LienzoNotebook lienzo) async {
    for (final im in lienzo.imagenes) {
      if ((im.archivo ?? '').isEmpty && (im.rutaLocal ?? '').isNotEmpty) {
        final f = File(im.rutaLocal!);
        if (!f.existsSync()) continue;
        final r = exigirExito(await api.formulario(
          '/mi-panel/agenda/notebook/imagen',
          campos: const {},
          archivo: f,
          campoArchivo: 'imagen',
          nombre: f.path.split(Platform.pathSeparator).last,
          tipo: f.path.endsWith('.png') ? 'image/png' : 'image/jpeg',
        ));
        im.archivo = aTexto(r['archivo']).isEmpty ? null : aTexto(r['archivo']);
        im.url = aTexto(r['url']);
      }
    }
  }

  /// Ejecutado por `AgendaOffline.sincronizarColaPendiente` para subir operaciones de Notebook y Stickers al reconectar.
  Future<bool> procesarOperacionCola(
    Api api,
    Map<String, dynamic> op,
    List<Map<String, dynamic>> cuadernos, {
    List<Map<String, dynamic>>? stickers,
  }) async {
    final acc = aTexto(op['accion']);
    if (acc == 'nb_cuaderno') {
      final pl = Map<String, dynamic>.from(aMapa(op['payload']))..remove('id');
      final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/cuaderno', pl));
      final rem = CuadernoNotebook.fromJson(aMapa(r['cuaderno']));
      final idLoc = aInt(op['id_local']);
      final cu = aTexto(op['cliente_uuid']);
      final idx = cuadernos.indexWhere((x) => aInt(x['id']) == idLoc || aTexto(x['cliente_uuid']) == cu);
      if (idx >= 0) {
        cuadernos[idx] = rem.toJson();
      } else {
        cuadernos.insert(0, rem.toJson());
      }
      return true;
    }
    if (acc == 'nb_pagina') {
      final pag = PaginaNotebook.fromJson(aMapa(op['pagina']));
      await _subirImagenesPendientesDeLienzo(api, pag.lienzo);
      final cUuid = aTexto(op['cuaderno_uuid']);
      var cIdReal = pag.cuadernoId;
      if (cIdReal <= 0 && cUuid.isNotEmpty) {
        final cMatch = cuadernos.where((c) => aTexto(c['cliente_uuid']) == cUuid).firstOrNull;
        if (cMatch != null) cIdReal = aInt(cMatch['id']);
      }
      final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/pagina', {
        if (pag.id > 0) 'id': pag.id,
        if (cIdReal > 0) 'cuaderno_id': cIdReal,
        if (cUuid.isNotEmpty) 'cuaderno_uuid': cUuid,
        if (pag.clienteUuid != null) 'cliente_uuid': pag.clienteUuid,
        'numero': pag.numero,
        'titulo': pag.titulo,
        'color_pestana': pag.colorPestana,
        'plantilla': pag.plantilla,
        'color_hoja': pag.colorHoja,
        'lienzo': pag.lienzo.toJson(),
      }));
      final remPag = PaginaNotebook.fromJson(aMapa(r['pagina']));
      final ci = cuadernos.indexWhere((c) => aInt(c['id']) == remPag.cuadernoId || (cUuid.isNotEmpty && aTexto(c['cliente_uuid']) == cUuid));
      if (ci >= 0) {
        final cuad = CuadernoNotebook.fromJson(cuadernos[ci]);
        final pi = cuad.paginas.indexWhere((x) => x.id == pag.id || x.id == remPag.id || x.clienteUuid == pag.clienteUuid);
        if (pi >= 0) {
          cuad.paginas[pi] = remPag;
        } else {
          cuad.paginas.add(remPag);
        }
        cuadernos[ci] = cuad.toJson();
      }
      return true;
    }
    if (acc == 'nb_sticker') {
      final stk = StickerGuardadoNotebook.fromJson(aMapa(op['sticker']));
      if ((stk.archivo ?? '').isEmpty && (stk.rutaLocal ?? '').isNotEmpty) {
        final f = File(stk.rutaLocal!);
        if (f.existsSync()) {
          final rUp = exigirExito(await api.formulario(
            '/mi-panel/agenda/notebook/imagen',
            campos: const {},
            archivo: f,
            campoArchivo: 'imagen',
            nombre: f.path.split(Platform.pathSeparator).last,
            tipo: f.path.endsWith('.png') ? 'image/png' : 'image/jpeg',
          ));
          stk.archivo = aTexto(rUp['archivo']).isEmpty ? null : aTexto(rUp['archivo']);
          stk.url = aTexto(rUp['url']);
        }
      }
      if ((stk.archivo ?? '').isEmpty) return true;
      final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/sticker', {
        if (stk.clienteUuid != null) 'cliente_uuid': stk.clienteUuid,
        'titulo': stk.titulo,
        'archivo': stk.archivo,
        'sticker_borde': stk.stickerBorde,
        'aspecto': stk.aspecto,
        'recorte_rect': stk.recorteRect,
        'recorte_poligono': stk.recortePoligono == null
            ? null
            : [
                for (final p in stk.recortePoligono!)
                  [double.parse(p.dx.toStringAsFixed(4)), double.parse(p.dy.toStringAsFixed(4))],
              ],
      }));
      final remStk = StickerGuardadoNotebook.fromJson(aMapa(r['sticker']))..rutaLocal = stk.rutaLocal;
      if (stickers != null) {
        final idx = stickers.indexWhere((x) => aInt(x['id']) == aInt(op['id_local']) || aTexto(x['cliente_uuid']) == stk.clienteUuid);
        if (idx >= 0) {
          stickers[idx] = remStk.toJson();
        } else {
          stickers.insert(0, remStk.toJson());
        }
      }
      return true;
    }
    if (acc == 'nb_eliminar_sticker') {
      await api.postJson('/mi-panel/agenda/notebook/sticker/${aInt(op['id'])}/eliminar', const {});
      return true;
    }
    if (acc == 'nb_eliminar_cuaderno') {
      await api.postJson('/mi-panel/agenda/notebook/cuaderno/${aInt(op['id'])}/eliminar', const {});
      return true;
    }
    if (acc == 'nb_eliminar_pagina') {
      await api.postJson('/mi-panel/agenda/notebook/pagina/${aInt(op['id'])}/eliminar', const {});
      return true;
    }
    return false;
  }

  /// Distancia isotrópica en unidades de ancho de hoja (`1 : 1.40`).
  static double distIsotropica(Offset a, Offset b) {
    final dx = a.dx - b.dx;
    final dy = (a.dy - b.dy) * GeometriaNotebook.aspectoHoja;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Borrador de precisión por partes: divide las polilíneas exactamente donde pasa el borrador,
  /// sin eliminar toda la raya de un solo golpe (salvo que `modoTrazoEntero` sea true).
  static bool borrarPorPartes(
    LienzoNotebook lienzo,
    Offset punto, {
    double radio = 0.026,
    bool modoTrazoEntero = false,
    bool soloResaltador = false,
  }) {
    final rY = radio / GeometriaNotebook.aspectoHoja;
    var cambio = false;

    if (modoTrazoEntero) {
      final antes = lienzo.trazos.length;
      lienzo.trazos.removeWhere((tr) {
        if (soloResaltador && tr.tipo != 'resaltador') return false;
        return tr.puntos.any((pt) => distIsotropica(pt, punto) < radio);
      });
      if (lienzo.trazos.length != antes) cambio = true;
    } else {
      final nuevos = <TrazoNotebook>[];
      final pasoMax = math.max(0.0035, radio * 0.28);

      for (final tr in lienzo.trazos) {
        if (soloResaltador && tr.tipo != 'resaltador') {
          nuevos.add(tr);
          continue;
        }
        final pts = tr.puntos;
        if (pts.isEmpty) continue;

        var minX = 2.0, maxX = -1.0, minY = 2.0, maxY = -1.0;
        for (final pt in pts) {
          if (pt.dx < minX) minX = pt.dx;
          if (pt.dx > maxX) maxX = pt.dx;
          if (pt.dy < minY) minY = pt.dy;
          if (pt.dy > maxY) maxY = pt.dy;
        }
        if (punto.dx < minX - radio ||
            punto.dx > maxX + radio ||
            punto.dy < minY - rY ||
            punto.dy > maxY + rY) {
          nuevos.add(tr);
          continue;
        }

        if (pts.length == 1) {
          if (distIsotropica(pts.first, punto) >= radio) {
            nuevos.add(tr);
          } else {
            cambio = true;
          }
          continue;
        }

        final muestras = <Offset>[];
        for (var i = 0; i < pts.length - 1; i++) {
          final a = pts[i];
          final b = pts[i + 1];
          if (i == 0) muestras.add(a);
          final segMinX = math.min(a.dx, b.dx) - radio;
          final segMaxX = math.max(a.dx, b.dx) + radio;
          final segMinY = math.min(a.dy, b.dy) - rY;
          final segMaxY = math.max(a.dy, b.dy) + rY;

          if (punto.dx >= segMinX &&
              punto.dx <= segMaxX &&
              punto.dy >= segMinY &&
              punto.dy <= segMaxY) {
            final dSeg = distIsotropica(a, b);
            final pasos = (dSeg / pasoMax).ceil().clamp(1, 48);
            for (var s = 1; s <= pasos; s++) {
              final u = s / pasos;
              muestras.add(Offset(a.dx + (b.dx - a.dx) * u, a.dy + (b.dy - a.dy) * u));
            }
          } else {
            muestras.add(b);
          }
        }

        var tocado = false;
        final fragmentos = <List<Offset>>[];
        var actual = <Offset>[];
        for (final pt in muestras) {
          if (distIsotropica(pt, punto) < radio) {
            tocado = true;
            if (actual.length >= 2) fragmentos.add(actual);
            actual = <Offset>[];
          } else {
            actual.add(pt);
          }
        }
        if (actual.length >= 2) fragmentos.add(actual);

        if (!tocado) {
          nuevos.add(tr);
        } else {
          cambio = true;
          for (var fIdx = 0; fIdx < fragmentos.length; fIdx++) {
            nuevos.add(TrazoNotebook(
              id: fIdx == 0 ? tr.id : '${tr.id}_p${fIdx}_${DateTime.now().microsecondsSinceEpoch % 1000}',
              tipo: tr.tipo,
              color: tr.color,
              grosor: tr.grosor,
              puntos: fragmentos[fIdx],
            ));
          }
        }
      }
      if (cambio) lienzo.trazos = nuevos;
    }

    if (!soloResaltador) {
      final antesF = lienzo.formas.length;
      lienzo.formas.removeWhere((fm) {
        final c = Offset((fm.x1 + fm.x2) / 2, (fm.y1 + fm.y2) / 2);
        return distIsotropica(Offset(fm.x1, fm.y1), punto) < radio ||
            distIsotropica(Offset(fm.x2, fm.y2), punto) < radio ||
            distIsotropica(c, punto) < radio * 1.35;
      });
      if (lienzo.formas.length != antesF) cambio = true;
    }

    return cambio;
  }

  /// Suavizado caligráfico de curvas (Chaikin) para que escribir con dedo o pencil se vea limpio.
  static List<Offset> suavizarChaikin(List<Offset> pts) {
    if (pts.length < 3) return pts;
    final out = <Offset>[pts.first];
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      out.add(Offset(0.75 * p0.dx + 0.25 * p1.dx, 0.75 * p0.dy + 0.25 * p1.dy));
      out.add(Offset(0.25 * p0.dx + 0.75 * p1.dx, 0.25 * p0.dy + 0.75 * p1.dy));
    }
    out.add(pts.last);
    return out;
  }

  /// Reconoce trazos manuscritos enviando geometría canónica `600 × 840` + marcas de tiempo relativas `[xs, ys, ts]`.
  Future<({String texto, List<String> candidatos})?> reconocerTrazoManoAlzada(
    Api api,
    List<TrazoNotebook> trazos, {
    Map<String, List<int>>? tiemposPorId,
    String? contextoPrevio,
  }) async {
    if (trazos.isEmpty) return null;
    const ancho = 600;
    const alto = 840;
    final ink = <List<dynamic>>[];
    for (final tr in trazos) {
      if (tr.puntos.isEmpty) continue;
      final xs = <int>[for (final p in tr.puntos) (p.dx * ancho).round()];
      final ys = <int>[for (final p in tr.puntos) (p.dy * alto).round()];
      final ts = tiemposPorId?[tr.id];
      if (ts != null && ts.length == xs.length) {
        ink.add([xs, ys, ts]);
      } else {
        ink.add([xs, ys]);
      }
    }
    if (ink.isEmpty) return null;
    try {
      final r = exigirExito(await api.postJson('/mi-panel/agenda/notebook/reconocer-trazo', {
        'ink': ink,
        'ancho': ancho,
        'alto': alto,
        'idioma': 'es',
        if ((contextoPrevio ?? '').trim().isNotEmpty) 'contexto_previo': contextoPrevio!.trim(),
      }));
      final txt = aTexto(r['texto']).trim();
      if (txt.isEmpty) return null;
      final cands = <String>[
        if (r['candidatos'] is List)
          for (final c in r['candidatos'] as List)
            if (aTexto(c).trim().isNotEmpty) aTexto(c).trim(),
      ];
      return (texto: txt, candidatos: cands.isEmpty ? <String>[txt] : cands);
    } catch (_) {
      return null;
    }
  }
}
