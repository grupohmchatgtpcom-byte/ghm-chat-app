import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Detecta si el teléfono está conectado por Wi-Fi (o Ethernet) mediante `MainActivity.kt` (`ghm.chat/red`).
class RedTelefono {
  RedTelefono._();

  static final RedTelefono instancia = RedTelefono._();

  static const _canal = MethodChannel('ghm.chat/red');

  /// Para pruebas sin plataforma Android: si no es null, evita invocar el [MethodChannel].
  @visibleForTesting
  bool? wifiDePrueba;

  /// Se actualiza en vivo cuando Android cambia entre Wi-Fi, datos móviles o sin red.
  final ValueNotifier<bool> enWifiActual = ValueNotifier<bool>(false);

  bool _escuchando = false;

  void iniciarEscucha() {
    if (_escuchando || wifiDePrueba != null) return;
    _escuchando = true;
    _canal.setMethodCallHandler((call) async {
      if (call.method == 'cambio' && call.arguments is Map) {
        final mapa = Map<Object?, Object?>.from(call.arguments as Map);
        enWifiActual.value = mapa['conectado'] == true && mapa['wifi'] == true;
      }
    });
  }

  /// Devuelve `true` solo cuando hay internet activo por Wi-Fi (o Ethernet).
  Future<bool> enWifi() async {
    final prueba = wifiDePrueba;
    if (prueba != null) {
      if (enWifiActual.value != prueba) enWifiActual.value = prueba;
      return prueba;
    }
    try {
      final res = await _canal.invokeMethod<Map<Object?, Object?>>('estado');
      final conectado = res?['conectado'] == true;
      final wifi = res?['wifi'] == true;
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
