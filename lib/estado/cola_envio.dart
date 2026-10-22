import 'dart:convert';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';

/// Un texto (o un contacto compartido) escrito sin red, guardado en el teléfono hasta que sale.
class Pendiente {
  Pendiente({
    required this.conv,
    required this.contenido,
    required this.clienteUuid,
    this.respondeA,
    required this.fecha,
    this.tipo = 'texto',
  });

  factory Pendiente.fromJson(Map<String, dynamic> j) => Pendiente(
        conv: aInt(j['conv']),
        contenido: aTexto(j['contenido']),
        clienteUuid: aTexto(j['cliente_uuid']),
        respondeA: j['responde_a'] == null ? null : aInt(j['responde_a']),
        fecha: aFecha(j['fecha']) ?? DateTime.now(),
        tipo: aTexto(j['tipo']) == 'contacto' ? 'contacto' : 'texto',
      );

  final int conv;
  final String contenido;
  final String clienteUuid;
  final int? respondeA;
  final DateTime fecha;

  /// `texto` o `contacto` (el JSON de la persona): los dos únicos que acepta `ajax/enviar`.
  final String tipo;

  Map<String, dynamic> toJson() => {
        'conv': conv,
        'contenido': contenido,
        'cliente_uuid': clienteUuid,
        'responde_a': respondeA,
        'fecha': fecha.toIso8601String(),
        'tipo': tipo,
      };
}

/// La cola de envío, como la de la web (`cliente_uuid`, IndexedDB): lo que se
/// escribió sin red queda guardado en el teléfono y sale solo cuando vuelve
/// la señal, aunque se haya cerrado el chat o la app. El `cliente_uuid` hace
/// que un reintento no duplique el mensaje en el servidor.
class ColaEnvio {
  ColaEnvio(this.api, this.local, this.miId);

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  final List<Pendiente> pendientes = [];
  bool _cargada = false;
  bool _vaciando = false;

  String get _clave => 'u${miId}_cola';

  Future<void> cargar() async {
    if (_cargada) return;
    _cargada = true;
    final crudo = await local?.leer(_clave);
    if (crudo == null) return;
    try {
      final d = jsonDecode(crudo);
      if (d is List) {
        pendientes
          ..clear()
          ..addAll(d.whereType<Map<String, dynamic>>().map(Pendiente.fromJson).where((p) => p.conv > 0 && p.contenido.isNotEmpty));
      }
    } catch (_) {}
  }

  List<Pendiente> deConversacion(int conv) => pendientes.where((p) => p.conv == conv).toList();

  bool contiene(String clienteUuid) => pendientes.any((p) => p.clienteUuid == clienteUuid);

  Future<void> agregar(Pendiente p) async {
    if (contiene(p.clienteUuid)) return;
    pendientes.add(p);
    await _guardar();
  }

  Future<void> quitar(String clienteUuid) async {
    pendientes.removeWhere((p) => p.clienteUuid == clienteUuid);
    await _guardar();
  }

  /// Manda lo pendiente, en orden. Se para al primer «sin red» (lo demás
  /// tampoco saldría). Un rechazo del servidor (sin acceso, borrado…) se saca
  /// de la cola y se avisa: reintentarlo no lo arreglaría.
  Future<void> vaciar({
    void Function(Pendiente p, Mensaje real)? alEnviar,
    void Function(Pendiente p, String error)? alRechazar,
  }) async {
    if (_vaciando || pendientes.isEmpty) return;
    _vaciando = true;
    try {
      for (final p in List<Pendiente>.of(pendientes)) {
        try {
          final r = await api.post('/ajax/enviar', {
            'conversacion_id': '${p.conv}',
            'tipo': p.tipo,
            'contenido': p.contenido,
            'cliente_uuid': p.clienteUuid,
            if (p.respondeA != null) 'responde_a': '${p.respondeA}',
          });
          await quitar(p.clienteUuid);
          alEnviar?.call(p, Mensaje.fromJson(aMapa(r['mensaje'])));
        } on ApiError catch (e) {
          if (e.sinRed || e.status >= 500 || e.status == 429) break;
          await quitar(p.clienteUuid);
          alRechazar?.call(p, e.mensaje);
        }
      }
    } finally {
      _vaciando = false;
    }
  }

  Future<void> _guardar() async {
    final l = local;
    if (l != null) await l.guardar(_clave, jsonEncode(pendientes.map((p) => p.toJson()).toList()));
  }
}
