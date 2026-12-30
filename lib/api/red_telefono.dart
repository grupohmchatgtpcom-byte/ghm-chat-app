import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Detecta el estado de conexión y si el teléfono está en Wi-Fi (o Ethernet) mediante `MainActivity.kt` (`ghm.chat/red`).
class RedTelefono {
  RedTelefono._() {
    conectadoActual.addListener(() {
      final actual = conectadoActual.value;
      if (actual == true && _previoConectado == false) {
        ultimaReconexion = DateTime.now();
      }
      _previoConectado = actual;
    });
  }

  static final RedTelefono instancia = RedTelefono._();

  static const _canal = MethodChannel('ghm.chat/red');

  bool? _previoConectado;

  /// Marca de tiempo de la última transición confirmada de sin red (`false`) a conectado (`true`).
  /// Permite que `Api.sinRedReciente` se limpie al instante en cuanto vuelve la señal.
  DateTime? ultimaReconexion;

  /// Para pruebas sin plataforma Android: si no es null, evita invocar el [MethodChannel].
  @visibleForTesting
  bool? wifiDePrueba;

  /// Para pruebas sin plataforma Android: `false` = sin red confirmada (0 ms a caché), `true` = con red, `null` = normal.
  @visibleForTesting
  bool? conectadoDePrueba;

  /// Se actualiza en vivo cuando Android cambia entre Wi-Fi, datos móviles o sin red.
  final ValueNotifier<bool> enWifiActual = ValueNotifier<bool>(false);

  /// `true` cuando hay red, `false` cuando Android confirma que no hay red activa, `null` antes de saberse.
  final ValueNotifier<bool?> conectadoActual = ValueNotifier<bool?>(null);

  bool _escuchando = false;

  /// Devuelve `true` cuando se sabe con certeza que el dispositivo NO tiene conexión a internet activa.
  bool get sinConexionConfirmada => (conectadoDePrueba ?? conectadoActual.value) == false;

  /// Devuelve `true` cuando se ha confirmado explícitamente que sí hay conexión activa.
  bool get conexionConfirmada => (conectadoDePrueba ?? conectadoActual.value) == true;

  void iniciarEscucha() {
    if (_escuchando || wifiDePrueba != null || conectadoDePrueba != null) return;
    _escuchando = true;
    _canal.setMethodCallHandler((call) async {
      if (call.method == 'cambio' && call.arguments is Map) {
        final mapa = Map<Object?, Object?>.from(call.arguments as Map);
        final con = mapa['conectado'] == true;
        final wifi = mapa['wifi'] == true;
        conectadoActual.value = con;
        enWifiActual.value = con && wifi;
      }
    });
  }

  /// Devuelve `true` si hay internet activo (Wi-Fi o datos móviles). Si el plugin no está disponible (tests), devuelve `true`.
  Future<bool> hayConexion() async {
    final prueba = conectadoDePrueba;
    if (prueba != null) {
      if (conectadoActual.value != prueba) conectadoActual.value = prueba;
      return prueba;
    }
    try {
      final res = await _canal.invokeMethod<Map<Object?, Object?>>('estado');
      if (res == null) return true;
      final conectado = res['conectado'] == true;
      final wifi = res['wifi'] == true;
      if (conectadoActual.value != conectado) conectadoActual.value = conectado;
      final okWifi = conectado && wifi;
      if (enWifiActual.value != okWifi) enWifiActual.value = okWifi;
      return conectado;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Devuelve `true` solo cuando hay internet activo por Wi-Fi (o Ethernet).
  Future<bool> enWifi() async {
    if (conectadoDePrueba == false) {
      if (enWifiActual.value) enWifiActual.value = false;
      return false;
    }
    final prueba = wifiDePrueba;
    if (prueba != null) {
      if (enWifiActual.value != prueba) enWifiActual.value = prueba;
      return prueba;
    }
    try {
      final res = await _canal.invokeMethod<Map<Object?, Object?>>('estado');
      final conectado = res?['conectado'] == true;
      final wifi = res?['wifi'] == true;
      if (res != null && conectadoActual.value != conectado) conectadoActual.value = conectado;
      final ok = conectado && wifi;
      if (enWifiActual.value != ok) enWifiActual.value = ok;
      return ok;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
