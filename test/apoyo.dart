import 'dart:convert';

import 'package:chat_ghm/api/sesion.dart';
import 'package:http/http.dart' as http;

/// Una respuesta JSON en UTF-8, como la del servidor.
http.Response respuestaJson(Object cuerpo, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(cuerpo)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// El almacén del token sin Android.
class AlmacenFalso implements AlmacenToken {
  AlmacenFalso([this.token]);

  String? token;

  @override
  Future<String?> leer() async => token;

  @override
  Future<void> guardar(String t) async => token = t;

  @override
  Future<void> borrar() async => token = null;

  String? cuenta;

  @override
  Future<String?> leerCuenta() async => cuenta;

  @override
  Future<void> guardarCuenta(String? datos) async => cuenta = datos;
}

/// Un mensaje con la forma de `ajax/mensajes` (`docs/API.md`).
Map<String, dynamic> mensajeJson({
  required int id,
  String tipo = 'texto',
  String contenido = 'Hola',
  int usuarioId = 7,
  bool esMio = false,
  String fecha = '2026-10-17 07:38:13',
  Map<String, dynamic>? adjunto,
  Map<String, dynamic>? accion,
  Map<String, dynamic>? respondeInfo,
  List<Map<String, dynamic>> reacciones = const [],
}) =>
    {
      'id': id,
      'usuario_id': usuarioId,
      'autor_nombre': 'Ana Pérez',
      'autor_cargo': 'VENDEDOR',
      'es_mio': esMio,
      'leido': false,
      'fijado': false,
      'reenviado': false,
      'tipo': tipo,
      'contenido': contenido,
      'responde_a': respondeInfo?['id'],
      'responde_info': respondeInfo,
      'editado': false,
      'fecha': fecha,
      'adjunto': adjunto,
      'accion': accion,
      'reacciones': reacciones,
    };

/// Una conversación con la forma de `ajax/conversaciones`.
Map<String, dynamic> conversacionJson({required int id, String tipo = 'privada', String titulo = 'Ana Pérez', int noLeidos = 0, bool archivado = false}) => {
      'id': id,
      'tipo': tipo,
      'es_propia': false,
      'titulo': titulo,
      'subtitulo': 'VENDEDOR',
      'foto': null,
      'otro_usuario_id': tipo == 'grupo' ? 0 : 7,
      'en_linea': false,
      'favorito': false,
      'archivado': archivado,
      'silenciado': false,
      'no_leidos': noLeidos,
      'menciones': 0,
      'ultimo_leido_id': 10,
      'ultimo_mensaje_id': 12,
      'ultimo_mensaje_texto': 'Tú: **listo**',
      'ultimo_mensaje_fecha': '2026-10-17 07:38:13',
      'fecha_ultimo_mensaje': '2026-10-17 07:38:13',
    };
