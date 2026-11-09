import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../config.dart';
import 'api.dart';
import 'cliente_http.dart';

/// Por dónde va quien lleva la ruta (5 nov 2026). Al servidor se lo manda `RutaGpsService`, en Kotlin, que no muere con la app
/// (6 nov 2026): lo de Flutter se apaga al cerrarla y el carro se quedaba quieto en el mapa. Lo enciende esta clase y se apaga
/// solo cuando el servidor dice que no le queda ninguna ruta en curso. Android pide para eso un aviso fijo a la vista, «Ruta en
/// curso». Aquí queda el GPS de la pantalla, cada paso; y, si el servicio no arranca, el envío de siempre.
class RastreoDeRuta {
  RastreoDeRuta._();

  static final instancia = RastreoDeRuta._();

  static const _nativo = MethodChannel('ghm.chat/gps');

  /// Como mucho cada 15 s, para que el carro se vea avanzar en el mapa; quieto (menos de 25 m), cada 2 min (9 nov 2026, como
  /// `RutaGpsService`).
  static const _cadaCuanto = Duration(seconds: 15);
  static const _movimiento = 25.0;
  static const _quieto = Duration(minutes: 2);

  /// Un punto menos preciso, o tan lejos de la ruta, no es el carro: no sirve para navegar.
  static const _precision = 500.0;
  static const _lejos = 200000.0;

  /// Dónde está, con la forma que lee `moverCarro` de `public/js/mapa_ruta.js`.
  final posicion = ValueNotifier<Map<String, dynamic>?>(null);

  StreamSubscription<Position>? _gps;
  Api? _api;
  int? _ruta;
  DateTime _envio = DateTime(2000);
  (double, double)? _enviado;
  List<double>? _cerca;

  /// Lo manda el servicio: aquí ya no hay que mandarlo.
  bool _conServicio = false;

  /// Empieza a seguir esa ruta. Sin permiso o sin GPS no pasa nada: la ruta se hace igual, sin el carro en el mapa.
  /// [cerca]: un punto de la ruta, `[lat, lng]`.
  Future<void> seguir(Api api, int ruta, {List<double>? cerca}) async {
    _cerca = cerca;
    if (_ruta == ruta && _gps != null) return;
    await _soltar();
    try {
      var permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) permiso = await Geolocator.requestPermission();
      if (permiso == LocationPermission.denied || permiso == LocationPermission.deniedForever) return;
      _api = api;
      _ruta = ruta;
      // Antes de mirar si el GPS está encendido: si lo enciende después, el servicio ya está escuchando.
      _conServicio = await _encenderServicio(api, ruta);
      if (!await Geolocator.isLocationServiceEnabled()) return;
      _gps = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 0, intervalDuration: const Duration(seconds: 2)),
      ).listen(_alMoverse, onError: (Object e) => debugPrint('Ruta: el GPS falló: $e'));
    } catch (e) {
      debugPrint('Ruta: no se pudo seguir la posición: $e');
    }
  }

  Future<bool> _encenderServicio(Api api, int ruta) async {
    final token = api.token;
    if (token == null) return false;
    try {
      return await _nativo.invokeMethod<bool>('iniciar', {
            'url': '$apiBase/mi-panel/rutas/$ruta/posicion',
            'token': token,
            'version': versionApp,
            'agente': agenteHttp(),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Lo que le falta a Android para seguir con la app cerrada. Sin la ubicación concedida no hay nada más que pedir: esa la
  /// pide [seguir].
  Future<({bool siempre, bool bateria})> permisos() async {
    const todo = (siempre: true, bateria: true);
    try {
      final p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return todo;
      final r = await _nativo.invokeMapMethod<String, bool>('permisos');
      return (siempre: r?['siempre'] ?? true, bateria: r?['bateria'] ?? true);
    } on MissingPluginException {
      return todo;
    } on PlatformException {
      return todo;
    }
  }

  /// «Permitir todo el tiempo»: Android abre su pantalla, y esto vuelve cuando el chofer regresa.
  Future<void> pedirSiempre() => _nativo.invokeMethod<bool>('pedirSiempre');

  /// Que Android no le corte la batería.
  Future<void> pedirBateria() => _nativo.invokeMethod<void>('pedirBateria');

  /// ¿Es un punto creíble? [cerca]: un punto de la ruta.
  @visibleForTesting
  static bool creible(double lat, double lng, double precision, List<double>? cerca) {
    if (precision > _precision) return false;
    return cerca == null || Geolocator.distanceBetween(lat, lng, cerca[0], cerca[1]) < _lejos;
  }

  void _alMoverse(Position p) {
    if (!creible(p.latitude, p.longitude, p.accuracy, _cerca)) return;
    // Parado, el rumbo del GPS no vale: el mapa se queda con el que traía.
    final rumbo = p.speed > 1 && p.heading >= 0 ? p.heading : null;
    posicion.value = {'lat': p.latitude, 'lng': p.longitude, 'rumbo': rumbo, 'hace': 0};
    if (_conServicio) return;
    final api = _api;
    final ruta = _ruta;
    final ahora = DateTime.now();
    if (api == null || ruta == null || ahora.difference(_envio) < _cadaCuanto) return;
    final antes = _enviado;
    if (antes != null && Geolocator.distanceBetween(antes.$1, antes.$2, p.latitude, p.longitude) < _movimiento && ahora.difference(_envio) < _quieto) return;
    _envio = ahora;
    _enviado = (p.latitude, p.longitude);
    unawaited(api.post('/mi-panel/rutas/$ruta/posicion', {
      'lat': '${p.latitude}',
      'lng': '${p.longitude}',
      if (rumbo != null) 'rumbo': '$rumbo',
    }).then((_) {}, onError: (Object _) {}));
  }

  /// Suelta el GPS de la pantalla. El servicio sigue: lo apaga el servidor, si no le queda ruta.
  Future<void> _soltar() async {
    await _gps?.cancel();
    _gps = null;
    _api = null;
    _ruta = null;
    _conServicio = false;
    posicion.value = null;
  }

  /// Esa ruta ya no está en curso: deja de seguirla, y el servicio pregunta si le queda otra.
  Future<void> pararSiEs(int ruta) async {
    if (_ruta == ruta) await _soltar();
    try {
      await _nativo.invokeMethod<void>('comprobar');
    } on MissingPluginException {
      // Fuera de Android, o en las pruebas: no hay servicio.
    } on PlatformException {
      // Con el siguiente punto lo preguntará él.
    }
  }
}
