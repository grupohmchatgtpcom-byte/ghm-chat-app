import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/checkin_equipos_estado.dart';
import 'package:chat_ghm/estado/equipo_formulario_estado.dart';
import 'package:chat_ghm/pantallas/checkin_equipos.dart';
import 'package:chat_ghm/pantallas/equipo_formulario.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

// Cámaras, Wi-Pods y GPS en «Checkin equipos» (app 0.9.30, 9 nov 2026): van en un vehículo de la flota, no en un
// colaborador. Contra lo que devuelven `CheckinEquiposAppController` y `EnMiPanel` (`CheckinEquiposDeVehiculoTest` en el
// servidor).

Map<String, dynamic> _equipo(int id, String nombre, String tipo, String tipoNombre) => {
      'id': id,
      'tipo': tipo,
      'tipo_nombre': tipoNombre,
      'nombre': nombre,
      'codigo': 'ACT-$id',
      'serie': 'S$id',
      'linea': '',
      'ubicacion': tipo == 'camara' ? 'Parabrisas' : '',
      'foto': null,
      'auditorias': 0,
      'ultima': null,
    };

Map<String, dynamic> _inicio({bool conPersonas = true}) => {
      'ok': true,
      'personas': [
        if (conPersonas) ...[
          {'id': 1, 'nombre': 'María Pérez', 'cargo': 'Vendedora', 'foto': null, 'equipos': [_equipo(10, 'Dell Latitude', 'laptop', 'Laptop')]},
          {'id': 2, 'nombre': 'Jose Gómez', 'cargo': 'Chofer', 'foto': null, 'equipos': [_equipo(20, 'Samsung A15', 'telefono', 'Teléfono')]},
        ],
      ],
      // El id de un vehículo puede ser el de una persona.
      'vehiculos': [
        {
          'id': 1,
          'nombre': 'AB123CD · Toyota Hilux',
          'cargo': 'Responsable: Jose Gómez',
          'foto': null,
          'debe_cambiar': false,
          'responsable_estado': '',
          'placa': 'AB123CD',
          'responsable': 'Jose Gómez',
          'equipos': [_equipo(30, 'Dashcam 70mai', 'camara', 'Cámara')],
        },
      ],
      'escala': [
        [10, 'Excelente'],
        [0, 'Deficiente'],
      ],
    };

/// El cuestionario de una cámara: sin aplicaciones ni «no autorizadas».
Map<String, dynamic> _cuestionario() => {
      'ok': true,
      'palabra': 'Aplicaciones',
      'maximo': 10,
      'de_vehiculo': true,
      'pide_no_autorizadas': false,
      'secciones': [
        {
          'seccion': 'Funcionamiento',
          'preguntas': [
            {'clave': 'a1', 'pregunta': 'Imagen nítida de día', 'tipo': 'puntos', 'exige_foto': false},
          ],
        },
      ],
      'apps': [],
    };

Map<String, dynamic> _formulario(String tipo) => {
      'ok': true,
      'id': 0,
      'tipo': tipo,
      'nombre_tipo': tipo == 'camara' ? 'Cámara' : 'Wi-Pod',
      'rotulo_serial': 'Serial',
      'palabra_apps': 'Aplicaciones',
      'ejemplos': ['70mai', 'A800S', 'SN123'],
      'estados': [
        {'clave': 'activo', 'texto': 'Activo'},
      ],
      'estados_accesorio': [],
      'de_vehiculo': true,
      'es_pc': false,
      'lleva_linea': tipo != 'camara',
      'rotulo_almacenamiento': tipo == 'camara' ? 'Memoria' : null,
      'valores': {'estado': 'activo', 'marca': '', 'modelo': '', 'codigo_activo': 'ACT-CAM-001', 'numero_serie': '', 'almacenamiento': '', 'ubicacion': '', 'observaciones': ''},
      'apps': [],
      'perifericos': [],
      'fotos': [],
      'accesorios': [],
      'responsable': 0,
      'responsables': [],
      'vehiculo': 0,
      'vehiculos': [
        {'id': 5, 'nombre': 'AB123CD · Toyota Hilux', 'placa': 'AB123CD', 'detalle': 'Toyota Hilux 2020', 'responsable': 'Jose Gómez'},
        {'id': 6, 'nombre': 'XY987ZW · Chevrolet NPR', 'placa': 'XY987ZW', 'detalle': 'Chevrolet NPR', 'responsable': ''},
      ],
    };

Future<void> _pintar(WidgetTester tester, Widget w) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: w));
  await tester.pumpAndSettle();
}

void main() {
  group('la auditoría', () {
    test('los vehículos van aparte, y con solo vehículos se abre en ellos', () {
      final e = CheckinEquiposEstado(Api())..leer(_inicio());
      expect(e.grupo, 'personas');
      expect(e.delGrupo.map((p) => p['nombre']), ['María Pérez', 'Jose Gómez']);
      e.elegirGrupo('vehiculos');
      expect(e.delGrupo.single['placa'], 'AB123CD');
      expect(e.personasCon('ab123').length, 1, reason: 'por la placa');
      expect(e.personasCon('jose').length, 1, reason: 'por su responsable');
      expect(e.esVehiculo(e.vehiculos.first), isTrue);
      expect(e.esVehiculo(e.personas.first), isFalse, reason: 'el mismo id no lo confunde');

      final solo = CheckinEquiposEstado(Api())..leer(_inicio(conPersonas: false));
      expect(solo.grupo, 'vehiculos');
    });

    test('un equipo de vehículo no pregunta las no autorizadas: de la última, a revisar', () {
      final e = CheckinEquiposEstado(Api())
        ..equipo = _equipo(30, 'Dashcam 70mai', 'camara', 'Cámara')
        ..leerCuestionario(_cuestionario());
      expect(e.pideNoAutorizadas, isFalse);
      expect(e.deVehiculo, isTrue);
      e.fase = FaseAuditoria.pregunta;
      e.marcar(e.pasos.single, 10);
      e.escribir(e.pasos.single, 'Bien');
      expect(e.siguiente(), isNull);
      expect(e.fase, FaseAuditoria.revisar);
      expect(e.atras(), isTrue);
      expect(e.fase, FaseAuditoria.pregunta, reason: 'atrás, a la última pregunta');
      expect(e.camposDelEnvio('L1234567890123456').keys.where((k) => k.startsWith('apps_no_aut')), isEmpty);
    });

    test('un cuestionario de un servidor anterior sigue pidiendo las no autorizadas', () {
      final viejo = Map<String, dynamic>.of(_cuestionario())
        ..remove('pide_no_autorizadas')
        ..remove('de_vehiculo');
      final e = CheckinEquiposEstado(Api())..leerCuestionario(viejo);
      expect(e.pideNoAutorizadas, isTrue);
    });

    testWidgets('«Vehículos» sale siempre, también con 0, y ofrece registrar a quien puede', (tester) async {
      final inicio = _inicio()
        ..['vehiculos'] = []
        ..['puede_gestionar'] = true;
      final api = Api(cliente: MockClient((r) async => respuestaJson(inicio)));
      await _pintar(tester, CheckinEquiposPantalla(estado: CheckinEquiposEstado(api, conv: 7)));
      expect(find.text('Vehículos 0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eq_grupo_vehiculos')));
      await tester.pumpAndSettle();
      expect(find.text('Ningún vehículo tiene equipos todavía'), findsOneWidget);
      expect(find.byKey(const ValueKey('eq_buscar')), findsNothing, reason: 'sin vehículos no hay qué buscar');
      expect(find.byKey(const ValueKey('eq_registrar_equipo')), findsOneWidget);
    });

    test('un servidor que no sabe de vehículos no enseña el selector', () {
      final viejo = _inicio()..remove('vehiculos');
      final e = CheckinEquiposEstado(Api())..leer(viejo);
      expect(e.conVehiculos, isFalse);
      e.elegirGrupo('vehiculos');
      expect(e.enVehiculos, isFalse);
    });

    testWidgets('«Colaboradores / Vehículos» y el vehículo con su responsable', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        if (r.url.path.endsWith('/checkin-equipos/inicio')) return respuestaJson(_inicio());
        return respuestaJson(_cuestionario());
      }));
      await _pintar(tester, CheckinEquiposPantalla(estado: CheckinEquiposEstado(api, conv: 7)));

      expect(find.text('Colaboradores 2'), findsOneWidget);
      expect(find.text('Vehículos 1'), findsOneWidget);
      expect(find.text('¿A quién le auditas el equipo?'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('eq_grupo_vehiculos')));
      await tester.pumpAndSettle();
      expect(find.text('¿A qué vehículo le auditas el equipo?'), findsOneWidget);
      expect(find.text('AB123CD · Toyota Hilux'), findsOneWidget);
      expect(find.text('Responsable: Jose Gómez'), findsOneWidget);
      expect(find.text('María Pérez'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('eq_vehiculo_1')));
      await tester.pumpAndSettle();
      expect(find.text('Dashcam 70mai'), findsOneWidget);
      expect(find.text('Vehículo'), findsOneWidget);
      expect(find.text('Parabrisas'), findsOneWidget, reason: 'dónde va en el vehículo');
    });
  });

  group('el formulario', () {
    test('una cámara manda su vehículo y su ubicación, sin responsable, aplicaciones ni color', () {
      final e = EquipoFormularioEstado(Api())..leer(_formulario('camara'));
      expect(e.deVehiculo, isTrue);
      expect(e.esPc, isFalse);
      expect(e.llevaLinea, isFalse);
      expect(e.rotuloAlmacenamiento, 'Memoria');
      e
        ..vehiculo = 5
        ..escribir('ubicacion', ' Parabrisas ')
        ..escribir('almacenamiento', '64 GB');
      final c = e.camposDelEnvio();
      expect(c['vehiculo_id'], '5');
      expect(c['ubicacion'], 'Parabrisas');
      expect(c['almacenamiento'], '64 GB');
      expect(c.containsKey('responsable_id'), isFalse);
      expect(c.containsKey('color'), isFalse);
      expect(c.containsKey('procesador'), isFalse);
      expect(c.containsKey('numero_linea'), isFalse);
      expect(c.keys.where((k) => k.startsWith('apps_permitidas')), isEmpty);

      e.vehiculo = 0;
      expect(e.camposDelEnvio()['vehiculo_id'], '', reason: 'vacío = sin vehículo');
    });

    test('un Wi-Pod lleva su línea y no pide almacenamiento', () {
      final e = EquipoFormularioEstado(Api())..leer(_formulario('wipod'));
      final c = e.camposDelEnvio();
      expect(c.containsKey('numero_linea'), isTrue);
      expect(c.containsKey('almacenamiento'), isFalse);
    });

    testWidgets('los tipos en dos grupos, y la cámara elige su vehículo', (tester) async {
      final api = Api(cliente: MockClient((r) async {
        final tipo = r.url.queryParameters['tipo'];
        if (tipo != null) return respuestaJson(_formulario(tipo));
        return respuestaJson({
          'ok': true,
          'tipos': [
            {'clave': 'laptop', 'nombre': 'Laptop', 'de_vehiculo': false},
            {'clave': 'camara', 'nombre': 'Cámara', 'de_vehiculo': true},
            {'clave': 'gps', 'nombre': 'GPS', 'de_vehiculo': true},
          ],
        });
      }));
      await _pintar(tester, EquipoFormularioPantalla(estado: EquipoFormularioEstado(api)));
      expect(find.text('Asignados a un colaborador'), findsOneWidget);
      expect(find.text('Instalados en un vehículo'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ef_tipo_camara')));
      await tester.pumpAndSettle();
      expect(find.text('Sin vehículo'), findsOneWidget);
      expect(find.text('Ubicación en el vehículo'), findsOneWidget);
      expect(find.text('Memoria'), findsOneWidget);
      expect(find.text('Color'), findsNothing);
      expect(find.textContaining('autorizadas'), findsNothing, reason: 'una cámara no lleva aplicaciones');

      await tester.tap(find.byKey(const ValueKey('ef_vehiculo')));
      await tester.pumpAndSettle();
      expect(find.text('Toyota Hilux 2020 · Responsable: Jose Gómez'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('ef_buscar_vehiculo')), 'xy987');
      await tester.pumpAndSettle();
      expect(find.text('AB123CD · Toyota Hilux'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ef_vehiculo_6')));
      await tester.pumpAndSettle();
      expect(find.text('XY987ZW · Chevrolet NPR'), findsOneWidget);
      expect(find.text('Sin responsable'), findsOneWidget);
    });
  });
}
