import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';

/// Por dónde va quien lleva la ruta (5 nov 2026). Corre mientras la ruta está en curso, también con la app en el fondo, porque
/// el chofer abre Google Maps para la voz: para eso Android pide un aviso fijo a la vista, y por eso sale «Ruta en curso». Al
/// servidor le manda dónde está cada 5 segundos; a la pantalla, cada paso. Parado también: si no, quien mira su ruta creería que
/// perdió la señal.
class RastreoDeRuta {
  RastreoDeRuta._();

  static final instancia = RastreoDeRuta._();

  static const _cadaCuanto = Duration(seconds: 5);

  /// Un punto menos preciso, o tan lejos de la ruta, no es el carro: no sirve para navegar.
  static const _precision = 500.0;
  static const _lejos = 200000.0;

  /// Dónde está, con la forma que lee `moverCarro` de `public/js/mapa_ruta.js`.
  final posicion = ValueNotifier<Map<String, dynamic>?>(null);

  StreamSubscription<Position>? _gps;
  Api? _api;
  int? _ruta;
  DateTime _envio = DateTime(2000);
  List<double>? _cerca;

  /// Empieza a seguir esa ruta. Sin permiso o sin GPS no pasa nada: la ruta se hace igual, sin el carro en el mapa.
  /// [cerca]: un punto de la ruta, `[lat, lng]`.
  Future<void> seguir(Api api, int ruta, {List<double>? cerca}) async {
    _cerca = cerca;
    if (_ruta == ruta && _gps != null) return;
    await parar();
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permiso = await Geolocator.checkPermission();
      if (permiso == LocationPermission.denied) permiso = await Geolocator.requestPermission();
      if (permiso == LocationPermission.denied || permiso == LocationPermission.deniedForever) return;
      _api = api;
      _ruta = ruta;
      _gps = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 2),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Ruta en curso',
            notificationText: 'GHM Chat enseña por dónde vas mientras haces la ruta.',
            notificationIcon: AndroidResource(name: 'ic_notificacion'),
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).listen(_alMoverse, onError: (Object e) => debugPrint('Ruta: el GPS falló: $e'));
    } catch (e) {
      debugPrint('Ruta: no se pudo seguir la posición: $e');
    }
  }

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
    final api = _api;
    final ruta = _ruta;
    final ahora = DateTime.now();
    if (api == null || ruta == null || ahora.difference(_envio) < _cadaCuanto) return;
    _envio = ahora;
    unawaited(api.post('/mi-panel/rutas/$ruta/posicion', {
      'lat': '${p.latitude}',
      'lng': '${p.longitude}',
      if (rumbo != null) 'rumbo': '$rumbo',
    }).then((_) {}, onError: (Object _) {}));
  }

  /// La ruta terminó, o se sigue otra.
  Future<void> parar() async {
    await _gps?.cancel();
    _gps = null;
    _api = null;
    _ruta = null;
    posicion.value = null;
  }

  /// Si es esa la que se sigue, deja de seguirla.
  Future<void> pararSiEs(int ruta) async {
    if (_ruta == ruta) await parar();
  }
}
