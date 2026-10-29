import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../modelos/util.dart';
import 'cola_asistencia.dart';
import 'motor_rostros.dart';
import 'reloj_servidor.dart';

/// Una persona del padrón (`asistencia/terminal/descriptores`), con todos sus descriptores.
class PersonaPadron {
  PersonaPadron(this.id, this.nombre, this.apellido, this.cedula, this.cargo);

  final int id;
  final String nombre;
  final String apellido;
  final String cedula;
  final String cargo;
  final descriptores = <Float64List>[];

  String get nombreCompleto => '$nombre $apellido'.trim();
}

/// Quién es la de la foto: la persona y su distancia, o por qué no se reconoció.
class Reconocimiento {
  Reconocimiento.de(this.persona, this.distancia, this.descriptor, {required this.confiable})
      : motivo = null,
        cercana = null;
  Reconocimiento.no(this.motivo, {this.cercana})
      : persona = null,
        distancia = double.infinity,
        descriptor = const [],
        confiable = false;

  final PersonaPadron? persona;
  final double distancia;

  /// Sin reconocer: a qué distancia quedó la persona más parecida del padrón (null si no se detectó rostro).
  final double? cercana;

  /// El descriptor con que se reconoció: el servidor lo vuelve a comprobar contra el de esa persona.
  final List<double> descriptor;
  final bool confiable;
  final String? motivo;
}

/// Qué le toca a la persona reconocida (`Marcaje::estadoHoy`, o deducido sin señal).
class EstadoDelDia {
  EstadoDelDia({
    required this.estado,
    required this.siguiente,
    this.fueraDeHorario = false,
    this.mensajeHorario = '',
    this.conPermiso = false,
    this.sinRed = false,
    this.seguro = true,
  });

  final String estado;
  final String? siguiente;
  final bool fueraDeHorario;
  final String mensajeHorario;
  final bool conPermiso;
  final bool sinRed;

  /// Sin señal: si se sabe qué marcó hoy (lo dijo el servidor hoy o se marcó aquí) o se supone que nada.
  final bool seguro;
}

/// Cómo quedó una marca.
class ResultadoMarca {
  ResultadoMarca(this.mensaje, {this.ok = true, this.encolada = false, this.pendiente = false});

  final String mensaje;
  final bool ok;
  final bool encolada;
  final bool pendiente;
}

/// El terminal de asistencia de la app (0.7.3): el de `asistencia/terminal` de la web, nativo.
///
/// - El padrón y la configuración se guardan en el teléfono (`AlmacenLocal`) y se renuevan con señal solo si cambió
///   su versión, como el navegador con su `version_check`.
/// - El rostro se reconoce AQUÍ, contra el padrón, con los umbrales del servidor (`config`): la persona más parecida,
///   si está bajo el umbral y la segunda no queda demasiado cerca (ambigua). El servidor lo vuelve a comprobar.
/// - Con señal la marca va en vivo (`marcar`); sin ella se guarda en la cola (`ColaAsistencia`) con la hora del
///   servidor (`RelojServidor`) y sube sola, y su mensaje sale en el grupo al subir.
class TerminalAsistencia extends ChangeNotifier {
  TerminalAsistencia({
    required this.api,
    required this.local,
    required this.motor,
    required this.operador,
    this.conv = 0,
    ColaAsistencia? cola,
    RelojServidor? reloj,
  })  : cola = cola ?? ColaAsistencia(),
        reloj = reloj ?? RelojServidor(local);

  static const _claveConfig = 'asistencia_config';
  static const _clavePadron = 'asistencia_padron';
  static const _claveVersion = 'asistencia_padron_version';
  static const _claveEstados = 'asistencia_estados';

  final Api api;
  final AlmacenLocal local;
  final MotorDeRostros motor;

  /// Quien opera el terminal (el usuario de la app): las marcas quedan a su nombre.
  final int operador;

  /// El grupo desde el que se abrió: ahí se publica cada marca.
  final int conv;
  final ColaAsistencia cola;
  final RelojServidor reloj;

  Map<String, dynamic> config = const {};
  List<PersonaPadron> padron = const [];
  bool cargando = true;
  bool sinRed = false;
  String? error;
  int enCola = 0;

  double get umbral => aNum(config['umbral']) > 0 ? aNum(config['umbral']) : 0.54;
  double get margen => aNum(config['margen']) > 0 ? aNum(config['margen']) : 0.05;
  double get confiable => aNum(config['confiable']) > 0 ? aNum(config['confiable']) : 0.40;

  /// La máquina de estados del día, la de `Marcaje::SIGUIENTE`, que manda el servidor.
  Map<String, dynamic> get siguientes => aMapa(config['siguiente']);
  String nombreDeTipo(String tipo) => aTexto(aMapa(config['tipos'])[tipo]).isEmpty ? tipo : aTexto(aMapa(config['tipos'])[tipo]);

  /// Cuánto se espera al servidor en lo que tiene a alguien delante (qué marca le toca, marcar en vivo) antes de
  /// seguir sin él (29 oct 2026): con internet malo, cada petición esperaba 30 s. Lo de sin señal ya sabe seguir solo.
  @visibleForTesting
  static Duration esperaEstado = const Duration(seconds: 6);
  @visibleForTesting
  static Duration esperaMarca = const Duration(seconds: 15);

  /// Lo guardado primero (para abrir sin señal), luego lo del servidor, el motor y la cola.
  ///
  /// Con el padrón y la configuración ya en el teléfono, el terminal queda listo AL MOMENTO y lo del servidor se pone
  /// al día mientras tanto (29 oct 2026): con internet malo se quedaba en «Cargando» hasta un minuto y medio, esperando
  /// tres peticiones de 30 s, aunque tenía todo lo necesario para reconocer.
  Future<void> cargar() async {
    cargando = true;
    error = null;
    notifyListeners();
    config = aMapa(_json(await local.leer(_claveConfig)));
    _armarPadron(_json(await local.leer(_clavePadron)));
    final conLoGuardado = config.isNotEmpty && padron.isNotEmpty;
    Future<void>? motorListo;
    if (conLoGuardado) {
      cargando = false;
      notifyListeners();
      motorListo = _prepararMotor();
    }
    try {
      final c = await api.get('/asistencia/terminal/config', espera: const Duration(seconds: 12));
      config = c;
      await local.guardar(_claveConfig, jsonEncode(c));
      await reloj.anclar(c['reloj']);
      final v = await api.get('/asistencia/terminal/descriptores', query: {'version_check': '1'}, espera: const Duration(seconds: 12));
      final version = aTexto(v['version']);
      if (padron.isEmpty || version != (await local.leer(_claveVersion) ?? '')) {
        final p = await api.get('/asistencia/terminal/descriptores', espera: const Duration(seconds: 90));
        await local.guardar(_clavePadron, jsonEncode(p['lista'] ?? const []));
        await local.guardar(_claveVersion, version);
        _armarPadron(p['lista']);
      }
      sinRed = false;
    } on ApiError catch (e) {
      if (!e.sinRed) {
        error = e.mensaje;
      }
      sinRed = e.sinRed;
    }
    if (config.isEmpty && error == null) error = 'Abre «Tomar asistencia» una vez con internet: hay que bajar los rostros registrados.';
    if (error == null && padron.isEmpty) error = 'No hay rostros registrados para reconocer. Pide a RRHH que registre la biometría.';
    cargando = false;
    notifyListeners();
    if (motorListo != null) {
      await motorListo;
    } else if (error == null) {
      await _prepararMotor();
    }
    await contarCola();
    if (!sinRed) await subirCola();
  }

  Future<void> _prepararMotor() async {
    try {
      await motor.preparar(aMapa(config['motor']));
    } catch (_) {
      // El motivo lo dice el motor (`motor.error`).
    }
  }

  static Object? _json(String? t) {
    if (t == null || t.isEmpty) return null;
    try {
      return jsonDecode(t);
    } catch (_) {
      return null;
    }
  }

  void _armarPadron(Object? lista) {
    final porId = <int, PersonaPadron>{};
    for (final e in aListaDeMapas(lista)) {
      final d = e['descriptor'];
      if (d is! List || d.length != 128) continue;
      final id = aInt(e['id']);
      final p = porId.putIfAbsent(id, () => PersonaPadron(id, aTexto(e['nombre']), aTexto(e['apellido']), aTexto(e['cedula']), aTexto(e['cargo'])));
      p.descriptores.add(Float64List.fromList([for (final x in d) aNum(x)]));
    }
    padron = porId.values.toList();
  }

  /// Quién es, como `analizarCanvas` del terminal web: la menor distancia por persona, la mejor y la segunda. Con
  /// varios descriptores de la foto (tal cual y en espejo) gana el que reconoce más claro.
  Reconocimiento reconocer(List<List<double>> candidatos) {
    if (candidatos.isEmpty) return Reconocimiento.no('No se detectó ningún rostro. Intenta con mejor luz o acércate.');
    if (padron.isEmpty) return Reconocimiento.no('No hay rostros registrados para reconocer.');
    Reconocimiento? mejor;
    var masCerca = double.infinity;
    var huboAmbiguo = false;
    for (final d in candidatos) {
      var menor = double.infinity, segunda = double.infinity;
      PersonaPadron? quien;
      for (final p in padron) {
        var suya = double.infinity;
        for (final e in p.descriptores) {
          final x = _distancia(d, e);
          if (x < suya) suya = x;
        }
        if (suya < menor) {
          segunda = menor;
          menor = suya;
          quien = p;
        } else if (suya < segunda) {
          segunda = suya;
        }
      }
      final ambiguo = segunda.isFinite && (segunda - menor) < margen;
      if (menor < masCerca) masCerca = menor;
      if (quien != null && menor <= umbral && ambiguo) huboAmbiguo = true;
      if (quien == null || menor > umbral || ambiguo) continue;
      if (mejor == null || menor < mejor.distancia) mejor = Reconocimiento.de(quien, menor, d, confiable: menor <= confiable);
    }
    if (mejor != null) return mejor;
    // Decir cuánto faltó: un 0,58 es «casi» (luz, ángulo); un 0,9 es otra persona o un padrón sin esta.
    final lejos = !masCerca.isFinite
        ? ''
        : huboAmbiguo
            ? ' Dos personas del padrón se parecen demasiado a este rostro.'
            : ' El más parecido quedó a ${masCerca.toStringAsFixed(2).replaceFirst('.', ',')}; se acepta hasta ${umbral.toStringAsFixed(2).replaceFirst('.', ',')}.';
    return Reconocimiento.no('Rostro no reconocido con suficiente confianza.$lejos Intenta con mejor luz y sin personas alrededor.',
        cercana: masCerca.isFinite ? masCerca : null);
  }

  static double _distancia(List<double> a, Float64List b) {
    var s = 0.0;
    for (var i = 0; i < 128; i++) {
      final x = a[i] - b[i];
      s += x * x;
    }
    return math.sqrt(s);
  }

  /// Qué marca le toca: el servidor con señal; sin ella —o si tarda más de [esperaEstado]—, lo último que dijo hoy
  /// más lo marcado aquí sin señal.
  Future<EstadoDelDia> estadoDe(PersonaPadron p) async {
    try {
      final r = await api.get('/asistencia/terminal/estado', query: {'colaborador_id': '${p.id}'}, espera: esperaEstado);
      sinRed = false;
      await reloj.anclar(r['reloj']);
      final estado = aTexto(r['estado']).isEmpty ? 'sin_registro' : aTexto(r['estado']);
      await _recordarEstado(p.id, estado);
      return EstadoDelDia(
        estado: estado,
        siguiente: aTexto(r['siguiente']).isEmpty ? null : aTexto(r['siguiente']),
        fueraDeHorario: aBool(r['fuera_de_horario']),
        mensajeHorario: aTexto(r['mensaje_horario']),
        conPermiso: aBool(r['tiene_permiso_override']),
      );
    } on ApiError catch (e) {
      if (!e.sinRed) rethrow;
      sinRed = true;
      notifyListeners();
      return _estadoLocal(p.id);
    }
  }

  Future<EstadoDelDia> _estadoLocal(int id) async {
    final hoy = _dia(DateTime.now().millisecondsSinceEpoch);
    var estado = 'sin_registro';
    var seguro = false;
    final g = aMapa(aMapa(_json(await local.leer(_claveEstados)))['$id']);
    if (aTexto(g['fecha']) == hoy && aTexto(g['estado']).isNotEmpty) {
      estado = aTexto(g['estado']);
      seguro = true;
    }
    // El estado después de una marca ES esa marca (tipos y estados se llaman igual): basta la última de hoy.
    final mias = (await cola.pendientes(operador: operador)).where((m) => m.colaboradorId == id && m.fecha == hoy).toList();
    if (mias.isNotEmpty) {
      estado = mias.last.tipo;
      seguro = true;
    }
    final s = siguientes[estado];
    return EstadoDelDia(estado: estado, siguiente: s == null ? null : aTexto(s), sinRed: true, seguro: seguro);
  }

  Future<void> _recordarEstado(int id, String estado) async {
    final todos = aMapa(_json(await local.leer(_claveEstados)));
    final hoy = _dia(DateTime.now().millisecondsSinceEpoch);
    // Solo lo de hoy: lo de ayer no dice nada de qué marca toca.
    todos.removeWhere((_, v) => aTexto(aMapa(v)['fecha']) != hoy);
    todos['$id'] = {'fecha': hoy, 'estado': estado};
    await local.guardar(_claveEstados, jsonEncode(todos));
  }

  static String _dia(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String dos(int n) => n < 10 ? '0$n' : '$n';
    return '${d.year}-${dos(d.month)}-${dos(d.day)}';
  }

  static String _hora(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute < 10 ? '0' : ''}${d.minute} ${d.hour < 12 ? 'a. m.' : 'p. m.'}';
  }

  /// Registra la marca: en vivo con señal; sin ella (o si la señal se cae al enviar, o tarda más de [esperaMarca]) se
  /// guarda y sube sola. Lo que el servidor rechaza (otro rostro, una marca que no toca) no se guarda: se dice.
  ///
  /// La marca lleva su `clave` también en vivo (29 oct 2026): si la respuesta no llega pero el servidor sí la registró,
  /// la copia de la cola sube con la MISMA clave y el servidor la reconoce como ya hecha, en vez de rechazarla por
  /// repetida.
  Future<ResultadoMarca> marcar(Reconocimiento r, String tipo, Uint8List foto) async {
    final p = r.persona!;
    final hora = await reloj.ahora();
    final clave = nuevoUuid();
    if (!sinRed) {
      try {
        final res = await api.postJson('/asistencia/terminal/marcar', {
          'colaborador_id': p.id,
          'tipo': tipo,
          'foto': 'data:image/jpeg;base64,${base64Encode(foto)}',
          'descriptor': r.descriptor,
          'chat_conversacion_id': conv,
          'clave': clave,
        }, espera: esperaMarca);
        await reloj.anclar(res['reloj']);
        await _recordarEstado(p.id, tipo);
        unawaited(subirCola());
        return ResultadoMarca(aTexto(res['mensaje']).isEmpty ? 'Registrado.' : aTexto(res['mensaje']), pendiente: aBool(res['pendiente']));
      } on ApiError catch (e) {
        if (!e.sinRed) return ResultadoMarca(e.mensaje, ok: false);
        sinRed = true;
      }
    }
    final m = MarcaPendiente(
      clave: clave,
      operador: operador,
      colaboradorId: p.id,
      nombre: p.nombreCompleto,
      tipo: tipo,
      timestamp: hora.ms,
      fecha: _dia(hora.ms),
      descriptor: r.descriptor,
      conv: conv,
      horaVerificada: hora.verificada,
      reloj: hora.sello,
    );
    await cola.encolar(m, foto);
    await _recordarEstado(p.id, tipo);
    await contarCola();
    return ResultadoMarca(
      'Sin conexión: la ${nombreDeTipo(tipo).toLowerCase()} de ${p.nombre} quedó guardada con la hora ${_hora(hora.ms)}'
      '${hora.verificada ? '' : ' del teléfono'} y subirá sola${conv > 0 ? ', y saldrá en el grupo' : ''}.',
      encolada: true,
    );
  }

  Future<void> contarCola() async {
    enCola = (await cola.pendientes(operador: operador)).length;
    notifyListeners();
  }

  /// Sube lo que espera. Devuelve el aviso para la pantalla (null si no había nada o sigue sin señal).
  Future<String?> subirCola() async {
    final r = await cola.subir(api, operador);
    await contarCola();
    if (r.subidas > 0) sinRed = false;
    final partes = [
      if (r.subidas > 0) r.subidas == 1 ? 'Se registró la marca que estaba esperando.' : 'Se registraron ${r.subidas} marcas que estaban esperando.',
      for (final x in r.rechazos) 'No se pudo registrar: $x',
    ];
    notifyListeners();
    return partes.isEmpty ? null : partes.join('\n');
  }
}
