import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/util.dart';

/// face-api y sus tres modelos en el servidor, como los manda `AsistenciaTerminalController::config` (`motor`). Lo usa
/// quien autoriza una devolución en almacén (9 nov 2026), que no tiene por qué poder tomar asistencia: sin esa
/// configuración del servidor, la de aquí. Si el servidor cambia la versión o la carpeta, cambia aquí también. Con la
/// misma versión, los archivos se bajan una sola vez para los dos (`faceapi/<versión>`).
const motorFaceApiDelSistema = <String, dynamic>{
  'version': '1.7.15',
  'script': '$servidor/assets/faceapi/face-api.min.js',
  'modelos': '$servidor/assets/faceapi/models',
  'archivos': [
    'tiny_face_detector_model-weights_manifest.json',
    'tiny_face_detector_model.bin',
    'face_landmark_68_model-weights_manifest.json',
    'face_landmark_68_model.bin',
    'face_recognition_model-weights_manifest.json',
    'face_recognition_model.bin',
  ],
};

/// Una foto que tomó el motor con un rostro: su descriptor (de la foto tal cual, como se enroló el padrón) y la foto
/// en JPEG.
typedef CapturaDeRostro = void Function(List<List<double>> descriptores, Uint8List foto);

/// Lo que el terminal necesita del reconocimiento. Las pruebas ponen uno falso.
///
/// Desde la 0.7.6 la cámara vive DENTRO de la pantalla (`vista`), como el terminal web: el motor busca la cara en
/// vivo, dice qué está pasando ([fase], [aviso]) y, cuando la cara se queda quieta, toma la foto solo y la entrega
/// por [alCapturar]. Si la cámara no arranca, queda [analizar] con una foto de la cámara del teléfono.
abstract class MotorDeRostros extends ChangeNotifier {
  bool get listo;
  String? get error;

  /// Lo bajado de face-api y sus modelos la primera vez (0 a 1).
  double get progreso;

  /// Qué está haciendo la cámara: `preparando`, `buscando`, `lejos`, `detectado`, `analizando`, `pausa` o
  /// `sin_camara` (no arrancó: queda la foto de la cámara del teléfono).
  String get fase;

  /// Lo que se le dice a la persona («Acércate un poco a la cámara»…). Mientras se prepara, en qué paso va.
  String get aviso;

  /// Con qué calcula: `wasm` (WebAssembly, lo normal) o `cpu` (el procesador sin WebAssembly, el más lento). Vacío
  /// hasta que arranca. (Las pruebas pueden decir otro.)
  String get calculo;

  /// Cuánto lleva la preparación (0 a 1), para la barra; null cuando ya está lista.
  double? get avance;

  /// Lo que el motor sabe del teléfono y de lo que tardó cada paso (para «Detalles técnicos»). Vacío si no hay.
  Map<String, dynamic> get diagnostico => const {};

  /// Cada foto con rostro que toma el motor. Al tomarla se pausa: el terminal lo reanuda al terminar.
  CapturaDeRostro? alCapturar;

  /// Que estén los archivos (los baja si faltan, con señal), que arranque el motor y que se abra la cámara.
  Future<void> preparar(Map<String, dynamic> motor);

  Future<void> pausar();
  Future<void> reanudar();

  /// Tomar la foto ya, sin esperar a que la cara se quede quieta.
  Future<void> tomarAhora();

  /// Cambiar entre la cámara de delante y la de atrás.
  Future<void> voltear();

  /// Apagar la cámara (la app se va al fondo) y volver a encenderla.
  Future<void> apagarCamara();
  Future<void> encenderCamara();

  /// Los descriptores del rostro de una foto (la de la cámara del teléfono, si la de la pantalla no arrancó).
  Future<List<List<double>>> analizar(Uint8List jpeg);

  /// El mismo rostro de la última foto, en espejo: lo pide el terminal cuando la primera orientación no reconoció
  /// a nadie (el padrón mezcla enrolamientos). Vacío si no hay foto o el motor no lo da.
  Future<List<List<double>>> otraOrientacion() async => const [];

  Widget vista();
}

/// El reconocimiento en el teléfono: el MISMO face-api del terminal web (`@vladmandic/face-api` 1.7.15) con sus tres
/// modelos, en un WebView. Tiene que ser el mismo: el padrón son descriptores de face-api, y otro motor daría otros
/// números que no casarían con nadie.
///
/// - **El entorno de face-api va COMPLETO en `monkeyPatch`** (0.8.5, 26 oct 2026). Con solo `{ fetch }`, face-api
///   crea sus lienzos con `new HTMLCanvasElement()`, que el navegador prohíbe («Illegal constructor»), y como sus
///   tareas (`detectSingleFace…`) tienen un `then` que no atiende los errores, el análisis se quedaba esperando para
///   siempre: esa era la causa de «se quedó en analizar» de la 0.7.3 a la 0.8.3, no la tarjeta gráfica. Por eso cada
///   tarea de face-api se espera con `.run()`: un error se dice en vez de colgar.
/// - **WebAssembly y lienzos de procesador, nunca la tarjeta gráfica**: los lienzos llevan `willReadFrequently` desde
///   el primer `getContext`, porque dentro del WebView de una app leer un lienzo acelerado espera a la GPU. Lo que
///   mide (la prueba de velocidad al arrancar y cada análisis) queda en [diagnostico].
/// - **La receta del registro del padrón**: la foto es un lienzo al tamaño de la cámara y face-api la analiza a 512
///   primero, como `biometria/registrar`; sobre el mismo cuadro, el descriptor sale IGUAL al del registro (con
///   tensores, la 0.8.4, se movía 0,075 de mediana). Con la cara muy cerca, 512 no la ve (la foto del usuario: 0,82
///   a 224 y 0,12 a 512): entonces, el tamaño donde se ve más clara.
/// - **La orientación de la foto**: el padrón se enroló con la cámara TAL CUAL (`biometria/registrar` analiza el
///   `<video>` sin voltear), así que el descriptor es el de la foto sin espejo; el del espejo se calcula solo si el
///   terminal lo pide ([otraOrientacion]), con el mismo recorte de dlib que usa face-api.
/// - **La foto de la cámara del teléfono** la decodifica Flutter ([rgbDeFoto]) y a la página van solo sus números.
/// - **La página tiene una dirección https inventada** ([_origen]): la cámara (`getUserMedia`) solo existe en una
///   página segura. Nada se pide a esa dirección: todo lo del motor pasa por el puente.
/// - **El puente** (`Motor` → `__parte`/`__fin`): los archivos se bajan del servidor una vez (unos 8 MB, solo en los
///   teléfonos que toman asistencia) y el WebView los pide al teléfono. Sustituye el `fetch` de la VENTANA, no solo
///   el de face-api: los pesos (`.bin`) los pide TensorFlow con el de la ventana («Failed to parse URL», 0.7.3).
/// - **El permiso de la cámara** lo pide Android (`ghm.chat/camara`) y la página lo recibe (`onPermissionRequest`).
class MotorFaceApi extends MotorDeRostros {
  MotorFaceApi(this.api);

  final Api api;

  static const _origen = 'https://terminal.ghm.local/';
  static const _canalCamara = MethodChannel('ghm.chat/camara');

  WebViewController? _web;
  Directory? _dir;
  Completer<void>? _arranque;
  final _pendientes = <int, Completer<List<List<double>>>>{};
  int _n = 0;
  bool _listo = false;
  String? _error;
  double _progreso = 0;
  String _fase = 'preparando';
  String _aviso = 'Preparando el reconocimiento…';
  String _calculo = '';
  double? _avance = 0;
  bool _frontal = true;
  Map<String, dynamic> _diag = const {};

  /// La última foto con rostro que leyó la página (su número allá), para pedir su espejo.
  int _ultimaCaptura = 0;

  @override
  bool get listo => _listo;
  @override
  String? get error => _error;
  @override
  double get progreso => _progreso;
  @override
  String get fase => _fase;
  @override
  String get aviso => _aviso;
  @override
  String get calculo => _calculo;
  @override
  double? get avance => _listo ? null : _avance;
  @override
  Map<String, dynamic> get diagnostico => _diag;

  @override
  Widget vista() {
    final w = _web;
    if (w == null) return const SizedBox.shrink();
    final p = w.platform;
    if (p is AndroidWebViewController) {
      // Composición híbrida: una vista Android de verdad (la cámara se ve con su fluidez de siempre).
      return WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(controller: p, displayWithHybridComposition: true),
      );
    }
    return WebViewWidget(controller: w);
  }

  @override
  Future<void> preparar(Map<String, dynamic> motor) async {
    if (_listo) return;
    _error = null;
    try {
      await _bajarArchivos(motor);
      _fase = 'preparando';
      _aviso = 'Preparando el reconocimiento…';
      final w = WebViewController(onPermissionRequest: (pedido) => pedido.grant());
      _web = w;
      notifyListeners(); // la vista entra en la pantalla
      final cargada = Completer<void>();
      await w.setJavaScriptMode(JavaScriptMode.unrestricted);
      await w.setBackgroundColor(const Color(0xFF0B1220));
      final android = w.platform;
      if (android is AndroidWebViewController) {
        // El video de la cámara arranca solo, sin que haya que tocarlo.
        await android.setMediaPlaybackRequiresUserGesture(false);
      }
      await w.addJavaScriptChannel('Motor', onMessageReceived: (m) => _alMensaje(m.message));
      await w.setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!cargada.isCompleted) cargada.complete();
      }));
      _estado('preparando', 'Preparando: la página del reconocimiento…');
      await w.loadHtmlString(_pagina, baseUrl: _origen);
      await cargada.future.timeout(const Duration(seconds: 20), onTimeout: () => throw 'no cargó la página del reconocimiento');
      _estado('preparando', 'Preparando: face-api…');
      await w.runJavaScript(await File('${_dir!.path}/face-api.min.js').readAsString());
      _arranque = Completer<void>();
      await w.runJavaScript('__arrancar()');
      // Cada paso de la página tiene su propio límite y dice dónde se quedó; esto es solo por si la página muere.
      await _arranque!.future.timeout(const Duration(minutes: 5));
      _listo = true;
      await encenderCamara();
    } on ApiError catch (e) {
      _error = e.sinRed
          ? 'Para reconocer rostros sin señal, abre «Tomar asistencia» una vez con internet: hay que bajar el reconocimiento.'
          : e.mensaje;
      rethrow;
    } on TimeoutException {
      _error = 'El reconocimiento tardó demasiado en arrancar. Toca «Reintentar».';
      throw _error!;
    } catch (e) {
      _error = 'No arrancó el reconocimiento: $e';
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> _bajarArchivos(Map<String, dynamic> motor) async {
    final version = aTexto(motor['version']).isEmpty ? 'actual' : aTexto(motor['version']);
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/faceapi/$version');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    final archivos = <(String nombre, String url)>[
      ('face-api.min.js', aTexto(motor['script'])),
      for (final a in (motor['archivos'] is List ? motor['archivos'] as List : const [])) (aTexto(a), '${aTexto(motor['modelos'])}/${aTexto(a)}'),
    ];
    var hechos = 0;
    for (final (nombre, url) in archivos) {
      final f = File('${dir.path}/$nombre');
      if (!await f.exists() || await f.length() == 0) {
        if (url.isEmpty || url.startsWith('/')) throw ApiError(0, 'Falta la dirección de $nombre.', 'red');
        await api.descargar(url, f);
      }
      hechos++;
      _progreso = hechos / archivos.length;
      notifyListeners();
    }
  }

  void _estado(String fase, String aviso) {
    if (fase == _fase && aviso == _aviso) return;
    _fase = fase;
    _aviso = aviso;
    notifyListeners();
  }

  void _alMensaje(String texto) {
    final m = aMapa(_decodificar(texto));
    switch (aTexto(m['tipo'])) {
      case 'archivo':
        unawaited(_servir(aInt(m['id']), aTexto(m['url'])));
      case 'listo':
        _calculo = aTexto(m['backend']);
        if (!(_arranque?.isCompleted ?? true)) _arranque!.complete();
      case 'error':
        if (!(_arranque?.isCompleted ?? true)) _arranque!.completeError(aTexto(m['error']));
      case 'estado':
        if (aInt(m['pasos']) > 0 && aInt(m['paso']) > 0) _avance = aInt(m['paso']) / aInt(m['pasos']);
        _estado(aTexto(m['fase']), aTexto(m['aviso']));
      case 'motor':
        // La tarjeta gráfica no respondió y la página siguió con otro motor.
        _calculo = aTexto(m['backend']);
        notifyListeners();
      case 'diagnostico':
        _diag = aMapa(m['datos']);
        notifyListeners();
      case 'captura':
        _ultimaCaptura = aInt(m['id']);
        final foto = _bytes(aTexto(m['foto']));
        final d = _descriptores(m['descriptores']);
        if (foto != null && d.isNotEmpty) {
          _estado('pausa', 'Rostro capturado');
          alCapturar?.call(d, foto);
        } else {
          unawaited(reanudar());
        }
      case 'rostro':
        if (aInt(m['captura']) > 0) _ultimaCaptura = aInt(m['captura']);
        final c = _pendientes.remove(aInt(m['id']));
        if (c == null) return;
        if (aTexto(m['error']).isNotEmpty) {
          c.completeError(aTexto(m['error']));
          return;
        }
        c.complete(_descriptores(m['descriptores']));
    }
  }

  static List<List<double>> _descriptores(Object? lista) => [
        for (final d in (lista is List ? lista : const []))
          if (d is List && d.length == 128) [for (final x in d) aNum(x)],
      ];

  static Uint8List? _bytes(String b64) {
    try {
      return b64.isEmpty ? null : base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  static Object? _decodificar(String t) {
    try {
      return jsonDecode(t);
    } catch (_) {
      return null;
    }
  }

  /// Un archivo que pidió face-api, en trozos de base64 (un `runJavaScript` enorme se atraganta).
  Future<void> _servir(int id, String url) async {
    final w = _web;
    if (w == null) return;
    final nombre = url.split('?').first.split('/').last;
    final Uint8List datos;
    if (nombre.endsWith('.wasm')) {
      // El motor WebAssembly va dentro de la app (`assets/wasm`): no hace falta bajarlo.
      try {
        final b = await rootBundle.load('assets/wasm/$nombre');
        datos = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
      } catch (_) {
        await w.runJavaScript("__falla($id,'no está $nombre')");
        return;
      }
    } else {
      final f = File('${_dir?.path}/$nombre');
      if (!await f.exists()) {
        await w.runJavaScript("__falla($id,'no está $nombre')");
        return;
      }
      datos = await f.readAsBytes();
    }
    final b64 = base64Encode(datos);
    const trozo = 512 * 1024;
    for (var i = 0; i < b64.length; i += trozo) {
      await w.runJavaScript("__parte($id,'${b64.substring(i, i + trozo > b64.length ? b64.length : i + trozo)}')");
    }
    await w.runJavaScript('__fin($id)');
  }

  Future<void> _js(String codigo) async {
    try {
      await _web?.runJavaScript(codigo);
    } catch (_) {}
  }

  @override
  Future<void> pausar() => _js('__pausar()');

  @override
  Future<void> reanudar() async {
    _estado('buscando', 'Mira a la cámara');
    await _js('__reanudar()');
  }

  @override
  Future<void> tomarAhora() => _js('__tomarAhora()');

  @override
  Future<void> voltear() async {
    _frontal = !_frontal;
    await encenderCamara();
  }

  @override
  Future<void> apagarCamara() => _js('__apagar()');

  /// El permiso de Android primero; la página pide la cámara después y lo recibe solo.
  @override
  Future<void> encenderCamara() async {
    if (!_listo) return;
    var permitido = false;
    try {
      permitido = await _canalCamara.invokeMethod<bool>('pedir') ?? false;
    } catch (_) {}
    if (!permitido) {
      _estado('sin_camara', 'Sin permiso de cámara: actívalo en Ajustes › Apps › GHM Chat › Permisos, o usa la cámara del teléfono.');
      return;
    }
    await _js('__camara(${_frontal ? 'true' : 'false'})');
  }

  /// La foto de la cámara del teléfono: Flutter la decodifica y a la página van solo sus números RGB, en trozos (un
  /// `runJavaScript` enorme se atraganta); allá se arma el tensor, sin lienzos.
  @override
  Future<List<List<double>>> analizar(Uint8List jpeg) async {
    final w = _web;
    if (!_listo || w == null) throw 'El reconocimiento todavía no está listo.';
    final img = await rgbDeFoto(jpeg);
    final id = ++_n;
    final c = Completer<List<List<double>>>();
    _pendientes[id] = c;
    final b64 = base64Encode(img.rgb);
    const trozo = 512 * 1024;
    for (var i = 0; i < b64.length; i += trozo) {
      await w.runJavaScript("__datos($id,'${b64.substring(i, math.min(i + trozo, b64.length))}')");
    }
    await w.runJavaScript('__analizarRGB($id,${img.ancho},${img.alto})');
    return c.future.timeout(const Duration(minutes: 4), onTimeout: () {
      _pendientes.remove(id);
      throw 'El reconocimiento tardó demasiado. Toma la foto otra vez.';
    });
  }

  @override
  Future<List<List<double>>> otraOrientacion() async {
    final w = _web;
    if (!_listo || w == null || _ultimaCaptura <= 0) return const [];
    final id = ++_n;
    final c = Completer<List<List<double>>>();
    _pendientes[id] = c;
    await w.runJavaScript('__espejo($id,$_ultimaCaptura)');
    try {
      return await c.future.timeout(const Duration(minutes: 2));
    } catch (_) {
      _pendientes.remove(id);
      return const [];
    }
  }

  /// La página del motor: la cámara con el recuadro, el puente de archivos, WebAssembly, los tres modelos con su
  /// prueba de velocidad (que de paso los calienta) y el análisis con tensores. Cada paso dice cuánto tardó
  /// (`diagnostico`).
  static const _pagina = r'''<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<style>
  html, body { margin: 0; height: 100%; background: #0b0c0e; overflow: hidden; }
  #v, #c { position: absolute; inset: 0; width: 100%; height: 100%; }
  /* El video no se ve hasta que la cámara da imagen: sin eso Android pinta su triángulo de «reproducir». */
  #v { object-fit: cover; background: #0b0c0e; opacity: 0; transition: opacity 260ms cubic-bezier(0.23, 1, 0.32, 1); }
  #v.vivo { opacity: 1; }
  video::-webkit-media-controls, video::-webkit-media-controls-overlay-play-button,
  video::-webkit-media-controls-start-playback-button { display: none !important; -webkit-appearance: none; }
  .espejo { transform: scaleX(-1); }
</style></head><body><video id="v" autoplay playsinline muted
  poster="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"></video><canvas id="c"></canvas><script>
(function () {
  var pend = {}, n = 0;
  window.__parte = function (id, t) { if (pend[id]) pend[id].partes.push(t); };
  window.__fin = function (id) { var p = pend[id]; delete pend[id]; if (p) p.res(p.partes.join('')); };
  window.__falla = function (id, e) { var p = pend[id]; delete pend[id]; if (p) p.rej(new Error(e)); };
  function avisar(o) { Motor.postMessage(JSON.stringify(o)); }
  function pedir(url) {
    var id = ++n;
    return new Promise(function (res, rej) { pend[id] = { res: res, rej: rej, partes: [] }; avisar({ tipo: 'archivo', id: id, url: String(url) }); });
  }
  function bytes(b64) {
    var s = atob(b64), u = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) u[i] = s.charCodeAt(i);
    return u;
  }
  var fetchVentana = window.fetch ? window.fetch.bind(window) : null;
  // Del motor es lo que no va a la red (los modelos, «modelos/…») y lo de la dirección inventada de esta página.
  function delMotor(url) { return url.indexOf('terminal.ghm.local') >= 0 || !/^(https?|data|blob):/i.test(url); }
  async function fetchPuente(entrada, opciones) {
    var url = entrada && typeof entrada === 'object' && 'url' in entrada ? String(entrada.url) : String(entrada);
    if (!delMotor(url) && fetchVentana) return fetchVentana(entrada, opciones);
    var u = bytes(await pedir(url));
    var limpia = url.split('?')[0];
    var tipo = limpia.endsWith('.json') ? 'application/json' : (limpia.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream');
    return new Response(u, { status: 200, headers: { 'Content-Type': tipo } });
  }
  window.fetch = fetchPuente;

  var video = document.getElementById('v'), lienzo = document.getElementById('c');
  var listo = false, pausado = true, detectando = false, capturando = false;
  var estable = 0, flujo = null, frontal = true, ultimo = '', calculo = '';
  var PASOS = 6;
  var diag = {};            // lo que se enseña en «Detalles técnicos»
  var tiempos = {};         // cuánto tardó cada red en el último análisis
  var ultimaCaptura = null; // { id, lienzo, det }: la última foto con rostro, para su otra orientación
  var nCaptura = 0;
  var recibidos = {};       // las fotos que manda la app en trozos (la de la cámara del teléfono)
  function estado(fase, texto, paso) {
    var k = fase + '|' + texto; if (k === ultimo) return; ultimo = k;
    avisar({ tipo: 'estado', fase: fase, aviso: texto, paso: paso || 0, pasos: PASOS });
  }
  function informar() { avisar({ tipo: 'diagnostico', datos: diag }); }
  function ahora() { return performance.now(); }
  function redondo(ms) { return Math.round(ms); }
  function dormir(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  video.addEventListener('playing', function () { video.classList.add('vivo'); });

  // Cada paso con su límite: si se queda, se dice DÓNDE, en vez de girar para siempre.
  function conTiempo(promesa, segundos, paso) {
    return Promise.race([promesa, new Promise(function (_, rej) {
      setTimeout(function () { rej(new Error('se quedó en «' + paso + '» más de ' + segundos + ' s')); }, segundos * 1000);
    })]);
  }

  // Un cronómetro sobre cada red, para saber en cuál se va el tiempo (si el método no existe, no se mide y ya).
  function cronometrar(obj, nombre, etiqueta) {
    if (!obj || typeof obj[nombre] !== 'function') return;
    var f = obj[nombre];
    obj[nombre] = async function () {
      var t = ahora();
      try { return await f.apply(obj, arguments); }
      finally { tiempos[etiqueta] = (tiempos[etiqueta] || 0) + (ahora() - t); }
    };
  }

  function datosDelTelefono() {
    var ua = navigator.userAgent || '', m;
    diag.navegador = (m = ua.match(/Chrome\/([\d.]+)/)) ? 'Chrome ' + m[1] : ua.slice(0, 60);
    diag.android = (m = ua.match(/Android ([\d.]+)/)) ? m[1] : '?';
    diag.telefono = (m = ua.match(/Android [^;)]*; ([^;)]+?)(?: Build|\))/)) ? m[1] : '?';
    diag.nucleos = navigator.hardwareConcurrency || 0;
    diag.memoria_gb = navigator.deviceMemory || '?';
    try {
      diag.simd = WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11]));
    } catch (e) { diag.simd = false; }
    diag.hilos = typeof SharedArrayBuffer !== 'undefined' && !!self.crossOriginIsolated;
  }

  // Lienzos SOLO de procesador: con `willReadFrequently` desde el PRIMER getContext, Chrome no los pone en la tarjeta
  // gráfica, y leerlos no espera a la GPU, que dentro del WebView de una app va lentísima (26 oct 2026: la 0.8.2 y
  // la 0.8.3 pasaban de 40-120 s por análisis en un teléfono que en Chrome tarda 10 s).
  function lienzoCpu() {
    var c = document.createElement('canvas'); c.width = 2; c.height = 2;
    return { c: c, x: c.getContext('2d', { willReadFrequently: true }) };
  }
  var grab = lienzoCpu(), fotoL = lienzoCpu();
  function medida(l, w, h) { if (l.c.width !== w || l.c.height !== h) { l.c.width = w; l.c.height = h; } }

  // El cuadro actual de la cámara, achicado a `maxLado`, como números (ImageData): UNA lectura por cuadro; desde
  // aquí todo es cálculo, sin lienzos.
  function cuadro(maxLado) {
    var vw = video.videoWidth, vh = video.videoHeight;
    var k = Math.min(1, maxLado / Math.max(vw, vh));
    var w = Math.max(1, Math.round(vw * k)), h = Math.max(1, Math.round(vh * k));
    medida(grab, w, h);
    grab.x.drawImage(video, 0, 0, w, h);
    return { img: grab.x.getImageData(0, 0, w, h), w: w, h: h };
  }
  function aTensor(img) { return faceapi.tf.browser.fromPixels(img, 3); }

  // El cuadro de la FOTO: un lienzo de procesador nuevo, al tamaño de la cámara (como el registro del padrón, que
  // analiza el <video> sin achicarlo), leído UNA vez. Ese lienzo es la entrada de face-api: así usa la misma receta
  // con que se registró el padrón (imageToSquare y extractFaces, que redimensionan con el lienzo) y, por ser de
  // procesador, ninguna lectura espera a la GPU. Con tensores la receta cambia y el descriptor se mueve (mediana
  // 0,075, medido en 18 cuadros: la investigación del 26 oct 2026).
  function cuadroLienzo() {
    var vw = video.videoWidth, vh = video.videoHeight;
    var k = Math.min(1, 1280 / Math.max(vw, vh)); // tope, por si la cámara diera algo enorme
    var l = lienzoCpu();
    medida(l, Math.max(1, Math.round(vw * k)), Math.max(1, Math.round(vh * k)));
    l.x.drawImage(video, 0, 0, l.c.width, l.c.height);
    return l;
  }

  // La foto que se guarda, como se ve en pantalla (en espejo con la cámara de delante).
  function fotoJpeg(l, espejo) {
    medida(fotoL, l.c.width, l.c.height);
    fotoL.x.save();
    if (espejo) { fotoL.x.translate(l.c.width, 0); fotoL.x.scale(-1, 1); }
    fotoL.x.drawImage(l.c, 0, 0);
    fotoL.x.restore();
    return fotoL.c.toDataURL('image/jpeg', 0.85).split(',')[1];
  }

  // Una vuelta fija de cálculo en JS: si el teléfono va lento de verdad, aquí se ve (en una PC, 40-130 ms).
  function sonda() {
    var t = ahora(), x = 1;
    for (var i = 0; i < 30000000; i++) x = (Math.imul(x, 1103515245) + 12345) | 0;
    diag.sonda_js_ms = redondo(ahora() - t);
    return x;
  }
  // El mayor hueco del hilo de JS durante un análisis: un temporizador cada 100 ms que no puede saltar mientras algo
  // bloquea. Huecos de segundos = algo espera (la GPU, un trabajo viejo); solo cálculo = huecos de décimas.
  function vigia() {
    var ultimoTic = ahora(), max = 0;
    var id = setInterval(function () { var t = ahora(); if (t - ultimoTic > max) max = t - ultimoTic; ultimoTic = t; }, 100);
    return function () { clearInterval(id); var t = ahora(); if (t - ultimoTic > max) max = t - ultimoTic; diag.latido_max_ms = redondo(max); };
  }

  // WebAssembly con SIMD: sus dos archivos van dentro de la app y llegan por el puente (`_servir`); sin hilos, que el
  // WebView no los permite. La tarjeta gráfica NO se usa: dentro del WebView face-api se colgaba en ella.
  async function probarWasm() {
    var tf = faceapi.tf;
    if (typeof tf.setWasmPaths !== 'function') return -1;
    try { tf.env().set('WASM_HAS_MULTITHREAD_SUPPORT', false); } catch (e) {}
    tf.setWasmPaths('https://terminal.ghm.local/wasm/');
    if (!(await tf.setBackend('wasm'))) return -1;
    await tf.ready();
    try { diag.wasm_simd = !!(await tf.env().getAsync('WASM_HAS_SIMD_SUPPORT')); } catch (e) {}
    var t0 = ahora();
    var x = tf.randomNormal([1, 64, 64, 3]), k = tf.randomNormal([3, 3, 3, 8]);
    var y = tf.conv2d(x, k, 1, 'same');
    await y.data();
    tf.dispose([x, k, y]);
    return ahora() - t0;
  }
  async function elegirMotor() {
    datosDelTelefono();
    try {
      var ms = await conTiempo(probarWasm(), 30, 'preparar WebAssembly');
      diag.wasm_ms = ms < 0 ? 'no arrancó' : redondo(ms);
      if (ms >= 0) return 'wasm';
    } catch (e) { diag.wasm_ms = 'se quedó'; }
    await faceapi.tf.setBackend('cpu');
    await faceapi.tf.ready();
    return 'cpu';
  }

  async function cargarModelos() {
    // El entorno de face-api COMPLETO. Con solo `{ fetch }`, monkeyPatch cambia la creación de lienzos por
    // `new HTMLCanvasElement()`, que el navegador prohíbe («Illegal constructor»), y desde ahí cada análisis que
    // necesita un lienzo se colgaba para siempre (la causa de «se quedó en analizar» de la 0.7.3 a la 0.8.3, hallada
    // el 26 oct 2026 en un Chromium con una cámara falsa).
    faceapi.env.monkeyPatch({
      Canvas: HTMLCanvasElement, Image: HTMLImageElement, ImageData: ImageData, Video: HTMLVideoElement,
      createCanvasElement: function () { return document.createElement('canvas'); },
      createImageElement: function () { return document.createElement('img'); },
      fetch: fetchPuente,
    });
    estado('preparando', 'Preparando: detector de rostros…', 2);
    await conTiempo(faceapi.nets.tinyFaceDetector.loadFromUri('modelos'), 60, 'detector de rostros');
    estado('preparando', 'Preparando: puntos de la cara…', 3);
    await conTiempo(faceapi.nets.faceLandmark68Net.loadFromUri('modelos'), 60, 'puntos de la cara');
    estado('preparando', 'Preparando: reconocimiento…', 4);
    await conTiempo(faceapi.nets.faceRecognitionNet.loadFromUri('modelos'), 90, 'reconocimiento');
  }

  // La primera pasada de cada red prepara su cálculo: se hace ahora, con imágenes vacías, y se mide. Es la velocidad
  // de verdad de este teléfono (en una PC, alrededor de un segundo entre las tres). El detector, a 512: el tamaño con
  // que se analiza la foto (su primera pasada a 512 es la más cara, y así no le toca a la primera persona).
  async function probarVelocidad() {
    var tf = faceapi.tf, t;
    var vacio = tf.zeros([240, 320, 3], 'int32'), cara = tf.zeros([150, 150, 3], 'int32');
    try {
      t = ahora(); await faceapi.nets.tinyFaceDetector.locateFaces(vacio, new faceapi.TinyFaceDetectorOptions({ inputSize: 512, scoreThreshold: 0.4 }));
      diag.prueba_deteccion_ms = redondo(ahora() - t);
      t = ahora(); await faceapi.nets.faceLandmark68Net.detectLandmarks(cara);
      diag.prueba_puntos_ms = redondo(ahora() - t);
      t = ahora(); await faceapi.nets.faceRecognitionNet.computeFaceDescriptor(cara);
      diag.prueba_descriptor_ms = redondo(ahora() - t);
    } finally { tf.dispose([vacio, cara]); }
  }

  window.__arrancar = async function () {
    try {
      estado('preparando', 'Preparando: motor de cálculo…', 1);
      calculo = await elegirMotor();
      diag.motor = calculo;
      cronometrar(faceapi.nets.tinyFaceDetector, 'locateFaces', 'deteccion');
      cronometrar(faceapi.nets.faceLandmark68Net, 'detectLandmarks', 'puntos');
      cronometrar(faceapi.nets.faceRecognitionNet, 'computeFaceDescriptor', 'descriptor');
      await cargarModelos();
      estado('preparando', 'Preparando: probando la velocidad del teléfono…', 5);
      sonda();
      try { await conTiempo(probarVelocidad(), 120, 'probar la velocidad'); }
      catch (e) { diag.prueba = String((e && e.message) || e); }
      tiempos = {};
      estado('preparando', 'Abriendo la cámara…', 6);
      listo = true;
      avisar({ tipo: 'listo', backend: calculo });
      informar();
      setTimeout(ciclo, 200);
    } catch (e) {
      avisar({ tipo: 'error', error: String((e && e.message) || e) + ' [' + (calculo || 'sin motor') + ']' });
    }
  };

  window.__apagar = function () {
    pausado = true;
    video.classList.remove('vivo');
    if (flujo) { flujo.getTracks().forEach(function (t) { t.stop(); }); flujo = null; }
  };
  window.__camara = async function (delante) {
    window.__apagar();
    frontal = !!delante;
    estado('preparando', 'Abriendo la cámara…', 6);
    try {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) throw new Error('sin getUserMedia');
      var cara = frontal ? 'user' : 'environment';
      var intentos = [
        { audio: false, video: { facingMode: { ideal: cara }, width: { ideal: 640 }, height: { ideal: 480 } } },
        { audio: false, video: { facingMode: { ideal: cara } } },
        { audio: false, video: true },
      ];
      var errUlt = null, reintentoOcupada = false;
      for (var i = 0; i < intentos.length; i++) {
        try {
          flujo = await navigator.mediaDevices.getUserMedia(intentos[i]);
          break;
        } catch (err) {
          errUlt = err;
          var n = (err && err.name) || '';
          if (/NotAllowed|PermissionDenied|Security/i.test(n)) throw err;
          if (!reintentoOcupada && /NotReadable|TrackStart|Abort/i.test(n)) {
            reintentoOcupada = true;
            await dormir(350);
            i--;
          }
        }
      }
      if (!flujo) throw (errUlt || new Error('sin flujo'));
      video.srcObject = flujo;
      await video.play();
      var pista = flujo.getVideoTracks && flujo.getVideoTracks()[0];
      var cfg = (pista && typeof pista.getSettings === 'function') ? pista.getSettings() : {};
      var espejoReal = cfg.facingMode ? cfg.facingMode !== 'environment' : frontal;
      video.className = lienzo.className = espejoReal ? 'espejo' : '';
      if (!video.paused) video.classList.add('vivo');
      estable = 0; pausado = false;
      estado('buscando', 'Mira a la cámara', 0);
    } catch (e) {
      estado('sin_camara', 'No se pudo abrir la cámara aquí (' + ((e && e.name) || e) + '). Usa la cámara del teléfono.', 0);
    }
  };
  window.__pausar = function () { pausado = true; };
  window.__reanudar = function () {
    estable = 0; pausado = false;
    try { if (flujo && video.paused) video.play(); } catch (e) {}
    estado('buscando', 'Mira a la cámara', 0);
  };
  // «Tomar ahora» responde SIEMPRE: si todavía no se puede, lo dice; si no, toma la foto ya.
  window.__tomarAhora = function () {
    if (capturando) return;
    if (!listo) { estado('preparando', 'Todavía se está preparando el reconocimiento: un momento…', 0); return; }
    if (!flujo) { estado('sin_camara', 'La cámara no está abierta. Usa la cámara del teléfono.', 0); return; }
    pausado = true;
    capturar();
  };

  function dibujar(det, color) {
    var cw = lienzo.clientWidth, ch = lienzo.clientHeight;
    if (lienzo.width !== cw) lienzo.width = cw;
    if (lienzo.height !== ch) lienzo.height = ch;
    var c = lienzo.getContext('2d');
    c.clearRect(0, 0, cw, ch);
    if (!det || !video.videoWidth) return;
    // El video llena la caja como «cover»: la misma cuenta para pasar la cara a la pantalla.
    var vw = video.videoWidth, vh = video.videoHeight, k = Math.max(cw / vw, ch / vh);
    var dx = (cw - vw * k) / 2, dy = (ch - vh * k) / 2, b = det.box;
    var x = b.x * k + dx, y = b.y * k + dy, w = b.width * k, h = b.height * k, r = Math.min(w, h) * 0.12, l = Math.min(w, h) * 0.28;
    // Solo las cuatro esquinas, redondeadas: más limpio que un rectángulo entero.
    c.strokeStyle = color; c.lineWidth = 4; c.lineCap = 'round';
    c.beginPath();
    c.moveTo(x, y + l); c.lineTo(x, y + r); c.quadraticCurveTo(x, y, x + r, y); c.lineTo(x + l, y);
    c.moveTo(x + w - l, y); c.lineTo(x + w - r, y); c.quadraticCurveTo(x + w, y, x + w, y + r); c.lineTo(x + w, y + l);
    c.moveTo(x + w, y + h - l); c.lineTo(x + w, y + h - r); c.quadraticCurveTo(x + w, y + h, x + w - r, y + h); c.lineTo(x + w - l, y + h);
    c.moveTo(x + l, y + h); c.lineTo(x + r, y + h); c.quadraticCurveTo(x, y + h, x, y + h - r); c.lineTo(x, y + h - l);
    c.stroke();
  }

  // La detección en vivo, solo para encuadrar: un cuadro chico (320) y el detector a 160, con tensores. Nunca corre
  // a la vez que un análisis: pelearían por el mismo procesador.
  async function ciclo() {
    if (pausado || detectando || capturando || !listo || !flujo || video.readyState < 2) { setTimeout(ciclo, 250); return; }
    detectando = true;
    var tomar = false, t = null;
    try {
      var tg = ahora();
      var c = cuadro(320);
      var leer = ahora() - tg;
      diag.cuadro_vivo_ms = redondo(leer);
      t = aTensor(c.img);
      var d = await conTiempo(faceapi.detectSingleFace(t, new faceapi.TinyFaceDetectorOptions({ inputSize: 160, scoreThreshold: 0.5 })).run(), 30, 'buscar el rostro');
      var det = d ? d.forSize(video.videoWidth, video.videoHeight) : null;
      if (pausado || capturando) { dibujar(null); }
      else if (!det) {
        estable = 0; dibujar(null);
        estado('buscando', leer > 2500 ? 'La cámara de aquí va lenta en este teléfono: si no avanza, usa la cámara del teléfono (abajo)' : 'Mira a la cámara', 0);
      }
      else if (det.box.width < video.videoWidth * 0.2) { estable = 0; dibujar(det, '#fbbf24'); estado('lejos', 'Acércate un poco', 0); }
      // Demasiado cerca: la cara cortada da otro descriptor y no se reconoce.
      else if (det.box.width > video.videoWidth * 0.62 || det.box.y < video.videoHeight * 0.02 || det.box.y + det.box.height > video.videoHeight * 0.98) {
        estable = 0; dibujar(det, '#fbbf24'); estado('lejos', 'Aléjate un poco: que se vea toda la cara', 0);
      }
      else {
        estable++;
        dibujar(det, '#4ade80');
        estado('detectado', 'Rostro detectado: no te muevas', 0);
        if (estable >= 3) { estable = 0; pausado = true; tomar = true; }
      }
    } catch (e) {
      diag.vivo_error = String((e && e.message) || e);
    } finally {
      if (t) t.dispose();
      detectando = false;
    }
    if (tomar && !capturando) await capturar();
    setTimeout(ciclo, calculo === 'cpu' ? 800 : 400);
  }

  // El detector: primero a 512 con 0,4, como el registro del padrón (biometria y registrar) y el terminal web, para
  // que el recorte de la cara sea el mismo. Con la cara cerca de la cámara, 512 NO la ve (la foto del usuario: 0,12 a
  // 512 y 0,82 a 224): entonces, el tamaño donde se ve más clara.
  var RESPALDO = [224, 320, 416, 160, 608];
  async function mejorTamano(fuente, tamanos) {
    var mejor = null;
    for (var i = 0; i < tamanos.length; i++) {
      var d = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: tamanos[i], scoreThreshold: 0.3 })).run();
      if (d && (!mejor || d.score > mejor.score)) mejor = { tam: tamanos[i], score: d.score };
      if (mejor && mejor.score >= 0.7) break; // ya es clara: no hace falta probar más
    }
    return mejor;
  }
  // El rostro con sus puntos y su descriptor, al tamaño `m` que ya eligió `mejorTamano`.
  async function analizarCon(fuente, m) {
    diag.deteccion_en = m.tam + ' (' + m.score.toFixed(2) + ')';
    return faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: m.tam, scoreThreshold: Math.max(0.05, Math.min(0.3, m.score - 0.02)) }))
      .withFaceLandmarks().withFaceDescriptor().run();
  }
  // El rostro de un lienzo, con sus puntos y su descriptor: 512 primero y, si no, el tamaño más claro.
  async function uno(fuente) {
    var det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 512, scoreThreshold: 0.4 }))
      .withFaceLandmarks().withFaceDescriptor().run();
    if (det) { diag.deteccion_en = '512 (' + det.detection.score.toFixed(2) + ')'; return det; }
    var m = await mejorTamano(fuente, RESPALDO);
    if (!m) { diag.deteccion_en = 'ninguno'; return null; }
    return analizarCon(fuente, m);
  }
  // ¿La cara está derecha? Los ojos, por encima de la boca (una cara de cabeza da un descriptor que no se parece a nadie).
  function derecha(det) {
    var pts = det.landmarks.positions, ojos = 0, boca = 0, i;
    for (i = 36; i <= 47; i++) ojos += pts[i].y;
    for (i = 48; i <= 67; i++) boca += pts[i].y;
    return ojos / 12 < boca / 20;
  }
  // El mismo rostro en espejo, sin volver a buscarlo: el recorte de dlib (el que usa face-api para el descriptor),
  // volteado en otro lienzo de procesador, y solo la red del descriptor.
  async function descriptorEspejo(lienzo, det) {
    var caja = det.landmarks.align(null, { useDlibAlignment: true });
    var caras = await faceapi.extractFaces(lienzo, [caja]);
    if (!caras || !caras.length) return null;
    var c = caras[0], e = lienzoCpu();
    medida(e, c.width, c.height);
    e.x.translate(c.width, 0); e.x.scale(-1, 1); e.x.drawImage(c, 0, 0);
    var d = await faceapi.nets.faceRecognitionNet.computeFaceDescriptor(e.c);
    return d ? Array.from(d) : null;
  }
  function limite() { return calculo === 'cpu' ? 180 : 90; }
  function anotarTiempos(t0) {
    diag.analisis_ms = redondo(ahora() - t0);
    diag.deteccion_ms = redondo(tiempos.deteccion || 0);
    diag.puntos_ms = redondo(tiempos.puntos || 0);
    diag.descriptor_ms = redondo(tiempos.descriptor || 0);
  }
  // Mientras se analiza, cuántos segundos van: que se vea que avanza.
  function contar(t0, texto) {
    return setInterval(function () {
      var s = Math.round((ahora() - t0) / 1000);
      if (s >= 2) estado('analizando', texto + ' ' + s + ' s', 0);
    }, 1000);
  }
  function guardarCaptura(c) { ultimaCaptura = c; }

  // La foto de la cámara: UN cuadro a un lienzo de procesador, y face-api con la receta del registro. El descriptor
  // sale de la foto TAL CUAL, que es como se enroló el padrón (`biometria/registrar` analiza el <video> sin voltear);
  // el espejo, solo si el terminal lo pide (`__espejo`). Mientras se analiza, la cámara queda quieta.
  async function capturar() {
    if (capturando) return;
    capturando = true;
    // La detección en vivo que esté a medias termina primero: las dos pelean por el mismo procesador.
    for (var i = 0; detectando && i < 200; i++) await dormir(50);
    var t0 = ahora();
    estado('analizando', 'Analizando el rostro…', 0);
    var cuenta = contar(t0, 'Analizando el rostro…');
    var fin = vigia();
    try {
      var tg = ahora();
      var cap = cuadroLienzo();
      diag.cuadro_ms = redondo(ahora() - tg);
      diag.camara = video.videoWidth + '×' + video.videoHeight;
      var foto = fotoJpeg(cap, frontal);
      try { video.pause(); } catch (e) {}
      tiempos = {};
      var det = await conTiempo(uno(cap.c), limite(), 'analizar');
      anotarTiempos(t0);
      if (!det) {
        diag.resultado = 'sin rostro en la foto';
        informar();
        pausado = false; estable = 0;
        estado('buscando', 'No se leyó bien el rostro: mira de frente a la cámara', 0);
        return;
      }
      var id = ++nCaptura;
      guardarCaptura({ id: id, lienzo: cap.c, det: det }); // se queda para el espejo
      diag.resultado = 'rostro leído';
      informar();
      dibujar(null);
      avisar({ tipo: 'captura', id: id, descriptores: [Array.from(det.descriptor)], foto: foto });
    } catch (err) {
      pausado = false;
      var msg = String((err && err.message) || err);
      diag.resultado = 'error: ' + msg;
      anotarTiempos(t0);
      informar();
      estado('buscando', 'No se pudo analizar: ' + msg, 0);
    } finally {
      clearInterval(cuenta);
      fin();
      capturando = false;
      try { if (flujo && video.paused) video.play(); } catch (e) {}
    }
  }

  // La otra orientación de la última foto, si el terminal no reconoció con la primera.
  window.__espejo = async function (pedido, idCaptura) {
    var cuenta = null;
    try {
      var u = ultimaCaptura;
      if (!u || u.id !== idCaptura) throw new Error('esa foto ya no está');
      if (!u.espejo) {
        var t0 = ahora();
        estado('analizando', 'Comparando con la otra orientación…', 0);
        cuenta = contar(t0, 'Comparando con la otra orientación…');
        u.espejo = await conTiempo(descriptorEspejo(u.lienzo, u.det), limite(), 'espejo');
        diag.espejo_ms = redondo(ahora() - t0);
        informar();
      }
      avisar({ tipo: 'rostro', id: pedido, descriptores: u.espejo ? [u.espejo] : [] });
    } catch (err) {
      avisar({ tipo: 'rostro', id: pedido, error: String((err && err.message) || err) });
    } finally {
      if (cuenta) clearInterval(cuenta);
    }
  };

  // Una foto de la cámara del teléfono: la app la decodifica y manda sus números RGB en trozos (`__datos`); aquí solo
  // se pasa a un lienzo de procesador. Si no hay cara, se prueba girada (la orientación de la foto pudo quedar mal).
  window.__datos = function (id, parte) { (recibidos[id] = recibidos[id] || []).push(parte); };
  // Un lienzo de procesador girado `cuartos` cuartos de vuelta en el sentido del reloj.
  function girar(l, cuartos) {
    var w = l.c.width, h = l.c.height, r = lienzoCpu();
    if (cuartos % 2) medida(r, h, w); else medida(r, w, h);
    if (cuartos === 1) { r.x.translate(h, 0); r.x.rotate(Math.PI / 2); }
    else if (cuartos === 2) { r.x.translate(w, h); r.x.rotate(Math.PI); }
    else if (cuartos === 3) { r.x.translate(0, w); r.x.rotate(-Math.PI / 2); }
    r.x.drawImage(l.c, 0, 0);
    return r;
  }
  // El giro de la foto donde la cara se ve más clara con esos tamaños del detector; null si en ninguno aparece. El
  // primero que «encuentra» algo puede ser la cara de cabeza (la prueba del 26 oct 2026): por eso se mira la claridad.
  async function elegirGiro(l, tamanos) {
    var mejor = null, orden = [0, 3, 1, 2];
    for (var g = 0; g < orden.length; g++) {
      var cand = orden[g] === 0 ? l : girar(l, orden[g]);
      var m = await conTiempo(mejorTamano(cand.c, tamanos), limite(), 'buscar el rostro');
      if (m && (!mejor || m.score > mejor.m.score)) mejor = { cuartos: orden[g], l: cand, m: m };
      if (mejor && mejor.m.score >= 0.7) break; // clara: no hace falta girar más
    }
    return mejor;
  }
  window.__analizarRGB = async function (id, w, h) {
    var t0 = ahora();
    delete diag.giro;
    estado('analizando', 'Analizando el rostro…', 0);
    var cuenta = contar(t0, 'Analizando el rostro…');
    var fin = vigia();
    try {
      var rgb = bytes((recibidos[id] || []).join(''));
      delete recibidos[id];
      if (rgb.length !== w * h * 3) throw new Error('la foto llegó incompleta');
      // A un lienzo de procesador, para usar la receta del registro.
      var l = lienzoCpu();
      medida(l, w, h);
      var img = l.x.createImageData(w, h), px = img.data;
      for (var i = 0, j = 0; i < rgb.length; i += 3, j += 4) { px[j] = rgb[i]; px[j + 1] = rgb[i + 1]; px[j + 2] = rgb[i + 2]; px[j + 3] = 255; }
      l.x.putImageData(img, 0, 0);
      tiempos = {};
      // La foto pudo quedar girada (la orientación del EXIF): el giro se elige con los tamaños rápidos del detector y,
      // si en ninguno aparece la cara (una cara chica en la foto), con los grandes. En ese giro, la receta del registro.
      var mejor = await elegirGiro(l, [224, 320]) || await elegirGiro(l, [416, 512, 608, 160]);
      var det = null, final = null;
      if (mejor) {
        final = mejor.l;
        det = await conTiempo(uno(final.c), limite(), 'analizar');
        // Si con ese giro la cara quedó de cabeza, media vuelta más.
        if (det && !derecha(det)) {
          final = girar(final, 2);
          mejor.cuartos = (mejor.cuartos + 2) % 4;
          det = await conTiempo(uno(final.c), limite(), 'analizar');
        }
        if (det && mejor.cuartos) diag.giro = mejor.cuartos * 90 + '°';
      }
      anotarTiempos(t0);
      diag.camara = 'foto del teléfono ' + w + '×' + h;
      if (!det) {
        diag.resultado = 'sin rostro en la foto del teléfono';
        informar();
        avisar({ tipo: 'rostro', id: id, descriptores: [] });
        return;
      }
      var idc = ++nCaptura;
      guardarCaptura({ id: idc, lienzo: final.c, det: det });
      diag.resultado = 'rostro leído (foto del teléfono)';
      informar();
      avisar({ tipo: 'rostro', id: id, descriptores: [Array.from(det.descriptor)], captura: idc });
    } catch (err) {
      diag.resultado = 'error: ' + String((err && err.message) || err);
      anotarTiempos(t0);
      informar();
      avisar({ tipo: 'rostro', id: id, error: String((err && err.message) || err) });
    } finally {
      clearInterval(cuenta);
      fin();
    }
  };
})();
</script></body></html>''';
}

/// Una foto (JPEG) a sus números RGB, decodificada por Flutter, que respeta la orientación EXIF. La foto ya viene
/// achicada por el selector (960 px de lado mayor).
Future<({Uint8List rgb, int ancho, int alto})> rgbDeFoto(Uint8List foto) async {
  final codec = await ui.instantiateImageCodec(foto);
  try {
    final cuadro = await codec.getNextFrame();
    final imagen = cuadro.image;
    try {
      final datos = await imagen.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (datos == null) throw 'No se pudo leer la foto.';
      final rgba = datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes);
      final n = imagen.width * imagen.height;
      final rgb = Uint8List(n * 3);
      for (var i = 0, j = 0, k = 0; i < n; i++, j += 4, k += 3) {
        rgb[k] = rgba[j];
        rgb[k + 1] = rgba[j + 1];
        rgb[k + 2] = rgba[j + 2];
      }
      return (rgb: rgb, ancho: imagen.width, alto: imagen.height);
    } finally {
      imagen.dispose();
    }
  } finally {
    codec.dispose();
  }
}
