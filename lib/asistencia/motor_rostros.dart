import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// Lo que el terminal necesita del reconocimiento: prepararse, sacar el descriptor de una foto y su vista (el
/// WebView invisible, que tiene que estar en la pantalla para que el motor corra). Las pruebas ponen uno falso.
abstract class MotorDeRostros extends ChangeNotifier {
  bool get listo;
  String? get error;

  /// Lo bajado de face-api y sus modelos la primera vez (0 a 1).
  double get progreso;

  /// Que estén los archivos (los baja si faltan, con señal) y que arranque el motor. Lanza [ApiError] o un texto.
  Future<void> preparar(Map<String, dynamic> motor);

  /// Los descriptores del rostro de la foto —tal cual y en espejo, porque el terminal web guarda las caras como se
  /// ven en la pantalla— o una lista vacía si no hay rostro.
  Future<List<List<double>>> analizar(Uint8List jpeg);

  Widget vista();
}

/// El reconocimiento en el teléfono (0.7.3): el MISMO face-api del terminal web (`@vladmandic/face-api` 1.7.15) con
/// sus tres modelos, dentro de un WebView invisible. Tiene que ser el mismo: el padrón son descriptores de face-api, y
/// otro motor daría otros números que no casarían con nadie.
///
/// Los archivos se bajan del servidor una vez (unos 8 MB, solo en los teléfonos que toman asistencia) a la carpeta
/// privada de la app, y el WebView los pide por un puente (`Motor` → `__parte`/`__fin`): una página cargada desde la
/// app no puede leer archivos con `fetch`. El puente sustituye el `fetch` de la VENTANA, no solo el de face-api
/// (`env.monkeyPatch`): el manifiesto lo pide face-api, pero los pesos (`.bin`) los pide TensorFlow con el de la
/// ventana, y con una dirección relativa en esta página revienta («Failed to parse URL», 24 oct 2026, en el
/// teléfono). Con eso reconoce sin señal, como el navegador con su service worker.
class MotorFaceApi extends MotorDeRostros {
  MotorFaceApi(this.api);

  final Api api;

  WebViewController? _web;
  Directory? _dir;
  Completer<void>? _arranque;
  final _pendientes = <int, Completer<List<List<double>>>>{};
  int _n = 0;
  bool _listo = false;
  String? _error;
  double _progreso = 0;

  @override
  bool get listo => _listo;
  @override
  String? get error => _error;
  @override
  double get progreso => _progreso;

  @override
  Widget vista() {
    final w = _web;
    return SizedBox(width: 1, height: 1, child: w == null ? const SizedBox.shrink() : WebViewWidget(controller: w));
  }

  @override
  Future<void> preparar(Map<String, dynamic> motor) async {
    if (_listo) return;
    _error = null;
    try {
      await _bajarArchivos(motor);
      final w = WebViewController();
      _web = w;
      notifyListeners(); // la vista entra en la pantalla
      final cargada = Completer<void>();
      await w.setJavaScriptMode(JavaScriptMode.unrestricted);
      await w.addJavaScriptChannel('Motor', onMessageReceived: (m) => _alMensaje(m.message));
      await w.setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!cargada.isCompleted) cargada.complete();
      }));
      await w.loadHtmlString(_pagina);
      await cargada.future.timeout(const Duration(seconds: 20));
      await w.runJavaScript(await File('${_dir!.path}/face-api.min.js').readAsString());
      _arranque = Completer<void>();
      await w.runJavaScript('__arrancar()');
      await _arranque!.future.timeout(const Duration(seconds: 120));
      _listo = true;
    } on ApiError catch (e) {
      _error = e.sinRed
          ? 'Para reconocer rostros sin señal, abre «Tomar asistencia» una vez con internet: hay que bajar el reconocimiento.'
          : e.mensaje;
      rethrow;
    } on TimeoutException {
      _error = 'El reconocimiento tardó demasiado en arrancar. Cierra y vuelve a abrir «Tomar asistencia».';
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

  void _alMensaje(String texto) {
    final m = aMapa(_decodificar(texto));
    switch (aTexto(m['tipo'])) {
      case 'archivo':
        unawaited(_servir(aInt(m['id']), aTexto(m['url'])));
      case 'listo':
        if (!(_arranque?.isCompleted ?? true)) _arranque!.complete();
      case 'error':
        if (!(_arranque?.isCompleted ?? true)) _arranque!.completeError(aTexto(m['error']));
      case 'rostro':
        final c = _pendientes.remove(aInt(m['id']));
        if (c == null) return;
        if (aTexto(m['error']).isNotEmpty) {
          c.completeError(aTexto(m['error']));
          return;
        }
        c.complete([
          for (final d in (m['descriptores'] is List ? m['descriptores'] as List : const []))
            if (d is List && d.length == 128) [for (final x in d) aNum(x)],
        ]);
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
    final f = File('${_dir?.path}/$nombre');
    if (!await f.exists()) {
      await w.runJavaScript("__falla($id,'no está $nombre')");
      return;
    }
    final b64 = base64Encode(await f.readAsBytes());
    const trozo = 512 * 1024;
    for (var i = 0; i < b64.length; i += trozo) {
      await w.runJavaScript("__parte($id,'${b64.substring(i, i + trozo > b64.length ? b64.length : i + trozo)}')");
    }
    await w.runJavaScript('__fin($id)');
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

  /// La página del motor: el puente de archivos, el arranque de los tres modelos y el análisis de una foto, con los
  /// mismos ajustes del terminal web (`asistencia/terminal.blade.php`, `analizarCanvas`).
  static const _pagina = r'''<!doctype html><html><head><meta charset="utf-8"></head><body><script>
(function () {
  var pend = {}, n = 0;
  window.__parte = function (id, t) { if (pend[id]) pend[id].partes.push(t); };
  window.__fin = function (id) { var p = pend[id]; delete pend[id]; if (p) p.res(p.partes.join('')); };
  window.__falla = function (id, e) { var p = pend[id]; delete pend[id]; if (p) p.rej(new Error(e)); };
  function pedir(url) {
    var id = ++n;
    return new Promise(function (res, rej) {
      pend[id] = { res: res, rej: rej, partes: [] };
      Motor.postMessage(JSON.stringify({ tipo: 'archivo', id: id, url: String(url) }));
    });
  }
  function bytes(b64) {
    var s = atob(b64), u = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) u[i] = s.charCodeAt(i);
    return u;
  }
  var fetchVentana = window.fetch ? window.fetch.bind(window) : null;
  // Del motor es todo lo que no va a la red ni es un dato en línea: los modelos («modelos/…»).
  function delMotor(url) { return !/^(https?|data|blob):/i.test(url); }
  async function fetchPuente(entrada, opciones) {
    var url = entrada && typeof entrada === 'object' && 'url' in entrada ? String(entrada.url) : String(entrada);
    if (!delMotor(url) && fetchVentana) return fetchVentana(entrada, opciones);
    var u = bytes(await pedir(url));
    var json = url.split('?')[0].endsWith('.json');
    return new Response(u, { status: 200, headers: { 'Content-Type': json ? 'application/json' : 'application/octet-stream' } });
  }
  window.fetch = fetchPuente;
  window.__arrancar = async function () {
    try {
      faceapi.env.monkeyPatch({ fetch: fetchPuente });
      await faceapi.nets.tinyFaceDetector.loadFromUri('modelos');
      await faceapi.nets.faceLandmark68Net.loadFromUri('modelos');
      await faceapi.nets.faceRecognitionNet.loadFromUri('modelos');
      Motor.postMessage(JSON.stringify({ tipo: 'listo', backend: faceapi.tf && faceapi.tf.getBackend ? faceapi.tf.getBackend() : '' }));
    } catch (e) {
      Motor.postMessage(JSON.stringify({ tipo: 'error', error: String((e && e.message) || e) }));
    }
  };
  async function uno(fuente) {
    var det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 512, scoreThreshold: 0.4 })).withFaceLandmarks().withFaceDescriptor();
    if (!det) det = await faceapi.detectSingleFace(fuente, new faceapi.TinyFaceDetectorOptions({ inputSize: 320, scoreThreshold: 0.35 })).withFaceLandmarks().withFaceDescriptor();
    return det ? Array.from(det.descriptor) : null;
  }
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
      var a = await uno(tal);
      var b = a ? await uno(espejo) : null;
      Motor.postMessage(JSON.stringify({ tipo: 'rostro', id: id, descriptores: [a, b].filter(Boolean) }));
    } catch (err) {
      Motor.postMessage(JSON.stringify({ tipo: 'rostro', id: id, error: String((err && err.message) || err) }));
    }
  };
})();
</script></body></html>''';
}
