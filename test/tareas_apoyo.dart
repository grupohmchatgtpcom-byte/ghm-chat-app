import 'dart:convert';
import 'dart:math' as math;

import 'package:chat_ghm/api/api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Lo que contesta el servidor en «Tareas asignadas» (`App\Tareas\Vista::paraLaPantalla`), con las horas como las manda
// Carbon (`toIso8601String`, en la hora de Caracas con su «-04:00»), para las pruebas de la lógica y de las pantallas.

/// El servidor está en Caracas.
const caracas = Duration(hours: -4);

/// Las 2:00 pm del viernes 13 nov 2026 en Caracas.
final ahoraServidor = DateTime.utc(2026, 11, 13, 18);

/// `2026-11-13T14:00:00-04:00`.
String iso(DateTime utc) {
  final c = utc.toUtc().add(caracas);
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${c.year}-${dos(c.month)}-${dos(c.day)}T${dos(c.hour)}:${dos(c.minute)}:${dos(c.second)}-04:00';
}

Map<String, dynamic> persona(int id, String nombre, {String color = '#2563eb'}) {
  final partes = nombre.split(' ');
  return {'id': id, 'nombre': nombre, 'iniciales': partes.take(2).map((p) => p[0]).join().toUpperCase(), 'foto': null, 'color': color};
}

final yo = persona(1, 'Marcos Rivas');
final ana = persona(2, 'Ana Pérez', color: '#7c3aed');
final beto = persona(3, 'Beto Gómez', color: '#be123c');
final carla = persona(4, 'Carla Díaz', color: '#0f766e');
final angel = persona(5, 'Ángel Suárez', color: '#b45309');
final dora = persona(6, 'Dora Lima', color: '#15803d');

/// Los segundos antes de vencer en que pasa a «por vencer» (`Plazo::umbral`).
int umbral(int total) {
  final t = math.max(60, total);
  return math.max(t * 0.2, math.min(3 * 3600.0, t * 0.5)).toInt();
}

/// Una tarea con la forma de `Vista::tarea`. [asignada] y [vence] son instantes (UTC).
Map<String, dynamic> tareaJson({
  required int id,
  String titulo = 'Ordenar la vitrina',
  String detalle = '',
  required Map<String, dynamic> para,
  required Map<String, dynamic> de,
  required DateTime asignada,
  required DateTime vence,
  String estado = 'pendiente',
  String urgencia = 'a_tiempo',
  String venceTexto = 'hoy 5:00 pm',
  String hechaTexto = '',
  String hechaNota = '',
  List<String> fotos = const [],
  Map<String, dynamic>? prorroga,
  List<Map<String, dynamic>> prorrogas = const [],
  bool hecha = false,
  bool pedir = false,
  bool gestiona = false,
}) {
  final total = vence.difference(asignada).inSeconds;
  return {
    'id': id,
    'titulo': titulo,
    'detalle': detalle,
    'para': para,
    'de': de,
    'asignada_en': iso(asignada),
    'vence_en': iso(vence),
    'vence_texto': venceTexto,
    'por_vencer_desde': iso(vence.subtract(Duration(seconds: umbral(total)))),
    'estado': estado,
    'urgencia': urgencia,
    'hecha_en': estado == 'hecha' ? iso(ahoraServidor.subtract(const Duration(hours: 1))) : null,
    'hecha_texto': hechaTexto.isEmpty ? null : hechaTexto,
    'hecha_nota': hechaNota,
    'fotos': fotos,
    'cancelada_texto': estado == 'cancelada' ? 'hoy 1:00 pm' : null,
    'motivo_cancelacion': '',
    'prorroga': prorroga,
    'prorrogas': prorrogas,
    'puede': {
      'hecha': hecha && estado == 'pendiente',
      'prorroga': pedir && estado == 'pendiente' && prorroga == null,
      'editar': gestiona && estado == 'pendiente',
      'cancelar': gestiona && estado == 'pendiente',
      'resolver': gestiona && estado == 'pendiente' && prorroga != null,
    },
  };
}

Map<String, dynamic> prorrogaJson({int id = 70, String motivo = 'Falta el repuesto', String hasta = 'mañana 9:00 am', DateTime? vencePedido}) => {
      'id': id,
      'estado': 'pendiente',
      'motivo': motivo,
      'pedida_texto': 'hoy 1:30 pm',
      'vence_antes_texto': 'hoy 5:00 pm',
      'vence_pedido': iso(vencePedido ?? ahoraServidor.add(const Duration(hours: 19))),
      'vence_pedido_texto': hasta,
      'respuesta': '',
      'resuelta_por': null,
      'resuelta_texto': null,
    };

/// Lo de `GET mi-panel/tareas` (sin `ok`: es también el `datos` de una escritura).
Map<String, dynamic> datosTareas({
  List<Map<String, dynamic>> mias = const [],
  List<Map<String, dynamic>> delEquipo = const [],
  List<Map<String, dynamic>> equipo = const [],
  bool puedeAsignar = false,
  bool esAdmin = false,
  bool gestiona = false,
  List<Map<String, dynamic>> equipos = const [],
  List<Map<String, dynamic>> todos = const [],
  DateTime? ahora,
}) =>
    {
      'ahora': iso(ahora ?? ahoraServidor),
      'yo': yo,
      'es_admin': esAdmin,
      'puede_asignar': puedeAsignar,
      'equipo': equipo,
      'mias': mias,
      'del_equipo': delEquipo,
      'prorrogas': [
        for (final t in delEquipo)
          if (t['prorroga'] != null && (t['puede'] as Map)['resolver'] == true) t,
      ],
      'gestiona_equipos': gestiona,
      'equipos': equipos,
      'todos': todos,
      'limites': {'max_fotos': 3, 'max_mb': 10, 'minutos_minimos': 10, 'dias_maximos': 180},
    };

/// Las mías de un colaborador: una que vence en 3 h (la próxima), una vencida, una por vencer, una a tiempo y dos
/// cerradas.
Map<String, dynamic> datosDeColaborador() {
  final a = ahoraServidor;
  return datosTareas(mias: [
    tareaJson(id: 11, titulo: 'Contar las cajas del depósito', para: yo, de: ana, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(days: 2)), venceTexto: 'dom 15 nov, 2:00 pm', hecha: true, pedir: true),
    tareaJson(id: 12, titulo: 'Limpiar la vitrina', para: yo, de: ana, asignada: a.subtract(const Duration(hours: 5)), vence: a.subtract(const Duration(hours: 2)), venceTexto: 'hoy 12:00 pm', urgencia: 'vencida', hecha: true, pedir: true),
    tareaJson(id: 13, titulo: 'Llamar al proveedor de filtros', para: yo, de: beto, asignada: a.subtract(const Duration(hours: 2)), vence: a.add(const Duration(minutes: 45)), venceTexto: 'hoy 2:45 pm', urgencia: 'por_vencer', hecha: true, pedir: true),
    tareaJson(id: 14, titulo: 'Revisar el inventario de aceites', para: yo, de: ana, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(days: 3)), venceTexto: 'lun 16 nov, 2:00 pm', hecha: true, pedir: true),
    tareaJson(id: 15, titulo: 'Pintar el letrero', para: yo, de: ana, asignada: a.subtract(const Duration(days: 2)), vence: a.subtract(const Duration(days: 1)), estado: 'hecha', urgencia: 'hecha', hechaTexto: 'hoy 1:00 pm', hechaNota: 'Quedó listo'),
    tareaJson(id: 16, titulo: 'Mover los estantes', para: yo, de: ana, asignada: a.subtract(const Duration(days: 3)), vence: a.subtract(const Duration(days: 2)), estado: 'cancelada', urgencia: 'cancelada'),
  ]);
}

/// Las de un coordinador: Ana con una vencida y una a tiempo, Beto con una prórroga por responder, Carla con una
/// hecha; Dora y Ángel sin tareas. Lo mías, ninguna.
Map<String, dynamic> datosDeCoordinador({bool gestiona = false, bool esAdmin = false}) {
  final a = ahoraServidor;
  return datosTareas(
    puedeAsignar: true,
    esAdmin: esAdmin,
    gestiona: gestiona,
    equipo: [ana, beto, carla, dora, angel, null].whereType<Map<String, dynamic>>().toList(),
    delEquipo: [
      tareaJson(id: 21, titulo: 'Inventario de baterías', para: ana, de: yo, asignada: a.subtract(const Duration(hours: 5)), vence: a.subtract(const Duration(hours: 1)), venceTexto: 'hoy 1:00 pm', urgencia: 'vencida', gestiona: true),
      tareaJson(id: 22, titulo: 'Fotos de la fachada', para: ana, de: yo, asignada: a, vence: a.add(const Duration(days: 1)), venceTexto: 'mañana 2:00 pm', gestiona: true),
      tareaJson(id: 23, titulo: 'Ordenar el depósito', para: beto, de: yo, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(hours: 3)), venceTexto: 'hoy 5:00 pm', prorroga: prorrogaJson(), gestiona: true),
      tareaJson(id: 24, titulo: 'Cerrar la caja chica', para: carla, de: yo, asignada: a.subtract(const Duration(days: 1)), vence: a.subtract(const Duration(hours: 3)), estado: 'hecha', urgencia: 'hecha', hechaTexto: 'hoy 10:00 am'),
    ],
    equipos: gestiona
        ? [
            {'coordinador': 1, 'miembros': [2, 3, 4, 5, 6], 'ocultos': 0},
            {'coordinador': 6, 'miembros': [4], 'ocultos': 2},
          ]
        : const [],
    todos: gestiona ? [yo, ana, beto, carla, dora, angel] : const [],
  );
}

/// La API contra un servidor de mentira que apunta lo que se le pide. [responder] decide; si devuelve null, el GET
/// contesta [datos] y toda escritura `{ok, msg, datos}` con [datosTras] (o los mismos).
Api apiTareas(List<http.Request> pedidas, {required Map<String, dynamic> datos, Map<String, dynamic>? datosTras, Future<http.Response?> Function(http.Request r)? responder}) {
  return Api(cliente: MockClient((r) async {
    pedidas.add(r);
    final propia = responder == null ? null : await responder(r);
    if (propia != null) return propia;
    if (r.method == 'GET' && r.url.path.endsWith('/mi-panel/tareas')) return respuestaJson({'ok': true, ...datos});
    return respuestaJson({'ok': true, 'msg': 'Listo desde el servidor.', 'datos': datosTras ?? datos});
  }));
}

List<http.Request> posts(List<http.Request> pedidas) => [for (final r in pedidas) if (r.method == 'POST') r];
List<http.Request> gets(List<http.Request> pedidas) => [for (final r in pedidas) if (r.method == 'GET') r];

/// El cuerpo de un multipart, para buscarle los campos.
String cuerpoDe(http.Request r) => utf8.decode(r.bodyBytes, allowMalformed: true);
