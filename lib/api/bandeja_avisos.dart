import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../modelos/arranque.dart';
import '../modelos/util.dart';
import 'agenda_offline.dart';
import 'almacen_local.dart';
import 'api.dart';
import 'cache_offline.dart';
import 'gestor_colas_offline.dart';
import 'red_telefono.dart';
import 'sesion.dart';
import 'sincronizador_offline.dart';
import 'tonos.dart';

/// Un mensaje dentro del aviso de un chat: quién y qué.
@immutable
class LineaDeAviso {
  const LineaDeAviso(this.autor, this.texto, this.hora);

  final String autor;
  final String texto;
  final DateTime hora;
}

/// Lo que manda el servidor a la app que arma su caja (`App\Chat\PushApp::mensaje`, desde la 0.7.8): solo textos.
@immutable
class AvisoDeMensaje {
  const AvisoDeMensaje({
    required this.tipo,
    required this.conv,
    required this.mensaje,
    required this.noLeidos,
    required this.titulo,
    required this.cuerpo,
    required this.autor,
    required this.texto,
    required this.grupo,
  });

  factory AvisoDeMensaje.desde(Map<String, dynamic> d) => AvisoDeMensaje(
        tipo: aTexto(d['tipo']).isEmpty ? 'mensaje' : aTexto(d['tipo']),
        conv: aInt(d['conv']),
        mensaje: aInt(d['mensaje']),
        noLeidos: aInt(d['no_leidos']),
        titulo: aTexto(d['titulo']),
        cuerpo: aTexto(d['cuerpo']),
        autor: aTexto(d['autor']),
        texto: aTexto(d['texto']),
        grupo: aTexto(d['grupo']) == '1',
      );

  /// `mensaje` o `sync` (ya se leyó en otro sitio: el aviso de ese chat sobra).
  final String tipo;
  final int conv;
  final int mensaje;
  final int noLeidos;

  /// El nombre del grupo, o la persona en un privado.
  final String titulo;

  /// El texto armado de siempre («Ana: hola» en un grupo), por si faltan los sueltos.
  final String cuerpo;
  final String autor;
  final String texto;
  final bool grupo;

  /// Quién lo dijo: en un privado, la persona del título.
  String get quien => autor.isNotEmpty ? autor : (grupo ? '' : titulo);

  /// Qué dijo.
  String get que => texto.isNotEmpty ? texto : cuerpo;

  /// La línea del aviso plegado y del paquete: en un grupo con quién delante, como WhatsApp.
  String get linea => grupo && quien.isNotEmpty ? '$quien: $que' : que;
}

/// Una ruta que se le pasó a otro chofer (`ruta_retirada`, `App\Entregas\CambioDeChofer`, 12 nov 2026): le llega a quien
/// la llevaba, con la app abierta o cerrada. Las 0.9.36 y anteriores no hacen nada con él: no trae chat (`conv` 0).
@immutable
class RutaRetirada {
  const RutaRetirada({required this.ruta, required this.titulo, required this.texto});

  factory RutaRetirada.desde(Map<String, dynamic> d) {
    final titulo = aTexto(d['titulo']).trim();
    final cuerpo = aTexto(d['cuerpo']).trim();
    final texto = aTexto(d['texto']).trim();
    return RutaRetirada(
      ruta: aInt(d['ruta']),
      titulo: titulo.isEmpty ? 'Ruta reasignada' : titulo,
      texto: cuerpo.isNotEmpty ? cuerpo : (texto.isNotEmpty ? texto : 'Esa ruta ahora la lleva otra persona.'),
    );
  }

  final int ruta;

  /// «Ruta reasignada».
  final String titulo;

  /// «Ya no llevas el pedido 2026/0499: ahora va con Lucas Hernández.»
  final String texto;
}

/// Push FCM `agenda_alarma` enviado por el cron `agenda:vigilar` del servidor cuando llega la hora de una actividad.
@immutable
class AlarmaDeAgenda {
  const AlarmaDeAgenda({
    required this.agendaId,
    required this.claveAlarma,
    required this.titulo,
    required this.cuerpo,
  });

  factory AlarmaDeAgenda.desde(Map<String, dynamic> d) {
    final titulo = aTexto(d['titulo']).trim();
    final cuerpo = aTexto(d['cuerpo']).trim();
    return AlarmaDeAgenda(
      agendaId: aInt(d['agenda_id']),
      claveAlarma: aTexto(d['clave_alarma']).trim(),
      titulo: titulo.isEmpty ? '⏰ Alerta de Mi agenda' : titulo,
      cuerpo: cuerpo.isEmpty ? 'Tienes una actividad programada ahora.' : cuerpo,
    );
  }

  final int agendaId;
  final String claveAlarma;
  final String titulo;
  final String cuerpo;
}

/// Deduplicador ligero entre alarmas locales (`zonedSchedule`) y pushes FCM (`agenda_alarma`) en el mismo minuto.
/// Comparte estado en disco temporal entre el isolate principal y el isolate en segundo plano de FCM.
class RegistroAlarmasAgenda {
  RegistroAlarmasAgenda._();

  static const _ventanaDup = Duration(seconds: 120);
  static final Map<String, DateTime> _vistasMem = {};

  @visibleForTesting
  static File? archivoDePrueba;

  static File _archivoCompartido() =>
      archivoDePrueba ?? File('${Directory.systemTemp.path}/ghm_agenda_alarmas_vistas.json');

  /// Indica si [claveAlarma] (o la misma actividad [agendaId]) ya está sonando en la bandeja o sonó en este minuto.
  static bool yaSonoReciente({
    required String claveAlarma,
    int agendaId = 0,
    Iterable<String?> payloadsActivos = const [],
    DateTime? ahora,
  }) {
    final ref = ahora ?? DateTime.now();
    for (final raw in payloadsActivos) {
      final c = leerCarga(raw);
      if (aInt(c['prueba']) == 1) continue;
      final claveAct = aTexto(c['clave_alarma']).trim();
      if (claveAlarma.isNotEmpty && claveAct.isNotEmpty && claveAct == claveAlarma) {
        return true;
      }
      if (agendaId > 0 && aInt(c['agenda_id']) == agendaId && (claveAlarma.isEmpty || claveAct.isEmpty)) {
        return true;
      }
    }
    if (claveAlarma.isEmpty) return false;

    final memTs = _vistasMem[claveAlarma];
    if (memTs != null && ref.difference(memTs).abs() <= _ventanaDup) {
      return true;
    }

    final mapaDisco = _leerMapaDisco(ref);
    final discoMs = mapaDisco[claveAlarma];
    if (discoMs != null) {
      final dt = DateTime.fromMillisecondsSinceEpoch(discoMs);
      if (ref.difference(dt).abs() <= _ventanaDup) {
        _vistasMem[claveAlarma] = dt;
        return true;
      }
    }
    return false;
  }

  /// Registra que [claveAlarma] ya sonó o fue atendida para no volver a dispararla si llega el push en el mismo minuto.
  static void registrar(String claveAlarma, {DateTime? ahora}) {
    final limpia = claveAlarma.trim();
    if (limpia.isEmpty) return;
    final ref = ahora ?? DateTime.now();
    _vistasMem.removeWhere((_, dt) => ref.difference(dt).abs() > _ventanaDup);
    _vistasMem[limpia] = ref;

    final mapa = _leerMapaDisco(ref);
    mapa[limpia] = ref.millisecondsSinceEpoch;
    try {
      _archivoCompartido().writeAsStringSync(jsonEncode(mapa), flush: true);
    } catch (_) {}
  }

  static Map<String, int> _leerMapaDisco(DateTime ref) {
    final out = <String, int>{};
    try {
      final f = _archivoCompartido();
      if (!f.existsSync()) return out;
      final dec = jsonDecode(f.readAsStringSync());
      if (dec is Map) {
        dec.forEach((k, v) {
          final ms = aInt(v);
          if (k is String && ms > 0) {
            final dt = DateTime.fromMillisecondsSinceEpoch(ms);
            if (ref.difference(dt).abs() <= _ventanaDup) {
              out[k] = ms;
            }
          }
        });
      }
    } catch (_) {}
    return out;
  }

  @visibleForTesting
  static void limpiarParaPruebas() {
    _vistasMem.clear();
    try {
      final f = _archivoCompartido();
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    archivoDePrueba = null;
  }
}

/// Los mensajes del aviso de un chat con el nuevo al final: como mucho [maximo] (los más viejos se caen, como en
/// WhatsApp; el número del paquete los sigue contando).
List<LineaDeAviso> conElNuevo(List<LineaDeAviso> antes, LineaDeAviso nuevo, {int maximo = 7}) {
  final todas = [...antes, nuevo];
  return todas.length <= maximo ? todas : todas.sublist(todas.length - maximo);
}

/// La línea de abajo del paquete: «5 mensajes de 3 chats».
String resumenDelPaquete(int mensajes, int chats) {
  final m = mensajes == 1 ? '1 mensaje' : '$mensajes mensajes';
  if (chats <= 1) return m;
  return '$m de $chats chats';
}

/// Lo que va en el `payload` de cada aviso (el plugin solo guarda un texto): el chat, el último mensaje enseñado y
/// cuántos lleva, para no repetir uno que FCM entregue dos veces y para contar en el paquete.
String cargaDelAviso(int conv, int mensaje, int cuantos) => jsonEncode({'conv': conv, 'mensaje': mensaje, 'n': cuantos});

Map<String, dynamic> leerCarga(String? carga) {
  if (carga == null || carga.isEmpty) return const {};
  try {
    final d = jsonDecode(carga);
    return d is Map<String, dynamic> ? d : const {};
  } catch (_) {
    return const {};
  }
}

/// «Responder» o «Marcar como leído» tocado en un aviso con la app cerrada: lo atiende un motor aparte, sin pantalla
/// (`flutter_local_notifications`). Tiene que ser de primer nivel y con la marca, o Android no lo encuentra.
@pragma('vm:entry-point')
Future<void> respuestaEnSegundoPlano(NotificationResponse r) async {
  DartPluginRegistrant.ensureInitialized();
  await BandejaAvisos.atender(r);
}

/// La caja de avisos como la de WhatsApp (24 oct 2026). Desde la 0.7.8 el servidor manda solo DATOS y la app arma:
///
///  - Un aviso por chat con sus mensajes juntos y quién dijo cada uno (el estilo «mensajes» de Android); el siguiente
///    del mismo chat se suma al que ya estaba.
///  - Todos los chats en un paquete («GHM Chat · 5 mensajes de 3 chats»), que se abre para ver cada uno.
///  - «Responder» desde el propio aviso y «Marcar como leído», sin abrir la app.
///
/// Corre en la app y en el motor de los avisos con la app cerrada: no guarda nada en memoria que haga falta después;
/// lo que ya estaba en la caja se lee de la propia caja de Android.
class BandejaAvisos {
  BandejaAvisos._();

  static final _plugin = FlutterLocalNotificationsPlugin();

  /// El canal que crea `MainActivity` (con sonido y que se ve encima).
  static const _canal = 'mensajes';
  static const _nombreCanal = 'Mensajes del chat';
  static const _grupo = 'com.grupohmvenezuela.chat_ghm.MENSAJES';

  /// El id del paquete. Los de cada chat son el id de su conversación: el plugin arma con él el «abrir» de cada aviso,
  /// y con uno igual para todos, tocar un chat abriría el del último que llegó.
  static const idPaquete = 1 << 26;

  /// Los avisos de ruta: este id más el de la ruta, lejos de los de los chats.
  static const idRuta = 1 << 27;

  /// Su canal, aparte: el sonido de un canal no se puede cambiar una vez creado, y este suena como una llamada.
  static const _canalRuta = 'rutas_llamada';

  /// El aviso de una ruta que se le pasó a otro chofer: este id más el de la ruta, aparte del de su llamada.
  static const idRutaRetirada = 1 << 28;

  /// Las alarmas push de «Mi agenda» (`agenda_alarma`): rango propio separado de chats, rutas y alarmas locales (`1 << 25`).
  static const idAgendaAlarma = 1 << 29;
  static const _azul = Color(0xFF00286A);

  /// El dueño del teléfono, en el estilo «mensajes» de Android.
  static const _yo = Person(name: 'Tú', key: 'yo');

  static bool _listo = false;

  /// Lo que hace la app al tocar el aviso de un chat (abrirlo). Fuera de la app, nada: Android ya la abre.
  static void Function(int conv)? _alTocar;

  /// Lo que hace la app al tocar la llamada de una ruta, o al saltar sola con la pantalla bloqueada.
  static void Function(int ruta)? _alRuta;

  /// Lo que hace la app al tocar una alarma programada de «Mi agenda».
  static void Function(int agendaId)? _alAgenda;

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Prepara el plugin. En la app, con lo que hace al tocar un aviso.
  static Future<void> preparar({
    void Function(int conv)? alTocar,
    void Function(int ruta)? alRuta,
    void Function(int agendaId)? alAgenda,
  }) async {
    if (alTocar != null) _alTocar = alTocar;
    if (alRuta != null) _alRuta = alRuta;
    if (alAgenda != null) _alAgenda = alAgenda;
    if (_listo) return;
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notificacion')),
      onDidReceiveNotificationResponse: atender,
      onDidReceiveBackgroundNotificationResponse: respuestaEnSegundoPlano,
    );
    _listo = true;
  }

  /// El chat cuyo aviso abrió la app (con la app cerrada del todo). 0 si no la abrió un aviso.
  static Future<int> lanzadaPor() async {
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d == null || !d.didNotificationLaunchApp) return 0;
      final r = d.notificationResponse;
      if (r == null || (r.actionId ?? '').isNotEmpty) return 0;
      return aInt(leerCarga(r.payload)['conv']);
    } catch (_) {
      return 0;
    }
  }

  /// La ruta cuya llamada abrió la app (con la app cerrada del todo). 0 si no fue eso.
  static Future<int> rutaLanzada() async {
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d == null || !d.didNotificationLaunchApp) return 0;
      return aInt(leerCarga(d.notificationResponse?.payload)['ruta']);
    } catch (_) {
      return 0;
    }
  }

  /// La alarma de «Mi agenda» que abrió la app (con la app cerrada del todo). 0 si no fue eso.
  static Future<int> agendaLanzada() async {
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      if (d == null || !d.didNotificationLaunchApp) return 0;
      final carga = leerCarga(d.notificationResponse?.payload);
      if (!carga.containsKey('agenda_id') && aTexto(carga['clave_alarma']).isEmpty) return 0;
      if (aInt(carga['prueba']) == 1) return 0;
      final id = aInt(carga['agenda_id']);
      final clave = aTexto(carga['clave_alarma']);
      if (clave.isNotEmpty) RegistroAlarmasAgenda.registrar(clave);
      unawaited(_reconocerAlarmaAgenda(id, clave));
      return id > 0 ? id : 1;
    } catch (_) {
      return 0;
    }
  }

  static int _notifIdDeAgenda(int agendaId, String claveAlarma) =>
      idAgendaAlarma + (agendaId > 0 ? (agendaId % 100000) : (claveAlarma.hashCode.abs() % 100000));

  /// Push FCM `agenda_alarma`: suena continuo en `agenda_alarmas_v2` con `timbre_ruta` y `FLAG_INSISTENT` salvo que la
  /// alarma local offline de esa misma `clave_alarma` ya esté activa o acabe de sonar en ese minuto.
  static Future<void> _sonarAlarmaAgenda(Map<String, dynamic> datos) async {
    final al = AlarmaDeAgenda.desde(datos);
    try {
      await preparar();
      final activas = await _plugin.getActiveNotifications();
      if (RegistroAlarmasAgenda.yaSonoReciente(
        claveAlarma: al.claveAlarma,
        agendaId: al.agendaId,
        payloadsActivos: activas.map((n) => n.payload),
      )) {
        return;
      }
      if (al.claveAlarma.isNotEmpty) {
        RegistroAlarmasAgenda.registrar(al.claveAlarma);
      }
      await _plugin.show(
        id: _notifIdDeAgenda(al.agendaId, al.claveAlarma),
        title: al.titulo,
        body: al.cuerpo,
        payload: jsonEncode({
          'agenda_id': al.agendaId,
          'clave_alarma': al.claveAlarma,
        }),
        notificationDetails: NotificationDetails(
          android: AlarmasAgenda.detallesAlarmaAndroid(
            timeoutMs: 90000,
            textoLargo: al.cuerpo,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Avisos: no se pudo sonar la alarma de agenda: $e');
    }
  }

  /// Sincroniza el apagado de la alarma con el servidor para que la web también deje de sonar si está abierta.
  static Future<void> _reconocerAlarmaAgenda(int agendaId, String claveAlarma) async {
    if (agendaId <= 0 && claveAlarma.isEmpty) return;
    final api = await _api();
    if (api == null) return;
    try {
      await api.postJson('/mi-panel/agenda/alertas-reconocer', {
        if (claveAlarma.isNotEmpty) 'clave': claveAlarma,
        if (agendaId > 0) 'entrada_id': agendaId,
        'posponer_min': 0,
      });
    } catch (_) {}
  }

  /// La ruta nueva, como una llamada: suena con el volumen del timbre y sin parar (`FLAG_INSISTENT`) hasta atenderla o
  /// pasados dos minutos, vibra y, con la pantalla bloqueada, abre la app encima (`MainActivity`).
  static Future<void> _llamarRuta(Map<String, dynamic> datos) async {
    final ruta = aInt(datos['ruta']);
    if (ruta <= 0) return;
    try {
      await preparar();
      await _plugin.show(
        id: idRuta + ruta,
        title: aTexto(datos['titulo']).isEmpty ? 'Ruta nueva' : aTexto(datos['titulo']),
        body: aTexto(datos['cuerpo']),
        payload: jsonEncode({'ruta': ruta}),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _canalRuta,
            'Rutas de entrega',
            channelDescription: 'Una ruta nueva suena como una llamada',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.call,
            fullScreenIntent: true,
            sound: const RawResourceAndroidNotificationSound('timbre_ruta'),
            audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
            enableVibration: true,
            vibrationPattern: Int64List.fromList(const [0, 900, 600, 900, 600]),
            additionalFlags: Int32List.fromList(const [4]),
            ongoing: true,
            autoCancel: false,
            timeoutAfter: 120000,
            visibility: NotificationVisibility.public,
            icon: 'ic_notificacion',
            color: _azul,
            actions: const [AndroidNotificationAction('atender', 'Atender', showsUserInterface: true, cancelNotification: true)],
          ),
        ),
      );
    } catch (e) {
      debugPrint('Avisos: no se pudo llamar por la ruta: $e');
    }
  }

  /// Calla la llamada de una ruta.
  static Future<void> quitarRuta(int ruta) async {
    try {
      await preparar();
      await _plugin.cancel(id: idRuta + ruta);
    } catch (e) {
      debugPrint('Avisos: no se pudo callar la ruta: $e');
    }
  }

  /// Le cambiaron el chofer a una ruta que ya le había llegado: su llamada se calla y se avisa como un aviso normal, no
  /// como llamada. Tocarlo abre la app sin abrir ninguna llamada (su carga no lleva `ruta`).
  static Future<void> _retirarRuta(Map<String, dynamic> datos) async {
    final r = RutaRetirada.desde(datos);
    if (r.ruta <= 0) return;
    await quitarRuta(r.ruta);
    try {
      await preparar();
      await _plugin.show(
        id: idRutaRetirada + r.ruta,
        title: r.titulo,
        body: r.texto,
        payload: jsonEncode({'retirada': r.ruta}),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _canal,
            _nombreCanal,
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_notificacion',
            color: _azul,
            styleInformation: BigTextStyleInformation(r.texto),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Avisos: no se pudo avisar de la ruta reasignada: $e');
    }
  }

  /// Detecta Wi-Fi tanto con la app abierta (`RedTelefono`) como en el isolate de fondo con la app cerrada (`wlan*`/`eth*`).
  static Future<bool> _enWifiInclusoEnFondo() async {
    if (await RedTelefono.instancia.enWifi()) return true;
    try {
      final ifaces = await NetworkInterface.list(includeLoopback: false, type: InternetAddressType.any);
      for (final nic in ifaces) {
        final n = nic.name.toLowerCase();
        if ((n.startsWith('wlan') || n.startsWith('eth') || n.startsWith('wifi')) && nic.addresses.isNotEmpty) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Despertar ligero de red (`SincronizarColasJobService`, `NETWORK_TYPE_ANY`): vacía las 15 colas offline
  /// (incluyendo mensajes del chat, fotos diferidas y avisos de asistencia) incluso con la pantalla apagada o la app cerrada.
  /// Devuelve si todavía quedan elementos pendientes sin error permanente (para pedir reintento a `JobScheduler`).
  static Future<({int sincronizados, bool quedanPendientes})> sincronizarColasSinPantalla({
    Api? apiPrueba,
    AlmacenLocal? localPrueba,
  }) async {
    final local = localPrueba ?? AlmacenEnArchivos();
    final api = apiPrueba ?? await _api();
    if (api == null) return (sincronizados: 0, quedanPendientes: false);

    try {
      var uid = 0;
      final rawArr = await local.leer('arranque');
      if (rawArr != null && rawArr.isNotEmpty) {
        try {
          final dec = jsonDecode(rawArr);
          if (dec is Map<String, dynamic>) uid = Arranque.fromJson(dec).usuarioId;
        } catch (_) {}
      }
      if (uid <= 0) {
        final j = await api.get('/arranque');
        uid = Arranque.fromJson(j).usuarioId;
        if (uid > 0) await local.guardar('arranque', jsonEncode(j));
      }
      if (uid <= 0) return (sincronizados: 0, quedanPendientes: false);

      api.cacheOffline ??= CacheOffline(local, usuarioId: () => uid);
      final subidos = await GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local);
      final restantes = await GestorColasOffline.instancia.listarTodo(uid, local: local);
      final quedanSinError = restantes.any((x) => !x.tieneError);
      return (sincronizados: subidos, quedanPendientes: quedanSinError);
    } catch (_) {
      return (sincronizados: 0, quedanPendientes: true);
    }
  }

  /// Push FCM silencioso (`tipo: 'sync_offline_turno'`) enviado en los turnos de 1:00 a. m. y 12:00 p. m.:
  /// despierta el motor en segundo plano sin sonar ni encender la pantalla, vacía colas pendientes y refresca
  /// los tableros principales en caché cuando el teléfono está en Wi-Fi.
  @visibleForTesting
  static Future<bool> sincronizarTurnoSilencioso(
    Map<String, dynamic> datos, {
    Api? apiPrueba,
    AlmacenLocal? localPrueba,
    bool? enWifiPrueba,
  }) async {
    final local = localPrueba ?? AlmacenEnArchivos();
    final pref = await local.leer(SincronizadorOffline.claveActivo);
    if (pref == '0') return false;
    final wifi = enWifiPrueba ?? await _enWifiInclusoEnFondo();
    if (!wifi) return false;

    final api = apiPrueba ?? await _api();
    if (api == null) return false;

    try {
      var uid = 0;
      final rawArr = await local.leer('arranque');
      if (rawArr != null && rawArr.isNotEmpty) {
        try {
          final dec = jsonDecode(rawArr);
          if (dec is Map<String, dynamic>) uid = Arranque.fromJson(dec).usuarioId;
        } catch (_) {}
      }
      if (uid <= 0) {
        final j = await api.get('/arranque');
        uid = Arranque.fromJson(j).usuarioId;
        if (uid > 0) await local.guardar('arranque', jsonEncode(j));
      }
      if (uid <= 0) return false;

      // Pequeño escalonamiento determinista (0..12 s) dentro de la ventana de FCM en segundo plano.
      if (apiPrueba == null) {
        final esperaSeg = (uid * 5) % 13;
        if (esperaSeg > 0) await Future<void>.delayed(Duration(seconds: esperaSeg));
      }

      api.cacheOffline ??= CacheOffline(local, usuarioId: () => uid);

      // 1. Aprovecha el despertar en Wi-Fi para vaciar cualquier envío pendiente que quedara en cola.
      try {
        await GestorColasOffline.instancia.sincronizarTodo(api, uid, local: local);
      } catch (_) {}

      // 2. Refresca JSONs ligeros críticos en paralelo para amanecer/salir con datos frescos.
      final res = await Future.wait([
        api.get('/mi-panel/datos').catchError((_) => const <String, dynamic>{}),
        api.get('/mi-panel/rutas/mias').catchError((_) => const <String, dynamic>{}),
        api.get('/rutas/chat/inicio').catchError((_) => const <String, dynamic>{}),
        api.get('/mi-panel/proceso/inicio').catchError((_) => const <String, dynamic>{}),
        api.get('/mi-panel/ventas/inicio').catchError((_) => const <String, dynamic>{}),
        api.get('/mi-panel/metas/inicio').catchError((_) => const <String, dynamic>{}),
      ]);

      final rMias = res[1];
      final idsRutas = <int>[
        for (final r in aListaDeMapas(rMias['rutas']))
          if (aInt(r['id']) > 0 && aTexto(r['estado']) != 'terminada') aInt(r['id']),
      ];
      if (idsRutas.isNotEmpty) {
        await Future.wait([
          for (final rid in idsRutas.take(4)) api.get('/mi-panel/rutas/$rid').catchError((_) => const <String, dynamic>{}),
        ]);
      }

      final turno = aTexto(datos['turno']).trim();
      final ahoraIso = DateTime.now().toIso8601String();
      await local.guardar('u${uid}_off_sync_rapido_en', ahoraIso);
      if (turno.isNotEmpty) {
        await local.guardar('u${uid}_off_sync_push_turno', turno);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Un aviso del servidor. [convAbierta]: el chat que se está mirando, que no se avisa.
  static Future<void> recibir(Map<String, dynamic> datos, {int convAbierta = 0}) async {
    switch (aTexto(datos['tipo'])) {
      case 'ruta_nueva':
        await _llamarRuta(datos);
        return;
      case 'ruta_retirada':
        await _retirarRuta(datos);
        return;
      case 'agenda_alarma':
        await _sonarAlarmaAgenda(datos);
        return;
      case 'sync_offline_turno':
        await sincronizarTurnoSilencioso(datos);
        return;
    }
    final a = AvisoDeMensaje.desde(datos);
    if (a.conv <= 0) return;
    try {
      await preparar();
      if (a.tipo == 'sync') {
        await quitar(a.conv);
        return;
      }
      if (a.tipo != 'mensaje' || a.conv == convAbierta) return;

      // Lo que ya estaba en la caja de este chat, si la persona no lo quitó: se le suma el nuevo.
      var antes = <LineaDeAviso>[];
      var ultimo = 0;
      var cuantos = 0;
      for (final n in await _plugin.getActiveNotifications()) {
        if (n.id != a.conv) continue;
        final carga = leerCarga(n.payload);
        ultimo = aInt(carga['mensaje']);
        cuantos = aInt(carga['n']);
        try {
          final estilo = await _android?.getActiveNotificationMessagingStyle(id: a.conv);
          antes = [for (final m in estilo?.messages ?? const <Message>[]) LineaDeAviso(m.person?.name ?? '', m.text, m.timestamp)];
        } catch (_) {
          // Sin el estilo de antes (otro Android): el aviso empieza con este mensaje.
        }
      }
      // FCM puede entregar el mismo dos veces.
      if (a.mensaje > 0 && a.mensaje <= ultimo) return;

      final lineas = conElNuevo(antes, LineaDeAviso(a.quien, a.que, DateTime.now()));
      // Un chat con su propio tono va por su canal (en Android el sonido es del canal); el archivo se vuelve a leer
      // porque la app pudo cambiarlo mientras este motor seguía vivo.
      final tono = await TonosDeChats.instancia.de(a.conv, fresco: true);
      final canalPropio = TonosDeChats.canalDe(a.conv, tono);
      await _plugin.show(
        id: a.conv,
        title: a.titulo,
        body: a.linea,
        payload: cargaDelAviso(a.conv, a.mensaje, (cuantos > 0 ? cuantos : antes.length) + 1),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            canalPropio ?? _canal,
            canalPropio == null ? _nombreCanal : 'Mensajes de «${a.titulo}»',
            channelDescription: canalPropio == null ? null : 'El sonido elegido para este chat',
            playSound: !(tono?.mudo ?? false),
            sound: tono == null || tono.mudo ? null : UriAndroidNotificationSound(tono.uri),
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_notificacion',
            color: _azul,
            category: AndroidNotificationCategory.message,
            groupKey: _grupo,
            number: a.noLeidos > 0 ? a.noLeidos : null,
            styleInformation: MessagingStyleInformation(
              _yo,
              conversationTitle: a.grupo ? a.titulo : null,
              groupConversation: a.grupo,
              messages: [
                for (final l in lineas) Message(l.texto, l.hora, Person(name: l.autor.isEmpty ? a.titulo : l.autor, key: 'p-${l.autor}')),
              ],
            ),
            actions: const [
              AndroidNotificationAction(
                'responder',
                'Responder',
                inputs: [AndroidNotificationActionInput(label: 'Escribe un mensaje')],
                semanticAction: SemanticAction.reply,
              ),
              AndroidNotificationAction('leido', 'Marcar como leído', semanticAction: SemanticAction.markAsRead),
            ],
          ),
        ),
      );
      await _rehacerPaquete();
    } catch (e) {
      debugPrint('Avisos: no se pudo armar el aviso: $e');
    }
  }

  /// El paquete con todos los chats: una línea por chat y cuántos mensajes son. Sin chats, se quita.
  static Future<void> _rehacerPaquete() async {
    final chats = [
      for (final n in await _plugin.getActiveNotifications())
        if ((n.id ?? 0) > 0 && n.id != idPaquete && aInt(leerCarga(n.payload)['conv']) > 0) n,
    ];
    if (chats.isEmpty) {
      await _plugin.cancel(id: idPaquete);
      return;
    }
    var mensajes = 0;
    for (final n in chats) {
      final c = aInt(leerCarga(n.payload)['n']);
      mensajes += c > 0 ? c : 1;
    }
    final resumen = resumenDelPaquete(mensajes, chats.length);
    await _plugin.show(
      id: idPaquete,
      title: 'GHM Chat',
      body: resumen,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _canal,
          _nombreCanal,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_notificacion',
          color: _azul,
          category: AndroidNotificationCategory.message,
          groupKey: _grupo,
          setAsGroupSummary: true,
          // Suena el aviso del chat, no el paquete: si no, dos sonidos por mensaje.
          groupAlertBehavior: GroupAlertBehavior.children,
          onlyAlertOnce: true,
          styleInformation: InboxStyleInformation(
            [for (final n in chats) '${n.title ?? ''}: ${n.body ?? ''}'],
            contentTitle: 'GHM Chat',
            summaryText: resumen,
          ),
        ),
      ),
    );
  }

  /// Borra el canal de un chat que cambió de tono (lo devuelve [TonosDeChats.poner]); el siguiente aviso crea el nuevo.
  static Future<void> borrarCanal(String? id) async {
    if (id == null) return;
    try {
      await _android?.deleteNotificationChannel(channelId: id);
    } catch (_) {
      // Sin Android (pruebas): nada.
    }
  }

  /// Quita el aviso de un chat (se abrió, o se leyó en otro sitio) y rehace el paquete.
  static Future<void> quitar(int conv) async {
    try {
      await preparar();
      await _plugin.cancel(id: conv);
      await _rehacerPaquete();
    } catch (_) {
      // Sin el plugin (pruebas) no pasa nada.
    }
  }

  /// Al cerrar sesión: fuera todos.
  static Future<void> quitarTodos() async {
    try {
      await preparar();
      await _plugin.cancelAll();
    } catch (_) {}
  }

  /// Un aviso tocado o uno de sus botones, en la app o con ella cerrada.
  static Future<void> atender(NotificationResponse r) async {
    final carga = leerCarga(r.payload);
    if (carga.containsKey('agenda_id') || aTexto(carga['clave_alarma']).isNotEmpty) {
      if (aInt(carga['prueba']) == 1 || r.actionId == 'detener_prueba_agenda') {
        await AlarmasAgenda.detenerPrueba();
        return;
      }
      final agendaId = aInt(carga['agenda_id']);
      final clave = aTexto(carga['clave_alarma']);
      if (clave.isNotEmpty) RegistroAlarmasAgenda.registrar(clave);
      try {
        await _plugin.cancel(id: _notifIdDeAgenda(agendaId, clave));
      } catch (_) {}
      unawaited(_reconocerAlarmaAgenda(agendaId, clave));
      _alAgenda?.call(agendaId);
      return;
    }
    final ruta = aInt(carga['ruta']);
    if (ruta > 0) {
      _alRuta?.call(ruta);
      return;
    }
    final conv = aInt(carga['conv']);
    if (conv <= 0) return;
    switch (r.actionId) {
      case 'responder':
        final texto = (r.input ?? '').trim();
        if (texto.isNotEmpty) await _responder(conv, aInt(carga['mensaje']), texto);
      case 'leido':
        await _marcarLeido(conv, aInt(carga['mensaje']));
      default:
        _alTocar?.call(conv);
    }
  }

  /// La API con el token del teléfono, para los botones con la app cerrada (sin Cronet: es otro motor).
  static Future<Api?> _api() async {
    final token = await AlmacenSeguro().leer();
    if (token == null || token.isEmpty) return null;
    return Api(cliente: http.Client())..token = token;
  }

  static Future<void> _responder(int conv, int mensaje, String texto) async {
    final api = await _api();
    if (api == null) return;
    try {
      await api.post('/ajax/enviar', {'conversacion_id': '$conv', 'tipo': 'texto', 'contenido': texto, 'cliente_uuid': nuevoUuid()});
      // Quien responde ya lo leyó.
      if (mensaje > 0) await api.post('/ajax/leidos', {'conversacion_id': '$conv', 'mensaje_id': '$mensaje'});
      await quitar(conv);
    } on ApiError catch (e) {
      await _noSeEnvio(conv, texto, e.sinRed ? 'Sin conexión.' : e.mensaje);
    }
  }

  static Future<void> _marcarLeido(int conv, int mensaje) async {
    await quitar(conv);
    if (mensaje <= 0) return;
    final api = await _api();
    if (api == null) return;
    try {
      await api.post('/ajax/leidos', {'conversacion_id': '$conv', 'mensaje_id': '$mensaje'});
    } on ApiError {
      // Sin red: al abrir la app el chat sale sin leer, que es lo que es.
    }
  }

  /// La respuesta no salió: se dice en el aviso del chat, con lo que escribió, para no perderlo.
  static Future<void> _noSeEnvio(int conv, String texto, String motivo) async {
    await _plugin.show(
      id: conv,
      title: 'No se envió tu respuesta',
      body: '«$texto» · $motivo Toca para abrir el chat.',
      payload: cargaDelAviso(conv, 0, 1),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _canal,
          _nombreCanal,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_notificacion',
          color: _azul,
          groupKey: _grupo,
          styleInformation: BigTextStyleInformation('«$texto»\n$motivo Toca para abrir el chat.'),
        ),
      ),
    );
    await _rehacerPaquete();
  }
}
