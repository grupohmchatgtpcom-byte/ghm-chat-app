import 'dart:async';
import 'dart:ui' show DartPluginRegistrant;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../modelos/util.dart';
import 'api.dart';
import 'bandeja_avisos.dart';

/// Un aviso con la app en el fondo o cerrada: lo atiende un motor aparte, sin pantalla, y arma la caja
/// ([BandejaAvisos]). De primer nivel y con la marca, o Android no lo encuentra (lo registra `main`).
@pragma('vm:entry-point')
Future<void> avisoEnSegundoPlano(RemoteMessage m) async {
  DartPluginRegistrant.ensureInitialized();
  await BandejaAvisos.recibir(m.data);
}

/// Los avisos con la app cerrada (Firebase Cloud Messaging, fase 4 de `docs/PLAN.md`, 22 oct 2026). Los manda el
/// servidor (`App\Chat\PushApp`) y, desde la 0.7.8, solo con DATOS: la caja la arma la app como WhatsApp
/// ([BandejaAvisos]), con los mensajes de cada chat juntos y todos los chats en un paquete. Al tocarlo se abre ese chat.
/// La versión va al registrar el token: así sabe el servidor qué forma de aviso mandarle a este teléfono.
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

  /// La ruta cuya llamada hay que enseñar (lo escucha la pantalla de inicio).
  final ValueNotifier<int?> rutaPedida = ValueNotifier<int?>(null);

  /// Alarma de «Mi agenda» tocada en el teléfono.
  final ValueNotifier<int?> agendaPedida = ValueNotifier<int?>(null);

  /// Las rutas que se le pasaron a otro chofer (`ruta_retirada`, 12 nov 2026), con la app delante: la llamada y la ruta
  /// se cierran si son de esa, y las listas de rutas se ponen al día. Con la app en el fondo solo hay [BandejaAvisos],
  /// que calla la llamada y avisa; al volver, la llamada, la ruta y el proceso se vuelven a leer.
  Stream<RutaRetirada> get rutasRetiradas => _retiradas.stream;
  final _retiradas = StreamController<RutaRetirada>.broadcast();

  /// El chat que se está mirando (lo pone `ChatsEstado`): con la app abierta, de ese no se avisa.
  int convAbierta = 0;

  /// El Admin está dentro de otra cuenta (lo pone `AppEstado`): el token de Firebase no se manda con ese token, o
  /// se le quitaría a la fila del teléfono del Admin, que es la que sigue recibiendo sus avisos.
  bool enOtraCuenta = false;

  bool _iniciado = false;
  bool _bandejaLista = false;
  Api? _api;
  StreamSubscription<String>? _refresco;
  StreamSubscription<RemoteMessage>? _abiertos;
  StreamSubscription<RemoteMessage>? _enPrimerPlano;

  /// Al entrar (ya con el token del teléfono): pide permiso para avisar, registra el token de Firebase y escucha los
  /// avisos tocados. No lanza: sin Firebase, sin permiso o sin red, la app sigue sin avisos.
  Future<void> iniciar(Api api) async {
    _api = api;
    if (!_bandejaLista && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _bandejaLista = true;
      try {
        await BandejaAvisos.preparar(
          alTocar: (conv) => conversacionPedida.value = conv,
          alRuta: (ruta) => rutaPedida.value = ruta,
          alAgenda: (id) => agendaPedida.value = id == 0 ? 1 : id,
        );
        final lanzada = await BandejaAvisos.lanzadaPor();
        if (lanzada > 0) conversacionPedida.value = lanzada;
        final ruta = await BandejaAvisos.rutaLanzada();
        if (ruta > 0) rutaPedida.value = ruta;
        final agenda = await BandejaAvisos.agendaLanzada();
        if (agenda > 0) agendaPedida.value = agenda;
      } catch (e) {
        debugPrint('Avisos: no se pudo preparar bandeja local: $e');
      }
    }
    if (!configurado) return;
    try {
      if (!_iniciado) {
        await Firebase.initializeApp(
          options: const FirebaseOptions(apiKey: _apiKey, appId: _appId, messagingSenderId: _remitente, projectId: _proyecto),
        );
        _iniciado = true;
        _abiertos = FirebaseMessaging.onMessageOpenedApp.listen(_alTocar);
        _refresco = FirebaseMessaging.instance.onTokenRefresh.listen(_registrar);
        // Con la app delante el servidor casi nunca avisa (el sondeo la marca vista), pero si llega uno, de otro chat.
        _enPrimerPlano = FirebaseMessaging.onMessage.listen((m) {
          unawaited(BandejaAvisos.recibir(m.data, convAbierta: convAbierta));
          final tipo = aTexto(m.data['tipo']);
          // Con la app delante Android no abre nada solo: la llamada la enseña la app.
          if (tipo == 'ruta_nueva') rutaPedida.value = aInt(m.data['ruta']);
          if (tipo == 'ruta_retirada') avisarRutaRetirada(m.data);
        });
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
    if (api == null || enOtraCuenta) return;
    try {
      await api.post('/avisos/registrar', {'fcm_token': token, 'version_app': versionApp});
    } on ApiError catch (e) {
      debugPrint('Avisos: el servidor no guardó el token: ${e.mensaje}');
    }
  }

  /// Un `ruta_retirada` con la app delante: lo oyen las pantallas de rutas ([rutasRetiradas]).
  void avisarRutaRetirada(Map<String, dynamic> datos) {
    final r = RutaRetirada.desde(datos);
    if (r.ruta > 0) _retiradas.add(r);
  }

  void _alTocar(RemoteMessage m) {
    if (aTexto(m.data['tipo']) == 'agenda_alarma') {
      final id = aInt(m.data['agenda_id']);
      agendaPedida.value = id > 0 ? id : 1;
      return;
    }
    final conv = aInt(m.data['conv']);
    if (conv > 0) conversacionPedida.value = conv;
  }

  /// Al abrir un chat: su aviso ya no hace falta en la bandeja (lo pone el servidor con la etiqueta `conv-N`).
  Future<void> quitarAvisoDe(int conv) async {
    if (!configurado) return;
    try {
      // El de la versión de antes, que pintaba Android con la etiqueta.
      await _canal.invokeMethod<void>('quitar', {'etiqueta': 'conv-$conv'});
    } catch (_) {
      // Sin el canal (pruebas) no pasa nada.
    }
    await BandejaAvisos.quitar(conv);
  }

  /// Calla la llamada de una ruta y la app deja de salir encima del bloqueo. [desbloquear]: al atender, pide desbloquear
  /// el teléfono, porque lo que sigue ya es la ruta.
  Future<void> colgarRuta(int ruta, {bool desbloquear = false}) async {
    if (!configurado) return;
    await BandejaAvisos.quitarRuta(ruta);
    try {
      await _canal.invokeMethod<void>('finLlamada', {'desbloquear': desbloquear});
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
    await BandejaAvisos.quitarTodos();
  }

  @visibleForTesting
  void detener() {
    _refresco?.cancel();
    _abiertos?.cancel();
    _enPrimerPlano?.cancel();
  }
}
