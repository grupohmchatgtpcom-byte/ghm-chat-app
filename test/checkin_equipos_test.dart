import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/checkin_equipos_estado.dart';
import 'package:chat_ghm/estado/equipo_formulario_estado.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/modelos/util.dart';
import 'package:chat_ghm/pantallas/checkin_equipos.dart';
import 'package:chat_ghm/pantallas/checkin_equipos_panel.dart';
import 'package:chat_ghm/pantallas/equipo_formulario.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// «Checkin de equipos» (app 0.9.18, 4 nov 2026), contra lo que devuelven `CheckinEquiposAppController`,
// `EnMiPanel::cuestionario`, `lista`, `detalle`, `equipo` y `CheckinTelefonosController::guardar`
// (`CheckinEquiposAppTest` en el servidor).

Map<String, dynamic> equipoJson(int id, String nombre, {String tipo = 'laptop'}) => {
      'id': id,
      'tipo': tipo,
      'tipo_nombre': tipo == 'laptop' ? 'Laptop' : 'Teléfono',
      'nombre': nombre,
      'codigo': 'ACT-$id',
      'serie': 'S$id',
      'linea': '',
      'foto': null,
      'auditorias': 0,
      'ultima': null,
    };

Map<String, dynamic> inicioJson() => {
      'ok': true,
      'personas': [
        {
          'id': 1,
          'nombre': 'María Pérez',
          'cargo': 'Vendedora',
          'foto': null,
          'equipos': [equipoJson(10, 'Dell Latitude')],
        },
        {
          'id': 2,
          'nombre': 'Jose Gómez',
          'cargo': 'Chofer',
          'foto': null,
          'equipos': [equipoJson(20, 'Samsung A15', tipo: 'telefono'), equipoJson(21, 'HP Pavilion')],
        },
      ],
      'escala': [
        [10, 'Excelente'],
        [8, 'Bueno'],
        [5, 'Regular'],
        [0, 'Deficiente'],
      ],
      'conv': 7,
    };

/// Una pregunta con puntos, una Sí/No, una que solo pide la foto (si [conFotos]) y una app autorizada.
Map<String, dynamic> cuestionarioJson({bool conFotos = false}) => {
      'ok': true,
      'palabra': 'Programas',
      'maximo': 40,
      'secciones': [
        {
          'seccion': '🖥️ Estado físico',
          'preguntas': [
            {'clave': 'a1', 'pregunta': 'Carcasa', 'tipo': conFotos ? 'puntos_foto' : 'puntos', 'exige_foto': conFotos},
            {'clave': 'a2', 'pregunta': '¿Enciende?', 'tipo': 'sino', 'exige_foto': false},
          ],
        },
        if (conFotos)
          {
            'seccion': '📷 Evidencias',
            'preguntas': [
              {'clave': 'b1', 'pregunta': 'Foto frontal', 'tipo': 'foto', 'exige_foto': true},
            ],
          },
      ],
      'apps': [
        {'nombre': 'Correo', 'clave': 'c1'},
      ],
    };

/// Una auditoría ya contestada, sin borrador.
CheckinEquiposEstado contestada(Api api, {bool conFotos = false, int conv = 0}) {
  final e = CheckinEquiposEstado(api, conv: conv)..equipo = equipoJson(10, 'Dell Latitude');
  e.leerCuestionario(cuestionarioJson(conFotos: conFotos));
  for (final p in e.pasos) {
    if (p.puntuable) e.marcar(p, 10);
    e.escribir(p, 'Sin novedad');
  }
  return e;
}

Future<void> pintar(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

void main() {
  test('la herramienta y su ficha son nativas', () {
    expect(herramientasNativas, contains('checkin_equipos'));
    final f = FichaAccion.fromJson({'clave': 'checkin_equipos', 'entidad_tipo': 'checkin_equipo', 'entidad_id': 5, 'snapshot': <String, dynamic>{}});
    expect(tipoDeFicha(f), TipoFicha.checkinEquipo);
  });

  group('las preguntas', () {
    test('van en orden, sin el emoji de la sección, y las apps al final', () {
      final e = CheckinEquiposEstado(Api())..leerCuestionario(cuestionarioJson(conFotos: true));
      expect(e.pasos.map((p) => p.clave), ['a1', 'a2', 'b1', 'c1']);
      expect(e.pasos.first.seccion, 'Estado físico');
      expect(e.pasos.last.app, isTrue);
      expect(e.pasos.last.seccion, 'Programas autorizados');
      expect(e.secciones.map((s) => s.n), [2, 1, 1]);
    });

    test('todo es obligatorio: marcar, la foto y la observación, en ese orden', () {
      final e = CheckinEquiposEstado(Api())..leerCuestionario(cuestionarioJson(conFotos: true));
      final p = e.pasos.first;
      expect(e.faltaDe(p), 'Marca cómo está.');
      e.marcar(p, 8);
      expect(e.faltaDe(p), 'Falta la foto.');
      e.fotos[p.clave] = File('foto.jpg');
      expect(e.faltaDe(p), 'Falta la observación.');
      e.escribir(p, '   ');
      expect(e.faltaDe(p), 'Falta la observación.', reason: 'con espacios no hay observación');
      e.escribir(p, 'Detalle menor');
      expect(e.completa(p), isTrue);

      final foto = e.pasos[2];
      expect(foto.puntuable, isFalse);
      expect(e.puntosDe(foto), 0, reason: 'sin foto vale cero');
      e.fotos[foto.clave] = File('foto.jpg');
      expect(e.puntosDe(foto), 10);
    });

    test('cambiar el puntaje quita la frase de otro puntaje, pero no lo escrito a mano', () {
      final e = CheckinEquiposEstado(Api())..leerCuestionario(cuestionarioJson());
      final p = e.pasos.first;
      expect(e.frasesDe(p), isEmpty, reason: 'sin marcar no hay frases');
      e.marcar(p, 10);
      expect(e.frasesDe(p), contains('Cumple'));
      e.escribir(p, 'Cumple');
      e.marcar(p, 5);
      expect(e.obs[p.clave], isNull);
      e.escribir(p, 'Tiene un golpe en la esquina');
      e.marcar(p, 0);
      expect(e.obs[p.clave], 'Tiene un golpe en la esquina');
      expect(e.frasesDe(e.pasos.last), isEmpty);
      e.marcar(e.pasos.last, 8);
      expect(e.frasesDe(e.pasos.last), ['Instalada']);
    });

    test('lo no autorizado lleva foto y observación', () {
      final e = CheckinEquiposEstado(Api());
      expect(e.agregarNoAutorizado('   '), isFalse);
      expect(e.agregarNoAutorizado('Juego'), isTrue);
      expect(e.faltaNoAutorizados(), 'Falta la foto de «Juego».');
      e.noAutorizados.first.foto = File('foto.jpg');
      expect(e.faltaNoAutorizados(), 'Falta la observación de «Juego».');
      e.escribirNoAutorizado(e.noAutorizados.first, 'Instalada sin autorización');
      expect(e.faltaNoAutorizados(), isNull);
    });

    test('el color del porcentaje es el de `Checkin::color`', () {
      expect(colorDePct(85), '#16a34a');
      expect(colorDePct(84), '#2563eb');
      expect(colorDePct(70), '#2563eb');
      expect(colorDePct(50), '#d97706');
      expect(colorDePct(49), '#dc2626');
    });

    test('busca sin mirar los acentos, también por el equipo', () {
      final e = CheckinEquiposEstado(Api())..leer(inicioJson());
      expect(e.personasCon('maria').map((p) => p['id']), [1]);
      expect(e.personasCon('SAMSUNG').map((p) => p['id']), [2]);
      expect(e.personasCon('act-21').map((p) => p['id']), [2]);
      expect(e.personasCon('nadie'), isEmpty);
    });
  });

  group('enviar', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('eqk'));
    tearDown(() => tmp.deleteSync(recursive: true));

    File archivo(String nombre) => File('${tmp.path}/$nombre')..writeAsBytesSync(List.filled(2000, 7));

    test('los campos son los del formulario web', () {
      final e = contestada(Api(), conFotos: true, conv: 7)
        ..agregarNoAutorizado('Juego')
        ..escribirFinal('  Revisado  ');
      e.escribirNoAutorizado(e.noAutorizados.first, 'Se desinstaló en la revisión');
      final c = e.camposDelEnvio('LOTE');
      expect(c['telefono_id'], '10');
      expect(c['finalizar'], '1');
      expect(c['conv'], '7');
      expect(c['observacion_final'], 'Revisado');
      expect(c['puntos[a1]'], '10');
      expect(c['obs[a1]'], 'Sin novedad');
      expect(c.containsKey('puntos[b1]'), isFalse, reason: 'la de foto no se marca');
      expect(c['obs[b1]'], 'Sin novedad');
      expect(c['apps[c1]'], '10');
      expect(c['apps_obs[c1]'], 'Sin novedad');
      expect(c.containsKey('puntos[c1]'), isFalse);
      expect(c['apps_no_aut_nombre[1]'], 'Juego');
      expect(c['apps_no_aut_obs[1]'], 'Se desinstaló en la revisión');
      expect(c['fotos_lote'], 'LOTE');
    });

    test('la clave del lote es la que acepta `LoteDeFotos::valido`', () {
      final a = CheckinEquiposEstado.nuevoLote();
      expect(RegExp(r'^[A-Za-z0-9_-]{16,64}$').hasMatch(a), isTrue);
      expect(a, isNot(CheckinEquiposEstado.nuevoLote()));
    });

    test('las fotos van antes y por tandas de 10, y al guardar se publica', () async {
      final pedidos = <String>[];
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add(cuerpo);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': 10});
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'TCH-9', 'pct': 95, 'color': '#16a34a', 'estado': 'Excelente'});
      }));
      final e = CheckinEquiposEstado(api)..equipo = equipoJson(10, 'Dell Latitude');
      final preguntas = [
        for (var i = 0; i < 12; i++) {'clave': 'p$i', 'pregunta': 'Foto $i', 'tipo': 'foto', 'exige_foto': true},
      ];
      e.leerCuestionario({
        'palabra': 'Programas',
        'maximo': 120,
        'secciones': [
          {'seccion': 'Evidencias', 'preguntas': preguntas},
        ],
        'apps': [],
      });
      for (final p in e.pasos) {
        e.fotos[p.clave] = archivo('${p.clave}.jpg');
        e.escribir(p, 'Evidencia tomada');
      }
      e.agregarNoAutorizado('Juego');
      e.noAutorizados.first
        ..foto = archivo('juego.jpg')
        ..obs = 'Instalada sin autorización';

      expect(await e.enviar(), isNull);
      expect(pedidos.length, 3, reason: '13 fotos: dos tandas y el guardado');
      expect(RegExp('name="foto\\[').allMatches(pedidos[0]).length, 10);
      expect(RegExp('name="foto\\[').allMatches(pedidos[1]).length, 2);
      expect(pedidos[1], contains('name="noaut[1]"'));
      expect(pedidos[2], isNot(contains('solo_fotos_lote')));
      expect(pedidos[2], contains('name="telefono_id"'));
      final lote = RegExp('name="fotos_lote"\\r\\n\\r\\n(\\S+)').firstMatch(pedidos[0])?.group(1);
      expect(lote, isNotNull);
      expect(pedidos[2], contains(lote), reason: 'el guardado recoge el mismo lote');
      expect(e.fase, FaseAuditoria.listo);
      expect(e.hecho?['codigo'], 'TCH-9');
    });

    test('reintentar no repite las fotos que ya llegaron, y lo respondido sigue ahí', () async {
      final pedidos = <String>[];
      var sinRed = true;
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add(cuerpo);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'ok': true, 'fotos': 2});
        if (sinRed) throw http.ClientException('sin red');
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'TCH-9', 'pct': 95, 'color': '#16a34a', 'estado': 'Excelente'});
      }));
      final e = contestada(api, conFotos: true);
      e.fotos['a1'] = archivo('a1.jpg');
      e.fotos['b1'] = archivo('b1.jpg');

      expect(await e.enviar(), contains('Sin conexión'));
      expect(e.enviando, isFalse);
      expect(e.fase, isNot(FaseAuditoria.listo));
      expect(e.puntos['a1'], 10);

      sinRed = false;
      pedidos.clear();
      expect(await e.enviar(), isNull);
      expect(pedidos.length, 1, reason: 'las fotos ya estaban arriba: solo el guardado');
    });

    test('lo que falta devuelve a esa pregunta sin mandar nada', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson({});
      }));
      final e = contestada(api);
      e.obs.remove('a2');
      expect(await e.enviar(), 'Falta la observación.');
      expect(e.fase, FaseAuditoria.pregunta);
      expect(e.paso?.clave, 'a2');
      expect(pedidos, 0);
    });

    test('el error del servidor se dice tal cual', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'error': 'Falta la foto de evidencia de «Carcasa».'}, 422)));
      final e = contestada(api);
      expect(await e.enviar(), 'Falta la foto de evidencia de «Carcasa».');
      expect(e.fase, isNot(FaseAuditoria.listo));
    });
  });

  group('el borrador', () {
    late Directory tmp;
    late AlmacenEnMemoria local;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('eqkb');
      Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
      local = AlmacenEnMemoria();
    });
    tearDown(() {
      Borrador.carpetaDePrueba = null;
      tmp.deleteSync(recursive: true);
    });

    Api apiCon(Map<String, dynamic> cuestionario) => Api(cliente: MockClient((r) async => respuestaJson(cuestionario)));

    Future<void> asentar() => Future<void>.delayed(const Duration(milliseconds: 60));

    test('al volver a ese equipo sigue donde iba, con sus fotos, y es de ese equipo', () async {
      final cam = File('${tmp.path}/camara.jpg')..writeAsBytesSync([1, 2, 3]);
      final api = apiCon(cuestionarioJson(conFotos: true));
      final a = CheckinEquiposEstado(api, local: local, miId: 35);
      await a.elegirEquipo(equipoJson(10, 'Dell Latitude'));
      expect(a.medias, isNull);
      a.siguiente();
      final p = a.pasos.first;
      a.marcar(p, 8);
      await a.ponerFoto(p, cam);
      a.escribir(p, 'Detalle menor');
      expect(a.siguiente(), isNull);
      a.agregarNoAutorizado('Juego');
      a.cerrar();
      await asentar();

      // La copia es de la app: la de la cámara puede borrarla Android.
      cam.deleteSync();
      final b = CheckinEquiposEstado(api, local: local, miId: 35);
      await b.elegirEquipo(equipoJson(10, 'Dell Latitude'));
      expect(b.medias, 1);
      expect(b.fase, FaseAuditoria.inicio);
      expect(b.i, 1, reason: 'sigue en la pregunta donde iba');
      expect(b.puntos['a1'], 8);
      expect(b.obs['a1'], 'Detalle menor');
      expect(b.fotos['a1']?.existsSync(), isTrue);
      expect(b.noAutorizados.single.nombre, 'Juego');

      final otro = CheckinEquiposEstado(api, local: local, miId: 35);
      await otro.elegirEquipo(equipoJson(11, 'Otro'));
      expect(otro.medias, isNull);
      expect(otro.puntos, isEmpty);

      final otraPersona = CheckinEquiposEstado(api, local: local, miId: 36);
      await otraPersona.elegirEquipo(equipoJson(10, 'Dell Latitude'));
      expect(otraPersona.medias, isNull, reason: 'el borrador es de quien lo hizo');
    });

    test('«Empezar de cero» lo borra, y enviar también', () async {
      var guardada = false;
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'GET') return respuestaJson(cuestionarioJson());
        guardada = true;
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'TCH-9', 'pct': 95, 'color': '#16a34a', 'estado': 'Excelente'});
      }));
      Future<CheckinEquiposEstado> abrir() async {
        final e = CheckinEquiposEstado(api, local: local, miId: 35);
        await e.elegirEquipo(equipoJson(10, 'Dell Latitude'));
        return e;
      }

      final a = await abrir();
      a.marcar(a.pasos.first, 10);
      a.cerrar();
      await asentar();
      final b = await abrir();
      expect(b.medias, 0, reason: 'a medias aunque ninguna esté completa: no se pierde lo marcado');
      await b.empezarDeCero();
      expect(b.medias, isNull);
      expect(b.puntos, isEmpty);
      b.cerrar();
      await asentar();
      expect((await abrir()).medias, isNull);

      final c = await abrir();
      for (final p in c.pasos) {
        if (p.puntuable) c.marcar(p, 10);
        c.escribir(p, 'Sin novedad');
      }
      expect(await c.enviar(), isNull);
      expect(guardada, isTrue);
      c.cerrar();
      await asentar();
      expect((await abrir()).medias, isNull, reason: 'lo enviado no vuelve como «a medias»');
    });
  });

  group('la pantalla', () {
    Api apiDeAuditoria({void Function(http.Request)? alGuardar}) => Api(cliente: MockClient((r) async {
          if (r.url.path.endsWith('/checkin-equipos/inicio')) return respuestaJson(inicioJson());
          if (r.url.path.contains('/checkin-equipos/equipo/')) return respuestaJson(cuestionarioJson());
          alGuardar?.call(r);
          return respuestaJson({'success': true, 'id': 9, 'codigo': 'TCH-9', 'pct': 95, 'color': '#16a34a', 'estado': 'Excelente'});
        }));

    /// Marca y elige la primera frase; la pregunta pasa sola.
    Future<void> contestar(WidgetTester tester, int puntos, String frase) async {
      await tester.tap(find.byKey(ValueKey('eq_p_$puntos')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('eq_frase_$frase')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    testWidgets('de la persona a enviar, y devuelve el aviso', (tester) async {
      String? resultado;
      http.Request? guardado;
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  resultado = await Navigator.of(context).push<String>(MaterialPageRoute<String>(
                    builder: (_) => CheckinEquiposPantalla(estado: CheckinEquiposEstado(apiDeAuditoria(alGuardar: (r) => guardado = r), conv: 7)),
                  ));
                },
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.text('¿A quién le auditas el equipo?'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('eq_buscar')), 'maria');
      await tester.pumpAndSettle();
      expect(find.text('Jose Gómez'), findsNothing);

      // Con un solo equipo, directo a él.
      await tester.tap(find.byKey(const ValueKey('eq_persona_1')));
      await tester.pumpAndSettle();
      expect(find.text('Dell Latitude'), findsOneWidget);
      expect(find.text('Empezar la auditoría'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_seguir')));
      await tester.pumpAndSettle();

      // Sin marcar no pasa, y dice qué falta.
      expect(find.text('Carcasa'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_seguir')));
      await tester.pump();
      expect(find.text('Marca cómo está.'), findsOneWidget);
      await tester.pumpAndSettle();

      await contestar(tester, 10, 'Cumple');
      expect(find.text('¿Enciende?'), findsOneWidget);
      expect(find.byKey(const ValueKey('eq_p_8')), findsNothing, reason: 'Sí/No: dos botones');
      await contestar(tester, 10, 'Sin novedad');
      expect(find.text('Correo'), findsOneWidget);
      await contestar(tester, 8, 'Instalada');

      expect(find.text('¿Encontraste programas no autorizados?'), findsOneWidget);
      expect(find.text('No encontré nada'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_seguir')));
      await tester.pumpAndSettle();

      expect(find.text('Revisa y envía'), findsOneWidget);
      expect(find.text('Enviar auditoría'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_seguir')));
      await tester.pumpAndSettle();

      expect(find.text('95 %'), findsOneWidget);
      expect(find.textContaining('El resumen quedó en el chat'), findsOneWidget);
      expect(utf8.decode(guardado!.bodyBytes, allowMalformed: true), contains('name="conv"'));
      await tester.tap(find.byKey(const ValueKey('eq_listo')));
      await tester.pumpAndSettle();
      expect(resultado, 'Auditoría TCH-9 enviada.');
    });

    testWidgets('con dos equipos pregunta cuál, y el «atrás» retrocede dentro', (tester) async {
      await pintar(tester, CheckinEquiposPantalla(estado: CheckinEquiposEstado(apiDeAuditoria())));
      await tester.tap(find.byKey(const ValueKey('eq_persona_2')));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuál equipo?'), findsOneWidget);
      expect(find.text('Jose Gómez tiene 2 asignados.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_equipo_21')));
      await tester.pumpAndSettle();
      expect(find.text('HP Pavilion'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuál equipo?'), findsOneWidget);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(find.text('¿A quién le auditas el equipo?'), findsOneWidget);
    });

    testWidgets('el índice lleva a cualquier pregunta', (tester) async {
      await pintar(tester, CheckinEquiposPantalla(estado: CheckinEquiposEstado(apiDeAuditoria())));
      await tester.tap(find.byKey(const ValueKey('eq_persona_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('eq_seguir')));
      await tester.pumpAndSettle();
      expect(find.text('0/3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_cuenta')));
      await tester.pumpAndSettle();
      expect(find.text('Todas las preguntas'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_fila_2')));
      await tester.pumpAndSettle();
      expect(find.text('Todas las preguntas'), findsNothing);
      expect(find.text('Correo'), findsOneWidget);
    });

    testWidgets('sin nadie con equipo lo dice, y un equipo que no se puede auditar también', (tester) async {
      final vacia = Api(cliente: MockClient((r) async => respuestaJson({'ok': true, 'personas': [], 'escala': [], 'conv': 0})));
      await pintar(tester, CheckinEquiposPantalla(estado: CheckinEquiposEstado(vacia)));
      expect(find.text('Nadie tiene un equipo asignado'), findsOneWidget);

      await pintar(tester, CheckinEquiposPantalla(key: const ValueKey('otra'), estado: CheckinEquiposEstado(apiDeAuditoria(), equipoInicial: 999)));
      expect(find.text('Ese equipo no se puede auditar: tiene que estar activo y tener responsable, o estar instalado en un vehículo.'), findsOneWidget);
    });
  });

  group('Mi panel', () {
    Map<String, dynamic> inicioPanel({bool equipos = true}) => {
          'ok': true,
          'puede_hacer': true,
          've_lista': true,
          've_equipos': equipos,
          'puede_gestionar': true,
          'procesos': [
            {'clave': 'borrador', 'texto': 'Borrador', 'falta': 'Sin finalizar'},
            {'clave': 'por_confirmar', 'texto': 'Por confirmar', 'falta': 'Falta Dirección'},
            {'clave': 'por_verificar', 'texto': 'Por verificar', 'falta': 'Falta presidencia'},
            {'clave': 'terminada', 'texto': 'Terminada', 'falta': 'Verificada por presidencia'},
          ],
          'tipos': [
            {'clave': 'telefono', 'nombre': 'Teléfonos'},
            {'clave': 'laptop', 'nombre': 'Laptops'},
          ],
        };

    Map<String, dynamic> fila() => {
          'id': 5,
          'codigo': 'TCH-5',
          'fecha': '04/11/2026',
          'hora': '9:10 am',
          'colaborador': 'María Pérez',
          'cargo': 'Vendedora',
          'cara': null,
          'equipo': 'Dell Latitude',
          'tipo': 'laptop',
          'tipo_nombre': 'Laptop',
          'pct': 92,
          'color': '#16a34a',
          'total': 92,
          'maximo': 100,
          'estado': 'Excelente',
          'proceso': 'por_confirmar',
          'proceso_texto': 'Por confirmar',
          'proceso_falta': 'Falta Dirección',
          'hechos': 1,
        };

    Map<String, dynamic> detalle({bool confirmar = true, String proceso = 'por_confirmar', String texto = 'Por confirmar'}) => {
          ...fila(),
          'proceso': proceso,
          'proceso_texto': texto,
          'codigo_activo': 'ACT-10',
          'serie': 'S10',
          'linea': '',
          'serial_rotulo': 'Serial',
          'inspector': 'Jesus Ruiz',
          'observacion_final': 'Todo bien',
          'pasos': [
            {'titulo': 'Auditoría', 'hecho': true, 'quien': 'Jesus Ruiz', 'cuando': '04/11/2026 9:10 am'},
            {'titulo': 'Confirmación por Dirección', 'hecho': !confirmar, 'quien': confirmar ? '' : 'Marcos', 'cuando': ''},
            {'titulo': 'Verificación por presidencia', 'hecho': false, 'quien': '', 'cuando': ''},
          ],
          'puede_confirmar': confirmar,
          'puede_verificar': false,
          'secciones': [
            {
              'seccion': 'Estado físico',
              'obtenidos': 8,
              'maximo': 10,
              'prohibidas': false,
              'respuestas': [
                {'pregunta': 'Carcasa', 'puntos': 8, 'observacion': 'Detalle menor', 'foto': null, 'prohibida': false},
              ],
            },
            {
              'seccion': 'Programas no autorizados encontrados',
              'obtenidos': 0,
              'maximo': 10,
              'prohibidas': true,
              'respuestas': [
                {'pregunta': 'PROGRAMA NO AUTORIZADO: Juego', 'puntos': 0, 'observacion': 'Instalado', 'foto': null, 'prohibida': true},
              ],
            },
          ],
        };

    Api apiDelPanel(List<String> rutas) => Api(cliente: MockClient((r) async {
          rutas.add('${r.method} ${r.url.path}?${r.url.query}');
          final p = r.url.path;
          if (p.endsWith('/inicio')) return respuestaJson(inicioPanel());
          if (p.endsWith('/datos')) {
            return respuestaJson({
              'filas': [fila()],
              'mas': false,
              'cuentas': {'borrador': 0, 'por_confirmar': 1, 'por_verificar': 0, 'terminada': 0},
              'total': 1,
            });
          }
          if (p.endsWith('/checkin-equipos/equipos')) {
            return respuestaJson({
              'filas': [
                {'id': 10, 'tipo': 'laptop', 'tipo_nombre': 'Laptop', 'nombre': 'Dell Latitude', 'codigo': 'ACT-10', 'serie': 'S10', 'estado': 'activo', 'estado_texto': 'Activo', 'responsable': 'María Pérez', 'cargo': 'Vendedora', 'foto': null, 'auditable': true, 'auditorias': 1, 'ultima': {'fecha': '04/11/2026', 'pct': 92, 'color': '#16a34a'}},
              ],
            });
          }
          if (p.contains('/equipos/')) {
            return respuestaJson({
              'id': 10, 'tipo': 'laptop', 'tipo_nombre': 'Laptop', 'nombre': 'Dell Latitude', 'codigo': 'ACT-10', 'serie': 'S10', 'estado': 'activo', 'estado_texto': 'Activo', 'responsable': 'María Pérez', 'cargo': 'Vendedora', 'foto': null, 'auditable': true, 'editable': true,
              'datos': [
                ['Serial', 'S10'],
                ['Procesador', 'i5'],
              ],
              'trae': [
                {'nombre': 'Cargador', 'detalle': 'Original', 'estado': 'Bueno'},
              ],
              'apps': ['Correo'],
              'palabra': 'Programas',
              'fotos': [],
              'observaciones': 'Con funda',
              'auditorias': [fila()],
            });
          }
          if (p.endsWith('/confirmar')) return respuestaJson({'ok': true, 'auditoria': detalle(confirmar: false, proceso: 'por_verificar', texto: 'Por verificar')});
          return respuestaJson(detalle());
        }));

    test('la sección y su número llegan del panel', () {
      final p = MiPanel.fromJson({
        'datos': {
          'secciones': {'checkin_equipos': true},
        },
        'checkin_equipos_por_hacer': 3,
      });
      expect(p.ve('checkin_equipos'), isTrue);
      expect(p.checkinEquiposPorHacer, 3);
    });

    testWidgets('lista con sus números, filtra por paso y por tipo', (tester) async {
      final rutas = <String>[];
      await pintar(tester, CheckinEquiposPanelPantalla(api: apiDelPanel(rutas)));
      expect(find.text('María Pérez'), findsOneWidget);
      expect(find.text('92 %'), findsOneWidget);
      expect(find.text('Nueva auditoría'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ce_proceso_por_confirmar')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('proceso=por_confirmar'));
      await tester.ensureVisible(find.byKey(const ValueKey('ce_tipo_laptop')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ce_tipo_laptop')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('tipo=laptop'));
    });

    testWidgets('la pestaña Equipos y la ficha del equipo', (tester) async {
      await pintar(tester, CheckinEquiposPanelPantalla(api: apiDelPanel([])));
      await tester.tap(find.byKey(const ValueKey('ce_tab_Equipos')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ce_equipo_10')));
      await tester.pumpAndSettle();
      expect(find.text('Procesador'), findsOneWidget);
      expect(find.text('Lo que trae'), findsOneWidget);
      expect(find.text('Programas autorizados'), findsOneWidget);
      expect(find.byKey(const ValueKey('ce_editar')), findsOneWidget);
      expect(find.byKey(const ValueKey('ce_auditar')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Auditorías (1)'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Auditorías (1)'), findsOneWidget);
    });

    testWidgets('el responsable que salió sale en rojo, y el equipo se desincorpora con confirmación', (tester) async {
      final rutas = <String>[];
      var desincorporado = false;
      Map<String, dynamic> equipo() => {
            'id': 10, 'tipo': 'laptop', 'tipo_nombre': 'Laptop', 'nombre': 'Dell Latitude', 'codigo': 'ACT-10', 'estado': desincorporado ? 'desincorporado' : 'activo',
            'estado_texto': desincorporado ? 'Desincorporado' : 'Activo', 'responsable': 'María Pérez', 'cargo': 'Vendedora', 'foto': null, 'editable': !desincorporado,
            'auditable': false, 'debe_cambiar': !desincorporado, 'responsable_estado': 'Egreso', 'puede_desincorporar': !desincorporado, 'datos': [], 'trae': [], 'apps': [],
            'fotos': [], 'observaciones': '', 'auditorias': [],
          };
      final api = Api(cliente: MockClient((r) async {
        rutas.add('${r.method} ${r.url.path}');
        final p = r.url.path;
        if (p.endsWith('/inicio')) return respuestaJson(inicioPanel());
        if (p.endsWith('/datos')) return respuestaJson({'filas': [], 'mas': false, 'cuentas': {}, 'total': 0});
        if (p.endsWith('/desincorporar')) {
          desincorporado = true;
          return respuestaJson({'ok': true, 'msg': 'Equipo desincorporado.', 'equipo': equipo()});
        }
        if (p.endsWith('/checkin-equipos/equipos')) return respuestaJson({'filas': [equipo()]});
        return respuestaJson(equipo());
      }));
      await pintar(tester, CheckinEquiposPanelPantalla(api: api));
      await tester.tap(find.byKey(const ValueKey('ce_tab_Equipos')));
      await tester.pumpAndSettle();
      expect(find.text('Debe cambiar de colaborador: Egreso'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ce_equipo_10')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ce_alerta')), findsOneWidget);
      expect(find.text('María Pérez figura como Egreso.'), findsOneWidget);
      expect(find.byKey(const ValueKey('ce_cambiar')), findsOneWidget, reason: 'editable: lleva a cambiarlo');

      await tester.tap(find.byKey(const ValueKey('ce_desincorporar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Desincorporar Dell Latitude por dañado? Sale del inventario activo y ya no se audita.'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(rutas.where((r) => r.endsWith('/desincorporar')), isEmpty, reason: 'sin confirmar no se toca nada');

      await tester.tap(find.byKey(const ValueKey('ce_desincorporar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ce_desincorporar_si')));
      await tester.pumpAndSettle();
      expect(rutas.where((r) => r == 'POST /api/chat/v1/mi-panel/checkin-equipos/equipos/10/desincorporar'), hasLength(1));
      expect(find.byKey(const ValueKey('ce_desincorporar')), findsNothing, reason: 'la ficha se pone al día');
      expect(find.byKey(const ValueKey('ce_alerta')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('confirmar por Dirección actualiza la auditoría y avisa a la lista', (tester) async {
      var cambio = 0;
      final rutas = <String>[];
      await pintar(tester, AuditoriaEquipoPantalla(api: apiDelPanel(rutas), id: 5, alCambiar: () => cambio++));
      expect(find.text('TCH-5'), findsOneWidget);
      expect(find.text('Confirmación por Dirección'), findsOneWidget);
      expect(find.text('Pendiente'), findsNWidgets(2));
      expect(find.text('Confirmar por Dirección'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ce_confirmar')));
      await tester.pump();
      await tester.pump();
      expect(rutas.last, contains('POST'));
      expect(rutas.last, contains('/5/confirmar'));
      expect(cambio, 1);
      expect(find.text('Por verificar'), findsOneWidget);
      expect(find.text('Confirmar por Dirección'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('la guardada sin finalizar se cierra desde su detalle', (tester) async {
      final rutas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        rutas.add('${r.method} ${r.url.path}');
        final d = {...detalle(confirmar: false), 'puede_confirmar': false, 'puede_finalizar': r.method == 'GET'};
        return respuestaJson(r.method == 'GET' ? d : {'ok': true, 'auditoria': d});
      }));
      await pintar(tester, AuditoriaEquipoPantalla(api: api, id: 5));
      expect(find.text('Finalizar auditoría'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ce_finalizar')));
      await tester.pump();
      await tester.pump();
      expect(rutas.last, endsWith('/5/finalizar'));
      expect(find.text('Finalizar auditoría'), findsNothing);
      await tester.pumpAndSettle();
    });

    testWidgets('en Equipos, quien gestiona registra uno nuevo', (tester) async {
      await pintar(tester, CheckinEquiposPanelPantalla(api: apiDelPanel([])));
      expect(find.byKey(const ValueKey('ce_nuevo_equipo')), findsNothing, reason: 'en Auditorías no');
      await tester.tap(find.byKey(const ValueKey('ce_tab_Equipos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ce_nuevo_equipo')), findsOneWidget);
      expect(find.byKey(const ValueKey('ce_nueva')), findsOneWidget);
    });

    testWidgets('lo no autorizado sale marcado, sin puntos', (tester) async {
      await pintar(tester, AuditoriaEquipoPantalla(api: apiDelPanel([]), id: 5));
      await tester.scrollUntilVisible(find.text('No autorizada'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('No autorizada'), findsOneWidget);
      expect(find.text('1 encontrada'), findsOneWidget);
    });

    testWidgets('sin poder verla, dice por qué', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'message': 'Esa auditoría no existe.'}, 404)));
      await pintar(tester, AuditoriaEquipoPantalla(api: api, id: 5));
      expect(find.text('Esa auditoría no existe.'), findsOneWidget);
    });
  });

  group('lo que quedó sin terminar', () {
    late Directory tmp;
    late AlmacenEnMemoria local;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('eqkp');
      Borrador.carpetaDePrueba = Directory('${tmp.path}/borradores');
      local = AlmacenEnMemoria();
    });
    tearDown(() {
      Borrador.carpetaDePrueba = null;
      tmp.deleteSync(recursive: true);
    });

    Future<void> asentar() => Future<void>.delayed(const Duration(milliseconds: 60));

    Api api({List<Map<String, dynamic>> sinFinalizar = const []}) => Api(cliente: MockClient((r) async {
          if (r.url.path.endsWith('/inicio')) return respuestaJson({...inicioJson(), 'sin_finalizar': sinFinalizar});
          return respuestaJson(cuestionarioJson(conFotos: true));
        }));

    /// Deja a medias una auditoría del equipo 10: una pregunta marcada, sin foto ni observación.
    Future<void> dejarAMedias(Api a) async {
      final e = CheckinEquiposEstado(a, local: local, miId: 35);
      await e.abrir();
      await e.elegirPersona(aMapa(e.personas.first));
      e.siguiente();
      e.marcar(e.pasos.first, 8);
      e.cerrar();
      await asentar();
    }

    test('sale al abrir, aunque ninguna pregunta esté completa', () async {
      final a = api();
      await dejarAMedias(a);
      final e = CheckinEquiposEstado(a, local: local, miId: 35);
      await e.abrir();
      expect(e.pendientes.map((x) => x.equipoId), [10]);
      expect(e.pendientes.single.hechas, 0);
      expect(e.pendientes.single.total, 4);
      expect(aTexto(e.pendientes.single.persona['nombre']), 'María Pérez');

      final otro = CheckinEquiposEstado(a, local: local, miId: 36);
      await otro.abrir();
      expect(otro.pendientes, isEmpty, reason: 'los borradores son de quien los hizo');
    });

    test('«Continuar» va directo a la pregunta, y «Descartar» se lleva lo que había', () async {
      final a = api();
      await dejarAMedias(a);
      final e = CheckinEquiposEstado(a, local: local, miId: 35);
      await e.abrir();
      expect(await e.continuar(e.pendientes.single), isNull);
      expect(e.fase, FaseAuditoria.pregunta);
      expect(e.puntos['a1'], 8);
      e.cerrar();
      await asentar();

      final f = CheckinEquiposEstado(a, local: local, miId: 35);
      await f.abrir();
      await f.descartar(f.pendientes.single);
      expect(f.pendientes, isEmpty);
      final g = CheckinEquiposEstado(a, local: local, miId: 35);
      await g.abrir();
      expect(g.pendientes, isEmpty);
    });

    test('«hace cuánto» se lee como en la web', () {
      final ahora = DateTime(2026, 11, 4, 12);
      String h(Duration d) => haceCuanto(ahora.subtract(d), ahora);
      expect(h(const Duration(seconds: 30)), 'hace un momento');
      expect(h(const Duration(minutes: 20)), 'hace 20 min');
      expect(h(const Duration(hours: 1)), 'hace 1 hora');
      expect(h(const Duration(hours: 5)), 'hace 5 horas');
      expect(h(const Duration(hours: 30)), 'ayer');
      expect(h(const Duration(days: 3)), 'hace 3 días');
    });

    testWidgets('las dos fuentes salen encima, y debajo «Comenzar uno nuevo»', (tester) async {
      final ahora = DateTime.now().toIso8601String();
      await local.guardar('u35_borrador_checkin_equipo_10', jsonEncode({'_guardado': ahora, 'cuando': ahora, 'hechas': 3, 'total': 12, 'puntos': {'a1': 8}, 'obs': {}, 'fotos': {}, 'no_autorizados': []}));
      final e = CheckinEquiposEstado(
        api(sinFinalizar: [
          {'id': 77, 'colaborador': 'Jose Gómez', 'cara': null, 'equipo': 'HP Pavilion', 'codigo': 'TCH-77', 'fecha': '03/11/2026'},
        ]),
        local: local,
        miId: 35,
      );
      await pintar(tester, CheckinEquiposPantalla(estado: e));
      expect(find.text('Tienes 2 checkins sin terminar'), findsOneWidget);
      expect(find.byKey(const ValueKey('eq_continuar_10')), findsOneWidget);
      expect(find.byKey(const ValueKey('eq_descartar_10')), findsOneWidget);
      expect(find.textContaining('3 de 12 respondidas'), findsOneWidget);
      expect(find.text('Guardada sin finalizar · 03/11/2026'), findsOneWidget);
      expect(find.text('Comenzar uno nuevo'), findsOneWidget);
    });
  });

  group('el formulario del equipo', () {
    Map<String, dynamic> formularioJson({int id = 0}) => {
          'ok': true,
          'id': id,
          'tipo': 'laptop',
          'nombre_tipo': 'Laptop',
          'rotulo_serial': 'Serial',
          'palabra_apps': 'Programas',
          'ejemplos': ['HP', 'ThinkPad', '5CD'],
          'estados': [
            {'clave': 'activo', 'texto': 'Activo'},
            {'clave': 'mantenimiento', 'texto': 'En mantenimiento'},
          ],
          'estados_accesorio': [
            {'clave': 'bueno', 'texto': 'Bueno'},
          ],
          'valores': {'estado': 'activo', 'marca': id > 0 ? 'HP' : '', 'modelo': id > 0 ? 'ProBook' : '', 'codigo_activo': 'ACT-LAP-009', 'numero_serie': '', 'procesador': '', 'ram': '', 'sistema_operativo': '', 'almacenamiento': '', 'color': '', 'observaciones': ''},
          'apps': ['Correo'],
          'perifericos': [],
          'fotos': [
            {'campo': 'foto_frontal', 'rotulo': 'Abierta y encendida', 'pista': 'Pantalla y teclado', 'url': id > 0 ? 'https://x/uploads/f.jpg' : null},
          ],
          'accesorios': [
            {'clave': 'cargador', 'titulo': 'Cargador', 'rotulo_detalle': 'Detalles', 'ejemplo': 'ej. HP 65W', 'tiene': false, 'detalle': '', 'estado': '', 'foto': {'campo': 'foto_cargador', 'rotulo': 'Foto del cargador', 'pista': 'Opcional', 'url': null}},
          ],
          'responsable': 0,
          'responsables': [
            {'id': 4, 'nombre': 'María Pérez', 'cargo': 'Vendedora', 'foto': null},
          ],
        };

    test('los campos son los del formulario web', () {
      final e = EquipoFormularioEstado(Api())..leer(formularioJson(id: 9));
      e.responsable = 4;
      e.agregarApp('Office');
      e.agregarApp('CORREO');
      expect(e.apps, ['Correo', 'Office'], reason: 'sin repetir');
      e.accesorios.first
        ..tiene = true
        ..detalle = ' Original '
        ..estado = 'bueno';
      e.quitarFoto(e.fotos.first);
      final c = e.camposDelEnvio();
      expect(c['tipo'], 'laptop');
      expect(c['marca'], 'HP');
      expect(c['responsable_id'], '4');
      expect(c['apps_permitidas[0]'], 'Correo');
      expect(c['apps_permitidas[1]'], 'Office');
      expect(c['tiene_cargador'], '1');
      expect(c['cargador_detalles'], 'Original');
      expect(c['cargador_estado'], 'bueno');
      expect(c['quitar_foto_frontal'], '1');
      expect(c['quitar_foto_cargador'], '0');
      expect(c.containsKey('numero_linea'), isFalse, reason: 'una laptop no tiene línea');
      expect(c.containsKey('procesador'), isTrue);
    });

    test('sin marca ni modelo no sale, y lo dice', () async {
      var pedidos = 0;
      final api = Api(cliente: MockClient((r) async {
        pedidos++;
        return respuestaJson({});
      }));
      final e = EquipoFormularioEstado(api)..leer(formularioJson());
      expect(await e.guardar(), 'Falta llenar lo que está en rojo.');
      expect(e.faltaMarca, isTrue);
      expect(e.faltaModelo, isTrue);
      expect(pedidos, 0);
      e.escribir('marca', 'HP');
      expect(e.faltaMarca, isFalse);
    });

    test('el error del servidor se dice, y una foto que falló también', () async {
      final mal = Api(cliente: MockClient((r) async => respuestaJson({
            'message': 'Escribe la marca.',
            'errors': {
              'marca': ['Escribe la marca.'],
            },
          }, 422)));
      final e = EquipoFormularioEstado(mal)..leer(formularioJson(id: 9));
      expect(await e.guardar(), 'Escribe la marca.');

      final bien = Api(cliente: MockClient((r) async => respuestaJson({'success': true, 'id': 9, 'fotos_fallidas': 1})));
      final f = EquipoFormularioEstado(bien, id: 9)..leer(formularioJson(id: 9));
      expect(await f.guardar(), isNull);
      expect(f.enviado, 'Equipo guardado, pero 1 foto no se pudo guardar.');
    });

    test('al editar va a su dirección, y uno nuevo a la de crear', () async {
      final rutas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        rutas.add(r.url.path);
        return respuestaJson({'success': true, 'id': 9, 'fotos_fallidas': 0});
      }));
      await (EquipoFormularioEstado(api, id: 9)..leer(formularioJson(id: 9))).guardar();
      expect(rutas.last, endsWith('/mi-panel/checkin-equipos/equipos/9'));
      final nuevo = EquipoFormularioEstado(api)..leer(formularioJson());
      nuevo
        ..escribir('marca', 'HP')
        ..escribir('modelo', 'X');
      await nuevo.guardar();
      expect(rutas.last, endsWith('/mi-panel/checkin-equipos/equipos'));
    });

    test('lo llenado se queda en el teléfono', () async {
      final tmp = Directory.systemTemp.createTempSync('eqf');
      Borrador.carpetaDePrueba = Directory('${tmp.path}/b');
      addTearDown(() {
        Borrador.carpetaDePrueba = null;
        tmp.deleteSync(recursive: true);
      });
      final local = AlmacenEnMemoria();
      final api = Api(cliente: MockClient((r) async => respuestaJson(formularioJson())));
      final a = EquipoFormularioEstado(api, local: local, miId: 35);
      await a.elegirTipo('laptop');
      a.escribir('marca', 'Lenovo');
      a.agregarApp('Office');
      a.cambiar(() => a.accesorios.first.tiene = true);
      a.cerrar();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final b = EquipoFormularioEstado(api, local: local, miId: 35);
      await b.elegirTipo('laptop');
      expect(b.recuperado, isTrue);
      expect(b.valores['marca'], 'Lenovo');
      expect(b.apps, contains('Office'));
      expect(b.accesorios.first.tiene, isTrue);
      await b.empezarDeCero();
      expect(b.recuperado, isFalse);
      expect(b.valores['marca'], '');
    });

    testWidgets('primero el tipo, luego lo suyo, y guardar devuelve el aviso', (tester) async {
      String? resultado;
      final enviados = <String>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'POST') {
          enviados.add(utf8.decode(r.bodyBytes, allowMalformed: true));
          return respuestaJson({'success': true, 'id': 9, 'fotos_fallidas': 0});
        }
        if (r.url.queryParameters['tipo'] == 'laptop') return respuestaJson(formularioJson());
        return respuestaJson({
          'ok': true,
          'tipos': [
            {'clave': 'telefono', 'nombre': 'Teléfono'},
            {'clave': 'laptop', 'nombre': 'Laptop'},
          ],
        });
      }));
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                resultado = await Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => EquipoFormularioPantalla(estado: EquipoFormularioEstado(api))));
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué equipo vas a registrar?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ef_tipo_laptop')));
      await tester.pumpAndSettle();
      expect(find.text('Datos del equipo'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ef_guardar')));
      await tester.pump();
      expect(find.text('Falta llenar lo que está en rojo.'), findsOneWidget);
      expect(find.text('Escribe la marca.'), findsOneWidget);
      await tester.pumpAndSettle();

      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('ef_marca_0')), matching: find.byType(TextField)), 'HP');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('ef_modelo_0')), matching: find.byType(TextField)), 'ProBook');
      await tester.pump();

      await tester.ensureVisible(find.byKey(const ValueKey('ef_responsable')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ef_responsable')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ef_persona_4')));
      await tester.pumpAndSettle();
      expect(find.text('María Pérez'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ef_guardar')));
      await tester.pumpAndSettle();
      expect(resultado, 'Equipo guardado.');
      expect(enviados.single, contains('name="marca"'));
      expect(enviados.single, contains('name="responsable_id"'));
      expect(enviados.single, contains('name="apps_permitidas[0]"'));
    });
  });

  group('la ficha del equipo', () {
    FichaAccion equipo({String evento = 'equipo_editado', List<String> cambios = const ['Responsable', 'Estado']}) => FichaAccion.fromJson({
          'clave': 'checkin_equipos',
          'entidad_tipo': 'equipo_checkin',
          'entidad_id': 12,
          'snapshot': {
            'titulo': 'Equipo',
            'evento': evento,
            'evento_label': 'Equipo editado',
            'quien': 'Marcos',
            'equipo_id': 12,
            'equipo': 'HP Pavilion',
            'tipo': 'laptop',
            'tipo_nombre': 'Laptop',
            'codigo': 'ACT-LAP-001',
            'serie': 'S1',
            'estado_texto': 'Activo',
            'responsable': '',
            'cargo': '',
            'foto': null,
            'cambios': cambios,
            'fecha': '04/11/2026',
            'hora': '2:10 pm',
          },
        });

    Future<void> verla(WidgetTester tester, FichaAccion f, {Api? api}) => pintar(
          tester,
          Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api ?? Api())))),
        );

    test('es otra numeración: se distingue de la auditoría, y las dos se comentan', () {
      expect(tipoDeFicha(equipo()), TipoFicha.equipoCheckin);
      final c = comentariosDe(equipo());
      expect(c?.tipo, 'equipo_checkin');
      expect(c?.id, 12);
      expect(c?.titulo, 'Equipo · HP Pavilion');
      final a = FichaAccion.fromJson({'clave': 'checkin_equipos', 'entidad_tipo': 'checkin_equipo', 'entidad_id': 5, 'snapshot': {'equipo': 'Dell'}});
      expect(comentariosDe(a)?.tipo, 'checkin_equipo');
      expect(comentariosDe(a)?.titulo, 'Checkin de equipo · Dell');
    });

    testWidgets('dice qué cambió y abre el equipo', (tester) async {
      final pedidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'message': 'No'}, 404);
      }));
      await verla(tester, equipo(), api: api);
      expect(find.text('Equipo editado'), findsOneWidget);
      expect(find.text('Cambió: Responsable, Estado'), findsOneWidget);
      expect(find.text('Sin responsable'), findsOneWidget);
      expect(find.text('Marcos'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ficha_ver_equipo')));
      await tester.pumpAndSettle();
      expect(pedidas, contains(endsWith('/mi-panel/checkin-equipos/equipos/12')));
    });

    testWidgets('eliminado no se puede abrir', (tester) async {
      await verla(tester, equipo(evento: 'equipo_eliminado', cambios: const []));
      expect(find.text('Equipo eliminado'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_ver_equipo')), findsNothing);
    });
  });

  group('la ficha', () {
    FichaAccion ficha({int alertas = 2, String observacion = 'Revisar el cargador', int fotos = 3, String? evento, String quien = ''}) => FichaAccion.fromJson({
          'clave': 'checkin_equipos',
          'entidad_tipo': 'checkin_equipo',
          'entidad_id': 5,
          'snapshot': {
            'titulo': 'Checkin de equipo',
            if (evento != null) 'evento': evento,
            'quien': quien,
            'auditoria_id': 5,
            'codigo': 'TCH-5',
            'equipo': 'Dell Latitude',
            'tipo': 'laptop',
            'tipo_nombre': 'Laptop',
            'colaborador': 'María Pérez',
            'cargo': 'Vendedora',
            'pct': 72,
            'color': '#2563eb',
            'estado': 'Bueno',
            'total': 72,
            'maximo': 100,
            'por': 'Jesus Ruiz',
            'fecha': '04/11/2026',
            'hora': '9:10 am',
            'observacion': observacion,
            'alertas': alertas == 0
                ? []
                : [
                    {'p': 'Carcasa', 'puntos': 5, 'prohibida': false},
                    {'p': 'PROGRAMA NO AUTORIZADO: Juego', 'puntos': 0, 'prohibida': true},
                  ],
            'alertas_total': alertas,
            'fotos': [
              for (var i = 0; i < fotos; i++) {'p': 'Foto $i', 'foto': 'uploads/sigeh/checkin_telefonos/f$i.jpg'},
            ],
            'fotos_total': fotos + 4,
          },
        });

    Future<void> verFicha(WidgetTester tester, FichaAccion f, {Api? api}) => pintar(
          tester,
          Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api ?? Api())))),
        );

    testWidgets('pinta el snapshot: porcentaje, equipo, persona, lo que hay que revisar', (tester) async {
      await verFicha(tester, ficha());
      expect(find.text('Checkin de equipo'), findsOneWidget);
      expect(find.text('72 % · Bueno'), findsOneWidget);
      expect(find.text('Dell Latitude'), findsOneWidget);
      expect(find.text('María Pérez · Vendedora'), findsOneWidget);
      expect(find.text('⚠️ Hay 2 cosas por revisar'), findsOneWidget);
      expect(find.text('5/10'), findsOneWidget);
      expect(find.text('No autorizada'), findsOneWidget);
      expect(find.text('Revisar el cargador'), findsOneWidget);
      expect(find.text('72 de 100'), findsOneWidget);
      expect(find.text('7 fotos'), findsOneWidget, reason: 'las que tiene, no solo las que trae la ficha');
      expect(find.text('Ver la auditoría'), findsOneWidget);
    });

    testWidgets('cada paso dice lo suyo', (tester) async {
      await verFicha(tester, ficha(evento: 'por_confirmar'));
      expect(find.text('⏳ Falta la confirmación de Dirección'), findsOneWidget);
      expect(find.text('⚠️ Hay 2 cosas por revisar'), findsOneWidget, reason: 'la primera lleva todo');
      expect(find.text('Revisar el cargador'), findsOneWidget);

      await verFicha(tester, ficha(evento: 'borrador'));
      expect(find.text('📝 Guardada sin finalizar'), findsOneWidget);
    });

    testWidgets('las de los pasos siguientes son cortas', (tester) async {
      await verFicha(tester, ficha(evento: 'por_verificar', quien: 'Marcos', fotos: 0));
      expect(find.text('⏳ Falta la verificación de presidencia'), findsOneWidget);
      expect(find.text('Confirmada por Marcos'), findsOneWidget);
      expect(find.text('⚠️ Hay 2 cosas por revisar'), findsNothing);
      expect(find.text('✅ Todo en orden'), findsNothing);
      expect(find.text('Revisar el cargador'), findsNothing);
      expect(find.text('Ver la auditoría'), findsOneWidget);
      expect(find.text('4 fotos'), findsOneWidget, reason: 'las fotos no se repiten, pero se dice cuántas tiene');

      await verFicha(tester, ficha(evento: 'terminada', quien: 'Henry', fotos: 0));
      expect(find.text('✅ Terminada'), findsOneWidget);
      expect(find.text('Verificada por Henry'), findsOneWidget);
    });

    testWidgets('eliminada no se puede abrir', (tester) async {
      await verFicha(tester, ficha(evento: 'eliminada', fotos: 0));
      expect(find.text('🗑️ Auditoría eliminada'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_ver_auditoria')), findsNothing);
    });

    testWidgets('sin nada que revisar lo dice, y sin observación no deja hueco', (tester) async {
      await verFicha(tester, ficha(alertas: 0, observacion: '', fotos: 0));
      expect(find.text('✅ Todo en orden'), findsOneWidget);
      expect(find.text('📝 OBSERVACIÓN'), findsNothing);
    });

    testWidgets('«Ver la auditoría» abre su pantalla', (tester) async {
      final pedidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'message': 'Esa auditoría no existe.'}, 404);
      }));
      await verFicha(tester, ficha(fotos: 0), api: api);
      await tester.tap(find.byKey(const ValueKey('ficha_ver_auditoria')));
      await tester.pumpAndSettle();
      expect(pedidas.single, endsWith('/mi-panel/checkin-equipos/5'));
    });
  });
}
