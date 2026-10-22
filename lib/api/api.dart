import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config.dart';

/// Un error de la API, con el `motivo` que manda el servidor (`docs/API.md`).
/// La app decide qué hacer por el motivo, nunca por el texto.
class ApiError implements Exception {
  ApiError(this.status, this.mensaje, [this.motivo]);

  /// 0 cuando ni siquiera hubo respuesta (sin red).
  final int status;
  final String mensaje;
  final String? motivo;

  /// El token ya no vale: hay que volver a vincular el teléfono.
  bool get sesionPerdida => status == 401 && (motivo == 'token' || motivo == 'ranura');

  /// Sin red, o el anti-bots del hosting con su página de «verificando tu navegador» en vez de datos: para la app
  /// es lo mismo. Se conserva todo (la cola, el token, lo guardado) y se reintenta.
  bool get sinRed => motivo == 'red' || motivo == 'verificacion';

  /// Lo que dice la barra de aviso mientras tanto.
  String get avisoCorto => motivo == 'verificacion' ? 'El servidor está verificando la conexión' : 'Sin conexión';

  @override
  String toString() => mensaje;
}

/// El cliente de la API del chat: pone el token en cada petición y convierte
/// cualquier respuesta en un mapa o en un [ApiError].
class Api {
  Api({http.Client? cliente}) : _cliente = cliente ?? http.Client();

  final http.Client _cliente;

  /// El token del teléfono (`ghmc_…`). Null hasta vincular.
  String? token;

  /// Se llama cuando el servidor dice que el token ya no vale (lo
  /// desvincularon, caducó…). Lo engancha `AppEstado` para volver a vincular.
  void Function(ApiError error)? alPerderSesion;

  Map<String, String> get cabeceras => {
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// La dirección de un adjunto. Se pide con [cabeceras]: sin el token, 401.
  String urlArchivo(int id) => '$apiBase/archivo/$id';

  Future<Map<String, dynamic>> get(String ruta, {Map<String, String>? query}) {
    return _pedir(() => _cliente.get(_uri(ruta, query), headers: cabeceras));
  }

  /// POST de formulario (`application/x-www-form-urlencoded`), como la web.
  Future<Map<String, dynamic>> post(String ruta, [Map<String, String>? campos]) {
    return _pedir(() => _cliente.post(_uri(ruta), headers: cabeceras, body: campos ?? const <String, String>{}));
  }

  Uri _uri(String ruta, [Map<String, String>? query]) {
    final uri = Uri.parse('$apiBase$ruta');
    return (query == null || query.isEmpty) ? uri : uri.replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> _pedir(Future<http.Response> Function() pedir) async {
    final http.Response r;
    try {
      r = await pedir().timeout(const Duration(seconds: 30));
    } on SocketException {
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    } on TimeoutException {
      throw ApiError(0, 'El servidor tardó demasiado. Revisa tu internet.', 'red');
    } on http.ClientException {
      throw ApiError(0, 'Sin conexión. Revisa tu internet.', 'red');
    }
    return _leer(r);
  }

  Map<String, dynamic> _leer(http.Response r) {
    // El anti-bots del hosting (Imunify360 WebShield) cambia CUALQUIER respuesta de un teléfono del que desconfía
    // (sobre todo con datos móviles) por su página «verificando tu navegador»: un 200 con HTML. Se reconoce por el
    // contenido, nunca por el content-type (`ajax/poll` sale como text/html y es JSON). La app no puede pasar ese
    // desafío: se trata como sin red, para no sacar mensajes de la cola ni mandar a vincular. Un 5xx en HTML es una
    // página de error del servidor y sigue siendo eso.
    if (r.statusCode < 500 && _esPagina(r.bodyBytes)) {
      throw ApiError(r.statusCode, 'El servidor está verificando la conexión. Se reintenta solo.', 'verificacion');
    }
    Map<String, dynamic>? cuerpo;
    try {
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (d is Map<String, dynamic>) {
        cuerpo = d;
      }
    } catch (_) {
      // Una página de error del servidor (HTML): se queda sin cuerpo.
    }
    if (r.statusCode >= 200 && r.statusCode < 300 && cuerpo != null) {
      return cuerpo;
    }
    final texto = cuerpo?['error'] ?? cuerpo?['message'];
    final error = ApiError(
      r.statusCode,
      texto is String && texto.isNotEmpty
          ? texto
          : (r.statusCode == 429 ? 'Demasiados intentos. Espera un momento.' : 'El servidor respondió ${r.statusCode}.'),
      cuerpo?['motivo'] is String ? cuerpo!['motivo'] as String : null,
    );
    if (error.sesionPerdida) {
      alPerderSesion?.call(error);
    }
    throw error;
  }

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
