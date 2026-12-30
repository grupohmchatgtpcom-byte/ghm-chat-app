import 'util.dart';

/// Un aviso de la campana (`NotificacionController::paraElChat`, la misma lista de la campana del chat web; 28 oct
/// 2026). El texto llega ya en TEXTO: el servidor le quita las etiquetas y le decodifica las entidades (los avisos de
/// `FlujoNotification` se guardan escapados), y la app lo pinta con un `Text`, nunca como HTML.
class Notificacion {
  Notificacion({
    required this.id,
    required this.msg,
    required this.icono,
    required this.link,
    required this.leida,
    required this.fechaTexto,
    required this.conv,
    required this.mensaje,
    required this.entidadTipo,
    required this.entidadId,
    this.returnRequestId = 0,
  });

  factory Notificacion.fromJson(Map<String, dynamic> j) => Notificacion(
        id: aTexto(j['id']),
        msg: aTexto(j['msg']).trim(),
        icono: aTexto(j['icono']).trim().isEmpty ? '🔔' : aTexto(j['icono']).trim(),
        link: aTexto(j['link']).trim(),
        leida: aBool(j['leida']),
        fechaTexto: aTexto(j['fecha']).trim(),
        conv: aInt(j['conv']),
        mensaje: aInt(j['mensaje']),
        entidadTipo: aTexto(j['entidad_tipo']).trim(),
        entidadId: aInt(j['entidad_id']),
        returnRequestId: aInt(j['return_request_id']),
      );

  /// El uuid de la notificación de Laravel.
  final String id;
  final String msg;

  /// Un emoji (el servidor traduce el icono de Font Awesome de la campana del sistema).
  final String icono;

  /// A dónde lleva en el sistema (`#` o vacío: a ninguna parte).
  final String link;

  /// Se marca al tocarla, sin esperar al servidor (como la web).
  bool leida;

  /// «28/10/2026 14:05», la hora del negocio.
  final String fechaTexto;

  /// El chat y el mensaje de la ficha del pedido del que habla, si tiene una publicada en un grupo (0 si no).
  final int conv;
  final int mensaje;

  /// El documento del que habla, si salió de una regla de las Reglas de notificación: se abren sus comentarios.
  final String entidadTipo;
  final int entidadId;

  /// Solicitud de devolución o reembolso asociada (`ReturnRequestStepNotification`, `ReembolsoPorTiendaNotification`).
  final int returnRequestId;

  /// Cuándo llegó, como hora local (los teléfonos están en el huso del negocio). Null si no se entiende.
  DateTime? get fecha => fechaDeAviso(fechaTexto);

  /// El título y el detalle de la fila ([partirAviso]).
  ({String titulo, String detalle}) get partes => partirAviso(msg);

  /// ¿Lleva a una página del sistema?
  bool get tieneEnlace => link.isNotEmpty && link != '#';
}

/// Lo que se abre al tocar un aviso.
enum AbreAviso { comentarios, fichaPedido, devolucion, solicitarDevolucion, enlace, nada }

/// A dónde lleva tocar un aviso, en el orden de la campana del chat web (`abrirNotificacion`), pero con lo que la app
/// ya pinta nativo:
/// 1. si salió de una regla de las Reglas de notificación (`entidad_tipo`), los comentarios de ese documento; también
///    si su enlace es el de esa conversación en el chat web (`/chat?hilo_tipo=…&hilo_id=…`), que abierto en el
///    navegador sería el chat web dentro de la app;
/// 2. si apunta a una devolución o reembolso (`/return-requests/{id}` o `/return-requests/create`), su ficha o
///    herramienta nativa en la app;
/// 3. si habla de un pedido con ficha en un grupo DONDE ESTOY ([tengoElChat]), esa ficha (la web abre el grupo y salta
///    a ella). En un grupo ajeno el servidor no la da («No perteneces a esta conversación»): va al enlace;
/// 4. si no, su página del sistema, en el navegador de la app.
/// [id] es el documento (1), la devolución/factura (2) o el mensaje de la ficha (3).
({AbreAviso abre, String tipo, int id}) destinoDeAviso(Notificacion n, {required bool Function(int conv) tengoElChat}) {
  if (n.entidadTipo.isNotEmpty && n.entidadId > 0) return (abre: AbreAviso.comentarios, tipo: n.entidadTipo, id: n.entidadId);
  final hilo = hiloDelEnlace(n.link);
  if (hilo != null) return (abre: AbreAviso.comentarios, tipo: hilo.tipo, id: hilo.id);
  if (n.returnRequestId > 0) return (abre: AbreAviso.devolucion, tipo: 'devolucion', id: n.returnRequestId);
  final dev = devolucionDelEnlace(n.link);
  if (dev != null) return (abre: dev.abre, tipo: 'devolucion', id: dev.id);
  if (n.conv > 0 && n.mensaje > 0 && tengoElChat(n.conv)) return (abre: AbreAviso.fichaPedido, tipo: 'pedido', id: n.mensaje);
  if (n.tieneEnlace) return (abre: AbreAviso.enlace, tipo: '', id: 0);
  return (abre: AbreAviso.nada, tipo: '', id: 0);
}

/// `/return-requests/113` → hoja nativa de esa devolución ([AbreAviso.devolucion]).
/// `/return-requests/create?transaction_id=45` (o `/return-requests`, `/return-requests/mis-solicitudes`, `/devoluciones`)
/// → herramienta nativa de devoluciones ([AbreAviso.solicitarDevolucion], con `id = transaction_id` o `0`).
({AbreAviso abre, int id})? devolucionDelEnlace(String link) {
  final limpio = link.trim();
  if (limpio.isEmpty || limpio == '#') return null;
  final u = Uri.tryParse(limpio);
  if (u == null) return null;
  final p = u.path.endsWith('/') && u.path.length > 1 ? u.path.substring(0, u.path.length - 1) : u.path;
  final mDetalle = RegExp(r'^/return-requests/(\d+)$').firstMatch(p);
  if (mDetalle != null) {
    final id = int.tryParse(mDetalle.group(1)!) ?? 0;
    if (id > 0) return (abre: AbreAviso.devolucion, id: id);
  }
  if (p == '/return-requests/create') {
    Map<String, String> q = const {};
    try {
      q = u.queryParameters;
    } on FormatException {
      q = const {};
    }
    return (abre: AbreAviso.solicitarDevolucion, id: aInt(q['transaction_id']));
  }
  if (p == '/return-requests' || p == '/return-requests/mis-solicitudes' || p == '/devoluciones') {
    return (abre: AbreAviso.solicitarDevolucion, id: 0);
  }
  return null;
}

/// `/chat?hilo_tipo=pedido&hilo_id=7` → el documento. La ruta ENTERA tiene que ser `/chat`: `/rutas/chat` también
/// termina así y es otra pantalla. Null si el enlace no es eso.
({String tipo, int id})? hiloDelEnlace(String link) {
  final u = Uri.tryParse(link.trim());
  if (u == null || (u.path != '/chat' && u.path != '/chat/')) return null;
  final Map<String, String> q;
  try {
    q = u.queryParameters;
  } on FormatException {
    // Un «%» suelto en el enlace: no es el de un hilo.
    return null;
  }
  final tipo = (q['hilo_tipo'] ?? '').trim();
  final id = aInt(q['hilo_id']);
  if (id <= 0 || !RegExp(r'^[a-z0-9_]{1,40}$').hasMatch(tipo)) return null;
  return (tipo: tipo, id: id);
}

/// «28/10/2026 14:05» → la fecha. Null si no tiene esa forma.
DateTime? fechaDeAviso(String s) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})(?:\s+(\d{1,2}):(\d{2}))?').firstMatch(s.trim());
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(3)!),
    int.parse(m.group(2)!),
    int.parse(m.group(1)!),
    int.parse(m.group(4) ?? '0'),
    int.parse(m.group(5) ?? '0'),
  );
}

/// Parte el aviso en título y detalle, como `partirAviso()` de la campana del chat web: los mensajes vienen como un
/// párrafo corrido y en una lista eso es un ladrillo. Se corta por los DOS PUNTOS (delante va de qué se trata,
/// detrás el caso); sin ellos, por la primera frase; uno corto se queda entero. Es solo presentación: el mensaje
/// entero sigue en el sistema.
({String titulo, String detalle}) partirAviso(String msg) {
  final t = msg.trim();
  if (t.isEmpty) return (titulo: 'Notificación', detalle: '');

  final dp = t.indexOf(': ');
  if (dp > 0 && dp <= 70) return (titulo: t.substring(0, dp), detalle: t.substring(dp + 2));

  final punto = t.indexOf('. ');
  if (punto > 0 && punto <= 70) return (titulo: t.substring(0, punto + 1), detalle: t.substring(punto + 2));

  if (t.length <= 90) return (titulo: t, detalle: '');
  // Sin partir un emoji por la mitad (la web corta igual por unidades de UTF-16).
  var corte = 70;
  final u = t.codeUnitAt(corte - 1);
  if (u >= 0xD800 && u <= 0xDBFF) corte--;
  return (titulo: '${t.substring(0, corte)}…', detalle: t);
}
