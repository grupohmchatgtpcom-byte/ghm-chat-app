import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/ubicador.dart';
import '../config.dart';
import 'apariencia.dart';

// El mapa de la ubicación (14 nov 2026, 📎 → «Ubicación», como Telegram): `assets/mapa_ubicacion.html` (MapLibre con los
// mosaicos de OpenFreeMap, el mismo dibujo del mapa de las rutas) dentro de un WebView, cargado con la dirección del
// servidor de base para que salgan `vendor/maplibre/…`. Sin WebView (las pruebas) o sin red se ve un mapa dibujado aquí,
// con su pin: lo demás de la pantalla funciona igual.

/// Los colores del mapa (los de la página): de noche, el azul de las rutas; de día, el claro.
class ColoresDeMapa {
  const ColoresDeMapa({required this.fondo, required this.verde, required this.agua, required this.calle, required this.borde, required this.avenida});

  final Color fondo;
  final Color verde;
  final Color agua;
  final Color calle;
  final Color? borde;
  final Color avenida;

  static const dia = ColoresDeMapa(
    fondo: Color(0xFFF3F0EA),
    verde: Color(0xFFD5E9C7),
    agua: Color(0xFFA9D2E8),
    calle: Color(0xFFFFFFFF),
    borde: Color(0xFFDCD6CA),
    avenida: Color(0xFFFCD58B),
  );
  static const noche = ColoresDeMapa(
    fondo: Color(0xFF1E2A3C),
    verde: Color(0xFF1D3A3C),
    agua: Color(0xFF15233A),
    calle: Color(0xFF465470),
    borde: null,
    avenida: Color(0xFF5B6A86),
  );

  static ColoresDeMapa de(bool noche) => noche ? ColoresDeMapa.noche : ColoresDeMapa.dia;
}

/// La página del mapa, leída una vez.
String? _pagina;
Future<String> paginaDelMapa() async => _pagina ??= await rootBundle.loadString('assets/mapa_ubicacion.html');

/// Lo que mientras tanto (o sin red, o en las pruebas) ocupa el sitio del mapa: un fondo de calles dibujado, distinto para
/// cada lugar ([semilla]) y con los colores del mapa de verdad.
class FondoDeMapa extends StatelessWidget {
  const FondoDeMapa({super.key, required this.noche, this.semilla = 0});

  final bool noche;
  final int semilla;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PintorDeFondo(ColoresDeMapa.de(noche), semilla), child: const SizedBox.expand());
}

class _PintorDeFondo extends CustomPainter {
  _PintorDeFondo(this.c, this.semilla);

  final ColoresDeMapa c;
  final int semilla;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(semilla);
    // Las calles se dibujan más largas que la caja (giradas): sin recortar, se saldrían encima de lo de alrededor.
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = c.fondo);
    // Un parque y un poco de agua.
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(size.width * (0.05 + r.nextDouble() * 0.5), size.height * (0.1 + r.nextDouble() * 0.4), size.width * 0.28, size.height * 0.3),
          const Radius.circular(10)),
      Paint()..color = c.verde,
    );
    // Una cuadrícula de calles algo girada, con dos avenidas más anchas.
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate((r.nextDouble() - 0.5) * 0.6);
    final largo = math.max(size.width, size.height) * 1.6;
    final paso = 38 + r.nextDouble() * 14;
    void calle(Offset a, Offset b, double ancho, Color color) {
      final borde = c.borde;
      if (borde != null) {
        canvas.drawLine(a, b, Paint()
          ..color = borde
          ..strokeWidth = ancho + 2
          ..strokeCap = StrokeCap.round);
      }
      canvas.drawLine(a, b, Paint()
        ..color = color
        ..strokeWidth = ancho
        ..strokeCap = StrokeCap.round);
    }

    final avenidaX = (r.nextInt(5) - 2) * paso;
    final avenidaY = (r.nextInt(5) - 2) * paso;
    for (var x = -largo / 2; x <= largo / 2; x += paso) {
      if ((x - avenidaX).abs() < 1) continue;
      calle(Offset(x, -largo / 2), Offset(x, largo / 2), 3.2, c.calle);
    }
    for (var y = -largo / 2; y <= largo / 2; y += paso * 1.3) {
      if ((y - avenidaY).abs() < 1) continue;
      calle(Offset(-largo / 2, y), Offset(largo / 2, y), 3.2, c.calle);
    }
    calle(Offset(avenidaX, -largo / 2), Offset(avenidaX, largo / 2), 7, c.avenida);
    calle(Offset(-largo / 2, avenidaY), Offset(largo / 2, avenidaY), 6, c.calle);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PintorDeFondo viejo) => viejo.c != c || viejo.semilla != semilla;
}

/// Una semilla estable por lugar (a unos 100 m): el mismo punto, el mismo dibujo.
int semillaDe(double lat, double lng) => ((lat * 1000).round() * 31 + (lng * 1000).round()) & 0x7FFFFFFF;

/// El pin rojo de Telegram. [levantado]: mientras se mueve el mapa sube un poco y deja ver el punto exacto.
class PinDeMapa extends StatelessWidget {
  const PinDeMapa({super.key, this.levantado = false});

  static const ancho = 34.0;
  static const alto = 46.0;
  static const rojo = Color(0xFFE53935);

  final bool levantado;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duracion = quieto ? Duration.zero : const Duration(milliseconds: 160);
    // La punta del pin va en el centro de lo que lo contiene.
    return Stack(
      alignment: Alignment.center,
      children: [
        AnimatedOpacity(
          opacity: levantado ? 1 : 0,
          duration: duracion,
          child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle)),
        ),
        Transform.translate(
          offset: const Offset(0, -alto / 2),
          child: AnimatedSlide(
            offset: Offset(0, levantado ? -0.24 : 0),
            duration: duracion,
            curve: Curves.easeOutCubic,
            child: const CustomPaint(size: Size(ancho, alto), painter: _PintorDePin()),
          ),
        ),
      ],
    );
  }
}

class _PintorDePin extends CustomPainter {
  const _PintorDePin();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 34;
    canvas.scale(s);
    final gota = Path()
      ..moveTo(17, 45)
      ..cubicTo(17, 45, 3, 28.6, 3, 17)
      ..arcToPoint(const Offset(31, 17), radius: const Radius.circular(14))
      ..cubicTo(31, 28.6, 17, 45, 17, 45)
      ..close();
    canvas.drawShadow(gota, const Color(0xFF000000), 3, false);
    canvas.drawPath(gota, Paint()..color = PinDeMapa.rojo);
    canvas.drawPath(gota, Paint()
      ..color = const Color(0xFFB71C1C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
    canvas.drawCircle(const Offset(17, 17), 5.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PintorDePin viejo) => false;
}

enum ModoMapa {
  /// La pestaña de 📎: el mapa se mueve bajo el pin fijo del centro.
  elegir,

  /// Una ubicación mandada: su pin en el mapa (que se mueve si es en tiempo real).
  ver,
}

/// Lo que se le pide al mapa desde afuera. Lo pedido antes de que cargue la página se hace al cargar.
class ControlMapaUbicacion {
  _MapaUbicacionState? _mapa;

  void irA(double lat, double lng, {double? zoom, bool animar = true}) => _mapa?._js('irA($lat, $lng, ${zoom ?? 'null'}, $animar)');
  void ponerYo(Posicion p) => _mapa?._js('ponerYo(${p.lat}, ${p.lng}, ${p.precision})');
  void ponerPunto(double lat, double lng) => _mapa?._js('ponerPunto($lat, $lng)');
}

class MapaUbicacion extends StatefulWidget {
  const MapaUbicacion({
    super.key,
    required this.lat,
    required this.lng,
    this.zoom = 16,
    this.modo = ModoMapa.elegir,
    this.control,
    this.alMoverCentro,
    this.alEmpezarAMover,
    this.margenArriba = 0,
  });

  final double lat;
  final double lng;
  final double zoom;
  final ModoMapa modo;
  final ControlMapaUbicacion? control;

  /// En «ver» el crédito de OpenStreetMap va arriba a la derecha (abajo lo tapa la tarjeta de la dirección): esto es lo
  /// que lo baja para que no quede debajo de la barra del teléfono.
  final double margenArriba;

  /// Dónde quedó el centro al soltar el mapa; [porUsuario]: lo movió la persona (no la app).
  final void Function(double lat, double lng, bool porUsuario)? alMoverCentro;

  /// La persona empezó a mover el mapa (el pin se levanta).
  final VoidCallback? alEmpezarAMover;

  @override
  State<MapaUbicacion> createState() => _MapaUbicacionState();
}

/// Lo que se le da a `iniciar` de la página: dónde, cómo y, en «ver», su punto y el margen de arriba del crédito.
@visibleForTesting
Map<String, Object?> opcionesDelMapa(MapaUbicacion w, {required bool noche, required bool quieto}) => {
      'lat': w.lat,
      'lng': w.lng,
      'zoom': w.zoom,
      'noche': noche,
      'quieto': quieto,
      'modo': w.modo.name,
      if (w.modo == ModoMapa.ver) 'punto': {'lat': w.lat, 'lng': w.lng},
      if (w.margenArriba > 0) 'margenArriba': w.margenArriba.round(),
    };

class _MapaUbicacionState extends State<MapaUbicacion> {
  WebViewController? _web;
  bool _listo = false;
  bool _cargado = false;
  bool _moviendo = false;
  bool? _noche;
  final _pendiente = <String>[];

  @override
  void initState() {
    super.initState();
    widget.control?._mapa = this;
    try {
      _web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(ColoresDeMapa.de(pal.nocturno).fondo)
        ..addJavaScriptChannel('Mapa', onMessageReceived: (m) => _alMensaje(m.message));
      unawaited(_cargar());
    } catch (_) {
      // Sin WebView (las pruebas, un teléfono sin él): el mapa dibujado.
      _web = null;
    }
  }

  Future<void> _cargar() async {
    try {
      await _web?.loadHtmlString(await paginaDelMapa(), baseUrl: '$servidor/');
    } catch (_) {
      // Queda el mapa dibujado.
    }
  }

  @override
  void didUpdateWidget(MapaUbicacion antes) {
    super.didUpdateWidget(antes);
    widget.control?._mapa = this;
  }

  @override
  void dispose() {
    if (widget.control?._mapa == this) widget.control?._mapa = null;
    super.dispose();
  }

  void _alMensaje(String texto) {
    final Map<String, dynamic> m;
    try {
      final d = jsonDecode(texto);
      if (d is! Map<String, dynamic>) return;
      m = d;
    } catch (_) {
      return;
    }
    switch (m['tipo']) {
      case 'lista':
        final noche = _noche = pal.nocturno;
        final quieto = mounted && (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
        _web?.runJavaScript('iniciar(${jsonEncode(opcionesDelMapa(widget, noche: noche, quieto: quieto))})');
        _listo = true;
        for (final c in _pendiente) {
          _web?.runJavaScript(c);
        }
        _pendiente.clear();
      case 'cargado':
        if (mounted) setState(() => _cargado = true);
      case 'moviendo':
        if (mounted) setState(() => _moviendo = true);
        widget.alEmpezarAMover?.call();
      case 'centro':
        if (mounted && _moviendo) setState(() => _moviendo = false);
        final lat = m['lat'], lng = m['lng'];
        if (lat is num && lng is num) widget.alMoverCentro?.call(lat.toDouble(), lng.toDouble(), m['usuario'] == true);
    }
  }

  void _js(String codigo) {
    final web = _web;
    if (web == null) return;
    if (!_listo) {
      _pendiente.add(codigo);
      return;
    }
    web.runJavaScript(codigo).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final noche = pal.nocturno;
    if (_listo && _noche != noche) {
      _noche = noche;
      _js('ponerNoche($noche)');
    }
    final web = _web;
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (web != null)
          WebViewWidget(
            controller: web,
            // Dentro de la hoja (que también se arrastra), el mapa se queda con el dedo.
            gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
          ),
        // Encima hasta que el mapa se pinta: mientras carga (o sin red) no se mueve un mapa que no se ve.
        IgnorePointer(
          ignoring: _cargado,
          child: AnimatedOpacity(
            opacity: _cargado ? 0 : 1,
            duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
            child: AbsorbPointer(child: FondoDeMapa(noche: noche, semilla: semillaDe(widget.lat, widget.lng))),
          ),
        ),
        // En «elegir» el pin es fijo y el mapa se mueve debajo; en «ver», sin el mapa de verdad, el punto va al centro.
        if (widget.modo == ModoMapa.elegir || !_cargado) IgnorePointer(child: PinDeMapa(levantado: _moviendo && widget.modo == ModoMapa.elegir)),
      ],
    );
  }
}

/// Lo que [FotosDeMapa] usa del WebView que dibuja las fotos: así las pruebas le ponen una página de mentira.
abstract class PaginaDeFotos {
  /// El WebView, para ponerlo debajo de la app ([ConFotosDeMapa]); null en una de mentira.
  WebViewController? get web;

  /// JavaScript, el fondo y el canal `Mapa`.
  Future<void> preparar();

  /// La página del mapa. Lo que mande por su canal (`lista`, `sinmapa`, `foto`) llega a quien la creó.
  Future<void> cargar();

  Future<void> correr(String js);
}

/// La de verdad: `assets/mapa_ubicacion.html` en un WebView, con la dirección del servidor de base.
class PaginaWebView implements PaginaDeFotos {
  /// Lanza si el teléfono no tiene WebView (o en las pruebas).
  PaginaWebView(this._alMensaje) : web = WebViewController();

  final void Function(String mensaje) _alMensaje;

  @override
  final WebViewController web;

  @override
  Future<void> preparar() async {
    await web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await web.setBackgroundColor(const Color(0x00000000));
    await web.addJavaScriptChannel('Mapa', onMessageReceived: (m) => _alMensaje(m.message));
  }

  @override
  Future<void> cargar() async => web.loadHtmlString(await paginaDelMapa(), baseUrl: '$servidor/');

  @override
  Future<void> correr(String js) => web.runJavaScript(js);
}

/// Las fotos del mapa de las burbujas de ubicación (14 nov 2026): un único WebView, debajo de toda la app
/// ([ConFotosDeMapa], tapado por las pantallas), dibuja el punto con MapLibre (`preserveDrawingBuffer`) y devuelve un PNG
/// (`toDataURL`) que se guarda en la caché por lugar, zoom, tamaño y día o noche: cada mapa se dibuja una vez. Se hacen de
/// una en una y, sin pedir nada en un rato, el WebView se suelta. Sin WebView o sin red, null: la burbuja se queda con su
/// mapa dibujado.
class FotosDeMapa {
  FotosDeMapa._()
      : _crearPagina = PaginaWebView.new,
        _reloj = DateTime.now;

  /// Una aparte para las pruebas: con su página de mentira, su carpeta y su reloj.
  @visibleForTesting
  FotosDeMapa.deMentira({required PaginaDeFotos Function(void Function(String mensaje) alMensaje) crearPagina, required Directory carpeta, DateTime Function()? reloj})
      : _crearPagina = crearPagina,
        _dir = carpeta,
        _reloj = reloj ?? DateTime.now;

  /// La de la app (las pruebas de la burbuja ponen la suya).
  static FotosDeMapa instancia = FotosDeMapa._();

  final PaginaDeFotos Function(void Function(String mensaje) alMensaje) _crearPagina;
  final DateTime Function() _reloj;

  /// El WebView mientras existe y el tamaño de la foto que dibuja: los pone en pantalla [ConFotosDeMapa].
  final vista = ValueNotifier<WebViewController?>(null);
  final tamano = ValueNotifier<Size>(const Size(240, 140));

  Directory? _dir;
  bool _sinDisco = false;
  PaginaDeFotos? _pagina;
  bool _lista = false;
  bool _sinWebView = false;

  /// True si cargó MapLibre («lista»); false si no («sinmapa»).
  Completer<bool>? _cargando;
  final _esperando = <int, Completer<String?>>{};
  int _n = 0;
  Future<void> _fila = Future.value();
  final _enCurso = <String, Future<File?>>{};
  Timer? _soltarLuego;
  int _fallas = 0;
  DateTime? _pausaHasta;
  int _vuelta = 0;

  bool get _enPausa => _pausaHasta?.isAfter(_reloj()) ?? false;

  static String clave(double lat, double lng, double zoom, bool noche, int ancho, int alto) =>
      'mapa_${lat.toStringAsFixed(5)}_${lng.toStringAsFixed(5)}_${zoom.toStringAsFixed(1)}_${noche ? 'n' : 'd'}_${ancho}x$alto'
          .replaceAll('-', 'm')
          .replaceAll('.', '_');

  Future<Directory?> _carpeta() async {
    if (_sinDisco) return null;
    try {
      final d = _dir ??= Directory('${(await getTemporaryDirectory()).path}/mapas');
      if (!await d.exists()) await d.create(recursive: true);
      if (!_limpiada) {
        _limpiada = true;
        unawaited(_limpiar(d));
      }
      return d;
    } catch (_) {
      _sinDisco = true;
      return null;
    }
  }

  bool _limpiada = false;

  /// Una vez por sesión, las fotos de más de un mes (las de una ubicación en tiempo real son muchas y no se vuelven a
  /// ver). Android también vacía la caché cuando le falta espacio.
  static Future<void> _limpiar(Directory d) async {
    try {
      final antes = DateTime.now().subtract(const Duration(days: 30));
      await for (final f in d.list()) {
        if (f is File && (await f.lastModified()).isBefore(antes)) await f.delete();
      }
    } catch (_) {}
  }

  /// La foto si ya está hecha, sin esperar (la burbuja la pinta desde el primer cuadro).
  File? yaHecha({required double lat, required double lng, double zoom = 15, required bool noche, int ancho = 240, int alto = 140}) {
    final d = _dir;
    if (d == null) return null;
    final f = File('${d.path}/${clave(lat, lng, zoom, noche, ancho, alto)}.png');
    try {
      return f.existsSync() && f.lengthSync() > 0 ? f : null;
    } catch (_) {
      return null;
    }
  }

  Future<File?> foto({required double lat, required double lng, double zoom = 15, required bool noche, int ancho = 240, int alto = 140}) {
    final k = clave(lat, lng, zoom, noche, ancho, alto);
    // Con llaves: si la función devolviera lo quitado (este mismo Future), se esperaría a sí mismo para siempre.
    return _enCurso[k] ??= _hacer(k, lat, lng, zoom, noche, ancho, alto).whenComplete(() {
      _enCurso.remove(k);
    });
  }

  Future<File?> _hacer(String k, double lat, double lng, double zoom, bool noche, int ancho, int alto) async {
    final dir = await _carpeta();
    if (dir == null) return null;
    final f = File('${dir.path}/$k.png');
    if (await f.exists() && await f.length() > 0) return f;
    if (_sinWebView || _enPausa) return null;
    final listo = Completer<File?>();
    _fila = _fila.then((_) async {
      // Las que esperaban en la fila cuando empezó la pausa tampoco lo intentan.
      listo.complete(_sinWebView || _enPausa ? null : await _dibujar(f, lat, lng, zoom, noche, ancho, alto));
    }).catchError((Object _) {
      if (!listo.isCompleted) listo.complete(null);
    });
    return listo.future;
  }

  Future<File?> _dibujar(File f, double lat, double lng, double zoom, bool noche, int ancho, int alto) async {
    _soltarLuego?.cancel();
    try {
      final pagina = await _preparar();
      if (pagina == null) return null;
      tamano.value = Size(ancho.toDouble(), alto.toDouble());
      // El WebView de verdad tiene que quedar de ese tamaño en la pantalla antes de dibujar.
      if (pagina.web != null) await WidgetsBinding.instance.endOfFrame;
      final id = ++_n;
      final espera = Completer<String?>();
      _esperando[id] = espera;
      await pagina.correr('foto(${jsonEncode({'id': id, 'lat': lat, 'lng': lng, 'zoom': zoom, 'noche': noche, 'ancho': ancho, 'alto': alto})})');
      final datos = await espera.future.timeout(const Duration(seconds: 25), onTimeout: () => null);
      _esperando.remove(id);
      const cabeza = 'data:image/png;base64,';
      if (datos == null || !datos.startsWith(cabeza)) {
        _fallo();
        return null;
      }
      await f.writeAsBytes(base64Decode(datos.substring(cabeza.length)), flush: true);
      _fallas = 0;
      return f;
    } catch (_) {
      _fallo();
      return null;
    } finally {
      _soltarLuego?.cancel();
      _soltarLuego = Timer(const Duration(seconds: 45), _soltar);
    }
  }

  /// Dos seguidas sin salir (sin red, casi siempre): se descansa dos minutos en vez de esperar cada burbuja.
  void _fallo() {
    if (++_fallas >= 2) {
      _fallas = 0;
      _pausaHasta = _reloj().add(const Duration(minutes: 2));
    }
  }

  Future<PaginaDeFotos?> _preparar() async {
    final ya = _pagina;
    if (ya != null && _lista) return ya;
    final PaginaDeFotos pagina;
    // Lo que diga una página ya soltada (la que no cargó a tiempo) no cuenta para la nueva.
    final vuelta = ++_vuelta;
    try {
      pagina = _crearPagina((m) {
        if (vuelta == _vuelta) _alMensaje(m);
      });
    } catch (_) {
      // Sin WebView (un teléfono sin él, o las pruebas): ya no se intenta en esta sesión.
      _sinWebView = true;
      _soltar();
      return null;
    }
    try {
      final carga = _cargando = Completer<bool>();
      await pagina.preparar();
      _pagina = pagina;
      vista.value = pagina.web;
      await pagina.cargar();
      if (await carga.future.timeout(const Duration(seconds: 20), onTimeout: () => false)) {
        _lista = true;
        return pagina;
      }
    } catch (_) {
      // Abajo, como un «sinmapa».
    }
    // No cargó `maplibre-gl.js` («sinmapa»: sin red, la página del anti-bots, el servidor caído un momento), o tardó
    // demasiado: es pasajero (14 nov 2026; antes apagaba las fotos hasta que Android cerrara la app). Se suelta y, tras
    // dos seguidas, se descansa dos minutos.
    _soltar();
    _fallo();
    return null;
  }

  void _alMensaje(String texto) {
    try {
      final m = jsonDecode(texto);
      if (m is! Map) return;
      switch (m['tipo']) {
        case 'lista':
          if (!(_cargando?.isCompleted ?? true)) _cargando!.complete(true);
        case 'sinmapa':
          if (!(_cargando?.isCompleted ?? true)) _cargando!.complete(false);
        case 'foto':
          final id = m['id'] is int ? m['id'] as int : -1;
          final c = _esperando.remove(id);
          if (c != null && !c.isCompleted) c.complete(m['error'] == null ? '${m['datos'] ?? ''}' : null);
      }
    } catch (_) {}
  }

  void _soltar() {
    _soltarLuego?.cancel();
    _vuelta++;
    _pagina = null;
    _lista = false;
    vista.value = null;
    for (final c in _esperando.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _esperando.clear();
  }

  @visibleForTesting
  void reiniciar() {
    _soltar();
    _sinWebView = false;
    _pausaHasta = null;
    _fallas = 0;
  }
}

/// Debajo de todas las pantallas, el WebView de [FotosDeMapa] mientras dibuja (tapado por ellas, del tamaño de la foto),
/// como el motor de «📷 Reconocer»: así queda pegado a la ventana de Android y su mapa se pinta. Sin fotos que hacer, nada.
class ConFotosDeMapa extends StatelessWidget {
  const ConFotosDeMapa({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final f = FotosDeMapa.instancia;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned(
          left: 0,
          top: 0,
          child: ValueListenableBuilder<WebViewController?>(
            valueListenable: f.vista,
            builder: (context, w, _) => w == null
                ? const SizedBox.shrink()
                : ValueListenableBuilder<Size>(
                    valueListenable: f.tamano,
                    builder: (context, s, _) => SizedBox(
                      width: s.width,
                      height: s.height,
                      child: IgnorePointer(child: ExcludeSemantics(child: WebViewWidget(controller: w))),
                    ),
                  ),
          ),
        ),
        child,
      ],
    );
  }
}
