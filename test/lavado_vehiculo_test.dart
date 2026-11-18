import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/lavado_vehiculo_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/pantallas/lavado_vehiculo.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Lavado de carro», del ⊞ (app 0.9.43, 18 nov 2026), contra lo que arman `HerramientasDiaAppController::lavadoInicio`,
// `LavadoVehiculoController` (carros, iniciar, terminar, cancelar) y `App\Vehiculos\Diario\Lavado` por las rutas del token
// (`VehiculosControlAppTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// El valor de un campo de un `multipart/form-data`.
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

/// Disco de verdad (leer las fotos para mandarlas), que no avanza con el reloj de mentira.
Future<void> esperarDisco(WidgetTester tester, bool Function() listo) async {
  for (var i = 0; i < 300 && !listo(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

String textoDe(WidgetTester tester, Finder f) => tester.widgetList<Text>(find.descendant(of: f, matching: find.byType(Text))).map((t) => t.data ?? '').join();

/// Una foto de mentira en [carpeta].
File foto(Directory carpeta, String nombre, {int bytes = 64}) => File('${carpeta.path}/$nombre.jpg')..writeAsBytesSync(List<int>.filled(bytes, 7));

const _antes = [
  'https://sistema.test/uploads/lavado_vehiculo/2031/03/v4_antes_frente.jpg',
  'https://sistema.test/uploads/lavado_vehiculo/2031/03/v4_antes_chofer.jpg',
  'https://sistema.test/uploads/lavado_vehiculo/2031/03/v4_antes_atras.jpg',
  'https://sistema.test/uploads/lavado_vehiculo/2031/03/v4_antes_copiloto.jpg',
];

Map<String, dynamic> carro(int id, String nombre, String placa, String estado, int dias, {Map<String, dynamic>? ultimo, Map<String, dynamic>? enCurso, String vence = '2031-03-10'}) => {
      'id': id,
      'nombre': nombre,
      'placa': placa,
      'detalle': 'Camioneta · Blanca',
      'estado': estado,
      'vence': vence,
      'dias': dias,
      'lavados': ultimo == null ? 0 : 3,
      'ultimo': ultimo,
      'en_curso': enCurso,
    };

Map<String, dynamic> enCurso({int id = 41, String por = 'Ana Pérez', int porId = 7, String hora = '9:10 am', String fecha = '2031-03-05'}) =>
    {'id': id, 'por': por, 'por_id': porId, 'fecha': fecha, 'hora': hora, 'momento': '$fecha 09:10:00', 'antes': _antes};

/// Los carros como los da `Lavado::vehiculos` (y el inicio, con lo de la herramienta). [enCurso3]: el NPR ya se está lavando.
/// [sinEnCurso4]: el lavado #41 del Iveco ya no está en curso (lo cancelaron); [terminado4]: quedó terminado, y es su último.
Map<String, dynamic> lavadoJson({bool cancelaTodo = false, int usuario = 35, Map<String, dynamic>? enCurso3, bool sinEnCurso4 = false, bool terminado4 = false}) => {
      'ok': true,
      'hoy': '2031-03-05',
      'cada': 10,
      'resumen': {'total': 6, 'vencidos': 2, 'toca': enCurso3 == null ? 1 : 0, 'en_curso': 1, 'pronto': 1, 'al_dia': 1},
      'vehiculos': [
        carro(1, 'Toyota Hilux', 'AB123CD', 'al_dia', 6, ultimo: {'id': 9, 'fecha': '2031-03-01', 'hace': 4, 'por': 'Juan Pérez'}),
        carro(2, 'Ford Ranger', 'XY999', 'vencido', -2, ultimo: {'id': 8, 'fecha': '2031-02-21', 'hace': 12, 'por': 'Ana Pérez'}),
        carro(3, 'Chevrolet NPR', 'NPR01', enCurso3 == null ? 'toca' : 'en_curso', 0, enCurso: enCurso3),
        if (terminado4)
          carro(4, 'Iveco Daily', 'IV777', 'al_dia', 10, vence: '2031-03-15', ultimo: {'id': 41, 'fecha': '2031-03-05', 'hace': 0, 'por': 'Jesus Ruiz'})
        else if (sinEnCurso4)
          carro(4, 'Iveco Daily', 'IV777', 'vencido', -1)
        else
          carro(4, 'Iveco Daily', 'IV777', 'en_curso', -1, enCurso: enCurso()),
        carro(5, 'Nissan Frontier', 'NF555', 'pronto', 2, ultimo: {'id': 7, 'fecha': '2031-03-04', 'hace': 1, 'por': 'Luis Gil'}),
        carro(6, 'Mitsubishi L200', 'ML200', 'vencido', -5),
      ],
      'usuario': usuario,
      'puede_cancelar_todo': cancelaTodo,
      'angulos': {'frente': 'Frente', 'chofer': 'Lado del chofer', 'atras': 'Atrás', 'copiloto': 'Lado del copiloto'},
      'conv': 80,
      'bytes': 5000000,
    };

/// El servidor: el inicio y los carros con [carros]; lo que se manda, a [enviadas]; [responder] contesta los POST.
Api apiDeLavado({
  required List<http.Request> enviadas,
  Map<String, dynamic> Function()? carros,
  http.Response Function(http.Request r)? responder,
  Map<String, dynamic>? inicio,
}) =>
    Api(cliente: MockClient((r) async {
      if (r.method == 'POST') {
        enviadas.add(r);
        return responder?.call(r) ?? respuestaJson({'ok': true, 'msg': 'Listo.'});
      }
      if (r.url.path.endsWith('/lavado-vehiculo/carros')) return respuestaJson((carros ?? lavadoJson)());
      return respuestaJson(inicio ?? lavadoJson());
    }));

void main() {
  test('las dos herramientas del control son nativas y se pueden poner en un grupo', () {
    expect(herramientasNativas, containsAll(['lavado_vehiculo', 'salida_vehiculo']));
    expect(herramientasDeGrupo.map((h) => h.$1), containsAll(['lavado_vehiculo', 'salida_vehiculo']));
    expect(nombreDeHerramienta('lavado_vehiculo'), '🧽 Lavado de carro');
    expect(nombreDeHerramienta('salida_vehiculo'), '🚗 Marcar salida');
  });

  group('el estado', () {
    late Directory carpeta;
    setUp(() => carpeta = Directory.systemTemp.createTempSync('lavado_'));
    tearDown(() => carpeta.deleteSync(recursive: true));

    test('lee el inicio y ordena como la web: lavándose, vencidos, hoy, pronto y al día; busca sin acentos', () {
      final e = LavadoVehiculoEstado(Api())..leer(lavadoJson());
      expect(e.lista().map((v) => v.id).toList(), [4, 6, 2, 3, 5, 1]);
      expect((e.resumen.vencidos, e.resumen.toca, e.resumen.enCurso), (2, 1, 1));
      expect((e.hoy, e.cada, e.usuario, e.bytes), ('2031-03-05', 10, 35, 5000000));
      expect(e.angulos.map((a) => a.clave).toList(), ['frente', 'chofer', 'atras', 'copiloto']);
      expect(e.lista('chevrólet').map((v) => v.id), [3]);
      expect(e.lista('nf5').map((v) => v.id), [5]);
      final iveco = e.vehiculos.firstWhere((v) => v.id == 4);
      expect((iveco.enCurso?.id, iveco.enCurso?.porId, iveco.enCurso?.antes.length), (41, 7, 4));
      expect(e.recienLavado(e.vehiculos.firstWhere((v) => v.id == 5)), isTrue, reason: 'se lavó ayer');
      expect(e.recienLavado(e.vehiculos.firstWhere((v) => v.id == 1)), isFalse);
    });

    test('empezar: sin las 4 no manda nada; con ellas, las 4 de antes, el carro y el chat, y pasa a «Lavando»', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(enCurso3: enCurso(id: 77, por: 'Jesus Ruiz', porId: 35, hora: '9:44 am')),
        responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado de Chevrolet NPR empezado.', 'id': 77}),
      );
      final e = LavadoVehiculoEstado(api, conv: 80)..leer(lavadoJson());
      expect(e.elegir(e.vehiculos.firstWhere((v) => v.id == 3)), isFalse);
      expect(e.fase, FaseLavado.antes);
      expect(await e.empezar(), 'Falta la foto: frente.');
      expect(e.falta, 'frente');
      expect(enviadas, isEmpty);

      for (final a in e.angulos) {
        expect(e.ponerFoto(a.clave, foto(carpeta, a.clave)), isNull);
      }
      expect((e.falta, e.listas), ('', true));
      expect(await e.empezar(), isNull);
      final envio = enviadas.single;
      expect(envio.url.path, endsWith('/api/chat/v1/lavado-vehiculo/iniciar'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      for (final k in ['frente', 'chofer', 'atras', 'copiloto']) {
        expect(cuerpo, contains('name="antes[$k]"; filename="$k.jpg"'));
      }
      expect((campo(cuerpo, 'vehiculo_id'), campo(cuerpo, 'conv')), ('3', '80'));
      expect(e.fase, FaseLavado.lavando);
      expect(e.carro?.enCurso?.id, 77, reason: 'lo dice la lista al día');
      expect(e.puedeCancelar, isTrue, reason: 'lo empezó él');
      expect(e.fotos, isEmpty, reason: 'lo enviado ya no se guarda');
      expect(e.avisoParaElChat, isNull, reason: 'empezar no deja nada en el chat');
    });

    test('el 422 con la vista que falla la vuelve a pedir: sale de las tomadas y queda en rojo', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        responder: (r) => respuestaJson({'ok': false, 'msg': 'La foto de antes (atrás) no se pudo leer: tómala otra vez.', 'angulo': 'atras'}, 422),
      );
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 3));
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      expect(await e.empezar(), 'La foto de antes (atrás) no se pudo leer: tómala otra vez.');
      expect(e.fase, FaseLavado.antes);
      expect(e.falta, 'atras');
      expect(e.fotos.keys, unorderedEquals(['frente', 'chofer', 'copiloto']));
      expect(e.siguienteVista, 'atras');
      e.ponerFoto('atras', foto(carpeta, 'atras2'));
      expect((e.falta, e.listas), ('', true));
    });

    test('si otro lo empezó en medio (422 sin vista), la lista al día abre su lavado', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(enCurso3: enCurso(id: 90, por: 'Luis Gil', porId: 9)),
        responder: (r) => respuestaJson({'ok': false, 'msg': 'Chevrolet NPR ya se está lavando: alguien lo empezó hace un momento.'}, 422),
      );
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 3));
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      expect(await e.empezar(), 'Chevrolet NPR ya se está lavando: alguien lo empezó hace un momento.');
      expect(e.fase, FaseLavado.lavando);
      expect((e.carro?.enCurso?.id, e.carro?.enCurso?.por), (90, 'Luis Gil'));
      expect(e.fotos, isEmpty, reason: 'las de antes de este teléfono ya no sirven: no se vuelven a ofrecer');
      expect(e.haySinEnviar, isFalse);
    });

    // La clave del envío, como la web (`ClaveDeEnvio` del servidor): la misma en los reintentos; se olvida al guardar bien y
    // al elegir un carro.
    test('empezar manda su cliente_uuid: la misma en el reintento, otra al volver a elegir el carro y otra en el envío siguiente', () async {
      final enviadas = <http.Request>[];
      final respuestas = [
        respuestaJson({'ok': false, 'msg': 'La foto de antes (atrás) pasa de 5 MB.', 'angulo': 'atras'}, 422),
        respuestaJson({'ok': false, 'msg': 'La foto de antes (atrás) pasa de 5 MB.', 'angulo': 'atras'}, 422),
        respuestaJson({'ok': true, 'msg': 'Lavado de Chevrolet NPR empezado.', 'id': 77}),
        respuestaJson({'ok': true, 'msg': 'Lavado de Mitsubishi L200 empezado.', 'id': 78}),
      ];
      final api = apiDeLavado(enviadas: enviadas, responder: (r) => respuestas.removeAt(0));
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      final npr = e.vehiculos.firstWhere((v) => v.id == 3);
      e.elegir(npr);
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      expect(await e.empezar(), 'La foto de antes (atrás) pasa de 5 MB.');
      e.ponerFoto('atras', foto(carpeta, 'atras2'));
      expect(await e.empezar(), 'La foto de antes (atrás) pasa de 5 MB.', reason: 'el reintento');

      e.atras();
      expect(e.elegir(npr), isTrue, reason: 'sus fotos siguen, pero es otro envío');
      e.ponerFoto('atras', foto(carpeta, 'atras3'));
      expect(await e.empezar(), isNull);

      e.atras();
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 6));
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, 'l200_${a.clave}'));
      }
      expect(await e.empezar(), isNull);
      final claves = [for (final r in enviadas) campo(utf8.decode(r.bodyBytes, allowMalformed: true), 'cliente_uuid')];
      expect(claves, hasLength(4));
      // La del servidor: de 8 a 64 de [A-Za-z0-9_-] (`ClaveDeEnvio::limpia`).
      for (final c in claves) {
        expect(c, matches(RegExp(r'^[A-Za-z0-9_-]{8,64}$')));
      }
      expect(claves[1], claves[0], reason: 'el reintento del mismo envío lleva la misma');
      expect(claves[2], isNot(claves[0]), reason: 'elegir el carro otra vez se la olvida, como la web');
      expect(claves[3], isNot(claves[2]), reason: 'guardó bien: el envío siguiente lleva otra');
    });

    test('un reintento que el servidor reconoce (`repetido`) es un envío bueno, como el primero', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(terminado4: true),
        responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado de Iveco Daily terminado.', 'id': 41, 'proximo': '2031-03-15', 'repetido': true}),
      );
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 4));
      e.irADespues();
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, 'd_${a.clave}'));
      }
      expect(await e.terminar(), isNull);
      expect((e.fase, e.hecho?.proximo, e.avisoParaElChat), (FaseLavado.listo, '2031-03-15', 'Lavado de Iveco Daily terminado.'));
    });

    test('una foto que Android borró antes de enviar: esa vista en rojo para repetirla, y no se manda nada', () async {
      final enviadas = <http.Request>[];
      final e = LavadoVehiculoEstado(apiDeLavado(enviadas: enviadas))..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 3));
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      e.fotos['atras']!.deleteSync();
      expect(await e.empezar(), 'La foto de «Atrás» ya no está en el teléfono: tómala otra vez.');
      expect(e.falta, 'atras');
      expect(e.fotos.containsKey('atras'), isFalse, reason: 'sin la miniatura de algo que ya no existe');
      expect(e.siguienteVista, 'atras');
      expect(enviadas, isEmpty);
    });

    test('sin red no se pierde nada: las fotos siguen ahí', () async {
      final api = Api(cliente: MockClient((r) async => throw const SocketException('sin red')));
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 3));
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      expect(await e.empezar(), 'Sin conexión: no se guardó. Tus fotos siguen aquí; vuelve a intentarlo.');
      expect((e.fase, e.cuantas, e.enviando), (FaseLavado.antes, 4, false));
    });

    test('terminar manda las 4 de después y la observación; el «Listo» trae el próximo y el aviso del chat', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(sinEnCurso4: true),
        responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado de Iveco Daily terminado.', 'id': 41, 'proximo': '2031-03-15'}),
      );
      final e = LavadoVehiculoEstado(api, conv: 80)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 4));
      expect(e.fase, FaseLavado.lavando);
      expect(e.puedeCancelar, isFalse, reason: 'lo empezó otra persona y no ve el panel');
      expect(e.irADespues(), isFalse);
      expect(e.fase, FaseLavado.despues);
      expect(e.guias, {'frente': _antes[0], 'chofer': _antes[1], 'atras': _antes[2], 'copiloto': _antes[3]}, reason: 'la de antes de cada vista');
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, 'd_${a.clave}'));
      }
      e.observacion = '  Tiene un rayón en la puerta  ';
      expect(await e.terminar(), isNull);
      final envio = enviadas.single;
      expect(envio.url.path, endsWith('/api/chat/v1/lavado-vehiculo/41/terminar'));
      final cuerpo = utf8.decode(envio.bodyBytes, allowMalformed: true);
      for (final k in ['frente', 'chofer', 'atras', 'copiloto']) {
        expect(cuerpo, contains('name="despues[$k]"; filename="$k.jpg"'));
      }
      expect(campo(cuerpo, 'observacion'), 'Tiene un rayón en la puerta');
      expect(campo(cuerpo, 'conv'), '80');
      expect(e.fase, FaseLavado.listo);
      expect((e.hecho?.id, e.hecho?.nombre, e.hecho?.proximo), (41, 'Iveco Daily', '2031-03-15'));
      expect(e.avisoParaElChat, 'Lavado de Iveco Daily terminado.');
    });

    test('si el lavado ya lo terminó otra persona, vuelve a los carros y suelta sus fotos', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(sinEnCurso4: true),
        responder: (r) => respuestaJson({'ok': false, 'msg': 'Ese lavado ya lo terminó otra persona.'}, 422),
      );
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 4));
      e.irADespues();
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, 'd_${a.clave}'));
      }
      expect(await e.terminar(), 'Ese lavado ya lo terminó otra persona.');
      expect(e.fase, FaseLavado.carros);
      expect(e.avisoParaElChat, isNull);
      expect(e.haySinEnviar, isFalse, reason: 'las de después de un lavado que ya no está, fuera');
    });

    test('la respuesta perdida al terminar: el reintento ve que quedó y lo trata como terminado, con la misma clave', () async {
      final enviadas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviadas.add(r);
          // El primero lo guardó el servidor, pero la respuesta no llegó; el reintento ya lo encuentra terminado.
          if (enviadas.length == 1) throw const SocketException('se cortó');
          return respuestaJson({'ok': false, 'msg': 'Ese lavado ya se terminó.'}, 422);
        }
        if (r.url.path.endsWith('/lavado-vehiculo/carros')) return respuestaJson(lavadoJson(terminado4: true));
        return respuestaJson(lavadoJson());
      }));
      final e = LavadoVehiculoEstado(api, conv: 80)..leer(lavadoJson());
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 4));
      e.irADespues();
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, 'd_${a.clave}'));
      }
      expect(await e.terminar(), 'Sin conexión: no se guardó. Tus fotos siguen aquí; vuelve a intentarlo.');
      expect(e.fase, FaseLavado.despues);
      expect(await e.terminar(), isNull, reason: 'no es un error: el lavado quedó');
      expect(e.fase, FaseLavado.listo);
      expect((e.hecho?.id, e.hecho?.nombre, e.hecho?.proximo), (41, 'Iveco Daily', '2031-03-15'));
      expect(e.avisoParaElChat, 'Lavado de Iveco Daily terminado.', reason: 'el chat recibe su aviso');
      expect(e.haySinEnviar, isFalse);
      final claves = [for (final r in enviadas) campo(utf8.decode(r.bodyBytes, allowMalformed: true), 'cliente_uuid')];
      expect(claves, hasLength(2));
      expect(claves[0], isNotEmpty);
      expect(claves[1], claves[0], reason: 'el reintento lleva la clave del mismo envío');
    });

    test('cancelar: lo puede quien lo empezó o quien ve el panel; cancelado, a los carros', () async {
      final enviadas = <http.Request>[];
      final api = apiDeLavado(
        enviadas: enviadas,
        carros: () => lavadoJson(sinEnCurso4: true),
        responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado cancelado.'}),
      );
      final ajeno = LavadoVehiculoEstado(api)..leer(lavadoJson());
      ajeno.elegir(ajeno.vehiculos.firstWhere((v) => v.id == 4));
      expect(ajeno.puedeCancelar, isFalse);
      final suyo = LavadoVehiculoEstado(api)..leer(lavadoJson(usuario: 7));
      suyo.elegir(suyo.vehiculos.firstWhere((v) => v.id == 4));
      expect(suyo.puedeCancelar, isTrue);

      final panel = LavadoVehiculoEstado(api)..leer(lavadoJson(cancelaTodo: true));
      panel.elegir(panel.vehiculos.firstWhere((v) => v.id == 4));
      expect(panel.puedeCancelar, isTrue);
      final r = await panel.cancelar();
      expect((r.ok, r.msg), (true, 'Lavado cancelado.'));
      expect(enviadas.single.url.path, endsWith('/api/chat/v1/lavado-vehiculo/41/cancelar'));
      expect(panel.fase, FaseLavado.carros);
      expect(panel.vehiculos.firstWhere((v) => v.id == 4).enCurso, isNull, reason: 'la lista, al día');
    });

    test('cancelado sin la lista al día, el carro deja de verse «Lavándose»', () async {
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Lavado cancelado.'});
        if (r.url.path.endsWith('/lavado-vehiculo/carros')) throw const SocketException('sin red');
        return respuestaJson(lavadoJson());
      }));
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson(cancelaTodo: true));
      final iveco = e.vehiculos.firstWhere((v) => v.id == 4);
      e.elegir(iveco);
      final r = await e.cancelar();
      expect(r.ok, isTrue);
      expect(e.fase, FaseLavado.carros);
      expect(iveco.enCurso, isNull);
      expect(iveco.estado, 'vencido', reason: 'por sus días (-1), como lo diría el servidor');
      expect((e.resumen.enCurso, e.resumen.vencidos), (0, 3));
      expect(e.lista().first.id, isNot(4), reason: 'ya no va de primero como «Lavándose»');
      expect([estadoSegunDias(-3), estadoSegunDias(0), estadoSegunDias(2), estadoSegunDias(3)], ['vencido', 'toca', 'pronto', 'al_dia']);
    });

    test('sin la lista al día después de empezar, el carro se ve «Lavándose» igual, y el resumen con él', () async {
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Lavado de Chevrolet NPR empezado.', 'id': 77});
        if (r.url.path.endsWith('/lavado-vehiculo/carros')) throw const SocketException('sin red');
        return respuestaJson(lavadoJson());
      }));
      final e = LavadoVehiculoEstado(api)..leer(lavadoJson());
      final npr = e.vehiculos.firstWhere((v) => v.id == 3);
      e.elegir(npr);
      for (final a in e.angulos) {
        e.ponerFoto(a.clave, foto(carpeta, a.clave));
      }
      expect(await e.empezar(), isNull);
      expect(e.fase, FaseLavado.lavando);
      expect((npr.estado, npr.enCurso?.id, npr.enCurso?.porId), ('en_curso', 77, 35));
      expect((e.resumen.enCurso, e.resumen.toca), (2, 0));
    });

    test('una foto que pasa del tope del servidor no se acepta', () {
      final e = LavadoVehiculoEstado(Api())..leer({...lavadoJson(), 'bytes': 1000000});
      e.elegir(e.vehiculos.firstWhere((v) => v.id == 3));
      expect(e.ponerFoto('frente', foto(carpeta, 'grande', bytes: 1000001)), 'La foto de «Frente» pasa de 1 MB: tómala otra vez.');
      expect(e.fotos, isEmpty);
    });

    test('lo tomado se queda por carro al ir atrás, y se ofrece seguir', () {
      final e = LavadoVehiculoEstado(Api())..leer(lavadoJson());
      final npr = e.vehiculos.firstWhere((v) => v.id == 3);
      e.elegir(npr);
      e.ponerFoto('frente', foto(carpeta, 'frente'));
      expect(e.atras(), isTrue);
      expect(e.fase, FaseLavado.carros);
      expect(e.atras(), isFalse, reason: 'desde los carros se sale');
      expect(e.elegir(e.vehiculos.firstWhere((v) => v.id == 2)), isFalse, reason: 'otro carro, sin fotos');
      e.atras();
      expect(e.elegir(npr), isTrue, reason: 'seguimos donde ibas');
      expect(e.fotos.keys, ['frente']);
    });

    test('sin la tabla en el servidor (404) lo dice con su texto y no hay que reintentar', () async {
      final e = LavadoVehiculoEstado(Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'El lavado de carros todavía no está instalado.'}, 404))));
      await e.abrir();
      expect(e.error, 'El lavado de carros todavía no está instalado.');
      expect(e.errorFijo, isTrue);
    });
  });

  group('la pantalla', () {
    late Directory carpeta;
    late int camaras;

    setUp(() {
      carpeta = Directory.systemTemp.createTempSync('lavado_pantalla_');
      camaras = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        expect((lado, calidad), (1600, 82), reason: 'lo que achica la web');
        camaras++;
        return XFile(foto(carpeta, 'tomada$camaras').path);
      };
    });
    tearDown(() {
      camaraDePrueba = null;
      try {
        carpeta.deleteSync(recursive: true);
      } on FileSystemException {
        // Aún en uso: es la carpeta temporal del sistema.
      }
    });

    /// Abre la herramienta desde un botón, para ver con qué vuelve al chat. [alto]: un teléfono muy alto, para que quepan
    /// los 6 carros (la letra de las pruebas es más ancha que Inter y las filas salen más altas que en un teléfono).
    Future<List<String?>> abrir(WidgetTester tester, LavadoVehiculoEstado e, {bool alto = false}) async {
      telefono(tester);
      if (alto) tester.view.physicalSize = const Size(1080, 5400);
      final vueltas = <String?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => vueltas.add(await Navigator.of(c).push<String>(MaterialPageRoute(builder: (_) => LavadoVehiculoPantalla(estado: e)))),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return vueltas;
    }

    testWidgets('la lista: lo urgente arriba y cada carro dice lo suyo', (tester) async {
      final e = LavadoVehiculoEstado(apiDeLavado(enviadas: []), conv: 80);
      await abrir(tester, e, alto: true);
      expect(find.text('¿Qué carro vas a lavar?'), findsOneWidget);
      expect(find.text('3 carros toca lavarlos ya · 1 lavándose'), findsOneWidget);
      expect(find.text('Cada carro, cada 10 días'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_4'))), 'Lavándose · lo empezó Ana 9:10 am');
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_6'))), 'Vencido hace 5 días');
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_2'))), 'Vencido hace 2 días');
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_3'))), 'Le toca hoy');
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_5'))), 'Le toca en 2 días');
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_1'))), 'Al día · le toca en 6 días');
      expect(find.text('Último: 1 mar · Juan'), findsOneWidget);
      expect(find.text('Sin lavados todavía'), findsNWidgets(3));
      final alturas = [for (final id in [4, 6, 2, 3, 5]) tester.getTopLeft(find.byKey(ValueKey('lv_carro_$id'))).dy];
      expect(alturas, orderedEquals([...alturas]..sort()), reason: 'lavándose, vencidos (el más viejo primero), hoy y pronto');
    });

    testWidgets('uno lavado ayer pregunta antes de lavarlo otra vez', (tester) async {
      final e = LavadoVehiculoEstado(apiDeLavado(enviadas: []));
      await abrir(tester, e, alto: true);
      await tester.tap(find.byKey(const ValueKey('lv_carro_5')));
      await tester.pumpAndSettle();
      expect(find.text('¿Lavarlo otra vez?'), findsOneWidget);
      expect(find.text('Nissan Frontier se lavó hace 1 día.'), findsOneWidget);
      await tester.tap(find.text('No'));
      await tester.pumpAndSettle();
      expect(e.fase, FaseLavado.carros);
    });

    testWidgets('las 4 seguidas con la cámara de la app, «Empezar el lavado» y queda «Lavando»', (tester) async {
      final enviadas = <http.Request>[];
      final e = LavadoVehiculoEstado(
        apiDeLavado(
          enviadas: enviadas,
          carros: () => lavadoJson(enCurso3: enCurso(id: 77, por: 'Jesus Ruiz', porId: 35, hora: '9:44 am')),
          responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado de Chevrolet NPR empezado.', 'id': 77}),
        ),
        conv: 80,
      );
      await abrir(tester, e, alto: true);
      await tester.tap(find.byKey(const ValueKey('lv_carro_3')));
      await tester.pumpAndSettle();
      expect(find.text('Antes de mojarlo: las 4 fotos'), findsOneWidget);
      expect(find.text('Chevrolet NPR · NPR01'), findsOneWidget);
      expect(find.text('Tomar las 4 fotos'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('lv_atras'))), 'Atrás3 de 4');

      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await tester.pumpAndSettle();
      expect(camaras, 4, reason: 'las 4 seguidas, sin salir de la cámara');
      expect(find.text('Empezar el lavado'), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsNWidgets(4), reason: 'las 4 tomadas, cada una para repetirla');

      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await esperarDisco(tester, () => e.fase == FaseLavado.lavando);
      await tester.pumpAndSettle();
      expect(enviadas.single.url.path, endsWith('/lavado-vehiculo/iniciar'));
      expect(find.text('Lavando el Chevrolet NPR'), findsOneWidget);
      expect(find.text('Lo empezaste a las 9:44 am. Cuando quede limpio, toma las 4 fotos de después.'), findsOneWidget);
      expect(find.byKey(const ValueKey('lv_cancelar')), findsOneWidget, reason: 'lo empezó él');
      expect(find.byKey(const ValueKey('lv_antes_0')), findsOneWidget, reason: 'las de antes, para verlas');
      expect(tester.takeException(), isNull);
    });

    testWidgets('el 422 con la vista que falla la deja en rojo y el botón vuelve a abrir la cámara solo en ella', (tester) async {
      final enviadas = <http.Request>[];
      final e = LavadoVehiculoEstado(apiDeLavado(
        enviadas: enviadas,
        responder: (r) => respuestaJson({'ok': false, 'msg': 'La foto de antes (atrás) pasa de 5 MB.', 'angulo': 'atras'}, 422),
      ));
      await abrir(tester, e, alto: true);
      await tester.tap(find.byKey(const ValueKey('lv_carro_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await esperarDisco(tester, () => enviadas.isNotEmpty && !e.enviando);
      await tester.pumpAndSettle();
      expect(find.text('La foto de antes (atrás) pasa de 5 MB.'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('lv_atras'))), 'AtrásFalta esta foto');
      expect(find.text('Seguir: atrás'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await tester.pumpAndSettle();
      expect(camaras, 5, reason: 'solo la que falta');
      expect(find.text('Empezar el lavado'), findsOneWidget);
    });

    testWidgets('de un lavado en curso: las de después con la de antes detrás, la observación y el «Listo» con el próximo', (tester) async {
      final enviadas = <http.Request>[];
      final e = LavadoVehiculoEstado(
        apiDeLavado(
          enviadas: enviadas,
          carros: () => lavadoJson(sinEnCurso4: true),
          responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado de Iveco Daily terminado.', 'id': 41, 'proximo': '2031-03-15'}),
        ),
        conv: 80,
      );
      final vueltas = await abrir(tester, e);
      await tester.tap(find.byKey(const ValueKey('lv_carro_4')));
      await tester.pumpAndSettle();
      expect(find.text('Lavando el Iveco Daily'), findsOneWidget);
      expect(find.text('Lo empezó Ana Pérez a las 9:10 am. Cuando quede limpio, toma las 4 fotos de después.'), findsOneWidget);
      expect(find.byKey(const ValueKey('lv_cancelar')), findsNothing, reason: 'no lo empezó él ni ve el panel');

      await tester.tap(find.byKey(const ValueKey('lv_despues')));
      await tester.pumpAndSettle();
      expect(find.text('Ya está limpio: las 4 de después'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('lv_frente'))), 'Frente1 de 4 · como en la de antes');

      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await tester.pumpAndSettle();
      expect(camaras, 4);
      expect(find.text('Antes'), findsNWidgets(4), reason: 'la de antes, en la esquina de cada una');
      await tester.enterText(find.byKey(const ValueKey('lv_observacion')), 'Rayón en la puerta');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('lv_seguir')));
      await esperarDisco(tester, () => e.fase == FaseLavado.listo);
      await tester.pumpAndSettle();
      final cuerpo = utf8.decode(enviadas.single.bodyBytes, allowMalformed: true);
      expect(enviadas.single.url.path, endsWith('/lavado-vehiculo/41/terminar'));
      expect(campo(cuerpo, 'observacion'), 'Rayón en la puerta');
      expect(cuerpo, contains('name="despues[copiloto]"'));

      expect(find.text('Iveco Daily quedó lavado'), findsOneWidget);
      expect(find.text('El próximo lavado'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('lv_proximo'))).data, 'Sábado 15 mar');
      await tester.tap(find.byKey(const ValueKey('lv_listo')));
      await tester.pumpAndSettle();
      expect(vueltas, ['Lavado de Iveco Daily terminado.'], reason: 'el aviso para el chat');
    });

    testWidgets('«Cancelar este lavado» pide confirmarlo, lo cancela y vuelve a los carros', (tester) async {
      final enviadas = <http.Request>[];
      final e = LavadoVehiculoEstado(apiDeLavado(
        enviadas: enviadas,
        inicio: lavadoJson(cancelaTodo: true),
        carros: () => lavadoJson(cancelaTodo: true, sinEnCurso4: true),
        responder: (r) => respuestaJson({'ok': true, 'msg': 'Lavado cancelado.'}),
      ));
      final vueltas = await abrir(tester, e);
      await tester.tap(find.byKey(const ValueKey('lv_carro_4')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_cancelar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Cancelar el lavado?'), findsOneWidget);
      expect(find.text('Se borran las 4 fotos de antes del Iveco Daily.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lv_confirmar')));
      await tester.pumpAndSettle();
      expect(enviadas.single.url.path, endsWith('/lavado-vehiculo/41/cancelar'));
      expect(e.fase, FaseLavado.carros);
      expect(find.text('Lavado cancelado.'), findsOneWidget);
      expect(textoDe(tester, find.byKey(const ValueKey('lv_chip_4'))), 'Vencido hace 1 día');

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(vueltas, [null], reason: 'no se terminó ningún lavado: nada que avisar al chat');
    });

    testWidgets('sin la tabla en el servidor lo dice con su texto, sin «Reintentar»', (tester) async {
      final e = LavadoVehiculoEstado(Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'El lavado de carros todavía no está instalado.'}, 404))));
      await abrir(tester, e);
      expect(find.text('El lavado de carros todavía no está instalado.'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('con fotos sin enviar, salir pregunta antes («Seguir aquí» se queda, «Salir» cierra); sin ellas, no', (tester) async {
      final e = LavadoVehiculoEstado(apiDeLavado(enviadas: []));
      final vueltas = await abrir(tester, e, alto: true);
      await tester.tap(find.byKey(const ValueKey('lv_carro_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_frente')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué carro vas a lavar?'), findsOneWidget, reason: 'atrás desde las fotos vuelve a la lista, sin preguntar');

      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin enviar?'), findsOneWidget);
      await tester.tap(find.text('Seguir aquí'));
      await tester.pumpAndSettle();
      expect(vueltas, isEmpty, reason: 'sigue abierta');
      expect(find.text('¿Qué carro vas a lavar?'), findsOneWidget);

      // El «atrás» del teléfono, igual.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin enviar?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lv_confirmar')));
      await tester.pumpAndSettle();
      expect(vueltas, [null]);

      // Sin nada pendiente, cierra al primer toque.
      final otra = LavadoVehiculoEstado(apiDeLavado(enviadas: []));
      final vueltasOtra = await abrir(tester, otra, alto: true);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir sin enviar?'), findsNothing);
      expect(vueltasOtra, [null]);
    });

    // El `builder` de la ruta crea el estado y vuelve a correr cuando Apariencia reconstruye la app (el modo noche
    // automático al atardecer): la pantalla tiene que seguir con el suyo, no con uno nuevo sin abrir.
    testWidgets('cambiar la apariencia con la herramienta abierta no la vacía: sigue con su carro, su foto y su lista', (tester) async {
      telefono(tester);
      tester.view.physicalSize = const Size(1080, 5400);
      addTearDown(Apariencia.instancia.reiniciar);
      final inicios = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/lavado-vehiculo/inicio')) inicios.add(r);
        return respuestaJson(lavadoJson());
      }));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => abrirLavadoVehiculo(c, api: api, conv: 80), child: const Text('abrir')))),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_carro_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lv_frente')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.refresh_rounded), findsNWidgets(4), reason: 'la serie llenó las 4');

      Apariencia.instancia.ponerModo('nocturno');
      await tester.pumpAndSettle();
      expect(find.text('Antes de mojarlo: las 4 fotos'), findsOneWidget, reason: 'sigue en el mismo paso');
      expect(find.byIcon(Icons.refresh_rounded), findsNWidgets(4), reason: 'con lo tomado');
      expect(find.text('Empezar el lavado'), findsOneWidget);
      expect(inicios, hasLength(1), reason: 'no volvió a abrir');

      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('No hay vehículos activos'), findsNothing);
      expect(find.byKey(const ValueKey('lv_carro_3')), findsOneWidget, reason: 'la lista que ya tenía');
    });
  });
}
