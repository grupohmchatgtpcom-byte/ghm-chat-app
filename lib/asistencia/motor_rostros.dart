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

/// Una foto que tomó el motor con un rostro: sus descriptores (en espejo y tal cual) y la foto en JPEG.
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

  /// Con qué calcula: `wasm` (WebAssembly, lo normal desde la 0.8.2), `webgl` (la tarjeta gráfica) o `cpu` (el
  /// procesador, el más lento). Vacío hasta que arranca.
  String get calculo;

  /// Cuánto lleva la preparación (0 a 1), para la barra; null cuando ya está lista.
  double? get avance;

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

  Widget vista();
}

/// El reconocimiento en el teléfono: el MISMO face-api del terminal web (`@vladmandic/face-api` 1.7.15) con sus tres
/// modelos, en un WebView. Tiene que ser el mismo: el padrón son descriptores de face-api, y otro motor daría otros
/// números que no casarían con nadie.
///
/// - **El WebView está a la vista y con la cámara** (24 oct 2026). En la 0.7.3 era un WebView de 1 × 1 escondido y
///   Android no le daba la tarjeta gráfica: un análisis pasaba del minuto («tardó demasiado», en el teléfono). Visible,
///   face-api corre con WebGL como en el navegador, y la persona ve el recuadro y lo que pasa.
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
  Widget vista() {
    final w = _web;
    return w == null ? const SizedBox.shrink() : WebViewWidget(controller: w);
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
        // La tarjeta gráfica no respondió y la página siguió con el procesador.
        _calculo = aTexto(m['backend']);
        notifyListeners();
      case 'captura':
        final foto = _bytes(aTexto(m['foto']));
        final d = _descriptores(m['descriptores']);
        if (foto != null && d.isNotEmpty) {
          _estado('pausa', 'Rostro capturado');
          alCapturar?.call(d, foto);
        } else {
          unawaited(reanudar());
        }
      case 'rostro':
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
    return c.future.timeout(const Duration(seconds: 60), onTimeout: () {
      _pendientes.remove(id);
      throw 'El reconocimiento tardó demasiado. Toma la foto otra vez.';
    });
  }

  /// La página del motor: la cámara con el recuadro, el puente de archivos, el arranque de los tres modelos (con un
  /// calentamiento, para que la primera cara no espere a que se compile la tarjeta gráfica) y el análisis, con los
  /// mismos ajustes del terminal web (`asistencia/terminal.blade.php`, `analizarCanvas`): la cara se lee en el lienzo
  /// EN ESPEJO, como allá, y también tal cual.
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
  var listo = false, pausado = true, detectando = false, capturando = false, cambiando = false, estable = 0, flujo = null, frontal = true, ultimo = '', calculo = '';
  var PASOS = 5;
  function estado(fase, texto, paso) {
    var k = fase + '|' + texto; if (k === ultimo) return; ultimo = k;
    avisar({ tipo: 'estado', fase: fase, aviso: texto, paso: paso || 0, pasos: PASOS });
  }
  video.addEventListener('playing', function () { video.classList.add('vivo'); });

  // Cada paso con su límite: si se queda, se dice DÓNDE, en vez de girar para siempre.
  function conTiempo(promesa, segundos, paso) {
    return Promise.race([promesa, new Promise(function (_, rej) {
      setTimeout(function () { rej(new Error('se quedó en «' + paso + '» más de ' + segundos + ' s')); }, segundos * 1000);
    })]);
  }

  // La tarjeta gráfica prepara un programa por cada operación la primera vez, y dentro de un WebView eso puede tardar
  // minutos («calentando» sin fin en la 0.7.7). Con las formas como parámetros, prepara muchos menos.
  try { faceapi.tf.env().set('WEBGL_USE_SHAPES_UNIFORMS', true); } catch (e) {}

  // ¿Responde rápido la tarjeta gráfica? Una convolución pequeña con su lectura: en un teléfono que va bien son
  // décimas de segundo. Si tarda o no contesta, el procesador, que no necesita calentar nada.
  async function webglRapida() {
    var tf = faceapi.tf;
    if (!(await tf.setBackend('webgl'))) return false;
    await tf.ready();
    var t0 = performance.now();
    var x = tf.randomNormal([1, 96, 96, 3]), k = tf.randomNormal([3, 3, 3, 16]);
    var y = tf.relu(tf.conv2d(x, k, 1, 'same'));
    await y.data();
    tf.dispose([x, k, y]);
    return performance.now() - t0 < 2500;
  }
  // WebAssembly primero (26 oct 2026): con el procesador, un análisis pasaba de 45 s en un teléfono normal. Sus dos
  // archivos van dentro de la app y llegan por el puente (`_servir`); sin hilos, que el WebView no los permite.
  async function probarWasm() {
    var tf = faceapi.tf;
    if (typeof tf.setWasmPaths !== 'function') return false;
    try { tf.env().set('WASM_HAS_MULTITHREAD_SUPPORT', false); } catch (e) {}
    tf.setWasmPaths('https://terminal.ghm.local/wasm/');
    if (!(await tf.setBackend('wasm'))) return false;
    await tf.ready();
    var x = tf.randomNormal([1, 64, 64, 3]), k = tf.randomNormal([3, 3, 3, 8]);
    var y = tf.conv2d(x, k, 1, 'same');
    await y.data();
    tf.dispose([x, k, y]);
    return true;
  }
  async function elegirMotor() {
    try { if (await conTiempo(probarWasm(), 25, 'preparar WebAssembly')) return 'wasm'; } catch (e) {}
    try { if (await conTiempo(webglRapida(), 8, 'probar la tarjeta gráfica')) return 'webgl'; } catch (e) {}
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

  // La tarjeta gráfica no respondió: el procesador, con los modelos cargados otra vez (los de la tarjeta se quedan
  // donde están; leerlos de vuelta podría colgarse igual).
  async function alProcesador() {
    if (calculo === 'cpu') return;
    cambiando = true;
    try {
      calculo = 'cpu';
      await faceapi.tf.setBackend('cpu');
      await faceapi.tf.ready();
      await cargarModelos(true);
      avisar({ tipo: 'motor', backend: 'cpu' });
    } finally { cambiando = false; }
  }

  // La primera pasada de cada red prepara sus programas: mejor con la cámara ya abierta que con la primera cara.
  async function calentar() {
    var t = document.createElement('canvas'); t.width = 160; t.height = 160;
    await faceapi.detectSingleFace(t, new faceapi.TinyFaceDetectorOptions({ inputSize: 160, scoreThreshold: 0.5 }));
    await faceapi.nets.faceLandmark68Net.detectLandmarks(t);
    await faceapi.computeFaceDescriptor(t);
  }

  window.__arrancar = async function () {
    try {
      estado('preparando', 'Preparando: motor de cálculo…', 1);
      calculo = await elegirMotor();
      await cargarModelos(false);
      estado('preparando', 'Abriendo la cámara…', 5);
      listo = true;
      avisar({ tipo: 'listo', backend: calculo });
      setTimeout(ciclo, 200);
      // Se calienta en segundo plano, con la cámara ya abierta. Si la tarjeta gráfica no termina en 25 s, procesador.
      (async function () {
        try { await conTiempo(calentar(), calculo === 'webgl' ? 25 : 60, 'calentar'); }
        catch (e) { if (calculo === 'webgl') { try { await alProcesador(); } catch (e2) {} } }
      })();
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
      estado('buscando', 'Mira a la cámara', 0);
    } catch (e) {
      estado('sin_camara', 'No se pudo abrir la cámara aquí (' + ((e && e.name) || e) + '). Usa la cámara del teléfono.', 0);
    }
  };
  window.__pausar = function () { pausado = true; };
  window.__reanudar = function () { estable = 0; pausado = false; estado('buscando', 'Mira a la cámara', 0); };
  // «Tomar ahora» responde SIEMPRE: si todavía no se puede, lo dice; si se está pasando al procesador, espera a que
  // termine y toma la foto. Nunca espera a la detección en vivo (que puede estar colgada en la tarjeta gráfica).
  window.__tomarAhora = function () {
    if (capturando) return;
    if (!listo) { estado('preparando', 'Todavía se está preparando el reconocimiento: un momento…', 0); return; }
    if (!flujo) { estado('sin_camara', 'La cámara no está abierta. Usa la cámara del teléfono.', 0); return; }
    pausado = true;
    if (!cambiando) { capturar(); return; }
    estado('analizando', 'Un momento: cambiando al procesador…', 0);
    var espera = setInterval(function () {
      if (cambiando) return;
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

  // La detección en vivo, con su límite: si la tarjeta gráfica no contesta en 6 s, se sigue con el procesador (antes
  // se quedaba esperando para siempre y con ella la foto automática y «Tomar ahora»).
  async function ciclo() {
    if (pausado || detectando || capturando || cambiando || !listo || !flujo || video.readyState < 2) { setTimeout(ciclo, 200); return; }
    detectando = true;
    var tomar = false;
    try {
      var det = await conTiempo(
        faceapi.detectSingleFace(video, new faceapi.TinyFaceDetectorOptions({ inputSize: calculo === 'cpu' ? 160 : 224, scoreThreshold: 0.5 })),
        calculo === 'webgl' ? 6 : 12, 'buscar el rostro');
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
      if (calculo === 'webgl') { try { await alProcesador(); } catch (e2) {} }
    }
    detectando = false;
    if (tomar && !capturando) await capturar();
    setTimeout(ciclo, calculo === 'cpu' ? 350 : 150);
  }

  async function uno(fuente) {
    var det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 512, scoreThreshold: 0.4 })).withFaceLandmarks().withFaceDescriptor();
    if (!det) det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 320, scoreThreshold: 0.35 })).withFaceLandmarks().withFaceDescriptor();
    return det ? Array.from(det.descriptor) : null;
  }

  // La foto de la cámara: en espejo (como el terminal web y como se ve) y, con tarjeta gráfica, también tal cual. Si
  // la tarjeta gráfica se cuelga analizando, se sigue con el procesador y se repite sola.
  async function capturar() {
    if (capturando) return;
    capturando = true;
    estado('analizando', 'Analizando el rostro…', 0);
    try {
      var w = video.videoWidth, h = video.videoHeight;
      var espejo = document.createElement('canvas'); espejo.width = w; espejo.height = h;
      var e = espejo.getContext('2d'); e.translate(w, 0); e.scale(-1, 1); e.drawImage(video, 0, 0);
      var tal = document.createElement('canvas'); tal.width = w; tal.height = h;
      tal.getContext('2d').drawImage(video, 0, 0);
      var principal = frontal ? espejo : tal, otra = frontal ? tal : espejo;
      var a;
      try {
        a = await conTiempo(uno(principal), calculo === 'webgl' ? 20 : (calculo === 'wasm' ? 40 : 90), 'analizar');
      } catch (err) {
        if (calculo !== 'webgl') throw err;
        estado('analizando', 'La tarjeta gráfica no responde: sigo con el procesador…', 0);
        await alProcesador();
        a = await conTiempo(uno(principal), 90, 'analizar');
      }
      // La otra orientación solo si el motor es rápido: es una ayuda, no hace falta (el terminal web no la usa).
      var b = a && calculo !== 'cpu' ? await conTiempo(uno(otra), 12, 'analizar').catch(function () { return null; }) : null;
      if (!a) {
        capturando = false; pausado = false; estable = 0;
        estado('buscando', 'No se leyó bien el rostro: mira de frente a la cámara', 0);
        return;
      }
      dibujar(null);
      var foto = principal.toDataURL('image/jpeg', 0.85).split(',')[1];
      avisar({ tipo: 'captura', descriptores: [a, b].filter(Boolean), foto: foto });
    } catch (err) {
      pausado = false;
      estado('buscando', 'No se pudo analizar: ' + ((err && err.message) || err), 0);
    }
    capturando = false;
  }

  // Una foto suelta (la de la cámara del teléfono, si la de aquí no arrancó).
  window.__analizar = async function (id, b64) {
    try {
      var img = new Image();
      img.src = 'data:image/jpeg;base64,' + b64;
      await img.decode();
      var w = img.naturalWidth, h = img.naturalHeight;
      var tal = document.createElement('canvas'); tal.width = w; tal.height = h;
      tal.getContext('2d').drawImage(img, 0, 0);
      var espejo = document.createElement('canvas'); espejo.width = w; espejo.height = h;
      var e = espejo.getContext('2d'); e.translate(w, 0); e.scale(-1, 1); e.drawImage(img, 0, 0);
      var a = await conTiempo(uno(tal), calculo === 'webgl' ? 20 : (calculo === 'wasm' ? 40 : 90), 'analizar');
      var b = a && calculo !== 'cpu' ? await conTiempo(uno(espejo), 12, 'analizar').catch(function () { return null; }) : null;
      avisar({ tipo: 'rostro', id: id, descriptores: [a, b].filter(Boolean) });
    } catch (err) {
      avisar({ tipo: 'rostro', id: id, error: String((err && err.message) || err) });
    }
  };
})();
</script></body></html>''';
}
