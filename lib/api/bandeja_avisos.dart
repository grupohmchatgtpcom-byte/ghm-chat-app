import 'dart:convert';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../modelos/util.dart';
import 'api.dart';
import 'sesion.dart';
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

  /// Un aviso del servidor. [convAbierta]: el chat que se está mirando, que no se avisa.
  static Future<void> recibir(Map<String, dynamic> datos, {int convAbierta = 0}) async {
    switch (aTexto(datos['tipo'])) {
      case 'ruta_nueva':
        await _llamarRuta(datos);
        return;
      case 'ruta_retirada':
        await _retirarRuta(datos);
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
    if (carga.containsKey('agenda_id')) {
      _alAgenda?.call(aInt(carga['agenda_id']));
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
