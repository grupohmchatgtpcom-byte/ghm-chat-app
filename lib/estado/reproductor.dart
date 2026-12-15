import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/archivos.dart';
import '../modelos/mensaje.dart';

/// Las notas de voz del chat abierto, como el reproductor de la web (`vnTocar`, 17 oct 2026): suena una a la vez, su
/// onda se llena, tocar la onda adelanta, la velocidad 1x / 1,5x / 2x vale para todas (y se recuerda) y, al acabar,
/// sigue sola con la siguiente nota sin escuchar que venga debajo. La nota se baja una vez ([Archivos]) y suena desde
/// el teléfono: así se puede adelantar sin esperar a la red y vuelve a sonar sin señal.
class ReproductorNotas extends ChangeNotifier {
  ReproductorNotas(this.archivos, {this.local, AudioPlayer Function()? crear}) : _crear = crear ?? AudioPlayer.new {
    _leerVelocidad();
  }

  final Archivos archivos;
  final AlmacenLocal? local;
  final AudioPlayer Function() _crear;

  /// Se crea al primer toque: un chat que no pone ninguna nota no arranca el reproductor de Android.
  AudioPlayer? _jugador;
  final List<StreamSubscription<dynamic>> _escuchas = [];

  /// La de otro, la primera vez que suena: la conversación apaga su punto y lo anota.
  void Function(Mensaje m)? alEscuchar;

  /// La siguiente nota sin escuchar debajo de [m] (la pone la pantalla, que sabe el orden), o null.
  Mensaje? Function(Mensaje m)? siguienteSinEscuchar;

  /// La nota cargada (la que suena o la que se pausó).
  Mensaje? actual;

  /// Velocidad elegida por cada nota (por su ID de mensaje), para no alterar todas las fichas del chat.
  final Map<int, double> _velocidadesPorNota = {};
  Timer? _pulso;

  /// La que se está bajando antes de sonar.
  int? bajando;
  double progresoBajada = 0;
  bool sonando = false;
  Duration posicion = Duration.zero;
  Duration? duracion;
  double velocidad = 1;
  String? error;
  bool _cerrado = false;

  /// La eligió la persona antes de que se leyera la guardada: esa manda.
  bool _velocidadElegida = false;

  static const _velocidades = [1.0, 1.5, 2.0];

  double velocidadDe(Mensaje m) => m.id > 0 ? (_velocidadesPorNota[m.id] ?? 1.0) : 1.0;

  Future<void> _leerVelocidad() async {
    final v = double.tryParse(await local?.leer('vn_velocidad') ?? '') ?? 1;
    if (_velocidadElegida) return;
    if (_velocidades.contains(v) && v != velocidad) {
      velocidad = v;
      _avisar();
    }
  }

  AudioPlayer get _p {
    final ya = _jugador;
    if (ya != null) return ya;
    final p = _crear();
    _jugador = p;
    _escuchas
      ..add(p.createPositionStream(steps: 1000, minPeriod: const Duration(milliseconds: 45), maxPeriod: const Duration(milliseconds: 60)).listen((d) {
        posicion = d;
        _avisar();
      }))
      ..add(p.durationStream.listen((d) {
        if (d != null && d > Duration.zero) duracion = d;
      }))
      ..add(p.playerStateStream.listen(_alCambiarEstado));
    return p;
  }

  void _iniciarPulso() {
    _pulso ??= Timer.periodic(const Duration(milliseconds: 50), (_) {
      final pos = _jugador?.position;
      if (pos != null && pos != posicion) {
        posicion = pos;
        _avisar();
      }
    });
  }

  void _detenerPulso() {
    _pulso?.cancel();
    _pulso = null;
  }

  void _alCambiarEstado(PlayerState s) {
    final terminado = s.processingState == ProcessingState.completed;
    sonando = s.playing && !terminado;
    if (sonando) {
      _iniciarPulso();
    } else {
      _detenerPulso();
    }
    if (terminado) {
      final hecha = actual;
      posicion = Duration.zero;
      sonando = false;
      _p.pause();
      _p.seek(Duration.zero);
      final sig = hecha == null ? null : siguienteSinEscuchar?.call(hecha);
      if (sig != null) {
        tocar(sig);
        return;
      }
    }
    _avisar();
  }

  /// ¿Es esta la nota cargada?
  bool esLaActual(Mensaje m) => actual != null && actual!.id == m.id && m.id != 0;

  /// Lo que dura la nota. Usa la duración real decodificada cuando es confiable (evita desfase con el cronómetro),
  /// pero si Android reporta unos milisegundos falsos en un WebM sin cabecera, manda `duracion_ms`.
  Duration totalDe(Mensaje m) {
    final ms = m.adjunto?.duracionMs ?? 0;
    final d = esLaActual(m) ? duracion : null;
    if (d != null && d >= const Duration(milliseconds: 500)) {
      if (ms <= 0 || d.inMilliseconds >= (ms * 0.4).round()) return d;
    }
    if (ms > 0) return Duration(milliseconds: ms);
    if (d == null || (d < posicion && d < const Duration(milliseconds: 500))) return Duration.zero;
    return d;
  }

  /// Cuánto de la nota ya sonó, de 0 a 1 (0 si no es la cargada o no se sabe cuánto dura).
  double fraccionDe(Mensaje m) {
    if (!esLaActual(m)) return 0;
    final total = totalDe(m);
    if (total.inMilliseconds <= 0) return 0;
    return (posicion.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
  }

  /// Tocar el botón (pausa si ya suena) o la onda en [desde] (0 a 1, adelanta).
  Future<void> tocar(Mensaje m, {double? desde}) async {
    final adj = m.adjunto;
    if (adj == null || _cerrado) return;
    error = null;
    if (esLaActual(m)) {
      if (desde != null) {
        final total = totalDe(m);
        await _p.seek(Duration(milliseconds: (total.inMilliseconds * desde).round()));
        if (!sonando) {
          await _p.setSpeed(velocidadDe(m));
          unawaited(_p.play());
        }
      } else if (sonando) {
        await _p.pause();
      } else {
        await _p.setSpeed(velocidadDe(m));
        unawaited(_p.play());
      }
      alEscuchar?.call(m);
      return;
    }
    // Otra nota: la anterior se para y vuelve al principio.
    if (_jugador != null) await _p.stop();
    actual = m;
    posicion = Duration.zero;
    duracion = adj.duracionMs != null && adj.duracionMs! > 0 ? Duration(milliseconds: adj.duracionMs!) : null;
    sonando = false;
    bajando = m.id;
    progresoBajada = 0;
    _avisar();
    try {
      final archivo = await archivos.obtener(adj, alProgreso: (p) {
        progresoBajada = p;
        _avisar();
      });
      if (!identical(actual, m) || _cerrado) return;
      final d = await _p.setFilePath(archivo.path);
      if (d != null && d > Duration.zero) duracion = d;
      final total = totalDe(m);
      if (desde != null && total > Duration.zero) {
        await _p.seek(Duration(milliseconds: (total.inMilliseconds * desde).round()));
      }
      await _p.setSpeed(velocidadDe(m));
      bajando = null;
      unawaited(_p.play());
      alEscuchar?.call(m);
    } on ApiError catch (e) {
      bajando = null;
      error = e.sinRed ? '${e.avisoCorto}: la nota no se pudo bajar.' : e.mensaje;
    } catch (_) {
      bajando = null;
      error = 'No se pudo reproducir la nota de voz.';
    }
    _avisar();
  }

  /// 1x → 1,5x → 2x → 1x independiente para una nota de voz concreta.
  Future<void> cambiarVelocidadDe(Mensaje m) async {
    if (m.id <= 0) return;
    final actualVel = velocidadDe(m);
    final i = _velocidades.indexOf(actualVel);
    final nueva = _velocidades[(i + 1) % _velocidades.length];
    _velocidadesPorNota[m.id] = nueva;
    _avisar();
    if (esLaActual(m) && _jugador != null) await _p.setSpeed(nueva);
  }

  /// 1x → 1,5x → 2x → 1x global (conservado por compatibilidad).
  Future<void> cambiarVelocidad() async {
    _velocidadElegida = true;
    final i = _velocidades.indexOf(velocidad);
    velocidad = _velocidades[(i + 1) % _velocidades.length];
    _avisar();
    if (_jugador != null) await _p.setSpeed(velocidad);
    await local?.guardar('vn_velocidad', '$velocidad');
  }

  /// Al salir del chat: lo que sonaba se calla.
  Future<void> parar() async {
    _detenerPulso();
    if (_jugador != null) await _p.stop();
    sonando = false;
    _avisar();
  }

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  @override
  void dispose() {
    _cerrado = true;
    _detenerPulso();
    for (final e in _escuchas) {
      e.cancel();
    }
    _jugador?.dispose();
    super.dispose();
  }
}

/// «1x», «1,5x», «2x».
String textoVelocidad(double v) => v == 1 ? '1x' : (v == 1.5 ? '1,5x' : '2x');
