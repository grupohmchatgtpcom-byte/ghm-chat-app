import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// Una foto que tomó el motor con un rostro: sus descriptores (tal cual y, si el motor es rápido, en espejo) y la
/// foto en JPEG.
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

  /// Con qué calcula: `webgl` (la tarjeta gráfica, como el navegador), `wasm` (WebAssembly) o `cpu` (el procesador,
  /// el más lento). Vacío hasta que arranca.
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
/// - **El WebView está a la vista, con la cámara y en composición híbrida** (26 oct 2026). En la 0.7.3 era un
///   WebView de 1 × 1 escondido y Android no le daba la tarjeta gráfica: un análisis pasaba del minuto. Visible pero
///   dibujado como textura (el modo por defecto de `webview_flutter`), el WebGL de este WebView seguía saliendo por
///   software: «calentando la tarjeta gráfica» sin fin en la 0.7.7 y más de 40 s por análisis con WebAssembly en la
///   0.8.2, mientras Chrome en el mismo teléfono lo hace en segundos. Como vista Android de verdad
///   (`displayWithHybridComposition`), el WebView tiene la misma tarjeta gráfica que Chrome.
/// - **El motor se elige midiendo** (`elegirMotor`): la tarjeta gráfica si es de verdad (no SwiftShader) y contesta
///   rápido; si no, WebAssembly; si no, el procesador. Lo medido queda en [diagnostico] («Detalles técnicos»).
/// - **La página tiene una dirección https inventada** ([_origen]): la cámara (`getUserMedia`) solo existe en una
///   página segura. Nada se pide a esa dirección: todo lo del motor pasa por el puente.
/// - **El puente** (`Motor` → `__parte`/`__fin`): los archivos se bajan del servidor una vez (unos 8 MB, solo en los
///   teléfonos que toman asistencia) y el WebView los pide al teléfono. Sustituye el `fetch` de la VENTANA, no solo
///   el de face-api: los pesos (`.bin`) los pide TensorFlow con el de la ventana («Failed to parse URL», 0.7.3).
/// - **El permiso de la cámara** lo pide Android (`ghm.chat/camara`) y la página lo recibe (`onPermissionRequest`).
/// - **La orientación de la foto**: el padrón se enroló con la cámara TAL CUAL (`public/js/biometria.js`, sin
///   espejo), así que el descriptor que va primero es el de la foto sin espejo; el del espejo (el que analiza el
///   terminal web) va de ayuda, al momento con tarjeta gráfica y a pedido ([otraOrientacion]) sin ella.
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
      // Composición híbrida: una vista Android de verdad, con la tarjeta gráfica del teléfono (ver arriba).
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

  @override
  Future<List<List<double>>> analizar(Uint8List jpeg) async {
    final w = _web;
    if (!_listo || w == null) throw 'El reconocimiento todavía no está listo.';
    final id = ++_n;
    final c = Completer<List<List<double>>>();
    _pendientes[id] = c;
    await w.runJavaScript("__analizar($id,'${base64Encode(jpeg)}')");
    return c.future.timeout(const Duration(minutes: 3), onTimeout: () {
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

  /// La página del motor: la cámara con el recuadro, el puente de archivos, la elección del motor midiendo, el
  /// arranque de los tres modelos (con la tarjeta gráfica, un calentamiento antes de la primera cara) y el análisis,
  /// con los mismos ajustes del terminal web (`asistencia/terminal.blade.php`, `analizarCanvas`). Cada paso dice
  /// cuánto tardó (`diagnostico`).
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
  var listo = false, pausado = true, detectando = false, capturando = false, cambiando = false, calentando = false;
  var estable = 0, flujo = null, frontal = true, ultimo = '', calculo = '';
  var PASOS = 5;
  var diag = {};            // lo que se enseña en «Detalles técnicos»
  var tiempos = {};         // cuánto tardó cada red en el último análisis
  var ultimaCaptura = null; // { id, lienzo, det, espejo }: la última foto con rostro, para su otra orientación
  var nCaptura = 0;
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

  // Qué tarjeta gráfica ve este WebView. «SwiftShader» es la de software de Chrome: con ella face-api tarda minutos.
  function infoWebGL() {
    try {
      var c = document.createElement('canvas');
      var gl = c.getContext('webgl2') || c.getContext('webgl');
      if (!gl) return 'sin WebGL';
      var ext = gl.getExtension('WEBGL_debug_renderer_info');
      var r = ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
      var soltar = gl.getExtension('WEBGL_lose_context'); if (soltar) soltar.loseContext();
      return String(r || 'desconocida');
    } catch (e) { return 'error: ' + ((e && e.message) || e); }
  }
  function graficaPorSoftware(r) { return /swiftshader|llvmpipe|softpipe|software/i.test(r); }

  // La tarjeta gráfica prepara un programa por cada operación la primera vez, y dentro de un WebView eso puede tardar
  // minutos («calentando» sin fin en la 0.7.7). Con las formas como parámetros, prepara muchos menos.
  try { faceapi.tf.env().set('WEBGL_USE_SHAPES_UNIFORMS', true); } catch (e) {}

  // ¿Cuánto tarda una convolución pequeña con su lectura? En un teléfono que va bien son décimas de segundo.
  async function medir() {
    var tf = faceapi.tf, t0 = ahora();
    var x = tf.randomNormal([1, 96, 96, 3]), k = tf.randomNormal([3, 3, 3, 16]);
    var y = tf.relu(tf.conv2d(x, k, 1, 'same'));
    await y.data();
    tf.dispose([x, k, y]);
    return ahora() - t0;
  }
  async function probarWebGL() {
    var tf = faceapi.tf;
    if (!(await tf.setBackend('webgl'))) return -1;
    await tf.ready();
    return medir();
  }
  // WebAssembly: sus dos archivos van dentro de la app y llegan por el puente (`_servir`); sin hilos, que el WebView
  // no los permite (hace falta aislar la página, y esta vive de un `loadHtmlString`).
  async function probarWasm() {
    var tf = faceapi.tf;
    if (typeof tf.setWasmPaths !== 'function') return -1;
    try { tf.env().set('WASM_HAS_MULTITHREAD_SUPPORT', false); } catch (e) {}
    tf.setWasmPaths('https://terminal.ghm.local/wasm/');
    if (!(await tf.setBackend('wasm'))) return -1;
    await tf.ready();
    try { diag.wasm_simd = !!(await tf.env().getAsync('WASM_HAS_SIMD_SUPPORT')); } catch (e) {}
    return medir();
  }
  // El motor se elige midiendo: la tarjeta gráfica si es de verdad y contesta en menos de 2,5 s (en Chrome, en este
  // mismo teléfono, es lo que usa el terminal web); si no, WebAssembly; si no, el procesador.
  async function elegirMotor() {
    datosDelTelefono();
    diag.webgl = infoWebGL();
    var hayGrafica = !/^sin WebGL|^error/.test(diag.webgl) && !graficaPorSoftware(diag.webgl);
    if (hayGrafica) {
      try {
        var ms = await conTiempo(probarWebGL(), 8, 'probar la tarjeta gráfica');
        diag.webgl_ms = ms < 0 ? 'no arrancó' : redondo(ms);
        if (ms >= 0 && ms < 2500) return 'webgl';
      } catch (e) { diag.webgl_ms = 'se quedó'; }
    } else {
      diag.webgl_ms = 'no se usa';
    }
    try {
      var ms2 = await conTiempo(probarWasm(), 25, 'preparar WebAssembly');
      diag.wasm_ms = ms2 < 0 ? 'no arrancó' : redondo(ms2);
      if (ms2 >= 0) return 'wasm';
    } catch (e) { diag.wasm_ms = 'se quedó'; }
    await faceapi.tf.setBackend('cpu');
    await faceapi.tf.ready();
    return 'cpu';
  }

  async function cargarModelos(callado) {
    faceapi.env.monkeyPatch({ fetch: fetchPuente });
    if (!callado) estado('preparando', 'Preparando: detector de rostros…', 2);
    await conTiempo(faceapi.nets.tinyFaceDetector.loadFromUri('modelos'), 60, 'detector de rostros');
    if (!callado) estado('preparando', 'Preparando: puntos de la cara…', 3);
    await conTiempo(faceapi.nets.faceLandmark68Net.loadFromUri('modelos'), 60, 'puntos de la cara');
    if (!callado) estado('preparando', 'Preparando: reconocimiento…', 4);
    await conTiempo(faceapi.nets.faceRecognitionNet.loadFromUri('modelos'), 90, 'reconocimiento');
  }

  // Cambiar de motor con los modelos cargados otra vez en el nuevo (los de la tarjeta gráfica se quedan donde están;
  // leerlos de vuelta podría colgarse igual). De la tarjeta gráfica se pasa a WebAssembly, y solo sin él al procesador.
  async function cambiarMotor(nuevo, motivo) {
    if (cambiando) return;
    cambiando = true;
    try {
      if (nuevo === 'wasm' && calculo !== 'wasm') {
        var ms = -1;
        try { ms = await conTiempo(probarWasm(), 25, 'preparar WebAssembly'); } catch (e) {}
        diag.wasm_ms = ms < 0 ? 'no arrancó' : redondo(ms);
        if (ms < 0) nuevo = 'cpu';
      }
      if (nuevo === calculo) return;
      if (nuevo === 'cpu') { await faceapi.tf.setBackend('cpu'); await faceapi.tf.ready(); }
      calculo = nuevo;
      diag.motor = nuevo;
      diag.cambios = (diag.cambios ? diag.cambios + '; ' : '') + motivo + ' → ' + nuevo;
      await cargarModelos(true);
      avisar({ tipo: 'motor', backend: nuevo });
      informar();
    } finally { cambiando = false; }
  }

  function opcionesVivo() { return new faceapi.TinyFaceDetectorOptions({ inputSize: calculo === 'webgl' ? 224 : 160, scoreThreshold: 0.5 }); }

  // La primera pasada de cada red prepara sus programas en la tarjeta gráfica (la primera vez, 10-30 s; después
  // quedan guardados en el teléfono): mejor ahora, con la cámara ya abierta, que con la primera cara. Con los tamaños
  // de verdad, para que luego no haya que preparar más.
  async function calentar() {
    var t0 = ahora();
    var t = document.createElement('canvas'); t.width = 320; t.height = 240;
    await faceapi.detectSingleFace(t, opcionesVivo());
    await faceapi.detectSingleFace(t, new faceapi.TinyFaceDetectorOptions({ inputSize: 320, scoreThreshold: 0.4 }));
    var cara = document.createElement('canvas'); cara.width = 150; cara.height = 150;
    await faceapi.nets.faceLandmark68Net.detectLandmarks(cara);
    await faceapi.computeFaceDescriptor(cara);
    diag.calentar_ms = redondo(ahora() - t0);
  }

  window.__arrancar = async function () {
    try {
      estado('preparando', 'Preparando: motor de cálculo…', 1);
      calculo = await elegirMotor();
      diag.motor = calculo;
      cronometrar(faceapi.nets.tinyFaceDetector, 'locateFaces', 'deteccion');
      cronometrar(faceapi.nets.faceLandmark68Net, 'detectLandmarks', 'puntos');
      cronometrar(faceapi.nets.faceRecognitionNet, 'computeFaceDescriptor', 'descriptor');
      await cargarModelos(false);
      estado('preparando', 'Abriendo la cámara…', 5);
      listo = true;
      avisar({ tipo: 'listo', backend: calculo });
      informar();
      setTimeout(ciclo, 200);
      // Solo la tarjeta gráfica necesita calentar; si no termina en 45 s, se sigue con WebAssembly. WebAssembly y el
      // procesador no preparan nada, y una pasada de más solo les quitaría tiempo.
      if (calculo === 'webgl') {
        calentando = true;
        estado('preparando', 'Preparando la tarjeta gráfica (solo la primera vez tarda)…', 5);
        try { await conTiempo(calentar(), 45, 'calentar'); }
        catch (e) { diag.calentar_ms = 'se quedó'; await cambiarMotor('wasm', 'la tarjeta gráfica no terminó de prepararse'); }
        calentando = false;
        informar();
        if (flujo && !capturando) { pausado = false; estable = 0; estado('buscando', 'Mira a la cámara', 0); }
      }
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
    estado('preparando', 'Abriendo la cámara…', 5);
    try {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) throw new Error('sin getUserMedia');
      flujo = await navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: frontal ? 'user' : 'environment', width: { ideal: 640 }, height: { ideal: 480 } } });
      video.srcObject = flujo;
      await video.play();
      video.className = lienzo.className = frontal ? 'espejo' : '';
      if (!video.paused) video.classList.add('vivo');
      estable = 0; pausado = false;
      if (calentando) estado('preparando', 'Preparando la tarjeta gráfica (solo la primera vez tarda)…', 5);
      else estado('buscando', 'Mira a la cámara', 0);
    } catch (e) {
      estado('sin_camara', 'No se pudo abrir la cámara aquí (' + ((e && e.name) || e) + '). Usa la cámara del teléfono.', 0);
    }
  };
  window.__pausar = function () { pausado = true; };
  window.__reanudar = function () { estable = 0; pausado = false; estado('buscando', 'Mira a la cámara', 0); };
  // «Tomar ahora» responde SIEMPRE: si todavía no se puede, lo dice; si se está calentando la tarjeta gráfica o
  // cambiando de motor, espera a que termine y toma la foto. Nunca espera a la detección en vivo.
  window.__tomarAhora = function () {
    if (capturando) return;
    if (!listo) { estado('preparando', 'Todavía se está preparando el reconocimiento: un momento…', 0); return; }
    if (!flujo) { estado('sin_camara', 'La cámara no está abierta. Usa la cámara del teléfono.', 0); return; }
    pausado = true;
    if (!cambiando && !calentando) { capturar(); return; }
    estado('analizando', calentando ? 'Un momento: terminando de preparar la tarjeta gráfica…' : 'Un momento: cambiando de motor…', 0);
    var espera = setInterval(function () {
      if (cambiando || calentando) return;
      clearInterval(espera);
      capturar();
    }, 300);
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

  // La detección en vivo, solo para encuadrar: pequeña y con su límite. Si la tarjeta gráfica no contesta en 6 s, se
  // sigue con WebAssembly (antes se quedaba esperando para siempre y con ella la foto automática y «Tomar ahora»).
  // Nunca corre a la vez que un análisis: pelearían por el mismo procesador.
  async function ciclo() {
    if (pausado || detectando || capturando || cambiando || calentando || !listo || !flujo || video.readyState < 2) { setTimeout(ciclo, 200); return; }
    detectando = true;
    var tomar = false;
    try {
      var det = await conTiempo(faceapi.detectSingleFace(video, opcionesVivo()), calculo === 'webgl' ? 6 : (calculo === 'wasm' ? 20 : 30), 'buscar el rostro');
      if (pausado || capturando) { dibujar(null); }
      else if (!det) { estable = 0; dibujar(null); estado('buscando', 'Mira a la cámara', 0); }
      else if (det.box.width < video.videoWidth * 0.2) { estable = 0; dibujar(det, '#fbbf24'); estado('lejos', 'Acércate un poco', 0); }
      // Demasiado cerca: la cara cortada da otro descriptor y no se reconoce (26 oct 2026, la foto del usuario).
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
      if (calculo === 'webgl') { detectando = false; try { await cambiarMotor('wasm', 'la tarjeta gráfica no contestó buscando el rostro'); } catch (e2) {} }
    }
    detectando = false;
    if (tomar && !capturando) await capturar();
    setTimeout(ciclo, calculo === 'webgl' ? 150 : (calculo === 'wasm' ? 350 : 500));
  }

  // El rostro de una imagen, con sus puntos y su descriptor. La cara ya viene grande (el recuadro en vivo la pide
  // entre el 20 % y el 62 % del ancho): 320 basta y cuesta la mitad que 512; si no la encuentra, 512, el tamaño del
  // terminal web.
  async function uno(fuente) {
    diag.deteccion_en = '320';
    var det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 320, scoreThreshold: 0.4 })).withFaceLandmarks().withFaceDescriptor();
    if (!det) {
      diag.deteccion_en = '320 y 512';
      det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 512, scoreThreshold: 0.35 })).withFaceLandmarks().withFaceDescriptor();
    }
    return det || null;
  }
  // El mismo rostro en espejo, sin volver a buscarlo: el recorte alineado, volteado, y solo la red del descriptor.
  async function descriptorEspejo(fuente, det) {
    var caras = await faceapi.extractFaces(fuente, [det.alignedRect]);
    if (!caras || !caras.length) return null;
    var c = caras[0], e = document.createElement('canvas'); e.width = c.width; e.height = c.height;
    var g = e.getContext('2d'); g.translate(e.width, 0); g.scale(-1, 1); g.drawImage(c, 0, 0);
    var d = await faceapi.computeFaceDescriptor(e);
    return d ? Array.from(d) : null;
  }
  function limite() { return calculo === 'webgl' ? 25 : (calculo === 'wasm' ? 120 : 180); }
  function anotarTiempos(t0) {
    diag.analisis_ms = redondo(ahora() - t0);
    diag.deteccion_ms = redondo(tiempos.deteccion || 0);
    diag.puntos_ms = redondo(tiempos.puntos || 0);
    diag.descriptor_ms = redondo(tiempos.descriptor || 0);
  }
  // Mientras se analiza, cuántos segundos van: que se vea que avanza.
  function contar(t0) {
    return setInterval(function () {
      var s = Math.round((ahora() - t0) / 1000);
      if (s >= 3) estado('analizando', 'Analizando el rostro… ' + s + ' s' + (calculo === 'webgl' ? '' : ' (sin tarjeta gráfica)'), 0);
    }, 1000);
  }

  // La foto de la cámara. El descriptor sale de la foto TAL CUAL, que es como se enroló el padrón (`biometria.js`);
  // el del espejo (el que analiza el terminal web) va de ayuda: aquí mismo con tarjeta gráfica, y si no, cuando el
  // terminal lo pida (`__espejo`). La foto que se guarda va como se ve en pantalla (en espejo con la cámara de delante).
  async function capturar() {
    if (capturando) return;
    capturando = true;
    // La detección en vivo que esté a medias termina primero: las dos pelean por el mismo procesador.
    for (var i = 0; detectando && i < 100; i++) await dormir(50);
    var t0 = ahora();
    estado('analizando', 'Analizando el rostro…', 0);
    var cuenta = contar(t0);
    try {
      var w = video.videoWidth, h = video.videoHeight;
      diag.camara = w + '×' + h;
      var tal = document.createElement('canvas'); tal.width = w; tal.height = h;
      tal.getContext('2d').drawImage(video, 0, 0);
      var espejo = document.createElement('canvas'); espejo.width = w; espejo.height = h;
      var e = espejo.getContext('2d'); e.translate(w, 0); e.scale(-1, 1); e.drawImage(video, 0, 0);
      tiempos = {};
      var det;
      try {
        det = await conTiempo(uno(tal), limite(), 'analizar');
      } catch (err) {
        if (calculo !== 'webgl') throw err;
        estado('analizando', 'La tarjeta gráfica no responde: sigo sin ella…', 0);
        await cambiarMotor('wasm', 'la tarjeta gráfica no contestó analizando');
        tiempos = {};
        det = await conTiempo(uno(tal), limite(), 'analizar');
      }
      anotarTiempos(t0);
      if (!det) {
        diag.resultado = 'sin rostro en la foto';
        informar();
        pausado = false; estable = 0;
        estado('buscando', 'No se leyó bien el rostro: mira de frente a la cámara', 0);
        return;
      }
      var a = Array.from(det.descriptor);
      var b = calculo === 'webgl' ? await conTiempo(descriptorEspejo(tal, det), 12, 'espejo').catch(function () { return null; }) : null;
      var id = ++nCaptura;
      ultimaCaptura = { id: id, lienzo: tal, det: det, espejo: b };
      diag.resultado = 'rostro leído' + (b ? ' (y su espejo)' : '');
      informar();
      dibujar(null);
      var foto = (frontal ? espejo : tal).toDataURL('image/jpeg', 0.85).split(',')[1];
      avisar({ tipo: 'captura', id: id, descriptores: [a, b].filter(Boolean), foto: foto });
    } catch (err) {
      pausado = false;
      var msg = String((err && err.message) || err);
      diag.resultado = 'error: ' + msg;
      anotarTiempos(t0);
      informar();
      estado('buscando', 'No se pudo analizar: ' + msg, 0);
    } finally {
      clearInterval(cuenta);
      capturando = false;
    }
  }

  // La otra orientación de la última foto, si el terminal no reconoció con la primera.
  window.__espejo = async function (pedido, idCaptura) {
    try {
      var u = ultimaCaptura;
      if (!u || u.id !== idCaptura) throw new Error('esa foto ya no está');
      if (!u.espejo) {
        estado('analizando', 'Comparando con la otra orientación…', 0);
        u.espejo = await conTiempo(descriptorEspejo(u.lienzo, u.det), limite(), 'espejo');
      }
      avisar({ tipo: 'rostro', id: pedido, descriptores: u.espejo ? [u.espejo] : [] });
    } catch (err) {
      avisar({ tipo: 'rostro', id: pedido, error: String((err && err.message) || err) });
    }
  };

  // Una foto suelta (la de la cámara del teléfono, si la de aquí no arrancó).
  window.__analizar = async function (id, b64) {
    var t0 = ahora();
    try {
      var img = new Image();
      img.src = 'data:image/jpeg;base64,' + b64;
      await img.decode();
      var w = img.naturalWidth, h = img.naturalHeight;
      var tal = document.createElement('canvas'); tal.width = w; tal.height = h;
      tal.getContext('2d').drawImage(img, 0, 0);
      tiempos = {};
      var det = await conTiempo(uno(tal), limite(), 'analizar');
      anotarTiempos(t0);
      if (!det) {
        diag.resultado = 'sin rostro en la foto del teléfono';
        informar();
        avisar({ tipo: 'rostro', id: id, descriptores: [] });
        return;
      }
      var a = Array.from(det.descriptor);
      var b = calculo === 'webgl' ? await conTiempo(descriptorEspejo(tal, det), 12, 'espejo').catch(function () { return null; }) : null;
      ultimaCaptura = { id: ++nCaptura, lienzo: tal, det: det, espejo: b };
      diag.resultado = 'rostro leído (foto del teléfono)' + (b ? ' (y su espejo)' : '');
      informar();
      avisar({ tipo: 'rostro', id: id, descriptores: [a, b].filter(Boolean), captura: ultimaCaptura.id });
    } catch (err) {
      diag.resultado = 'error: ' + String((err && err.message) || err);
      anotarTiempos(t0);
      informar();
      avisar({ tipo: 'rostro', id: id, error: String((err && err.message) || err) });
    }
  };
})();
</script></body></html>''';
}
