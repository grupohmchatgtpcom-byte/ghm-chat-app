import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../api/api.dart';
import '../modelos/util.dart';

/// Una marca de asistencia tomada sin conexión, esperando para subir.
class MarcaPendiente {
  MarcaPendiente({
    required this.clave,
    required this.operador,
    required this.colaboradorId,
    required this.nombre,
    required this.tipo,
    required this.timestamp,
    required this.fecha,
    required this.descriptor,
    this.conv = 0,
    this.horaVerificada = false,
    this.reloj,
  });

  factory MarcaPendiente.desde(Map<String, dynamic> j) => MarcaPendiente(
        clave: aTexto(j['clave']),
        operador: aInt(j['operador']),
        colaboradorId: aInt(j['colaborador_id']),
        nombre: aTexto(j['nombre']),
        tipo: aTexto(j['tipo']),
        timestamp: aInt(j['timestamp']),
        fecha: aTexto(j['fecha']),
        descriptor: [for (final x in (j['descriptor'] is List ? j['descriptor'] as List : const [])) aNum(x)],
        conv: aInt(j['conv']),
        horaVerificada: aBool(j['hora_verificada']),
        reloj: aTexto(j['reloj']).isEmpty ? null : aTexto(j['reloj']),
      );

  /// La pone el teléfono: con ella el servidor dice cuál entró, y la misma marca enviada dos veces es una
  /// (`ColaDeMarcas`, punto 5).
  final String clave;

  /// Quien tomó la marca: solo ESE usuario la sube (el servidor la registra a nombre de quien opera).
  final int operador;
  final int colaboradorId;
  final String nombre;
  final String tipo;

  /// Cuándo se tomó, en ms: la hora del servidor si [horaVerificada], la del teléfono si no.
  final int timestamp;

  /// El día de la marca (`AAAA-MM-DD`, en el huso del teléfono), para deducir qué marca toca sin señal.
  final String fecha;
  final List<double> descriptor;

  /// El grupo desde el que se abrió el terminal: ahí se publica la marca al subir.
  final int conv;
  final bool horaVerificada;

  /// El sello del servidor del que sale la hora (`RelojFirmado`).
  final String? reloj;

  Map<String, dynamic> aJson() => {
        'clave': clave,
        'operador': operador,
        'colaborador_id': colaboradorId,
        'nombre': nombre,
        'tipo': tipo,
        'timestamp': timestamp,
        'fecha': fecha,
        'descriptor': descriptor,
        'conv': conv,
        'hora_verificada': horaVerificada,
        if (reloj != null) 'reloj': reloj,
      };

  /// Lo que espera `asistencia/terminal/sync`, con la foto como la manda el navegador.
  Map<String, dynamic> paraServidor(Uint8List foto) => {
        'clave': clave,
        'colaborador_id': colaboradorId,
        'tipo': tipo,
        'timestamp': timestamp,
        'foto': 'data:image/jpeg;base64,${base64Encode(foto)}',
        'descriptor': descriptor,
        'chat_conversacion_id': conv,
        'hora_verificada': horaVerificada,
        if (reloj != null) 'reloj': reloj,
      };
}

/// La cola de marcas tomadas sin conexión (0.7.3), en la carpeta privada de la app: cada marca en su `.json` con su
/// foto al lado. Sube por `asistencia/terminal/sync` (`App\Asistencia\Servicios\ColaDeMarcas`), que contesta por
/// `clave` cuál entró y cuál no, y las dos salen de la cola: un rechazo no se arregla reintentando y atascaría a las
/// demás, como en el navegador.
///
/// No se borra al cerrar sesión (`AlmacenLocal.borrarTodo` es otra carpeta): sin subir, una marca es una jornada
/// perdida. Perfil avisa antes de salir si queda alguna.
class ColaAsistencia {
  ColaAsistencia({Future<Directory> Function()? carpeta}) : _carpeta = carpeta ?? _privada;

  static Future<Directory> _privada() async => Directory('${(await getApplicationSupportDirectory()).path}/asistencia/cola');

  /// De cuántas en cuántas: cada una lleva su foto y el POST pesa.
  static const lote = 5;

  final Future<Directory> Function() _carpeta;

  /// Una subida a la vez en toda la app (la pantalla del terminal y el arranque pueden pedirla juntas).
  static bool _subiendo = false;

  /// Notificador e índice en RAM para la insignia central de `GestorColasOffline` (0 ms).
  static final ValueNotifier<int> cambios = ValueNotifier<int>(0);
  static final Map<int, int> _conteoPorOperador = {};

  static int cantidadEnMemoria(int uid) => uid <= 0 ? 0 : (_conteoPorOperador[uid] ?? 0);

  @visibleForTesting
  static void reiniciarMemoriaParaPruebas() {
    _conteoPorOperador.clear();
    _subiendo = false;
  }

  Future<Directory> _dir() async {
    final d = await _carpeta();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Las que esperan (de [operador], si se dice), de la más vieja a la más nueva.
  Future<List<MarcaPendiente>> pendientes({int? operador}) async {
    final d = await _dir();
    final salida = <MarcaPendiente>[];
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final m = MarcaPendiente.desde(aMapa(jsonDecode(await f.readAsString())));
        if (m.clave.isNotEmpty && (operador == null || m.operador == operador)) salida.add(m);
      } catch (_) {
        // A medio escribir: la siguiente vuelta la lee entera.
      }
    }
    salida.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    if (operador != null && operador > 0) {
      final antes = _conteoPorOperador[operador];
      _conteoPorOperador[operador] = salida.length;
      if (antes != salida.length) cambios.value++;
    }
    return salida;
  }

  /// La foto primero y la marca después: una marca sin su `.json` no existe, y sin su foto no se puede subir.
  Future<void> encolar(MarcaPendiente m, Uint8List foto) async {
    final d = await _dir();
    await File('${d.path}/${m.clave}.jpg').writeAsBytes(foto, flush: true);
    final tmp = File('${d.path}/${m.clave}.json.tmp');
    await tmp.writeAsString(jsonEncode(m.aJson()), flush: true);
    await tmp.rename('${d.path}/${m.clave}.json');
    if (m.operador > 0) {
      _conteoPorOperador[m.operador] = (_conteoPorOperador[m.operador] ?? 0) + 1;
    }
    cambios.value++;
  }

  Future<void> quitar(String clave, {int? operador}) async {
    final d = await _dir();
    var opDetectado = operador ?? 0;
    final archJson = File('${d.path}/$clave.json');
    if (opDetectado <= 0 && await archJson.exists()) {
      try {
        opDetectado = aInt(aMapa(jsonDecode(await archJson.readAsString()))['operador']);
      } catch (_) {}
    }
    for (final f in [archJson, File('${d.path}/$clave.jpg')]) {
      if (await f.exists()) await f.delete();
    }
    if (opDetectado > 0 && (_conteoPorOperador[opDetectado] ?? 0) > 0) {
      _conteoPorOperador[opDetectado] = (_conteoPorOperador[opDetectado]! - 1).clamp(0, 999999);
    }
    cambios.value++;
  }

  /// Sube lo que espera de [operador]. Sin red se queda todo donde está y devuelve lo que alcanzó a subir.
  Future<({int subidas, List<String> rechazos})> subir(Api api, int operador) async {
    if (_subiendo) return (subidas: 0, rechazos: const <String>[]);
    _subiendo = true;
    var subidas = 0;
    final rechazos = <String>[];
    try {
      final cola = await pendientes(operador: operador);
      final d = await _dir();
      for (var i = 0; i < cola.length; i += lote) {
        final grupo = cola.sublist(i, i + lote > cola.length ? cola.length : i + lote);
        final marcas = <Map<String, dynamic>>[];
        for (final m in grupo) {
          final foto = File('${d.path}/${m.clave}.jpg');
          if (!await foto.exists()) {
            await quitar(m.clave);
            rechazos.add('${m.nombre}: se perdió la foto de la marca.');
            continue;
          }
          marcas.add(m.paraServidor(await foto.readAsBytes()));
        }
        if (marcas.isEmpty) continue;
        final Map<String, dynamic> r;
        try {
          r = await api.postJson('/asistencia/terminal/sync', {'marcas': marcas});
        } on ApiError catch (e) {
          if (e.sinRed || e.status >= 500 || e.status == 429) break;
          rethrow;
        }
        final porClave = {for (final m in grupo) m.clave: m};
        for (final x in aListaDeMapas(r['resultados'])) {
          final clave = aTexto(x['clave']);
          if (porClave.containsKey(clave)) {
            await quitar(clave);
            subidas++;
          }
        }
        for (final x in aListaDeMapas(r['errores'])) {
          final clave = aTexto(x['clave']);
          final m = porClave[clave];
          if (m == null) continue;
          await quitar(clave);
          rechazos.add('${m.nombre}: ${aTexto(x['error'])}');
        }
      }
    } on ApiError catch (e) {
      rechazos.add(e.mensaje);
    } on FileSystemException {
      // Sin la carpeta no hay nada que subir; lo que estuviera se queda para la próxima.
    } finally {
      _subiendo = false;
    }
    return (subidas: subidas, rechazos: rechazos);
  }
}
