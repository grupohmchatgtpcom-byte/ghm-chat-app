import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../estado/conteo_contar_estado.dart';
import '../modelos/conteo.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../reconocer/huellas.dart';
import '../reconocer/motor_huellas.dart';
import '../ui/apariencia.dart';
import '../ui/escaner.dart' show formatosDeProducto;
import '../ui/ficha_comun.dart';

// «📷 Reconocer» en la pantalla de contar (app 0.9.37, 12 nov 2026), como `chat/partials/conteo_reconocer` y
// `public/js/conteo_reconocer.js` de la web: una cámara propia con dos modos.
// - «Producto»: con el producto dentro del cuadro se toca el disparador; la huella de la toma (`motor_huellas.dart`, el
//   MISMO cálculo de la web) se compara con las de las fotos de los productos de la tienda (`HuellasDeTienda`) y salen los
//   3 más parecidos. La persona elige: los de una marca se parecen mucho entre sí, y nunca se elige solo.
// - «Código de barras»: el lector de la app (ML Kit, el de «Códigos de barras») y la MISMA búsqueda de la pantalla de contar
//   (`searchProduct`); si el código lo llevan varias presentaciones, se elige.
// Elegido, se cierra y la pantalla abre su línea, o «Agregar al conteo» si no estaba. No suma 1 solo: la cantidad la pone
// quien cuenta.

/// Lo que se eligió en la cámara: un producto (la ficha de `searchProduct`), o buscarlo por el nombre.
class ElegidoAlReconocer {
  const ElegidoAlReconocer.producto(Map<String, dynamic> this.producto) : buscar = false;
  const ElegidoAlReconocer.buscar()
      : producto = null,
        buscar = true;

  final Map<String, dynamic>? producto;
  final bool buscar;
}

/// Las pruebas ponen aquí lo que «toma» la cámara en el modo producto (los bytes de un JPEG): la de verdad pide el hardware.
@visibleForTesting
Future<Uint8List?> Function()? fotoDeReconocerDePrueba;

/// Y aquí reciben con qué «leer» un código en el modo de código de barras: la pantalla lo llama al entrar en ese modo.
@visibleForTesting
void Function(void Function(String codigo) leer)? escanerDeReconocerDePrueba;

bool get _deMentira => fotoDeReconocerDePrueba != null || escanerDeReconocerDePrueba != null;

/// El modo con que se abrió la última vez, para la próxima (como la web, que lo guarda en el navegador).
String _claveModo(int miId) => 'u${miId}_reconocer_modo';

/// Abre la cámara de reconocer sobre el conteo de [e]. Null si se cerró sin elegir.
Future<ElegidoAlReconocer?> abrirReconocer(BuildContext context, {required ConteoContarEstado e, AlmacenLocal? local, int miId = 0}) async {
  var modo = 'producto';
  try {
    if (await local?.leer(_claveModo(miId)) == 'codigo') modo = 'codigo';
  } catch (_) {}
  if (!context.mounted) return null;
  return Navigator.of(context).push<ElegidoAlReconocer>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => ReconocerPantalla(e: e, local: local, miId: miId, modoInicial: modo),
  ));
}

/// Las cartas de abajo (`ST.carta` de la web): lo que se está haciendo, lo que se reconoció, lo que no o lo que falló.
enum _Carta { calculando, candidatos, nada, sinFotos, motor, datos, camara, buscando, no, varias, error }

class _Candidato {
  _Candidato(this.p, this.s);

  final ProductoReconocible p;
  final double s;

  /// La ficha de `searchProduct` de su variación, para abrirlo como al escribir su código.
  Map<String, dynamic>? prod;

  /// buscando, listo o error.
  String estado = 'buscando';
  String error = '';

  /// Se tocó mientras se buscaba: se abre en cuanto llegue.
  bool esperando = false;
}

/// Los formatos que lee (los de «Escanear» de la web): los de la ficha del producto y los de algunas cajas (ITF, Codabar,
/// Code 93). Un QR, no: en los empaques suele ser una promoción.
const _formatos = [...formatosDeProducto, BarcodeFormat.code93, BarcodeFormat.itf14, BarcodeFormat.codabar];

const _azul = Color(0xFF1D4ED8);
const _ambar = Color(0xFFB45309);
const _rojo = Color(0xFFB91C1C);
const _verdeLeido = Color(0xFF4ADE80);

class ReconocerPantalla extends StatefulWidget {
  const ReconocerPantalla({super.key, required this.e, this.local, this.miId = 0, this.modoInicial = 'producto'});

  /// La pantalla de contar: el conteo, la tienda, sus líneas y su búsqueda (`window.ConteoContar` de la web).
  final ConteoContarEstado e;
  final AlmacenLocal? local;
  final int miId;
  final String modoInicial;

  @override
  State<ReconocerPantalla> createState() => _ReconocerPantallaState();
}

class _ReconocerPantallaState extends State<ReconocerPantalla> with WidgetsBindingObserver {
  late String _modo = widget.modoInicial == 'codigo' ? 'codigo' : 'producto';
  late final MotorDeHuellas _motor = motorDeHuellas(widget.e.api);

  // La cámara del modo producto.
  CameraController? _c;
  bool _abriendo = false;
  bool _vistaLista = false;
  bool _linterna = false;
  bool _tomando = false;
  bool _flash = false;
  ({String titulo, String texto, bool reintentar})? _falla;

  // El lector del modo código.
  MobileScannerController? _lector;
  String _ultCodigo = '';
  DateTime _ultVisto = DateTime(2000);
  bool _buscandoCodigo = false;
  bool _leido = false;

  // Las huellas de la tienda.
  String _datos = 'nada';
  String _datosError = '';
  List<ProductoReconocible> _lista = const [];
  bool _sinRed = false;
  int _datosVez = 0;

  // Lo que dice la carta.
  _Carta? _carta;
  String _codigo = '';
  String _msg = '';
  bool _poco = false;
  List<Map<String, dynamic>> _opciones = const [];
  List<_Candidato> _cands = const [];
  Uint8List? _tuya;
  String _motorError = '';

  /// Sube con cada foto, cada código y cada cambio de modo: lo que llega de una vez anterior no pisa lo de ahora.
  int _vez = 0;

  /// El recuadro, en la caja de la vista: lo que se mira al tomar la foto.
  Rect _guia = Rect.zero;
  Size _caja = Size.zero;

  ConteoContarEstado get e => widget.e;

  String get _tienda => e.nombreTienda;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _motor.addListener(_alCambiarMotor);
    unawaited(_prepararDatos());
    if (_modo == 'producto') {
      _prepararMotor();
      unawaited(_abrirCamara());
    } else {
      _abrirLector();
    }
  }

  @override
  void dispose() {
    _vez++;
    WidgetsBinding.instance.removeObserver(this);
    _motor.removeListener(_alCambiarMotor);
    final c = _c;
    _c = null;
    if (c != null) unawaited(c.dispose());
    final l = _lector;
    _lector = null;
    if (l != null) unawaited(l.dispose());
    super.dispose();
  }

  /// Al salir de la app la cámara se suelta, y al volver se abre otra vez (lo que pide Android).
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (_deMentira) return;
    if (estado == AppLifecycleState.inactive || estado == AppLifecycleState.paused) {
      if (_c != null) unawaited(_soltarCamara());
      unawaited(_lector?.stop());
    } else if (estado == AppLifecycleState.resumed) {
      if (_modo == 'producto' && _c == null && !_abriendo && _carta != _Carta.camara) unawaited(_abrirCamara(congelada: _carta != null));
      if (_modo == 'codigo') unawaited(_lector?.start());
    }
  }

  void _alCambiarMotor() {
    if (!mounted) return;
    if (_motor.estado == 'error' && _modo == 'producto' && _carta == null) {
      _motorError = _motor.error;
      _mostrar(_Carta.motor);
      return;
    }
    setState(() {});
  }

  // ── La cámara y el lector ───────────────────────────────────────

  Future<void> _abrirCamara({bool congelada = false}) async {
    if (_deMentira) {
      setState(() => _vistaLista = true);
      return;
    }
    if (_c != null || _abriendo) return;
    _abriendo = true;
    setState(() => _falla = null);
    try {
      final camaras = await availableCameras();
      if (camaras.isEmpty) {
        _fallaCamara('SinCamara');
        return;
      }
      final d = camaras.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => camaras.first);
      // 1080p: el mismo tamaño de la vista y de la foto, así el recuadro de la pantalla es el de la foto.
      final c = CameraController(d, ResolutionPreset.veryHigh, enableAudio: false, imageFormatGroup: ImageFormatGroup.jpeg);
      try {
        await c.initialize();
      } catch (_) {
        await c.dispose();
        rethrow;
      }
      try {
        await c.setFlashMode(FlashMode.off);
      } on CameraException {
        // Sin flash: se queda en lo que tenga.
      }
      if (!mounted || _modo != 'producto') {
        await c.dispose();
        return;
      }
      if (congelada) {
        try {
          await c.pausePreview();
        } on CameraException {
          // Pausarla solo deja quieta la foto que se mira.
        }
      }
      setState(() {
        _c = c;
        _vistaLista = true;
        _linterna = false;
      });
    } on CameraException catch (x) {
      _fallaCamara(x.code);
    } catch (_) {
      _fallaCamara('');
    } finally {
      _abriendo = false;
    }
  }

  void _fallaCamara(String codigo) {
    if (!mounted) return;
    final ({String titulo, String texto, bool reintentar}) f;
    if (codigo == 'SinCamara') {
      f = (titulo: 'Este teléfono no tiene una cámara disponible', texto: 'Busca el producto por el nombre.', reintentar: false);
    } else if (codigo.startsWith('CameraAccess')) {
      f = (
        titulo: 'La app no tiene permiso para usar la cámara',
        texto: 'Dáselo en Ajustes › Aplicaciones › GHM Chat › Permisos › Cámara, y toca «Reintentar».',
        reintentar: true,
      );
    } else {
      f = (titulo: 'No se pudo abrir la cámara aquí', texto: 'Si otra app la está usando, ciérrala y toca «Reintentar».', reintentar: true);
    }
    _falla = f;
    _vistaLista = false;
    _mostrar(_Carta.camara);
  }

  /// Suelta la cámara del modo producto, como la cámara de la app: la vista deja de usarla en el mismo cuadro.
  Future<void> _soltarCamara() async {
    final c = _c;
    if (c == null) return;
    _c = null;
    _vistaLista = false;
    if (mounted) setState(() {});
    try {
      await c.dispose();
    } catch (_) {}
  }

  void _abrirLector() {
    final prueba = escanerDeReconocerDePrueba;
    if (prueba != null) {
      prueba(_alLeerCodigo);
      return;
    }
    if (_deMentira) return;
    _lector ??= MobileScannerController(formats: _formatos, detectionSpeed: DetectionSpeed.normal, detectionTimeoutMs: 250);
    if (mounted) setState(() {});
  }

  /// Suelta el lector cuando su vista ya salió de la pantalla (la vista no lo suelta sola: es nuestro), antes de abrir la
  /// cámara del otro modo, que no puede abrirse mientras el lector la tenga.
  Future<void> _soltarLector() async {
    final l = _lector;
    if (l == null) return;
    _lector = null;
    if (!mounted) {
      await l.dispose();
      return;
    }
    setState(() {});
    final hecho = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await l.dispose();
      } catch (_) {}
      if (!hecho.isCompleted) hecho.complete();
    });
    WidgetsBinding.instance.scheduleFrame();
    await hecho.future;
  }

  Future<void> _cambiarLinterna() async {
    try {
      if (_modo == 'codigo') {
        await _lector?.toggleTorch();
      } else {
        await _c?.setFlashMode(_linterna ? FlashMode.off : FlashMode.torch);
      }
      HapticFeedback.selectionClick();
      if (mounted) setState(() => _linterna = !_linterna);
    } catch (_) {
      if (mounted) avisoCorto(context, 'Este teléfono no deja encender la linterna desde aquí.', mal: true);
    }
  }

  Future<void> _cambiarModo(String m) async {
    if (m != 'producto' && m != 'codigo') return;
    HapticFeedback.selectionClick();
    _vez++;
    setState(() {
      _modo = m;
      _carta = null;
      _cands = const [];
      _tomando = false;
      _linterna = false;
      _leido = false;
    });
    unawaited(widget.local?.guardar(_claveModo(widget.miId), m));
    if (m == 'codigo') {
      await _soltarCamara();
      if (mounted && _modo == 'codigo') _abrirLector();
      return;
    }
    await _soltarLector();
    if (!mounted || _modo != 'producto') return;
    unawaited(_abrirCamara());
    _prepararMotor();
    if (_datos == 'error') {
      unawaited(_prepararDatos(forzar: true));
    } else if (_datos == 'listo' && _lista.isEmpty) {
      _mostrar(_Carta.sinFotos);
    }
  }

  // ── El motor y las huellas de la tienda ─────────────────────────

  void _prepararMotor() {
    if (_motor.listo || _motor.estado == 'cargando') return;
    _motor.preparar().then((_) {}, onError: (Object x) {
      if (!mounted) return;
      _motorError = _motor.error.isNotEmpty ? _motor.error : '$x';
      if (_modo == 'producto' && _carta == null) _mostrar(_Carta.motor);
    });
  }

  Future<void> _prepararDatos({bool forzar = false}) async {
    final vez = ++_datosVez;
    setState(() {
      _datos = 'cargando';
      _datosError = '';
      _sinRed = false;
    });
    final h = HuellasDeTienda(api: e.api, local: widget.local, miId: widget.miId);
    if (_lista.isEmpty) {
      // Mientras llega lo nuevo, se reconoce con lo que había en el teléfono.
      final g = await h.guardadas(e.ubicacionId);
      if (mounted && vez == _datosVez && g.isNotEmpty) setState(() => _lista = g);
    }
    try {
      final d = await h.cargar(conteo: e.id, ubicacion: e.ubicacionId, forzar: forzar);
      if (!mounted || vez != _datosVez) return;
      setState(() {
        _lista = d.productos;
        _sinRed = d.sinRed;
        _datos = 'listo';
      });
      if (_modo == 'producto' && _lista.isEmpty && _carta == null) _mostrar(_Carta.sinFotos);
    } catch (x) {
      if (!mounted || vez != _datosVez) return;
      if (x is ApiError && (x.sinRed || x.status >= 500) && _lista.isNotEmpty) {
        setState(() {
          _datos = 'listo';
          _sinRed = true;
        });
        return;
      }
      setState(() {
        _datos = 'error';
        _datosError = x is ApiError ? (x.sinRed ? '${x.avisoCorto}: no se pudieron bajar.' : x.mensaje) : '$x';
      });
      if (_modo == 'producto' && _carta == null) _mostrar(_Carta.datos);
    }
  }

  bool get _listoParaFoto =>
      _vistaLista && _motor.listo && _datos == 'listo' && _lista.isNotEmpty && _carta == null && !_tomando && _modo == 'producto';

  // ── Reconocer: la toma contra las fotos de la tienda ────────────

  /// El recuadro en la imagen que se veía: la vista llena la caja («cover») y el recuadro está en la caja.
  CuadroDeToma _cuadroDeToma() {
    final caja = _caja;
    final c = _c;
    var vw = caja.width, vh = caja.height;
    final tam = c?.value.previewSize;
    if (tam != null && tam.width > 0 && tam.height > 0) {
      final vertical = caja.height >= caja.width;
      vw = vertical ? math.min(tam.width, tam.height) : math.max(tam.width, tam.height);
      vh = vertical ? math.max(tam.width, tam.height) : math.min(tam.width, tam.height);
    }
    if (caja.isEmpty || vw <= 0 || vh <= 0) return const CuadroDeToma(lado: 0.6, aspecto: 0);
    final k = math.max(caja.width / vw, caja.height / vh);
    final ancho = vw * k, alto = vh * k;
    final dx = (caja.width - ancho) / 2, dy = (caja.height - alto) / 2;
    return CuadroDeToma(
      cx: ((_guia.center.dx - dx) / ancho).clamp(0.0, 1.0),
      cy: ((_guia.center.dy - dy) / alto).clamp(0.0, 1.0),
      lado: (_guia.width / ancho).clamp(0.05, 1.0),
      aspecto: vw / vh,
    );
  }

  Future<Uint8List?> _tomarFoto() async {
    final prueba = fotoDeReconocerDePrueba;
    if (prueba != null) return prueba();
    final c = _c;
    if (c == null || !c.value.isInitialized || c.value.isTakingPicture) return null;
    final x = await c.takePicture();
    try {
      await c.pausePreview();
    } on CameraException {
      // Pausarla solo deja quieta la foto que se mira.
    }
    return x.readAsBytes();
  }

  Future<void> _disparar() async {
    if (!_listoParaFoto) return;
    if (e.etapa != EtapaContar.contando) {
      Navigator.of(context).maybePop();
      return;
    }
    HapticFeedback.lightImpact();
    final cuadro = _cuadroDeToma();
    final vez = ++_vez;
    setState(() {
      _tomando = true;
      _flash = true;
      _tuya = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _flash) setState(() => _flash = false);
    });
    Uint8List? jpeg;
    try {
      jpeg = await _tomarFoto();
    } catch (_) {
      jpeg = null;
    }
    if (!mounted || vez != _vez) return;
    if (jpeg == null) {
      setState(() => _tomando = false);
      avisoCorto(context, 'No se pudo tomar la foto. Inténtalo otra vez.', mal: true);
      return;
    }
    _mostrar(_Carta.calculando);
    try {
      final t = await _motor.huellasDeToma(jpeg, cuadro: cuadro);
      if (!mounted || vez != _vez) return;
      _tuya = t.recorte;
      final top = rankearHuellas(t.vectores, _lista);
      if (top.isEmpty || top.first.s < umbralNada) {
        HapticFeedback.heavyImpact();
        _mostrar(_Carta.nada);
        return;
      }
      HapticFeedback.mediumImpact();
      _cands = [for (final c in top) _Candidato(c.p, c.s)];
      _poco = top.first.s < umbralPoco;
      _mostrar(_Carta.candidatos);
      for (final c in _cands) {
        unawaited(_resolver(c, vez));
      }
    } catch (x) {
      if (!mounted || vez != _vez) return;
      _motorError = '$x';
      _mostrar(_Carta.motor);
    } finally {
      if (mounted && vez == _vez) setState(() => _tomando = false);
    }
  }

  /// La ficha de la variación que se cuenta (`laVariacion` de la web): la que devolvió el código, o una de sus `opciones`.
  static Map<String, dynamic>? _laVariacion(Map<String, dynamic>? prod, ProductoReconocible p) {
    if (prod == null) return null;
    if (p.variaciones.contains(aInt(prod['variation_id']))) return prod;
    for (final o in aListaDeMapas(prod['opciones'])) {
      if (p.variaciones.contains(aInt(o['variation_id']))) return o;
    }
    return null;
  }

  /// Lo que trae cada candidato para abrirlo como al escribir su código (`searchProduct` por su SKU): así tocarlo abre al
  /// momento y su fila dice cuánto dice el sistema.
  Future<void> _resolver(_Candidato c, int vez) async {
    if (c.p.sku.isEmpty) {
      setState(() {
        c.estado = 'error';
        c.error = 'Sin SKU';
      });
      return;
    }
    try {
      final prod = await e.buscarCodigo(c.p.sku);
      if (!mounted || vez != _vez) return;
      final x = _laVariacion(prod, c.p);
      setState(() {
        c.prod = x;
        c.estado = x == null ? 'error' : 'listo';
        c.error = x == null ? 'No está en esta tienda' : '';
      });
    } on ApiError catch (x) {
      if (!mounted || vez != _vez) return;
      setState(() {
        c.estado = 'error';
        c.error = x.sinRed ? 'Sin conexión' : 'No se pudo buscar';
      });
    }
    if (c.esperando) {
      c.esperando = false;
      if (c.estado == 'listo' && c.prod != null) _abrirProducto(c.prod!);
    }
  }

  void _elegir(_Candidato c) {
    if (c.estado == 'listo' && c.prod != null) {
      _abrirProducto(c.prod!);
      return;
    }
    setState(() => c.esperando = true);
    // Falló al buscarlo: otra vez (si sigue sin estar, que lo busque por el nombre).
    if (c.estado == 'error') {
      setState(() => c.estado = 'buscando');
      unawaited(_resolver(c, _vez));
    }
  }

  void _abrirProducto(Map<String, dynamic> prod) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(ElegidoAlReconocer.producto(prod));
  }

  void _buscarPorNombre() => Navigator.of(context).pop(const ElegidoAlReconocer.buscar());

  Future<void> _otraFoto() async {
    _vez++;
    setState(() {
      _cands = const [];
      _carta = null;
      _tomando = false;
    });
    final c = _c;
    if (c == null) {
      unawaited(_abrirCamara());
      return;
    }
    try {
      await c.resumePreview();
    } on CameraException {
      await _soltarCamara();
      unawaited(_abrirCamara());
    }
  }

  // ── Leer códigos ────────────────────────────────────────────────

  void _alDetectar(BarcodeCapture captura) {
    for (final b in captura.barcodes) {
      final t = (b.rawValue ?? '').trim();
      if (t.isNotEmpty) {
        _alLeerCodigo(t);
        return;
      }
    }
  }

  void _alLeerCodigo(String codigo) {
    final t = codigo.trim();
    if (!mounted || _modo != 'codigo' || t.length < 3 || _buscandoCodigo || _carta != null) return;
    final ahora = DateTime.now();
    // El mismo código seguido (sigue delante de la cámara) no se busca dos veces.
    if (t == _ultCodigo && ahora.difference(_ultVisto) < const Duration(milliseconds: 1100)) {
      _ultVisto = ahora;
      return;
    }
    _ultCodigo = t;
    _ultVisto = ahora;
    unawaited(_procesarCodigo(t));
  }

  Future<void> _procesarCodigo(String codigo) async {
    if (e.etapa != EtapaContar.contando) {
      Navigator.of(context).maybePop();
      return;
    }
    _buscandoCodigo = true;
    HapticFeedback.mediumImpact();
    final vez = ++_vez;
    _codigo = codigo;
    _leido = true;
    _mostrar(_Carta.buscando);
    try {
      final prod = await e.buscarCodigo(codigo);
      _buscandoCodigo = false;
      if (!mounted || vez != _vez) return;
      if (prod == null) {
        HapticFeedback.heavyImpact();
        _mostrar(_Carta.no);
        return;
      }
      final opciones = aListaDeMapas(prod['opciones']);
      if (opciones.length > 1) {
        _opciones = opciones;
        _mostrar(_Carta.varias);
        return;
      }
      _abrirProducto(prod);
    } on ApiError catch (x) {
      _buscandoCodigo = false;
      if (!mounted || vez != _vez) return;
      _msg = x.sinRed ? '${x.avisoCorto}: no se pudo buscar.' : x.mensaje;
      _mostrar(_Carta.error);
    }
  }

  /// «Reintentar» de la carta de la cámara: la del modo en que se está.
  Future<void> _reintentarCamara() async {
    _ocultar();
    if (_modo == 'codigo') {
      await _soltarLector();
      if (mounted && _modo == 'codigo') _abrirLector();
      return;
    }
    unawaited(_abrirCamara());
  }

  void _seguirLeyendo() {
    _vez++;
    _ultVisto = DateTime.now();
    setState(() {
      _carta = null;
      _leido = false;
    });
    if (_lector == null) _abrirLector();
  }

  // ── Las cartas ──────────────────────────────────────────────────

  void _mostrar(_Carta c) {
    if (!mounted) return;
    setState(() => _carta = c);
  }

  /// Quita la carta; si la foto se había quedado quieta (tras el disparo), la cámara vuelve a moverse.
  void _ocultar() {
    if (!mounted) return;
    setState(() {
      _carta = null;
      _leido = false;
      _tomando = false;
    });
    final c = _c;
    if (_modo == 'producto' && c != null && c.value.isInitialized && c.value.isPreviewPaused) {
      c.resumePreview().catchError((Object _) {});
    }
  }

  // ── Pintar ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(builder: (context, caja) {
          final ancho = caja.maxWidth, alto = caja.maxHeight;
          final producto = _modo == 'producto';
          // El recuadro: cuadrado para el producto (lo que mira el modelo), ancho y bajo para el código.
          final lado = math.min(math.min(ancho * 0.74, alto * 0.5), 380.0);
          final gw = producto ? lado : math.min(ancho - 56, 420.0);
          final gh = producto ? lado : gw * 0.52;
          _caja = Size(ancho, alto);
          _guia = Rect.fromCenter(center: Offset(ancho / 2, alto * 0.42), width: gw, height: gh);
          final colorGuia = _leido ? _verdeLeido : Colors.white;
          return Stack(
            fit: StackFit.expand,
            children: [
              _vista(),
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _carta == null ? 1 : 0.45,
                  duration: const Duration(milliseconds: 160),
                  child: CustomPaint(painter: _Recuadro(guia: _guia, radio: producto ? 26 : 18, color: colorGuia, laser: !producto)),
                ),
              ),
              if (_carta == null && (producto ? _vistaLista : true))
                Positioned(
                  left: 16,
                  right: 16,
                  top: _guia.bottom + 14,
                  child: IgnorePointer(
                    child: Text(
                      producto ? 'Pon el producto dentro del cuadro y toca el botón' : 'Apunta al código de barras: se lee solo',
                      key: const ValueKey('cr_msg'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        shadows: [Shadow(color: Color(0xCC000000), blurRadius: 4, offset: Offset(0, 1))],
                      ),
                    ),
                  ),
                ),
              Positioned(left: 0, right: 0, top: 0, child: _arriba()),
              Positioned(left: 0, right: 0, bottom: 0, child: _abajo(alto)),
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _flash ? 1 : 0,
                  duration: Duration(milliseconds: _flash ? 0 : 180),
                  child: const ColoredBox(color: Colors.white),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  /// La imagen de la cámara, llenando la pantalla.
  Widget _vista() {
    if (_modo == 'codigo') {
      final l = _lector;
      if (l == null) return const ColoredBox(color: Colors.black);
      return MobileScanner(
        controller: l,
        onDetect: _alDetectar,
        errorBuilder: (context, error) {
          // Sin permiso, o la cámara la tiene otra app: se dice en su carta, después de pintar.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _modo != 'codigo' || _carta == _Carta.camara) return;
            _falla = error.errorCode == MobileScannerErrorCode.permissionDenied
                ? (
                    titulo: 'La app no tiene permiso para usar la cámara',
                    texto: 'Dáselo en Ajustes › Aplicaciones › GHM Chat › Permisos › Cámara, y toca «Reintentar».',
                    reintentar: true,
                  )
                : (titulo: 'No se pudo abrir la cámara aquí', texto: 'Si otra app la está usando, ciérrala y toca «Reintentar».', reintentar: true);
            _mostrar(_Carta.camara);
          });
          return const ColoredBox(color: Colors.black);
        },
      );
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) return const ColoredBox(color: Colors.black);
    final tam = c.value.previewSize;
    if (tam == null) return Center(child: CameraPreview(c));
    return LayoutBuilder(builder: (context, caja) {
      final vertical = caja.maxHeight >= caja.maxWidth;
      final w = vertical ? math.min(tam.width, tam.height) : math.max(tam.width, tam.height);
      final h = vertical ? math.max(tam.width, tam.height) : math.min(tam.width, tam.height);
      return ClipRect(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (t) => _enfocar(t.localPosition, Size(caja.maxWidth, caja.maxHeight)),
          child: FittedBox(fit: BoxFit.cover, child: SizedBox(width: w, height: h, child: CameraPreview(c))),
        ),
      );
    });
  }

  Future<void> _enfocar(Offset p, Size caja) async {
    final c = _c;
    if (c == null || caja.isEmpty || _carta != null) return;
    final punto = Offset((p.dx / caja.width).clamp(0.0, 1.0), (p.dy / caja.height).clamp(0.0, 1.0));
    try {
      await c.setFocusPoint(punto);
      await c.setExposurePoint(punto);
    } on CameraException {
      // Hay lentes de foco fijo.
    }
  }

  Widget _arriba() {
    final conLinterna = _modo == 'codigo' ? _lector != null : (_c != null && _vistaLista);
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x9E000000), Color(0x00000000)])),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 22),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Cerrar la cámara',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
              ),
              const Expanded(
                child: Text('Reconocer', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              SizedBox(
                width: 48,
                child: conLinterna
                    ? IconButton(
                        tooltip: _linterna ? 'Apagar la linterna' : 'Encender la linterna',
                        onPressed: _cambiarLinterna,
                        icon: Icon(_linterna ? Icons.flashlight_on_rounded : Icons.flashlight_off_rounded, color: _linterna ? const Color(0xFFFCD34D) : Colors.white),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _abajo(double alto) {
    final carta = _carta;
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB8000000)])),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 28, 14, 14),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedSwitcher(
                duration: Duration(milliseconds: MediaQuery.of(context).disableAnimations ? 0 : 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (hijo, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, 0.06), end: Offset.zero).animate(a), child: hijo),
                ),
                child: carta == null
                    ? KeyedSubtree(key: ValueKey('cr_controles_$_modo'), child: _controles())
                    : KeyedSubtree(
                        key: ValueKey('cr_carta_${carta.name}'),
                        child: ConstrainedBox(constraints: BoxConstraints(maxHeight: math.min(alto * 0.66, 560)), child: _cartaDe(carta)),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// La pastilla de lo que carga, los dos modos y el disparador.
  Widget _controles() {
    final producto = _modo == 'producto';
    String pildora = '';
    double? avance;
    if (producto) {
      if (_motor.estado == 'cargando') {
        avance = _motor.avance;
        pildora = avance != null && avance > 0 && avance < 1 ? 'Preparando el reconocimiento · ${(avance * 100).round()} %' : 'Preparando el reconocimiento';
      } else if (_datos == 'cargando' && _lista.isEmpty) {
        pildora = 'Bajando las fotos de $_tienda…';
      } else if (_sinRed) {
        pildora = 'Sin conexión: reconoce con las fotos guardadas en el teléfono';
      }
    }
    final listo = _listoParaFoto;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (pildora.isNotEmpty) ...[
          _Pildora(texto: pildora, avance: avance, sinFin: !_sinRed && (avance == null || avance <= 0 || avance >= 1), sinBarra: _sinRed),
          const SizedBox(height: 12),
        ],
        _Modos(modo: _modo, alElegir: _cambiarModo),
        const SizedBox(height: 12),
        SizedBox(
          height: 84,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                key: const ValueKey('cr_buscar'),
                tooltip: 'Buscarlo por el nombre',
                onPressed: _buscarPorNombre,
                style: IconButton.styleFrom(backgroundColor: const Color(0x2EFFFFFF), minimumSize: const Size(52, 52)),
                icon: const Icon(Icons.search_rounded, color: Colors.white),
              ),
              if (producto)
                _Disparador(listo: listo, ocupado: _tomando, alTocar: _disparar)
              else
                const SizedBox(width: 78),
              const SizedBox(width: 52),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cartaDe(_Carta c) {
    final hijos = <Widget>[];
    switch (c) {
      case _Carta.calculando:
        hijos.addAll([
          _Cabecera(titulo: 'Buscando el parecido…', sub: 'Entre las fotos de $_tienda', tuya: _tuya, girando: _tuya == null),
          const SizedBox(height: 10),
          for (var i = 0; i < 3; i++) const _Hueso(),
        ]);
      case _Carta.candidatos:
        hijos.addAll([
          _Cabecera(titulo: '¿Cuál es?', sub: 'Toca el que estás contando', tuya: _tuya),
          if (_poco) const _Nota(texto: 'Se parecen poco: mira bien la etiqueta antes de elegir.', color: _ambar),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [for (final x in _cands) _FilaCandidato(c: x, linea: _lineaDe(x.p.variaciones), cabeceras: e.api.cabeceras, alTocar: () => _elegir(x))],
            ),
          ),
          _Pie(botones: [
            _Boton(texto: 'Otra foto', alTocar: _otraFoto),
            _Boton(texto: 'No es ninguno', alTocar: _buscarPorNombre),
          ]),
        ]);
      case _Carta.nada:
        hijos.addAll([
          _Cabecera(titulo: 'No lo reconozco', sub: 'Escanea el código o búscalo', tuya: _tuya),
          const _Texto('Acércalo para que la etiqueta quede de frente y dentro del cuadro, con buena luz, y toma otra foto.'),
          _Pie(botones: [
            _Boton(texto: 'Otra foto', alTocar: _otraFoto, principal: true),
            _Boton(texto: 'Escanear el código', alTocar: () => _cambiarModo('codigo')),
            _Boton(texto: 'Buscarlo por el nombre', alTocar: _buscarPorNombre, ancho: true),
          ]),
        ]);
      case _Carta.sinFotos:
        hijos.addAll([
          _Cabecera(titulo: 'Todavía no hay fotos para reconocer', sub: _tienda),
          const _Texto('Ningún producto de esta tienda tiene sus 3 fotos de reconocimiento. Se toman en «Códigos de barras». Mientras, escanea el código o búscalo.'),
          _Pie(botones: [
            _Boton(texto: 'Escanear el código', alTocar: () => _cambiarModo('codigo'), principal: true),
            _Boton(texto: 'Buscarlo', alTocar: _buscarPorNombre),
          ]),
        ]);
      case _Carta.motor:
        hijos.addAll([
          const _Cabecera(titulo: 'No se pudo preparar el reconocimiento'),
          _Texto(_motorError),
          _Pie(botones: [
            _Boton(
                texto: 'Reintentar',
                alTocar: () {
                  _ocultar();
                  _prepararMotor();
                }),
            _Boton(texto: 'Escanear el código', alTocar: () => _cambiarModo('codigo')),
          ]),
        ]);
      case _Carta.datos:
        hijos.addAll([
          const _Cabecera(titulo: 'No se pudieron bajar las fotos de la tienda'),
          _Texto(_datosError),
          _Pie(botones: [
            _Boton(
                texto: 'Reintentar',
                alTocar: () {
                  _ocultar();
                  unawaited(_prepararDatos(forzar: true));
                }),
            _Boton(texto: 'Escanear el código', alTocar: () => _cambiarModo('codigo')),
          ]),
        ]);
      case _Carta.camara:
        final f = _falla ?? (titulo: 'No se pudo abrir la cámara aquí', texto: '', reintentar: true);
        hijos.addAll([
          _Cabecera(titulo: f.titulo),
          if (f.texto.isNotEmpty) _Texto(f.texto),
          _Pie(botones: [
            _Boton(texto: 'Buscarlo por el nombre', alTocar: _buscarPorNombre, principal: true),
            if (f.reintentar) _Boton(texto: 'Reintentar', alTocar: _reintentarCamara),
          ]),
        ]);
      case _Carta.buscando:
        hijos.add(_Cabecera(titulo: 'Buscando el producto…', sub: 'Código $_codigo', girando: true));
      case _Carta.no:
        hijos.addAll([
          const _Sello(texto: 'No está en esta tienda', color: _rojo),
          _Cabecera(titulo: 'Ningún producto de $_tienda tiene ese código', sub: 'Código $_codigo'),
          _Pie(botones: [
            _Boton(texto: 'Buscarlo por el nombre', alTocar: _buscarPorNombre),
            _Boton(texto: 'Seguir escaneando', alTocar: _seguirLeyendo),
          ]),
        ]);
      case _Carta.varias:
        hijos.addAll([
          _Sello(texto: 'Este código tiene ${_opciones.length} presentaciones', color: _ambar),
          _Cabecera(titulo: '¿Cuál estás contando?', sub: 'Código $_codigo'),
          const SizedBox(height: 10),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [for (final o in _opciones) _FilaOpcion(o: o, linea: e.lineaDe(aInt(o['variation_id'])), alTocar: () => _abrirProducto(o))],
            ),
          ),
          _Pie(botones: [_Boton(texto: 'Seguir escaneando', alTocar: _seguirLeyendo)]),
        ]);
      case _Carta.error:
        hijos.addAll([
          const _Sello(texto: 'No se pudo buscar', color: _rojo),
          _Cabecera(titulo: _msg, sub: 'Código $_codigo'),
          _Pie(botones: [
            _Boton(texto: 'Reintentar', alTocar: () => unawaited(_procesarCodigo(_codigo))),
            _Boton(texto: 'Seguir escaneando', alTocar: _seguirLeyendo),
          ]),
        ]);
    }
    return Container(
      key: const ValueKey('cr_carta'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 10))],
      ),
      child: Semantics(
        liveRegion: true,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
      ),
    );
  }

  /// La línea del conteo de alguna de sus variaciones, si ya se contó.
  LineaConteo? _lineaDe(List<int> variaciones) {
    for (final v in variaciones) {
      final l = e.lineaDe(v);
      if (l != null) return l;
    }
    return null;
  }
}

// ── Las piezas ───────────────────────────────────────────────────────

/// El recuadro: lo de fuera oscurecido y el borde blanco (verde al leer un código); el del código, con su raya que «lee».
class _Recuadro extends CustomPainter {
  _Recuadro({required this.guia, required this.radio, required this.color, required this.laser});

  final Rect guia;
  final double radio;
  final Color color;
  final bool laser;

  @override
  void paint(Canvas canvas, Size size) {
    if (guia.isEmpty) return;
    final hueco = RRect.fromRectAndRadius(guia, Radius.circular(radio));
    final fuera = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(hueco)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(fuera, Paint()..color = const Color(0x59000000));
    canvas.drawRRect(
      hueco,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    if (laser) {
      canvas.drawLine(
        Offset(guia.left + 18, guia.center.dy),
        Offset(guia.right - 18, guia.center.dy),
        Paint()
          ..color = const Color(0xCCEF4444)
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_Recuadro old) => old.guia != guia || old.radio != radio || old.color != color || old.laser != laser;
}

/// «Producto» y «Código de barras»: el elegido, en blanco.
class _Modos extends StatelessWidget {
  const _Modos({required this.modo, required this.alElegir});

  final String modo;
  final ValueChanged<String> alElegir;

  @override
  Widget build(BuildContext context) {
    Widget uno(String clave, String texto) {
      final on = modo == clave;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: ValueKey('cr_modo_$clave'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => alElegir(clave),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  texto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: on ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: const Color(0x29FFFFFF), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [uno('producto', 'Producto'), const SizedBox(width: 2), uno('codigo', 'Código de barras')]),
    );
  }
}

/// El disparador, como el de la cámara de la app: blanco y redondo; apagado mientras no se puede reconocer.
class _Disparador extends StatelessWidget {
  const _Disparador({required this.listo, required this.ocupado, required this.alTocar});

  final bool listo;
  final bool ocupado;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: listo,
      label: 'Reconocer el producto',
      child: GestureDetector(
        key: const ValueKey('cr_disparo'),
        onTap: listo ? alTocar : null,
        child: Container(
          width: 78,
          height: 78,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: listo ? Colors.white : Colors.white38, width: 4)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            decoration: BoxDecoration(shape: BoxShape.circle, color: !listo ? Colors.white24 : (ocupado ? Colors.white54 : Colors.white)),
          ),
        ),
      ),
    );
  }
}

/// Lo que se está preparando, con su barra (o la que corre, si no se sabe cuánto falta).
class _Pildora extends StatelessWidget {
  const _Pildora({required this.texto, required this.avance, required this.sinFin, required this.sinBarra});

  final String texto;
  final double? avance;
  final bool sinFin;
  final bool sinBarra;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(
          key: const ValueKey('cr_pildora'),
          color: const Color(0xBD0F172A),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 7),
                child: Text(texto,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
              ),
              if (!sinBarra)
                SizedBox(
                  height: 2,
                  width: 160,
                  child: sinFin
                      ? const LinearProgressIndicator(minHeight: 2, backgroundColor: Colors.transparent, color: Color(0xFF93C5FD))
                      : LinearProgressIndicator(value: avance, minHeight: 2, backgroundColor: Colors.transparent, color: const Color(0xFF93C5FD)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La cabecera de una carta: la foto que se tomó (o el giro mientras se busca), el título y lo de debajo.
class _Cabecera extends StatelessWidget {
  const _Cabecera({required this.titulo, this.sub = '', this.tuya, this.girando = false});

  final String titulo;
  final String sub;
  final Uint8List? tuya;
  final bool girando;

  @override
  Widget build(BuildContext context) {
    final foto = tuya;
    return Row(
      children: [
        if (foto != null) ...[
          Semantics(
            label: 'Tu foto',
            image: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(foto, width: 52, height: 52, fit: BoxFit.cover, gaplessPlayback: true),
            ),
          ),
          const SizedBox(width: 12),
        ] else if (girando) ...[
          const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, height: 1.2, color: pal.tinta)),
              if (sub.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(sub, style: TextStyle(fontSize: 13, color: pal.gris)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Texto extends StatelessWidget {
  const _Texto(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    if (texto.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(texto, style: TextStyle(fontSize: 14, color: pal.tinta2, height: 1.45)),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota({required this.texto, required this.color});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      decoration: BoxDecoration(
        color: pal.claro(color.withValues(alpha: 0.10)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(color.withValues(alpha: 0.35))),
      ),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(color), height: 1.35)),
    );
  }
}

class _Sello extends StatelessWidget {
  const _Sello({required this.texto, required this.color});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: pal.claro(color.withValues(alpha: 0.12)), borderRadius: BorderRadius.circular(999)),
        child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(color))),
      ),
    );
  }
}

/// Un hueco del tamaño de una fila mientras se busca el parecido.
class _Hueso extends StatelessWidget {
  const _Hueso();

  @override
  Widget build(BuildContext context) => Container(
        height: 64,
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(12)),
      );
}

/// La foto de frente del producto (la miniatura del servidor) o el hueco de la caja.
class _Foto extends StatelessWidget {
  const _Foto(this.ruta, {this.cabeceras});

  final String ruta;
  final Map<String, String>? cabeceras;

  @override
  Widget build(BuildContext context) {
    final hueco = Container(
      width: 48,
      height: 48,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFF1F5F9)),
      child: Icon(Icons.inventory_2_outlined, size: 21, color: pal.gris2),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 48,
        height: 48,
        child: ruta.isEmpty ? hueco : ColoredBox(color: Colors.white, child: FotoDeRed(urlDelSitio(ruta), alto: 48, ancho: 48, cabeceras: cabeceras, respaldo: hueco)),
      ),
    );
  }
}

/// Un candidato (`filaCandidato` de la web): su foto, su nombre, su SKU y su marca, y lo ya contado o lo que dice el sistema.
class _FilaCandidato extends StatelessWidget {
  const _FilaCandidato({required this.c, required this.linea, required this.alTocar, this.cabeceras});

  final _Candidato c;
  final LineaConteo? linea;
  final VoidCallback alTocar;
  final Map<String, String>? cabeceras;

  @override
  Widget build(BuildContext context) {
    final p = c.p;
    final meta = [if (p.sku.isNotEmpty) 'SKU ${p.sku}', if (p.marca.isNotEmpty) p.marca].join(' · ');
    final l = linea;
    final Widget numero;
    if (l != null) {
      numero = _Numero(et: 'Contado', valor: cantConteo(l.contado));
    } else if (c.estado == 'listo' && c.prod != null) {
      numero = _Numero(et: 'Sistema', valor: cantConteo(aNum(c.prod!['qty_available'])));
    } else if (c.estado == 'error') {
      numero = Text(c.error, textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo)));
    } else {
      numero = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('Sistema', style: TextStyle(fontSize: 11, color: pal.gris)),
          const SizedBox(height: 3),
          Container(width: 26, height: 14, decoration: BoxDecoration(color: pal.claro(const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(6))),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        label: '${p.nombre}${meta.isEmpty ? '' : ', $meta'}',
        child: Opacity(
          opacity: c.esperando && c.estado == 'buscando' ? 0.6 : 1,
          child: Material(
            color: pal.claro(const Color(0xFFF8FAFC)),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: ValueKey('cr_cand_${p.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: alTocar,
              child: Container(
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.fromLTRB(8, 8, 10, 8),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                child: Row(
                  children: [
                    _Foto(p.foto, cabeceras: cabeceras),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ExcludeSemantics(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta)),
                            if (meta.isNotEmpty) Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 96), child: numero),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Numero extends StatelessWidget {
  const _Numero({required this.et, required this.valor});

  final String et;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(et, style: TextStyle(fontSize: 11, color: pal.gris)),
        Text(valor, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// Una presentación del código (`opcion` de la web): nombre, SKU, unidad y marca, y lo contado o lo del sistema.
class _FilaOpcion extends StatelessWidget {
  const _FilaOpcion({required this.o, required this.linea, required this.alTocar});

  final Map<String, dynamic> o;
  final LineaConteo? linea;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final meta = [txt(o, 'sku'), txt(o, 'unit'), txt(o, 'marca')].where((s) => s.isNotEmpty).join(' · ');
    final l = linea;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: pal.claro(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: ValueKey('cr_opcion_${aInt(o['variation_id'])}'),
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(o, 'name'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                      if (meta.isNotEmpty) Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _Numero(et: l != null ? 'Contado' : 'Sistema', valor: cantConteo(l != null ? l.contado : aNum(o['qty_available']))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Boton {
  const _Boton({required this.texto, required this.alTocar, this.principal = false, this.ancho = false});

  final String texto;
  final VoidCallback alTocar;
  final bool principal;
  final bool ancho;
}

/// Los botones de una carta, de dos en dos; el «ancho», solo en su fila.
class _Pie extends StatelessWidget {
  const _Pie({required this.botones});

  final List<_Boton> botones;

  @override
  Widget build(BuildContext context) {
    Widget boton(_Boton b) {
      const estilo = Size(0, 48);
      final hijo = Text(b.texto, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.2));
      return b.principal
          ? FilledButton(onPressed: b.alTocar, style: FilledButton.styleFrom(backgroundColor: _azul, foregroundColor: Colors.white, minimumSize: estilo), child: hijo)
          : OutlinedButton(onPressed: b.alTocar, style: OutlinedButton.styleFrom(minimumSize: estilo, foregroundColor: pal.tinta), child: hijo);
    }

    final filas = <Widget>[];
    final pares = botones.where((b) => !b.ancho).toList();
    for (var i = 0; i < pares.length; i += 2) {
      filas.add(Row(
        children: [
          Expanded(child: boton(pares[i])),
          if (i + 1 < pares.length) ...[const SizedBox(width: 8), Expanded(child: boton(pares[i + 1]))],
        ],
      ));
    }
    for (final b in botones.where((b) => b.ancho)) {
      filas.add(SizedBox(width: double.infinity, child: boton(b)));
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < filas.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            filas[i],
          ],
        ],
      ),
    );
  }
}
