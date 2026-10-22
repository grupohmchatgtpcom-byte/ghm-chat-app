import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Una nota de voz ya grabada, lista para subir.
class NotaGrabada {
  NotaGrabada({required this.ruta, required this.nombre, required this.duracionMs, required this.onda});

  final String ruta;
  final String nombre;
  final int duracionMs;

  /// 48 barras de 0 a 31 en base 32, como `vozOnda` de la web.
  final String onda;
}

/// El tope de la web: a los 5 minutos la nota se envía sola (`NotaDeVoz::MAX_MS`).
const maxNotaMs = 300000;

/// Menos que esto no es una nota: es un toque al micrófono (la web avisa «Mantén pulsado para grabar»).
const minNotaMs = 700;

/// La grabación de una nota de voz, como la de la web (17 oct 2026): AAC en m4a (lo que suena en Android, iPhone y
/// PC), mono, y la onda medida mientras se graba: el nivel cada 60 ms, que al final se reparte en 48 barras.
class Grabadora extends ChangeNotifier {
  Grabadora({AudioRecorder Function()? crear}) : _crear = crear ?? AudioRecorder.new;

  final AudioRecorder Function() _crear;
  AudioRecorder? _rec;
  StreamSubscription<Amplitude>? _niveles;
  Timer? _reloj;
  String? _ruta;
  DateTime? _inicio;

  /// Los niveles medidos (0 a 1), para la onda en vivo y la de la nota.
  final List<double> niveles = [];
  bool grabando = false;
  Duration transcurrido = Duration.zero;

  /// Se llama al llegar a los 5 minutos: la pantalla la envía.
  VoidCallback? alLlegarAlTope;

  AudioRecorder get _r => _rec ??= _crear();

  /// Pide el micrófono si hace falta (la primera vez sale el permiso de Android). Devuelve si se puede grabar YA:
  /// false si lo negaron o si se acaba de pedir (mientras salía el aviso, el dedo ya se levantó).
  Future<({bool puede, bool recienPedido})> permiso() async {
    try {
      final ya = await _r.hasPermission(request: false);
      if (ya) return (puede: true, recienPedido: false);
      final ahora = await _r.hasPermission();
      return (puede: ahora, recienPedido: true);
    } catch (_) {
      return (puede: false, recienPedido: false);
    }
  }

  Future<bool> empezar() async {
    if (grabando) return true;
    try {
      final dir = await getTemporaryDirectory();
      final sello = DateTime.now().toIso8601String().substring(0, 19).replaceAll(RegExp(r'[:T]'), '-');
      final ruta = '${dir.path}/nota-de-voz-$sello.m4a';
      await _r.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 48000, sampleRate: 44100, numChannels: 1),
        path: ruta,
      );
      _ruta = ruta;
      _inicio = DateTime.now();
      niveles.clear();
      grabando = true;
      transcurrido = Duration.zero;
      _niveles = _r.onAmplitudeChanged(const Duration(milliseconds: 60)).listen((a) {
        niveles.add(nivelDe(a.current));
      });
      _reloj = Timer.periodic(const Duration(milliseconds: 100), (_) {
        transcurrido = DateTime.now().difference(_inicio!);
        notifyListeners();
        if (transcurrido.inMilliseconds >= maxNotaMs) alLlegarAlTope?.call();
      });
      notifyListeners();
      return true;
    } catch (_) {
      grabando = false;
      notifyListeners();
      return false;
    }
  }

  /// Para la grabación. Con [enviar] devuelve la nota (null si fue un toque de menos de 0,7 s o no se pudo); sin él,
  /// la descarta y borra el archivo.
  Future<NotaGrabada?> terminar({required bool enviar}) async {
    if (!grabando) return null;
    grabando = false;
    _reloj?.cancel();
    await _niveles?.cancel();
    _niveles = null;
    final ms = _inicio == null ? 0 : DateTime.now().difference(_inicio!).inMilliseconds;
    String? ruta;
    try {
      ruta = await _r.stop();
    } catch (_) {
      ruta = null;
    }
    ruta ??= _ruta;
    transcurrido = Duration.zero;
    notifyListeners();
    if (!enviar || ms < minNotaMs || ruta == null) {
      if (ruta != null) {
        try {
          await File(ruta).delete();
        } catch (_) {}
      }
      return null;
    }
    return NotaGrabada(
      ruta: ruta,
      nombre: ruta.split('/').last,
      duracionMs: ms > maxNotaMs ? maxNotaMs : ms,
      onda: ondaDe(niveles),
    );
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _niveles?.cancel();
    if (grabando) {
      _rec?.cancel();
    }
    _rec?.dispose();
    super.dispose();
  }
}

/// El nivel de 0 a 1 de lo que mide el micrófono (dBFS, de -160 a 0): de -50 dB para abajo es silencio.
double nivelDe(double dbfs) {
  if (dbfs.isNaN || dbfs.isInfinite) return 0;
  return ((dbfs + 50) / 50).clamp(0.0, 1.0);
}

/// 48 barras de 0 a 31 en base 32, normalizadas a la más alta (una voz baja también se ve): `vozOnda` de la web.
String ondaDe(List<double> niveles) {
  if (niveles.isEmpty) return '';
  const n = 48;
  final barras = <double>[];
  for (var i = 0; i < n; i++) {
    final a = (i * niveles.length / n).floor();
    final fin = ((i + 1) * niveles.length / n).floor();
    final b = fin > a ? fin : a + 1;
    var m = 0.0;
    for (var j = a; j < b && j < niveles.length; j++) {
      if (niveles[j] > m) m = niveles[j];
    }
    barras.add(m);
  }
  final max = barras.fold<double>(0, (x, y) => y > x ? y : x);
  final tope = max > 0 ? max : 1;
  return barras.map((v) {
    final b = (v / tope * 31).round();
    return (b < 0 ? 0 : (b > 31 ? 31 : b)).toRadixString(32);
  }).join();
}
