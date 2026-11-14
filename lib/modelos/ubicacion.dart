import 'dart:convert';

import 'mensaje.dart';
import 'util.dart';

/// Una ubicación mandada al chat (14 nov 2026, 📎 → «Ubicación», como Telegram).
///
/// - **`tipo: ubicacion`** (con un servidor que la conoce, `servidor.capacidades` del arranque): el `contenido` es su JSON,
///   `{lat, lng, precision, direccion, vivo}`; en tiempo real el servidor le suma `hasta`, `actualizada` y `detenida`
///   (fechas del servidor, hora de Venezuela) y cada movimiento llega como una edición del mensaje.
/// - **El texto de respaldo** (un servidor de antes): `📍 <dirección>` y en la línea de abajo el enlace de Google Maps. Lo
///   entienden la web y las apps de hoy, y la burbuja de esta lo pinta igual que una ubicación.
class DatosUbicacion {
  const DatosUbicacion({
    required this.lat,
    required this.lng,
    this.precision,
    this.direccion = '',
    this.vivo = false,
    this.minutos,
    this.hasta,
    this.actualizada,
    this.detenida = false,
  });

  final double lat;
  final double lng;

  /// En metros, la que dio el GPS (null en un punto elegido moviendo el mapa).
  final double? precision;
  final String direccion;

  /// Ubicación en tiempo real: el teléfono que la mandó la va moviendo hasta [hasta].
  final bool vivo;

  /// Lo que se pidió al mandarla (15, 60 o 480); el servidor contesta con [hasta].
  final int? minutos;
  final DateTime? hasta;
  final DateTime? actualizada;
  final bool detenida;

  /// La de un mensaje: su JSON si es `tipo: ubicacion`, o el texto de respaldo. Null si no es una ubicación.
  static DatosUbicacion? deMensaje(Mensaje m) {
    if (m.esEliminado) return null;
    if (m.tipo == 'ubicacion') return deJson(m.contenido);
    if (m.tipo == 'texto') return deTexto(m.contenido);
    return null;
  }

  static DatosUbicacion? deJson(String contenido) {
    try {
      final d = jsonDecode(contenido);
      if (d is! Map) return null;
      final lat = aNumONulo(d['lat']);
      final lng = aNumONulo(d['lng']);
      if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return null;
      final precision = aNumONulo(d['precision']);
      return DatosUbicacion(
        lat: lat,
        lng: lng,
        precision: precision != null && precision > 0 ? precision : null,
        direccion: aTexto(d['direccion']).trim(),
        vivo: aBool(d['vivo']),
        minutos: d['minutos'] == null ? null : aInt(d['minutos']),
        hasta: aFecha(d['hasta']),
        actualizada: aFecha(d['actualizada']),
        detenida: aBool(d['detenida']),
      );
    } catch (_) {
      return null;
    }
  }

  static final _respaldo = RegExp(r'^📍 (.+)\nhttps://www\.google\.com/maps/search/\?api=1&query=(-?\d{1,2}(?:\.\d+)?),(-?\d{1,3}(?:\.\d+)?)$');

  /// El texto de respaldo, EXACTAMENTE como lo arma [textoDeRespaldo]: otro texto con un enlace de mapas sigue siendo un
  /// texto.
  static DatosUbicacion? deTexto(String texto) {
    final m = _respaldo.firstMatch(texto.trim());
    if (m == null) return null;
    final lat = double.tryParse(m.group(2)!);
    final lng = double.tryParse(m.group(3)!);
    if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) return null;
    final dir = m.group(1)!.trim();
    return DatosUbicacion(lat: lat, lng: lng, direccion: dir == 'Ubicación' ? '' : dir);
  }

  /// Lo que se manda como `contenido` de `tipo: ubicacion` (`POST ajax/enviar`).
  String aJson() => jsonEncode({
        'lat': _redondo(lat),
        'lng': _redondo(lng),
        'precision': precision == null ? null : double.parse(precision!.toStringAsFixed(1)),
        'direccion': direccion,
        'vivo': vivo,
        if (vivo && minutos != null) 'minutos': minutos,
      });

  /// Siete decimales: un centímetro. Más es ruido del GPS.
  static double _redondo(double v) => double.parse(v.toStringAsFixed(7));

  /// «9.74560, -63.18340», como lo escriben los mapas.
  String get coordenadas => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';

  /// Lo que se lee del lugar: la dirección o, sin ella, sus coordenadas.
  String get titulo => direccion.isNotEmpty ? direccion : coordenadas;

  /// El punto en Google Maps (abre la app de mapas del teléfono).
  String get enlace => enlaceDeMapa(lat, lng);

  /// La ruta hasta el punto («Cómo llegar»).
  String get enlaceComoLlegar => 'https://www.google.com/maps/dir/?api=1&destination=${lat.toStringAsFixed(7)},${lng.toStringAsFixed(7)}';

  /// Lo que deja «Copiar»: la dirección y el enlace, lo que sirve pegado en cualquier lado.
  String get textoParaCopiar => textoDeRespaldo(lat, lng, direccion);

  /// En tiempo real y ya no se mueve: se acabó el tiempo o se detuvo.
  bool terminadaEn(DateTime ahora) => vivo && (detenida || (hasta != null && !ahora.isBefore(hasta!)));

  /// Lo que le queda de 0 a 1 (el anillo de la burbuja), desde [inicio] (cuando se mandó el mensaje). Sin [hasta],
  /// entera.
  double restanteEn(DateTime ahora, DateTime inicio) {
    final h = hasta;
    if (!vivo || h == null) return 1;
    if (terminadaEn(ahora)) return 0;
    final total = (minutos ?? _minutosDe(h, inicio)) * 60;
    final queda = h.difference(ahora).inSeconds;
    return total <= 0 ? 1 : (queda / total).clamp(0.0, 1.0);
  }

  /// Sin `minutos` (el servidor guarda `hasta`): de los tres (15 min, 1 h, 8 h), el más cercano a lo que hay entre que se
  /// mandó y `hasta`. No con `actualizada`, que cambia con cada paso.
  static int _minutosDe(DateTime h, DateTime inicio) {
    final m = h.difference(inicio).inSeconds / 60;
    return const [15, 60, 480].reduce((a, b) => (m - a).abs() <= (m - b).abs() ? a : b);
  }
}

/// El enlace de Google Maps de un punto: el mismo que lleva el texto de respaldo.
String enlaceDeMapa(double lat, double lng) =>
    'https://www.google.com/maps/search/?api=1&query=${lat.toStringAsFixed(7)},${lng.toStringAsFixed(7)}';

/// El texto que se manda a un servidor que todavía no conoce `tipo: ubicacion` (14 nov 2026): se ve bien en la web y en
/// las apps de hoy (el enlace se toca), y esta lo pinta como una ubicación ([DatosUbicacion.deTexto]).
String textoDeRespaldo(double lat, double lng, String direccion) =>
    '📍 ${direccion.trim().isEmpty ? 'Ubicación' : direccion.trim()}\n${enlaceDeMapa(lat, lng)}';

/// Lo que dicen la cita, el fijado y las vistas previas de una ubicación.
String resumenDeUbicacion({required bool vivo}) => vivo ? '📍 Ubicación en tiempo real' : '📍 Ubicación';

/// En tiempo real, por el texto (una cita del servidor puede traer el JSON cortado). También el ya resumido: la cita
/// de lo que se acaba de mandar guarda el resumen («📍 Ubicación en tiempo real»), no el JSON (14 nov 2026).
bool esUbicacionEnVivo(String contenido) =>
    contenido.trim() == resumenDeUbicacion(vivo: true) || RegExp(r'"vivo"\s*:\s*(true|1)').hasMatch(contenido);

/// La vista previa de la lista de chats o de una cita, si el texto es una ubicación: el texto de respaldo pasa a
/// «📍 Av. Bolívar, Maturín» (su dirección, sin el enlace largo) y un JSON de ubicación, a «📍 Ubicación». Null si no
/// lo es.
String? vistaDeUbicacionEnTexto(String texto) {
  final t = texto.trim();
  final r = DatosUbicacion.deTexto(t);
  if (r != null) return r.direccion.isEmpty ? '📍 Ubicación' : '📍 ${r.direccion}';
  if (t.startsWith('{') && t.contains('"lat"') && t.contains('"lng"')) return resumenDeUbicacion(vivo: esUbicacionEnVivo(t));
  return null;
}
