import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' show CameraDevice, ImagePicker, ImageSource;

// La cámara DENTRO de la app (30 oct 2026). Con la app Cámara del teléfono (image_picker), la nuestra queda en segundo
// plano mientras se toma la foto, y un teléfono con poca memoria (los Xiaomi, sobre todo) la cierra: al volver, la app
// arranca de cero y la foto se pierde. Es lo que le pasaba al navegador con el Proceso y la visita en la web, que se
// arregló igual: la cámara dentro de la página. Aquí la app nunca sale de primer plano, y Android no la cierra.

/// Una foto, achicada a [lado] px por su lado mayor y con [calidad] JPEG (lo que antes hacía image_picker). De la
/// cámara, con la de la app ([tomarFotoEnLaApp]); de la galería, con la de Android. Null si no se eligió nada.
Future<XFile?> pedirFoto(BuildContext context, ImageSource fuente, {int lado = 1600, int calidad = 72, bool frontal = false}) {
  if (fuente == ImageSource.gallery) {
    return ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: lado.toDouble(), maxHeight: lado.toDouble(), imageQuality: calidad);
  }
  return tomarFotoEnLaApp(context, lado: lado, calidad: calidad, frontal: frontal);
}

/// Las pruebas ponen aquí su cámara: la de verdad pide el hardware.
@visibleForTesting
Future<XFile?> Function(int lado, int calidad, bool frontal)? camaraDePrueba;

/// Lo que devuelve la pantalla cuando la cámara de la app no arrancó y se pide la del teléfono.
const _conLaDelTelefono = #conLaDelTelefono;

/// La cámara de la app a pantalla completa: se toma, se revisa y se usa (o se repite). Si no arranca, ofrece la del
/// teléfono, que es lo de siempre.
Future<XFile?> tomarFotoEnLaApp(BuildContext context, {int lado = 1600, int calidad = 72, bool frontal = false}) async {
  final prueba = camaraDePrueba;
  if (prueba != null) return prueba(lado, calidad, frontal);
  final r = await Navigator.of(context).push<Object>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => CamaraPantalla(lado: lado, calidad: calidad, frontal: frontal),
  ));
  if (r is XFile) return r;
  if (r != _conLaDelTelefono) return null;
  return ImagePicker().pickImage(
    source: ImageSource.camera,
    preferredCameraDevice: frontal ? CameraDevice.front : CameraDevice.rear,
    maxWidth: lado.toDouble(),
    maxHeight: lado.toDouble(),
    imageQuality: calidad,
  );
}

/// Varias fotos seguidas SIN SALIR de la cámara (10 nov 2026, «Códigos de barras»: de frente, por detrás y la etiqueta):
/// arriba dice cuál toca ([titulos]) y, al usar una, pasa a la siguiente. Devuelve las tomadas en orden, también si se
/// cierra a medias (las que haya); null si no se tomó ninguna.
///
/// [guias] (18 nov 2026, las de después de «Lavado de carro»): la foto con que comparar cada una, pequeña en la esquina y
/// con [textoGuia] debajo, para encuadrarla igual que la de antes (como la web). Una null, o sin [guias], va sin guía.
Future<List<XFile>?> tomarFotosEnSerie(
  BuildContext context,
  List<String> titulos, {
  int lado = 1600,
  int calidad = 85,
  List<ImageProvider?>? guias,
  String textoGuia = '',
}) async {
  if (titulos.isEmpty) return null;
  final prueba = camaraDePrueba;
  if (prueba != null) {
    final hechas = <XFile>[];
    for (var i = 0; i < titulos.length; i++) {
      final x = await prueba(lado, calidad, false);
      if (x == null) break;
      hechas.add(x);
    }
    return hechas.isEmpty ? null : hechas;
  }
  final r = await Navigator.of(context).push<Object>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => CamaraPantalla(lado: lado, calidad: calidad, serie: titulos, guias: guias, textoGuia: textoGuia),
  ));
  if (r is List<XFile>) return r.isEmpty ? null : r;
  if (r != _conLaDelTelefono) return null;
  // Sin la de la app, una por una con la del teléfono.
  final hechas = <XFile>[];
  for (var i = 0; i < titulos.length; i++) {
    final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: lado.toDouble(), maxHeight: lado.toDouble(), imageQuality: calidad);
    if (x == null) break;
    hechas.add(x);
  }
  return hechas.isEmpty ? null : hechas;
}

/// La foto tomada, derecha (la cámara guarda el giro en el EXIF y no en los píxeles: el servidor la vería acostada),
/// con su lado mayor en [lado] como mucho y en JPEG de [calidad]. Fuera del hilo de la pantalla: tarda un momento.
Future<String> achicarFoto(String ruta, int lado, int calidad) => compute(_achicar, (ruta, lado, calidad));

Future<String> _achicar((String, int, int) p) async {
  final (ruta, lado, calidad) = p;
  final original = img.decodeImage(await File(ruta).readAsBytes());
  if (original == null) return ruta;
  var foto = img.bakeOrientation(original);
  if (math.max(foto.width, foto.height) > lado) {
    foto = foto.width >= foto.height
        ? img.copyResize(foto, width: lado, interpolation: img.Interpolation.linear)
        : img.copyResize(foto, height: lado, interpolation: img.Interpolation.linear);
  }
  final destino = '${ruta.replaceFirst(RegExp(r'\.[A-Za-z]+$'), '')}_$lado.jpg';
  await File(destino).writeAsBytes(img.encodeJpg(foto, quality: calidad), flush: true);
  return destino;
}

class CamaraPantalla extends StatefulWidget {
  const CamaraPantalla({super.key, this.lado = 1600, this.calidad = 72, this.frontal = false, this.serie, this.guias, this.textoGuia = ''});

  final int lado;
  final int calidad;
  final bool frontal;

  /// Con [serie], toma una foto por título sin cerrarse ([tomarFotosEnSerie]) y devuelve la lista.
  final List<String>? serie;

  /// La foto con que comparar la que toca (una por paso de la [serie]; sin serie, la primera), en la esquina de arriba.
  /// Sin ella, la cámara es la de siempre.
  final List<ImageProvider?>? guias;

  /// Lo que dice debajo de la guía («Así estaba antes»).
  final String textoGuia;

  @override
  State<CamaraPantalla> createState() => _CamaraPantallaState();
}

class _CamaraPantallaState extends State<CamaraPantalla> with WidgetsBindingObserver {
  List<CameraDescription> _camaras = const [];
  int _indice = 0;
  CameraController? _c;
  bool _abriendo = false;
  String? _error;
  bool _sinPermiso = false;
  FlashMode _flash = FlashMode.auto;

  /// El disparador hundido (se ve al tocarlo, no al soltarlo).
  bool _hundido = false;
  bool _tomando = false;

  /// El parpadeo de la foto: la pantalla se apaga un instante, como en la cámara del teléfono.
  bool _parpadeo = false;

  /// La tomada, para revisarla antes de usarla.
  XFile? _tomada;
  bool _preparando = false;

  /// En una serie, las ya usadas (la siguiente es la de `_hechas.length`).
  final List<XFile> _hechas = [];

  /// Lo que devuelve al cerrarse: en una serie, las usadas; si no, nada.
  Object? get _alCerrar => widget.serie == null ? null : List<XFile>.of(_hechas);

  /// La guía de la foto que toca ahora, si la lleva.
  ImageProvider? get _guia {
    final g = widget.guias;
    if (g == null) return null;
    final i = widget.serie == null ? 0 : _hechas.length;
    return i < g.length ? g[i] : null;
  }

  /// Dónde se tocó para enfocar (se borra solo).
  Offset? _enfoque;
  Timer? _borrarEnfoque;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _arrancar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _borrarEnfoque?.cancel();
    _c?.dispose();
    super.dispose();
  }

  /// Al salir de la app (o al bajar la cortina) la cámara se suelta, y al volver se abre otra vez: es lo que pide Android.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _c;
    if (state == AppLifecycleState.inactive) {
      if (c == null) return;
      _c = null;
      c.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      if (_c == null && !_abriendo && _tomada == null && _error == null && _camaras.isNotEmpty) _abrir(_camaras[_indice]);
    }
  }

  Future<void> _arrancar() async {
    setState(() {
      _error = null;
      _sinPermiso = false;
    });
    try {
      _camaras = await availableCameras();
    } on CameraException catch (e) {
      _fallo(e);
      return;
    }
    if (!mounted) return;
    if (_camaras.isEmpty) {
      setState(() => _error = 'Este teléfono no tiene una cámara disponible.');
      return;
    }
    final quiere = widget.frontal ? CameraLensDirection.front : CameraLensDirection.back;
    _indice = math.max(0, _camaras.indexWhere((c) => c.lensDirection == quiere));
    await _abrir(_camaras[_indice]);
  }

  Future<void> _abrir(CameraDescription d) async {
    _abriendo = true;
    final anterior = _c;
    _c = null;
    if (mounted) setState(() {});
    await anterior?.dispose();
    // 1080p: de sobra para los 1.600 px que se suben, sin cargar la memoria con los 12 Mpx del sensor.
    final c = CameraController(d, ResolutionPreset.veryHigh, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
    try {
      await c.initialize();
      if (d.lensDirection == CameraLensDirection.back) {
        try {
          await c.setFlashMode(_flash);
        } on CameraException {
          // Sin flash: se queda en lo que tenga.
        }
      }
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _c = c);
    } on CameraException catch (e) {
      await c.dispose();
      _fallo(e);
    } finally {
      _abriendo = false;
    }
  }

  void _fallo(CameraException e) {
    if (!mounted) return;
    final permiso = e.code.startsWith('CameraAccess');
    setState(() {
      _sinPermiso = permiso;
      _error = permiso ? 'La app no tiene permiso para usar la cámara.' : 'No se pudo abrir la cámara de la app.';
    });
  }

  bool get _hayDeLasDos =>
      _camaras.any((c) => c.lensDirection == CameraLensDirection.back) && _camaras.any((c) => c.lensDirection == CameraLensDirection.front);

  bool get _conFlash => _c != null && _camaras[_indice].lensDirection == CameraLensDirection.back;

  Future<void> _girarCamara() async {
    if (_abriendo || _tomando || _camaras.length < 2) return;
    HapticFeedback.selectionClick();
    final ahora = _camaras[_indice].lensDirection;
    final otra = _camaras.indexWhere((c) => c.lensDirection != ahora);
    if (otra < 0) return;
    _indice = otra;
    await _abrir(_camaras[otra]);
  }

  Future<void> _cambiarFlash() async {
    final c = _c;
    if (c == null) return;
    final siguiente = switch (_flash) { FlashMode.auto => FlashMode.always, FlashMode.always => FlashMode.off, _ => FlashMode.auto };
    try {
      await c.setFlashMode(siguiente);
      HapticFeedback.selectionClick();
      if (mounted) setState(() => _flash = siguiente);
    } on CameraException {
      // Este lente no tiene flash.
    }
  }

  Future<void> _enfocar(TapUpDetails t, Size tam) async {
    final c = _c;
    if (c == null || tam.isEmpty) return;
    final punto = Offset((t.localPosition.dx / tam.width).clamp(0.0, 1.0), (t.localPosition.dy / tam.height).clamp(0.0, 1.0));
    setState(() => _enfoque = t.localPosition);
    _borrarEnfoque?.cancel();
    _borrarEnfoque = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _enfoque = null);
    });
    try {
      await c.setFocusPoint(punto);
      await c.setExposurePoint(punto);
    } on CameraException {
      // Hay lentes de foco fijo.
    }
  }

  Future<void> _disparar() async {
    final c = _c;
    if (c == null || !c.value.isInitialized || _tomando || c.value.isTakingPicture) return;
    HapticFeedback.lightImpact();
    setState(() {
      _tomando = true;
      _parpadeo = true;
    });
    Timer(const Duration(milliseconds: 70), () {
      if (mounted) setState(() => _parpadeo = false);
    });
    try {
      final x = await c.takePicture();
      if (!mounted) return;
      setState(() => _tomada = x);
      try {
        await c.pausePreview();
      } on CameraException {
        // Pausarla solo ahorra batería mientras se revisa.
      }
    } on CameraException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No se pudo tomar la foto. Inténtalo otra vez.')));
      }
    } finally {
      if (mounted) setState(() => _tomando = false);
    }
  }

  Future<void> _repetir() async {
    // Mientras se prepara (se achica) la usada, no: borraría el archivo que `_usar` está leyendo y que añade igual.
    if (_preparando) return;
    final x = _tomada;
    setState(() => _tomada = null);
    if (x != null) unawaited(File(x.path).delete().then((_) {}, onError: (_) {}));
    final c = _c;
    if (c == null) {
      if (_camaras.isNotEmpty && !_abriendo) await _abrir(_camaras[_indice]);
      return;
    }
    try {
      await c.resumePreview();
    } on CameraException {
      await _abrir(_camaras[_indice]);
    }
  }

  Future<void> _usar() async {
    final x = _tomada;
    if (x == null || _preparando) return;
    setState(() => _preparando = true);
    String ruta;
    try {
      ruta = await achicarFoto(x.path, widget.lado, widget.calidad);
      if (ruta != x.path) unawaited(File(x.path).delete().then((_) {}, onError: (_) {}));
    } catch (_) {
      // Si no se pudo achicar, va la original: el servidor la acepta igual.
      ruta = x.path;
    }
    if (!mounted) return;
    final usada = XFile(ruta, mimeType: 'image/jpeg');
    final serie = widget.serie;
    if (serie == null) {
      Navigator.of(context).pop(usada);
      return;
    }
    _hechas.add(usada);
    if (_hechas.length >= serie.length) {
      Navigator.of(context).pop(List<XFile>.of(_hechas));
      return;
    }
    // La siguiente de la serie, sin salir de la cámara.
    HapticFeedback.selectionClick();
    setState(() {
      _tomada = null;
      _preparando = false;
    });
    final c = _c;
    if (c == null) {
      if (_camaras.isNotEmpty && !_abriendo) await _abrir(_camaras[_indice]);
      return;
    }
    try {
      await c.resumePreview();
    } on CameraException {
      await _abrir(_camaras[_indice]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        // Con una foto en revisión, «atrás» vuelve a la cámara en vez de cerrar. En una serie, cerrar devuelve las ya usadas.
        // Mientras se prepara la usada (un momento), «atrás» espera: ni la repite ni cierra a medias.
        canPop: _tomada == null && widget.serie == null,
        onPopInvokedWithResult: (hecho, _) {
          if (hecho || _preparando) return;
          if (_tomada != null) {
            _repetir();
          } else {
            Navigator.of(context).pop(_alCerrar);
          }
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(
              children: [
                _arriba(),
                Expanded(child: _conGuia(_centro())),
                _abajo(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _arriba() {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
          ),
          if (widget.serie case final serie?)
            Expanded(
              child: Text(
                'Foto ${math.min(_hechas.length + 1, serie.length)} de ${serie.length} · ${serie[math.min(_hechas.length, serie.length - 1)]}',
                key: const ValueKey('camara_serie'),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            )
          else
            const Spacer(),
          if (_conFlash && _tomada == null)
            IconButton(
              tooltip: switch (_flash) { FlashMode.always => 'Flash: siempre', FlashMode.off => 'Flash: apagado', _ => 'Flash: automático' },
              onPressed: _cambiarFlash,
              icon: Icon(
                switch (_flash) { FlashMode.always => Icons.flash_on_rounded, FlashMode.off => Icons.flash_off_rounded, _ => Icons.flash_auto_rounded },
                color: _flash == FlashMode.always ? const Color(0xFFFCD34D) : Colors.white,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  /// La guía encima de lo de en medio, en la esquina de arriba (también al revisar la tomada, para compararlas). Sin guía,
  /// lo de en medio tal cual.
  Widget _conGuia(Widget centro) {
    final g = _guia;
    if (g == null || _error != null) return centro;
    return Stack(
      fit: StackFit.expand,
      children: [
        centro,
        Positioned(top: 12, right: 12, child: IgnorePointer(child: _GuiaDeCamara(imagen: g, texto: widget.textoGuia))),
      ],
    );
  }

  Widget _centro() {
    final tomada = _tomada;
    if (tomada != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.file(File(tomada.path), fit: BoxFit.contain, gaplessPlayback: true),
          if (_preparando) const ColoredBox(color: Color(0x66000000)),
        ],
      );
    }
    final error = _error;
    if (error != null) return _sinCamara(error);
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return const Center(child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white70)));
    }
    return Center(
      child: CameraPreview(
        c,
        child: LayoutBuilder(
          builder: (context, caja) {
            final tam = Size(caja.maxWidth, caja.maxHeight);
            final e = _enfoque;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (t) => _enfocar(t, tam),
              child: Stack(
                children: [
                  if (e != null)
                    Positioned(
                      left: e.dx - 32,
                      top: e.dy - 32,
                      child: IgnorePointer(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(e),
                          tween: Tween(begin: 1.25, end: 1),
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          builder: (context, s, hijo) => Transform.scale(scale: s, child: hijo),
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFFCD34D), width: 2)),
                          ),
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _parpadeo ? 1 : 0,
                        duration: Duration(milliseconds: _parpadeo ? 0 : 180),
                        curve: Curves.easeOut,
                        child: const ColoredBox(color: Colors.black),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _sinCamara(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 44),
            const SizedBox(height: 14),
            Text(error, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, height: 1.3)),
            const SizedBox(height: 6),
            Text(
              _sinPermiso
                  ? 'Dáselo en Ajustes › Aplicaciones › GHM Chat › Permisos › Cámara, y vuelve a intentarlo.'
                  : 'Puedes tomarla con la cámara del teléfono.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 22),
            if (!_sinPermiso)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(_conLaDelTelefono),
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Usar la cámara del teléfono'),
              ),
            TextButton(
              onPressed: _arrancar,
              style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
              child: const Text('Intentar otra vez'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _abajo() {
    if (_tomada != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _preparando ? null : _repetir,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  minimumSize: const Size(0, 52),
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Repetir'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: _preparando ? null : _usar,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  disabledBackgroundColor: Colors.white70,
                  disabledForegroundColor: Colors.black54,
                  minimumSize: const Size(0, 52),
                ),
                icon: _preparando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black54))
                    : const Icon(Icons.check_rounded),
                label: Text(_preparando
                    ? 'Preparando…'
                    : (widget.serie != null && _hechas.length + 1 < widget.serie!.length ? 'Usar y seguir' : 'Usar la foto')),
              ),
            ),
          ],
        ),
      );
    }
    final lista = _c != null && _error == null;
    return SizedBox(
      height: 120,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          const SizedBox(width: 56),
          Semantics(
            button: true,
            enabled: lista,
            label: 'Tomar la foto',
            child: GestureDetector(
              onTapDown: lista ? (_) => setState(() => _hundido = true) : null,
              onTapCancel: () => setState(() => _hundido = false),
              onTapUp: lista
                  ? (_) {
                      setState(() => _hundido = false);
                      _disparar();
                    }
                  : null,
              child: AnimatedScale(
                scale: _hundido ? 0.92 : 1,
                duration: const Duration(milliseconds: 110),
                curve: Curves.easeOut,
                child: Container(
                  width: 78,
                  height: 78,
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: lista ? Colors.white : Colors.white38, width: 4)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: !lista ? Colors.white24 : (_tomando ? Colors.white54 : Colors.white)),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 56,
            child: _hayDeLasDos
                ? IconButton(
                    tooltip: 'Cambiar de cámara',
                    onPressed: lista ? _girarCamara : null,
                    style: IconButton.styleFrom(backgroundColor: Colors.white12, minimumSize: const Size(52, 52)),
                    icon: const Icon(Icons.cameraswitch_outlined, color: Colors.white),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// La guía en la esquina (`lv-cam-guia` de la web): la foto con que comparar, con su borde blanco y el texto debajo. Un
/// tercio del ancho, sin pasar de 160: se ve sin tapar lo que se está encuadrando.
class _GuiaDeCamara extends StatelessWidget {
  const _GuiaDeCamara({required this.imagen, required this.texto});

  final ImageProvider imagen;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final ancho = math.min(160.0, MediaQuery.sizeOf(context).width * 0.3);
    return Container(
      key: const ValueKey('camara_guia'),
      width: ancho,
      height: ancho * 3 / 4,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 14, offset: Offset(0, 4))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(image: imagen, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (context, error, pila) => const ColoredBox(color: Color(0xFF334155))),
            if (texto.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ColoredBox(
                  color: const Color(0x99000000),
                  child: Text(texto, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.6, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
