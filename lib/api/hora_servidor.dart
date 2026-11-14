import 'package:flutter/foundation.dart';

/// La hora del servidor en el teléfono (14 nov 2026). Las horas del chat (la `fecha` de un mensaje, y el `hasta` y el
/// `actualizada` de una ubicación en tiempo real) son las del reloj de pared del servidor, sin huso, y `aFecha` las lee como
/// hora local. El reloj del teléfono puede ir unos minutos adelantado o atrasado (se cambia a mano), o estar en otro huso: con
/// él, una ubicación «en vivo» se daba por terminada antes de tiempo, o seguía enseñando «Detener» ya vencida.
///
/// Cada arranque que llega del servidor trae su hora (`servidor.ahora`): de ahí sale el desfase, como en Tareas
/// (`TareasEstado.desfase`). [ahora] es un `DateTime` local cuyos campos son los del reloj del servidor, lo mismo que da
/// `aFecha`: se comparan sin más. La del arranque GUARDADO no sirve (es la de cuando se guardó): se ancla solo al llegar uno.
class HoraServidor {
  HoraServidor._();

  /// La hora del servidor menos la del teléfono, medida al llegar el último arranque. Cero hasta entonces.
  static Duration desfase = Duration.zero;

  /// ¿Llegó ya algún arranque con la hora del servidor?
  static bool conocida = false;

  /// El reloj del teléfono (las pruebas ponen el suyo).
  static DateTime Function() reloj = DateTime.now;

  /// La hora del servidor, ahora mismo.
  static DateTime ahora() => reloj().add(desfase);

  /// Lo que dijo el servidor al llegar (`servidor.ahora` del arranque: `2026-11-14T15:45:12-04:00`), contra el reloj del
  /// teléfono. Sin una hora que leer, se queda como estaba.
  static void anclar(String iso) {
    final pared = paredDe(iso);
    if (pared == null) return;
    desfase = pared.difference(reloj());
    conocida = true;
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
  }
}
