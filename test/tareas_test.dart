import 'dart:async';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/tareas_estado.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/modelos/tareas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';
import 'tareas_apoyo.dart';

// «Tareas asignadas» (app 0.9.38, 13 nov 2026): la lógica de la página del teléfono de la web (`tareas/_comun_js` y
// `chat/tareas.blade.php`) y lo que se manda a `TareasController` por las rutas del token, contra lo que arman
// `App\Tareas\Vista`, `Tareas`, `Plazo` y `Equipos`.

TareaAsignada _tarea(Map<String, dynamic> j) => TareaAsignada.fromJson(j);

void main() {
  const zona = HoraDelSistema(caracas);

  group('El tiempo', () {
    test('la urgencia: vencida, por vencer y a tiempo con la hora del servidor; lo cerrado como está', () {
      final a = ahoraServidor;
      // Dos horas y 45 minutos de plazo: «por vencer» desde 82,5 min antes (la mitad, porque dura menos de 6 h).
      final t = _tarea(tareaJson(id: 1, para: yo, de: ana, asignada: a.subtract(const Duration(hours: 2)), vence: a.add(const Duration(minutes: 45))));
      expect(t.porVencerDesde, a.add(const Duration(minutes: 45)).subtract(const Duration(seconds: 4950)));
      expect(urgenciaDe(t, a.subtract(const Duration(hours: 1))), urgATiempo);
      expect(urgenciaDe(t, a), urgPorVencer);
      expect(urgenciaDe(t, a.add(const Duration(minutes: 45))), urgVencida, reason: 'a la hora en punto ya venció');
      expect(urgenciaDe(t, a.add(const Duration(days: 1))), urgVencida);

      final hecha = _tarea(tareaJson(id: 2, para: yo, de: ana, asignada: a, vence: a.subtract(const Duration(hours: 1)), estado: 'hecha', urgencia: 'hecha'));
      final tarde = _tarea(tareaJson(id: 3, para: yo, de: ana, asignada: a, vence: a.subtract(const Duration(hours: 1)), estado: 'hecha', urgencia: 'hecha_tarde'));
      final cancelada = _tarea(tareaJson(id: 4, para: yo, de: ana, asignada: a, vence: a.subtract(const Duration(hours: 1)), estado: 'cancelada', urgencia: 'cancelada'));
      expect(urgenciaDe(hecha, a), urgHecha);
      expect(urgenciaDe(tarde, a), urgHechaTarde);
      expect(urgenciaDe(cancelada, a), urgCancelada);
      expect(tiempoCorto(hecha, a), 'Hecha');
      expect(tiempoCorto(cancelada, a), 'Cancelada');
    });

    test('el desfase: la hora del servidor manda aunque el teléfono vaya mal, y sigue con el reloj del teléfono', () async {
      // El teléfono va 7 minutos atrasado.
      var telefono = ahoraServidor.subtract(const Duration(minutes: 7));
      final e = TareasEstado(apiTareas([], datos: datosDeColaborador()), reloj: () => telefono);
      await e.cargar();
      expect(e.desfase, const Duration(minutes: 7));
      expect(e.ahora, ahoraServidor);
      expect(e.zona.desfase, caracas, reason: 'la hora de Caracas sale del «-04:00» de `ahora`');
      telefono = telefono.add(const Duration(minutes: 10));
      expect(e.ahora, ahoraServidor.add(const Duration(minutes: 10)));
      // La vencida de las 12:00 lleva 2 h 10 min vencida con la hora del servidor, no 2 h 3 min con la del teléfono.
      final vencida = e.datos!.porId(12)!;
      expect(tiempoCorto(vencida, e.ahora), 'hace 2 h 10 min');
      e.dispose();
    });

    test('la duración en texto, como `T.dur`', () {
      expect(duracionTexto(const Duration(hours: 2, minutes: 15)), '2 h 15 min');
      expect(duracionTexto(const Duration(days: 3, hours: 4, minutes: 20)), '3 días 4 h');
      expect(duracionTexto(const Duration(days: 1)), '1 día');
      expect(duracionTexto(const Duration(days: 1, hours: 1)), '1 día 1 h');
      expect(duracionTexto(const Duration(hours: 2)), '2 h');
      expect(duracionTexto(const Duration(minutes: 25)), '25 min');
      expect(duracionTexto(const Duration(seconds: 40)), 'menos de 1 min');
      expect(duracionTexto(Duration.zero), 'menos de 1 min');
      expect(duracionTexto(const Duration(minutes: -90)), '1 h 30 min', reason: 'sin signo: lo vencido dice «hace»');
      final t = _tarea(tareaJson(id: 1, para: yo, de: ana, asignada: ahoraServidor.subtract(const Duration(hours: 5)), vence: ahoraServidor.subtract(const Duration(hours: 2))));
      expect(tiempoCorto(t, ahoraServidor), 'hace 2 h');
      final u = _tarea(tareaJson(id: 2, para: yo, de: ana, asignada: ahoraServidor, vence: ahoraServidor.add(const Duration(days: 3, hours: 4))));
      expect(tiempoCorto(u, ahoraServidor), '3 días 4 h');
    });

    test('la barra: 1 recién asignada, 0 vencida, y el plazo de menos de un minuto cuenta como uno', () {
      final a = ahoraServidor;
      final t = _tarea(tareaJson(id: 1, para: yo, de: ana, asignada: a.subtract(const Duration(hours: 1)), vence: a.add(const Duration(hours: 1))));
      expect(fraccionDe(t, a.subtract(const Duration(hours: 1))), 1);
      expect(fraccionDe(t, a), 0.5);
      expect(fraccionDe(t, a.add(const Duration(minutes: 45))), closeTo(0.125, 1e-9));
      expect(fraccionDe(t, a.add(const Duration(hours: 2))), 0);
      expect(fraccionDe(t, a.subtract(const Duration(hours: 3))), 1, reason: 'nunca pasa de 1');
      final corta = _tarea(tareaJson(id: 2, para: yo, de: ana, asignada: a, vence: a.add(const Duration(seconds: 30))));
      expect(fraccionDe(corta, a), 0.5);
    });

    test('la hora de Caracas: ida y vuelta, `Y-m-d\\TH:i` y la frase de `Plazo::cuando`', () {
      final p = zona.pared(ahoraServidor);
      expect(p, DateTime.utc(2026, 11, 13, 14));
      expect(zona.instante(p), ahoraServidor);
      expect(HoraDelSistema.texto(DateTime.utc(2026, 11, 14, 9, 5)), '2026-11-14T09:05');
      final a = ahoraServidor;
      expect(zona.cuando(a.add(const Duration(hours: 3)), a), 'hoy 5:00 pm');
      expect(zona.cuando(zona.instante(DateTime.utc(2026, 11, 14, 9)), a), 'mañana 9:00 am');
      expect(zona.cuando(zona.instante(DateTime.utc(2026, 11, 12, 15, 10)), a), 'ayer 3:10 pm');
      expect(zona.cuando(zona.instante(DateTime.utc(2026, 11, 15, 0, 5)), a), 'dom 15 nov, 12:05 am');
      expect(zona.cuando(zona.instante(DateTime.utc(2027, 1, 1, 12)), a), 'vie 1 ene 2027, 12:00 pm');
      // De noche en Caracas ya es otro día en UTC: «hoy» es el de Caracas.
      expect(zona.cuando(zona.instante(DateTime.utc(2026, 11, 13, 23, 30)), a), 'hoy 11:30 pm');
      expect(desfaseDeIso('2026-11-13T14:00:00-04:00'), const Duration(hours: -4));
      expect(desfaseDeIso('2026-11-13T18:00:00Z'), Duration.zero);
      expect(desfaseDeIso('2026-11-13T23:30:00+05:30'), const Duration(hours: 5, minutes: 30));
      expect(desfaseDeIso('2026-11-13'), isNull);
    });

    test('los atajos de asignar, sobre la hora de Caracas y redondeados a 5 minutos', () {
      final a = ahoraServidor.add(const Duration(minutes: 3, seconds: 20)); // 2:03:20 pm
      final at = atajosDeHora(a, zona);
      expect([for (final x in at) x.texto], ['En 2 horas', 'Hoy 5:00 pm', 'Mañana 9:00 am', 'Mañana 5:00 pm', 'En 3 días']);
      expect([for (final x in at) HoraDelSistema.texto(x.pared)], ['2026-11-13T16:05', '2026-11-13T17:00', '2026-11-14T09:00', '2026-11-14T17:00', '2026-11-16T17:00']);
      // A las 4:45 pm ya no se ofrece «Hoy 5:00 pm» (falta media hora o menos).
      final tarde = atajosDeHora(zona.instante(DateTime.utc(2026, 11, 13, 16, 45)), zona);
      expect([for (final x in tarde) x.texto], isNot(contains('Hoy 5:00 pm')));
      // A fin de mes, mañana es el día 1.
      final fin = atajosDeHora(zona.instante(DateTime.utc(2026, 11, 30, 10)), zona);
      expect(HoraDelSistema.texto(fin[2].pared), '2026-12-01T09:00');
    });

    test('los atajos de pedir más tiempo salen desde la hora de la tarea, o desde ahora si ya pasó', () {
      final a = ahoraServidor.add(const Duration(minutes: 3, seconds: 20));
      final base = zona.instante(DateTime.utc(2026, 11, 13, 17));
      final at = atajosDeHora(a, zona, base: base);
      expect([for (final x in at) x.texto], ['+1 hora', '+3 horas', 'Mañana 9:00 am', '+1 día']);
      expect([for (final x in at) HoraDelSistema.texto(x.pared)], ['2026-11-13T18:00', '2026-11-13T20:00', '2026-11-14T09:00', '2026-11-14T17:00']);
      final vencida = atajosDeHora(a, zona, base: zona.instante(DateTime.utc(2026, 11, 13, 12)));
      expect(HoraDelSistema.texto(vencida.first.pared), '2026-11-13T15:05');
      expect(HoraDelSistema.texto(vencida.last.pared), '2026-11-14T14:05');
    });
  });

  group('Las listas', () {
    test('«Mis tareas»: la que vence antes arriba, el resto por urgencia y lo cerrado al final, lo último primero', () {
      final d = DatosTareas.fromJson(datosDeColaborador());
      final g = gruposDeMias(d.mias, ahoraServidor);
      expect(g.proxima?.id, 12, reason: 'la vencida es la que vence antes');
      expect([for (final t in g.vencidas) t.id], isEmpty);
      expect([for (final t in g.porVencer) t.id], [13]);
      expect([for (final t in g.aTiempo) t.id], [11, 14]);
      expect([for (final t in g.cerradas) t.id], [15, 16]);
      // Una hora y media después, la de las 2:45 pm también venció.
      final luego = gruposDeMias(d.mias, ahoraServidor.add(const Duration(minutes: 90)));
      expect([for (final t in luego.vencidas) t.id], [13]);
      // Sin pendientes no hay tarjeta grande.
      expect(gruposDeMias([d.porId(15)!], ahoraServidor).proxima, isNull);
    });

    test('«Mi equipo»: primero las vencidas, luego las prórrogas, luego lo pendiente y por nombre sin acentos', () {
      final d = DatosTareas.fromJson(datosDeCoordinador());
      final filas = filasDelEquipo(d, 0, ahoraServidor);
      expect([for (final f in filas) f.persona.nombre], ['Ana Pérez', 'Beto Gómez', 'Carla Díaz']);
      expect(filas[0].resumen.texto, '2 por hacer · 1 vencida');
      expect(filas[0].resumen.urgencia, urgVencida);
      expect(filas[1].resumen.texto, '1 por hacer · pide más tiempo');
      expect(filas[2].resumen.texto, 'Al día · 1 hecha');
      expect(filas[2].resumen.urgencia, urgHecha);

      // A igual cuenta, por nombre: «Ángel» va con la A, antes de «Beto».
      final a = ahoraServidor;
      final iguales = DatosTareas.fromJson(datosTareas(puedeAsignar: true, equipo: [beto, angel], delEquipo: [
        tareaJson(id: 1, para: beto, de: yo, asignada: a, vence: a.add(const Duration(days: 2))),
        tareaJson(id: 2, para: angel, de: yo, asignada: a, vence: a.add(const Duration(days: 2))),
      ]));
      expect([for (final f in filasDelEquipo(iguales, 0, a)) f.persona.nombre], ['Ángel Suárez', 'Beto Gómez']);
    });

    test('«Agregar»: la gente sin tareas, sin uno mismo y por nombre', () {
      final d = DatosTareas.fromJson(datosDeCoordinador());
      expect(d.equipo.length, 5, reason: 'el nulo de `equipo` se salta');
      expect([for (final id in restoDelEquipo(d, 0)) d.persona(id).nombre], ['Ángel Suárez', 'Dora Lima']);
      expect(textoDeAgregar(d, 0, 2), '2 más de tu equipo, sin tareas');
      final admin = DatosTareas.fromJson(datosDeCoordinador(esAdmin: true));
      expect(textoDeAgregar(admin, 0, 2), '2 personas más, sin tareas');
      expect(textoDeAgregar(d, 0, 0), 'Todos ya tienen tareas');
    });

    test('con un equipo elegido: sus tareas, sus prórrogas y su resto', () {
      final d = DatosTareas.fromJson(datosDeCoordinador(gestiona: true));
      // El de Dora: solo Carla.
      expect([for (final t in tareasDelEquipo(d, 6)) t.id], [24]);
      expect(prorrogasDelEquipo(d, 6), isEmpty);
      expect(restoDelEquipo(d, 6), isEmpty);
      expect(textoDeAgregar(d, 6, 1), '1 más en el equipo de Dora, sin tareas');
      // El mío: todo, y el resto sale de sus miembros.
      expect([for (final t in tareasDelEquipo(d, 1)) t.id], [21, 22, 23, 24]);
      expect([for (final t in prorrogasDelEquipo(d, 1)) t.id], [23]);
      expect([for (final id in restoDelEquipo(d, 1)) d.persona(id).primerNombre], ['Ángel', 'Dora']);
      // Un coordinador que no tiene equipo no filtra nada.
      expect(tareasDelEquipo(d, 99).length, 4);
      expect([for (final e in equiposOrdenados(d)) e.coordinador], [6, 1], reason: 'Dora antes que Marcos');
    });

    test('la píldora de la portada: la primera que aplique', () {
      expect(pildoraDeTareas(null), isNull);
      expect(pildoraDeTareas((pendientes: 3, vencidas: 0, prorrogas: 0, equipoVencidas: 0)), isNull);
      expect(pildoraDeTareas((pendientes: 3, vencidas: 1, prorrogas: 2, equipoVencidas: 4)), '1 vencida');
      expect(pildoraDeTareas((pendientes: 3, vencidas: 2, prorrogas: 0, equipoVencidas: 0)), '2 vencidas');
      expect(pildoraDeTareas((pendientes: 0, vencidas: 0, prorrogas: 2, equipoVencidas: 4)), '2 piden tiempo');
      expect(pildoraDeTareas((pendientes: 0, vencidas: 0, prorrogas: 0, equipoVencidas: 4)), '4 del equipo vencidas');
      final p = MiPanel.fromJson({
        'datos': {
          'secciones': {'tareas': true},
        },
        'tareas_resumen': {'pendientes': 4, 'vencidas': 0, 'prorrogas': 1, 'equipo_vencidas': 2},
      });
      expect(p.ve('tareas'), isTrue);
      expect(p.tareasResumen?.pendientes, 4);
      expect(pildoraDeTareas(p.tareasResumen), '1 piden tiempo');
      expect(MiPanel.fromJson({'datos': {}, 'tareas_resumen': null}).tareasResumen, isNull);
    });
  });

  group('Lo que se manda', () {
    late List<http.Request> pedidas;
    late DateTime telefono;

    TareasEstado estado({Map<String, dynamic>? datos, Map<String, dynamic>? datosTras, Future<http.Response?> Function(http.Request r)? responder}) {
      pedidas = [];
      telefono = ahoraServidor;
      return TareasEstado(apiTareas(pedidas, datos: datos ?? datosDeCoordinador(gestiona: true), datosTras: datosTras, responder: responder), reloj: () => telefono);
    }

    test('lee de `mi-panel/tareas` con el token', () async {
      final e = estado(datos: datosDeColaborador());
      await e.cargar();
      expect(pedidas.single.url.path, '/api/chat/v1/mi-panel/tareas');
      expect(pedidas.single.headers['Accept'], 'application/json');
      expect(e.datos!.mias.length, 6);
      expect(e.veEquipo, isFalse, reason: 'no coordina ni asignó nada');
      e.verVista('equipo');
      expect(e.vista, 'mias');
    });

    test('asignar: `para[]`, el título, el detalle y `vence` en `Y-m-d\\TH:i` de Caracas; repinta con `datos` sin otra vuelta', () async {
      final tras = datosDeColaborador();
      final e = estado(datosTras: tras);
      await e.cargar();
      final r = await e.asignar(para: [2, 5], titulo: '  Contar cajas ', detalle: 'Por marca', vence: DateTime.utc(2026, 11, 14, 9));
      expect(r.ok, isTrue);
      expect(r.msg, 'Listo desde el servidor.');
      final p = posts(pedidas).single;
      expect(p.url.path, '/api/chat/v1/mi-panel/tareas');
      expect(p.bodyFields, {'para[0]': '2', 'para[1]': '5', 'titulo': 'Contar cajas', 'detalle': 'Por marca', 'vence': '2026-11-14T09:00'});
      expect(gets(pedidas).length, 1, reason: 'los datos llegan con la respuesta');
      expect(e.datos!.mias.length, 6, reason: 'es el `datos` de la escritura');
    });

    test('asignar sin lo mínimo no sale del teléfono', () async {
      final e = estado();
      await e.cargar();
      expect((await e.asignar(para: [], titulo: 'Contar', vence: DateTime.utc(2026, 11, 14, 9))).msg, 'Elige a quién se la asignas.');
      expect((await e.asignar(para: [2], titulo: 'ab', vence: DateTime.utc(2026, 11, 14, 9))).msg, 'Escribe qué hay que hacer.');
      expect((await e.asignar(para: [2], titulo: 'Contar')).msg, 'Elige para cuándo.');
      expect(posts(pedidas), isEmpty);
    });

    test('cambiar, cancelar, pedir más tiempo y responder llevan sus campos', () async {
      final e = estado();
      await e.cargar();
      await e.editar(22, titulo: 'Fotos de la fachada y del letrero', detalle: '', vence: DateTime.utc(2026, 11, 14, 17, 30));
      await e.cancelar(22, motivo: ' Ya no hace falta ');
      await e.pedirProrroga(11, hasta: DateTime.utc(2026, 11, 15, 9), motivo: 'Falta el repuesto');
      await e.resolverProrroga(70, acepta: true);
      await e.resolverProrroga(70, acepta: false, respuesta: 'Es para hoy');
      final p = posts(pedidas);
      expect([for (final r in p) r.url.path], [
        '/api/chat/v1/mi-panel/tareas/22/editar',
        '/api/chat/v1/mi-panel/tareas/22/cancelar',
        '/api/chat/v1/mi-panel/tareas/11/prorroga',
        '/api/chat/v1/mi-panel/tareas/prorrogas/70/resolver',
        '/api/chat/v1/mi-panel/tareas/prorrogas/70/resolver',
      ]);
      expect(p[0].bodyFields, {'titulo': 'Fotos de la fachada y del letrero', 'detalle': '', 'vence': '2026-11-14T17:30'});
      expect(p[1].bodyFields, {'motivo': 'Ya no hace falta'});
      expect(p[2].bodyFields, {'hasta': '2026-11-15T09:00', 'motivo': 'Falta el repuesto'});
      expect(p[3].bodyFields, {'acepta': '1'});
      expect(p[4].bodyFields, {'acepta': '0', 'respuesta': 'Es para hoy'});
      expect(gets(pedidas).length, 1);
    });

    test('los equipos: el coordinador y `miembros[]`; deshacer con `deshacer: 1`; y queda elegido el equipo guardado', () async {
      final e = estado();
      await e.cargar();
      final r = await e.guardarEquipo(6, [4, 5]);
      expect(r.ok, isTrue);
      expect(e.coord, 6);
      expect(e.vista, 'equipo');
      expect((await e.guardarEquipo(6, [])).msg, 'Elige al menos una persona para su equipo.');
      await e.deshacerEquipo(6);
      expect(e.coord, 0);
      final p = posts(pedidas);
      expect(p.length, 2);
      expect(p[0].url.path, '/api/chat/v1/mi-panel/tareas/equipos');
      expect(p[0].bodyFields, {'coordinador': '6', 'miembros[0]': '4', 'miembros[1]': '5'});
      expect(p[1].bodyFields, {'coordinador': '6', 'deshacer': '1'});
    });

    test('marcar hecha: multipart con la nota y cada foto en `fotos[]`; sin prueba ni de más, no sale', () async {
      final tmp = Directory.systemTemp.createTempSync('tareas');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final fotos = [for (var i = 1; i <= 4; i++) File('${tmp.path}/f$i.jpg')..writeAsBytesSync(List<int>.filled(200, i))];
      final e = estado(datos: datosDeColaborador());
      await e.cargar();
      expect((await e.marcarHecha(11, nota: '   ')).msg, 'Deja una prueba: una foto o una nota de cómo quedó.');
      expect((await e.marcarHecha(11, fotos: fotos)).msg, 'Máximo 3 fotos.');
      expect(posts(pedidas), isEmpty);

      final progreso = <double>[];
      final r = await e.marcarHecha(11, nota: 'Quedó lista', fotos: fotos.take(2).toList(), alProgreso: progreso.add);
      expect(r.ok, isTrue);
      final p = posts(pedidas).single;
      expect(p.url.path, '/api/chat/v1/mi-panel/tareas/11/hecha');
      expect(p.headers['content-type'], startsWith('multipart/form-data'));
      final cuerpo = cuerpoDe(p);
      expect(cuerpo, contains('name="nota"'));
      expect(cuerpo, contains('Quedó lista'));
      expect(cuerpo, contains('name="fotos[]"; filename="tarea_11_1.jpg"'));
      expect(cuerpo, contains('name="fotos[]"; filename="tarea_11_2.jpg"'));
      expect(progreso.last, 1.0);

      // Solo la nota también es multipart (como el `FormData` de la web), sin fotos.
      await e.marcarHecha(11, nota: 'Sin fotos');
      final solo = posts(pedidas).last;
      expect(solo.headers['content-type'], startsWith('multipart/form-data'));
      expect(cuerpoDe(solo), isNot(contains('fotos[]')));
    });

    test('un 422 o un 403 del controlador enseña su `msg` tal cual y no toca lo pintado', () async {
      var status = 422;
      const msg = 'La hora límite tiene que ser dentro de 10 minutos como mínimo.';
      final e = estado(responder: (r) async => r.method == 'POST' ? respuestaJson({'ok': false, 'msg': status == 422 ? msg : 'Solo puedes asignar tareas a la gente de tu equipo.'}, status) : null);
      await e.cargar();
      final antes = e.datos;
      final r = await e.asignar(para: [2], titulo: 'Contar cajas', vence: DateTime.utc(2026, 11, 13, 14, 5));
      expect(r.ok, isFalse);
      expect(r.msg, msg);
      expect(identical(e.datos, antes), isTrue);
      status = 403;
      expect((await e.asignar(para: [2], titulo: 'Contar cajas', vence: DateTime.utc(2026, 11, 14, 9))).msg, 'Solo puedes asignar tareas a la gente de tu equipo.');
    });

    test('un 404 de Laravel (en inglés) se dice en español y la lista se pone al día detrás', () async {
      final e = estado(responder: (r) async => r.method == 'POST' ? respuestaJson({'message': 'No query results for model [App\\Tareas\\Tarea] 99'}, 404) : null);
      await e.cargar();
      final r = await e.cancelar(99);
      expect(r.ok, isFalse);
      expect(r.msg, 'Esa tarea ya no está. Desliza hacia abajo para poner la lista al día.');
      await Future<void>.delayed(Duration.zero);
      expect(gets(pedidas).length, 2);
    });

    test('sin red: lo dice y no se guarda nada', () async {
      final e = TareasEstado(Api(cliente: MockClient((r) async => throw const SocketException('sin red'))), reloj: () => ahoraServidor);
      final r = await e.cancelar(22);
      expect(r.msg, 'Sin conexión: no se guardó. Inténtalo otra vez.');
      await e.cargar();
      expect(e.error, 'Sin conexión. Revisa la señal e inténtalo otra vez.');
      expect(e.datos, isNull);
    });

    test('una lectura vieja que llega después de una escritura no pisa lo nuevo', () async {
      final gate = Completer<http.Response>();
      var vez = 0;
      final e = estado(
        datosTras: datosDeColaborador(),
        responder: (r) async {
          if (r.method == 'GET' && ++vez == 2) return gate.future;
          return null;
        },
      );
      await e.cargar();
      final lectura = e.cargar(silencio: true);
      await e.asignar(para: [2], titulo: 'Contar cajas', vence: DateTime.utc(2026, 11, 14, 9));
      gate.complete(respuestaJson({'ok': true, ...datosDeCoordinador(gestiona: true)}));
      await lectura;
      expect(e.datos!.mias.length, 6, reason: 'se queda lo que llegó con la escritura');
      expect(e.cargando, isFalse);
    });

    test('con algo pintado, un fallo al leer se avisa y no vacía; un equipo que ya no está deja de estar elegido', () async {
      var falla = false;
      final avisos = <String>[];
      final e = estado(responder: (r) async => falla ? respuestaJson({'message': 'Server Error'}, 500) : null)..alAvisar = avisos.add;
      await e.cargar();
      e.elegirEquipo(6);
      expect(e.coord, 6);
      falla = true;
      await e.cargar();
      expect(avisos, ['El servidor tuvo un problema. Inténtalo otra vez.']);
      expect(e.datos, isNotNull);
      e.recibir(datosDeCoordinador());
      expect(e.coord, 0, reason: 'sin `equipos`, el de Dora ya no existe');
    });
  });
}
