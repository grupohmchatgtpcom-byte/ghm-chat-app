import 'package:chat_ghm/api/api.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show StringCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// Lo que devuelve el servidor del 18 nov 2026 al panel «Control diario de vehículo» como bitácora del día, con las formas
// de `HerramientasDiaAppController::checkinPanelInicio`, `CheckinDiarioController::bitacora`/`dia`/`averias`/`averia`/
// `seguirAveria`, `LavadoVehiculoController::estado`/`historial`/`detalle` y `SalidaVehiculoController::dia`/`detalle`
// (`VehiculosControlAppTest`, `BitacoraVehiculosTest`, `AveriaVehiculoTest`, `LavadoVehiculoTest` y `SalidaVehiculoTest`).
// Las fotos llegan como URL entera (`asset()`).

const hoyDePrueba = '2026-11-18';
const _sitio = 'https://sistema.grupohmvenezuela.com/uploads';
const vistasDePrueba = ['Frente', 'Lado del chofer', 'Atrás', 'Lado del copiloto'];

/// Un teléfono alto: toda la bitácora se ve sin desplazarla.
void pantallaAlta(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 6000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> hilux() => {'id': 1, 'nombre': 'Toyota Hilux', 'placa': 'AB123CD'};
Map<String, dynamic> ranger() => {'id': 2, 'nombre': 'Ford Ranger', 'placa': 'XY999'};
Map<String, dynamic> npr() => {'id': 3, 'nombre': 'Chevrolet NPR', 'placa': 'NP333'};

/// El inicio del panel. Sin [nuevo], el del servidor de antes (9 nov 2026): sin `lavado` ni lo demás del 18 nov.
Map<String, dynamic> inicioDelPanel({bool nuevo = true, bool lavado = true, bool salidas = true, bool averias = true, bool aprobar = true}) => {
      'ok': true,
      'puede_editar': true,
      'puede_aprobar': aprobar,
      'puede_avisar': true,
      'desde_control': '2026-11-09',
      'motivos': ['En el taller', 'Sin chofer hoy'],
      'preguntas': [
        {
          'id': 11,
          'texto': 'Nivel de aceite',
          'tipo': 'opciones',
          'opciones': [
            {'t': 'Bien', 'mal': false},
            {'t': 'Bajo', 'mal': true},
          ],
          'con_foto': true,
          'obligatoria': true,
        },
      ],
      'tipos': [
        {'clave': 'opciones', 'nombre': 'Elegir una opción'},
        {'clave': 'texto', 'nombre': 'Escribir'},
      ],
      'topes': {'preguntas': 20, 'fotos': 15, 'opciones': 12},
      'vehiculos': [hilux(), ranger(), npr()],
      'hoy': hoyDePrueba,
      if (nuevo) ...{
        'lavado': lavado,
        'lavado_cada': 10,
        'lavado_resumen': lavado ? {'total': 3, 'vencidos': 1, 'toca': 1, 'en_curso': 1, 'pronto': 0, 'al_dia': 0} : null,
        'salidas': salidas,
        'salidas_hoy': salidas ? 2 : 0,
        'averias': averias,
        'urgencias': [
          {'clave': 'leve', 'nombre': 'Puede esperar'},
          {'clave': 'urgente', 'nombre': 'Urgente'},
          {'clave': 'parado', 'nombre': 'El carro no debe salir'},
        ],
        'estados_averia': [
          {'clave': 'reportada', 'nombre': 'Reportada'},
          {'clave': 'en_revision', 'nombre': 'En revisión'},
          {'clave': 'reparada', 'nombre': 'Reparada'},
          {'clave': 'descartada', 'nombre': 'Descartada'},
        ],
      },
    };

Map<String, dynamic> avisoJson(int id, {String estado = 'pendiente', String fecha = hoyDePrueba}) => {
      'id': id,
      'fecha': fecha,
      'motivo': 'En el taller',
      'estado': estado,
      'estado_label': estado == 'pendiente' ? 'Por aprobar' : (estado == 'aprobado' ? 'Aprobado' : 'Rechazado'),
      'por': 'Juan Pérez',
      'cuando': '18/11 8:15 am',
      'resuelto_por': '',
      'resuelto_en': null,
      'nota': '',
      'vehiculo': npr(),
    };

Map<String, dynamic> lavadoJson(int id, {String fecha = hoyDePrueba}) => {
      'id': id,
      'fecha': fecha,
      'hora': '10:45 am',
      'momento': '$fecha 10:45:00',
      'inicio': {'fecha': fecha, 'hora': '10:00 am'},
      'minutos': 45,
      'vehiculo': npr(),
      'por': 'Luis Mora',
      'empezo': 'Ana Gil',
      'observacion': 'Tenía barro en el guardafango',
      'proximo': '2026-11-28',
      'vistas': [
        for (final (i, a) in vistasDePrueba.indexed) {'a': a, 'antes': '$_sitio/lavado_vehiculo/l${id}_antes_$i.jpg', 'despues': '$_sitio/lavado_vehiculo/l${id}_despues_$i.jpg'},
      ],
    };

Map<String, dynamic> salidaJson(int id, {String fecha = hoyDePrueba, Map<String, dynamic>? vehiculo}) => {
      'id': id,
      'fecha': fecha,
      'hora': '9:15 am',
      'momento': '$fecha 09:15:00',
      'vehiculo': vehiculo ?? ranger(),
      'destino': 'Galpón de Maturín',
      'por': 'Luis Mora',
      'observacion': 'Lleva repuestos',
      'vistas': [for (final (i, a) in vistasDePrueba.indexed) {'a': a, 'foto': '$_sitio/salida_vehiculo/s${id}_$i.jpg'}],
    };

const _urgencias = {'parado': 'El carro no debe salir', 'urgente': 'Urgente', 'leve': 'Puede esperar'};
const _estados = {'reportada': 'Reportada', 'en_revision': 'En revisión', 'reparada': 'Reparada', 'descartada': 'Descartada'};
const _sigue = {
  'reportada': ['en_revision', 'reparada', 'descartada'],
  'en_revision': ['reparada', 'descartada'],
};

Map<String, dynamic> averiaJson(int id, {String estado = 'reportada', String urgencia = 'parado', int fotos = 2, String descripcion = 'Pastillas de freno gastadas'}) => {
      'id': id,
      'vehiculo': hilux(),
      'descripcion': descripcion,
      'urgencia': urgencia,
      'urgencia_label': _urgencias[urgencia],
      'estado': estado,
      'estado_label': _estados[estado],
      'foto': fotos > 0 ? '$_sitio/averias/2026/11/a${id}_0.jpg' : null,
      'fotos': [for (var i = 0; i < fotos; i++) '$_sitio/averias/2026/11/a${id}_$i.jpg'],
      'fecha': hoyDePrueba,
      'hora': '8:20 am',
      'dias': 0,
      'reportada_por': 'Juan Pérez',
      'diario_id': 77,
      'cerrada_en': null,
    };

Map<String, dynamic> pasoJson(String? estado, {String nota = '', String por = 'Juan Pérez', String hora = '8:20 am'}) => {
      'estado': estado,
      'estado_label': estado == null ? null : _estados[estado],
      'nota': nota,
      'por': por,
      'fecha': hoyDePrueba,
      'hora': hora,
    };

Map<String, dynamic> averiaDetalleJson(int id, {String estado = 'reportada', List<Map<String, dynamic>>? pasos}) => {
      ...averiaJson(id, estado: estado),
      'pasos': pasos ?? [pasoJson('reportada')],
      'sigue': _sigue[estado] ?? const <String>[],
    };

/// Una bitácora de un día con una entrada de cada tipo, ya en orden (lo último primero), como `Bitacora::del`.
/// [avisosDelDia] y [justificados] son los carros de ESE día con su aviso por aprobar o aprobado (`falta.chequeo`);
/// [avisos], los avisos por aprobar de todos los días. [hoyServidor] es el hoy del servidor, que manda en `hoy_es` desde
/// el 18 nov 2026 (785d5412); sin [conHoyEs], el servidor de antes.
Map<String, dynamic> bitacoraJson({
  String fecha = hoyDePrueba,
  bool habil = true,
  int sin = 2,
  int hechos = 1,
  int total = 3,
  int avisosDelDia = 0,
  int justificados = 0,
  Map<String, dynamic>? lavado,
  Map<String, dynamic>? averias,
  int avisos = 1,
  List<Map<String, dynamic>>? eventos,
  bool conLavado = true,
  String hoyServidor = hoyDePrueba,
  bool conHoyEs = true,
}) {
  final ev = eventos ??
      [
        {...lavadoJson(31, fecha: fecha), 'tipo': 'lavado'},
        {'tipo': 'lavando', 'id': 32, 'momento': '$fecha 10:05:00', 'hora': '10:05 am', 'vehiculo': ranger(), 'por': 'Ana Gil', 'antes': '$_sitio/lavado_vehiculo/l32_antes_0.jpg'},
        {...salidaJson(21, fecha: fecha), 'tipo': 'salida'},
        {...averiaJson(41), 'tipo': 'averia', 'paso': 'reportada', 'paso_id': 501, 'momento': '$fecha 08:20:00', 'por': 'Juan Pérez', 'nota': ''},
        {...avisoJson(9, fecha: fecha), 'tipo': 'aviso', 'momento': '$fecha 08:15:00', 'hora': '8:15 am'},
        {
          'tipo': 'chequeo',
          'id': 77,
          'momento': '$fecha 08:10:00',
          'hora': '8:10 am',
          'vehiculo': hilux(),
          'por': 'Juan Pérez',
          'alertas': 1,
          'fotos': 2,
          'foto': '$_sitio/checkin_diario/2026/11/c77.jpg',
        },
      ];
  final cuenta = <String, int>{'chequeo': 0, 'salida': 0, 'lavado': 0, 'aviso': 0, 'averia': 0};
  for (final e in ev) {
    final t = e['tipo'] == 'lavando' ? 'lavado' : e['tipo'] as String;
    cuenta[t] = (cuenta[t] ?? 0) + 1;
  }
  return <String, dynamic>{
    'ok': true,
    'fecha': fecha,
    'hoy': fecha == hoyServidor,
    if (conHoyEs) 'hoy_es': hoyServidor,
    'habil': habil,
    'falta': <String, dynamic>{
      'chequeo': {
        'sin': sin,
        'faltas': fecha == hoyServidor ? 0 : sin,
        'hechos': hechos,
        'total': total,
        'avisos': avisosDelDia,
        'justificados': justificados,
      },
      // Sin la tabla del lavado, `Bitacora::del` lo manda en null.
      'lavado': conLavado ? (lavado ?? {'total': 3, 'vencidos': 1, 'toca': 1, 'en_curso': 1, 'pronto': 0, 'al_dia': 0, 'por_lavar': 2}) : null,
      'avisos': avisos,
      'averias': averias ?? {'total': 2, 'parado': 1, 'urgente': 0, 'leve': 1},
    },
    'eventos': ev,
    'cuenta': cuenta,
  };
}

/// El día del control (`ControlDiario::dia`): uno hecho, uno por hacer y uno con su aviso por aprobar.
Map<String, dynamic> diaJson({String fecha = hoyDePrueba}) => {
      'ok': true,
      'fecha': fecha,
      'habil': true,
      'hoy': fecha == hoyDePrueba,
      'resumen': {'total': 3, 'hechos': 1, 'pendientes': 1, 'faltas': 0, 'avisos': 1, 'justificados': 0},
      'vehiculos': [
        {...hilux(), 'estado': 'hecho', 'checkin': {'id': 77, 'hora': '8:10 am', 'por': 'Juan Pérez', 'alertas': 1, 'cuantos': 1}, 'aviso': null},
        {...ranger(), 'estado': 'pendiente', 'checkin': null, 'aviso': null},
        {...npr(), 'estado': 'aviso_pendiente', 'checkin': null, 'aviso': avisoJson(9)..remove('vehiculo')},
      ],
      'avisos_pendientes': 1,
    };

/// El detalle de un chequeo (`CheckinDiario::detalle`); desde el 18 nov 2026 trae sus [averias].
Map<String, dynamic> chequeoJson(int id, {List<Map<String, dynamic>> averias = const []}) => {
      'id': id,
      'fecha': hoyDePrueba,
      'hora': '8:10 am',
      'vehiculo': hilux(),
      'por': 'Juan Pérez',
      'alertas': 1,
      'observacion': 'Revisar el aceite mañana',
      'respuestas': [
        {'pregunta': 'Nivel de aceite', 'tipo': 'opciones', 'respuesta': 'Bajo', 'mal': true, 'foto': null},
      ],
      if (averias.isNotEmpty) 'averias': averias,
    };

Map<String, dynamic> lavadosJson() => {
      'ok': true,
      'hoy': hoyDePrueba,
      'cada': 10,
      'resumen': {'total': 3, 'vencidos': 1, 'toca': 1, 'en_curso': 1, 'pronto': 0, 'al_dia': 0},
      'vehiculos': [
        {
          ...ranger(),
          'detalle': 'Camioneta · Blanco',
          'estado': 'en_curso',
          'vence': '2026-11-20',
          'dias': 2,
          'lavados': 0,
          'ultimo': null,
          'en_curso': {'id': 32, 'por': 'Ana Gil', 'por_id': 5, 'fecha': hoyDePrueba, 'hora': '10:05 am', 'momento': '$hoyDePrueba 10:05:00', 'antes': []},
        },
        {
          ...hilux(),
          'detalle': '',
          'estado': 'vencido',
          'vence': '2026-11-15',
          'dias': -3,
          'lavados': 3,
          'ultimo': {'id': 30, 'fecha': '2026-11-05', 'hace': 13, 'por': 'Ana Gil'},
          'en_curso': null,
        },
        {
          ...npr(),
          'detalle': '',
          'estado': 'toca',
          'vence': hoyDePrueba,
          'dias': 0,
          'lavados': 1,
          'ultimo': {'id': 31, 'fecha': '2026-11-08', 'hace': 10, 'por': 'Luis Mora'},
          'en_curso': null,
        },
      ],
    };

/// Las salidas de un día (`Salida::dia`): dos, y con el filtro de carro solo las suyas.
Map<String, dynamic> salidasJson(Map<String, String> q) {
  final f = q['fecha'] ?? hoyDePrueba;
  final todas = [salidaJson(22, fecha: f, vehiculo: hilux()), salidaJson(21, fecha: f)];
  final v = int.tryParse(q['vehiculo'] ?? '') ?? 0;
  final lista = v > 0 ? todas.where((s) => (s['vehiculo'] as Map)['id'] == v).toList() : todas;
  return {
    'ok': true,
    'fecha': f,
    'hoy': f == hoyDePrueba,
    'resumen': {'salidas': lista.length, 'carros': lista.map((s) => (s['vehiculo'] as Map)['id']).toSet().length},
    'salidas': lista,
  };
}

/// Lo que contesta el servidor a cada ruta del panel. [propia] contesta antes, si quiere.
http.Response respuestaDelPanel(http.Request r, {Map<String, dynamic>? inicio, Map<String, dynamic> Function(String fecha)? bitacora}) {
  final p = r.url.path;
  final q = r.url.queryParameters;
  RegExpMatch? ruta(String patron) => RegExp('/mi-panel/checkin-diario/$patron\$').firstMatch(p);
  if (ruta('inicio') != null) return respuestaJson(inicio ?? inicioDelPanel());
  if (ruta('bitacora') != null) return respuestaJson((bitacora ?? (f) => bitacoraJson(fecha: f))(q['fecha'] ?? hoyDePrueba));
  if (ruta('dia') != null) return respuestaJson(diaJson(fecha: q['fecha'] ?? hoyDePrueba));
  if (ruta('avisos') != null) return respuestaJson({'ok': true, 'avisos': [avisoJson(9)]});
  if (ruta(r'avisos/\d+/resolver') != null) return respuestaJson({'ok': true, 'msg': 'Aviso aprobado.'});
  if (p.endsWith('/checkin-diario/aviso')) return respuestaJson({'ok': true, 'msg': 'Aviso enviado: queda por aprobar.', 'id': 12});
  if (ruta('ranking') != null) {
    return respuestaJson({'ok': true, 'desde': q['desde'] ?? '2026-11-01', 'hasta': q['hasta'] ?? '2026-11-30', 'vehiculos': [], 'personas': []});
  }
  if (ruta('datos') != null) return respuestaJson({'ok': true, 'desde': hoyDePrueba, 'hasta': hoyDePrueba, 'filas': [], 'faltan_hoy': []});
  if (ruta('lavados') != null) return respuestaJson(lavadosJson());
  if (ruta('lavados/historial') != null) {
    return respuestaJson({'ok': true, 'desde': q['desde'], 'hasta': q['hasta'], 'lavados': [lavadoJson(31), lavadoJson(30, fecha: '2026-11-05')]});
  }
  final lavado = ruta(r'lavados/(\d+)');
  if (lavado != null) return respuestaJson({'ok': true, 'lavado': lavadoJson(int.parse(lavado.group(1)!))});
  if (ruta('salidas') != null) return respuestaJson(salidasJson(q));
  final salida = ruta(r'salidas/(\d+)');
  if (salida != null) return respuestaJson({'ok': true, 'salida': salidaJson(int.parse(salida.group(1)!))});
  if (ruta('averias') != null) {
    final ver = q['ver'] ?? 'abiertas';
    final lista = switch (ver) {
      'abiertas' => [averiaJson(41), averiaJson(42, estado: 'en_revision', urgencia: 'leve', fotos: 1, descripcion: 'Retrovisor flojo')],
      'reparada' => [averiaJson(43, estado: 'reparada', urgencia: 'urgente', descripcion: 'Fuga de aceite')],
      'descartada' => <Map<String, dynamic>>[],
      _ => [averiaJson(41), averiaJson(43, estado: 'reparada', urgencia: 'urgente', descripcion: 'Fuga de aceite')],
    };
    return respuestaJson({'ok': true, 'ver': ver, 'abiertas': {'total': 2, 'parado': 1, 'urgente': 0, 'leve': 1}, 'averias': lista});
  }
  if (ruta(r'averias/\d+/seguir') != null) {
    final estado = r.bodyFields['estado'] ?? '';
    return respuestaJson({'ok': true, 'msg': estado.isEmpty ? 'Nota guardada.' : 'Avería ${_estados[estado]!.toLowerCase()}.', 'estado': estado});
  }
  final averia = ruta(r'averias/(\d+)');
  if (averia != null) {
    final id = int.parse(averia.group(1)!);
    return respuestaJson({'ok': true, 'averia': averiaDetalleJson(id, estado: id == 43 ? 'reparada' : 'reportada')});
  }
  final chequeo = ruta(r'(\d+)');
  if (chequeo != null) return respuestaJson({'ok': true, 'checkin': chequeoJson(int.parse(chequeo.group(1)!))});
  return respuestaJson({'ok': false, 'msg': 'No existe.'}, 404);
}

/// Un `Api` con el servidor de mentira del panel; [pedidas] apunta cada petición. [propia] contesta primero, si quiere.
Api apiDelPanel(List<http.Request> pedidas, {Map<String, dynamic>? inicio, Map<String, dynamic> Function(String fecha)? bitacora, http.Response? Function(http.Request r)? propia}) =>
    Api(cliente: MockClient((r) async {
      pedidas.add(r);
      return propia?.call(r) ?? respuestaDelPanel(r, inicio: inicio, bitacora: bitacora);
    }));

/// Un servidor cuyo «hoy» ([hoy]) cambia a mitad de la prueba: la medianoche con el panel abierto. La bitácora lo manda
/// en `hoy_es` (sin [conHoyEs], el servidor de antes); el día del control y las salidas dicen si su fecha es hoy, y el
/// lavado manda su hoy. Una fecha que no ha llegado se queda en hoy, como el `min($fecha, $hoy)` del servidor.
Api apiConDia(List<http.Request> pedidas, String Function() hoy, {bool conHoyEs = true}) => apiDelPanel(pedidas, propia: (r) {
      final q = r.url.queryParameters;
      final h = hoy();
      final pedida = q['fecha'] ?? '';
      final f = pedida.isEmpty || pedida.compareTo(h) > 0 ? h : pedida;
      bool es(String ruta) => r.url.path.endsWith('/mi-panel/checkin-diario/$ruta');
      if (es('bitacora')) return respuestaJson(bitacoraJson(fecha: f, hoyServidor: h, conHoyEs: conHoyEs));
      if (es('dia')) return respuestaJson({...diaJson(fecha: f), 'hoy': f == h});
      if (es('salidas')) return respuestaJson({...salidasJson({...q, 'fecha': f}), 'hoy': f == h});
      if (es('lavados')) return respuestaJson({...lavadosJson(), 'hoy': h});
      return null;
    });

/// Espera a que un estado termine de pedir lo suyo (fuera de una prueba de pantallas, donde no hay `pumpAndSettle`).
Future<void> hastaQueTermine(bool Function() cargando) async {
  for (var i = 0; i < 500 && cargando(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// La app se va a segundo plano y vuelve al frente (apagar y encender la pantalla), por el canal del motor.
Future<void> alFondoYDeVuelta(WidgetTester tester) async {
  for (final e in [AppLifecycleState.paused, AppLifecycleState.resumed]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage('flutter/lifecycle', const StringCodec().encodeMessage(e.toString()), (_) {});
  }
  await tester.pumpAndSettle();
}

/// Las peticiones a una ruta del panel (`bitacora`, `averias`…), en orden.
List<http.Request> pedidasA(List<http.Request> pedidas, String ruta) => [for (final r in pedidas) if (r.url.path.endsWith('/mi-panel/checkin-diario/$ruta')) r];

/// Lleva a la vista lo que hay que tocar (más abajo de la pantalla) y lo toca.
Future<void> tocarAbajo(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Cierra la hoja o el diálogo de arriba.
Future<void> cerrarArriba(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).last).pop();
  await tester.pumpAndSettle();
}
