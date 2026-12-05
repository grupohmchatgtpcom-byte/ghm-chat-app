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
      fondo: Color(0xFF6D28D9),
      lomo: Color(0xFF4C1D95),
      cinta: Color(0xFFF472B6),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'rosa',
      nombre: 'Rosa',
      fondo: Color(0xFFDB2777),
      lomo: Color(0xFF9D174D),
      cinta: Color(0xFFFDE047),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'marino',
      nombre: 'Marino',
      fondo: Color(0xFF1D4ED8),
      lomo: Color(0xFF1E3A8A),
      cinta: Color(0xFF38BDF8),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'salvia',
      nombre: 'Salvia',
      fondo: Color(0xFF047857),
      lomo: Color(0xFF064E3B),
      cinta: Color(0xFFA7F3D0),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'arena',
      nombre: 'Terracota',
      fondo: Color(0xFFC2410C),
      lomo: Color(0xFF7C2D12),
      cinta: Color(0xFFFDE68A),
      tinta: Colors.white,
    ),
    _PortadaNotebook(
      clave: 'grafito',
      nombre: 'Grafito',
      fondo: Color(0xFF18181B),
      lomo: Color(0xFF09090B),
      cinta: Color(0xFFF472B6),
      tinta: Colors.white,
    ),
  ];

  static _PortadaNotebook deClave(String clave) =>
      todas.firstWhere((p) => p.clave == clave, orElse: () => todas.first);
}

const _plantillasPapel = <({String clave, String icono, String nombre})>[
  (clave: 'rayado', icono: '☰', nombre: 'Rayado'),
  (clave: 'cuadricula', icono: '▦', nombre: 'Cuadrícula'),
  (clave: 'puntos', icono: '∷', nombre: 'Puntos'),
  (clave: 'cornell', icono: '◫', nombre: 'Cornell'),
  (clave: 'blanco', icono: '□', nombre: 'Liso'),
];

const _coloresPluma = <String>[
  '#18181b',
  '#ffffff',
  '#ef4444',
  '#2563eb',
  '#7c3aed',
  '#059669',
  '#d97706',
  '#ec4899',
];

const _coloresResaltador = <String>[
  '#f9a8d4',
  '#fde047',
  '#86efac',
  '#93c5fd',
  '#c4b5fd',
  '#fdba74',
];

const _iconosCuaderno = <String>['📓', '📔', '📒', '🧠', '✨', '📐', '🎨', '💼'];

/// Estudio completo de «Notebook Digital» para Mi Agenda (100 % offline + sincronización automática).
class NotebookVistaAgenda extends StatefulWidget {
  const NotebookVistaAgenda({
    super.key,
    required this.tema,
    required this.uid,
  });

  final TemaAgenda tema;
  final int uid;

  @override
  State<NotebookVistaAgenda> createState() => _NotebookVistaAgendaState();
}

class _NotebookVistaAgendaState extends State<NotebookVistaAgenda> {
  final GlobalKey _llaveRepaintHoja = GlobalKey();
  final ImagePicker _picker = ImagePicker();

  List<CuadernoNotebook> _cuadernos = const [];
  int? _cuadernoActivoId;
  String? _cuadernoActivoUuid;
  int _paginaIdx = 0;

  String _herramienta = 'mover'; // mover | pluma | resaltador | forma | borrador
  String _colorPluma = '#18181b';
  double _grosorPluma = 3.2;
  String _colorResaltador = '#f9a8d4';
  double _grosorResaltador = 16.0;
  String _tipoForma = 'flecha'; // flecha | caja | caja_punteada | circulo

  TrazoNotebook? _trazoEnCurso;
  FormaNotebook? _formaEnCurso;
  String? _seleccionTextoId;
  String? _seleccionImagenId;

  final List<LienzoNotebook> _historial = <LienzoNotebook>[];
  Timer? _debounceGuardar;
  bool _guardando = false;
  bool _exportandoPng = false;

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
    _cargarLocal();
  }

  @override
  void dispose() {
    AgendaOffline.instancia.cambios.removeListener(_alCambiarPaqueteExterno);
    _debounceGuardar?.cancel();
    super.dispose();
  }

  void _alCambiarPaqueteExterno() {
    if (!mounted || _guardando || _trazoEnCurso != null || _formaEnCurso != null) return;
    _cargarLocal();
  }

  Future<void> _cargarLocal() async {
    final lista = await NotebookOffline.instancia.listar(widget.uid);
    if (!mounted) return;
    setState(() {
      _cuadernos = lista;
      final activo = _cuadernoActivo;
      if (activo != null) {
        _cuadernoActivoId = activo.id;
        _cuadernoActivoUuid = activo.clienteUuid;
        if (_paginaIdx >= activo.paginas.length) {
          _paginaIdx = math.max(0, activo.paginas.length - 1);
        }
      }
    });
  }

  void _empujarHistorial(PaginaNotebook pag) {
    _historial.add(pag.lienzo.clonar());
    if (_historial.length > 25) _historial.removeAt(0);
  }

  void _deshacer() {
    final pag = _paginaActiva;
    if (pag == null || _historial.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      pag.lienzo = _historial.removeLast();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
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
      _historial.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _ajustarTintaSegunHoja(c.paginas.first.colorHoja);
    });
  }

  Future<void> _volverAEstanteria() async {
    if (_debounceGuardar?.isActive == true) {
      await _guardarPaginaActual();
    }
    if (!mounted) return;
    setState(() {
      _cuadernoActivoId = null;
      _cuadernoActivoUuid = null;
      _seleccionImagenId = null;
      _seleccionTextoId = null;
      _historial.clear();
    });
    await _cargarLocal();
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
      lienzo: LienzoNotebook(),
      pendienteSync: true,
    );
    setState(() {
      c.paginas.add(nueva);
      _paginaIdx = c.paginas.length - 1;
      _historial.clear();
      _seleccionImagenId = null;
      _seleccionTextoId = null;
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
        });
      }
    }
  }

  Future<void> _abrirEditorTexto({TextoNotebook? existente}) async {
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
      _herramienta = 'mover';
      _seleccionTextoId = res.id;
      _seleccionImagenId = null;
    });
    _programarGuardado(inmediato: true);
  }

  Future<void> _elegirEInsertarImagen() async {
    final pag = _paginaActiva;
    if (pag == null) return;
    final origen = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: widget.tema.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Insertar foto o sticker',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: widget.tema.tinta),
              ),
              const SizedBox(height: 4),
              Text(
                'Luego podrás moverla, girarla o recortarla en rectángulo o silueta libre.',
                style: TextStyle(fontSize: 12.5, color: widget.tema.tinta2),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.photo_library_rounded),
                title: const Text('Elegir de la galería', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_rounded),
                title: const Text('Tomar foto con cámara', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () => Navigator.pop(ctx, ImageSource.camera),
              ),
            ],
          ),
        ),
      ),
    );
    if (origen == null || !mounted) return;
    try {
      final xfile = await _picker.pickImage(source: origen, maxWidth: 1600, maxHeight: 1600, imageQuality: 86);
      if (xfile == null || !mounted) return;
      final app = context.read<AppEstado>();
      final sticker = await NotebookOffline.instancia.prepararImagenParaHoja(
        app.api,
        widget.uid,
        File(xfile.path),
      );
      if (!mounted) return;
      _empujarHistorial(pag);
      setState(() {
        pag.lienzo.imagenes.add(sticker);
        _herramienta = 'mover';
        _seleccionImagenId = sticker.id;
        _seleccionTextoId = null;
      });
      _programarGuardado(inmediato: true);
    } catch (_) {
      if (mounted) avisoCorto(context, 'No se pudo cargar la imagen.', mal: true);
    }
  }

  Future<void> _abrirRecorteSticker(ImagenNotebook im) async {
    final pag = _paginaActiva;
    if (pag == null) return;
    final cambio = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HojaRecorteStickerNotebook(
        tema: widget.tema,
        imagen: im,
      ),
    );
    if (cambio == true && mounted) {
      setState(() {});
      _programarGuardado(inmediato: true);
    }
  }

  Future<void> _exportarHojaPng() async {
    final pag = _paginaActiva;
    if (pag == null || _exportandoPng) return;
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
        (local.dx / math.max(1.0, s.width)).clamp(0.005, 0.995),
        (local.dy / math.max(1.0, s.height)).clamp(0.005, 0.995),
      );

  void _alIniciarTrazo(Offset local, Size s, PaginaNotebook pag) {
    final p = _norm(local, s);
    if (_herramienta == 'borrador') {
      _empujarHistorial(pag);
      _borrarCercaDe(p, pag);
      return;
    }
    if (_herramienta == 'pluma' || _herramienta == 'resaltador') {
      _empujarHistorial(pag);
      final esRes = _herramienta == 'resaltador';
      setState(() {
        _seleccionImagenId = null;
        _seleccionTextoId = null;
        _trazoEnCurso = TrazoNotebook(
          id: 'tr_${DateTime.now().microsecondsSinceEpoch}',
          tipo: esRes ? 'resaltador' : 'pluma',
          color: esRes ? _colorResaltador : _colorPluma,
          grosor: esRes ? _grosorResaltador : _grosorPluma,
          puntos: <Offset>[p],
        );
      });
      return;
    }
    if (_herramienta == 'forma') {
      _empujarHistorial(pag);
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
    final p = _norm(local, s);
    if (_herramienta == 'borrador') {
      _borrarCercaDe(p, pag);
      return;
    }
    if (_trazoEnCurso != null) {
      final pts = _trazoEnCurso!.puntos;
      if (pts.isEmpty || (pts.last - p).distance > 0.0035) {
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
      _programarGuardado();
      return;
    }
    if (_trazoEnCurso != null) {
      final tr = _trazoEnCurso!;
      setState(() {
        if (tr.puntos.length == 1) {
          tr.puntos.add(Offset(
            (tr.puntos.first.dx + 0.002).clamp(0.0, 1.0),
            (tr.puntos.first.dy + 0.002).clamp(0.0, 1.0),
          ));
        }
        pag.lienzo.trazos.add(tr);
        _trazoEnCurso = null;
      });
      _programarGuardado();
      return;
    }
    if (_formaEnCurso != null) {
      final fm = _formaEnCurso!;
      final dist = (Offset(fm.x1, fm.y1) - Offset(fm.x2, fm.y2)).distance;
      setState(() {
        if (dist > 0.015) pag.lienzo.formas.add(fm);
        _formaEnCurso = null;
      });
      _programarGuardado();
    }
  }

  void _borrarCercaDe(Offset p, PaginaNotebook pag) {
    const umbral = 0.042;
    final antesT = pag.lienzo.trazos.length;
    final antesF = pag.lienzo.formas.length;
    pag.lienzo.trazos.removeWhere((tr) => tr.puntos.any((pt) => (pt - p).distance < umbral));
    pag.lienzo.formas.removeWhere((fm) {
      final cx = (fm.x1 + fm.x2) / 2;
      final cy = (fm.y1 + fm.y2) / 2;
      return (Offset(fm.x1, fm.y1) - p).distance < umbral ||
          (Offset(fm.x2, fm.y2) - p).distance < umbral ||
          (Offset(cx, cy) - p).distance < umbral;
    });
    if (pag.lienzo.trazos.length != antesT || pag.lienzo.formas.length != antesF) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _cuadernoActivo;
    if (c == null) return _construirEstanteria();
    return _construirEstudio(c);
  }

  // ── Vista 1: Estantería de Cuadernos ────────────────────────────────────────

  Widget _construirEstanteria() {
    final t = widget.tema;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      '📓 Notebook Digital',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: t.tinta,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Hojas de colores personalizables, pestañas numeradas, resaltador y stickers.',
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
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.acentoSuave,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Text('📓', style: TextStyle(fontSize: 28)),
                ),
                const SizedBox(height: 12),
                Text(
                  'Crea tu primer Notebook',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: t.tinta),
                ),
                const SizedBox(height: 6),
                Text(
                  'Elige el color de tus hojas (crema, pizarra oscura, pastel o cualquier tono), dibuja diagramas, pega etiquetas y recorta fotos como stickers.',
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
                        // Lomo encuadernado izquierdo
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
                        // Cinta marcapáginas superior
                        Positioned(
                          top: 0,
                          right: 22,
                          child: ClipPath(
                            clipper: const _ClipperCintaMarcador(),
                            child: Container(width: 14, height: 26, color: port.cinta),
                          ),
                        ),
                        // Menú contextual de portada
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
                        // Contenido de portada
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

  // ── Vista 2: Estudio de Cuaderno Abierto ────────────────────────────────────

  Widget _construirEstudio(CuadernoNotebook c) {
    final t = widget.tema;
    final pag = _paginaActiva!;
    final selImg = _seleccionImagenId == null
        ? null
        : pag.lienzo.imagenes.where((x) => x.id == _seleccionImagenId).firstOrNull;
    final selTxt = _seleccionTextoId == null
        ? null
        : pag.lienzo.textos.where((x) => x.id == _seleccionTextoId).firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Barra superior del cuaderno abierto
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: t.superficie,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: t.borde),
          ),
          child: Row(
            children: [
              TextButton.icon(
                key: const ValueKey('nb_btn_volver_estante'),
                onPressed: _volverAEstanteria,
                style: TextButton.styleFrom(
                  foregroundColor: t.tinta,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: const Size(0, 36),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 20),
                label: const Text('Cuadernos', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              ),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _renombrarPagina(pag),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pag.titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: t.tinta),
                        ),
                        Text(
                          _guardando ? 'Guardando…' : '${c.titulo} · Pág. ${pag.numero}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: t.tinta2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('nb_btn_hoja'),
                onPressed: _abrirEstiloHoja,
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.tinta,
                  side: BorderSide(color: t.borde),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 34),
                  visualDensity: VisualDensity.compact,
                  shape: const StadiumBorder(),
                ),
                icon: Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    color: ColorHojaNotebook.aColor(pag.colorHoja),
                    shape: BoxShape.circle,
                    border: Border.all(color: t.tinta.withValues(alpha: 0.45)),
                  ),
                ),
                label: const Text('Hoja', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: const ValueKey('nb_btn_png'),
                tooltip: 'Compartir hoja como imagen PNG',
                visualDensity: VisualDensity.compact,
                onPressed: _exportandoPng ? null : _exportarHojaPng,
                icon: Icon(Icons.ios_share_rounded, size: 19, color: t.tinta),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. Estuche de herramientas (estilo GoodNotes oscuro)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF14161F),
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [
              BoxShadow(color: Color(0x260F172A), blurRadius: 14, offset: Offset(0, 5)),
            ],
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_mover'),
                  icono: Icons.pan_tool_alt_rounded,
                  etiqueta: 'Mover',
                  activo: _herramienta == 'mover',
                  alTocar: () => setState(() => _herramienta = 'mover'),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_pluma'),
                  icono: Icons.edit_rounded,
                  etiqueta: 'Pluma',
                  activo: _herramienta == 'pluma',
                  alTocar: () => setState(() {
                    _herramienta = 'pluma';
                    _seleccionImagenId = null;
                    _seleccionTextoId = null;
                  }),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_resaltador'),
                  icono: Icons.border_color_rounded,
                  etiqueta: 'Resaltar',
                  activo: _herramienta == 'resaltador',
                  alTocar: () => setState(() {
                    _herramienta = 'resaltador';
                    _seleccionImagenId = null;
                    _seleccionTextoId = null;
                  }),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_forma'),
                  icono: Icons.north_east_rounded,
                  etiqueta: 'Flechas',
                  activo: _herramienta == 'forma',
                  alTocar: () => setState(() {
                    _herramienta = 'forma';
                    _seleccionImagenId = null;
                    _seleccionTextoId = null;
                  }),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_texto'),
                  icono: Icons.text_fields_rounded,
                  etiqueta: 'Etiqueta',
                  activo: false,
                  alTocar: () => _abrirEditorTexto(),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_imagen'),
                  icono: Icons.add_photo_alternate_rounded,
                  etiqueta: 'Sticker',
                  activo: false,
                  alTocar: _elegirEInsertarImagen,
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_borrador'),
                  icono: Icons.auto_fix_normal_rounded,
                  etiqueta: 'Borrar',
                  activo: _herramienta == 'borrador',
                  alTocar: () => setState(() {
                    _herramienta = 'borrador';
                    _seleccionImagenId = null;
                    _seleccionTextoId = null;
                  }),
                ),
                _BotonHerramientaNotebook(
                  llave: const ValueKey('nb_tool_deshacer'),
                  icono: Icons.undo_rounded,
                  etiqueta: 'Deshacer',
                  activo: false,
                  habilitado: _historial.isNotEmpty,
                  alTocar: _deshacer,
                ),
              ],
            ),
          ),
        ),

        // 3. Sub-barra contextual (colores de tinta / resaltador / formas / elemento seleccionado)
        if (_herramienta == 'pluma' || _herramienta == 'resaltador' || _herramienta == 'forma') ...[
          const SizedBox(height: 8),
          _construirSubBarraDibujo(t),
        ] else if (selImg != null) ...[
          const SizedBox(height: 8),
          _construirBarraImagenSeleccionada(t, pag, selImg),
        ] else if (selTxt != null) ...[
          const SizedBox(height: 8),
          _construirBarraTextoSeleccionado(t, pag, selTxt),
        ],
        const SizedBox(height: 10),

        // 4. Lienzo de la Hoja + Pestañas laterales numeradas estilo carpeta
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: 1 / 1.38,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(14),
                      bottomLeft: Radius.circular(14),
                      topRight: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                    boxShadow: const [
                      BoxShadow(color: Color(0x260F172A), blurRadius: 18, offset: Offset(0, 8)),
                    ],
                  ),
                  child: RepaintBoundary(
                    key: _llaveRepaintHoja,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(14),
                        bottomLeft: Radius.circular(14),
                        topRight: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                      ),
                      child: LayoutBuilder(
                        builder: (ctx, box) {
                          final sizeHoja = Size(box.maxWidth, box.maxHeight);
                          final modoDibujo = _herramienta != 'mover';
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: modoDibujo
                                ? null
                                : () => setState(() {
                                      _seleccionImagenId = null;
                                      _seleccionTextoId = null;
                                    }),
                            onPanStart: modoDibujo ? (d) => _alIniciarTrazo(d.localPosition, sizeHoja, pag) : null,
                            onPanUpdate: modoDibujo ? (d) => _alMoverTrazo(d.localPosition, sizeHoja, pag) : null,
                            onPanEnd: modoDibujo ? (_) => _alTerminarTrazo(pag) : null,
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                // Fondo de hoja + pauta + resaltadores + formas + pluma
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
                                    ),
                                  ),
                                ),

                                // Stickers e imágenes recortadas
                                for (final im in pag.lienzo.imagenes)
                                  _PosicionImagenSticker(
                                    imagen: im,
                                    sizeHoja: sizeHoja,
                                    interactivo: !modoDibujo,
                                    seleccionado: _seleccionImagenId == im.id && !_exportandoPng,
                                    alSeleccionar: () => setState(() {
                                      _seleccionImagenId = im.id;
                                      _seleccionTextoId = null;
                                    }),
                                    alDobleToque: () => _abrirRecorteSticker(im),
                                    alMover: (dxNorm, dyNorm) {
                                      setState(() {
                                        im.x = (im.x + dxNorm).clamp(0.0, 1.0 - math.min(0.85, im.w * 0.5));
                                        im.y = (im.y + dyNorm).clamp(0.0, 1.0 - math.min(0.85, im.h * 0.5));
                                      });
                                    },
                                    alRedimensionar: (dwNorm, dhNorm) {
                                      setState(() {
                                        final delta = (dwNorm + dhNorm) / 2;
                                        im.w = (im.w + delta).clamp(0.14, 0.92);
                                        im.h = (im.h + delta).clamp(0.14, 0.92);
                                      });
                                    },
                                    alSoltar: () => _programarGuardado(),
                                  ),

                                // Etiquetas pastel, Post-its, Títulos y Notas de texto
                                for (final tx in pag.lienzo.textos)
                                  _PosicionTextoNotebook(
                                    item: tx,
                                    sizeHoja: sizeHoja,
                                    interactivo: !modoDibujo,
                                    seleccionado: _seleccionTextoId == tx.id && !_exportandoPng,
                                    alSeleccionar: () => setState(() {
                                      _seleccionTextoId = tx.id;
                                      _seleccionImagenId = null;
                                    }),
                                    alEditar: () => _abrirEditorTexto(existente: tx),
                                    alMover: (dxNorm, dyNorm) {
                                      setState(() {
                                        tx.x = (tx.x + dxNorm).clamp(0.01, 0.88);
                                        tx.y = (tx.y + dyNorm).clamp(0.01, 0.92);
                                      });
                                    },
                                    alCambiarAncho: (dwNorm) {
                                      setState(() {
                                        tx.w = (tx.w + dwNorm).clamp(0.18, 0.92);
                                      });
                                    },
                                    alSoltar: () => _programarGuardado(),
                                  ),

                                // Cinta marcapáginas numerada superior derecha (inspirada en @madetoplan «03»)
                                Positioned(
                                  top: 0,
                                  right: 16,
                                  child: IgnorePointer(
                                    child: ClipPath(
                                      clipper: const _ClipperCintaMarcador(),
                                      child: Container(
                                        width: 30,
                                        height: 44,
                                        padding: const EdgeInsets.only(top: 7),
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
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Pestañas laterales numeradas de carpeta (01..N + «+»)
            SizedBox(
              width: 32,
              child: Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < c.paginas.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: GestureDetector(
                          key: ValueKey('nb_tab_${c.paginas[i].numero}'),
                          onTap: () async {
                            if (_paginaIdx == i) return;
                            HapticFeedback.selectionClick();
                            if (_debounceGuardar?.isActive == true) {
                              await _guardarPaginaActual();
                            }
                            if (!mounted) return;
                            setState(() {
                              _paginaIdx = i;
                              _historial.clear();
                              _seleccionImagenId = null;
                              _seleccionTextoId = null;
                              _ajustarTintaSegunHoja(c.paginas[i].colorHoja);
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            width: _paginaIdx == i ? 31 : 25,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: ColorHojaNotebook.aColor(
                                c.paginas[i].colorPestana,
                                const Color(0xFFEC4899),
                              ),
                              borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                              boxShadow: _paginaIdx == i
                                  ? const [BoxShadow(color: Color(0x33000000), blurRadius: 5, offset: Offset(1, 2))]
                                  : null,
                            ),
                            child: Text(
                              '${c.paginas[i].numero}'.padLeft(2, '0'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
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
                        width: 27,
                        height: 30,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.superficie,
                          borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                          border: Border.all(color: t.borde),
                        ),
                        child: Icon(Icons.add_rounded, size: 17, color: t.tinta),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _construirSubBarraDibujo(TemaAgenda t) {
    final colores = _herramienta == 'resaltador' ? _coloresResaltador : _coloresPluma;
    final colorActivo = _herramienta == 'resaltador' ? _colorResaltador : _colorPluma;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.borde),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (_herramienta == 'forma') ...[
              for (final fm in const [
                ('flecha', '↗ Flecha'),
                ('caja', '▭ Caja'),
                ('caja_punteada', '⬚ Punteada'),
                ('circulo', '◯ Óvalo'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(fm.$2, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                    selected: _tipoForma == fm.$1,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _tipoForma = fm.$1),
                  ),
                ),
              const SizedBox(width: 6),
            ],
            for (final hex in colores)
              Padding(
                padding: const EdgeInsets.only(right: 7),
                child: GestureDetector(
                  onTap: () => setState(() {
                    if (_herramienta == 'resaltador') {
                      _colorResaltador = hex;
                    } else {
                      _colorPluma = hex;
                    }
                  }),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: ColorHojaNotebook.aColor(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colorActivo.toLowerCase() == hex.toLowerCase() ? t.acento : Colors.black26,
                        width: colorActivo.toLowerCase() == hex.toLowerCase() ? 2.5 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            if (_herramienta != 'forma') ...[
              const SizedBox(width: 6),
              for (final gr in (_herramienta == 'resaltador' ? const [14.0, 22.0] : const [2.2, 3.8, 6.5]))
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => setState(() {
                      if (_herramienta == 'resaltador') {
                        _grosorResaltador = gr;
                      } else {
                        _grosorPluma = gr;
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: ((_herramienta == 'resaltador' ? _grosorResaltador : _grosorPluma) == gr)
                            ? t.acentoSuave
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: t.borde),
                      ),
                      child: Container(
                        width: 14,
                        height: math.min(10, gr),
                        decoration: BoxDecoration(
                          color: t.tinta,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _construirBarraImagenSeleccionada(TemaAgenda t, PaginaNotebook pag, ImagenNotebook im) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.borde),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('nb_btn_recortar_sticker'),
              onPressed: () => _abrirRecorteSticker(im),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.content_cut_rounded, size: 16),
              label: const Text('Recortar / Silueta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 6),
            FilterChip(
              label: const Text('Borde sticker', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              selected: im.stickerBorde,
              visualDensity: VisualDensity.compact,
              onSelected: (v) {
                setState(() => im.stickerBorde = v);
                _programarGuardado();
              },
            ),
            IconButton(
              tooltip: 'Girar izquierda',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() => im.rotacion -= 12);
                _programarGuardado();
              },
              icon: const Icon(Icons.rotate_left_rounded, size: 19),
            ),
            IconButton(
              tooltip: 'Girar derecha',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() => im.rotacion += 12);
                _programarGuardado();
              },
              icon: const Icon(Icons.rotate_right_rounded, size: 19),
            ),
            IconButton(
              tooltip: 'Eliminar sticker',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.imagenes.removeWhere((x) => x.id == im.id);
                  _seleccionImagenId = null;
                });
                _programarGuardado(inmediato: true);
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Color(0xFFDC2626)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _construirBarraTextoSeleccionado(TemaAgenda t, PaginaNotebook pag, TextoNotebook tx) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: t.superficie,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.borde),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _abrirEditorTexto(existente: tx),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.edit_note_rounded, size: 17),
              label: const Text('Editar texto', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
            ),
            IconButton(
              tooltip: 'Inclinar izquierda',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() => tx.rotacion -= 6);
                _programarGuardado();
              },
              icon: const Icon(Icons.rotate_left_rounded, size: 19),
            ),
            IconButton(
              tooltip: 'Inclinar derecha',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                setState(() => tx.rotacion += 6);
                _programarGuardado();
              },
              icon: const Icon(Icons.rotate_right_rounded, size: 19),
            ),
            IconButton(
              tooltip: 'Quitar texto',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                _empujarHistorial(pag);
                setState(() {
                  pag.lienzo.textos.removeWhere((x) => x.id == tx.id);
                  _seleccionTextoId = null;
                });
                _programarGuardado(inmediato: true);
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 19, color: Color(0xFFDC2626)),
            ),
          ],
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
    this.habilitado = true,
  });

  final Key llave;
  final IconData icono;
  final String etiqueta;
  final bool activo;
  final VoidCallback alTocar;
  final bool habilitado;

  @override
  Widget build(BuildContext context) {
    final fg = !habilitado
        ? const Color(0xFF64748B)
        : (activo ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0));
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: InkWell(
        key: llave,
        borderRadius: BorderRadius.circular(12),
        onTap: habilitado ? alTocar : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: activo ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 16.5, color: fg),
              const SizedBox(width: 4),
              Text(
                etiqueta,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Pintor del papel personalizable + trazos + formas ─────────────────────────

class _PintorPapelYTrazos extends CustomPainter {
  _PintorPapelYTrazos({
    required this.colorHojaHex,
    required this.plantilla,
    required this.trazos,
    required this.formas,
    this.trazoEnCurso,
    this.formaEnCurso,
  });

  final String colorHojaHex;
  final String plantilla;
  final List<TrazoNotebook> trazos;
  final List<FormaNotebook> formas;
  final TrazoNotebook? trazoEnCurso;
  final FormaNotebook? formaEnCurso;

  @override
  void paint(Canvas canvas, Size size) {
    final papel = ColorHojaNotebook.aColor(colorHojaHex);
    final esOscuro = ColorHojaNotebook.esOscuro(colorHojaHex);
    canvas.drawRect(Offset.zero & size, Paint()..color = papel);

    final colorLinea = esOscuro
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFF0F172A).withValues(alpha: 0.10);
    final colorMargen = esOscuro
        ? const Color(0xFFF472B6).withValues(alpha: 0.42)
        : const Color(0xFFF43F5E).withValues(alpha: 0.36);

    final pLinea = Paint()
      ..color = colorLinea
      ..strokeWidth = 1.0;

    if (plantilla == 'rayado') {
      final paso = size.height / 25.0;
      for (var y = paso * 2.3; y < size.height - paso * 0.6; y += paso) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pLinea);
      }
      canvas.drawLine(
        Offset(size.width * 0.115, 0),
        Offset(size.width * 0.115, size.height),
        Paint()
          ..color = colorMargen
          ..strokeWidth = 1.25,
      );
    } else if (plantilla == 'cuadricula') {
      final paso = size.width / 18.0;
      for (var x = paso; x < size.width; x += paso) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), pLinea);
      }
      for (var y = paso; y < size.height; y += paso) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pLinea);
      }
    } else if (plantilla == 'puntos') {
      final paso = size.width / 17.0;
      final pPunto = Paint()
        ..color = esOscuro ? Colors.white.withValues(alpha: 0.22) : const Color(0xFF0F172A).withValues(alpha: 0.20);
      for (var x = paso; x < size.width - 4; x += paso) {
        for (var y = paso; y < size.height - 4; y += paso) {
          canvas.drawCircle(Offset(x, y), 1.25, pPunto);
        }
      }
    } else if (plantilla == 'cornell') {
      final topY = size.height * 0.12;
      final sumY = size.height * 0.78;
      final colX = size.width * 0.29;
      final paso = size.height / 26.0;
      for (var y = topY + paso; y < sumY; y += paso) {
        canvas.drawLine(Offset(colX, y), Offset(size.width, y), pLinea);
      }
      final pDiv = Paint()
        ..color = colorMargen
        ..strokeWidth = 1.3;
      canvas.drawLine(Offset(0, topY), Offset(size.width, topY), pDiv);
      canvas.drawLine(Offset(colX, topY), Offset(colX, sumY), pDiv);
      canvas.drawLine(Offset(0, sumY), Offset(size.width, sumY), pDiv);
    }

    // 1) Resaltadores pastel debajo de todo
    for (final tr in trazos) {
      if (tr.tipo == 'resaltador') _pintarTrazo(canvas, size, tr, esOscuro);
    }
    if (trazoEnCurso != null && trazoEnCurso!.tipo == 'resaltador') {
      _pintarTrazo(canvas, size, trazoEnCurso!, esOscuro);
    }

    // 2) Flechas, cajas y óvalos de diagrama
    for (final fm in formas) {
      _pintarForma(canvas, size, fm);
    }
    if (formaEnCurso != null) {
      _pintarForma(canvas, size, formaEnCurso!);
    }

    // 3) Trazos de pluma nítidos
    for (final tr in trazos) {
      if (tr.tipo != 'resaltador') _pintarTrazo(canvas, size, tr, esOscuro);
    }
    if (trazoEnCurso != null && trazoEnCurso!.tipo != 'resaltador') {
      _pintarTrazo(canvas, size, trazoEnCurso!, esOscuro);
    }
  }

  void _pintarTrazo(Canvas canvas, Size size, TrazoNotebook tr, bool esOscuro) {
    if (tr.puntos.isEmpty) return;
    final baseColor = ColorHojaNotebook.aColor(tr.color, const Color(0xFF18181B));
    final esRes = tr.tipo == 'resaltador';
    final escala = size.width / 380.0;
    final paint = Paint()
      ..color = esRes ? baseColor.withValues(alpha: esOscuro ? 0.42 : 0.48) : baseColor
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
    final escala = size.width / 380.0;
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
  return Path()
    ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)));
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

class _PosicionImagenSticker extends StatelessWidget {
  const _PosicionImagenSticker({
    required this.imagen,
    required this.sizeHoja,
    required this.interactivo,
    required this.seleccionado,
    required this.alSeleccionar,
    required this.alDobleToque,
    required this.alMover,
    required this.alRedimensionar,
    required this.alSoltar,
  });

  final ImagenNotebook imagen;
  final Size sizeHoja;
  final bool interactivo;
  final bool seleccionado;
  final VoidCallback alSeleccionar;
  final VoidCallback alDobleToque;
  final void Function(double dxNorm, double dyNorm) alMover;
  final void Function(double dwNorm, double dhNorm) alRedimensionar;
  final VoidCallback alSoltar;

  Widget _construirFoto() {
    if ((imagen.rutaLocal ?? '').isNotEmpty) {
      final f = File(imagen.rutaLocal!);
      if (f.existsSync()) {
        return Image.file(f, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
      }
    }
    if (imagen.url.isNotEmpty) {
      return Image.network(
        imagen.url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => const ColoredBox(
          color: Color(0xFFE2E8F0),
          child: Center(child: Icon(Icons.broken_image_outlined)),
        ),
      );
    }
    return const ColoredBox(
      color: Color(0xFFE2E8F0),
      child: Center(child: Icon(Icons.image_outlined)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wPx = imagen.w * sizeHoja.width;
    final hPx = imagen.h * sizeHoja.width;
    return Positioned(
      left: imagen.x * sizeHoja.width,
      top: imagen.y * sizeHoja.height,
      width: wPx,
      height: hPx,
      child: IgnorePointer(
        ignoring: !interactivo,
        child: Transform.rotate(
          angle: imagen.rotacion * math.pi / 180.0,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onTap: alSeleccionar,
                  onDoubleTap: alDobleToque,
                  onPanStart: (_) => alSeleccionar(),
                  onPanUpdate: (d) => alMover(
                    d.delta.dx / math.max(1.0, sizeHoja.width),
                    d.delta.dy / math.max(1.0, sizeHoja.height),
                  ),
                  onPanEnd: (_) => alSoltar(),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: seleccionado
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF3B82F6), width: 1.8),
                          )
                        : null,
                    child: CustomPaint(
                      painter: _PintorBordeSticker(imagen),
                      child: ClipPath(
                        clipper: _ClipperStickerNotebook(imagen),
                        child: _construirFoto(),
                      ),
                    ),
                  ),
                ),
              ),
              if (seleccionado)
                Positioned(
                  right: -8,
                  bottom: -8,
                  child: GestureDetector(
                    onPanUpdate: (d) => alRedimensionar(
                      d.delta.dx / math.max(1.0, sizeHoja.width),
                      d.delta.dy / math.max(1.0, sizeHoja.width),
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
    required this.alEditar,
    required this.alMover,
    required this.alCambiarAncho,
    required this.alSoltar,
  });

  final TextoNotebook item;
  final Size sizeHoja;
  final bool interactivo;
  final bool seleccionado;
  final VoidCallback alSeleccionar;
  final VoidCallback alEditar;
  final void Function(double dxNorm, double dyNorm) alMover;
  final void Function(double dwNorm) alCambiarAncho;
  final VoidCallback alSoltar;

  @override
  Widget build(BuildContext context) {
    final escala = (sizeHoja.width / 380.0).clamp(0.72, 1.35);
    final cTexto = ColorHojaNotebook.aColor(item.colorTexto, const Color(0xFF18181B));
    final cFondo = ColorHojaNotebook.aColor(item.colorFondo, const Color(0xFFF9A8D4));
    final anchoMax = item.w * sizeHoja.width;

    Widget cuerpo;
    if (item.estilo == 'etiqueta') {
      cuerpo = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cFondo,
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [BoxShadow(color: Color(0x18000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Text(
          item.texto,
          style: TextStyle(
            fontSize: item.tamano * escala,
            fontWeight: FontWeight.w800,
            height: 1.18,
            color: cTexto,
          ),
        ),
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
        child: Text(
          item.texto,
          style: TextStyle(
            fontSize: item.tamano * escala,
            fontWeight: FontWeight.w700,
            height: 1.25,
            color: cTexto,
          ),
        ),
      );
    } else if (item.estilo == 'titulo') {
      cuerpo = Container(
        constraints: BoxConstraints(maxWidth: anchoMax),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cFondo.withValues(alpha: 0.28),
          border: Border(
            bottom: BorderSide(color: cFondo, width: 3),
          ),
        ),
        child: Text(
          item.texto,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: (item.tamano + 4) * escala,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            color: cTexto,
          ),
        ),
      );
    } else {
      cuerpo = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: anchoMax),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            item.texto,
            style: TextStyle(
              fontSize: item.tamano * escala,
              fontWeight: FontWeight.w600,
              height: 1.28,
              color: cTexto,
            ),
          ),
        ),
      );
    }

    return Positioned(
      left: item.x * sizeHoja.width,
      top: item.y * sizeHoja.height,
      child: IgnorePointer(
        ignoring: !interactivo,
        child: Transform.rotate(
          angle: item.rotacion * math.pi / 180.0,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              GestureDetector(
                onTap: alSeleccionar,
                onDoubleTap: alEditar,
                onPanStart: (_) => alSeleccionar(),
                onPanUpdate: (d) => alMover(
                  d.delta.dx / math.max(1.0, sizeHoja.width),
                  d.delta.dy / math.max(1.0, sizeHoja.height),
                ),
                onPanEnd: (_) => alSoltar(),
                child: Container(
                  decoration: seleccionado
                      ? BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF3B82F6), width: 1.6),
                        )
                      : null,
                  child: cuerpo,
                ),
              ),
              if (seleccionado && item.estilo != 'etiqueta')
                Positioned(
                  right: -8,
                  bottom: -8,
                  child: GestureDetector(
                    onPanUpdate: (d) => alCambiarAncho(d.delta.dx / math.max(1.0, sizeHoja.width)),
                    onPanEnd: (_) => alSoltar(),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: const Icon(Icons.swap_horiz_rounded, size: 12, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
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
                      label: Text('${pl.icono} ${pl.nombre}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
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

// ── Hoja modal: Estilo y Color de la Hoja (Presets + Color libre HSV) ─────────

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
                    label: Text('${pl.icono} ${pl.nombre}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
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
                    _mostrarColorLibre ? 'Ocultar mezcla' : 'Color personalizado (${_colorHoja.toUpperCase()})',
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
                      label: 'Matiz',
                      onChanged: (v) => _actualizarHsv(_hsv.withHue(v)),
                    ),
                    Slider(
                      value: _hsv.saturation,
                      min: 0,
                      max: 1,
                      label: 'Saturación',
                      onChanged: (v) => _actualizarHsv(_hsv.withSaturation(v)),
                    ),
                    Slider(
                      value: _hsv.value,
                      min: 0.06,
                      max: 1,
                      label: 'Brillo',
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
    this.existente,
  });

  final TemaAgenda tema;
  final bool hojaOscura;
  final TextoNotebook? existente;

  @override
  State<_HojaTextoNotebook> createState() => _HojaTextoNotebookState();
}

class _HojaTextoNotebookState extends State<_HojaTextoNotebook> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.existente?.texto ?? '');
  late String _estilo = widget.existente?.estilo ?? 'etiqueta';
  late String _colorFondo = widget.existente?.colorFondo ?? '#f9a8d4';
  late String _colorTexto = widget.existente?.colorTexto ??
      (widget.hojaOscura && (widget.existente?.estilo ?? 'etiqueta') == 'texto' ? '#ffffff' : '#18181b');
  late double _tamano = widget.existente?.tamano ?? 14.5;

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
    final res = TextoNotebook(
      id: widget.existente?.id ?? 'tx_${DateTime.now().microsecondsSinceEpoch}',
      estilo: _estilo,
      x: widget.existente?.x ?? 0.16,
      y: widget.existente?.y ?? 0.18,
      w: widget.existente?.w ?? (_estilo == 'postit' ? 0.42 : 0.56),
      texto: txt,
      colorTexto: _colorTexto,
      colorFondo: _colorFondo,
      tamano: _tamano,
      rotacion: widget.existente?.rotacion ?? (_estilo == 'postit' ? -2.0 : 0.0),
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
              widget.existente == null ? 'Agregar a la hoja' : 'Editar elemento',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: t.tinta),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final est in const [
                  ('etiqueta', '🏷️ Etiqueta pastel'),
                  ('postit', '🟨 Post-it'),
                  ('titulo', '✨ Título'),
                  ('texto', '📝 Apunte limpio'),
                ])
                  ChoiceChip(
                    label: Text(est.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                    selected: _estilo == est.$1,
                    onSelected: (_) => _cambiarEstilo(est.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              autofocus: true,
              minLines: _estilo == 'postit' || _estilo == 'texto' ? 2 : 1,
              maxLines: 6,
              style: TextStyle(fontWeight: FontWeight.w700, color: t.tinta),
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
                Text('Tamaño', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.tinta2)),
                Expanded(
                  child: Slider(
                    value: _tamano,
                    min: 11,
                    max: 24,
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

// ── Hoja modal: Recorte de Sticker (Rectángulo o Silueta libre tipo GoodNotes) ─

class _HojaRecorteStickerNotebook extends StatefulWidget {
  const _HojaRecorteStickerNotebook({
    required this.tema,
    required this.imagen,
  });

  final TemaAgenda tema;
  final ImagenNotebook imagen;

  @override
  State<_HojaRecorteStickerNotebook> createState() => _HojaRecorteStickerNotebookState();
}

class _HojaRecorteStickerNotebookState extends State<_HojaRecorteStickerNotebook> {
  late String _modo = widget.imagen.recortePoligono != null ? 'silueta' : 'rectangulo';
  late List<double> _rect = List<double>.from(widget.imagen.recorteRect ?? const [0.06, 0.06, 0.94, 0.94]);
  late List<Offset> _poligono = List<Offset>.from(widget.imagen.recortePoligono ?? const []);
  late bool _bordeSticker = widget.imagen.stickerBorde;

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
      widget.imagen.recorteRect = _rect;
      widget.imagen.recortePoligono = null;
    } else {
      widget.imagen.recortePoligono = null;
      widget.imagen.recorteRect = null;
    }
    widget.imagen.stickerBorde = _bordeSticker;
    Navigator.of(context).pop(true);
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
              '✂️ Recortar sticker',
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
                  label: const Text('✂️ Silueta libre', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  selected: _modo == 'silueta',
                  onSelected: (_) => setState(() => _modo = 'silueta'),
                ),
                ChoiceChip(
                  label: const Text('▭ Rectángulo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  selected: _modo == 'rectangulo',
                  onSelected: (_) => setState(() => _modo = 'rectangulo'),
                ),
                ChoiceChip(
                  label: const Text('↺ Completa', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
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
                constraints: const BoxConstraints(maxWidth: 300),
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
                                // Esquina superior izquierda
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
                                // Esquina inferior derecha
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
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _bordeSticker,
              title: Text(
                'Borde blanco estilo sticker',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: t.tinta),
              ),
              onChanged: (v) => setState(() => _bordeSticker = v),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _aplicar,
                  style: FilledButton.styleFrom(
                    backgroundColor: t.acento,
                    foregroundColor: t.acentoTinta,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Aplicar recorte', style: TextStyle(fontWeight: FontWeight.w800)),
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
