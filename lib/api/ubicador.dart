import 'dart:async';
import 'dart:ui' show Color, Locale;

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';

/// Un punto del GPS.
class Posicion {
  const Posicion({required this.lat, required this.lng, this.precision = 0, this.rumbo, this.fecha});

  final double lat;
  final double lng;

  /// En metros (0 si no se sabe).
  final double precision;

  /// Hacia dónde va, en grados; null si está parado (el GPS no lo sabe).
  final double? rumbo;
  final DateTime? fecha;

  /// Metros hasta [otra] (la de geolocator; no usa el plugin).
  double metrosHasta(Posicion otra) => Geolocator.distanceBetween(lat, lng, otra.lat, otra.lng);
}

/// Lo que Android dejó hacer con la ubicación.
enum PermisoUbicacion { concedido, denegado, denegadoSiempre, gpsApagado }

/// El aviso fijo de Android mientras la app sigue la posición con la pantalla apagada (un servicio en primer plano).
class AvisoFijo {
  const AvisoFijo({required this.titulo, required this.texto});

  final String titulo;
  final String texto;
}

/// El GPS del teléfono (14 nov 2026, 📎 → «Ubicación»), detrás de una interfaz: las pruebas ponen uno falso. Pide los
/// permisos como `RastreoDeRuta` (solo «mientras se usa la app»: el aviso fijo basta para seguir con la pantalla
/// apagada).
abstract class Ubicador {
  static Ubicador instancia = UbicadorDelTelefono();

  /// ¿Se puede usar? Con [pedir], Android pregunta si todavía no se le dijo.
  Future<PermisoUbicacion> permiso({bool pedir = true});

  /// La última que guarda Android (al instante; puede ser vieja o no haber).
  Future<Posicion?> ultimaConocida();

  /// La de ahora, con el GPS (tarda unos segundos). Null si no se pudo.
  Future<Posicion?> actual();

  /// Cada cambio de posición. Con [aviso], como servicio en primer plano: sigue con la app en el fondo.
  Stream<Posicion> seguir({AvisoFijo? aviso});

  /// Los ajustes de la app (el permiso negado para siempre) y los del GPS (apagado).
  Future<void> abrirAjustes();
  Future<void> abrirAjustesDelGps();
}

class UbicadorDelTelefono implements Ubicador {
  static Posicion _de(Position p) => Posicion(
        lat: p.latitude,
        lng: p.longitude,
        precision: p.accuracy,
        // Parado, el rumbo del GPS no vale.
        rumbo: p.speed > 1 && p.heading >= 0 ? p.heading : null,
        fecha: p.timestamp,
      );

  @override
  Future<PermisoUbicacion> permiso({bool pedir = true}) async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && pedir) p = await Geolocator.requestPermission();
      if (p == LocationPermission.deniedForever) return PermisoUbicacion.denegadoSiempre;
      if (p == LocationPermission.denied || p == LocationPermission.unableToDetermine) return PermisoUbicacion.denegado;
      if (!await Geolocator.isLocationServiceEnabled()) return PermisoUbicacion.gpsApagado;
      return PermisoUbicacion.concedido;
    } catch (_) {
      return PermisoUbicacion.denegado;
    }
  }

  @override
  Future<Posicion?> ultimaConocida() async {
    try {
      final p = await Geolocator.getLastKnownPosition();
      return p == null ? null : _de(p);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Posicion?> actual() async {
    try {
      return _de(await Geolocator.getCurrentPosition(
        locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, timeLimit: const Duration(seconds: 15)),
      ));
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<Posicion> seguir({AvisoFijo? aviso}) {
    try {
      return Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 5),
          foregroundNotificationConfig: aviso == null
              ? null
              : ForegroundNotificationConfig(
                  notificationTitle: aviso.titulo,
                  notificationText: aviso.texto,
                  notificationChannelName: 'Ubicación en tiempo real',
                  // El icono de los avisos del chat (`res/drawable/ic_notificacion`).
                  notificationIcon: const AndroidResource(name: 'ic_notificacion'),
                  enableWakeLock: true,
                  setOngoing: true,
                  color: const Color(0xFF00286A),
                ),
        ),
      ).map(_de);
    } catch (e) {
      return Stream.error(e);
    }
  }

  @override
  Future<void> abrirAjustes() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  @override
  Future<void> abrirAjustesDelGps() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {}
  }
}

/// La dirección legible de un punto (14 nov 2026), detrás de una interfaz: las pruebas ponen una falsa.
abstract class Geocodificador {
  static Geocodificador instancia = GeocodificadorDelTelefono();

  /// «Av. Bolívar, Las Avenidas, Maturín, Monagas», o vacía si no se pudo (sin red, un teléfono sin el servicio).
  Future<String> direccion(double lat, double lng);
}

/// El de Android (`geocoding`): no pide clave ni pasa por el servidor. Recuerda las de esta sesión (a unos 11 m).
class GeocodificadorDelTelefono implements Geocodificador {
  geo.Geocoding? _g;
  final _hechas = <String, String>{};

  @override
  Future<String> direccion(double lat, double lng) async {
    final clave = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
    final ya = _hechas[clave];
    if (ya != null) return ya;
    try {
      final g = _g ??= geo.Geocoding(locale: const Locale('es', 'VE'));
      final lugares = await g.placemarkFromCoordinates(lat, lng).timeout(const Duration(seconds: 8));
      final t = lugares.isEmpty
          ? ''
          : armarDireccion(
              calle: lugares.first.thoroughfare,
              numero: lugares.first.subThoroughfare,
              sector: lugares.first.subLocality,
              ciudad: lugares.first.locality,
              municipio: lugares.first.subAdministrativeArea,
              estado: lugares.first.administrativeArea,
            );
      if (t.isNotEmpty) _hechas[clave] = t;
      return t;
    } catch (_) {
      return '';
    }
  }
}

/// De lo más cercano a lo más general, sin repetir: «Av. Bolívar 12, Las Avenidas, Maturín, Monagas». El municipio se
/// salta si ya lo dice la ciudad («Municipio Maturín» y «Maturín»).
@visibleForTesting
String armarDireccion({String? calle, String? numero, String? sector, String? ciudad, String? municipio, String? estado}) {
  String limpio(String? s) => (s ?? '').trim();
  final partes = <String>[];
  void sumar(String s) {
    if (s.isEmpty || s == 'Unnamed Road') return;
    final bajo = s.toLowerCase();
    if (partes.any((p) => p.toLowerCase() == bajo || p.toLowerCase().contains(bajo) || bajo.contains(p.toLowerCase()))) return;
    partes.add(s);
  }

  final c = limpio(calle);
  final n = limpio(numero);
  sumar(c.isEmpty ? '' : (n.isEmpty ? c : '$c $n'));
  sumar(limpio(sector));
  sumar(limpio(ciudad));
  sumar(limpio(municipio));
  sumar(limpio(estado));
  return partes.take(4).join(', ');
}
