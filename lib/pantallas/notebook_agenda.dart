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

import '../api/agenda_offline.dart';
import '../api/api.dart';
import '../api/notebook_offline.dart';
import '../estado/app_estado.dart';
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

  List<CuadernoNotebook> _cuadernos = const [];
  List<StickerGuardadoNotebook> _stickers = const [];
  int? _cuadernoActivoId;
  String? _cuadernoActivoUuid;
  int _paginaIdx = 0;

  // Herramientas: magico | pluma | borrador | resaltador | teclado | forma | mover
  String _herramienta = 'magico';
  String _modoBorrador = 'partes'; // 'partes' | 'trazo'
  bool _soloBorrarResaltador = false;
  double _radioBorrador = 0.026; // 0.016 fina | 0.026 media | 0.044 grande
  Offset? _cursorBorrador;

  String _colorPluma = '#18181b';
  double _grosorPluma = 3.0;
  String _colorResaltador = '#fde047';
  final double _grosorResaltador = 16.0;
  String _tipoForma = 'flecha';
  String _fuenteActiva = 'manuscrita';

  double _nivelZoom = 1.0; // 0.85 .. 3.00
  bool _modoZen = false;
  int _dedosActivos = 0;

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
    if (!mounted || _guardando || _trazoEnCurso != null || _formaEnCurso != null || _focoTextoHoja.hasFocus) {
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

  void _empujarHistorial(PaginaNotebook pag, {LienzoNotebook? previoExplicito}) {
    final snap = previoExplicito ?? pag.lienzo.clonar();
    _historial.add(snap);
    if (_historial.length > 40) _historial.removeAt(0);
    _futuroRedo.clear();
  }

  void _deshacer() {
    final pag = _paginaActiva;
    if (pag == null || _historial.isEmpty) return;
    _timerMagico?.cancel();
    _bufferMagico.clear();
    HapticFeedback.selectionClick();
    setState(() {
      _futuroRedo.add(pag.lienzo.clonar());
      if (_futuroRedo.length > 40) _futuroRedo.removeAt(0);
      pag.lienzo = _historial.removeLast();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _ultimoScribble = null;
      _sincronizarTextoHojaConPagina();
    });
    _programarGuardado();
  }

  void _rehacer() {
    final pag = _paginaActiva;
    if (pag == null || _futuroRedo.isEmpty) return;
    _timerMagico?.cancel();
    _bufferMagico.clear();
    HapticFeedback.selectionClick();
    setState(() {
      _historial.add(pag.lienzo.clonar());
      if (_historial.length > 40) _historial.removeAt(0);
      pag.lienzo = _futuroRedo.removeLast();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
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
      _modoZen = false;
      _nivelZoom = 1.0;
      _zoomCtrl.value = Matrix4.identity();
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
      _modoZen = false;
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
    final limpio = nuevo.clamp(0.85, 3.0);
    setState(() {
      _nivelZoom = limpio;
      _zoomCtrl.value = Matrix4.diagonal3Values(_nivelZoom, _nivelZoom, 1.0);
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
      final idx = pag.lienzo.textos.indexWhere((x) => x.id == res.id);
      if (idx >= 0) {
        pag.lienzo.textos[idx] = res;
      } else {
        pag.lienzo.textos.add(res);
      }
      _fuenteActiva = res.fuente;
      _herramienta = 'mover';
      _seleccionTextoId = res.id;
      _seleccionImagenId = null;
    });
    _programarGuardado(inmediato: true);
  }

  // ── Biblioteca Personal «Mis Stickers» y Creación desde Galería / Cámara ─────

  Future<void> _abrirColeccionStickers() async {
    final pag = _paginaActiva;
    if (pag == null) return;
    await _cargarLocal();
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
          final nuevaImg = stk.aImagenEnHoja();
          _empujarHistorial(pag);
          setState(() {
            pag.lienzo.imagenes.add(nuevaImg);
            _herramienta = 'mover';
            _seleccionImagenId = nuevaImg.id;
            _seleccionTextoId = null;
          });
          _programarGuardado(inmediato: true);
          avisoCorto(context, 'Sticker colocado en la hoja.');
        },
        alCrearDesdeOrigen: (origen, recortarComoSticker) async {
          Navigator.of(sheetCtx).pop();
          await _capturarImagenYProcesar(origen, crearStickerRecortado: recortarComoSticker);
        },
        alEliminarSticker: (stk) async {
          final app = context.read<AppEstado>();
          await NotebookOffline.instancia.eliminarSticker(app.api, widget.uid, stk.id, local: app.local);
          await _cargarLocal();
        },
      ),
    );
  }

  Future<void> _capturarImagenYProcesar(ImageSource origen, {required bool crearStickerRecortado}) async {
    final pag = _paginaActiva;
    if (pag == null || !mounted) return;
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
          await _cargarLocal();
        }
      }

      if (!mounted) return;
      _empujarHistorial(pag);
      setState(() {
        pag.lienzo.imagenes.add(baseImg);
        _herramienta = 'mover';
        _seleccionImagenId = baseImg.id;
        _seleccionTextoId = null;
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
    await _cargarLocal();
    if (mounted) avisoCorto(context, 'Guardado en Mis Stickers para usar en cualquier hoja.');
  }

  Future<void> _abrirRecorteSticker(ImagenNotebook im) async {
    final pag = _paginaActiva;
    if (pag == null) return;
    final snap = pag.lienzo.clonar();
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
      _empujarHistorial(pag, previoExplicito: snap);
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
          tipo: esRes ? 'resaltador' : 'pluma',
          color: esRes ? _colorResaltador : _colorPluma,
          grosor: esRes ? _grosorResaltador : _grosorPluma,
          puntos: <Offset>[p],
        );
      });
      return;
    }

    if (_herramienta == 'forma') {
      setState(() {
        _seleccionImagenId = null;
        _seleccionTextoId = null;
        _formaEnCurso = FormaNotebook(
          id: 'fm_${DateTime.now().microsecondsSinceEpoch}',
          tipo: _tipoForma,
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
      setState(() {
        _formaEnCurso = FormaNotebook(
          id: f.id,
          tipo: f.tipo,
          color: f.color,
          grosor: f.grosor,
          x1: f.x1,
          y1: f.y1,
          x2: p.dx,
          y2: p.dy,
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

  // ── Vista 2: Estudio Inmersivo Hoja Grande (GoodNotes / Freenotes / PencilKit) ─

  Widget _construirEstudioInmersivo(CuadernoNotebook c) {
    final pag = _paginaActiva!;
    final selImg = _seleccionImagenId == null
        ? null
        : pag.lienzo.imagenes.where((x) => x.id == _seleccionImagenId).firstOrNull;
    final selTxt = _seleccionTextoId == null
        ? null
        : pag.lienzo.textos.where((x) => x.id == _seleccionTextoId).firstOrNull;
    final zoomPct = (_nivelZoom * 100).round();

    return Container(
      color: const Color(0xFF111319),
      padding: const EdgeInsets.fromLTRB(6, 4, 3, 5),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_modoZen) ...[
                // 1. Barra superior compacta con Deshacer/Rehacer siempre a la vista + Zoom − % +
                SizedBox(
                  height: 34,
                  child: Row(
                    children: [
                      _BtnIconoTope(
                        llave: const ValueKey('nb_btn_volver_estante'),
                        icono: Icons.chevron_left_rounded,
                        tooltip: 'Volver a cuadernos',
                        alTocar: _volverAEstanteria,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _renombrarPagina(pag),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Row(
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
                                Expanded(
                                  child: Text(
                                    pag.titulo,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Grupo rápido Deshacer (↶) / Rehacer (↷) siempre visible
                      Container(
                        height: 31,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _BtnIconoGrupo(
                              llave: const ValueKey('nb_tool_deshacer'),
                              icono: Icons.undo_rounded,
                              habilitado: _historial.isNotEmpty,
                              alTocar: _deshacer,
                            ),
                            Container(width: 1, height: 16, color: Colors.white12),
                            _BtnIconoGrupo(
                              llave: const ValueKey('nb_tool_rehacer'),
                              icono: Icons.redo_rounded,
                              habilitado: _futuroRedo.isNotEmpty,
                              alTocar: _rehacer,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      // Stepper de Zoom (− / 100% / +)
                      Container(
                        height: 31,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _BtnTextoGrupo(
                              llave: const ValueKey('nb_btn_zoom_menos'),
                              texto: '−',
                              alTocar: () => _fijarZoom(_nivelZoom - 0.25),
                            ),
                            InkWell(
                              key: const ValueKey('nb_btn_zoom'),
                              onTap: () => _fijarZoom((_nivelZoom - 1.0).abs() > 0.03 ? 1.0 : 1.5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                alignment: Alignment.center,
                                color: (_nivelZoom - 1.0).abs() > 0.03
                                    ? const Color(0x3338BDF8)
                                    : Colors.transparent,
                                child: Text(
                                  '$zoomPct%',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: (_nivelZoom - 1.0).abs() > 0.03 ? const Color(0xFFBAE6FD) : Colors.white,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                            _BtnTextoGrupo(
                              llave: const ValueKey('nb_btn_zoom_mas'),
                              texto: '+',
                              alTocar: () => _fijarZoom(_nivelZoom + 0.25),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      _PastillaTopeBinder(
                        llave: const ValueKey('nb_btn_hoja'),
                        alTocar: _abrirEstiloHoja,
                        hijo: Container(
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: ColorHojaNotebook.aColor(pag.colorHoja),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white70, width: 1.4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      _BtnIconoTope(
                        llave: const ValueKey('nb_btn_zen'),
                        icono: Icons.open_in_full_rounded,
                        tooltip: 'Pantalla completa',
                        alTocar: () => setState(() => _modoZen = true),
                      ),
                      const SizedBox(width: 3),
                      _BtnIconoTope(
                        llave: const ValueKey('nb_btn_png'),
                        icono: Icons.ios_share_rounded,
                        tooltip: 'Compartir PNG',
                        alTocar: _exportarHojaPng,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),

                // 2. Barra de herramientas limpia con iconos vectoriales (sin ruido visual)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1D27),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_pluma'),
                          icono: Icons.edit_outlined,
                          etiqueta: 'Pluma',
                          activo: _herramienta == 'pluma',
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() {
                              _herramienta = 'pluma';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_magico'),
                          icono: Icons.auto_fix_high_rounded,
                          etiqueta: 'Auto-letra',
                          activo: _herramienta == 'magico',
                          esMagico: true,
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() {
                              _herramienta = 'magico';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_borrador'),
                          icono: Icons.auto_fix_normal_rounded,
                          etiqueta: 'Borra',
                          activo: _herramienta == 'borrador',
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() {
                              _herramienta = 'borrador';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_resaltador'),
                          icono: Icons.border_color_rounded,
                          etiqueta: 'Resaltar',
                          activo: _herramienta == 'resaltador',
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() {
                              _herramienta = 'resaltador';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_teclado'),
                          icono: Icons.keyboard_alt_outlined,
                          etiqueta: 'Teclado',
                          activo: _herramienta == 'teclado',
                          alTocar: () {
                            setState(() {
                              _herramienta = 'teclado';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                              _sincronizarTextoHojaConPagina();
                            });
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) _focoTextoHoja.requestFocus();
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_forma'),
                          icono: Icons.interests_outlined,
                          etiqueta: 'Esquema',
                          activo: _herramienta == 'forma',
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() {
                              _herramienta = 'forma';
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                            });
                          },
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_imagen'),
                          icono: Icons.sticky_note_2_outlined,
                          etiqueta: _stickers.isEmpty ? 'Stickers' : 'Stickers (${_stickers.length})',
                          activo: false,
                          alTocar: _abrirColeccionStickers,
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_texto'),
                          icono: Icons.label_outline_rounded,
                          etiqueta: 'Etiqueta',
                          activo: false,
                          alTocar: () => _abrirEditorTexto(),
                        ),
                        _BotonHerramientaNotebook(
                          llave: const ValueKey('nb_tool_mover'),
                          icono: Icons.pan_tool_alt_outlined,
                          etiqueta: 'Mover',
                          activo: _herramienta == 'mover',
                          alTocar: () {
                            _focoTextoHoja.unfocus();
                            setState(() => _herramienta = 'mover');
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // 3. Sub-barra contextual
                const SizedBox(height: 4),
                if (selImg != null && _herramienta == 'mover')
                  _construirBarraImagenSeleccionada(pag, selImg)
                else if (selTxt != null && _herramienta == 'mover')
                  _construirBarraTextoSeleccionado(pag, selTxt)
                else if (_herramienta == 'borrador')
                  _construirSubBarraBorrador()
                else if (_herramienta == 'teclado')
                  _construirSubBarraTeclado(pag)
                else if (_herramienta == 'magico' ||
                    _herramienta == 'pluma' ||
                    _herramienta == 'resaltador' ||
                    _herramienta == 'forma')
                  _construirSubBarraDibujo(pag),
                const SizedBox(height: 5),
              ],

              // 4. Escenario Hoja Canónica 1:1.40 con Zoom libre y Pestañas laterales
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(12),
                          bottomLeft: Radius.circular(12),
                          topRight: Radius.circular(6),
                          bottomRight: Radius.circular(12),
                        ),
                        child: ColoredBox(
                          color: const Color(0xFF0B0D12),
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
                            child: InteractiveViewer(
                              transformationController: _zoomCtrl,
                              panEnabled: _herramienta == 'mover' || _dedosActivos >= 2,
                              scaleEnabled: _herramienta == 'mover' || _dedosActivos >= 2,
                              minScale: 0.85,
                              maxScale: 3.0,
                              onInteractionEnd: (_) {
                                final sc = _zoomCtrl.value.getMaxScaleOnAxis().clamp(0.85, 3.0);
                                if ((sc - _nivelZoom).abs() > 0.01 && mounted) {
                                  setState(() => _nivelZoom = sc);
                                }
                              },
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: AspectRatio(
                                  aspectRatio: 1.0 / GeometriaNotebook.aspectoHoja,
                                  child: LayoutBuilder(
                                    builder: (ctx, box) {
                                      final sizeHoja = Size(box.maxWidth, box.maxHeight);
                                      final modoDibujo =
                                          _herramienta != 'mover' && _herramienta != 'teclado' && _dedosActivos < 2;
                                      final th = pag.lienzo.textoHoja;
                                      final oscura = ColorHojaNotebook.esOscuro(pag.colorHoja);
                                      final colorTh = th.color.isNotEmpty
                                          ? ColorHojaNotebook.aColor(th.color)
                                          : (oscura ? const Color(0xFFF8FAFC) : const Color(0xFF18181B));

                                      // Geometría matemática idéntica a Web v5: 28 bandas verticales exactas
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

                                      return RepaintBoundary(
                                        key: _llaveRepaintHoja,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: _herramienta == 'mover'
                                              ? () => setState(() {
                                                    _seleccionImagenId = null;
                                                    _seleccionTextoId = null;
                                                  })
                                              : null,
                                          onPanStart:
                                              modoDibujo ? (d) => _alIniciarTrazo(d.localPosition, sizeHoja, pag) : null,
                                          onPanUpdate:
                                              modoDibujo ? (d) => _alMoverTrazo(d.localPosition, sizeHoja, pag) : null,
                                          onPanEnd: modoDibujo ? (_) => _alTerminarTrazo(pag) : null,
                                          child: Stack(
                                            clipBehavior: Clip.hardEdge,
                                            children: [
                                              // 1) Papel + pauta canónica + resaltadores + formas + trazos
                                              Positioned.fill(
                                                child: CustomPaint(
                                                  key: ValueKey('nb_canvas_${pag.colorHoja}_${pag.plantilla}'),
                                                  painter: _PintorPapelYTrazos(
                                                    colorHojaHex: pag.colorHoja,
                                                    plantilla: pag.plantilla,
                                                    trazos: pag.lienzo.trazos,
                                                    formas: pag.lienzo.formas,
                                                    trazoEnCurso: _trazoEnCurso,
                                                    formaEnCurso: _formaEnCurso,
                                                    cursorBorrador: _cursorBorrador,
                                                    radioBorrador: _radioBorrador,
                                                  ),
                                                ),
                                              ),

                                              // 2) Capa de escritura con Teclado bloqueada exactamente a los renglones
                                              Positioned.fill(
                                                child: IgnorePointer(
                                                  ignoring: _herramienta != 'teclado',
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
                                                        hintText: _herramienta == 'teclado'
                                                            ? 'Escribe directamente sobre los renglones…'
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

                                              // 3) Stickers e imágenes recortadas
                                              for (final im in pag.lienzo.imagenes)
                                                _PosicionImagenSticker(
                                                  imagen: im,
                                                  sizeHoja: sizeHoja,
                                                  interactivo: _herramienta == 'mover',
                                                  seleccionado: _seleccionImagenId == im.id && !_exportandoPng,
                                                  alSeleccionar: () => setState(() {
                                                    _seleccionImagenId = im.id;
                                                    _seleccionTextoId = null;
                                                  }),
                                                  alActivarModoMover: () {
                                                    HapticFeedback.mediumImpact();
                                                    setState(() {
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
                                                  alSoltar: () => _programarGuardado(),
                                                ),

                                              // 4) Etiquetas, Post-its y palabras movibles / agrandables
                                              for (final tx in pag.lienzo.textos)
                                                _PosicionTextoNotebook(
                                                  item: tx,
                                                  sizeHoja: sizeHoja,
                                                  interactivo: _herramienta == 'mover',
                                                  seleccionado: _seleccionTextoId == tx.id && !_exportandoPng,
                                                  alSeleccionar: () => setState(() {
                                                    _seleccionTextoId = tx.id;
                                                    _seleccionImagenId = null;
                                                  }),
                                                  alActivarModoMover: () {
                                                    HapticFeedback.mediumImpact();
                                                    setState(() {
                                                      _herramienta = 'mover';
                                                      _seleccionTextoId = tx.id;
                                                      _seleccionImagenId = null;
                                                      _ultimoScribble = null;
                                                    });
                                                  },
                                                  alEditar: () => _abrirEditorTexto(existente: tx),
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
                                                      tx.tamano = double.parse((prevTam * factor).clamp(10.0, 78.0).toStringAsFixed(1));
                                                      final razon = tx.tamano / math.max(10.0, prevTam);
                                                      tx.w = (tx.w * razon).clamp(0.14, (0.98 - math.max(0.0, tx.x)).clamp(0.20, 0.96));
                                                      tx.lineaK = null;
                                                    });
                                                  },
                                                  alSoltar: () => _programarGuardado(),
                                                ),

                                              // 5) Cinta marcapáginas superior derecha
                                              Positioned(
                                                top: 0,
                                                right: 14,
                                                child: IgnorePointer(
                                                  child: ClipPath(
                                                    clipper: const _ClipperCintaMarcador(),
                                                    child: Container(
                                                      width: 30,
                                                      height: 42,
                                                      padding: const EdgeInsets.only(top: 6),
                                                      alignment: Alignment.topCenter,
                                                      color: ColorHojaNotebook.aColor(
                                                        pag.colorPestana,
                                                        const Color(0xFFEC4899),
                                                      ),
                                                      child: Text(
                                                        '${pag.numero}'.padLeft(2, '0'),
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 11.5,
                                                          fontWeight: FontWeight.w900,
                                                          fontFeatures: [FontFeature.tabularFigures()],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Pestañas laterales numeradas
                    SizedBox(
                      width: 24,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (var i = 0; i < c.paginas.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 3),
                                child: GestureDetector(
                                  key: ValueKey('nb_tab_${c.paginas[i].numero}'),
                                  onTap: () async {
                                    if (_paginaIdx == i) return;
                                    HapticFeedback.selectionClick();
                                    _focoTextoHoja.unfocus();
                                    if (_debounceGuardar?.isActive == true) {
                                      await _guardarPaginaActual();
                                    }
                                    if (!mounted) return;
                                    setState(() {
                                      _paginaIdx = i;
                                      _historial.clear();
                                      _futuroRedo.clear();
                                      _seleccionImagenId = null;
                                      _seleccionTextoId = null;
                                      _ultimoScribble = null;
                                      _ajustarTintaSegunHoja(c.paginas[i].colorHoja);
                                      _sincronizarTextoHojaConPagina();
                                    });
                                  },
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 130),
                                    width: _paginaIdx == i ? 24 : 20,
                                    height: 31,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: ColorHojaNotebook.aColor(
                                        c.paginas[i].colorPestana,
                                        const Color(0xFFEC4899),
                                      ).withValues(alpha: _paginaIdx == i ? 1.0 : 0.72),
                                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(7)),
                                    ),
                                    child: Text(
                                      '${c.paginas[i].numero}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 2),
                            GestureDetector(
                              key: const ValueKey('nb_btn_nueva_pag'),
                              onTap: _agregarPagina,
                              child: Container(
                                width: 22,
                                height: 29,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF252936),
                                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(7)),
                                  border: Border.all(color: Colors.white24),
                                ),
                                child: const Icon(Icons.add_rounded, size: 15, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Píldora flotante en Modo Zen (con salida + Deshacer directo)
          if (_modoZen)
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xE6111319),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      key: const ValueKey('nb_btn_salir_zen'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _modoZen = false),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text(
                          'Mostrar barra · $zoomPct%',
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    if (_historial.isNotEmpty)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        onPressed: _deshacer,
                        icon: const Icon(Icons.undo_rounded, size: 16, color: Colors.white),
                      ),
                  ],
                ),
              ),
            ),

          // Chip flotante de alternativas de ✨ Auto-letra
          if (_ultimoScribble != null)
            Positioned(
              left: 10,
              right: 30,
              bottom: 10,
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
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: cand == _ultimoScribble!.palabraNueva
                                        ? const Color(0xFF0F172A)
                                        : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        for (final deltaSz in const [(-3.0, 'A−'), (4.0, 'A+')])
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                final sc = _ultimoScribble!;
                                final it = pag.lienzo.textos.where((x) => x.id == sc.itemId).firstOrNull;
                                if (it != null) {
                                  _empujarHistorial(pag);
                                  setState(() {
                                    final prev = it.tamano;
                                    it.tamano = (prev + deltaSz.$1).clamp(10.0, 78.0);
                                    it.w = (it.w * (it.tamano / math.max(10.0, prev))).clamp(0.14, 0.95);
                                    if (it.estilo == 'texto' && it.lineaK != null) {
                                      it.y = GeometriaNotebook.calcularYEnRenglon(
                                        lineaK: it.lineaK!,
                                        fuente: it.fuente,
                                        tamanoBase: it.tamano,
                                      );
                                    }
                                  });
                                  _programarGuardado();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(999)),
                                child: Text(
                                  deltaSz.$2,
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ),
                        InkWell(
                          key: const ValueKey('nb_scribble_mover'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setState(() {
                            _seleccionTextoId = _ultimoScribble!.itemId;
                            _seleccionImagenId = null;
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

  Widget _construirSubBarraBorrador() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white10),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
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
            const SizedBox(width: 8),
            for (final sz in const [(0.015, 'Fina'), (0.026, 'Media'), (0.044, 'Grande')])
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: _MiniBtnOscuro(
                  texto: sz.$2,
                  activo: (_radioBorrador - sz.$1).abs() < 0.003,
                  alTocar: () => setState(() => _radioBorrador = sz.$1),
                ),
              ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'Solo resaltador',
              activo: _soloBorrarResaltador,
              alTocar: () => setState(() => _soloBorrarResaltador = !_soloBorrarResaltador),
            ),
          ],
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white10),
      ),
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
    );
  }

  Widget _construirSubBarraDibujo(PaginaNotebook pag) {
    final colores = _herramienta == 'resaltador' ? _coloresResaltador : _coloresPluma;
    final colorActivo = _herramienta == 'resaltador' ? _colorResaltador : _colorPluma;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white10),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (_herramienta == 'magico') ...[
              const Text(
                'Auto-letra en renglón: ',
                style: TextStyle(color: Color(0xFFDDD6FE), fontSize: 11, fontWeight: FontWeight.w800),
              ),
              _MiniBtnOscuro(
              llave: const ValueKey('nb_btn_palabra_movible'),
              texto: '+ Palabra movible',
              activo: true,
              alTocar: () => _abrirEditorTexto(estiloInicial: 'texto'),
            ),
            const SizedBox(width: 6),
            _construirTiraFuentes(
                fuenteActual: _fuenteActiva,
                prefijoKey: 'nb_mag_font',
                alElegir: (clave) => setState(() => _fuenteActiva = clave),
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
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => setState(() {
                    if (_herramienta == 'resaltador') {
                      _colorResaltador = hex;
                    } else {
                      _colorPluma = hex;
                    }
                  }),
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: ColorHojaNotebook.aColor(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colorActivo.toLowerCase() == hex.toLowerCase() ? const Color(0xFF38BDF8) : Colors.white30,
                        width: colorActivo.toLowerCase() == hex.toLowerCase() ? 2.4 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            if (_herramienta == 'pluma') ...[
              for (final gr in const [(1.8, 'Fino'), (3.0, 'Medio'), (5.4, 'Grueso')])
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: _MiniBtnOscuro(
                    texto: gr.$2,
                    activo: (_grosorPluma - gr.$1).abs() < 0.2,
                    alTocar: () => setState(() => _grosorPluma = gr.$1),
                  ),
                ),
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
          ],
        ),
      ),
    );
  }

  Widget _construirBarraImagenSeleccionada(PaginaNotebook pag, ImagenNotebook im) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white10),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _MiniBtnOscuro(
              llave: const ValueKey('nb_btn_recortar_sticker'),
              texto: 'Recortar silueta',
              activo: true,
              alTocar: () => _abrirRecorteSticker(im),
            ),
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
            const SizedBox(width: 5),
            _MiniBtnOscuro(
              texto: '↺',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => im.rotacion -= 15);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: '↻',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => im.rotacion += 15);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 5),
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
          ],
        ),
      ),
    );
  }

  Widget _construirBarraTextoSeleccionado(PaginaNotebook pag, TextoNotebook tx) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161922),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white10),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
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
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: '↺',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  tx.rotacion -= 12.0;
                  tx.lineaK = null;
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: '↻',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  tx.rotacion += 12.0;
                  tx.lineaK = null;
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 6),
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
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'Alinear renglón',
              alTocar: () {
                _empujarHistorial(pag);
                setState(() {
                  final k = ((tx.y + 0.022) * GeometriaNotebook.bandasY).round().clamp(3, 26);
                  tx.lineaK = k;
                  tx.rotacion = 0;
                  tx.y = GeometriaNotebook.calcularYEnRenglon(
                    lineaK: k,
                    fuente: tx.fuente,
                    tamanoBase: tx.tamano,
                  );
                });
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'B',
              activo: tx.negrita,
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => tx.negrita = !tx.negrita);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 4),
            _MiniBtnOscuro(
              texto: 'I',
              activo: tx.cursiva,
              alTocar: () {
                _empujarHistorial(pag);
                setState(() => tx.cursiva = !tx.cursiva);
                _programarGuardado();
              },
            ),
            const SizedBox(width: 5),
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
                        color: tx.colorTexto.toLowerCase() == hex.toLowerCase() ? const Color(0xFF38BDF8) : Colors.white30,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
            _MiniBtnOscuro(
              texto: 'Editar',
              alTocar: () => _abrirEditorTexto(existente: tx),
            ),
            const SizedBox(width: 4),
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
          ],
        ),
      ),
    );
  }
}

class _BtnIconoTope extends StatelessWidget {
  const _BtnIconoTope({
    required this.llave,
    required this.icono,
    required this.tooltip,
    required this.alTocar,
  });

  final Key llave;
  final IconData icono;
  final String tooltip;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        key: llave,
        borderRadius: BorderRadius.circular(9),
        onTap: alTocar,
        child: Container(
          width: 30,
          height: 31,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
          ),
          child: Icon(icono, size: 17, color: Colors.white),
        ),
      ),
    );
  }
}

class _BtnIconoGrupo extends StatelessWidget {
  const _BtnIconoGrupo({
    required this.llave,
    required this.icono,
    required this.habilitado,
    required this.alTocar,
  });

  final Key llave;
  final IconData icono;
  final bool habilitado;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: llave,
      onTap: habilitado ? alTocar : null,
      child: SizedBox(
        width: 28,
        height: 31,
        child: Icon(
          icono,
          size: 16,
          color: habilitado ? Colors.white : Colors.white30,
        ),
      ),
    );
  }
}

class _BtnTextoGrupo extends StatelessWidget {
  const _BtnTextoGrupo({
    required this.llave,
    required this.texto,
    required this.alTocar,
  });

  final Key llave;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: llave,
      onTap: alTocar,
      child: SizedBox(
        width: 22,
        height: 31,
        child: Center(
          child: Text(
            texto,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _PastillaTopeBinder extends StatelessWidget {
  const _PastillaTopeBinder({
    required this.llave,
    required this.alTocar,
    required this.hijo,
  });

  final Key llave;
  final VoidCallback alTocar;
  final Widget hijo;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        key: llave,
        borderRadius: BorderRadius.circular(9),
        onTap: alTocar,
        child: Container(
          height: 31,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white.withValues(alpha: 0.13)),
          ),
          child: hijo,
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
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: activo ? Colors.white : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: Colors.white24),
        ),
        child: Text(
          texto,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: activo ? const Color(0xFF0F172A) : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _BotonHerramientaNotebook extends StatelessWidget {
  const _BotonHerramientaNotebook({
    required this.llave,
    required this.icono,
    required this.etiqueta,
    required this.activo,
    required this.alTocar,
    this.esMagico = false,
  });

  final Key llave;
  final IconData icono;
  final String etiqueta;
  final bool activo;
  final VoidCallback alTocar;
  final bool esMagico;

  @override
  Widget build(BuildContext context) {
    final fg = activo
        ? (esMagico ? const Color(0xFF3B0764) : const Color(0xFF0F172A))
        : const Color(0xFFE2E8F0);
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: InkWell(
        key: llave,
        borderRadius: BorderRadius.circular(9),
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          height: 31,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            gradient: (activo && esMagico)
                ? const LinearGradient(colors: [Color(0xFFDDD6FE), Color(0xFFFBCFE8)])
                : null,
            color: (activo && !esMagico) ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 15.5, color: fg),
              if (etiqueta.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(
                  etiqueta,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pintor canónico del papel (20×28 bandas cuadradas) + trazos + borrador ───

class _PintorPapelYTrazos extends CustomPainter {
  _PintorPapelYTrazos({
    required this.colorHojaHex,
    required this.plantilla,
    required this.trazos,
    required this.formas,
    this.trazoEnCurso,
    this.formaEnCurso,
    this.cursorBorrador,
    this.radioBorrador = 0.026,
  });

  final String colorHojaHex;
  final String plantilla;
  final List<TrazoNotebook> trazos;
  final List<FormaNotebook> formas;
  final TrazoNotebook? trazoEnCurso;
  final FormaNotebook? formaEnCurso;
  final Offset? cursorBorrador;
  final double radioBorrador;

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
      if (tr.tipo == 'resaltador') _pintarTrazo(canvas, size, tr, esOscuro);
    }
    if (trazoEnCurso != null && trazoEnCurso!.tipo == 'resaltador') {
      _pintarTrazo(canvas, size, trazoEnCurso!, esOscuro);
    }

    for (final fm in formas) {
      _pintarForma(canvas, size, fm);
    }
    if (formaEnCurso != null) {
      _pintarForma(canvas, size, formaEnCurso!);
    }

    for (final tr in trazos) {
      if (tr.tipo != 'resaltador') _pintarTrazo(canvas, size, tr, esOscuro);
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

class _ClipperCintaMarcador extends CustomClipper<Path> {
  const _ClipperCintaMarcador();

  @override
  Path getClip(Size size) => Path()
    ..lineTo(0, size.height)
    ..lineTo(size.width / 2, size.height - 8)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width, 0)
    ..close();

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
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
  final VoidCallback alSoltar;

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
                          border: Border.all(color: const Color(0xFF38BDF8), width: 1.8),
                        )
                      : null,
                  child: _miniaturaImagenSticker(imagen),
                ),
              ),
            ),
            if (seleccionado && interactivo)
              Positioned(
                right: -8,
                bottom: -8,
                child: GestureDetector(
                  onPanStart: (_) => alIniciarArrastre(),
                  onPanUpdate: (d) => alRedimensionar(
                    d.delta.dx / math.max(1.0, sizeHoja.width),
                    d.delta.dy / math.max(1.0, sizeHoja.height),
                  ),
                  onPanEnd: (_) => alSoltar(),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.open_in_full_rounded, size: 12, color: Colors.white),
                  ),
                ),
              ),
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
    required this.alSeleccionar,
    required this.alActivarModoMover,
    required this.alEditar,
    required this.alIniciarArrastre,
    required this.alMover,
    required this.alEscalarTamano,
    required this.alSoltar,
  });

  final TextoNotebook item;
  final Size sizeHoja;
  final bool interactivo;
  final bool seleccionado;
  final VoidCallback alSeleccionar;
  final VoidCallback alActivarModoMover;
  final VoidCallback alEditar;
  final VoidCallback alIniciarArrastre;
  final void Function(double dxNorm, double dyNorm) alMover;
  final void Function(double dxNorm, double dyNorm) alEscalarTamano;
  final VoidCallback alSoltar;

  @override
  Widget build(BuildContext context) {
    final escala = sizeHoja.width / GeometriaNotebook.anchoBase;
    final cTexto = ColorHojaNotebook.aColor(item.colorTexto, const Color(0xFF18181B));
    final cFondo = ColorHojaNotebook.aColor(item.colorFondo, const Color(0xFFFDE047));
    final anchoMax = item.w * sizeHoja.width;
    final estiloTxt = FuenteNotebook.estilo(
      clave: item.fuente,
      fontSize: (item.estilo == 'titulo' ? item.tamano + 3 : item.tamano) * escala,
      color: cTexto,
      negrita: item.negrita || item.estilo == 'etiqueta' || item.estilo == 'titulo',
      cursiva: item.cursiva,
      height: item.estilo == 'texto' ? 1.0 : 1.22,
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
        child: Text(item.texto, style: estiloTxt),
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
        child: Text(item.texto, style: estiloTxt),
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
        child: Text(item.texto, textAlign: TextAlign.center, style: estiloTxt),
      );
    } else {
      cuerpo = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: anchoMax),
        child: Text(item.texto, style: estiloTxt),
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
              onTap: interactivo ? alSeleccionar : null,
              onDoubleTap: interactivo ? alEditar : alActivarModoMover,
              onLongPress: interactivo ? alEditar : alActivarModoMover,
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
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
                decoration: seleccionado
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF38BDF8), width: 1.6),
                      )
                    : null,
                child: cuerpo,
              ),
            ),
            if (seleccionado && interactivo)
              Positioned(
                right: -10,
                bottom: -10,
                child: GestureDetector(
                  key: ValueKey('nb_resize_txt_${item.id}'),
                  onPanStart: (_) => alIniciarArrastre(),
                  onPanUpdate: (d) => alEscalarTamano(
                    d.delta.dx / math.max(1.0, sizeHoja.width),
                    d.delta.dy / math.max(1.0, sizeHoja.height),
                  ),
                  onPanEnd: (_) => alSoltar(),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: const Icon(Icons.open_in_full_rounded, size: 12, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Hoja modal: Colección Personal «Mis Stickers» ─────────────────────────────

class _HojaMisStickersNotebook extends StatefulWidget {
  const _HojaMisStickersNotebook({
    required this.tema,
    required this.uid,
    required this.stickersIniciales,
    required this.alElegirStickerGuardado,
    required this.alCrearDesdeOrigen,
    required this.alEliminarSticker,
  });

  final TemaAgenda tema;
  final int uid;
  final List<StickerGuardadoNotebook> stickersIniciales;
  final ValueChanged<StickerGuardadoNotebook> alElegirStickerGuardado;
  final void Function(ImageSource origen, bool recortarComoSticker) alCrearDesdeOrigen;
  final Future<void> Function(StickerGuardadoNotebook) alEliminarSticker;

  @override
  State<_HojaMisStickersNotebook> createState() => _HojaMisStickersNotebookState();
}

class _HojaMisStickersNotebookState extends State<_HojaMisStickersNotebook> {
  late List<StickerGuardadoNotebook> _lista = List<StickerGuardadoNotebook>.from(widget.stickersIniciales);

  @override
  Widget build(BuildContext context) {
    final t = widget.tema;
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mis Stickers',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
                    ),
                    Text(
                      'Crea stickers desde tus fotos y úsalos en cualquier cuaderno',
                      style: TextStyle(fontSize: 12, color: t.tinta2, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Diseño y color de la hoja',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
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
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Color de la hoja', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: t.tinta2)),
                TextButton.icon(
                  key: const ValueKey('nb_btn_color_libre'),
                  onPressed: () => setState(() => _mostrarColorLibre = !_mostrarColorLibre),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: Text(
                    _mostrarColorLibre ? 'Ocultar mezcla' : 'Color libre (${_colorHoja.toUpperCase()})',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                const SizedBox(width: 8),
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
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                const SizedBox(width: 8),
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
