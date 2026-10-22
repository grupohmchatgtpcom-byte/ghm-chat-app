import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../modelos/util.dart';
import 'api.dart';

/// Los avisos con la app cerrada (Firebase Cloud Messaging, fase 4 de `docs/PLAN.md`, 22 oct 2026). Los manda el
/// servidor (`App\Chat\PushApp`) como la PWA: uno por chat, que el siguiente mensaje del mismo chat reemplaza, y al
/// tocarlo se abre ese chat.
///
/// Solo se enciende si el APK se compiló con los datos del proyecto de Firebase (`--dart-define`, los ponen los
/// secretos de GitHub: `docs/PLAN.md`, fase 4). Sin ellos la app funciona igual, sin avisos con la app cerrada: Grupo
/// HM tiene que crear el proyecto.
class AvisosPush {
  AvisosPush._();

  static final AvisosPush instancia = AvisosPush._();

  static const _apiKey = String.fromEnvironment('FCM_API_KEY');
  static const _appId = String.fromEnvironment('FCM_APP_ID');
  static const _remitente = String.fromEnvironment('FCM_SENDER_ID');
  static const _proyecto = String.fromEnvironment('FCM_PROJECT_ID');

  /// Lo que pide Android para quitar el aviso de un chat (`MainActivity`).
  static const _canal = MethodChannel('ghm.chat/avisos');

  /// ¿Se compiló con los datos del proyecto de Firebase?
  static bool get configurado => _apiKey.isNotEmpty && _appId.isNotEmpty && _remitente.isNotEmpty && _proyecto.isNotEmpty;

  /// El chat que hay que abrir porque se tocó su aviso (lo escucha la pantalla de inicio).
  final ValueNotifier<int?> conversacionPedida = ValueNotifier<int?>(null);

  bool _iniciado = false;
  Api? _api;
  StreamSubscription<String>? _refresco;
  StreamSubscription<RemoteMessage>? _abiertos;

  /// Al entrar (ya con el token del teléfono): pide permiso para avisar, registra el token de Firebase y escucha los
  /// avisos tocados. No lanza: sin Firebase, sin permiso o sin red, la app sigue sin avisos.
  Future<void> iniciar(Api api) async {
    _api = api;
    if (!configurado) return;
    try {
      if (!_iniciado) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _remitente, projectId: _proyecto),
        );
        _iniciado = true;
        _abiertos = FirebaseMessaging.onMessageOpenedApp.listen(_alTocar);
        _refresco = FirebaseMessaging.instance.onTokenRefresh.listen(_registrar);
      }
      final m = FirebaseMessaging.instance;
      // Android 13 o más pregunta si se pueden enseñar avisos; antes, ya se puede.
      await m.requestPermission();
      final token = await m.getToken();
      if (token != null) await _registrar(token);
      final inicial = await m.getInitialMessage();
      if (inicial != null) _alTocar(inicial);
    } catch (e) {
      debugPrint('Avisos: no se pudo iniciar Firebase: $e');
    }
  }

  Future<void> _registrar(String token) async {
    final api = _api;
    if (api == null) return;
    try {
      await api.post('/avisos/registrar', {'fcm_token': token});
    } on ApiError catch (e) {
      debugPrint('Avisos: el servidor no guardó el token: ${e.mensaje}');
    }
  }

  void _alTocar(RemoteMessage m) {
    final conv = aInt(m.data['conv']);
    if (conv > 0) conversacionPedida.value = conv;
  }

  /// Al abrir un chat: su aviso ya no hace falta en la bandeja (lo pone el servidor con la etiqueta `conv-N`).
  Future<void> quitarAvisoDe(int conv) async {
    if (!configurado) return;
    try {
      await _canal.invokeMethod<void>('quitar', {'etiqueta': 'conv-$conv'});
    } catch (_) {
      // Sin el canal (pruebas) no pasa nada.
    }
  }

  /// Al cerrar sesión: este teléfono deja de recibir avisos de esa cuenta (el servidor ya revocó el token).
  Future<void> salir() async {
    _api = null;
    if (!_iniciado) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
      await _canal.invokeMethod<void>('quitarTodos');
    } catch (_) {}
  }

  @visibleForTesting
  void detener() {
    _refresco?.cancel();
    _abiertos?.cancel();
  }
}
