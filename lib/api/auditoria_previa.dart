import '../modelos/auditoria_previa.dart';
import '../modelos/util.dart';
import 'api.dart';

/// Cliente de la API de «Auditoría previa» (`routes/chat_app.php`).
class AuditoriaPreviaApi {
  AuditoriaPreviaApi(this._api);

  final Api _api;

  Future<AuditoriaPreviaDatos> datos() async {
    final r = exigirExito(await _api.get('/mi-panel/auditoria-previa'));
    return AuditoriaPreviaDatos.fromJson(r);
  }

  Future<DestinosAuditoriaPrevia> destinos() async {
    final r = exigirExito(await _api.get('/auditoria-previa/destinos'));
    return DestinosAuditoriaPrevia.fromJson(r);
  }

  Future<({String msg, AuditoriaPreviaMensaje? estado})> enviar({
    required int mensajeId,
    required String motivo,
    String prioridad = 'alta',
    String destinoTipo = '',
    int? asignadoUserId,
    int? asignadoSeccionId,
  }) async {
    final body = <String, dynamic>{
      'mensaje_id': mensajeId,
      'motivo': motivo.trim(),
      'prioridad': prioridad,
      if (destinoTipo.isNotEmpty) 'destino_tipo': destinoTipo,
      if (asignadoUserId != null && asignadoUserId > 0) 'asignado_user_id': asignadoUserId,
      if (asignadoSeccionId != null && asignadoSeccionId > 0) 'asignado_seccion_id': asignadoSeccionId,
    };
    final r = exigirExito(await _api.postJson('/auditoria-previa', body));
    final aud = r['auditoria_previa'];
    return (
      msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Enviado a Auditoría previa.',
      estado: aud is Map<String, dynamic> ? AuditoriaPreviaMensaje.fromJson(aud) : null,
    );
  }

  Future<({String msg, AuditoriaPreviaDatos? datos})> asignar({
    required int id,
    required String destinoTipo,
    int? asignadoUserId,
    int? asignadoSeccionId,
    String nota = '',
  }) async {
    final r = exigirExito(await _api.postJson('/mi-panel/auditoria-previa/$id/asignar', {
      'destino_tipo': destinoTipo,
      if (asignadoUserId != null && asignadoUserId > 0) 'asignado_user_id': asignadoUserId,
      if (asignadoSeccionId != null && asignadoSeccionId > 0) 'asignado_seccion_id': asignadoSeccionId,
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
      'con_datos': true,
    }));
    final d = r['datos'];
    return (
      msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Asignación guardada.',
      datos: d is Map<String, dynamic> ? AuditoriaPreviaDatos.fromJson(d) : null,
    );
  }

  Future<({String msg, AuditoriaPreviaDatos? datos})> reportarSolucion({
    required int id,
    required String nota,
  }) async {
    final r = exigirExito(await _api.postJson('/mi-panel/auditoria-previa/$id/solucion', {
      'nota': nota.trim(),
      'con_datos': true,
    }));
    final d = r['datos'];
    return (
      msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Solución reportada.',
      datos: d is Map<String, dynamic> ? AuditoriaPreviaDatos.fromJson(d) : null,
    );
  }

  Future<({String msg, AuditoriaPreviaDatos? datos})> aprobar({
    required int id,
    String nota = '',
  }) async {
    final r = exigirExito(await _api.postJson('/mi-panel/auditoria-previa/$id/aprobar', {
      if (nota.trim().isNotEmpty) 'nota': nota.trim(),
      'con_datos': true,
    }));
    final d = r['datos'];
    return (
      msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Auditoría aprobada y liberada.',
      datos: d is Map<String, dynamic> ? AuditoriaPreviaDatos.fromJson(d) : null,
    );
  }

  Future<({String msg, AuditoriaPreviaDatos? datos})> comentar({
    required int id,
    required String nota,
  }) async {
    final r = exigirExito(await _api.postJson('/mi-panel/auditoria-previa/$id/comentar', {
      'nota': nota.trim(),
      'con_datos': true,
    }));
    final d = r['datos'];
    return (
      msg: aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Comentario agregado.',
      datos: d is Map<String, dynamic> ? AuditoriaPreviaDatos.fromJson(d) : null,
    );
  }
}
