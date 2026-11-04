import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/borradores.dart';
import 'package:chat_ghm/estado/checkin_vehiculos_estado.dart';
import 'package:chat_ghm/estado/vehiculos_panel_estado.dart';
import 'package:chat_ghm/modelos/detalle_chat.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/mi_panel.dart';
import 'package:chat_ghm/pantallas/checkin_vehiculos.dart';
import 'package:chat_ghm/pantallas/vehiculos_panel.dart';
import 'package:chat_ghm/ui/camara.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/herramientas_chat.dart';
import 'package:chat_ghm/ui/vehiculos_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart' show XFile;

import 'apoyo.dart';

// «Checkin de vehículos» y «Vehículos» de Mi panel (app 0.9.18, 4 nov 2026), contra lo que devuelven
// `CheckinVehiculosAppController`, `App\Vehiculos\EnMiPanel` y `VehiculosController` (`CheckinVehiculosAppTest` en el servidor).

Map<String, dynamic> vehiculoJson(int id, String placa, {String nombre = 'Toyota Hilux', int? km = 1000, int? ultimoPct}) => {
      'id': id,
      'placa': placa,
      'nombre': nombre,
      'tipo': 'camion',
      'tipo_nombre': 'Camión',
      'color': 'Blanco',
      'anio': 2020,
      'combustible': 'Gasolina',
      'km': km,
      'responsable': 'Pedro Ruiz',
      'cargo': 'Chofer',
      'cara': null,
      'activo': true,
      'ultimo': ultimoPct == null ? null : '01/11/2026',
      'ultimo_pct': ultimoPct,
    };

Map<String, dynamic> inicioJson({List<Map<String, dynamic>> sinTerminar = const []}) => {
      'ok': true,
      'vehiculos': [vehiculoJson(1, 'ABC123'), vehiculoJson(2, 'XYZ987', nombre: 'Chevrolet NPR', ultimoPct: 92)],
      'sin_terminar': sinTerminar,
      'conv': 0,
    };

Map<String, dynamic> cuestionarioJson({Map<String, dynamic>? previo, int extras = 0}) => {
      'ok': true,
      'vehiculo': vehiculoJson(1, 'ABC123'),
      'secciones': [
        {
          'seccion': 'Motor',
          'preguntas': [
            {'id': 11, 'texto': 'Nivel de aceite', 'tipo': 'puntos'},
            {'id': 12, 'texto': '¿Tiene fugas?', 'tipo': 'resultado'},
          ],
        },
        {
          'seccion': 'Exterior',
          'preguntas': [
            {'id': 21, 'texto': 'Foto del frente', 'tipo': 'foto'},
            for (var k = 0; k < extras; k++) {'id': 100 + k, 'texto': 'Extra $k', 'tipo': 'puntos'},
          ],
        },
      ],
      'docs': [
        {'grupo': 'herramienta', 'i': 0, 'id': 5, 'clave': 'h0', 'titulo': 'Gato', 'detalle': 'Cantidad: 1', 'archivo': '', 'url': null},
        {'grupo': 'documento', 'i': 0, 'id': 6, 'clave': 'd0', 'titulo': 'Seguro', 'detalle': '', 'archivo': '/uploads/vehiculos/documentos/s.pdf', 'url': null},
      ],
      'tipos_reparacion': {'correctivo': 'Correctivo', 'aceite': 'Cambio de aceite'},
      'previo': previo,
    };

/// Lo que el servidor dice de una guardada.
Map<String, dynamic> previoJson() => {
      'id': 9,
      'codigo': 'CKV-9',
      'km': 2000,
      'comentario': 'Revisado',
      'respuestas': {
        '11': {'puntos': 8, 'resultado': null, 'obs': 'En buen estado', 'tiene_foto': true, 'foto': 'https://x/f.jpg'},
        // Lo que el formulario web deja por defecto: nadie lo miró.
        '12': {'puntos': null, 'resultado': 'si', 'obs': '', 'tiene_foto': false, 'foto': null},
        // La fila cuenta aunque el archivo no esté en este servidor.
        '21': {'puntos': null, 'resultado': null, 'obs': 'Evidencia tomada', 'tiene_foto': true, 'foto': null},
      },
      'reparaciones': ['Cambiar correa'],
      'docs': {
        'h0': {'estado': 'si', 'obs': ''},
      },
    };

Api apiDeInicio({Map<String, dynamic>? previo, List<Map<String, dynamic>> sinTerminar = const [], void Function(http.Request r)? alPedir}) => Api(cliente: MockClient((r) async {
      alPedir?.call(r);
      if (r.url.path.endsWith('/checkin-vehiculos/inicio')) return respuestaJson(inicioJson(sinTerminar: sinTerminar));
      return respuestaJson(cuestionarioJson(previo: r.url.queryParameters['checkin'] != null ? previo : null));
    }));

/// Con el cuestionario puesto y todo respondido, salvo que se pida otra cosa.
CheckinVehiculosEstado contestada(Api api, {int conv = 0, int extras = 0, bool conFotos = false, File? foto}) {
  final e = CheckinVehiculosEstado(api, conv: conv)
    ..leer(inicioJson())
    ..leerCuestionario(cuestionarioJson(extras: extras))
    ..km = '2500';
  for (final p in e.pasos) {
    if (p.esPuntos) e.marcar(p, 10);
    if (p.esSiNo) e.marcarSiNo(p, 'si');
    e.obs[p.id] = 'Sin novedad';
    if (conFotos) {
      e.fotos[p.id] = foto!;
    } else {
      e.previas[p.id] = const FotoPrevia(url: 'x');
    }
  }
  e.todoABordo();
  return e;
}

/// Lo que puede quedar fuera de la pantalla, como un filtro al final de su tira.
Future<void> tocar(WidgetTester tester, Key k) async {
  await tester.ensureVisible(find.byKey(k));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(k));
  await tester.pumpAndSettle();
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
    expect(herramientasNativas, contains('checkin_vehiculos'));
    expect(herramientasDeGrupo.map((h) => h.$1), contains('checkin_vehiculos'));
    final f = FichaAccion.fromJson({
      'clave': 'checkin_vehiculos',
      'entidad_tipo': 'checkin_vehiculo',
      'entidad_id': 5,
      'snapshot': {'placa': 'ABC123'},
    });
    expect(tipoDeFicha(f), TipoFicha.checkinVehiculo);
    final hilo = comentariosDe(f);
    expect(hilo?.tipo, 'checkin_vehiculo');
    expect(hilo?.id, 5);
    expect(hilo?.titulo, 'Checkin de vehículo · ABC123');
    // El diario es otro módulo, con su tarjeta.
    expect(tipoDeFicha(FichaAccion.fromJson({'clave': 'checkin_diario', 'entidad_tipo': 'checkin_diario', 'entidad_id': 5, 'snapshot': <String, dynamic>{}})), TipoFicha.checkinDiario);
  });

  test('los números se leen como en la web', () {
    expect(conMiles(423533), '423.533');
    expect(conMiles(999), '999');
    expect(conMiles(1000000), '1.000.000');
    expect(litrosDe(1234.5), '1.234,5');
    expect(litrosDe(80), '80');
    expect(litrosDe(9.96), '10');
  });

  test('los cortes del color son los de vehículos, no los de equipos', () {
    expect(colorDePctVehiculo(85), '#16a34a');
    expect(colorDePctVehiculo(65), '#2563eb');
    expect(colorDePctVehiculo(40), '#d97706');
    expect(colorDePctVehiculo(39), '#dc2626');
  });

  group('responder', () {
    late CheckinVehiculosEstado e;
    late PasoInspeccion aceite;
    late PasoInspeccion fugas;
    late PasoInspeccion frente;

    setUp(() {
      e = CheckinVehiculosEstado(Api())..leerCuestionario(cuestionarioJson());
      aceite = e.pasos[0];
      fugas = e.pasos[1];
      frente = e.pasos[2];
    });

    test('las preguntas van en orden, cada una con su sección', () {
      expect(e.secciones, ['Motor', 'Exterior']);
      expect(e.pasos.map((p) => p.id), [11, 12, 21]);
      expect(frente.s, 1);
      expect(frente.soloFoto, isTrue);
      expect(e.maximo, 50, reason: 'las preguntas y lo que va a bordo: los dos cuentan');
    });

    test('con un 10 o un «Sí» la observación se pone sola; con lo demás no', () {
      e.marcar(aceite, 10);
      expect(e.obs[11], 'Sin novedad');
      e.marcar(aceite, 5);
      expect(e.obs[11], isNull, reason: 'la frase de otro puntaje ya no dice lo mismo');
      expect(e.frasesDe(aceite), ['Necesita atención', 'Desgaste visible']);

      e.marcarSiNo(fugas, 'si');
      expect(e.obs[12], 'Sin novedad');
      e.marcarSiNo(fugas, 'no');
      expect(e.obs[12], isNull);
      expect(e.frasesDe(fugas), frasesNo);
    });

    test('lo escrito a mano no se pisa', () {
      e.escribir(aceite, 'Le falta medio litro');
      e.marcar(aceite, 10);
      expect(e.obs[11], 'Le falta medio litro');
      e.marcar(aceite, 0);
      expect(e.obs[11], 'Le falta medio litro');
    });

    test('la de solo foto no se marca: la observación llega con la foto', () async {
      expect(e.faltaDe(frente), 'Falta la foto.');
      await e.ponerFoto(frente, File('x.jpg'));
      expect(e.obs[21], 'Evidencia tomada');
      expect(e.completa(frente), isTrue);
      expect(e.puntosDe(frente), 10);
    });

    test('lo que falta sale en orden: marcar, foto y observación', () {
      expect(e.faltaDe(aceite), 'Marca cómo está.');
      expect(e.faltaDe(fugas), 'Marca sí o no.');
      e.marcar(aceite, 5);
      expect(e.faltaDe(aceite), 'Falta la foto.');
      e.previas[11] = const FotoPrevia(url: 'x');
      expect(e.faltaDe(aceite), 'Falta la observación.');
      e.escribir(aceite, '   ');
      expect(e.faltaDe(aceite), 'Falta la observación.');
      e.escribir(aceite, 'Bajo');
      expect(e.completa(aceite), isTrue);
    });

    test('«siguiente» salta a lo que falta de la sección, y al acabarla va al mapa', () {
      e.fase = FaseInspeccion.pregunta;
      e.i = 0;
      expect(e.siguiente(), (texto: 'Marca cómo está.', mal: true));
      e
        ..marcar(aceite, 10)
        ..previas[11] = const FotoPrevia(url: 'x');
      expect(e.siguiente(), isNull);
      expect(e.i, 1);
      e
        ..marcarSiNo(fugas, 'si')
        ..previas[12] = const FotoPrevia(url: 'x');
      expect(e.siguiente(), (texto: 'Sección lista', mal: false));
      expect(e.fase, FaseInspeccion.mapa);
    });

    test('el mapa sigue por lo que falta y, sin nada, por lo que va a bordo', () {
      final c = contestada(Api());
      c.respuestasDocs.clear();
      c.fase = FaseInspeccion.mapa;
      c.siguiente();
      expect(c.fase, FaseInspeccion.docs);
      expect(c.siguiente(), (texto: 'Marca sí o no en cada uno.', mal: true));
      c
        ..todoABordo()
        ..siguiente();
      expect(c.fase, FaseInspeccion.reparar);
      c.siguiente();
      expect(c.fase, FaseInspeccion.revisar);
      c.siguiente();
      expect(c.fase, FaseInspeccion.firma);
    });

    test('«Revisar» con algo pendiente lleva allí, no a la firma', () {
      final c = contestada(Api());
      c.previas.remove(12);
      c.fase = FaseInspeccion.revisar;
      expect(c.listaParaFirmar, isFalse);
      c.siguiente();
      expect(c.fase, FaseInspeccion.pregunta);
      expect(c.i, 1);
    });

    test('la puntuación: Sí vale 10, foto vale 10 y lo que está a bordo también', () {
      final c = contestada(Api());
      expect(c.puntaje, 50);
      expect(c.porcentaje, 100);
      c.marcar(c.pasos[0], 5);
      c.marcarDoc('h0', 'no');
      expect(c.puntaje, 35);
      expect(c.porcentaje, 70);
    });

    test('lo que salió mal se propone para el taller, salvo lo ya anotado', () {
      e.marcar(aceite, 5);
      e.marcarSiNo(fugas, 'no');
      expect(e.hallazgos.map((p) => p.id), [11, 12]);
      e.repsGuardadas.add('Nivel de aceite');
      expect(e.hallazgos.map((p) => p.id), [12]);
    });

    test('un hallazgo se marca y se quita; el que se arregló se queda suelto', () {
      e.marcar(aceite, 5);
      e.escribir(aceite, 'Bajo');
      e.alternarReparacion(aceite);
      final r = e.repDe(aceite)!;
      expect(r.titulo, 'Nivel de aceite');
      expect(r.tipo, 'correctivo');
      expect(r.descripcion, 'Bajo');
      expect(e.repsSueltas, isEmpty);
      e.marcar(aceite, 10);
      expect(e.repsSueltas, [r], reason: 'no se pierde en silencio: sigue a la vista');
      e.quitarReparacion(r);
      expect(e.agregarReparacion('  '), isFalse);
      expect(e.agregarReparacion(' Pintar la puerta '), isTrue);
      expect(e.reps.single.titulo, 'Pintar la puerta');
      expect(e.reps.single.de, 0);
    });
  });

  group('una guardada', () {
    test('trae lo que tenía; lo que nadie tocó no cuenta como marcado', () {
      final e = CheckinVehiculosEstado(Api())
        ..leerCuestionario(cuestionarioJson())
        ..usarPrevio(previoJson());
      expect(e.checkin, 9);
      expect(e.codigo, 'CKV-9');
      expect(e.km, '2000');
      expect(e.comentario, 'Revisado');
      expect(e.repsGuardadas, ['Cambiar correa']);
      expect(e.respuestasDocs['h0']?.estado, 'si');
      expect(e.puntos[11], 8);
      expect(e.previas[11]?.url, 'https://x/f.jpg');
      expect(e.resultado[12], isNull, reason: 'sin foto ni observación: es lo que deja el formulario');
      expect(e.tieneFoto(e.pasos[2]), isTrue, reason: 'cuenta para firmar aunque el archivo no esté en este servidor');
      expect(e.completa(e.pasos[0]), isTrue);
      expect(e.completa(e.pasos[1]), isFalse);
    });

    test('se abre con su número y va directo al mapa', () async {
      final pedidas = <String>[];
      final e = CheckinVehiculosEstado(apiDeInicio(previo: previoJson(), alPedir: (r) => pedidas.add('${r.url}')));
      await e.abrir();
      expect(await e.seguirGuardada({'id': 9, 'vehiculo_id': 1}), isNull);
      expect(pedidas.last, endsWith('/checkin-vehiculos/vehiculo/1?checkin=9'));
      expect(e.fase, FaseInspeccion.mapa);
      expect(e.checkin, 9);
    });

    test('la del servidor sale una vez: lo del teléfono es lo más nuevo', () {
      final e = CheckinVehiculosEstado(Api())
        ..leer(inicioJson(sinTerminar: [
          {'id': 9, 'vehiculo_id': 1, 'fecha': '03/11/2026', 'faltan_fotos': 1, 'faltan_obs': 0, 'preguntas': 3},
          {'id': 8, 'vehiculo_id': 2, 'fecha': '03/11/2026', 'faltan_fotos': 0, 'faltan_obs': 0, 'preguntas': 3},
          {'id': 7, 'vehiculo_id': 77, 'fecha': '03/11/2026', 'faltan_fotos': 0, 'faltan_obs': 0, 'preguntas': 3},
        ]));
      expect(e.guardadasEnServidor.map((f) => f['id']), [9, 8], reason: 'la de un vehículo que ya no está activo no se puede seguir');
      e.pendientes = [PendienteInspeccion(vehiculo: vehiculoJson(1, 'ABC123'), cuando: DateTime(2026), hechas: 1, total: 3, checkin: 9)];
      expect(e.guardadasEnServidor.map((f) => f['id']), [8]);
    });
  });

  group('el borrador', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('vhk');
      Borrador.carpetaDePrueba = tmp;
    });
    tearDown(() {
      Borrador.carpetaDePrueba = null;
      tmp.deleteSync(recursive: true);
    });

    Future<void> dejarGuardar() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('lo hecho sigue ahí aunque la app se cierre, con sus fotos y lo del taller', () async {
      final local = AlmacenEnMemoria();
      final api = apiDeInicio();
      final foto = File('${tmp.path}/camara.jpg')..writeAsBytesSync([1, 2, 3]);

      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1);
      expect(e.fase, FaseInspeccion.km);
      e.escribirKm('2500');
      e.siguiente();
      final p = e.pasos.first;
      e.marcar(p, 5);
      e.escribir(p, 'Bajo');
      await e.ponerFoto(p, foto);
      e.marcarDoc('h0', 'no');
      e.escribirDoc('h0', 'No estaba');
      e.alternarReparacion(p);
      e.cambiarReparacion(e.reps.single, tipo: 'aceite', fecha: '2026-11-20');
      e.escribirComentario('Va bien');
      e.cerrar();
      await dejarGuardar();

      final otra = CheckinVehiculosEstado(api, local: local, miId: 3);
      await otra.abrir();
      final x = otra.pendientes.single;
      expect(x.vehiculoId, 1);
      expect(x.hechas, 1);
      expect(x.total, 3);
      await otra.continuar(x);
      expect(otra.fase, FaseInspeccion.mapa, reason: 'con el odómetro puesto se sigue, no se vuelve a pedir');
      expect(otra.km, '2500');
      expect(otra.puntos[11], 5);
      expect(otra.obs[11], 'Bajo');
      expect(otra.fotos[11]?.existsSync(), isTrue);
      expect(otra.fotos[11]?.path, isNot(foto.path), reason: 'la de la caché la borra Android: va una copia');
      expect(otra.respuestasDocs['h0']?.obs, 'No estaba');
      expect(otra.reps.single.tipo, 'aceite');
      expect(otra.reps.single.de, 11);
      expect(otra.comentario, 'Va bien');
    });

    test('es de quien lo hizo y de ese vehículo', () async {
      final local = AlmacenEnMemoria();
      final api = apiDeInicio();
      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1);
      e.marcar(e.pasos.first, 10);
      e.cerrar();
      await dejarGuardar();
      expect(local.datos.keys, ['u3_borrador_checkin_vehiculo_1']);

      final otro = CheckinVehiculosEstado(api, local: local, miId: 4);
      await otro.abrir();
      expect(otro.pendientes, isEmpty);
    });

    test('solo el odómetro no es una inspección a medias, pero se recuerda', () async {
      final local = AlmacenEnMemoria();
      final api = apiDeInicio();
      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1);
      e.escribirKm('2500');
      e.cerrar();
      await dejarGuardar();

      final otra = CheckinVehiculosEstado(api, local: local, miId: 3);
      await otra.abrir();
      expect(otra.pendientes, isEmpty);
      await otra.abrirVehiculo(1);
      expect(otra.fase, FaseInspeccion.km);
      expect(otra.km, '2500');
    });

    test('«Descartar» borra lo del teléfono', () async {
      final local = AlmacenEnMemoria();
      final api = apiDeInicio();
      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1);
      e.marcar(e.pasos.first, 10);
      e.cerrar();
      await dejarGuardar();

      final otra = CheckinVehiculosEstado(api, local: local, miId: 3);
      await otra.abrir();
      await otra.descartar(otra.pendientes.single);
      expect(otra.pendientes, isEmpty);
    });

    test('tocar un vehículo con una guardada en el borrador sigue esa, no empieza otra', () async {
      final local = AlmacenEnMemoria();
      final pedidas = <String>[];
      final api = apiDeInicio(previo: previoJson(), alPedir: (r) => pedidas.add('${r.url}'));
      local.datos['u3_borrador_checkin_vehiculo_1'] = jsonEncode({
        '_guardado': DateTime.now().toIso8601String(),
        'checkin': 9,
        'km': '2000',
        'puntos': {'11': 10},
        'obs': {'11': 'Sin novedad'},
      });
      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1);
      expect(pedidas.last, endsWith('?checkin=9'));
      expect(e.checkin, 9);
      expect(e.puntos[11], 10, reason: 'lo del teléfono es lo más nuevo');
      expect(e.fase, FaseInspeccion.mapa);
    });

    test('si esa guardada ya la firmó otro, el vehículo se abre limpio en vez de quedarse trancado', () async {
      final local = AlmacenEnMemoria();
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/checkin-vehiculos/inicio')) return respuestaJson(inicioJson());
        if (r.url.queryParameters['checkin'] != null) return respuestaJson({'ok': false, 'msg': 'Esa inspección no se puede seguir: ya se firmó o no es tuya.'}, 422);
        return respuestaJson(cuestionarioJson());
      }));
      local.datos['u3_borrador_checkin_vehiculo_1'] = jsonEncode({
        '_guardado': DateTime.now().toIso8601String(),
        'checkin': 9,
        'puntos': {'11': 10},
      });
      final e = CheckinVehiculosEstado(api, local: local, miId: 3);
      await e.abrir();
      expect(await e.abrirVehiculo(1), isNull);
      expect(e.checkin, 0);
      expect(e.puntos, isEmpty);
      expect(e.fase, FaseInspeccion.km);
    });

    test('lo de una inspección no se mezcla con otra', () async {
      final local = AlmacenEnMemoria();
      local.datos['u3_borrador_checkin_vehiculo_1'] = jsonEncode({
        '_guardado': DateTime.now().toIso8601String(),
        'checkin': 4,
        'puntos': {'11': 0},
      });
      final e = CheckinVehiculosEstado(apiDeInicio(previo: previoJson()), local: local, miId: 3);
      await e.abrir();
      await e.abrirVehiculo(1, checkin: 9);
      expect(e.puntos[11], 8, reason: 'la del servidor, no la de otro borrador');
    });
  });

  group('enviar', () {
    late Directory tmp;

    setUp(() => tmp = Directory.systemTemp.createTempSync('vhk'));
    tearDown(() => tmp.deleteSync(recursive: true));

    File archivo(String nombre) => File('${tmp.path}/$nombre')..writeAsBytesSync(List.filled(2000, 7));

    test('los campos son los del formulario web', () {
      final e = contestada(Api(), conv: 7)
        ..marcarDoc('d0', 'no')
        ..escribirDoc('d0', 'Vencido')
        ..escribirComentario('Todo bien')
        ..agregarReparacion('Pintar');
      e.cambiarReparacion(e.reps.single, tipo: 'aceite', fecha: '2026-11-20', descripcion: 'La puerta');
      final c = e.camposDelEnvio('LOTE', firmaSigue: true);
      expect(c['vehiculo_id'], '1');
      expect(c['kilometraje_actual'], '2500');
      expect(c['observacion_final'], 'Todo bien');
      expect(c['conv'], '7');
      expect(c['fotos_lote'], 'LOTE');
      expect(c['firma_sigue'], '1');
      expect(c.containsKey('avisar_sin_firmar'), isFalse);
      expect(c['puntos[11]'], '10');
      expect(c['resultado[12]'], 'si');
      expect(c.containsKey('puntos[12]'), isFalse);
      expect(c.containsKey('puntos[21]'), isFalse, reason: 'la de solo foto no se marca');
      expect(c['observacion[21]'], 'Sin novedad');
      expect(c['docs_tools_id[herramienta][0]'], '5');
      expect(c['docs_tools_titulo[herramienta][0]'], 'Gato');
      expect(c['docs_tools_detalle[herramienta][0]'], 'Cantidad: 1');
      expect(c['docs_tools_estado[herramienta][0]'], 'si');
      expect(c['docs_tools_foto[documento][0]'], '/uploads/vehiculos/documentos/s.pdf');
      expect(c['docs_tools_estado[documento][0]'], 'no');
      expect(c['docs_tools_checkin_observacion[documento][0]'], 'Vencido');
      expect(c['reparacion_titulo[0]'], 'Pintar');
      expect(c['reparacion_tipo[0]'], 'aceite');
      expect(c['reparacion_fecha[0]'], '2026-11-20');
      expect(c['reparacion_descripcion[0]'], 'La puerta');
    });

    test('lo que no se respondió se manda como no estaba, igual que la web', () {
      final e = contestada(Api());
      e.respuestasDocs.clear();
      expect(e.camposDelEnvio('L')['docs_tools_estado[herramienta][0]'], 'no');
    });

    test('la evidencia de lo que va a reparación se le pasa al taller', () {
      final foto = archivo('a.jpg');
      final e = contestada(Api(), conFotos: true, foto: foto);
      e.alternarReparacion(e.pasos.first);
      e.agregarReparacion('Sin foto');
      final campos = e.porSubir().map((x) => x.campo);
      expect(campos, containsAll(['foto[11]', 'foto[12]', 'foto[21]', 'reparacion_fotos[0][0]']));
      expect(campos, isNot(contains('reparacion_fotos[1][0]')));
    });

    test('las fotos van antes y por tandas de 10, y la firma cierra', () async {
      final pedidos = <(String, String)>[];
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        pedidos.add((r.url.path, cuerpo));
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'success': true, 'recibidas': 10});
        if (r.url.path.endsWith('/firmar')) return respuestaJson({'success': true, 'planificadas': 1, 'id': 9, 'codigo': 'CKV-9', 'pct': 90, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': true});
        return respuestaJson({'success': true, 'redirect': '/x', 'id': 9, 'codigo': 'CKV-9', 'pct': 90, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': false});
      }));
      final e = contestada(api, conv: 7, extras: 20, conFotos: true, foto: archivo('a.jpg'));
      expect(e.fotos.length, 23);
      final fallo = await e.enviar(firma: (archivo: archivo('firma.png'), nombre: 'firma.png', tipo: 'image/png'));
      expect(fallo, isNull);
      expect(pedidos.length, 5, reason: '3 tandas, guardar y firmar');
      for (final p in pedidos.take(3)) {
        expect(p.$1, endsWith('/checkin-vehiculos'));
        expect(p.$2, contains('name="solo_fotos_lote"'));
      }
      expect(RegExp(r'name="foto\[').allMatches(pedidos[0].$2).length, 10);
      expect(pedidos[3].$1, endsWith('/checkin-vehiculos'));
      expect(pedidos[3].$2, contains('name="firma_sigue"'));
      expect(pedidos[3].$2, isNot(contains('filename=')), reason: 'las fotos ya están en el lote');
      expect(pedidos[4].$1, endsWith('/checkin-vehiculos/9/firmar'));
      expect(pedidos[4].$2, contains('name="firma_chofer"'));
      expect(pedidos[4].$2, contains('name="conv"'));
      expect(e.fase, FaseInspeccion.listo);
      expect(aFirmada(e), isTrue);
    });

    test('«Guardar y seguir después» no firma, y una nueva no avisa dos veces', () async {
      final cuerpos = <String>[];
      final rutas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        cuerpos.add(utf8.decode(r.bodyBytes, allowMalformed: true));
        rutas.add(r.url.path);
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'CKV-9', 'pct': 40, 'color': '#d97706', 'estado': 'Regular', 'firmada': false});
      }));
      final e = contestada(api);
      expect(await e.enviar(), isNull);
      expect(rutas.single, endsWith('/checkin-vehiculos'));
      expect(cuerpos.single, isNot(contains('name="firma_sigue"')));
      expect(cuerpos.single, isNot(contains('name="avisar_sin_firmar"')), reason: 'la nueva ya avisa al crearse');
      expect(e.fase, FaseInspeccion.listo);

      final seguida = contestada(api)..checkin = 9;
      cuerpos.clear();
      rutas.clear();
      expect(await seguida.enviar(), isNull);
      expect(rutas.single, endsWith('/checkin-vehiculos/9'));
      expect(cuerpos.single, contains('name="avisar_sin_firmar"'));
    });

    test('si la firma falla, reintentar no duplica las reparaciones ni repite las fotos', () async {
      final cuerpos = <String>[];
      var fallar = true;
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        cuerpos.add(cuerpo);
        if (cuerpo.contains('name="solo_fotos_lote"')) return respuestaJson({'success': true, 'recibidas': 3});
        if (r.url.path.endsWith('/firmar')) {
          if (fallar) return respuestaJson({'success': false, 'error': 'Falta la foto de Nivel de aceite.'}, 422);
          return respuestaJson({'success': true, 'planificadas': 1, 'id': 9, 'codigo': 'CKV-9', 'pct': 90, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': true});
        }
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'CKV-9', 'pct': 90, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': false});
      }));
      final e = contestada(api, conFotos: true, foto: archivo('a.jpg'))..agregarReparacion('Pintar');
      final firma = (archivo: archivo('firma.png'), nombre: 'firma.png', tipo: 'image/png');
      expect(await e.enviar(firma: firma), 'Falta la foto de Nivel de aceite.');
      expect(e.fase, isNot(FaseInspeccion.listo));
      expect(e.enviando, isFalse);
      expect(e.checkin, 9);
      expect(e.fotos, isEmpty);
      expect(e.tieneFoto(e.pasos.first), isTrue, reason: 'pasó a estar guardada');
      expect(e.reps, isEmpty);
      expect(e.repsGuardadas, ['Pintar']);

      fallar = false;
      cuerpos.clear();
      expect(await e.enviar(firma: firma), isNull);
      expect(cuerpos.length, 2, reason: 'guardar y firmar: nada de fotos');
      expect(cuerpos.first, isNot(contains('reparacion_titulo')), reason: '`guardarReparaciones` solo añade: reenviarla la duplica');
      expect(e.fase, FaseInspeccion.listo);
    });

    test('una tanda que falla a medias no repite lo que ya subió', () async {
      var intentos = 0;
      final subidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        final cuerpo = utf8.decode(r.bodyBytes, allowMalformed: true);
        if (cuerpo.contains('name="solo_fotos_lote"')) {
          intentos++;
          if (intentos == 2) throw http.ClientException('sin señal');
          subidas.addAll(RegExp(r'name="foto\[(\d+)\]"').allMatches(cuerpo).map((m) => m.group(1)!));
          return respuestaJson({'success': true, 'recibidas': 10});
        }
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'CKV-9', 'pct': 90, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': false});
      }));
      final e = contestada(api, extras: 20, conFotos: true, foto: archivo('a.jpg'));
      expect(await e.enviar(), startsWith('Sin conexión'));
      expect(e.fotos.length, 23, reason: 'lo respondido sigue aquí');
      expect(await e.enviar(), isNull);
      expect(subidas.length, 23);
      expect(subidas.toSet().length, 23, reason: 'cada foto una sola vez');
    });

    test('la respuesta del lote es {success}: un {success: false} no se da por bueno', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'success': false, 'error': 'Falta la clave del envío de fotos.'})));
      final e = contestada(api, conFotos: true, foto: archivo('a.jpg'));
      expect(await e.enviar(), 'Falta la clave del envío de fotos.');
      expect(e.fase, isNot(FaseInspeccion.listo));
    });
  });

  group('la herramienta', () {
    late int camaras;

    setUp(() {
      camaras = 0;
      camaraDePrueba = (lado, calidad, frontal) async {
        camaras++;
        expect(lado, 1280, reason: 'lo que achica la web');
        expect(calidad, 40);
        return XFile('foto.jpg');
      };
    });
    tearDown(() => camaraDePrueba = null);

    Future<CheckinVehiculosEstado> hastaLaPrimera(WidgetTester tester) async {
      final e = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: e));
      await tester.tap(find.byKey(const ValueKey('vk_vehiculo_1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vk_km')), '2500');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_seguir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_seguir')));
      await tester.pumpAndSettle();
      return e;
    }

    testWidgets('lista los vehículos con su último checkin y busca sin acentos', (tester) async {
      final e = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: e));
      expect(find.text('¿Qué vehículo vas a revisar?'), findsOneWidget);
      expect(find.text('ABC123'), findsOneWidget);
      expect(find.text('Sin checkin'), findsOneWidget);
      expect(find.text('92 %'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('vk_buscar')), 'chevrolet');
      await tester.pumpAndSettle();
      expect(find.text('ABC123'), findsNothing);
      expect(find.text('XYZ987'), findsOneWidget);
    });

    testWidgets('el odómetro se pide, avisa si es menos y escribe con miles', (tester) async {
      final e = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: e));
      await tester.tap(find.byKey(const ValueKey('vk_vehiculo_1')));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuánto marca el odómetro?'), findsOneWidget);
      expect(find.text('Última lectura: 1.000 km'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_seguir')));
      await tester.pump();
      expect(find.text('Anota lo que marca el odómetro.'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vk_km')), '900');
      await tester.pump();
      expect(find.text('Es menos que la última lectura (1.000 km). Revísalo.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('vk_km')), '423533');
      await tester.pump();
      expect(e.km, '423533');
      expect(find.text('423.533'), findsOneWidget);
    });

    testWidgets('la vía rápida: marcar abre la cámara y con un 10 la foto pasa sola', (tester) async {
      final e = await hastaLaPrimera(tester);
      expect(find.text('Nivel de aceite'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_p_10')));
      await tester.pump();
      await tester.pump();
      expect(camaras, 1);
      expect(e.obs[11], 'Sin novedad');
      expect(e.i, 0, reason: 'un momento para ver la miniatura');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(e.i, 1);
      expect(find.text('¿Tiene fugas?'), findsOneWidget);
    });

    testWidgets('lo que está mal se detiene a pedir la observación', (tester) async {
      final e = await hastaLaPrimera(tester);
      await tester.tap(find.byKey(const ValueKey('vk_p_5')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(e.i, 0);
      expect(find.text('Necesita atención'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_frase_Desgaste visible')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(e.obs[11], 'Desgaste visible');
      expect(e.i, 1);
    });

    testWidgets('si cierran la cámara sin foto, deja de abrirse sola', (tester) async {
      camaraDePrueba = (lado, calidad, frontal) async {
        camaras++;
        return null;
      };
      final e = await hastaLaPrimera(tester);
      await tester.tap(find.byKey(const ValueKey('vk_p_10')));
      await tester.pumpAndSettle();
      expect(camaras, 1);
      e.irA(1);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_r_si')));
      await tester.pumpAndSettle();
      expect(camaras, 1);
      await tester.tap(find.byKey(const ValueKey('vk_foto_12')));
      await tester.pumpAndSettle();
      expect(camaras, 2, reason: 'con su botón se sigue pudiendo');
    });

    testWidgets('al acabar la sección vuelve al mapa, que dice por dónde seguir', (tester) async {
      final e = await hastaLaPrimera(tester);
      await tester.tap(find.byKey(const ValueKey('vk_p_10')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_r_si')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('Sección lista'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(e.fase, FaseInspeccion.mapa);
      expect(find.text('2 de 2'), findsOneWidget);
      expect(find.text('Seguir con «Exterior»'), findsOneWidget);
      expect(find.text('Guardar y seguir después'), findsOneWidget);
      expect(find.byKey(const ValueKey('vk_mapa_docs')), findsOneWidget);
    });

    testWidgets('«atrás» desde una pregunta va al mapa, y desde el mapa a la lista sin perder nada', (tester) async {
      final e = await hastaLaPrimera(tester);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(e.fase, FaseInspeccion.mapa);
      await tester.tap(find.byTooltip('Atrás'));
      await tester.pumpAndSettle();
      expect(e.fase, FaseInspeccion.vehiculos);
    });

    testWidgets('lo que va a bordo se marca de una vez, y el «No» deja escribir', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      await s.abrirVehiculo(1);
      s
        ..km = '2500'
        ..irAFase(FaseInspeccion.docs);
      await tester.pumpAndSettle();
      expect(find.text('¿Va todo a bordo?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_doc_no_h0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('vk_doc_obs_h0')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_todo_si')));
      await tester.pumpAndSettle();
      expect(s.respuestasDocs['h0']?.estado, 'no', reason: 'no pisa lo que ya se marcó');
      expect(s.respuestasDocs['d0']?.estado, 'si');
      expect(find.byKey(const ValueKey('vk_todo_si')), findsNothing);
    });

    testWidgets('el taller propone lo que salió mal y deja agregar', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      await s.abrirVehiculo(1);
      s
        ..km = '2500'
        ..marcar(s.pasos.first, 5)
        ..irAFase(FaseInspeccion.reparar);
      await tester.pumpAndSettle();
      expect(find.text('¿Algo para el taller?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_rep_de_11')));
      await tester.pumpAndSettle();
      expect(s.reps.single.titulo, 'Nivel de aceite');
      expect(find.text('Correctivo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_rep_de_11')));
      await tester.pumpAndSettle();
      expect(s.reps, isEmpty);

      await tester.enterText(find.byKey(const ValueKey('vk_rep_nueva')), 'Pintar la puerta');
      await tester.tap(find.byKey(const ValueKey('vk_rep_mas')));
      await tester.pumpAndSettle();
      expect(find.text('Pintar la puerta'), findsOneWidget);
      await tester.tap(find.byTooltip('Quitar Pintar la puerta'));
      await tester.pumpAndSettle();
      expect(s.reps, isEmpty);
    });

    testWidgets('revisar dice lo que falta; completa, pasa a la firma', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      await s.abrirVehiculo(1);
      s
        ..km = '2500'
        ..marcar(s.pasos.first, 10)
        ..irAFase(FaseInspeccion.revisar);
      await tester.pumpAndSettle();
      expect(find.text('Revisa antes de enviar'), findsOneWidget);
      expect(find.text('Para firmar falta'), findsOneWidget);
      expect(find.text('Completar lo que falta'), findsOneWidget);
      expect(find.textContaining('1 por marcar, 3 fotos, 2 observaciones, 2 documentos o herramientas'), findsOneWidget);

      for (final p in s.pasos) {
        s.previas[p.id] = const FotoPrevia(url: 'x');
        s.obs[p.id] = 'Sin novedad';
      }
      s
        ..marcarSiNo(s.pasos[1], 'si')
        ..todoABordo();
      await tester.pumpAndSettle();
      expect(find.text('Para firmar falta'), findsNothing);
      expect(find.text('Pasar a la firma'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_seguir')));
      await tester.pumpAndSettle();
      expect(find.text('Firma del chofer'), findsOneWidget);
      expect(find.text('Pásale el teléfono a Pedro Ruiz para que firme que está conforme.'), findsOneWidget);
    });

    testWidgets('sin firma no se envía, y «Firmar después» pregunta antes de guardar', (tester) async {
      final enviados = <String>[];
      final api = Api(cliente: MockClient((r) async {
        if (r.method == 'GET') return respuestaJson(r.url.path.endsWith('/inicio') ? inicioJson() : cuestionarioJson());
        enviados.add(r.url.path);
        return respuestaJson({'success': true, 'id': 9, 'codigo': 'CKV-9', 'pct': 100, 'color': '#16a34a', 'estado': 'Excelente', 'firmada': false});
      }));
      final s = CheckinVehiculosEstado(api);
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      await s.abrirVehiculo(1);
      s
        ..km = '2500'
        ..irAFase(FaseInspeccion.firma);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_seguir')));
      await tester.pump();
      expect(find.text('Falta la firma del chofer.'), findsOneWidget);
      expect(enviados, isEmpty);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('vk_secundario')));
      await tester.pumpAndSettle();
      expect(find.text('¿Dejarla sin firmar?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('vk_sin_firma_si')));
      await tester.pumpAndSettle();
      expect(enviados.single, endsWith('/checkin-vehiculos'));
      expect(find.text('Inspección CKV-9 guardada sin firmar. La sigues cuando quieras.'), findsOneWidget);
      expect(find.text('Revisar otro vehículo'), findsOneWidget);
    });

    testWidgets('sin el odómetro no se guarda: se vuelve a pedir', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio());
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      await s.abrirVehiculo(1);
      s
        ..marcar(s.pasos.first, 10)
        ..irAFase(FaseInspeccion.mapa);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vk_secundario')));
      await tester.pumpAndSettle();
      expect(s.fase, FaseInspeccion.km);
    });

    testWidgets('lo pendiente sale arriba: lo del teléfono y lo guardado sin firmar', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio(sinTerminar: [
        {'id': 8, 'vehiculo_id': 2, 'fecha': 'hoy', 'faltan_fotos': 2, 'faltan_obs': 1, 'preguntas': 3},
      ]));
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      expect(find.text('Tienes una inspección sin terminar'), findsOneWidget);
      expect(find.text('Guardada hoy'), findsOneWidget);
      expect(find.text('Faltan 2 fotos y 1 observación'), findsOneWidget);
      expect(find.text('Empezar una nueva'), findsOneWidget);
      expect(find.byKey(const ValueKey('vk_seguir_guardada_8')), findsOneWidget);
    });

    testWidgets('quien supervisa ve las de otros, y con quién las empezó', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio(sinTerminar: [
        {'id': 8, 'vehiculo_id': 2, 'fecha': 'hoy', 'faltan_fotos': 0, 'faltan_obs': 0, 'preguntas': 3, 'mia': false, 'quien': 'Ana Díaz'},
        {'id': 7, 'vehiculo_id': 1, 'fecha': '01/11/2026', 'faltan_fotos': 0, 'faltan_obs': 0, 'preguntas': 3, 'mia': true, 'quien': 'Yo'},
      ]));
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      expect(find.text('Hay 2 inspecciones sin terminar'), findsOneWidget);
      expect(find.text('Sigue la que quieras o empieza una nueva más abajo.'), findsOneWidget);
      expect(find.text('Guardada hoy por Ana Díaz'), findsOneWidget);
      expect(find.text('Guardada el 01/11/2026'), findsOneWidget, reason: 'la propia no dice de quién es');
    });

    testWidgets('desde un vehículo de Mi panel entra directo y al volver sale', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio(), vehiculoInicial: 1);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => CheckinVehiculosPantalla(estado: s))), child: const Text('abrir')),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cuánto marca el odómetro?'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget);
    });

    testWidgets('sin el vehículo en la lista lo dice', (tester) async {
      final s = CheckinVehiculosEstado(apiDeInicio(), vehiculoInicial: 44);
      await pintar(tester, CheckinVehiculosPantalla(estado: s));
      expect(find.text('Ese vehículo ya no está activo.'), findsOneWidget);
    });
  });

  group('la firma', () {
    testWidgets('con el dedo: un toque no es una firma, y Borrar empieza de nuevo', (tester) async {
      final c = FirmaControlador();
      addTearDown(c.dispose);
      await pintar(tester, Scaffold(body: LienzoFirma(c: c, alto: 200)));
      expect(find.text('Firma aquí con el dedo'), findsOneWidget);

      await tester.tap(find.byType(LienzoFirma));
      await tester.pump();
      expect(c.lista, isFalse);
      expect(find.text('Firma aquí con el dedo'), findsNothing);

      final dedo = await tester.startGesture(tester.getCenter(find.byType(LienzoFirma)));
      for (var k = 1; k <= 4; k++) {
        await dedo.moveBy(Offset(10.0 * k, 3));
      }
      await dedo.up();
      await tester.pump();
      expect(c.lista, isTrue);
      expect(c.trazos.length, 2);

      c.borrar();
      await tester.pump();
      expect(c.lista, isFalse);
      expect(find.text('Firma aquí con el dedo'), findsOneWidget);
    });

    testWidgets('un segundo dedo no raya la firma', (tester) async {
      final c = FirmaControlador();
      addTearDown(c.dispose);
      await pintar(tester, Scaffold(body: LienzoFirma(c: c, alto: 200)));
      final centro = tester.getCenter(find.byType(LienzoFirma));
      final uno = await tester.startGesture(centro);
      final dos = await tester.startGesture(centro + const Offset(40, 0), pointer: 9);
      await dos.moveBy(const Offset(10, 10));
      expect(c.trazos.length, 1);
      expect(c.trazos.first.length, 1);
      await dos.up();
      await uno.up();
    });

    testWidgets('sale como un PNG', (tester) async {
      final c = FirmaControlador();
      addTearDown(c.dispose);
      c.empezar(1, const Offset(10, 10), const Size(120, 60));
      c.seguir(1, const Offset(60, 30));
      final png = await tester.runAsync(() => c.comoPng(escala: 1));
      expect(png, isNotNull);
      expect(png!.take(4), [0x89, 0x50, 0x4E, 0x47]);
    });
  });

  group('Mi panel', () {
    Map<String, dynamic> filaFlota(int id, String placa, {String tipo = 'van', List<Map<String, dynamic>> alertas = const []}) => {
          ...vehiculoJson(id, placa, ultimoPct: 92),
          'tipo': tipo,
          'tipo_nombre': tipo == 'van' ? 'Van' : 'Moto',
          'color_pct': '#16a34a',
          'alertas': alertas,
          'urge': alertas.isNotEmpty,
        };
    Map<String, dynamic> filaCheckin(int id, {bool firmada = true, bool puedeSeguir = false}) => {
          'id': id,
          'codigo': 'CKV-$id',
          'fecha': '03/11/2026',
          'hora': '9:10 am',
          'vehiculo_id': 1,
          'placa': 'ABC123',
          'vehiculo': 'Toyota Hilux',
          'inspector': 'Jesus Ruiz',
          'km': 2500,
          'pct': 88,
          'color': '#16a34a',
          'estado': 'Excelente',
          'flujo': firmada ? 'finalizado' : 'borrador',
          'firmada': firmada,
          'puede_seguir': puedeSeguir,
        };
    Map<String, dynamic> detalleVehiculo({bool puedeHacer = true}) => {
          ...filaFlota(1, 'ABC123', alertas: [
            {'nivel': 'mal', 'texto': 'Seguro vencido'},
          ]),
          'seguro': '01/02/2027',
          'circulacion': '',
          'observaciones': 'Va con el aire malo',
          'puede_hacer': puedeHacer,
          'herramientas': [
            {'nombre': 'Gato', 'cantidad': 1, 'estado': 'Malo', 'mal': true, 'foto': null},
          ],
          'documentos': [
            {'titulo': 'Título', 'vence': '01/02/2027', 'dias': 90, 'url': null},
          ],
          'checkins': [filaCheckin(5)],
          'km_historial': [
            {'fecha': '03/11/2026', 'km': 2500, 'origen': 'Inspección', 'recorrido': 500},
          ],
          'diario': [
            {'fecha': '03/11/2026', 'hora': '7:00 am', 'por': 'Pedro', 'alertas': 1},
          ],
          'gasolina': {
            'litros_mes': 120.5,
            'litros_total': 1000,
            'movimientos': [
              {'id': 1, 'fecha': '03/11/2026', 'tipo': 'carga', 'tipo_texto': 'Carga', 'combustible': 'Gasolina', 'litros': 40, 'entra': false, 'lugar': 'Patio', 'placa': 'ABC123', 'vehiculo': 'Hilux', 'observacion': ''},
            ],
          },
          'planificacion': [
            {'id': 1, 'titulo': 'Cambio de aceite', 'descripcion': '', 'estado': 'vencido', 'estado_texto': 'Vencido', 'tipo': 'Preventivo', 'fecha': '01/11/2026', 'vehiculo_id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux'},
          ],
          'mantenimientos': [
            {'id': 1, 'titulo': 'Frenos', 'tipo': 'Correctivo', 'fecha': '01/10/2026', 'proveedor': 'Taller Sur', 'km': 2000, 'observacion': '', 'vehiculo_id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux'},
          ],
        };
    Map<String, dynamic> detalleCheckin({bool puedeSeguir = false, bool firmada = false, Map<String, dynamic>? firma}) => {
          ...filaCheckin(5, firmada: firmada),
          'total': 80,
          'maximo': 100,
          'comentario': 'Revisado con el chofer',
          'firma': firma,
          'faltan_fotos': firmada ? 0 : 2,
          'faltan_obs': firmada ? 0 : 1,
          'puede_seguir': puedeSeguir,
          'secciones': [
            {
              'seccion': 'Motor',
              'obtenidos': 15,
              'maximo': 20,
              'filas': [
                {'pregunta': 'Nivel de aceite', 'puntos': 5, 'resultado': null, 'obs': 'Bajo', 'foto': null},
                {'pregunta': '¿Tiene fugas?', 'puntos': 10, 'resultado': 'SI', 'obs': 'Sin novedad', 'foto': null},
              ],
            },
            {
              'seccion': 'Exterior',
              'obtenidos': 10,
              'maximo': 10,
              'filas': [
                {'pregunta': 'Foto del frente', 'puntos': 10, 'resultado': null, 'obs': 'Evidencia tomada', 'foto': null},
              ],
            },
          ],
          'docs': [
            {'titulo': 'Gato', 'tipo': 'herramienta', 'estaba': false, 'obs': 'Se lo llevaron'},
          ],
          'reparaciones': [
            {'titulo': 'Nivel de aceite', 'tipo': 'Correctivo', 'descripcion': 'Rellenar', 'fecha': '', 'fotos': []},
          ],
        };

    Api apiDelPanel(List<String> rutas, {bool veTodo = true, bool veLoDemas = true, bool puedeHacer = true}) => Api(cliente: MockClient((r) async {
          final p = r.url.path;
          rutas.add('${r.url}');
          if (p.endsWith('/mi-panel/vehiculos/inicio')) {
            return respuestaJson({'ok': true, 've_todo': veTodo, 've_checkins': veLoDemas, 've_combustible': veLoDemas, 've_mantenimiento': veLoDemas, 'puede_hacer': puedeHacer});
          }
          if (p.endsWith('/flota')) {
            return respuestaJson({
              'resumen': {'activos': 2, 'vencidas': 3, 'pendientes': 1, 'litros_mes': 120.5, 'sin_firmar': 4},
              'filas': [
                filaFlota(1, 'ABC123', alertas: [
                  {'nivel': 'mal', 'texto': 'Seguro vencido'},
                  {'nivel': 'ojo', 'texto': 'Cambio de aceite'},
                  {'nivel': 'ojo', 'texto': 'No sale'},
                ]),
                filaFlota(2, 'MOTO77', tipo: 'moto'),
              ],
            });
          }
          if (p.endsWith('/vehiculos/checkins')) {
            final pagina = r.url.queryParameters['pagina'];
            return respuestaJson({
              'filas': [filaCheckin(pagina == '2' ? 6 : 5, firmada: pagina == '2')],
              'mas': pagina == '1',
              'cuentas': {'borrador': 4, 'finalizado': 10},
            });
          }
          if (p.endsWith('/combustible')) {
            return respuestaJson({
              'depositos': [
                {'lugar': 'Patio', 'combustible': 'Gasoil', 'litros': 1200, 'minimo': 2000, 'bajo': true},
              ],
              'cargado': 300,
              'entrado': 500,
              'por_tipo': [
                {'combustible': 'Gasolina', 'litros': 300},
              ],
              'por_vehiculo': [
                {'id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux', 'litros': 300, 'cargas': 3},
              ],
              'movimientos': [
                {'id': 1, 'fecha': '03/11/2026', 'tipo': 'carga', 'tipo_texto': 'Carga', 'combustible': 'Gasolina', 'litros': 40, 'entra': false, 'lugar': 'Patio', 'placa': 'ABC123', 'vehiculo': 'Hilux', 'observacion': ''},
                {'id': 2, 'fecha': '02/11/2026', 'tipo': 'entrada', 'tipo_texto': 'Entrada', 'combustible': 'Gasoil', 'litros': 500, 'entra': true, 'lugar': 'Patio', 'placa': '', 'vehiculo': '', 'observacion': ''},
              ],
            });
          }
          if (p.endsWith('/mantenimiento')) {
            return respuestaJson({
              'trabajos': [
                {'id': 1, 'titulo': 'Cambio de aceite', 'descripcion': '', 'estado': 'vencido', 'estado_texto': 'Vencido', 'tipo': 'Preventivo', 'fecha': '01/11/2026', 'vehiculo_id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux'},
                {'id': 2, 'titulo': 'Neumáticos', 'descripcion': '', 'estado': 'pendiente', 'estado_texto': 'Pendiente', 'tipo': 'Revisión', 'fecha': '10/11/2026', 'vehiculo_id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux'},
              ],
              'hechos': [
                {'id': 3, 'titulo': 'Frenos', 'tipo': 'Correctivo', 'fecha': '01/10/2026', 'proveedor': 'Taller Sur', 'km': 2000, 'observacion': '', 'vehiculo_id': 1, 'placa': 'ABC123', 'vehiculo': 'Hilux'},
              ],
            });
          }
          if (p.contains('/vehiculos/checkins/')) return respuestaJson(detalleCheckin());
          return respuestaJson(detalleVehiculo());
        }));

    test('la sección y su número llegan del panel', () {
      final p = MiPanel.fromJson({
        'datos': {
          'secciones': {'vehiculos': true},
        },
        'vehiculos_vencidas': 3,
      });
      expect(p.ve('vehiculos'), isTrue);
      expect(p.vehiculosVencidas, 3);
    });

    test('las pestañas son las que el permiso deja', () {
      final e = VehiculosPanelEstado(Api())..leerInicio({'ve_todo': true, 've_checkins': true, 've_combustible': false, 've_mantenimiento': true, 'puede_hacer': false});
      expect(e.pestanas.map((p) => p.$1), ['flota', 'checkins', 'taller']);
    });

    testWidgets('la flota: cifras, avisos, filtros y el botón de hacer un checkin', (tester) async {
      final rutas = <String>[];
      await pintar(tester, VehiculosPanelPantalla(api: apiDelPanel(rutas)));
      expect(find.text('2'), findsWidgets);
      expect(find.text('trabajos vencidos'), findsOneWidget);
      expect(find.text('120,5'), findsOneWidget);
      expect(find.text('checkins sin firmar'), findsOneWidget);
      expect(find.text('ABC123'), findsOneWidget);
      expect(find.text('Seguro vencido'), findsOneWidget);
      expect(find.text('Cambio de aceite'), findsOneWidget);
      expect(find.text('No sale'), findsNothing, reason: 'dos avisos por tarjeta, como la web');
      expect(find.text('Hacer un checkin'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('vp_filtro_alertas')));
      await tester.pumpAndSettle();
      expect(find.text('MOTO77'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('vp_filtro_todos')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('vp_buscar')), 'moto');
      await tester.pumpAndSettle();
      expect(find.text('ABC123'), findsNothing);
      expect(find.text('MOTO77'), findsOneWidget);
    });

    testWidgets('sin permiso de hacer no ofrece el botón, y sin los demás no hay pestañas', (tester) async {
      await pintar(tester, VehiculosPanelPantalla(api: apiDelPanel([], veLoDemas: false, puedeHacer: false)));
      expect(find.text('Hacer un checkin'), findsNothing);
      expect(find.byKey(const ValueKey('vp_tab_flota')), findsNothing);
      expect(find.text('trabajos vencidos'), findsNothing);
      expect(find.text('checkins sin firmar'), findsNothing);
      expect(find.text('2'), findsWidgets);
    });

    testWidgets('los checkins: «sin firmar» desde su cifra, y «Ver más»', (tester) async {
      final rutas = <String>[];
      await pintar(tester, VehiculosPanelPantalla(api: apiDelPanel(rutas)));
      await tester.tap(find.byKey(const ValueKey('vp_cifra_sin_firmar')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('flujo=borrador'));
      expect(find.text('Sin firmar'), findsWidgets);
      expect(find.text('Toyota Hilux'), findsOneWidget);
      expect(find.text('88 %'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('vp_mas')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('pagina=2'));
      expect(find.byKey(const ValueKey('vp_checkin_5')), findsOneWidget);
      expect(find.byKey(const ValueKey('vp_checkin_6')), findsOneWidget);
      expect(find.byKey(const ValueKey('vp_mas')), findsNothing);
    });

    testWidgets('un borrador se sigue desde la lista, sin entrar en él', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/mi-panel/vehiculos/inicio')) return respuestaJson({'ok': true, 've_todo': true, 've_checkins': true, 'puede_hacer': true});
        if (r.url.path.endsWith('/flota')) {
          return respuestaJson({
            'resumen': {'activos': 1, 'vencidas': 0, 'litros_mes': 0, 'sin_firmar': 2},
            'filas': [],
          });
        }
        return respuestaJson({
          'filas': [filaCheckin(5, firmada: false, puedeSeguir: true), filaCheckin(6, firmada: false)],
          'mas': false,
          'cuentas': {'borrador': 2, 'finalizado': 0},
        });
      }));
      await pintar(tester, VehiculosPanelPantalla(api: api));
      await tester.tap(find.byKey(const ValueKey('vp_tab_checkins')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('vp_continuar_5')), findsOneWidget);
      expect(find.byKey(const ValueKey('vp_continuar_6')), findsNothing, reason: 'la que no puede seguir no lo ofrece');
    });

    testWidgets('la gasolina: período, depósitos bajos y movimientos', (tester) async {
      final rutas = <String>[];
      await pintar(tester, VehiculosPanelPantalla(api: apiDelPanel(rutas)));
      await tester.tap(find.byKey(const ValueKey('vp_tab_gasolina')));
      await tester.pumpAndSettle();
      expect(rutas.last, contains('periodo=mes'));
      expect(find.text('1.200 L'), findsOneWidget);
      expect(find.text('Bajo el mínimo'), findsOneWidget);
      expect(find.text('En los depósitos'), findsOneWidget);

      await tocar(tester, const ValueKey('vp_periodo_anio'));
      expect(rutas.last, contains('periodo=anio'));

      await tester.scrollUntilVisible(find.text('+500 L'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('−40 L'), findsOneWidget);
      expect(find.text('+500 L'), findsOneWidget);
    });

    testWidgets('el taller: vencidos primero, y pendientes y hechos en sus chips', (tester) async {
      await pintar(tester, VehiculosPanelPantalla(api: apiDelPanel([])));
      await tester.tap(find.byKey(const ValueKey('vp_tab_taller')));
      await tester.pumpAndSettle();
      expect(find.text('Cambio de aceite'), findsOneWidget);
      expect(find.text('Neumáticos'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('vp_taller_pendiente')));
      await tester.pumpAndSettle();
      expect(find.text('Neumáticos'), findsOneWidget);
      await tocar(tester, const ValueKey('vp_taller_hecho'));
      expect(find.text('Frenos'), findsOneWidget);
      expect(find.text('Hecho'), findsOneWidget);
    });

    testWidgets('el vehículo trae lo suyo por apartados', (tester) async {
      final rutas = <String>[];
      await pintar(tester, VehiculoPantalla(api: apiDelPanel(rutas), id: 1));
      expect(rutas.single, endsWith('/mi-panel/vehiculos/1'));
      expect(find.text('Toyota Hilux'), findsWidgets);
      expect(find.text('Van · Blanco · 2020 · Gasolina'), findsOneWidget, reason: 'en el vehículo, `combustible` es el TIPO');
      expect(find.text('Pedro Ruiz'), findsOneWidget);
      expect(find.text('Seguro vencido'), findsOneWidget);
      expect(find.text('Hacer checkin'), findsOneWidget);
      expect(find.byKey(const ValueKey('vp_checkin_5')), findsOneWidget);
      expect(find.text('Revisión diaria'), findsOneWidget);
      expect(find.text('1 aviso'), findsOneWidget);

      await tocar(tester, const ValueKey('vp_parte_km'));
      expect(find.text('2.500 km'), findsOneWidget);
      expect(find.text('+500 km'), findsOneWidget);

      await tocar(tester, const ValueKey('vp_parte_gasolina'));
      expect(find.text('120,5 L'), findsOneWidget, reason: '`gasolina` son los litros');
      expect(find.text('−40 L'), findsOneWidget);

      await tocar(tester, const ValueKey('vp_parte_taller'));
      expect(find.text('Vencido'), findsOneWidget);
      expect(find.text('Frenos'), findsOneWidget);

      await tocar(tester, const ValueKey('vp_parte_bordo'));
      expect(find.text('Vencimientos'), findsOneWidget);
      expect(find.text('Gato'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Va con el aire malo'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Vence el 01/02/2027'), findsOneWidget);
    });

    testWidgets('sin lectura del odómetro lo dice', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        final v = detalleVehiculo()..['km'] = null;
        return respuestaJson(v);
      }));
      await pintar(tester, VehiculoPantalla(api: api, id: 1));
      expect(find.text('Sin lectura del odómetro'), findsOneWidget);
    });

    testWidgets('la inspección: lo que salió mal abre su sección, y falta la firma', (tester) async {
      final rutas = <String>[];
      await pintar(tester, InspeccionVehiculoPantalla(api: apiDelPanel(rutas), id: 5));
      expect(rutas.single, endsWith('/mi-panel/vehiculos/checkins/5'));
      expect(find.text('Inspección CKV-5'), findsOneWidget);
      expect(find.text('88 %'), findsOneWidget);
      expect(find.text('80 de 100 puntos'), findsOneWidget);
      expect(find.text('Para firmarla faltan 2 fotos y 1 observación.'), findsOneWidget);
      expect(find.text('Revisado con el chofer'), findsOneWidget);
      expect(find.text('Para el taller'), findsOneWidget);
      expect(find.text('5/10'), findsOneWidget, reason: 'con algo mal, abierta');
      expect(find.text('Sí'), findsOneWidget);
      expect(find.text('Foto del frente'), findsNothing, reason: 'sin nada mal, plegada');

      await tester.scrollUntilVisible(find.byKey(const ValueKey('vp_seccion_Exterior')), 200, scrollable: find.byType(Scrollable).first);
      await tocar(tester, const ValueKey('vp_seccion_Exterior'));
      expect(find.text('Foto del frente'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('No estaba'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Se lo llevaron'), findsOneWidget);
    });

    testWidgets('«Continuar la inspección» solo a quien la puede seguir', (tester) async {
      await pintar(tester, InspeccionVehiculoPantalla(api: apiDelPanel([]), id: 5));
      expect(find.byKey(const ValueKey('vp_continuar')), findsNothing);

      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleCheckin(puedeSeguir: true))));
      await pintar(tester, InspeccionVehiculoPantalla(api: api, id: 5, key: const ValueKey('otra')));
      expect(find.byKey(const ValueKey('vp_continuar')), findsOneWidget);
    });

    testWidgets('firmada en papel: un documento, no una imagen', (tester) async {
      final api = Api(cliente: MockClient((r) async => respuestaJson(detalleCheckin(firmada: true, firma: {'url': 'https://x/firma.pdf', 'imagen': false}))));
      await pintar(tester, InspeccionVehiculoPantalla(api: api, id: 5));
      expect(find.text('Firmada'), findsWidgets);
      expect(find.text('Documento firmado'), findsOneWidget);
    });
  });

  group('la ficha', () {
    FichaAccion ficha({String evento = 'firmada', bool firmada = true, int alertas = 2, int reparaciones = 1, String comentario = 'Va bien', int fotos = 3}) => FichaAccion.fromJson({
          'clave': 'checkin_vehiculos',
          'entidad_tipo': 'checkin_vehiculo',
          'entidad_id': 5,
          'snapshot': {
            'titulo': 'Checkin de vehículo',
            'evento': evento,
            'checkin_id': 5,
            'codigo': 'CKV-5',
            'vehiculo_id': 1,
            'placa': 'ABC123',
            'vehiculo': 'Toyota Hilux',
            'tipo_nombre': 'Camión',
            'responsable': 'Pedro Ruiz',
            'km': 423533,
            'pct': 88,
            'color': '#16a34a',
            'estado': 'Excelente',
            'total': 88,
            'maximo': 100,
            'firmada': firmada,
            'por': 'Jesus Ruiz',
            'fecha': '04/11/2026',
            'hora': '9:10 am',
            'comentario': comentario,
            'alertas': alertas == 0
                ? []
                : [
                    {'p': 'Nivel de aceite', 'puntos': 5, 'no': false},
                    {'p': '¿Tiene extintor?', 'puntos': 0, 'no': true},
                  ],
            'alertas_total': alertas,
            'reparaciones': reparaciones == 0 ? [] : ['Cambiar aceite'],
            'reparaciones_total': reparaciones,
            'fotos': [
              for (var i = 0; i < fotos; i++) {'p': 'Foto $i', 'foto': 'uploads/sigeh/checkin_fotos/f$i.jpg'},
            ],
            'fotos_total': fotos + 4,
          },
        });

    Future<void> verFicha(WidgetTester tester, FichaAccion f, {Api? api}) => pintar(
          tester,
          Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: TarjetaFicha(ficha: f, contexto: ContextoFicha(api: api ?? Api())))),
        );

    testWidgets('pinta el snapshot: porcentaje, vehículo, placa, lo que hay que revisar', (tester) async {
      await verFicha(tester, ficha());
      expect(find.text('Checkin de vehículo'), findsOneWidget);
      expect(find.text('88 % · Excelente'), findsOneWidget);
      expect(find.text('Toyota Hilux'), findsOneWidget);
      expect(find.text('ABC123'), findsOneWidget);
      expect(find.text('✅ Firmada por el chofer'), findsOneWidget);
      expect(find.text('⚠️ Hay 2 cosas por revisar'), findsOneWidget);
      expect(find.text('5/10'), findsOneWidget);
      expect(find.text('No'), findsOneWidget, reason: 'una de sí o no se lee como un «No», no como 0/10');
      expect(find.text('🔧 1 reparación'), findsOneWidget);
      expect(find.text('Cambiar aceite'), findsOneWidget);
      expect(find.text('Va bien'), findsOneWidget);
      expect(find.text('423.533 km'), findsOneWidget);
      expect(find.text('Pedro Ruiz'), findsOneWidget);
      expect(find.text('88 de 100'), findsOneWidget);
      expect(find.text('7 fotos'), findsOneWidget, reason: 'las que tiene, no solo las que trae la ficha');
      expect(find.text('Ver la inspección'), findsOneWidget);
    });

    testWidgets('sin firmar lo dice, y sin nada que revisar no deja hueco', (tester) async {
      await verFicha(tester, ficha(evento: 'sin_firmar', firmada: false, alertas: 0, reparaciones: 0, comentario: '', fotos: 0));
      expect(find.text('⏳ Falta la firma del chofer'), findsOneWidget);
      expect(find.textContaining('por revisar'), findsNothing);
      expect(find.textContaining('reparaci'), findsNothing);
      expect(find.text('📝 OBSERVACIÓN'), findsNothing);
    });

    testWidgets('eliminada no se puede abrir', (tester) async {
      await verFicha(tester, ficha(evento: 'eliminada', firmada: false, fotos: 0));
      expect(find.text('🗑️ Inspección eliminada'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha_ver_inspeccion')), findsNothing);
    });

    testWidgets('«Ver la inspección» abre su pantalla, para quien le llegó aunque no vea el módulo', (tester) async {
      final pedidas = <String>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r.url.path);
        return respuestaJson({'message': 'Esa inspección no existe.'}, 404);
      }));
      await verFicha(tester, ficha(fotos: 0), api: api);
      await tester.tap(find.byKey(const ValueKey('ficha_ver_inspeccion')));
      await tester.pumpAndSettle();
      expect(pedidas.single, endsWith('/mi-panel/vehiculos/checkins/5'));
    });
  });
}

bool aFirmada(CheckinVehiculosEstado e) => e.hecho?['firmada'] == true;
