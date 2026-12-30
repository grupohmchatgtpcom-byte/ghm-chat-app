import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config.dart';
import 'cache_offline.dart';
import 'cliente_http.dart';
import 'red_telefono.dart';

/// Un error de la API, con el `motivo` que manda el servidor (`docs/API.md`).
/// La app decide qué hacer por el motivo, nunca por el texto.
class ApiError implements Exception {
  ApiError(this.status, this.mensaje, [this.motivo, this.cuerpo]);

  /// 0 cuando ni siquiera hubo respuesta (sin red), o cuando el 403 no es del sistema sino del anti-bots: las pantallas
  /// leen un 403 como «tu rol no puede» y le dirían eso a quien solo está bloqueado por su IP.
  final int status;
  final String mensaje;
  final String? motivo;

  /// La respuesta entera, cuando la hubo: Asistencias manda ahí su `codigo`, la `sugerencia` y la `persona` al día.
  final Map<String, dynamic>? cuerpo;

  /// El token ya no vale: hay que volver a vincular el teléfono (o, dentro de la cuenta de otro, volver a la propia:
  /// `suplantacion`, 26 oct 2026).
  bool get sesionPerdida => status == 401 && (motivo == 'token' || motivo == 'ranura' || motivo == 'suplantacion');

  /// Sin red, o el anti-bots del hosting con su página de «verificando tu navegador» en vez de datos: para la app
  /// es lo mismo. Se conserva todo (la cola, el token, lo guardado) y se reintenta.
  bool get sinRed => motivo == 'red' || motivo == 'verificacion';

  /// Lo que dice la barra de aviso mientras tanto.
  String get avisoCorto => motivo == 'verificacion' ? 'El servidor está verificando la conexión' : 'Sin conexión';

  @override
  String toString() => mensaje;
}

/// Los controladores del sistema contestan 200 con `success: 0` y su `msg` cuando no se pudo («Faltan 2 productos por
/// marcar…»): eso es un error para quien llama, con ese texto. El chat dice `ok: false`.
Map<String, dynamic> exigirExito(Map<String, dynamic> r) {
  final exito = r.containsKey('success') ? r['success'] : r['ok'];
  final bien = exito == true || exito == 1 || exito == '1';
  if (r.containsKey('success') || r.containsKey('ok')) {
    if (!bien) {
      final m = r['msg'] ?? r['error'] ?? r['mensaje'];
      throw ApiError(200, m is String && m.isNotEmpty ? m : 'No se pudo.');
    }
  }
  return r;
}

/// El cliente de la API del chat: pone el token en cada petición y convierte
/// cualquier respuesta en un mapa o en un [ApiError].
class Api {
  Api({http.Client? cliente}) : _cliente = cliente ?? clienteHttp();

  final http.Client _cliente;

  /// El token del teléfono (`ghmc_…`). Null hasta vincular.
  String? get token => _token;
  set token(String? t) {
    if (t == null && _token != null) salidas++;
    _token = t;
  }

  String? _token;

  /// Las veces que se salió de la sesión en este teléfono (el token pasó a null). Lo que empezó antes, como los reintentos de una
  /// ubicación en tiempo real (14 nov 2026), sabe así que ya no es de esta sesión, aunque luego haya entrado otra persona.
  int salidas = 0;

  /// Se llama cuando el servidor dice que el token ya no vale (lo
  /// desvincularon, caducó…). Lo engancha `AppEstado` para volver a vincular.
  void Function(ApiError error)? alPerderSesion;

  /// Se llama con cada respuesta buena del servidor: hay red. `AppEstado` lo usa para volver a pedir el arranque que no llegó al
  /// entrar sin red (con él, la hora del servidor: `HoraServidor`, 14 nov 2026).
  void Function()? alResponder;

  /// Caché de lectura offline para dashboards, catálogos y detalles de fichas.
  CacheOffline? cacheOffline;
  DateTime? _ultimoFalloRed;

  /// Si falló la red recientemente (últimos 90 s): acelera las peticiones cacheables para abrir pantallas al instante.
  /// Se reinicia de inmediato en cuanto entra cualquier respuesta del servidor o Android confirma reconexión.
  bool get sinRedReciente {
    final fallo = _ultimoFalloRed;
    if (fallo == null) return false;
    if (RedTelefono.instancia.conectadoActual.value == null && RedTelefono.instancia.conexionConfirmada) {
      _ultimoFalloRed = null;
      return false;
    }
    final recon = RedTelefono.instancia.ultimaReconexion;
    if (recon != null && recon.isAfter(fallo)) {
      _ultimoFalloRed = null;
      return false;
    }
    return DateTime.now().difference(fallo) < const Duration(seconds: 90);
  }

  /// Lee de la caché offline una petición GET guardada previamente (o null si no existe).
  Future<Map<String, dynamic>?> leerCache(String ruta, {Map<String, String>? query}) async {
    final c = await cacheOffline?.leer(ruta, query);
    if (c == null) return null;
    return <String, dynamic>{...c.datos, '_offline': true, '_offline_en': c.guardadoEn};
  }

  /// Comprueba si ya existe caché offline válida para esta ruta y query.
  Future<bool> tieneCache(String ruta, {Map<String, String>? query}) =>
      cacheOffline?.tiene(ruta, query) ?? Future<bool>.value(false);

  /// `X-Requested-With`, como el `fetch` de la web: los pasos del pedido (`SalesOrderController`) no entran sin ella, y
  /// ningún otro endpoint del chat la mira. `X-App-Version` (desde la 0.8.2): el servidor solo le da a la app lo que
  /// esta versión sabe atender, como los botones de deshacer un pedido (`TokenChatApp::versionAlMenos`).
  Map<String, String> get cabeceras => _cabecerasCon(token);

  Map<String, String> _cabecerasCon(String? t) => {
        'Accept': 'application/json',
        'X-Requested-With': 'XMLHttpRequest',
        'X-App-Version': versionApp,
        if (t != null) 'Authorization': 'Bearer $t',
      };

  /// La dirección de un adjunto. Se pide con [cabeceras]: sin el token, 401.
  String urlArchivo(int id) => '$apiBase/archivo/$id';

  /// [espera]: cuánto se aguarda la respuesta antes de darla por «sin red» (30 s; el terminal de asistencia pide menos,
  /// para no tener a la persona esperando con internet malo).
  Future<Map<String, dynamic>> get(String ruta, {Map<String, String>? query, Duration espera = const Duration(seconds: 30)}) async {
    final cache = cacheOffline;
    final cacheable = cache != null && cache.esCacheable(ruta, query);
    final sinRedOS = RedTelefono.instancia.sinConexionConfirmada;
    if (cacheable && sinRedOS) {
      final inmediato = await cache.leer(ruta, query);
      if (inmediato != null) {
        return <String, dynamic>{
          ...inmediato.datos,
          '_offline': true,
          '_offline_en': inmediato.guardadoEn,
        };
      }
    }
    var esperaEfectiva = sinRedOS && espera > const Duration(seconds: 2) ? const Duration(seconds: 2) : espera;
    if (cacheable) {
      // Anti-«señal fantasma»: si ya tenemos copia válida en caché, no bloqueamos 30 s con 1 barra sin tráfico;
      // esperamos máx. 5 s en el primer intento (y 1.5 s durante los 90 s posteriores a un corte).
      final topeConCache = sinRedReciente ? const Duration(milliseconds: 1500) : const Duration(seconds: 5);
      if (esperaEfectiva > topeConCache && await cache.tiene(ruta, query)) {
        esperaEfectiva = topeConCache;
      }
    }
    try {
      final r = await _pedir(() => _cliente.get(_uri(ruta, query), headers: cabeceras), espera: esperaEfectiva);
      if (cacheable) {
        unawaited(cache.guardar(ruta, query, r));
      }
      return r;
    } on ApiError catch (e) {
      if (cacheable && e.sinRed) {
        final guardado = await cache.leer(ruta, query);
        if (guardado != null) {
          return <String, dynamic>{
            ...guardado.datos,
            '_offline': true,
            '_offline_en': guardado.guardadoEn,
          };
        }
      }
      rethrow;
    }
  }

  /// Un GET con OTRO token que el de ahora: la lista de cuentas se pide con el del teléfono del Admin aunque esté
  /// dentro de otra (26 oct 2026). Su 401 no saca de nada: es de un token que no es el de la sesión.
  Future<Map<String, dynamic>> getCon(String otroToken, String ruta, {Map<String, String>? query}) {
    return _pedir(() => _cliente.get(_uri(ruta, query), headers: _cabecerasCon(otroToken)), usado: otroToken);
  }

  /// POST de formulario (`application/x-www-form-urlencoded`), como la web.
  Future<Map<String, dynamic>> post(String ruta, [Map<String, String>? campos]) {
    return _pedir(() => _cliente.post(_uri(ruta), headers: cabeceras, body: campos ?? const <String, String>{}));
  }

  /// DELETE con el token de la sesión (ej. eliminar una visita de Supervisión Master).
  Future<Map<String, dynamic>> delete(String ruta) {
    return _pedir(() => _cliente.delete(_uri(ruta), headers: cabeceras));
  }

  /// Un POST con el token con que empezó algo, aunque la sesión ya sea otra (14 nov 2026: los reintentos de una ubicación en
  /// tiempo real salen con el token con que se mandó la primera vez, no con el de la cuenta en que se esté). Como [getCon], su
  /// 401 solo saca si ese token sigue siendo el de la sesión.
  Future<Map<String, dynamic>> postCon(String otroToken, String ruta, [Map<String, String>? campos]) {
    return _pedir(() => _cliente.post(_uri(ruta), headers: _cabecerasCon(otroToken), body: campos ?? const <String, String>{}), usado: otroToken);
  }

  /// POST con el cuerpo en JSON, como el `fetch` de Asistencias: listas y mapas viajan tal cual (`fechas`,
  /// `versiones`). Sin el `Content-Type`, Laravel no lo lee y todos los campos llegan vacíos.
  Future<Map<String, dynamic>> postJson(String ruta, Map<String, dynamic> datos, {Duration espera = const Duration(seconds: 30)}) {
    return _pedir(
      () => _cliente.post(
        _uri(ruta),
        headers: {...cabeceras, 'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(datos),
      ),
      espera: espera,
    );
  }

  /// Un formulario `multipart/form-data`, como el `FormData` de la web, con un archivo opcional y SU tipo: el chat
  /// guarda en `chat_adjuntos.mime_type` el que diga la parte sin mirarlo, y sin él quedaría como
  /// `application/octet-stream`.
  Future<Map<String, dynamic>> formulario(
    String ruta, {
    required Map<String, String> campos,
    File? archivo,
    String campoArchivo = 'archivo',
    String? nombre,
    String? tipo,
  }) async {
    final pedido = http.MultipartRequest('POST', _uri(ruta))
      ..headers.addAll(cabeceras)
      ..fields.addAll(campos);
    if (archivo != null) {
      final int total;
      try {
        total = await archivo.length();
      } on FileSystemException {
        throw ApiError(0, 'El archivo ya no está en el teléfono.');
      }
      pedido.files.add(http.MultipartFile(
        campoArchivo,
        archivo.openRead(),
        total,
        filename: nombre ?? archivo.uri.pathSegments.last,
        contentType: tipo == null ? null : MediaType.parse(tipo),
      ));
    }
    return _pedir(() async => http.Response.fromStream(await _cliente.send(pedido)), espera: const Duration(minutes: 2));
  }

  /// Sube un archivo como el `FormData` de la web (`multipart/form-data`, el archivo en [campoArchivo]) y va diciendo
  /// cuánto lleva, de 0 a 1, para la barra de la burbuja. Espera hasta 5 minutos: un video de 30 MB con datos móviles
  /// tarda. El tipo lo decide el servidor mirando el contenido (`finfo`), no el nombre.
  Future<Map<String, dynamic>> subir(
    String ruta, {
    required Map<String, String> campos,
    required File archivo,
    required String nombre,
    String campoArchivo = 'archivo',
    void Function(double progreso)? alProgreso,
  }) async {
    final int total;
    try {
      total = await archivo.length();
    } on FileSystemException {
      throw ApiError(0, 'El archivo ya no está en el teléfono.');
    }
    final pedido = http.MultipartRequest('POST', _uri(ruta))
      ..headers.addAll(cabeceras)
      ..fields.addAll(campos);
    var enviados = 0;
    final contado = archivo.openRead().transform(StreamTransformer<List<int>, List<int>>.fromHandlers(
      handleData: (trozo, salida) {
        enviados += trozo.length;
        if (total > 0) alProgreso?.call((enviados / total).clamp(0.0, 1.0));
        salida.add(trozo);
      },
    ));
    pedido.files.add(http.MultipartFile(campoArchivo, contado, total, filename: nombre));
    return _pedir(() async => http.Response.fromStream(await _cliente.send(pedido)), espera: const Duration(minutes: 5));
  }

  /// Detecta MIME y extensión real mirando la firma binaria (magic bytes), igual que `App\Sigeh\Imagen`.
  static ({String mime, String ext})? _detectarImagenMimeYExt(Uint8List bytes) {
    if (bytes.length < 12) return null;
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return (mime: 'image/jpeg', ext: 'jpg');
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 && bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A) {
      return (mime: 'image/png', ext: 'png');
    }
    if (bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return (mime: 'image/webp', ext: 'webp');
    }
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x38 && (bytes[4] == 0x37 || bytes[4] == 0x39) && bytes[5] == 0x61) {
      return (mime: 'image/gif', ext: 'gif');
    }
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) return (mime: 'image/bmp', ext: 'bmp');
    if (bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70) {
      final marca = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (const {'heic', 'heix', 'hevc', 'hevx', 'mif1', 'msf1'}.contains(marca)) return (mime: 'image/heic', ext: 'heic');
      if (marca == 'heif') return (mime: 'image/heif', ext: 'heif');
      if (const {'avif', 'avis'}.contains(marca)) return (mime: 'image/avif', ext: 'avif');
    }
    if ((bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x2A && bytes[3] == 0x00) ||
        (bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0x00 && bytes[3] == 0x2A)) {
      return (mime: 'image/tiff', ext: 'tiff');
    }
    return null;
  }

  static String _ajustarExtensionImagen(String nombre, String extReal) {
    final m = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif|avif|tiff?)$', caseSensitive: false).firstMatch(nombre);
    if (m != null) {
      return '${nombre.substring(0, m.start)}.$extReal';
    }
    return nombre.contains('.') ? nombre : '$nombre.$extReal';
  }

  static Stream<List<int>> _streamEnTrozos(Uint8List bytes, void Function(int n) alEnviar) async* {
    const paso = 65536;
    for (var i = 0; i < bytes.length; i += paso) {
      final fin = (i + paso < bytes.length) ? i + paso : bytes.length;
      final trozo = Uint8List.sublistView(bytes, i, fin);
      alEnviar(trozo.length);
      yield trozo;
    }
  }

  /// Manda un formulario con fotos, como el `FormData` de la web (`fotos[]` repetido): el predespacho, la entrega y los
  /// comentarios de una ficha. Materializa los bytes antes del POST para que un caché temporal de Android no rompa el
  /// envío ni se confunda con «sin conexión». Va diciendo cuánto lleva de todo, de 0 a 1.
  Future<Map<String, dynamic>> enviarConFotos(
    String ruta, {
    required Map<String, String> campos,
    required List<File> fotos,
    String campo = 'fotos[]',
    List<String>? nombres,
    void Function(double progreso)? alProgreso,
  }) async {
    final pedido = http.MultipartRequest('POST', _uri(ruta))
      ..headers.addAll(cabeceras)
      ..fields.addAll(campos);
    final datos = <Uint8List>[];
    try {
      for (final f in fotos) {
        final b = await f.readAsBytes();
        if (b.isEmpty) {
          throw ApiError(0, 'Una de las fotos llegó vacía: quítala y vuelve a elegirla.');
        }
        datos.add(b);
      }
    } on FileSystemException {
      throw ApiError(0, 'Una de las fotos ya no está en el teléfono.');
    }
    final total = datos.fold<int>(0, (a, b) => a + b.length);
    var enviados = 0;
    for (var i = 0; i < datos.length; i++) {
      final bytes = datos[i];
      final det = _detectarImagenMimeYExt(bytes);
      var nombre = nombres != null && i < nombres.length && nombres[i].isNotEmpty ? nombres[i] : 'foto${i + 1}.jpg';
      if (det != null) nombre = _ajustarExtensionImagen(nombre, det.ext);
      final contado = _streamEnTrozos(bytes, (n) {
        enviados += n;
        if (total > 0) alProgreso?.call((enviados / total).clamp(0.0, 1.0));
      });
      pedido.files.add(http.MultipartFile(
        campo,
        contado,
        bytes.length,
        filename: nombre,
        contentType: det == null ? null : MediaType.parse(det.mime),
      ));
    }
    return _pedir(() async => http.Response.fromStream(await _cliente.send(pedido)), espera: const Duration(minutes: 5));
  }

  /// Un formulario con archivos en VARIOS campos (28 oct 2026, «cargar como compra»: la factura en `documentos[]` y la
  /// mercancía en `fotos[]`), como el `FormData` de la web: cada archivo con su campo, su nombre y su tipo (el servidor
  /// mira el contenido y la extensión). Materializa los bytes antes del POST para que archivos de galería/Photo Picker
  /// (incluyendo HEIC/HEIF/AVIF) no fallen a mitad de subida. Va diciendo cuánto lleva de todo, de 0 a 1.
  Future<Map<String, dynamic>> enviarConArchivos(
    String ruta, {
    required Map<String, String> campos,
    required List<({String campo, File archivo, String nombre, String? tipo})> archivos,
    void Function(double progreso)? alProgreso,
  }) async {
    final pedido = http.MultipartRequest('POST', _uri(ruta))
      ..headers.addAll(cabeceras)
      ..fields.addAll(campos);
    final datos = <Uint8List>[];
    try {
      for (final a in archivos) {
        final b = await a.archivo.readAsBytes();
        if (b.isEmpty) {
          throw ApiError(0, 'Uno de los archivos llegó vacío: quítalo y vuelve a elegirlo.');
        }
        datos.add(b);
      }
    } on FileSystemException {
      throw ApiError(0, 'Uno de los archivos ya no está en el teléfono: quítalo y vuelve a elegirlo.');
    }
    final total = datos.fold<int>(0, (a, b) => a + b.length);
    var enviados = 0;
    for (var i = 0; i < archivos.length; i++) {
      final a = archivos[i];
      final bytes = datos[i];
      final det = a.tipo == null ? _detectarImagenMimeYExt(bytes) : null;
      final nombre = det == null ? a.nombre : _ajustarExtensionImagen(a.nombre, det.ext);
      final tipoStr = a.tipo ?? det?.mime;
      final contado = _streamEnTrozos(bytes, (n) {
        enviados += n;
        if (total > 0) alProgreso?.call((enviados / total).clamp(0.0, 1.0));
      });
      pedido.files.add(http.MultipartFile(
        a.campo,
        contado,
        bytes.length,
        filename: nombre,
        contentType: tipoStr == null ? null : MediaType.parse(tipoStr),
      ));
    }
    return _pedir(() async => http.Response.fromStream(await _cliente.send(pedido)), espera: const Duration(minutes: 5));
  }

  /// Un formulario con UNA foto que está en memoria, sin pasar por el disco (9 nov 2026: el rostro de quien autoriza una
  /// devolución en almacén, que el motor de rostros entrega en JPEG).
  Future<Map<String, dynamic>> enviarConBytes(
    String ruta, {
    required Map<String, String> campos,
    required String campo,
    required List<int> datos,
    String nombre = 'foto.jpg',
    String tipo = 'image/jpeg',
  }) {
    return _pedir(() async {
      final pedido = http.MultipartRequest('POST', _uri(ruta))
        ..headers.addAll(cabeceras)
        ..fields.addAll(campos)
        ..files.add(http.MultipartFile.fromBytes(campo, datos, filename: nombre, contentType: MediaType.parse(tipo)));
      return http.Response.fromStream(await _cliente.send(pedido));
    }, espera: const Duration(minutes: 2));
  }

  /// Baja un adjunto a [destino] con el token (los del chat no son públicos). Se escribe en un `.parcial` y se
  /// renombra al acabar: una descarga cortada no deja un archivo roto que luego parezca bueno.
  ///
  /// Con [continuar], lo ya bajado en el `.parcial` se conserva si se corta, y la siguiente vez se pide solo lo que
  /// falta (`Range`); si el servidor no sabe dar trozos (contesta 200), empieza de cero. Lo usa la actualización
  /// de la app: 77 MB por datos se cortan, y empezar de nuevo cada vez no acababa nunca.
  Future<File> descargar(
    String url,
    File destino, {
    void Function(double progreso)? alProgreso,
    int tamanio = 0,
    bool continuar = false,
    Duration esperaRespuesta = const Duration(seconds: 30),
  }) async {
    final parcial = File('${destino.path}.parcial');
    final yaBajado = continuar && await parcial.exists() ? await parcial.length() : 0;
    final pedido = http.Request('GET', Uri.parse(url))..headers.addAll(cabeceras);
    if (yaBajado > 0) pedido.headers['Range'] = 'bytes=$yaBajado-';
    final http.StreamedResponse r;
    try {
      r = await _cliente.send(pedido).timeout(esperaRespuesta);
    } on SocketException {
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    } on IOException {
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    } on TimeoutException {
      throw ApiError(0, 'El servidor tardó demasiado. Revisa tu internet.', 'red');
    } on http.ClientException {
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    }
    if (r.statusCode == 416 && yaBajado > 0) {
      // Ya estaba entero: el servidor no tiene más que dar.
      if (await destino.exists()) await destino.delete();
      return parcial.rename(destino.path);
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final resp = await http.Response.fromStream(r);
      // El catálogo en PDF o Excel contesta el motivo en texto suelto (422, «más de 1500 productos»), que Laravel sirve
      // como text/html: se reconoce porque no es ni etiqueta ni JSON.
      final plano = r.statusCode == 422 ? utf8.decode(resp.bodyBytes, allowMalformed: true).trim() : '';
      if (plano.isNotEmpty && plano.length < 400 && !plano.startsWith('<') && !plano.startsWith('{')) throw ApiError(r.statusCode, plano);
      _leer(resp);
      throw ApiError(r.statusCode, 'No se pudo bajar el archivo.');
    }
    final esHtml = (r.headers['content-type'] ?? '').toLowerCase().startsWith('text/html');
    final sigue = r.statusCode == 206 && yaBajado > 0;
    final salida = parcial.openWrite(mode: sigue ? FileMode.append : FileMode.write);
    final totalStream = sigue
        ? yaBajado + (r.contentLength ?? (tamanio > yaBajado ? tamanio - yaBajado : 0))
        : (r.contentLength ?? tamanio);
    final total = tamanio > 0 && totalStream < tamanio ? tamanio : totalStream;
    var recibidos = sigue ? yaBajado : 0;
    var primero = true;
    try {
      await for (final trozo in r.stream.timeout(const Duration(seconds: 60))) {
        // La página del anti-bots también llega con 200 a un archivo: se reconoce por el contenido.
        if (primero && trozo.isNotEmpty) {
          primero = false;
          if (esHtml && _esPagina(trozo)) {
            throw ApiError(r.statusCode, _verificando, 'verificacion');
          }
        }
        salida.add(trozo);
        recibidos += trozo.length;
        if (total > 0) alProgreso?.call((recibidos / total).clamp(0.0, 1.0));
      }
      await salida.flush();
      await salida.close();
    } catch (e) {
      try {
        if (continuar && e is! ApiError) {
          await salida.flush();
        }
        await salida.close();
      } catch (_) {}
      // La página del anti-bots no es parte del archivo: esa sí se tira.
      if ((!continuar || e is ApiError) && await parcial.exists()) await parcial.delete();
      if (e is ApiError) rethrow;
      throw ApiError(0, 'Se cortó la descarga. Revisa tu internet.', 'red');
    }
    if (await destino.exists()) await destino.delete();
    return parcial.rename(destino.path);
  }

  Uri _uri(String ruta, [Map<String, String>? query]) {
    final uri = Uri.parse('$apiBase$ruta');
    return (query == null || query.isEmpty) ? uri : uri.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _pedir(
    Future<http.Response> Function() pedir, {
    Duration espera = const Duration(seconds: 30),
    String? usado,
  }) async {
    // El token con que sale: si al volver ya es otro (se cambió de cuenta mientras iba), su 401 no es de esta sesión.
    final conToken = usado ?? token;
    final http.Response r;
    try {
      r = await pedir().timeout(espera);
    } on SocketException {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    } on IOException {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    } on TimeoutException {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(0, 'El servidor tardó demasiado. Revisa tu internet.', 'red');
    } on http.ClientException {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    }
    return _leer(r, conToken);
  }

  Map<String, dynamic> _leer(http.Response r, [String? conToken]) {
    // El anti-bots del hosting (Imunify360 WebShield) cambia CUALQUIER respuesta de un teléfono del que desconfía
    // (sobre todo con datos móviles) por su página «verificando tu navegador»: un 200 con HTML. Se reconoce por el
    // contenido, nunca por el content-type (`ajax/poll` sale como text/html y es JSON). La app no puede pasar ese
    // desafío: se trata como sin red, para no sacar mensajes de la cola ni mandar a vincular. Un 5xx en HTML es una
    // página de error del servidor y sigue siendo eso.
    // A una subida, el mismo anti-bots no le manda su página: le responde 415 (el servidor del chat no lo usa nunca).
    // Y a una llamada sin su cookie de verificación, que Chrome consigue navegando y la app no, un 403 de 107 bytes que
    // no empieza por `<` (5 nov 2026): por eso va antes de leer el JSON, donde su texto en inglés pasaba por el del sistema.
    if (r.statusCode == 403 && _nombraAlAntiBots(r.bodyBytes)) {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(0, _verificando, 'verificacion');
    }
    if ((r.statusCode < 500 && _esPagina(r.bodyBytes)) || r.statusCode == 415) {
      _ultimoFalloRed = DateTime.now();
      throw ApiError(r.statusCode, _verificando, 'verificacion');
    }
    Map<String, dynamic>? cuerpo;
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) {
        cuerpo = d;
      } else if (d is List) {
        // Hay endpoints de la web que contestan una lista suelta (la búsqueda de clientes del POS): llega en `lista`.
        cuerpo = {'lista': d};
      }
    } catch (_) {
      // Una página de error del servidor (HTML): se queda sin cuerpo.
    }
    if (r.statusCode >= 200 && r.statusCode < 300 && cuerpo != null) {
      _ultimoFalloRed = null;
      alResponder?.call();
      return cuerpo;
    }
    // `error` en el chat, `msg` en los controladores del sistema (pedidos, comentarios), `mensaje` en Asistencias y
    // `message` en los de Laravel.
    final texto = cuerpo?['error'] ?? cuerpo?['msg'] ?? cuerpo?['mensaje'] ?? cuerpo?['message'];
    final error = ApiError(
      r.statusCode,
      texto is String && texto.isNotEmpty
          ? texto
          : switch (r.statusCode) {
              429 => 'Demasiados intentos. Espera un momento.',
              413 => 'El archivo pesa demasiado para el servidor.',
              _ => 'El servidor respondió ${r.statusCode}.',
            },
      cuerpo?['motivo'] is String ? cuerpo!['motivo'] as String : null,
      cuerpo,
    );
    if (error.sesionPerdida && (conToken == null || conToken == token)) {
      alPerderSesion?.call(error);
    }
    throw error;
  }

  static const _verificando = 'El servidor está verificando la conexión. Se reintenta solo.';

  /// ¿El cuerpo nombra a Imunify360? Se mira en crudo y no una clave: de ese 403 solo se conocen sus 107 bytes y su texto.
  static bool _nombraAlAntiBots(List<int> bytes) => utf8.decode(bytes, allowMalformed: true).toLowerCase().contains('imunify360');

  /// ¿Empieza por `<` (saltando espacios y la marca BOM)? Entonces es una página, no los datos.
  static bool _esPagina(List<int> bytes) {
    var i = 0;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) i = 3;
    while (i < bytes.length && (bytes[i] == 0x20 || bytes[i] == 0x09 || bytes[i] == 0x0A || bytes[i] == 0x0D)) {
      i++;
    }
    return i < bytes.length && bytes[i] == 0x3C;
  }
}
