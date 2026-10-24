import 'dart:convert';

import 'package:flutter/services.dart';

import '../api/almacen_local.dart';
import '../modelos/util.dart';

/// El reloj del arranque del teléfono: lo que cuenta desde que se encendió y cuántas veces se ha encendido.
typedef RelojDelArranque = Future<({int transcurrido, int arranques})> Function();

/// La hora del SERVIDOR para tomar asistencia sin conexión (0.7.3, `App\Asistencia\Servicios\RelojFirmado`).
///
/// El reloj del teléfono no sirve: se cambia en Ajustes. Cada vez que el terminal habla con el servidor se queda con
/// su hora firmada (`reloj`: `ms` y `sello`) y con el reloj del ARRANQUE del teléfono (`elapsedRealtime`), que sigue
/// contando aunque el teléfono duerma y que nadie puede mover. Una marca sin señal lleva la hora del sello más lo que
/// ese reloj contó desde entonces, y el sello; el servidor la acepta si cae entre el sello y su ahora.
///
/// Si el teléfono se reinició desde el último sello, ese reloj volvió a empezar: la marca va con la hora del teléfono
/// y sin sello, y el servidor revisa el horario con la suya al llegar, como siempre.
class RelojServidor {
  RelojServidor(this._local, {RelojDelArranque? arranque, int Function()? telefono})
      : _arranque = arranque ?? _delTelefono,
        _telefono = telefono ?? (() => DateTime.now().millisecondsSinceEpoch);

  static const _clave = 'asistencia_reloj';
  static const _canal = MethodChannel('ghm.chat/reloj');

  final AlmacenLocal _local;
  final RelojDelArranque _arranque;
  final int Function() _telefono;

  static Future<({int transcurrido, int arranques})> _delTelefono() async {
    final r = await _canal.invokeMapMethod<String, dynamic>('arranque');
    return (transcurrido: aInt(r?['transcurrido']), arranques: aInt(r?['arranques']));
  }

  /// Lo que dijo el servidor (`{ms, sello}`), apuntado contra el reloj del arranque.
  Future<void> anclar(Object? reloj) async {
    final r = aMapa(reloj);
    if (aInt(r['ms']) <= 0 || aTexto(r['sello']).isEmpty) return;
    try {
      final a = await _arranque();
      await _local.guardar(
          _clave, jsonEncode({'ms': aInt(r['ms']), 'sello': aTexto(r['sello']), 'transcurrido': a.transcurrido, 'arranques': a.arranques}));
    } catch (_) {
      // Sin el reloj del arranque no hay hora del servidor: las marcas irán con la del teléfono.
    }
  }

  /// La hora de una marca que se toma ahora: la del servidor si hay sello de este mismo arranque, si no la del
  /// teléfono (y sin sello).
  Future<({int ms, bool verificada, String? sello})> ahora() async {
    final telefono = _telefono();
    try {
      final g = aMapa(jsonDecode(await _local.leer(_clave) ?? 'null'));
      if (g.isEmpty) return (ms: telefono, verificada: false, sello: null);
      final a = await _arranque();
      final desde = a.transcurrido - aInt(g['transcurrido']);
      if (a.arranques != aInt(g['arranques']) || desde < 0) return (ms: telefono, verificada: false, sello: null);
      return (ms: aInt(g['ms']) + desde, verificada: true, sello: aTexto(g['sello']));
    } catch (_) {
      return (ms: telefono, verificada: false, sello: null);
    }
  }
}
