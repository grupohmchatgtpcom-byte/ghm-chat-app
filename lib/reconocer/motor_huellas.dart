import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/util.dart';
import 'huellas.dart';

/// La versión de TensorFlow.js del modelo (`HuellasDeFotos::TFJS`): la de `public/assets/reconocer/tfjs-<versión>/` y la de los
/// WebAssembly que van dentro de la app (`assets/wasm`, los mismos bytes).
const tfjsHuellas = '4.22.0';

/// El recuadro de la cámara en la toma: su centro ([cx], [cy]) y su [lado], en fracciones de la imagen que se veía (el
/// lado, del ancho), y la proporción de esa imagen ([aspecto], ancho / alto). La página lo pasa a los píxeles de la foto,
/// que puede tener otra proporción (16:9 la vista, 4:3 la foto): las dos son el centro del mismo sensor.
class CuadroDeToma {
  const CuadroDeToma({this.cx = 0.5, this.cy = 0.5, required this.lado, required this.aspecto});

  final double cx;
  final double cy;
  final double lado;
  final double aspecto;

  Map<String, double> aMapa() => {'cx': cx, 'cy': cy, 'lado': lado, 'aspecto': aspecto};
}

/// Las huellas de una toma (una por recorte) y el recorte que se miró, en JPEG pequeño («Tu foto» de la carta).
typedef HuellasDeToma = ({List<Float32List> vectores, Uint8List? recorte});

/// El motor que saca la huella de una foto. Tiene que ser el MISMO cálculo que las del servidor (`huella_producto.js` de la
/// web), o los parecidos no valen nada: [MotorHuellaWeb] lo corre tal cual. Las pruebas ponen uno falso
/// ([motorDeHuellasDePrueba]).
abstract class MotorDeHuellas extends ChangeNotifier {
  /// `nada`, `cargando`, `listo` o `error`.
  String get estado;

  /// Por qué no arrancó (con [estado] `error`).
  String get error;

  /// Cuánto lleva lo que se baja la primera vez (0 a 1); null mientras arranca sin saber cuánto falta.
  double? get avance;

  /// Con qué calcula: `wasm` o `cpu`.
  String get calculo;

  bool get listo => estado == 'listo';

  /// Que esté todo (lo baja la primera vez, con señal) y que arranque. Varias llamadas a la vez esperan la misma.
  Future<void> preparar();

  /// Las huellas de la toma de la cámara: el [cuadro] en cada una de las [escalas], normalizadas.
  Future<HuellasDeToma> huellasDeToma(Uint8List jpeg, {required CuadroDeToma cuadro, List<double> escalas = escalasReconocer});

  /// La huella de una foto entera (el cuadrado del centro), en el texto que guarda el servidor (int8 en base64): la de las
  /// fotos de «Códigos de barras».
  Future<String> huellaDeFoto(Uint8List jpeg);
}

/// Las pruebas ponen aquí su motor: el de verdad necesita el WebView de Android.
@visibleForTesting
MotorDeHuellas? motorDeHuellasDePrueba;

MotorHuellaWeb? _motor;

/// El motor de la app: uno solo, que se queda preparado mientras se usa (la segunda foto ya no espera nada).
MotorDeHuellas motorDeHuellas(Api api) => motorDeHuellasDePrueba ?? ((_motor ??= MotorHuellaWeb(api))..api = api);

/// El WebView del motor mientras existe: [ConMotorDeHuellas] lo pone debajo de toda la app.
final vistaDelMotorDeHuellas = ValueNotifier<WebViewController?>(null);

/// Debajo de todas las pantallas, el WebView del motor (4 × 4 px, tapado por ellas): así queda pegado a la ventana de
/// Android aunque se cambie de pantalla mientras calcula (las fotos de «Códigos de barras» se miden después de guardar).
/// Sin motor, nada.
class ConMotorDeHuellas extends StatelessWidget {
  const ConMotorDeHuellas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: 0,
          top: 0,
          width: 4,
          height: 4,
          child: ValueListenableBuilder<WebViewController?>(
            valueListenable: vistaDelMotorDeHuellas,
            builder: (context, w, _) => w == null ? const SizedBox.shrink() : IgnorePointer(child: ExcludeSemantics(child: WebViewWidget(controller: w))),
          ),
        ),
        child,
      ],
    );
  }
}

/// El cálculo de la web dentro de la app: `huella_producto.js` con TensorFlow.js 4.22.0 y MobileNet V3 Small en un
/// WebView sin pantalla, bajados de las MISMAS direcciones públicas del sistema (`/js/huella_producto.js`,
/// `/assets/reconocer/…`). La receta es la del servidor sin copiarla: medido en un Chromium con la misma página y el mismo
/// puente, con 283 fotos de producción, el coseno contra sus huellas va de 0,9984 a 1 (mediana 0,9994).
///
/// - **WebAssembly, nunca la tarjeta gráfica**: `webgl` va vacío, así que `huella_producto.js` elige WebAssembly (y si no, el
///   procesador). Dentro del WebView de una app, face-api se colgaba en la tarjeta gráfica («Tomar asistencia»). Los dos
///   `.wasm` van dentro de la app (`assets/wasm`, los de npm 4.22.0, iguales a los del servidor).
/// - **Lienzos de procesador**: todos los `getContext('2d')` llevan `willReadFrequently`, que deja el lienzo fuera de la
///   tarjeta gráfica (leerlo allí espera a la GPU, que en el WebView va lentísima). Es lo único que mueve el resultado, y
///   poco: sin eso, 1,0000; con eso, 0,9984 la peor de 283.
/// - **Nada va a la red desde la página**: la app baja los archivos una vez (unos 4 MB, `api.descargar`, que reconoce la
///   página del anti-bots) a la carpeta de esta versión del modelo, y el WebView los pide por el puente (`Huella` →
///   `__parte`/`__fin`), como el motor de rostros. Los scripts se ejecutan con `runJavaScript` y se marcan cargados
///   (`__listo`): `script()` de `huella_producto.js` los da por listos y no los busca.
/// - **La página tiene una dirección https inventada** ([_origen]): a ella no se pide nada.
class MotorHuellaWeb extends MotorDeHuellas {
  MotorHuellaWeb(this.api);

  Api api;

  static const _origen = 'https://huella.ghm.local/';

  /// Lo que se baja la primera vez y lo que pesa más o menos (para la barra): los scripts de TensorFlow, la receta y el
  /// modelo. Los pesos se leen de `model.json`.
  static const _scripts = [('tf/core', 'tf-core.min.js'), ('tf/converter', 'tf-converter.min.js'), ('tf/wasm', 'tf-backend-wasm.min.js'), ('tf/cpu', 'tf-backend-cpu.min.js')];
  static const _pesos = {
    'tf-core.min.js': 294,
    'tf-converter.min.js': 323,
    'tf-backend-wasm.min.js': 150,
    'tf-backend-cpu.min.js': 132,
    'huella_producto.js': 15,
    'model.json': 166,
  };

  WebViewController? _web;
  Directory? _dir;
  Future<void>? _preparando;
  Completer<void>? _arranque;
  final _pendientes = <int, Completer<Map<String, dynamic>>>{};
  int _n = 0;
  int _ocupado = 0;
  String _estado = 'nada';
  String _error = '';
  double? _avance;
  String _calculo = '';
  Timer? _ocio;

  @override
  String get estado => _estado;
  @override
  String get error => _error;
  @override
  double? get avance => _estado == 'listo' ? null : _avance;
  @override
  String get calculo => _calculo;

  void _poner(String estado, {String error = '', double? avance}) {
    _estado = estado;
    _error = error;
    _avance = avance;
    notifyListeners();
  }

  @override
  Future<void> preparar() {
    if (_estado == 'listo' && _web != null) return Future.value();
    return _preparando ??= _preparar().whenComplete(() => _preparando = null);
  }

  Future<void> _preparar() async {
    _poner('cargando', avance: 0);
    try {
      await _bajarArchivos();
      _poner('cargando');
      final w = WebViewController();
      await w.setJavaScriptMode(JavaScriptMode.unrestricted);
      await w.addJavaScriptChannel('Huella', onMessageReceived: (m) => _alMensaje(m.message));
      final cargada = Completer<void>();
      await w.setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
        if (!cargada.isCompleted) cargada.complete();
      }));
      _web = w;
      vistaDelMotorDeHuellas.value = w;
      await w.loadHtmlString(_paginaDelMotor(), baseUrl: _origen);
      await cargada.future.timeout(const Duration(seconds: 20), onTimeout: () => throw 'no cargó la página del reconocimiento');
      final dir = _dir!;
      for (final (src, archivo) in _scripts) {
        await w.runJavaScript('${await File('${dir.path}/$archivo').readAsString()}\n;void 0;');
        await w.runJavaScript("__listo('$src')");
      }
      await w.runJavaScript('${await File('${dir.path}/huella_producto.js').readAsString()}\n;void 0;');
      _arranque = Completer<void>();
      // Calentado para 3 a la vez: los recortes de la cámara.
      await w.runJavaScript('__arrancar(3)');
      await _arranque!.future.timeout(const Duration(minutes: 2));
      _poner('listo');
      _tocarOcio();
    } on ApiError catch (e) {
      _soltar(notificar: false);
      _poner('error',
          error: e.motivo == 'verificacion'
              ? 'El servidor está verificando la conexión: toca «Reintentar» en un momento.'
              : (e.sinRed ? 'Para reconocer sin señal, ábrelo una vez con internet: hay que bajar el reconocimiento (unos 4 MB).' : e.mensaje));
      rethrow;
    } on TimeoutException {
      _soltar(notificar: false);
      _poner('error', error: 'El reconocimiento tardó demasiado en arrancar. Toca «Reintentar».');
      throw _error;
    } catch (e) {
      _soltar(notificar: false);
      _poner('error', error: 'No arrancó el reconocimiento: $e');
      rethrow;
    }
  }

  /// La carpeta de esta versión del modelo, de la receta y de TensorFlow: lo que ya está no se vuelve a bajar.
  Future<void> _bajarArchivos() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/reconocer/$modeloHuellas-v$versionHuellas-tfjs$tfjsHuellas');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    final tf = '$servidor/assets/reconocer/tfjs-$tfjsHuellas';
    final modelo = '$servidor/assets/reconocer/$modeloHuellas';
    final archivos = <(String, String)>[
      for (final (_, a) in _scripts) (a, '$tf/$a'),
      ('huella_producto.js', '$servidor/js/huella_producto.js'),
      ('model.json', '$modelo/model.json'),
    ];
    final total = _pesos.values.fold<int>(0, (a, b) => a + b) + 3047;
    var hecho = 0;
    Future<void> uno(String nombre, String url, int peso) async {
      final f = File('${dir.path}/$nombre');
      if (!await f.exists() || await f.length() == 0) {
        await api.descargar(url, f, alProgreso: (x) => _poner('cargando', avance: (hecho + x * peso) / total));
      }
      hecho += peso;
      _poner('cargando', avance: hecho / total);
    }

    for (final (nombre, url) in archivos) {
      await uno(nombre, url, _pesos[nombre] ?? 100);
    }
    // Los pesos del modelo: los que nombra su `model.json`.
    List<String> shards;
    try {
      final m = jsonDecode(await File('${dir.path}/model.json').readAsString());
      shards = [
        for (final g in (m is Map && m['weightsManifest'] is List ? m['weightsManifest'] as List : const []))
          for (final p in (g is Map && g['paths'] is List ? g['paths'] as List : const [])) aTexto(p),
      ].where((p) => p.isNotEmpty && !p.contains('/') && !p.contains('..')).toList();
    } catch (_) {
      shards = const [];
    }
    if (shards.isEmpty) {
      try {
        await File('${dir.path}/model.json').delete();
      } catch (_) {}
      throw ApiError(0, 'El modelo del reconocimiento llegó incompleto. Toca «Reintentar».');
    }
    for (final s in shards) {
      await uno(s, '$modelo/$s', 3047 ~/ shards.length);
    }
  }

  void _alMensaje(String texto) {
    Map<String, dynamic> m;
    try {
      m = aMapa(jsonDecode(texto));
    } catch (_) {
      return;
    }
    switch (aTexto(m['tipo'])) {
      case 'archivo':
        unawaited(_servir(aInt(m['id']), aTexto(m['url'])));
      case 'listo':
        _calculo = aTexto(m['motor']);
        if (!(_arranque?.isCompleted ?? true)) _arranque!.complete();
      case 'error':
        if (!(_arranque?.isCompleted ?? true)) _arranque!.completeError(aTexto(m['error']));
      case 'huellas':
        final c = _pendientes.remove(aInt(m['id']));
        if (c != null && !c.isCompleted) c.complete(m);
    }
  }

  /// Un archivo que pidió TensorFlow, en trozos de base64 (un `runJavaScript` enorme se atraganta): los WebAssembly de
  /// la app, y el modelo de la carpeta bajada.
  Future<void> _servir(int id, String url) async {
    final w = _web;
    if (w == null) return;
    final nombre = url.split('?').first.split('/').last;
    Uint8List? datos;
    try {
      if (nombre.endsWith('.wasm')) {
        final b = await rootBundle.load('assets/wasm/$nombre');
        datos = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
      } else if (!nombre.contains('..')) {
        final f = File('${_dir?.path}/$nombre');
        if (await f.exists()) datos = await f.readAsBytes();
      }
    } catch (_) {
      datos = null;
    }
    try {
      if (datos == null) {
        await w.runJavaScript("__falla($id,'no está $nombre')");
        return;
      }
      final b64 = base64Encode(datos);
      const trozo = 512 * 1024;
      for (var i = 0; i < b64.length; i += trozo) {
        await w.runJavaScript("__parte($id,'${b64.substring(i, math.min(i + trozo, b64.length))}')");
      }
      await w.runJavaScript('__fin($id)');
    } catch (_) {
      // El WebView ya no está: quien esperaba se entera por su tiempo.
    }
  }

  @override
  Future<HuellasDeToma> huellasDeToma(Uint8List jpeg, {required CuadroDeToma cuadro, List<double> escalas = escalasReconocer}) async {
    final r = await _medir(jpeg, (id) => '__toma($id,${jsonEncode(cuadro.aMapa())},${jsonEncode(escalas)})');
    final vs = [for (final v in (r['vectores'] is List ? r['vectores'] as List : const [])) huellaDeFloat32(aTexto(v))];
    if (vs.length != escalas.length || vs.any((v) => v == null)) throw 'La huella no salió completa: toma la foto otra vez.';
    Uint8List? recorte;
    try {
      final t = aTexto(r['recorte']);
      recorte = t.isEmpty ? null : base64Decode(t);
    } catch (_) {
      recorte = null;
    }
    return (vectores: [for (final v in vs) v!], recorte: recorte);
  }

  @override
  Future<String> huellaDeFoto(Uint8List jpeg) async {
    final r = await _medir(jpeg, (id) => '__huellas($id,[1],true)');
    final vs = r['vectores'] is List ? r['vectores'] as List : const [];
    final t = vs.isEmpty ? '' : aTexto(vs.first);
    if (huellaDeTexto(t) == null) throw 'La huella no salió completa.';
    return t;
  }

  /// Manda la foto en trozos y pide la cuenta. Si tarda demasiado, el WebView se suelta: el siguiente uso arranca otro.
  Future<Map<String, dynamic>> _medir(Uint8List jpeg, String Function(int id) orden) async {
    await preparar();
    final w = _web;
    if (w == null) throw 'El reconocimiento no está listo.';
    final id = ++_n;
    final c = Completer<Map<String, dynamic>>();
    _pendientes[id] = c;
    _ocupado++;
    _ocio?.cancel();
    try {
      final b64 = base64Encode(jpeg);
      const trozo = 512 * 1024;
      for (var i = 0; i < b64.length; i += trozo) {
        await w.runJavaScript("__foto($id,'${b64.substring(i, math.min(i + trozo, b64.length))}')");
      }
      await w.runJavaScript(orden(id));
      final r = await c.future.timeout(const Duration(seconds: 60));
      if (aTexto(r['error']).isNotEmpty) throw aTexto(r['error']);
      return r;
    } on TimeoutException {
      _soltar();
      throw 'El reconocimiento tardó demasiado: toma la foto otra vez.';
    } on PlatformException catch (e) {
      _soltar();
      throw 'El reconocimiento se cerró (${e.message ?? e.code}): toma la foto otra vez.';
    } finally {
      _pendientes.remove(id);
      _ocupado--;
      _tocarOcio();
    }
  }

  /// Diez minutos sin usarse, el WebView se suelta (con TensorFlow ocupa memoria): el próximo uso lo vuelve a arrancar,
  /// con lo bajado ya en el teléfono.
  void _tocarOcio() {
    _ocio?.cancel();
    if (_web == null) return;
    _ocio = Timer(const Duration(minutes: 10), () {
      if (_ocupado > 0 || _preparando != null) {
        _tocarOcio();
        return;
      }
      _soltar();
    });
  }

  void _soltar({bool notificar = true}) {
    _ocio?.cancel();
    _ocio = null;
    for (final c in _pendientes.values) {
      if (!c.isCompleted) c.completeError('El reconocimiento se cerró.');
    }
    _pendientes.clear();
    if (vistaDelMotorDeHuellas.value == _web) vistaDelMotorDeHuellas.value = null;
    _web = null;
    _calculo = '';
    if (_estado == 'listo') _estado = 'nada';
    if (notificar) notifyListeners();
  }

  String _paginaDelMotor() => paginaDelMotorDeHuellas
      .replaceAll('__MODELO__', modeloHuellas)
      .replaceAll('__VERSION__', '$versionHuellas')
      .replaceAll('__DIM__', '$dimHuellas');
}

/// El nombre del archivo de la dirección de una foto (`archivoDe` de la web): `…/uploads/productos_fotos/<archivo>`.
String archivoDeLaFoto(String url) {
  final m = RegExp(r'/([^/?#]+)(?:[?#].*)?$').firstMatch(url.trim());
  if (m == null) return '';
  try {
    return Uri.decodeComponent(m.group(1)!);
  } catch (_) {
    return m.group(1)!;
  }
}

/// Las huellas de las fotos que se acaban de guardar en «Códigos de barras» (`trasGuardarCodigos` de la web, 12 nov
/// 2026): se calculan con el MISMO motor de «Reconocer» y se mandan al servidor (`codigos-barras/huellas`, hasta 30), sin
/// estorbar: si algo falla, esa foto queda para «Preparar el reconocimiento» del Admin. [nuevas]: las que se subieron (su
/// orden y su archivo en el teléfono, el mismo que se mandó); [producto]: la ficha que devolvió el guardado, cuya
/// `fotos_lista` dice con qué archivo quedó cada una en el servidor. Devuelve cuántas guardó el servidor.
Future<int> mandarHuellasDeFotos(Api api, int productoId, List<({int orden, String ruta})> nuevas, Map<String, dynamic> producto) async {
  try {
    final enServidor = {for (final f in aListaDeMapas(producto['fotos_lista'])) aInt(f['orden']): archivoDeLaFoto(aTexto(f['url']))};
    final motor = motorDeHuellas(api);
    final huellas = <Map<String, dynamic>>[];
    for (final n in nuevas) {
      final archivo = enServidor[n.orden] ?? '';
      if (archivo.isEmpty) continue;
      try {
        final vector = await motor.huellaDeFoto(await File(n.ruta).readAsBytes());
        huellas.add({'producto': productoId, 'orden': n.orden, 'archivo': archivo, 'modelo': modeloHuellas, 'version': versionHuellas, 'vector': vector});
      } catch (_) {
        // Esa foto se prepara después.
      }
    }
    if (huellas.isEmpty) return 0;
    final r = exigirExito(await api.postJson('/codigos-barras/huellas', {'huellas': huellas.take(30).toList()}));
    return aInt(r['guardadas']);
  } catch (_) {
    return 0;
  }
}

/// La página del motor (la prueba del banco la lee de aquí, para medir ESTA). El puente de archivos, los lienzos de
/// procesador, la configuración de `HuellasDeFotos::config()` con lo que da la app y lo que la app le pide: `__huellas` (una
/// foto entera, el cuadrado del centro en cada escala) y `__toma` (la toma de la cámara: el recuadro, en cada escala, y su
/// recorte en pequeño).
const paginaDelMotorDeHuellas = r'''<!doctype html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"></head><body><script>
(function () {
  'use strict';
  // ── El puente con la app: los archivos que pide TensorFlow (el modelo, sus pesos, el WebAssembly) ──
  var pend = {}, n = 0;
  window.__parte = function (id, t) { if (pend[id]) pend[id].partes.push(t); };
  window.__fin = function (id) { var p = pend[id]; delete pend[id]; if (p) p.res(p.partes.join('')); };
  window.__falla = function (id, e) { var p = pend[id]; delete pend[id]; if (p) p.rej(new Error(e)); };
  function avisar(o) { Huella.postMessage(JSON.stringify(o)); }
  function pedir(url) {
    var id = ++n;
    return new Promise(function (res, rej) { pend[id] = { res: res, rej: rej, partes: [] }; avisar({ tipo: 'archivo', id: id, url: String(url) }); });
  }
  function bytes(b64) {
    var s = atob(b64), u = new Uint8Array(s.length);
    for (var i = 0; i < s.length; i++) u[i] = s.charCodeAt(i);
    return u;
  }
  function texto64(u8) {
    var t = '';
    for (var i = 0; i < u8.length; i += 0x2000) t += String.fromCharCode.apply(null, u8.subarray(i, i + 0x2000));
    return btoa(t);
  }
  // Esta página no va a la red: todo lo que pide TensorFlow (con el `fetch` de la VENTANA) lo da la app.
  window.fetch = function (entrada) {
    var url = entrada && typeof entrada === 'object' && 'url' in entrada ? String(entrada.url) : String(entrada);
    return pedir(url).then(function (b64) {
      var limpia = url.split('?')[0];
      var tipo = /\.json$/.test(limpia) ? 'application/json' : (/\.wasm$/.test(limpia) ? 'application/wasm' : 'application/octet-stream');
      return new Response(bytes(b64), { status: 200, headers: { 'Content-Type': tipo } });
    });
  };
  // Lienzos de procesador: con `willReadFrequently` desde el primer getContext, leerlos no espera a la tarjeta gráfica,
  // que dentro del WebView de una app va lentísima (lo que aprendió «Tomar asistencia», 26 oct 2026).
  var getContext = HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.getContext = function (tipo, op) {
    if (tipo === '2d') op = Object.assign({}, op || {}, { willReadFrequently: true });
    return getContext.call(this, tipo, op);
  };
  // La configuración de `HuellasDeFotos::config()`, con lo que da la app. Sin WebGL a propósito (`webgl` vacío): dentro
  // del WebView la tarjeta gráfica colgaba a face-api; `huella_producto.js` pasa entonces a WebAssembly, y si no, al
  // procesador. Los scripts los carga la app antes (`__listo`): `script()` de huella_producto.js los da por cargados.
  window.HUELLA_CFG = {
    modelo: '__MODELO__', version: __VERSION__, dim: __DIM__, lado: 224,
    modelo_url: 'https://huella.ghm.local/modelo/model.json',
    tf: { core: 'tf/core', converter: 'tf/converter', webgl: '', wasm: 'tf/wasm', cpu: 'tf/cpu', wasm_dir: 'https://huella.ghm.local/wasm/' },
    guardar: null
  };
  window.__listo = function (src) {
    var s = document.createElement('script');
    s.dataset.huella = src;
    s.dataset.listo = '1';
    document.head.appendChild(s);
  };
  window.__arrancar = function (lote) {
    var H = window.HuellaProducto;
    if (!H) { avisar({ tipo: 'error', error: 'falta huella_producto.js' }); return; }
    H.cargar(null, lote).then(function (r) {
      avisar({ tipo: 'listo', motor: r.motor, ms: r.ms, tiempos: H.tiempos() });
    }, function (e) {
      avisar({ tipo: 'error', error: String((e && e.message) || e) });
    });
  };
  // Una foto en JPEG llega en trozos de base64 (`__foto`) y se mide con la MISMA receta de la web: la imagen (con su
  // giro), el cuadrado del centro de la foto o del recuadro en cada escala, a 224 en dos pasos.
  var fotos = {};
  window.__foto = function (id, parte) { (fotos[id] = fotos[id] || []).push(parte); };
  function imagen(id) {
    var datos = bytes((fotos[id] || []).join(''));
    delete fotos[id];
    return window.HuellaProducto.imagen(new Blob([datos], { type: 'image/jpeg' }));
  }
  function enFloat(v) { return texto64(new Uint8Array(v.buffer, v.byteOffset, v.byteLength)); }
  function fallo(id) { return function (e) { avisar({ tipo: 'huellas', id: id, error: String((e && e.message) || e) }); }; }
  // Una foto entera: `texto`, en int8 (lo que guarda el servidor, `aTexto`); si no, en float32.
  window.__huellas = function (id, escalas, texto) {
    var H = window.HuellaProducto, t0 = performance.now();
    imagen(id).then(function (im) { return H.huellas(im, { escalas: escalas }); }).then(function (vs) {
      avisar({ tipo: 'huellas', id: id, ms: Math.round(performance.now() - t0), vectores: vs.map(function (v) { return texto ? H.aTexto(v) : enFloat(v); }) });
    }, fallo(id));
  };
  // El recuadro de la cámara en los píxeles de la foto. La vista y la foto pueden tener otra proporción (16:9 y 4:3): las
  // dos son el centro del mismo sensor, y la más estrecha conserva entero su lado largo.
  function region(im, c) {
    var w = im.naturalWidth || im.width, h = im.naturalHeight || im.height, af = w / h, ap = Number(c.aspecto) || af, ku = 1, kv = 1;
    if (Math.abs(ap - af) > 0.01) { if (ap < af) { ku = ap / af; } else { kv = af / ap; } }
    var s = Math.max(16, Math.min(Number(c.lado) * ku * w, w, h));
    var x = (0.5 + (Number(c.cx) - 0.5) * ku) * w - s / 2, y = (0.5 + (Number(c.cy) - 0.5) * kv) * h - s / 2;
    return { x: Math.max(0, Math.min(w - s, x)), y: Math.max(0, Math.min(h - s, y)), w: s, h: s };
  }
  function recorte(im, r) {
    try {
      var c = document.createElement('canvas');
      c.width = c.height = 104;
      c.getContext('2d').drawImage(im, r.x, r.y, r.w, r.h, 0, 0, 104, 104);
      return c.toDataURL('image/jpeg', 0.7).split(',')[1] || '';
    } catch (e) { return ''; }
  }
  // La toma de la cámara (como `disparar` de la web): el recuadro, en cada escala, y su recorte para «Tu foto».
  window.__toma = function (id, cuadro, escalas) {
    var H = window.HuellaProducto, t0 = performance.now();
    imagen(id).then(function (im) {
      var r = region(im, cuadro);
      return H.huellas(im, { region: r, escalas: escalas }).then(function (vs) {
        avisar({ tipo: 'huellas', id: id, ms: Math.round(performance.now() - t0), vectores: vs.map(enFloat), recorte: recorte(im, r) });
      });
    }).catch(fallo(id));
  };
})();
</script></body></html>''';
