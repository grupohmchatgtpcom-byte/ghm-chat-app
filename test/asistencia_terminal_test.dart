import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/asistencia/cola_asistencia.dart';
import 'package:chat_ghm/asistencia/motor_rostros.dart';
import 'package:chat_ghm/asistencia/reloj_servidor.dart';
import 'package:chat_ghm/asistencia/terminal_estado.dart';
import 'package:chat_ghm/pantallas/terminal_asistencia.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

/// «Tomar asistencia» nativo (0.7.3): el reconocimiento contra el padrón, la hora del servidor sin señal y la cola.
class _MotorFalso extends MotorDeRostros {
  _MotorFalso(this.descriptores);

  List<List<double>> descriptores;

  /// El rostro en espejo, si el terminal lo pide al no reconocer con [descriptores]; y cuántas veces lo pidió.
  List<List<double>> espejo = const [];
  int espejoPedido = 0;

  /// Cuántas veces se volvió a buscar caras (el terminal lo pide al terminar con una foto).
  int reanudado = 0;

  @override
  bool get listo => true;
  @override
  String? get error => null;
  @override
  double get progreso => 1;
  @override
  String get fase => 'buscando';
  @override
  String get aviso => 'Buscando un rostro…';
  @override
  String get calculo => 'webgl';
  @override
  double? get avance => null;
  @override
  Future<void> preparar(Map<String, dynamic> motor) async {}
  @override
  Future<void> pausar() async {}
  @override
  Future<void> reanudar() async => reanudado++;
  @override
  Future<void> tomarAhora() async => alCapturar?.call(descriptores, Uint8List.fromList(base64Decode(_jpeg)));
  @override
  Future<void> voltear() async {}
  @override
  Future<void> apagarCamara() async {}
  @override
  Future<void> encenderCamara() async {}
  @override
  Future<List<List<double>>> analizar(Uint8List jpeg) async => descriptores;
  @override
  Future<List<List<double>>> otraOrientacion() async {
    espejoPedido++;
    return espejo;
  }

  @override
  Widget vista() => const SizedBox.shrink();
}

/// Una cola sin disco, para la prueba de la pantalla (en una prueba de widgets el disco no avanza solo).
class _ColaEnMemoria extends ColaAsistencia {
  final marcas = <MarcaPendiente>[];

  @override
  Future<List<MarcaPendiente>> pendientes({int? operador}) async => [for (final m in marcas) if (operador == null || m.operador == operador) m];
  @override
  Future<void> encolar(MarcaPendiente m, Uint8List foto) async => marcas.add(m);
  @override
  Future<({int subidas, List<String> rechazos})> subir(Api api, int operador) async => (subidas: 0, rechazos: const <String>[]);
}

List<double> _vector(double v) => List<double>.filled(128, v);

Map<String, dynamic> _persona(int id, String nombre, double v) =>
    {'id': id, 'nombre': nombre, 'apellido': 'Pérez', 'cedula': 'V-$id', 'cargo': 'VENDEDOR', 'descriptor': _vector(v)};

const _config = {
  'ok': true,
  'umbral': 0.54,
  'margen': 0.05,
  'confiable': 0.40,
  'siguiente': {'sin_registro': 'entrada', 'entrada': 'salida', 'salida': 'reingreso', 'reingreso': 'salida_final', 'salida_final': null},
  'tipos': {'entrada': 'Entrada', 'salida': 'Salida', 'reingreso': 'Reingreso', 'salida_final': 'Salida final'},
  'reloj': {'ms': 1761300000000, 'sello': '1761300000000.9.0123456789abcdef0123456789abcdef'},
  'motor': {'version': '1.7.15', 'archivos': []},
};

void main() {
  late Directory carpeta;
  setUp(() => carpeta = Directory.systemTemp.createTempSync('cola_asistencia_'));
  tearDown(() => carpeta.deleteSync(recursive: true));

  /// Un terminal con el padrón de dos personas (Ana en 0.1 y Beto en 0.3) y la red que se pida.
  TerminalAsistencia terminal(MockClient cliente, {RelojServidor? reloj, AlmacenLocal? local, int conv = 0, ColaAsistencia? cola}) {
    final l = local ?? AlmacenEnMemoria();
    return TerminalAsistencia(
      api: Api(cliente: cliente),
      local: l,
      motor: _MotorFalso([_vector(0.12)]),
      operador: 9,
      conv: conv,
      cola: cola ?? ColaAsistencia(carpeta: () async => carpeta),
      reloj: reloj ?? RelojServidor(l, arranque: () async => (transcurrido: 5000, arranques: 1)),
    );
  }

  MockClient servidor({bool sinRed = false, List<Map<String, dynamic>>? marcas, List<Map<String, dynamic>>? syncs}) => MockClient((r) async {
        final p = r.url.path;
        if (sinRed && !p.endsWith('/config') && !p.endsWith('/descriptores')) throw http.ClientException('sin red');
        if (p.endsWith('/asistencia/terminal/config')) return respuestaJson(_config);
        if (p.endsWith('/asistencia/terminal/descriptores')) {
          if (r.url.queryParameters.containsKey('version_check')) return respuestaJson({'version': 'v1', 'total': 2});
          return respuestaJson([_persona(1, 'Ana', 0.1), _persona(2, 'Beto', 0.3)]);
        }
        if (p.endsWith('/asistencia/terminal/estado')) {
          return respuestaJson({'estado': 'sin_registro', 'siguiente': 'entrada', 'fuera_de_horario': false, 'reloj': _config['reloj']});
        }
        if (p.endsWith('/asistencia/terminal/marcar')) {
          marcas?.add(jsonDecode(r.body) as Map<String, dynamic>);
          return respuestaJson({'ok': true, 'mensaje': '✅ Entrada registrada', 'pendiente': false});
        }
        if (p.endsWith('/asistencia/terminal/sync')) {
          final b = jsonDecode(r.body) as Map<String, dynamic>;
          syncs?.add(b);
          final lista = (b['marcas'] as List).cast<Map<String, dynamic>>();
          return respuestaJson({
            'ok': true,
            'resultados': [
              for (final m in lista)
                if (m['tipo'] == 'entrada') {'clave': m['clave'], 'ok': true},
            ],
            'errores': [
              for (final m in lista)
                if (m['tipo'] != 'entrada') {'clave': m['clave'], 'error': 'No toca esa marca'},
            ],
          });
        }
        return http.Response('{}', 404);
      });

  test('reconoce a la más parecida bajo el umbral; lejana o ambigua, a nadie; con el espejo gana la que reconoce', () async {
    final t = terminal(servidor());
    await t.cargar();
    expect(t.padron.map((p) => p.nombre), ['Ana', 'Beto']);

    final ana = t.reconocer([_vector(0.12)]);
    expect(ana.persona?.nombre, 'Ana');
    expect(ana.confiable, isTrue, reason: 'distancia 0,226');

    final nadie = t.reconocer([_vector(0.2)]);
    expect(nadie.persona, isNull, reason: 'a 1,1 de las dos: nadie');
    expect(nadie.motivo, contains('El más parecido quedó a 1,13; se acepta hasta 0,54'), reason: 'dice cuánto faltó');
    expect(nadie.cercana, closeTo(1.13, 0.01));
    final sinRostro = t.reconocer([]);
    expect(sinRostro.motivo, contains('No se detectó'));
    expect(sinRostro.cercana, isNull);
    final espejo = t.reconocer([_vector(0.9), _vector(0.29)]);
    expect(espejo.persona?.nombre, 'Beto', reason: 'la foto tal cual no reconoce; en espejo sí');
    expect(espejo.descriptor, _vector(0.29), reason: 'al servidor va el descriptor que reconoció');
  });

  test('dos personas casi igual de cerca es ambiguo: no se marca a ninguna', () async {
    final t = terminal(MockClient((r) async {
      final p = r.url.path;
      if (p.endsWith('/config')) return respuestaJson(_config);
      if (r.url.queryParameters.containsKey('version_check')) return respuestaJson({'version': 'v2', 'total': 2});
      return respuestaJson([_persona(1, 'Ana', 0.1), _persona(3, 'Ada', 0.14)]);
    }));
    await t.cargar();
    final r = t.reconocer([_vector(0.12)]);
    expect(r.persona, isNull);
    expect(r.motivo, contains('Dos personas del padrón se parecen demasiado'));
  });

  testWidgets('la foto del teléfono se decodifica a RGB en el orden que espera la página (rojo, verde, azul)', (tester) async {
    // Un BMP de 2 × 1: un punto rojo y uno azul (BMP guarda azul, verde, rojo, y rellena la fila hasta 4 bytes).
    final bmp = Uint8List.fromList([
      0x42, 0x4D, 62, 0, 0, 0, 0, 0, 0, 0, 54, 0, 0, 0, //
      40, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 1, 0, 24, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0x13, 0x0B, 0, 0, 0x13, 0x0B, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 0, 255, 255, 0, 0, 0, 0,
    ]);
    final r = await tester.runAsync(() => rgbDeFoto(bmp));
    expect(r, isNotNull);
    expect((r!.ancho, r.alto), (2, 1));
    expect(r.rgb, [255, 0, 0, 0, 0, 255], reason: 'tres números por punto, sin el alfa y sin invertir los colores');
  });

  testWidgets('si la foto tal cual no reconoce, se pide su espejo al motor y se reconoce con él', (tester) async {
    final marcas = <Map<String, dynamic>>[];
    final t = terminal(servidor(marcas: marcas), cola: _ColaEnMemoria());
    final motor = t.motor as _MotorFalso;
    // Tal cual queda a 1,1 de todos; en espejo es Beto.
    motor.descriptores = [_vector(0.2)];
    motor.espejo = [_vector(0.29)];
    await tester.pumpWidget(MaterialApp(home: TerminalAsistenciaPantalla(estado: t)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomar ahora'));
    await tester.pumpAndSettle();
    expect(motor.espejoPedido, 1);
    expect(find.text('Beto Pérez'), findsOneWidget);
    await tester.tap(find.text('Entrada'));
    await tester.pump();
    await tester.pump();
    expect(marcas.single['descriptor'], _vector(0.29), reason: 'al servidor va el descriptor que reconoció');

    // Si ni el espejo reconoce, el aviso dice cuánto faltó y no se vuelve a pedir otra cosa.
    motor.espejo = [_vector(0.95)];
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomar ahora'));
    await tester.pumpAndSettle();
    expect(motor.espejoPedido, 2);
    expect(find.textContaining('El más parecido quedó a 1,13'), findsOneWidget);
    // Al rato vuelve a buscar caras (el temporizador tiene que vencer antes de cerrar la prueba).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(motor.reanudado, 2);
  });

  test('la hora del servidor: el sello más lo que contó el arranque; tras reiniciar, la del teléfono', () async {
    final local = AlmacenEnMemoria();
    var arranque = (transcurrido: 10000, arranques: 4);
    final reloj = RelojServidor(local, arranque: () async => arranque, telefono: () => 1);
    await reloj.anclar({'ms': 1000000, 'sello': 'S'});
    arranque = (transcurrido: 70000, arranques: 4);
    final h = await reloj.ahora();
    expect(h.ms, 1060000, reason: 'un minuto después del sello, aunque el teléfono diga otra hora');
    expect(h.verificada, isTrue);
    expect(h.sello, 'S');

    arranque = (transcurrido: 3000, arranques: 5);
    final tras = await reloj.ahora();
    expect(tras.verificada, isFalse);
    expect(tras.ms, 1);
    expect(tras.sello, isNull);
  });

  test('con señal marca en vivo; si la señal se cae, la guarda con la hora del servidor y sube por clave', () async {
    final marcas = <Map<String, dynamic>>[];
    // En vivo, con su propia cola: la subida que lanza después de marcar no toca la de abajo.
    final t = terminal(servidor(marcas: marcas), conv: 40, cola: _ColaEnMemoria());
    await t.cargar();
    final ana = t.reconocer([_vector(0.12)]);
    final r = await t.marcar(ana, 'entrada', Uint8List.fromList([1, 2, 3]));
    expect(r.ok, isTrue);
    expect(r.encolada, isFalse);
    expect(marcas.single['colaborador_id'], 1);
    expect(marcas.single['chat_conversacion_id'], 40);
    expect(marcas.single['foto'], startsWith('data:image/jpeg;base64,'));

    // Sin red: a la cola, con el sello del config y la hora del servidor.
    final local = AlmacenEnMemoria();
    final syncs = <Map<String, dynamic>>[];
    final sin = terminal(servidor(sinRed: true, syncs: syncs), local: local, conv: 40);
    await sin.cargar();
    final g = await sin.marcar(sin.reconocer([_vector(0.12)]), 'entrada', Uint8List.fromList([1, 2, 3]));
    expect(g.encolada, isTrue);
    expect(g.mensaje, contains('quedó guardada'));
    expect(sin.enCola, 1);
    final enCola = (await ColaAsistencia(carpeta: () async => carpeta).pendientes(operador: 9)).single;
    expect(enCola.horaVerificada, isTrue);
    expect(enCola.reloj, (_config['reloj'] as Map)['sello']);
    expect(enCola.timestamp, (_config['reloj'] as Map)['ms']);
    expect(enCola.conv, 40);
    final dia = await sin.estadoDe(sin.padron.first);
    expect(dia.sinRed, isTrue);
    expect(dia.siguiente, 'salida', reason: 'sin señal, lo marcado aquí hoy dice qué toca');

    // Vuelve la señal: sube y sale de la cola; lo que el servidor rechaza también sale, con su motivo.
    await ColaAsistencia(carpeta: () async => carpeta).encolar(
      MarcaPendiente(clave: 'k2', operador: 9, colaboradorId: 1, nombre: 'Ana Pérez', tipo: 'salida_final', timestamp: 2, fecha: '2026-10-24', descriptor: _vector(0.12)),
      Uint8List.fromList([4]),
    );
    final con = terminal(servidor(syncs: syncs), local: local);
    final aviso = await con.subirCola();
    expect(syncs.single['marcas'], hasLength(2));
    expect(aviso, contains('Se registró la marca'));
    expect(aviso, contains('No toca esa marca'));
    expect(con.enCola, 0);
  });

  // ── Internet malo (29 oct 2026): con lo guardado no se espera al servidor ──

  /// El servidor de siempre, salvo lo que [colgar] diga: esas rutas no contestan nunca (o hasta que [hasta] acabe).
  MockClient lento({required bool Function(String ruta) colgar, Future<void>? hasta, List<Map<String, dynamic>>? marcas}) => MockClient((r) async {
        final p = r.url.path;
        if (colgar(p)) {
          if (p.endsWith('/marcar')) marcas?.add(jsonDecode(r.body) as Map<String, dynamic>);
          await (hasta ?? Completer<void>().future);
        }
        if (p.endsWith('/asistencia/terminal/config')) return respuestaJson(_config);
        if (p.endsWith('/asistencia/terminal/descriptores')) {
          if (r.url.queryParameters.containsKey('version_check')) return respuestaJson({'version': 'v1', 'total': 2});
          return respuestaJson([_persona(1, 'Ana', 0.1), _persona(2, 'Beto', 0.3)]);
        }
        if (p.endsWith('/asistencia/terminal/estado')) {
          return respuestaJson({'estado': 'sin_registro', 'siguiente': 'entrada', 'fuera_de_horario': false, 'reloj': _config['reloj']});
        }
        return http.Response('{}', 404);
      });

  test('con el padrón guardado queda listo AL MOMENTO aunque el servidor tarde; lo nuevo del servidor llega después', () async {
    final local = AlmacenEnMemoria();
    await local.guardar('asistencia_config', jsonEncode(_config));
    await local.guardar('asistencia_padron', jsonEncode([_persona(1, 'Ana', 0.1)]));
    await local.guardar('asistencia_padron_version', 'v0');
    final servidorListo = Completer<void>();
    final t = terminal(lento(colgar: (p) => p.endsWith('/config'), hasta: servidorListo.future), local: local, cola: _ColaEnMemoria());

    final carga = t.cargar();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(t.cargando, isFalse, reason: 'con lo guardado no espera al servidor: antes, hasta minuto y medio en «Cargando»');
    expect(t.error, isNull);
    expect(t.reconocer([_vector(0.12)]).persona?.nombre, 'Ana', reason: 'reconoce con el padrón del teléfono');

    servidorListo.complete();
    await carga;
    expect(t.padron.map((p) => p.nombre), ['Ana', 'Beto'], reason: 'la versión nueva del servidor, después');
  });

  test('si «qué marca le toca» tarda, se deduce de lo guardado sin tener a la persona esperando', () async {
    TerminalAsistencia.esperaEstado = const Duration(milliseconds: 60);
    addTearDown(() => TerminalAsistencia.esperaEstado = const Duration(seconds: 6));
    final t = terminal(lento(colgar: (p) => p.endsWith('/estado')), cola: _ColaEnMemoria());
    await t.cargar();

    final reloj = Stopwatch()..start();
    final dia = await t.estadoDe(t.padron.first);
    expect(reloj.elapsed, lessThan(const Duration(seconds: 3)), reason: 'antes, hasta 30 s');
    expect(dia.sinRed, isTrue);
    expect(dia.siguiente, 'entrada');
  });

  test('la marca en vivo que no recibe respuesta va a la cola con la MISMA clave que mandó', () async {
    TerminalAsistencia.esperaMarca = const Duration(milliseconds: 60);
    addTearDown(() => TerminalAsistencia.esperaMarca = const Duration(seconds: 15));
    final enviadas = <Map<String, dynamic>>[];
    final t = terminal(lento(colgar: (p) => p.endsWith('/marcar'), marcas: enviadas));
    await t.cargar();

    final g = await t.marcar(t.reconocer([_vector(0.12)]), 'entrada', Uint8List.fromList([1, 2, 3]));
    expect(g.encolada, isTrue);
    expect(enviadas.single['clave'], isNotEmpty, reason: 'en vivo ya lleva su clave');
    final enCola = (await ColaAsistencia(carpeta: () async => carpeta).pendientes(operador: 9)).single;
    expect(enCola.clave, enviadas.single['clave'], reason: 'si el servidor sí la registró, la copia no se rechaza por repetida');
  });

  testWidgets('la pantalla: la cámara toma la foto sola, quién es, la marca que toca y el aviso', (tester) async {
    final marcas = <Map<String, dynamic>>[];
    final t = terminal(servidor(marcas: marcas), cola: _ColaEnMemoria());
    await tester.pumpWidget(MaterialApp(home: TerminalAsistenciaPantalla(estado: t)));
    await tester.pumpAndSettle();
    expect(find.text('Listo · 2 personas · tarjeta gráfica'), findsOneWidget, reason: 'dice con qué calcula');
    expect(find.text('Buscando un rostro…'), findsOneWidget, reason: 'lo que dice la cámara, sobre ella');
    expect(find.text('Voltear'), findsOneWidget);

    // El motor ve una cara quieta y toma la foto (aquí, el botón «Tomar ahora» del motor falso).
    await tester.tap(find.text('Tomar ahora'));
    await tester.pumpAndSettle();
    expect(find.text('Ana Pérez'), findsOneWidget);
    expect(find.text('✓ Reconocimiento confiable'), findsOneWidget);

    await tester.tap(find.text('Entrada'));
    await tester.pump();
    await tester.pump();
    expect(marcas.single['tipo'], 'entrada');
    expect(find.text('✅ Entrada registrada'), findsOneWidget);
    // Al rato vuelve a buscar caras para la siguiente persona.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect((t.motor as _MotorFalso).reanudado, 1);
  });
}

/// Un JPEG de 1 × 1 para la foto de la prueba.
const _jpeg = '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wgALCAABAAEBAREA/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/aAAgBAQABPxA=';
