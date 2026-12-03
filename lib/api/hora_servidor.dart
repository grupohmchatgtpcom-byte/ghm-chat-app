import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../modelos/util.dart';
import 'almacen_local.dart';

/// El reloj del arranque del teléfono (`elapsedRealtime`, por el canal `ghm.chat/reloj`, el mismo de `RelojServidor`): lo que
/// cuenta desde que se encendió, aunque duerma, y que nadie mueve a mano; y cuántas veces se ha encendido.
typedef RelojDelArranqueDelTelefono = Future<({int transcurrido, int arranques})> Function();

/// La hora del servidor en el teléfono (14 nov 2026). Las horas del chat (la `fecha` de un mensaje, y el `hasta` y el
/// `actualizada` de una ubicación en tiempo real) son las del reloj de pared del servidor, sin huso, y `aFecha` las lee como
/// hora local. El reloj del teléfono puede ir unos minutos adelantado o atrasado (se cambia a mano), o estar en otro huso: con
/// él, una ubicación «en vivo» se daba por terminada antes de tiempo, o seguía enseñando «Detener» ya vencida.
///
/// Cada arranque que llega del servidor trae su hora (`servidor.ahora`): de ahí sale el desfase, como en Tareas
/// (`TareasEstado.desfase`). [ahora] es un `DateTime` local cuyos campos son los del reloj del servidor, lo mismo que da
/// `aFecha`: se comparan sin más. La del arranque GUARDADO no sirve (es la de cuando se guardó): se ancla solo al llegar uno.
///
/// El desfase se mide contra el reloj de pared del teléfono, que se puede mover con la app abierta: por eso cada ancla apunta
/// también el reloj del arranque, que nadie mueve, y al volver a la app ([rehacer]) la hora del servidor se saca de él y el
/// desfase se pone al día (revisión del 14 nov 2026: antes, adelantar el reloj 15 min daba por terminada una ubicación a la que
/// le quedaban 10). Si se entró sin red, `AppEstado` vuelve a pedir el arranque en cuanto el servidor contesta algo.
class HoraServidor {
  HoraServidor._();

  /// La hora del servidor menos la del teléfono, medida al llegar el último arranque (y rehecha al volver a la app). Cero hasta
  /// entonces.
  static Duration desfase = Duration.zero;

  /// ¿Llegó ya algún arranque con la hora del servidor?
  static bool conocida = false;

  /// El reloj del teléfono (las pruebas ponen el suyo).
  static DateTime Function() reloj = DateTime.now;

  /// El reloj del arranque (las pruebas ponen el suyo).
  static RelojDelArranqueDelTelefono arranque = _delTelefono;

  /// Sube cada vez que el desfase cambia: la burbuja y la pantalla del mapa se repintan con la hora buena.
  static final cambios = ValueNotifier<int>(0);

  /// La hora del servidor en la última ancla, con lo que marcaba el reloj del arranque en ese momento.
  static ({DateTime servidor, int transcurrido, int arranques})? _ancla;

  /// Almacén para conservar la última ancla monotónica entre reinicios de la app mientras el teléfono siga encendido.
  static AlmacenLocal? local;

  static const _claveAncla = 'hora_servidor_ancla';

  /// Sube con cada ancla: lo que llegue tarde de una anterior no pisa a la nueva.
  static int _anclas = 0;

  /// La hora del servidor, ahora mismo.
  static DateTime ahora() => reloj().add(desfase);

  /// Fecha y hora del servidor en formato SQL local (`YYYY-MM-DD HH:mm:ss`).
  static String formatoSql([DateTime? d]) {
    final x = d ?? ahora();
    String dos(int v) => '$v'.padLeft(2, '0');
    return '${x.year}-${dos(x.month)}-${dos(x.day)} ${dos(x.hour)}:${dos(x.minute)}:${dos(x.second)}';
  }

  /// Lo que dijo el servidor al llegar (`servidor.ahora` del arranque: `2026-11-14T15:45:12-04:00`), contra el reloj del
  /// teléfono. Sin una hora que leer, se queda como estaba.
  static void anclar(String iso) {
    final pared = paredDe(iso);
    if (pared == null) return;
    _poner(pared.difference(reloj()));
    conocida = true;
    final n = ++_anclas;
    _ancla = null;
    unawaited(_apuntarArranque(n));
  }

  /// Al volver a la app: la hora del servidor otra vez, con lo que contó el reloj del arranque desde la última ancla, y el
  /// desfase al día con el reloj de pared de ahora. Corrige lo que se movió el reloj del teléfono mientras tanto (a mano en
  /// Ajustes, o la red). Sin ancla, o sin el reloj del arranque (fuera de Android), queda como estaba.
  static Future<void> rehacer() async {
    final ancla = _ancla;
    if (ancla == null) return;
    final n = _anclas;
    try {
      final a = await arranque();
      // Se reinició el teléfono (el reloj del arranque volvió a empezar), o mientras tanto llegó otra ancla.
      if (n != _anclas || a.arranques != ancla.arranques || a.transcurrido < ancla.transcurrido) return;
      final servidor = ancla.servidor.add(Duration(milliseconds: a.transcurrido - ancla.transcurrido));
      _poner(servidor.difference(reloj()));
    } catch (_) {
      // Sin el reloj del arranque: se queda con el desfase de antes.
    }
  }

  static Future<void> _apuntarArranque(int n) async {
    try {
      final a = await arranque();
      if (n != _anclas) return;
      final srv = ahora();
      _ancla = (servidor: srv, transcurrido: a.transcurrido, arranques: a.arranques);
      final al = local;
      if (al != null) {
        unawaited(al.guardar(
          _claveAncla,
          jsonEncode({'iso': srv.toIso8601String(), 'transcurrido': a.transcurrido, 'arranques': a.arranques}),
        ));
      }
    } catch (_) {
      // Fuera de Android (o en las pruebas): sin el reloj del arranque, [rehacer] no hace nada.
    }
  }

  /// Restaura la hora del servidor tras reabrir la app completamente sin señal, siempre que el teléfono no se haya
  /// reiniciado (`arranques` coincide y `elapsedRealtime` avanzó).
  static Future<void> restaurarAnclaDe(AlmacenLocal? almacen) async {
    local ??= almacen;
    final al = almacen ?? local;
    if (al == null || conocida) return;
    try {
      final crudo = await al.leer(_claveAncla);
      if (crudo == null || crudo.isEmpty) return;
      final g = jsonDecode(crudo);
      if (g is! Map<String, dynamic>) return;
      final pared = paredDe(aTexto(g['iso']));
      final transcurrido = aInt(g['transcurrido']);
      final arranques = aInt(g['arranques']);
      if (pared == null || transcurrido <= 0) return;
      final a = await arranque();
      if (conocida || a.arranques != arranques || a.transcurrido < transcurrido) return;
      final servidor = pared.add(Duration(milliseconds: a.transcurrido - transcurrido));
      _poner(servidor.difference(reloj()));
      _ancla = (servidor: pared, transcurrido: transcurrido, arranques: arranques);
      conocida = true;
    } catch (_) {
      // Sin ancla legible o fuera de Android: sigue con el reloj local hasta que conteste el servidor.
    }
  }

  static void _poner(Duration d) {
    final antes = desfase;
    desfase = d;
    if ((d - antes).abs() >= const Duration(seconds: 1)) cambios.value++;
  }

  static Future<({int transcurrido, int arranques})> _delTelefono() async {
    final r = await const MethodChannel('ghm.chat/reloj').invokeMapMethod<String, dynamic>('arranque');
    return (transcurrido: aInt(r?['transcurrido']), arranques: aInt(r?['arranques']));
  }

  /// Los campos de pared de una hora ISO, sin su huso: como `aFecha` lee las del chat. Null si no es una hora.
  static DateTime? paredDe(String iso) {
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?)').firstMatch(iso.trim());
    return m == null ? null : DateTime.tryParse('${m.group(1)}T${m.group(2)}');
  }

  @visibleForTesting
  static void reiniciar() {
    desfase = Duration.zero;
    conocida = false;
    reloj = DateTime.now;
    arranque = _delTelefono;
    local = null;
    _ancla = null;
    _anclas++;
  }
}
