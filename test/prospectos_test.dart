import 'package:chat_ghm/api/almacen_local.dart';
import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/config.dart';
import 'package:chat_ghm/estado/app_estado.dart';
import 'package:chat_ghm/estado/prospectos_estado.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/pantallas/mi_panel.dart';
import 'package:chat_ghm/pantallas/prospecto_ficha.dart';
import 'package:chat_ghm/pantallas/prospectos.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'apoyo.dart';

// «Prospectos» de Mi panel (app 0.9.11, 30 oct 2026), contra lo que arman `MiPanelAppController::prospectosInicio` y
// `App\Prospectos\EnMiPanel` (lista, ficha, citas, formularios) por las rutas del token, y las escrituras de
// `ProspectosController` (`ProspectosEnMiPanelAppTest` en el servidor).

void telefono(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

const estadosJson = [
  {'clave': 'activo', 'label': 'Activo', 'plural': 'Activos', 'color': '#3b82f6', 'tono': '#1d4ed8'},
  {'clave': 'por_entrevistar', 'label': 'Por entrevistar', 'plural': 'Por entrevistar', 'color': '#14b8a6', 'tono': '#0f766e'},
  {'clave': 'entrevistado', 'label': 'Entrevistado', 'plural': 'Entrevistados', 'color': '#a855f7', 'tono': '#7e22ce'},
  {'clave': 'calificado', 'label': 'Calificado', 'plural': 'Calificados', 'color': '#22c55e', 'tono': '#15803d'},
  {'clave': 'aprobado', 'label': 'Aprobado', 'plural': 'Aprobados', 'color': '#f59e0b', 'tono': '#b45309'},
  {'clave': 'contratado', 'label': 'Contratado', 'plural': 'Contratados', 'color': '#0ea5e9', 'tono': '#0369a1'},
  {'clave': 'no_calificado', 'label': 'No califica', 'plural': 'No califican', 'color': '#ef4444', 'tono': '#b91c1c'},
];

const conteosJson = {'activo': 2, 'por_entrevistar': 4, 'entrevistado': 0, 'calificado': 1, 'aprobado': 0, 'contratado': 3, 'no_calificado': 1};

/// Una fila de `EnMiPanel::fila`.
Map<String, dynamic> filaJson({int id = 51, String nombre = 'MARÍA JOSÉ PÉREZ', String estado = 'activo'}) => {
      'id': id,
      'nombre': nombre,
      'cedula': '12345678',
      'iniciales': 'MP',
      'foto': null,
      'cargo': 'Cajera',
      'estado': estado,
      'estado_label': 'Activo',
      'estado_color': '#3b82f6',
      'edad': 31,
      'lugar': 'Maturín',
      'registrado': '28/10/2026',
      'hace': 'hace 2 días',
      'enviado': false,
      'complementario': 'firmado',
      'prueba': {'score': 82, 'clasificacion': 'Alto', 'hecha': true, 'tono': 'success'},
      'cita': null,
      'whatsapp': true,
    };

Map<String, dynamic> inicioJson({List<Map<String, dynamic>>? filas, bool editar = true}) {
  final f = filas ?? [filaJson(), filaJson(id: 52, nombre: 'JOSÉ LUIS RAMOS')];
  return {
    'ok': true,
    'puede': {'editar': editar, 'convertir': true, 'ver_archivados': false},
    'estados': estadosJson,
    'conteos': conteosJson,
    'cargos': [
      {'id': 7, 'nombre': 'Cajera', 'activo': true, 'n': 5},
      {'id': 9, 'nombre': 'Chofer', 'activo': false, 'n': 2},
    ],
    'hoy': '2026-10-30',
    'tipos_documento': [
      {'clave': 'curriculum', 'nombre': 'Currículum'},
      {'clave': 'cedula', 'nombre': 'Cédula'},
      {'clave': 'foto', 'nombre': 'Foto'},
      {'clave': 'otro', 'nombre': 'Otro'},
    ],
    'documento_max_kb': 10240,
    'documento_extensiones': ['pdf', 'jpg', 'jpeg', 'png'],
    'primera': {'ok': true, 'desde': 0, 'hay_mas': false, 'total': f.length, 'conteos': conteosJson, 'filas': f},
  };
}

/// La ficha de `EnMiPanel::ficha`, con lo que pinta la pantalla.
Map<String, dynamic> fichaJson({int id = 51, String nombre = 'MARÍA JOSÉ PÉREZ', String estado = 'activo'}) => {
      'ok': true,
      'id': id,
      'nombre': nombre,
      'cedula': '12345678',
      'iniciales': 'MP',
      'foto': null,
      'foto_mini': null,
      'estado': estado,
      'estado_label': 'Activo',
      'estado_color': '#3b82f6',
      'edad': 31,
      'hace': 'hace 2 días',
      'num_postulacion': 1,
      'cargo': 'Cajera',
      'cargos': [],
      'cargo_final': null,
      'contacto': {'telefono': '0412-1234567', 'whatsapp': 'https://wa.me/584121234567', 'llamar': 'tel:+584121234567', 'email': null},
      'colaborador': null,
      'enviado': false,
      'alerta': null,
      'motivo_no_califica': null,
      'proceso': [
        {'clave': 'postulacion', 'titulo': 'Postulación', 'estado': 'hecho', 'detalle': 'hace 2 días'},
        {'clave': 'complementario', 'titulo': 'Formulario', 'estado': 'pendiente', 'detalle': 'Sin enviar'},
        {'clave': 'prueba', 'titulo': 'Prueba', 'estado': 'pendiente', 'detalle': 'No la ha presentado'},
        {'clave': 'entrevista', 'titulo': 'Entrevista', 'estado': 'pendiente', 'detalle': null},
        {'clave': 'decision', 'titulo': 'Decisión', 'estado': 'pendiente', 'detalle': null},
      ],
      'secciones': [
        {
          'clave': 'personales',
          'titulo': 'Datos personales',
          'filas': [
            {'k': 'Cédula', 'v': '12345678'},
          ],
        },
      ],
      'complementario': null,
      'prueba': null,
      'documentos': [],
      'propuestas': [],
      'notas': [],
      'cita': null,
      'acciones': {
        'transiciones': [
          {'estado': 'por_entrevistar', 'label': 'Por entrevistar', 'color': '#14b8a6', 'tono': '#0f766e', 'verbo': 'Pasar a Por entrevistar'},
          {'estado': 'no_calificado', 'label': 'No califica', 'color': '#ef4444', 'tono': '#b91c1c', 'verbo': 'Pasar a No califica'},
        ],
        'siguiente': 'por_entrevistar',
        'no_califica': true,
        'restablecer': false,
        'repostular': false,
        'repostular_pide_nota': true,
        'contratar': false,
        'enviado': true,
        'documentos': true,
        'reiniciar_prueba': false,
      },
      'cargos_contratar': [],
      'envios': [
        {
          'clave': 'complementario',
          'titulo': 'Formulario complementario',
          'descripcion': 'Sus datos completos, la entrevista escrita y la prueba psicotécnica.',
          'aviso': null,
          'hecho': false,
          'hecho_texto': null,
          'url': 'https://sistema.grupohmvenezuela.com/empleo/complementario',
          'texto': 'Hola María, llena tu formulario: https://sistema.grupohmvenezuela.com/empleo/complementario',
          'whatsapp': 'https://wa.me/584121234567?text=Hola',
          'crear': false,
        },
      ],
      'web': {'ver': 'https://sistema.grupohmvenezuela.com/prospectos/$id', 'editar': null, 'imprimir': 'https://sistema.grupohmvenezuela.com/prospectos/$id/imprimir'},
    };

void main() {
  group('las direcciones de las fotos y los documentos', () {
    test('van por las puertas del token, con su consulta', () {
      expect(urlDeProspectos('https://sistema.grupohmvenezuela.com/prospectos/documentos/9/ver'), '$apiBase/prospectos/documentos/9/ver');
      expect(urlDeProspectos('https://sistema.grupohmvenezuela.com/prospectos/documentos/9/ver?download=1'), '$apiBase/prospectos/documentos/9/ver?download=1');
      expect(urlDeProspectos('https://sistema.grupohmvenezuela.com/uploads/sigeh/prospectos/51/1_cara.jpg?mini=1'), '$apiBase/rrhh/uploads/sigeh/prospectos/51/1_cara.jpg?mini=1');
      expect(urlDeProspectos('https://sistema.grupohmvenezuela.com/uploads/prospectos/51/1_cara.jpg?mini=1'), '$apiBase/rrhh/uploads/prospectos/51/1_cara.jpg?mini=1');
      expect(urlDeProspectos('/uploads/img/x.jpg'), '$servidor/uploads/img/x.jpg', reason: 'lo demás, como siempre');
      expect(urlDeProspectos(''), '');
    });

    test('el primer nombre, en letra de nombre', () {
      expect(primerNombreDe('MARÍA JOSÉ PÉREZ'), 'María');
      expect(primerNombreDe('  ana '), 'Ana');
      expect(primerNombreDe(''), '');
    });
  });

  group('decidir con «Deshacer»', () {
    test('sale de la pila y mueve los números; deshacer la devuelve sin tocar el servidor; mandar es el paso del módulo', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        return respuestaJson({'ok': true, 'msg': 'Listo', 'estado': 'no_calificado', 'estado_label': 'No califica', 'estado_color': '#ef4444'});
      }));
      final e = ProspectosEstado(api)..leerInicio(inicioJson());
      final c = e.cola('activo');
      expect(c.filas.map((f) => f['id']), [51, 52]);
      expect(e.cargos.map((x) => x.nombre), ['Cajera', 'Chofer']);
      expect(e.cargos.last.activo, isFalse);

      expect(e.decidir(51, 'por_entrevistar'), isNotNull);
      expect(c.filas.map((f) => f['id']), [52]);
      expect(c.total, 1);
      expect(e.conteos['activo'], 1);
      expect(e.conteos['por_entrevistar'], 5);
      expect(e.decidir(51, 'por_entrevistar'), isNull, reason: 'la misma que ya espera no se decide dos veces');

      e.deshacer();
      expect(c.filas.map((f) => f['id']), [51, 52]);
      expect(c.idx, 0, reason: 'vuelve al frente');
      expect(e.conteos['activo'], 2);
      expect(e.conteos['por_entrevistar'], 4);
      expect(pedidas, isEmpty, reason: 'deshacer no toca el servidor');

      e.decidir(52, 'no_calificado', obs: 'No vino a la entrevista');
      expect(await e.enviarPendiente(), isTrue);
      expect(pedidas.single.url.path, endsWith('/api/chat/v1/prospectos/52/estado'));
      expect(pedidas.single.bodyFields, {'estado': 'no_calificado', 'observacion': 'No vino a la entrevista'});
      expect(e.pendiente, isNull);
      expect(c.filas.map((f) => f['id']), [51]);
    });

    test('si el servidor no la acepta, vuelve a su sitio y se dice por qué', () async {
      final api = Api(cliente: MockClient((r) async => respuestaJson({'ok': false, 'msg': 'Desde «Activo» no se puede pasar a «Aprobado».'}, 422)));
      final e = ProspectosEstado(api)..leerInicio(inicioJson());
      final avisos = <String>[];
      e.alAvisar = (t, {bool mal = false}) => avisos.add(t);
      e.decidir(51, 'aprobado');
      expect(await e.enviarPendiente(), isFalse);
      expect(e.cola('activo').filas.map((f) => f['id']), [51, 52]);
      expect(e.conteos['activo'], 2);
      expect(avisos.single, 'No se guardó el cambio de María: Desde «Activo» no se puede pasar a «Aprobado».');
    });

    test('la Lista con cargo pide `cargo` y sus números no pisan los de Revisar', () async {
      final pedidas = <http.Request>[];
      final api = Api(cliente: MockClient((r) async {
        pedidas.add(r);
        final conCargo = r.url.queryParameters.containsKey('cargo');
        return respuestaJson({
          'ok': true,
          'desde': 0,
          'hay_mas': false,
          'total': 1,
          'conteos': conCargo ? {'activo': 1, 'por_entrevistar': 0} : conteosJson,
          'filas': [filaJson()],
        });
      }));
      final e = ProspectosEstado(api)..leerInicio(inicioJson());
      e.cambiarVista('lista');
      await Future<void>.delayed(Duration.zero);
      e.filtrarLista(cargo: 7);
      await Future<void>.delayed(Duration.zero);
      expect(pedidas.last.url.queryParameters, {'estado': '', 'desde': '0', 'cargo': '7'});
      expect(e.lista.conteos['activo'], 1);
      expect(e.conteos['activo'], 2, reason: 'los de Revisar se quedan');
    });
  });

  testWidgets('Mi panel: el botón de Prospectos con los que esperan revisión, y abre su pantalla', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/mi-panel/datos')) {
        return respuestaJson({
          'ok': true,
          'datos': {
            'secciones': {'metas': false, 'pedidos': false, 'prospectos': true},
            'pedidos': [],
            'filtros': {},
            'solicitudes': [],
            'presupuestos': [],
            'descuentos': [],
            'asistencias': null,
            'mi_aviso': null,
          },
          'conv_propia': 40,
          'pasos': {},
          'prospectos_por_revisar': 6,
        });
      }
      if (r.url.path.endsWith('/mi-panel/prospectos/inicio')) return respuestaJson(inicioJson());
      return respuestaJson(fichaJson(id: int.tryParse(r.url.pathSegments.last) ?? 51));
    }));
    final app = AppEstado(api: api, almacen: AlmacenFalso(), local: AlmacenEnMemoria())
      ..arranque = Arranque.fromJson({
        'usuario': {'id': 3, 'nombre': 'Ana Pérez'},
        'permisos': {},
        'herramientas_propias': [],
      });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: app, child: const MaterialApp(home: MiPanelPantalla())));
    await tester.pumpAndSettle();
    expect(find.text('Prospectos'), findsOneWidget);
    expect(find.text('6'), findsOneWidget, reason: 'los activos');

    await tester.tap(find.text('Prospectos'));
    await tester.pumpAndSettle();
    expect(pedidas.any((r) => r.url.path.endsWith('/mi-panel/prospectos/inicio')), isTrue);
    expect(find.text('MARÍA JOSÉ PÉREZ'), findsOneWidget);
  });

  testWidgets('Revisar: la tarjeta, la barra de la ficha, decidir sella y saca, «Deshacer» la devuelve y a los 5 s se manda', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      if (r.method == 'POST') return respuestaJson({'ok': true, 'msg': 'Listo', 'estado': 'por_entrevistar', 'estado_label': 'Por entrevistar'});
      return respuestaJson(fichaJson(id: int.tryParse(r.url.pathSegments.last) ?? 51, nombre: r.url.pathSegments.last == '52' ? 'JOSÉ LUIS RAMOS' : 'MARÍA JOSÉ PÉREZ'));
    }));
    await tester.pumpWidget(MaterialApp(home: ProspectosPantalla(api: api)));
    await tester.pumpAndSettle();

    // La pila asoma la siguiente tarjeta detrás (como la web): lo que comparten las dos sale dos veces.
    expect(find.text('MARÍA JOSÉ PÉREZ'), findsOneWidget);
    expect(find.text('JOSÉ LUIS RAMOS'), findsOneWidget, reason: 'la de detrás');
    expect(find.text('Cajera'), findsWidgets);
    expect(find.text('31 años · Maturín'), findsWidgets);
    expect(find.text('Firmado'), findsWidgets, reason: 'el formulario, en su fila de datos');
    expect(find.text('Alto'), findsWidgets, reason: 'la prueba: 82/100 con su barra y su clasificación');
    expect(find.text('Registrado'), findsWidgets);
    expect(find.text('hace 2 días'), findsWidgets);
    expect(find.text('1 de 2', findRichText: true), findsOneWidget);
    expect(find.text('Activos'), findsOneWidget, reason: 'la pastilla del estado que se revisa, sin el número');
    expect(tester.getSize(find.text('Activos')).width, greaterThan(40), reason: 'el nombre cabe: antes solo se veía el punto');
    expect(find.text('Pasar a'), findsOneWidget);
    expect(find.text('Por entrevistar'), findsOneWidget, reason: 'el siguiente lo dice la ficha');

    // Deslizar a la izquierda pasa al siguiente y a la derecha vuelve (Marcos, 5ecbe672): nunca decide.
    await tester.drag(find.byKey(const ValueKey('carta_arriba')), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('2 de 2', findRichText: true), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('carta_arriba')), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 de 2', findRichText: true), findsOneWidget);
    await tester.drag(find.byKey(const ValueKey('carta_arriba')), const Offset(300, 0));
    await tester.pump();
    expect(find.text('Este es el primero.'), findsOneWidget, reason: 'no hay adónde volver');
    await tester.pumpAndSettle();
    expect(find.text('1 de 2', findRichText: true), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty);
    ScaffoldMessenger.of(tester.element(find.byKey(const ValueKey('carta_arriba')))).removeCurrentSnackBar();
    await tester.pumpAndSettle();

    // El sello y su vuelo duran 800 ms; el «Deshacer», 5 s: no se espera a que todo se quede quieto.
    Future<void> sellar() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
    }

    await tester.tap(find.byKey(const ValueKey('decidir_siguiente')));
    await sellar();
    expect(find.text('MARÍA JOSÉ PÉREZ'), findsNothing, reason: 'salió de la pila');
    expect(find.text('JOSÉ LUIS RAMOS'), findsOneWidget);
    expect(find.text('1 de 1', findRichText: true), findsOneWidget);
    expect(find.text('María pasó a Por entrevistar'), findsOneWidget);
    expect(pedidas.where((r) => r.method == 'POST'), isEmpty, reason: 'espera los 5 s');

    await tester.tap(find.text('Deshacer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('MARÍA JOSÉ PÉREZ'), findsOneWidget, reason: 'vuelve al frente, volando por donde se fue');
    expect(find.text('POR ENTREVISTAR'), findsOneWidget, reason: 'con su sello, que se apaga al llegar');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('POR ENTREVISTAR'), findsNothing);
    expect(find.text('María pasó a Por entrevistar'), findsNothing);
    expect(find.text('María sigue en Activo.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('decidir_siguiente')));
    await sellar();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    final post = pedidas.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, endsWith('/prospectos/51/estado'));
    expect(post.bodyFields, {'estado': 'por_entrevistar', 'observacion': ''});
    expect(find.text('María pasó a Por entrevistar'), findsNothing);
  });

  testWidgets('«No califica» pide el motivo, y sin él no decide', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      return respuestaJson(fichaJson(id: int.tryParse(r.url.pathSegments.last) ?? 51));
    }));
    await tester.pumpWidget(MaterialApp(home: ProspectosPantalla(api: api)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('decidir_no_califica')));
    await tester.pumpAndSettle();
    expect(find.text('¿Por qué no califica?'), findsOneWidget);
    final boton = find.widgetWithText(FilledButton, 'No califica');
    expect(tester.widget<FilledButton>(boton).onPressed, isNull, reason: 'el motivo es obligatorio');
    await tester.enterText(find.byType(TextField).last, 'No tiene experiencia');
    await tester.pump();
    await tester.tap(boton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('María no califica'), findsOneWidget);
    // Se manda a los 5 s, con su motivo.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('María no califica'), findsNothing);
  });

  testWidgets('la ficha: proceso, datos y mandar el formulario copiando el enlace', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/enviar')) {
        return respuestaJson({'ok': true, 'msg': 'Enlace del formulario complementario listo.', 'url': 'https://x/e', 'texto': 'Hola María: https://x/e', 'whatsapp': null, 'enviado': false});
      }
      return respuestaJson(fichaJson());
    }));
    // El portapapeles es del teléfono: aquí no hay quien lo atienda.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final e = ProspectosEstado(api)..leerInicio(inicioJson());
    await tester.pumpWidget(MaterialApp(home: ProspectoFichaPantalla(e: e, id: 51)));
    await tester.pumpAndSettle();

    expect(find.text('Su proceso'), findsOneWidget);
    expect(find.text('Postulación'), findsOneWidget);
    expect(find.text('Sin enviar'), findsOneWidget);
    expect(find.text('C.I. 12345678 · 31 años'), findsOneWidget);
    expect(find.text('WhatsApp'), findsWidgets);

    final lista = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Copiar'), 200, scrollable: lista);
    expect(find.text('Formulario complementario'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Datos personales'), 200, scrollable: lista);
    await tester.ensureVisible(find.text('Copiar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copiar'));
    await tester.pumpAndSettle();
    final envio = pedidas.singleWhere((r) => r.method == 'POST');
    expect(envio.url.path, endsWith('/prospectos/51/enviar'));
    expect(envio.bodyFields, {'que': 'complementario', 'via': 'copiar'});
    expect(find.text('Copiado: pégalo en el chat del candidato.'), findsOneWidget);
  });

  testWidgets('la Lista: buscar, la fecha de la postulación y el filtro por cargo', (tester) async {
    telefono(tester);
    final pedidas = <http.Request>[];
    final api = Api(cliente: MockClient((r) async {
      pedidas.add(r);
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/lista')) {
        return respuestaJson({'ok': true, 'desde': 0, 'hay_mas': false, 'total': 1, 'conteos': conteosJson, 'filas': [filaJson(id: 52, nombre: 'JOSÉ LUIS RAMOS')]});
      }
      return respuestaJson(fichaJson());
    }));
    await tester.pumpWidget(MaterialApp(home: ProspectosPantalla(api: api)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('vista_lista')));
    await tester.pumpAndSettle();
    http.Request lista() => pedidas.lastWhere((r) => r.url.path.endsWith('/lista'));
    expect(lista().url.queryParameters, {'estado': '', 'desde': '0'}, reason: 'la Lista abre en «Todos»');
    expect(find.text('JOSÉ LUIS RAMOS'), findsOneWidget);
    expect(find.text('28/10/2026 · hace 2 días'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('buscar_prospecto')), 'ramos');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(lista().url.queryParameters['q'], 'ramos');

    await tester.tap(find.byKey(const ValueKey('filtro_cargo')));
    await tester.pumpAndSettle();
    expect(find.text('2 postulados · cerrado'), findsOneWidget, reason: 'los cerrados también, porque los viejos los llevan');
    await tester.tap(find.byKey(const ValueKey('cargo_9')));
    await tester.pumpAndSettle();
    expect(lista().url.queryParameters, {'estado': '', 'desde': '0', 'q': 'ramos', 'cargo': '9'});
    expect(find.text('Chofer'), findsOneWidget);
  });

  testWidgets('Formularios como la web: la introducción, cada uno con sus cuadros y los de cargo en «Elegir cargo»', (tester) async {
    telefono(tester);
    final api = Api(cliente: MockClient((r) async {
      if (r.url.path.endsWith('/inicio')) return respuestaJson(inicioJson());
      if (r.url.path.endsWith('/formularios')) {
        Map<String, dynamic> item(String clave, String titulo, {String tipo = 'formulario', String? cargo, bool qr = true}) => {
              'clave': clave,
              'titulo': titulo,
              'descripcion': 'Desc de $titulo',
              'url': 'https://sistema.grupohmvenezuela.com/empleo/$clave',
              'texto': 'Postúlate: https://sistema.grupohmvenezuela.com/empleo/$clave',
              'whatsapp': 'https://wa.me/?text=hola',
              'qr': qr ? 'https://sistema.grupohmvenezuela.com/formularios/1/qr' : null,
              'tipo': tipo,
              'cargo': cargo,
            };
        return respuestaJson({
          'ok': true,
          'grupos': [
            {
              'titulo': 'Para postularse',
              'items': [
                item('postulacion', 'Postulación general', tipo: 'postulacion'),
                item('postulacion:9', 'Vendedor', tipo: 'postulacion_cargo', cargo: 'Vendedor'),
                item('postulacion:7', 'Ayudante de almacén', tipo: 'postulacion_cargo', cargo: 'Ayudante de almacén'),
              ],
            },
          ],
        });
      }
      return respuestaJson(fichaJson());
    }));
    await tester.pumpWidget(MaterialApp(home: ProspectosPantalla(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Formularios').last);
    await tester.pumpAndSettle();

    expect(find.text('Comparte el enlace: cada candidato lo llena desde su teléfono y se identifica adentro.'), findsOneWidget);
    expect(find.text('Para postularse'), findsOneWidget);
    expect(find.text('Postulación general'), findsOneWidget);
    for (final t in ['Compartir', 'WhatsApp', 'Copiar', 'QR']) {
      expect(find.text(t), findsOneWidget, reason: 'los cuadros del formulario: $t');
    }
    expect(find.text('Postulación por cargo específico'), findsOneWidget, reason: 'los de cargo, juntos en una tarjeta');
    expect(find.text('2 cargos activos'), findsOneWidget);
    expect(find.text('Vendedor'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('elegir_cargo_postulacion_cargo')));
    await tester.pumpAndSettle();
    expect(find.text('Postulación por cargo'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Ayudante de almacén')).dy, lessThan(tester.getTopLeft(find.text('Vendedor')).dy), reason: 'en orden alfabético');
    await tester.enterText(find.byKey(const ValueKey('buscar_cargo_form')), 'almacen');
    await tester.pump();
    expect(find.text('Vendedor'), findsNothing, reason: 'busca sin acentos');
    await tester.tap(find.byKey(const ValueKey('cargo_form_0')));
    await tester.pumpAndSettle();
    expect(find.text('Compartir'), findsNWidgets(2), reason: 'el cargo abierto despliega sus cuadros');
  });
}
