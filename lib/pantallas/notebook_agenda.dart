import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/agenda_offline.dart';
import '../api/api.dart';
import '../api/notebook_offline.dart';
import '../estado/app_estado.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/ficha_comun.dart' show avisoCorto;

class _PortadaNotebook {
  const _PortadaNotebook({
    required this.clave,
    required this.nombre,
    required this.fondo,
    required this.lomo,
    required this.cinta,
    required this.tinta,
  });

  final String clave;
  final String nombre;
  final Color fondo;
  final Color lomo;
  final Color cinta;
  final Color tinta;

  static const todas = <_PortadaNotebook>[
    _PortadaNotebook(
      clave: 'lavanda',
      nombre: 'Lavanda',
      fondo: Color(0xFF5B4BC4),
      lomo: Color(0xFF3E3192),
      cinta: Color(0xFFF472B6),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'cuarzo',
      nombre: 'Cuarzo',
      fondo: Color(0xFFBE123C),
      lomo: Color(0xFF881337),
      cinta: Color(0xFFFDE047),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'oceano',
      nombre: 'Océano',
      fondo: Color(0xFF1F5F8B),
      lomo: Color(0xFF153E5C),
      cinta: Color(0xFF38BDF8),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'salvia',
      nombre: 'Salvia',
      fondo: Color(0xFF3B6E52),
      lomo: Color(0xFF264A36),
      cinta: Color(0xFFA7F3D0),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'terracota',
      nombre: 'Terracota',
      fondo: Color(0xFFC85A32),
      lomo: Color(0xFF8C3B1E),
      cinta: Color(0xFFFDE68A),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'grafito',
      nombre: 'Grafito',
      fondo: Color(0xFF27272A),
      lomo: Color(0xFF09090B),
      cinta: Color(0xFFF472B6),
      tinta: Colors.white,
    ),
  ];

  static _PortadaNotebook deClave(String clave) =>
      todas.firstWhere((p) => p.clave == clave, orElse: () => todas.first);
}

const _plantillasPapel = <({String clave, String nombre})>[
  (clave: 'rayado', nombre: 'Rayado'),
  (clave: 'cuadricula', nombre: 'Cuadrícula'),
  (clave: 'puntos', nombre: 'Puntos'),
  (clave: 'cornell', nombre: 'Cornell'),
  (clave: 'blanco', nombre: 'Liso'),
];

const _coloresPluma = <String>[
  '#18181b',
  '#ffffff',
  '#ef4444',
  '#2563eb',
  '#7c3aed',
  '#059669',
  '#d97706',
  '#db2777',
];

const _coloresResaltador = <String>[
  '#fde047',
  '#f9a8d4',
  '#c4b5fd',
  '#93c5fd',
  '#86efac',
  '#fdba74',
];

const _iconosCuaderno = <String>['📓', '📔', '📒', '🧠', '📐', '🎨', '💼', '📌'];

class _ResultadoScribble {
  _ResultadoScribble({
    required this.itemId,
    required this.esContinuacion,
    this.textoPrevioVecino,
    required this.palabraNueva,
    required this.candidatos,
    required this.trazosRespaldo,
  });

  final String itemId;
  final bool esContinuacion;
  final String? textoPrevioVecino;
  String palabraNueva;
  final List<String> candidatos;
  final List<TrazoNotebook> trazosRespaldo;
}

/// Estudio completo de «Notebook Digital Studio» v3 para Mi Agenda:
/// - Barra superior con Deshacer (↶) y Rehacer (↷) rápidos siempre visibles + Zoom (− / % / +) y pellizco a 2 dedos
/// - Borrador de precisión por partes (divide la raya donde toca sin borrarla toda de golpe) + anillo guía
/// - Biblioteca personal «Mis Stickers» sincronizada y 100 % offline para crear stickers desde fotos y reutilizarlos
/// - Alineación matemática sobre los renglones (`StrutStyle` exacto + `GeometriaNotebook` 1:1.40 / 28 bandas)
class NotebookVistaAgenda extends StatefulWidget {
  const NotebookVistaAgenda({
    super.key,
    required this.tema,
    required this.uid,
    this.alCambiarAbierto,
  });

  final TemaAgenda tema;
  final int uid;
  final ValueChanged<bool>? alCambiarAbierto;

  @override
  State<NotebookVistaAgenda> createState() => _NotebookVistaAgendaState();
}

class _NotebookVistaAgendaState extends State<NotebookVistaAgenda> {
  final GlobalKey _llaveRepaintHoja = GlobalKey();
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _ctrlTextoHoja = TextEditingController();
  final FocusNode _focoTextoHoja = FocusNode();
  final TransformationController _zoomCtrl = TransformationController();
  final TextEditingController _ctrlTextoMovibleInline = TextEditingController();
  final FocusNode _focoTextoMovibleInline = FocusNode();

  List<CuadernoNotebook> _cuadernos = const [];
  List<StickerGuardadoNotebook> _stickers = const [];
  int? _cuadernoActivoId;
  String? _cuadernoActivoUuid;
  int _paginaIdx = 0;

  // Herramientas: mover (default explorar/pan) | teclado | pluma | magico | borrador | resaltador | forma | linea
  bool _modoDibujo = false;
  String _herramienta = 'mover';
  String _modoBorrador = 'partes'; // 'partes' | 'trazo'
  bool _soloBorrarResaltador = false;
  double _radioBorrador = 0.026; // 0.016 fina | 0.026 media | 0.044 grande
  Offset? _cursorBorrador;

  String _colorPluma = '#18181b';
  double _grosorPluma = 3.0;
  String _colorResaltador = '#fde047';
  final double _grosorResaltador = 16.0;
  String _tipoForma = 'flecha';
  String _estiloLinea = 'linea'; // 'linea' | 'linea_punteada' | 'linea_ondulada'
  bool _lineaHorizontal = true;
  String _fuenteActiva = 'manuscrita';

  double _nivelZoom = 1.0; // 1.00 .. 3.00 (hoja fija a ancho completo sin encogerse)
  int _dedosActivos = 0;

  String _capaActivaId = 'capa_1';
  bool _videoColapsado = false;
  String? _editandoTextoId;
  TextoNotebook? _portapapelesTxt;
  ImagenNotebook? _portapapelesImg;

  TrazoNotebook? _trazoEnCurso;
  FormaNotebook? _formaEnCurso;
  LienzoNotebook? _snapAntesGesto;
  bool _huboCambioBorrado = false;
  String? _seleccionTextoId;
  String? _seleccionImagenId;

  // Marcas de tiempo relativas y agrupación para ✨ Auto-letra
  final List<TrazoNotebook> _bufferMagico = <TrazoNotebook>[];
  final Map<String, List<int>> _tiemposTrazos = <String, List<int>>{};
  int _inicioPalabraMs = 0;
  LienzoNotebook? _snapAntesPalabraMagica;
  Timer? _timerMagico;
  _ResultadoScribble? _ultimoScribble;
  Timer? _timerOcultarScribble;

  final List<LienzoNotebook> _historial = <LienzoNotebook>[];
  final List<LienzoNotebook> _futuroRedo = <LienzoNotebook>[];
  LienzoNotebook? _snapAntesTeclado;
  Timer? _debounceGuardar;
  bool _guardando = false;
  bool _exportandoPng = false;
  bool _sincronizandoCtrlHoja = false;

  CuadernoNotebook? get _cuadernoActivo {
    if (_cuadernoActivoId == null && (_cuadernoActivoUuid ?? '').isEmpty) return null;
    for (final c in _cuadernos) {
      if ((_cuadernoActivoId != null && c.id == _cuadernoActivoId) ||
          ((_cuadernoActivoUuid ?? '').isNotEmpty && c.clienteUuid == _cuadernoActivoUuid)) {
        return c;
      }
    }
    return null;
  }

  PaginaNotebook? get _paginaActiva {
    final c = _cuadernoActivo;
    if (c == null || c.paginas.isEmpty) return null;
    final idx = _paginaIdx.clamp(0, c.paginas.length - 1);
    return c.paginas[idx];
  }

  @override
  void initState() {
    super.initState();
    AgendaOffline.instancia.cambios.addListener(_alCambiarPaqueteExterno);
    _ctrlTextoHoja.addListener(_alEscribirEnHoja);
    _focoTextoHoja.addListener(_alCambiarFocoTeclado);
    _cargarLocal();
  }

  @override
  void dispose() {
    AgendaOffline.instancia.cambios.removeListener(_alCambiarPaqueteExterno);
    _ctrlTextoHoja.removeListener(_alEscribirEnHoja);
    _focoTextoHoja.removeListener(_alCambiarFocoTeclado);
    _ctrlTextoHoja.dispose();
    _focoTextoHoja.dispose();
    _ctrlTextoMovibleInline.dispose();
    _focoTextoMovibleInline.dispose();
    _zoomCtrl.dispose();
    _debounceGuardar?.cancel();
    _timerMagico?.cancel();
    _timerOcultarScribble?.cancel();
    super.dispose();
  }

  void _alCambiarFocoTeclado() {
    if (_focoTextoHoja.hasFocus) {
      final pag = _paginaActiva;
      _snapAntesTeclado = pag?.lienzo.clonar();
    } else {
      _snapAntesTeclado = null;
    }
  }

  void _alEscribirEnHoja() {
    if (_sincronizandoCtrlHoja) return;
    final pag = _paginaActiva;
    if (pag == null) return;
    if (pag.lienzo.textoHoja.contenido != _ctrlTextoHoja.text) {
      if (_snapAntesTeclado != null) {
        _empujarHistorial(pag, previoExplicito: _snapAntesTeclado);
        _snapAntesTeclado = null;
      }
      pag.lienzo.textoHoja.contenido = _ctrlTextoHoja.text;
      _programarGuardado();
    }
  }

  void _sincronizarTextoHojaConPagina() {
    final pag = _paginaActiva;
    final txt = pag?.lienzo.textoHoja.contenido ?? '';
    if (_ctrlTextoHoja.text == txt) return;
    _sincronizandoCtrlHoja = true;
    _ctrlTextoHoja.text = txt;
    _ctrlTextoHoja.selection = TextSelection.collapsed(offset: txt.length);
    _sincronizandoCtrlHoja = false;
  }

  void _alCambiarPaqueteExterno() {
    if (!mounted ||
        _guardando ||
        (_debounceGuardar?.isActive ?? false) ||
        _editandoTextoId != null ||
        _trazoEnCurso != null ||
        _formaEnCurso != null ||
        _focoTextoHoja.hasFocus) {
      if (mounted) unawaited(_cargarStickersLocal());
      return;
    }
    _cargarLocal();
  }

  Future<void> _cargarLocal() async {
    final lista = await NotebookOffline.instancia.listar(widget.uid);
    final stks = await NotebookOffline.instancia.listarStickers(widget.uid);
    if (!mounted) return;
    setState(() {
      _cuadernos = lista;
      _stickers = stks;
      final activo = _cuadernoActivo;
      if (activo != null) {
        _cuadernoActivoId = activo.id;
        _cuadernoActivoUuid = activo.clienteUuid;
        if (_paginaIdx >= activo.paginas.length) {
          _paginaIdx = math.max(0, activo.paginas.length - 1);
        }
        _sincronizarTextoHojaConPagina();
      }
    });
  }

  /// Recarga únicamente la biblioteca personal de stickers sin reemplazar
  /// `_cuadernos` para no invalidar referencias a la página abierta.
  Future<void> _cargarStickersLocal() async {
    final stks = await NotebookOffline.instancia.listarStickers(widget.uid);
    if (!mounted) return;
    setState(() => _stickers = stks);
  }

  /// Garantiza que la capa activa exista en la página y esté visible antes de colocar un elemento.
  String _asegurarCapaActivaVisible(PaginaNotebook pag) {
    if (pag.lienzo.capas.isEmpty) {
      pag.lienzo.capas.add(CapaNotebook(id: 'capa_1', nombre: 'Capa 1', visible: true));
    }
    var idx = pag.lienzo.capas.indexWhere((c) => c.id == _capaActivaId);
    if (idx < 0) {
      idx = 0;
      _capaActivaId = pag.lienzo.capas.first.id;
    }
    if (!pag.lienzo.capas[idx].visible) {
      pag.lienzo.capas[idx].visible = true;
    }
    return _capaActivaId;
  }

  void _iniciarEdicionInlineTexto(TextoNotebook tx) {
    final pag = _paginaActiva;
    _focoTextoHoja.unfocus();
    if (pag != null) _empujarHistorial(pag);
    setState(() {
      _modoDibujo = false;
      _herramienta = 'mover';
      _seleccionTextoId = tx.id;
      _seleccionImagenId = null;
      _editandoTextoId = tx.id;
      _ctrlTextoMovibleInline.text = tx.texto;
      _ctrlTextoMovibleInline.selection = TextSelection.collapsed(offset: tx.texto.length);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focoTextoMovibleInline.requestFocus();
    });
  }

  void _terminarEdicionInlineTexto({bool guardar = true}) {
    final editId = _editandoTextoId;
    if (editId == null) return;
    _focoTextoMovibleInline.unfocus();
    final pag = _paginaActiva;
    final txtLimpio = _ctrlTextoMovibleInline.text;
    setState(() {
      if (pag != null && guardar) {
        final idx = pag.lienzo.textos.indexWhere((x) => x.id == editId);
        if (idx >= 0) {
          if (txtLimpio.trim().isNotEmpty) {
            pag.lienzo.textos[idx].texto = txtLimpio;
          } else {
            pag.lienzo.textos.removeAt(idx);
            if (_seleccionTextoId == editId) _seleccionTextoId = null;
          }
        }
      }
      _editandoTextoId = null;
    });
    if (guardar && pag != null) _programarGuardado(inmediato: true);
  }

  void _empujarHistorial(PaginaNotebook pag, {LienzoNotebook? previoExplicito}) {
    final snap = previoExplicito ?? pag.lienzo.clonar();
    _historial.add(snap);
    if (_historial.length > 40) _historial.removeAt(0);
    _futuroRedo.clear();
  }

  void _deshacer() {
    final pag = _paginaActiva;
    if (pag == null || _historial.isEmpty) return;
    _terminarEdicionInlineTexto(guardar: false);
    _timerMagico?.cancel();
    _bufferMagico.clear();
    HapticFeedback.selectionClick();
    setState(() {
      _futuroRedo.add(pag.lienzo.clonar());
      if (_futuroRedo.length > 40) _futuroRedo.removeAt(0);
      pag.lienzo = _historial.removeLast();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _editandoTextoId = null;
      _ultimoScribble = null;
      _sincronizarTextoHojaConPagina();
    });
    _programarGuardado();
  }

  void _rehacer() {
    final pag = _paginaActiva;
    if (pag == null || _futuroRedo.isEmpty) return;
    _terminarEdicionInlineTexto(guardar: false);
    _timerMagico?.cancel();
    _bufferMagico.clear();
    HapticFeedback.selectionClick();
    setState(() {
      _historial.add(pag.lienzo.clonar());
      if (_historial.length > 40) _historial.removeAt(0);
      pag.lienzo = _futuroRedo.removeLast();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _editandoTextoId = null;
      _ultimoScribble = null;
      _sincronizarTextoHojaConPagina();
    });
    _programarGuardado();
  }

  void _programarGuardado({bool inmediato = false}) {
    _debounceGuardar?.cancel();
    if (inmediato) {
      unawaited(_guardarPaginaActual());
      return;
    }
    _debounceGuardar = Timer(const Duration(milliseconds: 420), () {
      if (mounted) unawaited(_guardarPaginaActual());
    });
  }

  Future<void> _guardarPaginaActual() async {
    _debounceGuardar?.cancel();
    final c = _cuadernoActivo;
    final pag = _paginaActiva;
    if (c == null || pag == null || !mounted) return;
    final app = context.read<AppEstado>();
    setState(() => _guardando = true);
    try {
      final guardada = await NotebookOffline.instancia.guardarPagina(
        app.api,
        widget.uid,
        pag,
        cuadernoUuid: c.clienteUuid,
        local: app.local,
      );
      if (!mounted) return;
      setState(() {
        pag.id = guardada.id;
        pag.pendienteSync = guardada.pendienteSync;
      });
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  void _ajustarTintaSegunHoja(String hexHoja) {
    final oscuro = ColorHojaNotebook.esOscuro(hexHoja);
    if (oscuro && _colorPluma.toLowerCase() == '#18181b') {
      _colorPluma = '#ffffff';
    } else if (!oscuro && _colorPluma.toLowerCase() == '#ffffff') {
      _colorPluma = '#18181b';
    }
  }

  void _abrirCuaderno(CuadernoNotebook c) {
    HapticFeedback.selectionClick();
    if (c.paginas.isEmpty) {
      c.paginas.add(PaginaNotebook(
        id: 0,
        cuadernoId: c.id,
        numero: 1,
        titulo: 'Página 1',
        colorPestana: NotebookOffline.pestanasHex.first,
        plantilla: 'rayado',
        colorHoja: '#fbf8f1',
        lienzo: LienzoNotebook(),
      ));
    }
    setState(() {
      _cuadernoActivoId = c.id;
      _cuadernoActivoUuid = c.clienteUuid;
      _paginaIdx = 0;
      _modoDibujo = false;
      _herramienta = 'mover';
      _nivelZoom = 1.0;
      _zoomCtrl.value = Matrix4.identity();
      _capaActivaId = c.paginas.first.lienzo.capas.firstOrNull?.id ?? 'capa_1';
      _videoColapsado = false;
      _historial.clear();
      _futuroRedo.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _ultimoScribble = null;
      _ajustarTintaSegunHoja(c.paginas.first.colorHoja);
      _sincronizarTextoHojaConPagina();
    });
    widget.alCambiarAbierto?.call(true);
  }

  Future<void> _volverAEstanteria() async {
    _timerMagico?.cancel();
    _bufferMagico.clear();
    _focoTextoHoja.unfocus();
    if (_debounceGuardar?.isActive == true) {
      await _guardarPaginaActual();
    }
    if (!mounted) return;
    setState(() {
      _cuadernoActivoId = null;
      _cuadernoActivoUuid = null;
      _modoDibujo = false;
      _herramienta = 'mover';
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _ultimoScribble = null;
      _historial.clear();
      _futuroRedo.clear();
    });
    widget.alCambiarAbierto?.call(false);
    await _cargarLocal();
  }

  void _fijarZoom(double destino) {
    HapticFeedback.selectionClick();
    final nuevo = (destino * 100).round() / 100.0;
    final limpio = nuevo.clamp(1.0, 3.0);
    setState(() {
      _nivelZoom = limpio <= 1.02 ? 1.0 : limpio;
      _zoomCtrl.value = _nivelZoom <= 1.02
          ? Matrix4.identity()
          : Matrix4.diagonal3Values(_nivelZoom, _nivelZoom, 1.0);
    });
  }

  Future<void> _irAPaginaIndex(int idxDestino) async {
    final c = _cuadernoActivo;
    if (c == null || idxDestino < 0 || idxDestino >= c.paginas.length || _paginaIdx == idxDestino) return;
    _terminarEdicionInlineTexto();
    HapticFeedback.selectionClick();
    _focoTextoHoja.unfocus();
    if (_debounceGuardar?.isActive == true) {
      await _guardarPaginaActual();
    }
    if (!mounted) return;
    final nuevaPag = c.paginas[idxDestino];
    setState(() {
      _paginaIdx = idxDestino;
      _historial.clear();
      _futuroRedo.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _editandoTextoId = null;
      _ultimoScribble = null;
      _videoColapsado = false;
      _capaActivaId = nuevaPag.lienzo.capas.firstOrNull?.id ?? 'capa_1';
      _ajustarTintaSegunHoja(nuevaPag.colorHoja);
      _sincronizarTextoHojaConPagina();
    });
  }

  // ── ✨ Auto-letra: convierte trazos manuscritos y los alinea matemáticamente al renglón ─

  double _estimarAnchoTextoNorm(String texto, String fuente, double tamanoBase) {
    final tp = TextPainter(
      text: TextSpan(
        text: texto,
        style: FuenteNotebook.estilo(clave: fuente, fontSize: tamanoBase, color: Colors.black),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return tp.width / GeometriaNotebook.anchoBase;
  }

  Future<void> _acomodarTrazosATexto(List<TrazoNotebook> lote, {LienzoNotebook? snapPrevio}) async {
    final pag = _paginaActiva;
    if (pag == null || lote.isEmpty || !mounted) return;
    final app = context.read<AppEstado>();

    double minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0;
    for (final tr in lote) {
      for (final pt in tr.puntos) {
        if (pt.dx < minX) minX = pt.dx;
        if (pt.dy < minY) minY = pt.dy;
        if (pt.dx > maxX) maxX = pt.dx;
        if (pt.dy > maxY) maxY = pt.dy;
      }
    }

    final minK = (pag.plantilla == 'rayado' || pag.plantilla == 'cornell')
        ? GeometriaNotebook.primeraLineaRayado
        : 2;
    const maxK = GeometriaNotebook.ultimaLineaRayado;
    final baseEstimadaY = minY + (maxY - minY) * 0.74;
    final lineaK = (baseEstimadaY * GeometriaNotebook.bandasY).round().clamp(minK, maxK);

    // Continuación palabra por palabra sobre el mismo renglón k (estilo Freenotes)
    final vecinoIzq = pag.lienzo.textos.where((tx) {
      if (tx.estilo != 'texto' || tx.lineaK != lineaK || tx.rotacion != 0) return false;
      final finX = tx.x + _estimarAnchoTextoNorm(tx.texto, tx.fuente, tx.tamano);
      return minX >= tx.x - 0.01 && (minX - finX) <= 0.18;
    }).firstOrNull;

    final reconocido = await NotebookOffline.instancia.reconocerTrazoManoAlzada(
      app.api,
      lote,
      tiemposPorId: _tiemposTrazos,
      contextoPrevio: vecinoIzq?.texto,
    );
    for (final tr in lote) {
      _tiemposTrazos.remove(tr.id);
    }
    if (!mounted) return;
    if (reconocido == null || reconocido.texto.isEmpty) {
      if (_herramienta != 'magico') {
        avisoCorto(context, 'No se distinguió una palabra clara; tus trazos quedaron suavizados.');
      }
      return;
    }

    final idsQuitar = lote.map((x) => x.id).toSet();
    const tamUnificado = 18.0;
    final padIzqNorm = pag.plantilla == 'cornell'
        ? 0.30
        : (pag.plantilla == 'rayado' ? 0.132 : 0.06);

    _empujarHistorial(pag, previoExplicito: snapPrevio ?? pag.lienzo.clonar());

    setState(() {
      pag.lienzo.trazos.removeWhere((x) => idsQuitar.contains(x.id));

      if (vecinoIzq != null) {
        final prevTxt = vecinoIzq.texto;
        final sinEspacio = RegExp(r'[-(/¿¡]$').hasMatch(prevTxt) || RegExp(r'^[,.;:?!)]').hasMatch(reconocido.texto);
        vecinoIzq.texto = '$prevTxt${sinEspacio ? '' : ' '}${reconocido.texto}';
        final nuevoAncho = _estimarAnchoTextoNorm(vecinoIzq.texto, vecinoIzq.fuente, vecinoIzq.tamano);
        vecinoIzq.w = math.max(vecinoIzq.w, nuevoAncho + 0.08).clamp(0.20, 0.96 - vecinoIzq.x);
        vecinoIzq.y = GeometriaNotebook.calcularYEnRenglon(
          lineaK: lineaK,
          fuente: vecinoIzq.fuente,
          tamanoBase: vecinoIzq.tamano,
        );
        _ultimoScribble = _ResultadoScribble(
          itemId: vecinoIzq.id,
          esContinuacion: true,
          textoPrevioVecino: prevTxt,
          palabraNueva: reconocido.texto,
          candidatos: reconocido.candidatos,
          trazosRespaldo: lote,
        );
      } else {
        final xSnap = (minX - padIzqNorm).abs() < 0.065 ? padIzqNorm : minX.clamp(0.03, 0.86);
        final yExacta = GeometriaNotebook.calcularYEnRenglon(
          lineaK: lineaK,
          fuente: _fuenteActiva,
          tamanoBase: tamUnificado,
        );
        final anchoEst = _estimarAnchoTextoNorm(reconocido.texto, _fuenteActiva, tamUnificado);
        final nuevoId = 'tx_${DateTime.now().microsecondsSinceEpoch}';
        pag.lienzo.textos.add(TextoNotebook(
          id: nuevoId,
          capaId: _capaActivaId,
          estilo: 'texto',
          fuente: _fuenteActiva,
          x: xSnap,
          y: yExacta,
          w: math.max(0.24, anchoEst + 0.08).clamp(0.20, 0.96 - xSnap),
          texto: reconocido.texto,
          colorTexto: _colorPluma,
          colorFondo: '#fde047',
          tamano: tamUnificado,
          rotacion: 0.0,
          lineaK: lineaK,
        ));
        _ultimoScribble = _ResultadoScribble(
          itemId: nuevoId,
          esContinuacion: false,
          palabraNueva: reconocido.texto,
          candidatos: reconocido.candidatos,
          trazosRespaldo: lote,
        );
      }
    });

    _timerOcultarScribble?.cancel();
    _timerOcultarScribble = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _ultimoScribble = null);
    });
    _programarGuardado(inmediato: true);
  }

  Future<void> _abrirModalCuaderno({CuadernoNotebook? editar}) async {
    final res = await showModalBottomSheet<CuadernoNotebook>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaEditarCuaderno(
        tema: widget.tema,
        uid: widget.uid,
        existente: editar,
      ),
    );
    if (res == null || !mounted) return;
    await _cargarLocal();
    if (editar == null && mounted) {
      final recien = _cuadernos.firstWhere(
        (x) => x.id == res.id || (res.clienteUuid != null && x.clienteUuid == res.clienteUuid),
        orElse: () => res,
      );
      _abrirCuaderno(recien);
    }
  }

  Future<void> _confirmarEliminarCuaderno(CuadernoNotebook c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar cuaderno'),
        content: Text('¿Eliminar «${c.titulo}» y todas sus páginas? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final app = context.read<AppEstado>();
    try {
      await NotebookOffline.instancia.eliminarCuaderno(app.api, widget.uid, c.id, local: app.local);
      if (!mounted) return;
      avisoCorto(context, 'Cuaderno eliminado.');
      await _cargarLocal();
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    }
  }

  Future<void> _agregarPagina() async {
    final c = _cuadernoActivo;
    if (c == null) return;
    if (_debounceGuardar?.isActive == true) {
      await _guardarPaginaActual();
    }
    if (!mounted) return;
    HapticFeedback.lightImpact();
    final actual = _paginaActiva;
    final nuevoNum = c.paginas.length + 1;
    final colorTab = NotebookOffline.pestanasHex[(nuevoNum - 1) % NotebookOffline.pestanasHex.length];
    final nueva = PaginaNotebook(
      id: 0,
      cuadernoId: c.id,
      numero: nuevoNum,
      titulo: 'Página $nuevoNum',
      colorPestana: colorTab,
      plantilla: actual?.plantilla ?? 'rayado',
      colorHoja: actual?.colorHoja ?? '#fbf8f1',
      lienzo: LienzoNotebook(
        textoHoja: TextoHojaNotebook(fuente: actual?.lienzo.textoHoja.fuente ?? _fuenteActiva),
      ),
      pendienteSync: true,
    );
    setState(() {
      c.paginas.add(nueva);
      _paginaIdx = c.paginas.length - 1;
      _capaActivaId = nueva.lienzo.capas.firstOrNull?.id ?? 'capa_1';
      _videoColapsado = false;
      _historial.clear();
      _futuroRedo.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _ultimoScribble = null;
      _sincronizarTextoHojaConPagina();
    });
    await _guardarPaginaActual();
  }

  Future<void> _renombrarPagina(PaginaNotebook pag) async {
    final ctrl = TextEditingController(text: pag.titulo);
    final nuevo = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Título de la página'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 100,
          decoration: const InputDecoration(hintText: 'Ej. Esquema de ventas / Reunión'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nuevo == null || nuevo.isEmpty || !mounted) return;
    setState(() => pag.titulo = nuevo);
    await _guardarPaginaActual();
  }

  Future<void> _abrirEstiloHoja() async {
    final c = _cuadernoActivo;
    final pag = _paginaActiva;
    if (c == null || pag == null) return;
    final accion = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaEstiloPapelNotebook(
        tema: widget.tema,
        pagina: pag,
        alActualizar: ({String? plantilla, String? colorHoja, String? colorPestana}) {
          final activa = _paginaActiva;
          if (activa == null) return;
          setState(() {
            if (plantilla != null) activa.plantilla = plantilla;
            if (colorHoja != null) {
              activa.colorHoja = colorHoja;
              _ajustarTintaSegunHoja(colorHoja);
            }
            if (colorPestana != null) activa.colorPestana = colorPestana;
          });
          _programarGuardado(inmediato: true);
        },
      ),
    );
    if (accion == 'eliminar_pagina' && mounted) {
      final app = context.read<AppEstado>();
      final actualizado = await NotebookOffline.instancia.eliminarPagina(
        app.api,
        widget.uid,
        pag,
        local: app.local,
      );
      if (!mounted) return;
      await _cargarLocal();
      if (actualizado != null && mounted) {
        setState(() {
          _paginaIdx = math.max(0, math.min(_paginaIdx, actualizado.paginas.length - 1));
          _historial.clear();
          _futuroRedo.clear();
          _sincronizarTextoHojaConPagina();
        });
      }
    }
  }

  Future<void> _abrirEditorTexto({TextoNotebook? existente, String? estiloInicial}) async {
    final pag = _paginaActiva;
    if (pag == null) return;
    final res = await showModalBottomSheet<TextoNotebook>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaTextoNotebook(
        tema: widget.tema,
        hojaOscura: ColorHojaNotebook.esOscuro(pag.colorHoja),
        plantilla: pag.plantilla,
        fuenteInicial: _fuenteActiva,
        estiloInicial: estiloInicial,
        existente: existente,
      ),
    );
    if (res == null || !mounted) return;
    _empujarHistorial(pag);
    setState(() {
      res.capaId = existente?.capaId ?? _capaActivaId;
      final idx = pag.lienzo.textos.indexWhere((x) => x.id == res.id);
      if (idx >= 0) {
        pag.lienzo.textos[idx] = res;
      } else {
        pag.lienzo.textos.add(res);
      }
      _fuenteActiva = res.fuente;
      _modoDibujo = false;
      _herramienta = 'mover';
      _seleccionTextoId = res.id;
      _seleccionImagenId = null;
    });
    _programarGuardado(inmediato: true);
  }

  // ── Biblioteca Personal «Mis Stickers» y Creación desde Galería / Cámara ─────

  Future<void> _abrirColeccionStickers() async {
    if (_paginaActiva == null) return;
    _terminarEdicionInlineTexto();
    await _cargarStickersLocal();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _HojaMisStickersNotebook(
        tema: widget.tema,
        uid: widget.uid,
        stickersIniciales: _stickers,
        alElegirStickerGuardado: (stk) {
          Navigator.of(sheetCtx).pop();
          final pagActual = _paginaActiva;
          if (pagActual == null) return;
          final capaId = _asegurarCapaActivaVisible(pagActual);
          final nuevaImg = stk.aImagenEnHoja()..capaId = capaId;
          _empujarHistorial(pagActual);
          setState(() {
            pagActual.lienzo.imagenes.add(nuevaImg);
            _modoDibujo = false;
            _herramienta = 'mover';
            _seleccionImagenId = nuevaImg.id;
            _seleccionTextoId = null;
            _editandoTextoId = null;
          });
          _programarGuardado(inmediato: true);
        },
        alElegirPackRapido: (pk) {
          Navigator.of(sheetCtx).pop();
          final pagActual = _paginaActiva;
          if (pagActual == null) return;
          final capaId = _asegurarCapaActivaVisible(pagActual);
          final nuevo = TextoNotebook(
            id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
            capaId: capaId,
            estilo: pk.estilo,
            fuente: pk.estilo == 'titulo' ? 'serif' : 'manuscrita',
            negrita: true,
            x: 0.18,
            y: 0.22,
            w: 0.42,
            texto: pk.texto,
            colorTexto: pk.colorTexto,
            colorFondo: pk.colorFondo,
            tamano: 15.0,
            rotacion: 0.0,
          );
          _empujarHistorial(pagActual);
          setState(() {
            pagActual.lienzo.textos.add(nuevo);
            _modoDibujo = false;
            _herramienta = 'mover';
            _seleccionTextoId = nuevo.id;
            _seleccionImagenId = null;
            _editandoTextoId = null;
          });
          _programarGuardado(inmediato: true);
        },
        alCrearDesdeOrigen: (origen, recortarComoSticker) async {
          Navigator.of(sheetCtx).pop();
          await _capturarImagenYProcesar(origen, crearStickerRecortado: recortarComoSticker);
        },
        alEliminarSticker: (stk) async {
          final app = context.read<AppEstado>();
          await NotebookOffline.instancia.eliminarSticker(app.api, widget.uid, stk.id, local: app.local);
          await _cargarStickersLocal();
        },
      ),
    );
  }

  Future<void> _capturarImagenYProcesar(ImageSource origen, {required bool crearStickerRecortado}) async {
    if (_paginaActiva == null || !mounted) return;
    _terminarEdicionInlineTexto();
    try {
      final xfile = await _picker.pickImage(source: origen, maxWidth: 1600, maxHeight: 1600, imageQuality: 86);
      if (xfile == null || !mounted) return;
      final app = context.read<AppEstado>();
      final baseImg = await NotebookOffline.instancia.prepararImagenParaHoja(
        app.api,
        widget.uid,
        File(xfile.path),
      );
      if (!mounted) return;

      if (crearStickerRecortado) {
        final resultado = await showModalBottomSheet<_ResultadoRecorteModal>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _HojaRecorteStickerNotebook(
            tema: widget.tema,
            imagen: baseImg,
            guardarEnColeccionPorDefecto: true,
          ),
        );
        if (resultado == null || !mounted) return;
        if (resultado.guardarEnColeccion) {
          await NotebookOffline.instancia.guardarSticker(
            app.api,
            widget.uid,
            archivoServidor: baseImg.archivo,
            urlServidor: baseImg.url,
            rutaLocalExistente: baseImg.rutaLocal,
            stickerBorde: baseImg.stickerBorde,
            aspecto: 1.0,
            recorteRect: baseImg.recorteRect,
            recortePoligono: baseImg.recortePoligono,
            local: app.local,
          );
          await _cargarStickersLocal();
        }
      }

      if (!mounted) return;
      final pagActual = _paginaActiva;
      if (pagActual == null) return;
      baseImg.capaId = _asegurarCapaActivaVisible(pagActual);
      _empujarHistorial(pagActual);
      setState(() {
        pagActual.lienzo.imagenes.add(baseImg);
        _modoDibujo = false;
        _herramienta = 'mover';
        _seleccionImagenId = baseImg.id;
        _seleccionTextoId = null;
        _editandoTextoId = null;
      });
      _programarGuardado(inmediato: true);
      if (crearStickerRecortado) {
        avisoCorto(context, 'Sticker creado y listo para usar en tus cuadernos.');
      }
    } catch (_) {
      if (mounted) avisoCorto(context, 'No se pudo cargar la imagen.', mal: true);
    }
  }

  Future<void> _guardarImagenActualEnMisStickers(ImagenNotebook im) async {
    final app = context.read<AppEstado>();
    final aspecto = ((im.h * GeometriaNotebook.aspectoHoja) / math.max(0.08, im.w)).clamp(0.25, 3.5);
    await NotebookOffline.instancia.guardarSticker(
      app.api,
      widget.uid,
      archivoServidor: im.archivo,
      urlServidor: im.url,
      rutaLocalExistente: im.rutaLocal,
      stickerBorde: im.stickerBorde,
      aspecto: aspecto,
      recorteRect: im.recorteRect,
      recortePoligono: im.recortePoligono,
      local: app.local,
    );
    await _cargarStickersLocal();
    if (mounted) avisoCorto(context, 'Guardado en Mis Stickers para usar en cualquier hoja.');
  }

  Future<void> _abrirRecorteSticker(ImagenNotebook im) async {
    final pagIni = _paginaActiva;
    if (pagIni == null) return;
    final snap = pagIni.lienzo.clonar();
    final res = await showModalBottomSheet<_ResultadoRecorteModal>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaRecorteStickerNotebook(
        tema: widget.tema,
        imagen: im,
        guardarEnColeccionPorDefecto: false,
      ),
    );
    if (res != null && mounted) {
      final pagActual = _paginaActiva;
      if (pagActual == null) return;
      _empujarHistorial(pagActual, previoExplicito: snap);
      if (res.guardarEnColeccion) {
        await _guardarImagenActualEnMisStickers(im);
      }
      if (mounted) {
        setState(() {});
        _programarGuardado(inmediato: true);
      }
    }
  }

  Future<void> _exportarHojaPng() async {
    final pag = _paginaActiva;
    if (pag == null || _exportandoPng) return;
    _focoTextoHoja.unfocus();
    setState(() {
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _exportandoPng = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 40));
    try {
      final boundary = _llaveRepaintHoja.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final ui.Image img = await boundary.toImage(pixelRatio: 2.4);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final dir = await AgendaOffline.instancia.carpetaUsuario() ?? Directory.systemTemp;
      final out = File('${dir.path}/hoja_notebook_${DateTime.now().millisecondsSinceEpoch}.png');
      await out.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(out.path, mimeType: 'image/png')],
          subject: pag.titulo,
          text: '${_cuadernoActivo?.titulo ?? 'Notebook'} · ${pag.titulo}',
        ),
      );
    } catch (_) {
      if (mounted) avisoCorto(context, 'No se pudo exportar la hoja.', mal: true);
    } finally {
      if (mounted) setState(() => _exportandoPng = false);
    }
  }

  // ── Interacción táctil sobre la hoja ────────────────────────────────────────

  Offset _norm(Offset local, Size s) => Offset(
        (local.dx / math.max(1.0, s.width)).clamp(0.0, 1.0),
        (local.dy / math.max(1.0, s.height)).clamp(0.0, 1.0),
      );

  void _alIniciarTrazo(Offset local, Size s, PaginaNotebook pag) {
    if (_dedosActivos >= 2) return;
    _timerMagico?.cancel();
    final p = _norm(local, s);
    _snapAntesGesto = pag.lienzo.clonar();

    if (_herramienta == 'borrador') {
      _huboCambioBorrado = NotebookOffline.borrarPorPartes(
        pag.lienzo,
        p,
        radio: _radioBorrador,
        modoTrazoEntero: _modoBorrador == 'trazo',
        soloResaltador: _soloBorrarResaltador,
      );
      setState(() => _cursorBorrador = p);
      return;
    }

    if (_herramienta == 'pluma' || _herramienta == 'magico' || _herramienta == 'resaltador') {
      if (_bufferMagico.isEmpty) {
        _inicioPalabraMs = DateTime.now().millisecondsSinceEpoch;
        _snapAntesPalabraMagica = _snapAntesGesto;
      }
      final esRes = _herramienta == 'resaltador';
      final nuevoId = 'tr_${DateTime.now().microsecondsSinceEpoch}';
      _tiemposTrazos[nuevoId] = <int>[
        math.max(0, DateTime.now().millisecondsSinceEpoch - _inicioPalabraMs),
      ];
      setState(() {
        _seleccionImagenId = null;
        _seleccionTextoId = null;
        _trazoEnCurso = TrazoNotebook(
          id: nuevoId,
          capaId: _capaActivaId,
          tipo: esRes ? 'resaltador' : 'pluma',
          color: esRes ? _colorResaltador : _colorPluma,
          grosor: esRes ? _grosorResaltador : _grosorPluma,
          puntos: <Offset>[p],
        );
      });
      return;
    }

    if (_herramienta == 'forma' || _herramienta == 'linea') {
      setState(() {
        _seleccionImagenId = null;
        _seleccionTextoId = null;
        _formaEnCurso = FormaNotebook(
          id: 'fm_${DateTime.now().microsecondsSinceEpoch}',
          capaId: _capaActivaId,
          tipo: _herramienta == 'linea' ? _estiloLinea : _tipoForma,
          color: _colorPluma,
          grosor: math.max(2.4, _grosorPluma),
          x1: p.dx,
          y1: p.dy,
          x2: p.dx,
          y2: p.dy,
        );
      });
    }
  }

  void _alMoverTrazo(Offset local, Size s, PaginaNotebook pag) {
    if (_dedosActivos >= 2) return;
    final p = _norm(local, s);
    if (_herramienta == 'borrador') {
      final cambio = NotebookOffline.borrarPorPartes(
        pag.lienzo,
        p,
        radio: _radioBorrador,
        modoTrazoEntero: _modoBorrador == 'trazo',
        soloResaltador: _soloBorrarResaltador,
      );
      if (cambio) _huboCambioBorrado = true;
      setState(() => _cursorBorrador = p);
      return;
    }
    if (_trazoEnCurso != null) {
      final pts = _trazoEnCurso!.puntos;
      if (pts.isEmpty || NotebookOffline.distIsotropica(pts.last, p) > 0.0024) {
        _tiemposTrazos[_trazoEnCurso!.id]?.add(
          math.max(0, DateTime.now().millisecondsSinceEpoch - _inicioPalabraMs),
        );
        setState(() => pts.add(p));
      }
      return;
    }
    if (_formaEnCurso != null) {
      final f = _formaEnCurso!;
      final yDestino = (_herramienta == 'linea' && (_lineaHorizontal || (p.dy - f.y1).abs() < 0.02))
          ? f.y1
          : p.dy;
      setState(() {
        _formaEnCurso = FormaNotebook(
          id: f.id,
          capaId: f.capaId,
          tipo: f.tipo,
          color: f.color,
          grosor: f.grosor,
          x1: f.x1,
          y1: f.y1,
          x2: p.dx,
          y2: yDestino,
        );
      });
    }
  }

  void _alTerminarTrazo(PaginaNotebook pag) {
    if (_herramienta == 'borrador') {
      if (_cursorBorrador != null) setState(() => _cursorBorrador = null);
      if (_huboCambioBorrado) {
        _empujarHistorial(pag, previoExplicito: _snapAntesGesto);
        _programarGuardado();
      }
      _huboCambioBorrado = false;
      _snapAntesGesto = null;
      return;
    }
    if (_trazoEnCurso != null) {
      final raw = _trazoEnCurso!;
      final esMagico = _herramienta == 'magico';
      final suavizados = (!esMagico && raw.puntos.length >= 4)
          ? NotebookOffline.suavizarChaikin(raw.puntos)
          : (raw.puntos.length == 1
              ? <Offset>[
                  raw.puntos.first,
                  Offset(
                    (raw.puntos.first.dx + 0.002).clamp(0.0, 1.0),
                    (raw.puntos.first.dy + 0.002).clamp(0.0, 1.0),
                  ),
                ]
              : raw.puntos);
      final tr = TrazoNotebook(
        id: raw.id,
        capaId: raw.capaId,
        tipo: raw.tipo,
        color: raw.color,
        grosor: raw.grosor,
        puntos: suavizados,
      );
      if (!esMagico) {
        _empujarHistorial(pag, previoExplicito: _snapAntesGesto);
        _tiemposTrazos.remove(raw.id);
      }
      setState(() {
        pag.lienzo.trazos.add(tr);
        _trazoEnCurso = null;
      });
      _snapAntesGesto = null;
      _programarGuardado();

      if (esMagico) {
        _bufferMagico.add(tr);
        _timerMagico?.cancel();
        final snapPalabra = _snapAntesPalabraMagica;
        _timerMagico = Timer(const Duration(milliseconds: 980), () {
          if (!mounted) return;
          final lote = List<TrazoNotebook>.from(_bufferMagico);
          _bufferMagico.clear();
          _snapAntesPalabraMagica = null;
          unawaited(_acomodarTrazosATexto(lote, snapPrevio: snapPalabra));
        });
      }
      return;
    }
    if (_formaEnCurso != null) {
      final fm = _formaEnCurso!;
      final dist = NotebookOffline.distIsotropica(Offset(fm.x1, fm.y1), Offset(fm.x2, fm.y2));
      if (dist > 0.015) {
        _empujarHistorial(pag, previoExplicito: _snapAntesGesto);
        setState(() {
          pag.lienzo.formas.add(fm);
          _formaEnCurso = null;
        });
        _programarGuardado();
      } else {
        setState(() => _formaEnCurso = null);
      }
      _snapAntesGesto = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _cuadernoActivo;
    if (c == null) return _construirEstanteria();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _volverAEstanteria();
      },
      child: _construirEstudioInmersivo(c),
    );
  }

  // ── Vista 1: Estantería de Cuadernos ────────────────────────────────────────

  Widget _construirEstanteria() {
    final t = widget.tema;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: t.borde),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notebook Digital',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: t.tinta,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Zoom libre, borrador por partes, auto-letra sobre renglón y colección Mis Stickers.',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: t.tinta2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                key: const ValueKey('nb_btn_nuevo_cuaderno'),
                onPressed: () => _abrirModalCuaderno(),
                style: FilledButton.styleFrom(
                  backgroundColor: t.pastillaActiva,
                  foregroundColor: t.pastillaActivaTinta,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nuevo', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_cuadernos.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
            decoration: BoxDecoration(
              color: t.superficie,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: t.borde),
            ),
            child: Column(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.acentoSuave,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(Icons.menu_book_rounded, size: 28, color: t.acento),
                ),
                const SizedBox(height: 12),
                Text(
                  'Crea tu primer Notebook',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: t.tinta),
                ),
                const SizedBox(height: 6),
                Text(
                  'Hoja ampliable con zoom, borrador por partes, teclado y Auto-letra alineados a los renglones, y colección personal de stickers.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, height: 1.35, color: t.tinta2),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('nb_btn_crear_primero'),
                  onPressed: () => _abrirModalCuaderno(),
                  style: FilledButton.styleFrom(
                    backgroundColor: t.acento,
                    foregroundColor: t.acentoTinta,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                  label: const Text('Crear cuaderno ahora', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _cuadernos.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 195,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.76,
            ),
            itemBuilder: (ctx, i) {
              final cuad = _cuadernos[i];
              final port = _PortadaNotebook.deClave(cuad.colorPortada);
              final hoja1 = cuad.paginas.isNotEmpty ? cuad.paginas.first.colorHoja : '#fbf8f1';
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  key: ValueKey('nb_cuaderno_${cuad.id}'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _abrirCuaderno(cuad),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: port.fondo,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(8),
                        bottomLeft: Radius.circular(8),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                      ),
                      boxShadow: const [
                        BoxShadow(color: Color(0x280F172A), blurRadius: 12, offset: Offset(0, 6)),
                      ],
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 15,
                          child: Container(
                            decoration: BoxDecoration(
                              color: port.lomo,
                              borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 22,
                          child: ClipPath(
                            clipper: const _ClipperCintaMarcador(),
                            child: Container(width: 14, height: 26, color: port.cinta),
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 0,
                          child: PopupMenuButton<String>(
                            icon: Icon(Icons.more_vert_rounded, size: 18, color: port.tinta.withValues(alpha: 0.86)),
                            onSelected: (op) {
                              if (op == 'editar') _abrirModalCuaderno(editar: cuad);
                              if (op == 'eliminar') _confirmarEliminarCuaderno(cuad);
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'editar', child: Text('Editar portada')),
                              PopupMenuItem(value: 'eliminar', child: Text('Eliminar cuaderno')),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 18, 12, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(cuad.icono, style: const TextStyle(fontSize: 20)),
                              ),
                              const Spacer(),
                              Text(
                                cuad.titulo,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.18,
                                  fontWeight: FontWeight.w900,
                                  color: port.tinta,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Container(
                                    width: 13,
                                    height: 13,
                                    decoration: BoxDecoration(
                                      color: ColorHojaNotebook.aColor(hoja1),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: Colors.white70, width: 1.2),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      '${cuad.paginas.length} pág.${cuad.pendienteSync ? ' · local' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: port.tinta.withValues(alpha: 0.86),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  // ── Modales Freenotes: Capas, Buscador, Páginas, Menú y Video Estudio ───────

  Future<void> _abrirModalCapas(PaginaNotebook pag) async {
    final t = widget.tema;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Capas de la hoja',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: t.tinta),
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Oculta una capa para estudiar lo de abajo o repasar encima.',
                style: TextStyle(fontSize: 12.5, color: t.tinta2),
              ),
              const SizedBox(height: 12),
              for (final cp in pag.lienzo.capas)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: cp.id == _capaActivaId ? t.acentoSuave : t.fondo,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: cp.id == _capaActivaId ? t.acento : t.borde),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() => _capaActivaId = cp.id);
                            setModalState(() {});
                          },
                          child: Text(
                            '${cp.nombre}${cp.id == _capaActivaId ? ' · Activa' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: t.tinta),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Renombrar capa',
                        icon: Icon(Icons.edit_outlined, size: 17, color: t.tinta2),
                        onPressed: () async {
                          final ctrlNom = TextEditingController(text: cp.nombre);
                          final nuevoNom = await showDialog<String>(
                            context: ctx,
                            builder: (dCtx) => AlertDialog(
                              title: const Text('Nombre de la capa'),
                              content: TextField(
                                controller: ctrlNom,
                                autofocus: true,
                                decoration: const InputDecoration(hintText: 'Ej. Respuestas, Resumen, Clase'),
                              ),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancelar')),
                                FilledButton(
                                  onPressed: () => Navigator.pop(dCtx, ctrlNom.text.trim()),
                                  child: const Text('Guardar'),
                                ),
                              ],
                            ),
                          );
                          ctrlNom.dispose();
                          if (nuevoNom != null && nuevoNom.isNotEmpty) {
                            _empujarHistorial(pag);
                            setState(() => cp.nombre = nuevoNom);
                            setModalState(() {});
                            _programarGuardado();
                          }
                        },
                      ),
                      TextButton(
                        key: ValueKey('nb_capa_vis_${cp.id}'),
                        onPressed: () {
                          setState(() => cp.visible = !cp.visible);
                          setModalState(() {});
                          _programarGuardado();
                        },
                        child: Text(cp.visible ? '👁️ Visible' : 'Oculta'),
                      ),
                      if (pag.lienzo.capas.length > 1)
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFFDC2626)),
                          onPressed: () {
                            _empujarHistorial(pag);
                            setState(() {
                              pag.lienzo.capas.removeWhere((x) => x.id == cp.id);
                              pag.lienzo.trazos.removeWhere((x) => x.capaId == cp.id);
                              pag.lienzo.formas.removeWhere((x) => x.capaId == cp.id);
                              pag.lienzo.textos.removeWhere((x) => x.capaId == cp.id);
                              pag.lienzo.imagenes.removeWhere((x) => x.capaId == cp.id);
                              if (_capaActivaId == cp.id) {
                                _capaActivaId = pag.lienzo.capas.first.id;
                              }
                            });
                            setModalState(() {});
                            _programarGuardado();
                          },
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 6),
              FilledButton.icon(
                key: const ValueKey('nb_btn_nueva_capa'),
                onPressed: () {
                  final nueva = CapaNotebook(
                    id: 'capa_${DateTime.now().microsecondsSinceEpoch}',
                    nombre: 'Capa ${pag.lienzo.capas.length + 1}',
                    visible: true,
                  );
                  _empujarHistorial(pag);
                  setState(() {
                    pag.lienzo.capas.add(nueva);
                    _capaActivaId = nueva.id;
                  });
                  setModalState(() {});
                  _programarGuardado();
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Agregar capa de apuntes'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _abrirBuscador(CuadernoNotebook c) async {
    final idxElegido = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModalBuscarNotebook(tema: widget.tema, cuaderno: c),
    );
    if (idxElegido != null && mounted) {
      await _irAPaginaIndex(idxElegido);
    }
  }

  Future<void> _abrirGridPaginas(CuadernoNotebook c) async {
    final t = widget.tema;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: t.superficie,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Páginas del cuaderno (${c.paginas.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: t.tinta),
                  ),
                ),
                TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo')),
              ],
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: c.paginas.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.55,
                ),
                itemBuilder: (_, i) {
                  final p = c.paginas[i];
                  final oscura = ColorHojaNotebook.esOscuro(p.colorHoja);
                  final activa = i == _paginaIdx;
                  return InkWell(
                    key: ValueKey('nb_tab_${p.numero}'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.pop(ctx);
                      unawaited(_irAPaginaIndex(i));
                    },
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ColorHojaNotebook.aColor(p.colorHoja),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: activa ? t.acento : t.borde, width: activa ? 2.4 : 1.2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hoja ${i + 1}',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: oscura ? Colors.white70 : Colors.black54),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            p.titulo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: oscura ? Colors.white : Colors.black87),
                          ),
                          const Spacer(),
                          Text(
                            '${p.lienzo.trazos.length} trazos · ${p.lienzo.textos.length} textos',
                            style: TextStyle(fontSize: 11, color: oscura ? Colors.white70 : Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                unawaited(_agregarPagina());
              },
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('Agregar nueva hoja'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _duplicarPagina(CuadernoNotebook c, PaginaNotebook pag) async {
    HapticFeedback.lightImpact();
    final numPag = c.paginas.length + 1;
    final copia = PaginaNotebook(
      id: 0,
      cuadernoId: c.id,
      numero: numPag,
      titulo: '${pag.titulo} (copia)',
      colorPestana: pag.colorPestana,
      plantilla: pag.plantilla,
      colorHoja: pag.colorHoja,
      lienzo: pag.lienzo.clonar(),
      pendienteSync: true,
    );
    setState(() {
      c.paginas.add(copia);
      _paginaIdx = c.paginas.length - 1;
      _capaActivaId = copia.lienzo.capas.firstOrNull?.id ?? 'capa_1';
      _historial.clear();
      _futuroRedo.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _sincronizarTextoHojaConPagina();
    });
    await _guardarPaginaActual();
  }

  Future<void> _abrirDialogoVideoYoutube(PaginaNotebook pag) async {
    final ctrl = TextEditingController(text: pag.lienzo.videoUrl);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Video de estudio (YouTube)'),
        content: TextField(
          key: const ValueKey('nb_inp_video_url'),
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.text,
          decoration: const InputDecoration(
            hintText: 'Pega un enlace o busca un tema (ej. Osteología)…',
            helperText: 'Reproduce el video dentro de la misma hoja sin salir del cuaderno.',
          ),
        ),
        actions: [
          if (pag.lienzo.videoUrl.isNotEmpty)
            TextButton(onPressed: () => Navigator.pop(ctx, '__quitar__'), child: const Text('Quitar')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Anclar')),
        ],
      ),
    );
    ctrl.dispose();
    if (res == null || !mounted) return;
    _empujarHistorial(pag);
    setState(() {
      pag.lienzo.videoUrl = res == '__quitar__' ? '' : res;
      _videoColapsado = false;
    });
    _programarGuardado(inmediato: true);
  }

  Future<void> _abrirMenuPagina(CuadernoNotebook c, PaginaNotebook pag) async {
    final t = widget.tema;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: t.superficie,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: const Text('Nueva página'),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_agregarPagina());
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_all_outlined),
              title: const Text('Duplicar página'),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_duplicarPagina(c, pag));
              },
            ),
            ListTile(
              leading: const Icon(Icons.palette_outlined),
              title: const Text('Estilo y color de hoja'),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_abrirEstiloHoja());
              },
            ),
            ListTile(
              leading: const Icon(Icons.ondemand_video_outlined),
              title: const Text('Video de YouTube para estudiar'),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_abrirDialogoVideoYoutube(pag));
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Exportar página (PNG)'),
              onTap: () {
                Navigator.pop(ctx);
                unawaited(_exportarHojaPng());
              },
            ),
            ListTile(
              leading: const Icon(Icons.zoom_out_map_rounded),
              title: const Text('Restablecer zoom (100 %)'),
              onTap: () {
                Navigator.pop(ctx);
                _fijarZoom(1.0);
              },
            ),
            if (c.paginas.length > 1)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                title: const Text('Eliminar página', style: TextStyle(color: Color(0xFFDC2626))),
                onTap: () async {
                  Navigator.pop(ctx);
                  final app = context.read<AppEstado>();
                  final actualizado = await NotebookOffline.instancia.eliminarPagina(
                    app.api,
                    widget.uid,
                    pag,
                    local: app.local,
                  );
                  if (!mounted) return;
                  await _cargarLocal();
                  if (actualizado != null && mounted) {
                    setState(() {
                      _paginaIdx = math.max(0, math.min(_paginaIdx, actualizado.paginas.length - 1));
                      _historial.clear();
                      _futuroRedo.clear();
                      _sincronizarTextoHojaConPagina();
                    });
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  // ── Vista 2: Estudio Inmersivo estilo Video 1 + Freenotes ───────────────────

  Widget _construirEstudioInmersivo(CuadernoNotebook c) {
    final pag = _paginaActiva!;
    final esOscuroUI = widget.tema.esOscuro;
    final fondoStage = esOscuroUI ? const Color(0xFF111319) : const Color(0xFFF4F1EE);
    final fondoChrome = esOscuroUI ? const Color(0xFF1A1D27) : Colors.white;
    final bordeChrome = esOscuroUI ? const Color(0xFF2B3042) : const Color(0xFFE6E2DC);
    final tintaChrome = esOscuroUI ? const Color(0xFFF8FAFC) : const Color(0xFF1E293B);
    final mutedChrome = esOscuroUI ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final selImg = _seleccionImagenId == null
        ? null
        : pag.lienzo.imagenes.where((x) => x.id == _seleccionImagenId).firstOrNull;
    final selTxt = _seleccionTextoId == null
        ? null
        : pag.lienzo.textos.where((x) => x.id == _seleccionTextoId).firstOrNull;
    final zoomPct = (_nivelZoom * 100).round();
    final zoomed = (_nivelZoom - 1.0).abs() > 0.03;

    return Container(
      color: fondoStage,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Barra superior limpia de 1 fila (48px, estilo Video 1)
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: fondoChrome,
                  border: Border(bottom: BorderSide(color: bordeChrome)),
                ),
                child: Row(
                  children: [
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_volver_estante'),
                      icono: Icons.chevron_left_rounded,
                      tinta: tintaChrome,
                      alTocar: _volverAEstanteria,
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_tool_deshacer'),
                      icono: Icons.undo_rounded,
                      tinta: _historial.isNotEmpty ? tintaChrome : mutedChrome.withValues(alpha: 0.35),
                      alTocar: _historial.isNotEmpty ? _deshacer : null,
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_tool_rehacer'),
                      icono: Icons.redo_rounded,
                      tinta: _futuroRedo.isNotEmpty ? tintaChrome : mutedChrome.withValues(alpha: 0.35),
                      alTocar: _futuroRedo.isNotEmpty ? _rehacer : null,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _renombrarPagina(pag),
                        child: Container(
                          height: 28,
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                          decoration: BoxDecoration(
                            color: esOscuroUI ? Colors.white10 : const Color(0xFFF3F0EC),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _guardando ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  _guardando ? 'Guardando…' : pag.titulo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: tintaChrome),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_buscar'),
                      icono: Icons.search_rounded,
                      tinta: tintaChrome,
                      alTocar: () => _abrirBuscador(c),
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_video'),
                      icono: Icons.ondemand_video_outlined,
                      tinta: pag.lienzo.videoUrl.isNotEmpty ? const Color(0xFFEF4444) : tintaChrome,
                      alTocar: () => _abrirDialogoVideoYoutube(pag),
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_capas'),
                      icono: Icons.layers_outlined,
                      tinta: pag.lienzo.capas.length > 1 ? const Color(0xFF2563EB) : tintaChrome,
                      alTocar: () => _abrirModalCapas(pag),
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_nueva_pag'),
                      icono: Icons.note_add_outlined,
                      tinta: tintaChrome,
                      alTocar: _agregarPagina,
                    ),
                    _BtnChromeNB(
                      llave: const ValueKey('nb_btn_menu'),
                      icono: Icons.more_vert_rounded,
                      tinta: tintaChrome,
                      alTocar: () => _abrirMenuPagina(c, pag),
                    ),
                  ],
                ),
              ),

              // Reproductor / Buscador de Video de estudio integrado dentro de la hoja (estilo Freenotes)
              if (pag.lienzo.videoUrl.trim().isNotEmpty)
                _ReproductorYoutubeNotebook(
                  key: ValueKey('nb_yt_${pag.lienzo.videoUrl.trim()}'),
                  consultaOUrl: pag.lienzo.videoUrl.trim(),
                  colapsado: _videoColapsado,
                  alAlternarColapso: () => setState(() => _videoColapsado = !_videoColapsado),
                  alAbrirExterno: (url) => abrirEnlace(context, url),
                  alCerrar: () {
                    _empujarHistorial(pag);
                    setState(() => pag.lienzo.videoUrl = '');
                    _programarGuardado();
                  },
                ),

              // 2. Escenario principal: hoja fija al 100% sin movimiento lateral libre
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Listener(
                        onPointerDown: (_) {
                          _dedosActivos++;
                          if (_dedosActivos >= 2 && _trazoEnCurso != null && _trazoEnCurso!.puntos.length < 6) {
                            setState(() => _trazoEnCurso = null);
                          } else if (_dedosActivos == 2) {
                            setState(() {});
                          }
                        },
                        onPointerUp: (_) {
                          final prev = _dedosActivos;
                          _dedosActivos = math.max(0, _dedosActivos - 1);
                          if (prev >= 2 && _dedosActivos < 2) setState(() {});
                        },
                        onPointerCancel: (_) {
                          _dedosActivos = math.max(0, _dedosActivos - 1);
                        },
                        child: LayoutBuilder(
                          builder: (ctx, outerBox) {
                            final wHoja = math.max(240.0, outerBox.maxWidth - 12);
                            final hHoja = wHoja * GeometriaNotebook.aspectoHoja;
                            final sizeHoja = Size(wHoja, hHoja);

                            final th = pag.lienzo.textoHoja;
                            final oscura = ColorHojaNotebook.esOscuro(pag.colorHoja);
                            final colorTh = th.color.isNotEmpty
                                ? ColorHojaNotebook.aColor(th.color)
                                : (oscura ? const Color(0xFFF8FAFC) : const Color(0xFF18181B));

                            final pasoY = sizeHoja.height / GeometriaNotebook.bandasY;
                            final escala = sizeHoja.width / GeometriaNotebook.anchoBase;
                            final fsBase = th.tamano.clamp(12.0, 28.0) * escala;
                            final escalaExtra =
                                (th.fuente == 'manuscrita' || th.fuente == 'caligrafia') ? 1.10 : 1.0;
                            final fsReal = fsBase * escalaExtra;

                            final tienePauta = pag.plantilla != 'blanco';
                            final saltos = (tienePauta && fsReal > pasoY * 0.94) ? 2 : 1;
                            final lineH = tienePauta ? (pasoY * saltos) : (fsReal * 1.42);
                            final ratioAsc = GeometriaNotebook.ratioAscensoFuente(th.fuente);
                            final primeraLineaPx = GeometriaNotebook.primeraLineaRayado * pasoY;
                            final baseEnCaja = ((lineH - fsReal) / 2.0) + (ratioAsc * fsReal);
                            final padSup = math.max(4.0, primeraLineaPx - baseEnCaja - (1.2 * escala));
                            final padIzq = pag.plantilla == 'cornell'
                                ? sizeHoja.width * 0.30
                                : (pag.plantilla == 'rayado'
                                    ? sizeHoja.width * 0.132
                                    : sizeHoja.width * 0.06);

                            final puedeDibujar = _modoDibujo && _dedosActivos < 2;

                            return InteractiveViewer(
                              transformationController: _zoomCtrl,
                              constrained: false,
                              boundaryMargin: EdgeInsets.zero,
                              panAxis: _nivelZoom <= 1.02 ? PanAxis.vertical : PanAxis.free,
                              panEnabled: !_modoDibujo || _dedosActivos >= 2,
                              scaleEnabled: !_modoDibujo || _dedosActivos >= 2,
                              minScale: 1.0,
                              maxScale: 3.0,
                              onInteractionEnd: (_) {
                                var sc = _zoomCtrl.value.getMaxScaleOnAxis().clamp(1.0, 3.0);
                                if (sc <= 1.02) {
                                  sc = 1.0;
                                  _zoomCtrl.value = Matrix4.identity();
                                }
                                if ((sc - _nivelZoom).abs() > 0.01 && mounted) {
                                  setState(() => _nivelZoom = sc);
                                }
                              },
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  6,
                                  6,
                                  6,
                                  (_herramienta == 'teclado' || _editandoTextoId != null) ? 48 : 16,
                                ),
                                child: SizedBox(
                                  width: wHoja,
                                  height: hHoja,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      boxShadow: const [
                                        BoxShadow(color: Color(0x180F172A), blurRadius: 18, offset: Offset(0, 6)),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: RepaintBoundary(
                                        key: _llaveRepaintHoja,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: !_modoDibujo
                                              ? () {
                                                  if (_editandoTextoId != null) {
                                                    _terminarEdicionInlineTexto();
                                                    return;
                                                  }
                                                  if (_seleccionImagenId != null || _seleccionTextoId != null) {
                                                    setState(() {
                                                      _seleccionImagenId = null;
                                                      _seleccionTextoId = null;
                                                    });
                                                    return;
                                                  }
                                                  setState(() {
                                                    _herramienta = 'teclado';
                                                    _sincronizarTextoHojaConPagina();
                                                  });
                                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                                    if (mounted) _focoTextoHoja.requestFocus();
                                                  });
                                                }
                                              : null,
                                          onPanStart:
                                              puedeDibujar ? (d) => _alIniciarTrazo(d.localPosition, sizeHoja, pag) : null,
                                          onPanUpdate:
                                              puedeDibujar ? (d) => _alMoverTrazo(d.localPosition, sizeHoja, pag) : null,
                                          onPanEnd: puedeDibujar ? (_) => _alTerminarTrazo(pag) : null,
                                          child: Stack(
                                            clipBehavior: Clip.hardEdge,
                                            children: [
                                              // 1) Papel + pauta + resaltadores + formas/líneas + trazos de capas visibles
                                              Positioned.fill(
                                                child: CustomPaint(
                                                  key: ValueKey('nb_canvas_${pag.colorHoja}_${pag.plantilla}'),
                                                  painter: _PintorPapelYTrazos(
                                                    colorHojaHex: pag.colorHoja,
                                                    plantilla: pag.plantilla,
                                                    capas: pag.lienzo.capas,
                                                    trazos: pag.lienzo.trazos,
                                                    formas: pag.lienzo.formas,
                                                    trazoEnCurso: _trazoEnCurso,
                                                    formaEnCurso: _formaEnCurso,
                                                    cursorBorrador: _cursorBorrador,
                                                    radioBorrador: _radioBorrador,
                                                  ),
                                                ),
                                              ),

                                              // 2) Escritura por Teclado alineada al renglón (sin cinta 01 encima)
                                              Positioned.fill(
                                                child: IgnorePointer(
                                                  ignoring: _modoDibujo || _herramienta != 'teclado',
                                                  child: Padding(
                                                    padding: EdgeInsets.fromLTRB(
                                                      padIzq,
                                                      padSup,
                                                      sizeHoja.width * 0.05,
                                                      16,
                                                    ),
                                                    child: TextField(
                                                      key: const ValueKey('nb_editor_teclado_hoja'),
                                                      controller: _ctrlTextoHoja,
                                                      focusNode: _focoTextoHoja,
                                                      maxLines: null,
                                                      expands: true,
                                                      textAlign:
                                                          th.alineacion == 'center' ? TextAlign.center : TextAlign.left,
                                                      strutStyle: StrutStyle(
                                                        fontFamily: FuenteNotebook.familiaDe(th.fuente),
                                                        fontSize: fsReal,
                                                        height: lineH / math.max(1.0, fsReal),
                                                        forceStrutHeight: true,
                                                      ),
                                                      style: FuenteNotebook.estilo(
                                                        clave: th.fuente,
                                                        fontSize: fsBase,
                                                        color: colorTh,
                                                        negrita: th.negrita,
                                                        cursiva: th.cursiva,
                                                        height: lineH / math.max(1.0, fsReal),
                                                      ),
                                                      decoration: InputDecoration(
                                                        border: InputBorder.none,
                                                        isCollapsed: true,
                                                        hintText: (!_modoDibujo && _herramienta == 'teclado')
                                                            ? 'Escribe directo sobre el renglón…'
                                                            : null,
                                                        hintStyle: TextStyle(
                                                          fontSize: 14,
                                                          color: colorTh.withValues(alpha: 0.42),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),

                                              // 3) Stickers e imágenes visibles
                                              for (final im in pag.lienzo.imagenes)
                                                if (pag.lienzo.capaVisible(im.capaId))
                                                  _PosicionImagenSticker(
                                                    imagen: im,
                                                    sizeHoja: sizeHoja,
                                                    interactivo: !_modoDibujo,
                                                    seleccionado: _seleccionImagenId == im.id && !_exportandoPng,
                                                    alSeleccionar: () {
                                                      _focoTextoHoja.unfocus();
                                                      setState(() {
                                                        _modoDibujo = false;
                                                        _herramienta = 'mover';
                                                        _seleccionImagenId = im.id;
                                                        _seleccionTextoId = null;
                                                      });
                                                    },
                                                    alActivarModoMover: () {
                                                      HapticFeedback.mediumImpact();
                                                      _focoTextoHoja.unfocus();
                                                      setState(() {
                                                        _modoDibujo = false;
                                                        _herramienta = 'mover';
                                                        _seleccionImagenId = im.id;
                                                        _seleccionTextoId = null;
                                                      });
                                                    },
                                                    alDobleToque: () => _abrirRecorteSticker(im),
                                                    alIniciarArrastre: () => _empujarHistorial(pag),
                                                    alMover: (dxNorm, dyNorm) {
                                                      setState(() {
                                                        im.x = (im.x + dxNorm).clamp(-0.06, 0.94);
                                                        im.y = (im.y + dyNorm).clamp(-0.04, 0.96);
                                                      });
                                                    },
                                                    alRedimensionar: (dwNorm, dhNorm) {
                                                      setState(() {
                                                        final ratio = im.h / math.max(0.08, im.w);
                                                        im.w = (im.w + dwNorm).clamp(0.10, 0.95);
                                                        im.h = (im.w * ratio).clamp(0.06, 0.95);
                                                      });
                                                    },
                                                    alRotar: (deltaDeg) {
                                                      setState(() {
                                                        im.rotacion = (im.rotacion + deltaDeg) % 360.0;
                                                      });
                                                    },
                                                    alSoltar: () => _programarGuardado(),
                                                  ),

                                              // 4) Palabras movibles, títulos y etiquetas visibles (doble tap edita directo ahí mismo)
                                              for (final tx in pag.lienzo.textos)
                                                if (pag.lienzo.capaVisible(tx.capaId))
                                                  _PosicionTextoNotebook(
                                                    item: tx,
                                                    sizeHoja: sizeHoja,
                                                    interactivo: !_modoDibujo,
                                                    seleccionado: _seleccionTextoId == tx.id && !_exportandoPng,
                                                    editandoInline: _editandoTextoId == tx.id && !_exportandoPng,
                                                    ctrlInline: _ctrlTextoMovibleInline,
                                                    focoInline: _focoTextoMovibleInline,
                                                    alSeleccionar: () {
                                                      if (_editandoTextoId != null && _editandoTextoId != tx.id) {
                                                        _terminarEdicionInlineTexto();
                                                      }
                                                      _focoTextoHoja.unfocus();
                                                      setState(() {
                                                        _modoDibujo = false;
                                                        _herramienta = 'mover';
                                                        _seleccionTextoId = tx.id;
                                                        _seleccionImagenId = null;
                                                      });
                                                    },
                                                    alActivarModoMover: () {
                                                      HapticFeedback.mediumImpact();
                                                      _focoTextoHoja.unfocus();
                                                      setState(() {
                                                        _modoDibujo = false;
                                                        _herramienta = 'mover';
                                                        _seleccionTextoId = tx.id;
                                                        _seleccionImagenId = null;
                                                        _ultimoScribble = null;
                                                      });
                                                    },
                                                    alEditar: () => _iniciarEdicionInlineTexto(tx),
                                                    alCambiarTextoInline: (v) {
                                                      tx.texto = v;
                                                      _programarGuardado();
                                                    },
                                                    alIniciarArrastre: () => _empujarHistorial(pag),
                                                    alMover: (dxNorm, dyNorm) {
                                                      setState(() {
                                                        tx.x = (tx.x + dxNorm).clamp(-0.04, 0.92);
                                                        tx.y = (tx.y + dyNorm).clamp(-0.02, 0.96);
                                                        if (tx.estilo == 'texto' && tx.lineaK != null) {
                                                          tx.lineaK = ((tx.y + 0.025) * GeometriaNotebook.bandasY)
                                                              .round()
                                                              .clamp(3, 26);
                                                        }
                                                      });
                                                    },
                                                    alEscalarTamano: (dxNorm, dyNorm) {
                                                      setState(() {
                                                        final prevTam = tx.tamano;
                                                        final factor = (1.0 + dxNorm * 1.6 + dyNorm * 1.4).clamp(0.75, 1.35);
                                                        tx.tamano = double.parse(
                                                            (prevTam * factor).clamp(10.0, 78.0).toStringAsFixed(1));
                                                        final razon = tx.tamano / math.max(10.0, prevTam);
                                                        tx.w = (tx.w * razon).clamp(0.14, (0.98 - math.max(0.0, tx.x)).clamp(0.20, 0.96));
                                                        tx.lineaK = null;
                                                      });
                                                    },
                                                    alRotar: (deltaDeg) {
                                                      setState(() {
                                                        tx.rotacion = (tx.rotacion + deltaDeg) % 360.0;
                                                        tx.lineaK = null;
                                                      });
                                                    },
                                                    alSoltar: () => _programarGuardado(),
                                                  ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),

                    // Controles flotantes de zoom abajo a la izquierda
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: fondoChrome.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: bordeChrome),
                          boxShadow: const [BoxShadow(color: Color(0x180F172A), blurRadius: 10, offset: Offset(0, 3))],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: const ValueKey('nb_btn_zoom_menos'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _fijarZoom(_nivelZoom - 0.25),
                              child: SizedBox(
                                width: 26,
                                height: 28,
                                child: Center(child: Text('−', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: tintaChrome))),
                              ),
                            ),
                            InkWell(
                              key: const ValueKey('nb_btn_zoom'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _fijarZoom(zoomed ? 1.0 : 1.5),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text(
                                  '$zoomPct%',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: zoomed ? const Color(0xFF2563EB) : tintaChrome,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              key: const ValueKey('nb_btn_zoom_mas'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _fijarZoom(_nivelZoom + 0.25),
                              child: SizedBox(
                                width: 26,
                                height: 28,
                                child: Center(child: Text('+', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: tintaChrome))),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Cápsula < 1 / N > + botón explícito «✕ Quitar zoom» abajo a la derecha
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (zoomed) ...[
                            InkWell(
                              key: const ValueKey('nb_chip_quitar_zoom'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _fijarZoom(1.0),
                              child: Container(
                                height: 32,
                                padding: const EdgeInsets.symmetric(horizontal: 11),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1E293B),
                                  borderRadius: BorderRadius.circular(999),
                                  boxShadow: const [BoxShadow(color: Color(0x280F172A), blurRadius: 10, offset: Offset(0, 3))],
                                ),
                                child: const Text(
                                  '✕ Quitar zoom',
                                  style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: fondoChrome.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: bordeChrome),
                              boxShadow: const [BoxShadow(color: Color(0x180F172A), blurRadius: 10, offset: Offset(0, 3))],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  key: const ValueKey('nb_pag_prev'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _paginaIdx > 0 ? () => unawaited(_irAPaginaIndex(_paginaIdx - 1)) : null,
                                  child: SizedBox(
                                    width: 24,
                                    height: 28,
                                    child: Center(
                                      child: Text(
                                        '‹',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: _paginaIdx > 0 ? tintaChrome : mutedChrome.withValues(alpha: 0.35),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  key: const ValueKey('nb_pag_badge_open'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => _abrirGridPaginas(c),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Text(
                                      '${_paginaIdx + 1} / ${c.paginas.length}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: tintaChrome,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                ),
                                InkWell(
                                  key: const ValueKey('nb_pag_next'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: _paginaIdx < c.paginas.length - 1
                                      ? () => unawaited(_irAPaginaIndex(_paginaIdx + 1))
                                      : null,
                                  child: SizedBox(
                                    width: 24,
                                    height: 28,
                                    child: Center(
                                      child: Text(
                                        '›',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                          color: _paginaIdx < c.paginas.length - 1
                                              ? tintaChrome
                                              : mutedChrome.withValues(alpha: 0.35),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // 3. Barra inferior contextual estilo Video 1 (o acciones de objeto / dibujo / teclado)
              if (selImg != null && !_modoDibujo)
                _construirBarraImagenSeleccionada(pag, selImg)
              else if (selTxt != null && !_modoDibujo)
                _construirBarraTextoSeleccionado(pag, selTxt)
              else if (_modoDibujo)
                _construirBarraDibujoCompleta(pag)
              else if (_herramienta == 'teclado')
                _construirSubBarraTeclado(pag)
              else
                _construirBarraPrincipalVideo1(c),
            ],
          ),

          // Chip flotante de alternativas de ✨ Auto-letra
          if (_ultimoScribble != null)
            Positioned(
              left: 10,
              right: 10,
              bottom: 70,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xEE14161F),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: Colors.white24),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 14, offset: Offset(0, 5))],
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Auto-letra: ',
                          style: TextStyle(color: Color(0xFFDDD6FE), fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                        for (final cand in _ultimoScribble!.candidatos.take(4))
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                final sc = _ultimoScribble!;
                                final it = pag.lienzo.textos.where((x) => x.id == sc.itemId).firstOrNull;
                                if (it != null) {
                                  setState(() {
                                    if (sc.esContinuacion && sc.textoPrevioVecino != null) {
                                      it.texto = '${sc.textoPrevioVecino} $cand';
                                    } else {
                                      it.texto = cand;
                                    }
                                    sc.palabraNueva = cand;
                                  });
                                  _programarGuardado();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: cand == _ultimoScribble!.palabraNueva
                                      ? const Color(0xFFC4B5FD)
                                      : Colors.white12,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  cand,
                                  style: TextStyle(
                                    color: cand == _ultimoScribble!.palabraNueva
                                        ? const Color(0xFF3B0764)
                                        : Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        InkWell(
                          key: const ValueKey('nb_scribble_mover'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setState(() {
                            _seleccionTextoId = _ultimoScribble!.itemId;
                            _seleccionImagenId = null;
                            _modoDibujo = false;
                            _herramienta = 'mover';
                            _ultimoScribble = null;
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              '✥ Mover / Agrandar',
                              style: TextStyle(color: Color(0xFF0F172A), fontSize: 11, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            final sc = _ultimoScribble!;
                            setState(() {
                              if (sc.esContinuacion && sc.textoPrevioVecino != null) {
                                final it = pag.lienzo.textos.where((x) => x.id == sc.itemId).firstOrNull;
                                if (it != null) it.texto = sc.textoPrevioVecino!;
                              } else {
                                pag.lienzo.textos.removeWhere((x) => x.id == sc.itemId);
                              }
                              pag.lienzo.trazos.addAll(sc.trazosRespaldo);
                              _ultimoScribble = null;
                            });
                            _programarGuardado();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(999)),
                            child: const Text(
                              'Dejar trazo',
                              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _construirBarraPrincipalVideo1(CuadernoNotebook c) {
    final esOscuroUI = widget.tema.esOscuro;
    final fondoChrome = esOscuroUI ? const Color(0xFF1A1D27) : Colors.white;
    final bordeChrome = esOscuroUI ? const Color(0xFF2B3042) : const Color(0xFFE6E2DC);
    final tintaChrome = esOscuroUI ? const Color(0xFFF8FAFC) : const Color(0xFF334155);
    return Container(
      height: 60,
      decoration: BoxDecoration(
        color: fondoChrome,
        border: Border(top: BorderSide(color: bordeChrome)),
      ),
      child: Row(
        children: [
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_nav_galeria'),
            icono: Icons.photo_library_outlined,
            etiqueta: 'Galería',
            tinta: tintaChrome,
            alTocar: () => _capturarImagenYProcesar(ImageSource.gallery, crearStickerRecortado: false),
          ),
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_nav_pegatina'),
            icono: Icons.sticky_note_2_outlined,
            etiqueta: 'Pegatina',
            tinta: tintaChrome,
            alTocar: _abrirColeccionStickers,
          ),
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_btn_hoja'),
            icono: Icons.grid_on_rounded,
            etiqueta: 'Plantillas',
            tinta: tintaChrome,
            alTocar: _abrirEstiloHoja,
          ),
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_nav_dibujar'),
            icono: Icons.draw_outlined,
            etiqueta: 'Dibujar',
            tinta: tintaChrome,
            alTocar: () {
              _focoTextoHoja.unfocus();
              setState(() {
                _modoDibujo = true;
                _herramienta = 'pluma';
                _seleccionImagenId = null;
                _seleccionTextoId = null;
              });
            },
          ),
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_nav_forma'),
            icono: Icons.interests_outlined,
            etiqueta: 'Forma',
            tinta: tintaChrome,
            alTocar: () {
              _focoTextoHoja.unfocus();
              setState(() {
                _modoDibujo = true;
                _herramienta = 'forma';
                _seleccionImagenId = null;
                _seleccionTextoId = null;
              });
            },
          ),
          _BtnNavInferiorNB(
            llave: const ValueKey('nb_nav_paginas'),
            icono: Icons.grid_view_rounded,
            etiqueta: 'Páginas',
            tinta: tintaChrome,
            alTocar: () => _abrirGridPaginas(c),
          ),
        ],
      ),
    );
  }

  Widget _construirBarraDibujoCompleta(PaginaNotebook pag) {
    final colores = _herramienta == 'resaltador' ? _coloresResaltador : _coloresPluma;
    final colorActivo = _herramienta == 'resaltador' ? _colorResaltador : _colorPluma;
    return Container(
      color: const Color(0xFF161922),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_pluma'),
                        texto: 'Pluma',
                        activo: _herramienta == 'pluma',
                        alTocar: () => setState(() => _herramienta = 'pluma'),
                      ),
                      const SizedBox(width: 5),
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_magico'),
                        texto: 'Auto-letra',
                        activo: _herramienta == 'magico',
                        alTocar: () => setState(() => _herramienta = 'magico'),
                      ),
                      const SizedBox(width: 5),
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_linea'),
                        texto: 'Línea',
                        activo: _herramienta == 'linea',
                        alTocar: () => setState(() => _herramienta = 'linea'),
                      ),
                      const SizedBox(width: 5),
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_resaltador'),
                        texto: 'Resaltar',
                        activo: _herramienta == 'resaltador',
                        alTocar: () => setState(() => _herramienta = 'resaltador'),
                      ),
                      const SizedBox(width: 5),
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_borrador'),
                        texto: 'Borra',
                        activo: _herramienta == 'borrador',
                        alTocar: () => setState(() => _herramienta = 'borrador'),
                      ),
                      const SizedBox(width: 5),
                      _MiniBtnOscuro(
                        llave: const ValueKey('nb_tool_forma'),
                        texto: 'Forma',
                        activo: _herramienta == 'forma',
                        alTocar: () => setState(() => _herramienta = 'forma'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _MiniBtnOscuro(
                llave: const ValueKey('nb_draw_done'),
                texto: '✓ Listo',
                activo: true,
                alTocar: () => setState(() {
                  _modoDibujo = false;
                  _herramienta = 'mover';
                }),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_herramienta == 'borrador') ...[
                  _MiniBtnOscuro(
                    llave: const ValueKey('nb_er_modo_partes'),
                    texto: 'Por partes',
                    activo: _modoBorrador == 'partes',
                    alTocar: () => setState(() => _modoBorrador = 'partes'),
                  ),
                  const SizedBox(width: 5),
                  _MiniBtnOscuro(
                    llave: const ValueKey('nb_er_modo_trazo'),
                    texto: 'Raya entera',
                    activo: _modoBorrador == 'trazo',
                    alTocar: () => setState(() => _modoBorrador = 'trazo'),
                  ),
                  const SizedBox(width: 6),
                  for (final sz in const [(0.015, 'Fina'), (0.026, 'Media'), (0.044, 'Grande')])
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: _MiniBtnOscuro(
                        texto: sz.$2,
                        activo: (_radioBorrador - sz.$1).abs() < 0.003,
                        alTocar: () => setState(() => _radioBorrador = sz.$1),
                      ),
                    ),
                  _MiniBtnOscuro(
                    texto: 'Solo resaltador',
                    activo: _soloBorrarResaltador,
                    alTocar: () => setState(() => _soloBorrarResaltador = !_soloBorrarResaltador),
                  ),
                ] else ...[
                  if (_herramienta == 'linea') ...[
                    for (final ln in const [
                      ('linea', 'Recta'),
                      ('linea_punteada', 'Punteada'),
                      ('linea_ondulada', 'Ondulada'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: _MiniBtnOscuro(
                          llave: ValueKey('nb_line_${ln.$1}'),
                          texto: ln.$2,
                          activo: _estiloLinea == ln.$1,
                          alTocar: () => setState(() => _estiloLinea = ln.$1),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: _MiniBtnOscuro(
                        llave: const ValueKey('nb_line_horiz'),
                        texto: 'Horizontal',
                        activo: _lineaHorizontal,
                        alTocar: () => setState(() => _lineaHorizontal = !_lineaHorizontal),
                      ),
                    ),
                  ],
                  if (_herramienta == 'forma') ...[
                    for (final fm in const [
                      ('flecha', 'Flecha'),
                      ('caja', 'Recuadro'),
                      ('caja_punteada', 'Punteada'),
                      ('circulo', 'Óvalo'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: _MiniBtnOscuro(
                          texto: fm.$2,
                          activo: _tipoForma == fm.$1,
                          alTocar: () => setState(() => _tipoForma = fm.$1),
                        ),
                      ),
                  ],
                  for (final hex in colores)
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            if (_herramienta == 'resaltador') {
                              _colorResaltador = hex;
                            } else {
                              _colorPluma = hex;
                            }
                          });
                        },
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: ColorHojaNotebook.aColor(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colorActivo.toLowerCase() == hex.toLowerCase()
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white30,
                              width: colorActivo.toLowerCase() == hex.toLowerCase() ? 2.4 : 1.0,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_herramienta != 'resaltador')
                    for (final gr in const [(1.8, 'Fino'), (3.0, 'Medio'), (5.4, 'Grueso')])
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: _MiniBtnOscuro(
                          texto: gr.$2,
                          activo: (_grosorPluma - gr.$1).abs() < 0.25,
                          alTocar: () => setState(() => _grosorPluma = gr.$1),
                        ),
                      ),
                  if ((_herramienta == 'pluma' || _herramienta == 'magico') && pag.lienzo.trazos.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    _MiniBtnOscuro(
                      llave: const ValueKey('nb_btn_acomodar_letra'),
                      texto: 'Embellecer último',
                      activo: true,
                      alTocar: () {
                        final plumas = pag.lienzo.trazos.where((x) => x.tipo != 'resaltador').toList();
                        if (plumas.isEmpty) {
                          avisoCorto(context, 'Escribe primero una palabra con la pluma.');
                          return;
                        }
                        final ultimos = plumas.length > 6 ? plumas.sublist(plumas.length - 6) : plumas;
                        unawaited(_acomodarTrazosATexto(ultimos));
                      },
                    ),
                  ],
                  if (_herramienta == 'magico') ...[
                    const SizedBox(width: 4),
                    _MiniBtnOscuro(
                      llave: const ValueKey('nb_btn_palabra_movible'),
                      texto: '+ Palabra movible',
                      activo: true,
                      alTocar: () => _abrirEditorTexto(estiloInicial: 'texto'),
                    ),
                    const SizedBox(width: 5),
                    _construirTiraFuentes(
                      fuenteActual: _fuenteActiva,
                      prefijoKey: 'nb_mag_font',
                      alElegir: (clave) => setState(() => _fuenteActiva = clave),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _construirTiraFuentes({
    required String fuenteActual,
    required String prefijoKey,
    required ValueChanged<String> alElegir,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final f in FuenteNotebook.todas)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: InkWell(
              key: ValueKey('${prefijoKey}_${f.clave}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => alElegir(f.clave),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: fuenteActual == f.clave ? Colors.white : Colors.white.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: fuenteActual == f.clave ? Colors.white : Colors.white24,
                  ),
                ),
                child: Text(
                  f.nombre,
                  style: TextStyle(
                    fontFamily: f.familia,
                    fontSize: f.clave == 'manuscrita' || f.clave == 'caligrafia' ? 14 : 12,
                    fontWeight: FontWeight.w700,
                    color: fuenteActual == f.clave ? const Color(0xFF0F172A) : Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _construirSubBarraTeclado(PaginaNotebook pag) {
    final th = pag.lienzo.textoHoja;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      color: const Color(0xFF161922),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _MiniBtnOscuro(
                    llave: const ValueKey('nb_btn_palabra_movible'),
              texto: '+ Palabra movible',
              activo: true,
              alTocar: () => _abrirEditorTexto(estiloInicial: 'texto'),
            ),
            const SizedBox(width: 6),
            _construirTiraFuentes(
              fuenteActual: th.fuente,
              prefijoKey: 'nb_th_font',
              alElegir: (clave) {
                setState(() {
                  th.fuente = clave;
                  _fuenteActiva = clave;
                });
                _programarGuardado();
              },
            ),
            _MiniBtnOscuro(
              texto: 'A−',
              alTocar: () {
                setState(() => th.tamano = (th.tamano - 1.5).clamp(12.0, 28.0));
                _programarGuardado();
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '${th.tamano.round()}',
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
            _MiniBtnOscuro(
              texto: 'A+',
              alTocar: () {
                setState(() => th.tamano = (th.tamano + 1.5).clamp(12.0, 28.0));
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'B',
              activo: th.negrita,
              alTocar: () {
                setState(() => th.negrita = !th.negrita);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'I',
              activo: th.cursiva,
              alTocar: () {
                setState(() => th.cursiva = !th.cursiva);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: th.alineacion == 'center' ? 'Centro' : 'Izq',
              activo: th.alineacion == 'center',
              alTocar: () {
                setState(() => th.alineacion = th.alineacion == 'center' ? 'left' : 'center');
                _programarGuardado();
              },
            ),
            const SizedBox(width: 6),
            for (final hex in _coloresPluma.take(6))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () {
                    setState(() => th.color = hex);
                    _programarGuardado();
                  },
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: ColorHojaNotebook.aColor(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: th.color.toLowerCase() == hex.toLowerCase() ? const Color(0xFF38BDF8) : Colors.white30,
                        width: th.color.toLowerCase() == hex.toLowerCase() ? 2.4 : 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
          ),
          const SizedBox(width: 6),
          _MiniBtnOscuro(
            llave: const ValueKey('nb_kbd_done'),
            texto: '✓ Listo',
            activo: true,
            alTocar: () {
              _focoTextoHoja.unfocus();
              setState(() => _herramienta = 'mover');
            },
          ),
        ],
      ),
    );
  }

  Widget _construirBarraImagenSeleccionada(PaginaNotebook pag, ImagenNotebook im) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      color: const Color(0xFF161922),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _MiniBtnOscuro(
                    texto: 'Eliminar',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.imagenes.removeWhere((x) => x.id == im.id);
                  _seleccionImagenId = null;
                });
                _programarGuardado(inmediato: true);
              },
            ),
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              llave: const ValueKey('nb_btn_recortar_sticker'),
              texto: 'Recortar',
              activo: true,
              alTocar: () => _abrirRecorteSticker(im),
            ),
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              texto: 'Duplicar',
              alTocar: () {
                final copia = ImagenNotebook(
                  id: 'im_${DateTime.now().microsecondsSinceEpoch}',
                  capaId: im.capaId,
                  archivo: im.archivo,
                  url: im.url,
                  rutaLocal: im.rutaLocal,
                  x: (im.x + 0.04).clamp(0.0, 0.85),
                  y: (im.y + 0.04).clamp(0.0, 0.85),
                  w: im.w,
                  h: im.h,
                  rotacion: im.rotacion,
                  stickerBorde: im.stickerBorde,
                  recorteRect: im.recorteRect == null ? null : List<double>.from(im.recorteRect!),
                  recortePoligono: im.recortePoligono == null ? null : List<Offset>.from(im.recortePoligono!),
                );
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.imagenes.add(copia);
                  _seleccionImagenId = copia.id;
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              texto: 'Copiar',
              alTocar: () {
                _portapapelesImg = ImagenNotebook.fromJson(im.toJson());
                avisoCorto(context, 'Sticker copiado al portapapeles.');
              },
            ),
            if (_portapapelesImg != null) ...[
              const SizedBox(width: 5),
              _MiniBtnOscuro(
                texto: 'Pegar',
                alTocar: () {
                  final p = ImagenNotebook.fromJson(_portapapelesImg!.toJson());
                  final nuevo = ImagenNotebook(
                    id: 'im_${DateTime.now().microsecondsSinceEpoch}',
                    capaId: _capaActivaId,
                    archivo: p.archivo,
                    url: p.url,
                    rutaLocal: p.rutaLocal,
                    x: (p.x + 0.04).clamp(0.0, 0.85),
                    y: (p.y + 0.04).clamp(0.0, 0.85),
                    w: p.w,
                    h: p.h,
                    rotacion: p.rotacion,
                    stickerBorde: p.stickerBorde,
                    recorteRect: p.recorteRect,
                    recortePoligono: p.recortePoligono,
                  );
                  _empujarHistorial(pag);
                  setState(() {
                    pag.lienzo.imagenes.add(nuevo);
                    _seleccionImagenId = nuevo.id;
                  });
                  _programarGuardado();
                },
              ),
            ],
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              llave: const ValueKey('nb_btn_guardar_en_stickers'),
              texto: '★ Guardar sticker',
              alTocar: () => _guardarImagenActualEnMisStickers(im),
            ),
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              texto: im.stickerBorde ? 'Con borde' : 'Sin borde',
              activo: im.stickerBorde,
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => im.stickerBorde = !im.stickerBorde);
                _programarGuardado();
              },
            ),
          ],
        ),
      ),
          ),
          const SizedBox(width: 6),
          _MiniBtnOscuro(
            llave: const ValueKey('nb_sel_done'),
            texto: '✓ Listo',
            activo: true,
            alTocar: () => setState(() => _seleccionImagenId = null),
          ),
        ],
      ),
    );
  }

  Widget _construirBarraTextoSeleccionado(PaginaNotebook pag, TextoNotebook tx) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      color: const Color(0xFF161922),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _MiniBtnOscuro(
                    texto: 'Eliminar',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.textos.removeWhere((x) => x.id == tx.id);
                  _seleccionTextoId = null;
                });
                _programarGuardado(inmediato: true);
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: _editandoTextoId == tx.id ? 'Listo texto' : 'Editar',
              activo: _editandoTextoId == tx.id,
              alTocar: () {
                if (_editandoTextoId == tx.id) {
                  _terminarEdicionInlineTexto();
                } else {
                  _iniciarEdicionInlineTexto(tx);
                }
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'Estilo',
              alTocar: () {
                _terminarEdicionInlineTexto();
                _abrirEditorTexto(existente: tx);
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'Duplicar',
              alTocar: () {
                final copia = TextoNotebook.fromJson(tx.toJson());
                final nuevo = TextoNotebook(
                  id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
                  capaId: _capaActivaId,
                  estilo: copia.estilo,
                  fuente: copia.fuente,
                  negrita: copia.negrita,
                  cursiva: copia.cursiva,
                  subrayado: copia.subrayado,
                  x: (copia.x + 0.04).clamp(0.0, 0.85),
                  y: (copia.y + 0.04).clamp(0.0, 0.88),
                  w: copia.w,
                  texto: copia.texto,
                  colorTexto: copia.colorTexto,
                  colorFondo: copia.colorFondo,
                  tamano: copia.tamano,
                  rotacion: copia.rotacion,
                  lineaK: null,
                );
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.textos.add(nuevo);
                  _seleccionTextoId = nuevo.id;
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'Copiar',
              alTocar: () {
                _portapapelesTxt = TextoNotebook.fromJson(tx.toJson());
                avisoCorto(context, 'Texto copiado.');
              },
            ),
            if (_portapapelesTxt != null) ...[
              const SizedBox(width: 4),
              _MiniBtnOscuro(
                texto: 'Pegar',
                alTocar: () {
                  final p = TextoNotebook.fromJson(_portapapelesTxt!.toJson());
                  final nuevo = TextoNotebook(
                    id: 'tx_${DateTime.now().microsecondsSinceEpoch}',
                    capaId: _capaActivaId,
                    estilo: p.estilo,
                    fuente: p.fuente,
                    negrita: p.negrita,
                    cursiva: p.cursiva,
                    subrayado: p.subrayado,
                    x: (p.x + 0.04).clamp(0.0, 0.85),
                    y: (p.y + 0.04).clamp(0.0, 0.88),
                    w: p.w,
                    texto: p.texto,
                    colorTexto: p.colorTexto,
                    colorFondo: p.colorFondo,
                    tamano: p.tamano,
                    rotacion: p.rotacion,
                  );
                  _empujarHistorial(pag);
                  setState(() {
                    pag.lienzo.textos.add(nuevo);
                    _seleccionTextoId = nuevo.id;
                  });
                  _programarGuardado();
                },
              ),
            ],
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              llave: const ValueKey('nb_sel_txt_achicar'),
              texto: 'A−',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  final prev = tx.tamano;
                  tx.tamano = (prev - 3.0).clamp(10.0, 78.0);
                  tx.w = (tx.w * (tx.tamano / math.max(10.0, prev))).clamp(0.14, 0.96);
                  if (tx.estilo == 'texto' && tx.lineaK != null) {
                    tx.y = GeometriaNotebook.calcularYEnRenglon(
                      lineaK: tx.lineaK!,
                      fuente: tx.fuente,
                      tamanoBase: tx.tamano,
                    );
                  }
                });
                _programarGuardado();
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '${tx.tamano.round()}',
                style: const TextStyle(color: Color(0xFFBAE6FD), fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
            _MiniBtnOscuro(
              llave: const ValueKey('nb_sel_txt_agrandar'),
              texto: 'A+',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  final prev = tx.tamano;
                  tx.tamano = (prev + 3.0).clamp(10.0, 78.0);
                  tx.w = (tx.w * (tx.tamano / math.max(10.0, prev))).clamp(0.14, 0.96);
                  if (tx.estilo == 'texto' && tx.lineaK != null) {
                    tx.y = GeometriaNotebook.calcularYEnRenglon(
                      lineaK: tx.lineaK!,
                      fuente: tx.fuente,
                      tamanoBase: tx.tamano,
                    );
                  }
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              texto: 'U',
              activo: tx.subrayado,
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => tx.subrayado = !tx.subrayado);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 5),
            _construirTiraFuentes(
              fuenteActual: tx.fuente,
              prefijoKey: 'nb_sel_font',
              alElegir: (clave) {
                _empujarHistorial(pag);
                setState(() {
                  tx.fuente = clave;
                  _fuenteActiva = clave;
                  if (tx.estilo == 'texto' && tx.lineaK != null) {
                    tx.y = GeometriaNotebook.calcularYEnRenglon(
                      lineaK: tx.lineaK!,
                      fuente: tx.fuente,
                      tamanoBase: tx.tamano,
                    );
                  }
                });
                _programarGuardado();
              },
            ),
            for (final hex in _coloresPluma.take(6))
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: GestureDetector(
                  onTap: () {
                    _empujarHistorial(pag);
                    setState(() => tx.colorTexto = hex);
                    _programarGuardado();
                  },
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: ColorHojaNotebook.aColor(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: tx.colorTexto.toLowerCase() == hex.toLowerCase()
                            ? const Color(0xFF38BDF8)
                            : Colors.white30,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
          ),
          const SizedBox(width: 6),
          _MiniBtnOscuro(
            llave: const ValueKey('nb_sel_done'),
            texto: '✓ Listo',
            activo: true,
            alTocar: () {
              _terminarEdicionInlineTexto();
              setState(() => _seleccionTextoId = null);
            },
          ),
        ],
      ),
    );
  }
}

class _BtnChromeNB extends StatelessWidget {
  const _BtnChromeNB({
    required this.llave,
    required this.icono,
    required this.tinta,
    this.alTocar,
  });

  final Key llave;
  final IconData icono;
  final Color tinta;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: llave,
      borderRadius: BorderRadius.circular(9),
      onTap: alTocar,
      child: SizedBox(
        width: 31,
        height: 36,
        child: Icon(icono, size: 18, color: tinta),
      ),
    );
  }
}

class _BtnNavInferiorNB extends StatelessWidget {
  const _BtnNavInferiorNB({
    required this.llave,
    required this.icono,
    required this.etiqueta,
    required this.tinta,
    required this.alTocar,
  });

  final Key llave;
  final IconData icono;
  final String etiqueta;
  final Color tinta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        key: llave,
        onTap: alTocar,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, size: 20, color: tinta),
            const SizedBox(height: 2),
            Text(
              etiqueta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: tinta),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBtnOscuro extends StatelessWidget {
  const _MiniBtnOscuro({
    this.llave,
    required this.texto,
    required this.alTocar,
    this.activo = false,
  });

  final Key? llave;
  final String texto;
  final VoidCallback alTocar;
  final bool activo;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: llave,
      borderRadius: BorderRadius.circular(7),
      onTap: alTocar,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? Colors.white : Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(
          texto,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: activo ? const Color(0xFF0F172A) : Colors.white,
          ),
        ),
      ),
    );
  }
}

// ── Pintor canónico del papel (20×28 bandas cuadradas) + capas + trazos + líneas ──

class _PintorPapelYTrazos extends CustomPainter {
  _PintorPapelYTrazos({
    required this.colorHojaHex,
    required this.plantilla,
    required this.capas,
    required this.trazos,
    required this.formas,
    this.trazoEnCurso,
    this.formaEnCurso,
    this.cursorBorrador,
    this.radioBorrador = 0.026,
  });

  final String colorHojaHex;
  final String plantilla;
  final List<CapaNotebook> capas;
  final List<TrazoNotebook> trazos;
  final List<FormaNotebook> formas;
  final TrazoNotebook? trazoEnCurso;
  final FormaNotebook? formaEnCurso;
  final Offset? cursorBorrador;
  final double radioBorrador;

  bool _capaVisible(String id) {
    final c = capas.where((x) => x.id == id).firstOrNull;
    return c == null ? true : c.visible;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final papel = ColorHojaNotebook.aColor(colorHojaHex);
    final esOscuro = ColorHojaNotebook.esOscuro(colorHojaHex);
    canvas.drawRect(Offset.zero & size, Paint()..color = papel);

    final colorLinea = esOscuro
        ? Colors.white.withValues(alpha: 0.14)
        : const Color(0xFF0F172A).withValues(alpha: 0.105);
    final colorMargen = esOscuro
        ? const Color(0xFFF472B6).withValues(alpha: 0.42)
        : const Color(0xFFE11D48).withValues(alpha: 0.28);

    final pLinea = Paint()
      ..color = colorLinea
      ..strokeWidth = 1.0;

    final pasoY = size.height / GeometriaNotebook.bandasY;
    final pasoX = size.width / GeometriaNotebook.columnasX;

    if (plantilla == 'rayado' || plantilla == 'cornell') {
      final maxK = plantilla == 'cornell' ? 22 : GeometriaNotebook.ultimaLineaRayado;
      for (var k = GeometriaNotebook.primeraLineaRayado; k <= maxK; k++) {
        final y = k * pasoY;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pLinea);
      }
      final margenX = size.width * (plantilla == 'cornell' ? 0.28 : 0.115);
      final pMargen = Paint()
        ..color = colorMargen
        ..strokeWidth = 1.3;
      canvas.drawLine(
        Offset(margenX, 0),
        Offset(margenX, plantilla == 'cornell' ? (22 * pasoY) : size.height),
        pMargen,
      );
      if (plantilla == 'cornell') {
        final sumY = 22 * pasoY;
        canvas.drawLine(Offset(0, sumY), Offset(size.width, sumY), pMargen);
        for (var k = 23; k <= GeometriaNotebook.ultimaLineaRayado; k++) {
          final y = k * pasoY;
          canvas.drawLine(Offset(0, y), Offset(size.width, y), pLinea);
        }
      }
    } else if (plantilla == 'cuadricula') {
      for (var c = 1; c < GeometriaNotebook.columnasX; c++) {
        final x = c * pasoX;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), pLinea);
      }
      for (var k = 1; k < GeometriaNotebook.bandasY; k++) {
        final y = k * pasoY;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pLinea);
      }
    } else if (plantilla == 'puntos') {
      final pPunto = Paint()
        ..color = esOscuro ? Colors.white.withValues(alpha: 0.25) : const Color(0xFF0F172A).withValues(alpha: 0.21);
      final rPt = 1.3 * (size.width / GeometriaNotebook.anchoBase);
      for (var c = 1; c < GeometriaNotebook.columnasX; c++) {
        final x = c * pasoX;
        for (var k = 1; k < GeometriaNotebook.bandasY; k++) {
          canvas.drawCircle(Offset(x, k * pasoY), rPt, pPunto);
        }
      }
    }

    for (final tr in trazos) {
      if (tr.tipo == 'resaltador' && _capaVisible(tr.capaId)) _pintarTrazo(canvas, size, tr, esOscuro);
    }
    if (trazoEnCurso != null && trazoEnCurso!.tipo == 'resaltador') {
      _pintarTrazo(canvas, size, trazoEnCurso!, esOscuro);
    }

    for (final fm in formas) {
      if (_capaVisible(fm.capaId)) _pintarForma(canvas, size, fm);
    }
    if (formaEnCurso != null) {
      _pintarForma(canvas, size, formaEnCurso!);
    }

    for (final tr in trazos) {
      if (tr.tipo != 'resaltador' && _capaVisible(tr.capaId)) _pintarTrazo(canvas, size, tr, esOscuro);
    }
    if (trazoEnCurso != null && trazoEnCurso!.tipo != 'resaltador') {
      _pintarTrazo(canvas, size, trazoEnCurso!, esOscuro);
    }

    if (cursorBorrador != null) {
      final centro = Offset(cursorBorrador!.dx * size.width, cursorBorrador!.dy * size.height);
      final rPx = math.max(7.0, radioBorrador * size.width);
      canvas.drawCircle(centro, rPx, Paint()..color = const Color(0x28EF4444));
      canvas.drawCircle(
        centro,
        rPx,
        Paint()
          ..color = const Color(0xFFEF4444)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
  }

  void _pintarTrazo(Canvas canvas, Size size, TrazoNotebook tr, bool esOscuro) {
    if (tr.puntos.isEmpty) return;
    final baseColor = ColorHojaNotebook.aColor(tr.color, const Color(0xFF18181B));
    final esRes = tr.tipo == 'resaltador';
    final escala = size.width / GeometriaNotebook.anchoBase;
    final paint = Paint()
      ..color = esRes ? baseColor.withValues(alpha: esOscuro ? 0.38 : 0.42) : baseColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = tr.grosor * escala;

    final pts = [for (final p in tr.puntos) Offset(p.dx * size.width, p.dy * size.height)];
    if (pts.length == 1) {
      canvas.drawCircle(pts.first, paint.strokeWidth / 2, Paint()..color = paint.color);
      return;
    }
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    canvas.drawPath(path, paint);
  }

  void _pintarForma(Canvas canvas, Size size, FormaNotebook fm) {
    final p1 = Offset(fm.x1 * size.width, fm.y1 * size.height);
    final p2 = Offset(fm.x2 * size.width, fm.y2 * size.height);
    final escala = size.width / GeometriaNotebook.anchoBase;
    final color = ColorHojaNotebook.aColor(fm.color, const Color(0xFF18181B));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = fm.grosor * escala;

    if (fm.tipo == 'linea') {
      canvas.drawLine(p1, p2, paint);
      return;
    }
    if (fm.tipo == 'linea_punteada') {
      final path = Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy);
      for (final metric in path.computeMetrics()) {
        var dist = 0.0;
        while (dist < metric.length) {
          final fin = math.min(dist + 6.5 * escala, metric.length);
          canvas.drawPath(metric.extractPath(dist, fin), paint);
          dist += 11.5 * escala;
        }
      }
      return;
    }
    if (fm.tipo == 'linea_ondulada') {
      final dx = p2.dx - p1.dx;
      final dy = p2.dy - p1.dy;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 2) {
        canvas.drawLine(p1, p2, paint);
        return;
      }
      final ux = dx / len;
      final uy = dy / len;
      final nx = -uy;
      final ny = ux;
      final amp = math.max(3.0, fm.grosor * 1.15) * escala;
      final pasos = math.max(12, (len / (4 * escala)).round());
      final path = Path()..moveTo(p1.dx, p1.dy);
      for (var i = 1; i <= pasos; i++) {
        final t = i / pasos;
        final off = math.sin(t * (len / (4.5 * escala))) * amp;
        path.lineTo(p1.dx + dx * t + nx * off, p1.dy + dy * t + ny * off);
      }
      canvas.drawPath(path, paint);
      return;
    }

    if (fm.tipo == 'flecha') {
      canvas.drawLine(p1, p2, paint);
      final ang = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
      final largo = 10.5 * escala;
      final a1 = Offset(p2.dx - largo * math.cos(ang - 0.48), p2.dy - largo * math.sin(ang - 0.48));
      final a2 = Offset(p2.dx - largo * math.cos(ang + 0.48), p2.dy - largo * math.sin(ang + 0.48));
      final head = Path()
        ..moveTo(a1.dx, a1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(a2.dx, a2.dy);
      canvas.drawPath(head, paint);
      return;
    }

    final rect = Rect.fromPoints(p1, p2);
    if (fm.tipo == 'circulo') {
      canvas.drawOval(rect, paint);
    } else if (fm.tipo == 'caja') {
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), paint);
    } else if (fm.tipo == 'caja_punteada') {
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(12));
      final path = Path()..addRRect(rrect);
      for (final metric in path.computeMetrics()) {
        var dist = 0.0;
        while (dist < metric.length) {
          final fin = math.min(dist + 6.5, metric.length);
          canvas.drawPath(metric.extractPath(dist, fin), paint);
          dist += 11.5;
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PintorPapelYTrazos oldDelegate) => true;
}


// ── Elementos flotantes en la hoja (Stickers recortados y Etiquetas/Post-its) ─

Path _construirPathRecorteSticker(Size size, ImagenNotebook im) {
  if (im.recortePoligono != null && im.recortePoligono!.length >= 3) {
    final pts = im.recortePoligono!;
    final path = Path()..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
    }
    path.close();
    return path;
  }
  if (im.recorteRect != null && im.recorteRect!.length == 4) {
    final r = im.recorteRect!;
    final rect = Rect.fromLTRB(
      (r[0] * size.width).clamp(0.0, size.width),
      (r[1] * size.height).clamp(0.0, size.height),
      (r[2] * size.width).clamp(0.0, size.width),
      (r[3] * size.height).clamp(0.0, size.height),
    );
    return Path()..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)));
  }
  return Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)));
}

class _ClipperStickerNotebook extends CustomClipper<Path> {
  _ClipperStickerNotebook(this.imagen);

  final ImagenNotebook imagen;

  @override
  Path getClip(Size size) => _construirPathRecorteSticker(size, imagen);

  @override
  bool shouldReclip(covariant _ClipperStickerNotebook oldClipper) => true;
}

class _PintorBordeSticker extends CustomPainter {
  _PintorBordeSticker(this.imagen);

  final ImagenNotebook imagen;

  @override
  void paint(Canvas canvas, Size size) {
    if (!imagen.stickerBorde) return;
    final path = _construirPathRecorteSticker(size, imagen);
    canvas.drawShadow(path, const Color(0x550F172A), 6, false);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7.0,
    );
  }

  @override
  bool shouldRepaint(covariant _PintorBordeSticker oldDelegate) => true;
}

Widget _miniaturaImagenSticker(ImagenNotebook imagen) {
  Widget foto;
  if ((imagen.rutaLocal ?? '').isNotEmpty && File(imagen.rutaLocal!).existsSync()) {
    foto = Image.file(File(imagen.rutaLocal!), fit: BoxFit.cover, width: double.infinity, height: double.infinity);
  } else if (imagen.url.isNotEmpty) {
    foto = Image.network(
      imagen.url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => const ColoredBox(
        color: Color(0xFFE2E8F0),
        child: Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  } else {
    foto = const ColoredBox(
      color: Color(0xFFE2E8F0),
      child: Center(child: Icon(Icons.image_outlined)),
    );
  }
  return CustomPaint(
    painter: _PintorBordeSticker(imagen),
    child: ClipPath(
      clipper: _ClipperStickerNotebook(imagen),
      child: foto,
    ),
  );
}

class _PosicionImagenSticker extends StatelessWidget {
  const _PosicionImagenSticker({
    required this.imagen,
    required this.sizeHoja,
    required this.interactivo,
    required this.seleccionado,
    required this.alSeleccionar,
    required this.alActivarModoMover,
    required this.alDobleToque,
    required this.alIniciarArrastre,
    required this.alMover,
    required this.alRedimensionar,
    required this.alRotar,
    required this.alSoltar,
  });

  final ImagenNotebook imagen;
  final Size sizeHoja;
  final bool interactivo;
  final bool seleccionado;
  final VoidCallback alSeleccionar;
  final VoidCallback alActivarModoMover;
  final VoidCallback alDobleToque;
  final VoidCallback alIniciarArrastre;
  final void Function(double dxNorm, double dyNorm) alMover;
  final void Function(double dwNorm, double dhNorm) alRedimensionar;
  final ValueChanged<double> alRotar;
  final VoidCallback alSoltar;

  Widget _puntoEsquina({
    Key? key,
    double? top,
    double? bottom,
    double? left,
    double? right,
  }) =>
      Positioned(
        top: top,
        bottom: bottom,
        left: left,
        right: right,
        child: GestureDetector(
          key: key,
          onPanStart: (_) => alIniciarArrastre(),
          onPanUpdate: (d) {
            final signoX = left != null ? -1.0 : 1.0;
            final signoY = top != null ? -1.0 : 1.0;
            alRedimensionar(
              (d.delta.dx * signoX) / math.max(1.0, sizeHoja.width),
              (d.delta.dy * signoY) / math.max(1.0, sizeHoja.height),
            );
          },
          onPanEnd: (_) => alSoltar(),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF2563EB), width: 2.2),
              boxShadow: const [BoxShadow(color: Color(0x280F172A), blurRadius: 4)],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final wPx = imagen.w * sizeHoja.width;
    final hPx = imagen.h * sizeHoja.height;
    return Positioned(
      left: imagen.x * sizeHoja.width,
      top: imagen.y * sizeHoja.height,
      width: wPx,
      height: hPx,
      child: Transform.rotate(
        angle: imagen.rotacion * math.pi / 180.0,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: interactivo ? HitTestBehavior.opaque : HitTestBehavior.translucent,
                onTap: interactivo ? alSeleccionar : null,
                onDoubleTap: interactivo ? alDobleToque : alActivarModoMover,
                onLongPress: interactivo ? alDobleToque : alActivarModoMover,
                onPanStart: interactivo
                    ? (_) {
                        alSeleccionar();
                        alIniciarArrastre();
                      }
                    : null,
                onPanUpdate: interactivo
                    ? (d) => alMover(
                          d.delta.dx / math.max(1.0, sizeHoja.width),
                          d.delta.dy / math.max(1.0, sizeHoja.height),
                        )
                    : null,
                onPanEnd: interactivo ? (_) => alSoltar() : null,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: seleccionado
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF2563EB), width: 1.8),
                        )
                      : null,
                  child: _miniaturaImagenSticker(imagen),
                ),
              ),
            ),
            if (seleccionado && interactivo) ...[
              _puntoEsquina(top: -8, left: -8),
              _puntoEsquina(top: -8, right: -8),
              _puntoEsquina(bottom: -8, left: -8),
              _puntoEsquina(bottom: -8, right: -8),
              Positioned(
                top: -28,
                right: -6,
                child: GestureDetector(
                  key: ValueKey('nb_rot_img_${imagen.id}'),
                  onPanStart: (_) => alIniciarArrastre(),
                  onPanUpdate: (d) => alRotar((d.delta.dx - d.delta.dy) * 0.9),
                  onPanEnd: (_) => alSoltar(),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.rotate_right_rounded, size: 13, color: Colors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PosicionTextoNotebook extends StatelessWidget {
  const _PosicionTextoNotebook({
    required this.item,
    required this.sizeHoja,
    required this.interactivo,
    required this.seleccionado,
    this.editandoInline = false,
    this.ctrlInline,
    this.focoInline,
    this.alCambiarTextoInline,
    required this.alSeleccionar,
    required this.alActivarModoMover,
    required this.alEditar,
    required this.alIniciarArrastre,
    required this.alMover,
    required this.alEscalarTamano,
    required this.alRotar,
    required this.alSoltar,
  });

  final TextoNotebook item;
  final Size sizeHoja;
  final bool interactivo;
  final bool seleccionado;
  final bool editandoInline;
  final TextEditingController? ctrlInline;
  final FocusNode? focoInline;
  final ValueChanged<String>? alCambiarTextoInline;
  final VoidCallback alSeleccionar;
  final VoidCallback alActivarModoMover;
  final VoidCallback alEditar;
  final VoidCallback alIniciarArrastre;
  final void Function(double dxNorm, double dyNorm) alMover;
  final void Function(double dxNorm, double dyNorm) alEscalarTamano;
  final ValueChanged<double> alRotar;
  final VoidCallback alSoltar;

  Widget _puntoEsquina({
    Key? key,
    double? top,
    double? bottom,
    double? left,
    double? right,
  }) =>
      Positioned(
        top: top,
        bottom: bottom,
        left: left,
        right: right,
        child: GestureDetector(
          key: key,
          onPanStart: (_) => alIniciarArrastre(),
          onPanUpdate: (d) {
            final signoX = left != null ? -1.0 : 1.0;
            final signoY = top != null ? -1.0 : 1.0;
            alEscalarTamano(
              (d.delta.dx * signoX) / math.max(1.0, sizeHoja.width),
              (d.delta.dy * signoY) / math.max(1.0, sizeHoja.height),
            );
          },
          onPanEnd: (_) => alSoltar(),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF2563EB), width: 2.2),
              boxShadow: const [BoxShadow(color: Color(0x280F172A), blurRadius: 4)],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final escala = sizeHoja.width / GeometriaNotebook.anchoBase;
    final cTexto = ColorHojaNotebook.aColor(item.colorTexto, const Color(0xFF18181B));
    final cFondo = ColorHojaNotebook.aColor(item.colorFondo, const Color(0xFFFDE047));
    final anchoMax = item.w * sizeHoja.width;
    final estiloBase = FuenteNotebook.estilo(
      clave: item.fuente,
      fontSize: (item.estilo == 'titulo' ? item.tamano + 3 : item.tamano) * escala,
      color: cTexto,
      negrita: item.negrita || item.estilo == 'etiqueta' || item.estilo == 'titulo',
      cursiva: item.cursiva,
      height: item.estilo == 'texto' ? 1.0 : 1.22,
    );
    final estiloTxt = item.subrayado
        ? estiloBase.copyWith(decoration: TextDecoration.underline, decorationColor: cTexto)
        : estiloBase;

    final Widget contenidoWidget = (editandoInline && ctrlInline != null && focoInline != null)
        ? ConstrainedBox(
            constraints: BoxConstraints(minWidth: 72, maxWidth: math.max(96.0, anchoMax)),
            child: IntrinsicWidth(
              child: TextField(
                key: ValueKey('nb_inline_txt_${item.id}'),
                controller: ctrlInline,
                focusNode: focoInline,
                maxLines: null,
                textAlign: item.estilo == 'titulo' ? TextAlign.center : TextAlign.left,
                style: estiloTxt,
                onChanged: alCambiarTextoInline,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          )
        : Text(
            item.texto,
            textAlign: item.estilo == 'titulo' ? TextAlign.center : TextAlign.left,
            style: estiloTxt,
          );

    Widget cuerpo;
    if (item.estilo == 'etiqueta') {
      cuerpo = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cFondo,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x18000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: contenidoWidget,
      );
    } else if (item.estilo == 'postit') {
      cuerpo = Container(
        width: anchoMax,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: cFondo,
          borderRadius: BorderRadius.circular(6),
          boxShadow: const [BoxShadow(color: Color(0x2B0F172A), blurRadius: 8, offset: Offset(0, 4))],
        ),
        child: contenidoWidget,
      );
    } else if (item.estilo == 'titulo') {
      cuerpo = Container(
        constraints: BoxConstraints(maxWidth: anchoMax),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: cFondo.withValues(alpha: 0.24),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: cTexto, width: 1.8),
        ),
        child: contenidoWidget,
      );
    } else {
      cuerpo = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: anchoMax),
        child: contenidoWidget,
      );
    }

    return Positioned(
      left: item.x * sizeHoja.width,
      top: item.y * sizeHoja.height,
      child: Transform.rotate(
        angle: item.rotacion * math.pi / 180.0,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            GestureDetector(
              key: ValueKey('nb_txt_obj_${item.id}'),
              behavior: interactivo ? HitTestBehavior.opaque : HitTestBehavior.translucent,
              onTap: (interactivo && !editandoInline) ? alSeleccionar : null,
              onDoubleTap: (interactivo && !editandoInline) ? alEditar : (editandoInline ? null : alActivarModoMover),
              onLongPress: (interactivo && !editandoInline) ? alEditar : (editandoInline ? null : alActivarModoMover),
              onPanStart: (interactivo && !editandoInline)
                  ? (_) {
                      alSeleccionar();
                      alIniciarArrastre();
                    }
                  : null,
              onPanUpdate: (interactivo && !editandoInline)
                  ? (d) => alMover(
                        d.delta.dx / math.max(1.0, sizeHoja.width),
                        d.delta.dy / math.max(1.0, sizeHoja.height),
                      )
                  : null,
              onPanEnd: (interactivo && !editandoInline) ? (_) => alSoltar() : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: seleccionado
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF2563EB), width: 1.6),
                      )
                    : null,
                child: cuerpo,
              ),
            ),
            if (seleccionado && interactivo) ...[
              _puntoEsquina(top: -8, left: -8),
              _puntoEsquina(top: -8, right: -8),
              _puntoEsquina(bottom: -8, left: -8),
              _puntoEsquina(
                key: ValueKey('nb_resize_txt_${item.id}'),
                bottom: -8,
                right: -8,
              ),
              Positioned(
                top: -28,
                right: -6,
                child: GestureDetector(
                  key: ValueKey('nb_rot_txt_${item.id}'),
                  onPanStart: (_) => alIniciarArrastre(),
                  onPanUpdate: (d) => alRotar((d.delta.dx - d.delta.dy) * 0.9),
                  onPanEnd: (_) => alSoltar(),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.rotate_right_rounded, size: 13, color: Colors.white),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Colección Personal «Mis Stickers» + Packs por categoría ────────

class _PackStickerRapido {
  const _PackStickerRapido({
    required this.texto,
    required this.estilo,
    required this.colorFondo,
    required this.colorTexto,
  });

  final String texto;
  final String estilo;
  final String colorFondo;
  final String colorTexto;
}

const _packsStickers = <String, List<_PackStickerRapido>>{
  'Estudio': [
    _PackStickerRapido(texto: '★ Importante', estilo: 'etiqueta', colorFondo: '#fef08a', colorTexto: '#854d0e'),
    _PackStickerRapido(texto: '✓ Repasar', estilo: 'etiqueta', colorFondo: '#bbf7d0', colorTexto: '#166534'),
    _PackStickerRapido(texto: '⚡ Examen', estilo: 'etiqueta', colorFondo: '#fecdd3', colorTexto: '#9f1239'),
    _PackStickerRapido(texto: 'Resumen clave', estilo: 'postit', colorFondo: '#dbeafe', colorTexto: '#1e3a8a'),
  ],
  'Trabajo': [
    _PackStickerRapido(texto: '📌 Pendiente', estilo: 'etiqueta', colorFondo: '#fed7aa', colorTexto: '#9a3412'),
    _PackStickerRapido(texto: '✓ Listo', estilo: 'etiqueta', colorFondo: '#d1fae5', colorTexto: '#065f46'),
    _PackStickerRapido(texto: 'Meta hoy', estilo: 'titulo', colorFondo: '#2563eb', colorTexto: '#1e40af'),
    _PackStickerRapido(texto: 'Acuerdo', estilo: 'postit', colorFondo: '#fef9c3', colorTexto: '#713f12'),
  ],
  'Destacados': [
    _PackStickerRapido(texto: '❤ Favorito', estilo: 'etiqueta', colorFondo: '#fbcfe8', colorTexto: '#9d174d'),
    _PackStickerRapido(texto: '💡 Idea', estilo: 'etiqueta', colorFondo: '#e9d5ff', colorTexto: '#6b21a8'),
    _PackStickerRapido(texto: 'ATENCIÓN', estilo: 'titulo', colorFondo: '#dc2626', colorTexto: '#991b1b'),
    _PackStickerRapido(texto: 'Nota rápida', estilo: 'postit', colorFondo: '#fde68a', colorTexto: '#78350f'),
  ],
};

class _HojaMisStickersNotebook extends StatefulWidget {
  const _HojaMisStickersNotebook({
    required this.tema,
    required this.uid,
    required this.stickersIniciales,
    required this.alElegirStickerGuardado,
    required this.alElegirPackRapido,
    required this.alCrearDesdeOrigen,
    required this.alEliminarSticker,
  });

  final TemaAgenda tema;
  final int uid;
  final List<StickerGuardadoNotebook> stickersIniciales;
  final ValueChanged<StickerGuardadoNotebook> alElegirStickerGuardado;
  final ValueChanged<_PackStickerRapido> alElegirPackRapido;
  final void Function(ImageSource origen, bool recortarComoSticker) alCrearDesdeOrigen;
  final Future<void> Function(StickerGuardadoNotebook) alEliminarSticker;

  @override
  State<_HojaMisStickersNotebook> createState() => _HojaMisStickersNotebookState();
}

class _HojaMisStickersNotebookState extends State<_HojaMisStickersNotebook> {
  late final List<StickerGuardadoNotebook> _lista = List<StickerGuardadoNotebook>.from(widget.stickersIniciales);
  String _catActiva = 'Mis Stickers';

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final cats = <String>['Mis Stickers', ..._packsStickers.keys];
    return Container(
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: t.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pegatinas y Mis Stickers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
                      ),
                      Text(
                        'Stickers desde fotos o paquetes por categoría',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: t.tinta2, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final c in cats)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(c, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        selected: _catActiva == c,
                        onSelected: (_) => setState(() => _catActiva = c),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (_catActiva != 'Mis Stickers')
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: (_packsStickers[_catActiva] ?? const []).length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 2.3,
                ),
                itemBuilder: (_, i) {
                  final pk = _packsStickers[_catActiva]![i];
                  final bg = ColorHojaNotebook.aColor(pk.colorFondo);
                  final fg = ColorHojaNotebook.aColor(pk.colorTexto);
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.alElegirPackRapido(pk),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: pk.estilo == 'titulo' ? t.superficie : bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: pk.estilo == 'titulo' ? bg : t.borde, width: 1.6),
                      ),
                      child: Text(
                        pk.texto,
                        style: TextStyle(color: fg, fontSize: 13.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  );
                },
              )
            else ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('nb_btn_crear_sticker_foto'),
                    onPressed: () => widget.alCrearDesdeOrigen(ImageSource.gallery, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: t.acento,
                      foregroundColor: t.acentoTinta,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    ),
                    icon: const Icon(Icons.content_cut_rounded, size: 17),
                    label: const Text('Crear sticker (Galería)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => widget.alCrearDesdeOrigen(ImageSource.camera, true),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  icon: const Icon(Icons.photo_camera_outlined, size: 17),
                  label: const Text('Cámara', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => widget.alCrearDesdeOrigen(ImageSource.gallery, false),
                icon: const Icon(Icons.image_outlined, size: 16),
                label: const Text('Insertar foto completa sin recortar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 6),
            if (_lista.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                decoration: BoxDecoration(
                  color: t.fondo,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.borde),
                ),
                child: Column(
                  children: [
                    Icon(Icons.auto_awesome_mosaic_outlined, size: 30, color: t.tinta2),
                    const SizedBox(height: 8),
                    Text(
                      'Tu colección de stickers está vacía',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: t.tinta),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Elige una imagen de tu galería, recorta su silueta libre con el dedo y quedará guardada aquí para siempre.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: t.tinta2),
                    ),
                  ],
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _lista.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1,
                ),
                itemBuilder: (ctx, i) {
                  final stk = _lista[i];
                  final previewImg = stk.aImagenEnHoja();
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: InkWell(
                          key: ValueKey('nb_stk_item_${stk.id}'),
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => widget.alElegirStickerGuardado(stk),
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: t.fondo,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: t.borde),
                            ),
                            child: _miniaturaImagenSticker(previewImg),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: GestureDetector(
                          onTap: () async {
                            await widget.alEliminarSticker(stk);
                            if (mounted) {
                              setState(() => _lista.removeWhere((x) => x.id == stk.id));
                            }
                          },
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: const BoxDecoration(
                              color: Color(0xB80F172A),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Crear / Editar Cuaderno ───────────────────────────────────────

class _HojaEditarCuaderno extends StatefulWidget {
  const _HojaEditarCuaderno({
    required this.tema,
    required this.uid,
    this.existente,
  });

  final TemaAgenda tema;
  final int uid;
  final CuadernoNotebook? existente;

  @override
  State<_HojaEditarCuaderno> createState() => _HojaEditarCuadernoState();
}

class _HojaEditarCuadernoState extends State<_HojaEditarCuaderno> {
  late final TextEditingController _tituloCtrl = TextEditingController(
    text: widget.existente?.titulo ?? '',
  );
  late String _portada = widget.existente?.colorPortada ?? 'lavanda';
  late String _icono = widget.existente?.icono ?? '📓';
  String _plantillaInicial = 'rayado';
  String _colorHojaInicial = '#fbf8f1';
  bool _guardando = false;

  @override
  void dispose() {
    _tituloCtrl.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    final titulo = _tituloCtrl.text.trim().isEmpty ? 'Mi cuaderno' : _tituloCtrl.text.trim();
    final app = context.read<AppEstado>();
    setState(() => _guardando = true);
    try {
      final guardado = await NotebookOffline.instancia.guardarCuaderno(
        app.api,
        widget.uid,
        id: widget.existente?.id,
        clienteUuid: widget.existente?.clienteUuid,
        titulo: titulo,
        colorPortada: _portada,
        icono: _icono,
        plantillaInicial: _plantillaInicial,
        colorHojaInicial: _colorHojaInicial,
        local: app.local,
      );
      if (!mounted) return;
      Navigator.of(context).pop(guardado);
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.only(bottom: inset),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: t.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Text(
              widget.existente == null ? 'Nuevo cuaderno' : 'Editar cuaderno',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('nb_input_titulo_cuaderno'),
              controller: _tituloCtrl,
              autofocus: widget.existente == null,
              style: TextStyle(fontWeight: FontWeight.w700, color: t.tinta),
              decoration: InputDecoration(
                labelText: 'Nombre del cuaderno',
                hintText: 'Ej. Ideas comerciales, Apuntes, Reuniones…',
                filled: true,
                fillColor: t.fondo,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 14),
            Text('Ícono y portada', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final ic in _iconosCuaderno)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _icono = ic),
                    child: Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _icono == ic ? t.acentoSuave : t.fondo,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _icono == ic ? t.acento : t.borde, width: _icono == ic ? 2 : 1),
                      ),
                      child: Text(ic, style: const TextStyle(fontSize: 19)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _PortadaNotebook.todas)
                  ChoiceChip(
                    label: Text(p.nombre, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    avatar: CircleAvatar(backgroundColor: p.fondo, radius: 7),
                    selected: _portada == p.clave,
                    onSelected: (_) => setState(() => _portada = p.clave),
                  ),
              ],
            ),
            if (widget.existente == null) ...[
              const SizedBox(height: 14),
              Text(
                'Pauta y color inicial de la hoja',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final pl in _plantillasPapel)
                    ChoiceChip(
                      label: Text(pl.nombre, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      selected: _plantillaInicial == pl.clave,
                      onSelected: (_) => setState(() => _plantillaInicial = pl.clave),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ch in ColorHojaNotebook.todos)
                    GestureDetector(
                      key: ValueKey('nb_init_hoja_${ch.hex}'),
                      onTap: () => setState(() => _colorHojaInicial = ch.hex),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: ColorHojaNotebook.aColor(ch.hex),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _colorHojaInicial == ch.hex ? t.acento : Colors.black26,
                            width: _colorHojaInicial == ch.hex ? 2.2 : 1,
                          ),
                        ),
                        child: Text(
                          ch.nombre,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: ColorHojaNotebook.esOscuro(ch.hex) ? Colors.white : const Color(0xFF18181B),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  key: const ValueKey('nb_btn_guardar_cuaderno'),
                  onPressed: _guardando ? null : _guardar,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.acento,
                    foregroundColor: t.acentoTinta,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    _guardando ? 'Guardando…' : (widget.existente == null ? 'Crear cuaderno' : 'Guardar'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Estilo y Color de la Hoja ─────────────────────────────────────

class _HojaEstiloPapelNotebook extends StatefulWidget {
  const _HojaEstiloPapelNotebook({
    required this.tema,
    required this.pagina,
    required this.alActualizar,
  });

  final TemaAgenda tema;
  final PaginaNotebook pagina;
  final void Function({String? plantilla, String? colorHoja, String? colorPestana}) alActualizar;

  @override
  State<_HojaEstiloPapelNotebook> createState() => _HojaEstiloPapelNotebookState();
}

class _HojaEstiloPapelNotebookState extends State<_HojaEstiloPapelNotebook> {
  late String _plantilla = widget.pagina.plantilla;
  late String _colorHoja = widget.pagina.colorHoja;
  late String _colorPestana = widget.pagina.colorPestana;
  late HSVColor _hsv = HSVColor.fromColor(ColorHojaNotebook.aColor(_colorHoja));
  bool _mostrarColorLibre = false;

  void _aplicarHexHoja(String hex) {
    final limpio = hex.toLowerCase();
    HapticFeedback.selectionClick();
    setState(() {
      _colorHoja = limpio;
      _hsv = HSVColor.fromColor(ColorHojaNotebook.aColor(limpio));
    });
    widget.alActualizar(colorHoja: limpio);
  }

  void _actualizarHsv(HSVColor nuevo) {
    final hex = ColorHojaNotebook.aHex(nuevo.toColor());
    setState(() {
      _hsv = nuevo;
      _colorHoja = hex;
    });
    widget.alActualizar(colorHoja: hex);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final p = widget.pagina;
    return Container(
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(color: t.borde, borderRadius: BorderRadius.circular(99)),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Diseño y color de la hoja',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Listo', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Pauta de la página', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final pl in _plantillasPapel)
                  ChoiceChip(
                    key: ValueKey('nb_plantilla_${pl.clave}'),
                    label: Text(pl.nombre, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    selected: _plantilla == pl.clave,
                    onSelected: (_) {
                      setState(() => _plantilla = pl.clave);
                      widget.alActualizar(plantilla: pl.clave);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Color de la hoja',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2),
                  ),
                ),
                Flexible(
                  child: TextButton.icon(
                    key: const ValueKey('nb_btn_color_libre'),
                    onPressed: () => setState(() => _mostrarColorLibre = !_mostrarColorLibre),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: Text(
                      _mostrarColorLibre ? 'Ocultar mezcla' : 'Color libre (${_colorHoja.toUpperCase()})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final ch in ColorHojaNotebook.todos)
                  GestureDetector(
                    key: ValueKey('nb_color_hoja_${ch.hex}'),
                    onTap: () => _aplicarHexHoja(ch.hex),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: ColorHojaNotebook.aColor(ch.hex),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _colorHoja.toLowerCase() == ch.hex.toLowerCase() ? t.acento : Colors.black26,
                          width: _colorHoja.toLowerCase() == ch.hex.toLowerCase() ? 2.4 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_colorHoja.toLowerCase() == ch.hex.toLowerCase()) ...[
                            Icon(
                              Icons.check_circle_rounded,
                              size: 14,
                              color: ColorHojaNotebook.esOscuro(ch.hex) ? Colors.white : t.acento,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            ch.nombre,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: ColorHojaNotebook.esOscuro(ch.hex) ? Colors.white : const Color(0xFF18181B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (_mostrarColorLibre) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: t.fondo,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: t.borde),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _hsv.toColor(),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.black26),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Tono libre ${_colorHoja.toUpperCase()}',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta),
                        ),
                      ],
                    ),
                    Slider(
                      value: _hsv.hue,
                      min: 0,
                      max: 360,
                      onChanged: (v) => _actualizarHsv(_hsv.withHue(v)),
                    ),
                    Slider(
                      value: _hsv.saturation,
                      min: 0,
                      max: 1,
                      onChanged: (v) => _actualizarHsv(_hsv.withSaturation(v)),
                    ),
                    Slider(
                      value: _hsv.value,
                      min: 0.06,
                      max: 1,
                      onChanged: (v) => _actualizarHsv(_hsv.withValue(v)),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Color de pestaña y marcador (${'${p.numero}'.padLeft(2, '0')})',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (final tabHex in NotebookOffline.pestanasHex)
                  GestureDetector(
                    onTap: () {
                      setState(() => _colorPestana = tabHex);
                      widget.alActualizar(colorPestana: tabHex);
                    },
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: ColorHojaNotebook.aColor(tabHex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colorPestana.toLowerCase() == tabHex.toLowerCase() ? t.tinta : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: _colorPestana.toLowerCase() == tabHex.toLowerCase()
                          ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).pop('eliminar_pagina'),
                style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Limpiar o eliminar esta página', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Agregar / Editar Etiqueta Pastel, Post-it, Título o Texto ────

class _HojaTextoNotebook extends StatefulWidget {
  const _HojaTextoNotebook({
    required this.tema,
    required this.hojaOscura,
    required this.plantilla,
    required this.fuenteInicial,
    this.estiloInicial,
    this.existente,
  });

  final TemaAgenda tema;
  final bool hojaOscura;
  final String plantilla;
  final String fuenteInicial;
  final String? estiloInicial;
  final TextoNotebook? existente;

  @override
  State<_HojaTextoNotebook> createState() => _HojaTextoNotebookState();
}

class _HojaTextoNotebookState extends State<_HojaTextoNotebook> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.existente?.texto ?? '');
  late String _estilo = widget.existente?.estilo ?? widget.estiloInicial ?? 'etiqueta';
  late String _fuente = widget.existente?.fuente ?? widget.fuenteInicial;
  late String _colorFondo = widget.existente?.colorFondo ?? '#fde047';
  late String _colorTexto = widget.existente?.colorTexto ??
      (widget.hojaOscura && ((widget.existente?.estilo ?? widget.estiloInicial ?? 'etiqueta') == 'texto' ||
              (widget.existente?.estilo ?? widget.estiloInicial ?? 'etiqueta') == 'titulo')
          ? '#ffffff'
          : '#18181b');
  late double _tamano = widget.existente?.tamano ?? 18.0;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _cambiarEstilo(String nuevo) {
    setState(() {
      _estilo = nuevo;
      if (nuevo == 'texto' || nuevo == 'titulo') {
        _colorTexto = widget.hojaOscura ? '#ffffff' : '#18181b';
      } else {
        _colorTexto = '#18181b';
      }
    });
  }

  void _guardar() {
    final txt = _ctrl.text.trim();
    if (txt.isEmpty) return;
    final esRenglon = _estilo == 'texto';
    final lineaK = esRenglon ? (widget.existente?.lineaK ?? 5) : null;
    final padIzq = widget.plantilla == 'cornell' ? 0.30 : (widget.plantilla == 'rayado' ? 0.132 : 0.06);
    final res = TextoNotebook(
      id: widget.existente?.id ?? 'tx_${DateTime.now().microsecondsSinceEpoch}',
      estilo: _estilo,
      fuente: _fuente,
      negrita: widget.existente?.negrita ?? false,
      cursiva: widget.existente?.cursiva ?? false,
      x: widget.existente?.x ?? (esRenglon ? padIzq : 0.16),
      y: esRenglon
          ? GeometriaNotebook.calcularYEnRenglon(lineaK: lineaK!, fuente: _fuente, tamanoBase: _tamano)
          : (widget.existente?.y ?? 0.18),
      w: widget.existente?.w ?? (_estilo == 'postit' ? 0.44 : 0.56),
      texto: txt,
      colorTexto: _colorTexto,
      colorFondo: _colorFondo,
      tamano: _tamano,
      rotacion: widget.existente?.rotacion ?? (_estilo == 'postit' ? -2.0 : 0.0),
      lineaK: lineaK,
    );
    Navigator.of(context).pop(res);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      padding: EdgeInsets.only(bottom: inset),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.existente == null ? 'Etiqueta, Post-it o texto' : 'Editar elemento',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final est in const [
                  ('etiqueta', 'Etiqueta pastel'),
                  ('postit', 'Post-it'),
                  ('titulo', 'Título cápsula'),
                  ('texto', 'Texto en renglón'),
                ])
                  ChoiceChip(
                    label: Text(est.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    selected: _estilo == est.$1,
                    onSelected: (_) => _cambiarEstilo(est.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Tipografía', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in FuenteNotebook.todas)
                  ChoiceChip(
                    label: Text(f.nombre, style: TextStyle(fontFamily: f.familia, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    selected: _fuente == f.clave,
                    onSelected: (_) => setState(() => _fuente = f.clave),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('nb_inp_texto_movible'),
              controller: _ctrl,
              autofocus: true,
              minLines: _estilo == 'postit' || _estilo == 'texto' ? 2 : 1,
              maxLines: 6,
              style: FuenteNotebook.estilo(clave: _fuente, fontSize: 17, color: t.tinta),
              decoration: InputDecoration(
                hintText: _estilo == 'etiqueta'
                    ? 'Ej. Punto clave / Idea central'
                    : 'Escribe tu nota o apunte…',
                filled: true,
                fillColor: t.fondo,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
            const SizedBox(height: 12),
            if (_estilo != 'texto') ...[
              Text('Color de fondo pastel', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in _coloresResaltador)
                    GestureDetector(
                      onTap: () => setState(() => _colorFondo = hex),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: ColorHojaNotebook.aColor(hex),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _colorFondo == hex ? t.acento : Colors.black26,
                            width: _colorFondo == hex ? 2.5 : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Text('Color de letra', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final hex in _coloresPluma)
                  GestureDetector(
                    onTap: () => setState(() => _colorTexto = hex),
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: ColorHojaNotebook.aColor(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _colorTexto == hex ? t.acento : Colors.black26,
                          width: _colorTexto == hex ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text('Tamaño (${_tamano.round()})', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
                Expanded(
                  child: Slider(
                    value: _tamano.clamp(10.0, 78.0),
                    min: 10,
                    max: 78,
                    onChanged: (v) => setState(() => _tamano = v),
                  ),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                FilledButton(
                  key: const ValueKey('nb_btn_colocar_texto_hoja'),
                  onPressed: _guardar,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.acento,
                    foregroundColor: t.acentoTinta,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Colocar en la hoja', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Recorte de Sticker (Silueta libre o Rectángulo + Guardar en Mis Stickers) ─

class _ResultadoRecorteModal {
  const _ResultadoRecorteModal({required this.guardarEnColeccion});

  final bool guardarEnColeccion;
}

class _HojaRecorteStickerNotebook extends StatefulWidget {
  const _HojaRecorteStickerNotebook({
    required this.tema,
    required this.imagen,
    this.guardarEnColeccionPorDefecto = false,
  });

  final TemaAgenda tema;
  final ImagenNotebook imagen;
  final bool guardarEnColeccionPorDefecto;

  @override
  State<_HojaRecorteStickerNotebook> createState() => _HojaRecorteStickerNotebookState();
}

class _HojaRecorteStickerNotebookState extends State<_HojaRecorteStickerNotebook> {
  late String _modo = widget.imagen.recortePoligono != null || widget.guardarEnColeccionPorDefecto
      ? 'silueta'
      : 'rectangulo';
  late List<double> _rect = List<double>.from(widget.imagen.recorteRect ?? const [0.06, 0.06, 0.94, 0.94]);
  late List<Offset> _poligono = List<Offset>.from(widget.imagen.recortePoligono ?? const []);
  late bool _bordeSticker = widget.imagen.stickerBorde;
  late bool _guardarEnColeccion = widget.guardarEnColeccionPorDefecto;

  Widget _construirBase() {
    if ((widget.imagen.rutaLocal ?? '').isNotEmpty) {
      final f = File(widget.imagen.rutaLocal!);
      if (f.existsSync()) return Image.file(f, fit: BoxFit.cover);
    }
    if (widget.imagen.url.isNotEmpty) {
      return Image.network(widget.imagen.url, fit: BoxFit.cover);
    }
    return const ColoredBox(color: Color(0xFFE2E8F0));
  }

  void _aplicar() {
    if (_modo == 'silueta' && _poligono.length >= 3) {
      widget.imagen.recortePoligono = _poligono;
      widget.imagen.recorteRect = null;
    } else if (_modo == 'rectangulo') {
      final esCompleto = _rect[0] <= 0.01 && _rect[1] <= 0.01 && _rect[2] >= 0.99 && _rect[3] >= 0.99;
      widget.imagen.recorteRect = esCompleto ? null : _rect;
      widget.imagen.recortePoligono = null;
    } else {
      widget.imagen.recortePoligono = null;
      widget.imagen.recorteRect = null;
    }
    widget.imagen.stickerBorde = _bordeSticker;
    Navigator.of(context).pop(_ResultadoRecorteModal(guardarEnColeccion: _guardarEnColeccion));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    return Container(
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.guardarEnColeccionPorDefecto ? 'Crear sticker personalizado' : 'Recortar sticker',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
            ),
            const SizedBox(height: 4),
            Text(
              _modo == 'silueta'
                  ? 'Rodea con el dedo la figura que deseas recortar como sticker.'
                  : 'Arrastra las esquinas del recuadro para recortar la imagen.',
              style: TextStyle(fontSize: 12.5, color: t.tinta2),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Silueta libre', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  selected: _modo == 'silueta',
                  onSelected: (_) => setState(() => _modo = 'silueta'),
                ),
                ChoiceChip(
                  label: const Text('Rectángulo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  selected: _modo == 'rectangulo',
                  onSelected: (_) => setState(() => _modo = 'rectangulo'),
                ),
                ChoiceChip(
                  label: const Text('Completa', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  selected: _modo == 'completa',
                  onSelected: (_) => setState(() {
                    _modo = 'completa';
                    _poligono.clear();
                    _rect = [0.0, 0.0, 1.0, 1.0];
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 290),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final sz = Size(box.maxWidth, box.maxHeight);
                        return GestureDetector(
                          onPanStart: _modo == 'silueta'
                              ? (d) => setState(() {
                                    _poligono = [
                                      Offset(
                                        (d.localPosition.dx / sz.width).clamp(0.0, 1.0),
                                        (d.localPosition.dy / sz.height).clamp(0.0, 1.0),
                                      ),
                                    ];
                                  })
                              : null,
                          onPanUpdate: _modo == 'silueta'
                              ? (d) {
                                  final pt = Offset(
                                    (d.localPosition.dx / sz.width).clamp(0.0, 1.0),
                                    (d.localPosition.dy / sz.height).clamp(0.0, 1.0),
                                  );
                                  if (_poligono.isEmpty || (_poligono.last - pt).distance > 0.015) {
                                    setState(() => _poligono.add(pt));
                                  }
                                }
                              : null,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _construirBase(),
                              CustomPaint(
                                painter: _PintorGuiaRecorte(
                                  modo: _modo,
                                  rect: _rect,
                                  poligono: _poligono,
                                ),
                              ),
                              if (_modo == 'rectangulo') ...[
                                Positioned(
                                  left: _rect[0] * sz.width - 12,
                                  top: _rect[1] * sz.height - 12,
                                  child: GestureDetector(
                                    onPanUpdate: (d) => setState(() {
                                      _rect[0] = (_rect[0] + d.delta.dx / sz.width).clamp(0.0, _rect[2] - 0.15);
                                      _rect[1] = (_rect[1] + d.delta.dy / sz.height).clamp(0.0, _rect[3] - 0.15);
                                    }),
                                    child: _ManijaRecorte(),
                                  ),
                                ),
                                Positioned(
                                  left: _rect[2] * sz.width - 12,
                                  top: _rect[3] * sz.height - 12,
                                  child: GestureDetector(
                                    onPanUpdate: (d) => setState(() {
                                      _rect[2] = (_rect[2] + d.delta.dx / sz.width).clamp(_rect[0] + 0.15, 1.0);
                                      _rect[3] = (_rect[3] + d.delta.dy / sz.height).clamp(_rect[1] + 0.15, 1.0);
                                    }),
                                    child: _ManijaRecorte(),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _bordeSticker,
              title: Text(
                'Borde blanco estilo sticker',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.tinta),
              ),
              onChanged: (v) => setState(() => _bordeSticker = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _guardarEnColeccion,
              title: Text(
                'Guardar en Mis Stickers para otros cuadernos',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: t.acento),
              ),
              onChanged: (v) => setState(() => _guardarEnColeccion = v),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                FilledButton(
                  onPressed: _aplicar,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.acento,
                    foregroundColor: t.acentoTinta,
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    _guardarEnColeccion ? 'Guardar y colocar' : 'Aplicar recorte',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ManijaRecorte extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: const Color(0xFF2563EB),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
      ),
    );
  }
}

class _PintorGuiaRecorte extends CustomPainter {
  _PintorGuiaRecorte({
    required this.modo,
    required this.rect,
    required this.poligono,
  });

  final String modo;
  final List<double> rect;
  final List<Offset> poligono;

  @override
  void paint(Canvas canvas, Size size) {
    if (modo == 'completa') return;
    Path hueco;
    if (modo == 'silueta') {
      if (poligono.length < 2) return;
      hueco = Path()..moveTo(poligono.first.dx * size.width, poligono.first.dy * size.height);
      for (var i = 1; i < poligono.length; i++) {
        hueco.lineTo(poligono[i].dx * size.width, poligono[i].dy * size.height);
      }
      if (poligono.length >= 3) hueco.close();
    } else {
      hueco = Path()
        ..addRect(Rect.fromLTRB(
          rect[0] * size.width,
          rect[1] * size.height,
          rect[2] * size.width,
          rect[3] * size.height,
        ));
    }

    if (modo == 'rectangulo' || poligono.length >= 3) {
      final mascara = Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        hueco,
      );
      canvas.drawPath(mascara, Paint()..color = const Color(0x88000000));
    }
    canvas.drawPath(
      hueco,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }

  @override
  bool shouldRepaint(covariant _PintorGuiaRecorte oldDelegate) => true;
}

class _ClipperCintaMarcador extends CustomClipper<Path> {
  const _ClipperCintaMarcador();

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * 0.5, size.height - 7)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _ModalBuscarNotebook extends StatefulWidget {
  const _ModalBuscarNotebook({required this.tema, required this.cuaderno});

  final TemaAgenda tema;
  final CuadernoNotebook cuaderno;

  @override
  State<_ModalBuscarNotebook> createState() => _ModalBuscarNotebookState();
}

class _ModalBuscarNotebookState extends State<_ModalBuscarNotebook> {
  final TextEditingController _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
    final c = widget.cuaderno;
    final q = _ctrl.text.trim().toLowerCase();
    final hits = <({int idx, String titulo, String fragmento})>[];
    if (q.isNotEmpty) {
      for (var i = 0; i < c.paginas.length; i++) {
        final p = c.paginas[i];
        final combinado = [
          p.titulo,
          p.lienzo.textoHoja.contenido,
          for (final tx in p.lienzo.textos) tx.texto,
        ].where((s) => s.trim().isNotEmpty).join(' · ');
        final pos = combinado.toLowerCase().indexOf(q);
        if (pos >= 0) {
          final ini = math.max(0, pos - 20);
          final fin = math.min(combinado.length, ini + 80);
          hits.add((idx: i, titulo: p.titulo, fragmento: combinado.substring(ini, fin)));
        }
      }
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: t.superficie,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Buscar en el cuaderno',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: t.tinta),
                  ),
                ),
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('nb_inp_buscar'),
              controller: _ctrl,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Escribe una palabra para saltar a su página…',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                child: q.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'Busca títulos, apuntes escritos con teclado o palabras Auto-letra en todas las hojas.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: t.tinta2),
                        ),
                      )
                    : (hits.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Sin coincidencias en este cuaderno.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: t.tinta2),
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(
                                  '${hits.length} resultado${hits.length == 1 ? '' : 's'} de búsqueda',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: t.acento),
                                ),
                              ),
                              for (final h in hits)
                                Material(
                                  type: MaterialType.transparency,
                                  child: ListTile(
                                    key: ValueKey('nb_search_hit_${h.idx}'),
                                    dense: true,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    title: Text(
                                      'Página ${h.idx + 1} · ${h.titulo}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontWeight: FontWeight.w800, color: t.tinta),
                                    ),
                                    subtitle: Text(
                                      '…${h.fragmento}…',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: t.tinta2),
                                    ),
                                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                                    onTap: () => Navigator.pop(context, h.idx),
                                  ),
                                ),
                            ],
                          )),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReproductorYoutubeNotebook extends StatefulWidget {
  const _ReproductorYoutubeNotebook({
    super.key,
    required this.consultaOUrl,
    required this.colapsado,
    required this.alAlternarColapso,
    required this.alAbrirExterno,
    required this.alCerrar,
  });

  final String consultaOUrl;
  final bool colapsado;
  final VoidCallback alAlternarColapso;
  final ValueChanged<String> alAbrirExterno;
  final VoidCallback alCerrar;

  @override
  State<_ReproductorYoutubeNotebook> createState() => _ReproductorYoutubeNotebookState();
}

class _ReproductorYoutubeNotebookState extends State<_ReproductorYoutubeNotebook> {
  WebViewController? _ctrl;
  late String _urlDestino;

  String _resolverUrl(String raw) {
    final s = raw.trim();
    final m = RegExp(
      r'(?:youtube\.com\/watch\?[^\s]*v=|youtu\.be\/|youtube\.com\/shorts\/|youtube\.com\/embed\/)([a-zA-Z0-9_-]{6,})',
    ).firstMatch(s);
    if (m != null) {
      return 'https://www.youtube-nocookie.com/embed/${m.group(1)}?playsinline=1&rel=0';
    }
    if (s.startsWith('http://') || s.startsWith('https://')) {
      return s;
    }
    return 'https://m.youtube.com/results?search_query=${Uri.encodeQueryComponent(s)}';
  }

  @override
  void initState() {
    super.initState();
    _urlDestino = _resolverUrl(widget.consultaOUrl);
    try {
      final w = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF0F172A))
        ..loadRequest(Uri.parse(_urlDestino));
      _ctrl = w;
    } catch (_) {
      _ctrl = null;
    }
  }

  @override
  void didUpdateWidget(covariant _ReproductorYoutubeNotebook oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.consultaOUrl != widget.consultaOUrl) {
      _urlDestino = _resolverUrl(widget.consultaOUrl);
      _ctrl?.loadRequest(Uri.parse(_urlDestino));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFEF4444), size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.consultaOUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              InkWell(
                onTap: widget.alAlternarColapso,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Text(
                    widget.colapsado ? 'Expandir' : 'Minimizar',
                    style: const TextStyle(color: Color(0xFFBAE6FD), fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              InkWell(
                onTap: () => widget.alAbrirExterno(_urlDestino),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Icon(Icons.open_in_new_rounded, color: Colors.white70, size: 15),
                ),
              ),
              InkWell(
                onTap: widget.alCerrar,
                child: const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Icon(Icons.close_rounded, color: Colors.white70, size: 16),
                ),
              ),
            ],
          ),
          if (!widget.colapsado) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 175,
                child: _ctrl != null
                    ? WebViewWidget(controller: _ctrl!)
                    : Center(
                        child: Text(
                          _urlDestino,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
