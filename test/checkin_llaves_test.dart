import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/checkin_llaves_estado.dart';
import 'package:chat_ghm/estado/checkin_llaves_panel_estado.dart';
import 'package:chat_ghm/estado/juego_llaves_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/checkin_llaves.dart';
import 'package:chat_ghm/pantallas/checkin_llaves_panel.dart';
import 'package:chat_ghm/pantallas/juego_llaves.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'apoyo.dart';

// «Checkin de llaves» (app 0.9.35, 11 nov 2026), contra el contrato del servidor (`checkin-llaves/*` y
// `mi-panel/checkin-llaves/*`): la herramienta puerta por puerta, el registro del juego, Mi panel y las dos fichas.

/// Una foto de verdad (un PNG de 1×1): la pantalla la pinta y el envío la lee del disco.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

Map<String, dynamic> juegoFila(int id, String ubicacion, {Map<String, dynamic>? ultima, String estado = 'activo', int puertas = 2}) => {
      'id': id,
      'codigo': 'LLV-${'$id'.padLeft(5, '0')}',
      'ubicacion': ubicacion,
      'direccion': 'Av. Bolívar, local 4, frente a la plaza',
      'llaves': 4,
      'puertas': puertas,
      'foto': null,
      'estado': estado,
      'estado_texto': estado == 'activo' ? 'Activo' : 'Desincorporado',
      'ultima': ultima,
    };

Map<String, dynamic> ultimaJson() => {
      'id': 11,
      'codigo': 'CLL-00011',
      'fecha': '09/11/2026',
      'hace': 'hace 2 días',
      'resultado': 'bueno',
      'resultado_texto': 'Bueno',
      'color': '#15803d',
      'proceso': 'terminada',
      'proceso_texto': 'Terminada',
    };

Map<String, dynamic> puertaJson(int id, int orden, String nombre) => {
      'id': id,
      'orden': orden,
      'nombre': nombre,
      'foto_puerta': 'uploads/checkin_llaves/llv_7_p${id}_puerta.jpg',
      'foto_llave': 'uploads/checkin_llaves/llv_7_p${id}_llave.jpg',
    };

/// El JuegoDetalle del 7: dos puertas (`puertas` es cuántas; la lista va en `puertas_detalle`).
Map<String, dynamic> juegoDetalle({List<Map<String, dynamic>>? puertas, List<Map<String, dynamic>> revisiones = const [], String estado = 'activo'}) {
  final lista = puertas ?? [puertaJson(31, 1, 'Santamaría principal'), puertaJson(32, 2, 'Reja')];
  return {
    ...juegoFila(7, 'Tienda Maturín Centro', estado: estado, puertas: lista.length),
    'foto': 'uploads/checkin_llaves/llv_7_juego.jpg',
    'nota': 'La llave de la reja tiene una cinta roja',
    'puertas_detalle': lista,
    'revisiones': revisiones,
    'creado_por': 'Jesús Ruiz',
    'creado': '11/11/2026',
    'editable': estado == 'activo',
    'puede_desincorporar': estado == 'activo',
    'puede_revisar': estado == 'activo',
  };
}

Map<String, dynamic> inicioJson({List<Map<String, dynamic>>? juegos, bool gestiona = true}) => {
      'ok': true,
      'puede_hacer': true,
      'puede_gestionar': gestiona,
      'juegos': juegos ?? [juegoFila(7, 'Tienda Maturín Centro', ultima: ultimaJson()), juegoFila(8, 'Depósito El Tigre')],
      'conv': 40,
    };

Map<String, dynamic> checkinGuardado() => {
      'success': true,
      'ok': true,
      'id': 12,
      'codigo': 'CLL-00012',
      'resultado': 'regular',
      'resultado_texto': 'Regular',
      'color': '#b45309',
      'msg': 'Checkin CLL-00012 guardado.',
    };

Map<String, dynamic> juegoGuardado() => {'success': true, 'ok': true, 'id': 7, 'codigo': 'LLV-00007', 'msg': 'Juego LLV-00007 registrado.', 'juego': juegoDetalle()};

/// La API de la herramienta y del registro. Anota cada petición (`MÉTODO ruta`) y el cuerpo de los POST.
Api apiDeLlaves({List<String>? rutas, List<String>? cuerpos, List<Map<String, dynamic>>? juegos, bool gestiona = true}) => Api(cliente: MockClient((r) async {
      final p = r.url.path;
      final cuerpo = r.method == 'POST' ? utf8.decode(r.bodyBytes, allowMalformed: true) : '';
      rutas?.add('${r.method} $p${r.url.query.isEmpty ? '' : '?${r.url.query}'}');
      if (r.method == 'POST') cuerpos?.add(cuerpo);
      if (p.endsWith('/checkin-llaves/inicio')) return respuestaJson(inicioJson(juegos: juegos, gestiona: gestiona));
      if (p.endsWith('/checkin-llaves/juego/7')) return respuestaJson({'ok': true, 'juego': juegoDetalle()});
      if (p.contains('/checkin-llaves/juego/')) return respuestaJson({'ok': false, 'msg': 'Ese juego no existe.'}, 404);
      if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': RegExp('filename=').allMatches(cuerpo).length});
      if (p.contains('/checkin-llaves/juegos')) return respuestaJson(juegoGuardado());
      return respuestaJson(checkinGuardado());
    }));

/// El valor de un campo de un `multipart/form-data` (con o sin las cabeceras de texto UTF-8 que pone `http`).
String? campo(String cuerpo, String nombre) {
  final m = RegExp('name="${RegExp.escape(nombre)}"(?:\\r\\n[^\\r\\n]+)*\\r\\n\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(cuerpo);
  return m?.group(1);
}

/// El checkin de un juego ya abierto, sin pedirlo al servidor.
CheckinLlavesEstado conJuego(Api api, {Map<String, dynamic>? juego, int conv = 0, AlmacenLocal? local, int miId = 0}) {
  final j = juego ?? juegoDetalle();
  return CheckinLlavesEstado(api, conv: conv, local: local, miId: miId)
    ..juego = j
    ..puertas = puertasDelJuego(j)
    ..fase = FaseLlaves.revisar;
}

Future<void> pintar(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

/// Abre [pantalla] encima de otra, para recoger lo que devuelve al cerrarse.
Future<ValueNotifier<Object?>> abrirEncima(WidgetTester tester, Widget pantalla) async {
  final resultado = ValueNotifier<Object?>(null);
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async => resultado.value = await Navigator.of(context).push<Object>(MaterialPageRoute<Object>(builder: (_) => pantalla)),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return resultado;
}

/// Deja correr la E/S de verdad (leer las fotos para subirlas) hasta que se cumpla [hasta].
Future<void> darVueltas(WidgetTester tester, bool Function() hasta, {int maximo = 150}) async {
  for (var i = 0; i < maximo && !hasta(); i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump();
  }
}

/// Toca algo por su clave, trayéndolo a la vista si hace falta (también lo que la lista tiene construido fuera de ella).
Future<void> tocar(WidgetTester tester, String clave) async {
  final construido = find.byKey(ValueKey(clave), skipOffstage: false);
  if (construido.evaluate().isEmpty) {
    await tester.scrollUntilVisible(find.byKey(ValueKey(clave)), 200, scrollable: find.byType(Scrollable).first);
  } else {
    await tester.ensureVisible(construido.first);
  }
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(clave)));
  await tester.pumpAndSettle();
}

/// Deja que se vaya el aviso de abajo: flotando, taparía lo que se toca después. Su reloj arranca cuando termina de entrar.
Future<void> sinAviso(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

void main() {
  test('la herramienta, su grupo, su cuadro de Mi panel y sus fichas son nativos', () {
    expect(herramientasNativas, contains('checkin_llaves'));
    expect(herramientasDeGrupo.map((h) => h.$1), contains('checkin_llaves'));
    expect(nombreDeHerramienta('checkin_llaves'), '🔑 Checkin de llaves');

    final c = FichaAccion.fromJson({'clave': 'checkin_llaves', 'entidad_tipo': 'checkin_llave', 'entidad_id': 12, 'snapshot': {'ubicacion': 'Tienda Maturín Centro'}});
    final j = FichaAccion.fromJson({'clave': 'checkin_llaves', 'entidad_tipo': 'llaves_juego', 'entidad_id': 7, 'snapshot': {'ubicacion': 'Tienda Maturín Centro'}});
    expect(tipoDeFicha(c), TipoFicha.checkinLlave);
    expect(tipoDeFicha(j), TipoFicha.llavesJuego, reason: 'las dos salen de la misma herramienta: el juego va primero');
    expect(comentariosDe(c), (tipo: 'checkin_llave', id: 12, titulo: 'Checkin de llaves · Tienda Maturín Centro'));
    expect(comentariosDe(j), (tipo: 'llaves_juego', id: 7, titulo: 'Juego de llaves · Tienda Maturín Centro'));
    // Sin entidad_id, el número del snapshot.
    expect(comentariosDe(FichaAccion.fromJson({'clave': 'checkin_llaves', 'entidad_tipo': 'checkin_llave', 'entidad_id': 0, 'snapshot': {'checkin_id': 12}}))?.id, 12);
    expect(comentariosDe(FichaAccion.fromJson({'clave': 'checkin_llaves', 'entidad_tipo': 'llaves_juego', 'entidad_id': 0, 'snapshot': {'juego_id': 7}}))?.id, 7);

    final p = MiPanel.fromJson({
      'datos': {
        'secciones': {'checkin_llaves': true},
      },
      'checkin_llaves_por_hacer': 4,
    });
    expect(p.ve('checkin_llaves'), isTrue);
    expect(p.checkinLlavesPorHacer, 4);
    expect(MiPanel.fromJson({'datos': <String, dynamic>{}}).ve('checkin_llaves'), isFalse, reason: 'un servidor anterior no lo enciende');
  });

  group('las puertas', () {
    test('salen de `puertas_detalle`, por su orden; `puertas` es cuántas', () {
      final j = juegoDetalle(puertas: [puertaJson(33, 3, 'Oficina'), puertaJson(31, 1, 'Santamaría'), puertaJson(32, 2, 'Reja')]);
      expect(j['puertas'], 3);
      expect(puertasDelJuego(j).map((p) => p.nombre), ['Santamaría', 'Reja', 'Oficina']);
      expect(puertasDelJuego(j).first.fotoLlave, 'uploads/checkin_llaves/llv_7_p31_llave.jpg');
      expect(cuantasPuertas(juegoFila(8, 'X', puertas: 5)), 5);
      expect(puertasDelJuego({'puertas': 2}), isEmpty, reason: 'sin la lista no hay puertas que revisar');
    });

    test('cada una pide la foto, cómo está y, si no está bien, qué le pasa', () {
      final e = conJuego(Api());
      final p = e.puertas.first;
      expect(e.faltaDe(p), 'Falta la foto de la puerta con su llave.');
      e.fotos[p.id] = File('foto.jpg');
      expect(e.faltaDe(p), 'Marca cómo está.');
      e.marcar(p, 'regular');
      expect(e.faltaDe(p), 'Escribe qué le pasa.');
      e.escribir(p, '   ');
      expect(e.faltaDe(p), 'Escribe qué le pasa.', reason: 'con espacios no hay observación');
      e.escribir(p, 'Cuesta abrir');
      expect(e.completa(p), isTrue);
      e.marcar(p, 'bueno');
      expect(e.completa(p), isTrue);
      expect(e.obs[p.id], isNull, reason: 'la frase de Regular ya no dice lo mismo');
      expect(e.pideObservacion(p), isFalse);
    });

    test('cambiar de estado quita la frase del otro, pero no lo escrito a mano', () {
      final e = conJuego(Api());
      final p = e.puertas.first;
      expect(e.frasesDe(p), isEmpty, reason: 'sin marcar, ninguna');
      e.marcar(p, 'regular');
      expect(e.frasesDe(p), contains('Cuesta abrir'));
      e.escribir(p, 'Cuesta abrir');
      e.marcar(p, 'malo');
      expect(e.obs[p.id], isNull);
      expect(e.frasesDe(p), contains('No abre'));
      e.escribir(p, 'La cerradura se traba al cerrar');
      e.marcar(p, 'regular');
      expect(e.obs[p.id], 'La cerradura se traba al cerrar');
    });

    test('el resultado es el de la peor puerta', () {
      expect(peorEstado(['bueno', 'bueno']), 'bueno');
      expect(peorEstado(['bueno', 'regular', 'bueno']), 'regular');
      expect(peorEstado(['regular', 'malo', 'bueno']), 'malo');
      expect(hexDeEstado('malo'), '#b91c1c');
      expect(hexDeEstado('regular'), '#b45309');
      expect(hexDeEstado('bueno'), '#15803d');
      final e = conJuego(Api());
      e.marcar(e.puertas[0], 'bueno');
      e.marcar(e.puertas[1], 'regular');
      expect((e.resultado, e.bien, e.regulares, e.malas), ('regular', 1, 1, 0));
    });

    test('busca juegos sin mirar los acentos, por ubicación, dirección o código', () {
      final e = CheckinLlavesEstado(Api())..leer(inicioJson());
      expect(e.juegosCon('maturin').map((j) => j['id']), [7]);
      expect(e.juegosCon('TIGRE').map((j) => j['id']), [8]);
      expect(e.juegosCon('llv-00008').map((j) => j['id']), [8]);
      expect(e.juegosCon('bolivar').length, 2);
      expect(e.juegosCon('nada'), isEmpty);
      expect(e.puedeGestionar, isTrue);
    });
  });

  group('enviar', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('llk'));
    tearDown(() => tmp.deleteSync(recursive: true));

    File archivo(String nombre) => File('${tmp.path}/$nombre')..writeAsBytesSync(List.filled(2000, 7));

    /// Las dos puertas listas: la 31 bien y la 32 regular.
    CheckinLlavesEstado listo(Api api, {int conv = 0}) {
      final e = conJuego(api, conv: conv);
      final a = e.puertas[0];
      final b = e.puertas[1];
      e.fotos[a.id] = archivo('a.jpg');
      e.fotos[b.id] = archivo('b.jpg');
      e
        ..marcar(a, 'bueno')
        ..marcar(b, 'regular')
        ..escribir(b, 'Cuesta abrir');
      return e;
    }

    test('los campos del guardado son los del contrato; una puerta bien no lleva observación', () {
      final e = listo(Api(), conv: 40)..escribirFinal('  Todo en orden salvo la reja  ');
      e.escribir(e.puertas[0], 'Esto no viaja');
      e.marcar(e.puertas[0], 'bueno');
      final c = e.camposDelEnvio('LOTE');
      expect(c['juego_id'], '7');
      expect(c['fotos_lote'], 'LOTE');
      expect(c['conv'], '40');
      expect(c['observacion'], 'Todo en orden salvo la reja');
      expect(c['estado[31]'], 'bueno');
      expect(c['obs[31]'], '');
      expect(c['estado[32]'], 'regular');
      expect(c['obs[32]'], 'Cuesta abrir');
      expect(c.keys.where((k) => k.startsWith('foto[')), isEmpty, reason: 'las fotos van en el lote');
    });

    test('las fotos van antes, por tandas de 10 con `foto[p<id>]`, y luego el guardado con el mismo lote', () async {
      final pedidos = <String>[];
      final rutas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add(cuerpo);
        rutas.add(r.url.path);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': 10});
        return respuestaJson(checkinGuardado());
      }));
      final doce = [for (var k = 0; k < 12; k++) puertaJson(31 + k, k + 1, 'Puerta ${k + 1}')];
      final e = conJuego(api, juego: juegoDetalle(puertas: doce), conv: 40);
      for (final p in e.puertas) {
        e.fotos[p.id] = archivo('p${p.id}.jpg');
        e.marcar(p, 'bueno');
      }

      expect(await e.enviar(), isNull);
      expect(pedidos.length, 3, reason: '12 fotos: dos tandas y el guardado');
      expect(rutas.toSet(), {'/api/chat/v1/checkin-llaves'}, reason: 'todo a la misma ruta');
      expect(RegExp('name="foto\\[p').allMatches(pedidos[0]).length, 10);
      expect(RegExp('name="foto\\[p').allMatches(pedidos[1]).length, 2);
      expect(pedidos[0], contains('name="foto[p31]"'));
      expect(campo(pedidos[0], 'solo_fotos_lote'), '1');
      final lote = campo(pedidos[0], 'fotos_lote');
      expect(RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(lote ?? ''), isTrue, reason: 'la clave que acepta el servidor');
      expect(campo(pedidos[1], 'fotos_lote'), lote);
      final guardado = pedidos[2];
      expect(guardado, isNot(contains('solo_fotos_lote')));
      expect(guardado, isNot(contains('filename=')), reason: 'las fotos ya están arriba');
      expect(campo(guardado, 'fotos_lote'), lote);
      expect(campo(guardado, 'juego_id'), '7');
      expect(campo(guardado, 'estado[31]'), 'bueno');
      expect(campo(guardado, 'obs[31]'), '');
      expect(campo(guardado, 'conv'), '40');
      expect(e.fase, FaseLlaves.listo);
      expect(e.hecho?['codigo'], 'CLL-00012');
      expect(e.aviso, 'Checkin CLL-00012 enviado.');
    });

    test('reintentar sin red no repite las fotos que ya llegaron, y lo hecho sigue ahí', () async {
      final pedidos = <String>[];
      var sinRed = true;
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add(cuerpo);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': 2});
        if (sinRed) throw http.ClientException('sin red');
        return respuestaJson(checkinGuardado());
      }));
      final e = listo(api);
      expect(await e.enviar(), contains('Sin conexión'));
      expect(e.enviando, isFalse);
      expect(e.fase, isNot(FaseLlaves.listo));
      expect(e.estados[32], 'regular');

      sinRed = false;
      pedidos.clear();
      expect(await e.enviar(), isNull);
      expect(pedidos.length, 1, reason: 'las fotos ya estaban arriba: solo el guardado');
    });

    test('el 422 dice qué falta, salta a esa puerta y la foto de esa puerta se vuelve a subir', () async {
      final pedidos = <String>[];
      var primera = true;
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add(cuerpo);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': 1});
        if (primera) {
          primera = false;
          return respuestaJson({'success': false, 'ok': false, 'msg': 'Falta la foto de «Reja».', 'puerta': 32}, 422);
        }
        return respuestaJson(checkinGuardado());
      }));
      final e = listo(api);
      expect(await e.enviar(), 'Falta la foto de «Reja».');
      expect(e.fase, FaseLlaves.puerta);
      expect(e.puerta?.id, 32);
      expect(e.puerta?.nombre, 'Reja');

      pedidos.clear();
      expect(await e.enviar(), isNull);
      expect(pedidos.length, 2, reason: 'la foto de «Reja» otra vez, y el guardado');
      expect(pedidos.first, contains('name="foto[p32]"'));
      expect(pedidos.first, isNot(contains('name="foto[p31]"')));
    });

    test('lo que falta devuelve a esa puerta sin mandar nada; las fotos que pesan mucho se dicen', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return http.Response('', 413);
      }));
      final e = listo(api);
      e.obs.remove(32);
      expect(await e.enviar(), 'Escribe qué le pasa.');
      expect(e.fase, FaseLlaves.puerta);
      expect(e.puerta?.id, 32);
      expect(pedidos, 0);

      e.escribir(e.puertas[1], 'Cuesta abrir');
      expect(await e.enviar(), 'Las fotos pesan demasiado juntas: vuelve a intentarlo.');
    });
  });

  group('el borrador del checkin', () {
    late Directory tmp;
    late AlmacenEnMemoria local;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('llkb');
      Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
      local = AlmacenEnMemoria();
    });
    tearDown(() {
      Borrador.carpetaDePrueba = null;
      tmp.deleteSync(recursive: true);
    });

    Future<void> asentar() => Future<void>.delayed(const Duration(milliseconds: 60));

    test('al volver a ese juego sigue en la puerta donde iba, con sus fotos, y es de ese juego y de quien lo hizo', () async {
      final cam = File('${tmp.path}/camara.jpg')..writeAsBytesSync([1, 2, 3]);
      final api = apiDeLlaves();
      final a = CheckinLlavesEstado(api, local: local, miId: 35);
      expect(await a.elegirJuego(7), isNull);
      expect(a.medias, isNull);
      expect(a.fase, FaseLlaves.inicio);
      a.siguiente();
      final p = a.puertas.first;
      await a.ponerFoto(p, cam);
      a.marcar(p, 'bueno');
      expect(a.siguiente(), isNull);
      expect(a.i, 1);
      a.marcar(a.puertas[1], 'malo');
      a.escribir(a.puertas[1], 'No abre');
      a.cerrar();
      await asentar();

      // La copia es de la app: la de la cámara puede borrarla Android.
      cam.deleteSync();
      final b = CheckinLlavesEstado(api, local: local, miId: 35);
      await b.elegirJuego(7);
      expect(b.medias, 1, reason: 'una puerta lista; la otra, marcada sin su foto');
      expect(b.fase, FaseLlaves.inicio);
      expect(b.i, 1, reason: 'sigue en la puerta donde iba');
      expect(b.estados, {31: 'bueno', 32: 'malo'});
      expect(b.obs[32], 'No abre');
      expect(b.fotos[31]?.existsSync(), isTrue);
      expect(local.datos.keys, contains('u35_borrador_checkin_llaves_7'));

      final otraPersona = CheckinLlavesEstado(api, local: local, miId: 36);
      await otraPersona.elegirJuego(7);
      expect(otraPersona.medias, isNull, reason: 'el borrador es de quien lo hizo');
      expect(otraPersona.estados, isEmpty);
    });

    test('lo guardado de una puerta que el juego ya no tiene se ignora', () async {
      final ahora = DateTime.now().toIso8601String();
      await local.guardar(
        'u35_borrador_checkin_llaves_7',
        jsonEncode({'_guardado': ahora, 'cuando': ahora, 'hechas': 0, 'total': 3, 'i': 5, 'estados': {'31': 'bueno', '99': 'malo', '32': 'raro'}, 'obs': {'99': 'Vieja'}, 'fotos': {}, 'final': ''}),
      );
      final e = CheckinLlavesEstado(apiDeLlaves(), local: local, miId: 35);
      await e.elegirJuego(7);
      expect(e.estados, {31: 'bueno'});
      expect(e.obs, isEmpty);
      expect(e.i, 1, reason: 'dentro de las puertas que hay');
    });

    test('«Empezar de cero» lo borra, y enviar también', () async {
      final cuerpos = <String>[];
      final api = apiDeLlaves(cuerpos: cuerpos);
      Future<CheckinLlavesEstado> abrir() async {
        final e = CheckinLlavesEstado(api, local: local, miId: 35);
        await e.elegirJuego(7);
        return e;
      }

      final a = await abrir();
      a.marcar(a.puertas.first, 'regular');
      a.cerrar();
      await asentar();
      final b = await abrir();
      expect(b.medias, 0, reason: 'a medias aunque ninguna esté lista: no se pierde lo marcado');
      await b.empezarDeCero();
      expect(b.medias, isNull);
      expect(b.estados, isEmpty);
      b.cerrar();
      await asentar();
      expect((await abrir()).medias, isNull);

      final c = await abrir();
      for (final p in c.puertas) {
        await c.ponerFoto(p, File('${tmp.path}/f${p.id}.jpg')..writeAsBytesSync([1, 2, 3]));
        c.marcar(p, 'bueno');
      }
      expect(await c.enviar(), isNull);
      expect(cuerpos.last, contains('name="estado[32]"'));
      c.cerrar();
      await asentar();
      expect((await abrir()).medias, isNull, reason: 'lo enviado no vuelve como «a medias»');
    });

    test('lo que quedó a medias sale al abrir; «Continuar» va a la puerta y «Descartar» se lo lleva', () async {
      final api = apiDeLlaves();
      final a = CheckinLlavesEstado(api, local: local, miId: 35);
      await a.elegirJuego(7);
      a.siguiente();
      a.marcar(a.puertas.first, 'bueno');
      a.cerrar();
      await asentar();

      final e = CheckinLlavesEstado(api, local: local, miId: 35);
      await e.abrir();
      expect(e.pendientes.map((x) => x.juegoId), [7]);
      expect(e.pendientes.single.total, 2);
      expect(await e.continuar(e.pendientes.single), isNull);
      expect(e.fase, FaseLlaves.puerta);
      expect(e.estados[31], 'bueno');
      e.cerrar();
      await asentar();

      final f = CheckinLlavesEstado(api, local: local, miId: 35);
      await f.abrir();
      await f.descartar(f.pendientes.single);
      expect(f.pendientes, isEmpty);
      final g = CheckinLlavesEstado(api, local: local, miId: 35);
      await g.abrir();
      expect(g.pendientes, isEmpty);

      final otro = CheckinLlavesEstado(api, local: local, miId: 36);
      await otro.abrir();
      expect(otro.pendientes, isEmpty, reason: 'los borradores son de quien los hizo');
    });
  });

  group('la herramienta', () {
    late Directory tmp;
    late int fotos;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('llkh');
      fotos = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        expect(lado, 1280, reason: 'lo que achica equipos');
        expect(calidad, 40);
        return XFile((File('${tmp.path}/foto${++fotos}.png')..writeAsBytesSync(_png)).path);
      };
    });
    tearDown(() {
      camaraDePrueba = null;
      // Windows no deja borrar una foto que se está pintando: la carpeta temporal se queda.
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('de la lista a enviar: puerta por puerta, Regular pide qué le pasa, y devuelve el aviso', (tester) async {
      final cuerpos = <String>[];
      final e = CheckinLlavesEstado(apiDeLlaves(cuerpos: cuerpos), conv: 40);
      final resultado = await abrirEncima(tester, CheckinLlavesHerramienta(estado: e));

      expect(find.text('¿Qué juego de llaves vas a revisar?'), findsOneWidget);
      expect(find.text('Tienda Maturín Centro'), findsOneWidget);
      expect(find.text('Bueno · hace 2 días'), findsOneWidget);
      expect(find.text('Sin revisar'), findsOneWidget);
      expect(find.text('4 llaves · 2 puertas'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('ll_registrar')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('ll_buscar')), 'tigre');
      await tester.pumpAndSettle();
      expect(find.text('Tienda Maturín Centro'), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('ll_buscar')), 'maturin');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ll_juego_7')));
      await tester.pumpAndSettle();
      expect(find.text('Las puertas que abre'), findsOneWidget);
      expect(find.text('Santamaría principal'), findsOneWidget);
      expect(find.text('Empezar el checkin'), findsOneWidget);
      await tocar(tester, 'll_seguir');

      expect(find.text('Puerta 1 de 2'), findsOneWidget);
      expect(find.text('0/2'), findsOneWidget);
      // Sin la foto no pasa, y dice qué falta.
      await tester.tap(find.byKey(const ValueKey('ll_seguir')));
      await tester.pump();
      expect(find.text('Falta la foto de la puerta con su llave.'), findsOneWidget);
      await sinAviso(tester);

      await tocar(tester, 'll_foto_31');
      expect(fotos, 1);
      await tocar(tester, 'll_e_bueno');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('Puerta 2 de 2'), findsOneWidget, reason: 'completa, pasa sola');
      expect(find.text('Reja'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);

      await tocar(tester, 'll_foto_32');
      await tocar(tester, 'll_e_regular');
      expect(find.text('¿Qué le pasa?'), findsOneWidget);
      expect(find.text('Cuesta abrir'), findsOneWidget, reason: 'las frases de un toque de Regular');
      expect((e.fase, e.i), (FaseLlaves.puerta, 1), reason: 'Regular no pasa sin la observación');
      await tester.tap(find.byKey(const ValueKey('ll_seguir')));
      await tester.pump();
      expect(find.text('Escribe qué le pasa.'), findsOneWidget);
      await sinAviso(tester);
      await tocar(tester, 'eq_frase_Cuesta abrir');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_resultado')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('ll_resultado'))).data, 'Regular', reason: 'el de la peor puerta');
      expect(find.text('1 bien · 1 regular · 0 mal'), findsOneWidget);
      expect(find.text('Enviar checkin'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ll_seguir')));
      await darVueltas(tester, () => find.byKey(const ValueKey('ll_listo')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('CLL-00012 · Tienda Maturín Centro'), findsOneWidget);
      expect(find.textContaining('El resumen quedó en el chat'), findsOneWidget);

      expect(cuerpos.length, 2, reason: 'una tanda de fotos y el guardado');
      expect(cuerpos[0], contains('name="foto[p31]"'));
      expect(cuerpos[0], contains('name="foto[p32]"'));
      expect(campo(cuerpos[1], 'estado[31]'), 'bueno');
      expect(campo(cuerpos[1], 'estado[32]'), 'regular');
      expect(campo(cuerpos[1], 'obs[32]'), 'Cuesta abrir');
      expect(campo(cuerpos[1], 'conv'), '40');

      await tester.tap(find.byKey(const ValueKey('ll_listo')));
      await tester.pumpAndSettle();
      expect(resultado.value, 'Checkin CLL-00012 enviado.');
    });

    testWidgets('la cuenta abre todas las puertas, y el «atrás» retrocede dentro', (tester) async {
      await pintar(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves())));
      await tester.tap(find.byKey(const ValueKey('ll_juego_7')));
      await tester.pumpAndSettle();
      await tocar(tester, 'll_seguir');
      await tester.tap(find.byKey(const ValueKey('ll_cuenta')));
      await tester.pumpAndSettle();
      expect(find.text('Todas las puertas'), findsOneWidget);
      expect(find.text('0 de 2 listas'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ll_fila_1')).last);
      await tester.pumpAndSettle();
      expect(find.text('Todas las puertas'), findsNothing);
      expect(find.text('Puerta 2 de 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('Puerta 1 de 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('Empezar el checkin'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué juego de llaves vas a revisar?'), findsOneWidget);
    });

    testWidgets('sin juegos invita a registrar el primero, y quien no gestiona no tiene el botón', (tester) async {
      await pintar(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves(juegos: const []))));
      expect(find.text('Todavía no hay juegos de llaves'), findsOneWidget);
      expect(find.textContaining('Registra el primero'), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_registrar')), findsOneWidget);

      await pintar(tester, CheckinLlavesHerramienta(key: const ValueKey('otra'), estado: CheckinLlavesEstado(apiDeLlaves(juegos: const [], gestiona: false))));
      expect(find.text('Cuando registren uno, sale aquí para revisarlo.'), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_registrar')), findsNothing);
    });

    testWidgets('con un juego de entrada va directo a él, y uno que no existe lo dice', (tester) async {
      await pintar(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves(), juegoInicial: 7)));
      expect(find.text('Empezar el checkin'), findsOneWidget);
      expect(find.byTooltip('Cerrar'), findsOneWidget, reason: 'desde su inicio, se sale');

      await pintar(tester, CheckinLlavesHerramienta(key: const ValueKey('otra'), estado: CheckinLlavesEstado(apiDeLlaves(), juegoInicial: 99)));
      expect(find.text('Ese juego no existe.'), findsOneWidget);
    });

    testWidgets('lo que quedó a medias sale arriba y en el juego, y «Empezar de cero» lo borra', (tester) async {
      final local = AlmacenEnMemoria();
      Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
      addTearDown(() => Borrador.carpetaDePrueba = null);
      final ahora = DateTime.now().toIso8601String();
      await local.guardar(
        'u35_borrador_checkin_llaves_7',
        jsonEncode({'_guardado': ahora, 'cuando': ahora, 'hechas': 1, 'total': 2, 'i': 1, 'estados': {'31': 'bueno', '32': 'malo'}, 'obs': {}, 'fotos': {}, 'final': ''}),
      );
      await pintar(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves(), local: local, miId: 35)));
      expect(find.text('Tienes un checkin sin terminar'), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_continuar_7')), findsOneWidget);
      expect(find.byKey(const ValueKey('ll_descartar_7')), findsOneWidget);
      expect(find.textContaining('1 de 2 puertas listas'), findsOneWidget);
      expect(find.text('Comenzar uno nuevo'), findsOneWidget);

      await tocar(tester, 'll_juego_7');
      // Va al pie de la lista: construido, aunque quede bajo el borde.
      expect(find.byKey(const ValueKey('ll_medias'), skipOffstage: false), findsOneWidget);
      expect(find.text('Seguir donde ibas'), findsOneWidget);
      await tocar(tester, 'll_de_cero');
      await tester.tap(find.byKey(const ValueKey('ll_de_cero_si')));
      await darVueltas(tester, () => find.byKey(const ValueKey('ll_medias'), skipOffstage: false).evaluate().isEmpty);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ll_medias'), skipOffstage: false), findsNothing);
      expect(find.text('Empezar el checkin'), findsOneWidget);
      expect(local.datos['u35_borrador_checkin_llaves_7'], '');
    });
  });

  group('el registro del juego', () {
    late Directory tmp;
    late int fotos;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('llkr');
      fotos = 0;
      camaraDePrueba = (lado, calidad, frontal) async => XFile((File('${tmp.path}/foto${++fotos}.png')..writeAsBytesSync(_png)).path);
    });
    tearDown(() {
      camaraDePrueba = null;
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    /// Del primer paso hasta «Revisar»: dos puertas, la primera con su nombre de un toque.
    Future<void> llenar(WidgetTester tester) async {
      expect(find.text('¿Dónde están las llaves?'), findsOneWidget);
      expect(find.text('Paso 1 de 5'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lj_seguir')));
      await tester.pump();
      expect(find.text('Escribe dónde están las llaves.'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('lj_ubicacion')), 'Tienda Maturín Centro');
      await tester.enterText(find.byKey(const ValueKey('lj_direccion')), 'Av. Bolívar, local 4');
      await tester.pump();
      await tocar(tester, 'lj_seguir');

      expect(find.text('¿Cuántas llaves tiene?'), findsOneWidget);
      expect(find.byKey(const ValueKey('lj_llaves_n')), findsOneWidget);
      await tocar(tester, 'lj_llaves_menos');
      expect(tester.widget<Text>(find.byKey(const ValueKey('lj_llaves_n'))).data, '1', reason: 'mínimo una');
      for (var k = 0; k < 3; k++) {
        await tocar(tester, 'lj_llaves_mas');
      }
      expect(tester.widget<Text>(find.byKey(const ValueKey('lj_llaves_n'))).data, '4');
      await tester.tap(find.byKey(const ValueKey('lj_seguir')));
      await tester.pump();
      expect(find.text('Falta la foto del juego de llaves.'), findsOneWidget);
      await tester.pumpAndSettle();
      await tocar(tester, 'lj_foto_juego');
      await tocar(tester, 'lj_seguir');

      expect(find.text('¿Cuántas puertas abre?'), findsOneWidget);
      await tocar(tester, 'lj_puertas_mas');
      expect(tester.widget<Text>(find.byKey(const ValueKey('lj_puertas_n'))).data, '2');
      await tocar(tester, 'lj_seguir');

      expect(find.text('Puerta 1 de 2'), findsOneWidget);
      expect(find.text('Paso 4 de 6'), findsOneWidget);
      await tocar(tester, 'eq_frase_Santamaría');
      await tester.tap(find.byKey(const ValueKey('lj_seguir')));
      await tester.pump();
      expect(find.text('Falta la foto de la puerta.'), findsOneWidget);
      await tester.pumpAndSettle();
      await tocar(tester, 'lj_foto_puerta_0');
      await tocar(tester, 'lj_foto_llave_0');
      await tocar(tester, 'lj_seguir');

      expect(find.text('Puerta 2 de 2'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('lj_nombre_1')), 'Reja');
      await tester.pump();
      await tocar(tester, 'lj_foto_puerta_1');
      await tocar(tester, 'lj_foto_llave_1');
      await tocar(tester, 'lj_seguir');

      expect(find.text('Revisa y guarda'), findsOneWidget);
      expect(find.text('Santamaría'), findsOneWidget);
      expect(find.text('Reja'), findsOneWidget);
      expect(fotos, 5);
    }

    testWidgets('paso a paso, con las fotos por tandas y el guardado del contrato; «Hacer el checkin ahora» lo devuelve', (tester) async {
      final cuerpos = <String>[];
      final rutas = <String>[];
      final resultado = await abrirEncima(tester, JuegoLlavesFormulario(estado: JuegoLlavesEstado(apiDeLlaves(cuerpos: cuerpos, rutas: rutas), conv: 40)));
      await llenar(tester);
      await tester.enterText(find.byKey(const ValueKey('lj_nota')), 'La llave de la reja tiene una cinta roja');
      await tester.pump();

      await tocar(tester, 'lj_seguir');
      await darVueltas(tester, () => find.byKey(const ValueKey('lj_ahora')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Juego LLV-00007 registrado'), findsOneWidget);

      expect(rutas, ['POST /api/chat/v1/checkin-llaves/juegos', 'POST /api/chat/v1/checkin-llaves/juegos']);
      final tanda = cuerpos[0];
      expect(campo(tanda, 'solo_fotos_lote'), '1');
      for (final f in ['foto[juego]', 'foto[puerta_0]', 'foto[llave_0]', 'foto[puerta_1]', 'foto[llave_1]']) {
        expect(tanda, contains('name="$f"'));
      }
      final guardado = cuerpos[1];
      expect(guardado, isNot(contains('filename=')));
      expect(campo(guardado, 'fotos_lote'), campo(tanda, 'fotos_lote'));
      expect(campo(guardado, 'ubicacion'), 'Tienda Maturín Centro');
      expect(campo(guardado, 'direccion'), 'Av. Bolívar, local 4');
      expect(campo(guardado, 'cantidad_llaves'), '4');
      expect(campo(guardado, 'nota'), 'La llave de la reja tiene una cinta roja');
      expect(campo(guardado, 'conv'), '40');
      expect(campo(guardado, 'puertas[0][id]'), '');
      expect(campo(guardado, 'puertas[0][nombre]'), 'Santamaría');
      expect(campo(guardado, 'puertas[1][nombre]'), 'Reja');

      await tester.tap(find.byKey(const ValueKey('lj_ahora')));
      await tester.pumpAndSettle();
      final r = resultado.value as JuegoRegistrado;
      expect((r.aviso, r.id, r.codigo, r.hacerCheckin), ('Juego LLV-00007 registrado.', 7, 'LLV-00007', true));
      expect(r.juego?['codigo'], 'LLV-00007');
    });

    testWidgets('desde la herramienta: «Hacer el checkin ahora» entra al juego, y al cerrar se dice el registro', (tester) async {
      final resultado = await abrirEncima(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves(), conv: 40)));
      await tocar(tester, 'll_registrar');
      expect(find.text('Registrar juego de llaves'), findsOneWidget);
      await llenar(tester);
      await tocar(tester, 'lj_seguir');
      await darVueltas(tester, () => find.byKey(const ValueKey('lj_ahora')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lj_ahora')));
      await tester.pumpAndSettle();

      expect(find.text('Empezar el checkin'), findsOneWidget, reason: 'el checkin del juego recién registrado');
      expect(find.text('Santamaría principal'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(resultado.value, 'Juego LLV-00007 registrado.');
    });

    testWidgets('desde la herramienta: «Listo» la cierra con el aviso del juego', (tester) async {
      final resultado = await abrirEncima(tester, CheckinLlavesHerramienta(estado: CheckinLlavesEstado(apiDeLlaves(), conv: 40)));
      await tocar(tester, 'll_registrar');
      await llenar(tester);
      await tocar(tester, 'lj_seguir');
      await darVueltas(tester, () => find.byKey(const ValueKey('lj_listo')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('lj_listo')));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
      expect(resultado.value, 'Juego LLV-00007 registrado.');
    });

    test('al editar empieza en «Revisar», con lo del juego, y una foto que no se cambia no viaja', () async {
      final cuerpos = <String>[];
      final rutas = <String>[];
      final e = JuegoLlavesEstado(apiDeLlaves(cuerpos: cuerpos, rutas: rutas), juego: juegoDetalle(), conv: 40);
      expect(e.editando, isTrue);
      expect(e.paso, PasoJuego.revisar);
      expect((e.ubicacion, e.llaves, e.puertas.length), ('Tienda Maturín Centro', 4, 2));
      expect(e.puertas.first.urlLlave, 'uploads/checkin_llaves/llv_7_p31_llave.jpg');
      expect(e.faltaEnJuego(), isNull, reason: 'ya tiene su foto');
      expect(e.puertaCompleta(1), isTrue);
      e.cambiarPuertas(1);
      expect(e.puertaCompleta(2), isFalse, reason: 'una puerta nueva necesita sus dos fotos');
      final c = e.camposDelEnvio('LOTE');
      expect(c['puertas[0][id]'], '31');
      expect(c['puertas[1][id]'], '32');
      expect(c['puertas[2][id]'], '');
      expect(c['cantidad_llaves'], '4');
      e.cambiarPuertas(-1);
      e.cambiar(() => e.puertas[1].nombre = 'Reja del frente');

      expect(await e.guardar(), isNull);
      expect(rutas, ['POST /api/chat/v1/checkin-llaves/juegos/7'], reason: 'sin fotos nuevas no hay tanda');
      expect(campo(cuerpos.single, 'puertas[1][nombre]'), 'Reja del frente');
      expect(e.avisoGuardado, 'Juego LLV-00007 registrado.', reason: 'al editar se dice lo que diga el servidor');
      expect(e.paso, PasoJuego.revisar, reason: 'editado no pasa por «listo»');
    });

    test('quitar una puerta al editar la saca del envío', () {
      final e = JuegoLlavesEstado(Api(), juego: juegoDetalle(puertas: [puertaJson(31, 1, 'Santamaría'), puertaJson(32, 2, 'Reja'), puertaJson(33, 3, 'Oficina')]));
      e.quitarPuerta(1);
      final c = e.camposDelEnvio('LOTE');
      expect(c['puertas[0][id]'], '31');
      expect(c['puertas[1][id]'], '33');
      expect(c.containsKey('puertas[2][id]'), isFalse);
      e
        ..quitarPuerta(0)
        ..quitarPuerta(0);
      expect(e.puertas.length, 1, reason: 'al menos una');
    });

    test('el 422 lleva a lo que falta: a la puerta (aunque sea la 0) o al paso del campo', () async {
      var respuesta = <String, dynamic>{'success': false, 'ok': false, 'msg': 'Falta la foto de la llave de «Santamaría».', 'puerta': 0};
      final api = Api(cliente: MockClient((r) async => respuestaJson(respuesta, 422)));
      final e = JuegoLlavesEstado(api, juego: juegoDetalle());
      expect(await e.guardar(), 'Falta la foto de la llave de «Santamaría».');
      expect((e.paso, e.i), (PasoJuego.puerta, 0));

      respuesta = {
        'success': false,
        'ok': false,
        'msg': 'Escribe la dirección.',
        'errors': {
          'direccion': ['Escribe la dirección.'],
        },
      };
      expect(await e.guardar(), 'Escribe la dirección.');
      expect(e.paso, PasoJuego.donde);

      respuesta = {
        'success': false,
        'ok': false,
        'msg': 'El nombre de la puerta es muy largo.',
        'errors': {
          'puertas.1.nombre': ['El nombre de la puerta es muy largo.'],
        },
      };
      expect(await e.guardar(), 'El nombre de la puerta es muy largo.');
      expect((e.paso, e.i), (PasoJuego.puerta, 1));
    });

    test('al registrar, sin la foto de una puerta nueva no sale nada', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson({});
      }));
      final e = JuegoLlavesEstado(api)
        ..ubicacion = 'Tienda'
        ..direccion = 'Calle 1'
        ..fotoJuego = File('juego.jpg');
      e.puertas.first.nombre = 'Reja';
      expect(await e.guardar(), 'Falta la foto de la puerta.');
      expect((e.paso, e.i), (PasoJuego.puerta, 0));
      expect(pedidos, 0);
    });

    test('lo llenado se queda en el teléfono, y «Empezar de cero» lo borra', () async {
      final dir = Directory('${tmp.path}/b');
      Borrador.carpetaDePrueba = dir;
      addTearDown(() => Borrador.carpetaDePrueba = null);
      final local = AlmacenEnMemoria();
      final cam = File('${tmp.path}/cam.jpg')..writeAsBytesSync([1, 2, 3]);

      final nada = JuegoLlavesEstado(Api(), local: local, miId: 35);
      await nada.abrir();
      nada.cerrar();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(local.datos['u35_borrador_juego_llaves_nuevo'], isNull, reason: 'abrir y salir no deja «lo que llevabas»');

      final a = JuegoLlavesEstado(Api(), local: local, miId: 35);
      await a.abrir();
      a.cambiar(() => a.ubicacion = 'Tienda Maturín Centro');
      a.siguiente();
      a.siguiente();
      a.cambiarLlaves(2);
      await a.ponerFotoJuego(cam);
      a.cerrar();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      cam.deleteSync();

      final b = JuegoLlavesEstado(Api(), local: local, miId: 35);
      await b.abrir();
      expect(b.recuperado, isTrue);
      expect(b.ubicacion, 'Tienda Maturín Centro');
      expect(b.llaves, 3);
      expect(b.fotoJuego?.existsSync(), isTrue, reason: 'la copia es de la app');
      expect(b.paso, PasoJuego.donde, reason: 'sin dirección no pasó del primer paso');
      await b.empezarDeCero();
      expect(b.recuperado, isFalse);
      expect(b.ubicacion, '');
      expect(local.datos['u35_borrador_juego_llaves_nuevo'], '');

      final otro = JuegoLlavesEstado(Api(), juego: juegoDetalle(), local: local, miId: 35);
      await otro.abrir();
      expect(otro.recuperado, isFalse, reason: 'el borrador de editar el 7 es otro');
    });
  });

  group('Mi panel', () {
    Map<String, dynamic> inicioPanel({bool gestiona = true}) => {
          'ok': true,
          'puede_hacer': true,
          'puede_gestionar': gestiona,
          've_lista': true,
          'procesos': [
            {'clave': 'por_confirmar', 'texto': 'Por confirmar', 'falta': 'Falta Dirección'},
            {'clave': 'por_verificar', 'texto': 'Por verificar', 'falta': 'Falta presidencia'},
            {'clave': 'terminada', 'texto': 'Terminada', 'falta': ''},
          ],
          'cuentas': {'por_confirmar': 3, 'por_verificar': 1, 'terminada': 20},
        };

    Map<String, dynamic> fila({int id = 12, String proceso = 'por_confirmar', String texto = 'Por confirmar'}) => {
          'id': id,
          'codigo': 'CLL-${'$id'.padLeft(5, '0')}',
          'juego_id': 7,
          'juego_codigo': 'LLV-00007',
          'ubicacion': 'Tienda Maturín Centro',
          'direccion': 'Av. Bolívar, local 4',
          'fecha': '11/11/2026',
          'hora': '10:32 am',
          'hace': 'hace 5 min',
          'usuario': 'Jesús Ruiz',
          'resultado': 'regular',
          'resultado_texto': 'Regular',
          'color': '#b45309',
          'puertas': 3,
          'bien': 2,
          'regular': 1,
          'mal': 0,
          'proceso': proceso,
          'proceso_texto': texto,
          'falta': 'Falta Dirección',
          'foto': null,
        };

    Map<String, dynamic> detalle({bool confirmar = true}) => {
          ...fila(proceso: confirmar ? 'por_confirmar' : 'por_verificar', texto: confirmar ? 'Por confirmar' : 'Por verificar'),
          'observacion': 'Todo en orden salvo la reja',
          'juego_foto': null,
          'llaves': 4,
          'juego_activo': true,
          'puertas_detalle': [
            {'puerta_id': 31, 'nombre': 'Santamaría principal', 'foto': 'uploads/checkin_llaves/cll_12_p31.jpg', 'estado': 'bueno', 'estado_texto': 'Bueno', 'color': '#15803d', 'observacion': ''},
            {'puerta_id': 32, 'nombre': 'Reja', 'foto': 'uploads/checkin_llaves/cll_12_p32.jpg', 'estado': 'regular', 'estado_texto': 'Regular', 'color': '#b45309', 'observacion': 'Cuesta abrir'},
            {'puerta_id': 33, 'nombre': 'Oficina', 'foto': 'uploads/checkin_llaves/cll_12_p33.jpg', 'estado': 'bueno', 'estado_texto': 'Bueno', 'color': '#15803d', 'observacion': ''},
          ],
          'pasos': [
            {'clave': 'hecho', 'texto': 'Checkin hecho', 'hecho': true, 'quien': 'Jesús Ruiz', 'cuando': '11/11/2026 10:32 am'},
            {'clave': 'direccion', 'texto': 'Confirmado por Dirección', 'hecho': !confirmar, 'quien': confirmar ? '' : 'Marcos', 'cuando': confirmar ? '' : '11/11/2026 11:00 am'},
            {'clave': 'presidencia', 'texto': 'Verificado por presidencia', 'hecho': false, 'quien': '', 'cuando': ''},
          ],
          'puede_confirmar': confirmar,
          'puede_verificar': false,
        };

    Api apiDelPanel(List<String> rutas, {bool desincorporado = false}) {
      var fuera = desincorporado;
      return Api(cliente: MockClient((r) async {
        rutas.add('${r.method} ${r.url.path}?${r.url.query}');
        final p = r.url.path;
        if (p.endsWith('/mi-panel/checkin-llaves/inicio')) return respuestaJson(inicioPanel());
        if (p.endsWith('/datos')) {
          final pagina = r.url.queryParameters['pagina'] ?? '1';
          return respuestaJson({
            'ok': true,
            'filas': [fila(id: pagina == '1' ? 12 : 9)],
            'mas': pagina == '1',
            'cuentas': {'por_confirmar': 3, 'por_verificar': 1, 'terminada': 20},
            'total': 24,
          });
        }
        if (p.endsWith('/checkin-llaves/juegos')) {
          return respuestaJson({
            'ok': true,
            'filas': [juegoFila(7, 'Tienda Maturín Centro', ultima: ultimaJson()), juegoFila(5, 'Galpón viejo', estado: 'desincorporado')],
          });
        }
        if (p.endsWith('/desincorporar')) {
          fuera = true;
          return respuestaJson({'ok': true, 'msg': 'Juego LLV-00007 desincorporado.', 'juego': juegoDetalle(estado: 'desincorporado')});
        }
        if (p.contains('/checkin-llaves/juegos/')) return respuestaJson({'ok': true, 'juego': juegoDetalle(estado: fuera ? 'desincorporado' : 'activo', revisiones: [fila()])});
        if (p.endsWith('/confirmar')) return respuestaJson({'ok': true, 'msg': 'Checkin CLL-00012 confirmado.', 'checkin': detalle(confirmar: false)});
        return respuestaJson({'ok': true, 'checkin': detalle()});
      }));
    }

    testWidgets('las revisiones con sus números por paso, filtra y carga más', (tester) async {
      final rutas = <String>[];
      await pintar(tester, CheckinLlavesPanelPantalla(api: apiDelPanel(rutas)));
      expect(find.text('Checkin llaves'), findsOneWidget);
      expect(find.text('Tienda Maturín Centro'), findsOneWidget);
      expect(find.text('2 bien · 1 regular · 0 mal'), findsOneWidget);
      expect(find.text('Jesús Ruiz · hace 5 min'), findsOneWidget);
      expect(find.text('Regular'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cl_proceso_por_confirmar')), matching: find.text('3')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('cl_proceso_todas')), matching: find.text('24')), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_nuevo')), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_registrar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cl_proceso_por_confirmar')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('/mi-panel/checkin-llaves/datos?'));
      expect(rutas.last, contains('proceso=por_confirmar'));
      expect(rutas.last, contains('pagina=1'));

      await tester.ensureVisible(find.byKey(const ValueKey('cl_mas')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cl_mas')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('pagina=2'));
      expect(find.byKey(const ValueKey('cl_checkin_12')), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_checkin_9')), findsOneWidget, reason: 'las siguientes van debajo');
      expect(find.byKey(const ValueKey('cl_mas')), findsNothing);
    });

    testWidgets('la pestaña Juegos y el juego con sus puertas, su nota y sus revisiones', (tester) async {
      final rutas = <String>[];
      await pintar(tester, CheckinLlavesPanelPantalla(api: apiDelPanel(rutas)));
      await tester.tap(find.byKey(const ValueKey('cl_tab_juegos')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('/mi-panel/checkin-llaves/juegos?'));
      expect(find.text('Bueno · hace 2 días'), findsOneWidget);
      expect(find.text('Desincorporado'), findsOneWidget, reason: 'los desincorporados, marcados');

      await tester.tap(find.byKey(const ValueKey('cl_juego_7')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('/mi-panel/checkin-llaves/juegos/7'));
      expect(find.text('Santamaría principal'), findsOneWidget);
      expect(find.text('Reja'), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_puerta_31_llave')), findsOneWidget);
      expect(find.text('🔑 4 llaves · 2 puertas'), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_hacer')), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_editar')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('La llave de la reja tiene una cinta roja'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('La llave de la reja tiene una cinta roja'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Revisiones (1)'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Revisiones (1)'), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_checkin_12')), findsOneWidget);
    });

    testWidgets('el juego se desincorpora con confirmación', (tester) async {
      final rutas = <String>[];
      await pintar(tester, JuegoLlavesPantalla(api: apiDelPanel(rutas), id: 7));
      await tester.tap(find.byKey(const ValueKey('cl_desincorporar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Desincorporar este juego?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(rutas.where((r) => r.contains('/desincorporar')), isEmpty, reason: 'sin confirmar no se toca nada');

      await tester.tap(find.byKey(const ValueKey('cl_desincorporar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cl_desincorporar_si')));
      await tester.pumpAndSettle();
      expect(rutas.where((r) => r.startsWith('POST /api/chat/v1/mi-panel/checkin-llaves/juegos/7/desincorporar')), hasLength(1));
      expect(find.byKey(const ValueKey('cl_desincorporar')), findsNothing, reason: 'el juego se pone al día');
      expect(find.byKey(const ValueKey('cl_hacer')), findsNothing, reason: 'desincorporado no se revisa');
      expect(find.byKey(const ValueKey('cl_editar')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('el checkin: lo que falla, sus pasos, y «Confirmar (Dirección)» con confirmación', (tester) async {
      var cambio = 0;
      final rutas = <String>[];
      await pintar(tester, CheckinLlavesPantalla(api: apiDelPanel(rutas), id: 12, alCambiar: () => cambio++));
      expect(rutas.single, 'GET /api/chat/v1/mi-panel/checkin-llaves/12?');
      expect(find.text('CLL-00012'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('cl_resultado'))).data, 'Regular');
      expect(find.text('⚠️ Reja · Regular — Cuesta abrir'), findsOneWidget);
      expect(find.text('Checkin hecho'), findsOneWidget);
      expect(find.text('Jesús Ruiz · 11/11/2026 10:32 am'), findsOneWidget);
      expect(find.text('Le toca ahora'), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_foto_32')), findsOneWidget);
      expect(find.text('Confirmar (Dirección)'), findsOneWidget);
      expect(find.byKey(const ValueKey('cl_verificar')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('cl_confirmar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Confirmar este checkin?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cl_paso_si')));
      await tester.pumpAndSettle();
      expect(rutas.last, startsWith('POST /api/chat/v1/mi-panel/checkin-llaves/12/confirmar'));
      expect(cambio, 1);
      expect(find.text('Confirmar (Dirección)'), findsNothing);
      expect(find.text('Checkin CLL-00012 confirmado.'), findsOneWidget);
      expect(find.text('Marcos · 11/11/2026 11:00 am'), findsOneWidget);
      await sinAviso(tester);
    });

    testWidgets('sin poder verlo, dice por qué', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Ese checkin no existe.'}, 404)));
      await pintar(tester, CheckinLlavesPantalla(api: api, id: 5));
      expect(find.text('Ese checkin no existe.'), findsOneWidget);
    });

    test('sin la lista de revisiones, solo los juegos', () {
      final e = CheckinLlavesPanelEstado(Api())..leerInicio({'ok': true, 'puede_hacer': true, 've_lista': false, 'procesos': []});
      expect(e.veLista, isFalse);
      expect(e.enJuegos, isTrue);
      e.cambiarLista(false);
      expect(e.enJuegos, isTrue);
    });
  });

  group('las fichas', () {
    FichaAccion checkin({String evento = 'por_confirmar', String quien = 'Jesús Ruiz', int fotos = 3}) => FichaAccion.fromJson({
          'clave': 'checkin_llaves',
          'entidad_tipo': 'checkin_llave',
          'entidad_id': 12,
          'snapshot': {
            'titulo': 'Checkin de llaves',
            'evento': evento,
            'evento_label': 'Checkin de llaves',
            'proceso': evento,
            'proceso_texto': 'Por confirmar',
            'quien': quien,
            'checkin_id': 12,
            'codigo': 'CLL-00012',
            'juego_id': 7,
            'juego_codigo': 'LLV-00007',
            'ubicacion': 'Tienda Maturín Centro',
            'direccion': 'Av. Bolívar, local 4',
            'resultado': 'regular',
            'resultado_texto': 'Regular',
            'color': '#b45309',
            'puertas': 3,
            'bien': 2,
            'regular': 1,
            'mal': 0,
            'por': 'Jesús Ruiz',
            'fecha': '11/11/2026',
            'hora': '10:32 am',
            'observacion': 'Todo en orden salvo la reja',
            'fallas': [
              {'puerta': 'Reja', 'estado': 'regular', 'estado_texto': 'Regular', 'obs': 'Cuesta abrir'},
            ],
            'fotos': [
              for (var i = 0; i < fotos; i++) {'p': 'Puerta $i', 'foto': 'uploads/checkin_llaves/cll_12_p$i.jpg'},
            ],
            'fotos_total': 3,
            'link': '/chat/mi-panel/checkin-llaves?desde=ficha&ver=12',
          },
        });

    FichaAccion juego({String evento = 'juego_editado', List<String> cambios = const ['Ubicación: Tienda → Tienda Maturín Centro']}) => FichaAccion.fromJson({
          'clave': 'checkin_llaves',
          'entidad_tipo': 'llaves_juego',
          'entidad_id': 7,
          'snapshot': {
            'titulo': 'Juego de llaves',
            'evento': evento,
            'evento_label': 'Juego de llaves editado',
            'quien': 'Jesús Ruiz',
            'juego_id': 7,
            'codigo': 'LLV-00007',
            'ubicacion': 'Tienda Maturín Centro',
            'direccion': 'Av. Bolívar, local 4',
            'llaves': 4,
            'puertas': 3,
            'foto': 'uploads/checkin_llaves/llv_7_juego.jpg',
            'nombres_puertas': ['Santamaría principal', 'Reja', 'Oficina'],
            if (cambios.isNotEmpty) 'cambios': cambios,
            'por': 'Jesús Ruiz',
            'fecha': '11/11/2026',
            'hora': '10:40 am',
            'link': '/chat/mi-panel/checkin-llaves?desde=ficha&juego=7',
          },
        });

    Future<void> verla(WidgetTester tester, FichaAccion f, {Api? api}) => pintar(
          tester,
          Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api ?? Api())))),
        );

    testWidgets('el checkin recién hecho: resultado, puertas, fotos, lo que falla y su paso', (tester) async {
      await verla(tester, checkin());
      expect(find.text('Checkin de llaves'), findsOneWidget);
      expect(find.text('Regular'), findsOneWidget);
      expect(find.text('Tienda Maturín Centro'), findsOneWidget);
      expect(find.text('3 puertas · 2 bien · 1 regular'), findsOneWidget, reason: 'lo que es cero no se dice');
      expect(find.byKey(const ValueKey('eqk_foto_2')), findsOneWidget);
      expect(find.text('⏳ Falta la confirmación de Dirección'), findsOneWidget);
      expect(find.text('⚠️ Reja · Regular — Cuesta abrir'), findsOneWidget);
      expect(find.text('Todo en orden salvo la reja'), findsOneWidget);
      expect(find.text('LLV-00007'), findsOneWidget);
      expect(find.text('11/11/2026, 10:32 am'), findsOneWidget);
      expect(find.text('Ver el checkin'), findsOneWidget);
    });

    testWidgets('las de los pasos siguientes son cortas', (tester) async {
      await verla(tester, checkin(evento: 'por_verificar', quien: 'Marcos', fotos: 0));
      expect(find.text('⏳ Falta la verificación de presidencia'), findsOneWidget);
      expect(find.text('Confirmado por Marcos'), findsOneWidget);
      expect(find.text('⚠️ Reja · Regular — Cuesta abrir'), findsNothing);
      expect(find.text('Todo en orden salvo la reja'), findsNothing);
      expect(find.text('3 fotos'), findsOneWidget, reason: 'no se repiten, pero se dice cuántas tiene');

      await verla(tester, checkin(evento: 'terminada', quien: 'Henry'));
      expect(find.text('✅ Terminado'), findsOneWidget);
      expect(find.text('Verificado por Henry'), findsOneWidget);
      expect(find.byKey(const ValueKey('eqk_foto_0')), findsNothing, reason: 'la corta no lleva fotos');
    });

    testWidgets('«Ver el checkin» abre su detalle de Mi panel', (tester) async {
      final pedidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'ok': false, 'msg': 'No'}, 404);
      }));
      await verla(tester, checkin(fotos: 0), api: api);
      await tester.tap(find.byKey(const ValueKey('ficha_ver_checkin_llaves')));
      await tester.pumpAndSettle();
      expect(pedidas.single, endsWith('/mi-panel/checkin-llaves/12'));
    });

    testWidgets('el juego: lo que tiene, sus puertas, lo que cambió, y «Ver el juego» lo abre', (tester) async {
      final pedidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'ok': false, 'msg': 'No'}, 404);
      }));
      await verla(tester, juego(evento: 'juego_nuevo', cambios: const []));
      expect(find.text('Registrado'), findsOneWidget);
      expect(find.text('Lo que cambió'), findsNothing);

      await verla(tester, juego(), api: api);
      expect(find.text('Juego de llaves'), findsOneWidget);
      expect(find.text('Editado'), findsOneWidget);
      expect(find.text('🔑 4 llaves · 3 puertas'), findsOneWidget);
      expect(find.text('🚪 Reja'), findsOneWidget);
      expect(find.text('Lo que cambió'), findsOneWidget);
      expect(find.text('Ubicación: Tienda → Tienda Maturín Centro'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ficha_ver_juego_llaves')));
      await tester.pumpAndSettle();
      expect(pedidas.single, endsWith('/mi-panel/checkin-llaves/juegos/7'));
    });
  });
}
